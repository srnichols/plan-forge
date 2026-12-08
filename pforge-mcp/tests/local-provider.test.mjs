import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { createServer } from "node:http";

import {
  API_ALLOWED_ROLES,
  detectApiProvider,
  probeQuorumModelAvailability,
  setSecretsLoader,
  spawnWorker,
} from "../orchestrator.mjs";
import { priceSlice } from "../cost-service.mjs";

const LOCAL_ENV_KEYS = [
  "PFORGE_LOCAL_BASE_URL",
  "PFORGE_LOCAL_API_KEY",
  "PFORGE_LOCAL_TIMEOUT_MS",
];
const LOG_METHODS = ["debug", "error", "info", "log", "warn"];

let savedEnv;
let servers;

beforeEach(() => {
  savedEnv = Object.fromEntries(LOCAL_ENV_KEYS.map((key) => [key, process.env[key]]));
  for (const key of LOCAL_ENV_KEYS) delete process.env[key];
  setSecretsLoader(() => null);
  servers = [];
});

afterEach(async () => {
  for (const server of servers.splice(0).reverse()) {
    server.closeAllConnections?.();
    await new Promise((resolveClose) => server.close(resolveClose));
  }
  setSecretsLoader(null);
  for (const [key, value] of Object.entries(savedEnv)) {
    if (value === undefined) delete process.env[key];
    else process.env[key] = value;
  }
  vi.restoreAllMocks();
});

async function startServer({ response, status = 200, holdOpen = false } = {}) {
  const requests = [];
  const server = createServer(async (request, responseStream) => {
    const chunks = [];
    for await (const chunk of request) chunks.push(chunk);
    requests.push({
      method: request.method,
      url: request.url,
      headers: request.headers,
      body: Buffer.concat(chunks).toString("utf8"),
    });
    if (holdOpen) return;
    responseStream.writeHead(status, { "Content-Type": "application/json" });
    responseStream.end(JSON.stringify(response ?? {
      model: "fixture-model",
      choices: [{ message: { content: "ok" } }],
      usage: { prompt_tokens: 1, completion_tokens: 1 },
    }));
  });
  servers.push(server);
  await new Promise((resolveListen, rejectListen) => {
    server.once("error", rejectListen);
    server.listen(0, "127.0.0.1", () => {
      server.off("error", rejectListen);
      resolveListen();
    });
  });
  const address = server.address();
  return {
    baseUrl: `http://127.0.0.1:${address.port}/v1`,
    requests,
  };
}

describe("local provider detection", () => {
  it("activates without a key using the documented endpoint and timeout defaults", () => {
    const provider = detectApiProvider("local/qwen2.5:7b");
    expect(provider).toMatchObject({
      name: "local",
      baseUrl: "http://127.0.0.1:11434/v1",
      apiKey: null,
      timeout: 300_000,
    });
  });

  it("normalizes a configured http base URL and timeout", () => {
    process.env.PFORGE_LOCAL_BASE_URL = "http://127.0.0.1:12345/v1/";
    process.env.PFORGE_LOCAL_TIMEOUT_MS = "4250";
    expect(detectApiProvider("local/model")).toMatchObject({
      baseUrl: "http://127.0.0.1:12345/v1",
      timeout: 4250,
    });
  });

  it.each([
    "not-a-url",
    "ftp://127.0.0.1:11434/v1",
    "file:///tmp/model",
    "http://user:secret@127.0.0.1:11434/v1",
  ])("rejects an unsafe or malformed base URL: %s", (baseUrl) => {
    process.env.PFORGE_LOCAL_BASE_URL = baseUrl;
    expect(detectApiProvider("local/model")).toBeNull();
    expect(() => spawnWorker("review", { model: "local/model", role: "reviewer" }))
      .toThrow(/PFORGE_LOCAL_BASE_URL.*http/i);
  });

  it("falls back to the documented timeout when the override is invalid", () => {
    process.env.PFORGE_LOCAL_TIMEOUT_MS = "not-a-timeout";
    expect(detectApiProvider("local/model")?.timeout).toBe(300_000);
  });
});

describe("local provider requests", () => {
  it("posts a non-streaming OpenAI-compatible request without authorization when no key is set", async () => {
    const fixture = await startServer({
      response: {
        model: "served-qwen",
        choices: [{ message: { content: "review complete" } }],
        usage: { prompt_tokens: 12, completion_tokens: 3 },
      },
    });
    process.env.PFORGE_LOCAL_BASE_URL = fixture.baseUrl;

    const result = await spawnWorker("review this code", {
      model: "local/qwen2.5:7b",
      role: "reviewer",
    });

    expect(result.output).toBe("review complete");
    expect(result.tokens).toMatchObject({
      tokens_in: 12,
      tokens_out: 3,
      provider: "local",
    });
    expect(result.cost).toEqual({ cost_usd: 0, source: "local" });
    expect(fixture.requests).toHaveLength(1);
    expect(fixture.requests[0]).toMatchObject({
      method: "POST",
      url: "/v1/chat/completions",
    });
    expect(fixture.requests[0].headers.authorization).toBeUndefined();
    expect(JSON.parse(fixture.requests[0].body)).toMatchObject({
      model: "qwen2.5:7b",
      stream: false,
    });
  });

  it("adds optional bearer authorization when a local API key is configured", async () => {
    const fixture = await startServer();
    process.env.PFORGE_LOCAL_BASE_URL = fixture.baseUrl;
    process.env.PFORGE_LOCAL_API_KEY = "local-test-key";

    await spawnWorker("analyze", { model: "local/model", role: "analysis" });

    expect(fixture.requests[0].headers.authorization).toBe("Bearer local-test-key");
  });

  it("returns null for all unreported token fields and prices the result as local", async () => {
    const fixture = await startServer({
      response: {
        model: "local-model",
        choices: [{ message: { content: "ok" } }],
      },
    });
    process.env.PFORGE_LOCAL_BASE_URL = fixture.baseUrl;

    const result = await spawnWorker("dry run", {
      model: "local/local-model",
      role: "quorum-dry-run",
    });

    expect(result.tokens).toMatchObject({
      tokens_in: null,
      tokens_out: null,
      reasoning_tokens: null,
      provider: "local",
    });
    const priced = priceSlice(result.tokens, result.worker);
    expect(priced.cost_usd).toBe(0);
    expect(priced.source).toBe("local");
    expect(priced.cost_breakdown.authoritative_source).toBe("local");
  });

  it("returns a structured timeout using the local timeout override", async () => {
    const fixture = await startServer({ holdOpen: true });
    process.env.PFORGE_LOCAL_BASE_URL = fixture.baseUrl;
    process.env.PFORGE_LOCAL_TIMEOUT_MS = "20";

    const result = await spawnWorker("review slowly", {
      model: "local/slow-model",
      role: "reviewer",
    });

    expect(result).toMatchObject({
      exitCode: -1,
      timedOut: true,
      worker: "api-local",
      cost: { cost_usd: 0, source: "local" },
    });
    expect(result.stderr).toMatch(/timed out after 20ms/i);
    expect(result.tokens).toMatchObject({
      tokens_in: null,
      tokens_out: null,
      reasoning_tokens: null,
      provider: "local",
    });
    expect(fixture.requests).toHaveLength(1);
  });

  it("does not write the API key or prompt to any console log line", async () => {
    const fixture = await startServer();
    const keyCanary = "pf-local-key-canary";
    const promptCanary = "pf-local-prompt-canary";
    process.env.PFORGE_LOCAL_BASE_URL = fixture.baseUrl;
    process.env.PFORGE_LOCAL_API_KEY = keyCanary;
    const spies = LOG_METHODS.map((method) =>
      vi.spyOn(console, method).mockImplementation(() => {})
    );

    await spawnWorker(promptCanary, { model: "local/model", role: "analysis" });

    const logText = spies.flatMap((spy) => spy.mock.calls).flat().join("\n");
    expect(logText).not.toContain(keyCanary);
    expect(logText).not.toContain(promptCanary);
  });

  it("does not propagate a local endpoint error body that echoes credentials or prompts", async () => {
    const keyCanary = "pf-error-key-canary";
    const promptCanary = "pf-error-prompt-canary";
    const fixture = await startServer({
      status: 400,
      response: { echoed: `${keyCanary}:${promptCanary}` },
    });
    process.env.PFORGE_LOCAL_BASE_URL = fixture.baseUrl;
    process.env.PFORGE_LOCAL_API_KEY = keyCanary;

    let thrownError;
    try {
      await spawnWorker(promptCanary, {
        model: "local/model",
        role: "analysis",
      });
      expect.unreachable("the local API error should reject");
    } catch (error) {
      thrownError = error;
    }
    expect(thrownError.message).toContain("API error 400");
    expect(thrownError.message).not.toContain(keyCanary);
    expect(thrownError.message).not.toContain(promptCanary);
  });
});

describe("local provider role boundary", () => {
  it("advertises local quorum members without claiming metered provider billing", () => {
    expect(probeQuorumModelAvailability("local/model")).toMatchObject({
      model: "local/model",
      available: true,
      via: "api",
      provider: "local",
      billing: "Local endpoint (no provider API charge)",
    });
  });

  it("allows API roles other than image", async () => {
    const fixture = await startServer();
    process.env.PFORGE_LOCAL_BASE_URL = fixture.baseUrl;
    const allowedRoles = [...API_ALLOWED_ROLES].filter((role) => role !== "image");

    for (const role of allowedRoles) {
      await expect(spawnWorker("review", { model: "local/model", role }))
        .resolves.toMatchObject({ worker: "api-local", exitCode: 0 });
    }
    expect(fixture.requests).toHaveLength(allowedRoles.length);
  });

  it.each([null, "code", "execute", "image"])(
    "fails slice execution fast for role %s before making a request",
    (role) => {
      try {
        spawnWorker("execute this slice", {
          model: "local/model",
          role,
        });
        expect.unreachable("local slice execution should be rejected");
      } catch (error) {
        expect(error.message).toContain("reviewer");
        expect(error.message).toContain("analysis");
        expect(error.message).toContain("quorum-dry-run");
      }
    }
  );

  it("does not let an explicit CLI worker override the local execution boundary", () => {
    expect(() => spawnWorker("execute this slice", {
      model: "local/model",
      worker: "gh-copilot",
      role: "code",
    })).toThrow(/primary code-writing worker/i);
  });
});
