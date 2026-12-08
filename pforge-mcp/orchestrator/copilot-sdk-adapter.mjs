import { existsSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";

const V2_PACKAGE = "@microsoft/copilot-sdk";
const V1_PACKAGE = "@github/copilot-sdk";
const require = createRequire(import.meta.url);

export const SDK_AUTO_TIERS = Object.freeze([
  "efficiency",
  "balance",
  "intelligence",
  "fast",
]);

function importSdkModule(packageName) {
  return import(packageName);
}

function isMissingPackage(error, packageName) {
  const message = String(error?.message || "");
  return (error?.code === "ERR_MODULE_NOT_FOUND" || error?.code === "MODULE_NOT_FOUND")
    && message.includes(packageName);
}

function importFailure(packageName, error) {
  return Object.assign(
    new Error(`${packageName} could not be loaded: ${String(error?.message || error)}`),
    { code: "SDK_IMPORT_FAILED", cause: error },
  );
}

function packagesMissingFailure() {
  return Object.assign(
    new Error(`${V2_PACKAGE} and ${V1_PACKAGE} are not installed`),
    { code: "SDK_NOT_INSTALLED" },
  );
}

function readInstalledPackageVersion(packageName) {
  let directory;
  try {
    directory = dirname(require.resolve(packageName));
  } catch {
    return null;
  }

  while (directory !== dirname(directory)) {
    const manifestPath = join(directory, "package.json");
    if (existsSync(manifestPath)) {
      const manifest = JSON.parse(readFileSync(manifestPath, "utf8"));
      if (manifest.name === packageName) return manifest.version || null;
    }
    directory = dirname(directory);
  }
  return null;
}

function normalizeEvent(event) {
  if (event?.type && event.data !== undefined) return event;
  const type = event?.eventType ?? event?.event_type;
  const data = event?.payload ?? event?.event;
  return typeof type === "string" && data !== undefined ? { type, data } : event;
}

function normalizePermissionRequest(request) {
  return request?.permissionRequest ?? request;
}

function buildV1ClientOptions({ cwd, clientInfo }) {
  const options = { useLoggedInUser: true };
  if (cwd) options.workingDirectory = cwd;
  if (clientInfo) options.clientInfo = clientInfo;
  return options;
}

function buildV2ClientOptions({ sdk, cwd, clientInfo }) {
  if (typeof sdk.RuntimeConnection?.forSpawnedStdio !== "function") {
    throw Object.assign(
      new Error(`${V2_PACKAGE} does not expose RuntimeConnection.forSpawnedStdio`),
      { code: "SDK_INCOMPATIBLE" },
    );
  }
  return {
    mode: "coding-agent",
    runtime: sdk.RuntimeConnection.forSpawnedStdio(
      cwd ? { workingDirectory: cwd } : {},
    ),
    github: { useLoggedInUser: true },
    clientInfo,
  };
}

function buildV1SessionOptions(request) {
  const options = {
    model: request.model,
    onPermissionRequest: request.onPermissionRequest,
    onEvent: request.onEvent,
    workingDirectory: request.cwd,
  };
  if (SDK_AUTO_TIERS.includes(request.autoTier)) options.autoTier = request.autoTier;
  return request.sessionId && !request.resume
    ? { ...options, sessionId: request.sessionId }
    : options;
}

function buildV2SessionOptions(request) {
  const options = {
    model: request.model,
    workingDirectory: request.cwd,
  };
  if (SDK_AUTO_TIERS.includes(request.autoTier)) options.autoTier = request.autoTier;
  if (typeof request.onPermissionRequest === "function") {
    options.permissions = {
      onRequest: (permission, invocation) => (
        request.onPermissionRequest(
          normalizePermissionRequest(permission),
          invocation,
        )
      ),
    };
  }
  if (typeof request.onEvent === "function") {
    options.events = {
      onEvent: (event) => request.onEvent(normalizeEvent(event)),
    };
  }
  if (request.sessionId && !request.resume) options.sessionId = request.sessionId;
  return options;
}

function buildClient(loaded, request) {
  const { CopilotClient } = loaded.sdk;
  if (typeof CopilotClient !== "function") {
    throw Object.assign(
      new Error(`${loaded.packageName} does not expose CopilotClient`),
      { code: "SDK_INCOMPATIBLE" },
    );
  }
  const options = loaded.generation === 2
    ? buildV2ClientOptions({ sdk: loaded.sdk, ...request })
    : buildV1ClientOptions(request);
  return new CopilotClient(options);
}

async function stopClientAfterSetupFailure(client) {
  if (typeof client?.stop !== "function") return;
  try {
    await client.stop();
  } catch {
    if (typeof client.forceStop === "function") {
      try { await client.forceStop(); } catch { /* best effort */ }
    }
  }
}

/**
 * Create an SDK adapter with injectable package loading for tests.
 * Package imports remain lazy until the first client/session request.
 */
export function createCopilotSdkAdapter({
  importModule = importSdkModule,
  resolvePackageVersion = readInstalledPackageVersion,
} = {}) {
  let loadedPromise;

  async function loadPackage() {
    for (const candidate of [
      { packageName: V2_PACKAGE, generation: 2, deprecated: false },
      { packageName: V1_PACKAGE, generation: 1, deprecated: true },
    ]) {
      let sdk;
      try {
        sdk = await importModule(candidate.packageName);
      } catch (error) {
        if (isMissingPackage(error, candidate.packageName)) continue;
        throw importFailure(candidate.packageName, error);
      }
      const version = await resolvePackageVersion(candidate.packageName);
      return { ...candidate, sdk, version };
    }
    throw packagesMissingFailure();
  }

  function getLoadedPackage() {
    loadedPromise ??= loadPackage();
    return loadedPromise;
  }

  async function createClient(request) {
    const loaded = await getLoadedPackage();
    return buildClient(loaded, request);
  }

  async function openSession(request) {
    const loaded = await getLoadedPackage();
    const client = buildClient(loaded, request);
    const options = loaded.generation === 2
      ? buildV2SessionOptions(request)
      : buildV1SessionOptions(request);
    try {
      const session = request.resume && request.sessionId
        ? await client.resumeSession(request.sessionId, options)
        : await client.createSession(options);
      return { session, client };
    } catch (error) {
      await stopClientAfterSetupFailure(client);
      throw error;
    }
  }

  async function describePackage() {
    const { packageName, version, deprecated } = await getLoadedPackage();
    return { package: packageName, version, deprecated };
  }

  return { createClient, describePackage, openSession };
}

const defaultAdapter = createCopilotSdkAdapter();

export function createCopilotSdkClient(options) {
  return defaultAdapter.createClient(options);
}

export function openCopilotSdkSession(options) {
  return defaultAdapter.openSession(options);
}

export function describeSdkPackage() {
  return defaultAdapter.describePackage();
}
