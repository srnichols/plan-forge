import { afterEach, describe, expect, it, vi } from "vitest";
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
import {
  migrateHookConfigFiles,
  planHookConfigMigration,
} from "../migrate-forge-config.mjs";
import {
  preCommitHookStatus,
  hookStatus,
} from "../hook-status.mjs";
import { loadChainConfig } from "../../.github/hooks/PreCommit.mjs";

const MIGRATOR = resolve(import.meta.dirname, "..", "migrate-forge-config.mjs");
const dirs = [];

afterEach(() => {
  vi.restoreAllMocks();
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

function project() {
  const dir = mkdtempSync(join(tmpdir(), "pf-hook-migrate-"));
  dirs.push(dir);
  mkdirSync(join(dir, ".github", "hooks", "plan-forge"), { recursive: true });
  return dir;
}

function writeJson(path, value) {
  mkdirSync(resolve(path, ".."), { recursive: true });
  writeFileSync(path, `${JSON.stringify(value, null, 2)}\n`);
}

const legacyChain = [
  { name: "master-reject", type: "builtin", always: true },
  { name: "project-policy", type: "command", command: "node project-policy.mjs", timeout: 12 },
];
const releaseChain = [
  { name: "master-reject", type: "builtin" },
  { name: "diff-classify", type: "command", command: "bash check-diff-classify.sh" },
];

describe("planHookConfigMigration", () => {
  it("adds version 1 and extracts a legacy chain without losing user entries", () => {
    const legacy = {
      customRoot: { keep: true },
      hooks: {
        SessionStart: [{ type: "command", command: "session" }],
        preCommit: { chain: legacyChain, customOption: "keep" },
      },
    };
    const result = planHookConfigMigration({
      config: legacy,
      precommit: { chain: releaseChain, releaseOption: true },
    });

    expect(result.config.version).toBe(1);
    expect(result.config.customRoot).toEqual({ keep: true });
    expect(result.config.hooks.SessionStart).toEqual(legacy.hooks.SessionStart);
    expect(result.config.hooks).not.toHaveProperty("preCommit");
    expect(result.precommit.chain.map((entry) => entry.name)).toEqual([
      "master-reject",
      "project-policy",
      "diff-classify",
    ]);
    expect(result.precommit.chain[0]).toEqual(legacyChain[0]);
    expect(result.precommit.customOption).toBe("keep");
    expect(result.precommit.releaseOption).toBe(true);
    expect(result.changes).not.toHaveLength(0);
  });

  it("is idempotent when the migrated files are already current", () => {
    const current = {
      version: 1,
      hooks: { SessionStart: [{ type: "command", command: "session" }] },
    };
    const precommit = { chain: releaseChain };
    const result = planHookConfigMigration({ config: current, precommit });
    expect(result.configChanged).toBe(false);
    expect(result.precommitChanged).toBe(false);
    expect(result.changes).toEqual([]);
  });
});

describe("migrateHookConfigFiles", () => {
  it("migrates old-to-new files, reports paths, and is byte-stable on a second run", () => {
    const dir = project();
    const configPath = join(dir, ".github", "hooks", "plan-forge.json");
    const precommitPath = join(dir, ".github", "hooks", "plan-forge", "precommit.json");
    writeJson(configPath, {
      hooks: {
        SessionStart: [{ type: "command", command: "session" }],
        preCommit: { chain: legacyChain },
      },
    });
    writeJson(precommitPath, { chain: releaseChain });

    const first = migrateHookConfigFiles({ projectRoot: dir });
    expect(first.changed.sort()).toEqual([
      ".github/hooks/plan-forge.json",
      ".github/hooks/plan-forge/precommit.json",
    ]);
    expect(JSON.parse(readFileSync(configPath, "utf8"))).toMatchObject({ version: 1 });
    expect(JSON.parse(readFileSync(configPath, "utf8")).hooks).not.toHaveProperty("preCommit");
    expect(JSON.parse(readFileSync(precommitPath, "utf8")).chain.map((entry) => entry.name))
      .toEqual(["master-reject", "project-policy", "diff-classify"]);

    const configAfter = readFileSync(configPath, "utf8");
    const precommitAfter = readFileSync(precommitPath, "utf8");
    expect(migrateHookConfigFiles({ projectRoot: dir })).toEqual({ changed: [], warnings: [] });
    expect(readFileSync(configPath, "utf8")).toBe(configAfter);
    expect(readFileSync(precommitPath, "utf8")).toBe(precommitAfter);
  });

  it("runs through the shared post-update migrator CLI", () => {
    const dir = project();
    writeFileSync(join(dir, ".forge.json"), JSON.stringify({
      modelRouting: { default: "auto" },
      hooks: {},
    }));
    const configPath = join(dir, ".github", "hooks", "plan-forge.json");
    writeJson(configPath, {
      hooks: {
        Stop: [{ type: "command", command: "stop" }],
        preCommit: { chain: legacyChain },
      },
    });

    const result = spawnSync(process.execPath, [MIGRATOR, "--project", dir], {
      encoding: "utf8",
      timeout: 30_000,
    });
    expect(result.status, result.stderr).toBe(0);
    expect(JSON.parse(readFileSync(configPath, "utf8")).version).toBe(1);
    expect(existsSync(join(dir, ".github", "hooks", "plan-forge", "precommit.json"))).toBe(true);
  });
});

describe("PreCommit chain resolution", () => {
  it("reads the new file first and falls back to the legacy config with one warning", () => {
    const dir = project();
    const hookDir = join(dir, ".github", "hooks");
    writeJson(join(hookDir, "plan-forge.json"), {
      hooks: { preCommit: { chain: legacyChain } },
    });
    const warning = vi.spyOn(process.stderr, "write").mockImplementation(() => true);

    expect(loadChainConfig({ hookDir }).map((entry) => entry.name)).toEqual([
      "master-reject",
      "project-policy",
    ]);
    expect(warning).toHaveBeenCalledTimes(1);
    expect(String(warning.mock.calls[0][0])).toMatch(/deprecated/i);
    expect(loadChainConfig({ hookDir })).toEqual(legacyChain);
    expect(warning).toHaveBeenCalledTimes(1);

    writeJson(join(hookDir, "plan-forge", "precommit.json"), { chain: releaseChain });
    expect(loadChainConfig({ hookDir })).toEqual(releaseChain);
  });
});

describe("hook status after the move", () => {
  it("recognizes PascalCase and camelCase events plus the separate PreCommit chain", () => {
    const dir = project();
    const hooksDir = join(dir, ".github", "hooks");
    writeJson(join(hooksDir, "plan-forge.json"), {
      version: 1,
      hooks: {
        SessionStart: [{}],
        preToolUse: [{}],
        postToolUse: false,
        Stop: [{}],
      },
    });
    writeJson(join(hooksDir, "plan-forge", "precommit.json"), { chain: releaseChain });

    const status = hookStatus(dir);
    expect(status.find((row) => row.hook === "SessionStart").sources)
      .toContain("hooks/plan-forge.json");
    expect(status.find((row) => row.hook === "PreToolUse").sources)
      .toContain("hooks/plan-forge.json");
    expect(status.find((row) => row.hook === "Stop").sources)
      .toContain("hooks/plan-forge.json");
    expect(preCommitHookStatus(dir)).toEqual({
      hook: "PreCommit",
      sources: ["hooks/plan-forge/precommit.json"],
    });
  });
});
