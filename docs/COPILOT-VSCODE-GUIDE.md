# Using This Framework with GitHub Copilot in VS Code

> **Purpose**: Practical guide for running the Plan Forge Pipeline using GitHub Copilot's Agent Mode in VS Code
> **Audience**: Developers using GitHub Copilot (free, Pro, or Enterprise) in VS Code
> **Last Updated**: 2026-12-09

---

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [How Copilot Reads Your Guardrails](#how-copilot-reads-your-guardrails)
3. [The 3-Session Workflow in Practice](#the-3-session-workflow-in-practice)
4. [Single-Session Pipeline with Nested Subagents](#single-session-pipeline-with-nested-subagents)
5. [Forge-Master — Reasoning Agent](#forge-master--reasoning-agent)
6. [Agent Mode vs Ask Mode vs Edit Mode](#agent-mode-vs-ask-mode-vs-edit-mode)
7. [Managing Context Budget](#managing-context-budget)
8. [Using Memory to Bridge Sessions](#using-memory-to-bridge-sessions)
9. [Referencing Files in Prompts](#referencing-files-in-prompts)
10. [Tips for Better Agent Execution](#tips-for-better-agent-execution)
   - [Prompt Templates, Agent Definitions & Skills](#0-use-prompt-templates-agent-definitions--skills)
11. [Troubleshooting](#troubleshooting)
12. [Using Plan Forge with Copilot Cloud Agent](#using-plan-forge-with-copilot-cloud-agent)
13. [Scheduled Checks with VS Code Automations](#scheduled-checks-with-vs-code-automations)
14. [Following a Run's Worker Sessions](#following-a-runs-worker-sessions)
15. [Plan Forge as an Agent Plugin](#plan-forge-as-an-agent-plugin)

---

## Prerequisites

| Requirement | Minimum |
|-------------|---------|
| **VS Code** | 1.96+ (January 2026 or later) |
| **GitHub Copilot** | Free, Pro, or Enterprise plan |
| **Copilot Chat extension** | Latest version (auto-updates) |
| **Agent Mode** | Enabled (Settings → `github.copilot.chat.agent.enabled`) |
| **Nested subagents** *(optional; the shipped agents do not use it)* | `chat.subagents.allowInvocationsFromSubagents: true` — only matters once an agent can start another, which the shipped pipeline agents cannot (see [Single-Session Pipeline](#single-session-pipeline-with-nested-subagents)); manual handoff works without it |

### Verify Setup

1. Open VS Code
2. Press `Ctrl+Shift+I` (Windows/Linux) or `Cmd+Shift+I` (macOS) to open Copilot Chat
3. At the bottom of the chat panel, confirm you can switch between **Ask**, **Edit**, and **Agent** modes
4. Select **Agent** mode — you should see the tools indicator (terminal, file edit, search)

---

## How Copilot Reads Your Guardrails

### Automatic Instruction Loading

GitHub Copilot reads instruction files **automatically** based on two mechanisms:

#### 1. `.github/copilot-instructions.md` (Always Loaded)

This file is loaded into **every** Copilot Chat session in your workspace. It's your global context — project overview, tech stack, coding standards.

```
.github/copilot-instructions.md  ← Copilot reads this EVERY time
```

#### 2. `.github/instructions/*.instructions.md` (Conditionally Loaded)

These files load **only when you're editing a matching file**, based on the `applyTo` glob pattern in their YAML frontmatter:

```yaml
---
description: Database patterns and conventions
applyTo: '**/*.sql'           # ← Only loads when editing .sql files
priority: HIGH
---
```

**Common `applyTo` patterns:**

| Pattern | When It Loads |
|---------|---------------|
| `'**'` | Every file (use sparingly — eats context budget) |
| `'**/*.cs'` | Any C# file |
| `'**/*.ts'` | Any TypeScript file |
| `'**/*.py'` | Any Python file |
| `'**/*.razor'` | Any Blazor Razor file |
| `'docs/plans/**'` | Any file under docs/plans/ |
| `'**/Controllers/**'` | Files in any Controllers directory |
| `'docker-compose*.yml'` | Docker Compose files |

#### What This Means for Plan Hardening

The `ai-plan-hardening-runbook.instructions.md` file has `applyTo: 'docs/plans/**'`, so Copilot automatically loads the runbook quick-reference whenever you're editing plan files. The `architecture-principles.instructions.md` has `applyTo: '**'`, so it's always active.

### Load Order

```
1. .github/copilot-instructions.md       ← Always loaded first
2. .github/instructions/*.instructions.md ← Loaded if applyTo matches current file
   • architecture-principles (applyTo: **)  — always active, includes Temper Guards
   • context-fuel (applyTo: **)             — agent context management guidance
   • domain-specific (applyTo: *.cs, etc.)  — loaded per file type
3. Your prompt                            ← Your message in chat
4. Attached files                         ← Files you explicitly reference
```

> **Tip**: Keep `copilot-instructions.md` concise. Long files consume your context window and leave less room for code. The `context-fuel.instructions.md` file helps agents manage this budget.

### MCP, Hook, and Permission Contract

Setup is additive across the Copilot clients:

- `.vscode/mcp.json` and `.claude/mcp.json` keep their existing server
  entries.
- root `.mcp.json` receives the same Plan Forge stdio server for portable
  Copilot clients.
- `.github/hooks/plan-forge.json` is a version-1 hook contract for
  `SessionStart`, `PreToolUse`, `PostToolUse`, and `Stop`.
- the ordered commit chain lives in
  `.github/hooks/plan-forge/precommit.json`; older
  `plan-forge.json#hooks.preCommit` content remains readable for two minor
  releases and emits a migration warning.

Repository hooks in Copilot CLI prompt mode require a trusted folder.
`--allow-all` does not replace folder trust, and Plan Forge does not silently
pass `--trust-folder`. If the host skips a repository hook, the SDK permission
handler, plan frontmatter, scope policy, and validation gates still enforce
their own boundaries.

MCP tools now carry conservative read-only, destructive, open-world, and
idempotency annotations. Treat them as client hints, not authorization. For a
least-privilege profile, use a root `.mcp.json` tool allowlist, Copilot CLI
`--available-tools` / `--deny-tool`, or managed approval rules. See
[GitHub rulesets and least-privilege MCP](integrations/github-rulesets.html).

---

## The 3-Session Workflow in Practice

The pipeline uses **4 sessions** to prevent context bleed. Here's exactly how to do that in VS Code:

### Session 1: Specify & Plan Hardening

1. **Open a new chat**: `Ctrl+Shift+I` → click the `+` (new conversation) button
2. **Select Agent mode** (bottom of chat panel)
3. **Attach** `.github/prompts/step0-specify-feature.prompt.md` to define the feature (or skip if requirements are clear)
4. **Attach** `.github/prompts/step1-preflight-check.prompt.md` (Step 1 — Pre-flight)
5. Wait for results
6. **Attach** `.github/prompts/step2-harden-plan.prompt.md` (Step 2) in the same session
7. Review the hardened plan output
8. **Save context to memory** (see [Using Memory](#using-memory-to-bridge-sessions) below)

> **Agent alternative**: Select the **Specifier** agent, describe your feature, then click **"Start Plan Hardening →"** when the spec is done. The Plan Hardener handles Steps 1–2 automatically.

### Session 2: Execution

**Automatic execution** (recommended):
```bash
# Full Auto — gh copilot CLI executes all slices
pforge run-plan docs/plans/Phase-1-YOUR-PLAN.md

# Assisted — you code in VS Code, orchestrator validates gates
pforge run-plan --assisted docs/plans/Phase-1-YOUR-PLAN.md

# Estimate cost without executing
pforge run-plan --estimate docs/plans/Phase-1-YOUR-PLAN.md
```
Monitor at `localhost:3100/dashboard` for live slice progress, cost tracking, and session replay.

**Manual execution** (step-by-step in Copilot Chat):
1. **Start a NEW chat session**: Click `+` again (critical — don't reuse Session 1)
2. **Select Agent mode**
3. **Attach** `.github/prompts/step3-execute-slice.prompt.md` (Step 3)
4. Let the agent work slice-by-slice
5. After all slices pass, **attach** `.github/prompts/step4-completeness-sweep.prompt.md` (Step 4)
6. Review and commit

> **Agent alternative**: Click **"Start Execution →"** from the Plan Hardener handoff. The Executor handles Steps 3–4 with built-in skill awareness.

### Session 3: Review & Audit

1. **Start a NEW chat session**: Click `+` again
2. **Select Agent mode** (or Ask mode for enforced read-only)
3. **Attach** `.github/prompts/step5-review-gate.prompt.md` (Step 5)
4. The reviewer audits without modifying files
5. If critical findings: start a new Session 2 to fix

> **Agent alternative**: Click **"Run Review Gate →"** from the Executor handoff. If it passes, click **"Ship It →"**. If LOCKOUT, click **"Fix Issues →"** to return to the Executor.

### Session 4: Ship

1. **Start a NEW chat session** (or continue if context allows)
2. **Attach** `.github/prompts/step6-ship.prompt.md` (Step 6)
3. The agent commits, updates the roadmap, captures postmortem, and optionally pushes

> **Agent alternative**: Click **"Ship It →"** from the Reviewer Gate. The Shipper agent handles everything automatically.

### Why Separate Sessions Matter

| Problem | Single Session | Separate Sessions |
|---------|---------------|-------------------|
| **Context bleed** | Agent remembers its own shortcuts | Fresh perspective |
| **Self-audit bias** | "I wrote it, looks right" | Independent judgment |
| **Context exhaustion** | Runs out of context budget | Full budget per session |
| **Drift accumulation** | Small drifts compound unseen | Each session re-grounds |
| **Forgotten cleanup** | Manual commit/roadmap steps | Shipper agent automates |

---

## Single-Session Pipeline with Nested Subagents

> **Status: designed, not run.** The pipeline agents are written to start each other as nested subagents, but the agent files Plan Forge ships give them no tool that starts an agent, so this chain has not been run from them. Move between agents with the [handoff buttons](#fallback-manual-handoff), or start each session yourself as [the workflow above](#the-3-session-workflow-in-practice) describes. What follows is the design, kept for when the agents are given that tool ([#455](https://github.com/srnichols/plan-forge/issues/455)).

> **VS Code requirement**: `chat.subagents.allowInvocationsFromSubagents: true` (see [Prerequisites](#prerequisites))

The pipeline agents are written so that they could run end-to-end in a **single session** by invoking each other as nested subagents. That would collapse what are otherwise 4 separate sessions into one continuous run, with no manual handoff clicks.

### Why It Does Not Run Today

Each pipeline agent lists `agents` in its `tools:`, and `agents` is not a tool name. Measured with Copilot CLI 1.0.106 on 2026-11-03: an agent that lists `agents` gets no tool that starts another agent, and one that lists `agent` gets `task`, `read_agent`, `write_agent` and `list_agents`. In VS Code 1.144.1, read from its source and not run, `agents` is a separate frontmatter attribute, an unknown tool name is ignored with a hint, and the tool that starts a subagent is named `agent`. The `tools:` lists are left as they are: whether to change them is a design decision ([#455](https://github.com/srnichols/plan-forge/issues/455)).

### How It Works

Each agent is written to invoke the next after completing its phase:

```
Single session:
  Specifier ──subagent──► Plan Hardener ──subagent──► Executor
                                                          │
                                            ──subagent──► Reviewer Gate
                                                          │
                                              ──subagent──► Shipper
```

The plan file path would be passed from agent to agent, so context would flow without any copy-pasting.

### Enable Nested Subagents

Add this to `.vscode/settings.json` (already included in `templates/vscode-settings.json.template`):

```json
"chat.subagents.allowInvocationsFromSubagents": true
```

Without this setting, agents still display **handoff buttons** at the end of each phase — context carries over automatically when you click them. Setting it does not make the shipped agents start each other (see [Why It Does Not Run Today](#why-it-does-not-run-today)).

### Starting a Single-Session Pipeline Run

This is the run the design describes. It does not start from the shipped agent files (see the status above), so read the steps as what you would see once the agents can start each other.

1. Open Copilot Chat (`Ctrl+Shift+I`)
2. Confirm `chat.subagents.allowInvocationsFromSubagents: true` is in `.vscode/settings.json`
3. Select **Agent** mode
4. Select the **Specifier** agent from the agent picker
5. Describe your feature — the Specifier interviews you, creates the plan file, then would invoke Plan Hardener
6. Each subsequent agent would complete its phase and start the next, with no input from you

You could type at any point to pause and redirect before the next subagent invocation.

### Recursion Safety — Termination Guards

Each pipeline agent has built-in **termination guards** to prevent runaway subagent loops:

| Agent | Invokes | Guard |
|-------|---------|-------|
| **Specifier** | Plan Hardener (once) | Stops if `[NEEDS CLARIFICATION]` markers remain |
| **Plan Hardener** | Executor (once) | Stops if TBD entries are unresolved |
| **Executor** | Reviewer Gate (once) | Stops if any validation gate fails |
| **Reviewer Gate** | Shipper (PASS) or Executor (FAIL, **max 2×**) | After 2 LOCKOUT→fix cycles, requires human intervention |
| **Shipper** | — *(terminal)* | Never invokes another pipeline agent |

The LOCKOUT guard is the most critical: the Reviewer Gate → Executor → Reviewer Gate loop runs at most **2 fix cycles** before stopping and asking for human input.

### Fallback: Manual Handoff

As shipped, the pipeline moves from agent to agent with manual handoff buttons, whether or not `chat.subagents.allowInvocationsFromSubagents` is set. They are the clickable buttons that appear at the end of each agent's response:

| Handoff button | From → To |
|----------------|-----------|
| **Start Plan Hardening →** | Specifier → Plan Hardener |
| **Start Execution →** | Plan Hardener → Executor |
| **Run Review Gate →** | Executor → Reviewer Gate |
| **Ship It →** | Reviewer Gate → Shipper |
| **Fix Issues →** | Reviewer Gate → Executor (on LOCKOUT) |

Manual handoff carries the same context — you click the button, where the designed chain would have the agent invoke the next one.

---

## Forge-Master — Reasoning Agent

Forge-Master (`forge_master_ask`) is a guardrailed reasoning agent that sits on top of Plan Forge's MCP tools. Instead of manually chaining `forge_plan_status` → `forge_cost_report` → `forge_bug_list`, you describe what you need in plain language and Forge-Master orchestrates the calls for you.

### When to Use It

| Scenario | Example Prompt |
|----------|---------------|
| **Troubleshooting** | *"Why did Phase-27 Slice 4 fail?"* |
| **Operational Q&A** | *"Which of my last 5 runs had the worst failure rate?"* |
| **Ideation → Crucible** | *"I want to add multi-tenant billing to my pipeline"* — Forge-Master submits a Crucible smelt and walks the interview |
| **Status overview** | *"Give me a health summary of the last week"* |

### When NOT to Use It

Forge-Master is **read-only**. It cannot edit files, generate code, or run builds. For those tasks, use Agent mode directly.

### Example in Copilot Chat

```
@workspace Use forge_master_ask to answer: "Why is my drift score dropping?"
```

Forge-Master will call `forge_drift_report`, `forge_health_trend`, and `brain_recall` behind the scenes, then return a synthesized answer with the tool calls it made and the cost incurred.

### Reasoning Depth

Forge-Master ships with three reasoning tiers you can set from the dashboard dial or via `.forge/forge-master-prefs.json`:

- **Fast** (default) — Uses a lightweight model. Best for intent classification, tool routing, quick status lookups, and any turn where speed matters more than depth. Adequate for 95% of advisory queries.
- **Balanced** — Steps up to a mid-tier model. Best for multi-hop reasoning that spans several tool calls (e.g., correlating a run failure with a prior bug), or when Fast consistently misses nuance in your queries.
- **Deep** — Uses the strongest available model. Best for principle judgment ("is this a vibe-coding violation?"), tempering ambiguity, and meta-bug triage where a wrong call has downstream consequences. Slower and more expensive per turn.

Auto-escalation is on by default: turns classified into the `tempering`, `principle-judgment`, or `meta-bug-triage` lanes automatically bump one tier (Fast → Balanced, Balanced → Deep) regardless of your dial position. To opt out, set `forgeMaster.autoEscalate = false` in `.forge.json`. If the selected tier returns a rate-limit error, Forge-Master falls back one tier for that turn and logs the fallback in the turn trace — no turn is ever dropped.

### Forge-Master Observer (v3.8+)

The Observer is an optional background companion that monitors your Plan Forge hub in real time. It subscribes to the WebSocket event stream, batches events into 60-second windows, and narrates notable patterns in plain prose — think of it as a pair programmer watching your pipeline and calling out anything worth your attention.

**Observer is mute-by-default.** To enable, open the dashboard **Settings → Forge-Master** tab and toggle **cfg-observer-enabled** on — the page validates budget caps and `everyNRuns` server-side, so you don't need to touch `.forge.json` directly. Cross-reference: [`docs/manual/dashboard-settings.html#settings-forgemaster`](manual/dashboard-settings.html#settings-forgemaster).

Alternatively, edit `.forge.json` directly:

```json
// .forge.json
{
  "forgeMaster": {
    "observer": {
      "enabled": true,
      "maxUsdPerDay": 0.10,
      "maxNarrationsPerHour": 6
    }
  }
}
```

Then start the daemon:

```bash
pforge master observe --start --detach
pforge master observe --status
pforge master observe --stop
```

Or use the MCP tool from Copilot chat:

```
@workspace Use forge_master_observe with action "start"
```

The observer writes narrations to the dashboard Observer tab and logs them to the hub. It will never call write tools or modify project files. Budget state persists in `.forge/forge-master-observer-state.json`; the daily cap resets at UTC midnight.

---

## Agent Mode vs Ask Mode vs Edit Mode

Use the right mode for each step:

| Mode | What It Does | When to Use |
|------|-------------|-------------|
| **Agent** | Reads files, runs terminal commands, edits files, searches codebase | **Execution** (Step 3), **Sweep** (Step 4) |
| **Ask** | Answers questions, analyzes code (read-only) | **Review** (Step 5), **Pre-flight** (Step 1) |
| **Edit** | Modifies a specific file inline | Quick fixes flagged by reviewer |

### Mode Selection by Pipeline Step

| Step | Recommended Mode | Why |
|------|-----------------|-----|
| Step 1: Pre-flight | **Agent** | Needs to run git commands and check files |
| Step 2: Harden | **Agent** | Needs to read plan + guardrails, write output |
| Step 3: Execute | **Agent** | Needs full tool access (edit, terminal, search) |
| Step 4: Sweep | **Agent** | Needs to search and edit files |
| Step 5: Review | **Ask** or **Agent** | Read-only audit (Ask prevents accidental edits) |

> **Pro Tip**: For the Reviewer Gate (Step 5), using **Ask mode** physically prevents the agent from modifying files, enforcing the read-only audit requirement.

---

## Managing Context Budget

> **Tool budget**: VS Code sends at most 128 tools per chat request across all MCP servers. Plan Forge lists its 22 `core` tools by default; the agent calls `forge_tool_profile` to load `bugs`, `liveguard`, `tempering`, `crucible`, `memory`, `code-intel`, `team` or `full` when it needs them. Set `toolProfiles` in `.forge.json` to list more from the start.

Copilot has a finite context window. Large projects can exhaust it quickly. Strategies:

### Keep Instruction Files Focused

```yaml
# ❌ BAD: One huge file that loads everywhere
---
applyTo: '**'
---
# 500 lines of everything...

# ✅ GOOD: Targeted files that load only when needed
---
applyTo: '**/*.sql'
---
# 80 lines of database-specific rules
```

### Use `@workspace` Sparingly

The `@workspace` reference indexes your entire workspace. Use it when you need broad search:

```
@workspace where is the user authentication handled?
```

But for execution slices, reference specific files instead:

```
Read docs/plans/Phase-5-NOTIFICATIONS-PLAN.md and .github/instructions/testing.instructions.md
then execute Slice 3.
```

### Split Large Phases

If a phase has 10+ slices, the agent may run out of context before finishing. Plan for session breaks:

```
Slice 1-5:  Execute in Session 2a
Slice 6-10: Execute in Session 2b (new chat, resume from Slice 6)
```

When resuming, tell the agent:
```
Slices 1-5 are complete and committed. Resume from Slice 6 of
docs/plans/Phase-5-NOTIFICATIONS-PLAN.md.
Load the Scope Contract and Stop Conditions before starting.
```

---

## Using Memory to Bridge Sessions

Copilot's memory system lets you persist context between sessions. This is valuable for the 3-session pipeline.

### Memory Layers

Plan Forge works with three distinct memory systems. Understanding the difference helps you choose the right tool for each need:

| Layer | What It Is | Scope | Managed By | Best For |
|-------|-----------|-------|------------|---------|
| **Copilot Memory** | Built-in `/memories/` note storage | User / Session / Repo | Copilot Chat natively | Personal patterns, general insights, ad-hoc notes |
| **Plan Forge Session Bridge** | Structured `/memories/repo/current-phase.md` + `lessons-learned.md` | Repository | You (via pipeline prompts) | Carrying Session 1 → 2 → 3 state through the hardening pipeline |
| **OpenBrain** | Semantic vector memory via MCP `search_thoughts` / `capture_thought` | Global (workspace-agnostic) | OpenBrain MCP server | Auto-injecting relevant prior decisions before each slice begins |

**v2.95.0 memory subsystem additions** — new MCP tools available in Copilot Chat:

| Tool | Purpose |
|------|---------|
| `forge_hallmark_show` | Show Hallmark provenance envelope for a thought |
| `forge_hallmark_verify` | Audit provenance coverage across recent L3 writes |
| `forge_anvil_stat` | Anvil cache statistics — hit rate, entry count, DLQ depth |
| `forge_anvil_clear` | Clear the Anvil Δ-only cache |
| `forge_anvil_rebuild` | Rebuild the cache from current L2 state |
| `forge_anvil_get` | Get a cached entry by content hash |
| `forge_anvil_invalidate` | Invalidate a specific cache entry |
| `forge_anvil_warm` | Pre-warm cache for a file or directory |
| `forge_anvil_dlq_list` | List Slag-Heap DLQ entries (failed L3 writes) |
| `forge_anvil_dlq_drain` | Replay DLQ entries against OpenBrain |
| `forge_lattice_index` | Build/update the structural code index |
| `forge_lattice_query` | Query callers, callees, cross-references for a symbol |
| `forge_lattice_callers` | List all callers of a symbol |
| `forge_lattice_blast` | Compute blast radius for a file or symbol |
| `forge_lattice_stat` | Lattice index statistics — symbols, coverage, last indexed |

**When to use each:**
- Use **Copilot Memory** for free-form notes that don't fit the pipeline structure.
- Use the **Plan Forge Session Bridge** files to hand off structured phase state between sessions — the pipeline prompts tell you exactly what to write.
- Use **OpenBrain** when you want the agent to automatically surface relevant past decisions without any manual prompt — it hooks into `forge_run_plan` automatically.
- Use **`forge_anvil_stat`** when you suspect duplicate writes or want to check DLQ health.
- Use **`forge_lattice_blast`** before a large refactor to understand impact before the first slice runs.
- Use **`forge_hallmark_verify`** to confirm provenance coverage after connecting a new OpenBrain instance.

### Memory Scopes

| Scope | Path | Persists | Use For |
|-------|------|----------|---------|
| **User** | `/memories/` | Across all workspaces | Personal patterns, general insights |
| **Session** | `/memories/session/` | Current conversation only | Slice progress, in-flight notes |
| **Repository** | `/memories/repo/` | This workspace | Phase outcomes, codebase conventions |

### Bridging Session 1 → Session 2

After hardening (Session 1), save key context to repo memory:

```
Save to /memories/repo/current-phase.md:
- Phase name and plan file path
- Key decisions resolved during hardening
- Any warnings or risks identified
- Which slices are parallel-safe vs sequential
```

Then in Session 2, the agent can read this memory to orient itself without re-processing.

### Bridging Session 2 → Session 3

After execution (Session 2), update the memory:

```
Update /memories/repo/current-phase.md with:
- Which slices completed successfully
- Any amendments made during execution
- Files created or modified (summary)
- Completeness sweep results
```

The Session 3 reviewer can then read this for context on what was done.

### Post-Phase Cleanup

After the phase is fully complete and committed, clean up:

```
Delete /memories/repo/current-phase.md — phase is done.
Update /memories/repo/ with any new patterns discovered — one topic per file, named by subject.
```

---

## Referencing Files in Prompts

### Explicit File References

When pasting prompts, reference files explicitly so the agent loads them:

```
Read these files first:
1. docs/plans/AI-Plan-Hardening-Runbook.md
2. docs/plans/Phase-5-NOTIFICATIONS-PLAN.md
3. .github/copilot-instructions.md
4. .github/instructions/testing.instructions.md
```

### Using `#file` References

In Copilot Chat, you can reference files directly with `#file`:

```
#file:docs/plans/Phase-5-NOTIFICATIONS-PLAN.md
Execute Slice 3 from this plan.
```

### Using `@workspace` for Discovery

```
@workspace find all files related to user notifications
```

### Attaching Files via UI

You can also click the **paperclip icon** in the chat input to attach files manually. This is useful for plans that aren't in the standard location.

---

## Tips for Better Agent Execution

### 0. Use Prompt Templates, Agent Definitions & Skills

This framework ships three categories of agentic files beyond instruction files. Each serves a distinct role in AI-assisted development:

#### Prompt Templates (`.github/prompts/`)

Pre-built scaffolding recipes that agents use to generate consistent code. Each prompt defines the full checklist an agent follows when creating a new entity, service, controller, test, or worker.

**How to use in Copilot Chat**:
```
#file:.github/prompts/new-entity.prompt.md
Create a Product entity with name, price, and category fields.
```

Or use the VS Code **prompt picker** — open the Command Palette (`Ctrl+Shift+P`) → "GitHub Copilot: Use Prompt" → select a prompt template.

**Available prompts** (15 per app preset):
| Template | When to Use |
|----------|-------------|
| `bug-fix-tdd.prompt.md` | Fixing a bug using Red-Green-Refactor |
| `new-config.prompt.md` | Creating typed configuration with validation |
| `new-controller.prompt.md` | Adding a REST API endpoint |
| `new-dockerfile.prompt.md` | Creating a multi-stage Dockerfile |
| `new-dto.prompt.md` | Defining request/response DTOs with validation |
| `new-entity.prompt.md` | Adding a new database-backed entity end-to-end |
| `new-error-types.prompt.md` | Defining custom exception hierarchy |
| `new-event-handler.prompt.md` | Creating an event/message handler with retry |
| `new-graphql-resolver.prompt.md` | Adding a GraphQL resolver with DataLoader |
| `new-middleware.prompt.md` | Adding request pipeline middleware |
| `new-repository.prompt.md` | Creating a data access layer |
| `new-service.prompt.md` | Creating a business logic service with DI |
| `new-test.prompt.md` | Writing unit or integration tests |
| `new-worker.prompt.md` | Adding a background job or scheduled task |
| `project-principles.prompt.md` | Defining non-negotiable project principles and forbidden patterns |

#### Agent Definitions (`.github/agents/`)

Specialized reviewer and executor roles that agents can adopt. Each agent definition includes a persona, checklist, tool access rules, and output format. They're designed for focused audits — agents can **read and search** but not edit files.

**How to invoke an agent** — three ways:

1. **Agent picker** (recommended for beginners): Click the agent dropdown at the top of the Chat view → select an agent by name (e.g., "Security Reviewer"). The agent's instructions and tool restrictions load automatically.

2. **File reference**: Reference the agent file in your prompt:
   ```
   #file:.github/agents/security-reviewer.agent.md
   Review the authentication flow in src/auth/ for OWASP Top 10 vulnerabilities.
   ```

3. **Pipeline handoff**: When using pipeline agents (Specifier → Plan Hardener → Executor → Reviewer Gate → Shipper), click the handoff button that appears after each agent completes. Context carries over automatically.

**Available agents** (6 stack-specific + 7 cross-stack + 5 pipeline):
| Agent | When to Use |
|-------|-------------|
| `architecture-reviewer.agent.md` | Before merging — audit layer separation and patterns |
| `security-reviewer.agent.md` | Before deploy — check for injection, auth gaps, secrets |
| `database-reviewer.agent.md` | After schema changes — verify SQL safety, N+1, naming |
| `performance-analyzer.agent.md` | After features — find hot paths, allocation issues |
| `test-runner.agent.md` | After changes — run tests and diagnose failures |
| `deploy-helper.agent.md` | Release time — build, push, migrate, verify |
| `api-contract-reviewer.agent.md` | API changes — versioning, backward compatibility, OpenAPI |
| `accessibility-reviewer.agent.md` | UI changes — WCAG 2.2, ARIA, keyboard nav, contrast |
| `multi-tenancy-reviewer.agent.md` | Data access — tenant isolation, RLS, cache separation |
| `cicd-reviewer.agent.md` | Pipeline changes — promotion, secrets, rollback safety |
| `observability-reviewer.agent.md` | After features — logging, tracing, metrics, health checks |
| `dependency-reviewer.agent.md` | Before merge/release — CVEs, outdated packages, license conflicts |
| `compliance-reviewer.agent.md` | Data features — GDPR, CCPA, SOC2, PII handling, audit logging |
| `specifier.agent.md` | Step 0 — interviews user to define what & why (pipeline) |
| `plan-hardener.agent.md` | Step 2 — hardens plans into execution contracts (pipeline) |
| `executor.agent.md` | Step 3 — executes slices with validation gates (pipeline) |
| `reviewer-gate.agent.md` | Step 5 — read-only audit for drift and violations (pipeline) |
| `shipper.agent.md` | Post-review — commits, updates roadmap, captures postmortem (pipeline) |

#### Skills (`.github/skills/{name}/SKILL.md`)

Multi-step executable procedures that chain together tool calls. Each skill file defines a step-by-step workflow with validation gates between steps.

**How to use in Copilot Chat** — two ways:

1. **Slash command** (recommended): Type `/` in the chat input and select the skill:
   ```
   /database-migration add an "orders" table with the columns described in the plan
   /staging-deploy the API service
   /test-sweep
   ```

2. **File reference**: Reference the skill file directly:
   ```
   #file:.github/skills/database-migration/SKILL.md
   Create a migration to add an "orders" table.
   ```

**Available skills** (varies by preset):
| Skill | Slash Command | When to Use |
|-------|--------------|-------------|
| `database-migration/` | `/database-migration` | Creating, validating, and deploying schema changes |
| `staging-deploy/` | `/staging-deploy` | Full deployment pipeline from build to verification |
| `test-sweep/` | `/test-sweep` | Running all test suites with aggregated reporting |
| `dependency-audit/` | `/dependency-audit` | Scan for vulnerable, outdated, or license-conflicting packages |
| `code-review/` | `/code-review` | Comprehensive review: architecture, security, testing, patterns |
| `release-notes/` | `/release-notes` | Generate release notes from git history and CHANGELOG |
| `api-doc-gen/` | `/api-doc-gen` | Generate or update OpenAPI spec, validate consistency |
| `onboarding/` | `/onboarding` | Walk a new developer through setup, architecture, and first task |
| `health-check/` | `/health-check` | Forge diagnostic — environment, setup, completeness |
| `forge-execute/` | `/forge-execute` | Guided plan execution with cost estimate |
| `audit-loop/` | `/audit-loop` | Run audit drain loop — discover bugs from a running system via content-audit scanning and triage |
| `infra-deploy/` *(azure-iac)* | `/infra-deploy` | Pre-flight → what-if/plan → deploy → verify for Bicep/Terraform/azd |
| `infra-test/` *(azure-iac)* | `/infra-test` | PSScriptAnalyzer → Bicep lint → Pester → Terraform validate |
| `azure-sweep/` *(azure-iac)* | `/azure-sweep` | 8-layer governance sweep: WAF, CAF, Landing Zone, Policy, Org Rules, Resource Graph, Telemetry, Remediation |

**Auto-invocation**: Skills can also load automatically without typing `/`. When you ask "help me test the login page", Copilot reads each skill's `description` field and loads the best match (e.g., `test-sweep`). You don't need to know the slash command name — just describe what you want.

**Quorum mode**: The `/code-review` skill supports `--quorum` for multi-model code review. When invoked with `--quorum`, it dispatches analysis to multiple AI models independently and synthesizes findings:
```
/code-review --quorum
```

#### Multi-Model Analysis Tools

Two MCP tools provide multi-model consensus analysis:

1. **`forge_analyze`** — consistency scoring with optional quorum mode:
   ```
   Use forge_analyze with quorum=true to get multi-model consensus on this plan
   ```

2. **`forge_diagnose`** — multi-model bug investigation:
   ```
   Use forge_diagnose on src/services/billing.ts to investigate the race condition
   ```

Both tools dispatch to multiple models (including Copilot-served Grok 4.6/4.7 or direct xAI Grok when configured), then synthesize findings into a single report with confidence levels.

**Setting up Grok**: `grok-4.7` and `grok-4.6` route through the Copilot CLI in VS Code Copilot by default and are billed as Copilot AI credits. Set `XAI_API_KEY` before starting VS Code only when you want direct xAI routing or legacy Grok IDs such as `grok-4.5` / `grok-4.20-*`. Get direct API keys at [console.x.ai](https://console.x.ai/).

#### AI Agent Discoverability

All three file types follow consistent naming conventions for discoverability:
- **Prompts**: `*.prompt.md` in `.github/prompts/`
- **Agents**: `*.agent.md` in `.github/agents/`
- **Skills**: `SKILL.md` in `.github/skills/{name}/`

AI agents can discover available capabilities by listing these directories. The `copilot-instructions.md` file at the repo root catalogs all available prompts, agents, and skills with descriptions.

#### Lifecycle Hooks (`.github/hooks/`)

Plan Forge includes lifecycle hooks that run automatically during agent sessions — no manual activation needed.

| Hook | Effect |
|------|--------|
| **SessionStart** | Auto-injects Project Principles, current phase, and Plan Forge version into every session's context |
| **PreToolUse** | Reads the active plan's Forbidden Actions and blocks file edits to forbidden paths before they happen |
| **PostToolUse** | Auto-formats edited files with the project's formatter, then warns on TODO/FIXME/stub markers |
| **Stop** | Warns when session ends if code was modified but no test run was detected — reminds to use `/test-sweep` |

**Customizing session hooks**: Edit `.github/hooks/plan-forge.json` or `.github/hooks/scripts/` to change Copilot session behavior. Commit-time ordering is owned separately by `.github/hooks/plan-forge/precommit.json`. Use `/create-hook` in chat to generate a new session hook with AI assistance.

**Disabling hooks**: Remove or rename `.github/hooks/plan-forge.json` to disable Plan Forge's Copilot session hooks. LiveGuard hooks are configured in `.forge.json`; the PreCommit chain remains an independent plan-execution guard.

**How hooks launch**: every entry names its interpreter explicitly — `bash .github/hooks/scripts/<hook>.sh` as the default `command`, and `powershell -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File .github/hooks/scripts/<hook>.ps1` under both `windows` (VS Code Local harness) and `powershell` (Copilot CLI / SDK hosts). Don't point a hook at a bare script path: a Windows host that falls back to `command` hands it to the file association, which can open the script in the editor instead of running it and steal focus from chat. PowerShell hook scripts read their payload into `$hookInput`, never the automatic `$input` variable.

**Which plan the forbidden-path hook enforces**: the PreToolUse hook applies the Forbidden Actions of the plan named in `.forge/active-plan` (a repo-relative path), if that file exists. Otherwise it uses the only `docs/plans/*-PLAN.md` whose status line starts with In Progress, or, when none is in progress, the only one starting with HARDENED or Ready for execution. When several plans qualify, the hook enforces nothing; write `.forge/active-plan` to choose one. Hints are matched against repo-relative paths. Only single-word backticked hints count, `*` is the only wildcard, and a bare word such as `migrations` matches a whole path segment.

#### VS Code Checkpoints

VS Code automatically creates checkpoints (snapshots) during Copilot Agent sessions. Use them for quick rollback without Git:

1. Look for checkpoint markers between messages in the Chat view
2. Click a checkpoint to preview the state
3. Click **Restore** to roll back all files to that snapshot

> **Tip**: Checkpoints are great for undoing a failed slice mid-session. For permanent rollback across sessions, use the Git options in the [Rollback Protocol](plans/AI-Plan-Hardening-Runbook.md#rollback-protocol).

### 1. Front-Load Context

Put the most important information first in your prompt. The agent pays more attention to the beginning:

```
# GOOD — context first, then action
Read the Scope Contract in Phase-5-PLAN.md. The forbidden actions are:
- Do not modify auth/ directory
- Do not add new npm packages

Now execute Slice 3.
```

### 2. One Slice at a Time

Don't ask the agent to "execute all slices." Walk it through one at a time:

```
Execute Slice 1 from Phase-5-PLAN.md.
After validation passes, I'll tell you to proceed to Slice 2.
```

### 3. Validate Before Proceeding

After each slice, explicitly check:

```
Before moving to the next slice:
1. Run the build command
2. Run the tests
3. Confirm no forbidden files were touched
4. Show me the re-anchor checklist
```

### 4. Use Terminal Verification

Agent Mode can run terminal commands. Leverage this for validation gates:

```
Run `npm test` and show me the results.
If all pass, commit with: git commit -m "phase-5/slice-3: notification service"
```

### 5. Interrupt on Drift

If you see the agent expanding scope, stop it immediately:

```
STOP. You're adding error retry logic that isn't in the Scope Contract.
Re-read the Scope Contract and Forbidden Actions, then continue with
only what Slice 3 requires.
```

---

## Troubleshooting

### "Forge run failed — where do I start?"

Use the `/forge-troubleshoot` skill to diagnose the failure:

1. Type `/forge-troubleshoot` in Copilot Chat (Agent mode)
2. Optionally describe the symptom: `/forge-troubleshoot slice 3 failed gate error`
3. The skill will:
   - Run `forge_smith` to check environment health
   - Run `forge_validate` to verify setup files
   - Run `forge_plan_status` to retrieve the last run report
   - Run `forge_sweep` to detect stubs/TODOs blocking gate passage
   - Identify the root cause and provide specific fix steps
4. After fixing, resume with: `forge_run_plan resumeFrom: <failed-slice-number>`

**Common root causes and fixes:**

| Symptom | Likely Cause | Fix |
|---------|-------------|-----|
| Gate error: build failed | Stub or TODO in production code | Fill in the stub, then resume |
| Gate error: test failed | Missing implementation or broken import | Fix the failing test, then resume |
| CLI worker not found | `gh copilot` / `claude` / `codex` CLI not installed | Install CLI or switch to `mode: 'assisted'` |
| MCP tools missing | `pforge-mcp/` dependencies not installed | Run `cd pforge-mcp && npm install` |
| MCP tools missing, but deps are installed and `.vscode/mcp.json` is correct | An enterprise MCP allowlist is blocking the server | See [No `forge_*` tools in an enterprise tenant](#no-forge_-tools-in-an-enterprise-tenant) |
| Cost overrun warning | Model too expensive for slice count | Switch to a cheaper model in `.forge.json` |
| Slice stalled, no output | Run hung | Use `forge_abort`, then `resumeFrom` the stalled slice |

### No `forge_*` tools in an enterprise tenant

Enterprise owners can restrict which MCP servers Copilot may run, using the
`allowedMcpServers` / `deniedMcpServers` keys in `copilot/managed-settings.json`
(committed to the source organisation's `.github-private` repository). This is
enforced on VS Code, the Copilot CLI, and the Copilot app.

Two properties make this hard to self-diagnose. The policy **fails closed** — a
malformed or unverifiable configuration blocks rather than allows — and the
settings live in a GitHub repository, not on your machine, so there is nothing
local to inspect. The symptom is simply that setup completed, `.vscode/mcp.json`
looks correct, and no `forge_*` tools appear.

Plan Forge registers local **stdio** servers, which are matched by `serverCommand`
on **exact command and arguments**. Give your enterprise owner these entries:

```jsonc
{
  "allowedMcpServers": [
    // Plan Forge MCP server (100+ forge_* tools)
    { "serverCommand": { "command": "node", "args": ["pforge-mcp/server.mjs"] } },
    // Forge-Master Studio — only if pforge-master/ is installed
    { "serverCommand": { "command": "node", "args": ["pforge-master/server.mjs"] } }
  ]
}
```

If you also use OpenBrain (L3 memory), it is a **remote SSE** server and is
matched by `serverUrl`, which supports `*` wildcards — supply whatever host your
`OPENBRAIN_URL` points at.

`serverName` matchers also exist, but treat them as a convenience only: users can
rename a server, so a name is not a security control.

To confirm the local half of the wiring is correct before escalating, run
`pforge github status` — it reports whether `.vscode/mcp.json` registers the
Plan-Forge entry. It cannot see the enterprise policy.

### "Instruction file is not being applied"

1. Verify the file is in `.github/instructions/` (exact path)
2. Check the `applyTo` pattern matches the file you're editing
3. Confirm the file has valid YAML frontmatter (the `---` delimiters)
4. Restart VS Code if you just created the file

### "Agent runs out of context mid-execution"

1. Commit the completed work
2. Open a new chat session
3. Tell it which slices are done and which to resume from
4. Reference only the files needed for the current slice

### "Agent keeps expanding scope"

1. Stop the agent immediately
2. Re-paste the Scope Contract and Forbidden Actions
3. Ask it to re-read the Stop Conditions
4. Resume from the current slice

### "Review session is modifying files"

1. Switch to **Ask mode** instead of Agent mode for reviews
2. Ask mode physically cannot edit files
3. Or explicitly state: "You are a REVIEWER. Do NOT modify any files."

### "Instruction files are too large for context"

1. Split large instruction files by domain
2. Use specific `applyTo` patterns (not `'**'`)
3. Keep each file under ~150 lines
4. Move examples to a separate reference doc if needed

---

## Using Plan Forge with Copilot Cloud Agent

> *"Copilot cloud agent plans. Plan Forge hardens."*

GitHub Copilot's cloud agent can work on GitHub issues autonomously — cloning your repo, making code changes, and opening pull requests. Plan Forge integrates with this workflow so the cloud agent has your guardrails, MCP tools, and validation gates ready before it writes a single line of code.

### How `copilot-setup-steps.yml` Works

GitHub runs `.github/copilot-setup-steps.yml` to provision the cloud agent's environment before it starts on an issue. Add this file to your project to ensure Plan Forge is installed and validated every time:

```bash
# Copy the template from Plan Forge into your project
cp templates/copilot-setup-steps.yml .github/copilot-setup-steps.yml
```

Then edit `.github/copilot-setup-steps.yml` to set the correct `--preset` for your stack. The template handles four steps:

| Step | What It Does |
|------|-------------|
| **Install Node.js** | Ensures Node 22.12+ is available for the MCP server |
| **Run `setup.sh --force`** | Installs guardrail files, instruction files, and pipeline prompts |
| **Install MCP dependencies** | Runs `npm install` in `pforge-mcp/` so all 107 MCP tools are available |
| **Configure `.vscode/mcp.json`** | Wires the MCP server into the agent's VS Code session |
| **`pforge smith`** | Post-setup health check — logs any config issues before work begins |

### How Instruction Files Auto-Load in the Cloud Agent

The cloud agent reads `.github/copilot-instructions.md` and `.github/instructions/*.instructions.md` using the same `applyTo` mechanism as local VS Code. Your guardrails load automatically:

- **Security rules** activate when the agent edits auth files
- **Database patterns** activate when the agent edits query files
- **Architecture principles** load on every file (`applyTo: '**'`)

No changes needed to your instruction files — they work identically in cloud and local sessions.

### How Plan Forge Gates Complement CodeQL and Secret Scanning

Copilot cloud agent already integrates with GitHub's code scanning (CodeQL, secret scanning, dependency review). Plan Forge adds a complementary layer that runs **before** the code reaches GitHub's scanners:

| Layer | When | What It Catches |
|-------|------|----------------|
| **Plan Forge slice gates** | During cloud agent execution | Build failures, test regressions, scope drift |
| **Copilot code review** | PR opened | Style, correctness, suggestions |
| **CodeQL** | PR/push CI | Security vulnerabilities, data flow issues |
| **Secret scanning** | Commit time | Leaked credentials |
| **Dependency review** | PR opened | Known-vulnerable package versions |

Use `pforge run-plan --assisted` if you want the orchestrator to prompt the cloud agent per slice and validate gates automatically. The cloud agent picks up the MCP `forge_run_plan` tool from `.vscode/mcp.json`.

#### Declaring your validation stack in `.forge.json`

Add `cloudAgentValidation` to your `.forge.json` to declare which GitHub scanning tools are active. Plan Forge surfaces this in `forge_github_status` so you and your team have a single view of the full validation stack:

```json
{
  "cloudAgentValidation": {
    "codeql": true,
    "secretScanning": true,
    "dependencyReview": false,
    "copilotCodeReview": true
  }
}
```

All four keys are optional — omit any you haven't decided on yet. Setting a key to `false` explicitly records that you've evaluated the tool and opted out. Run `forge_github_status` (or `pforge smith`) to see the current validation stack at a glance.

### Quick Setup

1. Copy `templates/copilot-setup-steps.yml` → `.github/copilot-setup-steps.yml`
2. Set `--preset` to your stack in the setup step
3. Enable Copilot cloud agent on your repository (Settings → Copilot → Coding agent)
4. Assign a GitHub issue to `@copilot` — it will provision the environment and start with your guardrails loaded

---

## Scheduled Checks with VS Code Automations

VS Code's Agents window can run an agent task on a schedule (**Automations** in the Agents window sidebar). Setup installs Plan Forge automation templates in `.github/automations/`; they use the Plan Forge MCP server and only report:

| Template | Schedule | What it reports |
|----------|----------|-----------------|
| `pforge-daily-drift.automation.md` | Daily, 9:00 | Drift score and trend, leaked secrets, environment-variable differences |
| `pforge-weekly-dependencies.automation.md` | Mondays, 9:30 | Vulnerable and outdated dependencies, with an upgrade order |
| `pforge-plan-progress.automation.md` | Daily, 17:00 | Plans in progress, failed slices and why, spend by model |
| `pforge-weekly-health.automation.md` | Fridays, 15:00 | Installation and setup-file problems, TODO and stub markers |
| `pforge-bug-triage.automation.md` | Manual | A proposed route for each open bug in the bug registry |

To use one, select **Import Automation** in the Automations view and choose the file. Review the prompt, then pick the workspace, agent, model and permissions; the **Enabled** box starts cleared. Run it once with **Run now** before turning on the schedule, and keep in mind that every scheduled run uses your selected model. `pforge update` keeps the templates current and leaves your edited copies alone.

---

## Following a Run's Worker Sessions

Each slice's Copilot CLI worker runs in its own named session, `pforge <plan> - slice <n>: <title>`, so it is easy to find in VS Code's Sessions view, where you can read the transcript or continue it. A retry continues the same session. `slice-<n>.json` in the run folder records it under `workerSession`, including a `resumeCommand` such as `copilot --resume=<id>` for picking up a failed slice by hand.

---

## Plan Forge as an Agent Plugin

Plan Forge's skills, pipeline agents (Specifier → Plan Hardener → Executor → Reviewer Gate → Shipper) and automation templates are also packaged as an agent plugin, so you can use them in any workspace without copying files. This repository is the plugin's marketplace:

- **VS Code**: add `"srnichols/plan-forge"` to the `chat.plugins.marketplaces` setting, then install **plan-forge** from the Extensions view (`@agentPlugins`). Its automation templates appear under **Templates from Plugins** in the Automations view.
- **Copilot CLI**: `copilot plugin marketplace add srnichols/plan-forge`, then `copilot plugin install plan-forge@plan-forge`.

The plugin carries guidance only. The skills call Plan Forge's MCP tools, which come from the MCP server that `setup.ps1` / `setup.sh` installs and configures in your project, together with the hooks. In a project without that install, the skills and agents load but their tool calls are unavailable.

**With a setup install.** Setup already copies the same skills and pipeline agents into `.github/`. The project's skills take precedence over the plugin's, so each skill appears once. Agents do not merge: the picker shows both the project's **Executor** and the plugin's **plan-forge:executor**. Prefer the project's agents, which setup tuned to your stack, or skip the plugin in projects that ran setup.

**Try a local copy.** To test a clone or a local change before installing from the marketplace:

- **VS Code**: map the plugin folder in `chat.pluginLocations`, for example `"chat.pluginLocations": { "C:/src/plan-forge/plugins/plan-forge": true }`. Alternatively, add the clone as a marketplace with a file URI: `"chat.plugins.marketplaces": ["file:///C:/src/plan-forge"]`.
- **Copilot CLI**: `copilot --plugin-dir <clone>/plugins/plan-forge` loads it for one session. `copilot plugin marketplace add <clone>` followed by `copilot plugin install plan-forge@plan-forge` installs it from the clone and loads your edits live; VS Code also picks up plugins installed this way.

Point these at `plugins/plan-forge` or at the clone as a marketplace. The repository root is not itself a plugin.

---

## Quick Reference Card

```
┌─────────────────────────────────────────────────────────────────┐
│  COPILOT PLAN HARDENING — QUICK REFERENCE                       │
├─────────────────────────────────────────────────────────────────┤
│                                                                 │
│  Open Chat:     Ctrl+Shift+I (Win) / Cmd+Shift+I (Mac)         │
│  New Session:   Click + in chat panel                           │
│  Agent Mode:    Select at bottom of chat panel                  │
│  File Ref:      #file:path/to/file.md                           │
│  Workspace:     @workspace <search query>                       │
│                                                                 │
│  AGENTIC FILES                                                  │
│    Prompts:  .github/prompts/*.prompt.md  (15 scaffolding recipes)│
│    Agents:   .github/agents/*.agent.md    (18 per app preset)     │
│    Skills:   .github/skills/*/SKILL.md    (8 per app preset)      │
│                                                                 │
│  SESSION 1 — Harden                                             │
│    Mode: Agent                                                  │
│    Paste: Pre-flight Prompt → Hardening Prompt                  │
│    Save: Key context to /memories/repo/                         │
│                                                                 │
│  SESSION 2 — Execute                                            │
│    Mode: Agent                                                  │
│    Paste: Execution Prompt (one slice at a time)                │
│    Use: Prompt templates for scaffolding new entities           │
│    After all: Completeness Sweep Prompt                         │
│    Commit after each passed slice                               │
│                                                                 │
│  SESSION 3 — Review                                             │
│    Mode: Ask (prevents accidental edits)                        │
│    Paste: Reviewer Gate Prompt + Drift Detection Prompt         │
│    Use: Agent definitions for focused audits                    │
│    Read-only audit — report only                                │
│                                                                 │
│  MEMORY BRIDGE                                                  │
│    /memories/repo/current-phase.md — phase progress             │
│    /memories/repo/lessons-learned.md — patterns discovered      │
│                                                                 │
│  INTERRUPT                                                      │
│    Type "STOP" if agent drifts                                  │
│    Re-paste Scope Contract                                      │
│    Re-read Stop Conditions                                      │
│                                                                 │
└─────────────────────────────────────────────────────────────────┘
```
