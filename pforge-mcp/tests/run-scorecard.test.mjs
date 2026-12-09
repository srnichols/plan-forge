import { afterEach, describe, expect, it } from "vitest";
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

import { CLI_SCHEMA } from "../capabilities/schemas.mjs";
import { TOOL_METADATA } from "../capabilities/tool-metadata.mjs";
import { buildRunScorecard } from "../cost-service.mjs";
import { _callToolHandler_005_forge_cost_report } from "../server/tool-handlers/orch.mjs";

const REPO_ROOT = resolve(import.meta.dirname, "..", "..");
const isWin = process.platform === "win32";
const BASH = isWin
  ? [
    "C:\\Program Files\\Git\\bin\\bash.exe",
    "C:\\Program Files (x86)\\Git\\bin\\bash.exe",
  ].find((path) => existsSync(path))
  : "bash";
const HAS_PWSH = spawnSync("pwsh", ["-NoProfile", "-Command", "exit 0"], {
  stdio: "ignore",
}).status === 0;
const tempDirs = [];

afterEach(() => {
  for (const dir of tempDirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

function makeProject() {
  const dir = mkdtempSync(join(tmpdir(), "pf-scorecard-"));
  tempDirs.push(dir);
  return dir;
}

function writeRun(project, runId, slices) {
  const runDir = join(project, ".forge", "runs", runId);
  mkdirSync(runDir, { recursive: true });
  writeFileSync(
    join(runDir, "summary.json"),
    JSON.stringify({
      startTime: `${runId.slice(0, 10)}T00:00:00.000Z`,
      sliceResults: slices,
    }),
    "utf8",
  );
  for (const slice of slices) {
    const name = String(slice.number ?? slice.sliceId ?? "unknown").replaceAll("/", "-");
    writeFileSync(join(runDir, `slice-${name}.json`), JSON.stringify(slice), "utf8");
  }
}

function slice(overrides = {}) {
  return {
    number: "1",
    status: "passed",
    model: "model-a",
    worker: "sdk",
    attempts: 1,
    duration: 100,
    cost_usd: 1,
    gateStatus: "passed",
    ...overrides,
  };
}

describe("buildRunScorecard", () => {
  it("returns a descriptive bounded empty state when no run slice data exists", () => {
    const scorecard = buildRunScorecard({ cwd: makeProject() });

    expect(scorecard).toMatchObject({
      runsScanned: 0,
      rows: [],
      totalRows: 0,
      truncated: false,
    });
    expect(scorecard.message).toMatch(/no .*run.*slice/i);
  });

  it("aggregates mixed outcomes into cost-per-accepted outcome metrics", () => {
    const project = makeProject();
    writeRun(project, "2026-12-01_run-a", [
      slice({ number: "1", duration: 100, cost_usd: 1 }),
      slice({
        number: "2",
        attempts: 2,
        duration: 300,
        cost_usd: 1,
        gateStatus: "passed",
      }),
      slice({
        number: "3",
        status: "failed",
        attempts: 1,
        duration: 200,
        cost_usd: 0.5,
        gateStatus: "failed",
        failedCommand: "npm test",
      }),
    ]);
    writeRun(project, "2026-12-02_run-b", [
      slice({
        number: "1",
        model: "model-b",
        worker: "claude",
        duration: 500,
        cost_usd: 4,
      }),
      slice({
        number: "2",
        model: "model-b",
        worker: "claude",
        status: "skipped",
        duration: 10,
        cost_usd: 0,
      }),
    ]);

    const scorecard = buildRunScorecard({ cwd: project });

    expect(scorecard.rows).toEqual([
      {
        model: "model-a",
        worker: "sdk",
        slicesAttempted: 3,
        accepted: 2,
        firstPass: 0.5,
        retriesPerAccepted: 0.5,
        gateFailRate: 0.5,
        costPerAccepted: 1,
        medianDurationMs: 200,
      },
      {
        model: "model-b",
        worker: "claude",
        slicesAttempted: 1,
        accepted: 1,
        firstPass: 1,
        retriesPerAccepted: 0,
        gateFailRate: 0,
        costPerAccepted: 4,
        medianDurationMs: 500,
      },
    ]);
  });

  it("does not count an accepted escalation as first-pass even when attempts is one", () => {
    const project = makeProject();
    writeRun(project, "2026-12-03_run-a", [
      slice({ routing: { source: "escalation" }, escalatedModel: "model-a" }),
    ]);

    expect(buildRunScorecard({ cwd: project }).rows[0]).toMatchObject({
      accepted: 1,
      firstPass: 0,
    });
  });

  it("scans only the newest requested runs", () => {
    const project = makeProject();
    writeRun(project, "2026-12-01_run-a", [slice({ model: "old-model" })]);
    writeRun(project, "2026-12-02_run-b", [slice({ model: "new-model-1" })]);
    writeRun(project, "2026-12-03_run-c", [slice({ model: "new-model-2" })]);

    const scorecard = buildRunScorecard({ cwd: project, maxRuns: 2 });

    expect(scorecard.runsScanned).toBe(2);
    expect(scorecard.rows.map((row) => row.model)).toEqual([
      "new-model-1",
      "new-model-2",
    ]);
  });

  it("sorts deterministically and truncates at ten rows", () => {
    const project = makeProject();
    const slices = Array.from({ length: 12 }, (_, index) => slice({
      number: String(index + 1),
      model: `model-${String(11 - index).padStart(2, "0")}`,
    }));
    writeRun(project, "2026-12-04_run-a", slices);

    const first = buildRunScorecard({ cwd: project });
    const second = buildRunScorecard({ cwd: project });

    expect(first).toEqual(second);
    expect(first.totalRows).toBe(12);
    expect(first.rows).toHaveLength(10);
    expect(first.truncated).toBe(true);
    expect(first.rows[0].model).toBe("model-00");
    expect(first.rows[9].model).toBe("model-09");
    expect(first.message).toMatch(/truncated|10 of 12/i);
  });
});

describe("forge_cost_report scorecard integration", () => {
  it("adds the scorecard even when cost-history.json is empty or absent", async () => {
    const project = makeProject();
    writeRun(project, "2026-12-05_run-a", [slice()]);

    const response = await _callToolHandler_005_forge_cost_report(
      { params: { name: "forge_cost_report" } },
      { path: project, runs: 1 },
    );

    expect(response.isError).toBeFalsy();
    const report = JSON.parse(response.content[0].text);
    expect(report.message).toMatch(/no cost history/i);
    expect(report.scorecard).toMatchObject({
      runsScanned: 1,
      totalRows: 1,
      truncated: false,
    });
    expect(report.scorecard.rows[0]).toMatchObject({
      model: "model-a",
      accepted: 1,
    });
  });

  it("rejects an invalid scorecard run window at the MCP boundary", async () => {
    const response = await _callToolHandler_005_forge_cost_report(
      { params: { name: "forge_cost_report" } },
      { path: makeProject(), runs: 0 },
    );

    expect(response.isError).toBe(true);
    expect(response.content[0].text).toMatch(/runs must be an integer from 1 to 100/i);
  });
});

describe("cost CLI and generated surface contract", () => {
  it("registers pforge cost and --scorecard in the CLI schema", () => {
    expect(CLI_SCHEMA.commands.cost).toMatchObject({
      args: [],
    });
    expect(CLI_SCHEMA.commands.cost.flags).toHaveProperty("--scorecard");
  });

  it.each(["pforge.ps1", "pforge.sh"])("%s dispatches the cost command and --scorecard", (file) => {
    const source = readFileSync(join(REPO_ROOT, file), "utf8");
    expect(source).toMatch(/cost/);
    expect(source).toContain("--scorecard");
  });

  it.skipIf(!BASH || !HAS_PWSH)("PowerShell and Bash emit the same scorecard JSON", () => {
    const powerShell = spawnSync("pwsh", [
      "-NoProfile",
      "-File",
      join(REPO_ROOT, "pforge.ps1"),
      "cost",
      "--scorecard",
      "--runs",
      "5",
    ], {
      cwd: join(REPO_ROOT, "pforge-mcp"),
      encoding: "utf8",
      timeout: 60_000,
    });
    const bash = spawnSync(BASH, [
      join(REPO_ROOT, "pforge.sh"),
      "cost",
      "--scorecard",
      "--runs",
      "5",
    ], {
      cwd: join(REPO_ROOT, "pforge-mcp"),
      encoding: "utf8",
      timeout: 60_000,
    });

    expect(powerShell.status, powerShell.stderr).toBe(0);
    expect(bash.status, bash.stderr).toBe(0);
    expect(JSON.parse(bash.stdout)).toEqual(JSON.parse(powerShell.stdout));
  }, 70_000);

  it("documents the scorecard in forge_cost_report metadata", () => {
    const output = TOOL_METADATA.forge_cost_report.example.output;
    expect(output.scorecard).toMatchObject({
      runsScanned: 20,
      rows: expect.any(Array),
      totalRows: expect.any(Number),
      truncated: false,
      message: expect.any(String),
    });
  });
});
