# Plan Forge — OpenTelemetry Schema Reference

> **Spec version**: Phase-OTEL-AUDIT-EXPORT, reconciled with the code on 2026-11-21 (v3.35.x)
> **OTel conventions**: `gen_ai.*` experimental (Development). Plan Forge always emits the attributes below; `OTEL_SEMCONV_STABILITY_OPT_IN` is an OpenTelemetry convention for instrumentation libraries and is not read by Plan Forge.
> **Activation gate**: `pforge-mcp/telemetry.mjs` emits spans and metrics only when `OTEL_EXPORTER_OTLP_ENDPOINT` is set. `OTEL_ENABLED=true` opens the SDK bootstrap in `otel-init.mjs` but does not by itself enable emission. When the endpoint is unset, the OTel path is a complete no-op.
>
> **Status of this reference**: the tables describe what the code emits today. Attributes, events and relationships that were specified but are not emitted are collected under [Specified but not implemented](#specified-but-not-implemented), so nothing from the original specification is lost.

---

## Resource Attributes

Set once at SDK initialization. Applied to every span and metric from this process.

| Attribute | Value |
|---|---|
| `service.name` | `OTEL_SERVICE_NAME`, default `"plan-forge-mcp"` (`otel-init.mjs`) |
| other resource attributes | Whatever the OpenTelemetry Node SDK's default resource detectors add. Plan Forge itself sets only `service.name`. |

Spans and metrics come from the instrumentation scope `pforge-mcp`. The SDK is started with `getNodeAutoInstrumentations()`.

The local `trace.json` carries its own `resource` block, written by `createTraceContext`: `service.name` `"plan-forge-orchestrator"`, `service.version` (hard-coded `"2.4.0"`, which is not the release version), `host.name`, `os.type`, `user.name` and `project.name`. None of these reach the OTLP resource, and the two `service.name` values differ.

---

## Span Types

### 1. LLM Call Span — `gen_ai.chat` (CLIENT)

Implemented by `_emitChatSpan`, which runs on a `chat-completed` orchestrator event. **Nothing in the orchestrator emits that event today** (only the handler and tests reference it), so this span and the two [metrics](#metrics) below do not appear in real runs. Wiring the emitter is tracked in Phase-63.

**Span name**: `"gen_ai.chat {model}"` — e.g. `"gen_ai.chat claude-sonnet-5.5"`

| Attribute | Type | Notes |
|---|---|---|
| `gen_ai.operation.name` | string | Always `"chat"` |
| `gen_ai.provider.name` | string | Inferred from the model name: `"openai"` \| `"anthropic"` \| `"xai"` \| `"google"` \| `"mistralai"` \| `"unknown"`, unless the event carries a provider |
| `gen_ai.request.model` | string | Requested model identifier |
| `gen_ai.response.model` | string | Model that answered, when the event carries it |
| `gen_ai.usage.input_tokens` | int | Input tokens |
| `gen_ai.usage.output_tokens` | int | Output tokens |
| `pforge.cost.usd` | double | Computed cost in USD (vendor-namespace; no `gen_ai.cost` exists in spec) |
| `pforge.slice.number` | string | Current slice number (correlation) |
| `pforge.run.id` | string | Run ID (correlation) |

---

### 2. Tool Call Span — `execute_tool` (CLIENT)

Emitted by `emitToolSpan`, which the tool-call wrapper in `server/tool-handlers.mjs` calls after each MCP tool invocation. The span's start time is back-dated by the call's duration.

**Span name**: `"execute_tool {tool_name}"` — e.g. `"execute_tool forge_run_plan"`

| Attribute | Type | Notes |
|---|---|---|
| `pforge.tool.name` | string | Tool identifier (e.g. `"forge_run_plan"`) |
| `pforge.tool.duration_ms` | int | Call duration |
| `pforge.tool.error` | boolean | `true` when the tool returned an error |
| `pforge.run.id` | string | Always `""` today: the wrapper does not pass a run ID, so a tool span cannot be matched to a run |

The `gen_ai.operation.name`, `gen_ai.tool.name`, `gen_ai.tool.type` and `gen_ai.tool.call.id` attributes of the GenAI convention are not set (see [Specified but not implemented](#specified-but-not-implemented)).

---

### 3. Slice Span — `invoke_agent` (CLIENT)

Emitted on the `slice-started` event. The span is started and ended at once, so it marks when the slice began and has no duration; the slice's start, end and status are in the local `trace.json`.

**Span name**: `"invoke_agent slice-{n}"` — e.g. `"invoke_agent slice-3"`

| Attribute | Type | Notes |
|---|---|---|
| `gen_ai.agent.name` | string | Slice identifier (e.g. `"slice-3"`) |
| `gen_ai.agent.version` | string | Plan commit SHA |
| `pforge.plan.name` | string | Plan name (e.g. `"Phase-28.2"`) |
| `pforge.slice.number` | string | Slice number |
| `pforge.run.id` | string | Run ID |
| `pforge.actor.source` | string | Event field: `"orchestrator"` \| `"worker"` \| `"user"` \| `"hook"` \| `"environment"` |
| `pforge.action.security_risk` | string | Event field: `"none"` \| `"low"` \| `"medium"` \| `"high"` \| `"critical"` |

`gen_ai.operation.name` and `gen_ai.agent.id` are not set. Backends that evaluate `invoke_agent` spans, such as Microsoft Foundry trace evaluation, key on both (see [Specified but not implemented](#specified-but-not-implemented)).

---

### 4. Plan Run Span — `invoke_workflow` (CLIENT)

Emitted once per `pforge run-plan` invocation, on the `run-started` event. Like the slice span it is started and ended at once. It is not the OTLP parent of the slice spans; correlate them by `pforge.run.id`.

**Span name**: `"invoke_workflow {plan-name}"` — e.g. `"invoke_workflow Phase-28.2"`

| Attribute | Type | Notes |
|---|---|---|
| `gen_ai.workflow.name` | string | Plan identifier from the `run-started` event |
| `pforge.plan.path` | string | Same value as `gen_ai.workflow.name` |
| `pforge.plan.commit_sha` | string | Plan commit SHA, when known |
| `pforge.quorum.mode` | string | `"auto"` \| `"power"` \| `"speed"` \| `"false"` |
| `pforge.quorum.threshold` | int | Quorum threshold value |
| `pforge.run.id` | string | Run ID |

---

### 5. Validation Gate Span — `run_gate` (CLIENT)

Emitted on the `gate-passed` event. No `gen_ai.*` attributes — gates are Plan Forge constructs, not AI operations. The start time is back-dated by the gate's duration.

**Span name**: `"run_gate slice-{n}"` — e.g. `"run_gate slice-3"`

| Attribute | Type | Notes |
|---|---|---|
| `pforge.gate.passed` | boolean | `false` when the event reports a failure |
| `pforge.gate.fail_open` | boolean | Copied from the event's `failOpen` field |
| `pforge.slice.number` | string | Slice that ran this gate |
| `pforge.run.id` | string | Run ID |

---

## Metrics

Two histogram instruments are recorded by `_recordChatMetrics` alongside the chat span, so they share its limitation: they fire only on a `chat-completed` event, which no orchestrator code emits today.

| Instrument | Unit | Description | Key attributes |
|---|---|---|---|
| `gen_ai.client.operation.duration` | `s` | End-to-end LLM call latency | `gen_ai.operation.name`, `gen_ai.system`, `gen_ai.request.model`, `gen_ai.response.model` |
| `gen_ai.client.token.usage` | `{token}` | Token count per call, one observation per token class | the same attributes plus `gen_ai.token.type` (`"input"` \| `"output"`) |

The metric attributes name the provider with `gen_ai.system`, where the chat span uses `gen_ai.provider.name`. Plan Forge passes no metric reader to the SDK, so export behavior follows the OpenTelemetry SDK's own configuration.

---

## Specified but not implemented

The original specification (Phase-OTEL-AUDIT-EXPORT; [`enterprise-fleet-readiness.md`](../research/enterprise-fleet-readiness.md) §8.6) describes more than the code emits. These items have no emitting code as of v3.35.x. Closing them is planned in Phase-63.

| Item | Specified as | Why it matters |
|---|---|---|
| `gen_ai.operation.name` on `invoke_agent`, `invoke_workflow` and `execute_tool` spans | `"invoke_agent"`, `"invoke_workflow"`, `"execute_tool"` | Required by the GenAI semantic conventions; backends use it to recognise agent spans |
| `gen_ai.agent.id` on `invoke_agent` spans | Not in the original specification | Microsoft Foundry matches a trace to a registered external agent by this attribute |
| `gen_ai.tool.name`, `gen_ai.tool.type`, `gen_ai.tool.call.id` on `execute_tool` spans | Tool identity per the convention | Tool analytics in GenAI-aware backends |
| Chat-span attributes `gen_ai.usage.reasoning.output_tokens`, `gen_ai.usage.cache_read.input_tokens`, `gen_ai.usage.cache_creation.input_tokens`, `gen_ai.response.id`, `gen_ai.response.finish_reasons`, `pforge.actor.source`, `pforge.action.security_risk`, `error.type` | Chat span attributes | Cache and reasoning cost analysis; error attribution |
| Token types `cache_read`, `cache_creation`, `reasoning` on `gen_ai.client.token.usage` | Token-class observations | Cost analysis |
| Event `gen_ai.client.inference.operation.details` carrying `gen_ai.prompt` and `gen_ai.completion` | Gated by `telemetry.captureContent: true` in `.forge.json` (default `false`, a PII guard) | Prompt and completion capture. The code does not read the setting and never attaches content to a span |
| Event `gen_ai.evaluation.result` | Emitted on `forge_analyze` and on quorum synthesis, with score, model and pass/fail | Evaluation results in the trace backend. Nothing emits it |
| Span parent-child links (`invoke_workflow` > `invoke_agent` > `chat`, `execute_tool`, gate) | A span tree | OTLP spans are started without a parent today; correlate by `pforge.run.id`. The local `trace.json` does carry `parentSpanId` |
| Span kind `INTERNAL` for tool, slice, workflow and gate spans | `INTERNAL` | The code uses `CLIENT` for all five |
| Resource attributes `service.version`, `service.namespace`, `host.name`, `os.type` | Set once at SDK initialization | Not set on the OTLP resource. `service.version` (hard-coded `"2.4.0"`), `host.name` and `os.type` appear only in the local `trace.json` resource block |

---

## Configuration

### Install the OTel packages

The OpenTelemetry SDK is **not bundled with Plan Forge**. It is ~77 packages and ~89 MB for a feature that is off by default, so shipping it would tax every install for a capability most projects never enable.

Install it yourself in the project that runs Plan Forge:

```bash
npm i @opentelemetry/api @opentelemetry/sdk-node @opentelemetry/auto-instrumentations-node
```

`@opentelemetry/api` is a **required peer** of `sdk-node` — installing `sdk-node` alone leaves tracing inert. All three names must be present.

If the activation gate is open but the packages are missing, `initOtel()` returns `null` and prints the install command to stderr rather than failing silently:

```
[otel] tracing was requested but the SDK could not load: Cannot find module '@opentelemetry/api'
[otel] install the packages explicitly to enable it:
[otel]   npm i @opentelemetry/api @opentelemetry/sdk-node @opentelemetry/auto-instrumentations-node
```

### Environment variables

| Variable | Read by | Purpose |
|---|---|---|
| `OTEL_EXPORTER_OTLP_ENDPOINT` | Plan Forge and the SDK | Activates span and metric emission. Point to an OTLP collector (e.g. `http://localhost:4318`). When unset, emission is off. |
| `OTEL_ENABLED` | `otel-init.mjs` | Set to `true` or `1` to open the SDK bootstrap. Emission still needs `OTEL_EXPORTER_OTLP_ENDPOINT`. |
| `OTEL_SERVICE_NAME` | Plan Forge | Overrides `service.name` (default `plan-forge-mcp`). |
| `OTEL_EXPORTER_OTLP_HEADERS` | OpenTelemetry SDK | Auth headers for the collector (e.g. `Authorization=Bearer <token>`). Operator-managed. |
| `OTEL_LOG_LEVEL` | OpenTelemetry SDK | SDK diagnostics. Set to `error` to surface export failures — see below. |

Plan Forge does not read `OTEL_SEMCONV_STABILITY_OPT_IN` or `PFORGE_OTEL`.

> **Seeing no traces? Set `OTEL_LOG_LEVEL=error` first.**
>
> If `OTEL_EXPORTER_OTLP_ENDPOINT` points at a collector that is not listening, spans are dropped **and the SDK says nothing** — export failures go to OpenTelemetry's `diag` channel, which is a no-op until a logger is registered. Measured: over a 20 s window with no collector, the default configuration emits no diagnostic at all. Setting `OTEL_LOG_LEVEL=error` makes the cause obvious:
>
> ```
> Export retry time 4184ms exceeds remaining timeout 1679ms, not retrying further.
> {"code":"ECONNREFUSED", ... "connect ECONNREFUSED 127.0.0.1:4318"}
> ```
>
> This is stock OpenTelemetry behaviour, not Plan Forge logic — Plan Forge deliberately does not register a `diag` logger for you, so `OTEL_LOG_LEVEL` stays yours to control.

### `.forge.json` settings

None. The `telemetry.captureContent` setting described in the original specification is not read by the code and is not in the `.forge.json` schema. Prompt and completion text are never attached to spans (see [Specified but not implemented](#specified-but-not-implemented)).

---

## Span Relationships

OTLP spans are not linked by parent and child today: each is started on its own. On the workflow, slice, gate and chat spans `pforge.run.id` carries the local trace's ID (`traceId` in `trace.json` and `manifest.json`), so those spans can be matched to each other and to a run's artifacts. Tool spans cannot, because their `pforge.run.id` is empty. The local `trace.json` does record `parentSpanId` and is the place to read a run's span tree. The tree that the original specification described for OTLP is listed under [Specified but not implemented](#specified-but-not-implemented).

---

## Implementation Notes

- The OpenTelemetry packages are not dependencies of `pforge-mcp` (see [Install the OTel packages](#install-the-otel-packages)). They are loaded with dynamic `import()` inside try/catch, so the server starts cleanly whether or not they are installed.
- The existing `trace.json` / `manifest.json` / `index.jsonl` sink in `telemetry.mjs` is **unchanged**. OTel is a sibling output — both coexist.
- Audit export (`pforge audit export`) reads the same files; it does not depend on OTel being enabled.
- `pforge.cost.usd` uses the same computed value as `priceSlice()` in `cost-service.mjs`. The cost math is not duplicated — the span attribute is set by reading the already-computed value.

---

## See Also

- [`audit-log-spec.md`](./audit-log-spec.md) — Event types, fields, and `pforge audit export` format
- [`sample-dashboards/`](./sample-dashboards/) — Grafana, Datadog, and Splunk starter dashboards
- [`docs/plans/archive/Phase-OTEL-AUDIT-EXPORT-PLAN.md`](../plans/archive/Phase-OTEL-AUDIT-EXPORT-PLAN.md) — Implementation plan
- [`docs/research/enterprise-fleet-readiness.md`](../research/enterprise-fleet-readiness.md) §8.6 — Original spec
