import { afterEach, describe, expect, it } from "vitest";
import { createRequire } from "node:module";
import {
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import {
  buildAgentSpanAttributes,
  buildChatSpanAttributes,
  buildToolSpanAttributes,
  buildWorkflowSpanAttributes,
  createTelemetryHandler,
  createTraceContext,
  getActiveTelemetryContext,
  startOtelSpan,
} from "../telemetry.mjs";
import { buildChatCompletedEvent } from "../orchestrator/run-plan.mjs";
import { CONFIG_SCHEMA } from "../capabilities/schemas.mjs";

const REPO_ROOT = resolve(import.meta.dirname, "..", "..");
const TELEMETRY_SRC = readFileSync(
  join(REPO_ROOT, "pforge-mcp", "telemetry.mjs"),
  "utf8",
);
const TOOL_HANDLER_SRC = readFileSync(
  join(REPO_ROOT, "pforge-mcp", "server", "tool-handlers.mjs"),
  "utf8",
);
const EVENTS_DOC = readFileSync(
  join(REPO_ROOT, "pforge-mcp", "EVENTS.md"),
  "utf8",
);
const require = createRequire(import.meta.url);
const OTEL_PACKAGES = [
  "@opentelemetry/api",
  "@opentelemetry/sdk-trace-base",
  "@opentelemetry/sdk-trace-node",
];
const OTEL_AVAILABLE = OTEL_PACKAGES.every((name) => {
  try {
    require.resolve(name);
    return true;
  } catch {
    return false;
  }
});
const dirs = [];

afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true, force: true });
});

describe("GenAI attribute builders", () => {
  it("builds chat usage attributes without fabricating missing content", () => {
    const attrs = buildChatSpanAttributes({
      model: "gpt-6-luna",
      provider: "openai",
      inputTokens: 12,
      outputTokens: 4,
      cacheReadTokens: 3,
      cacheCreationInputTokens: 2,
      reasoningTokens: 1,
      costUsd: 0.0042,
      sliceNumber: "2",
      runId: "run-2",
    });

    expect(attrs).toMatchObject({
      "gen_ai.operation.name": "chat",
      "gen_ai.provider.name": "openai",
      "gen_ai.usage.input_tokens": 12,
      "gen_ai.usage.output_tokens": 4,
      "gen_ai.usage.cache_read.input_tokens": 3,
      "gen_ai.usage.cache_creation.input_tokens": 2,
      "gen_ai.usage.reasoning.output_tokens": 1,
      "gen_ai.conversation.id": "run-2",
      "pforge.cost.usd": 0.0042,
      "pforge.slice.number": "2",
      "pforge.run.id": "run-2",
    });
    expect(JSON.stringify(attrs)).not.toContain("prompt");
    expect(JSON.stringify(attrs)).not.toContain("completion");
  });

  it("keeps unreported token values absent instead of manufacturing zero", () => {
    const attrs = buildChatSpanAttributes({ model: "claude-sonnet-5.5" });
    expect(attrs).not.toHaveProperty("gen_ai.usage.input_tokens");
    expect(attrs).not.toHaveProperty("gen_ai.usage.output_tokens");
    expect(attrs).not.toHaveProperty("gen_ai.usage.reasoning.output_tokens");
  });

  it("builds agent and workflow identity attributes", () => {
    expect(buildAgentSpanAttributes({
      sliceNumber: "4",
      planCommitSha: "abc123",
      agentId: "plan-forge/shop",
      runId: "run-4",
      planName: "Phase-X",
    })).toMatchObject({
      "gen_ai.operation.name": "invoke_agent",
      "gen_ai.agent.id": "plan-forge/shop",
      "gen_ai.conversation.id": "run-4",
      "pforge.slice.number": "4",
      "pforge.plan.name": "Phase-X",
    });

    expect(buildWorkflowSpanAttributes({
      plan: "docs/plans/Phase-X-PLAN.md",
      runId: "run-4",
    })).toMatchObject({
      "gen_ai.operation.name": "invoke_workflow",
      "gen_ai.conversation.id": "run-4",
      "pforge.run.id": "run-4",
    });
  });

  it("builds tool identity attributes and keeps the active run id", () => {
    expect(buildToolSpanAttributes({
      toolName: "forge_search",
      toolType: "extension",
      callId: "call-1",
      durationMs: 42,
      isError: false,
      runId: "run-4",
    })).toMatchObject({
      "gen_ai.operation.name": "execute_tool",
      "gen_ai.tool.name": "forge_search",
      "gen_ai.tool.type": "extension",
      "gen_ai.tool.call.id": "call-1",
      "pforge.run.id": "run-4",
    });
  });
});

describe("worker telemetry source", () => {
  it("builds the documented chat-completed event from reported usage", () => {
    const event = buildChatCompletedEvent({
      workerResult: {
        model: "gpt-6-luna",
        worker: "sdk",
        tokens: {
          tokens_in: 100,
          tokens_out: 20,
          cache_read_tokens: 40,
          cache_creation_input_tokens: 10,
          reasoning_tokens: 5,
          sessionDurationMs: 1234,
        },
      },
      slice: { number: "7" },
      runId: "run-7",
    });
    expect(event).toMatchObject({
      model: "gpt-6-luna",
      provider: "openai",
      inputTokens: 100,
      outputTokens: 20,
      cacheReadTokens: 40,
      cacheCreationInputTokens: 10,
      reasoningTokens: 5,
      durationMs: 1234,
      sliceNumber: "7",
      runId: "run-7",
    });
    expect(event.costUsd).toBeTypeOf("number");
  });

  it("does not manufacture a chat event without reported token usage", () => {
    expect(buildChatCompletedEvent({
      workerResult: {
        model: "gpt-6-luna",
        worker: "sdk",
        tokens: {
          tokens_in: null,
          tokens_out: null,
          cache_read_tokens: 0,
          reasoning_tokens: null,
        },
      },
      slice: { number: "1" },
      runId: "run-1",
    })).toBeNull();
  });
});

describe("telemetry configuration and documentation", () => {
  it("uses the current framework version and a stable default agent id", () => {
    const cwd = mkdtempSync(join(tmpdir(), "pf-otel-config-"));
    dirs.push(cwd);
    writeFileSync(join(cwd, ".forge.json"), JSON.stringify({ projectName: "shop" }));
    const trace = createTraceContext("plan.md", { cwd, sliceCount: 1 });
    expect(trace.resource["service.version"]).not.toBe("2.4.0");
    expect(trace.resource["service.version"]).toBeTruthy();
    expect(trace.telemetryAgentId).toBe("plan-forge/shop");
  });

  it("documents the payload and never exposes prompt capture in schema", () => {
    const config = CONFIG_SCHEMA.properties.telemetry;
    expect(config.properties.agentId).toBeDefined();
    expect(config.properties).not.toHaveProperty("captureContent");
    expect(EVENTS_DOC).toContain("### `chat-completed`");
    expect(EVENTS_DOC).toContain("cacheCreationInputTokens");
  });

  it("uses the active OTel context as a parent and propagates active run id to tools", () => {
    expect(TELEMETRY_SRC).toContain("context.active");
    expect(TELEMETRY_SRC).toContain("trace.setSpan");
    expect(TOOL_HANDLER_SRC).toContain("getActiveTelemetryContext");
  });

  it("publishes and clears active run context for MCP tool spans", () => {
    const runDir = mkdtempSync(join(tmpdir(), "pf-otel-active-"));
    dirs.push(runDir);
    const trace = createTraceContext("plan.md", {
      cwd: runDir,
      mode: "auto",
      model: "gpt-6-luna",
    });
    const handler = createTelemetryHandler(trace, runDir);
    handler.handle({ type: "run-started", data: { plan: "plan.md" } });
    handler.handle({ type: "slice-started", data: { sliceId: "1" } });
    expect(getActiveTelemetryContext()).toMatchObject({ runId: trace.traceId });
    expect(getActiveTelemetryContext().parentSpanPromise).toBeInstanceOf(Promise);
    handler.handle({
      type: "run-completed",
      data: { status: "completed", results: { passed: 1, failed: 0 } },
    });
    expect(getActiveTelemetryContext()).toEqual({});
  });
});

if (!OTEL_AVAILABLE) {
  console.info(
    "Skipped in-memory OTel exporter test: install @opentelemetry/api, "
      + "@opentelemetry/sdk-trace-base, and @opentelemetry/sdk-trace-node.",
  );
}

it.skipIf(!OTEL_AVAILABLE)("constructs child spans through the active OTel context", async () => {
  const { context, trace } = await import("@opentelemetry/api");
  const { InMemorySpanExporter, SimpleSpanProcessor } = await import("@opentelemetry/sdk-trace-base");
  const { NodeTracerProvider } = await import("@opentelemetry/sdk-trace-node");
  const exporter = new InMemorySpanExporter();
  const provider = new NodeTracerProvider({
    spanProcessors: [new SimpleSpanProcessor(exporter)],
  });
  const tracer = provider.getTracer("test", "1");
  const parent = await startOtelSpan({
    tracer,
    api: { context, trace },
    name: "invoke_workflow plan",
    attributes: { "gen_ai.operation.name": "invoke_workflow" },
  });
  const child = await startOtelSpan({
    tracer,
    api: { context, trace },
    name: "invoke_agent slice-1",
    attributes: { "gen_ai.operation.name": "invoke_agent" },
    parentSpanPromise: Promise.resolve(parent),
  });
  child.end();
  parent.end();
  const spans = exporter.getFinishedSpans();
  expect(spans.find((span) => span.name === "invoke_agent slice-1")
    .parentSpanContext.spanId).toBe(parent.spanContext().spanId);
  await provider.shutdown();
});
