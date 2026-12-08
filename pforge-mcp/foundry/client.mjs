import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { redactText, redactValue } from "../redaction.mjs";

export const FOUNDRY_API_VERSION = "v1";
export const FOUNDRY_TOKEN_SCOPE = "https://ai.azure.com/.default";
export const FOUNDRY_EXTERNAL_AGENT_FEATURE = "ExternalAgents=V1Preview";

const DEFAULT_REQUEST_TIMEOUT_MS = 30_000;
const DEFAULT_POLL_INTERVAL_MS = 5_000;
const DEFAULT_POLL_TIMEOUT_MS = 600_000;
const LOCAL_HOSTS = new Set(["127.0.0.1", "localhost", "::1", "[::1]"]);
const AGENT_NAME_SLUG_MAX_LENGTH = 50;
const AGENT_NAME_MAX_LENGTH = 63;
const ERROR_DETAIL_MAX_LENGTH = 240;
const HTTP_UNAUTHORIZED = 401;
const HTTP_SERVER_ERROR = 500;

export class FoundryAdapterError extends Error {
  constructor(message, {
    code = "FOUNDRY_UNAVAILABLE",
    status = null,
    requestId = null,
  } = {}) {
    super(redactText(message));
    this.name = "FoundryAdapterError";
    this.code = code;
    this.status = status;
    this.requestId = requestId;
  }
}

function positiveNumber(value, fallback, label) {
  if (value === undefined || value === null || value === "") return fallback;
  const number = Number(value);
  if (Number.isFinite(number) && number > 0) return number;
  throw new FoundryAdapterError(
    `${label} must be a positive number.`,
    { code: "FOUNDRY_CONFIG_INVALID" },
  );
}

function projectSlug(value) {
  const slug = String(value || "project")
    .toLowerCase()
    .replace(/[^a-z0-9-]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .replace(/--+/g, "-");
  return (slug || "project").slice(0, AGENT_NAME_SLUG_MAX_LENGTH);
}

function readProjectConfig(cwd) {
  const path = resolve(cwd, ".forge.json");
  if (!existsSync(path)) return {};
  try {
    return JSON.parse(readFileSync(path, "utf8"));
  } catch {
    throw new FoundryAdapterError(
      "The workspace .forge.json is not valid JSON.",
      { code: "FOUNDRY_CONFIG_INVALID" },
    );
  }
}

export function loadFoundryConfig({
  cwd = process.cwd(),
  config = null,
  env = process.env,
} = {}) {
  const projectConfig = config ?? readProjectConfig(cwd);
  const settings = projectConfig?.foundry ?? {};
  const projectName = firstText(projectConfig?.projectName, "Plan Forge");
  return {
    enabled: settings.enabled === true,
    projectEndpoint: firstText(settings.projectEndpoint, "").trim(),
    agentName: firstText(
      settings.agentName,
      `plan-forge-${projectSlug(projectName)}`,
    ),
    agentDescription: firstText(
      settings.agentDescription,
      "Plan Forge external agent for observability and evaluation.",
    ),
    otelAgentId: firstText(
      projectConfig?.telemetry?.agentId,
      `plan-forge/${projectName}`,
    ),
    evaluationModel: firstText(
      settings.evaluationModel,
      env.FOUNDRY_EVALUATION_MODEL,
      env.AZURE_AI_MODEL_DEPLOYMENT_NAME,
    ),
    requestTimeoutMs: positiveNumber(
      settings.requestTimeoutMs,
      DEFAULT_REQUEST_TIMEOUT_MS,
      "foundry.requestTimeoutMs",
    ),
    pollIntervalMs: positiveNumber(
      settings.pollIntervalMs,
      DEFAULT_POLL_INTERVAL_MS,
      "foundry.pollIntervalMs",
    ),
    pollTimeoutMs: positiveNumber(
      settings.pollTimeoutMs,
      DEFAULT_POLL_TIMEOUT_MS,
      "foundry.pollTimeoutMs",
    ),
  };
}

function firstText(...values) {
  const value = values.find(
    (candidate) => candidate !== null
      && candidate !== undefined
      && String(candidate).trim(),
  );
  return String(value ?? "");
}

export function normalizeFoundryEndpoint(projectEndpoint) {
  let url;
  try {
    url = new URL(String(projectEndpoint || ""));
  } catch {
    throw new FoundryAdapterError(
      "foundry.projectEndpoint must be a valid absolute URL.",
      { code: "FOUNDRY_ENDPOINT_INVALID" },
    );
  }
  if (url.username || url.password) {
    throw new FoundryAdapterError(
      "foundry.projectEndpoint must not contain embedded credentials.",
      { code: "FOUNDRY_ENDPOINT_INVALID" },
    );
  }
  if (url.protocol !== "https:" && !(url.protocol === "http:" && LOCAL_HOSTS.has(url.hostname))) {
    throw new FoundryAdapterError(
      "foundry.projectEndpoint must use HTTPS (HTTP is allowed only for loopback tests).",
      { code: "FOUNDRY_ENDPOINT_INVALID" },
    );
  }
  if (url.search || url.hash) {
    throw new FoundryAdapterError(
      "foundry.projectEndpoint must not contain a query string or fragment.",
      { code: "FOUNDRY_ENDPOINT_INVALID" },
    );
  }
  url.pathname = url.pathname.replace(/\/+$/, "");
  return url.toString().replace(/\/$/, "");
}

export function validateFoundryAgentName(agentName) {
  const name = String(agentName || "");
  const pattern = /^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/;
  if (name.length > AGENT_NAME_MAX_LENGTH || !pattern.test(name)) {
    throw new FoundryAdapterError(
      "foundry.agentName must be 1-63 characters, begin and end with a letter or number, and contain only letters, numbers, or hyphens.",
      { code: "FOUNDRY_AGENT_NAME_INVALID" },
    );
  }
  return name;
}

export function foundryUrl(projectEndpoint, path) {
  const endpoint = normalizeFoundryEndpoint(projectEndpoint);
  return new URL(String(path).replace(/^\//, ""), `${endpoint}/`).toString();
}

export async function resolveFoundryAccessToken({
  accessToken = null,
  env = process.env,
  credential = null,
} = {}) {
  const supplied = String(accessToken || env.FOUNDRY_ACCESS_TOKEN || "").trim();
  if (supplied) return supplied;
  const activeCredential = credential ?? await createDefaultCredential();
  return acquireFoundryToken(activeCredential);
}

async function createDefaultCredential() {
  try {
    const { DefaultAzureCredential } = await import("@azure/identity");
    return new DefaultAzureCredential();
  } catch {
    throw new FoundryAdapterError(
      "Foundry credentials are unavailable. Set FOUNDRY_ACCESS_TOKEN or install and configure @azure/identity.",
      { code: "FOUNDRY_CREDENTIALS_UNAVAILABLE" },
    );
  }
}

async function acquireFoundryToken(credential) {
  try {
    const token = await credential.getToken(FOUNDRY_TOKEN_SCOPE);
    if (token?.token) return token.token;
  } catch {
    throw new FoundryAdapterError(
      "DefaultAzureCredential could not acquire a Foundry token.",
      { code: "FOUNDRY_TOKEN_UNAVAILABLE" },
    );
  }
  throw new FoundryAdapterError(
    "DefaultAzureCredential returned no Foundry token.",
    { code: "FOUNDRY_TOKEN_UNAVAILABLE" },
  );
}

function requestHeaders({ headers, body, token }) {
  return {
    Accept: "application/json",
    ...(body === undefined ? {} : { "Content-Type": "application/json" }),
    ...headers,
    Authorization: `Bearer ${token}`,
  };
}

function safeErrorDetail(error) {
  const detail = redactText(String(error?.message || ""));
  return detail.length <= ERROR_DETAIL_MAX_LENGTH
    ? detail
    : `${detail.slice(0, ERROR_DETAIL_MAX_LENGTH - 1)}…`;
}

export function foundryUnavailable(error, fallbackMessage = "Microsoft Foundry is unavailable.") {
  const message = error instanceof Error
    ? safeErrorDetail(error)
    : redactText(String(error || fallbackMessage));
  return redactValue({
    ok: false,
    status: "Unavailable",
    error: error?.code || "FOUNDRY_UNAVAILABLE",
    message: message || fallbackMessage,
    ...(error?.status ? { httpStatus: error.status } : {}),
  });
}

function redactCredentialValue(value, token) {
  if (typeof value === "string") return value.split(token).join("REDACTED");
  if (Array.isArray(value)) {
    return value.map((entry) => redactCredentialValue(entry, token));
  }
  if (value && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value).map(([key, entry]) => [
        key,
        redactCredentialValue(entry, token),
      ]),
    );
  }
  return value;
}

export function createFoundryClient({
  projectEndpoint,
  accessToken = null,
  credential = null,
  fetchImpl = globalThis.fetch,
  env = process.env,
  requestTimeoutMs = DEFAULT_REQUEST_TIMEOUT_MS,
} = {}) {
  const endpoint = normalizeFoundryEndpoint(projectEndpoint);
  if (typeof fetchImpl !== "function") {
    throw new FoundryAdapterError("A fetch implementation is required.", {
      code: "FOUNDRY_FETCH_UNAVAILABLE",
    });
  }

  async function fetchResponse(url, options) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), requestTimeoutMs);
    try {
      return await fetchImpl(url, {
        ...options,
        signal: controller.signal,
      });
    } catch (error) {
      if (controller.signal.aborted || error?.name === "AbortError") {
        throw new FoundryAdapterError(
          `Foundry request timed out after ${requestTimeoutMs} ms.`,
          { code: "FOUNDRY_TIMEOUT" },
        );
      }
      throw new FoundryAdapterError(
        `Foundry request failed: ${safeErrorDetail(error)}`,
        { code: "FOUNDRY_NETWORK" },
      );
    } finally {
      clearTimeout(timer);
    }
  }

  async function parseResponse(response) {
    const requestId = response.headers?.get?.("x-request-id") || null;
    if (!response.ok) {
      const code = response.status === HTTP_UNAUTHORIZED
        ? "FOUNDRY_UNAUTHORIZED"
        : response.status >= HTTP_SERVER_ERROR
          ? "FOUNDRY_UNAVAILABLE"
          : "FOUNDRY_HTTP_ERROR";
      throw new FoundryAdapterError(
        `Foundry request failed with HTTP ${response.status}.`,
        { code, status: response.status, requestId },
      );
    }

    const text = await response.text();
    if (!text) return null;
    try {
      return JSON.parse(text);
    } catch {
      throw new FoundryAdapterError(
        "Foundry returned an invalid JSON response.",
        { code: "FOUNDRY_INVALID_RESPONSE", status: response.status, requestId },
      );
    }
  }

  async function request(method, path, { headers = {}, body } = {}) {
    const token = await resolveFoundryAccessToken({ accessToken, env, credential });
    const response = await fetchResponse(foundryUrl(endpoint, path), {
      method,
      headers: requestHeaders({ headers, body, token }),
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    return redactCredentialValue(await parseResponse(response), token);
  }

  return {
    endpoint,
    request,
    url: (path) => foundryUrl(endpoint, path),
  };
}
