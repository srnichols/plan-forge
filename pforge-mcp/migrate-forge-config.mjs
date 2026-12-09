/**
 * Plan Forge — apply idempotent project configuration migrations on update.
 *
 *   node migrate-forge-config.mjs --project <dir>
 *
 * Adds modelRouting.default and the LiveGuard hook blocks (preDeploy, postSlice,
 * preAgentHandoff, postRun) when absent. Values the project set — including
 * false or null — are never changed, and other keys are kept as they are.
 * Prints one line per added key; a file that needs nothing is not rewritten.
 * A missing or unreadable .forge.json is left alone (exit 0). Both `pforge update`
 * shells call this, so their migrations cannot drift (#299).
 *
 * @module migrate-forge-config
 */

import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { DEFAULT_ROUTING_MODEL } from "./orchestrator/constants.mjs";

/** What setup writes for a new project. postRun's auditor is off until configured. */
export const DEFAULT_HOOKS = Object.freeze({
  preDeploy: { blockOnSecrets: true, warnOnEnvGaps: true, scanSince: "HEAD~1" },
  postSlice: { silentDeltaThreshold: 5, warnDeltaThreshold: 10, scoreFloor: 70 },
  preAgentHandoff: { injectContext: true, runRegressionGuard: true, cacheMaxAgeMinutes: 30, minAlertSeverity: "medium" },
  postRun: { invokeAuditor: { onFailure: false, everyNRuns: null } },
});

const clone = (v) => JSON.parse(JSON.stringify(v));
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);

/** @returns {{ config: object, added: string[] }} */
export function migrateForgeConfig(input) {
  const config = clone(input);
  const added = [];
  if (!isObject(config.modelRouting)) config.modelRouting = {};
  if (!("default" in config.modelRouting)) {
    config.modelRouting.default = DEFAULT_ROUTING_MODEL;
    added.push("modelRouting.default");
  }
  if (!isObject(config.hooks)) config.hooks = {};
  for (const [name, value] of Object.entries(DEFAULT_HOOKS)) {
    if (name in config.hooks) continue;
    config.hooks[name] = clone(value);
    added.push(`hooks.${name}`);
  }
  return { config, added };
}

const HOOK_CONFIG_PATH = ".github/hooks/plan-forge.json";
const PRECOMMIT_CONFIG_PATH = ".github/hooks/plan-forge/precommit.json";
const ROOT_MCP_PATH = ".mcp.json";
const VSCODE_MCP_PATH = ".vscode/mcp.json";

function entryIdentity(entry) {
  if (typeof entry?.name === "string" && entry.name) return `name:${entry.name}`;
  return `json:${JSON.stringify(entry)}`;
}

function mergePreCommitChains(legacyChain, releasedChain) {
  const merged = [];
  const seen = new Set();
  for (const entry of [...legacyChain, ...releasedChain]) {
    const identity = entryIdentity(entry);
    if (seen.has(identity)) continue;
    seen.add(identity);
    merged.push(entry);
  }
  return merged;
}

function hookMigrationChanges({ configChanged, precommitChanged }) {
  const changes = [];
  if (configChanged) changes.push(HOOK_CONFIG_PATH);
  if (precommitChanged) changes.push(PRECOMMIT_CONFIG_PATH);
  return changes;
}

/**
 * Purely plan the hook-config migration. Legacy entries win over released
 * entries with the same name so a project's user-added overrides survive.
 *
 * @param {{ config: object, precommit?: object|null }} input
 * @returns {{
 *   config: object,
 *   precommit: object,
 *   configChanged: boolean,
 *   precommitChanged: boolean,
 *   changes: string[]
 * }}
 */
export function planHookConfigMigration({ config, precommit = null }) {
  const nextConfig = clone(config);
  const releasedPrecommit = isObject(precommit) ? clone(precommit) : {};
  let nextPrecommit = clone(releasedPrecommit);
  let configChanged = false;
  let precommitChanged = false;

  if (nextConfig.version !== 1) {
    nextConfig.version = 1;
    configChanged = true;
  }

  const hooks = isObject(nextConfig.hooks) ? nextConfig.hooks : null;
  const legacy = isObject(hooks?.preCommit) ? hooks.preCommit : null;
  if (legacy) {
    delete hooks.preCommit;
    configChanged = true;

    const legacyChain = Array.isArray(legacy.chain) ? legacy.chain : [];
    const releasedChain = Array.isArray(releasedPrecommit.chain) ? releasedPrecommit.chain : [];
    nextPrecommit = {
      ...releasedPrecommit,
      ...clone(legacy),
      chain: mergePreCommitChains(legacyChain, releasedChain),
    };
    precommitChanged = true;
  }

  return {
    config: nextConfig,
    precommit: nextPrecommit,
    configChanged,
    precommitChanged,
    changes: hookMigrationChanges({ configChanged, precommitChanged }),
  };
}

function readJsonObject(filePath) {
  if (!existsSync(filePath)) return { value: null, raw: null, error: null };
  const raw = readFileSync(filePath, "utf8");
  try {
    const value = JSON.parse(raw.replace(/^\uFEFF/, ""));
    return isObject(value)
      ? { value, raw, error: null }
      : { value: null, raw, error: `${filePath} is not a JSON object` };
  } catch {
    return { value: null, raw, error: `${filePath} is malformed JSON` };
  }
}

function writeMigratedJson(filePath, raw, value) {
  mkdirSync(dirname(filePath), { recursive: true });
  const eol = raw?.includes("\r\n") ? "\r\n" : "\n";
  writeFileSync(filePath, `${JSON.stringify(value, null, 2)}\n`.replace(/\n/g, eol));
}

/**
 * Apply the hook-config migration without touching any other project file.
 * @returns {{ changed: string[], warnings: string[] }}
 */
export function migrateHookConfigFiles({ projectRoot }) {
  const configPath = join(projectRoot, HOOK_CONFIG_PATH);
  if (!existsSync(configPath)) return { changed: [], warnings: [] };

  const current = readJsonObject(configPath);
  if (current.error) return { changed: [], warnings: [current.error] };
  const precommitPath = join(projectRoot, PRECOMMIT_CONFIG_PATH);
  const precommit = readJsonObject(precommitPath);
  if (precommit.error) return { changed: [], warnings: [precommit.error] };

  const plan = planHookConfigMigration({
    config: current.value,
    precommit: precommit.value,
  });
  const changed = [];
  if (plan.configChanged) {
    writeMigratedJson(configPath, current.raw, plan.config);
    changed.push(HOOK_CONFIG_PATH);
  }
  if (plan.precommitChanged) {
    writeMigratedJson(precommitPath, precommit.raw, plan.precommit);
    changed.push(PRECOMMIT_CONFIG_PATH);
  }
  return { changed, warnings: [] };
}

function defaultRootMcpEntry(server) {
  if (server === "forge-master-chat") {
    return {
      type: "stdio",
      command: "node",
      args: ["pforge-master/server.mjs"],
      cwd: "${workspaceFolder}",
    };
  }
  return {
    type: "stdio",
    command: "node",
    args: ["pforge-mcp/server.mjs"],
    cwd: "${workspaceFolder}",
  };
}

function rootMcpEntry(vscodeConfig, server) {
  const configured = vscodeConfig?.servers?.[server];
  const base = isObject(configured) ? clone(configured) : defaultRootMcpEntry(server);
  return { ...base, tools: ["*"] };
}

/**
 * Purely plan a workspace-root .mcp.json merge. Existing root entries are
 * never overwritten; a source entry from .vscode/mcp.json is copied with the
 * Copilot portable-config tool wildcard.
 */
export function planRootMcpMigration({
  config,
  vscodeConfig,
  hasPlanForge,
  hasForgeMaster,
}) {
  if (config !== null && !isObject(config)) {
    return {
      config,
      changed: false,
      added: [],
      warnings: [`${ROOT_MCP_PATH} is not a JSON object`],
    };
  }
  if (isObject(config) && config.servers !== undefined && !isObject(config.servers)) {
    return {
      config,
      changed: false,
      added: [],
      warnings: [`${ROOT_MCP_PATH}#servers is not a JSON object`],
    };
  }

  const next = isObject(config) ? clone(config) : { servers: {} };
  if (!isObject(next.servers)) next.servers = {};
  const added = [];
  const candidates = [
    ["plan-forge", hasPlanForge],
    ["forge-master-chat", hasForgeMaster],
  ];
  for (const [server, available] of candidates) {
    if (!available || Object.hasOwn(next.servers, server)) continue;
    next.servers[server] = rootMcpEntry(vscodeConfig, server);
    added.push(server);
  }
  return {
    config: next,
    changed: added.length > 0,
    added,
    warnings: [],
  };
}

function rootMcpInputs(projectRoot) {
  const configPath = join(projectRoot, ROOT_MCP_PATH);
  const config = readJsonObject(configPath);
  const vscode = readJsonObject(join(projectRoot, VSCODE_MCP_PATH));
  return { configPath, config, vscode };
}

/** Inspect the project without mutating it; update-plan uses this for reporting. */
export function inspectRootMcpMigration({ projectRoot }) {
  const { config, vscode } = rootMcpInputs(projectRoot);
  const warnings = [
    ...(config.error ? [config.error] : []),
    ...(vscode.error ? [vscode.error] : []),
  ];
  if (config.error) {
    return { config: null, changed: false, added: [], warnings };
  }
  const vscodeServers = isObject(vscode.value?.servers) ? vscode.value.servers : {};
  const plan = planRootMcpMigration({
    config: config.value,
    vscodeConfig: vscode.value,
    hasPlanForge:
      existsSync(join(projectRoot, "pforge-mcp", "server.mjs"))
      || isObject(vscodeServers["plan-forge"]),
    hasForgeMaster:
      existsSync(join(projectRoot, "pforge-master", "server.mjs"))
      || isObject(vscodeServers["forge-master-chat"]),
  });
  return { ...plan, warnings: [...warnings, ...plan.warnings] };
}

/**
 * Create or merge a workspace-root .mcp.json. Existing root servers win.
 * @returns {{ changed: boolean, added: string[], warnings: string[], created: boolean }}
 */
export function migrateRootMcpConfig({ projectRoot }) {
  const { configPath, config } = rootMcpInputs(projectRoot);
  const inspection = inspectRootMcpMigration({ projectRoot });
  if (!inspection.changed) {
    return {
      changed: false,
      added: [],
      warnings: inspection.warnings,
      created: false,
    };
  }
  writeMigratedJson(configPath, config.raw, inspection.config);
  return {
    changed: true,
    added: inspection.added,
    warnings: inspection.warnings,
    created: !existsSync(configPath) || config.value === null,
  };
}

function reportRootMcpMigration(result) {
  if (!result.changed) return;
  const action = result.created ? "CREATE" : "MERGE ";
  process.stdout.write(`${action} .mcp.json -> added ${result.added.join(", ")}\n`);
}

function migrateForgeConfigFile(projectRoot) {
  const file = join(projectRoot, ".forge.json");
  if (!existsSync(file)) return;
  const raw = readFileSync(file, "utf8");
  let parsed = null;
  try {
    parsed = JSON.parse(raw.replace(/^\uFEFF/, ""));
  } catch {
    return;
  }
  if (!isObject(parsed)) return;
  const { config, added } = migrateForgeConfig(parsed);
  if (added.length === 0) return;
  const eol = raw.includes("\r\n") ? "\r\n" : "\n";
  writeFileSync(file, `${JSON.stringify(config, null, 2)}\n`.replace(/\n/g, eol));
  process.stdout.write(`${added.join("\n")}\n`);
}

function reportWarnings(warnings) {
  for (const warning of warnings) process.stderr.write(`${warning}\n`);
}

function runProjectMigrations(projectRoot) {
  migrateForgeConfigFile(projectRoot);
  const hookResult = migrateHookConfigFiles({ projectRoot });
  reportWarnings(hookResult.warnings);
  const rootResult = migrateRootMcpConfig({ projectRoot });
  reportWarnings(rootResult.warnings);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const at = process.argv.indexOf("--project");
  const projectRoot = at > 0 ? process.argv[at + 1] : process.cwd();
  const rootOnly = process.argv.includes("--root-mcp-only");
  if (rootOnly) {
    const rootResult = migrateRootMcpConfig({ projectRoot });
    reportWarnings(rootResult.warnings);
    reportRootMcpMigration(rootResult);
  } else {
    runProjectMigrations(projectRoot);
  }
}
