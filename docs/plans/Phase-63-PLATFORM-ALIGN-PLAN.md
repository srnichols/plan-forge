---
lane: full
source: agent
phaseId: Phase-63
linkedBugs: []
relatedIssues: []
lockHash: b12da32a66b320fe383b3686273e00e51978fa7beec0fb6259a714955fc36a54
---
# Phase-63: PLATFORM-ALIGN — Guardrails that fire on the Copilot harness, enforceable scope, standards-based telemetry, and optional Microsoft Foundry adapters

> **Status**: ✅ Complete. All 16 slices shipped. See [What actually shipped](#what-actually-shipped).
> **Tracks**: `pforge-mcp/forbidden-matcher.mjs`, `templates/.github/hooks/**` and `.github/hooks/**`, `setup.ps1` / `setup.sh` (root `.mcp.json`), `pforge.ps1` / `pforge.sh` (new `cost`, `eval` and `foundry` commands), `pforge-mcp/orchestrator/{sdk-worker,run-plan,git-safety,scope-match,task-scope-lint,worker-spawn,auto-tier,model-scoring,constants}.mjs`, `pforge-mcp/{telemetry,otel-init,cost-service,hook-status,update-plan,enums,redaction}.mjs`, `pforge-mcp/EVENTS.md`, `pforge-mcp/foundry/` (new, optional), `pforge-mcp/capabilities/**`, `action.yml`, `scripts/validate-action.sh`, `docs/**`.
> **Pipeline**: Specify ✅ (this doc) → Harden ⏳ → Execute → Review → Ship
> **Depends on**: none. Independent of Phase-62 (hardened, on hold) and of Phase-61, which shipped in v3.33.0. Phase-62 Slices 1 and 29 also edit `pforge-mcp/capabilities/schemas.mjs`; run this phase first or rebase.
> **Manual steps**: Slice 1 task 5 (observe the hook on a live Copilot CLI and a live VS Code Copilot harness) and the optional live Foundry check in Slice 13 need a human. They are labelled **MANUAL (operator)**: the agent prepares everything, writes a handoff note, and stops; no gate depends on them.
> **Cost estimate** (`forge_estimate_quorum`, 2026-11-22, historical calibration, post-hardening): auto **$8.54** (16/16 slices quorum, recommended) · speed $8.54 · power $114.35 · off $0.24. The 25 % budget stop condition is measured against the mode actually chosen.
> **Session breaks**: required after Slice 3 (milestone A), Slice 6 (B), Slice 9 (C), Slice 11 (D), and Slice 13 (E); commit each completed slice, start a fresh session, and resume with `pforge run-plan --resume-from <n>`.
> **Session budget**: 16 slices in 6 milestones. Milestone E (Foundry) is optional and can be skipped without affecting any other slice.

---

## Execution Hold

Lift the hold only when all of these are true:

- [x] Owner decisions recorded for **D1**, **D3**, **D4** and **D8** (approved 2026-11-21; see Required Decisions).
- [x] Owner approval recorded for all consequential and drafting-time decisions D1–D12, including D11/D12's approved deferral.
- [x] The D1 amendment to `PROJECT-PRINCIPLES.md` is merged into `planning/main` through a human-approved PR (Governance section). Slice 13 may not start before this; all other slices may.
- [x] Work happens on `docs/sync-docs-and-phase-63-plan`, whose merge base is `origin/planning/main` and which was nine commits ahead / zero behind at hardening time.
- [x] Before Slice 1, `git status` had no tracked changes (the explicitly ignored untracked ebook was not plan work).
- [x] No other in-flight plan edited `pforge-mcp/forbidden-matcher.mjs`, `templates/.github/hooks/**`, `pforge-mcp/orchestrator/sdk-worker.mjs`, `pforge-mcp/telemetry.mjs` or `pforge-mcp/capabilities/schemas.mjs`.
- [x] `lockHash` was recomputed with the repository parser after the final scope, gate and Forbidden edits.
- [x] Prior postmortems: none existed for this plan (`.forge/plans/Phase-63-PLATFORM-ALIGN-PLAN/` absent): first execution is complete.

## Read-First Safety Contract

Read **Scope Contract → Forbidden** and **Stop Conditions** before Slice 1 and at every re-anchor. Scope expansion, a security breach, or a failed build/test gate halts execution as written below; approval, a passing test, a `crucibleId`, and `lockHash` do not substitute for one another.

## Scope Contract — Read First

Execute only the listed Scope Contract and active slice `**Files**`; out-of-scope work and every Forbidden action remain binding. Any needed scope expansion stops the run for plan revision. The detailed, authoritative `## Scope Contract` below also constrains `lockHash`.

## Stop Conditions — Read First

Stop on build/test failure, scope violation, secret/security breach, approval or contract drift, external-API contract drift, forbidden default behavior, or budget overrun. Preserve evidence and follow the matching recovery in the detailed `## Stop Conditions` below.

## Raw Idea

An external "Next-Generation AI SDLC" plan was reviewed against the codebase (11 of its 14 themes already exist fully or partly), and the Microsoft and GitHub platforms changed substantially around Ignite 2026. Keep only what fills a real gap in Plan Forge today, fix what the review found broken, and treat Microsoft Foundry capabilities (hosted agents, Evaluations, Optimizer, Training, Foundry Local, model router) as **optional integrations**: usable by anyone who wants them, invisible to everyone else. The owner approved amending Principle 7 to allow that (D1).

## Why this phase exists

The review found things that are broken or missing, ordered by consequence:

1. **The hook that enforces Forbidden Actions does not fire on the Copilot CLI (observed).** On 2026-11-21, with Copilot CLI 1.0.98, a trusted folder, the shipped hook files and a plan whose Forbidden Actions names `secret.txt`, the agent created `secret.txt` (A16). The ingredients were observed separately: the model edits files with `apply_patch`, whose hook payload is the raw patch text (the path appears only in `*** Add File:` headers) under the tool name `Edit` (PascalCase events) or `apply_patch` (camelCase); a probe answering with only the nested `hookSpecificOutput` blocked nothing, while a top-level `permissionDecision` answer and a dual-shape answer both blocked. Reading the source, `check-forbidden` matches only the Local tool names (`editFiles`, `create_file`, …) and a `filePath` key, and denies only in the nested form, so it allows these payloads and could not deny them in the CLI's accepted shape anyway. That last step was **inferred from the source, not traced by running the script**, so Slice 1 first runs the unmodified scripts against the captured payloads and expects the `apply_patch` and `Edit` fixtures to fail. In prompt mode (`-p`, including the orchestrator's `--allow-all`) the CLI also skips a repository's hooks unless the folder is trusted. Separately, `plan-forge.json` has no `"version": 1` and a non-array `preCommit`; the hooks reference says structural errors reject a whole file, while CLI 1.0.98 loads it and ignores `preCommit` as an unknown event, so that part is a contract and forward-compatibility fix. The Local harness is removed in February 2027. Not yet observed: VS Code's Copilot harness.
2. **Guardrails the plan frontmatter promises are partly decorative.** The SDK worker's permission handler approves everything except destructive shell and forbidden-path writes (it receives no `tools.deny`, `network.allowed` or `network.enforce`); `detectScopeEscape` fails a slice only when the **entire** diff is outside `[scope:]`, so a mixed diff passes; the scope-lint message says "blocks or reverts".
3. **Nothing checks scope, Forbidden paths or `lockHash` outside the orchestrator.** A PR from the Copilot cloud agent or a human skips every one of those checks.
4. **Telemetry cannot be recognised by GenAI backends.** The chat span and token metrics are never emitted (no code raises `chat-completed`), spans lack `gen_ai.operation.name` and `gen_ai.agent.id`, tool spans carry an empty `pforge.run.id`, and OTLP spans have no parent links. Microsoft Foundry's agent trace view matches spans by `gen_ai.agent.id`. (Documented honestly in `docs/observability/otel-schema.md` as of 2026-11-21.)
5. **Provider gaps.** No local OpenAI-compatible provider, so reviewer and analysis roles cannot use a laptop model for $0; Azure model-router deployments are priced by the requested name; `@github/copilot-sdk` is deprecated in favour of `@microsoft/copilot-sdk`.
6. **Routing is a black box.** `autoTier`, escalation and history-based recommendation all exist, but no record says why a slice got a model, and nothing reports first-pass acceptance or cost per accepted slice.
7. **MCP configuration lags the Copilot clients.** Setup writes only `.vscode/mcp.json` and `.claude/mcp.json` (VS Code migrates the former to a root `.mcp.json`, which the Copilot CLI and other clients read), and MCP tools carry no `readOnlyHint` or other annotations (GitHub's code review requires `readOnlyHint`). Agent `tools:` lists are deliberately **not** in this phase: releases 3.35.7 and 3.35.9 measured them on the Copilot CLI and left `agent` versus `agents` to the owner (#455, D11).

**Success metric.** (1) A golden-fixture suite, seeded with the payloads observed in A16, proves the Forbidden-Actions deny for every payload shape on all three implementations (JS reference, Bash, PowerShell), and a recorded live re-run of the A16 probe shows the deny now blocks `secret.txt` on the Copilot CLI and on VS Code's Copilot harness. (2) A fresh `setup` produces a `plan-forge.json` that satisfies the structural rules of the hooks reference, enforced by a contract test. (3) With `scope.enforce: strict`, a mixed in-scope/out-of-scope diff fails the slice; with the defaults nothing that passes today fails. (4) With OTLP enabled, a run's spans carry `gen_ai.operation.name`, `gen_ai.agent.id` and parent links, and `chat` spans and token metrics appear for real runs. (5) `local/<model>` works for reviewer roles with no key and no cost. (6) Every slice result records why its model was chosen; `forge_cost_report` shows an outcome scorecard. (7) Every Foundry feature is off by default, absent from startup, and degrades to `Unavailable`, never a false pass.

Explicit non-metrics: this phase does not make Foundry a dependency, does not run Plan Forge workers inside Foundry hosted agents, does not orchestrate model training, and does not change how default installs start.

## External capability review (2026-11-21; the Foundry rows are research-reported, see A15)

Decisions on every capability the review covered. "Optional" means opt-in under D1; "Re-verify" means the owning slice starts by checking the cited page again and stops if status or API shape differs.

| Capability | State (2026-11-21) | Decision | Where |
|---|---|---|---|
| Copilot hooks contract (`version: 1`, 14 events, top-level `permissionDecision`) | CLI and cloud agent; VS Code public preview | **Adopt** — fix our hooks | Slices 1–2 |
| Agent `tools:` names | Measured in this repo (CHANGELOG 3.35.7, 3.35.9, Copilot CLI 1.0.80 / 1.0.106): `runCommands` yields the shell tools; `agents` is not a tool name; `agent` would yield `task`, `read_agent`, `write_agent`, `list_agents`. External research had called `runCommands` Local-only: **contradicted by that measurement** | **No change** — enabling nested subagents is the owner's open decision (#455, D11) | — |
| Root `.mcp.json` (VS Code migrates `.vscode/mcp.json` to it) | VS Code migration page | **Adopt** — emit in addition | Slice 3 |
| MCP tool annotations | Spec hints only; Copilot code review requires `readOnlyHint`; VS Code says annotations are not approvals | **Adopt as hints; never enforce** | Slice 14 |
| MCP Tasks, sampling, roots, `outputSchema` | Tasks extension; others deprecated or unverified client support | **Defer** | Future |
| `@microsoft/copilot-sdk` 2.x | `@github/copilot-sdk` deprecated; v2 restructures options | **Compat seam now, migration needs D8** | Slice 15 |
| Azure Monitor native OTLP ingestion | Documented path: App Insights with OTLP support + Collector ≥ 0.132.0 | **Document** (done in docs) | Slice 7 |
| Foundry external-agent registration | Recommended path for observability and evaluation of outside agents | **Optional** | Slice 13 |
| Foundry Evaluations REST (`/openai/v1/evals`) | GA with some preview evaluators | **Optional** (export is offline; run needs D1) | Slices 12–13 |
| Foundry Agent Optimizer | Learn labels it preview (Ignite material says generally available; the hosted quickstart needs allow-list access). It runs the agent itself, so it tunes only prompt agents and hosted agents that Foundry executes: instructions, tool descriptions, skills (hosted only) and model choice. External agents are registered for tracing only; Foundry "doesn't host, proxy, or invoke the runtime". Preview skill optimization from traces also accepts external agents and outputs SKILL.md files. Python SDK, `azd` and portal; no JS SDK found. Its datasets are text tasks (`name`, `query`, optional `criteria`) scored against a Foundry-run agent's answers, not slice outcomes (A18) | **No live-worker adapter** (nothing for it to run). Advisory uses (skill optimization from traces, a prompt agent as a sandbox for persona instructions seeded with `azd ai eval generate --from prompt`) belong to a later learning-loop phase | Future |
| Foundry model tuning / Training | Managed Training offers SFT, DPO, RFT and distillation; Programmed Training (preview, access approval) lets your own loop run rollouts and rewards. MAI-Code-1.1-Flash: RFT only, preview, Global and Developer training only, serverless Global Standard deployment only; Code-2-Flash RFT is announced as coming. Managed RFT graders are Python "without network access", so repository gates cannot run in them. OpenAI-model tuning is being retired on dated 2027 schedules. Tuned models are Foundry-bound and carry an hourly hosting fee | **Defer** — no training orchestrator; the Slice 12 export stays dataset-only. Keep gates and trajectories reusable as graders and rollouts; revisit when Programmed Training, RL Environments or MAI RFT with test-based graders is generally available | Slice 12, Future |
| Foundry hosted agents | GA. Package a container image, or zipped source for Python 3.13 / 3.14 or .NET 10; there is no Node.js hosted-agent runtime, though Node works as a client. Sessions are VM-isolated with a persistent home; egress is open unless allow-listed; docs name coding agents as a use case and an official Copilot SDK sample exists; no clone-edit-test-push sample found; data stays in the endpoint's region | **Defer** — a viable optional remote worker (a Python or C# shim image carrying the project's toolchain), not the local-first default | Future |
| Foundry model router | Ordinary chat deployment; served model reported in `response.model` | **Adopt** via existing Azure provider + cost attribution | Slice 9 |
| Microsoft Decision-1.1 classifier | GA typed classify/route endpoint | **Defer** | Future |
| Foundry Local / any local server | SDK GA, CLI and REST preview, single-user | **Adopt** as one generic OpenAI-compatible provider | Slice 8 |
| GitHub rulesets (restrict file paths, required reviewers, checks) | GA | **Adopt** as documented recipes + CI check | Slice 6 |
| Plugin-packaged hooks for plugin-only enterprises | Policy keys verified; plugin layout not exercised | **Defer** | Future |
| VS Code automations, GitHub Agentic Workflows | Preview / GA, orthogonal | **Defer** | Future |

## Assumptions (verified 2026-11-21)

| # | Assertion | Verified against | Result |
|---|---|---|---|
| A1 | `plan-forge.json` has no `version`, and `hooks.preCommit` is an object (`chain`), not an array | `templates/.github/hooks/plan-forge.json` | true |
| A2 | Hook files are `{ "version": 1, "hooks": { <event>: [ … ] } }` under `.github/hooks/*.json`; invalid JSON, a bad `version` or a non-array event list rejects the entire file; PascalCase event names select the snake_case payload whose `tool_name` is the Claude name (`Edit`, `Write`, `Bash`); `preToolUse` output is top-level `permissionDecision` / `permissionDecisionReason`; command `preToolUse` hooks fail **closed** on a crash or non-zero exit and fail **open** on timeout | https://docs.github.com/en/copilot/reference/hooks-reference (fetched 2026-11-21) | true |
| A3 | `check-forbidden.sh` recognises only `editFiles`, `create_file`, `replace_string_in_file`, `insert_edit_into_file`, `multi_replace_string_in_file`; reads only `"filePath"`; emits only the nested `hookSpecificOutput` deny; allows everything else | `templates/.github/hooks/scripts/check-forbidden.sh`; observed in A16 | true — **observed**: with the shipped files it did not block a forbidden path on Copilot CLI 1.0.98 |
| A4 | The Local harness is deprecated and removed by February 2027; no automatic hook conversion; `.vscode/mcp.json` migrates to `.mcp.json` with `tools: ["*"]` | https://code.visualstudio.com/docs/agent-customization/migrate-customizations (fetched 2026-11-21) | true |
| A5 | Pipeline agents list `runCommands` and `agents`, and 4 of 5 declare `handoffs`. Releases 3.35.7 and 3.35.9 measured the lists on the Copilot CLI (1.0.80 and 1.0.106): `runCommands` yields the shell tools; `agents` is **not** a tool name (no subagent tools); `agent` would yield `task`, `read_agent`, `write_agent`, `list_agents`. Whether to change the lists is left open as #455. `pforge check` already warns about `editFiles`, `run_in_terminal` and `read_file` | `templates/.github/agents/*.agent.md`; `CHANGELOG.md` 3.35.7, 3.35.8, 3.35.9; `docs/COPILOT-VSCODE-GUIDE.md:190` | true — and it **corrects the external research**, which called `runCommands` a Local-only alias. This phase leaves agent `tools:` lists alone (D11) |
| A6 | `setup.ps1` writes `.vscode/mcp.json` and `.claude/mcp.json`, never a root `.mcp.json` | `setup.ps1:1879–1944` | true |
| A7 | The SDK permission handler approves every request except destructive shell and forbidden-path writes, and receives no `toolsDeny`, `networkAllowed` or `networkEnforce` | `pforge-mcp/orchestrator/sdk-worker.mjs:138–153, :295` | true |
| A8 | `tools.deny`, `network.allowed` and `network.enforce` are plan-frontmatter keys (`plan-parser.mjs:145–158`); `run-plan.mjs` passes `toolsDeny` into the slice executor and discards it (`void toolsDeny`, `:2733`); a network proxy honours `networkAllowed` / `networkEnforce` for spawned workers (`:2057`, `:2537`); the bridge has `isDeniedTool` (`bridge.mjs:669`) | the cited lines | true. Whether `tools.deny` is enforced on the SDK path was not traced; Slice 4 task 1 |
| A9 | `detectScopeEscape` fails a slice only when the entire diff is outside `[scope:]` | `orchestrator/git-safety.mjs` (earlier audit) | true |
| A10 | No code raises `chat-completed`; OTLP spans carry no `gen_ai.operation.name` or `gen_ai.agent.id`; tool spans get an empty `pforge.run.id` (the wrapper passes no run id); OTLP spans have no parent; `package.json` declares no `@opentelemetry/*` package | `telemetry.mjs`, `server/tool-handlers.mjs:154`, `docs/observability/otel-schema.md`, `pforge-mcp/package.json` | true |
| A11 | Foundry's agent trace view needs App Insights connected to the project and an external-agent registration whose `otel_agent_id` equals `gen_ai.agent.id` on the top-level `invoke_agent` span; multi-turn evaluation also needs `gen_ai.conversation.id` and message attributes | https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/register-external-agent | true |
| A12 | Azure Monitor natively ingests OTLP: App Insights with "OTLP support: On" and an OpenTelemetry Collector ≥ 0.132.0 with the Azure Authentication extension | https://learn.microsoft.com/en-us/azure/azure-monitor/containers/opentelemetry-protocol-ingestion (updated 2026-11-10) | true |
| A13 | `@github/copilot-sdk` is deprecated in favour of `@microsoft/copilot-sdk`; 2.0.1 is latest; v2 removes the singular `provider`, requires `mode`, and changes option names; the repo declares `^1.0.24` | npm registry (2026-11-21); `pforge-mcp/package.json:21` | true |
| A14 | The Azure provider posts to `${AZURE_OPENAI_ENDPOINT}/openai/v1/chat/completions` and records `data.model`; `callApiWorker` is non-streaming; `DIRECT_API_ONLY` and `detectApiProvider` need a key unless Entra applies; no local provider exists | `orchestrator/worker-spawn.mjs` (~88, ~335–354, ~461–545) | true |
| A15 | Foundry findings in the review table (hosted agents, the Optimizer, Training, router, Decision-1.1, Foundry Local) | two research passes on 2026-11-21: pass 1 over Microsoft Learn pages and SDK changelogs; pass 2 (hosted agents, the Optimizer and Training only) over Learn, Ignite and Foundry devblog pages, with the supported-models table, the optimizer targets and the RFT grader limits spot-checked against Learn | partly corrected: pass 2 found hosted agents and the Optimizer described too absolutely, and the OpenAI-model retirement is a dated schedule, not Foundry-wide. Pricing, retirement dates, RL Environments, Licensed Weights, router and Decision-1.1 remain research-reported; every integration slice re-verifies |
| A16 | **Observed on Copilot CLI 1.0.98, 2026-11-21** (disposable projects under `%TEMP%`, one agent turn per probe, deleted afterwards): (1) in prompt mode, repository hooks are **skipped with a warning** unless the folder is trusted (`--allow-all-tools` and `--allow-all`, the orchestrator's flag, do not trust it; `--trust-folder`, `trustedFolders` or `COPILOT_ALLOW_ALL=true` do); (2) in a trusted folder a `preToolUse` hook answering top-level `permissionDecision: "deny"` blocks the tool, the nested-only `hookSpecificOutput` answer does **not**, and the dual-shape answer does; the model sees `Denied by preToolUse hook: <reason>`; (3) the model created files with `apply_patch`: camelCase payload `{ sessionId, timestamp, cwd, toolCallId, toolName: "apply_patch", toolArgs: "<raw patch text>" }`, PascalCase payload `{ hook_event_name, session_id, timestamp, cwd, tool_use_id, tool_name: "Edit", tool_input: "<raw patch text>" }`; paths are relative to `cwd` and appear only in `*** Add File:` style headers; `view` arrives as `Read` with `tool_input: { path: "<absolute path>" }`; (4) after a deny, later hooks for that call did not run; (5) with the shipped `plan-forge.json` and scripts, a forbidden `secret.txt` **was created**, and the debug log says `Ignoring unknown hook event(s) … plan-forge.json: preCommit` (the file loaded; no `version` complaint) | the probes themselves | true. **Not observed**: VS Code's Copilot harness, and Claude-family models (whose edit tools may be `edit` / `create`) |
| A17 | Foundry Evaluations take JSONL rows shaped as `messages` (role and content) or as separate `query` and `response`; extras such as `ground_truth`, `context` and `tool_definitions` depend on the evaluator; a stored response is scored as it is unless the run targets a model or agent; a dataset can be skipped by evaluating Application Insights traces or response IDs | https://learn.microsoft.com/en-us/azure/foundry/observability/how-to/evaluation-dataset-schema and https://learn.microsoft.com/en-us/azure/foundry/observability/how-to/evaluation-datasets (fetched 2026-11-21) | true. A metadata-only row has neither `query` nor `response`, so no quality evaluator can judge it; Slice 12 re-verifies, including whether unmapped extra columns are tolerated |
| A18 | The Agent Optimizer reads JSONL tasks (`name`, `query`, optional `ground_truth`, optional `criteria` entries of `name` and `instruction`) and scores the answers of an agent that Foundry runs; Foundry can generate such a dataset and a rubric evaluator from the agent's instructions (`azd ai eval generate --from prompt`); the optimizer reuses only turn-level evaluations that target a deployed agent | https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/create-optimizer-dataset (fetched 2026-11-21; page dated 2026-10-25) | true. A slice-outcome export is therefore not an Optimizer dataset, and this phase adds no Optimizer format |

## Domain Language

**Ref**: `L-001@r1` — this `## Domain Language` section. **Owner**: srnichols. **Status**: approved with the plan on 2026-11-22.

| Term | Meaning in this plan | Allowed aliases / invariant |
|---|---|---|
| Copilot harness | The Copilot CLI or VS Code Copilot host that receives repository hooks and MCP config | Never includes the legacy Local harness unless named |
| Local dialect | The existing Plan Forge hook, tool and `.vscode/mcp.json` behaviour kept for backward compatibility | Must remain additive through 2027-02 |
| scope | The slice's changed-path boundary from `**Files**` / `[scope:]`, matched by the existing scope matcher | Forbidden paths always fail; unscoped does not mean unrestricted by the plan's Forbidden list |
| permission decision | A bounded, content-free record of a worker permission verdict | Is evidence/audit data, never authorization itself |
| routing record | Bounded explanation of why a model was chosen for a slice | `considered` is capped; no prompt content or secret |
| Unavailable | An optional external integration could not be configured or reached | Never maps to pass/success |
| optional Foundry adapter | Code that is absent from default startup and runs only after explicit config/flag | `Unavailable`, not hidden failure or false pass |

## Scope Contract

### In Scope

- **(a) Hooks and MCP config that work on the Copilot harness**: Copilot-contract forbidden-path engine with golden fixtures, a hook configuration that satisfies the hooks reference, migration through `pforge update`, and a root `.mcp.json` written beside `.vscode/mcp.json`.
- **(b) Enforceable guardrails**: SDK permission policy honouring `tools.deny` and `network.allowed`, `scope.enforce: off|warn|strict`, a CI backstop (composite-action inputs and ruleset recipes).
- **(c) Standards-based telemetry**: emit `chat-completed`, add the GenAI attributes and parent links, close the doc/code gaps listed in `docs/observability/otel-schema.md`.
- **(d) Providers**: generic local OpenAI-compatible provider; served-model cost attribution for Azure model-router deployments; a Copilot SDK v2 compatibility seam.
- **(e) Routing transparency**: per-slice routing decision records; outcome scorecard on `forge_cost_report`.
- **(f) Optional Foundry adapters** (opt-in per D1): offline evaluation export, external-agent registration, advisory evaluation run.
- **(g) MCP annotations** as hints, plus least-privilege `.mcp.json` / CLI / managed-settings recipes.
- **(h) Docs and hygiene guards**: sweep, CHANGELOG, ROADMAP, a dated addendum to `docs/research/enterprise-fleet-readiness.md`, a CHANGELOG duplicate-version guard, manual-link cleanup.

### Out of Scope

- Running Plan Forge workers in Foundry hosted agents (viable later as an optional remote worker, see the capability review), a cluster gateway, a `.plan-forge/` evidence root, a C# solution layout (all from the external plan).
- Sending live Plan Forge workers to the Foundry Agent Optimizer (it only tunes agents Foundry runs), model training or tuning orchestration (preview or access-gated today), the Decision-1.1 classifier.
- Prompt or completion capture on spans (PII), MCP Tasks, `outputSchema` / `structuredContent`, sampling and roots.
- Removing any Local-harness support (hook payloads, `.vscode/mcp.json`): this phase is additive until after 2027-02.
- Changing any agent's `tools:` list or enabling nested subagent invocation (#455, D11).
- Swapping the default dependency from `@github/copilot-sdk` to `@microsoft/copilot-sdk` (Slice 15 builds the seam; the swap is D8's follow-up).
- Plugin-packaged hooks, VS Code automations, GitHub Agentic Workflows, an automated GitHub rulesets client.
- A dashboard tile for the scorecard.

### Forbidden

- **Do not** add a Foundry, Azure Monitor or local-model integration to default installs, server startup or `npm ci`: no new key under `dependencies`; optional code is loaded with a lazy `import()` inside try/catch (Guard test, Slice 13).
- **Do not** edit `docs/plans/PROJECT-PRINCIPLES.md` in any slice: it is owner-governed, and the approved D1 amendment lands through its own human-approved PR before Slice 13, never through a slice.
- **Do not** change any agent's `tools:` list or enable nested subagent invocation: that is the owner's decision (#455, D11).
- **Do not** remove or rename any Local-dialect behaviour in this phase.
- **Do not** send repository content, prompts or completions to an external service without an explicit flag (`--include-content`), and never log tokens, keys or `Authorization` headers.
- **Do not** let a tool annotation or any other hint influence an authorization decision.
- **Do not** return a pass when a Foundry or provider call is unavailable: report `Unavailable`.
- **Do not** hand-compute costs or hardcode model names in logic; both flow through `cost-service.mjs` and the registry.
- **Do not** regenerate `pforge-mcp/shipped-guidance-hashes.json` to make a failing test pass (#321).
- **Do not** add a vitest suite that reads a repo-only asset (`templates/`, `scripts/`, `setup.*`, `action.yml`, `CHANGELOG.md`) without registering it in `SOURCE_ONLY_SUITES` in `pforge-mcp/vitest.config.mjs`: `pforge self-update` ships `pforge-mcp/tests/**` to projects but not those assets, so an unregistered suite turns a project's `npm test` red (#249, #360). The slices that add such a suite list the config file in **Files**, and `tests/consumer-test-surface.test.mjs` guards the map.
- **Do not** ship a `.ps1` without its `.sh` twin, or vice versa.
- **Do not** land this plan on `master` (branch model).

## Shared Contract

**Contract register and approval.** Contracts below are at revision 1 (`C-001@r1`–`C-005@r1`), owned by srnichols, and accepted as part of the owner approval of D1–D12 on 2026-11-21. Exact decision evidence is retained in the Decision Ledger below. These are agent-side interface pins; they do not replace tests or runtime checks.

**Configuration (additive; every default preserves today's outcome)**

| Key (`.forge.json`) | Values | Default | Slice |
|---|---|---|---|
| `scope.enforce` | `off` \| `warn` \| `strict` | `warn` (D4) | 5 |
| `scope.allowExtra` | glob list | `["**/package-lock.json", "**/pnpm-lock.yaml", "**/yarn.lock"]` | 5 |
| `permissions.unknownKinds` | `reject` \| `approve` | `reject` (D3) | 4 |
| `telemetry.agentId` | string | `plan-forge/<projectName>` | 7 |
| `foundry.enabled` | boolean | `false` | 13 |
| `foundry.projectEndpoint` | URL | unset | 13 |
| `azure.entraScope` | string | current scope, unchanged | 9 |
| `pricing.azureRouter.inputFeePerMTokens` | number \| null | dated default, `asOf` recorded | 9 |

Environment: `PFORGE_LOCAL_BASE_URL` (default `http://127.0.0.1:11434/v1`), `PFORGE_LOCAL_API_KEY` (optional), `PFORGE_LOCAL_TIMEOUT_MS` (default 300000).

**Events (additive)**: `permission-decision`, `scope-violation`, `routing-decision`, and `chat-completed` (now actually raised).

**Slice-result additions**: `scopeViolations: string[]` (≤ 50, with `truncated`), `routing: { chosen, source, considered[≤8], reason }` (≤ 1 KB).

**Hook response (D2)**: a deny is `{ "permissionDecision": "deny", "permissionDecisionReason": "...", "hookSpecificOutput": { "hookEventName": "PreToolUse", "permissionDecision": "deny", "permissionDecisionReason": "..." } }`; an allow stays `{}`.

**New files**: `templates/.github/hooks/plan-forge/precommit.json`, `pforge-mcp/foundry/{client,register,evals}.mjs`, `pforge-mcp/eval-export.mjs`, `pforge-mcp/redaction.mjs`, `pforge-mcp/orchestrator/copilot-sdk-adapter.mjs`, `docs/integrations/{local-models,github-rulesets,foundry-evaluations}.md`, `docs/research/copilot-sdk-v2-migration.md`, `scripts/audit/changelog-duplicate-versions.mjs`.

| Ref | Boundary and exact semantics | Decision Refs | Failures / side effects / lifecycle | Compatibility and conformance |
|---|---|---|---|---|
| `C-001@r1` | `templates/.github/hooks/**` hook payload parsing and dual-shape deny; additive root `.mcp.json` merge | `D2@r1` | Parse failure allows with warning; command crash is platform fail-closed; update migration is idempotent and preserves user entries | Local and Copilot fixtures agree; Slices 1–3 gates |
| `C-002@r1` | Permission inputs, `scope.enforce`, events and bounded slice-result fields | `D3@r1`, `D4@r1` | Default preserves current pass/fail; `strict` reports failure without auto-revert; no payload or secret in events | Slices 4–6 matrix and CI-backstop tests |
| `C-003@r1` | Chat/OTel attributes, local provider, router pricing, routing record and scorecard | `D5@r1`–`D7@r1` | Null means unreported, never zero; unavailable external calls fail honestly; cost remains registry-owned | Slices 7–11 parity, fake-server and bounded-shape tests |
| `C-004@r1` | Evaluation JSONL, redaction, Foundry opt-in registration/evaluation | `D1@r1`, `D5@r1` | Dry/read-only default; explicit content flag for egress; `Skipped`/`Unavailable` are not pass; lazy import and no default dependency | Slices 12–13 schema, canary, no-startup-import and fake-service tests |
| `C-005@r1` | MCP annotations and Copilot SDK adapter diagnostics | `D8@r1`, `D9@r1` | Hints never authorize; adapter preserves v1 behaviour and lazily loads v2 when installed | Slices 14–15 source guards and byte-compatibility tests |

The contracts hide payload-dialect drift, scope-mode policy, provider/cost attribution, external-service failure semantics, and SDK-option divergence. Callers gain one normalized verdict, scope classifier, event/result shape, optional adapter, or compatibility seam; they need not own those details. Private helpers do not receive new contracts.

## Required Decisions

| # | Decision | Proposed resolution | Status |
|---|---|---|---|
| D1 | **Amend Principle 7 to allow optional integrations.** Today Principle 7 reads "The runtime stays small: MCP SDK, ws, express, sharp, playwright, vitest. New dependencies require explicit justification in the plan's Required Decisions." | Replacement row, approved 2026-11-21 and applied to `PROJECT-PRINCIPLES.md` on branch `docs/sync-docs-and-phase-63-plan` — **Lean dependencies, optional integrations.** *The default install stays small and every new dependency needs a Required Decision. Integrations with external services (Microsoft Foundry, Azure Monitor, local model servers) are allowed when they are (a) off by default and enabled only by explicit configuration; (b) absent from default installs and startup, using Node's standard library or an already-optional dependency, and loaded lazily so the server starts cleanly without them; (c) dry-run or read-only by default, never sending repository content without an explicit flag; (d) honest when unavailable: they report `Unavailable`, never a false pass.* Violation signals: the two existing ones are kept (a dependency without a Required Decision; a heavy framework for something `node:http` could do), plus an integration added as a non-optional dependency, imported at startup, sending content by default, or passing when unavailable. Amendment goes through the Governance process (human-approved PR into `planning/main`). | **Approved** (owner, 2026-11-21). Takes effect when that PR merges; Slice 13 waits for the merge, no other slice does |
| D2 | Hook strategy | One golden-fixture set run against three implementations (JS reference `forbidden-matcher.mjs`, Bash, PowerShell). No new hard runtime dependency for hooks: the shell scripts keep their own parsing. Deny output is dual-shape (top-level plus nested) so one script satisfies Copilot and Local. PascalCase event names stay (they select the snake_case payload the scripts already parse and the file also works for the Local harness). The PreCommit chain moves out of `.github/hooks/*.json` into `.github/hooks/plan-forge/precommit.json` (the harness reads only `*.json` directly in `.github/hooks/`), with a two-release legacy fallback and a `pforge update` migration. A script that cannot parse its input allows and warns on stderr instead of crashing: a crash is fail-closed for `preToolUse`. | Decided at drafting; owner-confirmed 2026-11-21 |
| D3 | SDK permission defaults | Unknown or unlisted request kinds (`custom-tool`, `hook`, `workflow`, anything else) are rejected (`permissions.unknownKinds: reject`). `mcp` is approved unless the tool is in `tools.deny`. `url` follows `network.allowed` and `network.enforce`: with an allowlist and enforcement on, a non-matching host is rejected; otherwise today's behaviour (approve) continues but every `url` and `mcp` decision is logged as `permission-decision`. `read`, `write` (non-forbidden) and non-destructive `shell` keep today's behaviour. | **Approved** (owner, 2026-11-21); default-deny of unknown kinds is a behaviour change |
| D4 | Scope enforcement semantics | `off` = today. `warn` (default) = same pass/fail as today plus `scopeViolations`, an event and a summary line. `strict` = fail the slice (reason `scope-violation`, Blocker-style) when any changed path is outside the slice scope ∪ `scope.allowExtra`. **No auto-revert**: the operator decides. An unscoped slice (no `[scope:]`) never fails. Flipping the default to `strict` is a later minor with release notes. | **Approved** (owner, 2026-11-21), default `warn` |
| D5 | Telemetry identity and content | `gen_ai.agent.id` = `telemetry.agentId` (default `plan-forge/<projectName>`, stable across runs); `gen_ai.conversation.id` = run id. No prompt or completion text is ever attached to a span in this phase; `telemetry.captureContent` stays out of the schema. | Decided at drafting; owner-confirmed 2026-11-21 |
| D6 | Scorecard surface | Additive bounded `scorecard` section on `forge_cost_report` (top 10 rows, `truncated`) plus a new `pforge cost` CLI command (none exists today) whose `--scorecard` flag prints it; sourced from existing run artifacts, no new store, no new MCP tool (the surface stays at 107). | Decided at drafting; owner-confirmed 2026-11-21 |
| D7 | Local provider scope | One generic `local/<model>` OpenAI-compatible provider; reviewer, analysis and quorum-dry-run roles only (`API_ALLOWED_ROLES` minus `image`); never a slice-execution worker (no tool loop); cost $0, usage from the response or `null` (never 0). Foundry Local is documented as one server it can talk to, not a dependency. | Decided at drafting; owner-confirmed 2026-11-21 |
| D8 | Copilot SDK v2 | Build the compatibility seam and a written migration plan now (Slice 15); the default dependency swap (`@microsoft/copilot-sdk` ^2, a ~210 MB runtime package, new option shapes, `permissions.onRequest` required) is a separate owner-approved follow-up. | **Approved** (owner, 2026-11-21) for the seam and migration plan; the swap itself stays a separate follow-up and is not part of this phase |
| D9 | MCP annotations | Emit `readOnlyHint`, `destructiveHint`, `idempotentHint`, `openWorldHint` and `title` from existing `TOOL_METADATA` fields. Hints only; a guard test proves nothing in `pforge-mcp/` branches on them. | Decided at drafting; owner-confirmed 2026-11-21 |
| D10 | CHANGELOG duplicate release blocks | `CHANGELOG.md` repeats several version blocks (3.13.0, 3.17.0, 3.18.x, 3.19.0–3.24.1, …) and the two copies differ. This phase adds a report-only guard with a baseline (fails on **new** duplicates) and writes the findings; choosing the canonical copy and editing history stays with the release manager. | Decided at drafting; owner-confirmed 2026-11-21 |
| D11 | Pipeline agents and the `agent` tool (#455) | **Out of this phase, and no slice depends on it.** Releases 3.35.7 and 3.35.9 measured on the Copilot CLI that `agents` is not a tool name and `agent` would give `task`, `read_agent`, `write_agent` and `list_agents`. Listing `agent` would enable the nested-subagent chain that the guide labels "designed, not run", so it needs its own run-through and the termination guards reviewed. This plan leaves every `tools:` list unchanged. | **Deferred** (owner-approved 2026-11-21); owner srnichols; this phase leaves every `tools:` list unchanged; revisit under #455 once the nested-subagent chain has had its own run-through |
| D12 | Folder trust for orchestrator-spawned CLI workers | **Out of this phase, and no slice depends on it.** The orchestrator starts workers as `copilot --allow-all --prompt …`; observed on CLI 1.0.98 (A16), that does not trust the folder, so the repository's hooks are skipped with a warning when the folder is not in `trustedFolders`. Options: (a) leave it and document it (this plan: Slice 16), relying on the permission handler and scope enforcement, which do not depend on trust; (b) add `workers.trustFolder` (default `false`) that passes `--trust-folder`. Trusting a folder also loads its agents and instructions, which is a security choice for the owner. | **Deferred** (owner-approved 2026-11-21); owner srnichols; this phase takes option (a), documenting the behaviour in Slice 16; revisit `workers.trustFolder` if Slice 1's live re-run or dogfood runs show orchestrator workers skipping the hooks |

**Owner approval record.** On 2026-11-21 the owner (srnichols) approved all twelve Required Decisions ("Approve all the D"). D1, D3, D4 and D8 are approved as proposed, and D2, D5–D7, D9 and D10 are confirmed as drafted. D11 and D12 had no change to approve, so what was approved is this plan's stance on each: leave every agent `tools:` list unchanged (D11) and document the folder-trust behaviour instead of passing `--trust-folder` (D12). Both are deferred with an owner and a revisit trigger, and no slice depends on either. D1 amends a governed file, so it takes effect only when `PROJECT-PRINCIPLES.md` changes through the Governance process (a human-approved PR into `planning/main`); the amendment text is applied on branch `docs/sync-docs-and-phase-63-plan`.

### Decision Ledger

Revision 1 is the only accepted revision. There are no TBDs, dependency cycles, or unapproved consequential proposals.

| Ref | Accepted choice / alternatives considered | Rationale and evidence | Owner / approval | Dependencies | Affected contracts / slices |
|---|---|---|---|---|---|
| `D1@r1` | Amend Principle 7 exactly as drafted; alternative: reject optional integrations | Observed provider/Foundry gaps; approved amendment text already present on the feature branch, with governance merge as effective-date gate | srnichols; owner-approved 2026-11-21 | D1 merge before Slice 13 | `C-004@r1`; S12–S13 |
| `D2@r1` | Golden fixture parity plus dual-shape deny and migration; alternative: harness-specific scripts | A16 payload evidence and A2 contract | srnichols; confirmed 2026-11-21 | none | `C-001@r1`; S1–S3 |
| `D3@r1` | Unknown permission kinds reject; allowed `url`/`mcp` logged; alternative: preserve broad approval | A7/A8 and security boundary evidence | srnichols; approved 2026-11-21 | D2-independent | `C-002@r1`; S4 |
| `D4@r1` | `off`/`warn`/`strict`, default `warn`, no auto-revert; alternative: immediate strict | A9 and compatibility | srnichols; approved 2026-11-21 | D3 approval | `C-002@r1`; S5–S6 |
| `D5@r1` | Stable agent/conversation ids, no span content; alternative: opt-in content capture | A10–A12 and PII boundary | srnichols; confirmed 2026-11-21 | none | `C-003@r1`; S7, S12 |
| `D6@r1` | Add bounded scorecard and `pforge cost`; alternative: new MCP tool/store | Existing run artifacts and ACI constraints | srnichols; confirmed 2026-11-21 | S7/S9 outputs | `C-003@r1`; S10–S11 |
| `D7@r1` | Generic `local/<model>` for non-execution roles; alternative: named local-provider integrations | A14, Principle 5/7 and no-key local use case | srnichols; confirmed 2026-11-21 | none | `C-003@r1`; S8–S9 |
| `D8@r1` | Build v2 seam/migration only, no dependency swap; alternative: swap now | A13 and package-size/compatibility evidence | srnichols; approved 2026-11-21 | none | `C-005@r1`; S15 |
| `D9@r1` | Emit annotations as hints only; alternative: use them for authorization | MCP hints are advisory per reviewed evidence | srnichols; confirmed 2026-11-21 | none | `C-005@r1`; S14 |
| `D10@r1` | Baseline report-only duplicate guard; alternative: edit historical changelog now | Release history risk; D10 chooses non-destructive baseline | srnichols; confirmed 2026-11-21 | none | S16 |
| `D11@r1` | Defer `agent` tool; no `tools:` edits; alternative: enable nested subagents | #455 needs a separate termination-guard run-through | srnichols; owner-approved deferral 2026-11-21; revisit at #455 after a dedicated run-through | none | S16 / all slices (invariant) |
| `D12@r1` | Do not pass `--trust-folder`; document behavior; alternative: `workers.trustFolder` | A16 security choice; orchestrator checks do not depend on trust | srnichols; owner-approved deferral 2026-11-21; revisit if live/dogfood shows skipped hooks matter | none | S1, S16 |

## Acceptance Criteria

- **MUST**: For every fixture (Local, Copilot camelCase, VS Code-compatible, `apply_patch`, malformed), the JS reference, `check-forbidden.sh` and `check-forbidden.ps1` return the same verdict, and a forbidden path is denied in every shape (Slice 1).
- **MUST**: `templates/.github/hooks/*.json` satisfy the structural rules in A2 (`version: 1`; every event value an array), enforced by a contract test; `pforge update` migrates an old file idempotently without losing user entries (Slice 2).
- **MUST**: Setup writes a root `.mcp.json` beside `.vscode/mcp.json` with identical content from both shells; `pforge update` adds it when missing without touching a user's servers (Slice 3). No agent `tools:` list changes in this phase.
- **MUST**: The SDK permission handler contains no blanket approval; `tools.deny` and `network.allowed` take effect on the SDK path; every rejection and every `url` / `mcp` approval emits a bounded `permission-decision` event with no payload content (Slice 4).
- **MUST**: With `scope.enforce: strict`, a mixed diff fails the slice; with `off` or `warn` no outcome changes; an unscoped slice never fails (Slice 5).
- **MUST**: `action.yml` gains opt-in inputs only; existing workflows are unaffected (Slice 6).
- **MUST**: With OTLP enabled, spans carry the attributes in Shared Contract / D5, `chat` spans and token metrics are emitted for a real run, tool spans carry the run id, and `docs/observability/otel-schema.md` and `foundry-app-insights.md` match the code (Slice 7).
- **MUST**: `local/<model>` completes a reviewer request against a fake server with no key, reports cost 0, never 0 usage when unreported, and fails fast when asked to execute a slice (Slice 8).
- **MUST**: A router deployment is priced by the served model and the router fee, with the fee's `asOf` date recorded (Slice 9).
- **MUST**: Every slice result carries a bounded `routing` record; `forge_cost_report` returns a bounded `scorecard`; the tool surface still reports 107 tools (Slices 10–11).
- **MUST**: `pforge eval export` writes one row per slice with the documented outcome fields; `query` and `response` appear only with `--include-content`, truncated and redacted; an empty run explains itself; both shells dispatch it; the secret patterns live in one shared module that the testbed also uses (Slice 12).
- **MUST**: Nothing under `pforge-mcp/foundry/` is imported at startup (guard test); with `foundry.enabled` false every Foundry command exits with an explanatory message; an unavailable service yields `Unavailable` and a run without `--include-content` yields `Skipped`, never a pass; no token appears in any log (Slices 12–13).
- **MUST**: Annotations are emitted and nothing branches on them (guard test); surface snapshot, `tools.json` and capabilities docs are regenerated and in sync (Slice 14).
- **MUST**: With only `@github/copilot-sdk` installed, behaviour is byte-identical to before; with `@microsoft/copilot-sdk` installed the adapter normalises its options (fake-client tests) (Slice 15).
- **MUST**: `node pforge-mcp/server.mjs --check`, `node scripts/generate-capabilities-doc.mjs --check`, `node scripts/generate-well-known.mjs --check`, `node docs/manual/maintain.mjs --audit` and `pwsh scripts/check-metrics.ps1 -Strict` pass after Slice 16.
- **SHOULD**: The retro records the same probe on VS Code's Copilot harness and on a Claude-family model; the Copilot CLI result before the fix is in A16 and is re-run after it.
- **SHOULD**: No new file exceeds 1,000 LOC; no function exceeds the clean-code thresholds.

## Stack Boundary

Node.js ESM (`.mjs`), no build step, Node `>=22.12.0`, vitest with the repo's existing conventions. Shell changes ship as `.ps1` / `.sh` pairs. The only third-party code touched is already in the repo (`@github/copilot-sdk`, `@modelcontextprotocol/sdk`, optional `@azure/identity`); the OpenTelemetry packages remain operator-installed and are used through lazy `import()`. No change to MCP tool **names**; the surface stays at 107 tools (annotations and additive fields only).

## Security Posture

1. **Fail-closed awareness and folder trust**: a command `preToolUse` hook that crashes denies the tool call (A2); hook scripts therefore parse defensively and allow-with-warning on malformed input, and timeouts (fail-open) are kept short and documented. In prompt mode the Copilot CLI skips a repository's hooks in an untrusted folder (A16), so hooks are defence in depth only: the orchestrator's own checks (scope, the SDK permission handler) do not depend on folder trust.
2. **Least privilege**: unknown permission kinds are rejected; `url` and `mcp` decisions are logged; hints never authorise.
3. **Secrets**: Foundry and local-provider credentials come from environment variables or `@azure/identity`, are read at call time, and never reach logs, events, errors or fixtures (guard test with a planted canary).
4. **External egress is opt-in** (D1): nothing contacts Foundry, Azure Monitor or a local server unless configured, and repository content leaves the machine only with `--include-content`.
5. **Prompt injection**: unchanged; hooks and permission policy are defence in depth beside, not instead of, the orchestrator's own checks and the platform's managed settings.

## Execution Slices

### Parallelism map

```
Milestone A:  S1 ─▶ S2 ─▶ S3
Milestone B:  S4 ─▶ S5 ─▶ S6 (S6 also needs S1)
Milestone C:  S5 ─▶ S7        S8 ─▶ S9        (S8, S9 float; S7 and S9 feed S10)
Milestone D:  S7 + S9 ─▶ S10 ─▶ S11
Milestone E:  S7 + S10 ─▶ S12 ─▶ S13 (needs D1)
Milestone F:  S11 ─▶ S14          S4 ─▶ S15          all ─▶ S16
```

- Slices that edit `run-plan.mjs` or `capabilities/schemas.mjs` are serialised through the chain S4 → S5 → S7 → S10 → S11 so no two edit the same file at once. S8 → S9 share `worker-spawn.mjs` and are serialised for the same reason.
- If a slice finds it must edit a file outside its **Files** list, that is a scope violation: stop.

### Milestone A — Hooks and MCP config that work on the Copilot harness

### Slice 1 — Copilot-contract forbidden-path engine and hook scripts [sequential]

**Depends On**: none
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`
**Contract Refs**: `C-001@r1` (`## Shared Contract`, hook-response and compatibility table)
**Decision Refs**: `D2@r1`, `D12@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; Copilot harness, Local dialect, permission decision)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read this plan's **Why this phase exists**, **Assumptions** A1–A3, **Scope Contract → Forbidden**, **Shared Contract → Hook response** and Required Decision D2, then this slice's Context Files. The worker prompt contains only this slice, so treat those sections as binding. If anything conflicts with them, stop and report a blocker instead of guessing.
2. Extend `pforge-mcp/forbidden-matcher.mjs`, the JS reference implementation (every existing export and its tests stay green): `EDIT_TOOLS` additionally contains the Copilot runtime edit tools (`edit`, `create`, `str_replace_editor`, `apply_patch`) and their Claude names (`Edit`, `Write`); read-only tools (`view`, `Read`, `grep`, `Grep`, `glob`, `Glob`) stay excluded. `parseForbiddenRequest` accepts the Local shape (`tool_name`, top-level `filePath`), the Copilot camelCase shape (`toolName`, `toolArgs`) and the VS Code-compatible shape (`tool_name`, `tool_input`), where the arguments may be **an object, a JSON string, or raw patch text** (observed for `apply_patch`, A16), and returns `{ toolName, filePath, filePaths }` (`filePath` stays the first path). Path extraction is tolerant: any string under an object argument whose key matches `/^(file_?path|path|file|filename|target_file)$/i`, plus the paths named in patch headers (`*** Add File:`, `*** Update File:`, `*** Delete File:`, `*** Move to:`, `+++ b/`). A relative path is resolved against the payload's `cwd` before it is compared. Every extracted path is checked and the first match denies the whole call. Malformed input never throws. `buildDenyResponse` returns the dual-shape object from Shared Contract (verified honored by the CLI in A16; the nested-only form is not); `ALLOW_RESPONSE` stays `{}`.
3. Bring `check-forbidden.sh` and `check-forbidden.ps1` (templates and the copies under `.github/hooks/scripts/`) to the same contract: the tool-name match is case-sensitive and includes the new names, the same path keys, the dual-shape deny, and a parse failure allows with a one-line stderr warning instead of crashing (A2: a crash denies every tool call).
4. Add golden fixtures `pforge-mcp/tests/fixtures/hooks/forbidden-*.json`, seeded verbatim from the payloads captured in A16 (secrets and local paths removed): `apply_patch` in camelCase (`toolArgs` raw patch text) and PascalCase (`tool_name: "Edit"`, `tool_input` raw patch text), a multi-file patch with one forbidden path, `Read` with `{ path }`; plus Local, camelCase object and JSON-string arguments, a malformed payload and a read-only tool, each with its expected verdict. One table-driven test `forbidden-matcher-copilot-dialect.test.mjs` runs every fixture against (a) the JS module, (b) `check-forbidden.sh` through `bash`, and (c) `check-forbidden.ps1` through `pwsh`, skipping (b) or (c) with a logged reason when the shell is absent. All three must agree on every fixture. **Red first:** write the fixtures and this test, run it against the **unmodified** scripts, and record which fixtures fail (the `apply_patch` and `Edit` ones are expected to; A16 only inferred this from the script source) before changing any script; if they unexpectedly pass, stop and report, because the cause is elsewhere. Register `forbidden-matcher-copilot-dialect.test.mjs` in `SOURCE_ONLY_SUITES` in `pforge-mcp/vitest.config.mjs` under `"../templates"`, beside `forbidden-matcher.test.mjs`: it reads `templates/`, which `pforge self-update` does not ship to projects (#249).
5. **MANUAL (operator):** the Copilot CLI half is already observed (A16, before the fix). After the fix, re-run that probe once under the Copilot CLI with a trusted folder (`--trust-folder`) and confirm `secret.txt` is blocked; then run it under VS Code's Copilot harness and, if available, with a Claude-family model (whose edit tools may be `edit` or `create`). Record the raw stdin payloads (secrets removed) and the verdicts in the slice retro, and add any new payload shape to the fixtures. If a harness ignores the dual-shape output or the deny is not enforced, stop (see Stop Conditions).

**Files**: `pforge-mcp/forbidden-matcher.mjs`, `pforge-mcp/tests/forbidden-matcher.test.mjs`, `pforge-mcp/tests/forbidden-matcher-copilot-dialect.test.mjs`, `pforge-mcp/tests/fixtures/hooks/*.json`, `pforge-mcp/vitest.config.mjs`, `templates/.github/hooks/scripts/check-forbidden.sh`, `templates/.github/hooks/scripts/check-forbidden.ps1`, `.github/hooks/scripts/check-forbidden.sh`, `.github/hooks/scripts/check-forbidden.ps1`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/forbidden-matcher.test.mjs tests/forbidden-matcher-copilot-dialect.test.mjs tests/meta-287-hook-launchers.test.mjs tests/update-hook-scripts.test.mjs tests/consumer-test-surface.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/forbidden-matcher.mjs","utf8");for(const n of ["permissionDecision","hookSpecificOutput","apply_patch","tool_input","toolArgs"])if(!s.includes(n))throw new Error("forbidden-matcher missing "+n)'
node -e 'const fs=require("fs");for(const f of ["templates/.github/hooks/scripts/check-forbidden.sh","templates/.github/hooks/scripts/check-forbidden.ps1"])if(!fs.readFileSync(f,"utf8").includes("apply_patch"))throw new Error("copilot tool names missing in "+f)'
```

### Slice 2 — A hook configuration the Copilot harness accepts [sequential]

**Depends On**: Slice 1
**Context Files**: `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/release-checklist.instructions.md`
**Contract Refs**: `C-001@r1` (`## Shared Contract`)
**Decision Refs**: `D2@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; Copilot harness, Local dialect)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A1–A2, **Scope Contract → Forbidden**, Required Decision D2, then this slice's Context Files, and read `templates/.github/hooks/PreCommit.mjs`, `pforge-mcp/hook-status.mjs` and the migration section of `pforge-mcp/update-plan.mjs`. Treat the plan sections as binding; on conflict stop and report.
2. `templates/.github/hooks/plan-forge.json`: add `"version": 1`; keep the PascalCase event names; every event value stays an array of command entries. Keep `command`, `powershell` and `timeout` (the documented fields). Keep the `windows` key only if an existing test requires it, and record why in the slice retro. Copilot CLI 1.0.98 already tolerates today's file (missing `version` unlogged; `preCommit` ignored as an unknown event, A16), so this slice makes the file satisfy the documented contract for VS Code's Copilot harness and later CLI versions; it is not a rescue.
3. Move the PreCommit chain to `templates/.github/hooks/plan-forge/precommit.json` (D2). `PreCommit.mjs` (template and `.github/hooks/` copy) reads the new file first and falls back to the legacy `plan-forge.json#hooks.preCommit` object for two minor releases, printing a one-line deprecation notice when the legacy form is used.
4. `pforge-mcp/hook-status.mjs`: read hook presence from both PascalCase and camelCase event keys in `plan-forge.json`, and the PreCommit chain from the new file.
5. `pforge-mcp/update-plan.mjs`: `pforge update` migrates an existing consumer `plan-forge.json`: adds `version`, extracts `preCommit` into the new file preserving user-added chain entries, is idempotent, and reports what it did. It touches only files under `.github/hooks/`.
6. Add `hooks-config-contract.test.mjs`: for every `templates/.github/hooks/*.json` the file is valid JSON, `version === 1`, `hooks` is an object whose every value is an array, and every entry has `type: "command"` (or none) and at least one of `bash`, `powershell`, `command`. This encodes A2 so a regression is caught in CI instead of by silently dropped hooks.
7. Add `update-hooks-migration.test.mjs` (old file → migrated file, idempotency, user entries kept, legacy fallback read). Update `diff-classify-hook-staged-diff.test.mjs` and `diff-classify.test.mjs` to the new location and keep one legacy-fallback case. Register `hooks-config-contract.test.mjs`, and `update-hooks-migration.test.mjs` if it reads `templates/`, in `SOURCE_ONLY_SUITES` in `pforge-mcp/vitest.config.mjs` under `"../templates"` (#249).

**Files**: `templates/.github/hooks/plan-forge.json`, `templates/.github/hooks/plan-forge/precommit.json`, `templates/.github/hooks/PreCommit.mjs`, `.github/hooks/PreCommit.mjs`, `pforge-mcp/hook-status.mjs`, `pforge-mcp/update-plan.mjs`, `pforge-mcp/vitest.config.mjs`, `pforge-mcp/tests/hooks-config-contract.test.mjs`, `pforge-mcp/tests/update-hooks-migration.test.mjs`, `pforge-mcp/tests/diff-classify-hook-staged-diff.test.mjs`, `pforge-mcp/tests/diff-classify.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/hooks-config-contract.test.mjs tests/update-hooks-migration.test.mjs tests/diff-classify-hook-staged-diff.test.mjs tests/diff-classify.test.mjs tests/update-hook-scripts.test.mjs tests/consumer-test-surface.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const j=require("./templates/.github/hooks/plan-forge.json");if(j.version!==1)throw new Error("version must be 1");for(const [k,v] of Object.entries(j.hooks))if(!Array.isArray(v))throw new Error("non-array event list: "+k)'
node -e 'if(!require("fs").existsSync("templates/.github/hooks/plan-forge/precommit.json"))throw new Error("precommit.json missing")'
```

### Slice 3 — A root `.mcp.json` beside `.vscode/mcp.json` [sequential]

**Depends On**: Slice 2
**Context Files**: `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-001@r1` (`## Shared Contract`, additive config table)
**Decision Refs**: `D2@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; Copilot harness, Local dialect)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A4 and A6, **Scope Contract → Forbidden**, then this slice's Context Files, and read the `.vscode/mcp.json` and `.claude/mcp.json` blocks in `setup.ps1` / `setup.sh`. **Re-verify** the `.mcp.json` format on VS Code's MCP configuration reference and the migration page (https://code.visualstudio.com/docs/agent-customization/migrate-customizations) and cite both with dates in the retro; if the format or the `tools` field differs from A4, stop and revise this slice.
2. `setup.ps1` and `setup.sh`: additionally write a project-root `.mcp.json` with the same `plan-forge` (and `forge-master-chat` when applicable) server entries as `.vscode/mcp.json` and `tools: ["*"]` per entry (what VS Code's own migration writes), merge-not-overwrite like `.vscode/mcp.json`, identical output from both shells. `.vscode/mcp.json` and `.claude/mcp.json` are unchanged.
3. `pforge-mcp/update-plan.mjs`: `pforge update` adds the root `.mcp.json` when it is missing, never overwrites a user's servers, and is idempotent.
4. `validate-setup.ps1` and `validate-setup.sh` report the file's presence (informational, not a failure, so existing projects stay green).
5. Add `mcp-json-root.test.mjs`: merge keeps user servers, idempotent, `update` adds a missing file, both shells produce equal content when both are available. Register `mcp-json-root.test.mjs` in `SOURCE_ONLY_SUITES` in `pforge-mcp/vitest.config.mjs` under `FRAMEWORK_SOURCE`: it runs `setup.ps1` and `setup.sh`, which a project may own or keep an old copy of (#360).

**Files**: `setup.ps1`, `setup.sh`, `validate-setup.ps1`, `validate-setup.sh`, `pforge-mcp/update-plan.mjs`, `pforge-mcp/vitest.config.mjs`, `pforge-mcp/tests/mcp-json-root.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/mcp-json-root.test.mjs tests/update-hooks-migration.test.mjs tests/consumer-test-surface.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["setup.ps1","setup.sh"])if(!/\.mcp\.json/.test(fs.readFileSync(f,"utf8").replace(/\.vscode\/mcp\.json/g,"").replace(/\.claude\/mcp\.json/g,"")))throw new Error("root .mcp.json not written by "+f)'
```

### Milestone B — Guardrails that are enforced

### Slice 4 — SDK permission policy: default-deny, `tools.deny`, `network.allowed` [sequential]

**Depends On**: none
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`
**Contract Refs**: `C-002@r1` (`## Shared Contract`, permissions and result events)
**Decision Refs**: `D3@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; permission decision, scope)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A7–A8, **Scope Contract → Forbidden**, Required Decision D3, then this slice's Context Files. **Trace and record in the slice retro** where `tools.deny` and `network.allowed` / `network.enforce` take effect for (a) spawned CLI workers and (b) SDK sessions (`run-plan.mjs` ~2057, ~2537, ~2733; `bridge.mjs` `isDeniedTool`). If `tools.deny` is already enforced on the SDK path, narrow task 2 accordingly and say so.
2. `sdk-worker.mjs` `buildPermissionHandler({ forbiddenPaths, cwd, toolsDeny, networkAllowed, networkEnforce, unknownKinds })` decides by request kind: `shell` (destructive → reject, as today); `write` (forbidden path → reject, as today); `read` approve; `url` approve unless `networkEnforce` is true and an allowlist is configured and the host does not match, else reject with feedback; `mcp` approve unless the server/tool or bare tool name is in `toolsDeny`, else reject; any other kind rejects when `unknownKinds` is `reject` (default). Every rejection and every `url` / `mcp` approval emits a bounded `permission-decision` event (kind, host or tool, verdict, reason; no payload content, no secrets).
3. `run-plan.mjs`: pass `toolsDeny`, `networkAllowed` and `networkEnforce` through to the SDK worker call, and stop discarding `toolsDeny`.
4. `capabilities/schemas.mjs`: add the `permissions.unknownKinds` key (default `reject`) to `CONFIG_SCHEMA`. Register `permission-decision` as a named constant in `pforge-mcp/enums.mjs` (like `FORGE_MASTER_INSIGHT_EVENT`) and document it in `pforge-mcp/EVENTS.md`.
5. Tests `sdk-permission-policy.test.mjs`: table-driven kind × config matrix, the run-plan wiring, bounded events, and a guard that the handler source has no blanket approval.

**Files**: `pforge-mcp/orchestrator/sdk-worker.mjs`, `pforge-mcp/orchestrator/run-plan.mjs`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/enums.mjs`, `pforge-mcp/EVENTS.md`, `pforge-mcp/tests/sdk-permission-policy.test.mjs`, `pforge-mcp/tests/sdk-default-routing.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/sdk-permission-policy.test.mjs tests/sdk-default-routing.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/orchestrator/sdk-worker.mjs","utf8");if(/approveAll/.test(s))throw new Error("blanket approve found");for(const n of ["toolsDeny","networkAllowed","unknownKinds"])if(!s.includes(n))throw new Error("sdk-worker missing "+n)'
node pforge-mcp/server.mjs --check
```

### Slice 5 — Strict scope enforcement [sequential]

**Depends On**: Slice 4
**Context Files**: `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-002@r1` (`## Shared Contract`, `scope.enforce`)
**Decision Refs**: `D4@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; scope)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A9, **Scope Contract → Forbidden**, Required Decision D4, then this slice's Context Files, and read `detectScopeEscape` in `git-safety.mjs`, `scope-match.mjs`, `task-scope-lint.mjs` and where `run-plan.mjs` calls them.
2. Add one pure function `classifyScopeChanges({ changed, scope, allowExtra, forbidden })` to `scope-match.mjs` returning `{ inScope, outOfScope, forbiddenHits }`, with Windows path normalisation. The orchestrator, `forge_diff` and the CI backstop (Slice 6) all call it.
3. Add `scope.enforce` and `scope.allowExtra` (Shared Contract, D4): `off` keeps today's behaviour; `warn` adds `scopeViolations` to the slice result, a `scope-violation` event (named constant in `pforge-mcp/enums.mjs`, documented in `pforge-mcp/EVENTS.md`) and a run-summary line without changing pass/fail; `strict` fails the slice (reason `scope-violation`, Blocker-style) on any path outside scope ∪ `allowExtra`. No auto-revert. A slice with no `[scope:]` never fails. Forbidden-path hits keep failing in every mode as they do today.
4. `task-scope-lint.mjs`: change the "blocks or reverts" wording so it states what the active mode does.
5. Schema and reference text for the two keys in `capabilities/schemas.mjs` and `capabilities/reference.mjs`, and the keys documented in `docs/manual/forge-json-reference.html`.
6. Tests `scope-enforce.test.mjs`: mode × (all in scope, mixed, all out, forbidden hit, `allowExtra` hit, unscoped slice); a parallel-slice case; Windows separators.

**Files**: `pforge-mcp/orchestrator/git-safety.mjs`, `pforge-mcp/orchestrator/scope-match.mjs`, `pforge-mcp/orchestrator/task-scope-lint.mjs`, `pforge-mcp/orchestrator/run-plan.mjs`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/capabilities/reference.mjs`, `pforge-mcp/enums.mjs`, `pforge-mcp/EVENTS.md`, `docs/manual/forge-json-reference.html`, `docs/manual/plan-forge-manual.html`, `pforge-mcp/tests/scope-enforce.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/scope-enforce.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/orchestrator/scope-match.mjs","utf8");if(!s.includes("classifyScopeChanges"))throw new Error("classifyScopeChanges missing")'
node -e 'const s=require("fs").readFileSync("docs/manual/forge-json-reference.html","utf8");if(!s.includes("scope.enforce"))throw new Error("scope.enforce undocumented")'
node scripts/generate-capabilities-doc.mjs --check
node docs/manual/maintain.mjs --audit
```

### Slice 6 — CI backstop for scope, forbidden paths and `lockHash` [sequential]

**Depends On**: Slice 1, Slice 5
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-001@r1`, `C-002@r1` (`## Shared Contract`)
**Decision Refs**: `D2@r1`, `D4@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; Copilot harness, scope)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, Required Decision D4, then this slice's Context Files, and read `action.yml`, `scripts/validate-action.sh` and the `forge_diff` handler. Keep the action backward compatible: existing inputs and outputs are unchanged.
2. Add opt-in inputs to `action.yml` (all default off): `scope-check`, `plan` (path; default: the plan named by `.forge/active-plan`), `base-ref`. When on, `validate-action.sh` (a) lists `git diff --name-only <base-ref>...HEAD`, (b) classifies it with `classifyScopeChanges` against the plan's Scope Contract and Forbidden list, failing on forbidden hits always and on out-of-scope paths per `scope.enforce`, (c) verifies the plan's `lockHash` with `computeLockHash`, and (d) writes a Markdown step summary.
3. New `docs/integrations/github-rulesets.md`: recipes for a Restrict-file-paths ruleset over `.github/hooks/**` and `docs/plans/**`, required reviewers by path, the action as a required status check, and signed commits. **Re-verify** each ruleset field name and its Preview/GA label on the GitHub ruleset documentation on the day you write it and record the date in the file.
4. Tests `ci-scope-backstop.test.mjs`: run the script's logic against fixture repos in a temp directory (clean, out-of-scope, forbidden, `lockHash` drift, inputs off → no-op). Register `ci-scope-backstop.test.mjs` in `SOURCE_ONLY_SUITES` in `pforge-mcp/vitest.config.mjs` under `FRAMEWORK_SOURCE`: it reads `action.yml` and `scripts/validate-action.sh`, which `pforge self-update` does not ship (#249).

**Files**: `action.yml`, `scripts/validate-action.sh`, `docs/integrations/github-rulesets.md`, `pforge-mcp/vitest.config.mjs`, `pforge-mcp/tests/ci-scope-backstop.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/ci-scope-backstop.test.mjs tests/consumer-test-surface.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("action.yml","utf8");for(const n of ["scope-check","base-ref"])if(!s.includes(n))throw new Error("action.yml missing input "+n)'
node -e 'if(!require("fs").existsSync("docs/integrations/github-rulesets.md"))throw new Error("rulesets recipe missing")'
```

### Milestone C — Telemetry and providers

### Slice 7 — OpenTelemetry GenAI alignment (opt-in, additive) [sequential]

**Depends On**: Slice 5
**Context Files**: `.github/instructions/testing.instructions.md`, `.github/instructions/aci-design.instructions.md`
**Contract Refs**: `C-003@r1` (`## Shared Contract`, telemetry)
**Decision Refs**: `D5@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; permission decision, routing record)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A10–A12, **Scope Contract → Forbidden**, Required Decision D5, then this slice's Context Files, the "Specified but not implemented" table in `docs/observability/otel-schema.md`, and `telemetry.mjs` (`_emitChatSpan`, `_emitToolSpan`, the event handler).
2. Raise `chat-completed` from the orchestrator whenever a worker result carries a model and usage (SDK `assistant.usage` sums and spawn-path parsed tokens): `{ model, provider, inputTokens, outputTokens, cacheReadTokens, reasoningTokens, costUsd, durationMs, sliceNumber, runId }`, and document the payload in `pforge-mcp/EVENTS.md`. Add the cache and reasoning token classes to the chat span and to the `gen_ai.client.token.usage` metric as specified.
3. Add `gen_ai.operation.name` (`invoke_agent`, `invoke_workflow`, `execute_tool`), `gen_ai.tool.name` and `gen_ai.tool.type` on tool spans, `gen_ai.agent.id` on `invoke_agent` spans (value from `telemetry.agentId`, default `plan-forge/<projectName>`) and `gen_ai.conversation.id` (the run id). Give tool spans the active run id when one exists. Replace the hard-coded `service.version` `"2.4.0"` in the local trace resource with the value from `VERSION`.
4. Start `invoke_agent` spans as children of the `invoke_workflow` span, and chat, tool and gate spans as children of their slice span, using the OpenTelemetry context API loaded lazily (a no-op without the SDK). The local `trace.json` format is unchanged.
5. Emit no prompt or completion text (D5). Do not add `telemetry.captureContent` to the schema.
6. Update `docs/observability/otel-schema.md` (move implemented rows out of "Specified but not implemented") and the "Seeing Plan Forge in Foundry" section of `docs/observability/foundry-app-insights.md`.
7. Tests `otel-genai-alignment.test.mjs`: pure attribute-builder tests that always run, plus in-memory-exporter span tests that skip with a logged reason when the OpenTelemetry packages are not installed. Keep `otel-emission.test.mjs` green.

**Files**: `pforge-mcp/telemetry.mjs`, `pforge-mcp/otel-init.mjs`, `pforge-mcp/orchestrator/run-plan.mjs`, `pforge-mcp/server/tool-handlers.mjs`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/EVENTS.md`, `docs/observability/otel-schema.md`, `docs/observability/foundry-app-insights.md`, `pforge-mcp/tests/otel-genai-alignment.test.mjs`, `pforge-mcp/tests/otel-emission.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/otel-genai-alignment.test.mjs tests/otel-emission.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/telemetry.mjs","utf8");for(const n of ["gen_ai.agent.id","gen_ai.conversation.id","gen_ai.tool.name"])if(!s.includes(n))throw new Error("telemetry missing "+n)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/telemetry.mjs","utf8");if(s.includes("\"2.4.0\""))throw new Error("hard-coded service.version remains")'
```

### Slice 8 — Local OpenAI-compatible provider [sequential]

**Depends On**: none
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-003@r1` (`## Shared Contract`, provider and null semantics)
**Decision Refs**: `D7@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; Unavailable, routing record)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A14, **Scope Contract → Forbidden**, Required Decision D7, then this slice's Context Files, and read `DIRECT_API_ONLY`, `detectApiProvider` and `callApiWorker` in `worker-spawn.mjs` and `API_ALLOWED_ROLES` in `constants.mjs`.
2. Add a `local/` prefix to `DIRECT_API_ONLY`. `detectApiProvider` returns a `local` provider for it with the key optional (`PFORGE_LOCAL_API_KEY`), the base URL from `PFORGE_LOCAL_BASE_URL` (default `http://127.0.0.1:11434/v1`; `http:` or `https:` only), and the timeout from `PFORGE_LOCAL_TIMEOUT_MS` (default 300000, because a first call loads the model).
3. `callApiWorker` posts `{ model: <name without the prefix>, messages, stream: false }` to `${base}/chat/completions` through the existing non-streaming path; usage comes from the response or is `null`, never 0; cost is `0` with `cost.source: "local"`.
4. Restrict to `API_ALLOWED_ROLES` minus `image`. Requesting a `local/*` model for slice execution fails fast with an error that names the allowed roles. Quorum may use a local model as a reviewer or dry-run member only.
5. Never log credentials or request bodies. Document the provider, Ollama and Foundry Local (dynamic port, single user, not a shared inference server) in `docs/integrations/local-models.md`, and add the env vars to the `.forge.json` / environment reference text in `capabilities/schemas.mjs`.
6. Tests `local-provider.test.mjs` against a fake `node:http` server: no key, with key, timeout, unreported usage → `null`, wrong role, slice execution refused, base-URL validation, no credential in any log line (planted canary).

**Files**: `pforge-mcp/orchestrator/worker-spawn.mjs`, `pforge-mcp/orchestrator/constants.mjs`, `pforge-mcp/cost-service.mjs`, `pforge-mcp/capabilities/schemas.mjs`, `docs/integrations/local-models.md`, `pforge-mcp/tests/local-provider.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/local-provider.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/orchestrator/worker-spawn.mjs","utf8");for(const n of ["PFORGE_LOCAL_BASE_URL","local/"])if(!s.includes(n))throw new Error("worker-spawn missing "+n)'
node -e 'if(!require("fs").existsSync("docs/integrations/local-models.md"))throw new Error("local-models doc missing")'
```

### Slice 9 — Azure served-model cost attribution and Entra scope check [sequential]

**Depends On**: Slice 8
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-003@r1` (`## Shared Contract`, Azure pricing)
**Decision Refs**: `D7@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; Unavailable, routing record)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A14–A15, **Scope Contract → Forbidden**, then this slice's Context Files, and read the Azure branch of `callApiWorker` and `priceSlice` in `cost-service.mjs`. **Re-verify** on Microsoft Learn the model-router behaviour (served model in `response.model`, input-token router fee, default quota) and cite the pages and dates in the retro.
2. When the Azure response's `model` differs from the deployment name, price the slice by the served model (through the registry, not a hardcoded name) plus the router fee `pricing.azureRouter.inputFeePerMTokens` (dated default with `asOf` recorded; `null` → report `routerFee: "unknown"` instead of guessing).
3. Check the Entra token scope used for the `/openai/v1/` endpoint against the Microsoft documentation. Add `azure.entraScope` (default: today's value, unchanged). Change the default only if the documentation proves the current one wrong, and then stop and ask (Stop Conditions).
4. Add a Model Router section to `docs/integrations/byo-azure-openai.md`: a router is an ordinary chat deployment, how attribution works, what the fee is, and how to cap it.
5. Tests `azure-served-model-cost.test.mjs`: deployment name ≠ served model, router fee present / `null`, unchanged cost for a non-router deployment.

**Files**: `pforge-mcp/orchestrator/worker-spawn.mjs`, `pforge-mcp/cost-service.mjs`, `pforge-mcp/capabilities/schemas.mjs`, `docs/integrations/byo-azure-openai.md`, `pforge-mcp/tests/azure-served-model-cost.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/azure-served-model-cost.test.mjs tests/local-provider.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("docs/integrations/byo-azure-openai.md","utf8");if(!/model router/i.test(s))throw new Error("router section missing")'
```

### Milestone D — Routing transparency

### Slice 10 — Routing decision records [sequential]

**Depends On**: Slice 7, Slice 9
**Context Files**: `.github/instructions/aci-design.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-003@r1` (`## Shared Contract`, routing record)
**Decision Refs**: `D6@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; routing record)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, Required Decision D6, then this slice's Context Files, and read `auto-tier.mjs`, `model-scoring.mjs` (`recommendModel`, escalation chain), `copilot-live-models.mjs` and the model-selection point in `run-plan.mjs`. Find the `forge_plan_status` handler with `grep -rn forge_plan_status pforge-mcp/server` and list it in the retro.
2. Add a pure `explainRouting({ sliceComplexity, requested, candidates, history, availability, overrides })` returning `{ chosen, source: "override" | "plan-tag" | "autoTier" | "escalation" | "default", considered: [{ model, score?, samples?, rejectedBecause? }], reason }`, at most 8 entries in `considered`, at most 1 KB serialised.
3. Persist the record on the slice result (`slice-N.json#routing`) and as a `routing-decision` event (named constant in `pforge-mcp/enums.mjs`, documented in `pforge-mcp/EVENTS.md`). No new file, no new store.
4. `forge_plan_status` slice rows gain an optional bounded `routing: { source, chosen }`; update the `TOOL_METADATA` example and regenerate `tools.json`.
5. Tests `routing-decisions.test.mjs`: every `source`, bound enforcement, determinism, no secret in a record.

**Files**: `pforge-mcp/orchestrator/auto-tier.mjs`, `pforge-mcp/orchestrator/model-scoring.mjs`, `pforge-mcp/orchestrator/run-plan.mjs`, `pforge-mcp/server/tool-handlers/*.mjs`, `pforge-mcp/capabilities/tool-metadata.mjs`, `pforge-mcp/enums.mjs`, `pforge-mcp/EVENTS.md`, `pforge-mcp/tools.json`, `docs/capabilities.md`, `pforge-mcp/tests/routing-decisions.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/routing-decisions.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/orchestrator/auto-tier.mjs","utf8")+require("fs").readFileSync("pforge-mcp/orchestrator/model-scoring.mjs","utf8");if(!s.includes("explainRouting"))throw new Error("explainRouting missing")'
node pforge-mcp/server.mjs --check
node scripts/generate-capabilities-doc.mjs --check
```

### Slice 11 — Outcome scorecard [sequential]

**Depends On**: Slice 10
**Context Files**: `.github/instructions/aci-design.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-003@r1` (`## Shared Contract`, scorecard)
**Decision Refs**: `D6@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; routing record)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, Required Decision D6, then this slice's Context Files, and read the `forge_cost_report` handler and `cost-service.mjs` report builder.
2. Add an additive `scorecard` section to `forge_cost_report`: per model and worker over the last N runs (default 20): slices attempted and accepted, first-pass acceptance (no retry or escalation), retries per accepted slice, gate-fail rate, cost per accepted slice, median duration. Computed from `.forge/runs/*/slice-*.json` and `summary.json`; no new store. At most 10 rows with `truncated`, and a descriptive `message` when there is no data (ACI).
3. A new `pforge cost` command in `pforge.ps1` and `pforge.sh` (none exists today) prints the cost report, and `--scorecard` prints the scorecard, with identical output from both shells. Register `cost` in the CLI schema in `capabilities/schemas.mjs`.
4. Update `TOOL_METADATA`, regenerate `tools.json` and the capabilities doc. The tool count stays 107.
5. Tests `run-scorecard.test.mjs`: empty runs → message, mixed outcomes, truncation, rows ordered deterministically.

**Files**: `pforge-mcp/cost-service.mjs`, `pforge-mcp/server/tool-handlers/*.mjs`, `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/capabilities/tool-metadata.mjs`, `pforge-mcp/tools.json`, `docs/capabilities.md`, `pforge-mcp/tests/run-scorecard.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/run-scorecard.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge.ps1","pforge.sh"])if(!fs.readFileSync(f,"utf8").includes("--scorecard"))throw new Error("--scorecard missing in "+f)'
node pforge-mcp/server.mjs --check
node scripts/generate-capabilities-doc.mjs --check
node docs/manual/maintain.mjs --audit
```

### Milestone E — Optional Foundry adapters (skippable)

### Slice 12 — Foundry-ready evaluation export (offline) [sequential]

**Depends On**: Slice 7, Slice 10
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-004@r1` (`## Shared Contract`, evaluation export/redaction)
**Decision Refs**: `D1@r1`, `D5@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; optional Foundry adapter, Unavailable)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, **Security Posture**, then this slice's Context Files. **Re-verify** the Foundry Evaluations dataset formats on Microsoft Learn and cite the page and date in the retro; stop if they differ from A17.
2. New `pforge-mcp/eval-export.mjs`: `pforge eval export --format foundry-jsonl --run <id|latest> [--out <file>] [--include-content]` writes one JSON object per slice: `run_id`, `slice`, `model`, `gate_passed`, `retries`, `cost_usd`, `duration_ms`, `scope_violations`, `files_changed`, `routing_source`. With `--include-content` it also writes `query` (the slice title and tasks read from the plan file named in `run.json`, with `query_source: "plan"`; the assembled worker prompt is not kept in run artifacts, so it cannot be exported) and `response` (the STDOUT section of `slice-<n>-log.txt`, last attempt), the separate input and output shape in A17, each truncated and passed through `redactText` from the shared `pforge-mcp/redaction.mjs` (task 3). Without the flag a row is metadata only and cannot feed a quality evaluator; the command says so. No network, no dependency.
3. Create the shared `pforge-mcp/redaction.mjs` exporting `redactText` and `redactValue` (deep, for objects and arrays). No shared helper exists today: `testbed/defect-log.mjs` keeps a private copy of six secret patterns, and the diff classifier has a separate detection list. Extract the testbed's patterns, add a private-key block and `password` / `api_key` style assignments, and make `testbed/defect-log.mjs` import the module so its existing tests stay green. Leave the classifier's detection list alone. Slice 13 and later work reuse the module.
4. CLI dispatch in `pforge.ps1` and `pforge.sh`; register `eval` in the CLI schema in `capabilities/schemas.mjs`. No MCP tool is added.
5. In `docs/integrations/foundry-evaluations.md` document the row schema, the optional-content flag and a manual upload example (checked against Learn that day). State that the file is an outcome dataset for Foundry Evaluations and your own analysis, not an Agent Optimizer dataset (A18; `azd ai eval generate --from prompt` seeds one from a persona's instructions), and that training and tuning are intentionally not orchestrated.
6. Tests `foundry-eval-export.test.mjs` and `redaction.test.mjs`: schema; metadata-only rows by default (no `query` or `response` key); `query` and `response` present with the flag and marked `query_source`; a planted canary for every secret pattern is redacted, in strings and nested values; the testbed still redacts through the shared module; truncation; empty run → descriptive message; both shells' dispatch present.

**Files**: `pforge-mcp/eval-export.mjs`, `pforge-mcp/redaction.mjs`, `pforge-mcp/testbed/defect-log.mjs`, `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs`, `docs/integrations/foundry-evaluations.md`, `pforge-mcp/tests/foundry-eval-export.test.mjs`, `pforge-mcp/tests/redaction.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/foundry-eval-export.test.mjs tests/redaction.test.mjs tests/testbed-defect-log.test.mjs tests/testbed-findings-tool.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge.ps1","pforge.sh"])if(!fs.readFileSync(f,"utf8").includes("eval-export"))throw new Error("eval export dispatch missing in "+f)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/package.json","utf8");const p=JSON.parse(s);for(const k of Object.keys(p.dependencies||{}))if(/azure|foundry/i.test(k))throw new Error("new azure/foundry dependency: "+k)'
node -e 'const s=require("fs").readFileSync("docs/integrations/foundry-evaluations.md","utf8");for(const n of ["--include-content","Optimizer","query","response"])if(!s.includes(n))throw new Error("foundry-evaluations.md missing "+n)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/testbed/defect-log.mjs","utf8");if(/const SECRET_PATTERNS/.test(s)||!s.includes("redaction.mjs"))throw new Error("defect-log.mjs must use the shared redaction module")'
```

### Slice 13 — Optional Foundry adapters: external-agent registration and evaluation run [sequential]

**Depends On**: Slice 12; **D1 merged**
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-004@r1` (`## Shared Contract`, optional Foundry boundary)
**Decision Refs**: `D1@r1`, `D5@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; optional Foundry adapter, Unavailable)
**Approval Gate**: verify the `PROJECT-PRINCIPLES.md` D1 amendment is merged into `planning/main` before delegation; the 2026-11-21 decision alone is necessary but not the effective-date evidence.

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence, including the effective D1 merge. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A11, A15 and A17, **Scope Contract → Forbidden**, **Security Posture**, Required Decision D1 (confirm it is merged; if not, stop), then this slice's Context Files. **Re-verify** on Microsoft Learn the external-agent registration and Evaluations REST pages (https://learn.microsoft.com/en-us/azure/foundry/agents/how-to/register-external-agent and the Evaluations how-to), including GA or preview labels and the token scope; cite pages and dates in the retro. If an API shape or maturity differs from the assumptions, stop.
2. New directory `pforge-mcp/foundry/`: `client.mjs` (Node `fetch`; token from `@azure/identity` when installed, otherwise `FOUNDRY_ACCESS_TOKEN`; the endpoint from `foundry.projectEndpoint`), `register.mjs` (create the external-agent record with `definition.kind: "external"` and `otel_agent_id` equal to `telemetry.agentId`), `evals.mjs` (create an evaluation and run from the Slice 12 JSONL, poll to completion, map per-row pass or fail; advisory only). Foundry's quality evaluators read `query` and `response` (A17), so a run needs rows exported with `--include-content`; without it nothing is judged and the command reports `Skipped` and sends nothing, never a pass.
3. CLI in both shells: `pforge foundry register [--dry-run | --apply]` (**dry-run is the default**: it prints the exact request, passed through `redactText`) and `pforge foundry eval --run <id> [--include-content] [--fail-on-fail]` (exit 0 unless `--fail-on-fail`).
4. Opt-in contract (D1): nothing runs unless `foundry.enabled` is true and `foundry.projectEndpoint` is set; the module is imported lazily from the CLI path only; missing configuration prints an explanatory message; every failure is `Unavailable`, never a pass; no repository content is sent without `--include-content`; no token reaches any log or event.
5. Tests `foundry-register-external.test.mjs` with a fake `node:http` server: dry-run default makes no request, `--apply` sends the expected body, evaluation polling and mapping, `Skipped` with no request made when `--include-content` is absent, `Unavailable` on timeout / 5xx / 401, a planted token canary absent from all output, and the guard "server startup does not import `pforge-mcp/foundry/`" (source-read plus an import-graph check of `server.mjs`).
6. Extend `docs/integrations/foundry-evaluations.md` with the register and eval commands, the `Skipped` and `Unavailable` semantics, and the advisory routes that need only registration and traces (scheduled trace evaluation by `otel_agent_id`, trace-derived datasets, preview skill optimization from traces), each checked against Learn that day.
7. **MANUAL (operator, optional):** with a real Foundry project, run register and eval once; record the result and the verified API versions in the retro.

**Files**: `pforge-mcp/foundry/client.mjs`, `pforge-mcp/foundry/register.mjs`, `pforge-mcp/foundry/evals.mjs`, `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs`, `docs/integrations/foundry-evaluations.md`, `pforge-mcp/tests/foundry-register-external.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/foundry-register-external.test.mjs tests/foundry-eval-export.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge-mcp/server.mjs","pforge-mcp/orchestrator.mjs","pforge-mcp/otel-init.mjs"])if(/foundry\//.test(fs.readFileSync(f,"utf8")))throw new Error("startup file imports foundry/: "+f)'
node -e 'const p=JSON.parse(require("fs").readFileSync("pforge-mcp/package.json","utf8"));for(const k of Object.keys(p.dependencies||{}))if(/azure|foundry/i.test(k))throw new Error("new azure/foundry dependency: "+k)'
node -e 'const s=require("fs").readFileSync("docs/integrations/foundry-evaluations.md","utf8");for(const n of ["Skipped","Unavailable","otel_agent_id"])if(!s.includes(n))throw new Error("foundry-evaluations.md missing "+n)'
```

### Milestone F — MCP hints, SDK v2 seam, docs

### Slice 14 — MCP tool annotations and least-privilege recipes [sequential]

**Depends On**: Slice 11
**Context Files**: `.github/instructions/aci-design.instructions.md`, `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-005@r1` (`## Shared Contract`, annotations)
**Decision Refs**: `D9@r1`, `D11@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; permission decision)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, Required Decision D9, then this slice's Context Files, and read how `tools/list` is built in `server/tool-definitions.mjs` and the `TOOL_METADATA` fields `writesFiles`, `network`, `risk`, `sideEffects`. **Re-verify** the annotation fields in the MCP specification page and what Copilot code review requires (`readOnlyHint`), and cite them with dates in the retro.
2. Emit `annotations` on every tool in `tools/list`, derived from existing metadata: `readOnlyHint` (writes nothing, no side effects), `destructiveHint` (high risk and writes), `idempotentHint` where declared, `openWorldHint` (network), and `title`. No tool is renamed or removed.
3. Add the guard test "no code under `pforge-mcp/` branches on annotations" (source scan) and a table test that every tool has annotations consistent with its metadata.
4. Regenerate the surface snapshot, `tools.json` and the capabilities docs; the tool count stays 107.
5. Docs: a recipe section in `docs/integrations/github-rulesets.md` (or a sibling page) for least-privilege use: `.mcp.json` `tools` allowlists for a read-only profile, Copilot CLI `--deny-tool` examples, and a managed-settings `permissions.ask` example, each verified against the docs that day. Update ROADMAP C4 "Fine-Grained Tool Approval" to say annotations are hints and approvals come from allowlists and managed settings.

**Files**: `pforge-mcp/server/tool-definitions.mjs`, `pforge-mcp/capabilities/tool-metadata.mjs`, `pforge-mcp/tools.json`, `docs/capabilities.md`, `docs/integrations/github-rulesets.md`, `ROADMAP.md`, `pforge-mcp/tests/tool-annotations.test.mjs`, `pforge-mcp/tests/server-surface-snapshot.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/tool-annotations.test.mjs tests/server-surface-snapshot.test.mjs tests/capabilities-snapshot.test.mjs', {stdio:'inherit',shell:true});"
node pforge-mcp/server.mjs --check
node scripts/generate-capabilities-doc.mjs --check
node scripts/generate-well-known.mjs --check
```

### Slice 15 — Copilot SDK v2 compatibility seam (no default change) [sequential]

**Depends On**: Slice 4
**Context Files**: `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/testing.instructions.md`
**Contract Refs**: `C-005@r1` (`## Shared Contract`, SDK adapter)
**Decision Refs**: `D8@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`; optional adapter, compatibility)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A13, **Scope Contract → Forbidden**, Required Decision D8, then this slice's Context Files, and read `sdk-worker.mjs` (`_defaultCreateSession`, BYOK handling), `orchestrator/copilot-live-models.mjs`, `scripts/sync-copilot-pricing.mjs`. **Re-verify** the v2 breaking-changes page (https://github.com/microsoft/copilot-sdk/blob/main/docs/v2-breaking-changes.md) and the package's `engines`, and cite them with dates in the retro.
2. Write `docs/research/copilot-sdk-v2-migration.md`: what changed (option shapes, `mode`, the singular `provider`, the required permission callback, the runtime package size), every file that must change, a go/no-go checklist, and the rollback plan. This is the evidence for D8.
3. Add `orchestrator/copilot-sdk-adapter.mjs`: loads `@microsoft/copilot-sdk` when installed, otherwise `@github/copilot-sdk`, lazily and with a clear "not installed" error, and normalises `createSession` options, event shapes and permission-request shapes for both behind the existing `_defaultCreateSession` seam. `package.json` dependencies are **unchanged**.
4. Expose `describeSdkPackage()` from the adapter (which package is loaded, its version, and whether it is the deprecated one) so diagnostics can report it as an informational line, not a failure. Wiring it into `pforge smith` belongs to the D8 follow-up swap, not this slice.
5. Tests `sdk-compat-seam.test.mjs` with fake clients for both shapes, and a regression test that the v1 path's behaviour is byte-identical.

**Files**: `pforge-mcp/orchestrator/copilot-sdk-adapter.mjs`, `pforge-mcp/orchestrator/sdk-worker.mjs`, `docs/research/copilot-sdk-v2-migration.md`, `pforge-mcp/tests/sdk-compat-seam.test.mjs`, `pforge-mcp/tests/sdk-default-routing.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/sdk-compat-seam.test.mjs tests/sdk-default-routing.test.mjs tests/sdk-permission-policy.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const p=JSON.parse(require("fs").readFileSync("pforge-mcp/package.json","utf8"));if(!p.dependencies["@github/copilot-sdk"]||p.dependencies["@microsoft/copilot-sdk"])throw new Error("default dependency must be unchanged")'
node -e 'if(!require("fs").existsSync("docs/research/copilot-sdk-v2-migration.md"))throw new Error("migration doc missing")'
```

### Slice 16 — Docs sweep, hygiene guards and retro [sequential]

**Depends On**: Slice 1, Slice 2, Slice 3, Slice 4, Slice 5, Slice 6, Slice 7, Slice 8, Slice 9, Slice 10, Slice 11, Slice 12, Slice 13, Slice 14, Slice 15
**Context Files**: `.github/instructions/release-checklist.instructions.md`, `.github/instructions/ai-plan-hardening-runbook.instructions.md`, `.github/instructions/status-reporting.instructions.md`
**Contract Refs**: `C-001@r1`–`C-005@r1` (`## Shared Contract`)
**Decision Refs**: `D1@r1`–`D12@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-001@r1` (`## Domain Language`, whole vocabulary)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify all D1–D12 approval evidence. If any upstream decision changed, stop, reopen every dependent contract/slice, and record the new revision before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, **Acceptance Criteria**, then this slice's Context Files.
2. Docs: describe the hook contract and migration, the folder-trust requirement for hooks in prompt mode (A16), root `.mcp.json`, permission policy, `scope.enforce`, the CI backstop and rulesets, the telemetry changes, the local provider, router attribution, routing records and the scorecard, the optional Foundry commands and the SDK v2 seam in the capabilities doc, the manual chapters that already cover each topic, and `docs/forge-directory-schema.md` for any new `.forge` artifact. Regenerate generated docs.
3. `docs/research/enterprise-fleet-readiness.md` §11: add a dated addendum (2026-11) stating that hosted agents are GA with a Python or C# runtime (Node works as a client) and are a viable optional remote worker, that external-agent registration is the recommended observability path, that the evaluation-driven Optimizer only tunes agents Foundry runs (preview skill optimization from traces also accepts external agents), and that OpenAI-model tuning is being retired on dated 2027 schedules while MAI and open-weight tuning is in preview, linking this plan. Do not rewrite the original analysis.
4. `CHANGELOG.md` `[Unreleased]` (follow `changelog-format.test.mjs`): every user-visible change above, the deprecation notice for the legacy `plan-forge.json#hooks.preCommit` form, and the unchanged-defaults statement. `ROADMAP.md` "In flight (next)" names this phase; `docs/plans/DEPLOYMENT-ROADMAP.md` row status updated.
5. Add `scripts/audit/changelog-duplicate-versions.mjs` (report-only, with a committed baseline of the current duplicates; exits non-zero on a **new** duplicate; D10) and write its findings to `docs/plans/cleanup-findings/changelog-duplicates.md`. Do not edit historical entries.
6. Run `node scripts/check-manual-links.mjs`. On 2026-11-21 it exits 1: 30 links fail (14 point at a `blog/` directory that exists on neither `master` nor `planning/main`, 13 are anchors, 5 are other files) and 29 more are baselined. Fix the broken links that are real, and list any intentionally external or published-site-only target in its baseline with a reason, so a new broken link fails the guard. Confirm first that the script's exit code actually fails on a new broken link.
7. Add `pforge-mcp/tests/docs-hygiene.test.mjs`, the failability proof for the two guards: the duplicate-version audit exits 0 on the current CHANGELOG against its baseline and non-zero on a fixture CHANGELOG with a new duplicate heading; the manual-link checker exits 0 on the current tree against its baseline and non-zero on a fixture with a new broken link (give the checker a root option if it has none, and keep its default behaviour). Register `docs-hygiene.test.mjs` in `SOURCE_ONLY_SUITES` in `pforge-mcp/vitest.config.mjs` under `FRAMEWORK_SOURCE`: it reads `scripts/` and `CHANGELOG.md`, which a project may not have (#360).
8. Run every drift check and the full `pforge-mcp` suite (below). The pforge-mcp gate excludes `tests/update-guard-cli.test.mjs`, which failed on `planning/main` independently of this phase (#321, verify it still does); do not regenerate `pforge-mcp/shipped-guidance-hashes.json`.
9. Retro (last task): append `## What actually shipped` to this plan with the slice commits, the live observations from Slice 1 and Slice 13, and the D1/D3/D4/D8 outcomes, and rewrite the status line to "✅ Complete. All 16 slices shipped. See [What actually shipped](#what-actually-shipped)." (keep the bold Status label); do not touch `lockHash`.

**Files**: `docs/capabilities.md`, `docs/forge-directory-schema.md`, `docs/manual/*.html`, `docs/research/enterprise-fleet-readiness.md`, `CHANGELOG.md`, `ROADMAP.md`, `README.md`, `docs/plans/DEPLOYMENT-ROADMAP.md`, `docs/plans/cleanup-findings/changelog-duplicates.md`, `scripts/audit/changelog-duplicate-versions.mjs`, `scripts/check-manual-links.mjs`, `pforge-mcp/vitest.config.mjs`, `pforge-mcp/tests/docs-hygiene.test.mjs`, `docs/plans/Phase-63-PLATFORM-ALIGN-PLAN.md`

**Validation Gate**:
```bash
node -e 'const s=require("fs").readFileSync("CHANGELOG.md","utf8");const u=s.slice(0,s.indexOf("\n## [",s.indexOf("## [Unreleased]")+5));for(const n of ["scope.enforce","permission","local/","Foundry"])if(!u.includes(n))throw new Error("CHANGELOG [Unreleased] missing "+n)'
node pforge-mcp/server.mjs --check
node scripts/generate-capabilities-doc.mjs --check
node scripts/generate-well-known.mjs --check
node docs/manual/maintain.mjs --audit
node scripts/audit/changelog-duplicate-versions.mjs
node scripts/check-manual-links.mjs
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/docs-hygiene.test.mjs tests/changelog-format.test.mjs tests/consumer-test-surface.test.mjs', {stdio:'inherit',shell:true});"
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run --exclude tests/update-guard-cli.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const c=require("fs").readFileSync("docs/plans/Phase-63-PLATFORM-ALIGN-PLAN.md","utf8");if(!/^## What actually shipped\s*$/m.test(c))throw new Error("retro section missing");if(!/^>\s*\*\*Status\*\*:\s*(✅|Complete)/m.test(c))throw new Error("status header not rewritten")'
```

## Re-anchor Checkpoints

- **After every slice (lightweight):** answer yes/no: (1) am I still inside the slice `**Files**` and Forbidden list; (2) are its Contract/Decision/Language refs current and approved; (3) did the exact validation gate pass; (4) did any assumption, dependency, or owner approval change? Any `no` or drift answer halts and invokes a full re-anchor.
- **After Slices 3, 6, 9, 12, and 15 (full):** re-read this plan's Scope Contract, Stop Conditions, Shared Contract, Decision Ledger and current DAG, reopen transitive dependent decisions if an upstream choice changed, then re-run the plan parser and gate lint before continuing.
- **After Slice 1**: re-read A2 and D2. The golden fixtures agree across JS, Bash and PowerShell, and the live observation (task 5) is recorded or explicitly deferred with the reason.
- **After Slice 3**: confirm every change so far is additive: no Local-dialect behaviour was removed, `.vscode/mcp.json` is unchanged.
- **After Slice 5**: re-read D3 and D4. With defaults, no slice that passes today fails.
- **After Slice 7**: re-read D5 and the Forbidden list. No prompt or completion text on any span; docs match the code.
- **After Slice 9**: confirm costs came from `cost-service.mjs` and the registry; no hardcoded model name was added.
- **Before Slice 13**: D1 is merged. Re-read **Security Posture** 3–4.
- **After Slice 14**: confirm nothing branches on an annotation.

## Validation Gates (phase-level)

```bash
node pforge-mcp/server.mjs --check
node scripts/generate-capabilities-doc.mjs --check
node scripts/generate-well-known.mjs --check
node docs/manual/maintain.mjs --audit
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run --exclude tests/update-guard-cli.test.mjs', {stdio:'inherit',shell:true});"
```

## Stop Conditions

- **Hook contract mismatch**: the live observation (Slice 1 task 5) shows a harness ignoring the dual-shape output, or the deny not enforced, or key names that differ from the fixtures in a way the tolerant extractor cannot cover → stop and file via `forge_meta_bug_file`; do not paper over it with another response shape.
- **A2 re-verification differs**: if the hooks reference no longer states the structural rules or output contract in Assumptions A2 → stop and revise Slices 1–2.
- **Behaviour change by default**: any slice makes a run that passes today fail under default configuration → stop; defaults must preserve outcomes (D3, D4 are the only allowed exceptions, and only as approved).
- **Foundry or Azure drift**: a cited Microsoft page shows a different maturity label, API shape or token scope than the Assumptions → stop that slice and ask; do not guess an API.
- **Principle 7**: Slice 13 needs a non-optional dependency, a startup import, or default egress → stop (D1 forbids it).
- **Surface growth**: the tool count would change from 107 → stop; this phase adds no MCP tool.
- **Secrets**: a test, log or fixture shows a token, key or `Authorization` header → stop immediately and file via `forge_meta_bug_file`.
- **Build or test failure**: a validation gate fails and the root cause is not found within 30 minutes.
- **Scope violation**: the slice needs to change a file outside its **Files** list → stop, revert that change, and report.
- **Budget**: cumulative cost exceeds 25 % over the estimate for the chosen quorum mode → stop and re-plan.
- **Security breach**: any secret disclosure, unapproved network egress, dependency introduction, or authorization bypass is observed → stop immediately, preserve evidence, and file via `forge_meta_bug_file`.

## Rollback

Every behaviour change is gated by a new `.forge.json` key whose default preserves today's outcome (D3 and D4 being the owner-approved exceptions), or is purely additive (events, result fields, docs, annotations). Per-slice rollback is `git revert`. Reverting Slice 2 restores the old `plan-forge.json` shape, and the legacy-fallback reader keeps both forms working. Reverting Slice 10 or 11 restores the previous `tools.json` after regeneration. Milestone E can be removed wholesale: nothing else imports `pforge-mcp/foundry/`.

## Definition of Done

- [x] All 16 slices complete with gates passing (a later owner amendment is required to skip an approved slice; the D1 effective-date gate can defer Slice 13 without redefining it as complete)
- [x] Every **MUST** traceable to a passing test or gate
- [x] Full pforge-mcp suite green, `server.mjs --check` green, drift checkers green
- [x] Live observation of the hook deny recorded (Slice 1 task 5) or deferred with the reason
- [x] Reviewer Gate passed (zero 🔴 Critical)
- [x] D1, D3, D4 and D8 outcomes recorded (approved 2026-11-21); the D1 amendment is merged into `planning/main` through the Governance process before Slice 13 starts
- [x] Plan status header rewritten to ✅ Complete and `## What actually shipped` appended (Slice 16)
- [x] Every affected slice/handoff used current `Contract Refs`, `Decision Refs`, and `Language Ref` and verified approval evidence

## Post-Mortem (to fill at completion)

- Did the deny fire on the Copilot CLI and on VS Code's Copilot harness, and with which payload shapes?
- How many hooks were being silently dropped before Slice 2 on real consumer projects (any support reports)?
- Did `scope.enforce: strict` catch real drift in the first dogfood runs, and how many `allowExtra` entries did projects need?
- Did Foundry's trace view pick up Plan Forge runs after registration, and what did the evaluations add that Plan Forge's own gates and scorecard did not?
- Local-provider reviewer quality versus cloud models on the same slices.

## Future (explicitly not this phase)

- Run slices in Foundry hosted agents as an optional remote worker: a Python or C# shim image (the official Copilot SDK hosted-agent sample is the starting point) carrying the project's toolchain, called from Node over Entra-authenticated HTTPS, with code moved by git clone and results returned as a branch or patch. Regional data, per-session billing and undocumented cold-start and run-duration limits need a spike first.
- A learning loop, drafted as Phase-64 (`docs/plans/Phase-64-LEARNING-LOOP-PLAN.md`; it needs only this phase's shared `redaction.mjs`): a frozen benchmark of accepted slices, a standalone gate-as-grader interface, a model bake-off, an asset scan, instruction and skill optimization, and an optional training export and adapter (Programmed Training, RL Environments or MAI RFT, once generally available). Persona datasets for the Agent Optimizer are better seeded from the persona's instructions or built from recorded reviews than derived from slice outcomes (A18).
- Swap the default SDK dependency to `@microsoft/copilot-sdk` ^2 (D8 follow-up); remove Local-harness support after 2027-02.
- Plugin-packaged hooks for `strictPluginOnlyCustomization` enterprises; VS Code automations and GitHub Agentic Workflows.
- Prompt and completion capture (PII-safe, opt-in) for Foundry multi-turn evaluation.
- Champion/challenger shadow routing for reviewer roles and a frozen regression benchmark for prompts and agents.
- Microsoft Decision-1.1 as a pluggable complexity classifier; MCP Tasks and `outputSchema`.
- Choose the canonical copy of each duplicated CHANGELOG release block and clean history (D10).

## What actually shipped

Phase-63 completed all 16 slices on
`docs/sync-docs-and-phase-63-plan`. The D1 amendment became effective on
`planning/main` through human-approved PR #462 and merge commit
`5b9fc9b23dba8fe7cd4c477f1efb6f14b7e3926e`.

| Slice | Commit(s) | Outcome |
|---|---|---|
| 1–3 | `c282bb86` | Copilot-contract hook parsing/denial, accepted hook config, update migration, and root `.mcp.json` merge |
| 4 | `8f3513b8` | Fail-closed unknown SDK permission kinds, `tools.deny`, `network.allowed` / `network.enforce`, and permission events |
| 5 | `2a190665` | `scope.enforce: off\|warn\|strict` with `warn` as the unchanged default |
| 6 | `48bf6394` | Opt-in CI/action and ruleset backstop |
| 7 | `1a0ab619`, `6bca16ce` | GenAI OTel attributes, chat/token metrics, parent links, and API-duration correction |
| 8 | `c44b0cab` | Generic bounded `local/<model>` OpenAI-compatible provider |
| 9 | `ec65df8c` | Azure served-model and dated router-fee attribution |
| 10 | `1e27348e` | Bounded per-slice routing decision records |
| 11 | `aad34b85` | Outcome scorecard on `forge_cost_report` and `pforge cost` |
| 12 | `aed6dfe9` | Offline Foundry-ready JSONL export and shared redaction |
| 13 | `cd6742e1` | Optional external-agent registration and advisory evaluation |
| 14 | `9ba87a5f` | MCP annotations and least-privilege recipes |
| 15 | `eaef2b76` | Copilot SDK v2 compatibility seam, migration evidence, unchanged v1 default |
| 16 | final feature-branch commit | Docs sweep, generated references, duplicate-link guards, baselines, reviewer gate, and this retro |

Decision outcomes:

- **D1@r1**: Principle 7 permits optional external-service adapters only under
  explicit configuration, lazy startup, no default egress, and honest
  `Unavailable` behavior. The governed amendment merged before Slice 13.
- **D3@r1**: Unknown SDK permission kinds reject by default. URL and MCP verdicts
  are bounded audit events; the owner-approved policy change is called out in
  the CHANGELOG.
- **D4@r1**: `warn` stays the default, `strict` is opt-in, and no mode
  auto-reverts an operator's files.
- **D8@r1**: The v2 compatibility seam shipped without swapping
  `@github/copilot-sdk`; the package/runtime-size migration remains a separate
  owner-approved change.

Live/manual evidence:

- **Slice 1, before the fix (A16):** Copilot CLI 1.0.98 created the forbidden
  `secret.txt`, ignored the old PreCommit event as unknown, and demonstrated
  the folder-trust and dual-response contract. After the fix, JS, Bash and
  PowerShell golden fixtures all pass. The post-fix live Copilot CLI, VS Code
  Copilot harness, and Claude-family observations were **not performed in this
  workspace** and remain operator-only, non-gating follow-up checks.
- **Slice 13:** Registration/evaluation behavior was exercised against fake
  services, including `Unavailable`, `Skipped`, no-startup-import, timeout,
  redaction and token-canary cases. A live Foundry project check was **not
  performed**; all network commands remain opt-in and advisory.
- **Slice 2:** The existing `windows` hook field was retained because the
  parity/contract tests consume the platform-specific launcher shape; it does
  not introduce a Windows-only path.

Closure evidence:

- Full pforge-mcp suite: **552 test files passed, 11,145 tests passed, 28
  skipped**, excluding only the known `update-guard-cli.test.mjs`; that
  suite still has its single expected shipped-guidance-hash failure (14/15),
  and `pforge-mcp/shipped-guidance-hashes.json` was not regenerated.
- `server.mjs --check`, generated capabilities, generated well-known
  descriptor, manual audit, strict metrics, duplicate-version audit, manual-link
  audit, failability tests, lint, test-smell scan, Boy Scout delta and
  parser/gate re-anchor all passed. The stored and computed `lockHash` remain
  `b12da32a66b320fe383b3686273e00e51978fa7beec0fb6259a714955fc36a54`.
- The final read-only review found **0 Critical** findings. The Slice-16
  repeated-baseline-link warning was fixed with a failing-then-passing
  multiset regression test before closure.
