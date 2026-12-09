import { afterEach, describe, expect, it } from "vitest";
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const repoRoot = resolve(fileURLToPath(new URL("../..", import.meta.url)));
const duplicateAudit = join(repoRoot, "scripts", "audit", "changelog-duplicate-versions.mjs");
const manualLinkAudit = join(repoRoot, "scripts", "check-manual-links.mjs");
const tempRoots = [];

function makeTempRoot() {
  const root = mkdtempSync(join(tmpdir(), "pforge-docs-hygiene-"));
  tempRoots.push(root);
  return root;
}

function runNode(script, args) {
  const result = spawnSync(process.execPath, [script, ...args], {
    cwd: repoRoot,
    encoding: "utf8",
    timeout: 30_000,
  });
  return {
    ...result,
    output: `${result.stdout ?? ""}\n${result.stderr ?? ""}`,
  };
}

afterEach(() => {
  for (const root of tempRoots.splice(0)) {
    rmSync(root, { recursive: true, force: true });
  }
});

describe("documentation hygiene guards", () => {
  it("accepts the committed duplicate-version baseline", () => {
    const result = runNode(duplicateAudit, ["--root", repoRoot]);
    expect(result.status, result.output).toBe(0);
    expect(result.output).toContain("No new duplicate CHANGELOG version headings.");
  });

  it("fails on a CHANGELOG duplicate outside the committed baseline", () => {
    const root = makeTempRoot();
    const fixture = join(root, "CHANGELOG.md");
    const changelog = readFileSync(join(repoRoot, "CHANGELOG.md"), "utf8");
    writeFileSync(fixture, `${changelog}\n## [9.9.9] — 2099-01-01\n\n## [9.9.9] — 2099-01-02\n`);

    const result = runNode(duplicateAudit, ["--changelog", fixture]);

    expect(result.status, result.output).not.toBe(0);
    expect(result.output).toContain("9.9.9");
  });

  it("accepts the current manual links against the reasoned baseline", () => {
    const result = runNode(manualLinkAudit, ["--root", repoRoot]);
    expect(result.status, result.output).toBe(0);
    expect(result.output).toContain("No broken internal links found.");
  });

  it("fails on a manual link outside the committed baseline", () => {
    const root = makeTempRoot();
    const manualDir = join(root, "docs", "manual");
    mkdirSync(manualDir, { recursive: true });
    writeFileSync(join(root, ".check-manual-links-baseline.json"), "[]\n");
    writeFileSync(join(manualDir, "index.html"), '<a href="missing.html">Missing</a>\n');

    const result = runNode(manualLinkAudit, ["--root", root]);

    expect(result.status, result.output).not.toBe(0);
    expect(result.output).toContain("missing.html");
  });

  it("fails on an extra occurrence of a baselined manual link", () => {
    const root = makeTempRoot();
    const manualDir = join(root, "docs", "manual");
    mkdirSync(manualDir, { recursive: true });
    const finding = 'index.html: broken link "missing.html" (file not found: docs/manual/missing.html)';
    writeFileSync(
      join(root, ".check-manual-links-baseline.json"),
      `${JSON.stringify([{ finding, reason: "Known first occurrence." }], null, 2)}\n`,
    );
    writeFileSync(
      join(manualDir, "index.html"),
      '<a href="missing.html">First</a>\n<a href="missing.html">Second</a>\n',
    );

    const result = runNode(manualLinkAudit, ["--root", root]);

    expect(result.status, result.output).not.toBe(0);
    expect(result.output).toContain(finding);
  });
});
