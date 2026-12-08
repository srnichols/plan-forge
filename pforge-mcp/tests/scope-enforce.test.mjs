import { afterEach, describe, expect, it } from "vitest";
import { execFileSync } from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import {
  classifyScopeChanges,
  evaluateScopeEnforcement,
} from "../orchestrator/scope-match.mjs";
import { loadScopeConfig } from "../orchestrator/run-plan.mjs";
import { verifyScopeEnforcement } from "../orchestrator/git-safety.mjs";
import { CONFIG_SCHEMA } from "../capabilities/schemas.mjs";
import { SCOPE_VIOLATION_EVENT } from "../enums.mjs";
import { lintTaskFilesOutsideScope } from "../orchestrator/task-scope-lint.mjs";

const TEST_DIR = dirname(fileURLToPath(import.meta.url));
const EVENTS_DOC = readFileSync(join(TEST_DIR, "..", "EVENTS.md"), "utf8");
const FORGE_REF = readFileSync(
  join(TEST_DIR, "..", "..", "docs", "manual", "forge-json-reference.html"),
  "utf8",
);
const dirs = [];

afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

const MODES = ["off", "warn", "strict"];
const scope = ["src/**"];
const classify = ({
  mode = "warn",
  changed = ["src/a.mjs"],
  declared = scope,
  allowExtra = [],
  forbidden = [],
} = {}) => evaluateScopeEnforcement({
  changed,
  scope: declared,
  allowExtra,
  forbidden,
  mode,
});

describe("classifyScopeChanges", () => {
  it("normalizes Windows paths and partitions scope, extra, and forbidden hits", () => {
    expect(classifyScopeChanges({
      changed: [
        "src\\a.mjs",
        "docs\\guide.md",
        "package-lock.json",
        "config\\secrets.json",
      ],
      scope: ["src/**"],
      allowExtra: ["**/package-lock.json"],
      forbidden: ["config/secrets.json"],
    })).toEqual({
      inScope: ["src/a.mjs", "package-lock.json"],
      outOfScope: ["docs/guide.md", "config/secrets.json"],
      forbiddenHits: ["config/secrets.json"],
    });
  });

  it("treats a slice without declared scope as accepting ordinary changes", () => {
    expect(classifyScopeChanges({
      changed: ["docs/readme.md"],
      scope: [],
      forbidden: [],
    })).toEqual({
      inScope: ["docs/readme.md"],
      outOfScope: [],
      forbiddenHits: [],
    });
  });
});

describe("scope enforcement modes", () => {
  it.each(MODES)("%s passes when every changed file is in scope", (mode) => {
    expect(classify({ mode })).toMatchObject({
      shouldFail: false,
      reportViolations: [],
      reason: null,
    });
  });

  it.each(MODES)("%s accepts an in-scope file plus an allowExtra file", (mode) => {
    expect(classify({
      mode,
      changed: ["src/a.mjs", "package-lock.json"],
      allowExtra: ["**/package-lock.json"],
    })).toMatchObject({
      shouldFail: false,
      reportViolations: [],
      reason: null,
    });
  });

  it.each([
    ["off", false, []],
    ["warn", false, ["docs/guide.md"]],
    ["strict", true, ["docs/guide.md"]],
  ])("%s handles a mixed-scope diff", (mode, shouldFail, violations) => {
    expect(classify({
      mode,
      changed: ["src/a.mjs", "docs/guide.md"],
    })).toMatchObject({
      shouldFail,
      reportViolations: violations,
      reason: shouldFail ? "scope-violation" : null,
    });
  });

  it.each([
    ["off", []],
    ["warn", ["docs/guide.md", "README.md"]],
    ["strict", ["docs/guide.md", "README.md"]],
  ])("%s preserves legacy all-out-of-scope failure", (mode, violations) => {
    const result = classify({
      mode,
      changed: ["docs/guide.md", "README.md"],
    });
    expect(result.shouldFail).toBe(true);
    expect(result.reportViolations).toEqual(violations);
    expect(result.reason).toBe(mode === "strict" ? "scope-violation" : "scope-escape");
  });

  it.each(MODES)("%s fails a forbidden hit", (mode) => {
    const result = classify({
      mode,
      changed: ["src/secrets.json"],
      forbidden: ["src/secrets.json"],
    });
    expect(result.shouldFail).toBe(true);
    expect(result.reason).toBe("forbidden-path");
    expect(result.forbiddenHits).toEqual(["src/secrets.json"]);
  });

  it.each(MODES)("%s never fails an ordinary change in an unscoped slice", (mode) => {
    expect(classify({
      mode,
      declared: [],
      changed: ["docs/readme.md"],
    })).toMatchObject({
      shouldFail: false,
      reportViolations: [],
      reason: null,
    });
  });

  it("keeps parallel slices scoped to their own file sets", () => {
    const first = classify({ changed: ["src/api.mjs"], declared: ["src/api.mjs"] });
    const second = classify({ changed: ["src/api.mjs"], declared: ["src/web.mjs"] });
    expect(first.shouldFail).toBe(false);
    expect(second.shouldFail).toBe(true);
  });
});

describe("scope policy contracts", () => {
  it("loads warn plus the default lockfile allowlist, and honors overrides", () => {
    const missing = join(tmpdir(), `pf-scope-missing-${process.pid}`);
    expect(loadScopeConfig(missing)).toEqual({
      enforce: "warn",
      allowExtra: ["**/package-lock.json", "**/pnpm-lock.yaml", "**/yarn.lock"],
    });
    const dir = mkdtempSync(join(tmpdir(), "pf-scope-config-"));
    dirs.push(dir);
    writeFileSync(join(dir, ".forge.json"), JSON.stringify({
      scope: {
        enforce: "strict",
        allowExtra: ["generated/**"],
      },
    }));
    expect(loadScopeConfig(dir)).toEqual({
      enforce: "strict",
      allowExtra: ["generated/**"],
    });
  });

  it("classifies committed, modified, and untracked git changes", () => {
    const dir = mkdtempSync(join(tmpdir(), "pf-scope-git-"));
    dirs.push(dir);
    execFileSync("git", ["init", "-q"], { cwd: dir });
    execFileSync("git", ["config", "user.email", "scope@example.invalid"], { cwd: dir });
    execFileSync("git", ["config", "user.name", "Scope Test"], { cwd: dir });
    mkdirSync(join(dir, "src"), { recursive: true });
    writeFileSync(join(dir, "src", "app.mjs"), "base\n");
    execFileSync("git", ["add", "-A"], { cwd: dir });
    execFileSync("git", ["commit", "-q", "-m", "base"], { cwd: dir });
    const startSha = execFileSync("git", ["rev-parse", "HEAD"], {
      cwd: dir,
      encoding: "utf8",
    }).trim();

    writeFileSync(join(dir, "src", "app.mjs"), "changed\n");
    writeFileSync(join(dir, "src", "new.mjs"), "new\n");
    execFileSync("git", ["add", "src/new.mjs"], { cwd: dir });
    mkdirSync(join(dir, "docs"), { recursive: true });
    writeFileSync(join(dir, "docs", "note.md"), "out\n");

    const result = verifyScopeEnforcement({
      slice: { scope: ["src/**"] },
      cwd: dir,
      startSha,
      mode: "strict",
    });
    expect(result.applicable).toBe(true);
    expect(result.inScope).toEqual(expect.arrayContaining(["src/app.mjs", "src/new.mjs"]));
    expect(result.outOfScope).toContain("docs/note.md");
    expect(result.shouldFail).toBe(true);
  });

  it("registers the schema and event contract", () => {
    expect(CONFIG_SCHEMA.properties.scope.properties.enforce).toMatchObject({
      enum: ["off", "warn", "strict"],
      default: "warn",
    });
    expect(CONFIG_SCHEMA.properties.scope.properties.allowExtra.default).toEqual([
      "**/package-lock.json",
      "**/pnpm-lock.yaml",
      "**/yarn.lock",
    ]);
    expect(SCOPE_VIOLATION_EVENT).toBe("scope-violation");
    expect(EVENTS_DOC).toContain("### `scope-violation`");
    expect(FORGE_REF).toContain("scope.enforce");
    expect(FORGE_REF).toContain("scope.allowExtra");
  });

  it("states that enforcement records or fails, but never auto-reverts", () => {
    const [warning] = lintTaskFilesOutsideScope({
      slices: [{
        number: "1",
        title: "Docs",
        tasks: ["Update `docs/guide.md`."],
        scope: ["src/app.mjs"],
      }],
    });
    expect(warning.message).toMatch(/scope\.enforce/i);
    expect(warning.message).toMatch(/never auto-revert|does not auto-revert/i);
  });
});
