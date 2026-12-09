# `.forge/` Directory Schema

> **Version**: 2.1
> **Last Updated**: 2026-12-08
> **Reflects**: Plan Forge v3.36.x. The `.forge.json` keys, the run-directory file list and the state-file lists were checked against the code that writes them: `pforge-mcp/capabilities/schemas.mjs` (config), `pforge-mcp/orchestrator/` and `pforge-mcp/telemetry.mjs` (run artifacts), `pforge-mcp/memory.mjs` (state files). The JSON examples for `run.json`, `slice-N.json`, `summary.json` and `cost-history.json` are illustrative and were not re-derived field by field.

This document defines every file and directory under `.forge/`, their format, which tool creates them, and their purpose.

---

## Core Configuration

### `.forge.json`
- **Path**: Project root (not inside `.forge/`)
- **Format**: JSON
- **Created By**: `setup.ps1` / `setup.sh`
- **Used By**: All tools, orchestrator, dashboard
- **Schema**: `CONFIG_SCHEMA` in `pforge-mcp/capabilities/schemas.mjs`, also returned by `forge_capabilities` as `config.schema`. The manual's [`.forge.json` reference](manual/forge-json-reference.html) describes every key.
- **Example** (a project that overrides a few defaults):
```json
{
  "pipelineVersion": "2.0",
  "templateVersion": "3.36.1",
  "preset": "typescript",
  "agents": ["claude", "cursor", "codex"],
  "modelRouting": {
    "execute": "gpt-6-sol",
    "review": "claude-opus-5.5",
    "default": "auto"
  },
  "maxParallelism": 3,
  "maxRetries": 1,
  "gateRunner": "host",
  "gateAllowedPrefixes": ["az bicep"],
  "routing": { "copilotSdk": "prefer", "autoTier": "complexity" },
  "permissions": { "unknownKinds": "reject" },
  "scope": {
    "enforce": "warn",
    "allowExtra": ["**/package-lock.json", "**/pnpm-lock.yaml", "**/yarn.lock"]
  },
  "telemetry": { "agentId": "plan-forge/my-project" },
  "foundry": { "enabled": false },
  "quorum": {
    "enabled": false,
    "auto": true,
    "threshold": 7,
    "models": ["claude-opus-5.5", "gpt-6-sol", "grok-4.7"],
    "reviewerModel": "claude-opus-5.5",
    "dryRunTimeout": 300000
  },
  "extensions": []
}
```

Top-level keys (defaults in parentheses):

| Key | Purpose |
|-----|---------|
| `pipelineVersion` (`"2.0"`), `templateVersion` | Pipeline and installed template versions |
| `projectName` | Names the project for OpenBrain memory scoping |
| `preset` | Stack preset: `dotnet`, `typescript`, `python`, `java`, `go`, `swift`, `rust`, `php`, `azure-iac` or `custom` |
| `agents` | Configured agent adapters (`claude`, `cursor`, `codex`) |
| `modelRouting` | Per-purpose models: `execute`, `review`, `default` |
| `maxParallelism` (`3`), `maxRetries` (`1`) | Concurrent `[P]` slices; gate-failure retries |
| `toolProfiles` (`["core"]`) | MCP tool profiles the server lists at start; agents load more with `forge_tool_profile` |
| `gateRunner` (`"host"`), `gatePreflight` (`"warn"`) | Run gates on the host or in the project's Dev Container; check that each gate's tools are installed before a run |
| `gateAllowedPrefixes` (`[]`) | Extra commands a validation gate may start with, beyond the built-in list |
| `resumeOnRetry` (`true`) | A slice retry resumes the worker's previous session instead of starting cold |
| `maxRunHistory` (`50`), `maxRunAgeDays` (`30`) | Run-directory retention; a run is pruned when it fails either limit |
| `runIsolation` (`"branch"`), `runIntegration` (`"fast-forward"`), `draftPullRequest` (`true`) | Auto runs work on a `pforge/run/<plan>-<time>` branch; what happens to it when every slice passes |
| `impactGate` | After a slice's gate passes, run the tests related to the files it changed |
| `quorum` | Multi-model consensus: `enabled`, `auto`, `threshold`, `preset`, `models`, `reviewerModel`, `dryRunTimeout` |
| `routing` | Worker routing switches: `copilotSdk`, `grokCli`, `autoTier` |
| `permissions`, `scope` | SDK unknown-kind policy plus changed-path enforcement (`off`, `warn`, `strict`) |
| `azure`, `pricing` | Entra scope and dated Azure router-fee attribution |
| `telemetry` | Stable `gen_ai.agent.id`; prompt/completion capture is not a setting |
| `foundry` | Optional external-agent registration and evaluation; `enabled` defaults to `false` |
| `hooks`, `openclaw` | LiveGuard hook configuration; optional OpenClaw analytics bridge |
| `runtime`, `brain` | Opt-in inner-loop subsystems (gate synthesis, reviewer) and memory federation |
| `extensions` | Installed extensions |

---

## Run Results

### `.forge/runs/<timestamp>_<plan-name>/`
- **Created By**: `forge_run_plan` / `pforge run-plan`
- **Naming**: ISO timestamp (colons replaced by hyphens) + plan filename
- **Example**: `.forge/runs/2026-04-04T09-30-00-000Z_Phase-1-AUTH-PLAN/`

### `.forge/runs/<timestamp>/run.json`
- **Format**: JSON
- **Created By**: Orchestrator — at run start
- **Schema**:
```json
{
  "plan": "docs/plans/Phase-1-AUTH-PLAN.md",
  "startTime": "2026-04-04T09:30:00.000Z",
  "model": "claude-opus-5.5",
  "modelRouting": { "default": "auto" },
  "mode": "auto",
  "sliceCount": 8,
  "executionOrder": ["1", "2", "3", "4", "5", "6", "7", "8"]
}
```

### `.forge/runs/<timestamp>/slice-N.json`
- **Format**: JSON
- **Created By**: Orchestrator — after each slice completes
- **Schema**:
```json
{
  "number": "1",
  "title": "Database Migration",
  "status": "passed",
  "duration": 45000,
  "exitCode": 0,
  "gateStatus": "passed",
  "gateOutput": "Build succeeded. 0 warnings.",
  "gateError": null,
  "tokens": {
    "tokens_in": "unknown",
    "tokens_out": 4200,
    "model": "claude-opus-5.5",
    "cost_usd": 0.12
  },
  "worker": "gh-copilot",
  "model": "claude-opus-5.5",
  "scopeViolations": ["docs/unplanned.md"],
  "routing": {
    "chosen": "claude-opus-5.5",
    "source": "plan-model",
    "considered": [],
    "reason": "The slice's explicit model was selected."
  }
}
```

`scopeViolations` is bounded and may carry a `truncated` companion in the
full result. `routing` is bounded to a chosen model, source, reason, and at most
eight considered candidates. It contains no prompt, response, credential, or
token payload. These are embedded fields, not new standalone files.

### `.forge/runs/<timestamp>/slice-N-log.txt`
- **Format**: Plain text
- **Created By**: Orchestrator — worker stdout/stderr capture
- **Used By**: Dashboard Session Replay
- **Contents**: Worker name, model, timestamps, full stdout + stderr

### `.forge/runs/<timestamp>/slice-N-quorum.json`
- **Format**: JSON
- **Created By**: Orchestrator — when slice runs with quorum mode (v2.5)
- **Schema**:
```json
{
  "score": 8,
  "signals": { "scopeWeight": 0.8, "dependencyWeight": 0.75, "securityWeight": 0.67, "databaseWeight": 0.33, "gateWeight": 0.6, "taskWeight": 0.8, "historicalWeight": 0 },
  "threshold": 7,
  "models": ["claude-opus-5.5", "gpt-6-sol", "grok-4.7"],
  "successfulLegs": 3,
  "totalLegs": 3,
  "dispatchDuration": 125000,
  "reviewerFallback": false,
  "reviewerCost": 0.32
}
```

### `.forge/runs/<timestamp>/summary.json`
- **Format**: JSON
- **Created By**: Orchestrator — at run completion
- **Schema**:
```json
{
  "plan": "docs/plans/Phase-1-AUTH-PLAN.md",
  "startTime": "2026-04-04T09:30:00.000Z",
  "endTime": "2026-04-04T10:15:00.000Z",
  "mode": "auto",
  "model": "claude-opus-5.5",
  "sliceCount": 8,
  "results": { "passed": 8, "failed": 0, "skipped": 0, "total": 8 },
  "totalDuration": 2700000,
  "totalTokensOut": 42000,
  "status": "completed",
  "sweep": { "ran": true, "clean": true, "markerCount": 0 },
  "analyze": { "ran": true, "score": 91 },
  "report": "All slices: 8 passed, 0 failed. Sweep: clean. Score: 91/100.",
  "sliceResults": []
}
```

### `.forge/runs/<timestamp>/events.log`
- **Format**: Plain text (newline-delimited timestamped events)
- **Created By**: Orchestrator — event bus log handler
- **Used By**: WebSocket hub replays events for late-joining clients

### `.forge/runs/<timestamp>/trace.json`
- **Format**: JSON (OTLP-compatible span tree)
- **Created By**: `writeTrace` in `pforge-mcp/telemetry.mjs`, at run end
- **Used By**: Dashboard **Traces** tab
- **Schema**: `{ resource, traceId, spans: [{ spanId, parentSpanId, name, kind, startTime, endTime, status, attributes, events, logSummary }] }`. Spans are `SERVER` (the run), `INTERNAL` (a slice) and `CLIENT` (a worker spawn or gate). Attribute names follow the OpenTelemetry `gen_ai.*` conventions described in [`observability/otel-schema.md`](observability/otel-schema.md).

### `.forge/runs/<timestamp>/manifest.json`
- **Format**: JSON
- **Created By**: `writeManifest` in `pforge-mcp/telemetry.mjs`, at run end
- **Purpose**: Registry of what the run produced
- **Schema**:
```json
{
  "runId": "2026-04-04T09-30-00-000Z_Phase-1-AUTH-PLAN",
  "traceId": "…",
  "plan": "docs/plans/Phase-1-AUTH-PLAN.md",
  "startTime": "2026-04-04T09:30:00.000Z",
  "endTime": "2026-04-04T10:15:00.000Z",
  "status": "completed",
  "artifacts": ["run.json", "summary.json", "trace.json", "events.log"],
  "slices": [{ "number": "1", "result": "slice-1.json", "log": "slice-1-log.txt", "status": "passed" }]
}
```

### Other files in a run directory
- `orphans-slice-<n>.json` — files that were already dirty when slice `n` started and were left out of its commit (`pforge-mcp/orchestrator/git-safety.mjs`).
- `slices/<n>/network.log` — hosts a worker contacted, written when the plan
  declares `network.allowed`; `network.enforce: true` also makes the proxy and
  SDK permission handler reject non-matches (`pforge-mcp/orchestrator/run-plan.mjs`).

### `.forge/runs/index.jsonl`
- **Format**: JSONL, append-only; a malformed line is skipped when the index is read
- **Created By**: `appendRunIndex` in `pforge-mcp/telemetry.mjs`, one line per run
- **Schema**: `{ runId, plan, status, startTime, endTime, dir, sliceCount }`
- **Retention**: run directories are pruned when they exceed `maxRunHistory` or `maxRunAgeDays` (see `.forge.json`); the newest run is always kept

---

## Cost Tracking

### `.forge/cost-history.json`
- **Format**: JSON array
- **Created By**: Cost calculation engine
- **Schema**:
```json
[
  {
    "runId": "2026-04-04T09-30-00-000Z_Phase-1-AUTH-PLAN",
    "date": "2026-04-04",
    "model": "claude-opus-5.5",
    "tokensIn": 15000,
    "tokensOut": 42000,
    "costUSD": 0.85,
    "plan": "Phase-1-AUTH-PLAN"
  }
]
```

---

## Infrastructure

### `.forge/server-ports.json`
- **Format**: JSON
- **Created By**: WebSocket hub — when HTTP/WS servers start
- **Used By**: Dashboard connects to correct port
- **Schema**:
```json
{
  "http": 3100,
  "ws": 3101,
  "pid": 12345,
  "startedAt": "2026-04-04T09:30:00.000Z"
}
```

### `.forge/capabilities.json`
- **Format**: JSON
- **Created By**: `setup.ps1` / `setup.sh` (step 5b) — machine-readable discovery
- **Schema**: Lists available tools, installed extensions, supported commands. The live surface is `forge_capabilities`.

### `.forge/active-plan`
- **Format**: Plain text; the first line is a repo-relative plan path
- **Created By**: You, optionally
- **Used By**: The PreToolUse hook (`check-forbidden.ps1` / `.sh`) to choose whose Forbidden Actions to enforce. Without it, the hook uses the only plan whose status line says In Progress, or else the only HARDENED or Ready one; when several qualify it enforces nothing. See [COPILOT-VSCODE-GUIDE.md](COPILOT-VSCODE-GUIDE.md).

### `.forge/team-activity.jsonl`
- **Format**: JSONL, append-only
- **Created By**: The orchestrator, which appends one summary record (with the run's status) when a run ends
- **Used By**: `forge_team_activity`, `forge_team_dashboard` and the dashboard Team tab, which show per-developer activity and a conflict-risk level when several developers are active at once

---

## Extensions

### `.forge/extensions/`
- **Created By**: `pforge ext install`
- **Contains**: Installed extension directories (each has `extension.json`, agents, prompts, instructions)

---

## State files and directories

Everything else under `.forge/` is runtime state. Entries written by features added since this document's first version (each path checked against the module that writes it):

| Path | Purpose | Written by |
|------|---------|-----------|
| `copilot-models.json` | Six-hour cache of the models your Copilot account can use | `orchestrator/copilot-live-models.mjs` |
| `foundry-deployments.json` | Operator-edited map from Azure OpenAI deployment names to model names, read when pricing a slice | `cost-service.mjs` (read) |
| `trajectories/<plan>/slice-<n>.md` | Trajectory note written when a slice passes | `memory.mjs` |
| `plans/<plan>/postmortem-<timestamp>.json` | Run postmortem; the newest 10 per plan are kept | `orchestrator/run-plan/postmortem.mjs` |
| `proposed-fixes/*.patch` | Advisory patch drafts when a gate fails; never applied without review | `orchestrator/run-plan.mjs` |
| `skills-auto/` | Auto-skill library; a skill is promoted after repeated reuse | `memory.mjs` |
| `reviews/` | Advisory reviewer verdicts | `brain.mjs` |
| `analysis/` | Reports from `pforge analyze --quorum` and `pforge diagnose` | `pforge analyze`, `pforge diagnose` |
| `update-pending/` | The new version of a guidance file you edited, saved by `pforge update` | `update-pending.mjs` |
| `update-backups/<timestamp>/` | Files an update moved out of `pforge-mcp`, `pforge-master` or `pforge-sdk` because a release stopped shipping them | `update-guard.mjs` |

`forge_memory_report` lists a `.forge/` entry it does not recognise as an orphan. It recognises these files, as listed in `_findForgeOrphans` in `pforge-mcp/memory.mjs`:

- **Files**: `liveguard-memories.jsonl`, `liveguard-events.jsonl`, `openbrain-queue.jsonl`, `openbrain-queue.archive.jsonl`, `openbrain-dlq.jsonl`, `openbrain-stats.jsonl`, `hub-events.jsonl`, `drift-history.jsonl`, `drift-history.json`, `incidents.jsonl`, `regression-history.jsonl`, `env-diff-history.jsonl`, `memory-search-cache.jsonl`, `quorum-history.jsonl`, `watch-history.jsonl`, `health-dna.jsonl`, `team-activity.jsonl`, `model-performance.json`, `cost-history.json`, `dashboard-state.json`, `server-ports.json`, `last-orch.pid`, `secrets.json`, `rbac.example.json`, `update-check.json`, `version-check.json`, `secret-scan-cache.json`, `fm-prefs.json`, `forge-master-observer-state.json`, `fix-proposals.json`, `local-recall-index.json`
- **Directories**: `runs`, `traces`, `telemetry`, `plans`, `digests`, `trajectories`, `crucible`, `tempering`, `runbooks`, `graph`, `bugs`, `analysis`, `fm-sessions`, `skills-auto`, `cache`, `validation`, `chain-logs`, `health`, `archive`, `network-logs`, `notifications`, `hammer-forge-master`, `load-sim`, `orchestrator-logs`

Log, pid and temporary files (`*.log`, `*.pid`, `tmp-*`, `*.bak`) are treated as ephemeral rather than orphans, and `pforge forge-home-cleanup` moves stale ones to `.forge/archive/<YYYY-MM>/`.

### `.forge/evals/<name>.jsonl`
- **Format**: JSONL, one Foundry-compatible outcome row per slice
- **Created By**: `pforge eval export --out .forge/evals/<name>.jsonl`
- **Contents**: Local run metadata plus optional redacted/truncated `query` and
  `response` fields when `--include-content` is explicit
- **Lifecycle**: User-selected output path; the command creates parent
  directories. No path is created unless an operator runs the offline export.

The optional Foundry registration and evaluation commands do not add another
`.forge/` artifact. Their request/result is returned to the caller, and
credentials stay in environment variables or `.forge/secrets.json`.

---

## Gitignore

Setup and `pforge self-update` keep a managed block in the project's `.gitignore`, between the markers `# >>> plan-forge managed (do not edit between markers) >>>` and `# <<< plan-forge managed <<<`:
```
**/.forge/
.forge/secrets.json
pforge-mcp/node_modules/
pforge-mcp/cli-schema.json
pforge-mcp/.vitest-results.json
pforge-master/node_modules/
pforge-sdk/node_modules/
```

`**/.forge/` ignores every `.forge/` directory, so none of the files above is committed. `.forge.json` in the project root is not in the block; it follows your own ignore rules. This schema document lives at `docs/forge-directory-schema.md` because the `.forge/` directory itself is never committed.
