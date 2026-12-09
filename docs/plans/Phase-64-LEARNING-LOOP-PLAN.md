---
lane: full
source: agent
phaseId: Phase-64
linkedBugs: []
relatedIssues: []
lockHash: 9708c7788e52af5be9c6ccfb147e8556b53fce8b54bfd7a9285b33fee57bec1a
---
# Phase-64: LEARNING-LOOP — Evidence-grade model routing and asset tuning from your own accepted slices, a standalone gate grader, and training readiness

> **Status**: 🧱 **HARDENED 2026-11-22** — all Required Decisions D1–D10 are resolved and owner-approved exactly as drafted. D6 is an approved **skip for Milestone E**, so Slice 12 remains a deferred, skippable specification and is not an approved build.
> **Tracks**: `pforge-mcp/grade.mjs` (new), `pforge-mcp/bench/` (new), `pforge-mcp/asset-scan/` (new), `pforge-mcp/train/` (new), `pforge-mcp/foundry/train.mjs` (new, optional), `pforge.ps1` / `pforge.sh` (new `grade`, `bench`, `assets` and `train` commands), `pforge-mcp/capabilities/schemas.mjs`, `docs/**`.
> **Pipeline**: Specify ✅ (this doc) → Harden ⏳ → Execute → Review → Ship
> **Depends on**: Phase-63 Slice 12 (the shared `pforge-mcp/redaction.mjs`). Slice 12 of this plan also needs Phase-63 Slice 13 (`pforge-mcp/foundry/client.mjs`) and a merged Principle 7 amendment (P63-D1). Both plans edit `pforge.ps1`, `pforge.sh` and `pforge-mcp/capabilities/schemas.mjs`: run Phase-63 first or rebase. Nothing here changes a default; every new command is opt-in.
> **Manual steps**: Slice 4 task 8 (a first real replay with the cheapest model, to record cost, the instruction-load probe and any contamination flag) and Slice 12 task 2 (a go/no-go spike on a real Foundry deployment) need a human. They are labelled **MANUAL (operator)**: the agent prepares everything, writes a handoff note, and stops; no gate depends on them.
> **Cost estimate** (`forge_estimate_quorum`, 2026-11-22, historical calibration, post-hardening): auto **$6.41** (12 executable slices under approved D6's skip, recommended) · speed $6.41 · power $85.76 · off $0.18. The 25 % budget stop condition is measured against the mode actually chosen. This is the cost of **building** the phase. What a bench run costs is a separate, per-run figure that `pforge bench run` prints from `estimateSlice` before it spends anything (D2).
> **Session breaks**: required after Slice 3 (the case store), Slice 5 (statistics), Slice 6 (models), Slice 9 (assets, if built), Slice 11 (training readiness), and before closure Slice 13; commit each completed slice, start a fresh session, and resume with `pforge run-plan --resume-from <n>`.
> **Session budget**: 13 numbered slices in 6 milestones, 12 executable slices for this approval state. Slice 12 is deferred by approved D6; Slice 9 remains optional but buildable. Milestones B, C and D can each be skipped only through a later owner amendment.

---

## Execution Hold

Lift the hold only when all of these are true:

- [x] Owner decisions recorded for D1–D10 on 2026-11-22 exactly as drafted; D6 approves **skip Milestone E** and does not approve its build.
- [ ] **Phase-63 Slice 12 is shipped**: `pforge-mcp/redaction.mjs` exists. Executable Slices 1, 4, 9 and 10 import it.
- [x] Work happens on `docs/sync-docs-and-phase-63-plan`, whose merge base is `origin/planning/main` and which was nine commits ahead / zero behind at hardening time.
- [ ] Before Slice 1, confirm `git status` has no tracked changes (the explicitly ignored untracked ebook is not plan work).
- [ ] No other in-flight plan edits `pforge.ps1`, `pforge.sh` (the command dispatch) or `pforge-mcp/capabilities/schemas.mjs`. Phase-63 does: run it first or rebase.
- [x] `lockHash` was recomputed with the repository parser after the final scope, gate and Forbidden edits.
- [ ] Prior postmortems: none exist for this plan (`.forge/plans/Phase-64-LEARNING-LOOP-PLAN/` absent): first execution.
- [ ] Executor invocation excludes no executable slice unexpectedly: parser output must contain Slices 1–11 and 13, while the deferred Slice 12 heading remains outside the executable slice syntax.

## Read-First Safety Contract

Read **Scope Contract → Forbidden** and **Stop Conditions** before Slice 1 and at every re-anchor. Scope expansion, secret leakage, unauthorized spend, solution leakage, or a failed build/test gate halts execution; a passing gate or `lockHash` is never approval evidence.

## Scope Contract — Read First

Execute only the listed Scope Contract and active slice `**Files**`; Deferred Slice 12 is outside the executable scope. Any needed scope expansion or attempt to implement the approved D6 skip stops the run for plan revision. The detailed, authoritative `## Scope Contract` below also constrains `lockHash`.

## Stop Conditions — Read First

Stop on build/test failure, scope violation, secret/security breach, unauthorized spend, solution leakage or main-repository mutation, insufficient evidence, approval/contract drift, or budget overrun. Preserve evidence and follow the matching recovery in the detailed `## Stop Conditions` below.

## Raw Idea

The owner asked whether Plan Forge could **scan code bases, models and Plan Forge's own assets** (instructions, skills, agents, prompts) and use what it finds to **optimize or train** them for better execution, prompted by Microsoft's Ignite 2026 training announcements: reinforcement fine-tuning of MAI-Code-1.1-Flash, Programmed Training and the Foundry Agent Optimizer. Research on 2026-11-21 (Phase-63's capability review plus a second pass on training) showed that those services tune agents Foundry runs or models Foundry hosts, and none can run the reward that matters here: **the project's own validation gates**. So this phase builds what is missing and valuable whatever vendor is used, in four layers: **measure** (a gate grader and a frozen benchmark of the project's own accepted slices), **scan** (static asset hygiene), **optimize** (controlled replays that turn "which model, which instructions" from folklore into evidence), and **training readiness** (a verified, redacted, held-out-aware dataset, with an optional adapter behind its own decision). It deliberately does not build a trainer.

## Why this phase exists

1. **Routing is chosen on confounded evidence.** `recommendModel` picks the cheapest model with more than 80 % success over as few as 3 slices of `.forge/model-performance.json` history (A5). That history is observational: models were assigned slices by tier and complexity, and a retry escalates to a stronger model after the first one failed. It cannot say whether model B would have passed the slice that model A passed, so "cheapest above 80 %" can be an artifact of which slices each model happened to get.
2. **Assets are never measured.** Instruction files, skills, agents and promoted auto-skills load into worker prompts and cost tokens, and nobody knows which of them help. Nothing inspects their meaning either: the closest existing check, in `pforge smith`, only confirms that an instruction file has an `applyTo` key (`pforge.sh:3982`). It never asks whether the glob matches a file, whether a plan's `Context Files` entry exists (Phase-63's own draft had one that did not, found by hand), or whether the same rule is copied into three files.
3. **There is no standalone grader.** A slice's validation gate runs only inside the orchestrator. CI, another agent or a training loop has no "grade this working tree against that slice" command, and the orchestrator itself counts a slice with no gate as passing (A4), which is the wrong answer for a grader.
4. **The data a learning loop needs already exists and is unused.** Every accepted slice with a worker commit is a verified triple: a task text, a solution diff and a verifier (its gate) (A1, A2). Nothing turns them into a benchmark.
5. **Training needs a dataset and a reward, and Plan Forge already holds both.** Managed reinforcement fine-tuning's graders are Python "without network access" and cannot run a repository's tests; MAI-Code-1.1-Flash supports only that path, while Programmed Training (preview, access approval) supports some open-weight models and lets your own loop call your own reward (A14). Plan Forge's contribution is therefore the verified dataset, the held-out benchmark and `pforge grade`, not a training service.

**Success metric.** (1) `pforge grade` returns the verdict the orchestrator would return for the same slice and tree (parity test), and never treats a missing gate as a pass. (2) `pforge bench build` turns accepted slices into validated cases: each case's frozen gate fails at the base commit and passes at the solution twice, and its replay clone provably cannot reach the solution commit. (3) A bench run spends nothing without `--yes` and a budget, leaves the main repository byte-identical, and builds its worker's environment from an allow-list. (4) Every comparison reports a cluster-robust confidence interval (the plan is the unit) and one of five verdicts; **no recommendation is issued below the evidence minimums** (cases and plans), and a calibration test shows A/A comparisons rarely claim a difference. (5) `pforge assets scan` is deterministic, bounded and read-only apart from its own report. (6) `pforge train export` produces a gate-verified, redacted, held-out-respecting dataset that never contains a row with a secret hit, and `pforge train check` states facts and prerequisites without ever advising a run. (7) Nothing is on by default: no new dependency, no new MCP tool (the surface stays at 107), no content leaves the machine without an explicit flag.

Explicit non-metrics: this phase does not train any model by default, does not change any default routing or asset (only `bench apply --yes` ever writes one, and it never commits), does not run workers in Foundry hosted agents, does not use the Foundry Optimizer, and does not add an MCP tool.

## External and existing capability review (2026-11-21)

Plan Forge already has several things that look like parts of this. "Keep" means unchanged; "Reuse" means this phase calls it rather than re-implementing it.

| Capability | What it does today | Decision | Where |
|---|---|---|---|
| `recommendModel` / `autoTuneEscalationChain` (`orchestrator/model-scoring.mjs`) | Cheapest model above 80 % success over at least 3 slices of observational history; escalation chain tuned from at least 5 | **Keep** as the fallback. The bench supplies controlled, paired evidence for the same decision and proposes `modelRouting` edits; where the two disagree both are printed with their sample sizes | Slice 6 |
| Slice validation gates (`runGate`, `runSliceGates`) | Accept or reject a slice inside the orchestrator | **Reuse** as the grader; never re-implemented, and a no-gate slice cannot be graded | Slice 1 |
| Competitive execution (`[competitive: N]`, Phase-26; `innerLoop.competitive`, off by default) | Races N variants of one live slice and elects a winner per run | **Different purpose** (per-run selection at higher cost, online). Adding `competitive` as a bench variant is Future | Future |
| `forge_cost_report` and the Phase-63 scorecard | Production outcomes per model, observational | **Complementary**; the bench is controlled replay. Same metric names (first-pass, cost per accepted slice) | Slice 5 |
| Inner loop: reflexion, trajectories, auto-skills, gate synthesis, postmortems, autoFix, costAnomaly (Phase-25 and 26) | Online learning within and between runs; several have no off switch (`configKey: null`) | **Untouched.** A replay clone starts with an empty `.forge/`, so auto-skill injection is absent and results describe a cold start (A6). Switches to ablate these are Future | Future |
| `forge_tempering_run --objective` (with `acceptIf` set to `greater` or `less`) | Accepts or rejects ONE candidate by one numeric metric | **Composable**: an objective could serve as a case grader. Future | Future |
| `pforge check`, `smith`, `update-guard` and `shipped-guidance-hashes` | Structure and drift of shipped guidance | **Complementary**; `assets scan` checks meaning (references, reach, size, duplication) | Slice 7 |
| `scripts/benchmark/sdk-parity.mjs` | Fixed, hand-written tasks comparing the SDK and spawn paths | **Different**: project-independent. The bench uses a project's own accepted slices | — |
| Foundry Agent Optimizer, hosted agents | Tune or run agents inside Foundry (Phase-63 review) | **Not built.** The Optimizer scores answers of an agent Foundry runs, so it has nothing to run for a Plan Forge worker | Future |
| Foundry Managed Training (SFT, DPO, RFT) and Programmed Training | Tune models Foundry hosts; Programmed Training (preview, access approval) runs your own loop for supported open-weight models | **Document and prepare**: export a verified dataset, document the manual routes, and offer an optional job-submission adapter behind D6 | Slices 10–12 |

## Assumptions (verified 2026-11-21)

| # | Assertion | Verified against | Result |
|---|---|---|---|
| A1 | A slice result's `autoCommit` is `{ committed, sha, message, source, raceDetected, absorbedCommits[], codeChanges }`. `absorbedCommits` is `git log --reverse <startSha>..HEAD` taken when the commit is made, so its first entry's parent is the slice's start. For a worker commit (`source: "worker"`) it holds the worker's own commits, `sha` is the last of them, and `raceDetected` is true when there was **more than one** (a worker that commits twice is not a race). An orchestrator commit (`committed: true`, `sha`, `message`, no `source`) lands **on top of** any absorbed commits, and `raceDetected` is true when there are any. So the solution is always `sha`, and the base is the parent of the first absorbed commit, or `sha^` when there are none | `pforge-mcp/orchestrator/git-safety.mjs:240–265, :943–966, :1046–1127`; a real `slice-5.json` | true |
| A2 | `slice-<n>.json` carries `status`, `attempts`, `duration`, `cost_usd`, `tokens` (`tokens_in`, `tokens_out`, `model`, `codeChanges`), `gateStatus`, `failedCommand`, `worker`, `model`; `run.json` stores the plan as an **absolute** path; the worker's reply is the `=== STDOUT ===` section of `slice-<n>-log.txt`; the prompt is not kept. Run directories are pruned at `maxRunHistory` 50 and `maxRunAgeDays` 30 | real files under `.forge/runs/`; `run-plan.mjs` `_executeSliceWriteLog`; `capabilities/schemas.mjs` | true |
| A3 | The orchestrator CLI (`node pforge-mcp/orchestrator.mjs --run <plan>`) uses `process.cwd()` as the project and accepts `--mode`, `--model`, `--worker`, `--only-slices`, `--manual-import`, `--manual-import-reason`, `--no-quorum`, `--no-tempering`; it prints a JSON summary and exits 1 when the run failed. `--only-slices` prunes dependencies on slices it excludes (#265) and marks the run partial (#322). There is therefore **no need for a synthetic one-slice plan** | `run-plan.mjs:2989–3050`; `pforge.sh:4330–4460`; `tests/meta-265-only-slices.test.mjs` | true |
| A4 | `runSliceGates({ slice, cwd, sliceStartHead })` runs every gate line through `coalesceGateLines` and `runGate`, then the impact gate; `runGate(command, cwd, opts)` returns `{ success, output, stderr, error, exitCode }`, enforces the gate allow-list and `PFORGE_GATE_TIMEOUT_MS` (default 600,000 ms). With **no gate defined the orchestrator reports success** ("No validation gate defined") | `run-plan.mjs:2103–2115`; `orchestrator/gate-runner.mjs:12–27, :399–440` | true |
| A5 | `estimateSlice({ plan, sliceNumber, mode, model, cwd, env })` and `MODEL_PRICING` live in `cost-service.mjs` (`:1636`, `:112`); `isRecommendableModel`, `isRetiredModel` and `retirementDate` in `copilot-models.mjs`; `recommendModel` needs `MIN_SAMPLE` 3 and success above 0.8 and picks the cheapest, from `.forge/model-performance.json` | the cited files; `orchestrator/model-scoring.mjs:31–104` | true |
| A6 | `.forge/` is gitignored in consumer projects (managed block `**/.forge/`), so a clone has no `.forge/secrets.json`, no trajectories and no auto-skills; API keys resolve from the environment first and `.forge/secrets.json` second (`KNOWN_SECRETS`, `loadSecretFromForge(key, cwd)`); promoted auto-skills live in tracked `.github/skills/auto-*` | `setup.sh:175`; `pforge-mcp/secrets.mjs:19–41`; `pforge-mcp/memory.mjs:886–940` | true |
| A7 | `pforge self-update` treats `pforge-mcp` as an auto-discovered package (every file, recursively, **including `pforge-mcp/tests/**`**) but ships no `templates/`, `scripts/`, `docs/`, `setup.*` or `action.yml`. A suite that reads one of those must be registered in `SOURCE_ONLY_SUITES`, or it turns a consumer's `npm test` red (#249, #360). `consumer-test-surface.test.mjs` guards the map | `pforge-mcp/update-plan.mjs:469, :544`; `pforge-mcp/vitest.config.mjs:47–143`; `tests/consumer-test-surface.test.mjs` | true. Every suite in this plan uses temporary fixtures, so none needs registering |
| A8 | The capabilities generator rewrites only the "MCP Tools" table (and the glossary and `llms.txt` tool counts); the CLI block of `docs/capabilities.md` is hand-maintained. `cli-schema.json` is generated and gitignored. `audit-cli-parity` reports CLI-only commands without failing. `constants.test.mjs` requires a `description` on every CLI command and a `type` on every top-level config property | `scripts/generate-capabilities-doc.mjs:1–60`; `scripts/audit-cli-parity.mjs:189–230`; `tests/constants.test.mjs:97–128` | true |
| A9 | `testbed-happypath` dispatches a Node module directly from both shells (`pforge.sh:6209`, `pforge.ps1:6719`, module `pforge-mcp/testbed/cli-happypath.mjs`) and is the model for the new commands; `grade`, `bench`, `assets` and `train` are unused in `CLI_SCHEMA` | `pforge.sh:6209–6232`; `pforge.ps1:6718–6745`; `capabilities/schemas.mjs:306` | true |
| A10 | `runIsolation` is `branch` or `none`; the env var `PFORGE_RUN_ISOLATION` overrides it, and isolation disables itself on a detached HEAD | `orchestrator/run-isolation.mjs`; `capabilities/schemas.mjs` (`runIsolation`) | true |
| A11 | In prompt mode the Copilot CLI skips a repository's **hooks** in an untrusted folder (observed in Phase-63 A16). Whether it loads repository **instructions** in an untrusted folder was **not observed**: Slice 4's probe measures it, so no asset result rests on a guess | Phase-63 A16 | partly unverified, by design |
| A12 | `git clone --local` shares the source's whole object database and records the source in the remote and the reflog, so any later commit, including a slice's solution, stays reachable from the clone through refs, `git log --all`, reflog and `git cat-file` until refs are deleted, the reflog expired and unreachable objects pruned | git documentation; proved by the negative control in Slice 2 | true (to be demonstrated, not assumed) |
| A13 | The Copilot runtime offers agents a cross-session history search (this harness exposes it as `session_store_sql`), so a replay worker could in principle read the original run's transcript. Whether orchestrator workers see it, and whether an isolated session store exists that keeps authentication, is **unverified** | the tool list of this harness; Slice 4 task 1 | unverified: detected and reported, never claimed prevented |
| A14 | Foundry training facts, re-verified on Microsoft Learn on 2026-11-21: Managed Training offers model-specific SFT, DPO and RFT (plus distillation through teacher-generated SFT data); Programmed Training (preview) needs explicit access approval and lets you control losses, rewards and rollouts; training types are Standard (regional), Data zone (US only), Global (data and weights are copied to the region where training runs, no residency) and Developer (idle capacity, preemptible, no residency); **`MAI-Code-1.1-Flash` (preview): Managed Training RFT only, Programmed Training not supported, Global and Developer training only, serverless deployment**; Programmed Training is supported for some open-weight models (`Muse-Glimmer-30B`, `Qwen3.x`, `gpt-oss`); Python RFT graders "run in a constrained runtime without network access". **Research-reported, not re-verified**: prices, the OpenAI-model tuning retirement schedule, RL Environments, Licensed Weights | https://learn.microsoft.com/azure/foundry/fine-tuning/overview (supported models, training types); https://learn.microsoft.com/azure/foundry/openai/how-to/reinforcement-fine-tuning (graders); https://learn.microsoft.com/azure/foundry/fine-tuning/programmed-training/overview (fetched 2026-11-21) | true for the cited rows. Slices 11 and 12 re-verify and stop on a difference |
| A15 | A real slice costs real money: in run `2026-10-03T05-43-48-689Z_Phase-UPDATE-CORE-PLAN` two slices on `claude-sonnet-5.5` cost $1.71 and $1.41 and took about 12 minutes each. A comparison multiplies that by cases × variants × repeats, which is why spend needs `--yes` and a budget (D2). Observed from run artifacts, not an estimate | `.forge/runs/2026-10-03T05-43-48-689Z_Phase-UPDATE-CORE-PLAN/summary.json` | true |

## Domain Language

**Ref**: `L-002@r1` — this `## Domain Language` section. **Owner**: srnichols. **Status**: approved with the plan on 2026-11-22.

| Term | Meaning in this plan | Allowed aliases / invariant |
|---|---|---|
| accepted slice | A passed slice result with committed solution metadata usable as a benchmark candidate | Not every accepted slice becomes a case |
| case | One frozen, validated `(baseSha, solutionSha, gate, plan, slice)` benchmark record | Gate must fail at base and pass twice at solution |
| replay clone | Disposable local clone at the base commit with the answer object proven unreachable | Never a git worktree or the main repository |
| grade | Independent execution of the frozen slice gates through the orchestrator's own gate function | A missing/manual gate is exit 2, never pass |
| contaminated / suspected | Evidence that the worker may have learned hidden solution context | Detection is reported; complete prevention against a privileged adversarial worker is not claimed |
| proposal | Hash-checked recommendation artifact that is never auto-applied | `pforge bench apply --yes` is the only writer |
| held-out plan | A plan partition excluded from training by the stable D5 hash rule | Available to evaluate a trained model |
| skipped slice | A numbered specification deliberately outside the approved executable DAG | Phase-64 Slice 12 is skipped by `D6@r1`, not built |

## Scope Contract

### In Scope

- **(a) A standalone grader**: `pforge grade`, a thin command over the orchestrator's own gate function.
- **(b) A frozen benchmark**: cases built from the project's accepted slices, validated by running their gates at the base and solution commits, replayed in disposable clones that cannot reach the solution.
- **(c) Controlled variant evaluation**: replay the same cases under different models, configuration overlays or asset overlays, with paired, cluster-aware statistics and explicit verdicts.
- **(d) Evidence-grade model routing**: a model bake-off and hash-checked routing proposals.
- **(e) Asset scan, ablation and an optional measured rewrite** of the instruction and skill files.
- **(f) Training readiness**: a gate-verified, redacted, held-out-aware dataset export, a facts-only readiness check and a manual-route guide.
- **(g) An optional Foundry training-job adapter** (dry-run by default, behind D6 and P63-D1).
- **(h) Docs**: the learning-loop guide, CLI guide, `.forge` schema, the inner-loop manual chapter, CHANGELOG and roadmaps.

### Out of Scope

- Training or tuning orchestration by default; any auto-deploy of a tuned model; any change of routing after a training job.
- Any MCP tool (D7), any dashboard tile, any hub event.
- Parallel replays (they are serial in this phase); a held-out-tests grader; seeding `.forge/skills-auto` or trajectories into clones; replaying with an older orchestrator version.
- Ablating or tuning the inner-loop subsystems that have no switch; adding `competitive` as a variant.
- Optimizing code, plans, hooks, agent `tools:` lists or `PROJECT-PRINCIPLES.md` (D8).
- Cross-project datasets or case sharing; a public benchmark.
- Foundry hosted agents as workers and the Foundry Agent Optimizer (Phase-63 review).

### Forbidden

- **Do not** spend model money without both `--yes` and a budget; the default of every spending command is a dry run that prints an estimate.
- **Do not** run a worker in the main working tree, and **do not** let a bench command change the main repository's HEAD, branches, refs or working tree: replays run in disposable clones and the run compares before and after snapshots.
- **Do not** leave the solution commit reachable in a replay clone; the leak check is a hard failure, not a warning.
- **Do not** copy `.forge/secrets.json` into a clone, and **do not** pass the parent environment through wholesale: the worker's environment is an allow-list plus declared secrets, and no variable may point at the source repository.
- **Do not** issue a recommendation or a proposal below the evidence minimums (cases **and** plans), and **do not** present observational history as controlled evidence.
- **Do not** write an asset or configuration file from any command except `pforge bench apply --yes`, which is hash-checked, never commits and refuses governed files (D4, D8).
- **Do not** edit `docs/plans/PROJECT-PRINCIPLES.md` in any slice: it is owner-governed.
- **Do not** include bench or held-out cases, secret-bearing rows or repository content in a training export without the explicit flag (D5), and **do not** scrub-and-keep a row that matched a secret pattern: drop it.
- **Do not** send repository content, prompts or completions to an external service without an explicit flag, and never log tokens, keys or `Authorization` headers.
- **Do not** add an MCP tool, a runtime dependency, or a startup import of `pforge-mcp/foundry/` (Principle 7 as amended; guard tests).
- **Do not** hardcode a model name in logic, and **do not** hand-compute a cost: both flow through `cost-service.mjs` and the `MODEL_PRICING` registry.
- **Do not** add a vitest suite that reads a repo-only asset (`templates/`, `scripts/`, `docs/`, `setup.*`, `action.yml`, `CHANGELOG.md`) without registering it in `SOURCE_ONLY_SUITES` (A7). Every suite in this plan uses temporary fixtures.
- **Do not** regenerate `pforge-mcp/shipped-guidance-hashes.json` to make a failing test pass (#321).
- **Do not** ship a `.ps1` without its `.sh` twin, or vice versa.
- **Do not** land this plan on `master` (branch model).

## Shared Contract

**Contract register and approval.** Contracts below are revision 1 (`C-101@r1`–`C-104@r1`), owned by srnichols, and accepted as part of owner approval of D1–D10 on 2026-11-22. D6 approves no build for C-104@r1 today; its Slice 12 uses are dormant and must be re-approved before activation.

**Configuration (additive, all optional; every default preserves today's behaviour)**

| Key (`.forge.json`) | Values | Default | Slice |
|---|---|---|---|
| `bench.workRoot` | absolute path outside the project's working tree | `<os tmp>/pforge-bench/<12 hex of sha256(project path)>` | 2 |
| `bench.setupCommand` | one gate-allowed command, such as `npm ci` | unset | 2 |
| `bench.repeats` | 1–5 | `1` (D2) | 4 |
| `bench.timeoutMinutesPerCase` | integer ≥ 1 | `30` | 4 |
| `bench.minCases` | integer ≥ 1 | `20` (D3) | 5 |
| `bench.minPlans` | integer ≥ 1 | `5` (D3) | 5 |
| `bench.margin` | 0–0.5 | `0.10` (D3) | 5 |
| `train.minExamples` | integer ≥ 1 | `100` (D5) | 10 |
| `foundry.training.*` | see Slice 12 (also needs P63's `foundry.enabled` and `foundry.projectEndpoint`) | unset | 12 |

**CLI (direct-Node dispatch from both shells, like `testbed-happypath`; exit codes: 0 success, 1 a failing result, 2 cannot run or bad usage)**

```
pforge grade --plan <file> --slice <n> [--cwd <dir>] [--base <sha>] [--json]
pforge bench build [--limit N] [--plan <file>] [--dry-run] [--refresh]
pforge bench list | show <case> | clean [--all]
pforge bench probe [--model <m>]
pforge bench run --variants <a,b|file> [--cases N | --held-out] [--repeats N] --budget <usd> [--yes] [--dry-run] [--resume <run>] [--keep] [--allow-no-instructions]
pforge bench models --candidates <m1,m2,..> [--baseline <m>] [--cases N | --held-out] --budget <usd> [--yes]
pforge bench report [--run <id|latest>] [--json]      pforge bench compare <runA> <runB> [--variant <id>]
pforge bench apply <proposal> [--yes]
pforge bench ablate [--assets <paths>|--top N] [--cases N] --budget <usd> [--yes]
pforge bench rewrite <asset> --budget <usd> [--yes]
pforge assets scan [--json] [--fail-on error|warning]
pforge train export [--include-content] [--min-examples N] [--held-out-percent 20] [--max-row-kb 64]
pforge train check [--json]
pforge train submit --export <id> --model <base> [--apply]      pforge train status <job>      (Slice 12 only)
```

**Store (under `.forge/`, gitignored in consumers)**: `bench/cases/<caseId>.json`, `bench/excluded.json`, `bench/runs/<runId>/{plan.json,results/<variant>/<case>-<repeat>.json,report.json,report.md}`, `bench/proposals/<id>.json`, `bench/applied.jsonl`, `assets-scan/<timestamp>.json`, `train/<exportId>/{train.jsonl,validation.jsonl,manifest.json}`. Replay clones live under `bench.workRoot`, never inside the project.

**Case** (`bench/cases/<caseId>.json`; `caseId` is the first 12 hex of `sha256("<plan>|<slice>|<baseSha>")`):

```json
{ "schema": 1, "id": "…", "plan": "docs/plans/Phase-X-PLAN.md", "slice": "3", "title": "…",
  "baseSha": "…", "solutionSha": "…", "sliceHash": "…", "gate": ["cmd1", "cmd2"],
  "diffstat": { "files": 4, "added": 120, "removed": 8 },
  "origin": { "runId": "…", "model": "…", "attempts": 1, "costUsd": 1.71, "durationMs": 753237 },
  "health": { "checkedAt": "…", "baseFails": true, "solutionPasses": true, "stable": true, "dryRunOk": true } }
```

**Replay result** (`results/<variant>/<case>-<repeat>.json`, bounded): `{ schema, caseId, variantId, repeat, status: "passed" | "failed" | "errored", grade: { passed, failedCommand, exitCode }, orchestratorStatus, attempts, costUsd, durationMs, tokensIn, tokensOut, model, leakCheck: "clean", contamination: "none" | "suspected", error (≤ 1 KB, redacted), startedAt, endedAt }`. `errored` (timeout, authentication, infrastructure) is excluded from pass-rate denominators and always reported.

**Verdict** (`report.json` per variant pair): `{ cases, plans, confidence, metrics: { passRate, firstPass, costPerAccepted, medianDurationMs }, verdict: "insufficient-evidence" | "b-better" | "a-better" | "equivalent" | "inconclusive", bNonInferior, casesNeeded, mustPassRegressions[≤ 10], errored, contaminationSuspected, message }`; each metric holds `a`, `b` and `diff` (b − a) and, except the median, `ci` (the interval for `diff`).

**Proposal** (`bench/proposals/<id>.json`): `{ schema, id, kind: "routing" | "asset-remove" | "asset-replace", evidence: { runId, verdict, ci, confidence, cases, plans, probe }, changes: [{ path, op: "set" | "remove" | "replace", jsonPath?, from?, to?, beforeSha256 }] }`.

**Training row** (`train.jsonl`): `{ "messages": [ { "role": "system", … }, { "role": "user", "content": "<task, scope, gate and the pre-change content of the touched files>" }, { "role": "assistant", "content": "<the solution's unified diff>" } ] }`; `manifest.json` carries counts, exclusion reasons, the partition rule and redaction version, and **never repository content**.

**New files**: `pforge-mcp/grade.mjs`, `pforge-mcp/bench/{clone,cases,run,probe,stats,report,proposals,ablate,rewrite,cli}.mjs`, `pforge-mcp/asset-scan/{inventory,checks,cli}.mjs`, `pforge-mcp/train/{export,check,cli}.mjs`, `pforge-mcp/foundry/train.mjs`, `docs/LEARNING-LOOP.md`, `docs/integrations/foundry-training.md`.

| Ref | Boundary and exact semantics | Decision Refs | Failures / side effects / lifecycle | Compatibility and conformance |
|---|---|---|---|---|
| `C-101@r1` | Grader + CLI exit/result envelope; direct shells delegate to Node modules | `D7@r1`, `D9@r1` | Exit 0 pass, 1 gate fail, 2 cannot grade; no gate/manual gate cannot pass; output tails bounded/redacted | Slice 1 parity tests against `runSliceGates` |
| `C-102@r1` | Case, replay result, clone isolation, spend environment and persisted `.forge/bench` shapes | `D1@r1`–`D3@r1`, `D10@r1` | Hard leak stop; source snapshot unchanged; `errored` excluded; no spend without `--yes`+budget | Slices 2–5 negative controls, snapshot, spend and cluster-stat gates |
| `C-103@r1` | Proposal, asset scan, apply semantics and training row/export split | `D3@r1`–`D5@r1`, `D8@r1` | Proposals never auto-write; fail-closed redaction; held-out rows never exported; governed paths refused | Slices 6–11 hash-check, content/evaluation and redaction tests |
| `C-104@r1` | Deferred Foundry training submit/status boundary | `D5@r1`, `D6@r1` | Dormant; if later activated, dry run by default, lazy import, no dependency, `Unavailable` not success | No executable conformance for this approval state; deferred Slice 12 requires a new owner go decision |

The boundaries hide git-object isolation, replay/frozen-gate grading, cluster statistics, proposal hash checks, asset inventory, and training-data filtering. Callers get a small CLI result, case, verdict, proposal, or facts-only report instead of reproducing these policies. Private statistical or file helpers do not need separate contracts.

## Required Decisions

| # | Decision | Proposed resolution | Status |
|---|---|---|---|
| D1 | **Replay isolation.** Disposable local clones, not `git worktree`. A worktree shares the object database, refs and reflog with the main repository, so a worker could `git log --all` its way to the solution; the existing competitive worktrees are safe only because a live race has no hidden answer. | `git clone --local --no-checkout` into `bench.workRoot` (outside the working tree), check out a named branch at the base commit, remove every remote, delete every other ref, expire the reflog, prune unreachable objects, then **assert** the solution commit is gone (`git cat-file -e` must fail). `PFORGE_RUN_ISOLATION=none`. Clones are deleted after each replay unless `--keep`. A leak is a hard stop. Residual channels the clone cannot close (the worker runs with the user's privileges; the cross-session store, A13) are **detected and reported** (`contamination: "suspected"`), never claimed prevented. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D2 | **Spend control.** | Every spending command is a dry run by default and prints an estimate from `estimateSlice`. Spending needs `--yes` **and** `--budget <usd>`; actual cost is summed after every replay and the run stops at the cap and refuses to start a replay whose estimate exceeds what is left. Replays are serial. `bench.repeats` defaults to **1**, because a replay costs on the order of $1–2 and 12 minutes (A15); more repeats trade money for noise and are an explicit choice. Runs are resumable. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D3 | **Evidence thresholds.** | Statistics are plain JavaScript with no dependency and no randomness: a **cluster-robust estimate** in which the unit is the plan (slices of one plan share context, so they are not independent). For the paired per-case difference `d` (b − a) with K plans and N cases the estimate is the mean of `d`, its variance comes from the per-plan residuals (the standard linearized estimator for cluster samples), and the interval uses Student's t on K − 1 degrees of freedom, which stays honest with few plans where a bootstrap would be too narrow. Verdicts: `insufficient-evidence` when cases are below `bench.minCases` (20) **or** plans below `bench.minPlans` (5), with counts only and no interval claim; otherwise `b-better` (interval above 0), `a-better` (below 0), `equivalent` (interval inside ± `bench.margin`, 0.10) or `inconclusive`. `casesNeeded = ceil((1.645 × max(sd, 0.3) / margin)²)` uses a standard-deviation floor of 0.3, so a run where both arms pass everything cannot claim `equivalent` or non-inferiority from a handful of cases that happen to agree: `equivalent` and `bNonInferior` (lower bound at least −margin) both also require `cases ≥ casesNeeded`. A **routing proposal** needs `b-better`, or `bNonInferior` with the interval of the cost-per-accepted-slice difference entirely below 0. The report always says how many cases would resolve the question and what the verdict does **not** show. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D4 | **Proposals only; applying is explicit.** | Evidence produces a proposal file, never an edit. `pforge bench apply <proposal>` prints the exact diff by default; with `--yes` it re-validates the evidence, refuses a stale target (`beforeSha256` mismatch) or a governed path (D8), writes atomically (tmp + rename), **never commits** and logs to `.forge/bench/applied.jsonl`. A routing proposal edits `.forge.json` `modelRouting.execute` only. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D5 | **Training data policy** (approve before Slice 10). | Per-project only; no pooling across projects. Rows come only from validated bench cases. A stable **held-out partition** (plans whose `sha256(<plan path>)` falls in the first 20 % of 100 buckets) is never exported, so a tuned model can be judged with `bench run --held-out`. Redaction is **fail-closed**: a row where the shared `redactText` changes anything is dropped. Excluded files: `.env*`, key and certificate files, `secrets.*`, lockfiles, binaries, generated and vendored paths. Content is written only with `--include-content`; the default writes counts and a manifest. `--min-examples` defaults to 100. The check and the guide state the residency caveat (Global and Developer training copy data and weights to another region) and that the owner must confirm the code may be sent to the chosen service. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D6 | **Training adapter go or no-go**. | **Skip Milestone E for now.** Slice 12 remains a deferred, skippable specification and is not approved for implementation. Revisit only when P63-D1 is merged and a trigger in the original proposal is met; activation requires a new owner decision. | **Approved "skip" exactly as proposed** — owner srnichols, 2026-11-22 |
| D7 | **Surface.** | CLI only: no MCP tool, no hub event, no dashboard tile. These commands are long-running, spend money and produce large artifacts, which suit a CLI and not the agent-facing tool surface (ACI); the tool count stays 107. An MCP wrapper can follow real use. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D8 | **Which assets may be optimized.** | Only `.github/copilot-instructions.md`, `.github/instructions/**`, `.github/skills/**` and `.forge/skills-auto/**`. Never code, plans, hooks, agent definitions or their `tools:` lists, `AGENTS.md`, `.forge.json` (other than a routing proposal's `modelRouting.execute`), or `docs/plans/PROJECT-PRINCIPLES.md`. A file the user has edited is "customized" to `pforge update` (kept, not overwritten), so an applied proposal survives updates (`update-plan.mjs`, `NEVER_UPDATE` and the guard). | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D9 | **CLI names.** | `grade`, `bench`, `assets` and `train` (A9). `scan`, `optimize` and `eval` stay unused: `eval` belongs to Phase-63, and the others would imply behaviour this phase does not have. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |
| D10 | **Instruction-load validity and folder trust.** | A bench clone is not a folder the user ever trusted. `pforge bench probe` plants two canaries (`.github/copilot-instructions.md` and an `applyTo: "**"` instruction file) in a throwaway repository under the work root and checks whether the worker's reply contains them. `bench run` runs the probe once per distinct worker and model and stores the result; if neither canary loads it requires `--allow-no-instructions` (results then describe runs without project instructions), and `bench ablate` and `bench rewrite` **refuse** regardless, because measuring an instruction that never reaches the worker measures nothing. This phase does not change folder trust (P63-D12 stays deferred); it tells the operator what the probe found and what they could change in their own Copilot configuration. | **Approved exactly as proposed** — owner srnichols, 2026-11-22 |

### Decision Ledger

Revision 1 is the only accepted revision. No TBD remains. D6 is an approved skip, not a deferral of approval or permission to execute Slice 12.

| Ref | Choice / alternatives rejected | Rationale / evidence | Owner and approval evidence | Dependencies / revisit trigger | Affected contracts / slices |
|---|---|---|---|---|---|
| `D1@r1` | Sanitized disposable clone, not worktree | A12/A13 prove worktree leakage and residual channels | srnichols, 2026-11-22, "approve all exactly as drafted" | none | `C-102@r1`; S2–S4 |
| `D2@r1` | Serial, dry-run-first spend with `--yes`+budget | A15 cost evidence | srnichols, 2026-11-22 | none | `C-102@r1`; S4–S12 |
| `D3@r1` | Cluster-robust plan-level statistics and evidence minimums; reject case-level independence/bootstrap overclaim | D3 rationale, A15 and paired case design | srnichols, 2026-11-22 | C-102 case quality | `C-102@r1`/`C-103@r1`; S3, S5–S8 |
| `D4@r1` | Proposal-only, explicit hash-checked apply; reject auto-apply | Scope/privacy and irreversible-write guard | srnichols, 2026-11-22 | D8 governed-path list | `C-103@r1`; S6, S8–S9 |
| `D5@r1` | Per-project, held-out, fail-closed export; reject pooled/scrubbed rows | Privacy, patch integrity, A14 residency evidence | srnichols, 2026-11-22 | Phase-63 redaction from S12 | `C-103@r1`/`C-104@r1`; S10–S11 |
| `D6@r1` | **Skip Milestone E / Deferred Slice 12**; reject current training-adapter implementation | A14 limitations, unproven worker compatibility, hosting cost, P63-D1 effective-date dependency | srnichols, 2026-11-22, explicit approved skip | Revisit only on the proposal's named capability/model/budget triggers, then take a new owner approval | `C-104@r1`; Deferred Slice 12 only |
| `D7@r1` | CLI only; reject MCP/dashboard surfaces | ACI and long-running/spend-bearing workload | srnichols, 2026-11-22 | none | `C-101@r1`; all executable slices |
| `D8@r1` | Restrict optimization to approved guidance assets; reject code/plans/hooks/agents/principles changes | Governance and `NEVER_UPDATE` evidence | srnichols, 2026-11-22 | asset inventory | `C-103@r1`; S6–S9 |
| `D9@r1` | Reserve `grade`, `bench`, `assets`, `train`; reject names that imply more | A9 and Phase-63 `eval` ownership | srnichols, 2026-11-22 | none | `C-101@r1`; S1, S3, S7, S10 |
| `D10@r1` | Probe instruction loading; refuse ablation/rewrite on failed probe; reject claiming asset effects without evidence | A11 uncertainty and A13 residual channels | srnichols, 2026-11-22 | P63-D12 remains deferred; revisit trust config separately | `C-102@r1`/`C-103@r1`; S4, S8–S9 |

## Acceptance Criteria

- **MUST**: `pforge grade` exits 0 when the slice's gate (and, given `--base`, the impact gate) passes, 1 when it fails and 2 when it cannot grade, including a slice with **no gate** or a manual gate; it calls the orchestrator's `runSliceGates` and re-implements no gate logic, a parity test proves it agrees with that function, and its output is bounded and redacted (Slice 1).
- **MUST**: A replay clone has the base commit checked out, has no remote, and cannot reach the solution commit or any later commit; a negative control shows a plain local clone does leak; the main repository's snapshot is unchanged; the work root is outside the working tree; removal refuses any path outside the work root (Slice 2).
- **MUST**: `bench build` creates a case only from an accepted slice whose commits resolve and form a linear chain, whose frozen gate **fails at the base**, **passes at the solution twice** and whose orchestrator dry-run succeeds at the base; every exclusion has a named reason; `--dry-run` clones nothing; a rebuild is incremental (Slice 3).
- **MUST**: `bench run` spends nothing without `--yes` and a budget, stops at the budget, resumes, builds the worker's environment from an allow-list with secrets injected only through the child environment, grades independently against the **frozen** gate, aborts if the main repository changed, flags suspected contamination, and records the probe result (Slice 4).
- **MUST**: Every verdict follows D3: below the minimums it is `insufficient-evidence` with counts only; a calibration test over simulated A/A experiments shows a false claim rate within the stated bound; `compare` pairs by case (Slice 5).
- **MUST**: A routing proposal exists only under D3's rule, uses only models the registry knows and does not retire, and `bench apply` is a dry run by default, hash-checked, governed-path-refusing, atomic and never commits (Slice 6).
- **MUST**: `assets scan` is deterministic, bounded with `truncated`, writes nothing but its own report, and flags a plan `Context Files` entry that does not exist, a dead reference, an unreachable `applyTo`, the always-loaded token budget, duplicated rules, unused auto-skills and unknown or retiring models (Slice 7).
- **MUST**: `bench ablate` refuses without a passing instruction probe, adjusts the interval for the number of assets compared, and produces a removal proposal only after a **combined** removal is confirmed against the baseline; `bench rewrite`, if built, rejects any rewrite that drops a normative line before spending anything (Slices 8–9).
- **MUST**: `train export` never includes a held-out plan, a row with a secret hit or a manifest with content; writes rows only with `--include-content`; refuses below `--min-examples`; and `train check` never recommends training (Slices 10–11).
- **MUST**: If Milestone E is built, nothing under `pforge-mcp/foundry/` is imported at startup, `train submit` is a dry run by default, and an unavailable service yields `Unavailable`, never a success (Slice 12).
- **MUST**: No new runtime dependency, no new MCP tool (still 107), and `node pforge-mcp/server.mjs --check`, `node scripts/generate-capabilities-doc.mjs --check`, `node scripts/generate-well-known.mjs --check`, `node docs/manual/maintain.mjs --audit` pass after Slice 13.
- **SHOULD**: The retro records, for this repository, how many accepted slices became cases and why the rest were excluded, the probe result for the Copilot CLI worker, and the cost of the first real replay.
- **SHOULD**: No new file exceeds 1,000 LOC; no function exceeds the clean-code thresholds.

## Stack Boundary

Node.js ESM (`.mjs`), no build step, Node `>=22.12.0`, vitest with the repo's conventions. Git is run through `spawn` with argument arrays, never a shell string. Statistics (a cluster-robust estimator and Student's t) and the seeded case sampler are plain JavaScript. Shell changes ship as `.ps1` / `.sh` pairs and only dispatch. The only optional external piece is Slice 12, which uses Node's `fetch` and Phase-63's lazily imported Foundry client. No MCP tool **names** change; the surface stays at 107 tools.

## Security Posture

1. **Workers inherit the user's privileges.** A replay worker runs with `--allow-all` in a clone, but it is still the user's account: it can read and write anywhere the user can. The clone removes the *git* route to the answer (D1) and the allow-listed environment removes the obvious *environment* route, but a deliberately adversarial worker is out of scope. Run only models and workers you already trust with your repository. Contamination through the cross-session store (A13) is detected where visible and reported, never claimed prevented.
2. **No secrets in clones, logs or artifacts.** `.forge/secrets.json` is never copied; declared secrets are resolved in the source project and passed through the child environment only; every artifact, error and log line passes through the shared `redactText`; guard tests plant canaries.
3. **The main repository is read-only to the bench.** Cases are built from git objects and run artifacts; replays happen elsewhere; before and after snapshots prove it.
4. **Proposals are hash-checked and never auto-applied** (D4); governed paths are refused (D8); nothing is committed.
5. **Training data egress is opt-in** (D5): content needs `--include-content`; rows with secret hits are dropped; exports are per-project and confined to `.forge/train/<id>/`; the residency caveat is stated where the data would leave.
6. **External egress is opt-in** (P63-D1): Slice 12 is off unless `foundry.enabled` is set, dry-run by default, lazy-imported, and honest about unavailability.
7. **Path safety**: `bench clean` and clone removal resolve paths and refuse anything outside `bench.workRoot`; the work root is refused if it sits inside the working tree.

## Execution Slices

### Parallelism map

```
Milestone A:  S1 ─▶ S2 ─▶ S3 ─▶ S4 ─▶ S5
Milestone B:  S5 ─▶ S6
Milestone C:  S7 (independent)        S5 + S7 ─▶ S8 ─▶ S9 (optional)
Milestone D:  S3 ─▶ S10 ─▶ S11        (needs Phase-63 Slice 12 and D5)
Milestone E:  S11 ─▶ S12 (optional; needs D6 "go", P63-D1 merged, Phase-63 Slice 13)
Milestone F:  S1–S11 ─▶ S13
```

- Every slice is `[sequential]`: the slices share `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs` and `pforge-mcp/bench/cli.mjs`, so no two can edit them at once.
- A slice that finds it must edit a file outside its **Files** list has hit a scope violation: stop.

### Milestone A — Measure: a grader, a frozen benchmark and honest statistics

### Slice 1 — Gate-as-grader: `pforge grade` [sequential]

**Depends On**: none
**Requires**: Phase-63 Slice 12 shipped (`pforge-mcp/redaction.mjs`; see Execution Hold)
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-101@r1` (`## Shared Contract`, grader envelope)
**Decision Refs**: `D7@r1`, `D9@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; grade, accepted slice)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Why this phase exists** item 3, **Assumptions** A3, A4, A8 and A9, **Scope Contract → Forbidden**, **Shared Contract → CLI**, Required Decisions D7 and D9, then this slice's Context Files. Read `_executeSliceRunGates` (exported as `runSliceGates`) in `pforge-mcp/orchestrator/run-plan.mjs`, `pforge-mcp/orchestrator/gate-runner.mjs`, `isManualGateSlice` in `pforge-mcp/orchestrator/plan-parser.mjs`, and `pforge-mcp/testbed/cli-happypath.mjs` with its two dispatch blocks. Treat the plan sections as binding; on conflict stop and report. Confirm that importing `run-plan.mjs` starts no server, opens no port and writes no file; if it does, stop and report a blocker.
2. New `pforge-mcp/grade.mjs`, a library function `gradeSlice({ plan, slice, cwd, base, gate })` plus the CLI `pforge grade --plan <file> --slice <n> [--cwd <dir>] [--base <sha>] [--json]`. It parses the plan with `parsePlan` and finds the slice. An optional `gate` (an array of gate command lines) replaces the plan's gate: that is how Slice 4 grades against a case's **frozen** lines, and the CLI does not expose it. **A slice with no validation gate, or a manual-gate slice, cannot be graded: exit 2 with a message, never a pass** (the orchestrator treats "no gate" as success, A4, and a grader must not). Otherwise it imports `runSliceGates` from `run-plan.mjs` on first use (so usage errors and `--help` stay instant) and calls `runSliceGates({ slice, cwd, sliceStartHead: base ?? null })`: the orchestrator's own function, so a grade means exactly what the orchestrator means by a pass (every gate line through the allow-list and timeout, then the impact gate when `--base` is given). Result: `{ passed, failedCommand, exitCode, gate: { lines, ran }, impact: { ran, success, tests (at most 20), truncated }, durationMs, message }`, every output tail at most 2 KB and passed through `redactText` from `pforge-mcp/redaction.mjs`. Exit codes: 0 passed, 1 failed, 2 cannot grade (plan or slice not found, no gate, manual gate, gate blocked by the allow-list, bad `--cwd`).
3. `--cwd` is resolved with `path.resolve`, must be an existing directory (default: the project root, supplied by the shell wrapper) and the plan path is resolved against it unless it is absolute.
4. Add a `grade` command to `pforge.ps1` and `pforge.sh` that runs `pforge-mcp/grade.mjs` directly, the `testbed-happypath` pattern: it passes `--cwd` with the project root first so that a user-supplied `--cwd` wins, forwards the remaining arguments and returns the module's exit code; add one help line in each shell. Register `grade` in `CLI_SCHEMA` in `capabilities/schemas.mjs` with a `description`, its flags and examples (`tests/constants.test.mjs` requires the description).
5. Tests `grade-slice.test.mjs` (a temporary project, real gate commands such as `node -e`): a passing gate gives 0 and the documented JSON shape; a failing gate gives 1 with `failedCommand`; an unknown plan or slice gives 2; **no gate gives 2, not a pass**; a manual-gate slice gives 2; a gate the allow-list blocks gives 2; with `--base`, a related failing test fails through the impact gate (follow the fixture style of `impact-gate.test.mjs`); output tails are bounded and a planted secret canary is redacted; **parity**: for every fixture the verdict equals `runSliceGates` called directly; explicit `gate` lines override whatever the plan holds, including a plan edited to a weaker gate.
6. Guard (source-read, `clean-code.instructions.md` "Source-read guards"): `describe("Guard: grade.mjs delegates to the orchestrator's gate function")` asserts the source mentions `runSliceGates` and imports neither `runGate` nor `coalesceGateLines`, so no second gate loop can appear.

**Files**: `pforge-mcp/grade.mjs`, `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/tests/grade-slice.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/grade-slice.test.mjs tests/impact-gate.test.mjs tests/constants.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge.ps1","pforge.sh"])if(!/[\/\\]grade\.mjs/.test(fs.readFileSync(f,"utf8")))throw new Error("grade dispatch missing in "+f)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/grade.mjs","utf8");if(!s.includes("runSliceGates")||!s.includes("redactText"))throw new Error("grade.mjs must call runSliceGates and redactText")'
node -e 'const s=require("fs").readFileSync("pforge-mcp/capabilities/schemas.mjs","utf8");if(!/\n\s*"?grade"?:\s*\{/.test(s))throw new Error("grade not registered in CLI_SCHEMA")'
node pforge-mcp/server.mjs --check
```

### Slice 2 — Disposable, leak-proof replay clones [sequential]

**Depends On**: none
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`
**Contract Refs**: `C-102@r1` (`## Shared Contract`, clone isolation)
**Decision Refs**: `D1@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; replay clone, contaminated)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A10, A12 and A13, **Scope Contract → Forbidden**, Required Decision D1, **Security Posture** 1, 3 and 7, then this slice's Context Files. Read `pforge-mcp/worktree-manager.mjs` (`gitLongPathArgs`, `sanitizeComponent`) and the dirty-state helpers in `pforge-mcp/orchestrator/git-safety.mjs`. Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/bench/clone.mjs`; every git call is `spawnSync("git", [...args])` with `gitLongPathArgs()`, never a shell string:
   - `resolveWorkRoot(projectDir, config)`: default `<os tmp>/pforge-bench/<12 hex of sha256(projectDir)>`; refuses a work root that is not absolute or that sits inside the project's working tree (test runners and indexers would scan the clones).
   - `createReplayClone({ source, baseSha, solutionSha, workRoot, caseId, setupCommand })`: `git clone --local --no-checkout`, then `git checkout -b bench/<caseId> <baseSha>`, remove every remote, delete every ref except that branch (packed refs and tags included), `git reflog expire --expire=now --all`, `git gc --prune=now`, then `assertNoLeak(clone, solutionSha)`: `git cat-file -e <solutionSha>` must fail and `git rev-list --all` must not list it, otherwise it throws `ReplayLeakError`. It sets a local `user.name` and `user.email` and disables `commit.gpgsign` so a worker's commit cannot fail on identity or signing, copies `.forge.json` from the source working tree when one exists, **never copies `.forge/`**, and runs `setupCommand` through `runGate` (its allow-list and timeout) when one is configured.
   - `createVerificationClone({ source, workRoot, caseId })`: a plain `git clone --local`, used only to check cases (Slice 3) and never handed to a worker.
   - `snapshotRepoState(dir)`: `{ head, branch, refsHash, statusHash }`, to prove a run left a repository untouched.
   - `removeReplayClone(path, { workRoot })`: refuses any path outside the work root (resolved; case-insensitive on Windows), clears read-only pack files on Windows and retries.
3. Tests `bench-clone.test.mjs` on a temporary source repository with three commits (base, solution, later): the clone's HEAD is the base and its tree equals the base; the solution and the later commit are **absent** (`git cat-file -e` fails, `git rev-list --all` lacks them); there are no remotes; the source path appears nowhere in `.git/config` or `.git/logs`; **negative control**: a plain `git clone --local` plus a checkout of the base leaves the solution reachable and `assertNoLeak` throws on it, proving the check can fail; the source repository's snapshot is identical before and after; `removeReplayClone` refuses a path outside the work root and removes a clone containing read-only files; a work root inside the source tree is refused; `.forge.json` is copied and `.forge/secrets.json` never is; on win32 the git arguments include `core.longpaths=true` (inject the platform).

**Files**: `pforge-mcp/bench/clone.mjs`, `pforge-mcp/tests/bench-clone.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/bench-clone.test.mjs tests/worktree-manager.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/clone.mjs","utf8");for(const n of ["assertNoLeak","ReplayLeakError","--prune=now","gitLongPathArgs","createVerificationClone","snapshotRepoState"])if(!s.includes(n))throw new Error("clone.mjs missing "+n)'
```

### Slice 3 — The case store: `pforge bench build`, `list`, `show`, `clean` [sequential]

**Depends On**: Slice 2
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-102@r1` (`## Shared Contract`, Case)
**Decision Refs**: `D1@r1`, `D3@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; accepted slice, case, held-out plan)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A1, A2, A3, A7, A8 and A9, **Scope Contract → Forbidden**, Required Decisions D1 and D3, **Shared Contract → Case**, then this slice's Context Files. Read a real `slice-<n>.json` and `run.json` under `.forge/runs/`, `pforge-mcp/bench/clone.mjs`, `parseSlices` and `isManualGateSlice` in `pforge-mcp/orchestrator/plan-parser.mjs`, and `coalesceGateLines` in `pforge-mcp/orchestrator/gate-runner.mjs`. Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/bench/cases.mjs`, discovery. A candidate is a `.forge/runs/*/slice-*.json` with `status === "passed"` and `autoCommit.committed === true`. Resolve the commits per A1: the solution is `autoCommit.sha`, and the base is the parent of `absorbedCommits[0].sha` when any commits were absorbed and `<sha>^` otherwise. `raceDetected` is informational and does not exclude a slice (for a worker commit it only means more than one commit); what matters is that both commits exist (`sha-missing`), that the range is a linear chain (`git rev-list --merges <base>..<solution>` is empty, otherwise `not-linear`) and that a base can be resolved (`ambiguous-commits`). The plan path from `run.json` (absolute, possibly a Windows path) becomes a repo-relative POSIX path, and the slice is read from the plan **as it was at the base commit** (`git show <base>:<plan>`; `plan-missing-at-base`) with `parseSlices`; a slice with no gate (`no-gate`) or a manual gate (`manual-gate`) is excluded. The frozen gate is `coalesceGateLines(slice.validationGate)`, and `sliceHash` is the sha256 of the slice's tasks, scope and gate text. The module also exports `isHeldOut(plan, percent = 20)`, true when `parseInt(sha256(<plan path>).slice(0, 8), 16) % 100` is below `percent`: the stable held-out partition of D5, used by `bench run --held-out` (Slice 4) and `train export` (Slice 10).
3. In the same module, `checkCaseHealth`, run on **one verification clone** that no worker ever sees: check out the base (and run `bench.setupCommand` if set); the orchestrator dry run (`node <repo>/pforge-mcp/orchestrator.mjs --run <plan> --only-slices <n> --dry-run --manual-import`) must succeed (`replay-preflight-failed` otherwise, which catches lock-hash drift and unrunnable gates); run the frozen gate, which **must fail** (`gate-passes-at-base`: a gate that already passes cannot tell a solution from nothing); check out the solution (re-running setup when a lockfile differs); the gate **must pass twice** (`gate-fails-at-solution`, `flaky-gate`). Gate lines run through `runGate`, so the allow-list and timeout apply (`setup-failed` and `timeout` are the remaining reasons). A passing case is written to `.forge/bench/cases/<caseId>.json` with its `health` block, its `diffstat` (`git diff --shortstat <base> <solution>`) and its `origin` (run id, model, attempts, cost and duration from the slice result); every excluded candidate goes to `.forge/bench/excluded.json` with its reason, so a rerun does not redo it.
4. New `pforge-mcp/bench/cli.mjs`: `pforge bench build [--limit N] [--plan <file>] [--dry-run] [--refresh]`, `bench list`, `bench show <case>` and `bench clean [--all]`. `build` is incremental (existing cases are kept; `--refresh` re-checks their health); `--dry-run` lists candidates and reasons without cloning anything; output is bounded (the list shows at most 50 with `truncated`) and an empty result explains itself ("Searched N runs: no accepted slice with a worker commit …"). It prints the number of cases, the minimums D3 requires and the retention caveat: run directories are pruned at `maxRunHistory` 50 runs or `maxRunAgeDays` 30 days (A2), cases persist once built, and raising those limits keeps more candidates. If at least half of the candidates are excluded for environment reasons (`setup-failed`, `timeout`, `gate-fails-at-solution`) it prints the dominant reason and exits 1 (Stop Conditions).
5. Register `bench` in `CLI_SCHEMA` (with a `description`) and add the dispatch to `pforge.ps1` and `pforge.sh`: it runs `pforge-mcp/bench/cli.mjs` directly, and one help line in each shell points at `pforge bench --help`, which the module generates from its own subcommand registry, so later slices add subcommands without touching the shells again.
6. Tests `bench-cases.test.mjs` on a temporary git project with fake `.forge/runs` records and injected clone and gate runners: a worker-committed slice with absorbed commits (base from the first absorbed commit), a worker slice with several commits and `raceDetected` true (still a case when the chain is linear), an orchestrator-committed slice with no absorbed commits (base `<sha>^`), an orchestrator commit on top of absorbed commits, a merge commit in the range, a missing sha, no gate and a manual gate each give the expected case or exclusion reason; a gate that passes at the base is excluded; a gate that fails at the solution is excluded; a flaky gate is excluded; the frozen gate comes from the plan at the base commit even when the working-tree plan differs; an incremental rebuild keeps cases and does not re-run health; `caseId` is stable; `isHeldOut` is stable across calls and its share of plans tracks the percentage; the list is bounded with a message when empty; the environment-failure stop triggers.
7. Dogfood (no model spend): run `node pforge-mcp/bench/cli.mjs build --dry-run` on this repository and record the candidate count and the exclusion reasons in the slice retro.

**Files**: `pforge-mcp/bench/cases.mjs`, `pforge-mcp/bench/cli.mjs`, `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/tests/bench-cases.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/bench-cases.test.mjs tests/bench-clone.test.mjs tests/constants.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge.ps1","pforge.sh"])if(!/[\/\\]bench[\/\\]cli\.mjs/.test(fs.readFileSync(f,"utf8")))throw new Error("bench dispatch missing in "+f)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/capabilities/schemas.mjs","utf8");if(!/\n\s*"?bench"?:\s*\{/.test(s))throw new Error("bench not registered in CLI_SCHEMA")'
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/cases.mjs","utf8");for(const n of ["absorbedCommits","gate-passes-at-base","flaky-gate","replay-preflight-failed","sliceHash","isHeldOut"])if(!s.includes(n))throw new Error("cases.mjs missing "+n)'
```

### Slice 4 — Replays and spend control: `pforge bench run` and the instruction-load probe [sequential]

**Depends On**: Slice 3
**Requires**: D2 and D10 approved
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-102@r1` (`## Shared Contract`, Replay result/CLI/store)
**Decision Refs**: `D1@r1`, `D2@r1`, `D10@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; replay clone, grade, contaminated)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A2, A3, A5, A6, A10, A11, A13 and A15, **Scope Contract → Forbidden**, Required Decisions D1, D2 and D10, **Security Posture**, then this slice's Context Files. Read `estimateSlice` in `pforge-mcp/cost-service.mjs`, `pforge-mcp/secrets.mjs`, `pforge-mcp/orchestrator/run-isolation.mjs`, `_cliParseRunOptions` in `pforge-mcp/orchestrator/run-plan.mjs` and `pforge-mcp/orchestrator/worker-spawn.mjs` (how a worker finds its credentials). **Re-verify** whether the Copilot CLI and the SDK support an isolated config and session directory that keeps authentication, and how each decides folder trust; record what you checked and the date in the slice retro. If a supported isolated session store exists, use it for replays; if not, record the residual risk (A13) in the retro and in `docs/LEARNING-LOOP.md` (Slice 13). Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/bench/run.mjs`, planning and spend control. A **variant** is `{ id, label, model?, worker?, quorum?, config?, assets? }`: `config` is a JSON object merged into the clone's `.forge.json`; `assets` is a list of `{ path, op: "remove" | "replace", content? }` restricted to D8's paths. `--variants` takes a comma list (`baseline` or a model name) or a JSON file with at most 10 variants. The plan is cases (a seeded sample of `--cases N`, default all; or `--held-out`, the cases of held-out plans per `isHeldOut` in `bench/cases.mjs`, D5) × variants × repeats (`--repeats`, default `bench.repeats`). Each replay is estimated with `estimateSlice` on the source plan, falling back to the case's recorded original cost, and the report says which. Without `--yes` **and** `--budget <usd>` the command prints the estimate and exits without spending (dry run is the default). Actual cost is summed after every replay; a replay whose estimate exceeds what is left is not started; the run stops at the cap with a clear message.
3. In `run.mjs`, replay execution, serial:
   - Create a leak-proof clone (Slice 2), apply the variant, then spawn `process.execPath` with `<this repository>/pforge-mcp/orchestrator.mjs --run <clone plan> --mode auto --only-slices <n> --manual-import --manual-import-reason "bench replay" --no-tempering` plus `--model`, `--worker` and quorum flags from the variant (`--no-quorum` unless the variant sets quorum), with `cwd` set to the clone, so the **current** orchestrator is the one under test (A3).
   - The child's environment is built from an **allow-list** (`PATH`, `HOME`, `USERPROFILE`, `APPDATA`, `LOCALAPPDATA`, `TEMP`, `TMP`, `SystemRoot`, `COMSPEC`, `SHELL`, `LANG` and `LC_*`, proxy variables, and the Copilot and GitHub credentials the workers need) plus `PFORGE_RUN_ISOLATION=none` plus the declared secrets (`KNOWN_SECRETS`) resolved with `loadSecretFromForge` in the **source** project and passed through the environment only, never written to a file. `PWD`, `OLDPWD` and `INIT_CWD` are removed or set to the clone, so no variable names the source repository. The child is killed after `bench.timeoutMinutesPerCase`.
   - After the worker exits, grade **independently** with `gradeSlice` (Slice 1) against the clone using the case's **frozen** gate lines, never the clone's plan, which a worker could edit. Harvest `cost_usd`, `duration`, `attempts`, tokens and `model` from the clone's `slice-<n>.json`. A timeout, an authentication failure or an infrastructure error is `errored`, never `failed`.
   - **Contamination (soft)**: flag `suspected` when the slice log mentions the solution sha (full or short) or a path of the source repository. Count and report it; never drop a result silently.
   - Take `snapshotRepoState(source)` before the run and compare after every replay. Any difference stops the run immediately and names what changed (HEAD, refs or working tree): the bench cannot tell a replay that touched the repository from you committing during a long run, so it stops conservatively; if the change was yours, `--resume` continues from a fresh snapshot (Stop Conditions).
   - Resumable: results are written one file per replay under `.forge/bench/runs/<runId>/results/<variant>/<case>-<repeat>.json` (bounded; `error` at most 1 KB, passed through `redactText`) with `plan.json` holding the variants, cases, seed, budget, estimate and probe results; `--resume <runId>` skips finished replays; clones are removed after each replay unless `--keep`.
4. New `pforge-mcp/bench/probe.mjs` and `pforge bench probe [--model <m>]`: in a throwaway git repository under the work root (never the user's project), place two canaries, one in `.github/copilot-instructions.md` and one in `.github/instructions/bench-canary.instructions.md` with `applyTo: "**"`, each asking the worker to end its reply with a distinct random token; run a trivial one-slice plan through the same replay path and read the slice log. Record `{ repoInstructions, pathInstructions, worker, model, folder }`. `bench run` runs the probe once per distinct worker and model among its variants and stores the result; if **neither** canary loads it prints that workers did not load repository instructions in the bench folder, what the operator could change in their own Copilot configuration (for example trusting the work root; this phase changes no trust, P63-D12), and requires `--allow-no-instructions` to continue.
5. Config: add the `bench` object (`workRoot`, `setupCommand`, `repeats`, `timeoutMinutesPerCase`, `minCases`, `minPlans`, `margin`) to `CONFIG_SCHEMA` in `capabilities/schemas.mjs` with a `type` and description for the object and each property (`tests/constants.test.mjs` requires a `type`), and add `loadBenchConfig(projectDir)` to `run.mjs`, which validates ranges and falls back to the defaults in Shared Contract.
6. Add the `run` and `probe` subcommands to `pforge-mcp/bench/cli.mjs`; the shells are unchanged.
7. Tests `bench-run.test.mjs` with injected spawn, grade and estimate stubs (no model spend, no real orchestrator): the dry run is the default and spawns nothing; `--yes` without `--budget` refuses; the budget stops the run and an over-budget replay is not started; `--resume` skips finished replays; the child environment omits a planted canary variable and a variable holding the source path, and holds a declared secret only in the environment, never in any artifact; grading uses the frozen gate even when the "worker" edited the clone's plan to pass; a main-repository snapshot mismatch aborts with the changed part named, and `--resume` continues from a fresh snapshot; a log mentioning the solution sha flags `suspected`; `errored` replays are excluded from the pass-rate denominator and counted; probe parsing (both canaries, one, none) and the `--allow-no-instructions` gate; config validation and defaults.
8. **MANUAL (operator):** with the cheapest available model, run `pforge bench probe`, then `pforge bench run --variants baseline --cases 2 --budget 5 --yes` on real accepted slices. Record each replay's cost, the probe result and any leak or contamination flag in the slice retro. If the probe shows the Copilot CLI worker ignores repository instructions in the bench folder, record that finding for D10 and the guide. No gate depends on this task.

**Files**: `pforge-mcp/bench/run.mjs`, `pforge-mcp/bench/probe.mjs`, `pforge-mcp/bench/cli.mjs`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/tests/bench-run.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/bench-run.test.mjs tests/bench-cases.test.mjs tests/bench-clone.test.mjs tests/grade-slice.test.mjs tests/constants.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/run.mjs","utf8");for(const n of ["PFORGE_RUN_ISOLATION","--only-slices","--no-tempering","estimateSlice","snapshotRepoState","gradeSlice","redactText"])if(!s.includes(n))throw new Error("run.mjs missing "+n)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/probe.mjs","utf8");for(const n of ["copilot-instructions","applyTo","repoInstructions","pathInstructions"])if(!s.includes(n))throw new Error("probe.mjs missing "+n)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/capabilities/schemas.mjs","utf8");for(const n of ["minCases","minPlans","timeoutMinutesPerCase"])if(!s.includes(n))throw new Error("bench config key missing: "+n)'
node -e 'const p=JSON.parse(require("fs").readFileSync("pforge-mcp/package.json","utf8"));for(const k of Object.keys(p.dependencies||{}))if(/azure|foundry|openai|statistics|jstat|mathjs/i.test(k))throw new Error("unexpected dependency: "+k)'
```

### Slice 5 — Statistics and reports: `pforge bench report` and `compare` [sequential]

**Depends On**: Slice 4
**Context Files**: `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-102@r1` (`## Shared Contract`, Verdict)
**Decision Refs**: `D3@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; case, proposal)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, Required Decision D3, **Shared Contract → Replay result** and **Verdict**, then this slice's Context Files. Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/bench/stats.mjs`, pure, deterministic functions with no I/O, no randomness and no dependency: `tQuantile(p, df)` (via the regularized incomplete beta function), `clusterMeanDifference(values, clusterOf, confidence)` returning `{ mean, se, ci, clusters, df }` with the cluster-robust estimator of D3 (per-plan totals `D_k`, residuals `e_k = D_k − mean × n_k`, variance `K/(K−1) × Σ e_k² / N²`, interval `mean ± t(K−1) × se`), `clusterRatioDifference(...)` for cost per accepted slice (the same estimator linearized for the difference of two ratios of totals), and `summarizeComparison({ a, b, config, confidence })`, where `confidence` defaults to 0.95 and Slice 8 passes an adjusted level, returning the Verdict object. A case's outcome is its mean pass over non-errored repeats; a case with only errored replays on either side is excluded and counted. Metrics: pass rate (difference and interval), first-pass rate (a replay that passed with `attempts === 1`), cost per accepted slice (the cost of non-errored replays, failures included, divided by accepted replays, per arm; the difference and its interval), median duration (descriptive, no interval). Verdict rules exactly as D3: `insufficient-evidence` below `bench.minCases` or `bench.minPlans` (counts only, no interval), otherwise `b-better`, `a-better`, `equivalent` or `inconclusive`; `casesNeeded = ceil((1.645 × max(sd, 0.3) / margin)²)` from the observed paired standard deviation, with `equivalent` and `bNonInferior` also requiring `cases ≥ casesNeeded`; a "ceiling" note in the message when both arms pass at least 95 % (the cases may be too easy to separate the variants); `mustPassRegressions` (cases that `a` passed in every repeat and `b` failed in every repeat, at most 10 with their titles); `errored` and `contaminationSuspected` counts; a plain-language `message` that also states what the verdict does **not** show (it measures these cases under these settings, with cold-start replays and the gate as the only judge).
3. New `pforge-mcp/bench/report.mjs`: `pforge bench report [--run <id|latest>] [--json]` prints a per-variant table and each variant against the baseline (at most 10 variants and 10 regressions, with `truncated`), and writes `report.json` and `report.md` into the run directory. `pforge bench compare <runA> <runB> [--variant <id>]` compares the same variant across two runs, paired by case, which is the regression-benchmark use: after changing the orchestrator, a prompt or an asset, replay the baseline again and compare. Cases present in only one run are listed and ignored. An empty run explains itself.
4. Add the `report` and `compare` subcommands to `pforge-mcp/bench/cli.mjs`; the shells are unchanged. The metric names match the Phase-63 scorecard; nothing is imported from it.
5. Tests `bench-stats.test.mjs`: `tQuantile` matches reference values (df 1 → 12.706, df 4 → 2.776, df 9 → 2.262, df 29 → 2.045 at 0.975, df 9 → 3.250 at 0.995, and 1.960 for a very large df); the cluster-robust estimator equals a hand-computed example; the output is identical for identical input (no randomness); identical outcomes give `equivalent` or `inconclusive` according to n; a clear improvement gives `b-better`; a clear regression gives `a-better`; below `minCases` or `minPlans` gives `insufficient-evidence` with no interval claim; **30 cases from 2 plans stay `insufficient-evidence`** (clustering, not case count); **a small run in which both arms pass every case is neither `equivalent` nor non-inferior** (the standard-deviation floor); errored replays are excluded from denominators and counted; `casesNeeded` grows as the margin shrinks; must-pass regressions are listed and bounded; the cost difference and its interval are computed on plan clusters; `compare` pairs by case id and lists unmatched cases; a `confidence` of 0.99 gives a wider interval than 0.95 on the same data; **calibration**: 300 simulated A/A experiments drawn from a seeded generator inside the test (the same true pass rate in both arms), once with 40 cases in 8 equal plans and once with one plan holding a third of the cases, produce no more than 12 % false `a-better` or `b-better` verdicts each, which proves the verdicts do not over-claim; if the bound is not met, fix the estimator and say so in the retro, never loosen the bound.

**Files**: `pforge-mcp/bench/stats.mjs`, `pforge-mcp/bench/report.mjs`, `pforge-mcp/bench/cli.mjs`, `pforge-mcp/tests/bench-stats.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/bench-stats.test.mjs tests/bench-run.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/stats.mjs","utf8");for(const n of ["insufficient-evidence","equivalent","inconclusive","casesNeeded","tQuantile","minPlans","confidence"])if(!s.includes(n))throw new Error("stats.mjs missing "+n);if(/Math\.random/.test(s))throw new Error("stats.mjs must be deterministic")'
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/report.mjs","utf8");for(const n of ["mustPassRegressions","truncated","compare"])if(!s.includes(n))throw new Error("report.mjs missing "+n)'
```

### Milestone B — Evidence-grade model routing

### Slice 6 — Model bake-off and routing proposals [sequential]

**Depends On**: Slice 5
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-102@r1`, `C-103@r1` (`## Shared Contract`, Verdict/Proposal)
**Decision Refs**: `D3@r1`, `D4@r1`, `D8@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; proposal)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A5, **Scope Contract → Forbidden**, Required Decisions D3, D4 and D8, **Shared Contract → Proposal**, then this slice's Context Files. Read `MODEL_PRICING` in `pforge-mcp/cost-service.mjs`, `isRecommendableModel` and `retirementDate` in `pforge-mcp/copilot-models.mjs`, `recommendModel` in `pforge-mcp/orchestrator/model-scoring.mjs` (the observational rule this evidence supplements) and the `modelRouting` block in `pforge-mcp/capabilities/schemas.mjs`. Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/bench/proposals.mjs`. `buildModelVariants({ candidates, baseline })` makes one variant per candidate plus a baseline (the project's current `modelRouting.execute`, or `auto` when unset). A candidate must be known to `MODEL_PRICING` and pass `isRecommendableModel`; an unknown or retired candidate is refused with the reason. **No model name is hardcoded**: the operator names the candidates.
3. In the same module `writeProposal({ kind, evidence, changes })` (generic: Slices 8 and 9 reuse it) and `proposeRouting(report, { config })`, which returns a proposal **only** under D3's rule (`b-better`, or `bNonInferior` with the interval of the cost-per-accepted-slice difference entirely below 0) and otherwise `{ proposal: null, why }` with the verdict, the counts and `casesNeeded`. A routing proposal changes `modelRouting.execute` in `.forge.json`, records its evidence (run id, verdict, intervals and confidence, cases, plans, cost difference, probe result, contamination count) and the `beforeSha256` of `.forge.json`, and is written to `.forge/bench/proposals/<id>.json`. Nothing else changes.
4. In the same module `applyProposal(proposal, { yes })`: a dry run by default that prints the exact diff; with `--yes` it re-validates the evidence against D3, refuses a stale target (current hash differs from `beforeSha256`), refuses any path outside D8's allowed set (`docs/plans/PROJECT-PRINCIPLES.md`, plans, hooks, agent files, `AGENTS.md` and code are all refused; `.forge.json` is allowed only for the `modelRouting.execute` path), writes atomically (temporary file plus rename), **never commits**, and appends the id, time, path and before and after hashes to `.forge/bench/applied.jsonl`.
5. Add `pforge bench models --candidates <m1,m2,..> [--baseline <m>] [--cases N | --held-out] --budget <usd> [--yes]` and `pforge bench apply <proposal> [--yes]` to `pforge-mcp/bench/cli.mjs`: `models` builds the variants and delegates to `bench run`; after the run it prints the verdicts and either a proposal or why there is none. Print the controlled result **next to** what `recommendModel` would choose from observational history, each labelled and with its sample size, so a disagreement is visible. The shells are unchanged.
6. Tests `bench-proposals.test.mjs`: a proposal only for `b-better` and for non-inferior-and-cheaper; none for `insufficient-evidence` or `inconclusive`, with the reason; an unknown or retired candidate is refused; apply is a dry run by default; a stale hash is refused; a governed path is refused (each of the D8 exclusions); the write is atomic; apply never commits (the git status shows only the target file); the evidence is re-validated at apply time; `applied.jsonl` is written; a proposal contains no secret (planted canary).

**Files**: `pforge-mcp/bench/proposals.mjs`, `pforge-mcp/bench/cli.mjs`, `pforge-mcp/tests/bench-proposals.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/bench-proposals.test.mjs tests/bench-stats.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/proposals.mjs","utf8");for(const n of ["beforeSha256","PROJECT-PRINCIPLES","isRecommendableModel","applied.jsonl","writeProposal","applyProposal"])if(!s.includes(n))throw new Error("proposals.mjs missing "+n)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/cli.mjs","utf8");for(const n of ["models","apply"])if(!s.includes(n))throw new Error("bench cli missing "+n)'
```

### Milestone C — Asset scan, ablation and an optional rewrite

### Slice 7 — `pforge assets scan` (static, deterministic, read-only) [sequential]

**Depends On**: none
**Requires**: D8 approved
**Context Files**: `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-103@r1` (`## Shared Contract`, asset scan/proposal)
**Decision Refs**: `D7@r1`, `D8@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; proposal)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A6 and A8, **Scope Contract → Forbidden**, Required Decision D8, then this slice's Context Files. Read `NEVER_UPDATE` in `pforge-mcp/update-plan.mjs`, `listAutoSkills` in `pforge-mcp/memory.mjs`, `matchScopeGlob` in `pforge-mcp/orchestrator/scope-match.mjs`, `pforge-mcp/copilot-models.mjs`, `loadModelPerformance` and `aggregateModelStats` in `pforge-mcp/orchestrator/forge-io.mjs`, and what `pforge check` already validates about instruction files, so this scan adds checks about meaning and does not repeat checks about structure. Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/asset-scan/inventory.mjs`: a read-only inventory of `.github/copilot-instructions.md`, `.github/instructions/**/*.instructions.md` (frontmatter `applyTo`, `description`), `.github/skills/**/SKILL.md`, `.github/agents/*.agent.md`, `.github/prompts/*.prompt.md` and `.forge/skills-auto/*.md`. Each entry is `{ path, kind, bytes, tokens, applyTo, alwaysLoaded }` with `tokens = ceil(characters / 4)` (an estimate, labelled as one) and `alwaysLoaded` true for the copilot-instructions file and any instruction whose `applyTo` is `**` or `**/*`. Files come from `git ls-files`, falling back to a bounded directory walk (skipping `node_modules`, `.git` and `.forge`) outside a git repository.
3. New `pforge-mcp/asset-scan/checks.mjs`, pure functions over the inventory, the file list, the parsed plans and the config. Each finding is `{ rule, severity: "error" | "warning" | "info", path, line?, message, evidence }`:
   - `dead-reference`: an asset names a repository path (a backticked path or a link target with a known file extension, outside fenced code blocks, not a URL, glob, placeholder or runtime path such as `.forge/` or `.vscode/`) that does not exist.
   - `plan-context-missing`: a slice's `Context Files` entry in a plan directly under `docs/plans/` (not `archive/` or `cleanup-findings/`; read with `parsePlan` and `slice.contextFiles`) does not exist. This is the defect class that was found by hand in Phase-63's own draft.
   - `unreachable-instruction`: an `applyTo` glob (comma lists allowed) matches no project file.
   - `always-loaded-budget`: the sum of always-loaded tokens above a reporting threshold (default 8,000, reported and not enforced), with the five largest contributors.
   - `duplicate-rules`: a normalized line (case and whitespace folded, at least 12 words) that appears in two or more assets, with the paths and line numbers.
   - `skill-never-reused`: an auto-skill with `reuseCount` 0 created more than 30 days ago.
   - `model-config`: a model named in `modelRouting` or the escalation chain that `MODEL_PRICING` does not know, that is retired, or whose `retirementDate` is within 90 days; plus a table of at most 10 models from observational history with their sample sizes, labelled "observational: `pforge bench models` gives controlled evidence".
4. New `pforge-mcp/asset-scan/cli.mjs`: `pforge assets scan [--json] [--fail-on error|warning] [--project-dir <dir>]`. It writes nothing except its own report under `.forge/assets-scan/<timestamp>.json` (it keeps the newest 10), is bounded (the top 25 findings per rule, with `truncated`), explains an empty result, and exits 0 unless `--fail-on` finds a finding at or above that severity (then 1).
5. Register `assets` in `CLI_SCHEMA` (with a `description`) and add the dispatch to `pforge.ps1` and `pforge.sh`, running `pforge-mcp/asset-scan/cli.mjs` directly, with one help line in each shell.
6. Tests `asset-scan.test.mjs` on fixture projects built in temporary directories: every rule fires on a planted defect and stays silent on a clean twin; `plan-context-missing` fires for a slice that names an instruction file that is absent; output is deterministic and ordered; `tokens` equals `ceil(characters / 4)`; the scan changes nothing but its own report (snapshot the tree before and after); `--fail-on` exit codes; bounded output with `truncated`; an empty project explains itself.
7. Dogfood: run `node pforge-mcp/asset-scan/cli.mjs scan --json` on this repository, record the count per rule in the slice retro, and triage the real findings (fix a trivial one only if it is inside this slice's scope; otherwise list it). No gate depends on the counts.

**Files**: `pforge-mcp/asset-scan/inventory.mjs`, `pforge-mcp/asset-scan/checks.mjs`, `pforge-mcp/asset-scan/cli.mjs`, `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/tests/asset-scan.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/asset-scan.test.mjs tests/constants.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge.ps1","pforge.sh"])if(!/[\/\\]asset-scan[\/\\]cli\.mjs/.test(fs.readFileSync(f,"utf8")))throw new Error("assets dispatch missing in "+f)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/asset-scan/checks.mjs","utf8");for(const n of ["dead-reference","plan-context-missing","unreachable-instruction","always-loaded-budget","duplicate-rules","skill-never-reused","model-config","retirementDate"])if(!s.includes(n))throw new Error("checks.mjs missing "+n)'
node pforge-mcp/asset-scan/cli.mjs scan --json
```

### Slice 8 — `pforge bench ablate`: measure what each asset is worth [sequential]

**Depends On**: Slice 5, Slice 7
**Requires**: D8 and D10 approved
**Context Files**: `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-103@r1` (`## Shared Contract`, asset/proposal boundary)
**Decision Refs**: `D3@r1`, `D4@r1`, `D8@r1`, `D10@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; proposal, grade)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A6, A11 and A13, **Scope Contract → Forbidden**, Required Decisions D3, D8 and D10, then this slice's Context Files, and read `pforge-mcp/bench/run.mjs`, `pforge-mcp/bench/stats.mjs` and `pforge-mcp/bench/proposals.mjs`. Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/bench/ablate.mjs` and `pforge bench ablate [--assets <paths> | --top N] [--cases N] --budget <usd> [--yes]`. Candidates are D8 assets named with `--assets` or, with `--top` (default 5, at most 10), the largest always-loaded assets from the scan (Slice 7). Each candidate becomes a "remove this asset" variant, plus the baseline, run through `bench run`: no second harness. **It refuses to run unless the instruction probe (Slice 4) shows repository instructions load in the bench folder**, and says why: measuring an instruction the worker never sees measures nothing (D10); `--allow-no-instructions` does not override this.
3. Multiple comparisons: with k assets compared, each removal is judged at an adjusted confidence of `1 − 0.05 / k` (Bonferroni) by calling `summarizeComparison` with its `confidence` argument. An asset whose removal is non-inferior at that level is a **removal candidate**; one whose removal makes the baseline better is reported as **needed**; otherwise **unknown (not enough evidence)**. Candidates are then **confirmed together**: one extra variant removes all candidates at once and is compared with the baseline, because assets interact. Only a confirmed combined removal produces an `asset-remove` proposal (through `writeProposal`; applied only by `bench apply --yes`), listing the always-loaded tokens it would remove and the evidence.
4. Add the `ablate` subcommand to `pforge-mcp/bench/cli.mjs`; the shells are unchanged.
5. Tests `bench-ablate.test.mjs` with the stub runner: refuses without a passing probe, including with `--allow-no-instructions`; the adjusted confidence widens the interval as k grows; candidate selection from the scan; a proposal needs the combined-removal confirmation; a removal that lowers the pass rate is reported as needed; a proposal targets only D8 paths and a governed path is refused; the output is bounded.

**Files**: `pforge-mcp/bench/ablate.mjs`, `pforge-mcp/bench/cli.mjs`, `pforge-mcp/tests/bench-ablate.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/bench-ablate.test.mjs tests/bench-stats.test.mjs tests/bench-proposals.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/ablate.mjs","utf8");for(const n of ["confidence","repoInstructions","combined","asset-remove","writeProposal"])if(!s.includes(n))throw new Error("ablate.mjs missing "+n)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/stats.mjs","utf8");if(!/confidence/.test(s))throw new Error("stats.mjs must take a confidence argument")'
```

### Slice 9 — `pforge bench rewrite` (optional): one measured rewrite of one asset [sequential]

**Depends On**: Slice 8
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-103@r1` (`## Shared Contract`, asset/proposal boundary)
**Decision Refs**: `D3@r1`, `D4@r1`, `D8@r1`, `D10@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; proposal)

This slice is optional: Milestone C is complete after Slice 8.

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, Required Decisions D4, D8 and D10, **Security Posture** 2, then this slice's Context Files. Find the existing way Plan Forge asks a model a single analysis question: `runAnalysisCli` and `analyzeWithQuorum` behind `pforge analyze` and `pforge diagnose`, and `spawnWorker` with an analysis role in `pforge-mcp/orchestrator/worker-spawn.mjs`. **If no existing entry point fits, stop and report**: this slice must not invent a second model-calling path. Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/bench/rewrite.mjs` and `pforge bench rewrite <asset> --budget <usd> [--yes]`: one D8 asset only (never an agent, plan, hook or governed file). A dry run by default; with `--yes` it asks an analysis-role model for **one** shorter rewrite, sending only the asset text through `redactText`, and the model call counts against the budget. A deterministic **normative-line guard** runs before any replay: every normative line of the original (a line containing MUST, MUST NOT, NEVER, ALWAYS, "Do not" or "forbidden", case-insensitive, and every fenced command block) must appear verbatim in the rewrite, otherwise the rewrite is rejected and nothing further is spent.
3. A surviving rewrite becomes a "replace asset" variant compared with the baseline through `bench run`, under the same probe requirement as Slice 8. A proposal (`asset-replace`, through `writeProposal`) results only when the rewrite is non-inferior **and** has fewer tokens. It is never applied here.
4. Add the `rewrite` subcommand to `pforge-mcp/bench/cli.mjs`; the shells are unchanged.
5. Tests `bench-rewrite.test.mjs` with a stub model: the guard rejects a rewrite that drops a MUST line or a fenced command, and accepts one that keeps them; an agent, plan or governed path is refused; the budget is counted; no proposal without non-inferiority and fewer tokens; the asset text is redacted before it is sent (planted canary); it refuses without a passing probe.

**Files**: `pforge-mcp/bench/rewrite.mjs`, `pforge-mcp/bench/cli.mjs`, `pforge-mcp/tests/bench-rewrite.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/bench-rewrite.test.mjs tests/bench-ablate.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/bench/rewrite.mjs","utf8");for(const n of ["normative","redactText","asset-replace","writeProposal"])if(!s.includes(n))throw new Error("rewrite.mjs missing "+n)'
```

### Milestone D — Training readiness (D5 must be approved first)

### Slice 10 — `pforge train export`: a verified, redacted, held-out-aware dataset [sequential]

**Depends On**: Slice 3
**Requires**: Phase-63 Slice 12 shipped (`pforge-mcp/redaction.mjs`) and D5 approved
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`, `.github/instructions/clean-code.instructions.md`
**Contract Refs**: `C-103@r1` (`## Shared Contract`, Training row)
**Decision Refs**: `D5@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; case, held-out plan)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A14, **Scope Contract → Forbidden**, Required Decision D5, **Security Posture** 5, **Shared Contract → Training row**, then this slice's Context Files. Read `pforge-mcp/redaction.mjs` and `pforge-mcp/bench/cases.mjs` (what a validated case holds). Treat the plan sections as binding; on conflict stop and report.
2. New `pforge-mcp/train/export.mjs` and `pforge train export [--include-content] [--min-examples N] [--held-out-percent 20] [--max-row-kb 64]`:
   - Rows come **only from validated bench cases** (gate fails at the base and passes at the solution twice), so every row is verified.
   - **Held-out partition**: a plan is held out when `isHeldOut(<plan path>, --held-out-percent)` from `pforge-mcp/bench/cases.mjs` is true (default 20). Its cases are never exported, so a tuned model can be judged with `bench run --held-out`. The rule is stable across runs.
   - A row's user message holds the slice title, tasks, scope and gate from the plan **at the base commit** and the **pre-change content** of every file the solution touched; its assistant message is the solution's unified diff. All of it is read from the **source** repository's git objects (`git show`, `git diff <base> <solution>`), never from a replay clone.
   - Excluded files: `.env*`, key and certificate files, `secrets.*`, lockfiles, binaries, images, and generated or vendored paths (`node_modules`, `dist`, `build`, `.forge`). A row above `--max-row-kb` is dropped and counted.
   - A row whose solution diff touches a path **outside the slice's scope** (its `**Files**` list, matched with `matchScopeGlob`) is dropped and counted as `out-of-scope`: the orchestrator fails a slice for scope only when its whole diff is outside (Phase-63 A9), so a mixed diff can carry unrelated changes into a training row. A slice that declares no scope is kept.
   - **Fail-closed redaction**: a row in which `redactText` would change any user or assistant text is **dropped**, not scrubbed (a scrubbed patch no longer applies), and counted as `secret-hit`.
   - A 90/10 train and validation split, stable by `parseInt(sha256(<plan path>).slice(8, 16), 16) % 10 === 0` for validation.
   - Without `--include-content` it writes only `manifest.json` (counts and exclusion reasons) and no rows, and says so. Below `--min-examples` (default `train.minExamples`, 100) it writes no rows and states how many examples are missing.
   - Output is confined to `.forge/train/<exportId>/` (`train.jsonl`, `validation.jsonl`, `manifest.json`). The manifest holds counts, exclusion reasons, the partition rule, the redaction version and the included case ids, and **never repository content**.
3. New `pforge-mcp/train/cli.mjs` (the `export` subcommand; Slices 11 and 12 add the others) with dispatch in `pforge.ps1` and `pforge.sh` running it directly and one help line in each shell; register `train` in `CLI_SCHEMA` with a `description`.
4. Tests `train-export.test.mjs` on a temporary source repository with fake cases: a held-out plan never appears; a row with a secret in the diff or in the file context is dropped, not scrubbed; the default writes no rows; `--min-examples` refuses below the minimum with a count; the split is stable across two runs; every row is valid JSON with the three-role shape; excluded file kinds and oversize rows are dropped and counted; a row whose diff touches a path outside the slice's scope is dropped as `out-of-scope` and an unscoped slice is kept; the manifest holds no content (planted canary absent); the output stays inside `.forge/train/<id>/`; a guard that `export.mjs` never imports `bench/clone.mjs` (rows come from the source's objects).

**Files**: `pforge-mcp/train/export.mjs`, `pforge-mcp/train/cli.mjs`, `pforge.ps1`, `pforge.sh`, `pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/tests/train-export.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/train-export.test.mjs tests/constants.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge.ps1","pforge.sh"])if(!/[\/\\]train[\/\\]cli\.mjs/.test(fs.readFileSync(f,"utf8")))throw new Error("train dispatch missing in "+f)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/train/export.mjs","utf8");for(const n of ["redactText","isHeldOut","minExamples","secret-hit","out-of-scope"])if(!s.includes(n))throw new Error("export.mjs missing "+n);if(/bench[\/\\]clone/.test(s))throw new Error("export.mjs must not import the replay clone helper")'
node -e 'const s=require("fs").readFileSync("pforge-mcp/capabilities/schemas.mjs","utf8");if(!/\n\s*"?train"?:\s*\{/.test(s))throw new Error("train not registered in CLI_SCHEMA")'
```

### Slice 11 — `pforge train check` and the manual-routes guide [sequential]

**Depends On**: Slice 10
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`
**Contract Refs**: `C-103@r1` (`## Shared Contract`, Training row/export semantics)
**Decision Refs**: `D5@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; held-out plan)

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify the Decision Ledger approval evidence. If a revision is absent, stale, or an upstream dependency changed, stop and reopen transitive dependents before editing.
1. **Orient first (no edits yet):** read **Assumptions** A14 and **Scope Contract → Forbidden**, then this slice's Context Files. **Re-verify** on Microsoft Learn, and cite the pages and the date in the retro: the fine-tuning overview (supported models, training types), the reinforcement fine-tuning page (grader limits), the Programmed Training overview, and the supervised fine-tuning data format (https://learn.microsoft.com/azure/foundry/fine-tuning/overview, https://learn.microsoft.com/azure/foundry/openai/how-to/reinforcement-fine-tuning, https://learn.microsoft.com/azure/foundry/fine-tuning/programmed-training/overview, https://learn.microsoft.com/azure/foundry/openai/how-to/fine-tuning). Write the guide from what the pages say that day, and mark anything you could not verify as research-reported. Stop only if a difference contradicts a claim the code makes (for example the row format).
2. New `pforge-mcp/train/check.mjs` and `pforge train check [--json]`: it prints **facts and prerequisites and never advises training**: example counts (train, validation, held-out) and the exclusion reasons; an estimated token count per row and in total (`ceil(characters / 4)`, labelled an estimate); whether the held-out set is large enough to evaluate a tuned model (at least `bench.minCases` held-out cases from at least `bench.minPlans` plans) and, if not, how many more are needed; a **baseline-first** reminder with the exact command (`pforge bench run --variants baseline --held-out ...`); and a prerequisites list: the owner confirms the code may be sent to the chosen service, the training type's residency (Global and Developer training copy data and weights to another region, A14), the base model's licence, and that a tuned deployment has hosting costs. It states the verified limitations with their dates: Python RFT graders run without network access and cannot run repository tests, and which models support which method (A14).
3. New `docs/integrations/foundry-training.md`: what to do with the export by hand (upload it and submit a supervised job; where reinforcement fine-tuning and Programmed Training fit and why `pforge grade` is the reward function a Programmed Training loop would call, for the open-weight models that support it; how to judge the tuned deployment with `pforge bench run --variants baseline,<deployment> --held-out`); what Plan Forge deliberately does not do (no training service, no auto-deploy, no routing change); every claim carries its verified date, and research-reported items are marked as such.
4. Add the `check` subcommand to `pforge-mcp/train/cli.mjs`; the shells are unchanged.
5. Tests `train-check.test.mjs`: the output never contains a recommendation phrase (test a list: "you should train", "ready to train", "recommend training"); the counts match an export; the held-out sufficiency message in both directions; the `--json` shape; zero cases gives a descriptive message; the baseline-first command is present.

**Files**: `pforge-mcp/train/check.mjs`, `pforge-mcp/train/cli.mjs`, `docs/integrations/foundry-training.md`, `pforge-mcp/tests/train-check.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/train-check.test.mjs tests/train-export.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const s=require("fs").readFileSync("pforge-mcp/train/check.mjs","utf8");for(const n of ["held-out","baseline","residency"])if(!s.includes(n))throw new Error("check.mjs missing "+n)'
node -e 'const s=require("fs").readFileSync("docs/integrations/foundry-training.md","utf8");for(const n of ["held-out","pforge grade","Programmed Training","MAI-Code-1.1-Flash","Global"])if(!s.includes(n))throw new Error("foundry-training.md missing "+n)'
```

## Deferred Milestone E — Optional training-job adapter (approved skip)

### Deferred Slice 12 — Optional Foundry training-job adapter, dry-run by default [not executable in D6@r1]

> **Skipped under approved `D6@r1` on 2026-11-22.** The heading is intentionally not parser-recognized as an execution slice. This specification is retained for a future go decision; it must not be delegated, built, or counted as complete under the current approval. A later owner decision must revise D6 and the dependent contracts before this heading can be changed back to an executable slice.

**Depends On**: Slice 11
**Requires**: D6 "go"; P63-D1 merged; Phase-63 Slice 13 shipped (`pforge-mcp/foundry/client.mjs`)
**Context Files**: `.github/instructions/security.instructions.md`, `.github/instructions/testing.instructions.md`, `.github/instructions/architecture-principles.instructions.md`
**Contract Refs**: `C-104@r1` (`## Shared Contract`, dormant boundary)
**Decision Refs**: `D5@r1`, `D6@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`; skipped slice)
**Approval Gate**: current approval is skip. STOP if any task or executor tries to implement this deferred section.

Tasks:
0. **Deferred design-context preservation:** do not delegate or execute these tasks. The current `D6@r1` approval is skip; `C-104@r1` is dormant. A new owner-approved D6 revision and dependent-contract revision are required before any worker reads the tasks below as instructions.
1. **Orient first (no edits yet):** read **Assumptions** A14, **Scope Contract → Forbidden**, **Security Posture** 5 and 6, Required Decisions D5 and D6, and P63-D1 (confirm it is merged; if not, stop). **Re-verify** on Microsoft Learn the fine-tuning REST pages and the supported-models table for the base model you target, including preview or general-availability labels and the token scope; cite the pages and the date in the retro. If an API shape or maturity differs from A14, stop.
2. **MANUAL (operator), go or no-go spike before any code:** decide whether a tuned deployment can serve as a Plan Forge **worker** at all: through the SDK provider path (`runSdkSession`'s provider configuration) or the Copilot custom-model preview, run `pforge bench run --variants <deployment> --cases 2 --budget 5 --yes` with a real deployment and record whether the worker completes a slice. If it cannot, **stop the slice**: tuning a model Plan Forge cannot use as a worker has no value here, and the finding goes in the retro. The agent prepares the exact commands and a handoff note, then stops.
3. New `pforge-mcp/foundry/train.mjs`, imported lazily from the CLI path only and using Phase-63's `client.mjs` for authentication (Node `fetch`; no new dependency). `pforge train submit --export <id> --model <base> [--apply]` is a **dry run by default**: it prints the exact request through `redactText` and **never row contents**, only file names, counts and hyperparameters. With `--apply` it uploads `train.jsonl` and `validation.jsonl` and creates the job through the fine-tuning REST API (the exact paths and body as verified in task 1). `pforge train status <job>` reads the job. It obeys P63-D1: off unless `foundry.enabled` and `foundry.projectEndpoint` are set, lazy-imported, `Unavailable` on timeout, 5xx or 401 and never a success, no token in any output. It does **not** evaluate, deploy or change routing: when a job succeeds it prints the manual next steps (deploy, then `pforge bench run --variants baseline,<deployment> --held-out`).
4. Add the `submit` and `status` subcommands to `pforge-mcp/train/cli.mjs`; the shells are unchanged. Add a section to `docs/integrations/foundry-training.md` describing them, the dry-run default and `Unavailable`.
5. Tests `foundry-train.test.mjs` with a fake `node:http` server: the dry run makes no request; `--apply` uploads and then creates the job; `Unavailable` on timeout, 5xx and 401; a planted token canary is absent from every output; row contents never appear in a request preview; it refuses when `foundry.enabled` is false; it refuses an export that has no rows; and the guard that server startup does not import `pforge-mcp/foundry/train.mjs` (a source-read plus an import-graph check of `server.mjs`).

**Files**: `pforge-mcp/foundry/train.mjs`, `pforge-mcp/train/cli.mjs`, `docs/integrations/foundry-training.md`, `pforge-mcp/tests/foundry-train.test.mjs`

**Validation Gate**:
```bash
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run tests/foundry-train.test.mjs tests/train-export.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const fs=require("fs");for(const f of ["pforge-mcp/server.mjs","pforge-mcp/orchestrator.mjs","pforge-mcp/otel-init.mjs"])if(/foundry\/train/.test(fs.readFileSync(f,"utf8")))throw new Error("startup file imports foundry/train: "+f)'
node -e 'const p=JSON.parse(require("fs").readFileSync("pforge-mcp/package.json","utf8"));for(const k of Object.keys(p.dependencies||{}))if(/azure|foundry/i.test(k))throw new Error("new azure/foundry dependency: "+k)'
node -e 'const s=require("fs").readFileSync("pforge-mcp/foundry/train.mjs","utf8");for(const n of ["Unavailable","redactText","dryRun"])if(!s.includes(n))throw new Error("train.mjs missing "+n)'
node -e 'const s=require("fs").readFileSync("docs/integrations/foundry-training.md","utf8");for(const n of ["train submit","Unavailable"])if(!s.includes(n))throw new Error("foundry-training.md missing "+n)'
```

### Milestone F — Docs, schema and retro

### Slice 13 — Docs, directory schema and retro [sequential]

**Depends On**: Slice 1, Slice 2, Slice 3, Slice 4, Slice 5, Slice 6, Slice 7, Slice 8, Slice 10, Slice 11
**Context Files**: `.github/instructions/release-checklist.instructions.md`, `.github/instructions/ai-plan-hardening-runbook.instructions.md`, `.github/instructions/status-reporting.instructions.md`
**Contract Refs**: `C-101@r1`–`C-104@r1` (`## Shared Contract`; C-104 remains dormant)
**Decision Refs**: `D1@r1`–`D10@r1` (`## Required Decisions → Decision Ledger`)
**Language Ref**: `L-002@r1` (`## Domain Language`, whole vocabulary)

Slices 9 and 12 are optional; if either was built, describe it too, and if either was skipped say so in the retro.

Tasks:
0. **Read/verify design context (blocking):** load this slice's exact `Contract Refs`, `Decision Refs`, and `Language Ref` revisions above and verify all D1–D10 approval evidence, including D6's skip of Milestone E. If an upstream decision changed, stop and reopen every transitive dependent before editing.
1. **Orient first (no edits yet):** read **Scope Contract → Forbidden**, **Acceptance Criteria**, then this slice's Context Files.
2. New `docs/LEARNING-LOOP.md`: what the loop is and how it differs from the inner loop; a table of what already existed and what this phase added; the case lifecycle (accepted slice → case → replay → verdict → proposal); how many cases you need (what `insufficient-evidence`, `equivalent` and `inconclusive` mean, `casesNeeded`, and why 20 cases cannot resolve a 10-point margin); **validity threats**: cold-start replays (no auto-skills or trajectories), the gate as the only judge and gate-gaming, contamination and what is and is not detected (A13), the instruction-load probe and folder trust (D10), and production versus replay; spend control (D2); the safety posture; each command with an example; the manual training routes and what is deliberately not built. Cite the Learn pages and dates from Slices 4 and 11.
3. `docs/CLI-GUIDE.md`: the four command groups. `docs/capabilities.md`: add the commands to the CLI block by hand (the generator covers only the MCP Tools table, A8). The tool count stays 107.
4. `docs/forge-directory-schema.md`: document `.forge/bench/**`, `.forge/assets-scan/` and `.forge/train/**` (what writes them, retention, that they hold repository content and are gitignored).
5. `docs/manual/inner-loop.html`: add one short section on evidence and the learning loop with a link to `docs/LEARNING-LOOP.md`; do **not** add a chapter, and follow the chapter's heading and id conventions (`tests/manual-chapter-headings.test.mjs`).
6. `CHANGELOG.md` `[Unreleased]` (follow `tests/changelog-format.test.mjs`): every user-visible command and the unchanged-defaults statement. `ROADMAP.md` "In flight (next)" names this phase; `docs/plans/DEPLOYMENT-ROADMAP.md` row status updated.
7. Run every drift check and the full `pforge-mcp` suite (below). The suite gate excludes `tests/update-guard-cli.test.mjs`, which failed on `planning/main` independently of this phase (#321, verify it still does); do not regenerate `pforge-mcp/shipped-guidance-hashes.json`.
8. Retro (last task): append `## What actually shipped` to this plan with the slice commits, how many accepted slices became cases and why the rest were excluded, the probe result for the Copilot CLI worker, the cost of the first real replay, whether Slices 9 and 12 were built, and the D1–D10 outcomes; rewrite the status line to "✅ Complete. All slices shipped. See [What actually shipped](#what-actually-shipped)." (keep the bold Status label); do not touch `lockHash`.

**Files**: `docs/LEARNING-LOOP.md`, `docs/CLI-GUIDE.md`, `docs/capabilities.md`, `docs/forge-directory-schema.md`, `docs/manual/inner-loop.html`, `CHANGELOG.md`, `ROADMAP.md`, `docs/plans/DEPLOYMENT-ROADMAP.md`, `docs/plans/Phase-64-LEARNING-LOOP-PLAN.md`

**Validation Gate**:
```bash
node -e 'const s=require("fs").readFileSync("CHANGELOG.md","utf8");const u=s.slice(0,s.indexOf("\n## [",s.indexOf("## [Unreleased]")+5));for(const n of ["pforge grade","pforge bench","pforge assets","pforge train"])if(!u.includes(n))throw new Error("CHANGELOG [Unreleased] missing "+n)'
node -e 'const s=require("fs").readFileSync("docs/LEARNING-LOOP.md","utf8");for(const n of ["held-out","insufficient-evidence","contamination","probe","pforge grade"])if(!s.includes(n))throw new Error("LEARNING-LOOP.md missing "+n)'
node -e 'const fs=require("fs");for(const f of ["docs/CLI-GUIDE.md","docs/capabilities.md"]){const s=fs.readFileSync(f,"utf8");for(const n of ["pforge grade","pforge bench","pforge assets","pforge train"])if(!s.includes(n))throw new Error(f+" missing "+n)}'
node -e 'const s=require("fs").readFileSync("docs/forge-directory-schema.md","utf8");for(const n of [".forge/bench",".forge/assets-scan",".forge/train"])if(!s.includes(n))throw new Error("forge-directory-schema.md missing "+n)'
node pforge-mcp/server.mjs --check
node scripts/generate-capabilities-doc.mjs --check
node scripts/generate-well-known.mjs --check
node docs/manual/maintain.mjs --audit
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run --exclude tests/update-guard-cli.test.mjs', {stdio:'inherit',shell:true});"
node -e 'const c=require("fs").readFileSync("docs/plans/Phase-64-LEARNING-LOOP-PLAN.md","utf8");if(!/^## What actually shipped\s*$/m.test(c))throw new Error("retro section missing");if(!/^>\s*\*\*Status\*\*:\s*(✅|Complete)/m.test(c))throw new Error("status header not rewritten")'
```

## Re-anchor Checkpoints

- **After every slice (lightweight):** answer yes/no: (1) am I still inside the slice `**Files**` and Forbidden list; (2) are its Contract/Decision/Language refs current and approved; (3) did the exact validation gate pass without unauthorized spend or source-repo mutation; (4) did any assumption, dependency, or owner approval change? Any `no` or drift answer halts and invokes a full re-anchor.
- **After Slices 3, 6, 9, and 11 (full):** re-read this plan's Scope Contract, Stop Conditions, Shared Contract, Decision Ledger and DAG, reopen transitively dependent decisions after an upstream change, then re-run parser and gate lint. If Slice 9 is skipped, move that full re-anchor to Slice 8 and record the reason.
- **After Slice 1**: re-read A4. `grade` calls the orchestrator's own function, a no-gate slice exits 2, and the parity test is green.
- **After Slice 2**: re-read D1. The negative control proves the leak check can fail, and no test left the source repository's snapshot changed.
- **After Slice 3**: every exclusion has a named reason, the dogfood counts are recorded, and the case store holds nothing but ids, hashes, commit shas and frozen gate lines.
- **After Slice 4**: re-read D2 and D10. There is no path that spends without `--yes` and a budget, the child environment is an allow-list, and the probe result and the MANUAL replay are recorded or explicitly deferred with the reason.
- **After Slice 5**: re-read D3. The calibration test is green and no code path issues a recommendation below the minimums.
- **After Slice 6**: confirm no model name is hardcoded and `bench apply` cannot commit or touch a governed path.
- **Before Slice 10**: D5 is approved and Phase-63 Slice 12 has shipped. Re-read **Security Posture** 5.
- **Deferred Slice 12**: D6 is the approved **skip**. It is outside the executable DAG and must not be resumed, delegated or implemented without a new owner-approved revision that records all three go prerequisites.
- **After Slice 13**: the tool surface still reports 107 tools and the docs match the code.

## Validation Gates (phase-level)

```bash
node pforge-mcp/server.mjs --check
node scripts/generate-capabilities-doc.mjs --check
node scripts/generate-well-known.mjs --check
node docs/manual/maintain.mjs --audit
node -e "process.chdir('pforge-mcp'); require('child_process').execSync('npx vitest run --exclude tests/update-guard-cli.test.mjs', {stdio:'inherit',shell:true});"
```

## Stop Conditions

- **Leak**: `assertNoLeak` fails for a clone that was meant to be clean, or any replay clone can still reach the solution commit → stop and fix Slice 2 before any replay.
- **Main repository changed**: a bench run changes the source repository's HEAD, refs or working tree → stop immediately and file via `forge_meta_bug_file`.
- **Spend**: any code path spends without `--yes` and a budget, or exceeds the budget → stop.
- **Over-claiming**: a recommendation or proposal is issued below `bench.minCases` or `bench.minPlans`, or the calibration test fails → stop and fix the statistics before anything depends on them.
- **Environment failures**: at least half the candidates in `bench build` are excluded for environment reasons → stop and report the dominant reason (it usually means `bench.setupCommand` is missing).
- **Instructions never load**: the probe shows the worker does not load repository instructions in the bench folder and an ablation or rewrite ran anyway → stop; those commands must refuse (D10).
- **Grade drift**: `pforge grade` disagrees with `runSliceGates` on any fixture → stop.
- **Secrets**: a token, key, `Authorization` header or secret-bearing row appears in a test, log, artifact, fixture, proposal or export → stop immediately and file via `forge_meta_bug_file`.
- **Foundry drift**: a cited Microsoft page shows a different maturity label, model support or API shape than A14 → stop that slice and ask; do not guess an API.
- **Principle 7**: a slice needs a non-optional dependency, a startup import of `pforge-mcp/foundry/`, or default egress → stop (Principle 7 as amended forbids it).
- **Surface growth**: the tool count would change from 107 → stop; this phase adds no MCP tool.
- **Scope violation**: a slice needs to change a file outside its **Files** list → stop, revert that change, and report.
- **Build or test failure**: a validation gate fails and the root cause is not found within 30 minutes.
- **Budget (building this plan)**: cumulative cost exceeds 25 % over the estimate for the chosen quorum mode → stop and re-plan. This is separate from a bench run's own budget.
- **Security breach**: any secret disclosure, unauthorized network egress, solution-clone leakage, or write to the main repository during a bench run → stop immediately, preserve evidence and file via `forge_meta_bug_file`.

## Rollback

Every command is additive and opt-in, every config key is optional, and nothing runs at startup, so per-slice rollback is `git revert`. The only commands that write a user's files are `pforge bench apply --yes` (hash-checked, never commits: `git diff` shows the change and `git checkout -- <file>` reverts it; `.forge/bench/applied.jsonl` records the previous hash) and the optional Slice 12. Reverting a slice that other slices import (Slices 2, 3, 4, 5) means reverting its dependants. `.forge/bench`, `.forge/assets-scan` and `.forge/train` can be deleted at any time, and `pforge bench clean --all` removes the clones. Milestone E can be removed wholesale: nothing else imports `pforge-mcp/foundry/train.mjs`.

## Definition of Done

- [ ] Executable Slices 1–8, 10, 11 and 13 complete with gates passing; Slice 9 either completes or is skipped through a recorded owner amendment; Deferred Slice 12 is **not counted or built** under D6@r1
- [ ] Every **MUST** traceable to a passing test or gate
- [ ] Full pforge-mcp suite green, `server.mjs --check` green, drift checkers green, tool count 107
- [ ] The MANUAL replay and probe (Slice 4 task 8) recorded, or deferred with the reason
- [ ] Reviewer Gate passed (zero 🔴 Critical)
- [ ] D1–D10 approvals (2026-11-22) and D6's explicit skip outcome are recorded in the retro
- [ ] Plan status header rewritten to ✅ Complete and `## What actually shipped` appended (Slice 13)
- [ ] Every executable slice/handoff used current `Contract Refs`, `Decision Refs`, and `Language Ref` and verified approval evidence

## Post-Mortem (to fill at completion)

- How many of this repository's accepted slices became cases, and what excluded the rest? Was the retention window (50 runs, 30 days) the limit?
- What did a real replay cost, and how close was `estimateSlice`'s figure?
- Did the instruction-load probe show that the Copilot CLI worker loads repository instructions in a bench clone? If not, what did the operator change?
- How often was contamination suspected, and by what signal?
- Did a model bake-off disagree with `recommendModel`'s observational choice, and which was right on held-out cases?
- Did an ablation find an asset worth removing, and did the combined-removal confirmation agree with the individual results?
- Was the export large enough for the held-out set to mean anything, and did `train check` say so plainly?

## Future (explicitly not this phase)

- Switches for the inner-loop subsystems that have none (reflexion, trajectories, auto-skills: `configKey: null`), so the bench can ablate them; `competitive` as a bench variant; the `--objective` guard as a case grader.
- Seeding `.forge/skills-auto` and trajectories into replay clones, to measure warm-start behaviour; parallel replays.
- A held-out-tests grader that overlays the solution's tests on a replay result, stricter than the gate (and noisier, because a candidate may name things differently).
- Agentic trajectory capture (tool-call transcripts) as training data for agent loops; reinforcement learning through Programmed Training for the open-weight models that support it, with `pforge grade` as the reward; RL Environments or managed reward graders that can run repository tests, if and when they exist.
- Advisory use of the Foundry Agent Optimizer and trace-based skill optimization on persona instructions (Phase-63 capability review).
- An MCP wrapper for `bench report` and `assets scan` once real use shows the payloads are worth an agent's context; a dashboard tile.
- Cross-project case sharing and a public benchmark, with the privacy review they need.
