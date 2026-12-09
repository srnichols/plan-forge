#!/usr/bin/env node

import {
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  writeFileSync,
} from "node:fs";
import { dirname, isAbsolute, relative, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { parsePlan } from "./orchestrator/plan-parser.mjs";
import { redactText, redactValue } from "./redaction.mjs";

export const EVAL_CONTENT_MAX_CHARS = 16_000;
const EVAL_FORMAT = "foundry-jsonl";
const TRUNCATION_SUFFIX = "\n[TRUNCATED]";
const SLICE_FILE_PATTERN = /^slice-(.+)\.json$/;

function evalError(code, message) {
  const error = new Error(message);
  error.code = code;
  return error;
}

function parseJson(path) {
  try {
    return JSON.parse(readFileSync(path, "utf8"));
  } catch (error) {
    throw evalError(
      "EVAL_EXPORT_INVALID_JSON",
      `Unable to parse a required JSON artifact (${error.name || "JSON error"})`,
    );
  }
}

function workspacePath(cwd, target, label) {
  const root = resolve(cwd);
  const candidate = resolve(root, target);
  const relativePath = relative(root, candidate);
  if (
    relativePath === ".." ||
    relativePath.startsWith(`..${sep}`) ||
    isAbsolute(relativePath)
  ) {
    throw evalError(
      "EVAL_EXPORT_PATH_ESCAPE",
      `${label} must remain inside the workspace`,
    );
  }
  return candidate;
}

function runDirectories(cwd) {
  const runsDir = resolve(cwd, ".forge", "runs");
  if (!existsSync(runsDir)) return [];
  return readdirSync(runsDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => entry.name)
    .filter((name) => existsSync(resolve(runsDir, name, "run.json")))
    .sort((left, right) => left < right ? 1 : left > right ? -1 : 0);
}

function resolveRunDirectory(cwd, requestedRun) {
  const runNames = runDirectories(cwd);
  const requested = requestedRun || "latest";
  const runId = requested === "latest" ? runNames[0] : requested;
  if (!runId || !runNames.includes(runId)) {
    throw evalError(
      "EVAL_EXPORT_RUN_NOT_FOUND",
      requested === "latest"
        ? "No Plan Forge runs with run.json were found"
        : "The requested Plan Forge run was not found",
    );
  }
  return {
    runId,
    runDir: resolve(cwd, ".forge", "runs", runId),
  };
}

function sliceIdOrder(left, right) {
  const leftParts = String(left).split(".").map((part) => Number.parseInt(part, 10));
  const rightParts = String(right).split(".").map((part) => Number.parseInt(part, 10));
  const length = Math.max(leftParts.length, rightParts.length);
  for (let index = 0; index < length; index++) {
    const leftValue = leftParts[index] ?? 0;
    const rightValue = rightParts[index] ?? 0;
    if (leftValue !== rightValue) return leftValue - rightValue;
  }
  return String(left).localeCompare(String(right));
}

function sliceKey(slice, fallback) {
  return String(slice?.number ?? slice?.sliceId ?? fallback);
}

function mergeRunSlices(runDir) {
  const summaryPath = resolve(runDir, "summary.json");
  const summarySlices = existsSync(summaryPath)
    ? parseJson(summaryPath)?.sliceResults
    : [];
  const bySlice = new Map();
  if (Array.isArray(summarySlices)) {
    for (const slice of summarySlices) {
      if (!slice || typeof slice !== "object") continue;
      bySlice.set(sliceKey(slice, `summary-${bySlice.size}`), slice);
    }
  }
  for (const name of readdirSync(runDir)) {
    const match = name.match(SLICE_FILE_PATTERN);
    if (!match || match[1].endsWith("-quorum")) continue;
    const artifact = parseJson(resolve(runDir, name));
    const key = sliceKey(artifact, match[1]);
    bySlice.set(key, { ...(bySlice.get(key) || {}), ...artifact });
  }
  return [...bySlice.values()].sort((left, right) =>
    sliceIdOrder(sliceKey(left, ""), sliceKey(right, ""))
  );
}

function finiteNumber(value, fallback = null) {
  return typeof value === "number" && Number.isFinite(value) ? value : fallback;
}

function normalizeScopeViolations(value) {
  if (!Array.isArray(value)) return [];
  return value.filter((entry) => typeof entry === "string");
}

function finiteCandidate(values) {
  return values.find(
    (candidate) => typeof candidate === "number" && Number.isFinite(candidate),
  ) ?? null;
}

function absorbedFilesChanged(slice) {
  const commits = slice && slice.autoCommit && slice.autoCommit.absorbedCommits;
  if (!Array.isArray(commits)) return null;
  const withDiffstat = commits.find((entry) => entry && entry.diffstat);
  return withDiffstat?.diffstat?.filesChanged ?? null;
}

function tokenFilesChanged(slice) {
  return slice && slice.tokens && slice.tokens.codeChanges
    ? slice.tokens.codeChanges.filesChanged
    : null;
}

function autoCommitFilesChanged(slice) {
  return slice && slice.autoCommit && slice.autoCommit.codeChanges
    ? slice.autoCommit.codeChanges.filesChanged
    : null;
}

function filesChanged(slice) {
  return finiteCandidate([
    slice?.files_changed,
    slice?.filesChanged,
    tokenFilesChanged(slice),
    autoCommitFilesChanged(slice),
    absorbedFilesChanged(slice),
  ]);
}

function gatePassed(slice) {
  if (typeof slice?.gateStatus === "string") return slice.gateStatus === "passed";
  return slice?.status === "passed";
}

function attemptsForSlice(slice) {
  return Math.max(1, Math.floor(finiteNumber(slice?.attempts, 1)));
}

function modelForSlice(slice) {
  return String(slice?.model || slice?.tokens?.model || "unknown");
}

function costForSlice(slice) {
  return finiteNumber(slice?.cost_usd, finiteNumber(slice?.cost?.cost_usd));
}

function durationForSlice(slice) {
  return finiteNumber(slice?.duration, finiteNumber(slice?.duration_ms));
}

function queryForSlice(plan, sliceId) {
  const planSlice = plan.slices.find(
    (candidate) => String(candidate.number) === String(sliceId),
  );
  if (!planSlice) {
    throw evalError(
      "EVAL_EXPORT_SLICE_NOT_IN_PLAN",
      `Slice ${sliceId} could not be resolved in the run plan`,
    );
  }
  const taskLines = planSlice.tasks.map(
    (task, index) => `${index + 1}. ${task}`,
  );
  return [`Slice ${planSlice.number}: ${planSlice.title}`, ...taskLines].join("\n\n");
}

function lastAttemptStart(logText) {
  const markers = [...logText.matchAll(/^=== RETRY ATTEMPT \d+ ===\s*$/gm)];
  if (markers.length === 0) return 0;
  const marker = markers[markers.length - 1];
  return marker.index + marker[0].length;
}

export function extractLastAttemptStdout(logText) {
  if (typeof logText !== "string" || logText.length === 0) return "";
  const attempt = logText.slice(lastAttemptStart(logText));
  const stdoutMatch = /^=== STDOUT ===\s*$/m.exec(attempt);
  if (!stdoutMatch) return "";
  let output = attempt.slice(stdoutMatch.index + stdoutMatch[0].length);
  output = output.replace(/^\r?\n/, "");
  const stderrMatch = /^=== STDERR ===\s*$/m.exec(output);
  if (stderrMatch) output = output.slice(0, stderrMatch.index);
  return output.replace(/\r?\n$/, "");
}

function truncateText(value) {
  const redacted = redactText(String(value ?? ""));
  if (redacted.length <= EVAL_CONTENT_MAX_CHARS) return redacted;
  const available = Math.max(0, EVAL_CONTENT_MAX_CHARS - TRUNCATION_SUFFIX.length);
  return `${redacted.slice(0, available)}${TRUNCATION_SUFFIX}`;
}

function readSliceResponse(runDir, sliceId) {
  const path = resolve(runDir, `slice-${sliceId}-log.txt`);
  if (!existsSync(path)) return "";
  return extractLastAttemptStdout(readFileSync(path, "utf8"));
}

function metadataRow(runId, slice) {
  return {
    run_id: runId,
    slice: sliceKey(slice, "unknown"),
    model: modelForSlice(slice),
    gate_passed: gatePassed(slice),
    retries: Math.max(0, attemptsForSlice(slice) - 1),
    cost_usd: costForSlice(slice),
    duration_ms: durationForSlice(slice),
    scope_violations: normalizeScopeViolations(slice?.scopeViolations),
    files_changed: filesChanged(slice),
    routing_source: slice?.routing?.source || null,
  };
}

function contentRow({ row, plan, runDir }) {
  const slicePlanId = row.slice;
  return {
    ...row,
    query: truncateText(queryForSlice(plan, slicePlanId)),
    response: truncateText(readSliceResponse(runDir, slicePlanId)),
    query_source: "plan",
  };
}

function evalJsonl(rows) {
  if (rows.length === 0) return "";
  return `${rows.map((row) => JSON.stringify(row)).join("\n")}\n`;
}

function resolvePlanForContent({ cwd, runData, includeContent, rowCount }) {
  if (!includeContent || rowCount === 0) return null;
  if (typeof runData?.plan !== "string" || !runData.plan.trim()) {
    throw evalError(
      "EVAL_EXPORT_PLAN_MISSING",
      "The run does not name a plan path required for --include-content",
    );
  }
  const planPath = workspacePath(cwd, runData.plan, "plan");
  if (!existsSync(planPath)) {
    throw evalError(
      "EVAL_EXPORT_PLAN_NOT_FOUND",
      "The run plan file required for --include-content was not found",
    );
  }
  return parsePlan(planPath, cwd);
}

function buildExportRows({ runId, runDir, runData, slices, includeContent, cwd }) {
  let rows = slices.map((slice) => metadataRow(runId, slice));
  const plan = resolvePlanForContent({
    cwd,
    runData,
    includeContent,
    rowCount: rows.length,
  });
  if (plan) rows = rows.map((row) => contentRow({ row, plan, runDir }));
  return redactValue(rows);
}

function writeExportFile({ cwd, out, jsonl }) {
  if (!out) return null;
  const outputPath = workspacePath(cwd, out, "output path");
  mkdirSync(dirname(outputPath), { recursive: true });
  writeFileSync(outputPath, jsonl, "utf8");
  return outputPath;
}

/**
 * Export one offline Foundry-evaluation JSONL row per Plan Forge slice.
 */
export function exportFoundryEvaluation({
  cwd = process.cwd(),
  format = EVAL_FORMAT,
  run = "latest",
  out = null,
  includeContent = false,
} = {}) {
  if (format !== EVAL_FORMAT) {
    throw evalError(
      "EVAL_EXPORT_UNSUPPORTED_FORMAT",
      `Only --format ${EVAL_FORMAT} is supported`,
    );
  }
  const workspace = resolve(cwd);
  const { runId, runDir } = resolveRunDirectory(workspace, run);
  const runData = parseJson(resolve(runDir, "run.json"));
  const slices = mergeRunSlices(runDir);
  const rows = buildExportRows({
    runId,
    runDir,
    runData,
    slices,
    includeContent,
    cwd: workspace,
  });
  const jsonl = evalJsonl(rows);
  const outputPath = writeExportFile({ cwd: workspace, out, jsonl });
  const displayRunId = redactText(String(runId));
  const message = rows.length === 0
    ? `Run '${displayRunId}' has no slices to export.`
    : includeContent
      ? `Exported ${rows.length} Foundry evaluation row(s) with redacted plan/output content.`
      : `Exported ${rows.length} metadata-only row(s); quality evaluators cannot judge them without --include-content.`;
  return {
    ok: true,
    format: EVAL_FORMAT,
    runId: displayRunId,
    rows,
    jsonl,
    includeContent: Boolean(includeContent),
    outputPath,
    message,
  };
}

function parseOption(args, index, name) {
  const argument = args[index];
  if (argument === name) {
    const value = args[index + 1];
    if (!value || value.startsWith("--")) {
      throw evalError("EVAL_EXPORT_USAGE", `${name} requires a value`);
    }
    return { value, next: index + 2 };
  }
  if (argument.startsWith(`${name}=`)) {
    return { value: argument.slice(name.length + 1), next: index + 1 };
  }
  return null;
}

export function parseEvalExportArgs(args) {
  const options = {
    cwd: process.cwd(),
    format: EVAL_FORMAT,
    run: "latest",
    out: null,
    includeContent: false,
  };
  for (let index = 0; index < args.length;) {
    const argument = args[index];
    if (argument === "--include-content") {
      options.includeContent = true;
      index += 1;
      continue;
    }
    const option = parseOption(args, index, "--format") ||
      parseOption(args, index, "--run") ||
      parseOption(args, index, "--out") ||
      parseOption(args, index, "--cwd");
    if (!option) {
      throw evalError("EVAL_EXPORT_USAGE", "Unknown eval export option");
    }
    if (argument.startsWith("--format")) options.format = option.value;
    else if (argument.startsWith("--run")) options.run = option.value;
    else if (argument.startsWith("--out")) options.out = option.value;
    else options.cwd = option.value;
    index = option.next;
  }
  return options;
}

export async function runEvalExportCli(args = process.argv.slice(2)) {
  const options = parseEvalExportArgs(args);
  const result = exportFoundryEvaluation(options);
  if (!result.rows.length || result.outputPath) {
    process.stdout.write(`${JSON.stringify({
      ok: true,
      runId: result.runId,
      rows: result.rows.length,
      outputPath: result.outputPath,
      message: result.message,
    })}\n`);
  } else {
    process.stdout.write(result.jsonl);
    process.stderr.write(`${result.message}\n`);
  }
  return result;
}

const isMain = process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  runEvalExportCli().catch((error) => {
    process.stderr.write(`ERROR: ${redactText(error.message)}\n`);
    process.exitCode = 1;
  });
}
