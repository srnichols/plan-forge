import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it, vi } from "vitest";
import { createCopilotSdkAdapter } from "../orchestrator/copilot-sdk-adapter.mjs";

const V1_PACKAGE = "@github/copilot-sdk";
const V2_PACKAGE = "@microsoft/copilot-sdk";

function packageMissing(name) {
  return Object.assign(
    new Error(`Cannot find package '${name}' imported from copilot-sdk-adapter.mjs`),
    { code: "ERR_MODULE_NOT_FOUND" },
  );
}

function fakeSdk({ runtime = null } = {}) {
  const calls = {
    clients: [],
    creates: [],
    resumes: [],
    runtimes: [],
  };

  class CopilotClient {
    constructor(options) {
      this.options = options;
      calls.clients.push(options);
    }

    async createSession(options) {
      calls.creates.push(options);
      return { sessionId: options.sessionId || "created-session" };
    }

    async resumeSession(sessionId, options) {
      calls.resumes.push({ sessionId, options });
      return { sessionId };
    }
  }

  const sdk = { CopilotClient };
  if (runtime) {
    sdk.RuntimeConnection = {
      forSpawnedStdio: vi.fn((options) => {
        calls.runtimes.push(options);
        return { kind: "spawned-stdio", ...options };
      }),
    };
  }
  return { calls, sdk };
}

function fakeRequest(overrides = {}) {
  return {
    model: "gpt-6-luna",
    cwd: "/workspace/project",
    clientInfo: {
      applicationName: "plan-forge",
      applicationVersion: "3.35.10",
      integrationName: "pforge-orchestrator",
    },
    onPermissionRequest: vi.fn(() => ({ kind: "approve-once" })),
    onEvent: vi.fn(),
    provider: null,
    sessionId: null,
    resume: false,
    autoTier: null,
    ...overrides,
  };
}

function adapterWith(importModule, versions = {}) {
  return createCopilotSdkAdapter({
    importModule,
    resolvePackageVersion: async (name) => versions[name] || null,
  });
}

describe("Copilot SDK package selection", () => {
  it("prefers @microsoft/copilot-sdk and loads lazily", async () => {
    const v2 = fakeSdk({ runtime: true });
    const v1 = fakeSdk();
    const importModule = vi.fn(async (name) => (
      name === V2_PACKAGE ? v2.sdk : v1.sdk
    ));
    const adapter = adapterWith(importModule, { [V2_PACKAGE]: "2.0.10" });

    expect(importModule).not.toHaveBeenCalled();
    await adapter.openSession(fakeRequest());
    expect(importModule).toHaveBeenCalledTimes(1);
    expect(importModule).toHaveBeenCalledWith(V2_PACKAGE);
  });

  it("falls back to @github/copilot-sdk only when v2 is not installed", async () => {
    const v1 = fakeSdk();
    const attempted = [];
    const adapter = adapterWith(async (name) => {
      attempted.push(name);
      if (name === V2_PACKAGE) throw packageMissing(V2_PACKAGE);
      return v1.sdk;
    }, { [V1_PACKAGE]: "1.0.24" });

    await adapter.openSession(fakeRequest());
    expect(attempted).toEqual([V2_PACKAGE, V1_PACKAGE]);
  });

  it("does not hide a broken installed v2 package with a v1 fallback", async () => {
    const importModule = vi.fn(async (name) => {
      if (name === V2_PACKAGE) {
        throw new Error("native runtime failed to load");
      }
      return fakeSdk().sdk;
    });
    const adapter = adapterWith(importModule);

    await expect(adapter.openSession(fakeRequest())).rejects.toMatchObject({
      code: "SDK_IMPORT_FAILED",
      message: expect.stringContaining(V2_PACKAGE),
    });
    expect(importModule).toHaveBeenCalledTimes(1);
  });

  it("returns a clear error when neither SDK package is installed", async () => {
    const adapter = adapterWith(async (name) => {
      throw packageMissing(name);
    });

    await expect(adapter.openSession(fakeRequest())).rejects.toMatchObject({
      code: "SDK_NOT_INSTALLED",
      message: expect.stringMatching(/not installed/i),
    });
  });
});

describe("Copilot SDK v1 compatibility", () => {
  it("preserves the v1 client, session, event, and permission shapes byte-for-byte", async () => {
    const v1 = fakeSdk();
    const adapter = adapterWith(async (name) => {
      if (name === V2_PACKAGE) throw packageMissing(V2_PACKAGE);
      return v1.sdk;
    }, { [V1_PACKAGE]: "1.0.24" });
    const request = fakeRequest({ autoTier: "intelligence" });

    await adapter.openSession(request);

    expect(v1.calls.clients).toEqual([{
      useLoggedInUser: true,
      workingDirectory: request.cwd,
      clientInfo: request.clientInfo,
    }]);
    expect(v1.calls.creates).toEqual([{
      model: request.model,
      onPermissionRequest: request.onPermissionRequest,
      onEvent: request.onEvent,
      workingDirectory: request.cwd,
      autoTier: "intelligence",
    }]);
  });

  it("preserves the v1 pinned-session and resume argument positions", async () => {
    const v1 = fakeSdk();
    const adapter = adapterWith(async (name) => {
      if (name === V2_PACKAGE) throw packageMissing(V2_PACKAGE);
      return v1.sdk;
    });

    await adapter.openSession(fakeRequest({
      sessionId: "fixed-session",
    }));
    await adapter.openSession(fakeRequest({
      sessionId: "resume-session",
      resume: true,
    }));

    expect(v1.calls.creates[0].sessionId).toBe("fixed-session");
    expect(v1.calls.resumes[0]).toMatchObject({
      sessionId: "resume-session",
      options: {
        model: "gpt-6-luna",
        workingDirectory: "/workspace/project",
      },
    });
    expect(v1.calls.resumes[0].options).not.toHaveProperty("sessionId");
  });

  it("preserves the v1 model-discovery client shape without a working directory", async () => {
    const v1 = fakeSdk();
    const adapter = adapterWith(async (name) => {
      if (name === V2_PACKAGE) throw packageMissing(V2_PACKAGE);
      return v1.sdk;
    });
    const clientInfo = { applicationName: "plan-forge" };

    await adapter.createClient({ clientInfo });

    expect(v1.calls.clients).toEqual([{
      useLoggedInUser: true,
      clientInfo,
    }]);
  });
});

describe("Copilot SDK v2 normalization", () => {
  it("builds coding-agent, spawned-stdio, and nested session options", async () => {
    const v2 = fakeSdk({ runtime: true });
    const adapter = adapterWith(async () => v2.sdk);
    const request = fakeRequest({ autoTier: "balance" });

    await adapter.openSession(request);

    expect(v2.calls.runtimes).toEqual([{ workingDirectory: request.cwd }]);
    expect(v2.calls.clients).toEqual([{
      mode: "coding-agent",
      runtime: {
        kind: "spawned-stdio",
        workingDirectory: request.cwd,
      },
      github: { useLoggedInUser: true },
      clientInfo: request.clientInfo,
    }]);
    expect(v2.calls.creates[0]).toMatchObject({
      model: request.model,
      workingDirectory: request.cwd,
      autoTier: "balance",
      permissions: {
        onRequest: expect.any(Function),
      },
      events: {
        onEvent: expect.any(Function),
      },
    });
    expect(v2.calls.creates[0]).not.toHaveProperty("onPermissionRequest");
    expect(v2.calls.creates[0]).not.toHaveProperty("onEvent");
  });

  it("normalizes v2 event and permission envelopes to the v1 worker callbacks", async () => {
    const v2 = fakeSdk({ runtime: true });
    const adapter = adapterWith(async () => v2.sdk);
    const request = fakeRequest();

    await adapter.openSession(request);

    const options = v2.calls.creates[0];
    options.events.onEvent({
      eventType: "assistant.message",
      payload: { content: "done" },
    });
    const invocation = { sessionId: "session-1" };
    options.permissions.onRequest({
      permissionRequest: {
        kind: "mcp",
        serverName: "memory",
        toolName: "search",
      },
    }, invocation);

    expect(request.onEvent).toHaveBeenCalledWith({
      type: "assistant.message",
      data: { content: "done" },
    });
    expect(request.onPermissionRequest).toHaveBeenCalledWith({
      kind: "mcp",
      serverName: "memory",
      toolName: "search",
    }, invocation);
  });

  it("keeps v2 event objects already in the common shape unchanged", async () => {
    const v2 = fakeSdk({ runtime: true });
    const adapter = adapterWith(async () => v2.sdk);
    const request = fakeRequest();
    const event = {
      type: "assistant.usage",
      data: { inputTokens: 12 },
    };

    await adapter.openSession(request);
    v2.calls.creates[0].events.onEvent(event);

    expect(request.onEvent).toHaveBeenCalledWith(event);
  });
});

describe("Copilot SDK diagnostics", () => {
  it("reports the loaded package, version, and deprecated status", async () => {
    const v1 = fakeSdk();
    const adapter = adapterWith(async (name) => {
      if (name === V2_PACKAGE) throw packageMissing(V2_PACKAGE);
      return v1.sdk;
    }, { [V1_PACKAGE]: "1.0.24" });

    await expect(adapter.describePackage()).resolves.toEqual({
      package: V1_PACKAGE,
      version: "1.0.24",
      deprecated: true,
    });
  });

  it("reports v2 as the non-deprecated package", async () => {
    const v2 = fakeSdk({ runtime: true });
    const adapter = adapterWith(async () => v2.sdk, {
      [V2_PACKAGE]: "2.0.10",
    });

    await expect(adapter.describePackage()).resolves.toEqual({
      package: V2_PACKAGE,
      version: "2.0.10",
      deprecated: false,
    });
  });
});

describe("Guard: SDK consumers use the compatibility seam", () => {
  it.each([
    "sdk-worker.mjs",
    "copilot-live-models.mjs",
  ])("%s does not import an SDK package directly", (fileName) => {
    const testDirectory = dirname(fileURLToPath(import.meta.url));
    const source = readFileSync(
      join(testDirectory, "..", "orchestrator", fileName),
      "utf8",
    );
    expect(source).not.toMatch(/import\(["']@(?:github|microsoft)\/copilot-sdk["']\)/);
  });
});
