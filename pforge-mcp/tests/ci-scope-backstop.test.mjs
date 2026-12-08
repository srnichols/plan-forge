import { afterEach, describe, expect, it } from "vitest";
import { execFileSync, spawnSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { computeLockHash } from "../orchestrator/plan-parser.mjs";

const REPO_ROOT = resolve(import.meta.dirname, "..", "..");
const ACTION = join(REPO_ROOT, "action.yml");
const SCRIPT = join(REPO_ROOT, "scripts", "validate-action.sh");
const isWin = process.platform === "win32";
const BASH = isWin
  ? ["C:\\Program Files\\Git\\bin\\bash.exe", "C:\\Program Files (x86)\\Git\\bin\\bash.exe"]
    .find((path) => existsSync(path))
  : "bash";
const dirs = [];

afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

function write(project, relative, content) {
  const path = join(project, relative);
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, content);
}

function planText({ scope = "src/**" } = {}) {
  const content = [
    "---",
    "lockHash: PLACEHOLDER",
    "---",
    "",
    "# Phase CI Fixture",
    "",
    "## Scope Contract",
    "",
    "### In Scope",
    `- Changes under \`${scope}\``,
    "",
    "### Out of Scope",
    "- Documentation-only changes",
    "",
    "### Forbidden Actions",
    "- Do not edit `secrets/**`",
    "",
    "## Execution Slices",
    "",
    `### Slice 1: Work [scope: ${scope}]`,
    "",
    "1. Implement the scoped change.",
    "",
    "**Validation Gate**:",
    "```bash",
    "node -e 'process.exit(0)'",
    "```",
    "",
  ].join("\n");
  const hash = computeLockHash(content);
  return content.replace("lockHash: PLACEHOLDER", `lockHash: ${hash}`);
}

function git(project, ...args) {
  return execFileSync("git", args, {
    cwd: project,
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  }).trim();
}

function seed({ mode = "strict" } = {}) {
  const project = mkdtempSync(join(tmpdir(), "pf-ci-scope-"));
  dirs.push(project);
  git(project, "init", "-q");
  git(project, "config", "user.email", "ci-scope@example.invalid");
  git(project, "config", "user.name", "CI Scope");
  write(project, ".forge.json", JSON.stringify({
    projectName: "scope-fixture",
    preset: "custom",
    scope: { enforce: mode, allowExtra: ["**/package-lock.json"] },
  }, null, 2));
  write(project, ".github/copilot-instructions.md", "# Fixture\n\nNo placeholders.\n");
  write(project, ".github/instructions/architecture-principles.instructions.md", "architecture\n");
  write(project, ".github/instructions/git-workflow.instructions.md", "git\n");
  write(project, ".github/instructions/testing.instructions.md", "tests\n");
  write(project, "docs/plans/DEPLOYMENT-ROADMAP.md", "# Roadmap\n");
  write(project, "docs/plans/Phase-CI-PLAN.md", planText());
  write(project, ".forge/active-plan", "docs/plans/Phase-CI-PLAN.md\n");
  git(project, "add", "-A");
  git(project, "commit", "-q", "-m", "base");
  return project;
}

function commitChange(project, files, message = "change") {
  for (const [path, content] of Object.entries(files)) write(project, path, content);
  git(project, "add", "-A");
  git(project, "commit", "-q", "-m", message);
}

function runAction(project, { scopeCheck = true, plan = "", extraEnv = {} } = {}) {
  const output = join(project, ".github-output.txt");
  const summary = join(project, ".github-step-summary.md");
  writeFileSync(output, "");
  writeFileSync(summary, "");
  const result = spawnSync(BASH, [SCRIPT.replace(/\\/g, "/")], {
    cwd: REPO_ROOT,
    encoding: "utf8",
    timeout: 60_000,
    env: {
      ...process.env,
      GITHUB_ACTION_PATH: REPO_ROOT.replace(/\\/g, "/"),
      GITHUB_OUTPUT: output,
      GITHUB_STEP_SUMMARY: summary,
      INPUT_PATH: project.replace(/\\/g, "/"),
      INPUT_FAIL_ON_WARNINGS: "false",
      INPUT_SWEEP: "false",
      INPUT_ANALYZE: "false",
      INPUT_SCOPE_CHECK: String(scopeCheck),
      INPUT_PLAN: plan,
      INPUT_BASE_REF: "HEAD^",
      ...extraEnv,
    },
  });
  return {
    ...result,
    text: `${result.stdout || ""}${result.stderr || ""}`,
    output: readFileSync(output, "utf8"),
    summary: readFileSync(summary, "utf8"),
  };
}

describe.skipIf(!BASH)("CI scope backstop action", () => {
  it("accepts a clean in-scope change and verifies lockHash", () => {
    const project = seed();
    commitChange(project, { "src/app.mjs": "export const value = 1;\n" });
    const result = runAction(project);
    expect(result.status, result.text).toBe(0);
    expect(result.text).toContain("Scope backstop passed");
    expect(result.summary).toContain("Plan Forge Scope Backstop");
    expect(result.summary).toContain("lockHash");
    expect(result.output).toMatch(/result=warn/);
  });

  it("fails a strict out-of-scope change and names the path", () => {
    const project = seed();
    commitChange(project, { "docs/extra.md": "out\n" });
    const result = runAction(project);
    expect(result.status, result.text).toBe(1);
    expect(result.text).toContain("Scope backstop failed");
    expect(result.text).toContain("docs/extra.md");
    expect(result.output).toMatch(/result=fail/);
  });

  it("warns without failing a mixed diff in warn mode", () => {
    const project = seed({ mode: "warn" });
    commitChange(project, {
      "src/app.mjs": "export const value = 1;\n",
      "docs/extra.md": "out\n",
    });
    const result = runAction(project);
    expect(result.status, result.text).toBe(0);
    expect(result.text).toContain("Scope backstop warning");
    expect(result.text).toContain("docs/extra.md");
    expect(result.output).toMatch(/result=warn/);
  });

  it("fails a forbidden-path hit even when it is inside plan scope", () => {
    const project = seed({ mode: "off" });
    write(project, "docs/plans/Phase-CI-PLAN.md", planText({ scope: "**" }));
    git(project, "add", "-A");
    git(project, "commit", "-q", "-m", "widen scope");
    commitChange(project, { "secrets/token.txt": "fixture\n" });
    const result = runAction(project);
    expect(result.status, result.text).toBe(1);
    expect(result.text).toContain("forbidden");
    expect(result.text).toContain("secrets/token.txt");
  });

  it("fails when the hardened plan lockHash drifts", () => {
    const project = seed();
    const planPath = join(project, "docs", "plans", "Phase-CI-PLAN.md");
    const drifted = readFileSync(planPath, "utf8").replaceAll("src/**", "src/app/**");
    commitChange(project, {
      "docs/plans/Phase-CI-PLAN.md": drifted,
    }, "drift plan");
    const result = runAction(project);
    expect(result.status, result.text).toBe(1);
    expect(result.text).toMatch(/lockHash/i);
    expect(result.summary).toContain("invalid");
  });

  it("is a complete no-op when scope-check is off", () => {
    const project = seed();
    commitChange(project, { "docs/extra.md": "out\n" });
    const result = runAction(project, { scopeCheck: false });
    expect(result.status, result.text).toBe(0);
    expect(result.text).not.toContain("Scope Backstop:");
    expect(result.summary).not.toContain("Plan Forge Scope Backstop");
  });
});

describe("action contract", () => {
  it("adds only backward-compatible opt-in inputs", () => {
    const action = readFileSync(ACTION, "utf8");
    expect(action).toContain("scope-check:");
    expect(action).toContain("base-ref:");
    expect(action).toContain("default: 'false'");
  });
});
