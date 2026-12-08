# Plan Forge Event Schema — v1.0

> **Used by**: Phase 3 (WebSocket Hub), Phase 4-5 (Dashboard)
> **Transport**: WebSocket (localhost:3101)
> **Format**: JSON, one message per event
> **Versioned**: All events include `version: "1.0"` (M4)

---

## Common Fields

Every event includes:

```json
{
  "version": "1.0",
  "type": "event-type",
  "timestamp": "2026-04-04T09:30:00.000Z",
  "source": "orchestrator",
  "security_risk": "none"
}
```

| Field | Type | Description |
|-------|------|-------------|
| `version` | string | Schema version. Always `"1.0"`. |
| `type` | string | Event type identifier (see sections below). |
| `timestamp` | string | ISO-8601 UTC timestamp of emission. |
| `source` | string | System that emitted the event. One of `orchestrator`, `worker`, `hub`, `bridge`, `liveguard`, `crucible`, `skill`, `watcher`, `audit`, `forge-master`. |
| `security_risk` | string | Security risk level assessed at emission time. One of `none`, `low`, `medium`, `high`, `critical`. Defaults to `none`. |

---

## Forge-Master Observer Events

### `forge-master-insight`

Emitted by Forge-Master after a successful observer model turn when the model
identifies a notable pattern. The hub adds its common `version` and `timestamp`
fields to this event envelope.

| Field | Type | Description |
|-------|------|-------------|
| `type` | string | Always `forge-master-insight`. |
| `ts` | string | ISO-8601 timestamp for the insight observation. |
| `source` | string | Always `forge-master`. |
| `runId` | string | Included only when every event in the observed batch has the same non-empty run ID; limited to 80 characters. |
| `insight.id` | string | Stable `fmi-` fingerprint for de-duplication. It excludes evidence refs and time. |
| `insight.severity` | string | One of `info`, `warn`, or `critical`. |
| `insight.summary` | string | Insight summary, limited to 200 characters. |
| `insight.evidence` | array | Up to five `{eventType, ref}` references. |
| `insight.suggestedAction` | object or null | Advisory recommendation only; it is never dispatched. |

Each observer turn may emit at most five insights; each insight contains up to
five evidence items. The summary limit is 200 characters. Insights are kept in
a 50-entry in-process ring only and are lost when the process exits. Read them
with `forge_master_observe` using `action: "status"` and optional `limit` and
`cursor` pagination fields. The ring lives in the Forge-Master studio child;
`pforge-mcp` registers `forge_master_observe` as a proxy to that same child, so
any MCP client connected to a project's `pforge-mcp` can start the observer and
page its insights. There is no in-process fallback: if the child cannot be
reached, the tool returns `{ ok: false, error: "FORGE_MASTER_UNAVAILABLE" }`.

```json
{
  "type": "forge-master-insight",
  "version": "1.0",
  "timestamp": "2026-10-07T17:10:00.000Z",
  "ts": "2026-10-07T17:10:00.000Z",
  "source": "forge-master",
  "runId": "run-123",
  "insight": {
    "id": "fmi-0123456789abcdef",
    "severity": "warn",
    "summary": "The same gate failed repeatedly.",
    "evidence": [{ "eventType": "gate-failed", "ref": "slice-2" }],
    "suggestedAction": null
  }
}
```

---

## Event Types

### `permission-decision`
Emitted by an SDK-backed worker for every rejected permission request and for
every `url` or `mcp` approval. Payloads contain identifiers only—never prompt
content, URLs with paths or queries, command text, request bodies, or secrets.

| Field | Type | Description |
|-------|------|-------------|
| `kind` | string | SDK request kind, such as `url`, `mcp`, `write`, or `shell`. |
| `host` | string | Hostname only, present for `url`. |
| `tool` | string | `server/tool` identifier, present for `mcp`. |
| `verdict` | string | `approve` or `reject`. |
| `reason` | string | Bounded policy explanation. |

```json
{
  "type": "permission-decision",
  "kind": "mcp",
  "tool": "memory/search",
  "verdict": "reject",
  "reason": "MCP tool 'memory/search' is listed in tools.deny",
  "security_risk": "high"
}
```

### `scope-violation`
Emitted when `scope.enforce: warn|strict` observes a changed path outside the
slice's declared scope plus `scope.allowExtra`, and for every forbidden-path hit.
`off` retains the legacy `slice-scope-escape` event when the entire diff is
outside scope.

| Field | Type | Description |
|-------|------|-------------|
| `sliceNumber` | string | Slice identifier. |
| `sliceTitle` | string | Bounded slice title. |
| `mode` | string | `off`, `warn`, or `strict`. |
| `outOfScope` | array | Up to 50 normalized changed paths. |
| `forbiddenHits` | array | Up to 50 forbidden paths that changed. |
| `reason` | string | `scope-violation`, `scope-escape`, or `forbidden-path`. |

### `routing-decision`
Emitted once per completed slice attempt set. The payload is bounded to one
chosen model, at most eight considered candidates, and no more than 1 KiB.
It never contains prompt content, credentials, request bodies, or raw provider
rejection messages.

| Field | Type | Description |
|-------|------|-------------|
| `sliceNumber` | string | Slice identifier. |
| `chosen` | string | Chosen or routed model identifier. |
| `source` | string | `override`, `plan-tag`, `autoTier`, `escalation`, or `default`. |
| `considered` | array | Up to eight `{ model, score?, samples?, rejectedBecause? }` rows. |
| `reason` | string | Bounded, deterministic explanation. |

```json
{
  "type": "routing-decision",
  "sliceNumber": "3",
  "chosen": "gpt-6-luna",
  "source": "autoTier",
  "considered": [
    { "model": "auto", "score": 0.95, "samples": 12 },
    { "model": "gpt-6-luna", "rejectedBecause": "higher-cost" }
  ],
  "reason": "Auto-tier 'balance' selected the worker model for complexity 5."
}
```

### `connected`
Sent to client on connection. Includes event history replay.

```json
{
  "type": "connected",
  "version": "1.0",
  "clientId": "uuid",
  "label": "dashboard",
  "historySize": 42,
  "timestamp": "..."
}
```

### `run-started`
Emitted when `runPlan()` begins execution.

```json
{
  "type": "run-started",
  "plan": "docs/plans/Phase-1.md",
  "mode": "auto",
  "model": "claude-sonnet-5.5",
  "sliceCount": 8,
  "executionOrder": ["1", "2", "3"]
}
```

### `slice-started`
Emitted when a slice begins execution.

```json
{
  "type": "slice-started",
  "sliceId": "1",
  "title": "Database Migration"
}
```

### `slice-completed`
Emitted when a slice passes all validation gates.

```json
{
  "type": "slice-completed",
  "sliceId": "1",
  "status": "passed",
  "duration": 45000,
  "tokens": { "tokens_out": 4200, "model": "claude-sonnet-5.5" },
  "cost_usd": 0.12
}
```

### `slice-failed`
Emitted when a slice or its validation gate fails.

```json
{
  "type": "slice-failed",
  "sliceId": "1",
  "status": "failed",
  "error": "Build failed: ...",
  "failedCommand": "dotnet build"
}
```

### `chat-completed`
Emitted for every worker attempt that returns a model plus reported token
usage. Token fields that the provider did not report are `null`, never `0`.
Payloads never contain prompt or completion text.

```json
{
  "type": "chat-completed",
  "model": "gpt-6-luna",
  "provider": "openai",
  "inputTokens": 12000,
  "outputTokens": 1800,
  "cacheReadTokens": 4000,
  "cacheCreationInputTokens": 250,
  "reasoningTokens": 300,
  "costUsd": 0.042,
  "durationMs": 18234,
  "sliceNumber": "3",
  "sliceId": "3",
  "runId": "2026-12-07T22-10-00-000Z_Phase-X"
}
```

### `run-completed`
Emitted when all slices finish (pass or fail).

```json
{
  "type": "run-completed",
  "status": "completed",
  "results": { "passed": 8, "failed": 0 },
  "totalDuration": 2700000,
  "cost": { "total_cost_usd": 1.23 },
  "sweep": { "clean": true },
  "analyze": { "score": 91 },
  "report": "All slices: 8 passed, 0 failed. Cost: $1.23. Sweep: clean. Score: 91/100."
}
```

### `run-aborted`
Emitted when execution is aborted via `forge_abort`.

```json
{
  "type": "run-aborted",
  "sliceId": "3",
  "reason": "User abort"
}
```

---

## Skill Events

### `skill-started`
Emitted when a skill begins execution via `forge_run_skill`.

```json
{
  "type": "skill-started",
  "version": "1.0",
  "skillName": "test-sweep",
  "stepCount": 5,
  "args": "unit tests only",
  "timestamp": "..."
}
```

### `skill-step-started`
Emitted when a skill step begins.

```json
{
  "type": "skill-step-started",
  "version": "1.0",
  "skillName": "test-sweep",
  "stepNumber": 1,
  "stepName": "Unit Tests",
  "timestamp": "..."
}
```

### `skill-step-completed`
Emitted when a skill step finishes (pass or fail).

```json
{
  "type": "skill-step-completed",
  "version": "1.0",
  "skillName": "test-sweep",
  "stepNumber": 1,
  "stepName": "Unit Tests",
  "status": "passed",
  "duration": 12000,
  "timestamp": "..."
}
```

### `skill-completed`
Emitted when all skill steps finish.

```json
{
  "type": "skill-completed",
  "version": "1.0",
  "skillName": "test-sweep",
  "status": "completed",
  "stepsPassed": 4,
  "stepsFailed": 1,
  "totalDuration": 45000,
  "timestamp": "..."
}
```

---

## Crucible Events (v2.37+)

Emitted by the Crucible subsystem (`forge_crucible_*` tools) as smelts progress
through the idea → hardened-spec funnel. Payload is wrapped in a `data` object,
consistent with LiveGuard event conventions.

### `crucible-smelt-started`
Emitted when `forge_crucible_submit` creates a new smelt.

```json
{
  "type": "crucible-smelt-started",
  "version": "1.0",
  "data": {
    "id": "uuid",
    "lane": "feature",
    "source": "human"
  },
  "timestamp": "..."
}
```

### `crucible-smelt-updated`
Emitted when `forge_crucible_ask` records an answer and advances the interview.
`totalQuestions` is `null` until Slice 01.3 wires the interview engine.

```json
{
  "type": "crucible-smelt-updated",
  "version": "1.0",
  "data": {
    "id": "uuid",
    "questionIndex": 2,
    "totalQuestions": null
  },
  "timestamp": "..."
}
```

### `crucible-smelt-finalized`
Emitted when `forge_crucible_finalize` claims a phase number and writes
`docs/plans/Phase-NN.md`.

```json
{
  "type": "crucible-smelt-finalized",
  "version": "1.0",
  "data": {
    "id": "uuid",
    "phaseName": "Phase-07",
    "planPath": "/abs/path/to/docs/plans/Phase-07.md"
  },
  "timestamp": "..."
}
```

---

## Bridge Events

### `approval-requested`
Emitted when the bridge pauses execution and requests external approval.

```json
{
  "type": "approval-requested",
  "version": "1.0",
  "runId": "Phase-1-AUTH-20260406T093000",
  "plan": "docs/plans/Phase-1-AUTH-PLAN.md",
  "channels": ["telegram", "slack"],
  "timeoutMinutes": 30,
  "timestamp": "..."
}
```

### `approval-received`
Emitted when an external approval callback is received.

```json
{
  "type": "approval-received",
  "version": "1.0",
  "runId": "Phase-1-AUTH-20260406T093000",
  "action": "approve",
  "approver": "srnichols",
  "timestamp": "..."
}
```

### `bridge-notification-sent`
Emitted after a webhook notification is successfully dispatched to a channel.

```json
{
  "type": "bridge-notification-sent",
  "version": "1.0",
  "channel": "telegram",
  "platform": "telegram",
  "eventType": "run-completed",
  "status": "sent",
  "timestamp": "..."
}
```

### `bridge-notification-failed`
Emitted when a webhook dispatch fails (network error, bad status, etc.).

```json
{
  "type": "bridge-notification-failed",
  "version": "1.0",
  "channel": "slack",
  "error": "HTTP 403 Forbidden",
  "timestamp": "..."
}
```

---

## Escalation & CI Events

### `slice-escalated`
Emitted when a slice is escalated to quorum for multi-model consensus review.

```json
{
  "type": "slice-escalated",
  "version": "1.0",
  "sliceId": "3",
  "reason": "complexity threshold exceeded",
  "models": ["claude-opus-5.5", "gpt-6-sol", "grok-4.7"],
  "timestamp": "..."
}
```

### `ci-triggered`
Emitted when a CI workflow is dispatched from a plan run.

```json
{
  "type": "ci-triggered",
  "version": "1.0",
  "workflow": "ci.yml",
  "ref": "main",
  "inputs": { "plan": "docs/plans/Phase-1-AUTH-PLAN.md" },
  "timestamp": "..."
}
```

---

## Client → Server Messages

### `set-label`
Update the client's label in the session registry.

```json
{
  "type": "set-label",
  "label": "my-dashboard"
}
```

---

## LiveGuard Events (v2.27+)

### `liveguard-drift`
Emitted when drift score changes. Used by dashboard Health tab.

```json
{
  "type": "liveguard-drift",
  "data": { "score": 82, "delta": -3, "violations": 2, "timestamp": "2026-04-13T..." }
}
```

### `liveguard-incident`
Emitted when an incident is captured or resolved.

```json
{
  "type": "liveguard-incident",
  "data": { "id": "INC-001", "severity": "high", "description": "...", "status": "open" }
}
```

### `liveguard-triage`
Emitted when alert triage runs.

```json
{
  "type": "liveguard-triage",
  "data": { "alertCount": 5, "topSeverity": "high", "rankedAlerts": [...] }
}
```

### `liveguard-secret-scan`
Emitted after a secret scan completes.

```json
{
  "type": "liveguard-secret-scan",
  "data": { "clean": false, "findingsCount": 2, "scannedAt": "2026-04-13T..." }
}
```

### `liveguard-tool-completed`
Generic event emitted after any LiveGuard tool executes.

```json
{
  "type": "liveguard-tool-completed",
  "tool": "forge_drift_report",
  "status": "OK",
  "durationMs": 1234
}
```

### `fix-proposal-ready`
Emitted when `forge_fix_proposal` generates a new fix plan.

```json
{
  "type": "fix-proposal-ready",
  "data": { "fixId": "INC-001", "plan": "docs/plans/auto/LIVEGUARD-FIX-INC-001.md", "source": "incident" }
}
```

### `watch-snapshot-completed`
Emitted when `forge_watch` builds a snapshot of a target project. Consumed by the dashboard Watcher tab.

```json
{
  "type": "watch-snapshot-completed",
  "data": {
    "target": "../my-app",
    "runState": "in-progress",
    "runId": "run-2026-04-17-0930",
    "anomalyCount": 2,
    "cursor": "2026-04-17T09:30:45.123Z",
    "counts": { "slicesStarted": 3, "slicesCompleted": 2, "slicesFailed": 0, "quorumDispatched": 1, "skillsStarted": 0 }
  }
}
```

### `watch-anomaly-detected`
Emitted when `forge_watch` detects one or more anomalies. One event per watch invocation, not per anomaly.

```json
{
  "type": "watch-anomaly-detected",
  "data": {
    "target": "../my-app",
    "runId": "run-2026-04-17-0930",
    "anomalies": [
      { "code": "slice-failed", "severity": "high", "message": "Slice 3 failed after 2 retries" },
      { "code": "model-escalated", "severity": "warn", "message": "Slice 2 escalated to claude-opus-5.5" }
    ]
  }
}
```

Anomaly codes: `stalled`, `tokens-zero`, `high-retries`, `slice-failed`, `all-skipped`, `gate-on-prose`, `model-escalated`, `quorum-dissent`, `quorum-leg-stalled`, `skill-step-failed`.

### `watch-advice-generated`
Emitted when `forge_watch` analyze-mode produces narrative advice from a frontier model.

```json
{
  "type": "watch-advice-generated",
  "data": {
    "target": "../my-app",
    "runId": "run-2026-04-17-0930",
    "model": "claude-opus-5.5",
    "tokensIn": 8432,
    "tokensOut": 512,
    "durationMs": 4821,
    "advicePreview": "The stalled slice appears to be waiting on..."
  }
}
```

### `tempering-bug-validated-fixed`
Emitted when `forge_bug_validate_fix` confirms a bug is fixed — all scanners pass re-run.

```json
{
  "type": "tempering-bug-validated-fixed",
  "data": {
    "bugId": "bug-2026-04-19-001",
    "scanner": "unit",
    "verdict": "fixed",
    "attempt": {
      "at": "2026-04-19T12:00:00.000Z",
      "scanners": ["unit"],
      "result": "pass"
    }
  }
}
```

---

## Connection

```
ws://127.0.0.1:3101?label=dashboard
```

Port may differ if 3101 was unavailable — check `.forge/server-ports.json`:

```json
{
  "ws": 3101,
  "pid": 12345,
  "startedAt": "2026-04-04T09:30:00.000Z"
}
```
