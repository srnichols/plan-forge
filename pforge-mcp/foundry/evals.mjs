#!/usr/bin/env node

import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { exportFoundryEvaluation } from "../eval-export.mjs";
import { redactText, redactValue } from "../redaction.mjs";
import {
  FoundryAdapterError,
  createFoundryClient,
  foundryUnavailable,
  loadFoundryConfig,
} from "./client.mjs";

const EVALUATION_TERMINAL_STATUSES = new Set(["completed", "failed", "canceled"]);
const OUTPUT_PAGE_SIZE = 100;
const CWD_EQUALS_PREFIX_LENGTH = 6;
const RUN_EQUALS_PREFIX_LENGTH = 6;
const SAFE_NAME_MAX_LENGTH = 80;

function parseEvaluationArgs(args) {
  const options = {
    cwd: process.cwd(),
    run: "latest",
    includeContent: false,
    failOnFail: false,
  };
  for (let index = 0; index < args.length; index++) {
    const argument = args[index];
    if (argument === "--include-content") {
      options.includeContent = true;
    } else if (argument === "--fail-on-fail") {
      options.failOnFail = true;
    } else if (argument === "--run") {
      if (!args[index + 1]) throw new Error("--run requires a value");
      options.run = args[++index];
    } else if (argument.startsWith("--run=")) {
      options.run = argument.slice(RUN_EQUALS_PREFIX_LENGTH);
    } else if (argument === "--cwd") {
      if (!args[index + 1]) throw new Error("--cwd requires a value");
      options.cwd = args[++index];
    } else if (argument.startsWith("--cwd=")) {
      options.cwd = argument.slice(CWD_EQUALS_PREFIX_LENGTH);
    } else {
      throw new Error(`Unknown foundry eval option '${argument}'`);
    }
  }
  return options;
}

function requireConfiguration(config) {
  if (!config.enabled) {
    throw new FoundryAdapterError(
      "Foundry is disabled. Set foundry.enabled to true before running an evaluation.",
      { code: "FOUNDRY_DISABLED" },
    );
  }
  if (!config.projectEndpoint) {
    throw new FoundryAdapterError(
      "foundry.projectEndpoint is required.",
      { code: "FOUNDRY_ENDPOINT_MISSING" },
    );
  }
}

function requireEvaluationModel(config) {
  if (config.evaluationModel) return config.evaluationModel;
  throw new FoundryAdapterError(
    "An evaluation model is required. Set foundry.evaluationModel, FOUNDRY_EVALUATION_MODEL, or AZURE_AI_MODEL_DEPLOYMENT_NAME.",
    { code: "FOUNDRY_EVALUATION_MODEL_MISSING" },
  );
}

function safeName(prefix, value) {
  const suffix = String(value || "latest")
    .replace(/[^A-Za-z0-9._-]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, SAFE_NAME_MAX_LENGTH);
  return `${prefix}-${suffix || "latest"}`;
}

function evaluationBody({ runId, model }) {
  return {
    name: safeName("plan-forge-slices", runId),
    metadata: { source: "plan-forge", run_id: String(runId) },
    data_source_config: {
      type: "custom",
      item_schema: {
        type: "object",
        properties: {
          query: { type: "string" },
          response: { type: "string" },
        },
        required: ["query", "response"],
      },
    },
    testing_criteria: [{
      type: "azure_ai_evaluator",
      name: "coherence",
      evaluator_name: "builtin.coherence",
      initialization_parameters: { model },
      data_mapping: {
        query: "{{item.query}}",
        response: "{{item.response}}",
      },
    }],
  };
}

function evaluationRunBody({ runId, rows }) {
  return {
    name: safeName("plan-forge-eval", runId),
    metadata: { source: "plan-forge", run_id: String(runId) },
    data_source: {
      type: "jsonl",
      source: {
        type: "file_content",
        content: rows.map((item) => ({ item })),
      },
    },
  };
}

async function createEvaluation(client, { runId, model }) {
  return client.request("POST", "/openai/v1/evals", {
    body: evaluationBody({ runId, model }),
  });
}

async function createEvaluationRun(client, { evaluationId, runId, rows }) {
  return client.request(
    "POST",
    `/openai/v1/evals/${encodeURIComponent(evaluationId)}/runs`,
    { body: evaluationRunBody({ runId, rows }) },
  );
}

async function retrieveEvaluationRun(client, { evaluationId, runId }) {
  return client.request(
    "GET",
    `/openai/v1/evals/${encodeURIComponent(evaluationId)}/runs/${encodeURIComponent(runId)}`,
  );
}

async function pollEvaluationRun({
  client,
  evaluationId,
  run,
  config,
  now,
  sleep,
}) {
  let current = run;
  const deadline = now() + config.pollTimeoutMs;
  while (!EVALUATION_TERMINAL_STATUSES.has(current?.status)) {
    if (now() >= deadline) {
      throw new FoundryAdapterError(
        `Foundry evaluation timed out after ${config.pollTimeoutMs} ms.`,
        { code: "FOUNDRY_EVAL_TIMEOUT" },
      );
    }
    await sleep(config.pollIntervalMs);
    current = await retrieveEvaluationRun(client, {
      evaluationId,
      runId: run.id,
    });
  }
  if (current.status !== "completed") {
    throw new FoundryAdapterError(
      `Foundry evaluation ended in '${current.status}'.`,
      { code: "FOUNDRY_EVAL_FAILED" },
    );
  }
  return current;
}

async function listOutputItems(client, { evaluationId, runId }) {
  const items = [];
  let after = null;
  do {
    const query = new URLSearchParams({
      limit: String(OUTPUT_PAGE_SIZE),
      order: "asc",
    });
    if (after) query.set("after", after);
    const page = await client.request(
      "GET",
      `/openai/v1/evals/${encodeURIComponent(evaluationId)}/runs/${encodeURIComponent(runId)}/output_items?${query}`,
    );
    if (!Array.isArray(page?.data)) {
      throw new FoundryAdapterError(
        "Foundry evaluation output items are missing.",
        { code: "FOUNDRY_EVAL_RESULTS_MISSING" },
      );
    }
    items.push(...page.data);
    if (page.has_more && !page.last_id) {
      throw new FoundryAdapterError(
        "Foundry output pagination returned no continuation id.",
        { code: "FOUNDRY_EVAL_PAGINATION_INVALID" },
      );
    }
    after = page.has_more ? page.last_id : null;
  } while (after);
  return items;
}

function normalizeCriterionResult(result) {
  return {
    name: result?.name || "unknown",
    passed: result?.passed === true,
    ...(result?.score === undefined ? {} : { score: result.score }),
    ...(result?.reason ? { reason: redactText(String(result.reason)) } : {}),
  };
}

function rowSlice(item, sourceRows, index) {
  const source = item?.datasource_item;
  return String(
    source?.slice
    ?? source?.item?.slice
    ?? sourceRows[index]?.slice
    ?? "unknown",
  );
}

function mapEvaluationRows(items, sourceRows) {
  return items.map((item, index) => ({
    slice: rowSlice(item, sourceRows, index),
    status: item?.status || "errored",
    passed: item?.status === "pass",
    results: Array.isArray(item?.results)
      ? item.results.map(normalizeCriterionResult)
      : [],
  }));
}

function runSummary(run, rows) {
  const counts = run?.result_counts;
  if (counts) {
    return {
      total: Number(counts.total ?? rows.length),
      passed: Number(counts.passed ?? rows.filter((row) => row.passed).length),
      failed: Number(counts.failed ?? rows.filter((row) => row.status === "fail").length),
      errored: Number(counts.errored ?? 0),
    };
  }
  return {
    total: rows.length,
    passed: rows.filter((row) => row.passed).length,
    failed: rows.filter((row) => !row.passed).length,
    errored: 0,
  };
}

async function runEvaluationWorkflow({
  cwd = process.cwd(),
  run = "latest",
  client = null,
  now = Date.now,
  sleep = (milliseconds) => new Promise((resolveSleep) => setTimeout(resolveSleep, milliseconds)),
} = {}) {
  const started = await startEvaluation({
    cwd,
    run,
    client,
  });
  if (started.status === "Skipped") return started;
  return finishEvaluation({ ...started, now, sleep });
}

function requiredFoundryId(value, label, code) {
  if (value) return String(value);
  throw new FoundryAdapterError(
    `Foundry did not return an ${label} id.`,
    { code },
  );
}

async function startEvaluation({ cwd, run, client }) {
  const config = loadFoundryConfig({ cwd });
  requireConfiguration(config);
  const exported = exportFoundryEvaluation({
    cwd,
    run,
    includeContent: true,
  });
  if (exported.rows.length === 0) {
    return {
      ok: true,
      status: "Skipped",
      requests: 0,
      message: exported.message,
    };
  }

  const activeClient = client ?? createFoundryClient({
    projectEndpoint: config.projectEndpoint,
    requestTimeoutMs: config.requestTimeoutMs,
  });
  const evaluation = await createEvaluation(activeClient, {
    runId: exported.runId,
    model: requireEvaluationModel(config),
  });
  const evaluationId = requiredFoundryId(
    evaluation?.id,
    "evaluation",
    "FOUNDRY_EVAL_ID_MISSING",
  );

  const evaluationRun = await createEvaluationRun(activeClient, {
    evaluationId,
    runId: exported.runId,
    rows: exported.rows,
  });
  const runId = requiredFoundryId(
    evaluationRun?.id,
    "evaluation run",
    "FOUNDRY_EVAL_RUN_ID_MISSING",
  );
  return {
    activeClient,
    config,
    evaluationId,
    runId,
    evaluationRun,
    exported,
  };
}

async function finishEvaluation({
  activeClient,
  config,
  evaluationId,
  runId,
  evaluationRun,
  exported,
  now,
  sleep,
}) {
  const completed = await pollEvaluationRun({
    client: activeClient,
    evaluationId,
    run: evaluationRun,
    config,
    now,
    sleep,
  });
  const outputItems = await listOutputItems(activeClient, {
    evaluationId,
    runId,
  });
  if (outputItems.length === 0) {
    throw new FoundryAdapterError(
      "Foundry completed without any per-row evaluation results.",
      { code: "FOUNDRY_EVAL_RESULTS_MISSING" },
    );
  }
  if (outputItems.length !== exported.rows.length) {
    throw new FoundryAdapterError(
      `Foundry returned ${outputItems.length} result row(s) for ${exported.rows.length} exported row(s).`,
      { code: "FOUNDRY_EVAL_RESULTS_INCOMPLETE" },
    );
  }
  const rows = mapEvaluationRows(outputItems, exported.rows);
  return redactValue({
    ok: true,
    status: "Completed",
    advisory: true,
    evaluationId,
    runId,
    reportUrl: completed.report_url || null,
    summary: runSummary(completed, rows),
    rows,
    message: "Foundry evaluation completed; this result is advisory and does not change the local gate outcome.",
  });
}

export async function runFoundryEvaluation(options = {}) {
  try {
    if (!options.includeContent) {
      const config = loadFoundryConfig({ cwd: options.cwd ?? process.cwd() });
      requireConfiguration(config);
      return {
        ok: true,
        status: "Skipped",
        requests: 0,
        message: "Skipped Foundry evaluation; pass --include-content to send redacted plan query and response data.",
      };
    }
    return await runEvaluationWorkflow(options);
  } catch (error) {
    return foundryUnavailable(error);
  }
}

function evaluationFailed(result) {
  return result.status === "Completed"
    && (result.summary?.failed > 0 || result.summary?.errored > 0);
}

export async function runFoundryEvaluationCli(
  args = process.argv.slice(2),
  { stdout = process.stdout, stderr = process.stderr } = {},
) {
  let options;
  try {
    options = parseEvaluationArgs(args);
  } catch (error) {
    stderr.write(`ERROR: ${redactText(error.message)}\n`);
    return { ok: false, status: "Unavailable", exitCode: 1 };
  }
  const result = await runFoundryEvaluation(options);
  stdout.write(`${JSON.stringify(redactValue(result))}\n`);
  result.exitCode = result.ok && !(options.failOnFail && evaluationFailed(result))
    ? 0
    : 1;
  return result;
}

const isMain = process.argv[1]
  && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  runFoundryEvaluationCli().then((result) => {
    process.exitCode = result.exitCode;
  });
}
