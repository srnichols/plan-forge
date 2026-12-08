/**
 * Plan Forge — Phase-60 Slice 2: SDK-backed worker for COPILOT_SERVABLE models.
 *
 * Wraps @github/copilot-sdk CopilotClient/createSession to run a slice prompt
 * without spawning a CLI process. Selected by spawnWorker() only when
 * routing.copilotSdk === "prefer"; the existing spawn path is the fallback.
 *
 * Security constraints (see security.instructions.md):
 *  - onPermissionRequest uses a deliberate handler, not blanket approval.
 *  - RuntimeConnection.forStdio is used; the experimental in-process FFI is not.
 *  - Keys sourced from process.env / .forge/secrets.json, never logged.
 *  - OTel stays off by default (issue #238 opt-in rule).
 */

import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { resolveFrameworkVersion } from "../update-check.mjs";
import { PERMISSION_DECISION_EVENT } from "../enums.mjs";
import { SECURITY_RISK } from "./constants.mjs";

/** Same default as the spawn path's worker timeout. */
const DEFAULT_SDK_TIMEOUT_MS = 1_200_000;

/** Message provenance for orchestrator-sent prompts (SDK MessageSource `agent-*`). */
export const ORCHESTRATOR_MESSAGE_SOURCE = "agent-pforge-orchestrator";

/** Tiers accepted by the SDK's `autoTier` session option. */
export const SDK_AUTO_TIERS = Object.freeze(["efficiency", "balance", "intelligence", "fast"]);

let _clientInfo = null;

/** Identifies Plan Forge to the Copilot runtime (CopilotClientOptions.clientInfo). */
export function buildSdkClientInfo() {
  if (!_clientInfo) {
    const serverDir = resolve(dirname(fileURLToPath(import.meta.url)), "..");
    _clientInfo = Object.freeze({
      applicationName: "plan-forge",
      applicationVersion: resolveFrameworkVersion({ serverDir }),
      integrationName: "pforge-orchestrator",
    });
  }
  return _clientInfo;
}

/** Config shared by createSession and resumeSession. */
function _sessionConfig({ model, onPermissionRequest, onEvent, cwd, autoTier }) {
  const config = { model, onPermissionRequest, onEvent, workingDirectory: cwd };
  if (SDK_AUTO_TIERS.includes(autoTier)) config.autoTier = autoTier;
  return config;
}

// ─── Default SDK factory (lazy import to avoid hard dependency) ───────────────

/**
 * Start a Copilot SDK client and session rooted at the slice's working directory.
 * Returns both handles so the caller can disconnect the session and stop the client;
 * a client left running keeps its CLI child process (and the Node event loop) alive.
 */
async function _defaultCreateSession({ model, cwd, onPermissionRequest, onEvent, provider = null, sessionId = null, resume = false, autoTier = null }) {
  if (provider) {
    // A BYOK session needs a provider baseUrl this worker does not configure, and
    // the mapped providers (image generation, Foundry) are not agent workloads.
    // Declining here makes spawnWorker keep their direct API path.
    throw Object.assign(new Error(`BYOK provider "${provider.type}" is not supported through the Copilot SDK; using the direct API`), { code: "SDK_BYOK_UNSUPPORTED" });
  }
  let sdk;
  try {
    sdk = await import("@github/copilot-sdk");
  } catch (err) {
    throw Object.assign(
      new Error(`@github/copilot-sdk not available: ${err.message}`),
      { code: "SDK_IMPORT_FAILED" },
    );
  }
  const { CopilotClient } = sdk;
  const client = new CopilotClient({ useLoggedInUser: true, workingDirectory: cwd, clientInfo: buildSdkClientInfo() });
  try {
    const config = _sessionConfig({ model, onPermissionRequest, onEvent, cwd, autoTier });
    const session = resume && sessionId
      ? await client.resumeSession(sessionId, config)
      : await client.createSession(sessionId ? { ...config, sessionId } : config);
    return { session, client };
  } catch (err) {
    await _stopClient(client);
    throw err;
  }
}

async function _stopClient(client) {
  if (typeof client?.stop !== "function") return;
  try {
    await client.stop();
  } catch {
    if (typeof client.forceStop === "function") {
      try { await client.forceStop(); } catch { /* best effort */ }
    }
  }
}

async function _closeSession({ session, client }) {
  const close = session?.disconnect ?? session?.close;
  if (typeof close === "function") {
    try { await close.call(session); } catch { /* ignore close errors */ }
  }
  await _stopClient(client);
}

// ─── Permission handler ───────────────────────────────────────────────────────

const DESTRUCTIVE_SHELL = [
  /^(rm|del|rmdir|rd)\b/i,
  /\brf\b/,
  /\bremove-item\b.*-(?:recurse|force)\b/i,
];
const APPROVE = Object.freeze({ kind: "approve-once" });
const reject = (feedback) => ({ kind: "reject", feedback });
const MAX_EVENT_TEXT = 240;

function _isForbiddenWrite(fileName, cwd, forbiddenSet) {
  const normalised = String(fileName || "").replace(/\\/g, "/");
  const root = String(cwd || "").replace(/\\/g, "/").replace(/\/$/, "");
  const relative = root && normalised.toLowerCase().startsWith(`${root.toLowerCase()}/`) ? normalised.slice(root.length + 1) : normalised;
  for (const forbidden of forbiddenSet) {
    if (relative === forbidden || relative.startsWith(`${forbidden}/`)) return true;
  }
  return false;
}

function _boundedEventText(value, fallback = "") {
  const text = String(value ?? fallback).replace(/[\r\n\t]+/g, " ").trim();
  return text.length <= MAX_EVENT_TEXT ? text : `${text.slice(0, MAX_EVENT_TEXT - 1)}…`;
}

function _normaliseHost(value) {
  const text = String(value || "").trim();
  if (!text) return "";
  try {
    const url = new URL(text.includes("://") ? text : `https://${text}`);
    return url.hostname.toLowerCase();
  } catch {
    return text.split(":")[0].replace(/\.$/, "").toLowerCase();
  }
}

function _requestHost(request) {
  return _normaliseHost(request?.url ?? request?.uri ?? request?.host ?? request?.hostname);
}

function _isHostAllowed(host, allowlist) {
  if (!Array.isArray(allowlist) || allowlist.length === 0) return true;
  return allowlist.some((pattern) => {
    const allowed = _normaliseHost(pattern);
    if (!allowed || !host) return false;
    if (allowed.startsWith("*.")) return host.endsWith(allowed.slice(1));
    return host === allowed;
  });
}

function _mcpIdentifiers(request) {
  const firstString = (keys) => {
    for (const key of keys) {
      if (typeof request?.[key] === "string") return request[key].trim();
    }
    return "";
  };
  const server = firstString(["serverName", "server", "mcpServer", "serverId"]);
  const tool = firstString(["toolName", "tool", "name"]);
  const qualified = server && tool ? `${server}/${tool}` : tool || server;
  return { server, tool, qualified };
}

function _isMcpDenied(request, toolsDeny) {
  if (!Array.isArray(toolsDeny) || toolsDeny.length === 0) return false;
  const { server, tool, qualified } = _mcpIdentifiers(request);
  const candidates = new Set([
    server,
    tool,
    qualified,
    server && tool ? `${server}:${tool}` : "",
  ].filter(Boolean));
  return toolsDeny.some((entry) => candidates.has(String(entry)));
}

function _emitPermissionDecision({ eventBus, kind, targetType, target, verdict, reason }) {
  if (!eventBus || typeof eventBus.emit !== "function") return;
  const data = {
    kind: _boundedEventText(kind, "unknown"),
    verdict,
    reason: _boundedEventText(reason),
    security_risk: verdict === "reject" ? SECURITY_RISK.HIGH : SECURITY_RISK.LOW,
  };
  if (targetType === "host") data.host = _boundedEventText(target);
  if (targetType === "tool") data.tool = _boundedEventText(target);
  try {
    eventBus.emit(PERMISSION_DECISION_EVENT, data);
  } catch (err) {
    process.stderr.write(`[sdk-worker] permission event failed: ${err?.message || err}\n`);
  }
}

function _permissionResult({ eventBus, request, allowed, reason, targetType, target, recordApproval = false }) {
  const verdict = allowed ? "approve" : "reject";
  if (!allowed || recordApproval) {
    _emitPermissionDecision({
      eventBus,
      kind: request?.kind,
      targetType,
      target,
      verdict,
      reason,
    });
  }
  return allowed ? APPROVE : reject(reason);
}

function _decideShellPermission(request, eventBus) {
  const command = String(request.fullCommandText || "").trim();
  if (!DESTRUCTIVE_SHELL.some((pattern) => pattern.test(command))) return APPROVE;
  return _permissionResult({
    eventBus,
    request,
    allowed: false,
    reason: "Destructive shell command rejected by Plan Forge permission handler",
  });
}

function _decideWritePermission({ request, eventBus, cwd, forbiddenSet }) {
  if (!_isForbiddenWrite(request.fileName, cwd, forbiddenSet)) return APPROVE;
  return _permissionResult({
    eventBus,
    request,
    allowed: false,
    reason: `Write to ${request.fileName} rejected; path is in Forbidden Actions`,
  });
}

function _decideUrlPermission({ request, eventBus, networkAllowed, networkEnforce }) {
  const host = _requestHost(request);
  const allowed = !networkEnforce
    || !Array.isArray(networkAllowed)
    || networkAllowed.length === 0
    || _isHostAllowed(host, networkAllowed);
  return _permissionResult({
    eventBus,
    request,
    allowed,
    reason: allowed
      ? "URL request allowed by network policy"
      : `URL host '${host || "unknown"}' is not in network.allowed`,
    targetType: "host",
    target: host,
    recordApproval: true,
  });
}

function _decideMcpPermission({ request, eventBus, toolsDeny }) {
  const { qualified } = _mcpIdentifiers(request);
  const denied = _isMcpDenied(request, toolsDeny);
  return _permissionResult({
    eventBus,
    request,
    allowed: !denied,
    reason: denied
      ? `MCP tool '${qualified || "unknown"}' is listed in tools.deny`
      : "MCP tool is not listed in tools.deny",
    targetType: "tool",
    target: qualified,
    recordApproval: true,
  });
}

function _decideUnknownPermission({ request, eventBus, kind, unknownKinds }) {
  const allowed = unknownKinds === "approve";
  return _permissionResult({
    eventBus,
    request,
    allowed,
    reason: allowed
      ? `Unknown permission kind '${kind}' explicitly approved`
      : `Unknown permission kind '${kind}' rejected by fail-closed policy`,
  });
}

/**
 * Build a deliberate permission handler for SDK tool requests.
 *
 * It honours forbidden paths, tool denials and enforced network allowlists.
 * Rejections plus URL/MCP approvals emit bounded, content-free audit events.
 * Unknown request kinds default to reject.
 *
 * Requests and results follow @github/copilot-sdk's PermissionHandler:
 * `{ kind: "shell", fullCommandText }`, `{ kind: "write", fileName }`, … in,
 * `{ kind: "approve-once" }` or `{ kind: "reject", feedback }` out.
 *
 * @param {{
 *   forbiddenPaths?: string[],
 *   cwd?: string,
 *   toolsDeny?: string[],
 *   networkAllowed?: string[],
 *   networkEnforce?: boolean,
 *   unknownKinds?: "reject"|"approve",
 *   eventBus?: object
 * }} opts
 * @returns {function} permission handler compatible with CopilotClient.createSession
 */
function buildPermissionHandler({
  forbiddenPaths = [],
  cwd = "",
  toolsDeny = [],
  networkAllowed = [],
  networkEnforce = false,
  unknownKinds = "reject",
  eventBus = null,
} = {}) {
  const forbiddenSet = new Set(forbiddenPaths.map((p) => p.replace(/\\/g, "/").replace(/\/$/, "")));

  return function onPermissionRequest(request) {
    const kind = String(request?.kind || "unknown");
    switch (kind) {
      case "shell":
        return _decideShellPermission(request, eventBus);
      case "write":
        return _decideWritePermission({ request, eventBus, cwd, forbiddenSet });
      case "read":
        return APPROVE;
      case "url":
        return _decideUrlPermission({ request, eventBus, networkAllowed, networkEnforce });
      case "mcp":
        return _decideMcpPermission({ request, eventBus, toolsDeny });
      default:
        return _decideUnknownPermission({ request, eventBus, kind, unknownKinds });
    }
  };
}

// ─── Token extraction from SDK typed events ───────────────────────────────────

function _sumUsage(events) {
  const sums = { calls: 0, inputTokens: 0, outputTokens: 0, cacheReadTokens: 0, cacheWriteTokens: 0, reasoningTokens: 0, duration: 0, model: null };
  for (const ev of events) {
    if (ev?.type !== "assistant.usage" || !ev.data) continue;
    const d = ev.data;
    sums.calls += 1;
    for (const key of ["inputTokens", "outputTokens", "cacheReadTokens", "cacheWriteTokens", "reasoningTokens", "duration"]) {
      if (Number.isFinite(d[key])) sums[key] += d[key];
    }
    if (typeof d.model === "string") sums.model = d.model;
  }
  return sums;
}

/**
 * Reduce the session's typed events into the extractTokens shape. The SDK emits
 * one `assistant.usage` event per model call; a slice makes several, so they are
 * summed. Fields are null when the SDK reported no usage at all — never 0 (bug #190).
 *
 * @param {object[]} events  Typed events collected from the session.
 * @param {string|null} model  Model name from the session request.
 * @param {number} sessionStartMs  Session wall-clock start (for sessionDurationMs).
 * @returns {object} Token/cost record compatible with extractTokens.
 */
function extractSdkTokens(events, model, sessionStartMs) {
  const u = _sumUsage(events);
  const reported = u.calls > 0;
  return {
    tokens_in: reported ? u.inputTokens : null,
    tokens_out: reported ? u.outputTokens : null,
    cached: reported ? u.cacheReadTokens : null,
    // Same fields the spawn path reports, so cost-service prices cached input alike (#307).
    cache_read_tokens: u.cacheReadTokens,
    cache_creation_input_tokens: u.cacheWriteTokens,
    reasoning_tokens: reported ? u.reasoningTokens : null,
    apiDurationMs: reported ? u.duration : null,
    sessionDurationMs: Date.now() - sessionStartMs,
    model: u.model || model || null,
  };
}

/** The assistant's final messages, or its streamed deltas when no final message arrived. */
function extractSdkOutput(events) {
  const messages = events
    .filter((ev) => ev?.type === "assistant.message" && typeof ev.data?.content === "string")
    .map((ev) => ev.data.content);
  if (messages.length > 0) return messages.join("\n");
  return events
    .filter((ev) => ev?.type === "assistant.message_delta" && typeof ev.data?.deltaContent === "string")
    .map((ev) => ev.data.deltaContent)
    .join("");
}

/**
 * Worker label for cost accounting: a Copilot SDK session is billed as Copilot
 * AI credits ("sdk"); a BYOK session is billed by the vendor ("sdk-byok").
 */
function sdkWorkerLabel(provider) {
  return provider ? "sdk-byok" : "sdk";
}

// ─── BYOK provider config support ────────────────────────────────────────────

/**
 * Supported BYOK provider types for DIRECT_API_ONLY models via the SDK.
 * Any value not in this set is rejected before the session is created.
 */
const SUPPORTED_BYOK_PROVIDERS = new Set(["openai", "azure", "anthropic"]);

/**
 * Resolve the API key for a BYOK provider config at call time.
 * Keys are read from process.env only — never from literals.
 * Returns null when the env var is absent or empty (key-absent path).
 *
 * @param {{ type: string, envKey: string }} provider
 * @returns {string|null}
 */
function _resolveByokKey(provider) {
  const val = process.env[provider.envKey];
  return (val != null && val !== "") ? val : null;
}

/**
 * Validate a BYOK provider config and attach its key (to a copy — the caller's
 * object is never mutated). Returns `{ provider }`, or `{ error }` holding the
 * structured result runSdkSession returns instead of starting a session.
 */
function _resolveByokProvider(provider) {
  if (provider == null) return { provider: null };
  if (!SUPPORTED_BYOK_PROVIDERS.has(provider.type)) {
    return { error: { ok: false, error: "BYOK_UNSUPPORTED_PROVIDER", provider: provider.type, supported: [...SUPPORTED_BYOK_PROVIDERS] } };
  }
  const apiKey = _resolveByokKey(provider);
  if (apiKey === null) return { error: { ok: false, error: "BYOK_KEY_MISSING", provider: provider.type } };
  return { provider: { ...provider, apiKey } };
}

// ─── Public API ───────────────────────────────────────────────────────────────

/**
 * Run a slice prompt through the @github/copilot-sdk CopilotClient.
 *
 * @param {object} opts
 * @param {string}   opts.prompt            The full slice prompt text.
 * @param {string}   opts.model             Model name (e.g. "gpt-5.3-codex").
 * @param {string}   opts.cwd               Working directory for the session.
 * @param {string[]} [opts.forbiddenPaths]  Paths from the slice's Forbidden Actions.
 * @param {string[]} [opts.toolsDeny]       Plan-frontmatter MCP tools denied for this run.
 * @param {string[]} [opts.networkAllowed] Enforced URL host allowlist.
 * @param {boolean}  [opts.networkEnforce] Whether the URL allowlist is enforced.
 * @param {"reject"|"approve"} [opts.unknownKinds] Unknown permission policy.
 * @param {object}   [opts.eventBus]        Orchestrator event bus for audit events.
 * @param {object}   [opts.provider]        BYOK provider config for DIRECT_API_ONLY models.
 *                                          Shape: { type: "openai"|"azure"|"anthropic", envKey: string }
 *                                          The API key is read from process.env[envKey] at call time.
 *                                          If the key is absent, returns { ok: false, error: "BYOK_KEY_MISSING" }.
 * @param {number}   [opts.timeout]         Turn timeout in ms (default: the spawn path's 20 minutes).
 * @param {{ id: string, resume?: boolean }} [opts.session]
 *                                          Session to create with a fixed ID, or to resume. A failed
 *                                          resume falls back to a fresh session (server-assigned ID).
 * @param {string}   [opts.autoTier]        SDK auto-routing tier, applied only when model is "auto".
 * @param {function} [opts.createSession]   Injected factory — defaults to the real SDK.
 *                                          Signature: ({ model, cwd, onPermissionRequest, onEvent, provider?, sessionId?, resume?, autoTier? }) → { session, client } or session.
 * @returns {Promise<object>} Worker result compatible with spawnWorker's return contract.
 */
export async function runSdkSession({
  prompt,
  model,
  cwd,
  forbiddenPaths = [],
  toolsDeny = [],
  networkAllowed = [],
  networkEnforce = false,
  unknownKinds = "reject",
  eventBus = null,
  provider = null,
  timeout = DEFAULT_SDK_TIMEOUT_MS,
  session: sessionRef = null,
  autoTier = null,
  createSession = _defaultCreateSession,
}) {
  // Validate and resolve provider config before doing any work.
  const byok = _resolveByokProvider(provider);
  if (byok.error) return byok.error;
  provider = byok.provider;
  const sessionStartMs = Date.now();
  const collectedEvents = [];
  const onPermissionRequest = buildPermissionHandler({
    forbiddenPaths,
    cwd,
    toolsDeny,
    networkAllowed,
    networkEnforce,
    unknownKinds,
    eventBus,
  });
  const onEvent = (ev) => { collectedEvents.push(ev); };

  const { session, client, sessionId, resumed } = await _openSession(createSession, {
    model, cwd, onPermissionRequest, onEvent, provider, ..._sessionTarget({ sessionRef, model, autoTier }),
  });
  const result = (exitCode, stderr, timedOut = false) => ({
    ..._sdkResult({ events: collectedEvents, model, sessionStartMs, provider }, { exitCode, stderr, timedOut }),
    sessionId,
    resumed,
  });

  try {
    await session.sendAndWait({ prompt, source: ORCHESTRATOR_MESSAGE_SOURCE }, timeout);
    return result(0, "");
  } catch (err) {
    // Turn failures (tool errors, permission rejections, timeouts) are reported
    // as non-zero exits rather than thrown so callers get a consistent result shape.
    const message = String(err?.message || err);
    return result(1, message, /timed? ?out|timeout/i.test(message));
  } finally {
    await _closeSession({ session, client });
  }
}

/** Session ID, resume flag and auto tier for the session request. */
function _sessionTarget({ sessionRef, model, autoTier }) {
  const sessionId = sessionRef?.id || null;
  return {
    sessionId,
    resume: Boolean(sessionId && sessionRef.resume),
    autoTier: model === "auto" ? autoTier : null,
  };
}

/**
 * Create (or resume) the session. SDK-import / session-creation failures surface as
 * structured errors (sdkError) so spawnWorker can fall back to the spawn path.
 * A failed resume is retried once as a fresh session: the prior attempt's
 * session may be gone or unusable, and a fresh session still does the work.
 * The default factory returns { session, client }; test factories may return the session alone.
 */
async function _openSession(createSession, request) {
  let handle;
  let effective = request;
  try {
    handle = await createSession(request);
  } catch (err) {
    if (!request.resume) throw _sessionCreationError(err);
    effective = { ...request, sessionId: null, resume: false };
    try {
      handle = await createSession(effective);
    } catch (freshErr) {
      throw _sessionCreationError(freshErr);
    }
  }
  const session = handle?.session ?? handle;
  return {
    session,
    client: handle?.client ?? null,
    sessionId: session?.sessionId || effective.sessionId || null,
    resumed: effective.resume,
  };
}

function _sessionCreationError(err) {
  const wrapped = new Error(`[sdk-worker] session creation failed: ${err.message}`);
  wrapped.code = err.code || "SDK_SESSION_FAILED";
  wrapped.sdkError = true;
  return wrapped;
}

/** Worker result in spawnWorker's return contract. */
function _sdkResult({ events, model, sessionStartMs, provider }, { exitCode, stderr, timedOut }) {
  const tokens = extractSdkTokens(events, model, sessionStartMs);
  return {
    output: extractSdkOutput(events),
    stderr,
    jsonlEvents: events,
    exitCode,
    timedOut,
    tokens,
    worker: sdkWorkerLabel(provider),
    model: tokens.model || model || "unknown",
    looksLikeHelpText: false,
  };
}

// ─── Exports for testing ──────────────────────────────────────────────────────

export { buildPermissionHandler, extractSdkOutput, extractSdkTokens, SUPPORTED_BYOK_PROVIDERS };
