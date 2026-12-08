import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { spawnSync } from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import {
  EDIT_TOOLS,
  extractForbiddenPaths,
  matchesForbiddenPath,
  parseForbiddenRequest,
} from "../forbidden-matcher.mjs";

const REPO_ROOT = resolve(import.meta.dirname, "..", "..");
const FIXTURE_DIR = join(import.meta.dirname, "fixtures", "hooks");
const TEMPLATE_SCRIPTS = join(REPO_ROOT, "templates", ".github", "hooks", "scripts");
const PLAN_PATH = "docs/plans/Phase-FIXTURE-PLAN.md";
const PLAN_CONTENT = [
  "# Phase Fixture",
  "",
  "> **Status**: HARDENED",
  "",
  "## Scope Contract",
  "",
  "### Forbidden Actions",
  "",
  "- Do not modify `secret.txt`",
  "",
  "## Execution Slices",
].join("\n");

const fixtures = readdirSync(FIXTURE_DIR)
  .filter((name) => name.endsWith(".json"))
  .sort()
  .map((name) => JSON.parse(readFileSync(join(FIXTURE_DIR, name), "utf8")));

const GIT_BASH_CANDIDATES = [
  "C:\\Program Files\\Git\\bin\\bash.exe",
  "C:\\Program Files (x86)\\Git\\bin\\bash.exe",
];
const BASH = process.platform === "win32"
  ? GIT_BASH_CANDIDATES.find((candidate) => commandExists(candidate, ["--version"]))
  : commandExists("bash", ["--version"]) ? "bash" : null;
const POWERSHELL = commandExists("pwsh", ["-NoLogo", "-NoProfile", "-Command", "$PSVersionTable.PSVersion.Major"])
  ? "pwsh"
  : null;

function commandExists(command, args) {
  const result = spawnSync(command, args, { encoding: "utf8", timeout: 10_000 });
  return !result.error && result.status === 0;
}

function replaceCwdPlaceholder(value, cwd) {
  if (typeof value === "string") return value.replaceAll("{{CWD}}", cwd);
  if (Array.isArray(value)) return value.map((entry) => replaceCwdPlaceholder(entry, cwd));
  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, entry]) => [key, replaceCwdPlaceholder(entry, cwd)]),
    );
  }
  return value;
}

function fixtureInput(fixture, cwd) {
  const hydrated = replaceCwdPlaceholder(fixture, cwd);
  return hydrated.rawInput ?? JSON.stringify(hydrated.payload);
}

function expectedPaths(fixture, cwd) {
  return fixture.expected.filePaths.map((path) => resolve(cwd, path).replace(/\\/g, "/"));
}

function jsDecision(input) {
  const parsed = parseForbiddenRequest(input);
  if (!EDIT_TOOLS.has(parsed.toolName)) return "allow";
  const forbidden = extractForbiddenPaths(PLAN_CONTENT);
  return parsed.filePaths.some((path) => matchesForbiddenPath(path, forbidden).matched)
    ? "deny"
    : "allow";
}

function runScript(command, args, cwd, input) {
  return spawnSync(command, args, {
    cwd,
    input,
    encoding: "utf8",
    // 60s matches existing hook-launcher tests and tolerates slow Git Bash startup on Windows CI.
    timeout: 60_000,
  });
}

function parseHookOutput(result) {
  expect(result.error, result.error?.message).toBeUndefined();
  expect(result.status, result.stderr).toBe(0);
  return JSON.parse((result.stdout || "").trim());
}

let projectDir;

beforeAll(() => {
  projectDir = mkdtempSync(join(tmpdir(), "pforge-hook-dialects-"));
  mkdirSync(join(projectDir, "docs", "plans"), { recursive: true });
  mkdirSync(join(projectDir, ".forge"), { recursive: true });
  writeFileSync(join(projectDir, PLAN_PATH), PLAN_CONTENT);
  writeFileSync(join(projectDir, ".forge", "active-plan"), `${PLAN_PATH}\n`);
  const git = spawnSync("git", ["init", "-q"], { cwd: projectDir, encoding: "utf8" });
  expect(git.status, git.stderr).toBe(0);
});

afterAll(() => {
  rmSync(projectDir, { recursive: true, force: true });
});

describe.each(fixtures)("$name", (fixture) => {
  it("parses the Copilot dialect in the JS reference matcher", () => {
    const input = fixtureInput(fixture, projectDir);
    const parsed = parseForbiddenRequest(input);

    expect(parsed.toolName).toBe(fixture.expected.toolName);
    expect(parsed.filePaths.map((path) => path.replace(/\\/g, "/")))
      .toEqual(expectedPaths(fixture, projectDir));
    expect(parsed.filePath).toBe(parsed.filePaths[0] ?? "");
    expect(jsDecision(input)).toBe(fixture.expected.decision);
  });

  it.skipIf(!BASH)("matches the Bash hook contract", () => {
    const script = join(TEMPLATE_SCRIPTS, "check-forbidden.sh").replace(/\\/g, "/");
    const result = runScript(BASH, [script], projectDir, fixtureInput(fixture, projectDir));
    const output = parseHookOutput(result);

    if (fixture.expected.decision === "deny") {
      expect(output.permissionDecision).toBe("deny");
      expect(output.permissionDecisionReason).toMatch(/^BLOCKED:/);
      expect(output.hookSpecificOutput?.permissionDecision).toBe("deny");
    } else {
      expect(output).toEqual({});
    }
    if (fixture.expected.warning) expect(result.stderr).toMatch(/parse|malformed/i);
  });

  it.skipIf(!POWERSHELL)("matches the PowerShell hook contract", () => {
    const script = join(TEMPLATE_SCRIPTS, "check-forbidden.ps1");
    const result = runScript(
      POWERSHELL,
      ["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script],
      projectDir,
      fixtureInput(fixture, projectDir),
    );
    const output = parseHookOutput(result);

    if (fixture.expected.decision === "deny") {
      expect(output.permissionDecision).toBe("deny");
      expect(output.permissionDecisionReason).toMatch(/^BLOCKED:/);
      expect(output.hookSpecificOutput?.permissionDecision).toBe("deny");
    } else {
      expect(output).toEqual({});
    }
    if (fixture.expected.warning) expect(result.stderr).toMatch(/parse|malformed/i);
  });
});

if (!BASH) {
  console.info("Skipped Bash golden fixtures: Git Bash or Bash was not available.");
}
if (!POWERSHELL) {
  console.info("Skipped PowerShell golden fixtures: pwsh was not available.");
}
