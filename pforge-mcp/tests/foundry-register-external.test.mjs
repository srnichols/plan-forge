import { createServer } from "node:http";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import madge from "madge";
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  FOUNDRY_API_VERSION,
  FOUNDRY_EXTERNAL_AGENT_FEATURE,
  FOUNDRY_TOKEN_SCOPE,
  createFoundryClient,
  resolveFoundryAccessToken,
} from "../foundry/client.mjs";
import { registerExternalAgent } from "../foundry/register.mjs";
import { runFoundryEvaluation, runFoundryEvaluationCli } from "../foundry/evals.mjs";
import { CLI_SCHEMA, CONFIG_SCHEMA } from "../capabilities/schemas.mjs";

const TEST_DIR = dirname(fileURLToPath(import.meta.url));
const PACKAGE_ROOT = resolve(TEST_DIR, "..");
const REPO_ROOT = resolve(PACKAGE_ROOT, "..");
const TEST_TOKEN = "foundry-canary-token-that-must-not-leak";
const projects = [];
const servers = [];

afterEach(async () => {
  for (const server of servers.splice(0)) {
    await new Promise((resolveClose) => server.close(resolveClose));
  }
  for (const project of projects.splice(0)) {
    rmSync(project, { recursive: true, force: true });
  }
});

function project({ foundry = {}, telemetry = {}, projectName = "Plan Forge" } = {}) {
  const root = mkdtempSync(join(tmpdir(), "pf-foundry-adapter-"));
  projects.push(root);
  mkdirSync(join(root, "docs", "plans"), { recursive: true });
  writeFileSync(
    join(root, ".forge.json"),
    JSON.stringify({ projectName, telemetry, foundry }),
    "utf8",
  );
  return root;
}

async function fakeFoundry(handler) {
  const requests = [];
  const server = createServer(async (request, response) => {
    const chunks = [];
    for await (const chunk of request) chunks.push(chunk);
    const rawBody = Buffer.concat(chunks).toString("utf8");
    const body = rawBody ? JSON.parse(rawBody) : null;
    requests.push({
      method: request.method,
      path: request.url,
      headers: request.headers,
      body,
    });
    await handler({ request, response, body, requests });
  });
  servers.push(server);
  await new Promise((resolveListen) => server.listen(0, "127.0.0.1", resolveListen));
  const address = server.address();
  return {
    endpoint: `http://127.0.0.1:${address.port}/api/projects/test-project`,
    requests,
  };
}

function json(response, status, body) {
  response.writeHead(status, { "Content-Type": "application/json" });
  response.end(JSON.stringify(body));
}

function configuredProject(endpoint, overrides = {}) {
  return project({
    foundry: {
      enabled: true,
      projectEndpoint: endpoint,
      evaluationModel: "eval-model",
      requestTimeoutMs: 500,
      pollIntervalMs: 1,
      pollTimeoutMs: 100,
      ...overrides,
    },
    telemetry: { agentId: "plan-forge/test-project" },
  });
}

function writeEvaluationRun(root, runId = "run-1") {
  const plan = "docs/plans/Phase-EVAL-PLAN.md";
  writeFileSync(join(root, plan), [
    "# Evaluation plan",
    "",
    "### Slice 1 — Build adapter [sequential]",
    "",
    "1. Build the Foundry adapter.",
    "",
  ].join("\n"), "utf8");

  const runDir = join(root, ".forge", "runs", runId);
  mkdirSync(runDir, { recursive: true });
  writeFileSync(join(runDir, "run.json"), JSON.stringify({ plan }), "utf8");
  const slice = {
    number: "1",
    status: "passed",
    gateStatus: "passed",
    model: "worker-model",
    attempts: 1,
    cost_usd: 0.1,
    duration: 1000,
    scopeViolations: [],
    routing: { source: "default" },
    tokens: { codeChanges: { filesChanged: 2 } },
  };
  writeFileSync(join(runDir, "slice-1.json"), JSON.stringify(slice), "utf8");
  writeFileSync(join(runDir, "summary.json"), JSON.stringify({ sliceResults: [slice] }), "utf8");
  writeFileSync(join(runDir, "slice-1-log.txt"), [
    "=== STDOUT ===",
    "The adapter is ready with ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmn",
    "=== STDERR ===",
  ].join("\n"), "utf8");
  return runId;
}

function foundryClient(endpoint, options = {}) {
  return createFoundryClient({
    projectEndpoint: endpoint,
    accessToken: TEST_TOKEN,
    requestTimeoutMs: 500,
    ...options,
  });
}

describe("Foundry external-agent registration", () => {
  it("dry-run is the default and sends no request or credential to Foundry", async () => {
    const fake = await fakeFoundry(({ response }) => json(response, 500, {}));
    const root = configuredProject(fake.endpoint);

    const result = await registerExternalAgent({ cwd: root });

    expect(result).toMatchObject({
      ok: true,
      status: "DryRun",
      dryRun: true,
    });
    expect(result.request.method).toBe("POST");
    expect(result.request.headers).toMatchObject({
      "Foundry-Features": FOUNDRY_EXTERNAL_AGENT_FEATURE,
      Authorization: "Bearer [REDACTED]",
    });
    expect(result.request.url).toContain(`api-version=${FOUNDRY_API_VERSION}`);
    expect(result.request.body).toEqual({
      description: expect.any(String),
      definition: {
        kind: "external",
        otel_agent_id: "plan-forge/test-project",
      },
    });
    expect(fake.requests).toHaveLength(0);
    expect(JSON.stringify(result)).not.toContain(TEST_TOKEN);
  });

  it("applies the preview-gated external-agent definition", async () => {
    const fake = await fakeFoundry(({ request, response }) => {
      if (request.method === "POST") {
        json(response, 201, {
          id: "agent-1",
          name: "plan-forge-plan-forge",
          definition: { kind: "external", otel_agent_id: "plan-forge/test-project" },
          echoed: TEST_TOKEN,
        });
        return;
      }
      json(response, 404, {});
    });
    const root = configuredProject(fake.endpoint);

    const result = await registerExternalAgent({
      cwd: root,
      apply: true,
      client: foundryClient(fake.endpoint),
    });

    expect(result).toMatchObject({
      ok: true,
      status: "Registered",
    });
    expect(JSON.stringify(result)).not.toContain(TEST_TOKEN);
    expect(fake.requests).toHaveLength(1);
    expect(fake.requests[0].path).toMatch(/\/agents\/[^/]+\/versions\?api-version=v1$/);
    expect(fake.requests[0].headers.authorization).toBe(`Bearer ${TEST_TOKEN}`);
    expect(fake.requests[0].headers["foundry-features"]).toBe(FOUNDRY_EXTERNAL_AGENT_FEATURE);
    expect(fake.requests[0].body.definition).toEqual({
      kind: "external",
      otel_agent_id: "plan-forge/test-project",
    });
  });

  it("explains disabled or incomplete configuration as Unavailable without a request", async () => {
    const fake = await fakeFoundry(({ response }) => json(response, 500, {}));
    const root = project({ foundry: { enabled: false, projectEndpoint: fake.endpoint } });

    const result = await registerExternalAgent({ cwd: root, apply: true });

    expect(result).toMatchObject({
      ok: false,
      status: "Unavailable",
      error: "FOUNDRY_DISABLED",
    });
    expect(result.message).toMatch(/foundry\.enabled/i);
    expect(fake.requests).toHaveLength(0);
  });

  it.each([401, 503])("maps HTTP %s registration failures to Unavailable", async (status) => {
    const fake = await fakeFoundry(({ response }) => json(response, status, {
      error: { code: "SENSITIVE", message: `token=${TEST_TOKEN}` },
    }));
    const root = configuredProject(fake.endpoint);

    const result = await registerExternalAgent({
      cwd: root,
      apply: true,
      client: foundryClient(fake.endpoint),
    });

    expect(result).toMatchObject({
      ok: false,
      status: "Unavailable",
    });
    expect(JSON.stringify(result)).not.toContain(TEST_TOKEN);
  });

  it("rejects invalid agent names and timeout configuration without a request", async () => {
    const fake = await fakeFoundry(({ response }) => json(response, 500, {}));
    const invalidName = configuredProject(fake.endpoint, { agentName: "../escape" });
    const invalidTimeout = configuredProject(fake.endpoint, { requestTimeoutMs: -1 });

    const nameResult = await registerExternalAgent({
      cwd: invalidName,
      apply: true,
    });
    const timeoutResult = await registerExternalAgent({
      cwd: invalidTimeout,
      apply: true,
    });

    expect(nameResult).toMatchObject({
      ok: false,
      status: "Unavailable",
      error: "FOUNDRY_AGENT_NAME_INVALID",
    });
    expect(timeoutResult).toMatchObject({
      ok: false,
      status: "Unavailable",
      error: "FOUNDRY_CONFIG_INVALID",
    });
    expect(fake.requests).toHaveLength(0);
  });
});

describe("Foundry evaluation run", () => {
  it("skips without --include-content and makes no request", async () => {
    const fake = await fakeFoundry(({ response }) => json(response, 500, {}));
    const root = configuredProject(fake.endpoint);
    writeEvaluationRun(root);
    const client = foundryClient(fake.endpoint);
    const request = vi.spyOn(client, "request");

    const result = await runFoundryEvaluation({
      cwd: root,
      run: "run-1",
      includeContent: false,
      client,
    });

    expect(result).toMatchObject({
      ok: true,
      status: "Skipped",
      requests: 0,
    });
    expect(request).not.toHaveBeenCalled();
    expect(fake.requests).toHaveLength(0);
  });

  it("creates, polls, and maps an inline stored-response evaluation", async () => {
    const fake = await fakeFoundry(({ request, response, body }) => {
      if (request.method === "POST" && request.url.endsWith("/openai/v1/evals")) {
        expect(body.testing_criteria[0]).toMatchObject({
          type: "azure_ai_evaluator",
          evaluator_name: "builtin.coherence",
          initialization_parameters: { model: "eval-model" },
          data_mapping: {
            query: "{{item.query}}",
            response: "{{item.response}}",
          },
        });
        json(response, 200, { id: "eval-1" });
        return;
      }
      if (request.method === "POST" && request.url.endsWith("/openai/v1/evals/eval-1/runs")) {
        expect(body.data_source).toMatchObject({
          type: "jsonl",
          source: {
            type: "file_content",
            content: [{
              item: expect.objectContaining({
                run_id: "run-1",
                slice: "1",
                query: expect.any(String),
                response: expect.stringContaining("[REDACTED]"),
              }),
            }],
          },
        });
        json(response, 200, { id: "evalrun-1", status: "queued" });
        return;
      }
      if (request.method === "GET" && request.url.includes("/runs/evalrun-1/output_items")) {
        json(response, 200, {
          data: [{
            id: "output-1",
            status: "fail",
            datasource_item: { run_id: "run-1", slice: "1" },
            results: [{
              name: "coherence",
              passed: false,
              score: 1,
              reason: `Not sufficiently complete; token=${TEST_TOKEN}`,
            }],
          }],
          first_id: "output-1",
          last_id: "output-1",
          has_more: false,
        });
        return;
      }
      if (request.method === "GET" && request.url.includes("/runs/evalrun-1")) {
        json(response, 200, {
          id: "evalrun-1",
          eval_id: "eval-1",
          status: "completed",
          report_url: "https://example.invalid/evalrun-1",
          result_counts: { total: 1, passed: 0, failed: 1, errored: 0 },
        });
        return;
      }
      json(response, 404, {});
    });
    const root = configuredProject(fake.endpoint);
    writeEvaluationRun(root);

    const result = await runFoundryEvaluation({
      cwd: root,
      run: "run-1",
      includeContent: true,
      client: foundryClient(fake.endpoint),
      now: () => 0,
      sleep: vi.fn(async () => {}),
    });

    expect(result).toMatchObject({
      ok: true,
      status: "Completed",
      evaluationId: "eval-1",
      runId: "evalrun-1",
      summary: {
        total: 1,
        passed: 0,
        failed: 1,
        errored: 0,
      },
    });
    expect(result.rows).toEqual([{
      slice: "1",
      status: "fail",
      passed: false,
      results: [{
        name: "coherence",
        passed: false,
        score: 1,
        reason: "Not sufficiently complete; token=\"[REDACTED]\"",
      }],
    }]);
    expect(fake.requests).toHaveLength(4);
    expect(fake.requests.every(
      (request) => request.headers.authorization === `Bearer ${TEST_TOKEN}`,
    )).toBe(true);
    expect(JSON.stringify(result)).not.toContain(TEST_TOKEN);
  });

  it("maps 5xx, 401, and terminal eval failures to Unavailable", async () => {
    for (const failure of [401, 503]) {
      const fake = await fakeFoundry(({ response }) => json(response, failure, {
        error: { message: TEST_TOKEN },
      }));
      const root = configuredProject(fake.endpoint);
      writeEvaluationRun(root);
      const result = await runFoundryEvaluation({
        cwd: root,
        run: "run-1",
        includeContent: true,
        client: foundryClient(fake.endpoint),
      });
      expect(result).toMatchObject({ ok: false, status: "Unavailable" });
      expect(JSON.stringify(result)).not.toContain(TEST_TOKEN);
    }
  });

  it("reports polling timeout as Unavailable", async () => {
    const fake = await fakeFoundry(({ request, response }) => {
      if (request.method === "POST" && request.url.endsWith("/openai/v1/evals")) {
        json(response, 200, { id: "eval-1" });
      } else if (request.method === "POST") {
        json(response, 200, { id: "evalrun-1", status: "queued" });
      } else {
        json(response, 200, { id: "evalrun-1", status: "queued" });
      }
    });
    const root = configuredProject(fake.endpoint, { pollTimeoutMs: 2, pollIntervalMs: 1 });
    writeEvaluationRun(root);
    let clock = 0;

    const result = await runFoundryEvaluation({
      cwd: root,
      run: "run-1",
      includeContent: true,
      client: foundryClient(fake.endpoint),
      now: () => clock,
      sleep: vi.fn(async () => { clock += 1; }),
    });

    expect(result).toMatchObject({
      ok: false,
      status: "Unavailable",
      error: "FOUNDRY_EVAL_TIMEOUT",
    });
  });

  it("does not silently accept incomplete per-row results", async () => {
    const fake = await fakeFoundry(({ request, response }) => {
      if (request.method === "POST" && request.url.endsWith("/openai/v1/evals")) {
        json(response, 200, { id: "eval-1" });
      } else if (request.method === "POST") {
        json(response, 200, { id: "evalrun-1", status: "completed" });
      } else if (request.url.includes("output_items")) {
        json(response, 200, { data: [], has_more: false });
      } else {
        json(response, 200, {
          id: "evalrun-1",
          status: "completed",
          result_counts: { total: 1, passed: 0, failed: 1, errored: 0 },
        });
      }
    });
    const root = configuredProject(fake.endpoint);
    writeEvaluationRun(root);

    const result = await runFoundryEvaluation({
      cwd: root,
      run: "run-1",
      includeContent: true,
      client: foundryClient(fake.endpoint),
    });

    expect(result).toMatchObject({
      ok: false,
      status: "Unavailable",
      error: "FOUNDRY_EVAL_RESULTS_MISSING",
    });
  });

  it("makes fail-on-fail an explicit CLI-only gate", async () => {
    const fake = await fakeFoundry(({ request, response }) => {
      if (request.method === "POST" && request.url.endsWith("/openai/v1/evals")) {
        json(response, 200, { id: "eval-1" });
      } else if (request.method === "POST") {
        json(response, 200, { id: "evalrun-1", status: "completed" });
      } else if (request.url.includes("output_items")) {
        json(response, 200, {
          data: [{
            id: "output-1",
            status: "fail",
            datasource_item: { slice: "1" },
            results: [],
          }],
          has_more: false,
        });
      } else {
        json(response, 200, {
          id: "evalrun-1",
          status: "completed",
          result_counts: { total: 1, passed: 0, failed: 1, errored: 0 },
        });
      }
    });
    const root = configuredProject(fake.endpoint);
    writeEvaluationRun(root);
    process.env.FOUNDRY_ACCESS_TOKEN = TEST_TOKEN;
    try {
      const stdout = { write: vi.fn() };
      const result = await runFoundryEvaluationCli([
        "--cwd", root,
        "--run", "run-1",
        "--include-content",
        "--fail-on-fail",
      ], { stdout, stderr: { write: vi.fn() } });
      expect(result.ok).toBe(true);
      expect(result.exitCode).toBe(1);
      expect(stdout.write).toHaveBeenCalledTimes(1);
      expect(stdout.write.mock.calls[0][0]).not.toContain(TEST_TOKEN);
    } finally {
      delete process.env.FOUNDRY_ACCESS_TOKEN;
    }
  });
});

describe("Foundry transport and startup boundaries", () => {
  it("prefers FOUNDRY_ACCESS_TOKEN without constructing a credential", async () => {
    const credential = { getToken: vi.fn() };
    await expect(resolveFoundryAccessToken({
      env: { FOUNDRY_ACCESS_TOKEN: TEST_TOKEN },
      credential,
    })).resolves.toBe(TEST_TOKEN);
    expect(credential.getToken).not.toHaveBeenCalled();
  });

  it("asks DefaultAzureCredential for the Foundry project scope", async () => {
    const credential = {
      getToken: vi.fn(async () => ({ token: TEST_TOKEN })),
    };
    await expect(resolveFoundryAccessToken({
      env: {},
      credential,
    })).resolves.toBe(TEST_TOKEN);
    expect(credential.getToken).toHaveBeenCalledWith(FOUNDRY_TOKEN_SCOPE);
  });

  it("uses the current Foundry scope and aborts timed-out requests", async () => {
    expect(FOUNDRY_TOKEN_SCOPE).toBe("https://ai.azure.com/.default");
    const fake = await fakeFoundry(() => {});
    const client = foundryClient(fake.endpoint, { requestTimeoutMs: 20 });

    await expect(client.request("GET", "/openai/v1/evals/eval-1"))
      .rejects.toMatchObject({ code: "FOUNDRY_TIMEOUT" });
  });

  it("does not import the optional adapter from server startup", async () => {
    const startupFiles = ["server.mjs", "orchestrator.mjs", "otel-init.mjs"];
    for (const file of startupFiles) {
      expect(readFileSync(join(PACKAGE_ROOT, file), "utf8")).not.toMatch(/foundry\//);
    }

    const graph = await madge(join(PACKAGE_ROOT, "server.mjs"), {
      fileExtensions: ["mjs", "js"],
      detectiveOptions: { esm: { mixedImports: true } },
    });
    const edges = Object.entries(graph.obj()).flatMap(([source, dependencies]) =>
      dependencies.map((dependency) => `${source} -> ${dependency}`)
    );
    expect(edges.filter((edge) => edge.includes("foundry/"))).toEqual([]);
  }, 60_000);

  it("adds matching PowerShell and Bash command dispatch", () => {
    const powershell = readFileSync(join(REPO_ROOT, "pforge.ps1"), "utf8");
    const bash = readFileSync(join(REPO_ROOT, "pforge.sh"), "utf8");
    for (const script of [powershell, bash]) {
      expect(script).toContain("pforge-mcp/foundry/register.mjs");
      expect(script).toContain("pforge-mcp/foundry/evals.mjs");
      expect(script).toMatch(/foundry register/);
      expect(script).toMatch(/foundry eval/);
    }
  });

  it("keeps @azure/identity optional and adds no Foundry runtime dependency", () => {
    const manifest = JSON.parse(
      readFileSync(join(PACKAGE_ROOT, "package.json"), "utf8"),
    );
    expect(manifest.optionalDependencies?.["@azure/identity"]).toBeTypeOf("string");
    expect(manifest.dependencies?.["@azure/ai-projects"]).toBeUndefined();
  });

  it("reuses the external registration feature header documented by the REST reference", () => {
    expect(existsSync(join(PACKAGE_ROOT, "foundry", "register.mjs"))).toBe(true);
    expect(FOUNDRY_EXTERNAL_AGENT_FEATURE).toBe("ExternalAgents=V1Preview");
  });

  it("declares disabled-by-default config and both CLI contracts", () => {
    expect(CONFIG_SCHEMA.properties.foundry.properties.enabled).toMatchObject({
      type: "boolean",
      default: false,
    });
    expect(CONFIG_SCHEMA.properties.foundry.properties.projectEndpoint).toMatchObject({
      type: "string",
      format: "uri",
    });
    expect(CLI_SCHEMA.commands.foundry.subcommands.register.flags["--apply"].default)
      .toBe(false);
    expect(CLI_SCHEMA.commands.foundry.subcommands.eval.flags["--include-content"].default)
      .toBe(false);
    expect(CLI_SCHEMA.commands.foundry.subcommands.eval.flags["--fail-on-fail"].default)
      .toBe(false);
  });
});
