import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { createServer } from "node:http";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { randomUUID } from "node:crypto";

import { CONFIG_SCHEMA } from "../capabilities.mjs";
import { getFoundryAuthScope, setSecretsLoader, spawnWorker } from "../orchestrator.mjs";
import { getPricing, priceSlice } from "../cost-service.mjs";

const AZURE_ENV_KEYS = [
  "AZURE_OPENAI_API_KEY",
  "AZURE_OPENAI_ENDPOINT",
  "AZURE_AUTH_MODE",
];

let savedEnv;
let servers;
let projectDirs;

beforeEach(() => {
  savedEnv = Object.fromEntries(AZURE_ENV_KEYS.map((key) => [key, process.env[key]]));
  for (const key of AZURE_ENV_KEYS) delete process.env[key];
  setSecretsLoader(() => null);
  servers = [];
  projectDirs = [];
});

afterEach(async () => {
  for (const server of servers.splice(0).reverse()) {
    server.closeAllConnections?.();
    await new Promise((resolveClose) => server.close(resolveClose));
  }
  for (const projectDir of projectDirs) rmSync(projectDir, { recursive: true, force: true });
  setSecretsLoader(null);
  for (const [key, value] of Object.entries(savedEnv)) {
    if (value === undefined) delete process.env[key];
    else process.env[key] = value;
  }
});

async function startServer(responseBody) {
  const requests = [];
  const server = createServer(async (request, response) => {
    const chunks = [];
    for await (const chunk of request) chunks.push(chunk);
    requests.push({
      url: request.url,
      headers: request.headers,
      body: Buffer.concat(chunks).toString("utf8"),
    });
    response.writeHead(200, { "Content-Type": "application/json" });
    response.end(JSON.stringify(responseBody));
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
    endpoint: `http://127.0.0.1:${address.port}`,
    requests,
  };
}

function makeProject(config = {}) {
  const projectDir = join(tmpdir(), `pforge-azure-router-${randomUUID()}`);
  mkdirSync(projectDir, { recursive: true });
  writeFileSync(join(projectDir, ".forge.json"), JSON.stringify(config), "utf8");
  projectDirs.push(projectDir);
  return projectDir;
}

function withCwd(cwd, action) {
  const originalCwd = process.cwd;
  process.cwd = () => cwd;
  try {
    return action();
  } finally {
    process.cwd = originalCwd;
  }
}

describe("Azure served-model attribution", () => {
  it("preserves the requested deployment while recording the served model", async () => {
    const fixture = await startServer({
      model: "gpt-4.1-2025-04-14",
      choices: [{ message: { content: "routed" } }],
      usage: { prompt_tokens: 20, completion_tokens: 5 },
    });
    process.env.AZURE_OPENAI_API_KEY = "azure-test-key";
    process.env.AZURE_OPENAI_ENDPOINT = fixture.endpoint;

    const result = await spawnWorker("analyze", {
      model: "azure/router-deployment",
      role: "analysis",
    });

    expect(result.model).toBe("gpt-4.1-2025-04-14");
    expect(result.tokens).toMatchObject({
      model: "gpt-4.1-2025-04-14",
      deployment: "router-deployment",
      provider: "microsoft-foundry",
    });
    expect(fixture.requests[0].url).toBe("/openai/v1/chat/completions");
    expect(JSON.parse(fixture.requests[0].body).model).toBe("router-deployment");
  });

  it("prices a router response by the served registry model plus a configured fee", () => {
    const projectDir = makeProject({
      pricing: {
        azureRouter: {
          inputFeePerMTokens: 0.14,
          asOf: "2026-12-07",
        },
      },
    });

    const result = withCwd(projectDir, () => priceSlice({
      provider: "microsoft-foundry",
      deployment: "router-deployment",
      model: "gpt-4.1-2025-04-14",
      tokens_in: 1_000_000,
      tokens_out: 100,
    }));
    const servedPricing = getPricing("gpt-4.1");

    expect(result.model).toBe("gpt-4.1");
    expect(result.cost_usd).toBeCloseTo(
      (servedPricing.input * 1_000_000) +
      (servedPricing.output * 100) +
      0.14,
      6
    );
    expect(result.routerFee).toBe(0.14);
    expect(result.routerFeeAsOf).toBe("2026-12-07");
    expect(result.cost_breakdown.azure_router_fee).toBe(0.14);
  });

  it("reports an unknown router fee instead of guessing when the configured fee is null", () => {
    const projectDir = makeProject({
      pricing: {
        azureRouter: {
          inputFeePerMTokens: null,
          asOf: "2026-12-07",
        },
      },
    });

    const result = withCwd(projectDir, () => priceSlice({
      provider: "microsoft-foundry",
      deployment: "router-deployment",
      model: "gpt-4.1-2025-04-14",
      tokens_in: 1_000,
      tokens_out: 0,
    }));

    expect(result.routerFee).toBe("unknown");
    expect(result.routerFeeAsOf).toBe("2026-12-07");
    expect(result.cost_usd).toBeCloseTo(getPricing("gpt-4.1").input * 1_000, 6);
  });

  it("keeps a non-router deployment's cost unchanged", () => {
    const result = priceSlice({
      provider: "microsoft-foundry",
      deployment: "gpt-4.1",
      model: "gpt-4.1",
      tokens_in: 1_000,
      tokens_out: 100,
    });
    const pricing = getPricing("gpt-4.1");

    expect(result.cost_usd).toBeCloseTo(
      (pricing.input * 1_000) + (pricing.output * 100),
      6
    );
    expect(result).not.toHaveProperty("routerFee");
    expect(result).not.toHaveProperty("routerFeeAsOf");
  });
});

describe("Azure Entra scope configuration", () => {
  it("keeps the Azure OpenAI commercial and Government defaults unchanged", () => {
    expect(getFoundryAuthScope("https://resource.openai.azure.com/")).toBe(
      "https://cognitiveservices.azure.com/.default"
    );
    expect(getFoundryAuthScope("https://resource.openai.azure.us/")).toBe(
      "https://cognitiveservices.azure.us/.default"
    );
  });

  it("allows an explicit override for Foundry resource and project endpoints", () => {
    const projectDir = makeProject({
      azure: { entraScope: "https://ai.azure.com/.default" },
    });

    withCwd(projectDir, () => {
      expect(getFoundryAuthScope("https://resource.services.ai.azure.com/")).toBe(
        "https://ai.azure.com/.default"
      );
    });
  });

  it("documents the dated pricing and Entra scope defaults in the config schema", () => {
    const azure = CONFIG_SCHEMA.properties.azure;
    const router = CONFIG_SCHEMA.properties.pricing.properties.azureRouter;
    expect(azure.properties.entraScope.default).toBe(
      "https://cognitiveservices.azure.com/.default"
    );
    expect(router.properties.inputFeePerMTokens.default).toBeNull();
    expect(router.properties.asOf.default).toBe("2026-12-07");
  });
});
