import { afterEach, describe, expect, it } from "vitest";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

import { CLI_SCHEMA } from "../capabilities/schemas.mjs";
import {
  EVAL_CONTENT_MAX_CHARS,
  exportFoundryEvaluation,
  extractLastAttemptStdout,
} from "../eval-export.mjs";

const projects = [];

afterEach(() => {
  for (const project of projects.splice(0)) {
    rmSync(project, { recursive: true, force: true });
  }
});

function project() {
  const root = mkdtempSync(join(tmpdir(), "pf-eval-export-"));
  projects.push(root);
  mkdirSync(join(root, "docs", "plans"), { recursive: true });
  mkdirSync(join(root, ".forge", "runs"), { recursive: true });
  return root;
}

function writePlan(root, title = "Evaluation plan") {
  const relative = join("docs", "plans", "Phase-EVAL-PLAN.md");
  const path = join(root, relative);
  writeFileSync(path, [
    `# ${title}`,
    "",
    "### Slice 1 — Build the adapter [sequential]",
    "",
    "1. Build the adapter service.",
    "2. Add focused regression coverage.",
    "",
    "### Slice 2 — Verify the failure path [sequential]",
    "",
    "1. Exercise the failure path.",
    "",
  ].join("\n"), "utf8");
  return relative;
}

function slice(overrides = {}) {
  return {
    number: "1",
    title: "Build the adapter",
    status: "passed",
    model: "gpt-eval",
    attempts: 1,
    cost_usd: 0.42,
    duration: 3210,
    gateStatus: "passed",
    scopeViolations: [],
    tokens: {
      codeChanges: {
        filesChanged: 3,
      },
    },
    routing: {
      source: "default",
    },
    ...overrides,
  };
}

function writeRun(root, {
  runId = "2026-12-08_eval-run",
  plan = writePlan(root),
  slices = [slice()],
  logs = {},
} = {}) {
  const runDir = join(root, ".forge", "runs", runId);
  mkdirSync(runDir, { recursive: true });
  writeFileSync(join(runDir, "run.json"), JSON.stringify({ plan }), "utf8");
  writeFileSync(
    join(runDir, "summary.json"),
    JSON.stringify({ sliceResults: slices }),
    "utf8",
  );
  for (const current of slices) {
    writeFileSync(
      join(runDir, `slice-${current.number}.json`),
      JSON.stringify(current),
      "utf8",
    );
  }
  for (const [sliceId, content] of Object.entries(logs)) {
    writeFileSync(join(runDir, `slice-${sliceId}-log.txt`), content, "utf8");
  }
  return { runId, runDir };
}

function retryLog({ first, last, secret = "" }) {
  return [
    "=== Slice 1: Build the adapter ===",
    "=== STDOUT ===",
    first,
    "=== STDERR ===",
    "",
    "=== RETRY ATTEMPT 2 ===",
    "=== Slice 1: Build the adapter ===",
    "=== STDOUT ===",
    `${last}${secret}`,
    "=== STDERR ===",
    "(empty)",
  ].join("\n");
}

describe("Foundry evaluation export", () => {
  it("exports metadata-only rows by default with the documented schema", () => {
    const root = project();
    const written = writeRun(root);

    const result = exportFoundryEvaluation({
      cwd: root,
      run: written.runId,
    });

    expect(result.ok).toBe(true);
    expect(result.rows).toEqual([{
      run_id: written.runId,
      slice: "1",
      model: "gpt-eval",
      gate_passed: true,
      retries: 0,
      cost_usd: 0.42,
      duration_ms: 3210,
      scope_violations: [],
      files_changed: 3,
      routing_source: "default",
    }]);
    expect(result.rows[0]).not.toHaveProperty("query");
    expect(result.rows[0]).not.toHaveProperty("response");
    expect(result.message).toMatch(/metadata only|quality evaluator/i);
  });

  it("adds plan-sourced query and the last attempt stdout with --include-content", () => {
    const root = project();
    const secret = "ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn";
    const written = writeRun(root, {
      logs: {
        1: retryLog({
          first: "first attempt output that must not be exported",
          last: `final response with token ${secret}`,
        }),
      },
      slices: [slice({ attempts: 2 })],
    });

    const result = exportFoundryEvaluation({
      cwd: root,
      run: written.runId,
      includeContent: true,
    });

    expect(result.rows[0]).toMatchObject({
      query_source: "plan",
      retries: 1,
    });
    expect(result.rows[0].query).toContain("Build the adapter");
    expect(result.rows[0].query).toContain("Build the adapter service.");
    expect(result.rows[0].response).toContain("final response");
    expect(result.rows[0].response).not.toContain("first attempt");
    expect(result.rows[0].response).not.toContain(secret);
    expect(result.rows[0].response).toContain("[REDACTED]");
  });

  it("truncates query and response before they leave the exporter", () => {
    const root = project();
    const longTask = "x".repeat(EVAL_CONTENT_MAX_CHARS + 250);
    const relative = join("docs", "plans", "Phase-EVAL-LONG-PLAN.md");
    writeFileSync(join(root, relative), [
      "# Long plan",
      "",
      "### Slice 1 — Long content [sequential]",
      "",
      `1. ${longTask}`,
    ].join("\n"), "utf8");
    const written = writeRun(root, {
      plan: relative,
      logs: {
        1: [
          "=== STDOUT ===",
          "y".repeat(EVAL_CONTENT_MAX_CHARS + 250),
          "=== STDERR ===",
        ].join("\n"),
      },
    });

    const result = exportFoundryEvaluation({
      cwd: root,
      run: written.runId,
      includeContent: true,
    });

    expect(result.rows[0].query.length).toBeLessThanOrEqual(EVAL_CONTENT_MAX_CHARS);
    expect(result.rows[0].response.length).toBeLessThanOrEqual(EVAL_CONTENT_MAX_CHARS);
    expect(result.rows[0].query).toContain("[TRUNCATED]");
    expect(result.rows[0].response).toContain("[TRUNCATED]");
  });

  it("writes JSONL to an explicit workspace output path", () => {
    const root = project();
    const written = writeRun(root);

    const result = exportFoundryEvaluation({
      cwd: root,
      run: written.runId,
      out: join(".forge", "evals", "latest.jsonl"),
    });

    expect(result.outputPath).toBe(resolve(root, ".forge", "evals", "latest.jsonl"));
    const lines = readFileSync(result.outputPath, "utf8").trim().split(/\r?\n/);
    expect(lines).toHaveLength(1);
    expect(JSON.parse(lines[0])).toEqual(result.rows[0]);
  });

  it("resolves latest to the newest run directory with a run.json", () => {
    const root = project();
    writeRun(root, {
      runId: "2026-12-01_old",
      slices: [slice({ model: "old-model" })],
    });
    writeRun(root, {
      runId: "2026-12-02_new",
      slices: [slice({ model: "new-model" })],
    });

    const result = exportFoundryEvaluation({ cwd: root, run: "latest" });
    expect(result.runId).toBe("2026-12-02_new");
    expect(result.rows[0].model).toBe("new-model");
  });

  it("returns an explicit empty-run message", () => {
    const root = project();
    const run = writeRun(root, {
      slices: [],
    });

    const result = exportFoundryEvaluation({ cwd: root, run: run.runId });
    expect(result.ok).toBe(true);
    expect(result.rows).toEqual([]);
    expect(result.jsonl).toBe("");
    expect(result.message).toMatch(/no slices|empty/i);
  });

  it("rejects unsupported formats and paths outside the workspace", () => {
    const root = project();
    const run = writeRun(root);

    expect(() => exportFoundryEvaluation({
      cwd: root,
      run: run.runId,
      format: "csv",
    })).toThrow(/foundry-jsonl/i);
    expect(() => exportFoundryEvaluation({
      cwd: root,
      run: run.runId,
      out: "../outside.jsonl",
    })).toThrow(/workspace/i);
  });

  it("does not echo malformed artifact content through parse errors", () => {
    const root = project();
    const { runDir } = writeRun(root);
    writeFileSync(
      join(runDir, "run.json"),
      '{"plan":"ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn"',
      "utf8",
    );

    let thrown;
    try {
      exportFoundryEvaluation({ cwd: root, run: "2026-12-08_eval-run" });
    } catch (error) {
      thrown = error;
    }
    expect(thrown).toBeDefined();
    expect(thrown.message).not.toContain("ghp_");
  });
});

describe("extractLastAttemptStdout", () => {
  it("extracts only the final STDOUT section after a retry", () => {
    const log = retryLog({ first: "first", last: "last" });
    expect(extractLastAttemptStdout(log)).toBe("last");
  });

  it("returns an empty string when no stdout marker exists", () => {
    expect(extractLastAttemptStdout("worker log without sections")).toBe("");
  });
});

describe("evaluation CLI schema contract", () => {
  it("registers eval export with content disabled by default", () => {
    expect(CLI_SCHEMA.commands.eval).toMatchObject({
      subcommands: {
        export: {
          flags: {
            "--include-content": expect.any(Object),
          },
        },
      },
    });
    expect(CLI_SCHEMA.commands.eval.subcommands.export.flags["--include-content"].default)
      .toBe(false);
  });
});
