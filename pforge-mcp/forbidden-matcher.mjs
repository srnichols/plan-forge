/**
 * Plan Forge — Forbidden Actions Matcher
 *
 * Core matching logic shared conceptually by the PreToolUse hook scripts
 * (check-forbidden.sh / check-forbidden.ps1). Exported as a JS module so
 * it can be unit-tested and reused by orchestration code.
 */

import { isAbsolute, resolve, win32 } from "node:path";

/** Tool names that perform file edits and must be checked. */
export const EDIT_TOOLS = new Set([
  "editFiles",
  "create_file",
  "replace_string_in_file",
  "insert_edit_into_file",
  "multi_replace_string_in_file",
  "edit",
  "create",
  "str_replace_editor",
  "apply_patch",
  "Edit",
  "Write",
]);

const PATH_KEY = /^(filePath|file_path|path|file|filename|target_file)$/;
const PATCH_PATH_PATTERNS = [
  /^\s*\*{3}\s+(?:Add File|Update File|Delete File|Move to):\s*(.+?)\s*$/,
  /^\s*\+\+\+ b\/(.+?)\s*$/,
];

function collectObjectPaths(value, paths) {
  if (!value || typeof value !== "object") return;
  if (Array.isArray(value)) {
    for (const entry of value) collectArgumentPaths(entry, paths);
    return;
  }

  for (const [key, entry] of Object.entries(value)) {
    if (PATH_KEY.test(key) && typeof entry === "string") paths.push(entry);
    else if (entry && typeof entry === "object") collectArgumentPaths(entry, paths);
  }
}

function collectPatchPaths(value, paths) {
  for (const line of value.replace(/\r\n/g, "\n").split("\n")) {
    for (const pattern of PATCH_PATH_PATTERNS) {
      const match = line.match(pattern);
      if (match?.[1]) paths.push(match[1]);
    }
  }
}

function collectArgumentPaths(value, paths) {
  if (typeof value === "string") {
    try {
      const decoded = JSON.parse(value);
      if (decoded !== value) {
        collectArgumentPaths(decoded, paths);
        return;
      }
    } catch {
      // Raw patch text is not JSON; extract supported patch headers below.
    }
    collectPatchPaths(value, paths);
    return;
  }
  collectObjectPaths(value, paths);
}

function resolveRequestPath(filePath, cwd) {
  const trimmed = filePath.trim();
  if (!cwd || isAbsolute(trimmed) || win32.isAbsolute(trimmed)) return trimmed;
  return win32.isAbsolute(cwd) ? win32.resolve(cwd, trimmed) : resolve(cwd, trimmed);
}

/**
 * Parse tool names and every candidate file path out of a hook JSON input.
 * Supports the Local, Copilot camelCase and VS Code-compatible hook dialects.
 *
 * @param {string} jsonInput  Raw JSON string from stdin
 * @returns {{ toolName: string, filePath: string, filePaths: string[] }}
 */
export function parseForbiddenRequest(jsonInput) {
  let parsed;
  try {
    parsed = JSON.parse(jsonInput);
  } catch {
    return { toolName: "", filePath: "", filePaths: [] };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { toolName: "", filePath: "", filePaths: [] };
  }

  const toolName = String(parsed.toolName ?? parsed.tool_name ?? "");
  const cwd = typeof parsed.cwd === "string" ? parsed.cwd : "";
  const paths = [];

  if (typeof parsed.filePath === "string") paths.push(parsed.filePath);
  if (Object.hasOwn(parsed, "toolArgs")) collectArgumentPaths(parsed.toolArgs, paths);
  else if (Object.hasOwn(parsed, "tool_input")) collectArgumentPaths(parsed.tool_input, paths);

  const filePaths = [...new Set(paths
    .map((filePath) => resolveRequestPath(filePath, cwd))
    .filter(Boolean))];
  return {
    toolName,
    filePath: filePaths[0] ?? "",
    filePaths,
  };
}

/**
 * Extract backtick-wrapped path patterns from the Forbidden Actions section
 * of a plan Markdown file.
 *
 * Recognises the heading `### Forbidden Actions` (case-insensitive) and reads
 * until the next `##`-level heading or end of file. Returns every token that
 * appears between backticks in that region.
 *
 * @param {string} planContent  Full Markdown content of the plan file
 * @returns {string[]}          Array of forbidden path patterns (no backticks)
 */
export function extractForbiddenPaths(planContent) {
  const lines = planContent.replace(/\r\n/g, "\n").split("\n");
  let inSection = false;
  const sectionLines = [];

  for (const line of lines) {
    if (/^###\s+Forbidden\s+Actions/i.test(line)) {
      inSection = true;
      continue;
    }
    if (inSection) {
      // Stop at next ## or ### heading
      if (/^#{2,3}\s/.test(line)) break;
      sectionLines.push(line);
    }
  }

  if (sectionLines.length === 0) return [];

  const section = sectionLines.join("\n");
  const paths = [];
  const backtickRe = /`([^`]+)`/g;
  let m;
  while ((m = backtickRe.exec(section)) !== null) {
    paths.push(m[1]);
  }
  return paths;
}

/**
 * Determine whether a given file path matches any forbidden pattern.
 *
 * Matching mirrors the hook scripts: a path is blocked when the forbidden
 * pattern appears as a **substring** of the normalised file path.
 * Both strings are normalised to forward-slash separators before comparison
 * so Windows paths (`src\foo.ts`) and POSIX paths (`src/foo.ts`) are treated
 * equivalently.
 *
 * @param {string}   filePath        The path the agent is trying to edit
 * @param {string[]} forbiddenPaths  Patterns extracted by extractForbiddenPaths
 * @returns {{ matched: boolean, pattern: string | null }}
 */
export function matchesForbiddenPath(filePath, forbiddenPaths) {
  const normalised = filePath.replace(/\\/g, "/");
  for (const pattern of forbiddenPaths) {
    const normPattern = pattern.replace(/\\/g, "/");
    if (normalised.includes(normPattern)) {
      return { matched: true, pattern };
    }
  }
  return { matched: false, pattern: null };
}

/**
 * Build the deny response JSON that the Claude hooks runtime expects.
 *
 * @param {string} filePath   The file path that was blocked
 * @param {string} pattern    The forbidden pattern it matched
 * @returns {string}          JSON string
 */
export function buildDenyResponse(filePath, pattern) {
  const reason =
    `BLOCKED: '${filePath}' matches Forbidden Action '${pattern}' ` +
    `in the active plan's Scope Contract. Modifying this path is not allowed.`;
  return JSON.stringify({
    permissionDecision: "deny",
    permissionDecisionReason: reason,
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: reason,
    },
  });
}

/** The allow response sent when no forbidden path matched. */
export const ALLOW_RESPONSE = "{}";
