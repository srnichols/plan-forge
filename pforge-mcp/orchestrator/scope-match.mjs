/**
 * Plan Forge — scope path matching, shared by the scope guard (git-safety.mjs) and the plan linter
 * (task-scope-lint.mjs). It imports nothing, so either can depend on it without joining an import
 * cycle: git-safety reaches gate-helpers through hooks, and gate-helpers runs the linter.
 */

/**
 * Normalize a repo-relative path for scope comparison: backslashes to slashes,
 * strip a leading `./`, trim.
 *
 * @param {string} p
 * @returns {string}
 */
export function normalizeRepoPath(p) {
  return String(p).replace(/\\/g, "/").replace(/^\.\//, "").trim();
}

/**
 * Match a single scope pattern against a normalized repo path. Supports `**`
 * (any characters, including `/`) and `*` (any characters except `/`). A
 * pattern without a wildcard matches the path exactly OR as a directory prefix.
 *
 * @param {string} pattern
 * @param {string} filePath — already normalized
 * @returns {boolean}
 */
export function matchScopeGlob(pattern, filePath) {
  const pat = normalizeRepoPath(pattern);
  if (!pat) return false;
  if (!pat.includes("*")) {
    return filePath === pat || filePath.startsWith(pat.endsWith("/") ? pat : pat + "/");
  }
  const GLOBSTAR = "\u0000";
  const GLOBSTAR_DIRECTORY = "\u0001";
  const rx = new RegExp(
    "^" +
      pat
        .replace(/[.+^${}()|[\]\\]/g, "\\$&")
        .replace(/\*\*\//g, GLOBSTAR_DIRECTORY)
        .replace(/\*\*/g, GLOBSTAR)
        .replace(/\*/g, "[^/]*")
        .replace(new RegExp(GLOBSTAR, "g"), ".*")
        .replace(new RegExp(GLOBSTAR_DIRECTORY, "g"), "(?:.*/)?") +
      "$"
  );
  return rx.test(filePath);
}

function normalizePatterns(patterns) {
  return [...new Set(
    (Array.isArray(patterns) ? patterns : [])
      .map(normalizeRepoPath)
      .filter(Boolean),
  )];
}

function normalizeChangedPaths(changed) {
  return normalizePatterns(changed);
}

function matchesAny(patterns, filePath) {
  return patterns.some((pattern) => matchScopeGlob(pattern, filePath));
}

/**
 * Partition changed paths against a slice's declared scope, explicit extras and
 * forbidden path patterns. A slice with no declared scope accepts ordinary
 * changes, but forbidden hits are still classified independently.
 *
 * @param {{
 *   changed?: string[],
 *   scope?: string[],
 *   allowExtra?: string[],
 *   forbidden?: string[]
 * }} options
 * @returns {{ inScope: string[], outOfScope: string[], forbiddenHits: string[] }}
 */
export function classifyScopeChanges({
  changed = [],
  scope = [],
  allowExtra = [],
  forbidden = [],
} = {}) {
  const paths = normalizeChangedPaths(changed);
  const scopePatterns = normalizePatterns(scope);
  const extraPatterns = normalizePatterns(allowExtra);
  const forbiddenPatterns = normalizePatterns(forbidden);
  const inScope = [];
  const outOfScope = [];
  const forbiddenHits = [];

  for (const filePath of paths) {
    const forbiddenPath = matchesAny(forbiddenPatterns, filePath);
    if (forbiddenPath) forbiddenHits.push(filePath);
    const allowed = scopePatterns.length === 0
      || matchesAny(scopePatterns, filePath)
      || matchesAny(extraPatterns, filePath);
    (allowed ? inScope : outOfScope).push(filePath);
  }
  return { inScope, outOfScope, forbiddenHits };
}

/**
 * Apply the approved scope policy to a classified diff. `off` and `warn`
 * preserve the legacy all-outside-scope failure; `strict` additionally fails
 * any mixed diff. `off` never reports advisory violations.
 *
 * @param {{
 *   changed?: string[],
 *   scope?: string[],
 *   allowExtra?: string[],
 *   forbidden?: string[],
 *   mode?: "off"|"warn"|"strict"
 * }} options
 */
function validScopeMode(mode) {
  return ["off", "warn", "strict"].includes(mode) ? mode : "warn";
}

function isLegacyScopeEscape(scope, changed, legacyInScope) {
  return scope.length > 0 && changed.length > 0 && legacyInScope.length === 0;
}

function resolveScopeFailureReason({ forbiddenHits, strictFailed, legacyEscaped }) {
  if (forbiddenHits.length > 0) return "forbidden-path";
  if (strictFailed) return "scope-violation";
  if (legacyEscaped) return "scope-escape";
  return null;
}

export function evaluateScopeEnforcement({
  changed = [],
  scope = [],
  allowExtra = [],
  forbidden = [],
  mode = "warn",
} = {}) {
  const paths = normalizeChangedPaths(changed);
  const scopePatterns = normalizePatterns(scope);
  const effectiveMode = validScopeMode(mode);
  const classified = classifyScopeChanges({
    changed: paths,
    scope: scopePatterns,
    allowExtra,
    forbidden,
  });
  const legacy = classifyScopeChanges({
    changed: paths,
    scope: scopePatterns,
    forbidden,
  });
  const legacyEscaped = isLegacyScopeEscape(scopePatterns, paths, legacy.inScope);
  const forbiddenFailed = classified.forbiddenHits.length > 0;
  const strictFailed = effectiveMode === "strict" && classified.outOfScope.length > 0;
  const shouldFail = forbiddenFailed || strictFailed || legacyEscaped;
  const reason = resolveScopeFailureReason({
    forbiddenHits: classified.forbiddenHits,
    strictFailed,
    legacyEscaped,
  });
  return {
    ...classified,
    changed: paths,
    mode: effectiveMode,
    legacyOutOfScope: legacy.outOfScope,
    shouldFail,
    reason,
    legacyEscaped,
    reportViolations: effectiveMode === "off" ? [] : classified.outOfScope,
  };
}
