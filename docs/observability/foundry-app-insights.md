# Exporting Plan Forge Telemetry to Azure Application Insights

> **Applies to**: Plan Forge v3.35.x, reconciled with the code on 2026-11-21
> **Source**: Phase-FOUNDRY-PROVIDER (enterprise-fleet-readiness.md §11.5.C) + Phase-OTEL-AUDIT-EXPORT

Plan Forge emits OpenTelemetry spans through the OpenTelemetry Node SDK when tracing is enabled (see [`otel-schema.md`](otel-schema.md) for exactly what is emitted). This guide shows how to route those spans to the Application Insights resource attached to your Microsoft Foundry project.

Exporting needs no Plan Forge code change: Plan Forge sends standard OTLP to whatever `OTEL_EXPORTER_OTLP_ENDPOINT` names. Azure Monitor ingests OTLP natively, and the documented path is an OpenTelemetry Collector between Plan Forge and Azure Monitor. Foundry's agent views need more than export; see [Seeing Plan Forge in Foundry](#seeing-plan-forge-in-foundry).

---

## Architecture

```
Plan Forge (OpenTelemetry Node SDK, OTLP/HTTP)
  └─► OpenTelemetry Collector (0.132.0+, Azure Authentication extension)
        └─► Azure Monitor OTLP ingestion (Data Collection Endpoint + Rule)
              └─► Application Insights resource (OTLP support: On)
```

---

## Prerequisites

- The OpenTelemetry packages installed in the project that runs Plan Forge, and `OTEL_EXPORTER_OTLP_ENDPOINT` set — see [Install the OTel packages](otel-schema.md#install-the-otel-packages). Plan Forge does not read a `PFORGE_OTEL` variable.
- An Application Insights resource created with **OTLP support** set to **On** (or the manual Data Collection Endpoint and Rule route), in the same subscription as your Foundry project if you want it attached to that project.
- An OpenTelemetry Collector, version 0.132.0 or later, with the Azure Authentication extension.

---

## Configuration

### Option 1 — OpenTelemetry Collector to Azure Monitor native OTLP ingestion (documented route)

1. In the Azure portal create an Application Insights resource with **OTLP support** set to **On**. On its **Overview** page, copy the **OTLP Connection Info**: the Data Collection Rule ID and the endpoint URLs.
2. Configure the Collector as described in Microsoft's [Ingest OTLP data into Azure Monitor with the OpenTelemetry Collector](https://learn.microsoft.com/en-us/azure/azure-monitor/containers/opentelemetry-protocol-ingestion) (updated 2026-11-10): an OTLP receiver, the Azure Authentication extension, and an exporter that targets the traces endpoint from step 1. Authentication is Microsoft Entra, not an instrumentation key.
3. Point Plan Forge at the Collector's OTLP receiver and surface export errors:

```bash
export OTEL_EXPORTER_OTLP_ENDPOINT="http://localhost:4318"
export OTEL_LOG_LEVEL=error
```

### Option 2 — Azure Monitor OpenTelemetry Distro (not wired in Plan Forge)

The `@azure/monitor-opentelemetry` package configures its own exporter from inside the application process. `otel-init.mjs` starts the stock OpenTelemetry Node SDK and does not call the distro, so this is not an environment-variable setting. Use Option 1.

> **Retired route.** Earlier versions of this guide set `OTEL_EXPORTER_OTLP_ENDPOINT` to `https://<region>.in.applicationinsights.azure.com/v2.1/track` with an `x-ms-appinsights-key` header, and enabled tracing with `PFORGE_OTEL=true`. The `/v2.1/track` URL is the Application Insights track endpoint, which takes Application Insights telemetry envelopes rather than OTLP, and the code never read `PFORGE_OTEL`. Neither worked.

---

## What Plan Forge Sends

The spans the code emits today are `invoke_workflow`, `invoke_agent slice-N`, `run_gate slice-N` and `execute_tool <name>`, all kind `CLIENT` and none linked to a parent. The `gen_ai.chat` span and the `gen_ai.client.*` metrics are not emitted yet. [`otel-schema.md`](otel-schema.md) lists every attribute, and what the original specification described but the code does not do.

Where the spans land, and how their attributes are exposed, depends on your ingestion route, so the query below is illustrative. Adjust the table and column names to what your resource shows.

```kql
// Gate outcomes (illustrative)
dependencies
| where timestamp > ago(24h)
| where name startswith "run_gate"
| project timestamp, name,
          passed = tostring(customDimensions["pforge.gate.passed"]),
          run = tostring(customDimensions["pforge.run.id"])
```

---

## Multi-Agent OTel Semantic Conventions

A proposal for multi-agent OpenTelemetry conventions (`execute_task`, `agent_to_agent_interaction`) was under discussion between Microsoft and Cisco Outshift. Plan Forge emits neither. Its `invoke_agent` and `invoke_workflow` spans use the GenAI agent-span names, without the `gen_ai.operation.name` attribute that the convention pairs with them.

---

## Content Capture (PII Warning)

Plan Forge does not attach prompt or response text to spans, and it does not read a `telemetry.captureContent` setting, so there is nothing to disable before exporting to App Insights. If prompt capture is added, it must stay off by default: prompt text can contain PII, customer data or credentials, and App Insights retains data for up to 90 days by default.

---

## Seeing Plan Forge in Foundry

Exporting spans to the Application Insights resource attached to a Foundry project does not populate Foundry's agent trace view or trace evaluation by itself. Without a registration the traces still reach Application Insights but do not appear in the Foundry agent trace view. Microsoft's guidance for an agent that runs outside Foundry ([Register external agents for observability and evaluation](https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/register-external-agent)) is to:

1. connect an Application Insights resource to the Foundry project;
2. register the agent as an external agent, a record in the project that links incoming traces to the Foundry agent experience, with an `otel_agent_id`;
3. emit a top-level `invoke_agent` span, with `gen_ai.operation.name` set to `invoke_agent`, whose `gen_ai.agent.id` equals that ID.

Multi-turn evaluation by conversation additionally needs a stable `gen_ai.conversation.id` and the message attributes on the `invoke_agent` spans. Plan Forge emits none of `gen_ai.agent.id`, `gen_ai.operation.name` or `gen_ai.conversation.id` today, so its spans do not match a registered agent. Until it does, query Application Insights directly. Emitting a stable agent ID and an optional registration step are tracked in Phase-63, as opt-in features that change nothing for users who do not enable them.

---

## See Also

- [`docs/observability/otel-schema.md`](otel-schema.md) — Full OTel span + attribute schema
- [`docs/observability/audit-log-spec.md`](audit-log-spec.md) — `pforge audit export` for batch compliance export
- [`docs/integrations/byo-azure-openai.md`](../integrations/byo-azure-openai.md) — BYO Azure OpenAI provider setup
