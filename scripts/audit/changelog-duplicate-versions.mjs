#!/usr/bin/env node

import { existsSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const BASELINE_DUPLICATE_COUNTS = Object.freeze({
  "2.29.0": 2,
  "2.65.0": 2,
  "3.13.0": 2,
  "3.17.0": 2,
  "3.18.0": 2,
  "3.18.1": 2,
  "3.19.0": 2,
  "3.20.0": 2,
  "3.21.0": 2,
  "3.22.0": 2,
  "3.22.1": 2,
  "3.22.2": 2,
  "3.22.3": 2,
  "3.22.4": 2,
  "3.23.0": 2,
  "3.24.0": 2,
  "3.24.1": 2,
});

const auditDir = dirname(fileURLToPath(import.meta.url));
const defaultRoot = resolve(auditDir, "..", "..");
const args = process.argv.slice(2);

function optionValue(name) {
  const equalsArg = args.find((arg) => arg.startsWith(`${name}=`));
  if (equalsArg) return equalsArg.slice(name.length + 1);
  const index = args.indexOf(name);
  return index === -1 ? null : args[index + 1] ?? null;
}

function collectVersionHeadings(content) {
  const headings = new Map();
  const lines = content.split(/\r?\n/);
  for (let index = 0; index < lines.length; index += 1) {
    const match = lines[index].match(/^##\s+\[(\d+\.\d+\.\d+(?:-[^\]]+)?)\]/);
    if (!match) continue;
    const occurrences = headings.get(match[1]) ?? [];
    occurrences.push(index + 1);
    headings.set(match[1], occurrences);
  }
  return headings;
}

const root = resolve(optionValue("--root") ?? defaultRoot);
const changelogOption = optionValue("--changelog");
const changelogPath = changelogOption
  ? resolve(process.cwd(), changelogOption)
  : join(root, "CHANGELOG.md");

if (!existsSync(changelogPath)) {
  console.error(`CHANGELOG not found: ${changelogPath}`);
  process.exit(1);
}

const headings = collectVersionHeadings(readFileSync(changelogPath, "utf8"));
const duplicates = [...headings]
  .filter(([, lines]) => lines.length > 1)
  .map(([version, lines]) => ({ version, lines, count: lines.length }))
  .sort((left, right) => left.version.localeCompare(right.version, undefined, { numeric: true }));
const newDuplicates = duplicates.filter(({ version, count }) => {
  return count > (BASELINE_DUPLICATE_COUNTS[version] ?? 1);
});

console.log(`CHANGELOG duplicate audit: ${duplicates.length} version heading(s) occur more than once.`);
if (duplicates.length > 0) {
  const baselineCount = duplicates.length - newDuplicates.length;
  console.log(`  ${baselineCount} existing duplicate version(s) matched the committed baseline.`);
}

if (newDuplicates.length === 0) {
  console.log("No new duplicate CHANGELOG version headings.");
  process.exit(0);
}

console.error(`${newDuplicates.length} new duplicate CHANGELOG version heading(s) found:`);
for (const duplicate of newDuplicates) {
  console.error(`  - ${duplicate.version}: ${duplicate.count} headings on lines ${duplicate.lines.join(", ")}`);
}
process.exit(1);
