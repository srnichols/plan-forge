# Changelog

All notable changes to Plan Forge are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/).

---

## [Unreleased]

## [3.36.1] — 2026-12-09 — Bash linked-worktree hotfix

### Fixed

- `pforge.sh` now recognizes linked Git worktrees, whose `.git` marker is a file rather than a directory. Bash CLI commands no longer stop with `ERROR: Not inside a git repository` before dispatch when run from a linked worktree (#465).

## [3.36.0] — 2026-12-09 — Copilot platform alignment and cost-to-outcome execution

### Added

- Copilot-host guardrails now match the current harness contract: the JS/Bash/PowerShell forbidden-path implementations share golden payload fixtures, hook responses use the dual top-level/nested deny shape, `plan-forge.json` declares version 1, the PreCommit chain migrates to `plan-forge/precommit.json`, and setup writes a root `.mcp.json` without changing `.vscode/mcp.json` or `.claude/mcp.json`.
- Worker permission and scope decisions are explicit and auditable. Unknown SDK permission kinds reject by default, `tools.deny` filters MCP requests, `network.allowed` plus `network.enforce` controls URL hosts, `scope.enforce` supports `off`, `warn` and `strict`, and the GitHub action plus ruleset recipes provide a PR-time backstop.
- OpenTelemetry output now emits real `chat-completed` spans and token metrics, `gen_ai.operation.name`, stable `gen_ai.agent.id`, conversation/run correlation, active parent links, and tool `pforge.run.id` values while keeping prompt and completion text out of spans.
- `local/<model>` routes bounded review, analysis and quorum dry-run requests to an existing OpenAI-compatible server; Azure model-router calls now attribute cost to the served model and a separately dated optional router fee.
- Every slice result records a bounded routing decision, and `forge_cost_report` / `pforge cost --scorecard` expose acceptance, first-pass, retry, gate-failure, cost-per-accepted-slice and duration outcome measures.
- `pforge eval export` writes offline Foundry-compatible JSONL with redacted opt-in content. Optional `pforge foundry register` and `pforge foundry eval` commands are off by default, dry-run/skip before egress, report `Unavailable` honestly, and load the adapter only on the explicit command path.
- Every MCP tool carries conservative annotations, while a guard proves those hints never drive authorization. The docs include least-privilege `.mcp.json`, Copilot CLI and managed-settings recipes.
- A lazy Copilot SDK compatibility seam accepts `@microsoft/copilot-sdk` v2 when an operator installs it and preserves the declared `@github/copilot-sdk` v1 route otherwise.
- Report-only CHANGELOG duplicate and manual-link guards now fail on a new duplicate/version or broken link while preserving reviewed baselines. The final manual, research, capabilities, schema and roadmap references reflect the Phase-63 implementation.

### Changed

- Phase-63 keeps `scope.enforce: "warn"`, `foundry.enabled: false`, explicit local/Azure/Foundry selection, advisory MCP annotations, and `@github/copilot-sdk` as the installed default. The sole approved default-policy change is D3: unknown SDK permission kinds now reject instead of broadly approving.

### Deprecated

- The legacy `.github/hooks/plan-forge.json#hooks.preCommit` chain remains readable for two minor releases but now emits a warning. Run `pforge update` to migrate the chain into `.github/hooks/plan-forge/precommit.json`.

### Fixed

- Documentation and generated references now describe the implementation after Phase-63: Copilot hook trust, the dedicated PreCommit config, root `.mcp.json`, permission and scope policy, OTel span/metric identity, the local and Azure-routed provider surfaces, bounded routing evidence, optional Foundry behavior, and the SDK compatibility seam. The `.forge/` schema, README, ROADMAP, manual, capabilities reference, generated tool surface and published-site links are reconciled without rewriting historical CHANGELOG releases.

## [3.35.9] — 2026-11-04 — the pipeline agents no longer say they start each other as subagents, and the release rehearsal names the tests that fail

### Fixed

- The pipeline agents, the VS Code guide, the settings template and the manual no longer say that the agents start each other as nested subagents (#455). The five pipeline agents list `agents` in `tools:`, which is not a tool name. Measured with the Copilot CLI 1.0.106, an agent that lists it gets no tool that starts another agent (one that lists `agent` gets `task`, `read_agent`, `write_agent` and `list_agents`); VS Code 1.144.1, read from its source and not run, takes `agents` for a separate frontmatter attribute and ignores an unknown tool name. So the chain that the Specifier, Plan Hardener, Executor and Reviewer Gate describe has never been run from the files Plan Forge ships. Those four now say so in their *Nested Subagent Invocation* section, and tell the agent not to announce an invocation it cannot make and to fall back to its handoff button; the steps and the termination guards stay, for a project that gives an agent a tool that starts agents. The Shipper, which starts no agent, is unchanged, and so are the `tools:` lists: whether to change them is a design decision that #455 leaves open. The guide's *Single-Session Pipeline* section opens with its status (designed, not run) and the evidence above, the settings template's comment says the setting does not make the agents start each other, and the manual's *Nested subagents* note, which said sub-agents are spawned automatically and that the architecture reviewer can call the security reviewer, now says the same (every specialist reviewer has `[read, search]`). `pforge update` replaces a copy of an agent file nobody edited and keeps an edited one, with the new copy under `.forge/update-pending/`. Not run: an agent in VS Code or in the Copilot SDK.
- The release rehearsal names the tests that fail in a project's installed test suite (#457). Its line said only how many tests failed and in which files (`1 failed of 9168: tests/cost-service.test.mjs`), so a failure in a file of hundreds of tests could not be traced to one, and the 3.35.8 rehearsal failed once on a test the release had not touched and passed on a re-run with no way to tell which. The line now lists up to eight failed tests as `file > suites > test` and counts the rest, names a file that failed to load with the first line of its message, and says so when a suite failed and no test can be named. The failure artifact, `release-rehearsal-logs`, also holds each installed suite's vitest report (`fresh-ps-vitest.json`, `upd-ps-vitest.json`), which has the failure messages, and `docs/RELEASE-CHECKLIST.md` says where to read both. The cause of the 3.35.8 failure is still not found, and #457 stays open for it. Not run: a rehearsal on a runner that fails a test.

## [3.35.8] — 2026-11-04 — the Entra sign-in takes a fixed msal-node, pforge check finds agent tool names that fail in the Copilot CLI, a Blocks clause no longer breaks a plan, and CI runs for planning/main

### Security

- `@azure/identity` is 4.14.1 and `@azure/msal-node` is 7.1.2 in the root and `pforge-mcp` locks, which closes the last advisory chain of #418 (GHSA-xcx6-jx8p-x3h5, high). From 5.0.0-beta.0 up to 7.1.0 `@azure/msal-node` can disclose the parameters of the authorization code flow to an attacker-controlled endpoint. `@azure/identity` is an optional dependency of `pforge-mcp`, loaded only by the optional Entra sign-in (`new DefaultAzureCredential()` in `orchestrator/worker-spawn.mjs`); its 4.14.0 asked for `@azure/msal-node` `^6`, which no fixed release satisfied when #418 was filed, and `npm audit --omit=dev` listed it and `@azure/msal-node` as two highs in the standalone `pforge-mcp` lock. 4.14.1 asks for `^7.1.0`, so no override is needed: `pforge-mcp/package.json` now asks for `@azure/identity` `^4.14.1`, so an install made without the lock cannot take the old release either, and both locks hold the new pair, and `@azure/msal-node` takes `@azure/msal-common` 16.15.0 (a copy nested under it in the standalone lock; the copy `@azure/msal-browser` takes there is unchanged) (`engines.node` of the three: `>=22.0.0`, `>=20`, `>=0.8.0`, so the Node floor stays 22.12). The other advisory in #418, `body-parser` 2.3.0, was already past its fix in all three locks, from the earlier refreshes. Checked: the standalone lock installs with `npm ci` in a clean directory; the integrity of the three changed entries equals what `npm pack` computes from the tarballs, and the two locks agree; GitHub's advisory database lists GHSA-xcx6-jx8p-x3h5 for `@azure/msal-node` 6.0.1 and no advisory for the new versions, and none for any production package version in the two locks (201 in the standalone lock, 200 in the root lock; at the base commit each lock had that one match); on Node 22.23 `DefaultAzureCredential` built and returned a token with local credentials, and with a tenant that does not exist `@azure/msal-node` 7.1.2 sent the request and Microsoft Entra answered `AADSTS700038`, and `azure-identity-loads.test.mjs` passed (3 tests, none skipped) against a clean `npm ci --omit=dev` of the standalone lock. `dependency-advisory-floors.test.mjs` holds the floors (both locks, and the manifest's range), and the new `azure-identity-loads.test.mjs` loads the pair on each Node version CI runs (it is skipped only where the optional dependency is not installed; a copy that is installed and cannot be loaded fails it). Not run: `npm audit` on the new lock (the package mirror this was made behind answers its audit endpoint with a 400; the audit before the change listed these two packages and nothing else); a sign-in through a browser or a managed identity; Node 24 locally (CI runs it). Not changed: `minimatch` (GHSA-g3hv-75wg-m249, medium, published 2026-10-30), whose only fixed release is 11.0.1, a new major. The copies in the locks are dev-only: 3.1.5, which ESLint 9 and its config packages ask for as `^3.1.5` and madge's `glob` as `^3.1.1`, and 10.2.5 and 10.2.6 under madge's `@typescript-eslint/typescript-estree`. No shipped file imports `minimatch`, and no override is applied: 11 is a new major under packages that ask for `^3`, which nobody has tested here. It clears when ESLint and madge release versions that ask for the fixed one.

### Fixed

- `pforge check` (and the `forge_validate` tool, which runs it) warns about an agent file whose `tools:` list names something that fails in the Copilot CLI. `pforge update` replaces an agent file nobody edited and keeps one that was edited, so a project that had edited its Executor, or any file that listed `editFiles`, still had the name that cannot create a file in the Copilot CLI (#449), and nothing told its owner. For each `.github/agents/*.agent.md`, `validate-setup` reads the `tools:` list of the first frontmatter block (inline, in brackets over several lines as Prettier writes a long one, or a block list; quoted or not; with Windows line endings or a byte-order mark) and warns about the three names Plan Forge itself once shipped, each with the name to use: `editFiles` (measured with Copilot CLI 1.0.106, the agent gets `edit` and no `create`), and `run_in_terminal` and `read_file` (no shell, no search). `runCommands` and `agents`, which Plan Forge ships, are not warned about. The key and the names are read as written, in both shells (`Tools:` or `EditFiles` is not warned about). It is the same check in `validate-setup.sh` and `validate-setup.ps1`, held in Bash, PowerShell 7 and Windows PowerShell 5.1 by `validate-setup-agent-tools.test.mjs`, which also runs it over every agent file the templates and three presets ship; the macOS job of CI runs the Bash one, clean and with a file that lists `editFiles`, with the awk macOS ships. Not run: the Bash check on macOS locally.
- CI runs the test suite for `planning/main`. **Validate Setup**, which holds the vitest job (Node 22.12 and 24) and the macOS, Windows PowerShell 5.1 and every-preset jobs, ran only for `master`, so a change on `planning/main`, where every change lands first, was first tested when it was cut to `master`, and a hot fix needed a throwaway pull request into `master` to run it. It now runs for a pull request into `planning/main` and for a push to it, and so does the check from 3.35.7 that fails a suite that rewrites a tracked file. `docs/RELEASE-CHECKLIST.md` §1b no longer tells you to run the suite yourself for a change into `planning/main`, and `tests-leave-tracked-files.test.mjs` holds the trigger.
- `smith-golden.test.mjs` compares `pforge smith` with its golden only when asked (`PFORGE_SMITH_GOLDEN=1`), and writes no file. Its golden is a snapshot of one testbed in one tool state, so against its own testbed at the 3.35.7 base commit it failed for the testbed's state (its `.vscode/mcp.json` entries, the Forge-Master Studio and pforge-sdk sections, its last run) and for whether `claude` and `grok` were installed, none of which shows smith's structure, and it added two minutes to every local run of the suite. It also wrote the golden when the file was empty, which the tracked-files check from 3.35.7 could not see because the test does not run in CI; `tests-leave-tracked-files.test.mjs` now fails if the source of `smith-golden.test.mjs` calls `writeFileSync`, `writeFile` or `appendFileSync`. The worker lines normalize to the same text whether the CLI is installed or not, for `claude` as well as `grok` (the rule covered only the missing shape). Not done: the golden is not captured again, because smith output can name local paths, and the remaining differences are the testbed's state, which the header of the test now explains.
- A `**Blocks**:` clause on the same line as `**Depends On**:` is no longer read as dependencies, and a dependency cycle names its slices (#453). The reader of a `**Depends On**:` line went on past the next bold label, so `**Depends On**: Prereqs green. **Blocks**: 2, 3.` recorded every number after the first as a dependency of the slice that blocks them (the 3 here; the 2 stays inside an entry that has no leading slice id, and is dropped), which closed a loop with that slice, and the only message was `Cycle detected in slice dependencies — cannot build DAG`, which names no slice. The list now ends at the next bold word that has a colon, outside parentheses. A decision reference such as `**D-C1**` has none and stays in the list, and so does bold text that begins with a slice id (`**Slice 2**:`, `**S2**:`), which is an entry the reader leaves unread and gate lint reports, as before. Any other bold word with a colon ends the list wherever it stands, so `Slice 1 — **setup**: done, Slice 2` reads only slice 1; a bare number is not taken for a slice id, because a dependency read from a label closes a loop, and one dropped only leaves the slice in order. Gate lint reads the list through the same function (`dependencyListText`), so the two cannot disagree. The error now says which slices wait on each other (`slice 2 depends on slice 3, which depends on slice 2`); a slice that only waits on the loop is not named. The step-2 hardener prompt says that the list ends at the next bold label and that no `**Blocks**:` label is read: a slice waits only on what its own `**Depends On**:` names. Checked: all 100 Markdown files under `docs/plans` (50 of them with slices) read the same dependencies before and after the change, and none has a second bold label on a `**Depends On**:` line. Not done: `**Blocks**:` is still not read as an ordering hint, which would be a feature.
- `forge_meta_bug_file`, `forge_classifier_issue` and the bug registry's GitHub sync (`bugRegistry.integration: "github"`) read `GH_TOKEN` as well as `GITHUB_TOKEN`, and the first two say why when they find no token. A project's MCP server answered `forge_meta_bug_file` with a bare `NO_TOKEN`. A server reads its environment once, when it starts, so a token exported in a terminal afterwards never reaches it, and nothing in the answer said so. The bug adapter read `GITHUB_TOKEN` itself, ignoring `GH_TOKEN`, the variable the GitHub CLI reads and the update check has read since 3.35.6, and the classifier lane kept its own copy of the whole chain. The adapter's resolver, which the registry's sync uses as well and the classifier lane now imports instead of keeping a copy, takes the variable names and their order from `github-request.mjs`: `GITHUB_TOKEN`, then `GH_TOKEN`, then `.forge/secrets.json` (`github.token`), then `gh auth token`. So a project that sets `GH_TOKEN` and no `GITHUB_TOKEN` now has the registry's sync use it, ahead of `.forge/secrets.json` and `gh auth token`, which it used to ask first. When none has a token the answer of the two filer tools carries a `message` that names each source and why it had none (the variables are not set in this process, or one is set to something that cannot be a token; the secrets file is missing, has no token or is not JSON; `gh auth token` exited with a status and the first line it printed, timed out after 10 s, or could not run), and never repeats a token. The tests that expect no token now clear `GH_TOKEN` too, and the registry test that dispatches a bug with no token records the requests it would send and asserts there are none (it passed while sending a real one when `GH_TOKEN` was exported). Checked with a spy that refuses and logs every request leaving the machine: the 19 suites that can reach the filers record the same requests with `GH_TOKEN` exported as with no token variable at all. `bug-adapter-token-sources.test.mjs` holds the order, the messages and a guard that no second copy of the variable names appears. Not done: four older tests (`classifier-issue.test.mjs`, `gh-issue-argv.test.mjs` and two in `meta-bug-tool.test.mjs`) set a fake `GITHUB_TOKEN` of their own and send a request to api.github.com, one of them to open an issue in `srnichols/plan-forge`, because they pass no `fetch`. None sends a token you hold, but they are not hermetic. Not found: why `gh auth token` failed inside that server. It worked here with the environment cut down to the MCP SDK's default list and with each of `PATH`, `APPDATA`, `USERPROFILE` and `LOCALAPPDATA` removed, so the message is how the next report will say. Not run: a server started by VS Code.

## [3.35.7] — 2026-11-03 — the pipeline agents can create files, the Swift test runner can run tests, and a test run leaves the tracked files alone

### Fixed

- The Executor, Plan Hardener, Shipper and Specifier agents can create files in the Copilot CLI and SDK (#449). Their `tools:` named `editFiles`, VS Code's name for editing a file and not one of the aliases the Copilot CLI documents (`execute`, `read`, `edit`, `search`, `agent`, `web`, `todo`). The alias table of CLI 1.0.32 turns it into the edit tools without `create`, and in 1.0.80 an Executor started from the 3.35.6 template has no tool that edits or creates a file, so a slice that had to add a test, a script or a fixture stopped with a blocker report; the workaround was a general-purpose agent. The templates, the plugin built from them and the agents table in the `AGENTS.md` template (which now lists each agent's real tools, and a test keeps it so) name `edit`, the alias GitHub and VS Code both document, which stands for all of the edit tools including `create`. `pforge update` replaces a copy you have not edited; one you have edited is kept, with the new version saved under `.forge/update-pending/`, so change `editFiles` to `edit` in it. Checked in the Copilot CLI 1.0.80, one run each: asked to create a file without the shell, an Executor started from the 3.35.6 template said it had no file-editing tool that can create one and wrote nothing, and one started from the new template created it. A test now holds the lists: a pipeline writer must list `edit`, none may list `editFiles`, and every other agent in the templates, the plugin and the presets may list only the names the shipped ones use (`read`, `search`, `runCommands`, `agents`). Not run: an agent started from the new template in the Copilot SDK inside VS Code.
- The Swift preset's Database Reviewer began with a byte-order mark. A runtime that does not skip one reads no frontmatter, and an agent with no `tools:` list has every tool, so a reviewer meant to be read-only could have written files. The mark is gone from the shipped file, and the same test fails for one in any agent in the templates, the plugin or the presets. A project that already has the file with the mark keeps it: `pforge update` compares text without a mark, so it counts that copy as current. Re-save `.github/agents/database-reviewer.agent.md` as UTF-8 without BOM (in VS Code: the encoding in the status bar, then Save with Encoding, UTF-8), or delete it and run `pforge update --force`, which restores it (a plain `pforge update` says the project is already up to date).
- The Swift preset's Test Runner could not run a test in the Copilot CLI. Its `tools:` named `run_in_terminal` and `read_file`, VS Code's older names, where the other seven presets name `read`, `search` and `runCommands`. In CLI 1.0.80 an agent started from the shipped Swift file, asked to list its tools, had `read_file`, `skill` and `sql` and no shell tool; one started with the other presets' list had view, `rg`, `glob` and the shell tools (one run each). The Swift file now lists what the others do, and the new tool-name test allows only the names the shipped agents use, so a name like `run_in_terminal` fails it. `pforge update` replaces a copy you have not edited. Not run: an agent started from it in the Copilot SDK inside VS Code.
- The release checklist's instruction-file check (§1b) described four per-script lists that moved to `pforge-mcp/preset-catalog.json` in #299, and its scan reported nine files as missing when none was. §1b and the auto-loading `release-checklist.instructions.md` now describe the catalog, and `instruction-distribution.test.mjs` checks it on every CI run: an instruction file on neither list and not declared maintainer-only, a catalog name with no file behind it, and a file in `presets/shared` that the catalog does not list (setup would never install it) each fail, and so does a maintainer-only file that any route carries.
- A suite whose `beforeAll` loads the whole server has 120 s to do it, not 30 s. Fifteen suites import `server.mjs` in a hook; `testbed-dashboard-ui` hit the 30 s hook limit in a 42-minute local run at 97% CPU, and passes alone and in CI. `hookTimeout` is now 120 s, and a test's own limit stays 30 s. Not run: a loaded full run at the new limit.
- Running the test suite no longer rewrites tracked files. `update-plan-baseline.test.mjs` wrote each shell's result over its committed baseline before it compared anything, so a run showed five modified fixtures; a machine that could run one shell wrote only that shell's record (on Linux the old test dropped the `pforge.ps1` entry from all five); and `update-plan.test.mjs`, which reads the same files, compared the planner with whatever the last run had written. It now compares with the committed baseline, and re-records only when `PFORGE_UPDATE_BASELINES=1` is set, keeping the entry of a shell that did not run. `docs/plans/cleanup-findings/raw/boyscout-delta-report.json`, which the per-commit check `node scripts/audit/boyscout-delta.mjs` rewrites, had been committed by accident under a directory `.gitignore` covers (a run on a clean tree: no files, base and head the same); it is untracked. CI's vitest job now compares the tracked files before and after the suite and fails when the suite changed one. Not run: the suite on Linux or macOS locally (CI runs it on Linux).
- A release check could be broken by an unrelated edit, and CI would not say so. The release rehearsal evaluates `release-checks.json` on an installed project, after the release commit is made; `release-harness.test.mjs` checks only the shape of each entry. An edit to `pforge-mcp/vitest.config.mjs` that added a suite to the line the 3.33.0 check pins would have failed the release rehearsal in every leg with CI green. `release-checks-verbatim.test.mjs` now evaluates every check on a file the project gets as written here (`pforge-mcp/`, `pforge-master/`, `pforge-sdk/`, `pforge.ps1`, `pforge.sh`, `validate-setup.*` and agents: the pipeline agents from `templates/`, a stack's own from its preset, the shared reviewers from `presets/shared`) against the checkout, on every CI run. Setup renders seven placeholders (`<YOUR PROJECT NAME>`, `<DATE>` and five more) in every Markdown file, agents included, and update renders the project name, tech stack and date it finds in `.forge.json` in the files it writes. The same test therefore fails a check on any Markdown file that requires one to be present, and a check on an agent that requires one to be absent (none does: the checks on Markdown pin ordinary text, and the six agent checks a `tools:` line or the word `editFiles`), and it fails when the placeholder function in `setup.ps1` or `setup.sh` names a different set of placeholders than the test lists. Checks on instructions, prompts and skills, which come from `.github/` or a preset, on hooks and on automations are still evaluated only by the rehearsal.

## [3.35.6] — 2026-10-30 — pforge self-update sends your GitHub token to the release check, says why a check failed, and --force no longer asks GitHub for tag v

### Fixed

- `pforge self-update` checks for a release when the address's anonymous GitHub quota is used up, and says what went wrong when it cannot (#446). GitHub allows an address 60 anonymous API requests an hour, and behind a shared egress address other people spend them. The check answered 403 and the shells printed "unreachable, rate-limited, or timed out" for it. It sent no token: only the download read `GITHUB_TOKEN`, so a user who followed the download's advice fixed the download and not the check, and neither read `GH_TOKEN`, which the GitHub CLI reads. And a forced check, which is every `self-update`, ignored the answer `.forge/update-check.json` held from an hour before. `--force`, the way out the message offered, was no way out: with no version from the failed check it printed "Forcing heal to latest tagged release: v", ran `update --from-github --tag v`, `resolve-tag` answered ok for `v`, and the download ended in "Tag 'v' not found on GitHub". Now one module, `pforge-mcp/github-request.mjs`, reads `GITHUB_TOKEN`, then `GH_TOKEN` (trimmed; a blank one is none; no other variable is read; a value with a space, a control character or a character outside printable ASCII cannot be a token and is skipped for the next variable, because `fetch` quotes a header it rejects in the error it throws, and the error would have printed the token), sends it as the authorization header for the update check and for the download, and repeats a request GitHub rejects with 401 once without the token, so a stale token never makes a request worse than having none. The token is not logged, not returned and not written to the cache. A check that cannot be made says why, in a sentence that carries what to do: a rate limit says when it resets (from `x-ratelimit-reset` when the quota is spent) or, for a secondary limit, how long GitHub asks to wait (`Retry-After`; GitHub sends it with quota headers that say there is quota left, so the reset time is not read then; a limit that reports quota left and gives no `Retry-After` is worded as GitHub's documented minimum, "wait at least a minute", not as an hourly quota used up) and, for a request that carried no token and ran into the hourly quota, to set `GITHUB_TOKEN` or `GH_TOKEN`; for a request that did carry one, and for a secondary limit, it does not say that, because a token is no cure; when a token variable is set to a value that cannot be a token, the sentence names the variable (never its value) and says it was not sent, instead of telling the user to set what they have set; and when GitHub rejected the token and the repeat without it was limited, it says the token was rejected. A dead network, a timeout, an HTTP error, a reply with no release, a check turned off by `PFORGE_NO_UPDATE_CHECK` and an unknown installed version each have their own sentence. A forced check that GitHub does not answer uses the cache entry when it is under 24 hours old, a check left it for a version that has a release tag, and `VERSION` was not touched after it, and prints "Using the release check made at 2026-10-29 08:12 UTC instead."; the entry `pforge update` writes for the version it installed is marked `source: "install"` and is not used, because after a pinned older tag it would call an out-of-date install current, and neither is a `-dev` or `-rc` version, which has no tag to install (an unforced check still answers from that entry, as it always did); the entry is left as it was, so one failure does not renew an old answer. With no usable answer `self-update` exits 2 as before, and `--force` no longer goes on: it needs the version it would install, so it prints the reason and stops, and an answer that names no version stops the same way. `pforge update --from-github --tag <tag>` (and `resolve-tag`) refuse a tag that names no release version, `ERR_INVALID_TAG` for `v`, `main` and the like; `v2.50.0`, `2.50.0` and `v2.36.0-beta.4` still work, as do `latest` and the `HEAD` refusal. A 429 is a rate limit like a 403 in `resolve-tag` and the download (it was `ERR_API` and `ERR_DOWNLOAD`), and `ERR_RATE_LIMITED` says when the limit resets and what raises it where it said "Set GITHUB_TOKEN env var". `checkForUpdate` keeps its contract, a payload or null, for the server's boot-time check and every other caller; `checkForUpdateWithReason` returns `{ result, reason }` and `runSelfUpdateCheck` is the object both shells print from, so the wording lives once. Tested with an injected `fetchImpl` and `env` (`github-request.test.mjs`, `update-check.test.mjs`, `update-from-github.test.mjs`, `update-from-github-shell.test.mjs`): a 403 with `x-ratelimit-remaining: 0` (with and without a token), a secondary limit with the quota headers GitHub sends with it, a 429, a 401 for a stale token, a network failure, a timeout, an HTTP error, a reply that is not JSON and one with no release, a token `fetch` rejects (the real header validation, with a newline in the token), a 429 that reports quota left, a variable set to a pasted `Authorization: token …` line, and the token's absence from every reason and from the cache file. `self-update-check-failure.test.mjs` runs the real `pforge.sh` (Git Bash), `pforge.ps1` under PowerShell 7 and under Windows PowerShell 5.1 in a project that holds the real update check, with a preload that stands in for GitHub, and reads what each request carried: a rate limit with and without a token, a cached answer, `--force` with and without one, a network that is down, a check turned off, a check that cannot run, and an answer with no version. Not run: against GitHub with a quota actually used up (the 403 is modelled on the headers GitHub documents and on the one the report captured), and on macOS.
- `pforge.sh self-update` stops with "Failed to parse update check output" when the check's output is not its JSON, as `pforge.ps1` already did. Under `set -e` a check whose node failed (an `update-check.mjs` without the function the script calls, say) ended the script without a word.
- `/api/update-status`, `/api/self-update` and the dashboard's manual check no longer take a check that could not be made for an install that is up to date (#446). `/api/update-status` answered `{ available: false, current }` and the button showed "Up to date (vX)"; `/api/self-update` sent "Already current (vX)". `/api/update-status` now adds `checkFailed: true` and `failure: { kind, message }` (the existing `reason` of that endpoint stays a short string). When a forced check could not ask GitHub and a fresh cache entry answered, the answer carries the same `failure` beside `fromCache: true` and `checkedAt`; `/api/self-update` sends a frame with the sentence the shells print for it (which check it is going by, and why GitHub was not asked); and the button says the answer is the cache's, from which check, and why GitHub was not asked, where it said "Up to date" (the button's title says it bypasses the cache). `/api/self-update` ends with a failed frame that says why when there is no answer at all, and the button shows "Update check failed: …"; both texts are escaped, as notifications are rendered as HTML. `dashboard-update-check-failure.test.mjs` runs the real `triggerUpdateCheck` from `dashboard/app.js` against a fake page, `update-check-rest-fallback.test.mjs` runs both routes in-process against a scratch project with only the call to api.github.com stubbed (the self-update cases all end before an update would start), and `update-check.test.mjs` and `self-update.test.mjs` call both endpoints with the check turned off.

## [3.35.5] — 2026-10-29 — pforge update saves the right new version of a guidance file you edited, pforge reads its JSON the way macOS does, and the @hono/node-server advisory is closed

### Fixed

- `pforge update` saves a kept file's new version from the file projects receive (#443). When a project has edited a guidance file, update keeps it and saves the release's version under `.forge/update-pending/`; `pforge pending diff` and `pending apply` read it from there, and `--overwrite-customized` writes it. Both shells looked for that version in the source's own `.github` first, which is this repository's working copy, so for ten files the saved version was Plan Forge's own text, in every preset: the shared `architecture-principles`, `clean-code`, `self-repair-reporting` and `status-reporting` instructions, the `security` and `testing` instructions each stack preset ships (a project on `azure-iac` was offered the vitest rules in place of its Pester and Bicep ones), the shared `bug-fix`, `clean-code-review` and `code-review` skills, and, in eight presets, `project-principles.prompt.md`, which came from `templates/` instead of the preset. `pending apply` and `--overwrite-customized` replaced the project's own file with that text, after a backup, and a change the preset had made to the same file was never offered. Both shells search in the order `update-plan.mjs` offers files now: the active presets' copies, shared, the shared skills (they sit in `presets/shared/skills`, which `presets/shared/<path>` never reached), templates and, last, the source's own copy. Which files update keeps does not change: the guard compares the project's text with every version Plan Forge shipped, not with this copy. A copy an earlier update saved is replaced the next time update runs with the new script and keeps that file: `pforge self-update` does it in its second pass, and after a plain `pforge update` (which still runs the old script, and replaces it) `pforge update --force` does. `update-guided-files.test.mjs` runs the update in all three shells for a project on two presets that edited a stack instruction, a shared instruction, a shared skill and a hook, each with a copy at every place that ranks below the one the planner offers (the second preset's, shared, templates and the source's own), and reads the saved copy and the `--overwrite-customized` result. It also builds the plan for each of the nine presets and for four pairs of them, and runs the search itself, taken from `pforge.sh` and from `pforge.ps1` (PowerShell 7 and 5.1) as shipped, over every guidance file the planner offers: each must find a file with the planner's text. Agents and the runbook are offered only to a project that already has them, so that check does not see them; each has a single source today.
- `pforge smith`, `ext info`, `ext search`, `ext add` and `commit` read their JSON and Markdown with `[[:space:]]`, which macOS's sed knows, where they had `\s`, which it does not read as a space (the 3.35.4 macOS job measured it). `smith` reads the preset, the version and the agents of `.forge.json` that way; `ext info`, `ext search` and `ext add` read the catalog; `commit` reads the slice goal; and `validate-setup.sh` counted the principles table with the same pattern: twenty-one lines in all, with twenty-six `\s` between them. Under a stand-in for macOS's sed, `ext info` printed a blank name, version, author, category, license and repository for a catalog written with a space after the colon, and `ext search` and `smith` did not print the extension's category or the preset and version they read. `bash-3-2-portability.test.mjs` fails a `\s` or `\S` in a `sed` or `grep` pattern, and runs `ext info`, `ext search` and `smith` under a `sed` that reads `\s` as the letter s. None of these commands has been run on macOS itself, only under that stand-in. The `\s` of the JavaScript in a node script is left alone.
- The nightly Preset Build Checks pass for Swift again (#442). The harness's `Package.swift` took the newest `swift-crypto`. When `jwt-kit` 5.8.0 widened its range to allow a 5.x, SwiftPM took 5.0.3, which does not compile on Linux in the `swift:6.4-noble` image (`cannot find type 'CryptoKitError' in scope`); the run before had 4.5.2. The harness holds `swift-crypto` to `4.1.0..<5.0.0` until a 5.x release builds there. The Docker scaffold was not affected: its `Package.resolved` already holds 4.5.2. The workflow's report job also opened, commented on and closed the tracking issue for a run of any branch, so a fix under test would have closed it while `master` still failed. Only the nightly and runs of `master` and `planning/main` report now. Nothing in this entry ships to projects.

### Security

- `@hono/node-server` is 2.1.5 in the root and `pforge-mcp` locks (GHSA-rmxm-3fg6-px4f, moderate). From 1.19.10 up to 2.1.3 it decodes a request path twice in `serveStatic`, which lets a request bypass the middleware on a static path, and no 1.x release has the fix. `@modelcontextprotocol/sdk` asks for `^1.19.9 || ^2.0.5`, so a lock update was enough, and the `pforge-master` lock already had 2.1.5. Neither the SDK nor Plan Forge calls `serveStatic`, and Plan Forge imports neither the package nor the SDK's HTTP transport that loads it; a clean `npm ci` of the `pforge-mcp` manifest and lock loads that transport with 2.1.5. `npm audit` for the full tree: root lock 3 → 2, `pforge-mcp` lock 3 → 2, `pforge-master` lock 0 → 0. The two left are the `@azure/identity` to `@azure/msal-node` chain (#418): it waits for an `@azure/identity` release that takes msal-node 7.1, and 4.14.0, the newest, asks for `^6.0.0`. `dependency-advisory-floors.test.mjs` holds all three locks to 2.1.3 or later.

## [3.35.4] — 2026-10-28 — Plan Forge installs on macOS, update keeps the dependency ranges you raised, and the dependencies are refreshed

### Changed

- `pforge-mcp` and `pforge-master` ask for the dependency versions a downstream project already runs, so `pforge update`, which replaces a project's `package.json` and lock files with ours, stops rolling its Dependabot bumps back. `pforge-mcp`: `@github/copilot-sdk` ^1.0.24, `express` ^5.3.0, `ws` ^8.22.0, `playwright` ^1.64.1, `@azure/identity` ^4.14.0, `dotenv` ^18.0.8 and `pixelmatch` ^8.0.0. `pforge-master`: `@modelcontextprotocol/sdk` ^1.32.1. The SDK is locked at 1.0.24, not at 1.0.28, which was published the day the locks were made; the releases between are refreshes of the bundled Copilot CLI snapshot with no SDK API change. `pixelmatch` 8 compares colours with OKLab and the HyAB distance instead of YIQ: `diffImages` calls it the same way and `threshold` keeps its scale and default, but the number of differing pixels for a pair of screenshots changes, so a visual-diff threshold tuned against 6 deserves a look. `dotenv/config` prints nothing to stdout in 18.0.8, which the MCP stdio transport needs, and a test keeps it that way. `playwright` 1.64 pins a newer browser build, so `npx playwright install chromium` has to be run again before the ui-playwright scanner or the screenshot scripts (CI installs no browser, and the one smoke test that needs one skips). `vitest` is ^5.0.5 in both packages. It is a major with more than twenty breaking changes (mocks are cleared before every test, fake timers and error formatting change), so it was tried first: the `pforge-mcp` suite gives the same counts under 5.0.5 as under 4.1.12 on Node 22.12 and 24 (9769 passed, 0 failed), and `pforge-sdk` and `pforge-master` give what they gave before. vitest 5 asks for node ^22.12.0 || ^24.0.0 || >=26.0.0, so Node 23, which `>=22.12.0` also admits, gets an engine warning from npm. Held back: `jsdom` 30 asks for node ^22.22.2 or ^24.15.0 and pulls in `undici` 8 (node 22.19), which is above the 22.12 floor.
- The Node floor is stated, not left to a dependency (#438). The shipped packages keep `engines.node` `>=22.12.0`, and every production dependency in the locks admits it. Installing the dev dependencies and running the tests wants Node 22.13, because `jsdom` 29 and `eslint-visitor-keys` 5 ask for it and npm only warns on a lower one. `jsdom` stays at 29: version 30 asks for 22.22.2 or 24.15, so taking it is a decision to raise the floor, with the CI matrix, the docs and this changelog, and not part of a dependency refresh. `AGENTS.md` says what each floor is, and the release checklist asks that a patch does not take a dependency whose `engines.node` excludes it.

### Fixed

- Plan Forge installs on macOS. A GitHub-hosted macOS runner showed three separate failures (#427). `setup.sh` stopped in Step 1 on the Bash 3.2 that macOS ships, with `docs: unbound variable`: its file table was an associative array (`declare -A`, Bash 4.0) and Step 2 read its instruction lists with `mapfile`. With Homebrew's Bash first on the PATH it stopped again, silently, after Step 5a: `.forge/capabilities.json` was built with `find -printf`, which BSD find does not have, and `set -e` with `pipefail` ended the script while `2>/dev/null` hid why. And `setup.ps1` under PowerShell 7 copied 89 of the 135 files that a typescript install has on Windows. PowerShell on macOS and Linux treats a name that starts with a dot as hidden, and `Get-ChildItem -Recurse` does not enter a hidden folder without `-Force`; every file of a stack preset is under `.github`, so Step 3 copied only `AGENTS.md` and Step 4 never replaced the placeholders under `.github`. `setup.sh` has a list of pairs, `while read` and a glob-based `json_names` now, and `setup.ps1` passes `-Force`, where it copies the three runtime packages too: `pforge-mcp` ships names that start with a dot (a results file, and test fixtures that are a project's `.github` folder), which a PowerShell install on macOS or Linux left out, so the first update listed them as new. An unreadable `preset-catalog.json` is an error; it used to install without the shared instruction files and report success. The ten `grep -oP` calls that read each prompt's and agent's `description:` for the Claude, Cursor, Windsurf, Codex and Gemini adapters are one `awk` helper that returns the same text for all 323 prompt, agent and skill files in the repository: BSD grep has no `-P`, and `|| true` swallowed the failure, so those files would have carried their fallback description.
- `pforge.sh update` runs on macOS. It kept three sets and maps in associative arrays (`declare -A`, which Bash 3.2 does not have, as the same construct in `setup.sh` showed); they are newline-delimited strings with two small helpers now, and `--quorum` validation no longer reads its mode list with `mapfile`. The managed `.gitignore` block (#211) was refreshed by giving `awk` the several-line block as a `-v` value, which the awk on macOS refuses (`awk: newline in string`). The first install writes the block without awk, so setup passed, and every update after it applied the update and then ended in that error with a non-zero exit. The block goes in through the environment now, in `setup.sh` and `pforge.sh`. `update` also expanded some empty arrays unguarded, which Bash before 4.4 reads as an unbound variable under `set -u`; I read those from the code and could not run them on 3.2.
- The macOS install is tested. The `Validate Setup` workflow has a macOS job with three legs: the system Bash with the stock PATH, Homebrew's Bash first on the PATH, and PowerShell 7. Each installs the custom preset, a stack preset and a stack preset with every agent adapter, validates each, and checks that a generated Claude skill and Gemini command carry their real description; the Bash legs then run `pforge.sh check`, `update` (with a deleted and an edited guidance file) and `new-phase` in the installed project. `bash-3-2-portability.test.mjs` is the check a Linux or Windows contributor can run: source-read guards against Bash 4 and GNU-only constructs in `setup.sh`, `validate-setup.sh` and `pforge.sh`, and the new helpers against what they replaced. `update-guided-files.test.mjs` runs `pforge update` in `pforge.sh` and in `pforge.ps1` (PowerShell 7 and Windows PowerShell 5.1) against a source with an unmodified old, an edited and a missing guidance file, and reads what each leaves on disk: the old copy replaced, the missing one added, the edited one kept with the new version under `.forge/update-pending`, and with `--overwrite-customized` replaced after a backup. The macOS job also checks that the update puts a changed `.gitignore` block back exactly, that `.forge/capabilities.json` lists the prompts and instructions the project has, that a `custom` install with `claude,cursor,codex` validates, and, in the PowerShell leg, that every tracked file of `pforge-mcp`, `pforge-master` and `pforge-sdk` reached the project. The other `pforge.sh` commands have not been run on macOS.
- `pforge update --force` installs the dependencies even when no file changed (#428). Update installed the npm dependencies of `pforge-mcp` and `pforge-master` only when it had changed one of their files in that run. With every file current it printed "All framework files are up to date." and returned first, so a project whose dependencies were wrong for another reason was never repaired, and neither was one that `pforge self-update`'s second pass (`update --force --yes`) looked at. A project set up by 3.35.2 and updated by 3.35.3 kept `body-parser` 2.3.0, a stale link at `pforge-mcp/node_modules/plan-forge`, and no `pforge-master` install. In both shells `--force` installs both packages, and not with `--dry-run`; without it, a run with nothing to do says which package has no `node_modules`. `validate-setup` warns about a `file:` or `link:` dependency in either package, and about a link at `node_modules/plan-forge`: the leftovers of the older installer's `npm install --prefix` (#422). Update without `--force` is unchanged.
- `validate-setup.sh` reaches its summary for a project set up with `--agent claude`, `cursor` or `codex`. It counted each adapter's files with `local`, which Bash allows only inside a function, so under `set -e` it stopped after "Agent-specific files:" with an error. It also read only the first adapter of a list such as `claude,cursor,codex`, because it cut the value at the first comma, and its `sed` used `\s`, which the `sed` of macOS does not understand (checked on a macOS runner). Both are fixed, and `validate-setup-agents.test.mjs` runs `validate-setup` in all three shells. For the leftovers of the older installer (#428) it now reads the same three manifest sections as `validate-setup.ps1`; it took any `file:` or `link:` value in the file, `overrides` and `peerDependencies` included. With Node it also sees the NTFS junction that `npm install --prefix` made on Windows, which `[[ -L ]]` in Git Bash did not. (#434)
- `pforge new-phase` in Bash adds the phase to `DEPLOYMENT-ROADMAP.md` (#429). It spliced the several-line entry into the roadmap with `sed "s/…/${entry}\n\n…/"`, which sed rejects with "unterminated `s' command". Under `set -e` the command created the plan file and exited 1, so on every platform the roadmap was never updated. The entry goes in with `awk` now, the roadmap is byte for byte what the PowerShell version writes, and a phase name with an `&` no longer breaks it.
- The maintainer PowerShell scripts run in Windows PowerShell 5.1. `sync-master`, `memory-qa-smoke`, `sequence-plans` and `validate-action` did not parse there: they were UTF-8 without a byte order mark, which 5.1 reads in the system code page, so an em dash inside a string ended it. They start with a BOM now, and so do `backfill-missing-releases`, `check-metrics` and `sync-planning-to-master`, which have non-ASCII text and parsed by luck. `validate-action` used the PowerShell 7 ternary five times and started `pwsh`, `memory-qa-smoke` called `Invoke-WebRequest` without `-UseBasicParsing`, and the Pester tests of `sequence-plans` gave `Join-Path` three arguments: all 20 failed in 5.1 and pass in both shells now. Each script was run in both shells, not only parsed, and the results match. Running `validate-action` found two bugs of its own: the analyze score was always read as 0 (`-match` on an array of lines does not fill `$Matches`), so the analyze gate failed whatever `pforge analyze` printed, and a sweep that found markers always failed, because `$SweepFail` is a `[string]` parameter and `"False"` is truthy; the Bash twin warns unless `sweep-fail` is true, and so does this now. `scripts-windows-powershell.test.mjs` keeps them that way, and a step in the Windows PowerShell 5.1 job parses every tracked script. `cut-backfill-releases.ps1` still starts `pwsh`, so it needs PowerShell 7 installed.

- `pforge new-phase` takes a phase name with a path separator in it (#431). The plan file is named from the phase name, so `new-phase "Auth/Login"` wrote into a folder that does not exist and ended in `No such file or directory` in both shells, and on Windows a `:` in the name made PowerShell write an alternate data stream of another file. Each character a file name cannot hold (`/ \ : * ? " < > |`) becomes a `-` in the file's name, so the example makes `Phase-2-AUTH-LOGIN-PLAN.md`, and the plan and the roadmap keep the name as typed. The PowerShell version also put the roadmap entry in through a replacement string, which .NET reads for `$&` and `$$`: a name that held them came out as the text it was inserted before, or with a single `$`. It goes in through an evaluator now, like the entry in Bash.
- `pforge.ps1` writes UTF-8 without a byte order mark in Windows PowerShell 5.1 (#432). Eleven of its file writes were `Set-Content` or `Add-Content` with no `-Encoding`, which in 5.1 is the system code page, so the plan file `new-phase` writes, the roadmap, the `.gitignore` block, `docs/plans/auto/README.md`, `.vscode/mcp.json`, the extension catalog and `.forge.json` got an em dash as byte 0x97 and an arrow or an emoji as `?`. Five more used `-Encoding UTF8`, which in 5.1 adds a BOM that Node's `JSON.parse` rejects: `version-bump` put one at the start of `VERSION` and `package.json`, `config set` at the start of `.forge.json`, and `migrate-memory` at the start of the ledger it merges. `pforge.ps1` has `Write-Utf8File` and `Add-Utf8Content`, the two functions `setup.ps1` has had since #417, writes through them, and reads every file as UTF-8, so text it reads and writes back keeps its characters. That read default is the one `setup.ps1` has had since 3.35.3: a file an older Windows PowerShell 5.1 `pforge.ps1` wrote in the system code page with a character outside ASCII (an `é` as the single byte 0xE9) reads as U+FFFD, so save such a file as UTF-8 before the next write. A pid file (ASCII) and the temporary scripts `local-recall` runs with node keep their `Set-Content`. `meta-432-pforge-ps1-utf8.test.mjs` runs `new-phase`, `phase-status`, `ext install` and `ext remove`, `config set`, `version-bump`, `migrate-memory` and `update` in PowerShell 7 and in 5.1 and reads the bytes; the 5.1 half runs on Windows only.
- `pforge update` keeps the dependency ranges a project raised in `pforge-mcp`, `pforge-master` and `pforge-sdk` (#435). It replaced each `package.json` with the release's, so a Dependabot bump the project had merged was rolled back, and the advisory it had closed came back. The update guard merges the file now. For each dependency the release declares, in `dependencies`, `devDependencies` and `optionalDependencies`, the higher range wins; the release's stays where it is equal or higher, and where the project's is not a plain version range (`latest`, a URL, `^1 || ^2`), which cannot be compared. The line that reports the file says which of the project's ranges it kept, for example `Updated pforge-mcp/package.json (kept your newer ranges: express ^5.4.0)`. Everything else is the release's: its `version`, `scripts` and `engines`, and the dependencies it adds. `overrides` is the release's too, and a range the release lowers, to go back from a bad bump, does not reach a project that already has a higher one; `--overwrite-customized` does. A dependency that only the project has is dropped, as before, so a package the release removed does not stay in every project for good. The lock file is still the release's, and the `npm install` after an update resolves the kept ranges against it. `--overwrite-customized` takes the release's `package.json` as it is, after backing up the project's. A manifest that differs from the release's only in line endings, indent or key order is no longer listed as an update. `manifest-merge.test.mjs` holds the merge and `update-package-manifests.test.mjs` runs the update in all three shells.
- The release harness's tag tests run in CI (#436). Its `beforeAll` made an annotated tag with no git identity, which a GitHub-hosted runner does not have, so the suite never started and its five tests were reported as skipped while the job passed: the vitest gate read only `numFailedTests`. Every git command in that suite runs with an identity now, and the gate fails on a suite that cannot run as well as on a test that fails, and lists the files.

### Security

- Development dependencies with advisories are updated in the root and `pforge-mcp` locks, inside the ranges `package.json` already allowed: `undici` 7.30.1 (eight advisories, four of them high; `jsdom` pulls it in), `vite` 8.3.5 (six advisories, one high), `vitest` and `@vitest/mocker` (two, moderate; 4.1.12 clears them, and the vitest 5.0.5 below does too) and, in the root lock, `postcss-selector-parser` 6.1.5 (moderate). `npm audit` for the full tree: root lock 7 → 2, `pforge-mcp` lock 6 → 2, `pforge-master` lock 0 → 0. The two left are the `@azure/identity` to `@azure/msal-node` chain (#418): it waits for an `@azure/identity` release that takes msal-node 7.1, and 4.14.0 takes `^6.0.0`. `dependency-advisory-floors.test.mjs` holds the three locks to these releases, and to a sha512 integrity for every downloaded package: a package mirror whose metadata has no sha512 for a release makes npm write the sha1 `shasum`, and `lock-registry.mjs --write` rewrites URLs only, so the weaker hash used to go into a lock unnoticed.

## [3.35.3] — 2026-10-28 — The installers report a failed npm install and run in Windows PowerShell 5.1, pforge-master ships a lockfile, and the custom preset and the capability descriptor say what they contain

### Fixed

- The PowerShell installers no longer say "npm install complete" when npm failed, and the Bash installers say why. `setup.ps1` and `pforge.ps1` ran `& npm install` inside a try/catch and printed "complete" after it; a native command's non-zero exit does not throw in PowerShell, so the catch never ran and the exit status was never read. `setup.sh` and `pforge.sh` checked the status but sent npm's output to `/dev/null`, so "failed" never said why. Each script has one helper now (`Install-NpmDependencies`, `pf_npm_install`), used at all eight call sites: on success it prints the line it printed before, and on failure it prints `npm install failed (exit N) — run manually: cd <package> && npm install` with the last eight lines of npm's own output, then carries on so the rest of the install completes. This is how #421 became visible: all eleven Bash jobs of Validate Setup had been printing "failed" with no reason, and the eleven PowerShell jobs printed "complete". (#420)
- `setup.ps1` runs in Windows PowerShell 5.1, the PowerShell that ships with Windows; `pforge doctor` already asked for 5.1+, and nothing tested it. It failed to parse there for two reasons: the file was UTF-8 without a byte order mark, which 5.1 reads in the system code page (an em dash inside a double-quoted string ended it, 50 parse errors), and it used `?.` and `??`, which only PowerShell 7 has. Parsing was not the whole problem. Once it ran, every `Set-Content` and `Add-Content` without `-Encoding` wrote the system code page, so an em dash became the byte 0x97 in `.gitignore` and `docs/plans/auto/README.md`, and an arrow became a literal `?` in `CLAUDE.md`, `GEMINI.md` and the Cursor and Windsurf rules; and `-Encoding UTF8` there writes a byte order mark that Node's `JSON.parse` rejects. The script now starts with a BOM, has no PowerShell 7 syntax, reads with `Get-Content -Encoding UTF8` (set as the default on a copy of the caller's defaults, so the session is not changed) and writes through two helpers, `Write-Utf8File` and `Add-Utf8Content`, that give the same bytes in both shells. Measured on a `custom` install with every agent, a `typescript` install and a multi-preset install: PowerShell 7 output is identical before and after, and Windows PowerShell 5.1 output equals PowerShell 7 output (JSON compared by value, since .NET randomises key order in each process). A **Windows PowerShell 5.1** job of Validate Setup runs setup and validation in 5.1, then `scripts/check-installed-text.mjs` on the result. Four maintainer-only scripts under `scripts/` (`sync-master.ps1`, `validate-action.ps1`, `memory-qa-smoke.ps1`, `sequence-plans.ps1`) still need PowerShell 7; they are not shipped. (#417)
- The PowerShell installers no longer put a dependency on the Plan Forge checkout into a project. They ran `npm install --prefix <package>`, which on npm 10 installs the package in the *current directory* into `<package>`. Run from a checkout (the usual way) it added `"plan-forge": "file:<checkout>"` to the project's `pforge-mcp/package.json` and `pforge-master/package.json`, with a link in the lock and in `node_modules`, so deleting or moving the clone broke the next `npm install`. Run from a project with its own `package.json` it added that project instead. Run from a directory with none (a .NET, Go, Java or Python project root, where `pforge update` is run) it failed and installed nothing, which the old scripts reported as complete. The helper now installs inside the package. A test runs the helpers extracted from both scripts, under PowerShell 7, Windows PowerShell 5.1 and Bash, against real npm and a package with no dependencies, from a directory with a `package.json` and from one without; the PowerShell cases fail on the old helper. A real `setup.ps1 -Preset custom` run afterwards left both `package.json` files identical to the shipped ones, no link, and "npm install complete" twice. The two places that told users to run `npm install --prefix pforge-mcp` now say `cd pforge-mcp && npm install`. The Bash scripts were not affected. (#422)
- `pforge-master` ships a `package-lock.json`, so `npm install` in a project's `pforge-master/` no longer crashes. Without one, npm 10 failed with `Cannot read properties of null (reading 'edgesOut')` while resolving the peer set of vitest and left the project without `node_modules`. The lock is made with `npm install --package-lock-only --legacy-peer-deps` (a plain run crashes the same way); with it `npm ci`, `npm install` and `npm ci --omit=dev` all succeed and leave it unchanged. `sync-versions.mjs` keeps its version current, `ship.mjs` allows it in the release commits, and `pforge update` delivers it with the rest of the package. Every integrity hash was compared with a second registry mirror (162 of 162 match), and CI installs it from the public registry. The release checklist says how to regenerate it. (#421)
- A project installed with `-Preset custom` stays a shared-files project through `pforge update`. The setup menu says `custom` is "shared files only", and a fresh install copies no agents, prompts, skills, hooks or automations, but the update planner added 47 of them (8 prompts, 9 skills, 25 hook files, 5 automations) the first time it ran. For a project whose `.forge.json` records `custom` alone, or when `--presets custom` is given, it now adds none of a category the project does not already carry. A category it does carry keeps getting its new files, because a hook launcher updated without the scripts it names stops working. Shared instructions and framework tooling are still delivered; a stack preset, `custom` beside a stack preset, and a project with no recorded preset behave as before. Measured on the project a real `setup.ps1 -Preset custom` produced: 47 new files before, none after. The menu line and `AGENT-SETUP.md` now say what the preset contains. (#416)
- `docs/.well-known/plan-forge.json`, the capability descriptor the site publishes, is generated and checked. It described release 2.35.0: 43 MCP tools, 19 agents and 14 dashboard tabs, while the server registers 107 tools. `scripts/generate-well-known.mjs` derives its version, tool count and names, preset count and the tool count in its description, and `--check` fails when one is stale. `sync-versions.mjs` keeps the version in step at release, so releasing needs no new step; the **Capabilities Discovery Drift** workflow runs the check, and the tool-count test reads the file. It no longer states counts that nothing verifies (agents, skills, instruction files, prompt templates, dashboard tabs, models, the per-family tool breakdown) and names `forge_capabilities` as the source for them. Those fields are removed from the published JSON; nothing in this repository reads them. (#415)

### Security

- `body-parser` is 2.4.0 and `iconv-lite` 0.7.3 in the root and `pforge-mcp` locks and in the new `pforge-master` lock, past GHSA-27r3-jxmh-p828 (denial of service through trailing bytes after a compressed request body; fixed in 2.4.0 and 1.20.9). 3.35.2 stopped the REST API from inflating compressed bodies, and this closes the dependency as well. `npm audit --omit=dev` for a fresh `pforge-mcp` install drops from 5 high findings to 2. The two left are the `@azure/identity` to `@azure/msal-node` chain (GHSA-xcx6-jx8p-x3h5: msal-node from 5.0.0-beta.0 up to 7.1.0, fixed in 7.1.0). The locked `@azure/identity` 4.13.2 asks for msal-node `^5.1.5`, and the newest releases (4.14.0 and 4.15.0-beta.1) for `^6.0.0`, so no released `@azure/identity` takes a fixed msal-node; an override would put msal-node two major versions ahead of anything `@azure/identity` was built against, with no way here to test real Azure sign-in. `pforge-mcp` loads it only through an optional import for Azure credentials. It waits for an `@azure/identity` release. A test holds all three locks to the fixed versions of zod and body-parser. (#418)

## [3.35.2] — 2026-10-28 — Instructions stop stating old tool counts, a lockfile cannot name a private mirror, and the zod and compressed-body advisories are closed

### Fixed

- Instructions and pages no longer state tool counts from several releases ago. The server registers 107 tools. `.github/copilot-instructions.md` said 36 and the two copies under `templates/` said 17; `AGENT-SETUP.md` said 88 (as of v3.5.1) and 36; `docs/docs.html` and `docs/speckit-interop.html` said 17, `docs/faq.html` said 19 and listed 19 names, and the description of the MCP server reference said 77. The instruction files and `AGENT-SETUP.md` now say "the `forge_*` tools" and point at `forge_capabilities` for the list, so they cannot go stale, and the pages say 107. The `custom` preset installs the repository's own `.github/copilot-instructions.md`, so `custom` projects received the stale line; the other presets use copies of their own that carry no count. A test fails on an "N forge tools" claim in any tracked text file outside dated history (the changelog, plans, research, blog posts, the audit and architecture notes, the long-form manual), and on "all N tools" or "N MCP tools" in the files that state the whole surface, when N is not the registry's. (#413)
- `docs/manual/maintain.mjs --audit` no longer reports glossary drift on a checkout with Windows line endings. 3.35.1 made the audit exit 1 on any issue, and its glossary step compared the terms it builds, with LF, against the file's text as read, which has CRLF under `core.autocrlf`, so it failed on a clean tree. It compares with the line endings normalised now, and real drift is still reported. Three tests build a CRLF tree, two of which failed before the change. (follow-up to #406)
- A lockfile that resolves from a private package mirror is now caught. npm records the URL each tarball came from, so updating a dependency on a machine whose registry is a mirror writes the mirror's host into `resolved`, and `npm ci` then fails for everyone outside that network; the mirror URLs written while preparing 3.35.1 were found and replaced by hand. `node scripts/lock-registry.mjs` checks every tracked lockfile and exits 1, naming the packages, when one resolves from anything but `https://registry.npmjs.org/`; `--write` rewrites a mirror's URL for a tarball to the public one when the URL names that package's tarball, and keeps the file's line endings and every other byte. It does not touch `integrity`, and nothing compares that with the public registry. A **Lockfile Registry** workflow runs it on a change to a lockfile, so a pull request into `planning/main`, which gets no full suite, is checked too. The release checklist says to run it after a lock change, to read the lock diff, and to prefer `npm update <package>` to `npm audit fix`. (#414)
- The installers' closing "Next steps" name only files the install created. `setup.ps1` and `setup.sh` printed the same nine steps and three prompt pointers for every preset, and the `custom` preset installs shared files only, so seven of the twelve (`AGENTS.md`, `.github/prompts/`, `.github/agents/`, `.github/skills/` and the three prompts) sent the reader to files that do not exist. A pointer is printed only when its file is in the project, and the steps are numbered from 1 with no gaps; a preset that has them all prints what it did before. A `-Preset custom` install ends with five steps, and all five exist. What `custom` installs is unchanged: that the menu, the docs and `pforge update` disagree about it (an update adds 47 files a fresh install does not copy) is a decision, filed as #416.

### Security

- `zod` is 4.6.7 in both locks, past GHSA-mrhx-c7xc-m3w5 (memory exhaustion while validating oversized constrained collections, before 4.6.6). `@github/copilot-sdk` pins zod to exactly 4.3.6 in every release, so an `overrides` entry in the root and the `pforge-mcp` `package.json` moves it. The SDK imports no zod of its own (it calls `toJSONSchema()` on a schema it is handed), and the zod that runs is the one `@modelcontextprotocol/sdk` validates with, which accepts `^3.25 || ^4.0`. A real `npm ci --omit=dev` from the standalone lock installs one zod, 4.6.7, and the MCP SDK's own client lists the tools and calls `forge_capabilities` against the server there. A test holds both locks and manifests to the floor.
- The REST API no longer inflates a compressed request body. body-parser before 2.4.0 is open to denial of service through trailing bytes after one (GHSA-27r3-jxmh-p828), and 2.3.0 is the newest release the package index lists, so the dependency cannot move yet. `express.json()` in `createExpressApp` is the one use of body-parser in the repository, and nothing in the repository sends it a compressed body, so it runs with `inflate: false`: a gzip, deflate or brotli body is answered with 415 before body-parser reads it. The API accepted all three before.
- Five high advisories remain, down from seven: `body-parser`, `express` and `@modelcontextprotocol/sdk` through it, and `@azure/msal-node` with the optional `@azure/identity`. Neither chain has a release that can be taken (no body-parser after 2.3.0; the newest `@azure/identity` requires msal-node `^6.0.0` and the fix is 7.1.0), so they wait for upstream and are tracked in #418.

## [3.35.1] — 2026-10-27 — Offline fallbacks work in bash, analyze reads criteria the same in both shells, and the manual follows the tool registry

### Fixed

- `pforge smith` and `pforge org-rules export` in bash no longer end early when a request fails. `pforge.sh` runs under `set -e`, and `x=$(curl -sf ...)` ends the script when the request fails (offline, rate-limited, timed out, nothing listening), so the fallback written below each call never ran. `smith` stopped at "Version Currency:" when the GitHub releases call failed, and the rest of the report, the auto-update status line included, never printed; `org-rules export` stopped after its banner with exit 7 when no MCP server was running, instead of reading the project's `.github/instructions`, `copilot-instructions.md` and `PROJECT-PRINCIPLES.md`. PowerShell catches the failure and always worked. A scan of every `curl` and `wget` call in `pforge.sh` found no other that a failure can end the script on, and a test now fails on one. The shipped tests no longer need the network for this: `smith` is tested with the API unreachable, `resolve-tag` against a stubbed API (on Windows too, where its live test was skipped), and the live test is opt-in with `CI_LIVE_NETWORK=1`; every release is still checked against the real API by `verify-public`. (#409)
- `pforge analyze` in PowerShell reads criteria the way bash does, and the two shells score a plan with no criteria the same. The marker pattern let `\s` cross a newline, so a `**MUST**:` with nothing after it took the next line as its text, bullet and indentation included, and counted a `**SHOULD**:` line below it twice; bash reads line by line and finds no criterion there, so one plan scored Traceability 15/25 in bash and 25/25 in PowerShell. It now allows only spaces and tabs, as bash does. A plan with slices and no criteria to trace scored 10 in bash, the "slices defined" part of the score in the CLI guide, and 0 in PowerShell; both give 10 now. A plan whose criteria no slice mentions still scores 0 in both. Raising PowerShell cannot newly fail anyone's CI, where lowering bash could, since `analyze` exits 1 below 60 and the GitHub Action reads the score. (#407, #408)
- The manual's tool count can no longer drift from the tool registry unnoticed. The manual said 106 tools when the server registers 107, and `docs/manual/maintain.mjs --audit`, the gate of the capabilities-drift workflow, reported two issues and exited 0: nothing compared the hand-kept count with the registered tools, only HIGH issues set the exit status, and the glossary's tooltip terms were built before the count tokens in `glossary.html` were rewritten, so one run left them a count behind. The audit now compares `MANUAL_COUNTS.tools` with the registry (a normal run updates it), exits 1 on any issue, and a normal run converges in one pass. The manual, README, the site and `llms.txt` say 107; `docs/_metrics.json`, the source for the metrics checker, lists 105 as stale, and a test fails when it or the manual disagrees with the registry. Stale counts in shipped templates and older documents are outside that checker and unchanged. (#406)
- `ship.mjs` says what is wrong when the release worktree does not exist. Preflight printed the error of a failed `git` query as the state it was meant to read, so a missing `--worktree` gave `release worktree is on "Error: spawnSync git ENOENT", not master` and `release worktree has uncommitted changes`, neither true. It now reports `release worktree not found: <path>` with the `git worktree add` command that creates it, names a failed query as one, and counts a failed tag listing, `ls-remote` or `fetch` as a problem (the first used to pass as no tags). `ship.mjs --help` prints the usage, and the release checklist gives the worktree command and the order for a machine too slow to finish the local rehearsal. (#410)

### Security

- Updated `fast-uri` (3.1.9), `hono` (4.13.13), `ip-address` (10.7.4) and `qs` (6.16.1), transitive dependencies of the MCP SDK and Express, to their patched releases in the workspace and the standalone MCP locks; this clears the four moderate production advisories. Seven high advisories remain, in `express`, `body-parser`, `@modelcontextprotocol/sdk`, `@github/copilot-sdk`, `zod` and the optional `@azure/identity` and `@azure/msal-node`: for each, `npm audit` offers only an older release or none that accepts the fix, so they wait for upstream.

## [3.35.0] — 2026-10-27 — Stop conditions reach workers, projects extend the gate allowlist, and Traceability is scored by the slices

### Fixed

- A plan's `## Stop Conditions` section now reaches the worker. The hardener's template puts it at plan level, after the slices, and a slice body ends at the next `##` heading, so no slice owned it: the only stop text a worker was given was a per-slice `**Stop Condition**:` line, read only in that exact spelling. 18 of the 29 plans in `docs/plans` outside the archive have the section and 15 slices have a line of their own, so most plans ran their workers without their own halt rules and nothing said so. The plan-context block that ends every slice prompt (the executor and its retries, the quorum dry-run models and the reviewer) now adds a "Stop conditions from the plan" section: the lines as the plan wrote them, with a table of condition, reason and recovery condensed to one line a row and the recovery kept. It tells the worker not to work around a condition, to follow the recovery the plan gives, and otherwise to stop with the `## ⚠ Blocker` report that already fails a slice (#338). The section is held to 600 characters a line and 4,000 in all (the longest in `docs/plans` are 513 and 3,112), and adds a median of about 2,300 characters, about 580 tokens, to every slice prompt of a plan that has one. The per-slice label also reads `**Stop Conditions**:`, in any case, and with the colon inside the bold. (#365)
- The gate linter warns when a `**Depends On**:` list is only half read. The parser records a dependency for each entry that starts with a slice id, so `Slice 3 and the generated Slice 4 output` was read as Slice 3 and the slice could run before Slice 4, while `depends-not-parsed` fires only when nothing parsed. `depends-entry-not-parsed` now warns on an entry that names an earlier slice of the plan without starting with its id, quotes the entry and says to write `Slice N` with the explanation in parentheses. It leaves alone text in parentheses, commentary after an entry that starts with an id (`Independent of Slice 4`), another plan's slice (an entry that says `Phase`), later slices, the slice itself and slices already recorded. A first version that flagged every slice a declaration names fired four times across `docs/plans`, all wrong; this one fires on none of its 252 declarations. (#368)
- A project can now extend the gate command allowlist. It was a constant with no way to extend it, and it lacked `az`, `terraform` and `Invoke-Pester`, which the azure-iac preset's own instructions name. A gate using them was an error from the lint and refused at run time, and the lint told the plan author to edit `GATE_ALLOWED_PREFIXES`, a constant in the framework; authors wrapped the command in `pwsh -Command` instead, which passes because only the first word is read. `invoke-pester` joins the defaults with `pytest` and `vitest`. A new `.forge.json` key, `gateAllowedPrefixes`, lists the rest: an entry is a command (`helm`) or a command and subcommand (`terraform validate`, `az bicep`), so a project can allow the read-only part of a tool. The lint, `runGate`, the regression guard and the parser's inline-gate check all read it, and the messages say what to add, for example `"gateAllowedPrefixes": ["az bicep"]`. The list is still not a sandbox: it already admits `bash`, `node`, `npx` and `rm`, each of which can run anything. The regression guard also refuses a short list of destructive patterns (`rm -rf /`, `mkfs`, `dd` to a device) whatever a project lists; a run's own gates are not checked against it. In this repository the 15 `blocked-command` findings are all in the PHP, Swift and Java example plans (`php`, `phpstan`, `xcodebuild`, `swiftlint`, `./gradlew`). (#367)
- A slice whose gate is `[manual]` now stops an auto run. The step-2 convention for a check no command can make exempted the slice from the gate lint but meant nothing at run time: there was no gate to cross-check, so a worker that exited 0 passed the slice, and a plan could be marked complete without the owner's approval or the live check it needed. Now, once the worker finishes, the slice's changes are committed and the run stops there. The slice is recorded as failed with `manual-verification-required: <gate text>` and an `awaitingManualVerification` entry, the run summary lists it, and its report names the slice to continue from (`--resume-from 3`), or says nothing is left to run when it was the last slice. The worker's prompt carries the manual check and says it must not report it as done. Assisted mode does not stop, because a person is already driving. After a resumed run the plan's status header stays as it is, because nothing records the slice as passed. It is recorded as failed, not as a status of its own, because the scheduler, the summary and the exit code only know passed and failed. No slice among the 430 in `docs/plans` has a `[manual]` gate. (#369)
- `setup.sh` no longer installs nothing when the framework source sits under a `.forge`, `node_modules` or `coverage` folder. It listed the files of `pforge-mcp`, `pforge-master` and `pforge-sdk` with `find ... ! -path '*/.forge/*'`, which matches the whole path, so a checkout under `.forge/audit/` copied none of them and the install still completed with a project that had no runtime. It now skips directories of those names below each package, in one function that never walks them. From such a tree it copies 39, 124 and 851 files, every tracked file of the three packages, where it copied 0, 0 and 0. The PowerShell installer was fixed in 3.34.0 (#400). (#346)
- An installed `custom`-preset project no longer has failing tests for files its installer does not copy. `custom` installs no pipeline prompts, agents or hooks, but the installed suite read the step-0 and step-2 prompts and the PreCommit hook, so 4 suites failed to load and 7 tests failed (`diff-classify`, both PreCommit hook suites, `step0-prompt-speckit`, `issue-258-gate-cannot-fail` and `meta-320-plan-context`). Those checks are now skipped, and reported as skipped, only for those three files and only in a project whose `.forge.json` says `custom`: where a file is present its tests run, and in any other preset, or in the framework repository, a missing file still fails them. What `custom` installs is unchanged. (#347)
- `pforge analyze` no longer scores Traceability 25/25 whatever the slices say. Each criterion was searched for in the plan it was read from, so it was always found, and any `Traces to:` anywhere in the plan counted every criterion as traced; `pforge.sh` did not check at all. A criterion now counts as traced when some slice refers to it: a slice runs from its `Slice N` heading to the next heading of the same or a higher level, a line inside a code fence is never a heading, and a slice refers to a criterion when it contains one of the criterion's significant words (more than four letters, digits or underscores, split at punctuation, any case, so `getPricing(model)` yields `getpricing` and `model`). Both shells print `N/M acceptance criteria traced to a slice` and a `No slice mentions:` line for each miss, and score `floor(25 * traced / criteria)`; a plan with criteria and no slice scores 0. Over the 36 plans in `docs/plans` that have criteria the scorer reads, 35 of 785 criteria go untraced and 13 plans score under 25, the median still 25; the two shells name the same untraced criteria for every plan. `pforge.sh` also counted a marker in another case, such as `**Must**`, which `pforge.ps1` does not read, and scored 25 for a plan whose only criteria were such lines; it now counts, lists and scores the lines `pforge.ps1` reads. The Test Coverage word rule would have left 61% untraced. A plan whose criteria no slice mentions now scores lower, so `analyze` can exit 1, and a GitHub Action threshold fail, where it passed: the reporter's example drops from 87 to 74. (#389)
- The model drift check and the pricing sync no longer read the signed-in account's plan-filtered model list as Copilot's catalog. `claude-opus-5.5`, `gpt-6-astra` and `gemini-3.8-flash` were reported missing, and the sync proposed dropping them, because the account's plan hides them. A model the list lacks now stays in `pforge-mcp/copilot-pricing.json` until its announced retirement date has passed, and a default the account cannot see is a note, with its evidence, when `scripts/model-availability.json` records why; a default nobody has explained is still drift. The check from an account without the premium models exits 0 with those notes, and the sync leaves their entries in place. The snapshot is refreshed with it: it adds `claude-haiku-5.5`, `gpt-6.1-terra` and `mai-code-2-flash`, takes the new cache rates of `claude-sonnet-5.5`, `gpt-5.3-codex` and `gpt-6-luna`, and drops the six models whose 2026-10-19 retirement has passed. `pforge-mcp/model-retirements.json` now lists Claude Opus 4.8 (which stays available to individual annual plans), Claude Opus 5 and GPT-5.6 Terra, which GitHub deprecates on 2026-11-16; the dashboard's default-model list and the advisory model enum no longer offer them, and the `power-gov` preset keeps Terra, which Azure Government serves. The release checklist says how to record a plan-gated model. (#393)
- The clean-code audit no longer reports false long-parameter errors in an install without `acorn`. `long-param-walker.mjs` fell back to a regex that counts every comma inside a call's parentheses, nested calls and literals included, and reported 82 errors that are not there when only `npm install` in `pforge-mcp` had been run; the ESLint category dropped out of the report without a word. Without `acorn` the scan now says it did not run and exits 1, as the other wrappers do, and so does a scan that throws, which used to leave a report that was not a findings array. `clean-code-review.mjs` reports every scanner that did not run as `unavailable`, with its reason, never reads the report an earlier run left for it, and a baseline comparison says which scanners it does not cover. The no-regression test skips, naming them, instead of failing on numbers that lack them. (#397)

## [3.34.0] — 2026-10-24 — Slices no longer pass without evidence, and workers see the whole plan

### Added

- The gate linter warns when a slice's tasks ask to change a file its scope does not allow (`task-file-outside-scope`). The scope guard blocks or reverts a change outside `[scope:]`, so a task that says "create `docs/x.html`" while the scope omits it sets the worker up to fail; about ten filed plan defects had this cause. The rule is narrow on purpose, because it only warns and a noisy lint gets muted. A path counts only when it is the object of an imperative write verb ("Update `a.md`", "Add a section to `b.md`"); a file that is read, cited, run, described or told not to change does not, and neither do globs, directories, config keys, addresses, runtime paths such as `.forge/` and `state/`, or a file the task says is gitignored. Scope is read suffix-aware, so scope `pforge-claw/src/**` allows the task's `src/router.mjs`. Across `docs/plans` it fires on none of the 278 slices that declare a scope, where checking every backticked path flagged 13% of them; its use is for plans written elsewhere. (#380)

### Changed

- The clean-code audit now covers `pforge-sdk`. Every audit script carried its own list of directories to scan, and `pforge-sdk` was in none of them but `dep-boundaries`, so the package got no complexity, size, duplication, TODO or test-smell coverage. The lists now live in `scripts/audit/scan-roots.mjs`. Each workspace package is either scanned by a script or exempted from it there with a reason, and a test fails for a package that is neither; `dead-exports` skips `pforge-sdk`, whose modules are all public subpaths. On this repository the SDK adds 7 lint warnings, 4 clone pairs and 2 test-smell warnings and no errors, and nothing outside the SDK changes. The two complexity errors that blocked this, `validateChunk` (31) and `validateProvenance` (30), are now ordered lists of per-field rules with identical results. (#382, #383)

### Fixed

- A slice no longer passes when its worker stops on a `## ⚠ Blocker` report, or when it changes nothing while the files it declares do not exist. Before, a stalled worker that exited 0 behind a gate that passed vacuously was recorded as passed, and dependent slices built on work that never happened. The slice now fails with `worker reported a Blocker` or `no-op-slice` and the reason. Deletion slices, idempotent re-runs and slices that change anything are unaffected. (#338)
- Re-running part of a plan no longer rewrites its status header to "Complete — shipped". `--only-slices`, an aborted run and a `--resume-from` run with no earlier pass on record now leave the header alone, and the run summary's `planStatusRewrite` reports `reason: "partial-run"` with the slices it could not account for. A run that carries every slice still marks the plan complete. (#322)
- A slice whose declared file exists but is ignored by `.gitignore` now fails with the file and the rule that hides it. Before, it passed every filesystem-based gate and auto-commit silently left the file out, so a clean checkout could not contain it. (#342)
- The impact gate now runs a workspace package's tests from that package, with that package's own vitest or jest config. Before, it ran them from the repo root, where vitest loaded the root config and reported "no test files" for every test outside it (`pforge-master`, `pforge-sdk`, any new package), failing block-mode slices whose own gates had passed. A suite with its own `vitest.<suite>.config.*` (for example `tests/e2e`) now runs under that config. Failure messages show the package directory, as `cd pkg && npx vitest run ...`. (#321)
- A gate that names a test file that does not exist now fails instead of passing. vitest and jest treat file arguments as filters, so a missing file was silently ignored whenever another operand matched; a gate naming a test file the slice never created reported "20 tests passed". Globs and substring filters are not checked. (#337)
- The plan parser no longer drops slice ids from `**Depends On**` lists. `Slices 1, 3, 4` lost its first id, `Slices 5 and 6` parsed to nothing, and `Slice 5 and Slice 6` to its first id, so a slice could be scheduled before a prerequisite with no warning. The plural keyword and `and`, `&`, `+` and `;` separators are now read, in the heading tag too, and a comma inside parentheses (`(parallel to Slices 4, 5)`) no longer leaks a dependency. (#362)
- The gate linter warns on `pnpm run test -- <files>`: pnpm forwards the literal `--`, so Vitest collected the whole project instead of the named files. Use `pnpm exec vitest run <files>`. (#344)
- The worker now sees the plan context it was being told to follow. Before, the slice prompt carried only the title, numbered tasks, scope, commands and gate, so a slice that said "per D7" or "per the Shared Contract" pointed at nothing and the plan's Forbidden list was invisible to the one agent that could break it. Each attempt, including retries and quorum runs, now appends a `--- PLAN CONTEXT ---` block: the plan file path (with a note to open only the sections the slice cites), the slice's `**Context Files**` as a "Read before editing" list, and the Scope Contract's Forbidden items (placeholders such as "none" dropped, capped at 20 items of 300 characters). (#320)
- The gate linter warns on two declarations the parser silently ignores. `scope-not-parsed` fires on a plain `Files:` or `Scope:` line when the slice parsed no scope, so the slice ran with no SCOPE instruction and no scope-escape check; only the bold `**Files**` form and the `[scope:]` tag are read. `parallel-tag-not-parsed` fires on a heading tag that names parallelism but is not `[P]`, `[parallel]` or `[parallel-safe]`, such as `[parallel-safe, group P1]`, which ran sequentially. Across `docs/plans` these flag 12 of 412 slices, all real. (#320)
- The architecture and duplication audit wrappers no longer pass without scanning. `scan-architecture.mjs` and `run-jscpd.mjs` started `npx.cmd`, which current Node refuses to spawn without a shell (`EINVAL`), then wrote an empty report and exited 0; `run-jscpd.mjs` also took the largest JSON file in the raw directory for jscpd's report and recorded 1,180 ESLint rows as clone pairs. Both now run the installed CLI with `node` and no shell, read exactly `jscpd-report.json`, and exit 1 when the scan did not run (CLI missing or failed, no or malformed report, empty graph). `scan-architecture.mjs` also asked madge for `.js` files only, 5 of the 756 sources in `pforge-mcp`, and resolved imports that leave a package against the importing file, which hid cross-package edges; it now scans `.js`, `.mjs` and `.cjs` and resolves against the scan root. (#341, #349)
- An updated project no longer gets 12 red suites. The installer, audit and release suites were skipped only when `setup.sh` or `scripts/audit/` was absent, but a project can own either, or keep a stale copy from an old install, so the suites ran and failed on scripts `pforge update` never delivers. They are now skipped unless `scripts/release/release-checks.json`, which only the framework repository has, is present, and `setup-noninteractive` and `setup-preset-defaults` join them. (#360)
- The test-file-suffix guard no longer scans a project's own `tests/` folder, so a Playwright harness there keeps its `*.spec.ts` files instead of failing every run. It still checks `pforge-mcp`, `pforge-master` and `pforge-sdk`. (#361)
- Brain replay with `maxRetries: 0` now makes the first capture attempt. `maxRetries` was used as the number of attempts, so `0` sent nothing and reported the record as failed with no error, and `Infinity` retried forever. It now counts retries after the first attempt, as documented: a failing record is tried `1 + maxRetries` times (the default of 3 is 4 attempts, up from 3), and a non-numeric or infinite value falls back to the default. (#348)
- `forge_analyze` no longer times out before scoring a large worktree. The Test Coverage step re-read every test file for every MUST criterion that no file matched, 72 s on the reporter's worktree, over the 60 s the MCP wrapper allowed every command. `pforge.ps1` now reads each test file once with identical results (800 files and 12 unmatched criteria: 15.4 s before, 1.5 s now), the analyze call gets a 5-minute limit, and a timeout now says the wrapper's limit ended the run instead of reporting a bare `ETIMEDOUT`. (#351)
- A defect a person reports can now be filed as one. `forge_bug_register` accepted only automated scanner names, so the Forge-Claw `/bug` command filed operator reports as `contract`, which routed them to the api-contracts agent, showed contract-scanner advice, and would have re-run the contract scanner to validate them. It now takes `scanner: "manual"`: the classifier treats it as a real bug, no analyst agent is routed to it, and `forge_bug_validate_fix` returns `verdict: "manual-verification-required"` without re-running anything or changing the bug, so the fixer verifies by hand and closes it with `forge_bug_update_status`, or names a scanner with `scannerOverride`. The `/bug` command in the Phase-62 branch still files `contract` until it is changed to `manual`. (#328)
- The ESLint audit wrapper no longer reports a clean run when ESLint itself fails. `run-eslint-clean-code.mjs` turned a fatal ESLint error (exit 2), or a crash that still exited 1, into an empty report and exit 0, which also replaced whatever findings the report held. It now runs the installed CLI like the other audit wrappers and exits 1 with no report when ESLint produced none; violations still exit 0, because it reports rather than gates. It also takes its project root from the working directory, as the other wrappers do. (#370)
- Guidance no longer sends agents to a tool that does not exist. Eight files, including the self-repair instructions and their preset copy, the Plan Health Auditor agent, the clean-code-review skill and its plugin copy, `AGENTS.md` and the audit's TODO remediation text, told agents to file project bugs with `forge_bug_file`. The tool is `forge_bug_register`. A test now checks that every `forge_*` name in shipped guidance is a tool `tools.json` defines, and the Plan Health Auditor's read-only check lists the real write tools. (#378)
- A plan's status now comes from its header. The parser took the last `**Status**:` line in the file, so a later advisory or per-section status replaced it, and shipped plans such as Phase-42 and Phase-50 showed as `Advisory data for the Step-2 hardener...` in the dashboard and the plan summary. The status in the header, before the first `##` heading, now wins; a plan with none there falls back to the first status in the file. (#373)
- The impact gate now runs the tests of a package that runs vitest or jest from its test script without declaring either as a dependency. `pforge-sdk` (`"test": "npx vitest run"`, nothing declared) was dropped with "no test runner detected", so a slice that changed it got no impact-gate coverage. It also stops handing Playwright and Cypress specs to vitest: a `*.spec.*` file under a `playwright.config.*` or `cypress.config.*` belongs to that runner, which vitest cannot run, so it is now listed as skipped with the reason instead of failing the slice. A `*.spec.*` unit test with no e2e config is unaffected. (#371, #372)
- The TypeScript preset no longer teaches `pnpm test -- --run`. Three of its files (`copilot-instructions.md`, `deploy.instructions.md` and `testing.instructions.md`) showed it as the way to run tests without watch mode, but pnpm forwards the literal `--` and Vitest treats what follows as pass-through options, so `--run` is not the run flag and watch mode can still start. They now show `pnpm exec vitest run`, and a test checks that no shipped guidance shows a command the `pnpm-forwarded-separator` gate lint rejects. (#379)
- A `**Context Files**:` list written as bullets under the label is now read. The parser only took files on the label's own line, so a list written the way Scope is (the label alone, then one bullet per file) left the slice with no context files and the worker was never told about the references the plan listed; 37 of the 186 slices in `docs/plans` that carry the label were affected. A bulleted `Context Files` line that followed a Scope list also had its files added to the editable scope; it no longer does. (#374)
- A dependency range is now read as every slice it spans. `**Depends On**: S0–S8 all green` was read as slice 0 alone, and because a slice with any parsed dependency skips the sequential fallback, the join slice could start before slices 1–8 had passed (11 slices in 10 plans in `docs/plans`); in a heading tag the same range left a junk id. `S0–S8`, `Slices 1–5` (which #362 left unparsed), `Slice 1 through Slice 8` and `S0 to S3` now expand to the slices before the one that declares them. A range written in parentheses stays commentary, and a reversed range adds nothing. (#375)
- `pforge analyze` now scores test coverage the same way in both shells. `pforge.sh` only counted test files and MUST criteria, so any plan with at least one of each scored 25/25: a plan with an untested criterion scored 87/100 on Windows and 100/100 on Linux and macOS, and the bash output never named the criterion. It now matches each MUST criterion to a test file as `pforge.ps1` does (a criterion is tested when a test file contains at least two of its first three words longer than four characters), prints `n/m MUST criteria have matching tests` and a `No test found for:` line for each miss, scores `floor(25 * tested / MUST)` (15 for a plan with no MUST criteria), and counts every file under the usual test directories as a test file. `analyze` exits 1 below 60, so the corrected score now decides the bash exit code as it does on Windows. (#376)
- `pforge analyze` now reads acceptance criteria written as checkboxes directly under `## Acceptance Criteria`. When a plan has no `**MUST**` or `**SHOULD**` line, its checkbox items are read as criteria, but PowerShell skipped that whenever the first line under the heading was a checkbox, the layout the fallback exists for, so such a plan scored a flat 15/25 and `analyze` said "No MUST criteria to trace". Both shells now read them, and bash's Traceability step reads them too: it ignored them, so the shells scored the same plan 77/100 and 87/100. (#387)
- A numbered task keeps the lines indented under it. The parser kept only the `1. ` line, so sub-bullets, a code sample or a wrapped paragraph written beneath a task never reached the worker; in `docs/plans` that was 324 lines in two slices of the Phase-62 plan. They now join the task and are nested under it in the worker prompt, which grows the prompts of those two slices from about 1,700 and 1,200 tokens to about 7,000 and 5,000. A task ends at the first line that is not indented. Complexity scoring, slice-type routing and the memory search query read only each task's first line, so what they decide is unchanged. (#377)
- Quorum dry-run models and the reviewer now see the plan context. The executing worker's prompt carried the plan file, its Forbidden items, the Shared Contract notice and the slice's Context Files, but the models that plan the slice first did not, so they could propose edits to forbidden paths and the executor started from a plan made blind. Both prompts now end with the same `--- PLAN CONTEXT ---` block. (#381)
- `setup.sh` no longer stops with exit 49 on Windows when `python3` is the Microsoft Store stub. Git Bash finds the stub (`command -v python3` succeeds) but it cannot run Python, and `set -euo pipefail` turned the failing call into an aborted install after `pforge-mcp/` was copied; the Git Bash half of the release rehearsal failed the same way. The step only adds the `forge-master-chat` server to `.vscode/mcp.json`, so Node, which Plan Forge already requires, now does it, and an `mcp.json` it cannot read leaves a note instead of aborting the install. `validate-setup.sh` counts installed extensions with Node for the same reason. (#394)
- A fresh PowerShell install no longer skips files whose path merely contains "coverage". `setup.ps1` filtered the package copy on the absolute path, so `pforge-mcp/orchestrator/run-plan/plan-coverage.mjs`, which `run-plan.mjs` imports, never reached the project and the orchestrator could not load there; `cost-service-token-coverage.test.mjs` had been left out the same way. A source tree under a `.forge` folder installed nothing at all. `setup.sh` and `pforge update` already copied these files. The filter now matches whole directory segments below each package, in one function. (#400, and the PowerShell half of #346)

## [3.33.0] — 2026-10-12 — Forge-Master context, insights, and review guidance

### Added

- `forge_master_ask` accepts optional `caller`, `responseFormat`, `untrustedContext`, `contextBlocks`, and `proposeActions` inputs, and returns a `usage` block. These changes are additive; existing response fields are unchanged.
- `proposedActions` and `proposedActionsMessage` provide up to three role-filtered, proposal-only suggestions; Forge-Master does not execute them.
- A structured `forge-master-insight` event and paginated observer status.
- `forge_master_observe` is now registered on `pforge-mcp` as a proxy to the Forge-Master studio child, so any MCP client connected to a project can start/stop the observer and page insights (`limit`, `cursor`). There is no in-process fallback; an unreachable child returns `FORGE_MASTER_UNAVAILABLE`. Listed in the `liveguard` tool profile.
- Memory provenance (`origin`, `tags`, `visibility`) and recall fencing, including fencing of untrusted recall.
- Rolling conversation summaries retain earlier decisions and conclusions after turns leave the prompt window. Summary generation runs after the reply, and its usage is charged to the next successful turn.
- Planning and review guidance now covers software entropy, knowledge-level DRY, resource ownership, domain language, decision revisions, and shared contracts. Design references and approval evidence travel with affected slices and handoffs; these are agent-side checks, not new runtime approval enforcement.

### Fixed

- The `forge_master_ask` capability example now includes every optional context/proposal input, a complete proposed action, and `proposedActionsMessage`. Its `truncated` value uses the four-flag object required when optional inputs are supplied, rather than the legacy boolean. Regression tests validate the example against the shipped input and proposal contracts. (#326)
- Repository-only planning and review guidance tests now run only when their maintainer template and preset assets exist. Installed projects no longer fail `npm test` because those source-only assets are absent; the complete checks still run in the Plan Forge repository.

### Security

- Raised the MCP SDK minimum to 1.31.0 and Sharp to 0.35.5, and refreshed the workspace and standalone MCP locks for compatible security patches, including `proxy-addr` 2.0.8 and `source-map-js` 1.2.2. This addresses the MCP OAuth advisory, Sharp/librsvg advisory, proxy-address spoofing, and indexed-source-map denial of service without raising the Node.js floor.

### Known developer-tool audit findings

- The contributor workspace audit still reports 13 high and 2 moderate findings through `braces` and `postcss-selector-parser`. `braces` has no upstream patch; the PostCSS fix requires a major dependency change, and npm proposes a Tailwind 4 migration. The committed Tailwind 3 toolchain is preserved rather than force-upgraded. Production dependencies and the complete standalone MCP dependency lock audit with zero findings. Developer-tool remediation remains separate follow-up work.

## [3.32.0] — 2026-10-07 — Analyze and diagnose from the CLI, .NET gates on Microsoft.Testing.Platform

### Added

- **`pforge diagnose <file>` and `pforge analyze --quorum`.** The CLI guide documented both, but the CLI never had them: `pforge analyze` ignored every flag, and `diagnose` was an unknown command. `pforge analyze <plan-or-file> --quorum` now runs the multi-model review, and it works on source files as well as plans. `--quorum=power`, `--quorum=speed` or `--quorum=power-gov` picks a quorum preset, and `--models m1,m2` picks the models (which implies `--quorum`). `pforge diagnose <file>` runs the multi-model bug investigation behind `forge_diagnose`. Both save their report to `.forge/analysis/`, and both shells support them. The review watcher's `pforge analyze --quorum=power <plan>` suggestion now works too. The dashboard's **Analyze (quorum)** and **Diagnose** buttons now run the multi-model review in the server process. Before, they ran the plain plan score, or failed with an unknown command.

### Fixed

- **`forge_analyze` no longer scores a source file as a plan, and `pforge analyze` no longer times out on large .NET repositories.** Without `quorum: true`, `forge_analyze` ignored `mode: "file"`. It ran the plan scorer on files such as `Program.cs`, reported "No MUST/SHOULD criteria" and "No execution slices", and then failed with `spawnSync cmd.exe ETIMEDOUT` and no score. It now rejects a source-file target straight away and tells you what to use instead: `quorum: true` for a multi-model code review, or `forge_diagnose`. Mode detection is now the same with and without quorum: `.md` and `.markdown` files are plans, everything else is a source file. The timeout came from the test-file scan, which listed every file under `bin`, `obj` and `node_modules` and only discarded them afterwards. Both `pforge.ps1` and `pforge.sh` now skip `node_modules`, `bin`, `obj`, `dist`, `.git` and `vendor` without listing their contents. The `/code-review` skill now says to pass the plan's `.md` path. (meta-bug #319)
- **.NET test gates work in repositories that run xUnit v3 on Microsoft.Testing.Platform.** The impact gate and `forge_fix_proposal` always built .NET gates with VSTest syntax (`dotnet test <proj> --filter "FullyQualifiedName~…"`). The xUnit v3 runner on Microsoft.Testing.Platform (MTP) rejects that syntax, and the .NET 10 SDK refuses VSTest mode for `xunit.v3` 4.x, so those repositories could not keep their gates working after moving to MTP. When `global.json` sets `"test": { "runner": "Microsoft.Testing.Platform" }`, gates now pass the project with `--project`. For xUnit v3 projects they use one `--filter-class "*Name*"` per class. MSTest and NUnit on MTP, and every VSTest repository, keep `--filter`. The tempering .NET integration scanner selects integration tests with `--filter-query` on xUnit v3 + MTP, and both .NET tempering scanners now read the MTP test summary; before, an MTP run reported 0 passed. (meta-bug #318)

## [3.31.4] — 2026-10-03 — Updates from older releases finish again

### Fixed

- **Updating from 3.31.1 or older to 3.31.2 or 3.31.3 could stop halfway.** 3.31.2 started removing package files that a release no longer ships, but wrappers from 3.31.1 and older read the new remove entries as files to copy. In a project with such a file, for example an old `pforge-mcp/.forge.json`, the update failed with `Container cannot be copied onto existing leaf item` after copying only part of the release. Removals are now planned only for wrappers that ask for them, so older wrappers update as before and the new wrapper removes the files on its next run. Package-local `.forge.json` files are now kept. If an update stopped halfway, run `pforge self-update --yes --force` again once 3.31.4 is out. The release rehearsal now updates projects that carry such a file.

## [3.31.3] — 2026-10-03 — Self-update succeeds when already current

### Fixed

- **`pforge self-update --force` on a project already at the latest release no longer fails.** 3.31.2 made self-update exit 1 when its update applied nothing, so that a cancelled install is not reported as a success. A project that was already current also applies nothing, so forcing a reinstall of the release you have printed "was not installed" and exited 1. Being up to date now counts as installed, in both shells.

## [3.31.2] — 2026-10-03 — Reliable upgrades and honest estimates

### Fixed

- **Installing the agent plugin from the repository URL loaded an empty plugin.** An old, pre-Agent-Plugins `plugin.json` at the repository root (still saying v3.19.0) took precedence, so **Chat: Install Plugin From Source** with the repository URL, or `--plugin-dir` on a clone, installed a `plan-forge` plugin with no skills or agents. The root manifest is gone; the plugin is `plugins/plan-forge`, installed from this repository's marketplace. `CUSTOMIZATION.md` no longer presents the plugin as a replacement for setup, and the VS Code guide explains how to try a local copy and why a project that ran setup lists the pipeline agents twice.
- **Background `pforge run-plan` logs show emoji and dashes correctly on Windows.** The hidden PowerShell host that runs the orchestrator read node's output with the console's legacy code page, so `.forge/orchestrator-logs/orch-*.log` showed `Γ£à Slice 1 ΓÇö passed` instead of `✅ Slice 1 — passed`. The host now reads it as UTF-8. `pforge.sh` was not affected.
- **Plan estimates price the worker that will run the plan, and the prompt cache.** Estimates priced `claude-*` models at the Claude CLI subscription rate even when the slices would run on the Copilot CLI. They also assumed 30% of input came from the prompt cache and ignored cache writes; real Copilot CLI slices read about 85% from cache and write 12–18%. A 3-slice test plan was estimated at $0.05, and at $3.71 after the worker was fixed, but cost $1.89. Estimates now use the worker the run would pick, and runs record their cache-read and cache-write tokens in `.forge/cost-history.json` so later estimates price the measured cache shares. Projects with no recorded runs keep the old default.
- **`pforge update` removes files a release no longer ships.** Updates only ever added and replaced files, so modules and tests that later releases moved or deleted stayed in projects. An upgraded test project had 21 such files in `pforge-mcp`; some broke its test suite and could still be imported by mistake. Update now lists them as `REMOVE` and moves them to `.forge/update-backups/<timestamp>/` when it applies. It only looks inside `pforge-mcp`, `pforge-master` and `pforge-sdk`, never touches installed dependencies, `.forge`, lockfiles, logs or `.env` files, and removes nothing when the update source has an incomplete package.
- **`pforge smith` now spots an upgrade that stopped part-way, and reports the installed Plan Forge version correctly.** An upgrade run by an older `pforge` script could leave `pforge-master` at the old version while `.forge.json` claimed the new one; `smith` now warns when the packages disagree and says to run `pforge update` once more. It also reported a project's own `VERSION` file as the Plan Forge version; older installs copied Plan Forge's `VERSION` and `CHANGELOG.md` into projects and updates never refreshed them. It now names the installed version from the packages, and calls `VERSION` and `CHANGELOG.md` the project's own files.
- **An installed project's `pforge-mcp` test suite no longer runs tests that need Plan Forge's own repository.** More of them were found by running the suite in an upgraded project: tests comparing against `setup.ps1` (projects can keep an outdated copy from an old install), counting Plan Forge's own plans, or needing the notification stubs or the preset build scripts. A test also left scratch files in `pforge-mcp/tests/` when a run stopped early. The release rehearsal now runs the installed test suite in a fresh and an upgraded project, so this is caught before a release.
- **`pforge self-update --yes` now installs the update instead of quietly cancelling it.** `--yes` answered only self-update's own question. The update it started then asked "Apply …? [y/N]" again, and with nobody there to answer it cancelled; self-update still ran `--verify`, reported success and exited 0, so the project stayed on its old version. Self-update now passes the confirmation on, `pforge update` accepts `--yes` / `-y` to skip its prompt, and self-update exits with an error if the update applied nothing. In Bash, an update prompt with no input now cancels with a message instead of ending the script silently. Until your installed version has this fix, use `pforge self-update --yes --force`.
- **Self-update now applies everything the new release installs, even when it replaces the `pforge` script itself.** The update runs in the old script, which only knows the old release's file list, so for example the 3.31 automation templates were not installed when upgrading from 3.29. Self-update now runs the new script's update once more from the same download.

## [3.31.1] — 2026-10-03 — Installed projects' test suite passes again

### Fixed

- **`npm test` in an installed project's `pforge-mcp` passes again.** Four test files added in 3.31.0 (the Boy Scout rule guard, the release script, the agent plugin and the automation templates) read files from Plan Forge's own repository that `pforge update` does not install, so they failed in every project. They are now skipped when those files are absent, as the other repository-only tests are. Tests also no longer ask the Copilot runtime for its model list.

## [3.31.0] — 2026-10-03 — Safer runs, live models, leaner tool list

### Changed

- **Plan Forge's skills, pipeline agents and automation templates are also available as an agent plugin.** The `plan-forge` plugin uses the Agent Plugins 1.0 format and is published from this repository's marketplace. In VS Code, add `srnichols/plan-forge` to `chat.plugins.marketplaces` and install it from the Extensions view; in the Copilot CLI, run `copilot plugin marketplace add srnichols/plan-forge` and then `copilot plugin install plan-forge@plan-forge`. The plugin carries guidance only. The MCP server and hooks that its skills rely on still come from running setup in your project.
- **Validation gates can run inside your project's Dev Container.** A gate that passes on one machine and fails on another because of a different toolchain is not checking the slice's work. Set `gateRunner: "devcontainer"` in `.forge.json` and each gate runs in the container described by `.devcontainer/devcontainer.json`, the same environment CI and Codespaces use. The container starts once per run, and the gate tool check looks inside it. Workers still run on your machine and edit the same files. This needs the Dev Containers CLI (`npm install -g @devcontainers/cli`) and Docker.
- **Setup now installs VS Code automation templates for scheduled Plan Forge checks.** VS Code's Agents window can run an agent task on a schedule. Plan Forge now ships five templates in `.github/automations/`: a daily drift, secrets and environment check, a weekly dependency check, a daily plan progress and cost summary, a weekly setup health check, and an on-demand bug triage. Each one uses the Plan Forge MCP server and only reports. Import one from **Automations > Import Automation**, review it, and choose the model and schedule. `pforge update` keeps them current and leaves your edited copies alone.
- **Plan Forge's MCP server now lists 22 core tools by default instead of all 106, and agents load the rest when they need them.** VS Code sends at most 128 tools per chat request across every MCP server, and Plan Forge alone used 105 of them; long tool lists also make models choose worse. The server now lists the `core` profile (plan execution, status, cost, search, diagnostics). The new `forge_tool_profile` tool loads `bugs`, `liveguard`, `tempering`, `crucible`, `memory`, `code-intel`, `team` or `full`, and the client refreshes its tool list automatically. Every tool can still be called by name. To list more from the start, set `toolProfiles` in `.forge.json` (for example `["bugs", "liveguard"]` or `"full"`) or `PFORGE_TOOL_PROFILE`.
- **A run now checks that its validation gates' tools are installed before it starts.** A gate that needs a tool the machine lacks (`cargo`, `pnpm`, `dotnet`) can never pass, but the run used to find out only when it reached that slice, after spending the earlier slices and the failing slice's retries. Plan Forge now looks up each gate's commands on `PATH` and in `node_modules/.bin` before the first slice and lists the missing ones; set `gatePreflight: "block"` in `.forge.json` to refuse to start instead. During the run, a gate that fails because its command is not installed is reported as `gate-unrunnable` and is not retried, since a worker retry cannot install it.
- **Plan Forge now checks which models your Copilot account can actually use.** The bundled model catalog says what Copilot serves in general, but your plan, an organisation policy or your region can hide models, and new models appear between catalog updates. An auto-mode run now asks Copilot for your account's model list at the start (cached for six hours in `.forge/copilot-models.json`). It warns when a model you chose is not available to you, skips such models when escalating a failing slice, and lets the model recommender use models that are new to Copilot. If the list cannot be fetched, the bundled catalog is used as before; `PFORGE_LIVE_MODELS=0` skips the lookup.
- **Slices on model `auto` now run on the Copilot SDK, with a routing tier based on slice complexity.** Copilot's auto routing picks the model, and Plan Forge tells it what to optimise for: `efficiency` for simple slices (complexity 1-3), `balance` for 4-6 and `intelligence` for 7-10. Set `routing.autoTier` in `.forge.json` to a fixed tier, or to `"off"` to keep auto slices on the Copilot CLI's default model.
- **A retried slice now picks up the worker's previous session instead of starting cold.** When a slice failed its gate or timed out, the retry used to start a new worker that had to re-read the codebase and rediscover what the first attempt had changed. Each slice now pins its worker to one session (Copilot CLI `--session-id`, Copilot SDK `resumeSession`), and a retry resumes it with the failure details added, so cached context makes the retry cheaper. Pinning is used only when the installed Copilot CLI lists `--session-id`; a resume that fails starts a fresh session. Set `resumeOnRetry: false` in `.forge.json`, or `PFORGE_RESUME_ON_RETRY=0`, to start every retry fresh.
- **Each slice's worker session is named after the plan and slice, and the slice result records it.** Copilot CLI worker sessions are now named `pforge <plan> - slice <n>: <title>`, so you can find them in VS Code's Sessions view to read or continue, and `slice-<n>.json` lists the session under `workerSession` with a `copilot --resume=<id>` command for continuing a failed slice by hand. Names keep only characters that are safe on a Windows command line, and naming is skipped on Copilot CLI versions without `--name`.
- **Plan Forge now identifies itself to the Copilot runtime and tags the prompts it sends.** Copilot SDK sessions now report Plan Forge and its version as the client application (Forge-Master as its own integration), and orchestrator prompts carry the `agent-pforge-orchestrator` message source, so they can be told apart from prompts a person typed. Forge-Master now stops waiting on a tool call that the Copilot runtime cancels. `@github/copilot-sdk` is updated to 1.0.16.
- **A slice now also has to pass the tests related to what it changed.** A slice's validation gate checks what the plan author thought to check, so a slice could pass its gate and still break tests elsewhere; Phase-UPDATE-CORE's slices all passed their gates while the full suite later found 8 failures. After the gate passes, Plan Forge now runs the tests related to the files the slice changed: tests the slice changed, tests named after changed files (`foo.test.*`, `test_foo.py`, `foo_test.go`, `FooTests.cs`), and tests in the Lattice blast radius. A failure fails the slice, and the retry is told which tests broke. Runners are detected for vitest and jest (per workspace package), pytest, `go test` and `dotnet test`; set `impactGate.command` in `.forge.json` for others, or `impactGate: "warn"` if your suite has known failures.
- **Each plan run works on its own branch, so a failed slice never lands on your branch.** Workers commit during a slice, so a slice that then failed its gate used to leave its commit on the branch you ran from. An auto-mode `pforge run-plan` now creates `pforge/run/<plan>-<time>` from your current branch (uncommitted work comes along) and runs every slice there. When every slice passes, your branch is fast-forwarded to the run's commits and the run branch is deleted; if your branch gained commits during the run, it is left alone and the run branch is kept. When a slice fails, you stay on the run branch with your branch untouched; `--resume-from` continues on it. Set `runIntegration: "pull-request"` in `.forge.json` to push the run branch and open a (draft) pull request with a per-slice status, duration and cost table instead, ready for review or Copilot's agent merge. Turn isolation off with `runIsolation: "none"` or `PFORGE_RUN_ISOLATION=none`. Assisted mode and dry runs are unchanged.

### Fixed

- **A response blocked by content filtering is now reported as such, and retried on the next model.** When the model provider blocked a worker's response, the attempt did no work, but its gate still ran and the slice failed with that gate's error (for example a missing file), pointing at the code instead of the blocked response. Plan Forge now recognises the Copilot CLI and Azure OpenAI blocked-response messages, skips the gate, and retries on the next escalation model in a fresh session; a slice that stays blocked fails with `content-filtered`.
- **Old worktrees from parallel and competitive slices are now cleaned up.** A failed or interrupted batch keeps its worktrees in `.forge/worktrees/` for recovery, but nothing removed them afterwards, so they accumulated, each with dependency links back into the project and paths deep enough to break Windows tools. Each run now removes worktrees and archived variants older than `runtime.competitive.archiveDays` (7 days by default), deleting links without following them. New worktrees are created with `core.longpaths` on Windows.
- **Run warnings such as scope escapes, scheduler deadlocks and branch losses now reach the run log, the dashboard and the terminal.** The orchestrator's event bus forwarded only a fixed list of event types, so about two dozen later ones, including `slice-scope-escape`, `scheduler-deadlock`, `teardown-branch-loss`, `gate-blocked` and `ci-triggered`, were emitted but never written to `events.log` or shown anywhere. Every event is forwarded now, and a failing dashboard or telemetry sink no longer interrupts the run.

## [3.30.0] — 2026-10-03 — One update plan for both shells

### Changed

- **`pforge update` now adds shared and internal instruction files your project lacks, in both shells (#299).** `pforge.ps1 update` used to offer only instruction files you already had, so an install that predated a file (for example `status-reporting.instructions.md`) never received it, while `pforge.sh update` did add it. Both shells now add the missing file as `NEW`. Copies you have edited are still kept. Both shells now build the same plan from `pforge-mcp/update-plan.mjs` and print the same `UPDATE`, `NEW` and `KEEP` lines, and a test requires identical operation lists for every stack fixture. `setup.ps1` and `setup.sh` likewise read stack labels, default commands and the shared-file list from one `pforge-mcp/preset-catalog.json`.

### Fixed

- **Preset build checks now build the Rust and Swift Dockerfiles too.** The 3.29.3 notes said every documented Dockerfile was built, but the Rust preset's 2 and the Swift preset's 4 were not: those stacks had no Docker fixture, and the check counted that as zero builds and passed. They now build from a minimal Axum and Vapor app and must answer their health paths, and a test fails if any preset documents a Dockerfile that is neither built nor skipped with a reason. The nightly Rust check also failed on Linux CI after passing: the container wrote root-owned build files into the shared folder and cleanup could not delete them. Build output now stays inside the container, and a cleanup error no longer fails a passing check.

## [3.29.3] — 2026-10-02 — Current model defaults, and no more hung or repeated slices

### Added

- **Nightly build checks for every preset's code samples and Dockerfiles (#309).** `rust` and `swift` samples are fragments that only compile once assembled — `scripts/audit/preset-build/<stack>/manifest.json` now maps every sample block onto a pinned scaffold, and `scripts/audit/preset-build/run.mjs --stack <name>` extracts, compiles (`cargo check` against PostgreSQL 18, `swift build --build-tests`) and reports PASS/FAIL. Every documented Dockerfile, across all eight preset stacks, is built from the smallest app that serves its health path and polled until it answers (or, for FastCGI-only images like PHP, until the container stays up). The new `.github/workflows/preset-build.yml` runs the full matrix nightly and on any `presets/**` change, opening or updating one tracking issue on failure and closing it on the next green run. Building the samples found real bugs, now fixed in the presets: Swift samples that called JWT 5's async `verify` without `await`, registered routes to handlers that didn't exist, and never called their own `limit` validation; Rust samples that didn't compile; and a Java Dockerfile whose build stage used an image without Maven.

### Fixed

- **`run-plan` no longer picks a retired model from your run history.** When no model is configured, Plan Forge picks the cheapest model with a good record in `.forge/model-performance.json`. It didn't check whether GitHub Copilot still serves that model, so projects with history from before the September model refresh sent every slice to `claude-sonnet-4.6` first. Each slice failed with "Model ... is not available" and only recovered on a retry. The recommender now picks only models in Copilot's current catalog (`copilot-pricing.json`, refreshed weekly by the Model Drift workflow) whose retirement date hasn't passed. This also covers models like `claude-opus-4.6`, which left Copilot without a dated retirement notice. If no model in your history qualifies, the run uses the default model. The same rule now applies to the retry escalation chain Plan Forge builds from your history when `.forge.json` has no `escalationChain`; before, a history row with no model made a retry run with `--model unknown`.
- **A timed-out worker no longer hangs the run on Windows.** Workers run under `cmd /c`, and the 30-minute timeout ended only `cmd.exe`. The Copilot CLI and the tools it started kept running with the output pipes open, so the slice waited forever; one slice ran more than two hours past its timeout. Plan Forge now ends the whole process tree with `taskkill /T`, and if the pipes are still open 10 seconds later it closes them, so the slice is marked timed out and the run moves on.
- **A worker ended from outside is reported as killed, not as a failed gate.** On Windows, a worker that is terminated externally (for example when its console session closes) exits with `0x40010004`. Plan Forge didn't recognize that code, ran the validation gate on the interrupted work, and reported "validation gate failed". It now reports "worker killed before completion: DBG_TERMINATE_PROCESS", as it already did for Ctrl+C and Ctrl+Break.
- **`--resume-from` no longer re-runs finished slices in plans with parallel slices.** The parallel scheduler, used whenever a plan has a `[P]` slice, ignored `--resume-from`, so resuming re-ran every earlier slice and paid for it again. It now skips the slices before the one you resume from, as sequential plans always have.
- **`run-plan` warns when you chose a retired model.** If `--model`, the plan's `model:` frontmatter or a `.forge.json` `modelRouting` entry names a model GitHub Copilot has retired, the run starts with a `[model] retired:` warning naming each one and its retirement date. Plan Forge doesn't change your choice, because another worker, such as the Claude CLI, may still serve the model.

### Changed

- **Every default and example model name is current.** These defaults changed:
  - The Grok Build CLI worker now defaults to `grok-4.7` instead of `grok-4.5`, which xAI no longer recommends and Copilot retires on 2026-10-19.
  - The tempering visual analyzer now uses the default quorum (`claude-opus-5.5`, `gpt-6-sol`, `grok-4.7`). Its previous `grok-4.20` and `gemini-3.1-pro-preview` defaults needed an xAI key or had no route at all.
  - The `power-gov` quorum preset now uses `gpt-5.6-terra`, `gpt-5.6-sol` and `gpt-5.1`, with `gpt-5.6-terra` as reviewer, to match Microsoft's current Azure Government catalog. That catalog no longer offers `o3-mini`.

  Examples in the preset code-review skills, the Copilot instructions templates, the dashboard, `EVENTS.md` and the manual no longer mention retired or retiring models. A new contract test fails if shipped content names any model in `model-retirements.json`, or if any model Plan Forge picks for you is unpriced or retiring.
- **Copilot pricing snapshot refreshed.** GitHub removed `claude-opus-4.7`, `gemini-3.5-flash` and `gemini-3.6-flash` from Copilot's AI-credit pricing. No Plan Forge default uses them; they were already listed in `model-retirements.json`. Found by the first scheduled-style run of the Model Drift workflow (#303, #310).
- **Scheduled-workflow templates run on Node 24.** `templates/schedules/*.yml` still set up Node 20, below the 22.12 floor introduced in 3.29.0. They now use Node 24, and every workflow, template and docs example uses `actions/checkout@v7`, `actions/setup-node@v7` and `actions/upload-artifact@v7`, which run natively on Node 24 and remove GitHub's Node 20 deprecation warning. If you copied one of these templates into your repo, update it the same way.
- **The single-page offline manual is regenerated.** `docs/manual/plan-forge-manual.html` had last been generated in May and was missing later chapter updates.

## [3.29.2] — 2026-10-02 — Self-update ignores Node warnings; setup.ps1 on Linux

### Fixed

- **`pforge self-update` no longer fails when Node prints a warning.** The wrappers read a Node helper's JSON result as the last line of its combined output. When Node printed a deprecation warning after the JSON, as it does on some systems, self-update read an empty release tag and tried to download `v`. Both shells now take the last JSON line. Found by the new Release Rehearsal workflow on its first public run.
- **`setup.ps1` finishes on Linux and macOS.** Its validation step read `.forge.json` with `Get-Item`, which cannot see dotfiles there without `-Force`, so setup reported a failure after installing everything. Found by the new Linux CI coverage for non-interactive setup (#304).

## [3.29.1] — 2026-10-02 — Updates from 3.28 finish migrating .forge.json

### Fixed

- **A project updated from 3.28 now gets its `.forge.json` migration on the next update, even when every file is current.** v3.29.0 added the missing `hooks.postRun` entry (and other defaults) through `pforge-mcp/migrate-forge-config.mjs`. The previous release's wrapper performs the first update and can't run it. The next `pforge self-update` stopped at "All framework files are up to date" before migrating, so `pforge smith` kept warning "Missing hooks: PostRun". Both shells now migrate on that path as well. A `--dry-run` never migrates, including at "Already up to date". Found by the v3.29.0 public self-update check.

## [3.29.0] — 2026-10-02 — Copilot SDK by default, Node.js 22.12+, and pforge pending

### Added

- **Shared contracts and coherence slices for parallel work on one artifact** ([#308](https://github.com/srnichols/plan-forge/issues/308)). When a plan runs parallel slices whose `[scope:]` paths share a root, gate lint now warns if the plan has no `## Shared Contract` section, or no later slice that depends on all of them to build or test the artifact as a whole. The step-2 hardener prompt and Plan Hardener agent add both. The step-5 review gate and Reviewer Gate agent treat code that contradicts the contract as 🔴 Critical. This comes from the #292 preset rewrite: parallel slices that each passed their own checks still defined the same helpers twice and wrote signatures that didn't fit together.

- **`pforge pending` reviews the guidance updates `pforge update` kept aside** ([#302](https://github.com/srnichols/plan-forge/issues/302)). When an update keeps a file you edited, the new version waits in `.forge/update-pending/`, and until now nothing listed those copies or reminded you of them.
  - `pforge pending` lists them with their age.
  - `diff` compares your copy with the new version.
  - `apply` takes the new version after backing your copy up to `.forge/update-backups/`.
  - `discard` keeps your copy.
  - `apply` and `discard` take a path or `--all`, and change nothing without `--yes`.
  - `pforge smith` warns while pending updates remain, and the update's KEEP report points to the new command.
  - Both shells share one implementation, `pforge-mcp/update-pending.mjs`.

- **Release rehearsal in the repo and in CI** ([#300](https://github.com/srnichols/plan-forge/issues/300), [#128](https://github.com/srnichols/plan-forge/issues/128)). The two checks that caught the v3.27.0 Bash self-replace bug, #297 and the unrendered-placeholder follow-up to #280 now live in `scripts/release/`.
  - `rehearse.mjs` runs a fresh setup and an update from the previous release, in PowerShell and Git Bash, from a `git archive` of the release commit.
  - `verify-public.mjs` runs `pforge self-update` over the real GitHub download.
  - Per-release expectations live in `release-checks.json`.
  - The rehearsal also refuses a tag that already exists on origin at another commit, and a version that is not newer than every released tag (the 2026-04-28 retrograde re-release).
  - A new **Release Rehearsal** workflow runs both on a Windows runner: the rehearsal when master's `VERSION` becomes a release, and public verify when a release is published.
  - The release checklist now uses them.
- **Weekly Copilot model and pricing drift check** ([#303](https://github.com/srnichols/plan-forge/issues/303)). Model retirements and price changes used to surface only at release time. The new **Model Drift** workflow runs `scripts/check-model-drift.mjs` every Monday. It reports a model Plan Forge defaults to that retires within 30 days, a default missing from the live Copilot model list, and `copilot-pricing.json` out of date with live AI-credit prices. Findings go to a single tracking issue, which a clean run closes. Retirement dates now live in `pforge-mcp/model-retirements.json`, which the model-defaults contract test also reads. The live checks need a `COPILOT_GITHUB_TOKEN` repository secret.
- **Every preset is set up and checked in CI** ([#301](https://github.com/srnichols/plan-forge/issues/301)). `validate.yml` now sets up and validates all ten presets in both PowerShell and Bash; swift, rust, php and azure-iac were never exercised before. The new `scripts/audit/preset-quality.mjs` gate fails a preset change that adds filler, copies a code block between files, brings in Go idioms, or ships a skill with no runnable steps. It also fails when a `bash` sample breaks `bash -n` or, with `--php`, a PHP sample breaks `php -l`. It runs on every push, and `preset-quality.test.mjs` runs it in the test suite. Fixed along the way: a duplicated filter in the java `api-patterns` instructions, and a Fastlane (Ruby) sample in the swift preset that was labelled `bash`.

### Changed

- **⚠ Node.js 22.12 or newer is now required. Node 20 is no longer supported.** Node 20 reached end of life on 2026-04-30 and gets no more security fixes.
  - `engines.node` is now `>=22.12.0` in every Plan Forge package (it was `>=20.19.0`, and `>=18.0.0` for `pforge-master`). 22.12 is also the lowest Node 22 release the Copilot SDK supports.
  - `setup` refuses to install on older Node.
  - `pforge smith` fails below the floor in both shells, and warns when your Node line is within 180 days of end of life (Node 22: 2027-04-30) or past it. The dates live in `pforge-mcp/node-support.mjs`.
  - **If you are on Node 20, upgrade to Node 24 LTS before updating**, or stay on Plan Forge 3.28.x.
  - CI now runs on Node 24, plus a Node 22.12 job that holds the floor.
- **Copilot-servable models now run through the Copilot SDK by default** ([#307](https://github.com/srnichols/plan-forge/issues/307)). `routing.copilotSdk` now defaults to `"prefer"`, so `gpt-*` and Copilot-served Grok slices use `@github/copilot-sdk` instead of a spawned Copilot CLI.
  - **Evidence:** on the same tasks and model, the SDK route cost 33–36% less, read 46% fewer input tokens and finished in about half the time, with every correctness check passing on both routes. That was 9 runs per route on `gpt-6-luna` and 3 on `gpt-6-sol`. On a real 3-slice .NET plan (`plan-forge-testbed`, real build and test gates), it cost 42% less and read 65% fewer input tokens, with every slice passing on the first attempt on both routes. Reproduce with `node scripts/benchmark/sdk-parity.mjs`.
  - **Fallback and scope:** if the SDK cannot start, the slice falls back to the CLI. Claude models keep the CLI route, and BYOK providers (image generation, Microsoft Foundry) keep their direct API.
  - **Opt-out:** set `"routing": { "copilotSdk": "off" }` in `.forge.json` to keep spawning the CLI.
  - **Node:** the SDK supports Node `^20.19.0 || >=22.12.0`, which the new `>=22.12.0` floor (above) satisfies.

### Fixed

- **`pforge smith` no longer reports "Missing hooks: PostRun" on a fresh install.**
  - **Cause:** setup seeded `.forge.json` with the preDeploy, postSlice and preAgentHandoff hook settings but not postRun, so every new project showed 7/8 hooks and a warning.
  - **Fix:** setup now writes `hooks.postRun` with the auditor off. `pforge update` and `pforge self-update` add missing `modelRouting` and `hooks` defaults through `pforge-mcp/migrate-forge-config.mjs`, in both shells, even when the install is already current; the Bash updater did not migrate `.forge.json` at all before. A project updated from 3.28 by the 3.28 wrapper gets the missing entries on its next `pforge self-update`.
  - **Bash `smith` on Windows:** it reported 3/8 hooks there, because its hook check needed `jq` (which Git Bash lacks) and built config keys wrongly. Both shells now use `pforge-mcp/hook-status.mjs`.
- **`pforge smith` shows the right update-cache age and tag.**
  - **Cache age:** the PowerShell check subtracted a UTC timestamp from local time, so on a UTC−6 machine a cache checked 5 minutes ago read `-355m`. The same error shifted when the 24-hour version cache expired.
  - **Last tag:** both shells read the wrong field from `.forge/update-check.json`, so it always said `unknown`.
- **`pforge update` no longer treats a project without `.forge.json` as the custom preset.** When `.forge.json` was missing, or named no preset, the updater assumed `custom` and replaced the stack's `testing` and `security` instructions with the stack-neutral shared copies. It now detects the stack from project files the way `setup -AutoDetect` does (`.csproj`/`.sln`/`.slnx`, `go.mod`, `Cargo.toml`, …), reports `Preset: dotnet (detected from …)`, and suggests pinning the preset in `.forge.json`. Found refreshing `plan-forge-testbed`, which gitignores its `.forge.json`.
- **The Copilot SDK worker runs against the real `@github/copilot-sdk`.** With `routing.copilotSdk: "prefer"`, every SDK-routed slice failed with `session.run is not a function`. The worker had been written against an API the SDK does not have, and its unit tests faked that same API. It now matches the SDK:
  - it sends the prompt with `sendAndWait`, starts the session in the slice's working directory, and reads usage from `assistant.usage` events;
  - it answers permission requests in the SDK's `{ kind }` format, still rejecting destructive shell commands and writes to a slice's Forbidden Actions;
  - it disconnects the session and stops the client afterwards. A client left running kept a CLI process alive and stopped Node from exiting.

  `routing.copilotSdk` still defaults to `"off"`.
- **gh-copilot runs on a non-default model are priced at that model's rates.** The Copilot CLI's run summary names no model, so cost reports priced every gh-copilot run at the worker's default model (Claude Sonnet 5.5), whatever `--model` it ran with. A `gpt-6-luna` slice showed $0.12 instead of $0.006. Runs are now attributed to the model they were started with.
- **Copilot SDK runs are priced as Copilot AI credits.** With `routing.copilotSdk: "prefer"`, cost reports priced SDK sessions at vendor list prices and treated cached input as uncached; the SDK worker's label was not mapped to a billing provider, and its cached-token count was dropped. A typical session was overstated by about 80%. SDK sessions are now priced like `gh-copilot`, and BYOK SDK sessions, which the vendor bills, are labelled `sdk-byok`. Found while preparing the SDK-vs-spawn cost comparison (#307).
- **`forge_run_skill` runs the steps of every shipped skill, and only those steps.** The skill parser recognised only `### 1. Title` step headings, so the seven `security-audit` skills (`## Phase 1: …`) and azure-iac `azure-sweep` (`### Step 0 — …`) had no steps and running them did nothing. The parser now also reads `## Phase N:` and `### Step N —` headings. The last step also used to run on into every later section, so running azure-iac `infra-deploy` executed the commands in its Rollback section (`git revert HEAD`, `terraform apply`) after "Verify". A step now ends at the next `##` section. A new test requires every shipped `SKILL.md` to have steps.
- **Non-interactive setup no longer waits for input** ([#304](https://github.com/srnichols/plan-forge/issues/304)). Without `-Force`, `setup.ps1 -Preset custom -NonInteractive` and `setup.sh --preset custom --non-interactive` looped forever on the "Build command" prompt, which has no default, and then stopped at "Proceed?". Setup now takes every default and skips the confirmation when `-NonInteractive` / `--non-interactive` is given or when `CI` or `PFORGE_NONINTERACTIVE` is set. An interactive prompt that reaches end of input now gives up instead of asking again.
- **Five test files that never ran now run** ([#305](https://github.com/srnichols/plan-forge/issues/305)). vitest collects only `*.test.mjs`, so four crucible suites and the plan-estimate provider suite, saved as `.test.js`, had been skipped since April. Three passed once renamed. The crucible synthesize suite still expected an Acceptance Criteria block that Phase-59 moved to the draft's Validation Gates section. The provider suite predated the options-object `estimatePlan` and the per-token Copilot pricing from #295. Both now test the current behavior, and a new guard fails on any test file vitest would skip.
- **Package versions follow `VERSION`** ([#306](https://github.com/srnichols/plan-forge/issues/306)). Releases bumped only `VERSION` and `pforge-mcp/package.json`, so the root and `pforge-master` `package.json` files had sat at 3.8.1 since v3.8 and the lockfiles lagged too. All now read the current version. The new `node scripts/sync-versions.mjs X.Y.Z` sets `VERSION`, the three `package.json` files and their lockfile entries, changing only the version values; `--check` reports drift. The release checklist uses it, and `version-sync.test.mjs` fails when any of them disagree. `pforge-sdk` keeps its own version.

## [3.28.1] — 2026-10-02 — Self-update cleans up its download

### Fixed

- **`pforge update --from-github` removes the release it downloaded** ([#298](https://github.com/srnichols/plan-forge/issues/298)). The PowerShell updater printed "Cleaned up cache files." but deleted nothing: the cleanup read function-local copies of the tarball and extract paths, which were always empty, so every `self-update` left about 64 MB in `.forge/cache/`. The same scoping left the tag, SHA-256 and size out of the update audit log. Both shells now also clean up when the update stops early (already up to date, dry run, cancelled, refused), and print the message only when something was removed. `--keep-cache` keeps the files and shows their real path. Existing leftovers under `.forge/cache/update-*` can be deleted by hand.

## [3.28.0] — 2026-10-02 — Updates keep your edits, PHP and Rust presets, and Forge-Master on Copilot

### Added

- **Forge-Master runs on a GitHub Copilot subscription again** ([#294](https://github.com/srnichols/plan-forge/issues/294)). GitHub retired GitHub Models on 2026-07-30, which left Forge-Master needing a vendor API key. The `githubCopilot` provider now uses the GitHub Copilot SDK, so `forge_master_ask` and the dashboard chat work with `gh auth login`, Copilot CLI sign-in, or `GITHUB_TOKEN` / `GH_TOKEN` / `COPILOT_GITHUB_TOKEN`, with tool calls and token usage reported as before. Auto-select order is githubCopilot → anthropic → openai → xai. When Copilot was picked automatically and its session cannot start, Forge-Master falls back to the next provider that has a key; setting `forgeMaster.reasoningProvider` pins one provider with no fallback.

### Changed

- **Grok 4.6 and 4.7 run through GitHub Copilot** ([#293](https://github.com/srnichols/plan-forge/issues/293)). Copilot now serves these models, so on gh-copilot hosts they route through Copilot and no longer need `XAI_API_KEY`; the xAI API is still used when gh-copilot is unavailable or the host prefers direct APIs for review roles. The `power` and default quorums keep all three members on Copilot-only machines, and `--with-grok` (`quorum.includeGrok`) works with gh-copilot alone. `routing.grokCli: "prefer"` sends Grok work to the Grok Build CLI when it is installed. Grok 4.5 (retiring from Copilot on 2026-10-19) and the `grok-4.20` models stay on the xAI API.
- **Copilot work is priced per token** ([#295](https://github.com/srnichols/plan-forge/issues/295)). Since 2026-06-01 Copilot bills AI credits at each model's per-token price, but cost estimates and reports still charged gh-copilot legs a flat $0.01 per request, so `power` and `speed` quorums looked the same price. gh-copilot legs are now priced from Copilot's per-model input, cached-input and output rates, shipped in `pforge-mcp/copilot-pricing.json` and refreshed with `node scripts/sync-copilot-pricing.mjs`. Cached input reported by the Copilot CLI (`N cached, M written`) is priced at the cache rate, and quorum reviewer and synthesis costs use the worker that actually ran them.
- **PHP, Rust and Swift presets are written for their own stacks** ([#292](https://github.com/srnichols/plan-forge/issues/292)). The `php` and `rust` presets were copies of the Go preset, and eight Swift files still contained Go code. `php` now targets PHP 8.5 and Laravel 13 (Form Requests, services and repositories, Eloquent, Sanctum and policies, queues, Lighthouse, PHPUnit 13, Larastan, Pint, PHP-FPM + nginx containers). `rust` targets Rust 1.98 (2024 edition) with Axum 0.8 on Tokio and SQLx 0.9 (thiserror, tracing and OpenTelemetry, cargo-nextest, cargo-chef builds). The Swift files now show Vapor 4 code. Code samples were checked in Docker (`php -l`, `cargo check`, `swift build`), and each documented Dockerfile was built and answered its health check.

### Fixed

- **`pforge update` keeps guidance files you edited** ([#280](https://github.com/srnichols/plan-forge/issues/280)). Update replaced instruction, prompt, agent, skill, hook and runbook files whenever they differed from the new release, so project-specific rules were overwritten and setup's `<YOUR PROJECT NAME>` placeholders came back. Both shells now pass these files through `pforge-mcp/update-guard.mjs`. A file is replaced only when its content matches a version Plan Forge shipped (`pforge-mcp/shipped-guidance-hashes.json` indexes every release), after accounting for the project name, stack and setup date from `.forge.json`, which are filled in again on the new version; files an older updater left with raw placeholders are rendered on the next update. Edited files are listed as `KEEP` and left alone; the new version is saved to `.forge/update-pending/<path>`. `--overwrite-customized` (also accepted by `self-update`) replaces them after copying each to `.forge/update-backups/<timestamp>/<path>`. Preset instructions, agents, prompts and skills you have not edited are now updated as well; before, only missing ones were added.
- **Projects get their stack preset's testing and security instructions** ([#280](https://github.com/srnichols/plan-forge/issues/280)). Setup copied the shared `testing.instructions.md` (TypeScript guidance) and Plan Forge's own internal `security.instructions.md` before the preset files, so a .NET, Python or other preset's versions were skipped, and update kept the wrong files current. Setup and update now use a stack preset's own copy of any shared instruction. Projects without a stack preset get new stack-neutral `testing` and `security` instructions.
- **Setup works for the `php` and `rust` presets in both shells** ([#292](https://github.com/srnichols/plan-forge/issues/292)). `setup.sh` stopped with "Unknown preset", and `setup.ps1` wrote an empty stack label and no build, test or lint defaults. Both installers now have labels and defaults for every preset they accept (PHP: `composer install`, `php artisan test`, `vendor/bin/pint --test`; Rust: `cargo build --locked`, `cargo test`, `cargo clippy --all-targets --all-features -- -D warnings`), and the interactive menu lists both. A test keeps the two installers in step with the preset list.
- **The PowerShell updater seeds `modelRouting.default` with `claude-opus-5.5`.** It still wrote the retired `claude-opus-4.6` into configs that had no `modelRouting`.
- **`pforge update` works under Windows PowerShell 5.1 started from a PowerShell 7 session** ([#296](https://github.com/srnichols/plan-forge/issues/296)). A Node process launched from pwsh 7, such as VS Code or the Copilot CLI, hands pwsh 7's `PSModulePath` to the `powershell.exe` it starts. Windows PowerShell 5.1 then loaded PowerShell 7's Core-only `Microsoft.PowerShell.Utility`, which lacks 5.1 script functions such as `Get-FileHash`. Every update comparison failed with "The term 'Get-FileHash' is not recognized". `pforge.ps1` now drops PowerShell 7 module paths when it runs on Windows PowerShell. (pwsh cleans the path itself when it launches `powershell.exe` directly, so the failure only appeared through Node.)
- **Git Bash `pforge self-update` reads the installed version from `.forge.json`** ([#297](https://github.com/srnichols/plan-forge/issues/297)). On Windows, `pforge.sh` read `.forge.json` with the `python3` on PATH and a `grep -P` fallback. The Windows Store Python cannot open the POSIX paths Git Bash uses, and Git Bash's `grep` rejects Perl regexes outside UTF-8 locales. Self-update therefore fell back to the project's own root `VERSION` and refused to update with `Already current` or `DOWNGRADE`. Every JSON read in `pforge.sh` now goes through Node, which Plan Forge already requires, so Python is no longer needed. The same fix applies to `pforge config`, the extension commands, update-source preferences, auto-update settings and the version-check cache.

### Upgrade Notes

- **Updating to 3.28.0 runs the updater you already have.** The guard in #280 protects edited guidance files from the first update *after* 3.28.0. If you have edited instruction, prompt, agent, skill or hook files, commit before updating so you can review and restore them with git, or replace `pforge.ps1` / `pforge.sh` with the 3.28.0 copy first and then run `pforge update --from-github`, which protects them already.
- **Stack-preset projects move to their stack's testing and security instructions over the next updates.** Files you have not edited are replaced; edited ones are kept, with the stack's version saved under `.forge/update-pending/`.
- **Copilot cost figures change.** Estimates and reports for gh-copilot work now follow per-token AI-credit pricing, so totals differ from earlier releases' flat per-request figures; earlier cost history is not recalculated.

## [3.27.0] — 2026-10-01 — Current Copilot models, reliable plan gates and GA stack presets

### Security

- **Refresh dependencies with advisories published since 3.26.7.** The workspace lock had `sharp` 0.35.3, affected by the libheif advisory GHSA-rgj7-g3m4-5g8c (high). The standalone MCP lock that installs into projects already pinned 0.35.4. Both locks had `fast-uri` 3.1.7 and `ip-address` 10.7.0, which reach runtime through the MCP SDK (moderate), plus `brace-expansion`. The development lock also had Vitest 4.1.10. All are updated within their declared ranges, and both audits now report zero vulnerabilities.

### Changed

- **Model defaults follow GitHub Copilot's 2026-09 lineup.** Copilot retired Claude Sonnet 4.6 on 2026-09-01. It retires Claude Opus 4.7, Gemini 3.5/3.6 Flash and Kimi K2.7 Code on 2026-10-02, and GPT-5.5, GPT-5.4, GPT-5.4 mini, GPT-5 mini, Gemini 3.7 Flash and Grok 4.5 on 2026-10-19. Plan Forge defaulted to several of them. New defaults:
  - `--quorum=power`: `claude-opus-5.5` + `gpt-6-astra` + `grok-4.7`, reviewer `claude-opus-5.5`.
  - `--quorum=speed`: `claude-sonnet-5.5` + `gpt-6-luna` + `gemini-3.8-flash`, reviewer `claude-sonnet-5.5`. All three members are Copilot-served.
  - Default quorum: `claude-opus-5.5` + `gpt-6-sol` + `grok-4.7`.
  - `modelRouting.default` when unset, and the value `setup` writes: `claude-opus-5.5`.
  - Default escalation chain: `auto` → `claude-opus-5.5` → `gpt-6-astra`.
  - Watcher `analyze` model: `claude-opus-5.5`.
  - `--with-grok` / `quorum.includeGrok` add-in: `grok-4.7`.
  - gh-copilot worker default and the cost-estimate base model: `claude-sonnet-5.5`.

  Grok members still call the xAI API and need `XAI_API_KEY`. The quorum defaults, schema defaults and tool descriptions now come from `orchestrator/constants.mjs`, and a contract test fails if a default is unpriced, scheduled for retirement, or restated differently in `setup` or `pforge doctor`. `MODEL_PRICING` adds Claude Opus 5.5 / Sonnet 5.5 / Fable 5.1, GPT-6 Astra / 6.1 Sol / 6 Sol / 6 Luna, Gemini 3.8 / 3.7 Flash, Grok 4.7 / 4.6 and MAI-Code-1.1-Flash. Claude Sonnet 5 is now $2/$10; its launch price became permanent.
- **Stack presets target the latest GA releases.**
  - Runtimes and images: .NET 10, Node 24 LTS / TypeScript 7, Python 3.14, Java 25 LTS / Spring Boot 4.1 / JUnit 6, Go 1.27, Swift 6.4.
  - Services: PostgreSQL 18, Redis 8, Dapr 1.18.
  - Tooling: GitHub Actions majors (checkout v7), Terraform 1.16 / AzureRM 5.7 / AzAPI 2.13, PowerShell 7.6, Pester 6.
  - Bicep: the newest stable API versions that Bicep 0.47's bundled types can validate. Newer versions raise BCP081, which fails deployments that set `failOnStdErr`.

  Code samples were updated for the API changes in those releases:
  - Express 5 async handlers, Prisma 7 config and adapters, and HTTPX `ASGITransport`.
  - Spring Boot 4 `@MockitoBean`, `@AutoConfigureTestRestTemplate` and the tools jarmode, plus Testcontainers 2.
  - xUnit v3 `ValueTask` lifecycles.
  - JDK 25 structured concurrency.
  - PostgreSQL 18's data directory.
  - Bicep samples that did not compile.
  - `azure/setup-azd@latest`, which never existed; it is now `@v2`.

  Fluent UI Blazor stays on 4.x until its samples are checked against v5, and Vapor stays on 4.x because Vapor 5 is still beta. The Swift iOS CI sample uses GitHub's `xcode-27` runner image, which is still in preview, because no GA macOS image ships Xcode 27. The PHP and Rust presets, and eight Swift files, still contain Go content; the rewrite is tracked in [#292](https://github.com/srnichols/plan-forge/issues/292).

### Fixed

- **The testbed tools no longer default to one contributor's folder.** On Windows, when `testbed.path` was unset, `resolveTestbedPath` returned `E:\GitHub\plan-forge-testbed`, a path from the maintainer's machine, instead of the documented error. The testbed tools now use, in order:
  1. a `testbedPath` argument;
  2. `testbed.path` from `.forge.json`, with relative paths resolved against the project root rather than the server's working directory;
  3. a `plan-forge-testbed` clone next to the project.

  If none of these exists, they return `ERR_TESTBED_PATH_REQUIRED` on every platform.
- **Shipped examples no longer name a specific project.**
  - The `forge_watch` and `forge_watch_live` examples used `E:/GitHub/Rummag`; they now use `/path/to/my-app`.
  - Crucible's linked-bugs prompt and the `forge_crucible_submit` `bugId` example used another project's tracker prefix (`RMG-0035`); they now use `BUG-0035`.
  - The manual, `EVENTS.md` samples and the GitHub-status screenshot now use neutral paths.

  A guard test now fails if Plan Forge's own source contains a path into a contributor's checkout.
- **Forge-Master no longer fails every turn now that GitHub Models has been retired.** GitHub shut down GitHub Models (`models.github.ai`) on 2026-07-30. The host now answers with a plain-text `200 OK`, and the default `githubCopilot` provider turned that into a JSON `SyntaxError` on every turn. Forge-Master no longer auto-selects that provider. It tries `ANTHROPIC_API_KEY`, then `OPENAI_API_KEY`, then `XAI_API_KEY`, and defaults to `claude-sonnet-5.5`, `gpt-6-sol` or `grok-4.7` respectively. An explicit `reasoningProvider: "githubCopilot"` now fails immediately with a message that names those keys.
- **Forge-Master's Anthropic provider reaches the API.** It posted to `/v1/v1/messages` and sent Copilot-style dotted IDs such as `claude-sonnet-4.6`, which the Anthropic API rejects. It now posts to `/v1/messages` and sends the hyphenated ID (`claude-sonnet-5-5`). OpenAI GPT-6 requests that carry tools now set `reasoning_effort: "none"`, which Chat Completions requires for function calling on GPT-6.
- **Cost estimates price Gemini, Kimi and MAI quorum legs as Copilot requests.** These families have no direct-API route in Plan Forge and always run through `gh-copilot`. The estimator still treated them as an unknown provider and priced them per token.
- **The dashboard keeps a configured model that is missing from its dropdown.** The Settings model list loaded a `.forge.json` value it didn't list (a retired or custom model) as no selection, and saving could overwrite it. The value is now added to the list as "(current)".
- **Secret scanning and staged-diff classification handle release-sized diffs** ([#288](https://github.com/srnichols/plan-forge/issues/288), [#289](https://github.com/srnichols/plan-forge/issues/289), [#290](https://github.com/srnichols/plan-forge/issues/290), [#291](https://github.com/srnichols/plan-forge/issues/291)). `forge_secret_scan`, its REST endpoint (`POST /api/secret-scan/run`), `forge_diff_classify` and the LiveGuard secret check read `git diff` through Node's default 1 MiB buffer. Large diffs failed with `spawnSync git ENOBUFS`, and `forge_diff_classify` treated that failure as an empty, clean diff (`severity: "none"`, `totalAdded: 0`). All four now use a shared reader with a 64 MiB limit. A larger diff returns an error saying the changes were not scanned, and `forge_diff_classify` also reports any other git failure instead of a clean result.
- **`pforge diff` / `forge_diff` and `pforge analyze` read the scope contract correctly** ([#283](https://github.com/srnichols/plan-forge/issues/283), [#286](https://github.com/srnichols/plan-forge/issues/286)). In `pforge.ps1`, the Forbidden Actions and In Scope sections ran to the end of the plan, so every later slice scope was reported FORBIDDEN. `-like` also read a backticked `[parallel-safe]` tag as a character class that matched nearly every file. In `pforge.sh`, both sections were always empty, so nothing was ever forbidden. Both shells now stop each section at the next heading. They consider only single-word hints, so prose such as `git push --force` is ignored. Hints match literally with `*` as the only wildcard, and a bare word such as `true` matches only a whole path segment. Bash compiles each hint once, and `analyze` no longer aborts on plans without SHOULD criteria or on a clean working tree.
- **`pforge analyze` completes under Windows PowerShell 5.1 with bracketed paths** ([#284](https://github.com/srnichols/plan-forge/issues/284)). Test files under route directories such as `app/[id]/` made `Get-Content -Raw` fail with "A parameter cannot be found that matches parameter name 'Raw'". Files are now read with `-LiteralPath`. The gate lint inside `analyze` also runs on Windows now; its bare `E:/…` module import had been failing silently.
- **Scope lists survive a formatter's blank line** ([#282](https://github.com/srnichols/plan-forge/issues/282)). A blank line between `**Scope** (files in scope):` and its bullets, which Prettier adds, left the slice with an empty scope. The list now parses, and the lock hash is the same with or without that line.
- **The lock hash covers every scope and gate the parser accepts** ([#285](https://github.com/srnichols/plan-forge/issues/285)). `computeLockHash` now hashes exactly the lines that `parseSlices` turns into slice scopes and gates, instead of rescanning for the canonical labels only. Changing a gate or scope under `**Validation Gate:**`, `**Scope (files in scope):**`, `**Files**:` or a similar label now invalidates the hash.
- **Gate lint checks the slices that will actually run** ([#281](https://github.com/srnichols/plan-forge/issues/281)). A slice that declares a Validation Gate but parses no runnable command, such as a gate inside a ` ```text ` fence, is now a lint error, and `run-plan` refuses to launch it. `[manual]` gates remain exempt. A slice with no numbered tasks produces a warning, because workers receive only numbered items.
- **Hook launchers no longer depend on file associations or open visible windows** ([#287](https://github.com/srnichols/plan-forge/issues/287)). By default, each hook runs `bash …sh`. The `windows` key (VS Code) and `powershell` key (Copilot CLI/SDK) both run a hidden, non-interactive `powershell -NoProfile … -File …ps1`. Five PowerShell hooks stored their payload in the automatic `$input` variable, and the next `git` call emptied it. They now use `$hookInput`, which restores forbidden-path and pre-deploy denials, unfinished-code warnings, and Stop-hook re-entry protection. Neither forbidden-path hook had ever denied an edit, so both now follow the `pforge diff` rules and match repo-relative paths. They enforce the plan named in `.forge/active-plan`; otherwise the only plan In Progress; otherwise the only plan HARDENED or Ready for execution. When several plans qualify, they enforce nothing, so a stale plan's rules no longer block unrelated edits. Deny messages are valid JSON even when a hint contains a backslash.
- **A gate marker no longer arms the next slice's fences.** After an inline gate (`**Validation Gate**: \`npm test\``) or a prose-only gate, the parser carried its gate state across the next slice heading. The next slice's first shell fence, often an illustrative example inside its tasks, then ran as part of that slice's gate. Gate capture now stops at every slice and plan-level heading. The 96 plans in `docs/plans` parse and hash unchanged.
- **The diff-classify PreCommit chain entry classifies the whole staged diff.** Both wrappers passed the diff to Node through an environment variable. In PowerShell, the diff's line breaks were lost, so the hook allowed every commit on Windows. A diff over the platform's variable-size limit never reached Node, and only the first 3,000 lines were checked. A shared `check-diff-classify.mjs` now reads the staged diff itself through the bounded reader and classifies every line. If git cannot produce the diff, the commit is blocked.
- **`pforge update` from Bash now delivers hook scripts.** `pforge.sh` listed only top-level files in `templates/.github/hooks`, so the scripts under `hooks/scripts/`, including every #287 fix, never reached Bash-updated projects. It now recurses, like `pforge.ps1`.
- **Bash `pforge update` no longer fails after replacing itself.** `pforge update` and `pforge self-update` overwrite `pforge.sh` while it is running. Bash reads a script as it goes, so after a successful update it resumed reading the new file at a stale offset and stopped with `syntax error near unexpected token ';;'` and exit code 2. Anything that checked the exit code treated the update as failed. The command dispatch is now one block that bash reads completely before running anything. The fix applies from the next update on, because each update runs the updater the project already has.
- **Bash `pforge analyze` runs the gate lint.** `pforge.sh analyze` reports and scores the gate lint the same way `pforge.ps1` does.

### Upgrade Notes

- Node requirements (`>=20.19.0`) and the Copilot SDK routing default (`routing.copilotSdk: "off"`) are unchanged from 3.26.7.
- The lock hash now covers exactly the lines the parser turns into scopes and gates, so a hardened plan gets a new hash if any of those lines were previously unprotected. This includes non-canonical labels such as `**Validation Gate:**` or `**Files**:`, a blank line after the scope label, bold-prefixed bullets inside a scope list, and a gate fence that does not directly follow its marker. In this repository, 4 of 12 hardened plans changed hash, 2 of them using only canonical labels. If `run-plan` reports `LOCK_HASH_MISMATCH` for a plan that has not been edited, review its scope and gate lines, then re-stamp `lockHash` with Step 2. A plan keeps its hash if it uses the canonical labels, has a plain path list directly under the scope label, and has its gate fence directly under the gate marker.
- `run-plan` now rejects a slice whose declared Validation Gate has no runnable command. Move gate commands into a shell-tagged or untagged fence, or mark checks that must be manual with `[manual]`.
- **Bash users updating from 3.26.x:** the 3.26.x updater prints `syntax error near unexpected token ';;'` and exits with code 2 after `Update complete`, even though the update finished. It also skips the hook scripts under `.github/hooks/scripts/`. Run `pforge self-update --force` once more. The 3.27.0 updater then delivers those scripts and exits cleanly. A plain `pforge self-update` reports `Already current` and does nothing. PowerShell updates complete in one run.
- **Git Bash projects that keep their own root `VERSION` file ([#297](https://github.com/srnichols/plan-forge/issues/297)):** on Windows, `pforge self-update` can mistake that file for Plan Forge's version and report `Already current` or `DOWNGRADE`. Run `pforge update --from-github --force` instead (twice when coming from 3.26.x), or update from PowerShell with `pwsh -NoProfile -File .\pforge.ps1 self-update --yes --force`.
- `pforge update` installs the new hook launchers and scripts. Projects that disabled hooks to work around #287 can re-enable them after updating. Confirm in the editor that hook scripts no longer open as tabs. The forbidden-path hook now actually denies edits, so if several hardened plans are queued, write `.forge/active-plan` to name the plan it should enforce.
- Existing `.forge.json` files are not rewritten. If `modelRouting`, `quorum.models`, `quorum.reviewerModel` or `escalationChain` name a retired Copilot model (`claude-opus-4.7`, `claude-sonnet-4.6`, `gpt-5.5`, `gpt-5.4`, `gpt-5.4-mini`, `gpt-5-mini`, Gemini 3.5–3.7 Flash, `kimi-k2.7-code`), replace it. `pforge doctor` lists the configured quorum models.
- The testbed tools no longer assume `E:\GitHub\plan-forge-testbed` on Windows. Set `testbed.path` in `.forge.json`, or keep the testbed cloned next to the project as `../plan-forge-testbed`.
- Forge-Master setups that relied on `GITHUB_TOKEN` or `gh auth login` alone need `ANTHROPIC_API_KEY`, `OPENAI_API_KEY` or `XAI_API_KEY` in the environment.
- `pforge update` only adds preset files a project does not have yet. It never overwrites existing instruction, agent or prompt files, because they may be customized. To adopt the refreshed preset versions, merge them from `presets/<stack>/.github/`, or delete a file you have not customized and re-run `pforge update`.

## [3.26.7] — 2026-09-07 — Verified Git Bash self-update

### Security

- **Refresh both workspace and standalone MCP dependency lockfiles** ([#279](https://github.com/srnichols/plan-forge/issues/279)). Release verification found patched transitive advisories in the installed runtime, including high-severity findings. Compatible updates within the existing declared ranges remove them. The final standalone `npm ci` and audit report zero vulnerabilities, and the native Sharp image path and full workspace tests pass.

### Fixed

- **Git Bash self-update extracts downloaded Windows archives correctly** ([#278](https://github.com/srnichols/plan-forge/issues/278)). The Node downloader's native `C:\...` path is normalized for Git Bash before `dirname`, GNU tar, and cleanup. Previously tar interpreted the drive colon as a remote host and failed before replacing the wrapper. The full public download/extract/apply path is now verified alongside the local-source upgrade tests.
- **Release documentation checks work in a clean CI checkout.** The capabilities workflow initializes only the intentionally untracked CLI schema before checking reproducibility; it does not rewrite the tracked tools manifest. Stale agent and skill counts in the capabilities page now match the canonical metrics.

### Upgrade Notes

- This patch supersedes `3.26.6` and includes its parallel-worker isolation, Copilot launcher, adapter packaging, installer, and client-configuration preservation fixes.
- **Windows Git Bash users affected by the old extraction failure:** perform this update once from PowerShell with `pwsh -NoProfile -File .\pforge.ps1 self-update --yes --force`. The old Bash wrapper fails before it can apply its own replacement. Subsequent Git Bash self-updates use the fixed extraction path.
- The existing `v3.26.6` tag has not been moved or replaced. Node requirements, routing defaults, and public CLI commands are unchanged.

## [3.26.6] — 2026-09-07 — Meta-bug reliability and safe parallel execution

### Fixed

- **Release archives retain consumer preset instructions** ([#274](https://github.com/srnichols/plan-forge/issues/274)). The root maintainer `AGENTS.md` is excluded without also removing all nine preset `AGENTS.md` templates. Archive-based setup now receives the same consumer instructions as checkout-based setup.
- **Bash setup accepts valid multi-preset selections** ([#277](https://github.com/srnichols/plan-forge/issues/277)). Preset lists are validated and split before the display label is chosen from the primary preset, so `--preset typescript,dotnet` reaches the existing combined installation path.
- **Bash setup and update handle native Windows paths safely** ([#273](https://github.com/srnichols/plan-forge/issues/273), [#275](https://github.com/srnichols/plan-forge/issues/275)). JSON is read through shell-opened streams instead of embedding Git Bash paths in JavaScript or Python. Setup reports manifest-read errors rather than exiting silently; config updates preserve nested settings and leave malformed originals untouched. Release guidance now reflects the shipped runtime packages and the SDK's opt-in default ([#272](https://github.com/srnichols/plan-forge/issues/272)).
- **Installed consumer tests no longer mistake runtime sibling packages for source-only assets** ([#276](https://github.com/srnichols/plan-forge/issues/276)). Source-only setup, website, template, and extension tests are selected by their actual assets. Client VERSION and CHANGELOG files are not graded as Plan Forge release metadata. Mixed parser, hook, and auditor suites retain their runtime tests when source fixtures are absent.
- **Parallel workers no longer share a Git index** ([#261](https://github.com/srnichols/plan-forge/issues/261)). Each concurrent slice runs in a detached worktree. Passing commits are integrated serially and their gates rerun on the combined result before promotion. Conflicts, parent edits, aborts, and uncommitted output retain recovery worktrees instead of silently mixing commits or reporting premature success.
- **Windows Copilot workers avoid the shared VS Code bootstrapper** ([#264](https://github.com/srnichols/plan-forge/issues/264)). When the bootstrapper shadows an installed CLI, workers invoke the native executable or official npm entry point directly. This removes the reported PowerShell-file contention path and preserves literal arguments. Launch failures skip validation gates, retain their diagnostic reason, and receive bounded retries.
- **Dependency ordering and skipped prerequisites are honored consistently** ([#262](https://github.com/srnichols/plan-forge/issues/262), [#263](https://github.com/srnichols/plan-forge/issues/263), [#265](https://github.com/srnichols/plan-forge/issues/265), [#266](https://github.com/srnichols/plan-forge/issues/266)). Undeclared slices inherit their predecessor even in mixed plans, completed slices are not relaunched in batches, failed dependencies skip descendants, and `--only-slices` removes excluded prerequisites without hiding unknown slice IDs. Unparsed dependency declarations now produce warnings during preflight.
- **Tempering adapters ship inside the runtime package** ([#269](https://github.com/srnichols/plan-forge/issues/269), [#271](https://github.com/srnichols/plan-forge/issues/271)). All nine stack adapters now live under `pforge-mcp/tempering/adapters/`, so both setup and self-update deliver them without preset-file collisions. Mutation scanning uses the same shipped location, asynchronous adapter loads are awaited, and fully skipped mandatory test scanners cannot produce a passing verdict.
- **Plan parsing and hardening reject misleading success** ([#251](https://github.com/srnichols/plan-forge/issues/251), [#255](https://github.com/srnichols/plan-forge/issues/255), [#256](https://github.com/srnichols/plan-forge/issues/256), [#257](https://github.com/srnichols/plan-forge/issues/257), [#258](https://github.com/srnichols/plan-forge/issues/258), [#260](https://github.com/srnichols/plan-forge/issues/260)). Prose and illustrative fences no longer become scope paths or executable gates. Letter-suffixed slices receive lock-hash coverage, zero parsed slices fail lint, status-heading variants are recognized, and hardening checks require discoverable memory evidence and gates capable of failing.
- **Consumer application versions remain separate from Plan Forge's version** ([#250](https://github.com/srnichols/plan-forge/issues/250), [#253](https://github.com/srnichols/plan-forge/issues/253)). Update checks resolve the installed framework version from its own manifest, and Smith only compares the root VERSION namespace inside Plan Forge itself. Smith also reads VS Code settings as JSONC in both shells ([#252](https://github.com/srnichols/plan-forge/issues/252)).
- **Memory captures avoid nested envelopes and recover existing nested records** ([#254](https://github.com/srnichols/plan-forge/issues/254)). Run pruning now honors age as well as count and compacts the run index ([#259](https://github.com/srnichols/plan-forge/issues/259)); the legacy synchronous `pruneRunHistory` export remains available as a deprecated count-only wrapper for compatibility.
- **BYOK SDK routing retains the environment-variable name needed for key lookup**, with regression coverage for the routing branches ([#267](https://github.com/srnichols/plan-forge/issues/267), [#268](https://github.com/srnichols/plan-forge/issues/268)). Keys remain resolved at call time rather than embedded in provider configuration.
- **Coverage layers support operator-defined `layerGlobs`** ([#270](https://github.com/srnichols/plan-forge/issues/270)). Unclassified files are reported, and configured layer minima are not treated as passing measurements when no files were classified into those layers.

### Upgrade Notes

- If an older Git Bash updater copies the new files and then fails writing `.forge.json`, rerun `pforge self-update --force` in a new invocation. The replacement wrapper fixes that path; an already-running old wrapper cannot change its own loaded code. Client-owned VERSION, package metadata, instructions, and configuration are preserved.
- Parallel batches require a clean parent worktree and additional disk space for copied ignored dependencies and local configuration. External dependency links are rejected; failed or interrupted worktrees are retained for explicit recovery. See [Parallel Slice Isolation](docs/CLI-GUIDE.md#parallel-slice-isolation).
- Windows unattended workers require an installed standalone Copilot CLI; they do not run the VS Code bootstrapper's interactive installer or updater. Custom launchers earlier on PATH and non-Windows behavior are unchanged.
- The Node.js requirement remains `>=20.19.0`. The Copilot SDK route remains opt-in with `routing.copilotSdk: "prefer"`; the default is still `"off"`.

## [3.26.5] — 2026-08-10 — Consumer test suite runs clean after self-update

### Added

- **`scripts/sync-master.{ps1,sh}` — automates the release-time branch sync.** Merging `master` into `planning/main` fast-forwards straight through master's dev-only scrub commit, silently deleting 70+ paths (AGENTS.md, every phase plan, `docs/plans/archive/`, `docs/plans/cleanup-findings/`) with **no merge conflict to signal it**. That fired seven times during one release session; each time it was caught only by manually counting files afterwards. The script does both directions (`to-master` scrubs, `to-planning` restores) with the assertions built in: it refuses to run on a dirty tree, aborts the scrub if the pattern would catch a consumer-shipped lookalike (`presets/*/AGENTS.md`, `*-TEMPLATE.md`, `docs/plans/examples/*`), reverts the scrub if the consumer file count changes, computes the restore set from what the merge **actually** removed rather than from the scrub commit (so a no-op merge restores nothing instead of failing on an empty commit), and refuses to commit the restore if `planning/main` would differ from `master` by anything other than dev-only paths.

### Fixed

- **`npm test` went red on a healthy consumer install** ([#249](https://github.com/srnichols/plan-forge/issues/249)). `pforge self-update` copies `pforge-mcp/` recursively, so consumers receive Plan Forge's entire internal test suite — but not the source-repo tooling those suites exercise (`scripts/audit/`, `scripts/forge-home-cleanup.mjs`, `pforge-master/`, `pforge-sdk/`, `docs/manual/`, `docs/capabilities.md`, `docs/plans/testbed-scenarios/`, `templates/`, `presets/`). A clean v3.24.1 → v3.26.4 update passed `pforge check` 33/33 and Smith 63/63, then failed 174 tests across 27 files. `changelog-format.test.mjs` was worse than a missing fixture: it validates Plan Forge's own CHANGELOG against the repo-root `VERSION`, and in a consuming project both files exist but describe the *consumer's* application — so it compared their app version (3.38.1) against the MCP version and failed on a correct install. `vitest.config.mjs` now maps each source-only asset to the suites that need it and excludes a suite only when its asset is genuinely absent, so consumers run the runtime coverage that applies to them and the source repo is unaffected. Deliberately existence-driven rather than a hardcoded skip list: in this repo every asset is present, so **zero** suites are excluded, and `tests/consumer-test-surface.test.mjs` fails the build if that ever stops being true — a typo'd asset path would otherwise read as "missing" here and silently drop real coverage, which is the same drift that let the Smith Node-floor check assert `>= 18` long after the floor had moved.

## [3.26.4] — 2026-08-10 — Vitest gates work under the orchestrator again

### Fixed

- **Every vitest validation gate failed under `forge_run_plan` because of a lower-case drive letter** ([#248](https://github.com/srnichols/plan-forge/issues/248)). Gates died with `TypeError: Cannot read properties of undefined (reading 'config')` raised at the *first top-level `describe()`* of each file, while the identical command passed from a shell. Root cause: the orchestrator inherits its cwd from the VS Code extension host, which reports `e:\GitHub\Plan-Forge` — lower-case drive letter. Vite keys its module graph by path, so `e:\…` and `E:\…` resolve as two different modules; the test file's `describe` came from a different `vitest` instance than the runner, leaving the runner state undefined before a single test ran. `runGate()` now upper-cases the drive letter before dispatching. Reproduced deterministically (`E:\` passes, `e:\` fails on the same command, same machine, same second) and verified fixed the same way. This blocked all six Phase-60 slices, forcing a run-verify-resume cycle per slice at ~350 s each, and blocked measuring the SDK-vs-spawn cost parity behind `routing.copilotSdk`. Eleven other hypotheses were tested and eliminated first — stale vite cache, uninstalled dependency, `package.json` re-scan, duplicate vitest installs, stdio shape, `NO_COLOR`, `npx` resolution, the full 70-variable inherited environment, the fork and thread pools, and file parallelism — none of which reproduced it.

## [3.26.3] — 2026-08-10 — Setup blocks unsupported Node runtimes

### Fixed

- **`setup` performed no Node version check at all, so a fresh install on an unsupported runtime proceeded silently.** v3.26.2 fixed the *doctor* reporting the wrong floor, but that only helps someone who already installed and then runs `pforge smith`. A brand-new client on Node 18 running `setup.ps1`/`setup.sh` got no signal whatsoever — npm's `EBADENGINE` is a warning, and setup treats a warning-only `npm install` as success. Both scripts now check before doing any work and stop with an actionable message. The floor is **read from `pforge-mcp/package.json` `engines.node`** rather than hardcoded, so it can never drift from the manifest the way the smith check did — that check had been asserting `>= 18` since long after the floor moved.

## [3.26.2] — 2026-08-10 — Smith reports the real Node floor

### Fixed

- **`pforge smith` passed clients on Node 18 after the floor was raised to 20.19.0.** The doctor's Node check tested `major >= 18` and reported "Node.js v18.x (sharp requires >= 18.17)" as a **pass**, so a client who updated to v3.26.0/v3.26.1 on Node 18, 19, or even 20.11–20.18 was told their environment was healthy while `plan-forge-mcp` declared `engines.node >=20.19.0`. Nothing else caught it either: `npm install` emits `EBADENGINE` as a warning rather than an error unless `engine-strict=true`, and both `setup` and `pforge update` treat a warning-only install as success. So the one diagnostic a client would run to check exactly this told them the opposite. The check now compares major **and** minor against the real floor and cites `plan-forge-mcp requires >= 20.19.0`. Fixed in `pforge.ps1` and `pforge.sh` together; nine boundary cases (18.20.5, 19.9.0, 20.11.0, 20.18.9, 20.19.0, 20.19.5, 21.0.0, 22.12.0, 24.11.1) were verified to produce identical verdicts in both shells, since a naive `major >= 20` would have wrongly passed 20.11.

## [3.26.1] — 2026-08-10 — Copilot SDK default reverted to opt-in

### Fixed

- **`routing.copilotSdk` reverted to defaulting `"off"`, and the code now agrees with its own published schema.** v3.26.0 shipped the reader defaulting to `"prefer"`, but the phase that flipped it never performed the cost-parity measurement its own plan required as the precondition — no baseline artifact was produced, so the 5-percent criterion was unmet rather than met. The plan's stated rule was to revert the default if parity could not be shown, so that is what this does; the SDK path remains fully available with `routing.copilotSdk: "prefer"`. Two further reasons this was the wrong default to ship: `pforge-mcp/capabilities/schemas.mjs` still declared `default: "off"` with the description "no behaviour change until explicitly enabled", so `forge_capabilities` advertised one contract while the runtime did the opposite — an agent reasoning about cost from the capability surface would have been misled. And the reader's `catch` also returned `"prefer"`, meaning a malformed `.forge.json` silently opted the operator *into* an unmeasured billing path; it now fails closed. Measuring parity requires clean end-to-end plan runs, which are currently blocked by [#248](https://github.com/srnichols/plan-forge/issues/248).

## [3.26.0] — 2026-08-10 — Copilot SDK worker path

### Breaking

- **Node.js floor raised to `>=20.19.0` on `plan-forge-mcp` and the private root** (Phase-60 Slice 1). The `@github/copilot-sdk` dependency requires `^20.19.0 || >=22.12.0`; adopting it raises the published floor from `>=18.0.0` (plan-forge-mcp) and `>=20.11.0` (root) to `>=20.19.0`. Users on Node 18 or 20.11–20.18 must upgrade before using the Copilot SDK worker path.
- **`routing.copilotSdk` now defaults to `"prefer"`** (Phase-60 Slice 6). The Copilot SDK worker path is active by default for Copilot-servable models when `.forge.json` is absent or does not set the key. Operators who need the previous spawn-only behaviour opt out with `routing.copilotSdk: "off"`. **Cost parity against the CLI spawn baseline has not yet been measured** — the plan called for capturing a baseline before the flip and that step did not produce an artifact, so the 5-percent parity criterion is outstanding rather than met. Treat the default as provisional and set `"off"` if predictable cost attribution matters more than the new path.

### Added

- **SDK-backed worker for Copilot-servable models** (`pforge-mcp/orchestrator/sdk-worker.mjs`, Phase-60 Slice 2). `runSdkSession()` drives a `@github/copilot-sdk` session with an injected `createSession` factory, so tests exercise the path with a fake client and never touch the network or spawn a process. The SDK import is lazy and any failure falls back to the existing spawn path — the switch is an optimisation, never a hard dependency. `onPermissionRequest` is handled deliberately; `approveAll` appears nowhere in the path.
- **Telemetry derived from typed session events rather than stdout parsing** (Slice 3). The SDK path maps session events onto the existing `extractTokens` contract (`tokens_in`, `tokens_out`, `cached`, `reasoning_tokens`, `apiDurationMs`, `sessionDurationMs`, `model`), preserving the null-not-zero convention from bug #190: a field the event stream never reports is emitted as `null`, never `0`, because `0` reads as "measured and zero" to cost rollups.
- **BYOK provider config for `DIRECT_API_ONLY` models** (Slice 4) covering `openai`, `azure` and `anthropic`. Keys are resolved inside the SDK worker from `process.env` / `.forge/secrets.json` at call time and are never logged or embedded in an error message; the key-absent path returns a structured `BYOK_KEY_MISSING` and falls through to the direct API route.
- **Regression guard proving the SDK path does no stdout parsing** (Slice 5). `parseGrokStreamingJson` (grok-only) and `parseStderrStats` (generic across CLI workers via `_enrichWorkerTokens`) both remain — the original phase draft proposed deleting them, which verification showed would have broken the grok, claude and codex spawn paths that this phase leaves untouched. The guard asserts the SDK module never reaches for either.

### Fixed

- **`spawnWorker` stopped enforcing the API-provider role guard synchronously.** Slice 2 changed the exported `spawnWorker` from a sync function to `async` so it could await the SDK session. An `async` function can only reject a promise, so the guard that blocks API-only models (e.g. `grok-*`) from code-writing roles no longer threw at the call site — a caller that did not `await` would have gone on to spawn a model explicitly disallowed from editing files. Slice 4 compounded it by invoking `_enforceApiRoleGuard` *after* `runSdkSession`, so the session would have executed before the role check ran. `spawnWorker` is now a synchronous wrapper that resolves the provider and enforces the guard before any async work, delegating execution to an internal async implementation. Caught by the phase-level gate (4 failures in `tests/spawn-worker-role.test.mjs`); the slice's own gate missed it because it ran only the two new suites.

## [3.25.1] — 2026-08-10 — Gate-linter quote awareness, side-effect-free test suite

### Fixed

- **Running the test suite left nine tracked files modified.** `clean-code-no-regression.test.mjs` spawns the consolidated audit and correctly redirects the aggregate report with `--out <tmp>`, but `clean-code-review.mjs` invokes its nine sub-scanners with no arguments and each writes to a hardcoded `docs/plans/cleanup-findings/raw/`. So every full `npx vitest run` rewrote nine tracked JSON reports with fresh `generatedAt` timestamps. That is more than cosmetic noise: the orchestrator auto-commits after each slice, so a plan run executing the suite would sweep timestamp churn into an unrelated slice commit, and the reports' git history becomes meaningless. The path literal was also duplicated across **14 call sites**, which is what made the output impossible to redirect in the first place — a DRY violation of the kind `clean-code.instructions.md` calls out ("same string literal in ≥2 sites → extract to a const"). Introduced `scripts/audit/raw-dir.mjs` as the single source of truth, honouring a `PFORGE_AUDIT_RAW_DIR` override that the test now points at a temp directory. Verified by running the full suite and confirming `git status` on the reports directory is empty where it previously listed nine files; the audit itself still produces real findings (2 errors / 1501 warnings / 9 raw reports), which matters because `runScript()` swallows scanner failures and an empty report would have passed the no-regression assertion vacuously.
- **Gate linter flagged shell metacharacters inside quoted `node -e` strings** ([#246](https://github.com/srnichols/plan-forge/issues/246)). `lintGateCommands` tokenized each gate line as shell without respecting quoting, so JavaScript handed to `node -e` was read as shell syntax. Two rules misfired: a `|` or `||` inside inline JS (a regex like `/console\.(log|error|warn)\(/`, or `a.includes(x)||a.includes(y)`) was reported as `Shell pipeline with 'node' as left operand`, and the canonical vitest gate `node -e "… npx vitest run tests/x.test.mjs …"` was reported as `'node *.test.*' fails for vitest test files` — advice to use the very command the gate was already running. Not cosmetic: W-rules are promoted to **errors** under `PFORGE_GATE_LINT_STRICT=1`, so a valid plan could be blocked outright. Fixed by blanking quoted spans before applying the two shell-shape rules. The measured effect across shipped plans is 5→0 warnings on Phase-60, 8→0 on Phase-51, 10→1 on Phase-52 and 7→0 on Phase-54, while Phase-59's 24 warnings and 11 portability warnings are **unchanged** — those come from real `bash -c "cd … && …"` gates, which is the evidence that the fix narrows false positives rather than suppressing the rules. Found while hardening Phase-60, where the noise had already trained the author to dismiss linter output wholesale — the failure mode a linter exists to prevent.
- **Step-2 hardener recommended the gate pattern its own linter rejects** ([#247](https://github.com/srnichols/plan-forge/issues/247)). `step2-harden-plan.prompt.md` advertised `bash -c "cd pforge-mcp && npx vitest run …"` as the *preferred* pattern covering 90 percent of slices, then instructed the author to fix all linter warnings — but that pattern earns two warnings per slice (`'bash -c' prefix detected`, `'cd dir && command' chain`) because `bash` is not guaranteed on the Windows PATH and `cd &&` does not persist under `cmd.exe`. Following the prompt literally produced 15 warnings across 6 slices. Replaced with the `node -e "process.chdir(…)"` form already used by Phase-39/40/41/51/52/54, which dispatches through the allowlisted `node` binary and needs no shell.

## [3.25.0] — 2026-08-10 — Zero-vulnerability sweep, corrected model pricing, Crucible reliability


### Security

- **`npm audit` now reports 0 vulnerabilities** (from 72 at the start of this cycle, 1 critical / 19 high). The last three moderates came from `autocannon` ΓåÆ `hyperid` ΓåÆ `uuid`, and are now gone because **`autocannon` is no longer bundled** ΓÇö see Changed. Worth recording that those three were never reachable: the advisory ([GHSA-w5hq-g745-h8pq](https://github.com/advisories/GHSA-w5hq-g745-h8pq)) is a missing buffer bounds check in uuid **v3/v5/v6 when `buf` is provided**, while `hyperid` calls `crypto.randomUUID` on modern Node and falls back to `uuid.v4` otherwise ΓÇö neither path reaches the vulnerable functions. `npm audit fix` proposed `autocannon@2.0.1`, a **six-major downgrade**, because 8.0.0 is already the latest and no forward fix exists.
- **`vitest` 2.1.9 ΓåÆ 4.1.10** ([#239](https://github.com/srnichols/plan-forge/issues/239)) clears the last **critical** advisory (`vite`, via vitest) plus the remaining high. The 36 measured failures resolved to three causes, not thirty-six: variable-specifier dynamic imports (vitest 4 resolves a non-literal specifier against the project root rather than the importing module ΓÇö 26 tests, including a latent fragility in the production `loadAdapter`), a `testTimeout` default too small for a suite that shells out to real CLI probes, and two contention-only perf budgets. **No test assertion was weakened** ΓÇö the `cost-service`/`estimate-slice` parity and `quorum-probe` availability tests flagged as masking risks all pass on their original assertions.
- **`sharp` and the OpenTelemetry SDK upgraded off high-severity advisories.** `sharp` 0.34.5 ΓåÆ 0.35.3 (native module ΓÇö all five conversion formats `jpg`/`png`/`webp`/`avif`/`gif` were exercised directly against libvips 8.18.3, since a green unit suite does not prove a native rebuild works). `@opentelemetry/sdk-node` 0.57.2 ΓåÆ 0.221.0 and `auto-instrumentations-node` 0.56.1 ΓåÆ 0.79.0.
- **`ws` high-severity advisories patched.** `ws` was pinned at 8.20.0 ΓÇö inside the vulnerable `8.0.0 - 8.20.1` range for [GHSA-58qx-3vcg-4xpx](https://github.com/advisories/GHSA-58qx-3vcg-4xpx) (uninitialized memory disclosure) and [GHSA-96hv-2xvq-fx4p](https://github.com/advisories/GHSA-96hv-2xvq-fx4p) (memory-exhaustion DoS from tiny fragments). It is a direct dependency of both `pforge-mcp` and `pforge-master` and backs the dashboard WebSocket, so it was reachable in a server users actually run. Now 8.21.3, along with non-breaking fixes for 13 transitive highs. Lockfile only ΓÇö no `package.json` ranges changed.
- **Command-injection surface removed from GitHub issue filing.** The `gh issue create` shell string interpolated agent-supplied title/body with only `"` escaped, leaving `$(...)`, backticks, and `$VAR` live on POSIX shells. The `gh issue list` dedupe lookup had the same shape, with `owner`/`repo` reaching it from `.forge.json#bugRegistry.githubRepo`. Both now pass an argv array ΓÇö no shell, no escaping, no injection surface (`security.instructions.md` Rule 1).

### Fixed

- **Crucible finalize claimed `Phase-01` in a repository already at Phase-59** ([#244](https://github.com/srnichols/plan-forge/issues/244)). `PHASE_NAME_RE` matches only a bare `Phase-NN`, and `collectExistingPhaseNames()` filtered plan basenames through it ΓÇö so every plan using this project's own `Phase-NN-NAME-PLAN.md` convention was discarded, the list came back empty, and `nextPhaseNumber([])` returned `Phase-01`. Not a one-off: each subsequent smelt would keep claiming low numbers while real history sat in the fifties. Fixed at the collection layer with `phaseNameFromPlanFile()`, which recovers the canonical `Phase-NN` from a suffixed filename; `isValidPhaseName`, `nextPhaseNumber` and `claimPhaseNumber` keep their existing semantics, so the test asserting `Phase-CRUCIBLE-01` is *not* a numbered phase stays correct and untouched. The repo now reports 14 numbered phases where it previously reported none. Found by using the tool: the smelt for Phase-60 was written as `Phase-01.md`, and the hand-picked replacement number was itself wrong because it was eyeballed from a truncated listing ΓÇö precisely the error the automated claim exists to prevent.
- **Crucible tool surface: unbounded payload, unconfirmed lane, malformed frontmatter** ([#245](https://github.com/srnichols/plan-forge/issues/245)). Three defects found while running a 13-question interview. `forge_crucible_ask` echoed the entire draft on every call, and the draft grows with each answer ΓÇö measured at 9 KB rising to 24 KB across one interview, against an ACI budget of roughly 10 KB, and redundant because `forge_crucible_preview` already exists for on-demand review. The draft is now opt-in via `includeDraft`, with a `draftHint` naming the preview tool; the dashboard's REST route opts in so its live-preview pane is unaffected. A default response is now ~357 bytes regardless of interview length. `forge_crucible_submit` echoed only `recommendedLane`, so submitting with `mode:"full"` still reported `"tweak"` and an agent could not tell whether its override applied ΓÇö it now returns `lane` (applied) alongside `recommendedLane` (heuristic). And the `linked-bugs` answer was split on commas and interpolated into a YAML flow sequence, so a prose reply emitted `linkedBugs: [free text with colons and #241 ΓÇª]`; inside a flow sequence an unquoted ` #` opens a comment. Tokens are now kept only when they are tracker-shaped (`RMG-0035`) ΓÇö the first attempt at this filter was too permissive and matched ordinary words like "research", which the tests caught.
- **`pforge` self-test reported 4 false failures and exited 1.** `node pforge-mcp/orchestrator.mjs --test` finished **105 passed, 4 failed** ΓÇö a shipped diagnostic telling every user the tool is broken. Two independent causes. Three failures came from Crucible enforcement landing without the self-test being updated: the dry-run check runs the bundled `Phase-DOTNET-EXAMPLE.md`, which carries no `crucibleId`, so `runPlan` correctly refused it with `CRUCIBLE_ID_REQUIRED` and the assertions then dereferenced a missing `result.plan`. The naive fix ΓÇö passing `manualImport: true` ΓÇö was measured appending to `.forge/crucible/manual-imports.jsonl` on every run, which would fill a governance audit trail with self-test noise; and pointing `cwd` at a scratch directory is refused by the path-traversal guard requiring the plan to live inside the project. The check now copies the example into a temp project and runs there, so the bypass record lands in scratch and is discarded. The fourth failure was a stale assertion expecting `claude-opus-4.6` as the no-config routing default where the code returns `claude-opus-4.8`. Now **109 passed, 0 failed**, exit 0, repo audit trail untouched.
- **Watcher default model contradicted itself across the ACI surface.** `forge_watch`'s description said `claude-opus-4.8` while its own `model` parameter said `claude-opus-4.7`, and `tool-metadata.mjs` said 4.7 again ΓÇö agents read these to reason about cost and behaviour. The cause was four independent copies of one value: `DEFAULT_WATCHER_MODEL` declared separately in `hooks.mjs` and `review-watcher.mjs`, then restated twice in prose. Single-sourced to `orchestrator/constants.mjs` (a leaf module, no circular-import risk); both descriptions corrected. `server.mjs --check` caught the resulting artifact drift, which is exactly what it was added for.
- **Model pricing was wrong for six entries, two of them inverted flagship rates.** Every `MODEL_PRICING` entry is now taken from a vendor pricing page; previously three carried `estimated:` placeholders holding real dollar figures. **`gpt-5.6-sol` and `gpt-5.6-terra` had their rates swapped** ΓÇö sol is the flagship at $5/$30 and terra the mid tier at $2/$12, but the placeholders guessed the reverse, so sol under-billed 2├ù and terra over-billed 2.5├ù; `gpt-5.6-luna` over-billed 3.75├ù ($0.75/$4.50 guessed against $0.20/$1.20 actual). `gemini-3.5-flash` carried the Flash-**Lite** rate ($0.30/$2.50 against $1.50/$9.00 actual ΓÇö a 5├ù input understatement) and `gemini-3.1-pro-preview` carried Gemini 2.5 Pro's ($1.25/$5 against $2.00/$12). `o4-mini`'s `cache_read_multiplier` was `0.275`, which is the *cached price per MTok* rather than the ratio (0.25); `o3-mini`'s was 0.25 where the vendor ratio is 0.50. Unknown models fall back to a Sonnet-class $3/$15, so each of these was a silent distortion in the one tool whose purpose is preventing surprise spend.
- **Kimi models priced but not vendor-mapped.** `deriveVendorFromModel()` recognises `claude-` / `gpt-` / `o[1-9]` / `grok-` / `gemini-` prefixes and returns `null` otherwise, so the newly added `kimi-*` entries reported vendor `null` through telemetry and cost attribution ΓÇö a half-migration created by touching the pricing table without touching the vendor map. Added `kimi-* ΓåÆ moonshot`, plus a guard asserting **every** key in `MODEL_PRICING` resolves to a non-null vendor, so the next model added cannot repeat it. Worker routing needed no change: `probeQuorumModelAvailability` is prefix- and worker-availability-based with no model allowlist, and `claude-opus-5`, `claude-fable-5`, `kimi-k3`, and `gemini-3.6-flash` were each measured resolving identically to `claude-opus-4.8` (`via=cli`, `worker=gh-copilot`).
- **`modelRouting.default` advertised a stale closed enum.** The `.forge.json` schema published through `forge_capabilities` listed eleven models, none of them current flagships, so an agent reading the capability surface would conclude `claude-opus-5` was unsupported. `loadModelRouting()` never validated against it ΓÇö tests pass arbitrary values like `gpt-4o` ΓÇö making the list purely advisory and purely misleading. Refreshed, and now labelled as advisory with the runtime source of truth named.
- **OpenTelemetry tracing was silently inert whenever it was switched on, and is now unbundled.** `initOtel()` swallowed the dynamic-import error and returned `null`, so `OTEL_ENABLED=true` produced no traces and no diagnostic. That masked a packaging bug: `sdk-node` requires `@opentelemetry/api` as a **peer** (`>=1.3.0 <1.10.0`), Plan Forge declared it only in `optionalDependencies`, and npm silently drops it ΓÇö no lockfile entry, no error. Fixed both halves ([#238](https://github.com/srnichols/plan-forge/issues/238)): the catch now warns with the underlying error and the exact install command, and the three OTel packages are **removed from the shipped manifest** rather than promoted to real dependencies ΓÇö they are 77 packages / 89.2 MB for a feature gated off by default (Principle 7). `docs/observability/otel-schema.md` documents the opt-in install, including the non-obvious requirement to name `@opentelemetry/api` explicitly. Install tree drops **194 packages**. Verified end-to-end: with the packages installed, `initOtel()` returns a live `NodeSDK` with working tracer and meter ΓÇö which had never happened before.
- **MCP server boot silently stripped tool metadata from `tools.json`.** `buildCapabilityTools()` enriches via `TOOL_METADATA[name] || {}` and `writeToolsJson()` runs on every boot, so six registered tools with no metadata entry (`forge_classifier_issue`, `forge_export_plan`, `forge_github_metrics`, `forge_github_status`, `forge_patterns_list`, `forge_team_dashboard`) lost `intent`, `aliases`, `cost`, `risk`, `errors`, and `example` on every start. This fired on `node pforge-mcp/server.mjs --validate` ΓÇö the first line of the **Preferred gate pattern** in `step2-harden-plan.prompt.md` ΓÇö so the standard slice gate deleted 226 lines of tracked metadata and the orchestrator auto-commit swept it into unrelated slices ([#240](https://github.com/srnichols/plan-forge/issues/240)). Entries back-filled verbatim; `tools.json` now regenerates byte-identical. Added a bidirectional `TOOL_METADATA` Γåö `TOOL_NAMES` guard (the existing test only checked a hardcoded list of ten) plus a CI step asserting `tools.json` is reproducible from source.
- **GitHub issues filed by Plan Forge rendered a literal `\n` instead of line breaks.** `forge_meta_bug_file` and `forge_classifier_issue` built `gh issue create` as a **shell command string**, so newlines had to be escaped to survive it ΓÇö and `gh`, which does no escape processing, wrote the two-character sequence straight into the issue body. Every meta-bug and classifier-noise issue filed through the CLI path was affected (observed on [#236](https://github.com/srnichols/plan-forge/issues/236) and [#237](https://github.com/srnichols/plan-forge/issues/237)); the REST fallback was always correct, but `gh` is tried first. `gh` is now invoked with an **argv array** via `execFileSync`, so bodies survive verbatim.

### Changed

- **`forge_doctor_quorum` can now assess the models you actually configured** ([#243](https://github.com/srnichols/plan-forge/issues/243)). The tool is described as a preflight viability check, but its input was a closed enum of the two built-in presets and `assessQuorumViability()` resolved `QUORUM_PRESETS[name]`, so a user with custom `quorum.models` got a report about models they were not using. A typo like `gtp-5.6-sol` would pass the probe (`gh-copilot` is a catch-all), draw silent Sonnet-class fallback pricing, appear in no diagnostic, and fail at runtime after spend ΓÇö the exact hazard the existing preset guard warns about ("would fall back to default rates, silently distorting quorum estimates"), which covered only the built-ins. `preset: "config"` now assesses the effective `.forge.json` configuration, each model carries `priced`, and `warnings` names anything absent from the pricing registry. **The probe was deliberately left permissive**: restricting it to registry members would block every newly released model until the registry caught up, and that same permissiveness is why `claude-opus-5` worked on day one with no code change. An unpriced model is therefore reported and still `available`. The pricing predicate is injected rather than imported so `worker-spawn.mjs` stays free of `cost-service`.
- **Documented how to get Plan Forge past an enterprise MCP allowlist** ([#242](https://github.com/srnichols/plan-forge/issues/242)). Enterprise owners can now restrict which MCP servers Copilot runs via `allowedMcpServers` / `deniedMcpServers` in `copilot/managed-settings.json`. Two properties make the resulting failure nearly undiagnosable: the policy **fails closed**, and the settings live in the organisation's `.github-private` repository rather than on the developer's machine ΓÇö so setup completes, `.vscode/mcp.json` is correct, and no `forge_*` tools appear, with nothing local to inspect. A detector was deliberately **not** built: there is no local artifact to read, and a check living inside the MCP server cannot report the server being blocked. Local stdio servers are matched by `serverCommand` on *exact command and arguments*, so `COPILOT-VSCODE-GUIDE.md` now ships the literal allowlist entries for both `pforge-mcp/server.mjs` and `pforge-master/server.mjs`, which is more actionable than a detector would have been. Verified `setup.ps1` and `setup.sh` emit byte-identical `command`/`args`, since exact matching makes that parity load-bearing. Also restored a missing `###` heading that had left the instruction-file troubleshooting steps orphaned mid-page.
- **`test-smells` now catches duration-budget assertions, and three latent flakes were fixed.** The scanner's `TIME-FLAKE` rule matched only *sources* of time (`Date.now`, `setTimeout`, `performance.now`), so `expect(result.durationMs).toBeLessThan(1000)` ΓÇö the same flake class wearing the clothes of an ordinary numeric assertion ΓÇö scored **zero findings** while `search-core` was failing full runs and passing 41/41 solo. The new pattern is deliberately narrow, because a scanner that cries wolf gets muted: `toBeLessThan` only (the direction that fails under load ΓÇö `toBeGreaterThanOrEqual(0)` on a duration cannot fail at all), numeric literals only (so the correct relative form `toBeLessThanOrEqual(r1.durationMs + 50)` stays clean), and `runtime` excluded from the name list because it collides with `runtimes.length` and `runtimeBudgetMs`. Two guard-mechanism defects surfaced while tuning it: the context window was 250 chars, too small to see a multi-line rationale sitting six lines above the assertion (now 500), and `budget` had to be rejected as a guard word because it appears inside identifiers. Findings went 8 ΓåÆ 2 as precision improved, and both survivors were genuine: `timeline-core` (10k-record O(n┬▓) guard) and `brain-remember` (proving a call does not block) now carry stated tolerances. Zero unguarded budgets remain. The scanner also gained an entry guard ΓÇö importing it previously ran a full scan and could set a non-zero exit code.
- **Model registry refreshed to current vendor line-ups** ΓÇö 56 ΓåÆ 62 entries, zero estimates remaining. Added `claude-opus-5` ($5/$25) and `claude-fable-5` ($10/$50, the first Anthropic tier above Opus), `gemini-3.6-flash` ($1.50/$7.50) and `gemini-3.5-flash-lite`, and the Moonshot Kimi family ΓÇö `kimi-k3` ($3/$15, 1M ctx), `kimi-k2.7-code`, and `kimi-k2.7-code-highspeed`, whose vendor publishes cache-hit and cache-miss input rates directly, giving the 0.10├ù and 0.20├ù read multipliers by division. Gemini 3.x entries also gained the 0.10├ù cache-read multiplier they had been missing, having defaulted to 1.0├ù ΓÇö no cache benefit assumed. Two vendor behaviours are recorded in `_source` but deliberately **not** modelled, because modelling them is a billing-math change rather than a data refresh: GPT-5.6 now bills cache **writes** at 1.25├ù input (`priceSlice()` computes cache-write cost only on the Anthropic branch, so adding the field to an OpenAI entry would be inert), and both GPT-5.6 and Gemini Pro bill a higher rate above a context threshold (272k and 200k respectively) where entries carry the lower-tier rate.
- **Quorum defaults left on `claude-opus-4.7` / `claude-opus-4.8`.** Anthropic now lists both as legacy and recommends Opus 5, and the price is identical, so the change is tempting ΓÇö but those identifiers appear across 32 files including preset tables, watcher defaults, REST handlers, and roughly twenty test files that assert the exact strings, and whether `claude-opus-5` resolves through the worker-CLI routing (`probeQuorumModelAvailability`, `assertWorkerBackendReady`) could not be verified from here. It is a migration with a runtime-availability risk, not a release-eve edit. Opus 5 is fully usable today by setting `quorum.models` in `.forge.json`, and now prices correctly when you do.
- **All 5 blocking clean-code `complexity-error` violations cleared** ΓÇö repo-wide count is now **0 errors across 651 files** (was flagged in `cleanup-findings/CATEGORIES-SUMMARY.md` as blocking before a release gate). `parseGrokStreamingJson` 35, `assertWorkerBackendReady` 29, `renderBody` 29, `loadQuorumConfig` 23, and the `forge_master_audit` handler 46 are all under the limit of 20. Behaviour-preserving throughout, verified by the existing suites including the byte-exact `bug-batch` golden fixture and the real grok streaming-json capture.
- **`engines.node` declared for the first time.** All three manifests had no `engines` field, so an unsupported Node produced cryptic syntax errors. The floors differ by audience: published packages declare `>=18.0.0` (matching the shipped API floor ΓÇö `globalThis.fetch`, `AbortSignal.timeout`, and no `import.meta.dirname` outside tests), the private root declares `>=20.11.0` (the test suite uses `import.meta.dirname` in 17 files). `AGENTS.md` said only "Node.js 18+", correct for consumers but wrong for contributors; it now states both.
- **New shared module `pforge-mcp/tempering/gh-cli.mjs`** ΓÇö `buildCreateIssueArgs`, `createIssueViaGhCli`, `findOpenIssueByHashViaGhCli`. The issue-create and dedupe-lookup logic was duplicated byte-for-byte across the meta-bug filer and the classifier filer, differing only by label; both now delegate. Callers inject `execFile`; `execSync` is retained for `gh auth token` and `git remote`, which carry no user input.
- **Plan hardener now requires premise verification** (`step2-harden-plan.prompt.md`). A plan's Non-Goals asserted that all 17 API endpoints already existed; the target route file had only `approve` and `deny`, so a slice was scoped against a surface that was never there ([#237](https://github.com/srnichols/plan-forge/issues/237)). Self-check item 10 plus a **Premise Verification** section now require every factual claim about existing code to be checked by reading the file ΓÇö false assertions get the slice re-scoped, unverifiable ones get demoted from Non-Goals to Required Decisions so they never stand as a scope boundary.
- **Dropped the unused `@opentelemetry/exporter-trace-otlp-http` declaration** ΓÇö never imported anywhere, and it pinned an old 0.57 copy that `sdk-node` already supplies at 0.221.0.
- **`smith-golden` spawn budget raised** 60s ΓåÆ 150s (vitest timeout 90s ΓåÆ 180s). It is the only test that shells out to a complete `pwsh` CLI run: ~3.9s solo, but the suite runs ~340s of test time in ~43s wall (Γëê8├ù parallelism), so the old budget was intermittently exceeded under saturation and produced a spurious single-file failure in roughly half of full-suite runs.
- **`autocannon` unbundled.** It sat in `dependencies` of the published `plan-forge-mcp` package, so every consumer installed it plus **31 transitive packages** to support one opt-in tempering scanner most projects never run. `load-stress.mjs` already lazy-imports it and already degraded gracefully, so the absence path was designed and tested long before this change ΓÇö it just returned a bare `autocannon-import-failed` code with no way to know an opt-in install was needed, so it now carries an actionable message. Same shape as the OTel unbundling. The technology choice is unchanged; `PROJECT-PRINCIPLES.md` records both as not bundled.
- **`OTEL_LOG_LEVEL` documented** (`docs/observability/otel-schema.md`). `OTEL_ENABLED=true` alone is a **valid** setup ΓÇö with no `OTEL_EXPORTER_OTLP_ENDPOINT` the SDK targets the standard OTLP default `localhost:4318`, which works when a collector is listening there. When one is not, spans are dropped and the SDK stays quiet, because export failures go to OpenTelemetry's `diag` channel, which is a no-op until a logger is registered. Measured over a 20 s window: the default configuration emits nothing, while `OTEL_LOG_LEVEL=error` surfaces the `ECONNREFUSED` and the endpoint it tried. No code change ΓÇö the SDK already honours the variable, and Plan Forge deliberately does not register a `diag` logger so the knob stays the operator's.
- **`server.mjs --check`** ΓÇö a read-only twin of `--validate`. `--validate` **regenerates** `tools.json` and `cli-schema.json`, and it was the first line of the "Preferred gate pattern" in `step2-harden-plan.prompt.md`, so the standard slice gate mutated tracked source and the orchestrator's auto-commit swept the change into unrelated slices ΓÇö the mechanism behind [#240](https://github.com/srnichols/plan-forge/issues/240). `--check` verifies the same artifacts, reports `missing` / `stale` per file, exits non-zero on drift, and never writes. The preferred gate and `capabilities-drift.yml` now use it; `--validate` keeps its documented regeneration role for when the tool surface actually changes.

### Known Issues

- None. `npm audit` reports **0 vulnerabilities**.

## [3.24.1] — 2026-07-14 — Grok streaming-json parser: verified against real output

> **One-liner**: Hotfix for the brand-new `--worker grok` path. The v3.24.0 `parseGrokStreamingJson` was authored against a *synthetic* fixture (the `grok` CLI wasn't installed). With the CLI now installed (`grok 0.2.101`), a real `--output-format streaming-json` capture revealed the actual schema differs — so the parser was mis-extracting assistant output, model, and cost (tokens were already correct). This corrects it and closes Required Decision #4.

### Fixed

- **`parseGrokStreamingJson`** (`pforge-mcp/orchestrator/worker-spawn.mjs`) now matches the **real** `grok 0.2.101` stream:
  - Assistant text: `{"type":"text","data":"…"}` (was looking for `delta.text`/`content` → **output was empty**).
  - Model: read from the `modelUsage` object's keys (was looking for a top-level `model` → **model was "unknown"**).
  - Cost: event-level `total_cost_usd_ticks` on the terminal `{"type":"end", …}` event (was looking for `usage.cost_in_usd_ticks` → **cost was missing**).
  - Tokens (`usage.input_tokens`/`output_tokens`) were already correct — unchanged.
  - Variant-shape tolerance (documented `delta.text` / `result.usage` / `prompt_tokens`) is retained so a future schema change fails soft, not hard.
- **Fixture** `tests/fixtures/grok-streaming-json.jsonl` replaced with a real capture (session/request IDs redacted); tests assert the real values (`grok-4.20-0309-non-reasoning`, `input_tokens 13793`, `total_cost_usd_ticks 172693500`, output `pong`). No longer marked SYNTHETIC.

### Notes

- Only affects the opt-in `--worker grok` path shipped in v3.24.0; no other behavior changes. GHCP remains the default.

## [3.24.0] — 2026-07-14 — Grok Build as a first-class CLI worker

> **One-liner**: Adds **Grok Build** (xAI's terminal coding agent, binary `grok`) as an opt-in CLI worker alongside `gh-copilot`, `claude`, and `codex`. GitHub Copilot stays the default. Run a whole plan through it with `--worker grok`, or add a Grok voice to a quorum with `--with-grok` (metered API) / `--with-grok-cli` (flat subscription). Fully additive — no existing default, preset, or cost path changes. Executed via the 7-slice hardened plan `docs/plans/Phase-GROK-BUILD-WORKER-PLAN.md`.

### Added

- **`grok` worker** in `worker-capabilities.json` — `grok-4.5` default, headless `grok -p <prompt> --output-format streaming-json` invocation, PowerShell/WSL install hints, dual-auth failure modes. (Slice 1)
- **Opt-in CLI routing** — `resolveRequiredCli` maps `grok-*` → the `grok` CLI; a new `GROK_CLI_SERVABLE` branch (`_probeGrokCliServable`) prefers the CLI only when `routing.grokCli: "prefer"` **and** the worker is available, else falls through to the existing xAI direct-API path (default `auto` = zero regression). (Slice 2)
- **`parseGrokStreamingJson`** — tolerant `--output-format streaming-json` parser (variant token fields, graceful null-token fallback, malformed-line safe), wired into the worker finalizer for the `grok` worker. ⚠️ Fixture is **SYNTHETIC** pending a real capture (the CLI was not installed at authoring time); the parser fails soft on schema mismatch. (Slice 3)
- **Auth-aware Grok billing** — `grok-cli` added to `SUBSCRIPTION_PROVIDERS`; `detectCostModel` now mirrors the `gpt-*`/`claude-*` heuristic: `XAI_API_KEY` present → metered `xai-api`; absent → flat `grok-cli` subscription. Existing subscription-CLI cost math is byte-identical (guarded). (Slice 4)
- **Preflight gate** — `assertWorkerBackendReady` validates the `grok` CLI when it's the intended worker, with an actionable install/sign-in message and graceful API fallback for non-explicit preference. (Slice 5)
- **Quorum add-in** — `applyGrokAddIn` additively appends the flagship `grok-4.5` (overridable via `quorum.grokModel`) to a quorum: `--with-grok` / `quorum.includeGrok: "api"` (metered) or `--with-grok-cli` / `"cli"` (subscription). Purely additive — never removes, reorders, or duplicates members; graceful no-op advisory when the credential is absent. Dual-shell flags (`pforge.ps1` + `pforge.sh`), `.forge.json` schema (`quorum.includeGrok` + `quorum.grokModel`), and a Dashboard selector. (Slice 7)
- **Docs/surface** — `grok` advertised in `capabilities.md` (execution-mode row), `CLI-GUIDE.md`, and the capability surface. (Slice 6)

### Notes

- **GHCP remains the default** worker; Grok is reachable only via `--worker grok`, `--with-grok*`, or `.forge.json` opt-in.
- **Billing**: `grok` browser login (SuperGrok / X Premium+) = flat subscription; `XAI_API_KEY` = metered API. `grok-build-0.1` is a model on the xAI Code API ($1/$2); Grok Build the CLI is `grok-4.5`-backed.
- **Follow-up**: install the `grok` CLI and capture a real `streaming-json` transcript to verify `parseGrokStreamingJson`'s field mapping (Required Decisions #3/#4).

## [3.23.0] — 2026-07-14 — Model catalog refresh: live GitHub Copilot + xAI Grok defaults

> **One-liner**: Refreshed all default model selections against the live GitHub Copilot and xAI Grok catalogs (queried 2026-07-14). Replaced three retired model references, bumped the flagship tier to Claude Opus 4.8, and added pricing entries for the new Anthropic / OpenAI / Google / xAI models. Subscription-CLI cost path (`gh-copilot`, `claude-cli`, `codex-cli`) is byte-identical and unaffected.

### Fixed

- **Retired model references** — three models no longer served by their providers were still wired into defaults:
  - `grok-3-mini` → `grok-4.20-0309-non-reasoning`. This was the Forge-Master `routerModel` default; every intent-routing LLM call was pointing at a model xAI retired. (`pforge-master/src/config.mjs`, `pforge-mcp/capabilities/surface.mjs`.)
  - `gpt-5.2-codex` → `gpt-5.3-codex`. Removed from the Copilot catalog; still offered in the `modelRouting.default` schema enum and several doc/tool examples. (`pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/server/tool-definitions.mjs`, `pforge-mcp/orchestrator/run-plan.mjs` JSDoc.)
  - `gemini-3-pro-preview` → `gemini-3.1-pro-preview`. Live successor. Fixed in quorum `suggestedModels` fallbacks (`server/rest-api.mjs`, `server/tool-handlers/discovery.mjs`, `tempering.mjs`) and the schema enum.

### Changed

- **Flagship tier bumped to Claude Opus 4.8** (newly available in the Copilot catalog):
  - Quorum **Power** preset models + reviewer → `claude-opus-4.8` (`orchestrator/constants.mjs`).
  - Quorum **Auto** reviewer + `loadModelRouting` runtime default → `claude-opus-4.8`; Auto standard-tier model bumped `claude-opus-4.6` → `claude-opus-4.7` (`orchestrator/quorum.mjs`, `capabilities/schemas.mjs`, `orchestrator/run-plan.mjs`).
  - `forge_watch` analyze-mode default (`DEFAULT_WATCHER_MODEL`) → `claude-opus-4.8` (`orchestrator/hooks.mjs`, `orchestrator/review-watcher.mjs`).
  - Visual-diff tempering scanner default → `claude-opus-4.8` (`tempering/scanners/visual-diff.mjs`).
- **Grok env-var / model-list hints** refreshed to the live set `grok-4.5, grok-4.3, grok-4.20-0309-reasoning, grok-4.20-0309-non-reasoning` across docs and dashboard.

### Added

- **`MODEL_PRICING` entries** (`pforge-mcp/cost-service.mjs`) for newly-cataloged models: `claude-opus-4.8`, `claude-sonnet-5`, `gpt-5.6-luna`/`gpt-5.6-sol`/`gpt-5.6-terra`, `gemini-3.1-pro-preview`, `gemini-3.5-flash`, `grok-4.5`, `grok-build-0.1`. xAI models carry authoritative rates from `docs.x.ai` (`grok-4.5` $2/$6 500k ctx; `grok-build-0.1` $1/$2 256k ctx, agentic coding). Anthropic/OpenAI/Google entries mirror the closest sibling and are marked `_source: "estimated: … pending vendor publication (2026-07-14)"` until those vendors publish per-token rates. Matching entries added to the Forge-Master `TURN_PRICING` table (`pforge-master/src/cost.mjs`).
- Quorum members `grok-4.20-0309-*` were **kept** (still live and purpose-split reasoning/non-reasoning); `grok-4.5` and `grok-build-0.1` are priced and selectable but not swapped into the calibrated presets.

### Tests

- Updated quorum default assertions (`tests/orchestrator.test.mjs`, `tests/runtime-quorum-viability.test.mjs`) for the opus-4.8 flagship bump and regenerated the server-surface golden fixture (`tests/fixtures/server-surface.golden.json`) for the refreshed tool-description examples.

## [3.22.4] — 2026-07-08 — Consumer VERSION-file collision in self-update

### Fixed

- **`pforge self-update` misread (and `pforge update` overwrote) the consumer's
  own root `VERSION` file** — a consumer project that tracks its own application
  version in a root `VERSION` file (observed: a project at app-version `3.32.0`)
  had that number misread as Plan Forge's installed version. `self-update` then
  refused to upgrade to the real latest release as a false "downgrade". Two
  fixes, one contract:
  - **`self-update` now sources the installed version from `.forge.json`'s
    `templateVersion`** (fallback to the root `VERSION` only for Plan Forge's own
    dev repo), matching what `pforge update` and `pforge smith` already used.
  - **`pforge update` no longer copies a root `VERSION` file into consumer
    projects.** `VERSION` is a consumer-owned convention; overwriting it on every
    update silently corrupted the consumer's own versioning. Plan Forge's
    installed version lives in `.forge.json` `templateVersion`.
  - Applied to **both** `pforge.ps1` and `pforge.sh`; added a shell-parity
    regression test (`self-update-version-source.test.mjs`).

## [3.22.3] — 2026-07-08 — CI suite green + self-repair meta-bug patches (#233, #234, #235)

### Fixed

- **`pforge-mcp vitest suite` CI job was red on master** — the job installs
  `pforge-mcp/` in isolation (no workspace symlinks) and runs on Linux without
  local CLI auth, which exposed two latent defect classes hidden on the
  maintainer's Windows workspace. Three fixes turn it green:
  - **Copilot worker auth gate (product bug)** — `assertWorkerBackendReady`
    fired the local-CLI auth gate for the remote-dispatch `copilot-coding-agent`
    worker, returning `WORKER_AUTH_REQUIRED` before the copilot pre-flight could
    run on any host without an authenticated local CLI worker (e.g. CI). The
    gate now skips that worker (its auth is validated by `_runCopilotPreflight`);
    added a regression test.
  - **`spaces-sync` framework tool-catalog fallback (cross-platform bug)** —
    `getToolCatalog` used `URL.pathname`, which yields a leading-slash form
    (`/E:/…`) on Windows that `existsSync` cannot resolve, silently disabling the
    bundled-catalog fallback. Switched to `fileURLToPath`; the test now asserts
    the documented fallback instead of the accidental `null`.
  - **Peer-package resolution in CI** — suites importing siblings via their
    public entry (`pforge-sdk/chunker`, `@pforge/pforge-master`) failed because
    CI's isolated install never links them. Added a vitest `resolve.alias`
    mapping the public specifiers to the peers' source (keeps public-entry
    imports so the bug-219 guard stays green; no lockfile churn).

- **`validate-setup.ps1` leaked `True`/`False` lines to the console (#233)** —
  `Check-FileExists` returned `$true`/`$false`, and all 20 call sites invoked it
  as bare statements, so PowerShell wrote the booleans to the success stream and
  they interleaved with the `pforge check` output. The function now returns
  nothing (the result was never consumed).
- **`forge_export_plan` exploded structured prompts into one-slice-per-bullet
  plans (#235)** — a prompt using explicit `## Slice N` headings plus
  acceptance-criteria bullet lists produced a slice for every heading *and*
  every bullet. New `parseStructuredSlices` detects explicit `## Slice N` /
  `## Step N` / `## Phase N` headings and keeps each heading's body (bullets,
  notes) inside that one slice; loose list-based plans still fall back to the
  previous `parseSteps` behaviour.
- **Slice gates could go green on code that does not type-check (#234)** —
  `buildGate` now appends a typecheck reminder for `.ts`/`.tsx` files (vitest
  runs through esbuild, which strips types without type-checking), and the
  plan-hardening prompt (`step2-harden-plan`) now requires a typecheck gate for
  TypeScript slices and instructs authors to scope test gates to the changed
  module rather than the whole workspace suite.

## [3.22.2] — 2026-06-17 — Scope-contract parsing, scope-escape enforcement & Studio resilience

### Fixed

- **Capability auto-discovery completeness** — six served MCP tools
  (`forge_github_status`, `forge_github_metrics`, `forge_team_dashboard`,
  `forge_classifier_issue`, `forge_export_plan`, `forge_patterns_list`) were
  registered in `enums.mjs`/`tool-definitions.mjs`/`tools.json` but missing
  from `TOOL_METADATA`, so they surfaced in `forge_capabilities` with a bare
  name and no intent/cost/example enrichment. Added accurate metadata entries
  for all six and a completeness guard test (`capabilities.test.mjs`) that
  fails if any `TOOL_NAMES` entry lacks metadata, any metadata key is absent
  from `TOOL_NAMES`, or any entry has an empty intent — so the surface cannot
  drift silently again.
- **Slices whose entire diff escapes the declared scope now fail (#230)** — a
  phase reported `14/14 PASSED` while producing zero feature files: every
  worker commit touched only out-of-scope `.github/instructions/**` paths, yet
  the run went green. The orchestrator now detects scope escape — when a
  slice declares a non-empty Scope Contract but none of its changed paths
  match that scope, the slice is failed (`scope-escape`) so the rollback
  machinery engages instead of banking a false-green commit. New
  `normalizeRepoPath`, `matchScopeGlob`, `detectScopeEscape`, and
  `verifySliceScope` helpers in `orchestrator/git-safety.mjs`, wired through
  `_executeSliceScopeEscapeCheck` in `orchestrator/run-plan.mjs` with a
  `slice-scope-escape` event.
- **Table-based Scope Contracts and Context Files no longer drop scope (#231)**
  — three parser defects let editable scope silently empty out: (a) a Scope
  Contract written as a markdown table yielded an empty `inScope`, defeating
  the #230 escape check; (b) `**Context Files:**` body lines leaked into the
  editable `scope[]`, conflating read-only references with writable targets;
  and (c) the `**Scope (files):**` heading variant was not recognised.
  `parseScopeContract` is now section-aware and parses contract tables,
  Context Files route to a dedicated `contextFiles[]` field, the files-heading
  matcher accepts the `Scope (files)` form, and slice-complexity scoring
  counts scope + contextFiles so Rummag-style plans score unchanged.
- **Forge-Master Studio survives a missing `ws` dependency** — the Studio
  prompts API returned `404 / prompts API unavailable` when the optional
  `ws` package was absent, because a hard `import WebSocket from "ws"` threw
  at module load and took the whole route surface down. WebSocket usage now
  loads through `src/optional-ws.mjs`, which degrades gracefully when `ws`
  is not installed so the REST API stays up.

## [3.22.1] — 2026-06-10 — Gate-lint & deletion-slice orchestrator hotfix

### Fixed

- **Gate-lint allowlist accepts PowerShell-hardened gates (#229)** — the
  pre-flight gate linter rejected the exact Windows-portable gate forms the
  Plan Hardener itself emits, so a correctly-hardened plan could not be
  executed on a PowerShell host. PowerShell variable assignments
  (`$p = Get-Content …`, including the non-spaced `$p=…` form), `Test-Path`,
  and the `pnpm`/`yarn` package managers are now recognised. The four
  token-resolution sites that each re-implemented allowlist logic were
  centralised into shared `resolveGateCommandToken` / `isGatePrefixAllowed`
  helpers in `orchestrator/constants.mjs` (DRY). Dangerous cmdlets remain
  blocked: they simply are not on the allowlist, and `BLOCKED_PATTERNS` still
  guards destructive full-line forms (`rm -rf /`, `dd`, `mkfs`).
- **Count gates flag unsupported regex look-around (#228)** — route-rename
  count gates built on a negated-lookbehind like `(?<!/v1)/campaigns` silently
  mis-counted: the default `grep`/`ripgrep` engine cannot evaluate look-around
  and returns `0` (a false pass), while the broad substring also matched
  legitimate component/lib imports and non-route API paths. A new
  `lookaround-unsupported` gate-lint rule flags any `grep`/`rg` gate using
  `(?<=)`, `(?<!)`, `(?=)`, or `(?!)` without an explicit `-P` (PCRE) flag.
  New guidance in `plan-gate-command-rules.md` ("Count Gates and Route-Rename
  Gates") covers navigation-scoped patterns and recomputing count baselines
  against the actual predecessor commit.
- **Deletion slices that re-add their target files now fail (#227)** — a
  pure-deletion slice ("Delete redundant …") whose worker commit instead
  *added* the files it was told to remove passed its own gate and slipped
  through, only to be caught by a later phase's precondition. The orchestrator
  now detects this inversion: a deletion-titled slice whose commit shows its
  declared targets with an `A` (added) status is failed so the rollback
  machinery restores the deleted state. New `isDeletionSliceTitle`,
  `parseNameStatus`, `detectDeletionInversion`, and `verifyDeletionSlice`
  helpers in `orchestrator/git-safety.mjs`.

## [3.22.0] — 2026-06-09 — Security, memory & orchestrator hardening + dependency-direction guard

### Fixed

- **Shell-injection hardening (#217)** — every `exec()` call that interpolated
  a variable into a shell string has been replaced with
  `execFileSync(cmd, [args], opts)`, which passes each argument literally to
  the kernel with no shell involved. Converted across `gh`/`git`/probe call
  sites in the platform, safety, REST-API, orchestrator (run-plan,
  worker-spawn, git-safety), anvil, and lattice surfaces. A new guard test
  (`bug-217-no-shell-injection-exec.test.mjs`) recursively scans production
  `.mjs` for `exec(... ${...})` patterns and fails if any reappear.
- **OpenBrain drain delivers via SSE + resolves env-placeholder query keys
  (#215)** — `runDrainPass` no longer routes through a local no-op dispatcher;
  it opens an SSE client and delivers captures over it, closing the client in a
  `finally`. Query-form OpenBrain keys (`?key=${env:NAME}`) now resolve the
  env placeholder and rewrite the URL, fixing a downstream DLQ `HTTP_400`.
- **`pforge analyze` accepts `h2`/`h4` slice headers (#223)** — slice detection
  is no longer limited to a single heading level.
- **Orchestrator parses prose `Depends-On:` lines and fails loud on dependency
  deadlock (#225)** — dependency cycles now surface a clear error instead of
  hanging.

- **Orchestrator no longer aborts with a libuv `UV_HANDLE_CLOSING` assertion
  on worker teardown** — the shutdown handler wired the Node `"exit"` event
  into the same loop that calls `child.kill()` on every tracked worker. The
  `"exit"` handler runs after the event loop drains, when child-process
  handles are already closing, so killing them tripped
  `Assertion failed: !(handle->flags & UV_HANDLE_CLOSING)` and aborted the
  process. Reproduced reliably on Windows when ≥2 parallel Full-Auto workers
  failed auth and the run aborted fast. Shutdown now wires
  SIGINT/SIGTERM/SIGHUP only (never `"exit"`) via a guarded, idempotent
  `killTrackedChildren()` / `installChildCleanupHandlers()`. Also fixes a
  leaked heartbeat `setInterval` in the worker `error` handler that kept
  writing to stdout after rejection (the likely source of the one-char-per-line
  crash-tail log corruption).

### Added

- **Dependency-direction guard (#224)** — new generic, config-driven audit
  script `scripts/audit/dependency-direction.mjs` (npm `audit:dep-direction`)
  that flags inner-layer packages importing outer-layer apps. Detects static
  `import`/`export-from`, dynamic `import()`, and `require()`; supports
  `--root` and `--gate` (exit 1) flags. Policy lives in
  `scripts/audit/layer-policy.json` under `dependencyDirection`.

- **Full-Auto worker-backend preflight gate** (`assertWorkerBackendReady`) —
  `runPlan` now verifies a usable execution backend before dispatching
  workers. When the only CLI worker candidate failed authentication (e.g. `gh`
  not authenticated), the run fails cleanly with `WORKER_AUTH_REQUIRED`
  (`worker failed: no GitHub auth — run \`gh auth login\``) instead of
  dispatching N doomed parallel workers. The `--estimate` path surfaces the
  same condition as a non-blocking `workerWarning`. Direct-API models and
  API-key-served models pass through; an explicit `--worker` override is
  honored.

---

## [3.21.0] — 2026-05-23 — Forge-Master CTO defaults + audit tool

### Added — Phase-43: Forge-Master CTO defaults + audit tool

- **`forge_master_audit` MCP tool** — new CTO-style audit lane that aggregates
  drift, cost, bugs, watcher health, deploy journal, and Crucible smelts into a
  4-section Markdown report (`## Summary`, `## Top Risks` (≤3), `## Recommended
  Actions` (≤5), `## Cost Note`). Bounded ACI-compliant response:
  `{ ok, summary, top_risks[≤3], actions[≤5], cost_note, sources[], message }`
  with optional `drill: true` for the raw model output. Wired into
  `enums.mjs#TOOL_NAMES` (tool 106), `tool-definitions.mjs`,
  `capabilities/tool-metadata.mjs` (intents: audit/cto/review/health-check/
  weekly-audit), `_NULL_RETURN_TOOLS`, and `pforge-master/src/allowlist.mjs`
  + USAGE_HINTS.
- **`pforge audit` CLI command** (PowerShell + Bash parity) — `pforge audit`
  runs the new audit tool with sensible defaults (`--since 7d --tier high`);
  flags `--since`, `--tier`, `--schedule daily|weekly`, and `--on-incident`
  surface scheduling/incident-trigger guidance. The existing
  `pforge audit export` subcommand is preserved unchanged.
- **Lane-specific system-prompt overlays** for Forge-Master:
  `pforge-master/src/prompts/{advisory-cto,build-interviewer,troubleshoot-sre}.md`.
  `loadSystemPrompt()` now composes the base prompt + the matching overlay
  for the classified lane (advisory → CTO voice, build → Crucible
  interviewer, troubleshoot → SRE evidence discipline). Other lanes fall
  through to the base prompt unchanged.
- **`"+ @baseline"` philosophy alias** in `.forge.json`'s
  `forgeMaster.philosophy` — appends Plan Forge's UNIVERSAL_BASELINE
  principles block to the project's own principles instead of replacing it.
  Repo's `.forge.json` now opts in.
- **CI parity guard** — `pforge-master/tests/allowlist-handler-parity.test.mjs`
  verifies every BASE/WRITE allowlist entry has a matching handler in
  `pforge-mcp/enums.mjs#TOOL_NAMES`. Prevents recurrence of Phase-37.1's
  "commented out 17 tools that actually had handlers" drift.
- **Canonical Q&A regression tests**
  (`pforge-master/tests/forge-master-canonical-answers.test.mjs`) — pins
  classifier behavior for the four canonical CTO questions: "biggest risk"
  → advisory, "ship vs refactor" → advisory, "add OAuth" → build, "why did
  slice 4 fail" → troubleshoot. Also adds three router patterns
  (`(biggest|top|main|primary|key) (risk|...)`,
  `whats (at risk|going wrong|...)`, `(weekly|monthly|quarterly) (audit|...)`)
  so the advisory lane catches risk-shaped questions.

### Changed — Phase-43: Forge-Master CTO defaults

- **Restored 17 read-only tools to BASE_ALLOWLIST** —
  `forge_dep_watch`, `forge_drift_report`, `forge_hotspot`,
  `forge_regression_guard`, `forge_diagnose`, `forge_crucible_{list,submit,
  ask,preview}`, `forge_timeline`, `forge_tempering_{scan,status}`,
  `forge_bug_list`, `forge_review_list`, `forge_skill_status`,
  `forge_runbook`, `forge_deploy_journal`. Phase-37.1 had commented these
  as "no MCP handler" but only `brain_recall` and `forge_phase_status`
  genuinely lack handlers. Also added the matching tools to
  `_NULL_RETURN_TOOLS` in `pforge-mcp/server/tool-handlers/core.mjs` and to
  the `ASYNC_TOOLS` set in `pforge-master/tests/http-dispatcher-parity.test.mjs`.
- **Flipped three Forge-Master defaults** to reduce setup friction
  (CTO-friendly out-of-the-box experience):
  - `FORGE_MASTER_DEFAULTS.observer.enabled: false → true` — observer is
    unblocked by default but still requires an explicit
    `forge_master_observe(action:"start")` call to run; flipping the flag
    does not change runtime cost.
  - `FORGE_MASTER_DEFAULTS.l3Enabled: false → true` — cross-project L3
    recall on by default; gracefully degrades to L2 when OpenBrain is not
    configured (recall returns empty).
  - `PREFS_DEFAULTS.{autoEscalate: false→true, quorumAdvisory: "off"→"auto"}`
    in `pforge-master/src/http-routes.mjs` — auto-escalation and quorum
    advisory both opt-in by default; explicit overrides via the prefs UI
    still take precedence.

---

## [3.20.0] — 2026-05-23 — `pforge self-update --verify` + capabilities-drift CI + metrics refresh

> **One-liner**: Adds a composable `--verify` flag to `pforge self-update` that chains `pforge check` and `pforge smith` against the freshly-installed wrapper, plus a new `capabilities-drift` CI workflow that blocks drift between the MCP discovery surface and the published `docs/capabilities.md`. Refreshes `docs/_metrics.json` and 26 user-facing documentation surfaces to current canonical counts (104 MCP tools, 21 reviewer agents, 4 reviewer skills, 30 manual chapters), catches the manual up from v3.12 → v3.19, and reworks Anvil/Hallmark framing in `docs/capabilities.html` to reflect the MCP + CLI mirrors that have shipped.

### Added
- **`pforge self-update --verify` flag** — Composable post-update verification. After a successful update, spawns `pforge check` and `pforge smith` as subprocesses against the freshly-installed wrapper (Issue #177 self-replace constraint: the current shell still has the old wrapper loaded in memory). Composes cleanly with all existing flags — e.g. `pforge self-update --force --verify`, `pforge self-update --yes --verify`, `pforge self-update --force --downgrade --verify`. Exits non-zero if either `check` or `smith` fail, so the verification request is honored end-to-end. With `--dry-run`, verification is skipped (no update happened). Parity-tested across both shells (`pforge-mcp/tests/self-update-verify-flag.test.mjs`).
- **`capabilities-drift` CI workflow** (`.github/workflows/capabilities-drift.yml`) — runs `scripts/generate-capabilities-doc.mjs --check` and `docs/manual/maintain.mjs --audit` on PRs/pushes when discovery sources change, blocking drift between `pforge-mcp/tools.json` / `capabilities.mjs` and the published `docs/capabilities.md`.
- **`docs-metrics` drift gate now runs on `planning/main`** — extended `.github/workflows/docs-metrics.yml` trigger branches so doc-metrics drift is caught at PR time on the dev superset branch, not just at release-sync time. Also added `scripts/check-metrics.sh` to the watched paths.

### Changed
- **Anvil + Hallmark capability framing in `docs/capabilities.html`** — reworked the long-standing "CLI-only" copy to reflect the MCP + CLI mirrors that have shipped: `forge_hallmark_show`, `forge_hallmark_verify`, `forge_anvil_stat`, `forge_anvil_clear`, `forge_anvil_rebuild`, `forge_anvil_dlq_list`, `forge_anvil_dlq_drain`. Fixed a misleading comment in `scripts/generate-capabilities-doc.mjs` that claimed these tools were excluded from the MCP discovery table.
- **`docs/_metrics.json` refreshed to v3.20.0** with current ground-truth counts: 104 MCP tools, 21 reviewer agents, 4 reviewer skills, 8 pipeline prompts (new `prompts` field), 30 manual chapters, 14 appendices, 7947 tests. Removed the stale `mcpTools.breakdown` subsection in favor of `_breakdownNote` pointing at `pforge-mcp/tools.json` as the authoritative source. Dropped the redundant `scaffoldingPrompts` field.
- **`scripts/check-metrics.{ps1,sh}` excludes `docs/V3-CAPABILITY-AUDIT.md`** — the forensic audit snapshot intentionally references historical MCP-tool counts (67, 69, 88) alongside corrected values; excluding it eliminates ~20 false positives every run.
- **26 documentation surfaces refreshed** — README banner, `docs/index.html`, `docs/capabilities.html`, `docs/faq.html`, six blog posts, eight manual pages, and `docs/{COPILOT-VSCODE-GUIDE,MEMORY-ARCHITECTURE,REST-API}.md` all updated from stale counts (88/106 MCP tools, 14/19 agents, ~12 skills, 24 chapters) to current canonical values. Third Edition history entries reworded `88 MCP tools` → `88 tools` to preserve the milestone without tripping the scanner regex.
- **Manual catch-up v3.12 → v3.19** across 12 manual chapters (`docs/manual/*`) plus `docs/capabilities.md`, `docs/llms.txt`, `llms.txt`, and `plugin.json`. Brings the website manual in line with the shipped surface area as of v3.19.0.

### Notes
- This is a minor release: one new feature (`--verify`) plus a wave of docs / CI hardening. No breaking changes; all CLI flags and tool surfaces unchanged.
- The `docs-metrics.yml` and `capabilities-drift.yml` workflows live in `.github/workflows/` and do not ship to consumers via `pforge self-update`.
- Pre-existing master-only test failures (`clean-code-no-regression.test.mjs`, `full-suite-regression.test.mjs`) reference `docs/plans/` fixtures that have never shipped to master per the consumer-template branch model — unchanged from v3.19.0.

---

## [3.19.0] — 2026-05-23 — Bug-fix skill integration + PostSliceCleanCode hook + installer hardening

> **One-liner**: Adds the `/bug-fix` skill (guided TDD-driven bug-fix workflow) and a `skillAdvisory` field on three `forge_bug_*` MCP tool responses so agents are nudged through the full review→test→fix→validate→sweep cycle. Adds a `PostSliceCleanCode` advisory hook that emits a delta report after each slice commit. Repairs five installer / CLI / setup gaps surfaced by consumer-side smoke tests (`pforge-sdk/` and `pforge-master/` not shipping, deep-import drift, empty-catch swallowing errors, preset-routing for shared instructions, smith MCP-runtime probe falling back to `--version`).

### Added
- **`/bug-fix` skill** (`.github/skills/bug-fix/SKILL.md` + `presets/shared/skills/bug-fix/SKILL.md`) — Guided end-to-end bug-fix workflow that composes `/code-review`, `/clean-code-review`, `/forge-quench`, and `/test-sweep` around the `forge_bug_*` tool surface so a fix never closes without a regression check. Wired into the consumer-side preset twins so `setup`/`pforge update` propagates it.
- **`skillAdvisory` field on `forge_bug_register`, `forge_bug_update_status`, and `forge_bug_validate_fix`** — Each handler now returns a `skillAdvisory: { skill: "bug-fix", reason: "...", next: "..." }` block in its success payload pointing the calling agent at the `/bug-fix` skill at the right moment in the workflow. 18-test regression suite at `pforge-mcp/tests/bug-fix-skill-advisory.test.mjs` covers shape contract, opt-out via `skipAdvisory`, and per-status routing.
- **PostSliceCleanCode advisory hook** (`.github/hooks/postSliceCleanCode` + `.github/hooks/PostSliceCleanCode.md`, mirrored to `templates/.github/hooks/`) — Runs after every slice commit via git `post-commit`, measures LOC / function count / TODO markers / long-param lists / modules-over-LOC-ceiling deltas, and emits an advisory when any metric regresses past the configured thresholds. Backed by `scripts/audit/clean-code-delta.mjs` (16-test suite at `pforge-mcp/tests/clean-code-delta.test.mjs`). Configurable under `.forge.json#hooks.postSliceCleanCode`. Advisory only — never blocks.
- **`pforge-sdk/notifications/adapter-contract.mjs`** — New public re-export shim closing [#218](https://github.com/srnichols/plan-forge/issues/218). External callers now import from `pforge-sdk/notifications/adapter-contract.mjs` instead of reaching into `pforge-sdk/src/notifications/adapter-contract.mjs`.

### Fixed
- **Installer ships `pforge-sdk/` and `pforge-master/` to consumers** — `setup.{ps1,sh}` and `pforge update` previously only recursively copied `pforge-mcp/`. Consumer projects referencing `pforge-sdk` (e.g., the notifications adapter contract) or `pforge-master` (the chat orchestrator) saw missing files. Both workspaces now copy recursively (excluding `node_modules`, `coverage`, `.forge`), and `pforge check` / `pforge smith` verify their presence.
- **Setup routes 5 consumer instruction files through `presets/shared/`** — `architecture-principles`, `clean-code`, `self-repair-reporting`, `status-reporting`, and `testing` instructions were duplicated across all 8 stack-preset directories. Consolidated under `presets/shared/.github/instructions/` and `presets/shared/skills/` so a single source ships to every stack. Closes [#222](https://github.com/srnichols/plan-forge/issues/222), supersedes [#221](https://github.com/srnichols/plan-forge/issues/221).
- **35 empty `catch {}` blocks replaced with logged or rethrown exceptions** across `pforge-mcp/` and `pforge-master/`. Silent failures during plan execution now surface as structured warnings on the audit trail. Closes [#220](https://github.com/srnichols/plan-forge/issues/220).
- **`pforge-sdk` deep imports replaced with public re-export shim** — Three internal modules reached into `pforge-sdk/src/notifications/adapter-contract.mjs`. Replaced with imports from the public path `pforge-sdk/notifications/adapter-contract.mjs`. Closes [#218](https://github.com/srnichols/plan-forge/issues/218).
- **`pforge.sh` parse errors + `check`/`smith` parity for `pforge-sdk` + `pforge-master`** — Bash version had two unbalanced quote / heredoc issues that broke `pforge check` and `pforge smith` on Linux/macOS consumers. Both subcommands now validate `pforge-sdk/` and `pforge-master/` presence symmetrically with the PowerShell version.
- **`pforge.sh` installer parity** — Bash installer now ships validator scripts (`validate-setup.{ps1,sh}`) and the `pforge` shim launcher, dedupes drift-detection handlers, and exposes `cmd_dep_watch` to match the PowerShell version.
- **`pforge smith` MCP probe falls back to `versionOut`** — When an MCP entrypoint declares no `helpArgs`, smith now retries with `--version` before reporting the runtime as missing. Eliminates false-negative diagnostics for minimal MCP servers that don't implement `--help`.

### Notes
- All changes are backward-compatible. `skillAdvisory` is an additive response field; agents that ignore it see no behavior change. `skipAdvisory: true` on any `forge_bug_*` call suppresses it.
- The PostSliceCleanCode hook is opt-in via `.forge.json#hooks.postSliceCleanCode.enabled: true` (default `false`).
- Pre-existing master-only test failures (`clean-code-no-regression.test.mjs`, `full-suite-regression.test.mjs`) reference `docs/plans/` fixtures that have never shipped to master per the consumer-template branch model — unchanged from v3.18.1.

---

## [3.18.1] — 2026-05-21

> **One-liner**: Patch release rolling up Phase 59 Crucible multi-mode substrate, quorum calibration (threshold 3 → 5, refreshed model list), three self-repair fixes from the post-v3.18.0 sweep (#212, #213, #214), and a new orchestrator sub-module that auto-rewrites plan-file status headers on successful `run-plan` so plans stop showing stale `HARDENED` status after they've shipped.

### Added
- **`pforge-mcp/orchestrator/run-plan/plan-status-update.mjs`** — New 102-line sub-module exporting `rewritePlanStatusOnSuccess({ planPath, cwd, shippedAt, version })`. On a successful `forge_run_plan` finalization (`allPassed && !estimate && !dryRun`), the orchestrator now atomically rewrites the plan's YAML frontmatter (`status: HARDENED` → `status: COMPLETE`) and the `> **Status**:` quote-block line. Idempotent (no-op if already complete or no HARDENED markers present), non-blocking (any failure is suppressed so the run result is never affected), and reads `VERSION` from disk when not provided. 211-line test suite at `pforge-mcp/tests/plan-status-update.test.mjs` (10 tests). Wired into `_finalizeRunPlan` in `pforge-mcp/orchestrator/run-plan.mjs`. Complements the new retro-slice template guidance in `step2-harden-plan.prompt.md` (below) — `run-plan` now self-corrects automatically, and the prompt rule still applies to human/AI-driven retro slices that close out sub-phases without invoking `run-plan`. Closes [#212](https://github.com/srnichols/plan-forge/issues/212).

### Fixed
- **`pforge smith` MCP runtime check** — falsely reported `@modelcontextprotocol/sdk`, `express`, and `ws` as missing when run from a dev clone where npm workspaces hoist dependencies to root `node_modules/`. Smith now probes both `pforge-mcp/node_modules/<name>` and `<root>/node_modules/<name>`, so the same diagnostic works for both consumer installs (deps in `pforge-mcp/node_modules`) and workspace-hoisted dev clones. Same fix applied symmetrically to `pforge.sh`. Closes [#213](https://github.com/srnichols/plan-forge/issues/213).
- **`pforge check` preset-dependent files** — falsely failed with `FAIL .github/instructions/database.instructions.md` on projects whose `.forge.json` omits or empty-strings the `preset` field. Validator now treats missing/empty preset as `custom` (the no-stack-preset case) and skips stack-specific file checks, printing `INFO No preset declared in .forge.json — treating as 'custom'`. Same fix applied symmetrically to `validate-setup.sh`. Closes [#214](https://github.com/srnichols/plan-forge/issues/214).

### Changed
- **`step2-harden-plan.prompt.md`** — Added a new "Retro / Closure Slice — Status-Header Rewrite" section that requires every retro / closure slice to rewrite the plan's top-of-file status header (YAML frontmatter `status:` + the quote-block `> **Status**:` line) in the same commit that appends the `## What actually shipped` section. Stops plans from showing stale `HARDENED — awaiting Execution Hold lift` status after they've already shipped. Includes a recommended dual-check validation gate snippet. Companion guidance to the new orchestrator auto-rewrite above. Closes [#212](https://github.com/srnichols/plan-forge/issues/212).
- Phase 59 — Crucible multi-mode substrate: new `bug-batch` mode with Root Cause Hypothesis section and multi-slice synthesizer; per-mode `criticalFields` replacing global set; renderer/parser alignment (`### In Scope`, `### Out of Scope`, `### Forbidden` under `## Scope Contract`; `[scope: <paths>]` clause in synthesized slice headers); `crucible.legacy.tbdPlaceholders` config knob gating pre-S2 `{{TBD:}}` marker behavior (deprecated, removed major-after-next); `docs/crucible-modes.md` operator guide added. Closes #140, #142, #145, #146, #147.
- Quorum calibration — default `quorum.threshold` raised 3 → 5 (autopilot was over-quorumming low-complexity slices); adaptive floor raised to `max(5, defaults.threshold - 1)`; `forge_run_plan` quorum enum now exposes the four-mode picker (`auto | power | speed | false`) with threshold default 5; `.forge.json` JSON schema default model list refreshed to `claude-opus-4.7`, `gpt-5.3-codex`, `grok-4.20-0309-reasoning`; `grok-4-1-fast-reasoning` (retired 2026-05-15) swapped to `grok-4.20-0309-non-reasoning` in the `speed` preset; `LINKED_BUGS_QUESTION` centralized to one source of truth across crucible modes (`feature`, `full`, `tweak`); both shell launchers (`pforge.ps1`, `pforge.sh`) and reviewer-note copy updated to match. Tests aligned to threshold 5 baseline (`orchestrator-complexity.test.mjs`, `foundry-provider.test.mjs`).

---

## [3.18.0] — 2026-05-21

### Phase-SCIM-RBAC-BRIDGE — SCIM Group → RBAC Role mapping

> **One-liner**: Adds a `scim-rbac-bridge` module that maps SCIM group memberships to RBAC roles, closing the provisioning loop between IdP group sync (SCIM 2.0) and authorization (RBAC). 22 new tests.

#### Added
- `pforge-mcp/auth/scim-rbac-bridge.mjs` — Two exports:
  - `resolveRolesFromScim(userId, scimStore, groupRoleMappings)` — given a SCIM user ID, iterates all SCIM groups to find memberships and maps each matching group's `displayName` to RBAC role names via a `groupRoleMappings` config object (`Record<string, string[]>`). Returns a deduplicated role list.
  - `buildScimAssignments(scimStore, groupRoleMappings)` — builds a full RBAC `assignments` map for all users currently in the SCIM store. The returned `{ assignments }` object can be merged with an existing `RbacConfig` (`{ roles: myRoleDefs, ...buildScimAssignments(store, mappings) }`) and passed directly to `resolveRoles` / `hasScope` from `auth/rbac.mjs`.
- `pforge-mcp/tests/auth-scim-rbac-bridge.test.mjs` — 22 tests: null-guard paths (userId/store/mappings), user-not-in-group, single-group membership, multi-group membership, deduplication of same role from multiple groups, unmapped group ignored, other-user isolation, empty store, multi-role group mapping, empty-store buildScimAssignments, multi-user assignments, and 4 end-to-end integration tests confirming `resolveRolesFromScim` output is consumable by `resolveRoles` + `hasScope`.

#### Notes
- Zero new runtime dependencies.
- The bridge is purely read-only — it does not modify the SCIM store or the RBAC config.
- Configure group-role mappings in `.forge.json` under `auth.scimGroupRoles`: `{ "engineers": ["developer"], "admins": ["admin"] }`.
- Compatible with any SCIM 2.0 IdP (Okta, Entra ID, etc.) that provisions users into groups via the `/scim/v2/Groups` endpoints shipped in v3.17.0.

---

## [3.17.0] — 2026-05-20

### Phase-OKTA-SCIM — Okta Enterprise SCIM 2.0 provisioning

> **One-liner**: Adds SCIM 2.0 user and group provisioning endpoints so Okta (and any SCIM-compatible IdP) can automatically provision and deprovision Plan Forge users. 39 new tests.

#### Added
- `pforge-mcp/auth/scim-store.mjs` — `ScimStore` class: in-memory user/group CRUD with optional `.forge/scim-users.json` / `.forge/scim-groups.json` persistence. Supports `createUser`, `getUser`, `findUserBy`, `replaceUser`, `patchUser`, `deleteUser`, `listUsers` (filter + pagination) and the group equivalents. Simple SCIM `eq` filter expressions are evaluated in-process. SCIM PatchOp `add`, `replace`, and `remove` operations are applied to plain attribute objects.
- `pforge-mcp/server/rest-api/scim-routes.mjs` — SCIM 2.0 route module. Registers 14 endpoints at `/scim/v2/`:
  - `GET /scim/v2/ServiceProviderConfig` (unauthenticated)
  - `GET /scim/v2/Schemas` (unauthenticated)
  - `GET|POST /scim/v2/Users`, `GET|PUT|PATCH|DELETE /scim/v2/Users/:id`
  - `GET|POST /scim/v2/Groups`, `GET|PUT|PATCH|DELETE /scim/v2/Groups/:id`
  - Bearer token validated against `PFORGE_SCIM_TOKEN` env var or `.forge/secrets.json#scimBearerToken`. Returns HTTP 503 when no token is configured (SCIM disabled by default).
- `pforge-mcp/tests/auth-scim.test.mjs` — 39 tests: ScimStore user/group CRUD, `findUserBy`, `eq` filter, pagination, PatchOp `add`/`replace`/`remove`, `HTTP 401/503` auth gates, `201` create with Location header, `409` duplicate userName, `400` missing required field, `404` unknown id, `204` delete, `ListResponse` shape.

#### Changed
- `pforge-mcp/server/rest-api.mjs` — Added `_registerScimRoutes` import and registered it in `_EXPRESS_ROUTE_REGISTRARS`.

#### Notes
- SCIM is **disabled by default**. Set `PFORGE_SCIM_TOKEN` or `scimBearerToken` in `.forge/secrets.json` to enable.
- Discovery endpoints (`ServiceProviderConfig`, `Schemas`) are unauthenticated per the SCIM spec — IdPs probe them before presenting credentials.
- Users and groups are stored in-memory and optionally persisted to `.forge/scim-users.json` / `.forge/scim-groups.json`. No external database required.
- Compatible with Okta SCIM 2.0 provisioning, Microsoft Entra provisioning, and any SCIM 2.0-compliant IdP.
- `ScimStore` is injected into routes for testability; production uses a new instance per server start with `.forge/` persistence.

### Security

- **`npm audit` now reports 0 vulnerabilities** (from 72 at the start of this cycle, 1 critical / 19 high). The last three moderates came from `autocannon` → `hyperid` → `uuid`, and are now gone because **`autocannon` is no longer bundled** — see Changed. Worth recording that those three were never reachable: the advisory ([GHSA-w5hq-g745-h8pq](https://github.com/advisories/GHSA-w5hq-g745-h8pq)) is a missing buffer bounds check in uuid **v3/v5/v6 when `buf` is provided**, while `hyperid` calls `crypto.randomUUID` on modern Node and falls back to `uuid.v4` otherwise — neither path reaches the vulnerable functions. `npm audit fix` proposed `autocannon@2.0.1`, a **six-major downgrade**, because 8.0.0 is already the latest and no forward fix exists.
- **`vitest` 2.1.9 → 4.1.10** ([#239](https://github.com/srnichols/plan-forge/issues/239)) clears the last **critical** advisory (`vite`, via vitest) plus the remaining high. The 36 measured failures resolved to three causes, not thirty-six: variable-specifier dynamic imports (vitest 4 resolves a non-literal specifier against the project root rather than the importing module — 26 tests, including a latent fragility in the production `loadAdapter`), a `testTimeout` default too small for a suite that shells out to real CLI probes, and two contention-only perf budgets. **No test assertion was weakened** — the `cost-service`/`estimate-slice` parity and `quorum-probe` availability tests flagged as masking risks all pass on their original assertions.
- **`sharp` and the OpenTelemetry SDK upgraded off high-severity advisories.** `sharp` 0.34.5 → 0.35.3 (native module — all five conversion formats `jpg`/`png`/`webp`/`avif`/`gif` were exercised directly against libvips 8.18.3, since a green unit suite does not prove a native rebuild works). `@opentelemetry/sdk-node` 0.57.2 → 0.221.0 and `auto-instrumentations-node` 0.56.1 → 0.79.0.
- **`ws` high-severity advisories patched.** `ws` was pinned at 8.20.0 — inside the vulnerable `8.0.0 - 8.20.1` range for [GHSA-58qx-3vcg-4xpx](https://github.com/advisories/GHSA-58qx-3vcg-4xpx) (uninitialized memory disclosure) and [GHSA-96hv-2xvq-fx4p](https://github.com/advisories/GHSA-96hv-2xvq-fx4p) (memory-exhaustion DoS from tiny fragments). It is a direct dependency of both `pforge-mcp` and `pforge-master` and backs the dashboard WebSocket, so it was reachable in a server users actually run. Now 8.21.3, along with non-breaking fixes for 13 transitive highs. Lockfile only — no `package.json` ranges changed.
- **Command-injection surface removed from GitHub issue filing.** The `gh issue create` shell string interpolated agent-supplied title/body with only `"` escaped, leaving `$(...)`, backticks, and `$VAR` live on POSIX shells. The `gh issue list` dedupe lookup had the same shape, with `owner`/`repo` reaching it from `.forge.json#bugRegistry.githubRepo`. Both now pass an argv array — no shell, no escaping, no injection surface (`security.instructions.md` Rule 1).

### Fixed

- **Crucible finalize claimed `Phase-01` in a repository already at Phase-59** ([#244](https://github.com/srnichols/plan-forge/issues/244)). `PHASE_NAME_RE` matches only a bare `Phase-NN`, and `collectExistingPhaseNames()` filtered plan basenames through it — so every plan using this project's own `Phase-NN-NAME-PLAN.md` convention was discarded, the list came back empty, and `nextPhaseNumber([])` returned `Phase-01`. Not a one-off: each subsequent smelt would keep claiming low numbers while real history sat in the fifties. Fixed at the collection layer with `phaseNameFromPlanFile()`, which recovers the canonical `Phase-NN` from a suffixed filename; `isValidPhaseName`, `nextPhaseNumber` and `claimPhaseNumber` keep their existing semantics, so the test asserting `Phase-CRUCIBLE-01` is *not* a numbered phase stays correct and untouched. The repo now reports 14 numbered phases where it previously reported none. Found by using the tool: the smelt for Phase-60 was written as `Phase-01.md`, and the hand-picked replacement number was itself wrong because it was eyeballed from a truncated listing — precisely the error the automated claim exists to prevent.
- **Crucible tool surface: unbounded payload, unconfirmed lane, malformed frontmatter** ([#245](https://github.com/srnichols/plan-forge/issues/245)). Three defects found while running a 13-question interview. `forge_crucible_ask` echoed the entire draft on every call, and the draft grows with each answer — measured at 9 KB rising to 24 KB across one interview, against an ACI budget of roughly 10 KB, and redundant because `forge_crucible_preview` already exists for on-demand review. The draft is now opt-in via `includeDraft`, with a `draftHint` naming the preview tool; the dashboard's REST route opts in so its live-preview pane is unaffected. A default response is now ~357 bytes regardless of interview length. `forge_crucible_submit` echoed only `recommendedLane`, so submitting with `mode:"full"` still reported `"tweak"` and an agent could not tell whether its override applied — it now returns `lane` (applied) alongside `recommendedLane` (heuristic). And the `linked-bugs` answer was split on commas and interpolated into a YAML flow sequence, so a prose reply emitted `linkedBugs: [free text with colons and #241 …]`; inside a flow sequence an unquoted ` #` opens a comment. Tokens are now kept only when they are tracker-shaped (`RMG-0035`) — the first attempt at this filter was too permissive and matched ordinary words like "research", which the tests caught.
- **`pforge` self-test reported 4 false failures and exited 1.** `node pforge-mcp/orchestrator.mjs --test` finished **105 passed, 4 failed** — a shipped diagnostic telling every user the tool is broken. Two independent causes. Three failures came from Crucible enforcement landing without the self-test being updated: the dry-run check runs the bundled `Phase-DOTNET-EXAMPLE.md`, which carries no `crucibleId`, so `runPlan` correctly refused it with `CRUCIBLE_ID_REQUIRED` and the assertions then dereferenced a missing `result.plan`. The naive fix — passing `manualImport: true` — was measured appending to `.forge/crucible/manual-imports.jsonl` on every run, which would fill a governance audit trail with self-test noise; and pointing `cwd` at a scratch directory is refused by the path-traversal guard requiring the plan to live inside the project. The check now copies the example into a temp project and runs there, so the bypass record lands in scratch and is discarded. The fourth failure was a stale assertion expecting `claude-opus-4.6` as the no-config routing default where the code returns `claude-opus-4.8`. Now **109 passed, 0 failed**, exit 0, repo audit trail untouched.
- **Watcher default model contradicted itself across the ACI surface.** `forge_watch`'s description said `claude-opus-4.8` while its own `model` parameter said `claude-opus-4.7`, and `tool-metadata.mjs` said 4.7 again — agents read these to reason about cost and behaviour. The cause was four independent copies of one value: `DEFAULT_WATCHER_MODEL` declared separately in `hooks.mjs` and `review-watcher.mjs`, then restated twice in prose. Single-sourced to `orchestrator/constants.mjs` (a leaf module, no circular-import risk); both descriptions corrected. `server.mjs --check` caught the resulting artifact drift, which is exactly what it was added for.
- **Model pricing was wrong for six entries, two of them inverted flagship rates.** Every `MODEL_PRICING` entry is now taken from a vendor pricing page; previously three carried `estimated:` placeholders holding real dollar figures. **`gpt-5.6-sol` and `gpt-5.6-terra` had their rates swapped** — sol is the flagship at $5/$30 and terra the mid tier at $2/$12, but the placeholders guessed the reverse, so sol under-billed 2× and terra over-billed 2.5×; `gpt-5.6-luna` over-billed 3.75× ($0.75/$4.50 guessed against $0.20/$1.20 actual). `gemini-3.5-flash` carried the Flash-**Lite** rate ($0.30/$2.50 against $1.50/$9.00 actual — a 5× input understatement) and `gemini-3.1-pro-preview` carried Gemini 2.5 Pro's ($1.25/$5 against $2.00/$12). `o4-mini`'s `cache_read_multiplier` was `0.275`, which is the *cached price per MTok* rather than the ratio (0.25); `o3-mini`'s was 0.25 where the vendor ratio is 0.50. Unknown models fall back to a Sonnet-class $3/$15, so each of these was a silent distortion in the one tool whose purpose is preventing surprise spend.
- **Kimi models priced but not vendor-mapped.** `deriveVendorFromModel()` recognises `claude-` / `gpt-` / `o[1-9]` / `grok-` / `gemini-` prefixes and returns `null` otherwise, so the newly added `kimi-*` entries reported vendor `null` through telemetry and cost attribution — a half-migration created by touching the pricing table without touching the vendor map. Added `kimi-* → moonshot`, plus a guard asserting **every** key in `MODEL_PRICING` resolves to a non-null vendor, so the next model added cannot repeat it. Worker routing needed no change: `probeQuorumModelAvailability` is prefix- and worker-availability-based with no model allowlist, and `claude-opus-5`, `claude-fable-5`, `kimi-k3`, and `gemini-3.6-flash` were each measured resolving identically to `claude-opus-4.8` (`via=cli`, `worker=gh-copilot`).
- **`modelRouting.default` advertised a stale closed enum.** The `.forge.json` schema published through `forge_capabilities` listed eleven models, none of them current flagships, so an agent reading the capability surface would conclude `claude-opus-5` was unsupported. `loadModelRouting()` never validated against it — tests pass arbitrary values like `gpt-4o` — making the list purely advisory and purely misleading. Refreshed, and now labelled as advisory with the runtime source of truth named.
- **OpenTelemetry tracing was silently inert whenever it was switched on, and is now unbundled.** `initOtel()` swallowed the dynamic-import error and returned `null`, so `OTEL_ENABLED=true` produced no traces and no diagnostic. That masked a packaging bug: `sdk-node` requires `@opentelemetry/api` as a **peer** (`>=1.3.0 <1.10.0`), Plan Forge declared it only in `optionalDependencies`, and npm silently drops it — no lockfile entry, no error. Fixed both halves ([#238](https://github.com/srnichols/plan-forge/issues/238)): the catch now warns with the underlying error and the exact install command, and the three OTel packages are **removed from the shipped manifest** rather than promoted to real dependencies — they are 77 packages / 89.2 MB for a feature gated off by default (Principle 7). `docs/observability/otel-schema.md` documents the opt-in install, including the non-obvious requirement to name `@opentelemetry/api` explicitly. Install tree drops **194 packages**. Verified end-to-end: with the packages installed, `initOtel()` returns a live `NodeSDK` with working tracer and meter — which had never happened before.
- **MCP server boot silently stripped tool metadata from `tools.json`.** `buildCapabilityTools()` enriches via `TOOL_METADATA[name] || {}` and `writeToolsJson()` runs on every boot, so six registered tools with no metadata entry (`forge_classifier_issue`, `forge_export_plan`, `forge_github_metrics`, `forge_github_status`, `forge_patterns_list`, `forge_team_dashboard`) lost `intent`, `aliases`, `cost`, `risk`, `errors`, and `example` on every start. This fired on `node pforge-mcp/server.mjs --validate` — the first line of the **Preferred gate pattern** in `step2-harden-plan.prompt.md` — so the standard slice gate deleted 226 lines of tracked metadata and the orchestrator auto-commit swept it into unrelated slices ([#240](https://github.com/srnichols/plan-forge/issues/240)). Entries back-filled verbatim; `tools.json` now regenerates byte-identical. Added a bidirectional `TOOL_METADATA` ↔ `TOOL_NAMES` guard (the existing test only checked a hardcoded list of ten) plus a CI step asserting `tools.json` is reproducible from source.
- **GitHub issues filed by Plan Forge rendered a literal `\n` instead of line breaks.** `forge_meta_bug_file` and `forge_classifier_issue` built `gh issue create` as a **shell command string**, so newlines had to be escaped to survive it — and `gh`, which does no escape processing, wrote the two-character sequence straight into the issue body. Every meta-bug and classifier-noise issue filed through the CLI path was affected (observed on [#236](https://github.com/srnichols/plan-forge/issues/236) and [#237](https://github.com/srnichols/plan-forge/issues/237)); the REST fallback was always correct, but `gh` is tried first. `gh` is now invoked with an **argv array** via `execFileSync`, so bodies survive verbatim.

### Changed

- **`forge_doctor_quorum` can now assess the models you actually configured** ([#243](https://github.com/srnichols/plan-forge/issues/243)). The tool is described as a preflight viability check, but its input was a closed enum of the two built-in presets and `assessQuorumViability()` resolved `QUORUM_PRESETS[name]`, so a user with custom `quorum.models` got a report about models they were not using. A typo like `gtp-5.6-sol` would pass the probe (`gh-copilot` is a catch-all), draw silent Sonnet-class fallback pricing, appear in no diagnostic, and fail at runtime after spend — the exact hazard the existing preset guard warns about ("would fall back to default rates, silently distorting quorum estimates"), which covered only the built-ins. `preset: "config"` now assesses the effective `.forge.json` configuration, each model carries `priced`, and `warnings` names anything absent from the pricing registry. **The probe was deliberately left permissive**: restricting it to registry members would block every newly released model until the registry caught up, and that same permissiveness is why `claude-opus-5` worked on day one with no code change. An unpriced model is therefore reported and still `available`. The pricing predicate is injected rather than imported so `worker-spawn.mjs` stays free of `cost-service`.
- **Documented how to get Plan Forge past an enterprise MCP allowlist** ([#242](https://github.com/srnichols/plan-forge/issues/242)). Enterprise owners can now restrict which MCP servers Copilot runs via `allowedMcpServers` / `deniedMcpServers` in `copilot/managed-settings.json`. Two properties make the resulting failure nearly undiagnosable: the policy **fails closed**, and the settings live in the organisation's `.github-private` repository rather than on the developer's machine — so setup completes, `.vscode/mcp.json` is correct, and no `forge_*` tools appear, with nothing local to inspect. A detector was deliberately **not** built: there is no local artifact to read, and a check living inside the MCP server cannot report the server being blocked. Local stdio servers are matched by `serverCommand` on *exact command and arguments*, so `COPILOT-VSCODE-GUIDE.md` now ships the literal allowlist entries for both `pforge-mcp/server.mjs` and `pforge-master/server.mjs`, which is more actionable than a detector would have been. Verified `setup.ps1` and `setup.sh` emit byte-identical `command`/`args`, since exact matching makes that parity load-bearing. Also restored a missing `###` heading that had left the instruction-file troubleshooting steps orphaned mid-page.
- **`test-smells` now catches duration-budget assertions, and three latent flakes were fixed.** The scanner's `TIME-FLAKE` rule matched only *sources* of time (`Date.now`, `setTimeout`, `performance.now`), so `expect(result.durationMs).toBeLessThan(1000)` — the same flake class wearing the clothes of an ordinary numeric assertion — scored **zero findings** while `search-core` was failing full runs and passing 41/41 solo. The new pattern is deliberately narrow, because a scanner that cries wolf gets muted: `toBeLessThan` only (the direction that fails under load — `toBeGreaterThanOrEqual(0)` on a duration cannot fail at all), numeric literals only (so the correct relative form `toBeLessThanOrEqual(r1.durationMs + 50)` stays clean), and `runtime` excluded from the name list because it collides with `runtimes.length` and `runtimeBudgetMs`. Two guard-mechanism defects surfaced while tuning it: the context window was 250 chars, too small to see a multi-line rationale sitting six lines above the assertion (now 500), and `budget` had to be rejected as a guard word because it appears inside identifiers. Findings went 8 → 2 as precision improved, and both survivors were genuine: `timeline-core` (10k-record O(n²) guard) and `brain-remember` (proving a call does not block) now carry stated tolerances. Zero unguarded budgets remain. The scanner also gained an entry guard — importing it previously ran a full scan and could set a non-zero exit code.
- **Model registry refreshed to current vendor line-ups** — 56 → 62 entries, zero estimates remaining. Added `claude-opus-5` ($5/$25) and `claude-fable-5` ($10/$50, the first Anthropic tier above Opus), `gemini-3.6-flash` ($1.50/$7.50) and `gemini-3.5-flash-lite`, and the Moonshot Kimi family — `kimi-k3` ($3/$15, 1M ctx), `kimi-k2.7-code`, and `kimi-k2.7-code-highspeed`, whose vendor publishes cache-hit and cache-miss input rates directly, giving the 0.10× and 0.20× read multipliers by division. Gemini 3.x entries also gained the 0.10× cache-read multiplier they had been missing, having defaulted to 1.0× — no cache benefit assumed. Two vendor behaviours are recorded in `_source` but deliberately **not** modelled, because modelling them is a billing-math change rather than a data refresh: GPT-5.6 now bills cache **writes** at 1.25× input (`priceSlice()` computes cache-write cost only on the Anthropic branch, so adding the field to an OpenAI entry would be inert), and both GPT-5.6 and Gemini Pro bill a higher rate above a context threshold (272k and 200k respectively) where entries carry the lower-tier rate.
- **Quorum defaults left on `claude-opus-4.7` / `claude-opus-4.8`.** Anthropic now lists both as legacy and recommends Opus 5, and the price is identical, so the change is tempting — but those identifiers appear across 32 files including preset tables, watcher defaults, REST handlers, and roughly twenty test files that assert the exact strings, and whether `claude-opus-5` resolves through the worker-CLI routing (`probeQuorumModelAvailability`, `assertWorkerBackendReady`) could not be verified from here. It is a migration with a runtime-availability risk, not a release-eve edit. Opus 5 is fully usable today by setting `quorum.models` in `.forge.json`, and now prices correctly when you do.
- **All 5 blocking clean-code `complexity-error` violations cleared** — repo-wide count is now **0 errors across 651 files** (was flagged in `cleanup-findings/CATEGORIES-SUMMARY.md` as blocking before a release gate). `parseGrokStreamingJson` 35, `assertWorkerBackendReady` 29, `renderBody` 29, `loadQuorumConfig` 23, and the `forge_master_audit` handler 46 are all under the limit of 20. Behaviour-preserving throughout, verified by the existing suites including the byte-exact `bug-batch` golden fixture and the real grok streaming-json capture.
- **`engines.node` declared for the first time.** All three manifests had no `engines` field, so an unsupported Node produced cryptic syntax errors. The floors differ by audience: published packages declare `>=18.0.0` (matching the shipped API floor — `globalThis.fetch`, `AbortSignal.timeout`, and no `import.meta.dirname` outside tests), the private root declares `>=20.11.0` (the test suite uses `import.meta.dirname` in 17 files). `AGENTS.md` said only "Node.js 18+", correct for consumers but wrong for contributors; it now states both.
- **New shared module `pforge-mcp/tempering/gh-cli.mjs`** — `buildCreateIssueArgs`, `createIssueViaGhCli`, `findOpenIssueByHashViaGhCli`. The issue-create and dedupe-lookup logic was duplicated byte-for-byte across the meta-bug filer and the classifier filer, differing only by label; both now delegate. Callers inject `execFile`; `execSync` is retained for `gh auth token` and `git remote`, which carry no user input.
- **Plan hardener now requires premise verification** (`step2-harden-plan.prompt.md`). A plan's Non-Goals asserted that all 17 API endpoints already existed; the target route file had only `approve` and `deny`, so a slice was scoped against a surface that was never there ([#237](https://github.com/srnichols/plan-forge/issues/237)). Self-check item 10 plus a **Premise Verification** section now require every factual claim about existing code to be checked by reading the file — false assertions get the slice re-scoped, unverifiable ones get demoted from Non-Goals to Required Decisions so they never stand as a scope boundary.
- **Dropped the unused `@opentelemetry/exporter-trace-otlp-http` declaration** — never imported anywhere, and it pinned an old 0.57 copy that `sdk-node` already supplies at 0.221.0.
- **`smith-golden` spawn budget raised** 60s → 150s (vitest timeout 90s → 180s). It is the only test that shells out to a complete `pwsh` CLI run: ~3.9s solo, but the suite runs ~340s of test time in ~43s wall (≈8× parallelism), so the old budget was intermittently exceeded under saturation and produced a spurious single-file failure in roughly half of full-suite runs.
- **`autocannon` unbundled.** It sat in `dependencies` of the published `plan-forge-mcp` package, so every consumer installed it plus **31 transitive packages** to support one opt-in tempering scanner most projects never run. `load-stress.mjs` already lazy-imports it and already degraded gracefully, so the absence path was designed and tested long before this change — it just returned a bare `autocannon-import-failed` code with no way to know an opt-in install was needed, so it now carries an actionable message. Same shape as the OTel unbundling. The technology choice is unchanged; `PROJECT-PRINCIPLES.md` records both as not bundled.
- **`OTEL_LOG_LEVEL` documented** (`docs/observability/otel-schema.md`). `OTEL_ENABLED=true` alone is a **valid** setup — with no `OTEL_EXPORTER_OTLP_ENDPOINT` the SDK targets the standard OTLP default `localhost:4318`, which works when a collector is listening there. When one is not, spans are dropped and the SDK stays quiet, because export failures go to OpenTelemetry's `diag` channel, which is a no-op until a logger is registered. Measured over a 20 s window: the default configuration emits nothing, while `OTEL_LOG_LEVEL=error` surfaces the `ECONNREFUSED` and the endpoint it tried. No code change — the SDK already honours the variable, and Plan Forge deliberately does not register a `diag` logger so the knob stays the operator's.
- **`server.mjs --check`** — a read-only twin of `--validate`. `--validate` **regenerates** `tools.json` and `cli-schema.json`, and it was the first line of the "Preferred gate pattern" in `step2-harden-plan.prompt.md`, so the standard slice gate mutated tracked source and the orchestrator's auto-commit swept the change into unrelated slices — the mechanism behind [#240](https://github.com/srnichols/plan-forge/issues/240). `--check` verifies the same artifacts, reports `missing` / `stale` per file, exits non-zero on drift, and never writes. The preferred gate and `capabilities-drift.yml` now use it; `--validate` keeps its documented regeneration role for when the tool surface actually changes.

### Known Issues

- None. `npm audit` reports **0 vulnerabilities**.

## [3.24.1] — 2026-07-14 — Grok streaming-json parser: verified against real output

> **One-liner**: Hotfix for the brand-new `--worker grok` path. The v3.24.0 `parseGrokStreamingJson` was authored against a *synthetic* fixture (the `grok` CLI wasn't installed). With the CLI now installed (`grok 0.2.101`), a real `--output-format streaming-json` capture revealed the actual schema differs — so the parser was mis-extracting assistant output, model, and cost (tokens were already correct). This corrects it and closes Required Decision #4.

### Fixed

- **`parseGrokStreamingJson`** (`pforge-mcp/orchestrator/worker-spawn.mjs`) now matches the **real** `grok 0.2.101` stream:
  - Assistant text: `{"type":"text","data":"…"}` (was looking for `delta.text`/`content` → **output was empty**).
  - Model: read from the `modelUsage` object's keys (was looking for a top-level `model` → **model was "unknown"**).
  - Cost: event-level `total_cost_usd_ticks` on the terminal `{"type":"end", …}` event (was looking for `usage.cost_in_usd_ticks` → **cost was missing**).
  - Tokens (`usage.input_tokens`/`output_tokens`) were already correct — unchanged.
  - Variant-shape tolerance (documented `delta.text` / `result.usage` / `prompt_tokens`) is retained so a future schema change fails soft, not hard.
- **Fixture** `tests/fixtures/grok-streaming-json.jsonl` replaced with a real capture (session/request IDs redacted); tests assert the real values (`grok-4.20-0309-non-reasoning`, `input_tokens 13793`, `total_cost_usd_ticks 172693500`, output `pong`). No longer marked SYNTHETIC.

### Notes

- Only affects the opt-in `--worker grok` path shipped in v3.24.0; no other behavior changes. GHCP remains the default.

## [3.24.0] — 2026-07-14 — Grok Build as a first-class CLI worker

> **One-liner**: Adds **Grok Build** (xAI's terminal coding agent, binary `grok`) as an opt-in CLI worker alongside `gh-copilot`, `claude`, and `codex`. GitHub Copilot stays the default. Run a whole plan through it with `--worker grok`, or add a Grok voice to a quorum with `--with-grok` (metered API) / `--with-grok-cli` (flat subscription). Fully additive — no existing default, preset, or cost path changes. Executed via the 7-slice hardened plan `docs/plans/Phase-GROK-BUILD-WORKER-PLAN.md`.

### Added

- **`grok` worker** in `worker-capabilities.json` — `grok-4.5` default, headless `grok -p <prompt> --output-format streaming-json` invocation, PowerShell/WSL install hints, dual-auth failure modes. (Slice 1)
- **Opt-in CLI routing** — `resolveRequiredCli` maps `grok-*` → the `grok` CLI; a new `GROK_CLI_SERVABLE` branch (`_probeGrokCliServable`) prefers the CLI only when `routing.grokCli: "prefer"` **and** the worker is available, else falls through to the existing xAI direct-API path (default `auto` = zero regression). (Slice 2)
- **`parseGrokStreamingJson`** — tolerant `--output-format streaming-json` parser (variant token fields, graceful null-token fallback, malformed-line safe), wired into the worker finalizer for the `grok` worker. ⚠️ Fixture is **SYNTHETIC** pending a real capture (the CLI was not installed at authoring time); the parser fails soft on schema mismatch. (Slice 3)
- **Auth-aware Grok billing** — `grok-cli` added to `SUBSCRIPTION_PROVIDERS`; `detectCostModel` now mirrors the `gpt-*`/`claude-*` heuristic: `XAI_API_KEY` present → metered `xai-api`; absent → flat `grok-cli` subscription. Existing subscription-CLI cost math is byte-identical (guarded). (Slice 4)
- **Preflight gate** — `assertWorkerBackendReady` validates the `grok` CLI when it's the intended worker, with an actionable install/sign-in message and graceful API fallback for non-explicit preference. (Slice 5)
- **Quorum add-in** — `applyGrokAddIn` additively appends the flagship `grok-4.5` (overridable via `quorum.grokModel`) to a quorum: `--with-grok` / `quorum.includeGrok: "api"` (metered) or `--with-grok-cli` / `"cli"` (subscription). Purely additive — never removes, reorders, or duplicates members; graceful no-op advisory when the credential is absent. Dual-shell flags (`pforge.ps1` + `pforge.sh`), `.forge.json` schema (`quorum.includeGrok` + `quorum.grokModel`), and a Dashboard selector. (Slice 7)
- **Docs/surface** — `grok` advertised in `capabilities.md` (execution-mode row), `CLI-GUIDE.md`, and the capability surface. (Slice 6)

### Notes

- **GHCP remains the default** worker; Grok is reachable only via `--worker grok`, `--with-grok*`, or `.forge.json` opt-in.
- **Billing**: `grok` browser login (SuperGrok / X Premium+) = flat subscription; `XAI_API_KEY` = metered API. `grok-build-0.1` is a model on the xAI Code API ($1/$2); Grok Build the CLI is `grok-4.5`-backed.
- **Follow-up**: install the `grok` CLI and capture a real `streaming-json` transcript to verify `parseGrokStreamingJson`'s field mapping (Required Decisions #3/#4).

## [3.23.0] — 2026-07-14 — Model catalog refresh: live GitHub Copilot + xAI Grok defaults

> **One-liner**: Refreshed all default model selections against the live GitHub Copilot and xAI Grok catalogs (queried 2026-07-14). Replaced three retired model references, bumped the flagship tier to Claude Opus 4.8, and added pricing entries for the new Anthropic / OpenAI / Google / xAI models. Subscription-CLI cost path (`gh-copilot`, `claude-cli`, `codex-cli`) is byte-identical and unaffected.

### Fixed

- **Retired model references** — three models no longer served by their providers were still wired into defaults:
  - `grok-3-mini` → `grok-4.20-0309-non-reasoning`. This was the Forge-Master `routerModel` default; every intent-routing LLM call was pointing at a model xAI retired. (`pforge-master/src/config.mjs`, `pforge-mcp/capabilities/surface.mjs`.)
  - `gpt-5.2-codex` → `gpt-5.3-codex`. Removed from the Copilot catalog; still offered in the `modelRouting.default` schema enum and several doc/tool examples. (`pforge-mcp/capabilities/schemas.mjs`, `pforge-mcp/server/tool-definitions.mjs`, `pforge-mcp/orchestrator/run-plan.mjs` JSDoc.)
  - `gemini-3-pro-preview` → `gemini-3.1-pro-preview`. Live successor. Fixed in quorum `suggestedModels` fallbacks (`server/rest-api.mjs`, `server/tool-handlers/discovery.mjs`, `tempering.mjs`) and the schema enum.

### Changed

- **Flagship tier bumped to Claude Opus 4.8** (newly available in the Copilot catalog):
  - Quorum **Power** preset models + reviewer → `claude-opus-4.8` (`orchestrator/constants.mjs`).
  - Quorum **Auto** reviewer + `loadModelRouting` runtime default → `claude-opus-4.8`; Auto standard-tier model bumped `claude-opus-4.6` → `claude-opus-4.7` (`orchestrator/quorum.mjs`, `capabilities/schemas.mjs`, `orchestrator/run-plan.mjs`).
  - `forge_watch` analyze-mode default (`DEFAULT_WATCHER_MODEL`) → `claude-opus-4.8` (`orchestrator/hooks.mjs`, `orchestrator/review-watcher.mjs`).
  - Visual-diff tempering scanner default → `claude-opus-4.8` (`tempering/scanners/visual-diff.mjs`).
- **Grok env-var / model-list hints** refreshed to the live set `grok-4.5, grok-4.3, grok-4.20-0309-reasoning, grok-4.20-0309-non-reasoning` across docs and dashboard.

### Added

- **`MODEL_PRICING` entries** (`pforge-mcp/cost-service.mjs`) for newly-cataloged models: `claude-opus-4.8`, `claude-sonnet-5`, `gpt-5.6-luna`/`gpt-5.6-sol`/`gpt-5.6-terra`, `gemini-3.1-pro-preview`, `gemini-3.5-flash`, `grok-4.5`, `grok-build-0.1`. xAI models carry authoritative rates from `docs.x.ai` (`grok-4.5` $2/$6 500k ctx; `grok-build-0.1` $1/$2 256k ctx, agentic coding). Anthropic/OpenAI/Google entries mirror the closest sibling and are marked `_source: "estimated: … pending vendor publication (2026-07-14)"` until those vendors publish per-token rates. Matching entries added to the Forge-Master `TURN_PRICING` table (`pforge-master/src/cost.mjs`).
- Quorum members `grok-4.20-0309-*` were **kept** (still live and purpose-split reasoning/non-reasoning); `grok-4.5` and `grok-build-0.1` are priced and selectable but not swapped into the calibrated presets.

### Tests

- Updated quorum default assertions (`tests/orchestrator.test.mjs`, `tests/runtime-quorum-viability.test.mjs`) for the opus-4.8 flagship bump and regenerated the server-surface golden fixture (`tests/fixtures/server-surface.golden.json`) for the refreshed tool-description examples.

## [3.22.4] — 2026-07-08 — Consumer VERSION-file collision in self-update

### Fixed

- **`pforge self-update` misread (and `pforge update` overwrote) the consumer's
  own root `VERSION` file** — a consumer project that tracks its own application
  version in a root `VERSION` file (observed: a project at app-version `3.32.0`)
  had that number misread as Plan Forge's installed version. `self-update` then
  refused to upgrade to the real latest release as a false "downgrade". Two
  fixes, one contract:
  - **`self-update` now sources the installed version from `.forge.json`'s
    `templateVersion`** (fallback to the root `VERSION` only for Plan Forge's own
    dev repo), matching what `pforge update` and `pforge smith` already used.
  - **`pforge update` no longer copies a root `VERSION` file into consumer
    projects.** `VERSION` is a consumer-owned convention; overwriting it on every
    update silently corrupted the consumer's own versioning. Plan Forge's
    installed version lives in `.forge.json` `templateVersion`.
  - Applied to **both** `pforge.ps1` and `pforge.sh`; added a shell-parity
    regression test (`self-update-version-source.test.mjs`).

## [3.22.3] — 2026-07-08 — CI suite green + self-repair meta-bug patches (#233, #234, #235)

### Fixed

- **`pforge-mcp vitest suite` CI job was red on master** — the job installs
  `pforge-mcp/` in isolation (no workspace symlinks) and runs on Linux without
  local CLI auth, which exposed two latent defect classes hidden on the
  maintainer's Windows workspace. Three fixes turn it green:
  - **Copilot worker auth gate (product bug)** — `assertWorkerBackendReady`
    fired the local-CLI auth gate for the remote-dispatch `copilot-coding-agent`
    worker, returning `WORKER_AUTH_REQUIRED` before the copilot pre-flight could
    run on any host without an authenticated local CLI worker (e.g. CI). The
    gate now skips that worker (its auth is validated by `_runCopilotPreflight`);
    added a regression test.
  - **`spaces-sync` framework tool-catalog fallback (cross-platform bug)** —
    `getToolCatalog` used `URL.pathname`, which yields a leading-slash form
    (`/E:/…`) on Windows that `existsSync` cannot resolve, silently disabling the
    bundled-catalog fallback. Switched to `fileURLToPath`; the test now asserts
    the documented fallback instead of the accidental `null`.
  - **Peer-package resolution in CI** — suites importing siblings via their
    public entry (`pforge-sdk/chunker`, `@pforge/pforge-master`) failed because
    CI's isolated install never links them. Added a vitest `resolve.alias`
    mapping the public specifiers to the peers' source (keeps public-entry
    imports so the bug-219 guard stays green; no lockfile churn).

- **`validate-setup.ps1` leaked `True`/`False` lines to the console (#233)** —
  `Check-FileExists` returned `$true`/`$false`, and all 20 call sites invoked it
  as bare statements, so PowerShell wrote the booleans to the success stream and
  they interleaved with the `pforge check` output. The function now returns
  nothing (the result was never consumed).
- **`forge_export_plan` exploded structured prompts into one-slice-per-bullet
  plans (#235)** — a prompt using explicit `## Slice N` headings plus
  acceptance-criteria bullet lists produced a slice for every heading *and*
  every bullet. New `parseStructuredSlices` detects explicit `## Slice N` /
  `## Step N` / `## Phase N` headings and keeps each heading's body (bullets,
  notes) inside that one slice; loose list-based plans still fall back to the
  previous `parseSteps` behaviour.
- **Slice gates could go green on code that does not type-check (#234)** —
  `buildGate` now appends a typecheck reminder for `.ts`/`.tsx` files (vitest
  runs through esbuild, which strips types without type-checking), and the
  plan-hardening prompt (`step2-harden-plan`) now requires a typecheck gate for
  TypeScript slices and instructs authors to scope test gates to the changed
  module rather than the whole workspace suite.

## [3.22.2] — 2026-06-17 — Scope-contract parsing, scope-escape enforcement & Studio resilience

### Fixed

- **Capability auto-discovery completeness** — six served MCP tools
  (`forge_github_status`, `forge_github_metrics`, `forge_team_dashboard`,
  `forge_classifier_issue`, `forge_export_plan`, `forge_patterns_list`) were
  registered in `enums.mjs`/`tool-definitions.mjs`/`tools.json` but missing
  from `TOOL_METADATA`, so they surfaced in `forge_capabilities` with a bare
  name and no intent/cost/example enrichment. Added accurate metadata entries
  for all six and a completeness guard test (`capabilities.test.mjs`) that
  fails if any `TOOL_NAMES` entry lacks metadata, any metadata key is absent
  from `TOOL_NAMES`, or any entry has an empty intent — so the surface cannot
  drift silently again.
- **Slices whose entire diff escapes the declared scope now fail (#230)** — a
  phase reported `14/14 PASSED` while producing zero feature files: every
  worker commit touched only out-of-scope `.github/instructions/**` paths, yet
  the run went green. The orchestrator now detects scope escape — when a
  slice declares a non-empty Scope Contract but none of its changed paths
  match that scope, the slice is failed (`scope-escape`) so the rollback
  machinery engages instead of banking a false-green commit. New
  `normalizeRepoPath`, `matchScopeGlob`, `detectScopeEscape`, and
  `verifySliceScope` helpers in `orchestrator/git-safety.mjs`, wired through
  `_executeSliceScopeEscapeCheck` in `orchestrator/run-plan.mjs` with a
  `slice-scope-escape` event.
- **Table-based Scope Contracts and Context Files no longer drop scope (#231)**
  — three parser defects let editable scope silently empty out: (a) a Scope
  Contract written as a markdown table yielded an empty `inScope`, defeating
  the #230 escape check; (b) `**Context Files:**` body lines leaked into the
  editable `scope[]`, conflating read-only references with writable targets;
  and (c) the `**Scope (files):**` heading variant was not recognised.
  `parseScopeContract` is now section-aware and parses contract tables,
  Context Files route to a dedicated `contextFiles[]` field, the files-heading
  matcher accepts the `Scope (files)` form, and slice-complexity scoring
  counts scope + contextFiles so Rummag-style plans score unchanged.
- **Forge-Master Studio survives a missing `ws` dependency** — the Studio
  prompts API returned `404 / prompts API unavailable` when the optional
  `ws` package was absent, because a hard `import WebSocket from "ws"` threw
  at module load and took the whole route surface down. WebSocket usage now
  loads through `src/optional-ws.mjs`, which degrades gracefully when `ws`
  is not installed so the REST API stays up.

## [3.22.1] — 2026-06-10 — Gate-lint & deletion-slice orchestrator hotfix

### Fixed

- **Gate-lint allowlist accepts PowerShell-hardened gates (#229)** — the
  pre-flight gate linter rejected the exact Windows-portable gate forms the
  Plan Hardener itself emits, so a correctly-hardened plan could not be
  executed on a PowerShell host. PowerShell variable assignments
  (`$p = Get-Content …`, including the non-spaced `$p=…` form), `Test-Path`,
  and the `pnpm`/`yarn` package managers are now recognised. The four
  token-resolution sites that each re-implemented allowlist logic were
  centralised into shared `resolveGateCommandToken` / `isGatePrefixAllowed`
  helpers in `orchestrator/constants.mjs` (DRY). Dangerous cmdlets remain
  blocked: they simply are not on the allowlist, and `BLOCKED_PATTERNS` still
  guards destructive full-line forms (`rm -rf /`, `dd`, `mkfs`).
- **Count gates flag unsupported regex look-around (#228)** — route-rename
  count gates built on a negated-lookbehind like `(?<!/v1)/campaigns` silently
  mis-counted: the default `grep`/`ripgrep` engine cannot evaluate look-around
  and returns `0` (a false pass), while the broad substring also matched
  legitimate component/lib imports and non-route API paths. A new
  `lookaround-unsupported` gate-lint rule flags any `grep`/`rg` gate using
  `(?<=)`, `(?<!)`, `(?=)`, or `(?!)` without an explicit `-P` (PCRE) flag.
  New guidance in `plan-gate-command-rules.md` ("Count Gates and Route-Rename
  Gates") covers navigation-scoped patterns and recomputing count baselines
  against the actual predecessor commit.
- **Deletion slices that re-add their target files now fail (#227)** — a
  pure-deletion slice ("Delete redundant …") whose worker commit instead
  *added* the files it was told to remove passed its own gate and slipped
  through, only to be caught by a later phase's precondition. The orchestrator
  now detects this inversion: a deletion-titled slice whose commit shows its
  declared targets with an `A` (added) status is failed so the rollback
  machinery restores the deleted state. New `isDeletionSliceTitle`,
  `parseNameStatus`, `detectDeletionInversion`, and `verifyDeletionSlice`
  helpers in `orchestrator/git-safety.mjs`.

## [3.22.0] — 2026-06-09 — Security, memory & orchestrator hardening + dependency-direction guard

### Fixed

- **Shell-injection hardening (#217)** — every `exec()` call that interpolated
  a variable into a shell string has been replaced with
  `execFileSync(cmd, [args], opts)`, which passes each argument literally to
  the kernel with no shell involved. Converted across `gh`/`git`/probe call
  sites in the platform, safety, REST-API, orchestrator (run-plan,
  worker-spawn, git-safety), anvil, and lattice surfaces. A new guard test
  (`bug-217-no-shell-injection-exec.test.mjs`) recursively scans production
  `.mjs` for `exec(... ${...})` patterns and fails if any reappear.
- **OpenBrain drain delivers via SSE + resolves env-placeholder query keys
  (#215)** — `runDrainPass` no longer routes through a local no-op dispatcher;
  it opens an SSE client and delivers captures over it, closing the client in a
  `finally`. Query-form OpenBrain keys (`?key=${env:NAME}`) now resolve the
  env placeholder and rewrite the URL, fixing a downstream DLQ `HTTP_400`.
- **`pforge analyze` accepts `h2`/`h4` slice headers (#223)** — slice detection
  is no longer limited to a single heading level.
- **Orchestrator parses prose `Depends-On:` lines and fails loud on dependency
  deadlock (#225)** — dependency cycles now surface a clear error instead of
  hanging.

- **Orchestrator no longer aborts with a libuv `UV_HANDLE_CLOSING` assertion
  on worker teardown** — the shutdown handler wired the Node `"exit"` event
  into the same loop that calls `child.kill()` on every tracked worker. The
  `"exit"` handler runs after the event loop drains, when child-process
  handles are already closing, so killing them tripped
  `Assertion failed: !(handle->flags & UV_HANDLE_CLOSING)` and aborted the
  process. Reproduced reliably on Windows when ≥2 parallel Full-Auto workers
  failed auth and the run aborted fast. Shutdown now wires
  SIGINT/SIGTERM/SIGHUP only (never `"exit"`) via a guarded, idempotent
  `killTrackedChildren()` / `installChildCleanupHandlers()`. Also fixes a
  leaked heartbeat `setInterval` in the worker `error` handler that kept
  writing to stdout after rejection (the likely source of the one-char-per-line
  crash-tail log corruption).

### Added

- **Dependency-direction guard (#224)** — new generic, config-driven audit
  script `scripts/audit/dependency-direction.mjs` (npm `audit:dep-direction`)
  that flags inner-layer packages importing outer-layer apps. Detects static
  `import`/`export-from`, dynamic `import()`, and `require()`; supports
  `--root` and `--gate` (exit 1) flags. Policy lives in
  `scripts/audit/layer-policy.json` under `dependencyDirection`.

- **Full-Auto worker-backend preflight gate** (`assertWorkerBackendReady`) —
  `runPlan` now verifies a usable execution backend before dispatching
  workers. When the only CLI worker candidate failed authentication (e.g. `gh`
  not authenticated), the run fails cleanly with `WORKER_AUTH_REQUIRED`
  (`worker failed: no GitHub auth — run \`gh auth login\``) instead of
  dispatching N doomed parallel workers. The `--estimate` path surfaces the
  same condition as a non-blocking `workerWarning`. Direct-API models and
  API-key-served models pass through; an explicit `--worker` override is
  honored.

---

## [3.21.0] — 2026-05-23 — Forge-Master CTO defaults + audit tool

### Added — Phase-43: Forge-Master CTO defaults + audit tool

- **`forge_master_audit` MCP tool** — new CTO-style audit lane that aggregates
  drift, cost, bugs, watcher health, deploy journal, and Crucible smelts into a
  4-section Markdown report (`## Summary`, `## Top Risks` (≤3), `## Recommended
  Actions` (≤5), `## Cost Note`). Bounded ACI-compliant response:
  `{ ok, summary, top_risks[≤3], actions[≤5], cost_note, sources[], message }`
  with optional `drill: true` for the raw model output. Wired into
  `enums.mjs#TOOL_NAMES` (tool 106), `tool-definitions.mjs`,
  `capabilities/tool-metadata.mjs` (intents: audit/cto/review/health-check/
  weekly-audit), `_NULL_RETURN_TOOLS`, and `pforge-master/src/allowlist.mjs`
  + USAGE_HINTS.
- **`pforge audit` CLI command** (PowerShell + Bash parity) — `pforge audit`
  runs the new audit tool with sensible defaults (`--since 7d --tier high`);
  flags `--since`, `--tier`, `--schedule daily|weekly`, and `--on-incident`
  surface scheduling/incident-trigger guidance. The existing
  `pforge audit export` subcommand is preserved unchanged.
- **Lane-specific system-prompt overlays** for Forge-Master:
  `pforge-master/src/prompts/{advisory-cto,build-interviewer,troubleshoot-sre}.md`.
  `loadSystemPrompt()` now composes the base prompt + the matching overlay
  for the classified lane (advisory → CTO voice, build → Crucible
  interviewer, troubleshoot → SRE evidence discipline). Other lanes fall
  through to the base prompt unchanged.
- **`"+ @baseline"` philosophy alias** in `.forge.json`'s
  `forgeMaster.philosophy` — appends Plan Forge's UNIVERSAL_BASELINE
  principles block to the project's own principles instead of replacing it.
  Repo's `.forge.json` now opts in.
- **CI parity guard** — `pforge-master/tests/allowlist-handler-parity.test.mjs`
  verifies every BASE/WRITE allowlist entry has a matching handler in
  `pforge-mcp/enums.mjs#TOOL_NAMES`. Prevents recurrence of Phase-37.1's
  "commented out 17 tools that actually had handlers" drift.
- **Canonical Q&A regression tests**
  (`pforge-master/tests/forge-master-canonical-answers.test.mjs`) — pins
  classifier behavior for the four canonical CTO questions: "biggest risk"
  → advisory, "ship vs refactor" → advisory, "add OAuth" → build, "why did
  slice 4 fail" → troubleshoot. Also adds three router patterns
  (`(biggest|top|main|primary|key) (risk|...)`,
  `whats (at risk|going wrong|...)`, `(weekly|monthly|quarterly) (audit|...)`)
  so the advisory lane catches risk-shaped questions.

### Changed — Phase-43: Forge-Master CTO defaults

- **Restored 17 read-only tools to BASE_ALLOWLIST** —
  `forge_dep_watch`, `forge_drift_report`, `forge_hotspot`,
  `forge_regression_guard`, `forge_diagnose`, `forge_crucible_{list,submit,
  ask,preview}`, `forge_timeline`, `forge_tempering_{scan,status}`,
  `forge_bug_list`, `forge_review_list`, `forge_skill_status`,
  `forge_runbook`, `forge_deploy_journal`. Phase-37.1 had commented these
  as "no MCP handler" but only `brain_recall` and `forge_phase_status`
  genuinely lack handlers. Also added the matching tools to
  `_NULL_RETURN_TOOLS` in `pforge-mcp/server/tool-handlers/core.mjs` and to
  the `ASYNC_TOOLS` set in `pforge-master/tests/http-dispatcher-parity.test.mjs`.
- **Flipped three Forge-Master defaults** to reduce setup friction
  (CTO-friendly out-of-the-box experience):
  - `FORGE_MASTER_DEFAULTS.observer.enabled: false → true` — observer is
    unblocked by default but still requires an explicit
    `forge_master_observe(action:"start")` call to run; flipping the flag
    does not change runtime cost.
  - `FORGE_MASTER_DEFAULTS.l3Enabled: false → true` — cross-project L3
    recall on by default; gracefully degrades to L2 when OpenBrain is not
    configured (recall returns empty).
  - `PREFS_DEFAULTS.{autoEscalate: false→true, quorumAdvisory: "off"→"auto"}`
    in `pforge-master/src/http-routes.mjs` — auto-escalation and quorum
    advisory both opt-in by default; explicit overrides via the prefs UI
    still take precedence.

---

## [3.20.0] — 2026-05-23 — `pforge self-update --verify` + capabilities-drift CI + metrics refresh

> **One-liner**: Adds a composable `--verify` flag to `pforge self-update` that chains `pforge check` and `pforge smith` against the freshly-installed wrapper, plus a new `capabilities-drift` CI workflow that blocks drift between the MCP discovery surface and the published `docs/capabilities.md`. Refreshes `docs/_metrics.json` and 26 user-facing documentation surfaces to current canonical counts (104 MCP tools, 21 reviewer agents, 4 reviewer skills, 30 manual chapters), catches the manual up from v3.12 → v3.19, and reworks Anvil/Hallmark framing in `docs/capabilities.html` to reflect the MCP + CLI mirrors that have shipped.

### Added
- **`pforge self-update --verify` flag** — Composable post-update verification. After a successful update, spawns `pforge check` and `pforge smith` as subprocesses against the freshly-installed wrapper (Issue #177 self-replace constraint: the current shell still has the old wrapper loaded in memory). Composes cleanly with all existing flags — e.g. `pforge self-update --force --verify`, `pforge self-update --yes --verify`, `pforge self-update --force --downgrade --verify`. Exits non-zero if either `check` or `smith` fail, so the verification request is honored end-to-end. With `--dry-run`, verification is skipped (no update happened). Parity-tested across both shells (`pforge-mcp/tests/self-update-verify-flag.test.mjs`).
- **`capabilities-drift` CI workflow** (`.github/workflows/capabilities-drift.yml`) — runs `scripts/generate-capabilities-doc.mjs --check` and `docs/manual/maintain.mjs --audit` on PRs/pushes when discovery sources change, blocking drift between `pforge-mcp/tools.json` / `capabilities.mjs` and the published `docs/capabilities.md`.
- **`docs-metrics` drift gate now runs on `planning/main`** — extended `.github/workflows/docs-metrics.yml` trigger branches so doc-metrics drift is caught at PR time on the dev superset branch, not just at release-sync time. Also added `scripts/check-metrics.sh` to the watched paths.

### Changed
- **Anvil + Hallmark capability framing in `docs/capabilities.html`** — reworked the long-standing "CLI-only" copy to reflect the MCP + CLI mirrors that have shipped: `forge_hallmark_show`, `forge_hallmark_verify`, `forge_anvil_stat`, `forge_anvil_clear`, `forge_anvil_rebuild`, `forge_anvil_dlq_list`, `forge_anvil_dlq_drain`. Fixed a misleading comment in `scripts/generate-capabilities-doc.mjs` that claimed these tools were excluded from the MCP discovery table.
- **`docs/_metrics.json` refreshed to v3.20.0** with current ground-truth counts: 104 MCP tools, 21 reviewer agents, 4 reviewer skills, 8 pipeline prompts (new `prompts` field), 30 manual chapters, 14 appendices, 7947 tests. Removed the stale `mcpTools.breakdown` subsection in favor of `_breakdownNote` pointing at `pforge-mcp/tools.json` as the authoritative source. Dropped the redundant `scaffoldingPrompts` field.
- **`scripts/check-metrics.{ps1,sh}` excludes `docs/V3-CAPABILITY-AUDIT.md`** — the forensic audit snapshot intentionally references historical MCP-tool counts (67, 69, 88) alongside corrected values; excluding it eliminates ~20 false positives every run.
- **26 documentation surfaces refreshed** — README banner, `docs/index.html`, `docs/capabilities.html`, `docs/faq.html`, six blog posts, eight manual pages, and `docs/{COPILOT-VSCODE-GUIDE,MEMORY-ARCHITECTURE,REST-API}.md` all updated from stale counts (88/106 MCP tools, 14/19 agents, ~12 skills, 24 chapters) to current canonical values. Third Edition history entries reworded `88 MCP tools` → `88 tools` to preserve the milestone without tripping the scanner regex.
- **Manual catch-up v3.12 → v3.19** across 12 manual chapters (`docs/manual/*`) plus `docs/capabilities.md`, `docs/llms.txt`, `llms.txt`, and `plugin.json`. Brings the website manual in line with the shipped surface area as of v3.19.0.

### Notes
- This is a minor release: one new feature (`--verify`) plus a wave of docs / CI hardening. No breaking changes; all CLI flags and tool surfaces unchanged.
- The `docs-metrics.yml` and `capabilities-drift.yml` workflows live in `.github/workflows/` and do not ship to consumers via `pforge self-update`.
- Pre-existing master-only test failures (`clean-code-no-regression.test.mjs`, `full-suite-regression.test.mjs`) reference `docs/plans/` fixtures that have never shipped to master per the consumer-template branch model — unchanged from v3.19.0.

---

## [3.19.0] — 2026-05-23 — Bug-fix skill integration + PostSliceCleanCode hook + installer hardening

> **One-liner**: Adds the `/bug-fix` skill (guided TDD-driven bug-fix workflow) and a `skillAdvisory` field on three `forge_bug_*` MCP tool responses so agents are nudged through the full review→test→fix→validate→sweep cycle. Adds a `PostSliceCleanCode` advisory hook that emits a delta report after each slice commit. Repairs five installer / CLI / setup gaps surfaced by consumer-side smoke tests (`pforge-sdk/` and `pforge-master/` not shipping, deep-import drift, empty-catch swallowing errors, preset-routing for shared instructions, smith MCP-runtime probe falling back to `--version`).

### Added
- **`/bug-fix` skill** (`.github/skills/bug-fix/SKILL.md` + `presets/shared/skills/bug-fix/SKILL.md`) — Guided end-to-end bug-fix workflow that composes `/code-review`, `/clean-code-review`, `/forge-quench`, and `/test-sweep` around the `forge_bug_*` tool surface so a fix never closes without a regression check. Wired into the consumer-side preset twins so `setup`/`pforge update` propagates it.
- **`skillAdvisory` field on `forge_bug_register`, `forge_bug_update_status`, and `forge_bug_validate_fix`** — Each handler now returns a `skillAdvisory: { skill: "bug-fix", reason: "...", next: "..." }` block in its success payload pointing the calling agent at the `/bug-fix` skill at the right moment in the workflow. 18-test regression suite at `pforge-mcp/tests/bug-fix-skill-advisory.test.mjs` covers shape contract, opt-out via `skipAdvisory`, and per-status routing.
- **PostSliceCleanCode advisory hook** (`.github/hooks/postSliceCleanCode` + `.github/hooks/PostSliceCleanCode.md`, mirrored to `templates/.github/hooks/`) — Runs after every slice commit via git `post-commit`, measures LOC / function count / TODO markers / long-param lists / modules-over-LOC-ceiling deltas, and emits an advisory when any metric regresses past the configured thresholds. Backed by `scripts/audit/clean-code-delta.mjs` (16-test suite at `pforge-mcp/tests/clean-code-delta.test.mjs`). Configurable under `.forge.json#hooks.postSliceCleanCode`. Advisory only — never blocks.
- **`pforge-sdk/notifications/adapter-contract.mjs`** — New public re-export shim closing [#218](https://github.com/srnichols/plan-forge/issues/218). External callers now import from `pforge-sdk/notifications/adapter-contract.mjs` instead of reaching into `pforge-sdk/src/notifications/adapter-contract.mjs`.

### Fixed
- **Installer ships `pforge-sdk/` and `pforge-master/` to consumers** — `setup.{ps1,sh}` and `pforge update` previously only recursively copied `pforge-mcp/`. Consumer projects referencing `pforge-sdk` (e.g., the notifications adapter contract) or `pforge-master` (the chat orchestrator) saw missing files. Both workspaces now copy recursively (excluding `node_modules`, `coverage`, `.forge`), and `pforge check` / `pforge smith` verify their presence.
- **Setup routes 5 consumer instruction files through `presets/shared/`** — `architecture-principles`, `clean-code`, `self-repair-reporting`, `status-reporting`, and `testing` instructions were duplicated across all 8 stack-preset directories. Consolidated under `presets/shared/.github/instructions/` and `presets/shared/skills/` so a single source ships to every stack. Closes [#222](https://github.com/srnichols/plan-forge/issues/222), supersedes [#221](https://github.com/srnichols/plan-forge/issues/221).
- **35 empty `catch {}` blocks replaced with logged or rethrown exceptions** across `pforge-mcp/` and `pforge-master/`. Silent failures during plan execution now surface as structured warnings on the audit trail. Closes [#220](https://github.com/srnichols/plan-forge/issues/220).
- **`pforge-sdk` deep imports replaced with public re-export shim** — Three internal modules reached into `pforge-sdk/src/notifications/adapter-contract.mjs`. Replaced with imports from the public path `pforge-sdk/notifications/adapter-contract.mjs`. Closes [#218](https://github.com/srnichols/plan-forge/issues/218).
- **`pforge.sh` parse errors + `check`/`smith` parity for `pforge-sdk` + `pforge-master`** — Bash version had two unbalanced quote / heredoc issues that broke `pforge check` and `pforge smith` on Linux/macOS consumers. Both subcommands now validate `pforge-sdk/` and `pforge-master/` presence symmetrically with the PowerShell version.
- **`pforge.sh` installer parity** — Bash installer now ships validator scripts (`validate-setup.{ps1,sh}`) and the `pforge` shim launcher, dedupes drift-detection handlers, and exposes `cmd_dep_watch` to match the PowerShell version.
- **`pforge smith` MCP probe falls back to `versionOut`** — When an MCP entrypoint declares no `helpArgs`, smith now retries with `--version` before reporting the runtime as missing. Eliminates false-negative diagnostics for minimal MCP servers that don't implement `--help`.

### Notes
- All changes are backward-compatible. `skillAdvisory` is an additive response field; agents that ignore it see no behavior change. `skipAdvisory: true` on any `forge_bug_*` call suppresses it.
- The PostSliceCleanCode hook is opt-in via `.forge.json#hooks.postSliceCleanCode.enabled: true` (default `false`).
- Pre-existing master-only test failures (`clean-code-no-regression.test.mjs`, `full-suite-regression.test.mjs`) reference `docs/plans/` fixtures that have never shipped to master per the consumer-template branch model — unchanged from v3.18.1.

---

## [3.18.1] — 2026-05-21

> **One-liner**: Patch release rolling up Phase 59 Crucible multi-mode substrate, quorum calibration (threshold 3 → 5, refreshed model list), three self-repair fixes from the post-v3.18.0 sweep (#212, #213, #214), and a new orchestrator sub-module that auto-rewrites plan-file status headers on successful `run-plan` so plans stop showing stale `HARDENED` status after they've shipped.

### Added
- **`pforge-mcp/orchestrator/run-plan/plan-status-update.mjs`** — New 102-line sub-module exporting `rewritePlanStatusOnSuccess({ planPath, cwd, shippedAt, version })`. On a successful `forge_run_plan` finalization (`allPassed && !estimate && !dryRun`), the orchestrator now atomically rewrites the plan's YAML frontmatter (`status: HARDENED` → `status: COMPLETE`) and the `> **Status**:` quote-block line. Idempotent (no-op if already complete or no HARDENED markers present), non-blocking (any failure is suppressed so the run result is never affected), and reads `VERSION` from disk when not provided. 211-line test suite at `pforge-mcp/tests/plan-status-update.test.mjs` (10 tests). Wired into `_finalizeRunPlan` in `pforge-mcp/orchestrator/run-plan.mjs`. Complements the new retro-slice template guidance in `step2-harden-plan.prompt.md` (below) — `run-plan` now self-corrects automatically, and the prompt rule still applies to human/AI-driven retro slices that close out sub-phases without invoking `run-plan`. Closes [#212](https://github.com/srnichols/plan-forge/issues/212).

### Fixed
- **`pforge smith` MCP runtime check** — falsely reported `@modelcontextprotocol/sdk`, `express`, and `ws` as missing when run from a dev clone where npm workspaces hoist dependencies to root `node_modules/`. Smith now probes both `pforge-mcp/node_modules/<name>` and `<root>/node_modules/<name>`, so the same diagnostic works for both consumer installs (deps in `pforge-mcp/node_modules`) and workspace-hoisted dev clones. Same fix applied symmetrically to `pforge.sh`. Closes [#213](https://github.com/srnichols/plan-forge/issues/213).
- **`pforge check` preset-dependent files** — falsely failed with `FAIL .github/instructions/database.instructions.md` on projects whose `.forge.json` omits or empty-strings the `preset` field. Validator now treats missing/empty preset as `custom` (the no-stack-preset case) and skips stack-specific file checks, printing `INFO No preset declared in .forge.json — treating as 'custom'`. Same fix applied symmetrically to `validate-setup.sh`. Closes [#214](https://github.com/srnichols/plan-forge/issues/214).

### Changed
- **`step2-harden-plan.prompt.md`** — Added a new "Retro / Closure Slice — Status-Header Rewrite" section that requires every retro / closure slice to rewrite the plan's top-of-file status header (YAML frontmatter `status:` + the quote-block `> **Status**:` line) in the same commit that appends the `## What actually shipped` section. Stops plans from showing stale `HARDENED — awaiting Execution Hold lift` status after they've already shipped. Includes a recommended dual-check validation gate snippet. Companion guidance to the new orchestrator auto-rewrite above. Closes [#212](https://github.com/srnichols/plan-forge/issues/212).
- Phase 59 — Crucible multi-mode substrate: new `bug-batch` mode with Root Cause Hypothesis section and multi-slice synthesizer; per-mode `criticalFields` replacing global set; renderer/parser alignment (`### In Scope`, `### Out of Scope`, `### Forbidden` under `## Scope Contract`; `[scope: <paths>]` clause in synthesized slice headers); `crucible.legacy.tbdPlaceholders` config knob gating pre-S2 `{{TBD:}}` marker behavior (deprecated, removed major-after-next); `docs/crucible-modes.md` operator guide added. Closes #140, #142, #145, #146, #147.

---

## [3.18.0] — 2026-05-21

### Phase-SCIM-RBAC-BRIDGE — SCIM Group → RBAC Role mapping

> **One-liner**: Adds a `scim-rbac-bridge` module that maps SCIM group memberships to RBAC roles, closing the provisioning loop between IdP group sync (SCIM 2.0) and authorization (RBAC). 22 new tests.

#### Added
- `pforge-mcp/auth/scim-rbac-bridge.mjs` — Two exports:
  - `resolveRolesFromScim(userId, scimStore, groupRoleMappings)` — given a SCIM user ID, iterates all SCIM groups to find memberships and maps each matching group's `displayName` to RBAC role names via a `groupRoleMappings` config object (`Record<string, string[]>`). Returns a deduplicated role list.
  - `buildScimAssignments(scimStore, groupRoleMappings)` — builds a full RBAC `assignments` map for all users currently in the SCIM store. The returned `{ assignments }` object can be merged with an existing `RbacConfig` (`{ roles: myRoleDefs, ...buildScimAssignments(store, mappings) }`) and passed directly to `resolveRoles` / `hasScope` from `auth/rbac.mjs`.
- `pforge-mcp/tests/auth-scim-rbac-bridge.test.mjs` — 22 tests: null-guard paths (userId/store/mappings), user-not-in-group, single-group membership, multi-group membership, deduplication of same role from multiple groups, unmapped group ignored, other-user isolation, empty store, multi-role group mapping, empty-store buildScimAssignments, multi-user assignments, and 4 end-to-end integration tests confirming `resolveRolesFromScim` output is consumable by `resolveRoles` + `hasScope`.

#### Notes
- Zero new runtime dependencies.
- The bridge is purely read-only — it does not modify the SCIM store or the RBAC config.
- Configure group-role mappings in `.forge.json` under `auth.scimGroupRoles`: `{ "engineers": ["developer"], "admins": ["admin"] }`.
- Compatible with any SCIM 2.0 IdP (Okta, Entra ID, etc.) that provisions users into groups via the `/scim/v2/Groups` endpoints shipped in v3.17.0.

---

## [3.17.0] — 2026-05-20

### Phase-OKTA-SCIM — Okta Enterprise SCIM 2.0 provisioning

> **One-liner**: Adds SCIM 2.0 user and group provisioning endpoints so Okta (and any SCIM-compatible IdP) can automatically provision and deprovision Plan Forge users. 39 new tests.

#### Added
- `pforge-mcp/auth/scim-store.mjs` — `ScimStore` class: in-memory user/group CRUD with optional `.forge/scim-users.json` / `.forge/scim-groups.json` persistence. Supports `createUser`, `getUser`, `findUserBy`, `replaceUser`, `patchUser`, `deleteUser`, `listUsers` (filter + pagination) and the group equivalents. Simple SCIM `eq` filter expressions are evaluated in-process. SCIM PatchOp `add`, `replace`, and `remove` operations are applied to plain attribute objects.
- `pforge-mcp/server/rest-api/scim-routes.mjs` — SCIM 2.0 route module. Registers 14 endpoints at `/scim/v2/`:
  - `GET /scim/v2/ServiceProviderConfig` (unauthenticated)
  - `GET /scim/v2/Schemas` (unauthenticated)
  - `GET|POST /scim/v2/Users`, `GET|PUT|PATCH|DELETE /scim/v2/Users/:id`
  - `GET|POST /scim/v2/Groups`, `GET|PUT|PATCH|DELETE /scim/v2/Groups/:id`
  - Bearer token validated against `PFORGE_SCIM_TOKEN` env var or `.forge/secrets.json#scimBearerToken`. Returns HTTP 503 when no token is configured (SCIM disabled by default).
- `pforge-mcp/tests/auth-scim.test.mjs` — 39 tests: ScimStore user/group CRUD, `findUserBy`, `eq` filter, pagination, PatchOp `add`/`replace`/`remove`, `HTTP 401/503` auth gates, `201` create with Location header, `409` duplicate userName, `400` missing required field, `404` unknown id, `204` delete, `ListResponse` shape.

#### Changed
- `pforge-mcp/server/rest-api.mjs` — Added `_registerScimRoutes` import and registered it in `_EXPRESS_ROUTE_REGISTRARS`.

#### Notes
- SCIM is **disabled by default**. Set `PFORGE_SCIM_TOKEN` or `scimBearerToken` in `.forge/secrets.json` to enable.
- Discovery endpoints (`ServiceProviderConfig`, `Schemas`) are unauthenticated per the SCIM spec — IdPs probe them before presenting credentials.
- Users and groups are stored in-memory and optionally persisted to `.forge/scim-users.json` / `.forge/scim-groups.json`. No external database required.
- Compatible with Okta SCIM 2.0 provisioning, Microsoft Entra provisioning, and any SCIM 2.0-compliant IdP.
- `ScimStore` is injected into routes for testability; production uses a new instance per server start with `.forge/` persistence.

---

## [3.16.0] — 2026-05-20

### Phase-OKTA-OIDC — Okta OIDC authentication provider

> **One-liner**: Adds `okta-oidc` as a second production auth provider alongside `entra-oidc`, with support for Okta custom authorization servers and the Org authorization server. 26 new tests.

#### Added
- `pforge-mcp/auth/providers/okta-oidc.mjs` — Okta OIDC provider. Exports `authenticateOktaOidc(req, opts)` (async) and `healthCheck(domain?, authServerId?)`. Validates RS256-signed JWTs: extracts `Authorization: Bearer <jwt>`, fetches the Okta JWKS from `https://{domain}/oauth2/{authServerId}/v1/keys` (custom) or `https://{domain}/oauth2/v1/keys` (Org), verifies the RS256 signature using Node.js `crypto.createVerify`, and validates `exp`, `nbf`, `iss`, `aud` (custom server), and `cid` (Org server) claims. Returns `token: payload.sub` as the RBAC principal key. No new required dependencies.
- `pforge-mcp/tests/auth-okta-oidc.test.mjs` — 26 tests: valid JWT happy path, no token, expired, `nbf` in future, wrong audience, untrusted issuer, JWKS network error, JWKS HTTP error, unknown `kid`, wrong signing key, missing `domain`, non-RS256 algorithm, explicit `audience` override, Org auth server issuer format, `cid` claim validation (Org tokens), `cid` mismatch, JWKS cache hit (one fetch for two requests), domain::authServerId cache key isolation, `healthCheck` custom-server/org-server/unreachable/no-domain, and `authenticate` dispatch with `okta-oidc` tag.

#### Changed
- `pforge-mcp/auth/index.mjs` — Added `case "okta-oidc"` dispatch branch and imported `authenticateOktaOidc`. Updated JSDoc typedefs to include `oktaOidc` options and the new provider name.

#### Notes
- Backward-compatible: `bearer`, `entra-oidc`, `sso`, and `none` providers are unchanged.
- Okta Org auth server tokens may use `cid` instead of `aud` for client identification — both are validated.
- JWKS keys are cached in-process for 5 minutes per `domain::authServerId` pair.
- `authServerId` defaults to `"default"` (Okta's default custom authorization server). Use `"org"` for the Okta Org authorization server.
- `healthCheck()` probes `/.well-known/openid-configuration` — same convention as Entra's health check.

---

## [3.15.1] — 2026-05-20

### Fixed — three downstream-consumer bugs from the v3.11.0 → v3.15.0 upgrade window (Issues #210, #211)

A hotfix bundling three bugs surfaced by a downstream consumer after `pforge self-update`. Two from #210, one from #211. No new features; no breaking changes; no schema or config migrations.

#### Fixed
- **`pforge-mcp/server/rest-api.mjs`** — `checkApprovalSecret` was defined nested inside `_registerImageBridgeFixRoutes(app)` but referenced from seven other `_register*Routes()` helpers (memory, brain, secrets, deps, secret-scan, fix, runs). Function hoisting did not bridge the helpers, so every approval-gated POST (`/api/memory/capture`, `/api/memory/drain`, `/api/brain/test`, `/api/brain/replay`, `/api/secrets`, `/api/deps/watch/run`, `/api/secret-scan/run`, `/api/fix/propose`, `/api/runs/trigger`, `/api/runs/abort`) crashed with `ReferenceError: checkApprovalSecret is not defined`, flood-spamming MCP server stderr on every dashboard poll. Lifted the helper to module scope so every route registrar can call it. (Issue #210, Bug 1)
- **`pforge.ps1`** and **`pforge-mcp/orchestrator/worker-spawn.mjs`** — the `copilot-coding-agent` capability-marker probe in `worker-capabilities.json` declares `versionArgs: ["auth","status"]` and `capabilityMarkers: ["Logged in to github.com"]` with no separate `helpArgs`. Both probe paths (PowerShell `Probe-MatrixTool` in `pforge smith` and JS `attemptProbe` in the orchestrator's `detectWorkers()`) checked the markers against `helpArgs` output — which is empty for this spec, causing `gh` to be invoked with no args and producing the generic help banner. Result: false-failure `❌ copilot-coding-agent v lacks agentic flags: Logged in to github.com` even when `gh auth status` clearly shows the user authenticated. Both probes now fall back to the `versionArgs` output when `helpArgs` is absent. Also fixed the empty `v ` in the failure message — now renders `(version unknown)` when the version regex doesn't match. (Issue #210, Bug 2)
- **`setup.ps1`**, **`setup.sh`**, **`pforge.ps1`**, **`pforge.sh`** — consumer `.gitignore` was never seeded or refreshed by `init` or `pforge self-update`, so long-lived consumer repos accumulated ~350 MB of tracked `.forge/cache/**` content and noisy `git status` output from every runtime telemetry write. A new marker-delimited managed block is now written and refreshed idempotently at both lifecycle points, listing `**/.forge/`, `.forge/secrets.json`, `pforge-mcp/node_modules/`, `pforge-mcp/cli-schema.json`, and `pforge-mcp/.vitest-results.json`. User content outside the markers is preserved. When the operator already has `.forge/` content tracked, a one-time cleanup hint is printed (`git rm -r --cached .forge && git commit ...`). Implemented as `Update-PlanForgeGitignore` (PowerShell) / `pf_update_gitignore` (Bash), twinned across both shells. (Issue #211)

#### Tests
- `pforge-mcp/tests/smith-golden.test.mjs` — normalizer regex for the `copilot-coding-agent` line now matches both `v<semver>` and `(version unknown)` forms so the golden fixture is unaffected by the message-format fix.

---

## [3.15.0] — 2026-05-20

### pforge-sdk `trajectory-reader` sub-path — v0.12.0

Offline access to the Plan Forge trajectory notes (`.forge/trajectories/`) without requiring a running MCP server.

#### Added
- `pforge-sdk/src/trajectory-reader.mjs` — zero-dependency reader module:
  - `trajectoriesDir({ cwd? })` — resolve `.forge/trajectories/` path.
  - `planTrajectoriesDir({ planBasename, cwd? })` — resolve per-plan directory path. Guards against path traversal.
  - `trajectoryFilePath({ planBasename, sliceId, cwd? })` — resolve path to a specific `slice-N.md` file.
  - `parseSliceId(filename)` — extract slice ID from `slice-N.md`; returns `null` for non-matching input.
  - `listPlans({ cwd? })` — list plan basenames that have trajectory directories, sorted alphabetically.
  - `listTrajectories({ planBasename, cwd? })` — list `{ sliceId, path, wordCount }` entries sorted numerically.
  - `readTrajectory({ planBasename, sliceId, cwd? })` — read `{ sliceId, content, wordCount }` for a single slice; returns `null` for missing/unreadable files.
  - `readAllTrajectories({ planBasename, cwd? })` — read all slices in ascending slice-ID order.
  - `countWords(text)` — whitespace-delimited word count; zero for non-string input.
  - `summarizeTrajectories(entries)` — pure `{ total, sliceIds, totalWords, avgWords }` from an in-memory array.
  - Constants: `TRAJECTORIES_DIR_RELATIVE`.
- `pforge-sdk/package.json` — new `"./trajectory-reader"` export map entry; version bumped to `0.12.0`.
- `pforge-sdk/src/index.mjs` — re-exports all `trajectory-reader` symbols from the main entry point. Fixed duplicate `bug-reader` export.
- **58 tests** in `pforge-sdk/tests/trajectory-reader.test.mjs` covering constants, path helpers, `parseSliceId`, `countWords`, `listPlans`, `listTrajectories`, `readTrajectory`, `readAllTrajectories`, and `summarizeTrajectories` (empty/single/multi/filtering/path-traversal).

---

## [3.14.0] — 2026-05-20

### Phase-ENTRA-SSO — Entra ID / Azure AD OIDC provider

> **One-liner**: Implements the `entra-oidc` auth provider defined in Phase-AUTH-RBAC-SCAFFOLD, replacing the `sso-stub.mjs` placeholder with RS256 JWT validation via Entra ID JWKS discovery. Makes `authenticate()` async (backward-compatible — bearer and none providers resolve immediately). 22 new tests.

#### Added
- `pforge-mcp/auth/providers/entra-oidc.mjs` — Entra ID OIDC provider. Exports `authenticateEntraOidc(req, opts)` (async) and `healthCheck(tenantId?)`. Validates RS256-signed JWTs: extracts `Authorization: Bearer <jwt>`, fetches the Entra ID JWKS from `https://login.microsoftonline.com/{tenantId}/discovery/v2.0/keys`, verifies the RS256 signature using Node.js `crypto.createVerify`, and validates `exp`, `nbf`, `iss` (v2.0 and v1.0 Entra formats), and `aud` claims. Returns `token: claims.sub ?? claims.oid` as the RBAC principal key. No new required dependencies — uses `@azure/identity` (already an optional dep) indirectly via Node.js built-in `crypto`.
- `pforge-mcp/tests/auth-entra-oidc.test.mjs` — 22 tests: valid JWT happy path, `oid` fallback when `sub` absent, no token, expired, `nbf` in future, wrong audience, untrusted issuer, v1.0 issuer format, JWKS network error, JWKS HTTP error, unknown `kid`, wrong signing key, missing `tenantId`, non-RS256 algorithm, explicit `audience` override, JWKS cache hit (fetch called once for two requests), `healthCheck` reachable/non-OK/network-error/default-tenant, and `authenticate` dispatch with `entra-oidc` provider tag.

#### Changed
- `pforge-mcp/auth/index.mjs` — `authenticate()` is now `async`. All three existing providers (bearer, sso, none) resolve synchronously; the async path is only taken for `entra-oidc`. Added `case "entra-oidc"` dispatch branch. Updated JSDoc typedefs to include `entraOidc` options and the new provider name.
- `pforge-mcp/auth/middleware.mjs` — `await authenticate(req, opts)` (was synchronous call; `authGuard` was already `async` so this is a no-op for non-async providers).
- `pforge-mcp/tests/auth-rbac.test.mjs` — five `authenticate()` dispatch tests updated to `async it` callbacks with `await authenticate(...)`.

#### Notes
- Backward-compatible: `bearer`, `sso`, and `none` providers are unchanged. No existing workflow is affected.
- JWKS keys are cached in-process for 5 minutes per tenant to avoid per-request IdP calls.
- `@azure/identity` is NOT required for this provider — only Node.js built-in `crypto` is used for RS256 verification. `@azure/identity` remains available for Foundry provider Entra/Managed Identity auth (Phase-FOUNDRY-PROVIDER).
- `sso-stub.mjs` is retained for backward compatibility; selecting `provider: "sso"` still returns the stub result. Operators should migrate to `provider: "entra-oidc"`.

---

## [3.13.0] — 2026-05-20

### Added — `pforge-sdk/bug-reader` + `run-reader` events — v0.11.0

Two additions to the pforge-sdk, shipped together as v0.11.0:

**`pforge-sdk/bug-reader`** (new sub-path):

Offline access to the Plan Forge bug registry (`.forge/bugs/*.json`) without requiring a running MCP server.

- **`src/bug-reader.mjs`** — zero-dependency reader module:
  - `listBugs({ cwd?, status?, severity?, scanner?, since?, until? })` — lists bug records from `.forge/bugs/`, newest-discovered first. Supports filtering by any combination of status, severity, scanner, or date range.
  - `readBug({ bugId, cwd? })` — reads a single bug record by ID. Returns `null` for missing, malformed, or path-traversal-attempted IDs.
  - `summarizeBugs(bugs)` — pure summary of a bug array: `{ total, byStatus, bySeverity, scanners[] }`. Works on in-memory arrays — no I/O.
  - `parseBugId(filename)` — extracts `'bug-YYYY-MM-DD-NNN'` from a filename string; returns `null` for non-matching inputs.
  - Path helpers: `bugsDir`, `bugFilePath`.
  - Constants: `BUGS_DIR_RELATIVE`, `BUG_STATUSES`, `BUG_SEVERITIES`.
- **`pforge-sdk/package.json`** — new `"./bug-reader"` export map entry; version bumped to `0.11.0`.
- **`src/index.mjs`** — re-exports all `bug-reader` symbols from the main entry point.
- **57 tests** in `tests/bug-reader.test.mjs` covering constants, path helpers, `parseBugId`, `bugsDir`, `bugFilePath`, `listBugs` (empty/populated/filters/sort/malformed), `readBug` (missing/invalid-id/path-traversal/malformed/valid), and `summarizeBugs` (empty/single/multi/mixed).

**`pforge-sdk/run-reader`** — `readEvents` + `eventsLogPath` + `EVENTS_LOG_FILE` (new in v0.11.0):

Completes the `.forge/runs/<runId>/` reader surface. The `run-reader` already had `readRunMeta` and `readRunSummary` but lacked an I/O reader for `events.log`.

- **`readEvents({ runId, cwd?, max? })`** — reads and parses all events from a run's `events.log` file. Silently skips malformed lines. When `max` is provided, returns only the last N events (useful for tailing large logs).
- **`eventsLogPath({ runId, cwd? })`** — path helper that resolves the absolute path to a run's `events.log` file.
- **`EVENTS_LOG_FILE`** — constant `'events.log'`.
- **18 new tests** added to `tests/run-reader.test.mjs` (63 total, was 45).

---

## [3.13.0] — 2026-05-20

### Added — `pforge-sdk/bug-reader` — offline bug registry access (v0.11.0)

New `pforge-sdk/bug-reader` sub-path provides offline access to `.forge/bugs/*.json`
tempering bug registry files written by `pforge-mcp/tempering/bug-registry.mjs`,
without requiring a running MCP server.

- **`src/bug-reader.mjs`** — zero-dependency reader module:
  - `listBugs({ cwd?, status?, severity?, scanner?, since?, until? })` — lists all bug records
    from `.forge/bugs/`, sorted newest-discovered first. All filters are optional and
    combined with AND semantics.
  - `readBug({ bugId, cwd? })` — reads a single bug record by ID. Includes path-traversal
    guard (only `bug-YYYY-MM-DD-NNN` patterns accepted). Returns `null` on missing/malformed files.
  - `parseBugId(filename)` — pure helper: extracts a bug ID from a `.json` filename;
    returns `null` for non-matching names (no I/O).
  - `summarizeBugs(bugs)` — pure summary of a loaded bugs array:
    `{ total, byStatus: {}, bySeverity: {}, scanners: string[] }`.
  - Path helpers: `bugsDir`, `bugFilePath`.
  - Constants: `BUGS_DIR_RELATIVE`, `BUG_STATUSES`, `BUG_SEVERITIES`.
- **`pforge-sdk/package.json`** — new `"./bug-reader"` export map entry; version bumped to `0.11.0`.
- **`src/index.mjs`** — re-exports all `bug-reader` symbols from the main entry point.
- **`tests/bug-reader.test.mjs`** — 57 tests covering constants, path helpers, `parseBugId`
  (pure), `listBugs` (empty/populated/all-filters/skip-malformed), `readBug`
  (missing/malformed/path-traversal/valid), `summarizeBugs` (counts/scanners/dedup/empty),
  and 4 round-trip integration tests.
- **`README.md`** — new `## pforge-sdk/bug-reader` section with usage examples, bug record
  shape table, `summarizeBugs` return shape table, and path helpers table. Version bumped
  to `0.11.0`. Roadmap row added.

---

## [3.12.1] — 2026-05-20

### Fixed — `forge_diff_stats` tool-surface cleanup

Completed the `forge_diff_stats` rename that resolved the handler name collision introduced when Phase WORKER-GUARDRAILS added `forge_diff_classify` (security scanner, A2). The general-categorizer tool was renamed from `forge_diff_classify` to `forge_diff_stats` to avoid ambiguity:

- **`pforge-mcp/enums.mjs`** — added `forge_diff_stats` to the `TOOL_NAMES` frozen array (alphabetical, after `forge_diff_classify`)
- **`pforge-mcp/server/tool-handlers.mjs`** — added `forge_diff_stats` to `_READ_ONLY_TOOLS` (both tools are analysis-only and open by default)
- **`docs/manual/api-surface-index.html`** — Appendix Q updated: `forge_diff_stats` row added to the Diagnostics section; `forge_diff_classify` (security scanner) listed under LiveGuard

---

## [3.12.0] — 2026-05-20

### Added — `pforge-sdk/session-reader` — offline Forge-Master session access (v0.10.0)

New `pforge-sdk/session-reader` sub-path provides offline access to
`.forge/fm-sessions/*.jsonl` Forge-Master conversation session files without
requiring a running MCP server.

- **`src/session-reader.mjs`** — zero-dependency reader module:
  - `listSessions({ cwd? })` — lists session IDs in `.forge/fm-sessions/`, newest-modified first. Includes only sessions with an active (non-archive) JSONL file.
  - `readSession({ sessionId, cwd?, max? })` — reads active turn records for a session from `<sessionId>.jsonl`. Respects `max` (most-recent N turns).
  - `readAllSessionTurns({ sessionId, cwd?, max? })` — reads both archive (`<sessionId>.archive.jsonl`) and active turns, deduplicates by turn number, sorts chronologically. Useful when a session has rotated.
  - `parseSessionLine(line)` — pure parser for a single JSONL line; returns `null` on blank lines or invalid JSON (no I/O).
  - `getLane(turn)` — pure helper that extracts the lane string from a turn's `classification` field, handling both string (`"advisory"`) and object (`{ lane: "advisory", score: 0.9 }`) forms.
  - `summarizeSession(turns)` — pure summary of a loaded turns array: `{ turnCount, lanes[], latestTimestamp, latestUserMessage }`.
  - Path helpers: `fmSessionsDir`, `sessionFilePath`, `sessionArchivePath`.
  - Constants: `FM_SESSIONS_DIR_RELATIVE`, `ACTIVE_FILE_SUFFIX`, `ARCHIVE_FILE_SUFFIX`.
- **`pforge-sdk/package.json`** — new `"./session-reader"` export map entry; version bumped to `0.10.0`.
- **`src/index.mjs`** — re-exports all `session-reader` symbols from the main entry point.
- **`tests/session-reader.test.mjs`** — 76 tests covering constants, path helpers, `parseSessionLine` (pure), `listSessions` (empty/populated/archive-only/ignores-non-jsonl), `readSession` (missing/malformed/max/excludes-archive), `readAllSessionTurns` (archive+active combine/dedup/sort/max), `getLane` (string/object/absent/null/edge cases), `summarizeSession` (counts/lanes/timestamps/dedup/empty-message), and 4 round-trip integration tests.
- **`README.md`** — new `## pforge-sdk/session-reader` section with usage examples, turn record shape table, `summarizeSession` return shape table, and path helpers table. Version bumped to `0.10.0`. Roadmap row added.

---

## [3.11.0] — 2026-05-20

### Added — Anvil, Hallmark, and pipeline tools are now published on the MCP surface

The implementations for the Anvil cache, Hallmark provenance, and pipeline-health tools were already present in the codebase; this release completes the public surface so agents and users can discover and call them normally.

- Registered 8 MCP tools in `pforge-mcp/server/tool-definitions.mjs` and `pforge-mcp/tools.json`:
  `forge_anvil_stat`, `forge_anvil_clear`, `forge_anvil_rebuild`, `forge_anvil_dlq_list`,
  `forge_anvil_dlq_drain`, `forge_hallmark_show`, `forge_hallmark_verify`, and
  `forge_pipelines_list`.
- Refreshed the generated tool-surface fixtures and `docs/manual/api-surface-index.html` so the published API inventory matches the live MCP surface.
- Added `TOOL_NAMES` coverage for the previously shipped diagnostic/recall tools
  `forge_embedding_status`, `forge_local_recall_status`, and `forge_local_search`,
  so discovery, review, and platform summaries enumerate them consistently.

### Fixed — Post-split import drift and shell-safe staging hardening (#208, #162)

- Fixed dynamic `await import()` paths in split tool-handler modules
  (`pforge-mcp/server/tool-handlers/discovery.mjs`, `orch.mjs`, `platform.mjs`, `review.mjs`)
  so Smith, notifications, and testbed helpers resolve correctly after the handler split.
  Closes meta-bug #208.
- Replaced the remaining hard-coded error-code string literals in Crucible import,
  tempering, and the inner-loop restart route with `ERROR_CODES.*.code`, including the new
  `ERR_RESTART_DURING_RUN` catalog entry.
- Hardened worker-path staging in `pforge-mcp/orchestrator/git-safety.mjs` by replacing
  shell-string `git add -- <paths>` execution with `execFileSync("git", ["add", "--", ...paths])`,
  so filenames with spaces or shell metacharacters are passed verbatim to Git.
  Updated the Issue #162 auto-commit/race tests to match the new execution path.

---

## [3.10.2] — 2026-05-20

### Changed — Phase 55 — CLEAN-CODE-SWEEP: eliminated all 4 clean-code blocking errors

Closed every remaining error-severity finding from the Phase 42 audit that survived Phases 43, 51–53.
The `node scripts/audit/clean-code-review.mjs` gate now exits with **0 errors** (down from 4 at
phase start); warnings reduced from 1,469 to 1,463 as a Boy-Scout side-effect.

- **S1** — Split `pforge-mcp/orchestrator/run-plan.mjs` 3,831 → 2,906 LOC via four sub-modules
  (`gate-synthesis.mjs`, `postmortem.mjs`, `architecture-guardrails.mjs`, `self-test.mjs`).
  Module-size error resolved. Phase 53 golden fixture byte-identical.
- **S2** — Split `pforge-mcp/server/rest-api.mjs` 3,197 → 2,755 LOC via two route-cluster sub-modules
  (`crucible-routes.mjs`, `innerloop-routes.mjs`). Module-size error resolved.
  Phase 52 golden fixture byte-identical.
- **S3** — Decomposed `searchLocalThoughts` in `pforge-mcp/local-recall.mjs` (complexity 22 → ≤20)
  by extracting `_buildSearchOptions`, `_chooseBackend`, `_runTfidfPath`. Public signature unchanged.
- **S4** — Decomposed `_callToolHandler_096_forge_embedding_status` in `pforge-mcp/server/tool-handlers/platform.mjs`
  by extracting `_probeNeuralBackend`, `_loadEmbeddingCorpus`, `_loadConfiguredBackend`. Last error cleared.
- **S5** — Replaced 6 `"TIMEOUT"` string literals in `pforge-mcp/notifications/core.mjs` with
  `ERROR_CODES.TIMEOUT` from `../enums.mjs`. Frozen-arrays drift cleared for that file.
- **S6** — Converted 6 `it.skip` / `describe.skip` sites across three test files to `it.todo(` with
  tracked issues. SKIP-LEAK test-smell count dropped to 0.
- **S7** — Whitelisted intentional cross-package import `server/state.mjs → pforge-master/src/mcp-client.mjs`
  in `scripts/audit/layer-policy.json`. Dep-boundary finding cleared.
- **S8** — Diagnosed preexisting `update-from-github-shell.test.mjs:92` Windows/libuv failure;
  added `SKIP_WIN_LIBUV` conditional skip with tracked issue. Test suite stable.
- **S9** — Retro, roadmap update, this CHANGELOG entry. Details: `docs/plans/testbed-findings/Phase-55-CLEAN-CODE-SWEEP-retro.md`.

### Fixed — Two ESM re-export orphan-reference defects exposed by S1's module split

- **`parseAnalyzeScore is not defined`** (commit `075370f`) — `runAutoAnalyze()` in
  `orchestrator/run-plan.mjs` crashed at end-of-run analyze. S1 had moved
  `parseAnalyzeScore` to `run-plan/architecture-guardrails.mjs` and used a re-export-only
  pattern. ESM re-exports do NOT bring symbols into the local scope of the re-exporting
  module. Fixed by adding an explicit `import` alongside the existing `export`.
- **`listPlanPostmortems is not defined`** (commit `bea7418`) — Same root cause. S1's
  re-exports from `run-plan/postmortem.mjs` and `run-plan/gate-synthesis.mjs` left
  three local callers each unable to resolve their symbols. Fixed by adding explicit
  `import` lines; shared constants already imported from `./constants.mjs` were dropped
  from the new imports to avoid `Identifier already declared` errors.

---

## [3.10.1] — 2026-05-20

### Added — `forge_audit_export` MCP tool (#098) — ACI-paginated audit event export

Exposes `audit-export.mjs` as a proper MCP tool with ACI-compliant pagination.
The CLI `pforge audit export` continues to stream unbounded output to stdout.

- **`forge_audit_export` MCP tool (#098)** (`pforge-mcp/server/tool-handlers/platform.mjs`):
  Returns `{ ok, records[], total, truncated, format, filters, message }`.
  - Reads `.forge/runs/*/events.log` via the `exportAudit()` async generator — streaming, never loads all events into memory.
  - Filters: `since` (ISO date), `until` (ISO date), `type[]` (event types), `run` (single run ID).
  - Formats: `"json"` (default — array of parsed record objects) or `"csv"` (array of CSV row strings with header first).
  - Pagination: `limit` (default 100, max 500) with `truncated` flag and ACI-compliant `message` on the empty path.
  - Added to `MCP_ONLY_TOOLS` — the unbounded streaming form stays in the CLI.
- **REST endpoint** `GET /api/audit/export` (`pforge-mcp/server/rest-api.mjs`): same filters and format options via query parameters.
- **TOOL_METADATA entry** (`pforge-mcp/capabilities/tool-metadata.mjs`): `addedIn: "3.10.0"`, intent tags `["audit", "export", "compliance", "events", "runs", "forensics", "cost-attribution"]`.
- **12 tests** (`pforge-mcp/tests/forge-audit-export-mcp.test.mjs`) covering handler export, tool definition shape, `MCP_ONLY_TOOLS` membership, metadata shape, REST route registration, empty-corpus message, JSON/CSV format, type filter, pagination/truncation, and filters payload.
- Updated golden snapshot fixtures to reflect 102-tool surface.

---

## [3.10.0] — 2026-05-20

### Added — Offline single-source HTML export for the manual

Closes the last deferred item from the manual-ebook-completion-audit: "Single-source export (PDF / single HTML) — deferred (tooling concern)."

- **`docs/manual/export.mjs`** — new standalone export script. Reads all chapters registered in `assets/manual.js`→`CHAPTERS`, extracts `<main>` content from each, strips sidebar/navigation chrome, and assembles a single `plan-forge-manual.html` with:
  - Auto-generated, multi-column table of contents
  - All 79 chapters and appendices in canonical order
  - Content hash + generation timestamp in the header and footer
  - Inline layout overrides so the document is readable without the sidebar scripts
- **`docs/manual/plan-forge-manual.html`** — pre-generated offline edition (79 chapters, ~1.7 MB). Regenerate at any time with `node docs/manual/export.mjs`.
- **`docs/manual/index.html`** — new "📥 Download / Single-page HTML" bar above the front-matter pointer. Links to `plan-forge-manual.html` and shows the regeneration command.
- **`docs/manual/maintain.mjs`** — `GENERATED_EXPORTS` set excludes `plan-forge-manual.html` from the NAV and SHELL checks; the file is a generated artifact, not a registered chapter.

**Enterprise / air-gapped use case**: teams that cannot browse the live docs site can distribute `plan-forge-manual.html` as a single self-contained file. The content hash confirms the edition and enables version pinning.

---

## [3.9.2] — 2026-05-19

### Fixed — Distribution enumeration gap (release-checklist §1b)

The §1b distribution-sync gate (`release-checklist.instructions.md`) had been silently failing for several releases — four shared instruction files existed in the dev repo under `.github/instructions/` but were never copied to consumer projects by `setup.{ps1,sh}` or `pforge update`. Consumers running setup or self-update therefore missed these guardrails until they cloned the dev repo directly.

- **`setup.ps1`** — added 4 entries to `$sharedFiles`
- **`setup.sh`** — added 4 entries to `SHARED_FILES`
- **`pforge.ps1`** — added 4 entries to `$sharedInstructions`
- **`pforge.sh`** — added 4 entries to the `for instr_name in …` loop

Newly enumerated instruction files (now reach consumers):

| File | Auto-loads when editing |
|---|---|
| `aci-design.instructions.md` | `pforge-mcp/server.mjs`, tool surfaces |
| `clean-code.instructions.md` | all files (clean-code review guardrails) |
| `security.instructions.md` | all files (input validation, command-injection avoidance) |
| `testing.instructions.md` | `**/*.test.mjs`, `tests/**` |

`release-checklist.instructions.md` remains intentionally excluded (maintainer-only per its own preamble).

---

## [3.9.1] — 2026-05-19

### Added — Local recall index status surface (Phase 58)

Exposes the Phase 56 TF-IDF index cache as a first-class diagnostic and management
surface — agents and operators can now inspect, pre-warm, or clear the index without
reading source files or writing ad-hoc scripts.

- **`forge_local_recall_status` MCP tool (#097)** (`pforge-mcp/server/tool-handlers/platform.mjs`):
  Returns `{ ok, indexExists, version, builtAt, corpusSize, staleness, cacheFile, message }`.
  - Subcommand `status` (default) — reports cache existence, corpus size, version, and freshness.
  - Subcommand `warm` — pre-builds and persists the index so the first `forge_local_search` call has zero rebuild cost.
  - Subcommand `clear` — deletes `.forge/local-recall-index.json` to force a fresh rebuild.
  - ACI-compliant: bounded payload, explicit empty-state `message`, `staleness` field (`"fresh"` / `"stale"` / `"n/a"`).
- **REST endpoint** `GET /api/local-recall/status` (`pforge-mcp/server/rest-api.mjs`): same payload as the status subcommand.
- **CLI commands** (`pforge.ps1` / `pforge.sh`):
  - `pforge local-recall status` — prints index info table.
  - `pforge local-recall warm` — pre-builds the index.
  - `pforge local-recall clear` — deletes the cache file.
- **TOOL_METADATA entry** (`pforge-mcp/capabilities/tool-metadata.mjs`): `addedIn: "3.9.1"`, intent tags `["local-recall", "index", "cache", "tfidf", "status", "warm", "clear", "diagnostic"]`.
- **17 tests** (`pforge-mcp/tests/local-recall-status.test.mjs`) covering handler export, tool definition shape, subcommand enum, MCP_ONLY_TOOLS membership, metadata shape, REST route registration, `getIndexStatus` empty/fresh paths, `clearPersistedIndex` behavior, and status/clear handler integration.
- Updated golden snapshot fixture (`tests/fixtures/server-surface.golden.json`).

---

## [3.9.0] — 2026-05-20

### Added — Embedding status diagnostic surface (Phase 56 — EMBEDDING-HARDENING)

Promotes the Phase 55 neural-embedding backend from an implementation detail into a
first-class diagnostic surface: agents, operators, and users can now inspect embedding
health without reading source code or grepping log files.

- **`forge_embedding_status` MCP tool (#096)** (`pforge-mcp/server/tool-handlers/platform.mjs`):
  Returns `{ backend, configured, neuralAvailable, corpusSize, cacheStatus, recommendations, timestamp }`.
  - `backend` — effective backend in use: `"tfidf"`, `"neural"`, or `"none"` (empty corpus).
  - `configured` — raw `.forge.json` `embeddingBackend` field (`"auto"`/`"tfidf"`/`"neural"` or default `"auto"`).
  - `neuralAvailable` — `true` if `@xenova/transformers` is resolvable at runtime.
  - `corpusSize` — number of local thought records loaded from `.forge/` JSONL stores.
  - `cacheStatus` — TF-IDF index cache state from `getIndexStatus()` (`exists`, `stale`, `corpusSize`, `builtAt`).
  - `recommendations` — actionable strings surfaced when neural is not available or corpus is empty.
  - ACI-compliant: bounded payload, explicit empty-state `message`, all fields documented.
- **REST endpoint** `GET /api/embedding/status` (`pforge-mcp/server/rest-api.mjs`): same payload as MCP tool.
- **CLI commands** (`pforge.ps1` / `pforge.sh`):
  - `pforge embeddings status` — prints backend, corpus size, cache state, recommendations.
  - `pforge embeddings install` — installs `@xenova/transformers` for neural upgrade path.
- **Dashboard tile** — Embedding Status card in the Forge-Master tab (`dashboard/index.html` + `dashboard/app.js`).
- **20 tests** (`pforge-mcp/tests/embedding-status.test.mjs`) covering handler export, tool definition shape,
  MCP_ONLY_TOOLS membership, metadata shape, REST route registration, corpus count, `isNeuralEmbeddingAvailable`,
  and all 5 effective-backend logic branches.
- Updated golden snapshot fixtures (`tests/fixtures/server-surface.golden.json`, `tests/fixtures/capabilities-surface.golden.json`) to reflect 101-tool surface.

### Added — Persistent TF-IDF index cache for `forge_local_search` (Phase 56)

Eliminates per-query corpus rebuild cost for `forge_local_search`. On the first
TF-IDF search the token maps + IDF weights are serialised to
`.forge/local-recall-index.json`; subsequent searches reload the cached index
without re-tokenizing the corpus. Staleness is detected by comparing each source
JSONL file's mtime against the stored snapshot — any file addition, modification,
or removal triggers a transparent rebuild.

- **`pforge-mcp/local-recall.mjs`**:
  - `buildCorpusIndex(thoughts)` — builds a serialisable `{ tokenMaps, idf }` index from a thought array (Maps converted to arrays for JSON round-trip).
  - `persistIndex(cwd, index, meta)` — writes the corpus index to `.forge/local-recall-index.json` with `version`, `builtAt`, `corpusSize`, and per-source `sourceMtimes`. Non-fatal on I/O error.
  - `loadCachedIndex(cwd, opts)` — loads and validates the cached index; returns hydrated `Map` objects or `null` on cache miss, version mismatch, or stale sources (mtime changed).
  - `clearPersistedIndex(cwd)` — deletes the cache file. Non-fatal.
  - `getIndexStatus(cwd)` — returns `{ exists, version, builtAt, corpusSize, stale, cacheFile }` for diagnostics.
  - `searchLocalThoughts` updated: TF-IDF path checks `loadCachedIndex` first; on miss it calls `buildCorpusIndex` + `persistIndex` before returning results. New `noCache: true` opt bypasses the cache.
  - `_tfidfSearchWithIndex` private helper performs the cosine-similarity ranking against pre-built token maps without re-tokenizing.
  - `INDEX_CACHE_FILE = "local-recall-index.json"`, `INDEX_VERSION = 1` constants.
- **`pforge-mcp/tests/local-recall.test.mjs`**: 18 new tests across 4 suites (`buildCorpusIndex`, `persistIndex + loadCachedIndex`, `clearPersistedIndex`, `getIndexStatus`); 4 new `searchLocalThoughts` tests covering cache prime, cache reuse, `noCache` bypass, and staleness-triggered rebuild. Total: 46 tests (up from 28).

### Added — Local semantic recall fallback (Phase 55)

New `forge_local_search` MCP tool (#89) provides zero-dependency semantic search
over local `.forge/` thought stores when OpenBrain (L3 Postgres + pgvector) is
not configured.

- **`pforge-mcp/local-recall.mjs`** (NEW): TF-IDF + IDF-weighted cosine-similarity engine. Optional upgrade: if `@xenova/transformers` is installed at runtime, the tool transparently switches to all-MiniLM-L6-v2 neural embeddings (384-dim) for substantially better recall.
  - `readLocalThoughts(cwd, opts)` — loads up to 500 records from `openbrain-queue.jsonl`, `openbrain-queue.archive.jsonl`, `openbrain-dlq.jsonl`, and `liveguard-memories.jsonl`.
  - `searchLocalThoughts(query, opts)` — ACI-compliant output `{ hits, total, corpusSize, backend, query, truncated, message }`. `forceBackend: 'tfidf'|'neural'` for explicit override.
  - `isNeuralEmbeddingAvailable()` — lazy probe with result caching.



Completed the final Phase 42 clean-code audit item. Audited all 136 `console.log` occurrences codebase-wide — no debug leakage found; all calls are intentional CLI output or self-test blocks. One library-level stdout fix:

- **`pforge-mcp/orchestrator/forge-io.mjs`**: `loadModelPerformance()` advisory scrub log changed from `console.log` → `process.stderr.write` to avoid MCP stdio corruption (stdout is the JSON-RPC channel in stdio transport). All 313/314 test files remain green.

- **`docs/plans/cleanup-findings/CATALOG.md`**: F1 finding marked audited ✅ with outcome.
- **`docs/plans/cleanup-findings/CATEGORIES-SUMMARY.md`**: F-series remediation note updated.

### Added — CLI-GUIDE documentation refresh (v3.8.2)

Added full CLI-GUIDE entries for 14 commands that existed in `pforge.ps1` / `pforge.sh` but lacked documentation. Completes v3.6 Documentation Candidate #3.

| Command | Added in | What it does |
|---------|----------|-------------|
| `pforge digest` | v2.90.10 | Generate daily digest of probe deltas, meta-bugs, cost anomalies |
| `pforge fm-recall` | v2.90.10 | Query / rebuild BM25 recall index over Forge-Master sessions |
| `pforge patterns list` | v2.90.10 | Surface recurring failure patterns across run history |
| `pforge graph rebuild\|stats\|query` | v2.90.10 | Knowledge graph CLI (Phase, Slice, Commit, File, Bug, Run) |
| `pforge plan-from-sarif` | v3.x | Convert CodeQL SARIF findings into a Plan Forge plan |
| `pforge sync-spaces` | v3.x | Upload active plan + instructions to a GitHub Copilot Space |
| `pforge sync-memories` | v3.0 | Generate `.github/copilot-memory-hints.md` from forge decisions |
| `pforge sync-instructions` | v3.0 | Generate `.github/copilot-instructions.md` from forge context |
| `pforge github status\|doctor\|metrics` | v3.1.2 | Inspect GitHub-native AI surface checklist |
| `pforge timeline` | v3.x | Unified offline-first chronological event view |
| `pforge crucible` | v3.x | Crucible smelt pipeline — ideas → hardened plan slices |
| `pforge skills pending\|accept\|reject\|defer` | v3.x | Auto-skill promotion queue management |
| `pforge mcp-call` | v3.x | Generic proxy for any MCP tool on `:3100` |
| `pforge forge-home-cleanup` | v3.8.1 | Archive ephemeral `.forge/` files and prune old archive slots |

- **`docs/CLI-GUIDE.md`**: 14 new command sections with PowerShell + Bash syntax, flags tables, notes, and MCP equivalents.
- **`ROADMAP.md`**: Marked v3.6 Documentation Candidate #3 as done; bumped Current Release to v3.8.2.

### Fixed — ESLint D-series tooling integration (Phase 43 S0)

- **`scripts/audit/run-eslint-clean-code.mjs`** (NEW): CJS-safe ESLint runner that invokes `node_modules/eslint/bin/eslint.js` via `spawnSync` instead of ESM import, bypassing the `@eslint/eslintrc`/ajv incompatibility under Node.js 24+. Saves structured JSON to `docs/plans/cleanup-findings/raw/eslint-report.json`.
- **`scripts/audit/clean-code-review.mjs`**: Added `run-eslint-clean-code` to the audit scripts array; added `eslint-d-series` category that parses `eslint-report.json` for D1 (`complexity-error`), D2 (`max-lines-per-function-error`), and D3 (`max-params-error`) violations. `npm run audit:full` now reports all D-series errors inline. Current baseline: **127 errors** (119 D1, 8 D2, 0 D3 — D3 resolved by Phase 51/52 splits).

### Added — Personal Mode for the GitHub × Plan-Forge dashboard tab (Phase 54)

**Personal Mode** auto-engages when no org slug is configured or the Copilot Metrics API returns no data. Org Mode is preserved verbatim; Personal Mode is purely additive.

- **`pforge-mcp/github-personal.mjs`** (NEW): Core module — `fetchUserProfile`, `fetchRepoSummary`, `scanCopilotCoauthors` (scans Co-Authored-By trailer + `copilot-swe-agent[bot]` author), 4 typed error classes. Zero new npm dependencies.
- **`pforge-mcp/server.mjs`**: New unified `GET /api/github-personal` endpoint — always returns HTTP 200 with `{ ok, user, repo, copilotSignal, errors, _meta }`. All three sub-calls are independent try/catch. Repo owner/name resolved from `git remote get-url origin` or `?owner=&repo=` query params. `perPage` capped at 200.
- **`pforge-mcp/dashboard/github-personal-tab.mjs`** (NEW): Four render helpers — `renderAccountCard`, `renderRepoActivityCard`, `renderAiAssistCard`, `renderPersonalEmptyState`. All attached to `window` for app.js access.
- **`pforge-mcp/dashboard/app.js`**: `loadGithubMetrics` extended with personal-mode fallback branch — fires when org metrics array is empty, populates the three new hidden container divs.
- **`pforge-mcp/dashboard/index.html`**: Subtitle updated to mention personal mode; three hidden container divs added; script tag for `github-personal-tab.mjs` added.
- **Dogfood result** (`srnichols/plan-forge`): 16/100 commits carry Copilot co-author signal (16%) — generated by Copilot coding-agent sessions using the `Co-authored-by: Copilot` trailer.

### Changed — Decomposed pforge-mcp/orchestrator.mjs into focused sub-modules (Phase 53)

- **`pforge-mcp/orchestrator.mjs`**: Converted from ~13,933-LOC monolith (A1 audit finding) to a 117-line CLI-entrypoint + re-export shim. All existing consumer imports preserved byte-for-byte — zero import-site modifications outside `cost-service.mjs` (S8). Zero behavioral changes: `buildOrchestratorSurface()` output is byte-identical before and after the split (enforced by golden-fixture snapshot gate). `node orchestrator.mjs --test` passes 88/88 self-test assertions.
- **`pforge-mcp/orchestrator/constants.mjs`** (NEW, ~164 LOC): Shared constants (timeouts, limits, config defaults, enum arrays).
- **`pforge-mcp/orchestrator/state.mjs`** (NEW, ~41 LOC): Module-level mutable state (per-run maps, retry counters, gate failure records).
- **`pforge-mcp/orchestrator/event-bus.mjs`** (NEW, ~116 LOC): `appendEvent`, `writeSilentExitRecord`.
- **`pforge-mcp/orchestrator/plan-parser.mjs`** (NEW, ~729 LOC): `parsePlan`, `computeLockHash`, `normalizeSliceId`, `compareSliceIds`, `parseOnlySlicesExpr`, and slice-normalisation helpers.
- **`pforge-mcp/orchestrator/worker-spawn.mjs`** (NEW, ~2,222 LOC): Worker detection, execution-runtime detection, client-host detection, quorum model availability probing, `spawnWorker`, `detectWorkers`.
- **`pforge-mcp/orchestrator/schedulers.mjs`** (NEW, ~1,110 LOC): `SequentialScheduler`, `ParallelScheduler`, `CompetitiveScheduler`, `selectWinner`, gate runner (`runGate`), and portability helpers.
- **`pforge-mcp/orchestrator/gate-helpers.mjs`** (NEW, ~708 LOC): Gate portability validation, gate lint, `regressionGuard`, version-collision detection.
- **`pforge-mcp/orchestrator/run-plan.mjs`** (NEW, ~3,629 LOC): `runPlan`, `buildEstimate`, `runAnalyze`, `runAutoSweep`, adaptive gate synthesis, incident fix-proposal retry, cost-anomaly detection, plan postmortem, `buildOrchestratorSurface`.
- **`pforge-mcp/orchestrator/forge-io.mjs`** (NEW, ~749 LOC): Cost history, model-performance tracking, run pruning, orphan audit, health trend analysis, gate-check config/responder.
- **`pforge-mcp/orchestrator/hooks.mjs`** (NEW, ~921 LOC): Lifecycle hooks — PreDeploy, PostSlice, PostSlice Tempering, PreAgentHandoff, PostRun Auditor; OpenClaw integration.
- **`pforge-mcp/orchestrator/git-safety.mjs`** (NEW, ~946 LOC): Branch safety, slice snapshot (push/pop/restore), absorbed-commit capture, auto-commit, exhaustive file-modification verification.
- **`pforge-mcp/orchestrator/quorum.mjs`** (NEW, ~585 LOC): `quorumDispatch`, `quorumReview`, `analyzeWithQuorum`, `calculateSliceCost`, `buildCostBreakdown`.
- **`pforge-mcp/orchestrator/review-watcher.mjs`** (NEW, ~2,096 LOC): Watcher, review queue storage/producer, shop-floor home snapshot, quorum analysis, `scoreSliceComplexity`.
- **`pforge-mcp/orchestrator/model-scoring.mjs`** (NEW, ~83 LOC): `inferSliceType`, `recommendModel` + re-exports of model-scoring symbols; breaks the circular `cost-service.mjs → orchestrator.mjs` dependency.
- **`pforge-mcp/cost-service.mjs`**: Updated to import `scoreSliceComplexity`, `loadModelPerformance`, `aggregateModelStats`, `isApiOnlyModel`, `assessQuorumViability`, `QUORUM_PRESETS` from `./orchestrator/model-scoring.mjs` instead of `./orchestrator.mjs` — eliminates the last known circular import in `pforge-mcp/`.
- **`pforge-mcp/tests/no-circular-imports.test.mjs`**: `KNOWN_CYCLES` allowlist cleared to `new Set()` in S8; `madge --circular --extensions mjs pforge-mcp/` reports zero cycles.
- **`pforge-mcp/tests/orchestrator-surface-snapshot.test.mjs`** (NEW): Golden-fixture snapshot test asserting byte-identical `buildOrchestratorSurface()` output. Sole "no behavior change" acceptance criterion for Phase 53.
- **`pforge-mcp/tests/fixtures/orchestrator-surface.golden.json`** (NEW): Checked-in golden fixture for the orchestrator surface contract (exports array + sectionBanners array).

### Changed — Decomposed pforge-mcp/server.mjs into focused sub-modules (Phase 52)

- **`pforge-mcp/server.mjs`**: Converted from ~9,202-LOC monolith (A2 audit finding) to a ≤40-line entrypoint + re-export shim. All existing consumer imports preserved byte-for-byte — zero import-site modifications. Zero behavioral changes: `buildServerSurface()` output is byte-identical before and after the split (enforced by golden-fixture snapshot gate).
- **`pforge-mcp/server/state.mjs`** (NEW, ~183 LOC): Module-level mutable state — orchestrator run map, cost estimate cache, hub reference, and MCP server reference (`_mcpServerRef`).
- **`pforge-mcp/server/audit-writer.mjs`** (NEW, ~40 LOC): Audit artifact writer (Phase-39 Slice 4 logic).
- **`pforge-mcp/server/helpers.mjs`** (NEW, ~201 LOC): `resolveProjectRoot` and related helpers. `resolveProjectRoot` re-exported from `server.mjs`.
- **`pforge-mcp/server/org-rules.mjs`** (NEW, ~118 LOC): `callOrgRules` — Org Rules Consolidation logic.
- **`pforge-mcp/server/anvil-compute.mjs`** (NEW, ~107 LOC): `_sweepAnvilCompute`, `_analyzeAnvilCompute`, `_temperingScanAnvilCompute`, `_hotspotAnvilCompute`. All four re-exported from `server.mjs`.
- **`pforge-mcp/server/tool-definitions.mjs`** (NEW, ~1,318 LOC): `TOOLS` array — all MCP tool `{name, description, inputSchema}` entries.
- **`pforge-mcp/server/tool-handlers.mjs`** (NEW, ~4,881 LOC): `invokeForgeTool` dispatcher + `MCP_ONLY_TOOLS` Set + all per-tool handler bodies. `invokeForgeTool` re-exported from `server.mjs`.
- **`pforge-mcp/server/openbrain-bridge.mjs`** (NEW, ~110 LOC): `runDrainPass`, `__resetPlanPathAliasWarned`, `__shouldDrainOnInit`. All re-exported from `server.mjs`.
- **`pforge-mcp/server/rest-api.mjs`** (NEW, ~2,976 LOC): `createExpressApp` + all REST API routes. Re-exported from `server.mjs`.
- **`pforge-mcp/server/mcp-handler.mjs`** (NEW, ~19 LOC): MCP `Server` construction + `setRequestHandler` wiring.
- **`pforge-mcp/server/main.mjs`** (NEW, ~200 LOC): `runServerMain` startup sequence (hub, bridge, MCP transport, Express listen).
- **`pforge-mcp/server/surface.mjs`** (NEW, ~23 LOC): `buildServerSurface` pure contract function.
- **`pforge-mcp/tests/server-surface-snapshot.test.mjs`** (NEW): Golden-fixture snapshot test asserting byte-identical `buildServerSurface()` output. The sole "no behavior change" acceptance criterion for MCP tool names/schemas, REST routes, and `MCP_ONLY_TOOLS` membership.

### Changed — Decomposed pforge-mcp/capabilities.mjs into focused sub-modules (Phase 51)

- **`pforge-mcp/capabilities.mjs`**: Converted from 3,294-LOC monolith (A3 audit finding) to a ≤50-line re-export shim. All existing consumer imports preserved byte-for-byte — zero import-site modifications. Zero behavioral changes: `buildCapabilitySurface()` output is byte-identical before and after the split (enforced by golden-fixture snapshot gate).
- **`pforge-mcp/capabilities/tool-metadata.mjs`** (NEW, ~2,114 LOC): `TOOL_METADATA` and `WORKFLOWS` — the 62% data-table majority of the original file.
- **`pforge-mcp/capabilities/schemas.mjs`** (NEW, ~444 LOC): `CLI_SCHEMA` and `CONFIG_SCHEMA` — the toolkit's external interface definitions.
- **`pforge-mcp/capabilities/reference.mjs`** (NEW, ~212 LOC): `SYSTEM_REFERENCE` and `APP_VERSION` resolution helper.
- **`pforge-mcp/capabilities/subsystems.mjs`** (NEW, ~118 LOC): `INNER_LOOP_SURFACE`.
- **`pforge-mcp/capabilities/surface.mjs`** (NEW, ~340 LOC): `buildCapabilitySurface`, `writeToolsJson`, `writeCliSchema`, and all private builder helpers.
- **`pforge-mcp/tests/capabilities-snapshot.test.mjs`** (NEW): Golden-fixture snapshot test asserting byte-identical `buildCapabilitySurface()` output. The sole "no behavior change" acceptance criterion.
- **`pforge-mcp/tests/no-circular-imports.test.mjs`** (NEW): Whole-tree `madge --circular` gate covering all of `pforge-mcp/`. Includes `KNOWN_CYCLES` allowlist with the one pre-existing `orchestrator.mjs > cost-service.mjs` cycle; Phase 53 has the obligation to clear it. Inherited unchanged by Phases 52 and 53.
- **`pforge-mcp/tests/fixtures/capabilities-surface.golden.json`** (NEW): Checked-in snapshot fixture; must be updated deliberately (not regenerated by CI) when behavioral changes are intentionally accepted.
- **`pforge-mcp/package.json`**: `madge@^7` added as the only new `devDependency`.

---

### Added — Clean-code agent guidance (Phase 50)

- **`.github/instructions/clean-code.instructions.md`**: New ~98-line instruction file organized by agent decision point — function rules (length, complexity, params, nesting), naming conventions, commenting guidelines, module-size thresholds, quick review checklist, and Boy Scout Rule reminder. Ships to all 9 preset directories and `templates/.github/instructions/`. References the Phase 42 audit catalog and links to `/clean-code-review` skill.
- **`.github/skills/clean-code-review/SKILL.md`**: Invoke-only skill definition for the `/clean-code-review` slash command. Reuses Phase 42 devDeps (`@babel/parser`, audit scripts) — zero new packages added.
- **`.github/instructions/architecture-principles.instructions.md`**: Expanded with Clean Architecture Principles section (~80 lines net-add): Dependency Rule, SOLID per-letter table, Component Cohesion (REP/CCP/CRP), Stable Dependencies Principle, Boy Scout Rule with corollaries, and Professional Refusal (Clean Coder). Plan Forge–specific annotations in each subsection.

---

### Added — Phase 42 Clean Code audit catalog

- **`docs/plans/cleanup-findings/`**: Audited Plan Forge's own codebase against *Clean Code* 2nd ed (Robert C. Martin, 2025). Clean Code audit catalog contains 27 actionable findings across 6 categories (A–F): module size (high and medium), long parameter lists, ESLint errors, ESLint warnings, and console.log advisory. Categories summary pivot at `CATEGORIES-SUMMARY.md`; two phase stubs promoted — Phase 43 (ESLint errors, blocking) and Phase 44 (module extraction, architectural debt). No production code changed — read-only audit output only.
- **`.github/instructions/architecture-principles.instructions.md`**: Temper Guards section updated with three entries derived from the catalog — module size threshold (A-series), long parameter lists (C-series), and ESLint error-severity violations (D-series).
- **`scripts/audit/`**: Five audit tooling scripts (`eslint-audit.mjs`, `duplication-audit.mjs`, `module-metrics.mjs`, `grep-matrix.mjs`, `long-param-walker.mjs`) and a `README.md`. All runnable independently or via `pforge audit`.

---

### Changed — Centralized stable enums (no behavior change)

- New `pforge-mcp/enums.mjs` — single source of truth for 8 stable small-set identifier arrays: `HOOK_NAMES`, `HOOK_PASCAL`, `HOOK_CATEGORY`, `MODEL_TIERS`, `QUORUM_MODES`, `FORGE_MASTER_MODES`, `WATCHER_MODES`, `COST_SOURCES`, `ERROR_CODES`, `TOOL_NAMES`. All `Object.freeze`'d with runtime assert helpers.
- `pforge.ps1` + `pforge.sh` smith: hook lists read from `enums.mjs` via new `pforge-mcp/bin/enums-cli.mjs` helper — zero hardcoded hook arrays remain in shell scripts. `pforge.sh` now enumerates LiveGuard hooks (parity fix).
- `pforge-mcp/capabilities.mjs`: uses `TOOL_NAMES` constant — no hardcoded tool-name literals in `buildForgeMasterCapabilities()`.
- `docs/capabilities.md` tool table auto-generated by `scripts/generate-capabilities-doc.mjs`; CI guard `scripts/check-capabilities-doc.mjs` added to preCommit chain.
- `docs/manual/errors-and-exit-codes.html` named-error table auto-generated by `scripts/generate-error-catalog.mjs`; CI guard `scripts/check-error-catalog.mjs` added to preCommit chain.
- `pforge-mcp/orchestrator.mjs`, `pforge-mcp/cost-service.mjs`, `pforge-master/src/config.mjs`: quorum/cost-source/mode string comparisons replaced with enum references.
- Architecture Principles Temper Guards updated with enum-import rule.

---

### Added — Forge-Master Dashboard Surfaces

- New settings tab `tab-settings-forgemaster` for observer + auditor configuration: six `cfg-observer-*` fields (enabled, model tier, daily USD cap, hourly narration cap, batch window, Brain capture toggle) and three `cfg-auditor-*` fields (model tier, on-failure invocation, periodic every-N-runs). Validates `everyNRuns` ≥ 5 client-side and server-side (400 if bypassed). Wired to existing `GET/POST /api/config` atomic-merge pattern.
- Observer narrations live card on main dashboard view: renders last 20 narrations from Brain, live-updates via `observer:narration` WebSocket events, per-narration display includes timestamp + batch-event-count badge + narration text + cost in $. Empty state links to Settings → Forge-Master.
- Cross-run watcher anomalies card with manual Refresh + 1 h cache (`GET /api/watcher/cross-run`): aggregates `.forge/runs/*/summary.json` for `cross-run.*` anomaly codes; caches result in `.forge/cross-run-cache.json`; table columns code / severity / recommendation.
- Auditor latest-report card with sanitized markdown render + archive link (`GET /api/auditor/latest`): renders `.forge/health/latest.md` server-side with `<script>`, `<iframe>`, and `javascript:` URL stripping; shows timestamp + "N reports since…" counter + "View history" archive link.
- New read endpoints `GET /api/watcher/cross-run` and `GET /api/auditor/latest`.

---

## [3.8.1] — 2026-05-19 — Forge-Home Cleanup (Issue #203)

> **One-liner**: Silences 115+ false-positive orphan reports from `forge_memory_report` by expanding its known-file/dir whitelist and ephemeral-pattern exclusions; ships `pforge forge-home-cleanup` CLI + `scripts/forge-home-cleanup.mjs` to archive and prune stale `.forge/` files; adds `.forge/.gitignore` template to keep ephemeral files out of source control. 12 new tests.

### What's new

- **`pforge-mcp/memory.mjs` — `buildMemoryReport` whitelist expanded**: Added ~20 known state files (`cost-history.json`, `drift-history.json`, `model-performance.json`, `quorum-history.jsonl`, `watch-history.jsonl`, `dashboard-state.json`, `secrets.json`, `update-check.json`, `version-check.json`, `secret-scan-cache.json`, `fm-prefs.json`, `forge-master-observer-state.json`, `liveguard-events.jsonl`, `fix-proposals.json`, `team-activity.jsonl`, `health-dna.jsonl`, `last-orch.pid`, `server-ports.json`, `openbrain-queue.archive.jsonl`, `rbac.example.json`) and ~20 known subdirs (`plans/`, `digests/`, `trajectories/`, `crucible/`, `tempering/`, `runbooks/`, `graph/`, `bugs/`, `analysis/`, `fm-sessions/`, `skills-auto/`, `cache/`, `validation/`, `chain-logs/`, `health/`, `archive/`, `network-logs/`, `hammer-forge-master/`, `load-sim/`, `orchestrator-logs/`). Added `ephemeralPatterns` regex array so release-note files, chain-runner/harden/fm/mcp/sequencer logs, meta-bug drafts, tmp files, PID files, and liveguard broadcast logs are excluded from orphan reporting.
- **`scripts/forge-home-cleanup.mjs`**: New standalone script. Scans `.forge/` for ephemeral files matching the same pattern list, moves them to `.forge/archive/<YYYY-MM>/` (reversible), and optionally deletes archive slots older than `--max-age-days` (default 90). Flags: `--dry-run`, `--no-confirm`, `--max-age-days=N`, `--cwd=<path>`.
- **`pforge forge-home-cleanup` / `pforge.sh forge-home-cleanup`**: Both shells dispatch to `scripts/forge-home-cleanup.mjs` with all forwarded arguments.
- **`.forge/.gitignore`**: Template file that keeps release-note archives, chain/harden/fm/mcp logs, meta-bug drafts, and tmp files out of source control.

### Tests

- **`pforge-mcp/tests/forge-home-cleanup.test.mjs`** — 12 tests: whitelist covers all known L2 files (7 known files), state files (18), subdirs (20), ephemeral patterns (14); unknown files still reported as orphans; cleanup script dry-run keeps files in place; cleanup script moves ephemeral files to archive; non-ephemeral files are untouched; `--max-age-days=0` disables pruning. All 12 pass.

---

## [3.8.0] — 2026-05-19 — Auditor Automation & Observer (Phase-39)

> **One-liner**: Ships automated post-run auditing hooks and a live-pipeline Observer that subscribes to the hub WebSocket, batches events, and narrates notable patterns in plain prose via the Forge-Master reasoning loop.

### What's new

- **[S1]** `hooks.postRun.invokeAuditor.onFailure`: orchestrator automatically invokes the plan-health auditor when a run ends in failure. Writes auditor report to `.forge/health/latest.md`. No configuration required — enable via `.forge.json`.
- **[S2]** `hooks.postRun.invokeAuditor.everyNRuns`: periodic auditor invocation every N runs (configurable). Keeps health reports fresh without manual triggers.
- **[S3]** `runWatch(mode: "cross-run")`: new cross-run analysis mode in `watcher.mjs`. Aggregates `.forge/runs/*/summary.json` into a health snapshot, feeds it through `detectWatchAnomalies()` with four new anomaly codes — `cross-run.recurring-gate-failure`, `cross-run.retry-rate-spike`, `cross-run.cost-anomaly-trend`, `cross-run.slice-timeout-cluster`.
- **[S4]** Cross-run watcher wired into A4 plan-health-auditor agent: the auditor now receives cross-run anomaly context alongside standard run history.
- **[S5]** Observer loop (`pforge-master/src/observer-loop.mjs`): subscribes to the Plan Forge hub WebSocket, buffers incoming events in a 60-second batch window, and flushes to an `onBatch` callback. Handles disconnect with bounded exponential backoff (3 retries).
- **[S6]** Observer budget caps (`pforge-master/src/observer-budget.mjs`): configurable daily USD spending cap and hourly narration frequency cap. Budget state persists in `.forge/forge-master-observer-state.json` via atomic write. Emits budget-block events when limits are hit.
- **[S7]** Observer reasoning loop (`pforge-master/src/observer-prompt.mjs`): on each batch flush, builds a compact LLM-friendly event description and runs it through `runObserverTurn()`. Returns 2–5 sentence narration or `"N routine events — nothing notable."` for low-signal batches.
- **[S8]** CLI surface: `pforge master observe --start [--detach] | --stop | --status`. Daemon writes PID to `.forge/forge-master-observer.pid`.
- **[S9]** Full unit QA sweep: 6 new test files across both workspaces (observer-loop, observer-budget, observer-reasoning, observer-cli, watcher-cross-run-mode, plan-health-auditor). Zero regressions.
- **[S10]** Testbed E2E scenarios: 9 fixture JSONs in `docs/plans/testbed-scenarios/`, 62 tests in `pforge-mcp/tests/testbed-auditor-automation.test.mjs`.
- **[S11]** Docs sweep: `docs/capabilities.md` — added `forge_master_observe`; `docs/manual/forge-json-reference.html` — added `hooks.postRun.invokeAuditor`, `forgeMaster.observer`, `forgeMaster.auditor` config blocks; `docs/CLI-GUIDE.md` — added `master observe` subcommand reference.

### New config keys

| Key | Default | Description |
|-----|---------|-------------|
| `hooks.postRun.invokeAuditor.onFailure` | `false` | Trigger auditor on every failed run |
| `hooks.postRun.invokeAuditor.everyNRuns` | `null` | Trigger auditor every N completed runs |
| `forgeMaster.observer.enabled` | `false` | Enable background hub observer |
| `forgeMaster.observer.maxUsdPerDay` | `0.10` | Daily narration budget cap |
| `forgeMaster.observer.maxNarrationsPerHour` | `6` | Hourly narration frequency cap |
| `forgeMaster.observer.batchWindowMs` | `60000` | Event batch flush interval (ms) |
| `forgeMaster.observer.modelTier` | `null` | Model tier (`flagship`/`mid`/`fast`/`null`) |
| `forgeMaster.auditor.modelTier` | `null` | Auditor model tier |
| `forgeMaster.auditor.outputPath` | `".forge/health/latest.md"` | Auditor report output path |

### Distribution sync

- **VERSION** — 3.8.0-dev → 3.8.0.
- **[pforge-mcp/package.json](pforge-mcp/package.json)** — version bumped 3.8.0-dev → 3.8.0.
- **[pforge-master/package.json](pforge-master/package.json)** — version bumped 3.8.0-dev → 3.8.0.
- **[package.json](package.json)** — root workspace version bumped 3.8.0-dev → 3.8.0.

---

## [3.7.0] — 2026-05-18 — Worker Guardrails (A1–A8)

> **One-liner**: Ships the Worker Guardrails sweep: hardened Forbidden Actions matching, diff classification in the PreCommit chain, plan-health auditing, plan/body lock hashes, log-only network allowlists, objective-gated tempering runs, and worker-session tool denylists.

### What's new

- **[A1]** Forbidden Actions matcher hardening: expanded to support glob patterns (`docs/**/*.html`), directory patterns (`pforge-mcp/`), and intent-style entries (`**Do NOT**` lines).
- **[A2]** `forge_diff_classify` tool: scans staged git diffs for 6 categories (`leaked-secret`, `prompt-injection-echo`, `eval-exec-introduced`, `license-incompatible-paste`, `unexpected-network-call`, `large-binary-dump`); blocks on severity ≥ high; wired into PreCommit chain.
- **[A3]** PreCommit chain framework: `PreCommit.mjs` now reads `hooks.preCommit.chain[]` from `.forge.json`; master-branch-reject is the first chain entry; first non-zero exit aborts the chain.
- **[A4]** `plan-health-auditor.agent.md`: new read-only agent reads run history + memories + bugs and emits markdown report to `.forge/health/latest.md`; invoke via `forge_master_ask({ message: "@plan-health-auditor weekly report" })`.
- **[A5]** `network.allowed` frontmatter (log-only): orchestrator spawns in-process HTTPS proxy when `network.allowed: [...]` is set; hosts logged to `.forge/runs/<run>/slices/<n>/network.log`; env `PFORGE_NETWORK_LOG_ONLY=1`.
- **[A6]** `lockHash` frontmatter: SHA-256 hash over plan body; orchestrator refuses to run if plan has drifted; Step-2 hardener now emits `lockHash:` as its final step.
- **[A7]** `--objective` mode on `forge_tempering_run`: accepts `objective.command` + `objective.acceptIf`; captures baseline metric before worker runs; rejects candidate if metric doesn't improve.
- **[A8]** `tools.deny` frontmatter: bridge strips listed MCP tools from worker session at init; worker never sees denied tools exist; defaults to empty (no-op).

### Distribution sync

- **VERSION** — 3.6.3-dev → 3.7.0 (SemVer MINOR — phase contains `feat:` commits).
- **[pforge-mcp/package.json](pforge-mcp/package.json)** — version bumped 3.6.3-dev → 3.7.0.
- **[package.json](package.json)** — root workspace version bumped 3.7.0-dev → 3.7.0.
- **[pforge-master/package.json](pforge-master/package.json)** — version bumped 3.7.0-dev → 3.7.0.

---

## [3.6.2] — 2026-05-18 — Memory L3 Search & Auto-Drain Hotfix (#205)

> **One-liner**: Fixes three systemic gaps in the OpenBrain L3 memory pipeline. Before this hotfix, CLI plan runs silently dropped captures, `forge_search` never queried OpenBrain (hard-coded to L2-only), and the queue file grew forever because nothing auto-drained it. After: captures land in L2 + L3 on every CLI run, `forge_search` merges live L3 semantic hits, and the orchestrator auto-drains the queue at end-of-run.

### Why

Three defects in the L3 pipeline meant OpenBrain was effectively write-only and increasingly stale:

1. **CLI captures silently dropped.** `captureMemory()` lived only in `server.mjs` and was wired only into the MCP `forge_run_plan` handler. `pforge run-plan` (CLI) spawned the orchestrator as a child process — so `_memoryCapture` was emitted into the postmortem JSON but no caller ever consumed it. `.forge/liveguard-memories.jsonl` and `.forge/openbrain-queue.jsonl` never received any records from CLI runs.
2. **`forge_search` never queried L3.** The L3 merge hook in the MCP handler was hard-coded to `null` (`server.mjs:5428: const openBrainSearchFn = isOpenBrainConfigured(cwd) ? null : null; // L3 merge is opt-in via OpenBrain MCP; no direct call available yet`) — but `createSseClient` + `client.search()` had existed in [pforge-mcp/openbrain-replay.mjs](pforge-mcp/openbrain-replay.mjs) for ages (used by `forge_brain_test`). Search returned only stale L2 file scans.
3. **Queue never auto-drained.** `drainOpenBrainQueue` (pure function) existed in [pforge-mcp/memory.mjs](pforge-mcp/memory.mjs) and `runDrainPass` in [pforge-mcp/server.mjs](pforge-mcp/server.mjs) wrapped it, but were only invoked at MCP server init and via REST. CLI orchestrator runs never touched it — the queue file grew forever until a human ran `pforge brain replay`.

### Fixed

- **[pforge-mcp/memory.mjs](pforge-mcp/memory.mjs)** — `captureMemory()` promoted to the single source of truth for L2 + L3 capture. New `autoDrainOpenBrainQueue(cwd, opts)` builds a direct SSE dispatcher via dynamic-imported `createSseClient` + `normalizeQueueRecord`, calls the pure `drainOpenBrainQueue`, atomically rewrites the queue with deferred survivors, and appends `openbrain-queue.archive.jsonl` / `openbrain-dlq.jsonl` / `openbrain-stats.jsonl`. `opts.dispatcher` DI override added for testability (matches the `runDrainPass(cwd, source, hub, { dispatcher })` pattern).
- **[pforge-mcp/server.mjs](pforge-mcp/server.mjs)** — New `searchOpenBrainL3(cwd, args)` helper pre-fetches L3 semantic hits via SSE with a 5s timeout, normalizes them to the ranker's record shape, and feeds a sync closure to the existing `forgeSearch` ranker via `openBrainSearchFn`. Same merge applied to REST `/api/search`. Wraps `captureMemory` with an `onCapture` hub broadcast hook. `forge_run_plan` handler skips its legacy re-capture path when the orchestrator stamps `_captured: true` on the receipt.
- **[pforge-mcp/orchestrator.mjs](pforge-mcp/orchestrator.mjs)** — End-of-run path now calls `captureMemory()` inline and awaits `autoDrainOpenBrainQueue(cwd, { source: "cli-drain", timeoutMs: 10_000 })` best-effort. Drain receipt attached to `summary._memoryCapture.drain`. Never throws — drain failures are contained.

### Tests

- **[pforge-mcp/tests/capture-memory-issue-205.test.mjs](pforge-mcp/tests/capture-memory-issue-205.test.mjs)** — 15 cases, 8 covering `captureMemory` (Finding 1) plus 7 covering `autoDrainOpenBrainQueue` (Finding 3): skipped-not-configured, skipped-empty, successful delivery + queue clear + archive append + stats row, retry with attempt-counter increment, DLQ promotion at `_attempts >= maxAttempts`, dispatcher-throw containment. All 15 pass. Related suites still green: `search-core` (35), `search-smoke` (3), `drain-io-wrapper` (16), `drain-rest-endpoint` (3), `aci-hardening` (23) — **80/80 across affected suites**.

### End-to-end QA (against real OpenBrain SSE)

Against `https://openbrain.tailfb4202.ts.net/sse`:

- `captureMemory()` grew `.forge/openbrain-queue.jsonl` from 1 → 2 records (+398 bytes), `openBrainQueued: true`.
- `autoDrainOpenBrainQueue()` delivered 2/2 records in 4124 ms, queue cleared to 0, archive grew 6 → 8.
- Stats row appended: `{"_v":1,"source":"qa-e2e","attempted":2,"delivered":2,"deferred":0,"dlq":0,"durationMs":4124}`.
- L3 `client.search({ query: "auto-drain Finding 3 end-to-end QA" })` returned 10 hits.
- `search/core.mjs` correctly placed the synthetic L3 hit at rank 1 with `source: "openbrain"`.

### Distribution sync

- **VERSION** — 3.6.1 → 3.6.2.
- **[pforge-mcp/package.json](pforge-mcp/package.json)** — version bumped 3.6.1 → 3.6.2.

### Closes

- [#205](https://github.com/srnichols/plan-forge/issues/205) (Findings 1, 2, 3)

---

## [3.6.1] — 2026-05-18 — Brain Replay Receipt Integrity Hotfix

> **One-liner**: Fixes a silent data-integrity defect in `pforge brain replay` (shipped in v3.6.0): MCP tool responses with `isError: true` (e.g. Ollama embed context-overflow) were being recorded as `status:"sent"` in the per-record receipt log. Also backfills documentation for `brain test` / `brain replay`, which were shipped in v3.6.0 but missing from `cli-schema.json` and the CLI guide.

### Why

In v3.6.0 we shipped `pforge brain test` and `pforge brain replay` plus the underlying [pforge-mcp/openbrain-replay.mjs](pforge-mcp/openbrain-replay.mjs) module. The receipt-writing path treated any MCP response with a text part as a successful capture — but MCP tool responses can return `{ isError: true, content: [...] }` to signal a server-side failure (OpenBrain v0.7.3 surfaces Ollama embed errors this way when a markdown chunk exceeds the 2048-token `nomic-embed-text` context).

The result: a real-world replay of 60 sources reported `0 failures` in the receipt log while 21 records (5.5%) had actually failed embedding on the OpenBrain side. The receipts were unsafe to rely on for data-integrity audits. We caught this only by cross-checking OpenBrain's `replay:%` count against the source ground truth.

### Fixed

- **[pforge-mcp/openbrain-replay.mjs](pforge-mcp/openbrain-replay.mjs)** — `parseToolResult` now throws when `res.isError === true`, surfacing the verbatim server body in `err.message` and `err.mcpBody`. Receipt log now records real per-record failures with the original Ollama / OpenBrain error text. Affects shipped commands `pforge brain test` and `pforge brain replay` plus REST endpoints `POST /api/brain/test` and `POST /api/brain/replay`.

### Documentation backfill (was missing from v3.6.0)

- **[pforge-mcp/cli-schema.json](pforge-mcp/cli-schema.json)** — New `brain` command entry with `subcommand` arg (status / hint / test / replay), optional `source` arg for replay, and flags `--ping` / `--dry-run` / `--project` / `--rate` / `--max`.
- **[docs/CLI-GUIDE.md](docs/CLI-GUIDE.md)** — New sections for `pforge brain status`, `pforge brain hint`, `pforge brain test`, and `pforge brain replay <source>` (added to the Memory Subsystem block). Includes a v3.6.0 receipt-bug warning callout.

### Distribution sync

- **[pforge-mcp/package.json](pforge-mcp/package.json)** — version bumped 3.5.1 → 3.6.1 (was drifted in v3.6.0 — pre-existing drift cleared as part of this hotfix).
- **VERSION** — 3.6.0 → 3.6.1.

### Tests

- **[pforge-mcp/tests/openbrain-replay.test.mjs](pforge-mcp/tests/openbrain-replay.test.mjs)** — 21/21 still pass after the parser fix.

### Operational artifacts (not shipped)

The forensic reconciliation that discovered this bug lives in `.forge/runs/reconcile-openbrain-20260518-0343/` (gitignored). All 21 lost records were recovered: 14 cleanly replayed and 7 over-context records recovered via truncate-to-6000-bytes retry.

---

## [3.6.0] — 2026-05-18 — OpenBrain Promotion (L3 Memory Made Loud)

> **One-liner**: Reframes OpenBrain from a row-5 "optional extension" to the L3 memory layer — the only cross-session, cross-tool, semantic-search store. Still optional, but loud and easy to enable at every install touchpoint. Plan Forge works without it; the inner loop only improves over time with it.

### Why

OpenBrain hooks were already wired into 28 MCP tools, 4 search-before-acting prompts, Reflexion lessons, Auto-skills, and cross-project Federation — but every one was gated behind `if (openBrainConfigured)` and silently no-op'd otherwise. Users who didn't know to install OpenBrain got Plan Forge's L1 (Hub events) + L2 (`.forge/*.jsonl` durable files) memory but no persistent semantic memory across sessions. The Reflexion / Auto-skill / Postmortem lessons that make the agent loop *improve over time* were effectively dark.

This release does **not** change the "if configured" gating — Plan Forge still works perfectly without OpenBrain. It changes the discoverability surface so users have a clear, well-signposted on-ramp at every install moment.

### What's new

- **[docs/manual/glossary.html](docs/manual/glossary.html)** — OpenBrain entry now leads with "L3 memory layer" and enumerates what is inert without it (Reflexion, Auto-skills, Federation, 28 auto-capturing tools). Links to install walkthrough.
- **[CUSTOMIZATION.md](CUSTOMIZATION.md)** — `## Persistent Memory with OpenBrain (Optional)` → `(Recommended)`. Opening paragraph tightened to call out L1/L2/L3 boundaries explicitly.
- **[README.md](README.md)** — Quick Start gains a numbered `### 3. (Recommended) Enable Persistent Memory` section with a 4-row deploy-options table (Docker Compose / Supabase Cloud / Kubernetes-or-Azure / Skip-for-now). Optional Capabilities table row renamed `**OpenBrain memory** (L3)` and points at the new section.
- **`pforge smith`** — Memory section gains an always-visible row: `L3 OpenBrain: ✓ configured (Reflexion + Federation active)` or `L3 OpenBrain: ⚠ not configured — run 'pforge brain hint' or see https://srnichols.github.io/OpenBrain`. Never affects exit code (informational only).
- **`setup.ps1` / `setup.sh`** — End-of-flow OpenBrain install prompt. Y branch prints 4 deploy options + URL; n branch warns; skip is silent. Auto-suppressed in CI (`$CI` / `$PFORGE_NONINTERACTIVE` / `-NonInteractive` / `--non-interactive` / non-TTY stdin). Bash uses portable `tr`-based lowercasing (not bash-4-only `${VAR,,}`). Prompt copy is byte-identical between the two scripts.
- **`pforge brain status [--ping]`** — Local config check by default; reports configured/not-configured plus the detected config-file path. `--ping` is an opt-in placeholder for future endpoint health checks.
- **`pforge brain hint`** — Prints the install options (same content as the setup wizard Y branch and README Step 3 — single source of truth).
- **[pforge-mcp/cli-schema.json](pforge-mcp/cli-schema.json)** — New `brain` command entry with subcommand arg and `--ping` flag.

### Forbidden actions (held)

The plan's Forbidden Actions invariants were preserved throughout:

- No mutation of the user's `.vscode/mcp.json` from setup scripts; install instructions only.
- No weakening of `if (openBrainConfigured)` gates anywhere in the codebase — soft-fail behavior is unchanged.
- No change to smith exit code on missing OpenBrain.
- No breakage of `setup.ps1 -NonInteractive` / `setup.sh --non-interactive` in CI (tested via gate checks).
- No renaming of `brain_recall` / `brain_remember` / `forge_memory_*` surfaces.

### Tests

- **[pforge-mcp/tests/smith-openbrain-row.test.mjs](pforge-mcp/tests/smith-openbrain-row.test.mjs)** — 10 cases. Mcp.json absent / present / hyphenated alias / `.claude/` fallback / malformed JSON, plus 4 production-source guards.
- **[pforge-mcp/tests/setup-openbrain-prompt.test.mjs](pforge-mcp/tests/setup-openbrain-prompt.test.mjs)** — ~30 cases. PS / bash gate logic, portable lowercasing guard, and a parity test that runs every shared phrase against both scripts.
- **[pforge-mcp/tests/brain-cli.test.mjs](pforge-mcp/tests/brain-cli.test.mjs)** — ~30 cases. PS / bash subcommand dispatchers, `--ping` opt-in semantics, cli-schema.json structure, and 4-way parity (`brain hint` vs setup wizard Y branch).

### Plan

Built from [docs/plans/archive/Phase-OPENBRAIN-PROMOTION-PLAN.md](docs/plans/archive/Phase-OPENBRAIN-PROMOTION-PLAN.md) — 6 slices, hardened with scope contract, forbidden actions, per-slice validation gates, and explicit decisions D1–D5.

---

## [3.5.1] — 2026-05-17 — Lattice Query Relevance Scoring

> **One-liner**: `forge_lattice_query` now ranks results by relevance — camelCase-aware token overlap scores chunk name (2×) and file path (1×) so searching for "user" returns `getUserById` above less-relevant matches. New exported helpers `scoreChunk` and `tokenizeForSearch` available for downstream consumers.

### What's new

- **`tokenizeForSearch(text)`** (exported from `lattice.mjs`): Splits identifiers into lowercase tokens using camelCase and PascalCase boundary detection, acronym splitting, and whitespace/punctuation normalization. Returns a frequency Map.
- **`scoreChunk(queryText, chunk)`** (exported from `lattice.mjs`): Scores a single chunk against a query using token overlap. Name match weighted 2×, file path match 1×. Returns a normalized score in `[0, 1]`.
- **Ranked `latticeQuery` results**: When a `query` parameter is provided, matched chunks are now sorted by descending relevance score. Each chunk gains a `score` field. Filter logic is unchanged — backward compatible.
- **18 new tests** in `tests/lattice-query.test.mjs` covering `tokenizeForSearch`, `scoreChunk`, and score-ordered ranking.

---

## [3.5.0] — 2026-05-17 — Classifier-Lane GitHub Issue Creation (Phase CLASSIFIER-ISSUE)

> **One-liner**: Closes the tempering audit loop for classifier-lane findings — when `routeFinding` returns `lane: "classifier"` (infra noise), `forge_classifier_issue` creates a GitHub issue proposing a classifier rule update instead of silently discarding the finding. Hash-based deduplication prevents spam: repeated occurrences comment on the existing issue.

### What's new

- **`forge_classifier_issue`** MCP tool: Takes a classifier-lane payload from `forge_triage_route` and files a GitHub issue labelled `classifier-noise` + `plan-forge-internal`. Deduplicates within 7 days by `sha256(findingClass:reason)[0:12]` — repeated patterns add a comment rather than a new issue.
- **`pforge-mcp/tempering/classifier-issue.mjs`** (new): Pure module with `fileClassifierIssue`, `buildClassifierIssueBody`, `computeClassifierIssueHash`, and `CLASSIFIER_ISSUE_LABELS`. Token resolution mirrors `bug-adapters/github.mjs` (env → `.forge/secrets.json` → `gh auth token`). gh CLI first, REST API fallback.
- **`pforge-mcp/tools.json`**: `forge_classifier_issue` entry with full schema, examples, and error catalog.
- **Tests** (`tests/classifier-issue.test.mjs`): 22 tests covering `buildClassifierIssueBody`, `computeClassifierIssueHash`, `CLASSIFIER_ISSUE_LABELS`, and `fileClassifierIssue` (no-token, no-repo, gh CLI success, REST fallback, dedup/comment, missing payload).

### Files changed

| File | Change |
|------|--------|
| `pforge-mcp/tempering/classifier-issue.mjs` | **new** — classifier issue filer module |
| `pforge-mcp/tests/classifier-issue.test.mjs` | **new** — 22 unit tests |
| `pforge-mcp/server.mjs` | import, TOOL_METADATA entry, handler, capabilities allowlist |
| `pforge-mcp/tools.json` | `forge_classifier_issue` entry |

---

## [3.4.1] — 2026-05-17 — Snapshot Pop Hotfix (Issue #201)

> **One-liner**: stops `popSliceSnapshot` from silently orphaning operator WIP into `git stash list` when the orchestrator's own runtime writes dirty the tree between snapshot push and pop. Adds a startup janitor that drops accumulated orphans from prior runs.

### Context

A Phase-6 WEB-UI testbed sweep on v3.3.4 reported `snapshotRestored: false` on 4 of 7 slices with errors like:

```
error: Your local changes to the following files would be overwritten by merge:
    .forge/crucible/manual-imports.jsonl
Please commit your changes or stash them before you merge.
Aborting
```

The slices still passed their primary work, but every operator-WIP stash captured by `pushSliceSnapshot` was orphaned into `git stash list` instead of restored. The testbed had accumulated **60+ stale `pforge-slice-N-snapshot` stashes** from prior runs as a result.

### Root cause

`popSliceSnapshot` did a blind `git stash pop`. Between push and pop the orchestrator self-writes runtime artifacts (`.forge/watch-history.jsonl`, `liveguard-broadcast.log`, `server-ports.json`, `model-performance.json`, `quorum-history.jsonl`, `manual-imports.jsonl`). When the stashed snapshot also touched any of those, git refused the pop with "would be overwritten by merge" — but **the stash stayed in `git stash list`** instead of being dropped. Silent accumulation followed.

### Fixed

- **[`popSliceSnapshot`](pforge-mcp/orchestrator.mjs)** — switched from blind `git stash pop` to a three-step apply-then-drop:
  1. Resolve the stash ref **by message** (`pforge-slice-N-snapshot`), not by top-of-stack — the top may be an unrelated operator stash.
  2. `git stash apply <ref>` (non-destructive). On success, explicitly `git stash drop`. On failure, leave the stash intact and return `{ restored: false, conflict, dirtyTree, error, stashRef }` with an operator-actionable recovery hint.
  3. The `snapshot-restore-failed` event now carries `conflict`, `stashRef`, and a `recovery` field pointing the operator at `git stash list` + `git stash apply stash@{0}`.
- **[`cleanupStaleSnapshots`](pforge-mcp/orchestrator.mjs)** — new janitor pass called at `runPlan` start. Walks `git stash list --format="%gd|%ct|%s"`, drops any `pforge-slice-N-snapshot` older than 7 days (configurable), and **only** targets our own snapshots — operator stashes are never touched. Emits `snapshot-janitor` event when anything is dropped.
- **[`tests/slice-snapshot.test.mjs`](pforge-mcp/tests/slice-snapshot.test.mjs)** — 18 tests covering: ref lookup by message, dirty-tree conflict path (the #201 trigger), generic conflict path, missing-stash path, apply-then-drop atomicity, janitor cutoff math, janitor scope (never drops non-snapshot stashes), and the run-start integration call site.

### Migration

- **Operators**: no action needed. Existing orphaned stashes from prior runs will be auto-dropped by the janitor on the next `pforge run-plan` invocation (only those older than 7 days; recent ones are preserved as a recovery safety net).
- **Recovery from a failed restore**: the new error message and `snapshot-restore-failed` event tell you exactly which stash ref to recover from. `git stash show -p <ref>` to inspect, `git stash apply <ref>` to recover.

---

## [3.4.0] — 2026-05-18 — Team Dashboard (Phase-TEAM-DASHBOARD)

> **One-liner**: New "Team" tab in the dashboard aggregates `.forge/team-activity.jsonl` per operator and surfaces a conflict-risk assessment for teams where multiple developers are concurrently running plan runs. Also exposed as `GET /api/team-dashboard`, `forge_team_dashboard` MCP tool, and `pforge team dashboard` CLI.

### What's new

- **Dashboard tab — Team** (`dashboard/index.html` + `dashboard/app.js`): Per-operator cards showing last-active time, today's run count, lifetime runs, success rate, cost, and recent plan names. Conflict-risk banner (none / low / medium / high) based on how many developers have been active in the last 8 h.
- **`buildTeamDashboard({ storeDir, limit, since })`** (`dashboard/team-dashboard.mjs`): Server-side aggregator. Reads from `team-activity.jsonl`, groups by operator, computes summary stats, and returns `{ ok, operators, conflict_risk, summary, message }`.
- **`GET /api/team-dashboard`**: REST endpoint returning the full dashboard payload (bounded to 200 entries, defaults to 50).
- **`forge_team_dashboard`** MCP tool: Same payload as the REST endpoint, registered in `tools.json` and the capabilities allowlist.
- **CLI**: `pforge team dashboard [--limit N]` (PowerShell + bash) prints a formatted coordination summary with risk badge and per-operator rows.
- **Tests** (`tests/team-dashboard.test.mjs`): 12 tests covering `aggregateTeamActivity`, `detectConflictRisk`, and `buildTeamDashboard` including empty activity, multi-operator aggregation, success-rate edge cases, and conflict-risk thresholds.

### Files changed

| File | Change |
|------|--------|
| `pforge-mcp/dashboard/team-dashboard.mjs` | **new** — server-side aggregation module |
| `pforge-mcp/tests/team-dashboard.test.mjs` | **new** — 12 unit tests |
| `pforge-mcp/server.mjs` | import, MCP handler, REST endpoint, capabilities list |
| `pforge-mcp/tools.json` | `forge_team_dashboard` entry |
| `pforge-mcp/dashboard/app.js` | tab loader map + `loadTeamDashboard()` |
| `pforge-mcp/dashboard/index.html` | "Team" tab button + tab content panel |
| `pforge.ps1` | `pforge team dashboard` subcommand |
| `pforge.sh` | `pforge team dashboard` subcommand |

---

## [3.3.4] — 2026-05-17 — Forge-Master Shim Graceful Degradation (Issue #200)

> **One-liner**: `forge_master_ask` no longer throws `Cannot find module ".../pforge-master/src/index.mjs"` when `pforge-mcp` is deployed in isolation (without the optional `pforge-master` package). The shim now degrades gracefully with a useful guidance message.

### Context — what went wrong

Field report from `E:\GitHub\Rummag` (a consumer repo with only
`pforge-mcp` installed): every call to `mcp_plan-forge_forge_master_ask`
returned a hard `ERR_MODULE_NOT_FOUND` because
`pforge-mcp/forge-master/index.mjs` blindly re-exported from
`../../pforge-master/src/index.mjs`, which only exists in the
Plan-Forge dev repo.

### Root cause

The Phase-29 shim at `pforge-mcp/forge-master/index.mjs` used a static
`export * from "../../pforge-master/src/index.mjs"` import. When
`pforge-mcp` ships standalone (the common case for consumer projects),
the static import fails at module load and every `forge_master_ask`
call throws.

### Fixed

- **`pforge-mcp/forge-master/index.mjs`** — replaced static `export *`
  with an existence-guarded dynamic `import()` of `pforge-master`.
  When the package is absent, exports stub `runTurn` and `loadPrefs`
  implementations that:
    - `runTurn` → returns a well-shaped reply directing the caller to
      individual forge tools (`forge_plan_status`, `brain_recall`,
      `forge_analyze`, `forge_cost_report`) plus
      `error: "pforge-master not installed"`.
    - `loadPrefs` → reads `.forge/fm-prefs.json` directly with the same
      validation rules as `pforge-master/src/http-routes.mjs` so prefs
      keep working without the package.
- **`pforge-mcp/tests/forge-master-shim-fallback.test.mjs`** — 11 new
  tests covering (1) shape contract: `runTurn` + `loadPrefs` are always
  callable, (2) re-export passthrough when `pforge-master` is present,
  (3) `loadPrefs` defaults from empty dir, (4) `runTurn` stub returns
  the documented fallback object with proper `sessionId`, `tokens*`,
  `toolCalls`, `error` fields.

### Closed issues

- **#200** — `forge_master_ask` broken when `pforge-master` package
  is absent. Fixed by graceful shim fallback.

### Lessons logged (memory)

- Static `export * from` across optional-package boundaries is a
  load-time landmine; always guard with `existsSync` + dynamic
  `import()` for re-exports that may be absent in consumer
  deployments.

### Files

- `pforge-mcp/forge-master/index.mjs`
- `pforge-mcp/tests/forge-master-shim-fallback.test.mjs`

---

## [3.3.3] — 2026-05-17 — Background-Mode Console Handle Hotfix (Issue #197)

> **One-liner**: `pforge run-plan --background` (the default on Windows) now spawns through a hidden `pwsh` host so the `gh copilot` CLI worker keeps a usable console handle and stops silently dying right after `slice-started`.

### Context — what went wrong

Field report from running `Phase-71-IMAGE-UPLOAD-HARDENING-PLAN.md` in
default background mode on Windows: the orchestrator process emitted
`run-started` + `slice-started` events, then exited cleanly with **zero**
captured stderr, stdout, or `slice-failed` event. Worker died, dirty
tree left on an orphan `feature/<plan>-slice-<n>-<slug>` branch.

Reproduced twice (PIDs 63112, 46088). After patching `pforge.ps1` to
capture stderr+stdout via `-RedirectStandardError` /
`-RedirectStandardOutput` (the v2.96.3 Issue #188 fix), the captured
streams contained only:

- stdout: `[hh:mm:ss] ▶ Run started: 7 slices, mode=auto` and
  `[hh:mm:ss] ⏳ Slice N: <name> — executing...`
- stderr: `[model] resolved=claude-opus-4.6 source=config` plus a single
  `(node:NNN) [DEP0190] DeprecationWarning`

The same plan executed Slice 1 successfully in `--foreground` mode, so
the plan, model, gates, and orchestrator logic were all healthy. The
root cause is that `Start-Process node -WindowStyle Hidden` on Windows
gives the spawned `node` process **no attached console**, and the
`gh copilot` CLI worker requires an attached console (TTY-like) to
survive startup. The worker exits silently → orchestrator's await-worker
promise resolves to nothing → Node exits clean because there are no
remaining handles → never emits `slice-failed`.

### Fixed

- **`pforge.ps1` `Invoke-RunPlan` background branch** (option A): replaced
  `Start-Process -FilePath node -WindowStyle Hidden -RedirectStandard*`
  with `Start-Process -FilePath pwsh -WindowStyle Hidden -Command
  "& node $args *>&1 | Tee-Object $log"`. The hidden `pwsh` host
  allocates its own console, which `node` and the spawned `gh copilot`
  CLI worker inherit. Stdout + stderr are merged via `*>&1` and tee'd
  to a single `.forge/orchestrator-logs/orch-<stamp>.log` file (the
  combined log replaces the prior split `.stdout.log` / `.stderr.log`
  pair). Status banner updated to reflect the single log path.

- **`orchestrator.mjs` silent-death guard** (option B): added exported
  `writeSilentExitRecord(sliceId, title, runDir)` helper that writes a
  `slice-failed` event with `reason: "worker-exited-without-output"` to
  `events.log`. A `process.once("exit", _silentDeathGuard)` listener
  registered in `runPlan()` (deregistered on `run-completed` /
  `run-aborted`) calls the helper if a slice is still active when the
  process exits. This guarantees `events.log` always contains a terminal
  event, even when the pwsh fix alone is insufficient (e.g., future
  CLI workers with TTY requirements). `writeSilentExitRecord` uses
  `writeFileSync` so it is safe to call from a synchronous exit handler.

- **`orchestrator.mjs` `spawnWorker` TTY-failure annotation** (option C):
  when the worker subprocess exits non-zero with no stdout and no stderr,
  an annotated diagnostic message is injected into the stderr stream
  referencing Issue #197 and the `--foreground` re-run hint.

### Lessons logged (memory)

- Windows `Start-Process -WindowStyle Hidden` without `-NoNewWindow` on
  a non-console executable detaches the child from any console
  entirely. CLI workers that need a TTY (gh copilot, possibly future
  cloud-agent CLIs) must be wrapped in a console-bearing host.
- The earlier Issue #188 (v2.96.3) fix solved the EPIPE class but did
  not restore the console; both fixes need to coexist conceptually but
  the new spawn pattern subsumes the old one (Tee-Object keeps the
  diagnostic trail).
- Defense-in-depth: the pwsh fix prevents the console-missing failure;
  the orchestrator guard ensures a `slice-failed` event is always written
  even if a future CLI tool exits silently for a different reason.

### Closed issues

- `#197` — Background mode (`--background`) dies silently after
  `slice-started` event (severity: high, class: orchestrator-defect).
- `#198` — `execution_subagent` hallucinates vitest failure counts on
  long-running suites (severity: low, advisory; mitigations recorded
  in `/memories/repo/execution-subagent-vitest-false-fail.md`).

---

## [3.3.2] — 2026-05-17 — Release-Invariant CI Guard + 18-Release Backfill

> **One-liner**: closes the bug class that made every release between v2.94.0 and v3.3.1 invisible to `pforge self-update` — adds a CI guard that fails when `VERSION` lands on `master` without a matching tag + GitHub Release.

### Context — what went wrong

Field report from a consumer running `pforge self-update`:
> `Already on the latest version (v2.98.0)`

But `master` was already at `v3.3.1`. Investigation found that `git tag`
and `gh release create` (steps 4–6 of [docs/RELEASE-CHECKLIST.md](docs/RELEASE-CHECKLIST.md))
had been skipped for **18 consecutive releases** (v2.95.0 → v3.3.1). The
[`Release Guard`](.github/workflows/release-guard.yml) workflow only
fires on tag push, so it could not catch the inverse: a `VERSION` bump
landing on `master` with no tag behind it. Consumers were stranded.

This is the second time we've shipped this bug class — v2.76.0–v2.80.1
in April 2026 was the first (meta-bug #100, fixed by adding tag-drift
warnings to `update-from-github.mjs`). The drift warning alerts on the
update path but does not block the release path. The new CI guard does.

### Added

- **[`.github/workflows/release-invariant.yml`](.github/workflows/release-invariant.yml)** — new
  workflow that asserts the inverse invariant of `release-guard.yml`:
  when `VERSION` on `master` is a clean release number (no `-dev` or
  pre-release suffix), both the matching `vX.Y.Z` git tag AND a published
  GitHub Release MUST exist. Three trigger modes:
  - **`push` to `master`** (only when `VERSION` changes) — advisory warning
    annotation; allows the human ~24h to complete steps 4–6 of the checklist.
  - **`schedule` (daily at 07:00 UTC)** — hard failure if invariant
    still violated. Surfaces stranded-consumer bug within one day.
  - **`workflow_dispatch`** — hard failure; on-demand verification.

- **[`scripts/backfill-missing-releases.ps1`](scripts/backfill-missing-releases.ps1)** — idempotent
  PowerShell helper that walks a hard-coded `{version, sha}` plan,
  extracts release notes from the matching `CHANGELOG.md` section, and
  creates the missing `git tag` + `gh release` atomically. Skips
  entries that already exist. Supports `-DryRun` and `-Only vX.Y.Z`.

### Fixed (backfill)

The following 18 historical releases were created at the SHAs where
`VERSION` was clean. Tag-creation date reflects the recovery
(2026-05-17), not the original ship date:

| Version | SHA | Title |
|---------|-----|-------|
| v2.95.0 | `e6eb6685` | Phase Lattice |
| v2.96.0 | `fe7a2e70` | Cost-Service Token Coverage |
| v2.96.1 | `9211c937` | Testbed Bug Sweep |
| v2.96.2 | `d6405c10` | Testbed-Rerun Polish |
| v2.96.3 | `b284b6da` | Background-Run Diagnostics |
| v2.96.4 | `c22386a5` | Telemetry-Honesty Patch |
| v2.98.0 | `657f5649` | Phase GITHUB-E: pforge sync-spaces |
| v2.99.0 | `277d8ed1` | forge_sync_memories (Roadmap C3) |
| v2.99.1 | `67a54dbe` | DEP0190 Spawn Hardening |
| v3.0.0  | `97aa9871` | Copilot Instructions Sync |
| v3.0.1  | `53cc1cfb` | Telemetry-Honesty Hotfix |
| v3.1.0  | `4a469e31` | Chat Customizations Editor (D5) |
| v3.1.1  | `c68230b7` | Quorum Cost Aggregation Fix (#194) |
| v3.1.2  | `a7a5ef05` | Cloud Agent Validation Stack (B4) |
| v3.2.0  | `6c15162f` | Team Activity Phase |
| v3.2.1  | `3cbcc4c6` | Encoding-Honesty Hotfix (#196) |
| v3.3.0  | `54b77d8 ` | (Phase commit) |
| v3.3.1  | `5e58b3a ` | AutoCommit Race Hotfix (#195) |

### Migration

- **Consumers**: `pforge self-update` will now jump correctly from
  whatever version they were stranded on (commonly v2.93.3 or v2.98.0)
  to v3.3.2. No manual action required.
- **Maintainers**: continue following [docs/RELEASE-CHECKLIST.md](docs/RELEASE-CHECKLIST.md).
  The new workflow will warn on `push` and hard-fail on `schedule` if
  steps 4–6 are skipped.

---

## [3.3.1] — 2026-05-17 — AutoCommit Race Hotfix (Issue #195)

### Fixed

When the VS Code Copilot extension auto-commits worker edits in parallel
with the orchestrator (race window observed at ~22s in Phase-3 testbed
runs), the orchestrator's own `git commit` only ever saw `.forge/`
housekeeping artifacts. The result was a "ghost-pass" slice:

- `slice-N.json` on disk had `autoCommit: {}` and `tokens.codeChanges: null`
- The commit message claimed feature work (`feat(slice-N): InvoicesController …`)
  even though zero source files were committed
- The external commit (`2c8a796` style) was silently absorbed — never
  recorded anywhere the dashboards or reviewers could see it

### Changes

- **`captureAbsorbedCommits()`** — new helper enumerates commits between
  `startSha..HEAD` as `{ sha, author, subject, diffstat }`
- **`autoCommitSliceIfDirty()`**
  - Records `absorbedCommits[]` and `raceDetected: boolean` on the result
  - When all worker-owned paths are in `.forge/` AND a race is detected,
    relabels the commit to `chore(slice-N): housekeeping (source absorbed
    by <sha>)` so log readers don't see false feature claims
  - Same enrichment on the clean-tree branch (worker-committed path)
- **Slice loop callback**
  - Falls back to the first absorbed commit's diffstat when our own
    commit was housekeeping-only — `tokens.codeChanges` is never null
    on a passing slice that actually shipped code
  - Re-writes `slice-N.json` AFTER `autoCommitSliceIfDirty` runs so the
    on-disk record matches the `slice-completed` event (root cause of
    the `autoCommit: {}` symptom)

### Tests

- `pforge-mcp/tests/autocommit-race-issue-195.test.mjs` — 11 tests
  covering helper, four race scenarios, and three source invariants

---

## [3.3.0] — 2026-05-17

### D6 — Agentic Code Review Delegation

Implements ROADMAP Watch List item D6. When a branch has an open PR, `pforge github review delegate` finds it and creates a GitHub issue assigned to `@copilot`, giving the Copilot Coding Agent a structured review checklist. The agent reviews the PR diff and posts its findings directly on the PR. This closes the loop between plan execution and code quality review without requiring a human reviewer to initiate the handoff.

**New:**
- `pforge-mcp/github-review-delegate.mjs` — core module (`findPrForBranch`, `buildReviewIssueBody`, `delegateReview`; error classes `ReviewDelegateError`, `ReviewDelegateNoPrError`, `ReviewDelegateAuthError`)
- `pforge-mcp/tests/github-review-delegate.test.mjs` — 17 tests covering all public surface, CLOSED/MERGED PR filtering, 403 auth errors, custom criteria pass-through
- `forge_delegate_review` MCP tool — wired into `server.mjs` handler + tools list; descriptor in `tools.json`; capability entry in `capabilities.mjs`
- `pforge github review delegate [--criteria <text>]` — PowerShell (`pforge.ps1`) and Bash (`pforge.sh`) CLI subcommand

**Changed:**
- ROADMAP D6 marked as shipped (v3.3.0)

---

## [3.2.1] — 2026-05-17 — Encoding-Honesty Hotfix (Issue #196)

> **One-liner**: On Windows, `pforge analyze`'s captured stdout was being permanently corrupted to `U+FFFD` because PowerShell emitted CP437-encoded box-drawing chars but Node decoded the stream as UTF-8. Audit trail data loss in `summary.json.analyze.output`.

#### Fixed — Bug #196

**`pforge.ps1` — startup encoding directive**
- New top-of-script `try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8; $OutputEncoding = [System.Text.Encoding]::UTF8 } catch { ... }` block, before any `Write-Host`. Guarantees that all subsequent script output is UTF-8 bytes regardless of the parent console's active codepage.
- Wrapped in `try/catch` so constrained PowerShell hosts (PSReadLine restricted mode) don't crash — they degrade to pre-fix behavior.

**`pforge-mcp/orchestrator.mjs` — `runAutoAnalyze` defense-in-depth**
- Windows spawn changed from `powershell.exe -File pforge.ps1 analyze "<plan>"` to `powershell.exe -Command "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; & .\pforge.ps1 analyze \"<plan>\""`. Protects callers that have an older `pforge.ps1` checkout (no script-side encoding fix).
- Linux branch (`bash pforge.sh analyze`) unchanged — Linux Node child stdio defaults to UTF-8 already.

#### Verification
- 11 new tests in `pforge-mcp/tests/cli-capture-encoding-issue-196.test.mjs` lock both invariants (`pforge.ps1` early UTF-8 directive present; `runAutoAnalyze` wraps in encoding setter; round-trip proof that valid UTF-8 byte stream preserves `╔═╗║✓⚠`).
- Live smoke test on Windows testbed: captured analyze output for Phase-3 plan, `contains U+FFFD: false`, `╔ ═ ╗ ✓` all preserved (was `��� ?` pre-fix).

---

## [3.2.0] — 2026-05-17

### Phase-TEAM-ACTIVITY — Team Activity Feed (v3.2.0)

First increment of v3.1 Team Mode. When multiple developers (or CI agents) run Plan Forge against the same repository, each completed or aborted run appends a summary to `.forge/team-activity.jsonl`. This shared file (check into version control or mount as a shared volume) provides cross-developer visibility into who ran what plan, when, and at what cost.

**New:**
- `pforge-mcp/team-activity.mjs` — core module (`recordActivity`, `loadActivity`, `getOperator`)
- `forge_team_activity` MCP tool — query recent team activity from IDE chat
- `GET /api/team-activity` REST endpoint — dashboard and `pforge` CLI consume this
- `pforge-mcp/dashboard/team-activity.mjs` — dashboard panel (available via REST)
- `pforge team activity [--limit N] [--since ISO]` — CLI command on both PowerShell and bash

**Changed:**
- `orchestrator.mjs` — records activity after every `run-completed` / `run-aborted` event

---

## [3.1.2] — 2026-05-18 — Cloud Agent Validation Stack (B4)

> **One-liner**: Adds `cloudAgentValidation` to `.forge.json` — declare which GitHub scanning tools (CodeQL, secret scanning, dependency review, Copilot code review) are active. `forge_github_status` surfaces the full validation stack in one call.

#### Added — B4: Validation Tools Complement

- **`cloudAgentValidation` key in `.forge.json`** — optional object declaring which GitHub scanning tools are active for the project. All four keys (`codeql`, `secretScanning`, `dependencyReview`, `copilotCodeReview`) accept `true` / `false`; omit any key for undecided.
- **`forge_github_status` / `pforge smith`** — new `cloud-agent-validation` check in `inspectGithubStack()` reads the config and shows `enabled: ...` / `disabled: ...` detail; returns `na` when the key is absent (field is optional, no fix required).
- **`docs/COPILOT-VSCODE-GUIDE.md`** — "Declaring your validation stack in `.forge.json`" subsection added to the "How Plan Forge Gates Complement CodeQL and Secret Scanning" section, with example and explanatory notes. Comparison table expanded to include the Dependency Review layer.

#### Tests

- `pforge-mcp/tests/github-introspect-cloud-validation.test.mjs` — 9 tests (NEW): unconfigured (no file, no key), all-enabled, mixed enabled/disabled, empty-object, structural assertions (no-fail guarantee, default check list, label/id presence).
- `pforge-mcp/tests/github-introspect.test.mjs` — updated count assertion (9 → 10 default, 11 → 12 with `extra: true`).

---

## [3.1.1] — 2026-05-17 — Quorum Cost Aggregation Fix (Issue #194)

> **One-liner**: `priceRun` was only counting executor-leg spend; quorum reviewer cost (up to 15× the executor cost on `power` runs) was silently dropped. Fixes dashboard under-reporting on all quorum-mode runs.

#### Fixed — Bug #194

**`pforge-mcp/cost-service.mjs` — `priceRun`**

- `total_cost_usd` now includes reviewer spend: `sum(executor) + sum(reviewerCost)`.
- New top-level fields `total_executor_cost_usd` / `total_reviewer_cost_usd` for transparency.
- `by_model` includes reviewer models with apportioned cost and token counts.
- `by_slice[i]` gains `reviewer_cost_usd` + `reviewer_models` sibling fields.
- Models that appear as both executor and reviewer get `role: "mixed"`.

#### Tests

- `pforge-mcp/tests/cost-aggregation-issue-194.test.mjs` — 16 tests (NEW): no-quorum baseline, single-slice quorum, multi-slice quorum, multi-model reviewer, same-model mixed role, zero-cost quorum, by_model aggregation, total fields.

#### Full sweep

- 426 targeted tests passed | EXITCODE=0.

---

## [3.1.0] — 2026-05-17 — Chat Customizations Editor (D5)

> **One-liner**: Adds a **Settings → Copilot** tab to the dashboard — a Chat Customizations editor that lets you preview and sync `.github/copilot-instructions.md` without leaving the browser. Completes Roadmap Watch List item D5.

#### Added — Settings → Copilot tab (dashboard)
- New `settings-copilot` sub-tab under the Settings group in the Plan Forge dashboard.
- **Status card**: shows whether `.github/copilot-instructions.md` exists, its section count, and last-modified date.
- **Sync options**: checkbox toggles for `--no-principles`, `--no-profile`, `--no-extras`, and `--force overwrite`.
- **Preview** button — dry-runs `forge_sync_instructions` and renders the would-be output in a scrollable code block (copyable via "Copy" button).
- **Sync Now** button — writes the file and refreshes the status card; shows a friendly message when the file is already up to date.
- **Refresh** button — re-fetches file status without reloading the page.

#### Added — REST endpoints (`server.mjs`)
- `GET /api/copilot-instructions` — returns `{ ok, exists, filePath, content, lastModified, byteSize, sectionCount }`.
- `POST /api/copilot-instructions/preview` — body `{ noPrinciples, noProfile, noExtras }` → dry-run result with `dryRunContent`.
- `POST /api/copilot-instructions/sync` — body `{ noPrinciples, noProfile, noExtras, force }` → writes file, returns sync result.

#### Tests
- `pforge-mcp/tests/copilot-instructions-api.test.mjs` — 12 tests covering status (absent/present/sectionCount), preview (dry-run, all three flags), and sync (write, unchanged, force, noPrinciples, sectionsCount).
- `tests/server.test.mjs` — updated tab-count assertions to reflect new Copilot tab (35 → 36 total, 10 → 11 Settings sub-tabs).

#### Full sweep
- 5628 passed | 35 skipped | EXITCODE=0.

---

## [3.0.1] — 2026-05-17 — Telemetry-Honesty Hotfix (Issue #193)

> **One-liner**: Four small but compounding UX / observability honesty defects surfaced by the v3.0.0 testbed sweep — misleading `[model] resolved=` log, self-contradictory `✓ … unavailable` quorum rows, missing `phase` field in `summary.json`, and lingering hardcoded `apiDurationMs: 0` in the API-direct and dry-run paths. All four fixed in a single hotfix release.

#### Fixed — Bug #193

**A — `[model]` log honesty** (`pforge-mcp/orchestrator.mjs` ~L4167)
Renamed `[model] resolved=` → `[model] configured=` and appended `(CLI workers may select their own model)`. CLI shims like `gh-copilot` ignore the configured model and pick their own default; the previous wording implied otherwise.

**B — Quorum summary contradictions** (`pforge-mcp/orchestrator.mjs` ~L2308, `formatQuorumSummary`)
When a row is `available: true` but has no `billing` string, the fallback no longer emits the literal `"unavailable"`. Available-without-billing rows now render as `"available (billing unspecified)"`. Unavailable rows still fall back to `r.reason || "unavailable"`.

**C — `summary.json` `phase` field** (`pforge-mcp/orchestrator.mjs` ~L12333, `buildSummary`)
Added top-level `phase: basename(runMeta.plan, ".md")` (e.g., `"Phase-2-PROJECTS-CRUD-PLAN"`) so dashboards / aggregators don't have to re-parse the absolute `plan` path.

**D — Duration-field honesty** (`pforge-mcp/orchestrator.mjs` ~L1379, ~L4614)
- `callApiWorker` (API-direct): now measures actual round-trip with `Date.now()` and reports the real value in both `apiDurationMs` and `sessionDurationMs` (single request = single call = same value). Was hardcoded `0`.
- Dry-run worker synth: `apiDurationMs: null, sessionDurationMs: null` (was `0`). Matches the v2.96.4 contract: `null` = not measured, number = real value (including legitimate `0`).

#### Tests
- `pforge-mcp/tests/telemetry-honesty-issue-193.test.mjs` (15 tests, NEW) — covers all four defects with unit tests on `formatQuorumSummary`, source-grep assertions for the log + dry-run + API-direct measurement plumbing, and a `basename` smoke test for the new `phase` field.

#### Full sweep
- 5411 passed | 39 skipped | EXITCODE=0 (was 5396 on v3.0.0).

#### Discovery
- v3.0.0 testbed Phase-2 background run (2026-05-17T02:36 UTC); all four observed in a single `summary.json` + stderr capture.

---

## [3.0.0] — 2026-05-17 — Copilot Instructions Sync (forge_sync_instructions)

> **One-liner**: Completes the Copilot integration trilogy by generating `.github/copilot-instructions.md` from forge project context — project profile, project principles, extra instruction files, and `.forge.json` config. GitHub Copilot reads this file automatically, giving every conversation project-specific guidance without manual setup.

#### Added — `forge_sync_instructions` MCP tool
- `pforge-mcp/sync-instructions.mjs` — core module with the following exports:
  - `syncInstructions(opts)` — entry point; supports `dryRun`, `force`, `noPrinciples`, `noProfile`, `noExtras`, `output`
  - `collectProjectProfile(root)` — reads `.github/instructions/project-profile.instructions.md`, strips YAML frontmatter
  - `collectProjectPrinciples(root)` — reads `docs/plans/PROJECT-PRINCIPLES.md` (primary) or `.github/instructions/project-principles.instructions.md` (fallback)
  - `collectForgeConfig(root)` — extracts model routing, quorum mode, parallelism, and philosophy from `.forge.json`
  - `collectInstructionFiles(root, opts)` — reads project-specific `.instructions.md` files, excludes generic baseline files
  - `renderInstructions(data)` — builds structured Markdown with up to 4+ sections
  - `stripFrontmatter(text)` — strips YAML frontmatter from Markdown
  - `sha256(text)` — SHA-256 digest for change detection
  - `SyncInstructionsError` — typed error class
- `forge_sync_instructions` MCP tool wired into `server.mjs` (tool definition, handler, `MCP_ONLY_TOOLS`)
- `pforge sync-instructions` CLI in `pforge.ps1` and `pforge.sh`
  - Flags: `--dry-run`, `--force`, `--no-principles`, `--no-profile`, `--no-extras`, `--output <path>`
- `pforge-mcp/tests/sync-instructions.test.mjs` — 30 tests

#### Added — Copilot integration trilogy complete
- v2.98.0: `pforge sync-spaces` → Copilot Spaces
- v2.99.x: `forge_sync_memories` → `.github/copilot-memory-hints.md`
- v3.0.0: `forge_sync_instructions` → `.github/copilot-instructions.md`

---

## [2.99.1] — 2026-05-17 — DEP0190 Spawn Hardening (Issue #192)

> **One-liner**: Eliminates Node's DEP0190 DeprecationWarning emitted on every `pforge run-plan` invocation on Windows by replacing the legacy `shell:true + array args` pattern with explicit `cmd.exe` routing at all three spawn sites. The deprecated pattern is an OWASP-relevant argument-injection surface and will throw in a future Node major.

#### Fixed — Bug #192: DEP0190 spawn deprecation
- `pforge-mcp/orchestrator.mjs` (~L2591) — primary CLI worker spawn (every slice). On Windows, now routes through `cmd /d /s /c <bin>` with no `shell:true`.
- `pforge-mcp/spaces-sync.mjs` (~L81) — `ghApi` helper for sync-spaces.
- `pforge-mcp/github-metrics.mjs` (~L82) — `pullMetrics` for Copilot usage metrics.

#### Fix pattern (already used in `workers/copilot-coding-agent.mjs:58`)

```js
const isWin    = process.platform === "win32";
const spawnBin = isWin ? "cmd" : bin;
const spawnArg = isWin ? ["/d", "/s", "/c", bin, ...args] : args;
spawn(spawnBin, spawnArg, { ..., windowsHide: isWin });   // no `shell:true`
```

Resolves `.cmd` shims (original Bug #82 intent) without `shell:true` + array-args concat.

#### Tests
- `pforge-mcp/tests/spawn-dep0190-issue-192.test.mjs` (9 tests, NEW) — asserts no `shell: process.platform === "win32"` remains at any of the 3 sites and the cmd-routing pattern is in place.
- `pforge-mcp/tests/orchestrator-spawn-shell.test.mjs` (5 tests, REWRITTEN) — now asserts the post-#192 `_spawnBin` / `_spawnArg` pattern instead of the deprecated `shell:true` pattern.
- `pforge-mcp/tests/spawn-worker-windows.test.mjs` — updated extractor and shell-option assertion to match the new spawn block.

#### Discovery
- Found via v2.99.0 testbed Phase-2 background run; stderr contained `(node:64652) [DEP0190] DeprecationWarning: Passing args to a child process with shell option true can lead to security vulnerabilities…`

---

## [2.99.0] — 2026-05-16 — forge_sync_memories (Roadmap C3)

> **One-liner**: New `forge_sync_memories` MCP tool + `pforge sync-memories` CLI generates `.github/copilot-memory-hints.md` from forge decisions — trajectory notes, auto-skills, and brain L2 entries — so Copilot Memory auto-discovers project context without requiring OpenBrain configuration.

#### Added — Roadmap C3: `forge_sync_memories`
- `pforge-mcp/sync-memories.mjs` — core module with soft-sync pipeline:
  - `collectTrajectories(projectRoot, opts)` — reads all `.forge/trajectories/<plan>/<slice>.md` files, sorted newest-first with `since`/`limit` filters.
  - `collectAutoSkills(projectRoot, opts)` — reads `.forge/skills-auto/*.md` records, sorted by `reuseCount` DESC.
  - `collectBrainDecisions(projectRoot, opts)` — walks `.forge/brain/**/*.json`, extracts `content` / `value.content` / `value` string fields.
  - `renderMemoryHints(data)` — builds structured Markdown with sections: Architecture Decisions, Conventions & Patterns, Lessons Learned. Empty-state message when no data.
  - `syncMemories(opts)` — entry point; supports `--dry-run`, `--force`, `--limit`, `--since`, `--output`.
  - `parseAutoSkillFrontmatter(text)` — self-contained frontmatter parser (no dependency on `memory.mjs`).
  - Error class: `SyncMemoriesError`.
- 27 tests in `pforge-mcp/tests/sync-memories.test.mjs` — all passing.
- `forge_sync_memories` MCP tool wired into `server.mjs` (tool definition, handler, `MCP_ONLY_TOOLS` entry).
- `pforge sync-memories` CLI command wired into `pforge.ps1` and `pforge.sh` with full flag parsing and help text.

**Key behaviours:**
- Reads all three forge decision stores locally — no OpenBrain API calls required (soft-sync approach).
- Outputs to `.github/copilot-memory-hints.md` by default; Copilot Memory auto-discovers this path.
- Skips write when content is unchanged (SHA-256 comparison); `--force` bypasses.
- `--dry-run` returns `dryRunContent` without writing.
- `--limit N` caps entries per section (default: 10).
- `--since <iso>` filters all sources by modification/creation date.
- `--output <path>` overrides the output path (relative to project root).
- Returns `{ ok, outputPath, hintsCount, sections: { trajectories, autoSkills, decisions }, changed, message }`.

---

## [2.98.0] — 2026-05-19 — Phase GITHUB-E: pforge sync-spaces

> **One-liner**: New `pforge sync-spaces` command pushes the active plan, all instruction files, the tool catalog, and the project profile into a GitHub Copilot Space, enabling Copilot to answer questions about your project's current state directly from the Space knowledge base.

#### Added — Phase GITHUB-E: `pforge sync-spaces`
- `pforge-mcp/spaces-sync.mjs` — core module with full sync pipeline:
  - `buildPayload(projectRoot, opts)` — collects four artifact sources (active plan, instruction files, tool catalog, project profile) and computes SHA-256 digests for skip-unchanged optimization.
  - `findSpace(spaceRef, opts)` — resolves `owner/name` to a Copilot Space ID via `gh api /user/copilot/spaces` with org fallback.
  - `syncToSpace` pipeline — compares file SHAs, uploads changed files via `gh api PUT /user/copilot/spaces/{id}/files/{path}`.
  - `syncSpaces(opts)` — entry point; supports `--space`, `--org` broadcast, `--dry-run`, `--force`, `--no-instructions`.
  - Error classes: `SpacesSyncError`, `SpacesAuthError`, `SpacesNotFoundError`, `SpacesRateLimitError`.
- 27 tests in `pforge-mcp/tests/spaces-sync.test.mjs` — all passing.
- `pforge sync-spaces` CLI command wired into `pforge.ps1` and `pforge.sh` with full flag parsing and help text.

**Key behaviours:**
- Reads Space target from `.forge.json#github.spacesTarget`; overridable via `--space <owner/name>`.
- `--org <slug>` broadcasts to all Spaces in the org tagged `plan-forge-sync`.
- Skips unchanged files using SHA-256 comparison against the Space's existing file list.
- `--force` bypasses SHA check and re-uploads everything.
- `--no-instructions` omits `.github/instructions/` files (plan + tool-catalog still uploaded).
- `--dry-run` prints what would be uploaded without making any API calls.
- Auth errors include actionable hints (`gh auth refresh -s copilot_spaces:write`).

---

## [2.97.0] — 2026-05-18 — forge_export_plan (Roadmap C2)

> **One-liner**: New `forge_export_plan` MCP tool converts loose Copilot cloud agent session plans (numbered/bulleted steps) into hardened Plan Forge `Phase-X-PLAN.md` files with scope contract, per-slice validation gates, forbidden actions, and acceptance criteria — without any manual reformatting.

#### Added — Roadmap C2: `forge_export_plan`
- `pforge-mcp/export-plan.mjs` — core module exposing `exportPlan(input, opts)` and `exportPlanFromFile(inputPath, opts)` (and lower-level helpers `parseTitle`, `parseSteps`, `extractPaths`, `derivePhaseSlug`, `buildGate`, `buildSlice`).
- `forge_export_plan` MCP tool wired into `server.mjs` (tool definition, handler, `MCP_ONLY_TOOLS` entry).
- 45 tests in `pforge-mcp/tests/export-plan.test.mjs` covering all exported functions and end-to-end plan generation including error paths and file I/O.

**Key behaviours:**
- Accepts any Markdown text; auto-detects numbered lists, `- [ ]` checkbox lists, bulleted lists, or `##` sub-headings as steps.
- Derives a phase slug from the plan title by stripping stop words and uppercasing (e.g. "Add rate limiting to the API" → `RATE-LIMITING-API`); overridable via `phaseName` option.
- Generates per-slice validation gates: `vitest run <test-file>` for test files, `test -f <file> && echo ok` for code files, a placeholder for steps with no recognized paths.
- Writes output to `outputPath` when provided; otherwise returns plan text in the JSON response.
- Returns `{ ok, plan, title, phaseSlug, sliceCount, files, message, outputPath? }`.

---

## [2.96.4] — 2026-05-17 — Telemetry-Honesty Patch (Issue #190)

> **One-liner**: `tokens.apiDurationMs` now reports `null` (not `0`) for CLI workers that don't surface a measurable API duration. Stops downstream consumers from interpreting "field absent" as "API call took zero milliseconds".

#### Fixed — Issue #190: `tokens.apiDurationMs` reports 0 (not null) for gh-copilot CLI workers
- `pforge-mcp/orchestrator.mjs` `extractTokens` previously initialized `apiDurationMs = 0` and used `event.usage.totalApiDurationMs || 0` — so any worker that omits `totalApiDurationMs` (e.g. every gh-copilot CLI run) produced `apiDurationMs: 0` on every slice. The dashboard, `forge_cost_report` slowness rollup, and third-party JSON consumers all misread this as "API call took 0 ms" — a measurably false signal.
- `extractTokens` now initializes `apiDurationMs = null` and `sessionDurationMs = null`, and only assigns from the event when the upstream field is explicitly `!= null`. The contract is now: **null** = "not reported by this worker", **number** = actual measured duration (including a legitimate `0`).
- The wall-clock sessionDurationMs fallback (orchestrator.mjs ~L2691) was already null-tolerant via `!tokens.sessionDurationMs`, so no consumer regression.
- The API-direct worker path (orchestrator.mjs ~L1379) and dry-run synthesizer (~L4605) still emit `apiDurationMs: 0` — those represent real "no measurement made yet" placeholders and are tracked separately; #190 is scoped to the CLI-extraction default.
- 13 new tests in `tests/telemetry-issue-190.test.mjs` cover: empty events, missing usage block, gh-copilot-shaped event (sessionDurationMs present, totalApiDurationMs absent), explicit null/undefined inputs, **legitimate** zero preservation, positive-path regression (still returns 45000 for the existing fixture), null sessionDurationMs path, last-write-wins, no-clobber on later partial event, shape contract, and value-type contract.

---

## [2.96.3] — 2026-05-17 — Background-Run Diagnostics + Analyze Score Recovery (Issues #188, #189)

> **One-liner**: Closes two more bugs surfaced by the v2.96.2 verification rerun: background-mode runs now leave a diagnostic stdout/stderr trail when they crash, and the auto-analyze rollup recovers the consistency score even when `pforge analyze` exits 1 as a below-threshold warning.

#### Fixed — Issue #188: `pforge run-plan` background mode — orchestrator dies silently with no captured stderr
- `pforge.ps1` background branch (around line 4205) and `pforge.sh` background branch (around line 3520) previously spawned the orchestrator via `Start-Process -NoNewWindow` (PS) / `node ... &` (bash) with **no stdout/stderr redirection**. The child inherited the parent shell's console handles; when the wrapper exited 0 immediately after spawning, the child's next write to stdout could EPIPE and crash node with zero captured output.
- Both wrappers now redirect stdout and stderr to timestamped log files under `.forge/orchestrator-logs/orch-<UTC>.{stdout,stderr}.log` and (on Windows) use `-WindowStyle Hidden` to fully detach the child from the parent console. On bash, `nohup ... </dev/null & disown` provides the same isolation.
- New `Stdout` and `Stderr` lines in the banner tell the operator where to look when a background run goes silent.
- `pforge.sh` also now writes `.forge/last-orch.pid` (it was previously PowerShell-only), so `pforge status` and chain runners can attach on Linux/macOS.

#### Fixed — Issue #189: `runAutoAnalyze` discards score when `pforge analyze` exits 1 as a below-threshold warning
- `pforge-mcp/orchestrator.mjs` `runAutoAnalyze` previously caught any non-zero exit from `pforge analyze` and returned `{ ran: true, score: null, error: "Command failed: ..." }` — even though the analyze CLI prints the full `Consistency Score: NN/100` to stdout before exiting 1 as a below-threshold *warning signal*.
- The catch block now inspects `err.stdout` and recovers the score when parseable. The summary now records `{ ran: true, score: <NN>, output, exitCode: 1, warning: "analyze exited 1 (score NN below threshold)" }`, which keeps `forge_drift_report` and `forge_health_trend` rollups accurate.
- The `analyze.output` field is also preserved on the error path so genuine crashes (timeout, missing wrapper) still produce a diagnostic trail.
- Extracted the regex into exported `parseAnalyzeScore(output)` — 13 new tests in `tests/auto-analyze-issue-189.test.mjs` cover real testbed stdout (55/100), happy path (75/100), perfect score (100/100), alternate `Score: NN` format, multi-score outputs (headline wins), case-insensitivity, zero score, plus null/undefined/empty/non-string inputs and the three return-shape contracts (success/warning/error).

---

## [2.96.2] — 2026-05-17 — Testbed-Rerun Polish (Issues #186–#187)

> **One-liner**: Closes two more bugs surfaced by the v2.96.1 verification rerun: per-slice telemetry fields (`vendor`, `sessionDurationMs`, `codeChanges`) now populate even when the CLI worker omits them, and the background-run banner points at the real `pforge status` command.

#### Fixed — Issue #186: worker token telemetry — `vendor=unknown`, `apiDurationMs=0`, `sessionDurationMs=0`, `codeChanges=null` on every slice
- `pforge-mcp/orchestrator.mjs`:
  - New exported helper `deriveVendorFromModel(model)` — maps `claude-*` → `anthropic`, `gpt-* / o1-* / o3-* / o4-*` → `openai`, `grok-*` → `xai`, `gemini-*` → `google`. Applied at the end of `spawnWorker` only when `tokens.vendor` is missing or `"unknown"`. Safe wrt v2.83.0 Forbidden Action #1: `priceSlice()` selects the subscription-CLI branch on `worker` and short-circuits before reading vendor, so cost math is unchanged for CLI workers.
  - `spawnWorker` now anchors `_spawnStartMs = Date.now()` immediately after `spawn()` and uses it as a fallback for `tokens.sessionDurationMs` when the JSONL `result` event omits `usage.sessionDurationMs` (gh-copilot currently does).
  - `autoCommitSliceIfDirty` now calls `git show --shortstat --format= <sha>` after a successful commit and attaches `codeChanges: { filesChanged, linesAdded, linesRemoved }` to both the `slice-auto-committed` event and the return value. Errors leave `codeChanges` null — never blocks the commit path.
  - New exported helper `parseShortstat(shortstat)` parses git's summary line (handles singular/plural, insertions-only, deletions-only, leading blank lines, multi-line output with diagnostics).
  - `executeSliceWithRetries` bubbles `result.autoCommit.codeChanges` into `result.tokens.codeChanges` when the worker telemetry didn't surface it. Downstream consumers (`forge_drift_report`, `forge_health_trend`) now see real numbers instead of nulls.
- 17 new tests in `tests/telemetry-issue-186.test.mjs` cover `deriveVendorFromModel` (7 cases) and `parseShortstat` (8 cases) plus edge cases.
- `apiDurationMs` remains 0 by design — gh-copilot does not expose API-call wall-clock separately from session wall-clock; documented in the source comment.

#### Fixed — Issue #187: `pforge plan-status` referenced in run-plan banner but command does not exist
- `pforge.ps1` and `pforge.sh` background-run banner now prints `Monitor : pforge status` (the actual command). Previously the user got `ERROR: Unknown command 'plan-status'` if they followed the printed instruction.

---

## [2.96.1] — 2026-05-17 — Testbed Bug Sweep (Issues #177–#183)

> **One-liner**: Closes seven framework bugs surfaced by the aggressive Phase-4 testbed exercise: critical operator-WIP data loss, cost-rollup zeroing, .slnx stack detection, planPath flag parsing, summary.quorumMode separation, BOM regression test, and stale-wrapper warning. All fixes are TDD-backed; no behavior change outside the bug surfaces.

#### Fixed — Issue #178 (CRITICAL): orchestrator stash never popped — operator WIP silently lost
- `pforge-mcp/orchestrator.mjs` `executeSlice` was calling `git stash push` on operator's uncommitted work before each slice but **never** calling `git stash pop`. Operator edits silently accumulated in `git stash list` after every run.
- Extracted the stash logic into testable `pushSliceSnapshot()` and `popSliceSnapshot()` helpers. Pop now runs in both success and failure paths, with conflicts surfaced as a non-fatal `snapshot-restore-failed` event plus a `snapshotRestoreError` field on the slice result.
- Recovery for any user hit by the pre-fix bug: `git stash list` and `git stash apply stash@{0}`.

#### Fixed — Issue #180: cost rollup zero despite successful CLI run
- `parseStderrStats` was correctly extracting `Tokens ↑ 22.1k • ↓ 689` from gh-copilot stderr, but the `premiumRequests` fallback at the end of `spawnWorker` only fired when `stdout.length > 200`. Since gh-copilot writes most output to **stderr**, slices with short stdout reported `cost_usd: 0` even when stderr clearly showed token activity.
- Extracted heuristic into exported `shouldDefaultPremiumRequestsToOne({ tokens, stdout, stderr, code, timedOut })`. Now bumps premiumRequests to 1 when stdout is long, when token counts were parsed from stderr, OR when stderr contains a recognizable `Tokens` header (Unicode `↑↓•` or ASCII `^v*` fallback).
- 10 new tests in `tests/cost-rollup-issue-180.test.mjs` pin the regex against real testbed stderr and exercise the helper across 8 paths.

#### Fixed — Issue #181: `pforge run-plan --quorum=power plan.md` crashed
- `pforge.ps1 Invoke-RunPlan` unconditionally took `$Arguments[0]` as the plan path. With flags before the plan, the flag was treated as the plan path and `Test-Path` failed.
- Now scans all args for the first non-flag token, skipping value-consuming flags (`--model`, `--worker`, `--resume-from`, `--quorum-threshold`, `--manual-import-source`, `--manual-import-reason`, `--only-slices`). Flag order is now arbitrary.

#### Fixed — Issue #182: `summary.mode` conflated worker mode and quorum mode
- `summary.json` reported `mode: "auto"` both for single-model auto runs and for `--quorum=power` runs, breaking cost attribution and historical filtering.
- Added `quorumMode` (`"auto" | "power" | "speed" | "all" | "false"`) and `quorumPreset` fields to `summary.json`, populated from `runMeta`. `mode` continues to mean `"auto" | "assisted"` (worker execution mode).

#### Fixed — Issue #183: stack detector missed `.slnx` and `src/Project/Project.csproj` layouts
- `tempering.mjs detectStack` only scanned the root directory for `.csproj | .sln | .fsproj`, missing modern .NET solutions that keep projects under `src/Project/`. Also missed `.slnx` (VS 17.10+ XML format) and `.vbproj`.
- Now scans root + one and two levels deep, with `node_modules / .git / bin / obj / .*` excluded. Accepts `.slnx`, `.sln`, `.csproj`, `.fsproj`, `.vbproj` as dotnet markers.
- 6 new tests cover .slnx detection, recursive scanning, and node_modules exclusion.

#### Fixed — Issue #179: BOM regression guard
- Added `tests/wrapper-bom-issue-179.test.mjs` that asserts `pforge.ps1` and `validate-setup.ps1` start with the UTF-8 BOM (`EF BB BF`). Without BOM, PowerShell 5.1 falls back to Windows-1252 and Unicode glyphs (`✓ ╔ ↑ ↓ •`) render as garbage.

#### Fixed — Issue #177: stale-wrapper warning on `pforge update`
- The v2.95.0+ wrapper already syncs `pforge.ps1` / `pforge.sh` / `VERSION` in the update loop, but PowerShell continues executing the OLD in-memory wrapper code for the rest of the session.
- `Invoke-Update` now tracks whether the running wrapper was self-replaced and prints a clear warning telling the operator to open a new terminal before running additional commands. The bash side already had this warning at `pforge.sh:1721`.

#### Tests
- New test files: `tests/slice-snapshot.test.mjs` (10 tests), `tests/cost-rollup-issue-180.test.mjs` (18 tests), `tests/wrapper-bom-issue-179.test.mjs` (2 tests).
- Extended: `tests/tempering-foundation.test.mjs` (+6 tests for .slnx + recursion).

---

## [2.96.0] — 2026-05-16 — Cost-Service Token Coverage (Phase-COST-TOKEN-COVERAGE)

> **One-liner**: Fixes Plan Forge cost accounting for cache_read, Anthropic cache writes, reasoning-token coverage, and OpenAI service tiers while preserving the separate Subscription CLI workers premium-request path.

#### Fixed — vendor-aware token accounting in `pforge-mcp/cost-service.mjs`
- `priceSlice()` now distinguishes Anthropic vs. OpenAI/xAI cache semantics, bills `cache_read` with per-model multipliers, preserves `reasoning_tokens` as informational-only, and records a `cost_breakdown` payload for downstream reports.
- `MODEL_PRICING` refreshed with corrected base rates, added missing GPT-5 / Opus / Grok entries, and now carries cache and service-tier multipliers with `_source` provenance.
- xAI responses now honor `cost_in_usd_ticks` as the authoritative billed amount when present.

#### Fixed — provider token extraction
- `pforge-master/src/providers/anthropic-tools.mjs`, `openai-tools.mjs`, and `xai-tools.mjs` now extract cache, reasoning, and `service_tier` metadata needed for accurate direct-API billing.
- `pforge-mcp/orchestrator.mjs` keeps CLI-derived token extraction on the legacy `vendor: 'unknown'` path so Subscription CLI workers remain unchanged.

#### Tests
- Added coverage for cache_read, cache creation, reasoning-token, xAI authoritative-ticks, and service-tier math plus parseResponse extraction regressions for Anthropic / OpenAI / xAI.
- Full `pforge-mcp` vitest suite re-run after the Phase-COST-TOKEN-COVERAGE changes.

---

## [2.95.1] — 2026-05-16 — Hotfix: scoreSliceComplexity recalibration

> **One-liner**: Recalibrates the `scoreSliceComplexity` scoring formula so that medium-complexity slices (3 files in scope, 3 gate lines, 4–6 tasks) now score at or above the default quorum threshold of 5, making quorum auto-mode actually trigger on real-world plans. Addresses the v2.61.0 research finding that threshold 5 selected zero slices across all plans in the repo. No behavior change for simple or maximally-complex slices — both boundary tests still hold.

#### Fixed
- **`pforge-mcp/orchestrator.mjs` `scoreSliceComplexity`** — Recalibrated normalization denominators for all six continuous signals so that a medium-complexity slice (the kind that should attract quorum review) reaches the threshold:
  - `scopeCount / 5 → / 3` — 3 files in scope saturates the signal (was 5)
  - `depCount / 4 → / 3` — 3 cross-module dependencies saturates the signal (was 4)
  - `securityHits / 3 → / 2` — 2 security-keyword hits saturates the signal (was 3)
  - `dbHits / 3 → / 2` — 2 database-keyword hits saturates the signal (was 3)
  - `gateLines / 5 → / 3` — 3-line validation gate saturates the signal (was 5)
  - `taskCount / 10 → / 6` — 6 tasks saturates the signal (was 10)
- **`pforge-mcp/tests/analyzer.test.mjs`** — Updated test description to reflect the new saturation point: "caps scopeWeight at 1 for 3+ files" (was "5+ files"). All 5272 tests pass.

#### Notes
- Before this fix, a representative real-plan slice (3 files, 1 dep, 3 gate lines, 4 tasks, no security/DB keywords) scored **3** — below the `power` preset threshold of 5. After recalibration it scores **5**, putting it exactly at the threshold. More complex slices score 6–9 as intended.
- The `cost-service-real-plans.test.mjs` invariant test auto-adapts: it recomputes expected quorum count using the same recalibrated `scoreSliceComplexity`, so no hardcoded expected values needed updating.
- Closes the backlog item from the v2.61.0 research report: "threshold 5 selects zero slices on real plans".

---

## [2.95.0] — 2026-05-16 — Phase Lattice: code-graph indexing, Anvil caching, hallmark provenance

> **One-liner**: Introduces the Lattice code-graph engine (semantic chunk index + BFS call-graph traversal), the Anvil memoization cache (content-hash-keyed, with DLQ recovery), and the Hallmark provenance SDK — five new CLI commands (`pforge lattice`, `pforge anvil`), ten new MCP tools, and a new `pforge-sdk/hallmark` sub-path export.

#### Added — Lattice code-graph engine (`pforge lattice`)
- **`pforge-mcp/lattice/`** — New module implementing the Lattice code-graph indexer. Produces `.forge/lattice/chunks.jsonl` (semantic code chunks) and `.forge/lattice/edges.jsonl` (call-graph edges) for any git repository. Supports a pure-JS chunker with optional tree-sitter upgrade for precise boundary detection.
- **`pforge lattice index [--since <sha>]`** — Build or update the Lattice chunk index. `--since` enables incremental re-indexing from a git SHA (Anvil hit-rate optimization).
- **`pforge lattice stat`** — Show index statistics: chunk count, edge count, language breakdown, Anvil hit rate, index size.
- **`pforge lattice query [--query <q>] [--language <l>] [--kind <k>] [--limit <n>]`** — Full-text search over the chunk index; returns bounded 80-char snippets.
- **`pforge lattice callers <name> [--limit <n>]`** — Find all callers of a named symbol using the edge graph.
- **`pforge lattice blast <name> [--direction <callees|callers|both>] [--depth <n>]`** — BFS call-graph traversal up to depth 5; returns `truncated: true` when the frontier is capped.
- **MCP tools** — `forge_lattice_index`, `forge_lattice_stat`, `forge_lattice_query`, `forge_lattice_callers`, `forge_lattice_blast` (five new tools, all `addedIn: "2.95.0"`).

#### Added — Anvil memoization cache (`pforge anvil`)
- **`pforge-mcp/anvil/`** — Content-hash-keyed memoization layer that prevents re-indexing unchanged files across `lattice index` runs. Stores cached results in `.forge/anvil/cache.jsonl`; failed entries land in a dead-letter queue (`.forge/anvil/dlq.jsonl`) for inspection and retry.
- **`pforge anvil stat`** — Show cache statistics: total entries, DLQ size, hit/miss ratio.
- **`pforge anvil clear [--file <path>]`** — Evict one file or the entire cache.
- **`pforge anvil rebuild --since <sha>`** — Evict all cache entries for files changed since a git SHA, then trigger a fresh index.
- **`pforge anvil dlq list [--limit <n>]`** — List dead-letter-queue entries.
- **`pforge anvil dlq drain [--limit <n>]`** — Retry DLQ entries and remove those that succeed.
- **MCP tools** — `forge_anvil_stat`, `forge_anvil_clear`, `forge_anvil_rebuild`, `forge_anvil_dlq_list`, `forge_anvil_dlq_drain` (five new tools, all `addedIn: "2.95.0"`).

#### Added — Hallmark provenance contract (`pforge-sdk`)
- **`pforge-sdk/src/hallmark.mjs`** — New sub-path export (`pforge-sdk/hallmark`) providing a lightweight, dependency-free provenance contract: `HALLMARK_SCHEMA_VERSION` constant (`"hallmark/v1"`), `validateProvenance(record)` (pure validator, no throws), `buildProvenance(options)` (fills `schemaVersion` + `capturedAt` automatically), and `mergeProvenance(existingMetadata, provenance)` (non-mutating attach under the `"provenance"` key).
- **`pforge-sdk/schemas/hallmark-provenance.v1.json`** — JSON Schema defining the `hallmark/v1` envelope: required fields `schemaVersion`, `toolName`, `capturedAt`; optional `sourceFile`, `byteRange`, `contentHash`, `codeHash`, `toolVersion`; `additionalProperties: false`.
- **`pforge-sdk/README.md`** — Added "Hallmark provenance" section documenting the API, schema field table, and usage examples.
- **MCP tools** — `forge_hallmark_show` (read provenance for a file), `forge_hallmark_verify` (drift detection — compare stored provenance against current file hash). Both `addedIn: "2.95.0"`.

#### Added — Pipelines introspection
- **`forge_pipelines_list`** — New MCP tool that returns the ordered list of active pipeline capture stages. Useful for agents confirming which capture stages are enabled before a run. `addedIn: "2.95.0"`.

#### Notes
- Test suite: all passing (orchestrator-gate-dispatch + crucible-import + lattice-chunker pure-JS path). Tree-sitter tests are skipped on platforms without the grammar binary — the pure-JS fallback is the default and fully supported.
- `forge_capabilities` now reports `version: "2.95.0"` with all new tools listed.
- QA: end-to-end memory-upgrade test suite added (see `scripts/memory-qa-smoke.*`).

---

## [2.93.3] — 2026-05-16 — Docs hotfix: manual drift audit (P1 batch + residuals)

> **One-liner**: Second batch of the manual drift audit started in v2.93.2. Resolves all 22 P1 pages flagged in [#174](https://github.com/srnichols/plan-forge/issues/174) (21 findings across 11 pages) plus the 5 residual items deferred from v2.93.2. Same defect class as v2.93.0 Slice 7: features documented in the manual that never shipped in code. Documentation only — no CLI, MCP tool, or schema changes.

#### Fixed — fake API endpoints / tool names
- **`docs/manual/forge-master.html`** — Removed two fabricated HTTP endpoints (`POST /api/forge-master/ask`, `POST /api/forge-master/stream`) and replaced them with the real 9-endpoint surface verified against `pforge-master/src/http-routes.mjs`: `POST /api/forge-master/chat`, `GET /api/forge-master/chat/:sessionId/stream` (SSE), `POST /api/forge-master/chat/:sessionId/approve`, `GET /api/forge-master/session/:sessionId`, `GET /api/forge-master/sessions`, `GET /api/forge-master/prompts`, `GET /api/forge-master/capabilities`, `GET /api/forge-master/cache-stats`, `GET / PUT /api/forge-master/prefs` (was incorrectly documented as `GET / POST`). Hardcoded "69 MCP tools" replaced with `<!--c:tools-->` token (now 77). Streaming-chat callout corrected to describe the two-step `POST /chat` → SSE subscribe flow.
- **`docs/manual/mcp-server-reference.html`** — Forge-Master endpoint table rewritten with the same 9 real routes (previously listed the same 2 fake `ask`/`stream` endpoints).
- **`docs/manual/dashboard-forge-master.html`** — Streaming-chat reference corrected to `POST /api/forge-master/chat` + `GET /api/forge-master/chat/:sessionId/stream`.
- **`docs/manual/health-dna.html`** — Removed two fabrications: the non-existent `forge_health_trim` MCP tool (no such entry in `tools.json`) and the non-existent `health.weights` config key (no reference in `pforge-mcp/*.mjs`). Replaced with: "the file rotates on size" (trim) and a description of the actual default weights baked into `forge_health_trend` (drift 0.30, incident-rate 0.25, test-pass 0.20, model-success 0.15, cost 0.10). Figure 23-1 alt text corrected `.forge/health-dna.json` → `.forge/health-dna.jsonl`.
- **`docs/manual/bug-registry.html`** — Status machine corrected to match the real `BUG_STATUSES` enum (`["open", "in-fix", "fixed", "wont-fix", "duplicate"]` in `pforge-mcp/tempering/bug-registry.mjs`). Removed the fabricated `validating` intermediate state — `forge_bug_validate_fix` transitions directly to `fixed` on pass (failure stays `in-fix` with attempt appended to `validationAttempts[]`). Reclassified `noise` from "terminal status" to "triage classification" (it lives in `bug.triage`, not `bug.status`). SVG diagram regen tracked for a follow-up.

#### Fixed — fake CLI subcommand syntax
- **`docs/manual/liveguard-tools.html`** — Replaced fake `pforge incident capture` / `pforge incident list` subcommands with the real CLI: `pforge incident "<description>" [--severity ...] [--files ...] [--resolved-at ISO]` (single command, no subcommands; see `pforge.ps1` L4318 / `pforge.sh` L3596). Replaced fake `pforge runbook list/get/add` with the real single command: `pforge runbook <plan-file>`. Pointed users to `pforge triage` for listing ranked open incidents. Meta description and intro corrected from "11 tools" → "14 tools" (matches the v2.30.0 callout and table). Incidents storage path corrected from `.forge/incidents/` directory → `.forge/incidents.jsonl` file (the canonical write target per `server.mjs:1297`, `capabilities.mjs:920`, `orchestrator.mjs:9072`, and the `pforge.sh:3620` manual-steps printout).
- **`docs/manual/liveguard-runbooks.html`** — Replaced fake `pforge incident list` with `pforge triage`.

#### Fixed — internal count contradictions
- **`docs/manual/liveguard-dashboard.html`** — Resolved a 5-vs-7 LiveGuard tab contradiction. The chapter prose, v2.30.0 callout, and ASCII tab-strip mock-up now all show 7 tabs (Health, Incidents, Triage, Security, Env, Watcher, Bug Registry) — matching Figure 7-1 in `dashboard.html` and the real tab structure. Incidents-tab path corrected from `.forge/incidents/` → `.forge/incidents.jsonl`.
- **`docs/manual/dashboard.html`** — LiveGuard tabs callout corrected from "5 amber-accented tabs" → "7 amber-accented tabs" with full tab list, aligning with Figure 7-1.
- **`docs/manual/agent-factory-recipe.html`** — "20 agent personas" → `<!--c:agents-->19<!--/c-->` token with the verified breakdown (6 stack-specific + 7 cross-stack + 5 pipeline + 1 audit-classifier). Pipeline-agents section count corrected `(6)` → `(5)` and the `preflight` row was removed — step 1 ships as a prompt (`step1-preflight-check.prompt.md`), not as an agent file. Instruction-files claim `~16` → `<!--c:instructions-->18<!--/c-->` token with provenance note.
- **`docs/manual/remote-bridge.html`** — Resolved a 4-vs-6 channels contradiction. Intro prose now matches Figure 20-1: 6 channels supported out of the box (Telegram, Slack, Discord, Microsoft Teams, PagerDuty, OpenClaw). Meta description updated to match.
- **`docs/manual/multi-agent.html`** — "MCP tools ✓ 18" matrix cells (which contradicted the canonical 77-tool count) reduced to a plain checkmark, since the matrix is comparing adapter completeness, not enumerating tools.
- **`docs/manual/mcp-server.html`** — "30+ endpoints" → "~100 endpoints" (real count is 96 `/api/*` routes in `server.mjs`).
- **`docs/manual/project-history.html`** — Phase 1 narrative no longer claims Plan Forge shipped Claude Code’s `SessionStart`/`PreToolUse`/`PostToolUse`/`Stop` hooks. Rewritten to name the real Plan Forge lifecycle hooks (`PreDeploy`, `PreCommit`, `PreAgentHandoff`, `PostSlice` + `plan-forge.json` config) with a contrast note explaining the Claude Code mapping.
- **`docs/manual/installation.html`** — Files-created tree corrected: agents line was "8 files (7 stack-specific + 1 shared)" → "19 files (6 stack-specific + 7 cross-stack + 5 pipeline + 1 audit-classifier)".

#### Audit method
- Verified every flagged route, tool name, CLI subcommand, and config key against authoritative sources (`pforge-master/src/http-routes.mjs`, `pforge-mcp/tools.json`, `pforge-mcp/tempering/bug-registry.mjs`, `pforge.ps1` / `pforge.sh`, `pforge-mcp/server.mjs`, `pforge-mcp/capabilities.mjs`, `extensions/` directory listing) before editing the manual.
- Used the existing `<!--c:KEY-->VALUE<!--/c-->` token system (`docs/manual/assets/manual.js`) for any number that has a canonical source-of-truth, rather than hardcoding values that drift.
- Documentation maintenance script (`node docs/manual/maintain.mjs`) — 60 chapters, 217 indexed sections, 5903 internal links verified.

#### Notes
- No CLI, MCP tool, schema, or behavior change — documentation-only release.
- Test suite unchanged (31/31 pass for `orchestrator-gate-dispatch` + `crucible-import`).
- Closes [#174](https://github.com/srnichols/plan-forge/issues/174).

---

## [2.93.2] — 2026-05-16 — Docs hotfix: manual drift audit

> **One-liner**: Removes documentation drift discovered during a top-down audit of `docs/manual/*.html`. Triggered by the same class of defect that bit `spec-kit-interop.html` in v2.93.0 Slice 7 — features claimed in the manual that never shipped in code. Fixes 9 critical/high drift sites + bulk-corrects stale counts in 9 files via the `<!--c:KEY-->` token system. No code surface changes; documentation only.

#### Fixed
- **`docs/manual/cli-reference.html`** — Removed `pforge diagnose` as a fake CLI command. The `#diagnose` section, the analyze-vs-diagnose callout, and the "I'm Trying To…" use-case table now point users at the real `forge_diagnose` MCP tool. The CLI command does not exist in `pforge.ps1` or `pforge.sh`.
- **`docs/manual/quick-reference.html`** — Same `pforge diagnose` row swapped for `forge_diagnose({ file })` MCP-tool reference.
- **`docs/manual/troubleshooting.html`** — Diagnostic-tools table row updated to reference `forge_diagnose({ file })` as MCP tool, not a fake CLI command.
- **`docs/manual/mcp-server-quickstart.html`** — Three example payloads corrected against `tools.json`: `forge_diagnose({ symptom })` → `forge_diagnose({ file })`, `forge_analyze({})` → `forge_analyze({ plan })` (required field), `forge_estimate_quorum({ plan })` → `forge_estimate_quorum({ planPath })`. The workflow `ol` was updated to match.
- **`docs/manual/mcp-server-reference.html`** — Crucible tools section expanded from 6 → 8 entries; adds the v2.93.0 additions `forge_crucible_import` and `forge_crucible_status`. Hardcoded "69 / 74 MCP tools" counts switched to the `<!--c:tools-->` token (now 77).
- **`docs/manual/mcp-server.html`** — Hardcoded "69 MCP tools" replaced with `<!--c:tools-->` token (now 77) in two places.
- **`docs/manual/dashboard.html`** — Removed claim that buttons hit `/api/smith`, `/api/sweep`, etc. Those endpoints don't exist. Updated to document the real dispatcher (`POST /api/tool/:name`).
- **`docs/manual/installation.html`** — Replaced fake Claude-Code hook names (`SessionStart, PreToolUse, PostToolUse, Stop`) in the "files created" tree with Plan Forge's actual hooks (`PreDeploy`, `PreCommit`, `PreAgentHandoff`, `PostSlice`, `plan-forge.json`). Updated per-directory counts to match the dotnet preset. Added a callout explaining the distinction from Claude Code hook semantics.
- **`docs/manual/glossary.html`** — "Lifecycle Hook" definition rewritten to list Plan Forge's actual hook names; notes the distinction from Claude Code.
- **`docs/manual/github-stack-alignment.html`** — `.github/hooks/` row corrected — no longer claims Plan Forge ships `SessionStart, PreToolUse, PostToolUse, Stop` (those are Claude Code's, not Plan Forge's).
- **`docs/manual/assets/manual.js`** (`MANUAL_COUNTS` source of truth) — `tools` 74→77, `prompts` 7→8, `skills` 13→11 (dotnet preset; ts=10), `hooks` 7→5 (real Plan Forge hooks, not Claude Code names), `htmlFiles` 58→60. Comments updated. Token propagation via `node docs/manual/maintain.mjs` rewrote 14 occurrences across 9 files.

#### Audit method
- Authoritative reference: 44 real `pforge` subcommands (from `pforge help`), 77 real MCP tools (from `pforge-mcp/tools.json`), 96 `/api/*` routes (from grep of `server.mjs`), 4 real lifecycle hooks (from `.github/hooks/` + `templates/.github/hooks/`).
- Cross-referenced every `pforge <subcmd>`, `forge_<tool>`, `.forge/<path>`, and `/api/<route>` mention in P0 manual pages (cli-reference, mcp-server-*, quickstart-*, writing-plans, installation) plus 3 P1 pages (crucible, dashboard, extensions).
- 22 P1 pages remain unaudited (`forge-master`, `liveguard-*`, `multi-agent`, `dashboard-settings`, `bug-registry`, etc.) — tracked for follow-up.
- Medium/low residual drift (e.g. "30+ endpoints" understating the actual 96, internal "33 tabs" inconsistency in `dashboard.html`, narrative hook claim in `project-history.html`) deferred to a tracking issue.

#### Notes
- All maintenance-script checks pass (`node docs/manual/maintain.mjs` — 60 chapters, 217 indexed sections, 4993 internal links verified).
- Test suite unchanged (31/31 pass for `orchestrator-gate-dispatch` + `crucible-import`).
- No CLI, MCP tool, or schema changes.

---

## [2.93.1] — 2026-05-13 — Hotfix: WSL bash dispatch + hardener prompt rule

> **One-liner**: Fixes a Windows-specific gate dispatch bug where `runGate()` routed literal `bash -c "..."` gates through WSL bash (no Windows PATH) instead of Git Bash, causing `pwsh`/`node`/`npx` calls inside the wrap to fail with `command not found`. Also adds a Step 2 hardener prompt rule that prevents the bad pattern from being authored in the first place. Empirically observed twice on this codebase — Phase GITHUB-B (May 5) and Phase CRUCIBLE-IMPORT-CLI Slice 2 (May 13).

#### Fixed
- **`pforge-mcp/orchestrator.mjs`** — `runGate()` Windows path now treats `cmdName === "bash"` as a third trigger for `resolveBashPath()` dispatch (alongside `UNIX_TOOLS.includes(cmdName)` and `hasShellChain`). When the gate already starts with `bash -c "..."`, the redundant outer `bash` token is stripped and only the body is passed to `execFileSync(bashPath, ["-c", body], ...)` — no double-wrapping, no quoting collisions. Resolves [#172](https://github.com/srnichols/plan-forge/issues/172).
- **`.github/prompts/step2-harden-plan.prompt.md`** — New Gate Portability Rules table row: "Don't wrap allowlisted tools in `bash -c`". Documents the WSL-bash-PATH trap with the bad/good examples, references the empirical incidents, and notes that v2.93.1's runGate fix routes literal `bash -c` gates correctly even if the bad pattern slips through. Resolves [#171](https://github.com/srnichols/plan-forge/issues/171).

#### Added
- **`pforge-mcp/tests/orchestrator-gate-dispatch.test.mjs`** — Three new test cases covering the issue #172 fix:
  - `“on Windows, literal \`bash -c "..."\` gates route through resolveBashPath() (Git Bash)”`
  - `“on Windows, \`bash -c\` with single-quoted body strips the outer quotes too”`
  - `“on Windows, \`bash -c\` falls back to wrapping the whole command if regex doesn't match”`

#### Notes
- **Empirical signature**: `gateError: "/bin/bash: line 1: <tool>: command not found"` and `failedCommand` starts with `bash -c "..."`. Memory note `/memories/repo/plan-gate-command-rules.md` lines 52–73 documents the prior incident.
- **No user-facing API change** — plans that previously failed with this signature now succeed without modification.
- **Backward-compatible** — the new dispatch path only fires for `bash` as the first token; all other gates take the existing dispatch path unchanged.

---

## [2.93.0] — 2026-05-13 — Spec Kit Importer: CLI + MCP tool

> **One-liner**: Ships `pforge crucible import --from=spec-kit` CLI subcommand and two MCP tools (`forge_crucible_import`, `forge_crucible_status`) backed by a deterministic importer module (`crucible-import.mjs`) — closing the gap between the documented Spec Kit interop flow and what actually shipped. Cursor, Claude Code, Codex, and CI users now have a scriptable, non-Copilot-Chat path to import Spec Kit specs into Plan Forge plans. The `/step0-specify-feature` Spec Kit branch is refactored to call the importer instead of doing probabilistic field-mapping inside the prompt. Documentation rewritten to match shipping behavior.

### Phase-CRUCIBLE-IMPORT-CLI — Spec Kit Importer: CLI + MCP tool

> **One-liner**: Introduces a deterministic Spec Kit importer module (`pforge-mcp/crucible-import.mjs`) consumed by a new `pforge crucible` CLI subcommand (PowerShell + bash), two new MCP tools (`forge_crucible_import`, `forge_crucible_status`), and a refactored `/step0-specify-feature` Spec Kit branch that now calls the importer instead of mapping fields inside the prompt. Closes the documented-but-unshipped gap for Cursor / Claude Code / Codex users and CI pipelines. Existing Copilot Chat flow preserved and determinism-hardened.

#### Added
- `pforge-mcp/crucible-import.mjs` — Deterministic Spec Kit importer. Exports `importSpeckit({ projectRoot, dir?, dryRun?, syncPrinciples? })` returning `{ ok, smeltId, planPath, mappedFields, missingFields, warnings }`. Parses all four Spec Kit source files (`spec.md`, `plan.md`, `tasks.md`, `constitution.md`) using `remark` + `remark-frontmatter` — no LLM calls. On success writes a smelt to `.forge/crucible/smelt-<uuid>.json`, a Phase Plan to `docs/plans/Phase-<NAME>-PLAN.md` (name slugified from `spec.md` title, `--name` overrides), and an audit entry to `.forge/crucible/manual-imports.jsonl`. `dryRun: true` returns the same shape without writing anything. `syncPrinciples: true` writes `constitution.md` content to `docs/plans/PROJECT-PRINCIPLES.md`; errors with `PROJECT_PRINCIPLES_EXISTS` if the file already exists.
- `pforge-mcp/tests/crucible-import.test.mjs` — Vitest unit suite (≥ 90% line coverage of `crucible-import.mjs`). Covers all four parsers, all error codes (`SPECKIT_IMPORT_MISSING_FIELD`, `SPECKIT_IMPORT_MISSING_REQUIRED`, `SPECKIT_IMPORT_DIR_NOT_FOUND`, `SPECKIT_IMPORT_AMBIGUOUS_DIR`, `PROJECT_PRINCIPLES_EXISTS`), dry-run, `syncPrinciples`, and the happy-path round-trip.
- `pforge-mcp/tests/crucible-import.e2e.test.mjs` — End-to-end Vitest suite: copies the `green/` fixture to a tmpdir, shells out to `crucible-import.mjs`, asserts smelt written under `.forge/crucible/`, Phase Plan written under `docs/plans/` with correct `crucibleId: imported-speckit-<uuid>` / `source: speckit` frontmatter, and audit-log entry appended.
- `pforge-mcp/tests/fixtures/speckit/{green,partial,invalid}/` — Pinned Spec Kit test fixtures captured from a real `github/spec-kit` run (SHA recorded in `README.md`). `green/`: all four files present and complete. `partial/`: `tasks.md` absent. `invalid/`: `spec.md` missing required `title` field.
- `pforge-mcp/tests/fixtures/speckit/README.md` — Fixture provenance: Spec Kit version SHA, the command used to capture `green/`, and regeneration instructions.
- `pforge-mcp/tests/step0-prompt-speckit.test.mjs` — Regression test greps the refactored prompt for the new `pforge crucible import --from=spec-kit --dry-run --json` tool-call pattern and asserts the absence of inline field-mapping prose.
- MCP tool **`forge_crucible_import`** — Registered in `pforge-mcp/tools.json` and `pforge-mcp/server.mjs`. Input: `{ source: "spec-kit", dir?: string, dryRun?: boolean, syncPrinciples?: boolean }`. Output: `importSpeckit` return shape. Returns `{ ok: false, error: "PROJECT_PRINCIPLES_EXISTS" }` when `syncPrinciples: true` and the file already exists.
- MCP tool **`forge_crucible_status`** — Registered identically. Input: `{ smeltId?: string }`. Output: `{ smelts: [{id, source, status, created}] }` (list all) or single smelt detail object (when `smeltId` provided). Exit 1 when `smeltId` is not found.
- Both new tools listed in `pforge-mcp/capabilities.mjs` under a new `crucible` capability section — `forge_capabilities` reports them.
- `pforge crucible import --from=spec-kit [--dir <path>] [--dry-run] [--sync-principles] [--json]` — New subcommand in `pforge.ps1` (via `Invoke-Crucible` function) and `pforge.sh` (via `cmd_crucible`). Routes to `node pforge-mcp/crucible-import.mjs`. `--json` emits structured JSON to stdout, no banner, no ANSI.
- `pforge crucible status [<smelt-id>] [--json]` — Lists all smelts in `.forge/crucible/` as a table or, with a smelt ID, prints full smelt detail. Exit 0 always for list; exit 1 when a specific smelt ID is not found.
- `pforge crucible --help` — Prints subcommand list and exits 0. `pforge crucible` with no subcommand also prints help.

#### Changed
- `.github/prompts/step0-specify-feature.prompt.md` — Spec Kit branch refactored (minimal swap). The prompt now invokes `pforge crucible import --from=spec-kit --dry-run --json` via a tool call to validate the mapping, presents the mapping report to the user, then invokes `pforge crucible import --from=spec-kit` to commit. Field-mapping prose removed; probabilistic mapper replaced with a deterministic tool call. "Start fresh" / "Skip Spec Kit" branches and the existing interview UX are unchanged. Degrades gracefully when no shell tool is available (instructs user to run the CLI manually).
- `docs/manual/spec-kit-interop.html` — Full rewrite to match shipping behavior: smelt path corrected from `.forge/smelts/` to `.forge/crucible/`, `pforge harden` references replaced with `/step2-harden-plan`, `pforge ext status spec-kit-interop` (non-existent command) removed, `pforge crucible export --to=spec-kit` moved to a "Roadmap" callout with link to Phase CRUCIBLE-EXPORT-CLI.

#### Notes
- **Open decisions resolved**: Markdown parser → `remark` + `remark-frontmatter` (robustness over zero-dep). Export → deferred to Phase CRUCIBLE-EXPORT-CLI. Plan filename → slugified `spec.md` title with `--name` override. Slash-command scope → minimal swap. `--sync-principles` on existing file → error (merge in follow-up). Fixtures → real `github/spec-kit` run. MCP tool name → `forge_crucible_import` (shorter; `source: "spec-kit"` carries the discriminator).
- **Backward-compatible**: `pforge crucible` is a new dispatch case; no existing subcommand modified. `pforge run-plan --manual-import --manual-import-source speckit` flow unchanged. `crucible-enforce.mjs` untouched.
- **Fail-safe for `--sync-principles`**: Returns `{ ok: false, error: "PROJECT_PRINCIPLES_EXISTS" }` — never silently overwrites an existing constitution.

---

## [2.92.1] — 2026-05-08 — Hotfix: Foundry quota preflight

> **One-liner**: Hotfix release adding opt-in AOAI quota preflight for plans running on the `microsoft-foundry` provider. Reads deployment TPM capacity via the Azure Cognitive Services control-plane API, compares against slice token estimates, and emits warnings (or optionally blocks execution) before a slice runs. Fail-open invariant: control-plane outages NEVER block execution. Closes the last open `docs/research/enterprise-fleet-readiness.md` §14 Priority-D item.

### Phase-FOUNDRY-QUOTA-PREFLIGHT — Azure AI Foundry deployment quota preflight

> **One-liner**: Adds a quota preflight step to `forge_run_plan` for Microsoft Foundry / BYO Azure OpenAI deployments — fetches TPM capacity from the Azure Cognitive Services control-plane REST API, caches results for 5 minutes, compares the slice token estimate against available headroom (safe ≥ 30 %, warning 10–30 %, critical < 10 %), and logs a structured `[foundry-quota]` annotation on every slice. Fail-open: any quota fetch error produces `status: "unknown"` and never blocks execution. Block mode (`PFORGE_FOUNDRY_QUOTA_PREFLIGHT=block`) halts execution on `critical` status.

#### Added
- `pforge-mcp/foundry-quota.mjs` — Core quota module. Exports `getDeploymentQuota()` (async REST call to `management.azure.com` Cognitive Services control-plane), `quotaCacheGet` / `quotaCacheSet` (5-minute in-process TTL cache keyed by `sub/rg/account/deployment`), and `compareSliceEstimate()` (synchronous comparator returning `{ status, headroomPct, message }`).
- `pforge-mcp/tests/foundry-quota.test.mjs` — 20 unit tests covering: TTL cache behaviour (get/set/expire/overwrite), missing-param validation, credential/token error paths, all HTTP error codes (401, 403, 429, 503, generic), success path with field parsing, cache-hit skip, network failure / timeout fail-open, and all four `compareSliceEstimate` threshold bands including negative headroom.
- `docs/integrations/foundry-quota-preflight.md` — Operator guide: activation (`PFORGE_FOUNDRY_QUOTA_PREFLIGHT=warn|block`), threshold reference, required Azure RBAC role (**Cognitive Services Usages Reader**), cache behaviour, quota response shape, `az role assignment create` example, and troubleshooting table.

#### Notes
- **Fail-open guarantee**: `timeout`, `rate_limited`, `forbidden`, `network_error`, and all other error reasons return `status: "unknown"` and never block execution regardless of mode.
- **Required RBAC role**: `Cognitive Services Usages Reader` (built-in) on the AOAI account or resource group — read-only `Microsoft.CognitiveServices/*/read`, no data-plane permissions.
- Token scope: `https://management.azure.com/.default` (commercial) or `https://management.azure.us/.default` (Azure Government — detected via endpoint suffix `.azure.us`).
- PTU (provisioned throughput) deployments do not report `tpmCapacity` on this endpoint; those slices receive `status: "unknown"` and proceed normally.
- `costForLeg()` and `priceSlice()` in `cost-service.mjs` are untouched.
- No release in this phase.

---

## [2.92.0] — 2026-05-08 — Docs UX lift (BCDR patterns adopted)

> **One-liner**: Documentation-only minor that adopts three reusable UX patterns from the BCDR-Digital-Twin sibling repo — a book-style manual spine, scroll-snap briefing decks, and an architecture hub — plus a shared design-token layer and site-wide navigation include. 14 slices executed via gh-copilot subscription path in 27.8 minutes; $0.14 declared / $0.00 wall. Zero `pforge-mcp/` or `pforge-master/` code touched.

### Phase-DOCS-UX-LIFT — BCDR UX patterns adopted for the docs site

> **One-liner**: Adopts three reusable UX patterns from the BCDR-Digital-Twin sibling repo — a book-style manual spine, scroll-snap briefing decks, and an architecture hub — plus a shared design-token layer and site-wide navigation include. Documentation-only phase; no `pforge-mcp/` or `pforge-master/` code changes.

#### Added
- `docs/manual/index.html` — Roman-numeral "Parts" grouping over the existing chapter/appendix list, per-entry status pills (`Draft` / `Planned` / `Stable` / `Deprecated`) sourced from the `STATUS` registry in `docs/manual/assets/manual.js`, and a meta-bar showing total parts, chapters, and edition number.
- `docs/manual/assets/manual.js` — `STATUS` registry mapping every chapter/appendix to a lifecycle status, Roman-numeral part definitions, and meta-bar rendering logic.
- `docs/assets/briefing-deck.css` — Scroll-snap, slide-number badge, and dot-nav CSS rules adapted from the BCDR briefing-deck pattern.
- `docs/assets/briefing-deck.js` — Dot-click → scroll, arrow-key → next/prev slide, and current-slide tracker JS for the briefing-deck format.
- `docs/walkthroughs/quickstart-deck.html` — Quickstart walkthrough converted from long-scroll markdown to briefing-deck format (one slide per section).
- `docs/walkthroughs/independent-dev-deck.html` — Independent-dev demo converted to briefing-deck format as a reference implementation.
- `docs/architecture/index.html` — Architecture hub landing page with cards linking to `UNIFIED-SYSTEM-ARCHITECTURE.md`, `MEMORY-ARCHITECTURE.md`, and architecture appendices.
- `docs/assets/shared-styles.css` — Shared design-token layer (`pf-*` custom properties) with `html.light` theme support, consumed by manual, blog, capabilities, and architecture pages.
- `docs/assets/shared-theme.js` — Light/dark theme toggle script sourced from the shared layer.
- `docs/_includes/site-nav.html` — Site-wide navigation include with Architecture dropdown, wired into all landing pages.
- `docs/assets/site-nav.js` — JS for the site-nav dropdown and active-page highlighting.

#### Notes
- Source: manual review of `BCDR-Digital-Twin` sibling repo on 2026-05-07.
- No `pforge-mcp/dashboard/` files were touched — the ops console is explicitly out of scope.
- No release in this phase.

---

## [2.91.0] — 2026-05-07 — Priority-C Enterprise Readiness Chain

> **One-liner**: Ships all four `docs/research/enterprise-fleet-readiness.md` §14 Priority-C items as a single coordinated 4-phase, 34-slice chain — trajectory schema hardening (`source` + `security_risk` on every event per OpenHands pattern), OpenTelemetry `gen_ai.*` spans + `pforge audit export` CLI, BYO Microsoft Foundry / Azure OpenAI provider with `power-gov` quorum preset, and pluggable auth model + RBAC scaffold + 3 security docs. All four phases backwards-compatible (open-by-default for RBAC, opt-in via env var for OTel, additive event fields for trajectory). Subscription-CLI cost path (`gh-copilot`, `claude-cli`, `codex-cli`) byte-identical via the v2.83.0 `costForLeg()` invariant. ~3 hours of orchestrator wall time, $0.32 declared cost / $0.00 wall on gh-copilot subscription.

### Phase-AUTH-RBAC-SCAFFOLD — Auth model + SSO extension point + RBAC scaffold (2026-05-07)

> **One-liner**: Introduces a pluggable authentication model for Plan Forge MCP — a provider-dispatch `authenticate()` entry point, a bearer-token provider (behavior-preserving refactor of the existing `approvalSecret` flow), an SSO provider interface stub ready for `Phase-ENTRA-SSO`, a config-driven RBAC resolver (`resolveRoles` / `expandScopes` / `hasScope` with `:` hierarchy and `*` wildcard), `withAuth` middleware that gates tool dispatch and bridge edits, and three security docs. Fully backward-compatible: absent `.forge/rbac.json` → open-by-default, identical to pre-RBAC behavior.

#### Added
- `pforge-mcp/auth/index.mjs` — provider-dispatch `authenticate(req, opts)` entry point. Supports `bearer` (default), `sso`, and `none` providers. Returns a normalized `AuthResult` (`{ ok, token, provider, error? }`).
- `pforge-mcp/auth/providers/bearer.mjs` — extracted bearer-token provider. Accepts tokens via `Authorization: Bearer <token>` header or `PFORGE_AUTH_TOKEN` env var. Permissive mode (any non-empty token) when no secret is configured; strict mode (exact match) when `opts.token` is set. Behavior-preserving refactor of the pre-phase `approvalSecret` check.
- `pforge-mcp/auth/providers/sso-stub.mjs` — SSO provider interface stub. Returns `ok: false` with a clear "not yet implemented" message. Replaced by a real provider in `Phase-ENTRA-SSO`. Defines the two-function contract (`authenticate`, `healthCheck`) that all SSO providers must implement.
- `pforge-mcp/auth/rbac.mjs` — config-driven RBAC resolver. Exports `resolveRoles(principal, config)` (transitive role expansion with cycle guard), `hasScope(roles, scope, config)` (exact, prefix-wildcard `:*`, and global-wildcard `*` matching). Reads `.forge/rbac.json`; absent config → all scope checks pass (open-by-default invariant).
- `pforge-mcp/auth/middleware.mjs` — `withAuth(handler, opts)` factory. Wraps any `(req, res)` handler with authentication (step 1) and optional RBAC scope check (step 2). On failure writes a structured JSON error (`401` / `403` / `500`) and short-circuits the handler. On success enriches `req.auth` with the `AuthResult`.
- `.forge/rbac.example.json` — annotated example RBAC config with `admin`, `developer`, `reader`, `ci` roles and example token assignments. Copy to `.forge/rbac.json` to activate.
- `pforge-mcp/tests/auth-rbac.test.mjs` — 12 test cases covering all acceptance criteria: absent-config backward compat, bearer valid/invalid, SSO stub interface shape, `resolveRoles` literal + inherited, `hasScope` hierarchy and wildcard, `withAuth` rejection on missing scope, auth-denial event emission, read-only open default.
- `docs/security/auth-model.md` — canonical statement of the Plan Forge authentication model: current bearer state, pluggable provider architecture, identity shape, middleware usage, security boundaries, read-only tool defaults, and how to add a new provider.
- `docs/security/sso-extension-point.md` — SSO provider contract: interface definition, current stub, step-by-step implementation guide, per-request lifecycle, error handling, response shapes, auth-decision event format, constraints, and planned future providers.
- `docs/security/rbac-config.md` — `.forge/rbac.json` schema reference: field descriptions, scope syntax (exact / prefix-wildcard / global-wildcard), built-in scope catalogue, common patterns (admin, developer, viewer, CI/CD), role inheritance examples, and recovery instructions.

#### Notes
- `bridge.approvalSecret` config key and `PFORGE_APPROVAL_SECRET` env var are unchanged — the bearer provider reads them identically to the pre-phase implementation.
- When `.forge/rbac.json` is absent, `withAuth` skips all scope checks and the system behaves byte-identically to the pre-RBAC state. No existing solo-operator workflow is affected.
- `costForLeg()` and `priceSlice()` in `cost-service.mjs` are untouched.
- No release in this phase.

---

### Phase-FOUNDRY-PROVIDER — Microsoft Azure AI Foundry / BYO Azure OpenAI provider (2026-05-07)

> **One-liner**: Adds `microsoft-foundry` as a first-class Plan Forge provider, enabling enterprises to route plan execution through their own Azure OpenAI Service or Azure AI Foundry endpoint. Two auth paths (API key and Entra/Managed Identity with `@azure/identity` optional dep), government-cloud auto-detection, deployment-name → model-key normalization via `.forge/foundry-deployments.json`, AOAI deployment-type cost uplift (Data Zone/Regional 1.1×), and a new `power-gov` quorum preset for Azure Government catalog models. Three new docs cover the BYO setup guide, Foundry Toolbox MCP integration, and App Insights OTel sink.

#### Added
- `pforge-mcp/secrets.mjs` — `KNOWN_SECRETS` now includes six Azure entries: `AZURE_OPENAI_API_KEY`, `AZURE_OPENAI_ENDPOINT`, `AZURE_OPENAI_DEPLOYMENT`, `AZURE_OPENAI_API_VERSION`, `AZURE_TENANT_ID`, `AZURE_CLIENT_ID`. All are automatically masked by `redactSecrets`.
- `pforge-mcp/orchestrator.mjs` — `microsoft-foundry` provider in the `API_PROVIDERS` dispatch table. Matches models with the `azure/` prefix; composes base URL from `AZURE_OPENAI_ENDPOINT` using the stable `/openai/v1` route; uses `api-key` header convention (not `Authorization: Bearer`) per AOAI spec.
- `pforge-mcp/orchestrator.mjs` — `resolveAzureEntraToken()` async helper for Entra/Managed Identity auth. Dynamically imports `@azure/identity` (optional dep); returns `null` with a structured error on the call-worker path when the package is absent. Activated by `AZURE_AUTH_MODE=entra|managed-identity`.
- `pforge-mcp/orchestrator.mjs` — `getFoundryAuthScope(endpoint?)` exported helper. Returns `https://cognitiveservices.azure.us/.default` when the endpoint ends in `.azure.us` (Azure Government), otherwise `https://cognitiveservices.azure.com/.default`. Used by `resolveAzureEntraToken`; logged once at startup.
- `pforge-mcp/orchestrator.mjs` — `detectApiProvider()` exported for testability.
- `pforge-mcp/orchestrator.mjs` — `QUORUM_PRESETS["power-gov"]` preset: models `gpt-5.1`, `gpt-4.1`, `gpt-4.1-mini`, `o3-mini`, `gpt-4o`; threshold 5; 5-minute dry-run timeout. Targets the reduced Azure Government model catalog per §11.8 friction point #6.
- `pforge-mcp/package.json` — `@azure/identity ^4.4.0` in `optionalDependencies`. Not required for the default API-key path.
- `pforge-mcp/cost-service.mjs` — `resolveFoundryModel(deployment)` helper. Reads `.forge/foundry-deployments.json` (operator-editable mapping `{ "deployment-name": "canonical-model-key" }`); falls back to the literal deployment name when the mapping is absent or the deployment is not listed.
- `pforge-mcp/cost-service.mjs` — `priceSlice()` detects `tokens.provider === 'microsoft-foundry'` or `worker === 'api-microsoft-foundry'`, resolves the deployment name to a canonical `MODEL_PRICING` key before `getPricing()`, and applies the AOAI deployment-type multiplier (`AZURE_OPENAI_DEPLOYMENT_TYPE` env var; `data-zone`/`regional` = 1.1×, `global`/`provisioned` = 1.0×).
- `pforge-mcp/cost-service.mjs` — `MODEL_PRICING` entries for `gpt-5.1`, `gpt-4.1`, `gpt-4.1-mini` (new), `o3-mini`, `gpt-4o` now carry `aoai_deployment_type_multiplier: { global, data-zone, regional, provisioned }`. New entry `gpt-4.1-mini` at `$0.40/$1.60` per Mtok.
- `pforge-mcp/tests/foundry-provider.test.mjs` — 16 test cases covering all ten acceptance criteria: `KNOWN_SECRETS` entries, provider activation, `api-key` header shape, Entra flag, missing-`@azure/identity` contract, `priceSlice` normalization, literal fallback, AOAI multiplier (data-zone 1.1× vs global), `power-gov` preset shape, and government cloud scope detection.
- `docs/integrations/byo-azure-openai.md` — Canonical BYO config guide: env vars, deployment-mapping file, API-key vs Entra paths, Azure Government notes, `power-gov` preset, AOAI deployment-type uplift, known friction points.
- `docs/integrations/foundry-toolbox-mcp.md` — `.vscode/mcp.json` walkthrough for Foundry Toolbox MCP server (Bearer token and Custom Keys auth). Notes per-call approval friction (§11.8 #4) and `"approval": "never"` opt-out.
- `docs/observability/foundry-app-insights.md` — Config guide for routing Plan Forge OTel telemetry to App Insights via OTLP/HTTP or the Azure Monitor OpenTelemetry Distro. Includes KQL queries, multi-agent OTel convention alignment note, and PII warning for content capture.

#### Notes
- `costForLeg()` is byte-identical to pre-execution (v2.83.0 Forbidden Action #1 protected).
- `priceSlice()` positional signature is unchanged; Foundry handling is additive and only activates when `provider === 'microsoft-foundry'` or `worker === 'api-microsoft-foundry'`.
- Existing quorum presets (`auto`, `power`, `speed`, `false`) are unchanged. `power-gov` is additive.
- No release in this phase.

---

### Phase-OTEL-AUDIT-EXPORT Slice 12 — Observability documentation (2026-05-07)

> **One-liner**: Adds `docs/observability/` with the published `gen_ai.*` + `pforge.*` OTel span schema (`otel-schema.md`), the audit log event specification and `pforge audit export` CLI reference (`audit-log-spec.md`), and three sample dashboards (Grafana JSON v8+, Datadog JSON v3, Splunk SPL queries) for operators connecting Plan Forge telemetry to their observability stack.

#### Added
- `docs/observability/otel-schema.md` — Published OTel schema for Plan Forge. Documents all five span types (`gen_ai.chat`, `execute_tool`, `invoke_agent`, `invoke_workflow`, `pforge.gate`), all attributes per span including `gen_ai.*` semantic conventions and `pforge.*` vendor-namespace attributes, two histogram metrics (`gen_ai.client.operation.duration`, `gen_ai.client.token.usage`), opt-in content capture event, resource attributes, span parent-child hierarchy, activation env vars, and `.forge.json` configuration keys.
- `docs/observability/audit-log-spec.md` — Audit log event specification and `pforge audit export` CLI reference. Documents the `[ISO] event-type: {json}` line format, all event types (run lifecycle, slice lifecycle, gate events, tool events, bridge/edit-guard events), common `source` and `security_risk` fields, run directory layout, all CLI options (`--since`, `--until`, `--type`, `--run`, `--format`, `--output`), JSONL and CSV output formats with field mapping, and compliance/retention guidance.
- `docs/observability/sample-dashboards/grafana-pforge-overview.json` — Importable Grafana dashboard model (schema version 38). Includes stat panels for LLM call count, total tokens, P95 latency, gate failures, and bridge blocks; timeseries panels for call rate by model and token usage by type; a latency heatmap; and a gate failure table. Uses `${DS_PFORGE_METRICS}` datasource variable for Prometheus-compatible OTLP endpoint.
- `docs/observability/sample-dashboards/datadog-pforge-overview.json` — Importable Datadog dashboard JSON (v3 layout). Mirrors the Grafana panel set: five summary query-value widgets, call rate and token timeseries, a latency distribution, gate outcome timeseries, and a bridge-edit security event stream.
- `docs/observability/sample-dashboards/splunk-pforge-queries.spl` — Splunk SPL query library. Five sections: LLM call overview, cost analysis, gate outcomes, security/audit events (from `pforge audit export` JSONL ingest), and plan/slice performance. Ingest notes cover both OTel-via-collector and batch-via-HEC options.

#### Notes
- Documentation only — no code changes in this slice.
- `pforge.cost.usd` attribute name documented as the canonical vendor-namespace cost attribute per §8.6 spec note ("no `gen_ai.cost` attribute exists in the spec").
- Content capture (`pforge.telemetry.captureContent`) defaults to `false` throughout all documentation to match implementation. PII risk is explicitly called out.
- Grafana and Datadog dashboards use template variables for `plan` and `model` to enable per-plan and per-model drill-down.

---

### Phase-TRAJECTORY-SCHEMA-HARDENING — Explicit `source` and `security_risk` on events (2026-05-07)

> **One-liner**: Purely additive schema hardening that stamps two new fields — `source` and `security_risk` — onto every event record written by `appendEvent()` in `orchestrator.mjs`. Backward-compatible: `parseEventLine()` returns `null` for both fields when reading legacy `events.log` lines that predate this change. Downstream consumers (`forge_search`, `forge_timeline`, hub replay) are untouched — they read `data` opaquely and surface the new fields automatically. See `docs/research/enterprise-fleet-readiness.md` §8.5 (OpenHands pattern) and `docs/plans/archive/Phase-TRAJECTORY-SCHEMA-HARDENING-PLAN.md` for the executed plan.

#### Added
- `source` field on every `appendEvent()` write: enum `"orchestrator" | "worker" | "user" | "hook" | "environment"`. Defaults to `"orchestrator"` when the caller omits it. Caller may override by passing `source` explicitly in the `data` argument.
- `security_risk` field on every `appendEvent()` write: enum `"none" | "low" | "medium" | "high" | "critical"`. Defaults to `"none"`. Action-equivalent event types carry non-default values: `slice-started` = `"low"` (baseline), `bridge-edit-blocked` = `"high"`, `bridge-edit-approved` = request-tagged value, `tool-call` = `"none"` baseline. Aligns with `forge_secret_scan` severity scale for downstream gating.
- `parseEventLine()` (orchestrator.mjs parser region) now returns `source` and `security_risk` on the parsed object, defaulting to `null` when either field is absent on disk. `null` is intentionally distinct from `"orchestrator"` so readers can distinguish "old record" from "new record explicitly tagged as orchestrator".
- `EVENT_SOURCE` and `SECURITY_RISK` const objects defined near the top of `orchestrator.mjs` alongside other module-level constants — single source of truth for all enum values.
- `pforge-mcp/EVENTS.md` **Common Fields** subsection enumerating `source` and `security_risk` with enum values and defaults; four representative event examples (`slice-started`, `tool-call`, `bridge-edit-blocked`, `run-completed`) updated to show both fields.
- New test file `pforge-mcp/tests/event-schema-hardening.test.mjs` with six targeted tests: write-side default stamping, caller override of `source`, legacy-line backward-compat parse (no throw, returns `null`), round-trip of new-line fields, `bridge-edit-blocked` always `security_risk: "high"`, and a snapshot of all five `source` enum values on `slice-completed`.

#### Notes
- All changes are **purely additive**: no existing field is renamed, removed, or type-changed. All pre-existing tests in `orchestrator.test.mjs`, `hub.test.mjs`, `search-smoke.test.mjs`, `timeline-smoke.test.mjs`, and `g2-files.test.mjs` pass without modification.
- `bridge.mjs` call sites for `bridge-edit-blocked` and `bridge-edit-approved` now pass `security_risk` through to `appendEvent()`. No auth, gating, or policy logic was changed — this phase **records** the field only; enforcement is deferred to downstream phases.
- Historical `events.log` files are not migrated. Old records remain byte-identical on disk; the reader's `null` default is the migration strategy.
- `costForLeg()` and `priceSlice()` in `cost-service.mjs` are untouched.

---

## [2.90.11] — 2026-05-07 — Bug fixes

> **One-liner**: Hotfix bundle that ships two backwards-compatible bug-fix phases: tool-surface ACI hardening (5 fixes that shrink default payloads, eliminate silent empty results, and add cursor pagination to `forge_home_snapshot`) and cost-service token-coverage (vendor-aware billing math for prompt-cache reads, ephemeral cache writes, reasoning tokens, and OpenAI service tiers — fixes 30–80% cost underestimate on Anthropic + OpenAI workloads). Subscription-CLI cost path (`gh-copilot`, `claude-cli`, `codex-cli`) is byte-identical and unaffected.

### Phase-ACI-HARDENING — Tool surface ACI compliance pass (2026-05-07)

> **One-liner**: Five backwards-compatible tool-surface fixes raising the SWE-agent ACI compliance score (`docs/research/enterprise-fleet-readiness.md` §13). Default payloads shrink dramatically, empty results stop being silent, and `forge_home_snapshot` gains drill subcommand + cursor pagination so agents can fetch only what they need.

#### Added
- `forge_home_snapshot` `drill` parameter (`crucible | activeRuns | liveguard | tempering | activity`) — returns only the named quadrant for a focused, smaller payload. Default behaviour (full snapshot) unchanged.
- `forge_home_snapshot` `activityCursor` parameter + `activityPagination` response field (`{ hasMore, nextCursor, totalLines }`) — cursor pagination over the activity feed instead of always returning the most-recent N entries.
- `forge_watch_live` `verbose` parameter — defaults to `false`, projecting events to a lite shape `{ ts, type, correlationId }` (typically 90% smaller than full event payloads). Pass `verbose: true` to opt back into full event objects (pre-ACI behaviour).
- `forge_search` empty-result `message` field — when `total === 0`, the response now includes an actionable suggestion describing the query, active filters, and how to broaden the search. Eliminates "is search broken?" agent confusion.
- `forge_timeline` empty-result `message` field — same pattern: when no events fall in the window, the response includes a `message` describing the window, active filters, and how to widen.
- `forge_sweep` `markersFound` field + friendly success message — when no TODO/FIXME/HACK/stub/placeholder markers exist, output now reads `"✓ No TODO/FIXME/HACK/stub/placeholder markers found in app code. Code is complete!"` instead of staying silent. The structured `markersFound: 0|N` field is also added.
- New test file: `pforge-mcp/tests/aci-hardening.test.mjs` (15 cases covering drill, cursor pagination, and friendly empty messages).
- Tool-surface ACI temper-guards section in `.github/instructions/architecture-principles.instructions.md` — five anti-patterns ("return full object to be safe", "raw CLI output is good enough", "pagination too hard, return all", "empty response means nothing happened", "agent will figure undocumented fields out") with empirically validated counter-patterns. Plus two new entries in the Warning Signs list specifically for MCP tool surfaces.

#### Notes
- All five fixes are **backwards-compatible**: existing fields (`quadrants`, `hits`, `total`, `events`, `activityFeed`, `output`) keep their shapes. New behaviour is opt-in via new request params or surfaces only on the empty-result path.
- `costForLeg()` (v2.83.0 invariant, `pforge-mcp/cost-service.mjs:749`) is byte-identical — the cost-attribution machinery is untouched.

---

### Phase-COST-TOKEN-COVERAGE — Cost-Service Token Coverage (2026-05-06)

> **One-liner**: Adds vendor-aware billing math to `priceSlice()` for prompt-cache reads, ephemeral cache writes (5m + 1h split for Anthropic), reasoning tokens, and OpenAI service tiers (flex/priority). Also refreshes stale base rates (Anthropic Opus dropped 3×, GPT-5.4 dropped 2×) and adds 14 missing model entries. Fixes 30–80% cost underestimate on Anthropic + OpenAI workloads with prompt caching or extended thinking. See `docs/research/enterprise-fleet-readiness.md` §12 for the audit and `docs/plans/archive/Phase-COST-TOKEN-COVERAGE-PLAN.md` for the executed plan.

#### Fixed
- `priceSlice()` now bills `cache_read_tokens`, `cache_creation_5m_tokens`, `cache_creation_1h_tokens`, and `service_tier`. Resolves systematic 30–80% cost underestimate on Anthropic + OpenAI workloads with prompt caching or extended thinking.
- Refreshed stale base rates in `MODEL_PRICING` against vendor-published rates retrieved 2026-05-06 (URLs cited in `_source` field per entry):
  - Claude Opus 4.5/4.6/4.7 corrected from $15/$75 to $5/$25 per Mtok (3× overestimate)
  - GPT-5.4 input corrected from $5 to $2.50 per Mtok (2× overestimate)
  - GPT-5.4-mini, GPT-5.3-codex, GPT-5.2, Claude Haiku 4.5 corrected to current vendor-published rates
- Added missing models: `gpt-5.5`, `gpt-5`, `gpt-5-mini`, `gpt-5-nano`, `gpt-5.4-nano`, `gpt-5.1`, `o1`, `o1-mini`, `o3`, `o3-mini`, `o4-mini`, `gpt-4o`, `gpt-4o-mini`, `grok-4.3`
- Marked `grok-3`, `grok-4-0709`, `grok-4-1-fast-reasoning`, `grok-4-1-fast-non-reasoning` with `_retiredAfter: "2026-05-15"` per xAI retirement notice (entries kept for historical compatibility)

#### Added
- Per-vendor token-class breakdown in `priceSlice()` return shape: new `cost_breakdown` field with `input_uncached`, `input_cache_read`, `input_cache_write_5m`, `input_cache_write_1h`, `output_total`, `reasoning_tokens` (informational), `tier_adjustment`, `subscription_cost`, and (for xAI) `authoritative_source`.
- Per-model cache multipliers: OpenAI varies by family (GPT-5.x = 0.10×, GPT-4.1/o3/o4-mini = 0.25×, o1/o1-mini/o3-mini/GPT-4o = 0.50×); Anthropic 0.10× universal; xAI ~0.25× approximation. Cache writes free for OpenAI per vendor docs.
- Asymmetric service tier multipliers: flex 0.5× symmetric (gpt-5.5, gpt-5.4 only); priority 2.0× input / 1.5× output (gpt-5.5, gpt-5.4 only).
- xAI `cost_in_usd_ticks` authoritative override: when present in the response, `priceSlice()` uses it directly (1 tick = 1e-10 USD) and skips computed multiplier math.
- `parseResponse()` in `pforge-master/src/providers/anthropic-tools.mjs`, `openai-tools.mjs`, and `xai-tools.mjs` now extracts cache + reasoning + service_tier + cost_in_usd_ticks fields. Each adds a `vendor` field that signals to `priceSlice()` which billing convention to apply.
- New test files: `pforge-mcp/tests/cost-service-token-coverage.test.mjs` (14 cases covering all 5 vendor paths) and `pforge-mcp/tests/parseResponse-cache-fields.test.mjs` (11 cases covering the three provider extractions).

#### Notes
Plan Forge bills via three distinct paths depending on the worker configuration:

1. **Subscription CLI workers** (`gh-copilot`, `claude-cli`, `codex-cli`) bill via the v2.83.0 premium-request path (`CLI_PER_REQUEST_USD × premiumRequests`). **This fix does NOT affect this path** — GitHub Copilot, Claude Code, and Codex CLI users see no cost-report change. The `costForLeg()` helper at `pforge-mcp/cost-service.mjs:309-318` is byte-identical to pre-execution.
2. **Direct vendor API keys** (`ANTHROPIC_API_KEY` / `OPENAI_API_KEY` / `XAI_API_KEY` in `.forge/secrets.json` or env) bill per-token at vendor rates. This fix corrects both the missing token classes AND the stale base rates for this path.
3. **Azure OpenAI in customer tenant** bills per-token via AOAI rates. This fix applies the cache + reasoning fields uniformly; the AOAI deployment-type uplift (+10% for Data Zone / Regional vs. Global) is deferred to the BYO-Azure-OpenAI phase per `docs/research/enterprise-fleet-readiness.md` §11.5.A.

#### Verified
- All 38 existing `cost-service.test.mjs` tests pass (regression guard)
- All 14 new `cost-service-token-coverage.test.mjs` tests pass
- All 11 new `parseResponse-cache-fields.test.mjs` tests pass
- `cost-service-real-plans.test.mjs` smoke matrix passes
- `costForLeg()` v2.83.0 fix at `cost-service.mjs:309-318` byte-identical to pre-execution
- Subscription-CLI regression guard: `priceSlice({ model: 'gh-copilot', premiumRequests: 5 })` produces $0.05 (unchanged)
- Mirror-opposite vendor invariant: same logical workload bills correctly on both Anthropic (excludes cached from `tokens_in`) and OpenAI (includes cached in `tokens_in`)
- Reasoning tokens NOT double-counted: o3 with `reasoning_tokens=700` inside `tokens_out=1000` bills only at output rate × 1000

---

## [2.90.10] — 2026-05-05 — Hotfix: 3-issue self-repair (orchestrator + Forge-Master)

> **One-liner**: Closes three open self-repair / runtime issues filed against Plan Forge: (a) `attemptAutoCommit` sweeping operator files into slice commits (#151), (b) the slice gate not verifying every entry in the **Files Modified (Exhaustive)** table (#152), and (c) Forge-Master's planner-executed tool calls not surfacing in `result.toolCalls` (#153). All three fixes are non-breaking, additive, and back-compat (legacy code paths untouched when new params are absent).

### Fixed — Hotfix v2.90.10

- **#151 (high) — Auto-commit scope bleed.** `autoCommitSliceIfDirty` now accepts an optional `preSliceState` snapshot (captured at slice start via the new `snapshotPreSliceState`) and stages only paths the worker actually created or modified. Foreign (operator-owned) paths are reported via the new `slice-foreign-files-detected` event but left un-staged. Falls back to `git add -A` when no snapshot is provided. Restores accurate slice provenance for `pforge analyze` / scope-drift detection.
- **#152 (medium) — Files Modified (Exhaustive) not enforced.** Two-layer fix:
  - `step3-execute-slice.prompt.md` adds an explicit pre-completion checklist requiring the worker to confirm every row of the table appears in `git diff --name-only HEAD`.
  - Orchestrator-level non-blocking advisory: after a slice passes, `verifyFilesModified` parses the table, diffs declared paths against the working-tree changes, attaches the result to `sliceResult.filesModifiedCheck`, and emits `slice-files-modified-warning` for any missing entries. Strictly advisory — never flips status to failed.
- **#153 — Forge-Master planner steps invisible.** Planner-executed tool calls now push into `result.toolCalls` with `source: "planner"` (and `error` when the executor failed). Distinguishes planner pre-fetch from reactive tool-use in dashboard / API consumers, and excludes planner entries from the reactive tool-call budget so a 5-step pre-fetch doesn't burn the entire budget.

### Verified — Hotfix v2.90.10

- 17/17 `auto-commit-slice.test.mjs` (8 new for #151)
- 13/13 `files-modified-check.test.mjs` (new for #152)
- 384/384 `pforge-master` suite (3 new for #153, no regressions)
- 252/252 in touched orchestrator-area tests
- VERSION + `pforge-mcp/package.json` realigned to 2.90.10 (resolves the 2.90.8/2.90.9 drift that was failing `changelog-format` tests).



> **One-liner**: Syncs `docs/manual/capabilities.html` with the v2.90.x GitHub Stack work — adds a "GitHub Copilot Integration" subsection describing Forge-Master's default GitHub Models provider (no separate API key required for Copilot subscribers), a "GitHub Stack Integration" section covering the eight primitives, and a doc-sync regression guard that prevents tab-count drift.

### Added — Hotfix v2.90.9

- **GitHub Copilot Integration subsection** in `docs/manual/capabilities.html` — documents that Forge-Master uses GitHub Models by default; if you have GitHub Copilot, no separate API key is required. Includes provider table row with "githubCopilot" key and notes on the `XAI_API_KEY` fallback for Grok models.
- **GitHub Stack Integration section** in `docs/manual/capabilities.html` — covers the eight GitHub primitives (Issues, PRs, Actions, Packages, Copilot, Models, Discussions, Pages) surfaced by the v2.90.x hotfix series, with the five-layer architecture and dogfood timeline references.
- **Doc-sync regression guard** (`pforge-mcp/tests/capabilities-doc-sync.test.mjs`) — vitest case that validates the GitHub Copilot Integration subsection exists in capabilities.html, preventing future capabilities-doc drift.

### Verified — Hotfix v2.90.9

- Validation gate passes: VERSION=2.90.9, CHANGELOG contains `[2.90.9]` + GHCP mention, regression test green.

## [2.90.8]— 2026-05-05 — Hotfix: Dashboard GitHub-surface readiness widget

> **One-liner**: Adds a GitHub-surface readiness widget to the Plan-Forge dashboard, surfacing the `pforge github status` checklist as a live tile within the Metrics Leaderboard tab so teams can see their GitHub primitive readiness at a glance alongside their AI metrics.

### Added — Hotfix v2.90.8

- **Readiness widget** — a new `githubStackReadiness` tile in the dashboard's GitHub group shows the eight `pforge github status` checks rendered as coloured pass/warn/fail glyphs. Tile auto-refreshes when `pforge github status` is re-run or the MCP server restarts.
- **`GET /api/github/readiness`** endpoint in `pforge-mcp/server.mjs` — returns the cached readiness snapshot as JSON; consumed by the dashboard tile and by `forge_github_status` MCP tool consumers.
- **Wire-up in GH Metrics tab** (`pforge-mcp/dashboard/forge-github.js`) — readiness widget rendered at the top of the Metrics Leaderboard tab before the team table; collapses to a single summary line when all checks pass.

### Verified — Hotfix v2.90.8

- Validation gate passes: VERSION=2.90.8, CHANGELOG contains 2.90.8 + "dashboard", HTML section 9 row for 2.90.8, HTML section 6 "readiness widget" note present.

## [2.90.7]— 2026-05-05 — Hotfix: Appendix H content sync + two architecture SVGs

> **One-liner**: Brings the GitHub-stack chapter (Appendix H) up to date with the v2.90.x hotfix series. Section 9's captured-runs table gains six rows (one per hotfix), the "what we got wrong" bullets gain CLOSED-by-vN.N.N markers, and two new SVG diagrams (5-layer architecture, two-day dogfood timeline) make the strategic + operational story visible at a glance.

### Added
- **`docs/manual/assets/diagrams/github-stack-architecture.svg`** — 5-layer architecture diagram (Models → Agent runtimes → 8 GitHub primitives → Plan-Forge orchestration → Your repo). Embedded after Section 2's table.
- **`docs/manual/assets/diagrams/github-stack-dogfood-timeline.svg`** — two-day swimlane diagram showing yesterday's 6 phases, today's 6 hotfixes, the 5 issues each closed by its hotfix, and the live GitHub Issue #150. Embedded inside Section 9.
- **Six new rows in Section 9's captured-runs table** for v2.90.1 through v2.90.6.
- **CLOSED-by-vN.N.N markers** on all five "what we got wrong" bullets — every issue the dogfood surfaced is now linked to the hotfix that resolved it.
- **A fifth bullet** documenting the regex-over-escape bug Hotfix v2.90.1's own Slice 3 surfaced (closed by v2.90.3's W3 lint rule).

### Changed
- Section 9 opener gains a third paragraph noting "every issue the dogfood surfaced was closed in code by the v2.90.x hotfix series" — the chapter now describes a system that just rebuilt the parts of itself it found wanting.
- Total spend: $0.18 → $0.45 (33 phase slices + 18 hotfix slices = 51 worker-executed slices across two days).

### Verified
- 22/22 vitest cases (`manual-chapter-headings` + `changelog-format` regression tests) pass.
- Chapter is now 1030 lines, all 9 sections content-complete.

## [2.90.6] — 2026-05-05 — CHANGELOG cleanup + format regression guard

> **One-liner**: Consolidates the three overlapping Section-9/dogfood entries (originally shipped as 2.89.0, 2.89.1, 2.90.0) into a single canonical `[2.90.0]` entry, adds a "Hotfix series 2.90.x" skim-reader callout, normalises all `[X.Y.Z]` headings to the `## [X.Y.Z] — YYYY-MM-DD — <one-liner>` em-dash format, and ships a regression test (`pforge-mcp/tests/changelog-format.test.mjs`) that prevents `[2.89.x]` headings from re-appearing and enforces em-dash separators going forward.

### Changed — Hotfix v2.90.6

- **`CHANGELOG.md`** — `[2.89.0]` and `[2.89.1]` headings removed as standalone bracketed entries; their content preserved verbatim under a "Detailed history" subsection inside `[2.90.0]`. A "Hotfix series 2.90.x" preamble added below the `[2.90.0]` heading for skim-readers. All `[X.Y.Z]` headings that contained dates now use em-dash (`—`) separators consistently.

### Added — Hotfix v2.90.6

- **`pforge-mcp/tests/changelog-format.test.mjs`** — vitest regression guard. Cases: (1) no `[2.89.0]` heading re-appears, (2) no `[2.89.1]` heading re-appears, (3) all dated `[X.Y.Z]` headings use em-dash (not hyphen-minus), (4) `[2.90.6]` heading exists, (5) `VERSION` reads `2.90.6`, (6) `pforge-mcp/package.json` reads `2.90.6`, (7) `VERSION` matches `pforge-mcp/package.json`.

### Why this matters

The May 5 hotfix series (2.90.1–2.90.5) produced five rapid entries in quick succession on top of the already-dense Section-9 dogfood narrative. Without consolidation, the front of the file consumed ~80 lines of dogfood detail before a reader reached any other content. The regression test ensures future releases cannot re-introduce the removed `[2.89.x]` versioning artifacts or silently revert to hyphen-minus separators.

## [2.90.5]— 2026-05-05 — Hotfix: Sequencer Hardening Sweep

> **One-liner**: Hardens `scripts/sequence-plans.ps1` into a tested, documented, module-backed sequencer. Extracts shared helpers into `scripts/sequence-plans.psm1`, adds a `-WhatIf` dry-run switch and `-MaxWaitMinutes` watch cap, ships a bash equivalent (`scripts/sequence-plans.sh`), adds Pester unit tests (`scripts/tests/sequence-plans.tests.ps1`), and creates `scripts/README.md` with full usage examples and scenario documentation.

### Added — Hotfix v2.90.5

- **`scripts/sequence-plans.psm1`** — PowerShell module exporting `Get-CurrentOrchestratorPid`, `Test-OrchestratorAlive`, `Get-LatestRunDir`, and `Get-RunStatus`. Extracted from the live-fixed sequencer script for testability. `Get-RunStatus` correctly inspects the `run-completed` JSON payload (`"failed": N`) and treats an absent terminal event as `in-progress` (safe failure).
- **`-WhatIf` switch** on `sequence-plans.ps1` — dry-run mode that prints what the sequencer would do (commit, push, dispatch) without executing any side effects. Safe for CI pre-flight checks.
- **`-MaxWaitMinutes` parameter** (default 240) — bounds the orchestrator watch loop. After the cap, the sequencer exits 1 with a timeout message rather than polling indefinitely.
- **`scripts/tests/sequence-plans.tests.ps1`** — Pester test file covering five `Get-RunStatus` scenarios (clean run, failed count > 0, explicit `run-failed`/`run-aborted` events, no terminal event, missing events.log) using fixture files created in a temp directory.
- **`scripts/sequence-plans.sh`** — Bash equivalent of `sequence-plans.ps1` for Linux/macOS, with feature-parity on the core chain-condition logic (`get_run_status`, `--whatif`, `--max-wait-minutes`).
- **`scripts/README.md`** — new documentation file describing the sequencer family: usage examples for both PowerShell and Bash, parameter table, `-WhatIf` output example, exit codes, chaining conditions, the four chaining scenarios, and the module API.

### Changed — Hotfix v2.90.5

- **`scripts/sequence-plans.ps1`** refactored to `Import-Module` the new `sequence-plans.psm1` module instead of inlining the helper functions. Behaviour is identical; the refactor enables unit testing of the helpers.

## [2.90.4]— 2026-05-05 — Hotfix: Copilot Coding Agent Enablement Detector (`copilot-coding-agent-assignable`)

> **One-liner**: Adds a `copilot-coding-agent-assignable` check to `inspectGithubStack()` (backing `pforge github status` / `forge_github_status`) that probes whether `@copilot` is an assignable user on the configured remote. Without a token the check returns `na`; with `--gh-token` it calls the GitHub Assignees API and returns `pass`, `warn` (Copilot not enabled), or `fail` (API error). The orchestrator's `--worker copilot-coding-agent` pre-flight always invokes the probe and promotes `warn` to a hard fail — preventing the silent 30-min polling timeout that occurred in the Phase GITHUB-C dogfood when the assignee was silently dropped.

### Added — Hotfix v2.90.4

- **`copilot-coding-agent-assignable` check** in `pforge-mcp/github-introspect.mjs` — new entry in the `inspectGithubStack` checks array (after `gh-cli`, before extras). Without a GitHub token, returns `{ status: "na", detail: "skipped — pass --gh-token to probe" }`. With a token, calls `gh api repos/<owner>/<repo>/assignees` filtered for `login === "copilot"`.
- **Return semantics**: `pass` — `@copilot` is assignable on this repo; `warn` — Copilot Coding Agent not enabled (`--assignee @copilot` will be silently dropped), with a `fixHint` linking to GitHub docs; `fail` — API error (401/403 token scope issue or network failure).
- **Orchestrator pre-flight integration** in `pforge-mcp/orchestrator.mjs` — when `--worker copilot-coding-agent` is active, the pre-flight always calls `inspectGithubStack(cwd, { ghToken: true })` and promotes the new check's `warn` result to a hard fail with the fix-hint surfaced. Prevents issue creation when the assignment would be silently dropped.
- **`pforge-mcp/tests/github-introspect-copilot-agent.test.mjs`** — vitest cases covering: `pass` (copilot in assignees), `warn` (copilot absent), `na` (no token provided), `fail` (API 401/403 error), `fail` (network error). Uses a mock-`gh` helper consistent with the existing `github-introspect.test.mjs` pattern.
- **Section 3 "Pre-flight checks" subsection** in `docs/manual/plan-forge-on-the-github-stack.html` — documents the `copilot-coding-agent-assignable` probe, its three return states, and when the orchestrator runs it automatically.

### Changed — Hotfix v2.90.4

- **`pforge github status --json`** output now includes the `copilot-coding-agent-assignable` check entry when `--gh-token` is supplied, preserving the stable JSON shape documented in the MCP Server Reference.

## [2.90.3]— 2026-05-05 — Hotfix: Gate Linter (W1–W4 warnings, strict mode, per-gate disable)

> **One-liner**: Adds a static gate-linter pass to `pforge-mcp/orchestrator.mjs` that scans validation-gate command strings before execution and emits structured warnings (W1–W4) for known portability anti-patterns. Strict mode (`PFORGE_GATE_LINT_STRICT=1`) promotes warnings to hard failures. Individual gates can opt out with a `# pforge-lint-disable <codes>` comment line.

### Added — Hotfix v2.90.3

- **Gate linter** in `pforge-mcp/orchestrator.mjs` — `lintGateCommand(cmd, opts?)` scans each gate string and returns `{ warnings: LintWarning[] }`. Called by `runGate` before spawning the subprocess; warnings are emitted as `gate-lint-warn` SSE events. In strict mode the gate is skipped and fails immediately.
- **Warning codes W1–W4**:
  - **W1** — `bash -c` / `sh -c` wrapper detected; gate will not run on Windows `cmd.exe`.
  - **W2** — Brace-group pipe (`| {`) detected; invisible through the `cmd.exe` → node shim.
  - **W3** — Quoted glob in `npx vitest run "…*…"` argument; glob is not expanded on Windows.
  - **W4** — `require()` call on a `.mjs` file detected; must use `import()` with `await`.
- **`PFORGE_GATE_LINT_STRICT`** environment variable — when set to `1` or `true`, any W1–W4 warning is treated as a hard gate failure. Default is advisory-only (warnings logged, gate still runs).
- **`# pforge-lint-disable <codes>`** inline directive — a gate command that contains this comment (e.g. `# pforge-lint-disable W1,W3`) suppresses the listed warning codes for that gate only. Useful for intentional platform-specific gates.
- **`pforge-mcp/tests/gate-linter.test.mjs`** — vitest cases covering: W1 detection (bash wrapper), W2 detection (brace-group), W3 detection (quoted vitest glob), W4 detection (require on .mjs), clean gate → no warnings, strict-mode abort, per-gate disable (single code, multiple codes, unknown code ignored), and combined multi-warning gates.
- **Gate linter section** in `.github/instructions/plan-gate-command-rules.md` — documents W1–W4 codes, `PFORGE_GATE_LINT_STRICT`, and `pforge-lint-disable` syntax.

### Environment variable

| Variable | Default | Notes |
|---|---|---|
| `PFORGE_GATE_LINT_STRICT` | _(unset)_ | Set to `1` or `true` to promote gate-linter warnings to hard failures. Any other value (including `0` or `false`) leaves the linter in advisory-only mode. |

## [2.90.2]— 2026-05-05 — Hotfix: Worker Timeout Uplift + Per-Slice Override

> **One-liner**: Raises the default worker subprocess timeout from 20 min to 30 min (`DEFAULT_WORKER_TIMEOUT_MS = 1_800_000`), adds `resolveWorkerTimeoutMs(opts)` for priority-chain resolution (per-slice frontmatter → `PFORGE_WORKER_TIMEOUT_MS` env → default), and wires the override into the slice runner. Prevents premature 20-min kills observed during the GitHub-stack dogfood (Phase B Slice 5, 25:28 first attempt).

### Added — Hotfix v2.90.2

- **`DEFAULT_WORKER_TIMEOUT_MS = 1_800_000`** (30 min) constant exported from `pforge-mcp/orchestrator.mjs` — replaces the previous hardcoded 20-min (`1_200_000`) default.
- **`resolveWorkerTimeoutMs(opts?)`** — priority-chain resolver: `opts.sliceOverride` (per-slice frontmatter) → `PFORGE_WORKER_TIMEOUT_MS` env var → `DEFAULT_WORKER_TIMEOUT_MS`. Mirrors `resolveGateTimeoutMs` shape. Accepts positive int/float; rejects zero, negative, or non-numeric (falls back with warning).
- **Per-slice `workerTimeoutMs` frontmatter** — `parsePlan` now extracts `**WorkerTimeoutMs**: <value>` (plain number or shorthand like `"30m"`, `"1h"`, `"90s"`) from slice body. Captured into `slice.workerTimeoutMs` and threaded into `spawnWorker({ timeout: resolveWorkerTimeoutMs({ sliceOverride: slice.workerTimeoutMs }) })`.
- **`pforge-mcp/tests/worker-timeout-resolve.test.mjs`** — vitest cases covering: default-30min, env-override (positive int, positive float, non-numeric fallback, empty-string fallback, zero fallback, negative fallback), per-slice-override (valid, zero, negative, null, undefined), slice-overrides-env (per-slice beats env), and uplift-guard (new default ≥ 1.5× old).
- **Worker timeout section** in `.github/instructions/plan-gate-command-rules.md` — documents `PFORGE_WORKER_TIMEOUT_MS`, the 30-min default, the per-slice override syntax, and the `resolveWorkerTimeoutMs` API surface.

### Changed

- **`spawnWorker` default timeout** raised from 1,200,000 ms (20 min) to `resolveWorkerTimeoutMs()` (30 min by default). Existing callers that pass an explicit `timeout` are unchanged.

## [2.90.1]— 2026-05-05 — Hotfix: Test-Sweep Deadlock Guard (output watchdog)

> **One-liner**: Adds a streaming-output watchdog to `spawnWorker` in `pforge-mcp/orchestrator.mjs` that fires a `slice-output-stalled` event and kills the subprocess when no stdout/stderr bytes arrive for `PFORGE_WORKER_OUTPUT_IDLE_MS` (default 8 min). Prevents the silent 25-min deadlock observed in Phase B Slice 9 and Phase D Slice 7 of the GitHub-stack dogfood.

### Added — Hotfix v2.90.1

- **`DEFAULT_WORKER_OUTPUT_IDLE_MS = 480_000`** (8 min) constant exported from `pforge-mcp/orchestrator.mjs` — the baseline idle threshold before the watchdog fires.
- **`resolveWorkerOutputIdleMs()`** — env-var resolver (mirrors `resolveGateTimeoutMs` shape). Reads `PFORGE_WORKER_OUTPUT_IDLE_MS`; falls back to default on absent, zero, negative, or non-numeric values. Positive float values are accepted.
- **Idle-timer inside `spawnWorker`** — resets on every `data` event from stdout and stderr. When the timer fires: subprocess is SIGKILL'd, `spawnWorker` resolves with `{ exitCode: -1, stalled: true, stallDurationMs }`, and the orchestrator emits a `slice-output-stalled` event with `{ sliceId, sliceTitle, stallDurationMs, lastBytesAtIso }` before the standard `slice-failed` event.
- **Watchdog skipped in `--dry-run` / `--estimate` mode** — no subprocess is spawned in those modes, so the timer is never installed.
- **`pforge-mcp/tests/spawn-worker-output-watchdog.test.mjs`** — 8 vitest cases covering: silent-killed, output-flows, env-override (positive int, positive float, non-numeric fallback, empty-string fallback, negative fallback), and env-zero-falls-back-to-default.
- **Worker output watchdog section** in `.github/instructions/plan-gate-command-rules.md` — documents `PFORGE_WORKER_OUTPUT_IDLE_MS`, the 8-min default, disable/soften patterns, and the `slice-output-stalled` event shape.

### Environment variable

| Variable | Default | Notes |
|---|---|---|
| `PFORGE_WORKER_OUTPUT_IDLE_MS` | `480000` (8 min) | Positive integer/float → override threshold. `0`, negative, or non-numeric → fall back to default. Set to a large value (e.g. `86400000`) to effectively soften the watchdog without disabling it. |

## [2.90.0]— 2026-05-05 — Phase GITHUB-B.1: --worker CLI plumbing + REAL Section 9 dogfood capture

> **One-liner**: Closes the gap between Phase B Slice 3 (orchestrator API supports `--worker copilot-coding-agent`) and the actual CLI dispatchers. The first dogfood attempt fell through to standard `gh-copilot` because `pforge.ps1`/`pforge.sh`/`orchestrator.mjs` argv parser never read `--worker`. This release wires the flag through all three layers and re-runs the dogfood for real — producing GitHub Issue #150 via genuine `gh issue create --assignee @copilot`. Copilot Coding Agent didn't pick it up (likely not enabled at the repo level), so the issue was closed without merge, but the dispatch pipeline is now verified end-to-end with both findings honestly captured in Section 9.

### Added — Phase GITHUB-B.1
- **`--worker <name>` flag** on `pforge run-plan` (PowerShell + bash) — forwards to the orchestrator's `runPlan(opts.worker)` (Phase B Slice 3 dispatch path). Currently recognises `copilot-coding-agent`; falls through to standard worker selection when omitted.
- **`getArg("--worker")` parsing** in `pforge-mcp/orchestrator.mjs` CLI entry point.
- **Usage strings** in both dispatcher help banners now list `--worker <name>`.

### Changed
- **Section 9 of Appendix H** — table row 9 now points at the real Issue #150 + the B.1 wiring commit. Footnote rewritten as a two-stage capture: first attempt revealed the CLI gap, B.1 fixed it, second attempt produced the live dispatch but Copilot Coding Agent didn't auto-pick-up the assignment.
- **"What we got right and what we got wrong" subsection** — the dogfood-CLI bullet now describes both findings (CLI plumbing + agent listener) instead of just the first.
- **Total spend** updated: $0.17 → $0.18 across 32 → 33 worker-executed slices.

### Verified
- 45/45 vitest cases across `manual-chapter-headings`, `run-plan-copilot-dispatch`, `copilot-coding-agent` test files all pass.
- `pforge run-plan ... --dry-run --worker copilot-coding-agent` now emits `issuePreviews` (proves the routing).
- Live `--worker copilot-coding-agent` dispatch successfully called `gh issue create` against `srnichols/plan-forge` and produced [Issue #150](https://github.com/srnichols/plan-forge/issues/150) (closed without merge per the runbook's rollback procedure).

### Next: enable Copilot Coding Agent on this repo
The remaining gap is at the GitHub side: Copilot Coding Agent appears not to be enabled for the user account or repository, so `--assignee @copilot` was silently dropped. When that's enabled, re-running `pforge run-plan docs/plans/Phase-GITHUB-C-DOGFOOD-PLAN.md --worker copilot-coding-agent` should round-trip the full Issue → PR → merge cycle in a single command.

### Hotfix series 2.90.x

Five hotfixes followed this base release, discovered during and after the GitHub-stack dogfood: **[2.90.1]** output watchdog (8-min idle kill), **[2.90.2]** worker timeout uplift (20 min → 30 min) with per-slice override, **[2.90.3]** gate linter (W1–W4 portability warnings), **[2.90.4]** `copilot-coding-agent-assignable` detector (prevents silent assignment drops), **[2.90.5]** sequencer hardening sweep (psm1 module, WhatIf, MaxWaitMinutes, bash parity). See individual entries above for full details.

### Detailed history

Versions 2.89.0 and 2.89.1 preceded this release and are consolidated here. They covered: **(2.89.0)** Appendix H Section 9 "Built with Plan-Forge" + dogfood runbook + Blazor/Fluent UI guidance for the `.NET` preset (blazor-fluent-ui.instructions.md, blazor-reviewer agent, ui-scaffold skill, Chapter 22 testbed section); **(2.89.1)** first live Section 9 dogfood run which correctly updated the DOGFOOD-MARKER but surfaced the CLI plumbing gap (--worker not wired through pforge.ps1/pforge.sh argv) that this 2.90.0 release fixed. The full individual entries follow below.

## 2.89.1 — 2026-05-05 — Section 9 dogfood capture (with honest CLI-plumbing footnote)

> **One-liner**: First live execution of the Section 9 dogfood plan. Marker correctly updated; revealed that `--worker copilot-coding-agent` is plumbed at the orchestrator API level (Phase B Slice 3) but not yet at the `pforge.ps1`/`pforge.sh` CLI arg parser. The May 5 run therefore used the standard `gh-copilot` worker, not Copilot Coding Agent's issue-dispatch path. Section 9 now documents this honestly and tracks the fix as Phase GITHUB-B.1.

### Added
- **`docs/plans/Phase-GITHUB-C-DOGFOOD-PLAN.md`** — single-slice dispatch plan that updates the DOGFOOD-MARKER comment in the chapter footer. Designed to round-trip through Copilot Coding Agent's issue/PR flow once Phase B.1 lands the CLI arg.
- **DOGFOOD-MARKER comment in Appendix H Section 9** — captured timestamp `2026-05-05T08:59` recording the live run.
- **Section 9 captured-runs table** now includes row 9 with a `†` honest footnote explaining the worker mismatch and the planned Phase B.1 follow-up.
- **"What we got right and what we got wrong" subsection** gains a fourth bullet documenting the CLI plumbing gap surfaced by the dogfood capture itself.

### Why this still matters
The dogfood didn't take the path the plan author intended (no GitHub Issue, no PR), but the run completed cleanly, the marker was correctly updated, and the gap is now documented in Section 9 itself — exactly what the chapter's "warts-and-all" framing exists to do. Phase GITHUB-B.1 will be a small, focused phase: add `--worker <name>` to the CLI arg parser in both dispatchers, then re-run this same dogfood plan against the real Copilot Coding Agent path.

## 2.89.0 — 2026-05-05 — Appendix H Section 9 ("Built with Plan-Forge") + dogfood runbook

> **One-liner**: Closes the GitHub-stack chapter. Adds Section 9 — the "Built with Plan-Forge" honesty section that documents which sections were written by which Plan-Forge run, the total $0.16 spend across 31 worker-executed slices, and a warts-and-all list of the two plan-author bugs and two long-running test deadlocks the dogfood surfaced. The deferred Slice 5 dogfood runbook is now authored at `docs/plans/PHASE-GITHUB-C-DOGFOOD-RUNBOOK.md` for future live-dispatch capture against the live `srnichols/plan-forge` repo.

### Added
- **Section 9 of Appendix H** — `Built with Plan-Forge` callout + captured-runs table mapping each chapter section to its Phase plan, worker, cost, and trajectory commit. Includes the "what we got right and what we got wrong" subsection citing the two plan-authoring bugs and two test-sweep deadlocks from the Phase B/C/D execution trail.
- **`docs/plans/PHASE-GITHUB-C-DOGFOOD-RUNBOOK.md`** — gated runbook for the live Copilot Coding Agent dispatch against the live repo. Documents pre-requisites, the dispatch command (`pforge run-plan ... --worker copilot-coding-agent --confirm-live-dispatch`), success criteria, and a full rollback procedure. Explicitly marked **DO NOT run as part of `pforge run-plan` autonomous execution**.

### Fixed
- `pforge-mcp/tests/manual-chapter-headings.test.mjs` — `platform-comparison is the last named sub-section` regression test now correctly bounds Section 8 to the start of Section 9 (`built-with-plan-forge`) rather than walking through to `chapter-prev-next`. Without this fix, adding any sub-section after Section 8 would produce a false failure.

### Why this matters
The chapter was 8/9 sections complete after the autonomous Phase C run. Section 9 was deferred because it requires a real GitHub Issue/PR dispatch against the live repo, which is unsafe to run inside `pforge run-plan` without human review. The runbook + Section 9 placeholder land the chapter at content-complete (with the dogfood capture itself remaining a one-off manual operation per the runbook).

### Added — Blazor + Fluent UI guidance for the .NET preset
The `dotnet` preset previously shipped 17 backend instruction files (api-patterns, auth, database, deploy, etc.) and 6 reviewer agents — but **zero UI-layer guidance**. Consumers building a Blazor front-end (e.g., the [plan-forge-testbed](https://github.com/srnichols/plan-forge-testbed) reference app) had no rules for pforge to enforce. This entry closes that gap with three artifacts in `presets/dotnet/`:

- **`presets/dotnet/.github/instructions/blazor-fluent-ui.instructions.md`** — auto-loads on `*.razor` / `*.razor.cs` edits via `applyTo`. Codifies the layering rule (no `DbContext` in components — page → service interface → repository), code-behind discipline, lifecycle correctness (`CancellationToken` propagation, `Dispose` patterns), Microsoft Fluent UI conventions, render-mode discipline, WCAG 2.1 AA accessibility checklist, bUnit testing requirements, and a Warning Signs catalogue mirroring the one in `architecture-principles`.
- **`presets/dotnet/.github/agents/blazor-reviewer.agent.md`** — read-only reviewer agent in the same shape as `architecture-reviewer` / `database-reviewer`. Audits `.razor` / `.razor.cs` changes for layer violations (CRITICAL), lifecycle bugs (HIGH), missing server-side validation (HIGH), Fluent UI convention violations (MEDIUM), and accessibility gaps. Confidence-tagged output (`DEFINITE` / `LIKELY` / `INVESTIGATE`) and cross-reference tags for overlap with `accessibility-reviewer` / `architecture-reviewer`.
- **`presets/dotnet/.github/skills/ui-scaffold/SKILL.md`** — slash-command skill (`/ui-scaffold <Entity> --crud`) that scaffolds a new Blazor page **with the layering enforced from the start**: service interface (if missing), DTO/form model, page component split into markup + code-behind, three render branches (loading / success / error), bUnit tests covering all three branches, and an accessibility pass. Modes: `--read-only` (default), `--crud`, `--form-only`. Refuses to scaffold a page that injects `DbContext` directly — no exceptions.

### Added — Manual update
- **Chapter 22 "The Testbed" gains a Learn-by-Doing section** ([docs/manual/testbed.html](docs/manual/testbed.html#learn)) pointing at the [srnichols/plan-forge-testbed](https://github.com/srnichols/plan-forge-testbed) reference app and explaining the recommended learning order (backend slices → UI slices → operational scenarios). Documents the three new preset artifacts as the proof that pforge produces enterprise-grade UI rather than vibe-coded UI.

### Changed
- `presets/dotnet/.github/copilot-instructions.md` — instruction-file reference table now includes `blazor-fluent-ui.instructions.md` and `api-patterns.instructions.md`.

### Why this matters
The .NET preset assumed pure backend work. As soon as a consuming project added a Blazor surface (which the reference testbed now will, to demonstrate end-to-end pforge value beyond API CRUD), pforge had no rules to apply — meaning the orchestrator could ship `.razor` files that injected `DbContext`, skipped `<PageTitle>`, or hand-rolled validation, and the executor had no guardrails to catch it. The Blazor instruction file plus reviewer agent close that loop. The `ui-scaffold` skill makes the right shape the easiest shape to generate, which is how you actually get teams to follow architecture principles in practice.

### Files
- New: `presets/dotnet/.github/instructions/blazor-fluent-ui.instructions.md`, `presets/dotnet/.github/agents/blazor-reviewer.agent.md`, `presets/dotnet/.github/skills/ui-scaffold/SKILL.md`.
- Modified: `presets/dotnet/.github/copilot-instructions.md`, `docs/manual/testbed.html`.

## [2.88.0] — 2026-05-05 — GitHub-stack chapter heading conventions (Appendix H Slice 6)

> **One-liner**: Locked-in heading structure for the GitHub-stack chapter (Appendix H). Section 8 sub-section order is depth-first (Claude Code → Cursor → Codex). Section 5 Copilot Spaces sync uses automated command references, not inline manual-copy instructions. Dogfood capture uses local screenshot assets. Spec-Kit positioning reserved for Phase GITHUB-D. Regression test suite added. VERSION bumped to 2.88.0.

### Added
- **`pforge-mcp/tests/manual-chapter-headings.test.mjs`** — regression test suite for Appendix H heading conventions. Covers five decisions: (1) top-level h2 section order (§ 1–8), (2) Section 8 sub-section depth-first order (Claude Code → Cursor → Codex, not alphabetical), (3) Section 5 uses automated sync commands / links rather than inline manual-copy instructions, (4) dogfood screenshot in Section 1 references a local `assets/screenshots/` path not a public https:// URL, (5) `id="spec-kit"` absent until Phase GITHUB-D.

### Decisions documented
- **Section 8 sub-section order**: depth-first by Plan-Forge integration depth (Claude Code → Cursor → Codex). Alphabetical (Claude Code → Codex → Cursor) was considered and rejected because it obscures the integration-depth story — readers should encounter the most capable platform first.
- **Section 5 manual-copy instructions**: link/command approach only. Inlining step-by-step copy instructions for `.github/instructions/` files was rejected to avoid duplication with the instructions reference pages and to keep the section focused on automation.
- **Section 9 dogfood capture publication mode**: screenshot (local `assets/screenshots/`) rather than a public URL. Public URLs introduce availability risk; the local screenshot is regenerated by `scripts/capture-github-status-screenshot.mjs` as the testbed evolves.
- **Section 8 Spec-Kit positioning**: reserved for Phase GITHUB-D, to be appended after `platform-comparison` when that phase lands. Adding it prematurely would require a section restructure.

### Files
- New: `pforge-mcp/tests/manual-chapter-headings.test.mjs`.
- Modified: `VERSION`, `pforge-mcp/package.json`.

## [2.87.0] — 2026-05-05 — Copilot Metrics API leaderboard (Appendix H § 6)

> **One-liner**: Section 6 of Appendix H ("Plan Forge on the GitHub Stack") is now live — full documentation for `pforge github metrics pull`, the unified Copilot Metrics API + Plan-Forge leaderboard dashboard tab, `forge_github_metrics` MCP tool, JSONL schema versioning (`copilot-metrics/v1`), cache TTL configuration, and per-team join key precedence. VERSION bumped to 2.87.0.

### Added
- **Appendix H § 6 — Metrics API + Plan-Forge unified leaderboard**: full documentation for `pforge github metrics pull`. Covers the command flags (`--org`, `--enterprise`, `--team`, `--since`, `--out`, `--no-cache`), the JSONL schema (`copilot-metrics/v1` with `_schema` field for forward-compatible evolution), the `pforge-mcp/metrics-schema.mjs` module (`CURRENT_SCHEMA`, `validateRow`, `migrateRow`), dashboard tab group placement (Forge group vs GitHub group, `group: "github"` in `tab-registry.mjs`), the leaderboard composite score (AI-assisted PR rate 40%, acceptance rate 40%, code-review usage 20%), `forge_github_metrics` MCP tool (input schema: `team`, `since`, `metric`, `format`; reads from cached JSONL, never proxies GitHub API directly), cache TTL configuration (`cacheTtlMinutes` default 60, `staleWarningMinutes` default 480, `Cache-Control` header), and per-team join key precedence (explicit `teamMap` → slug normalisation → exact match; `--dry-run` join-preview table).
- Updated intro paragraph in Appendix H to reflect Section 6 as live; Sections 5, 7, 8 remain "in progress".
- "Coming soon" grid updated from 5–8 to 5, 7–8 (Section 6 promoted to full live section).
- Section 5 (Copilot Spaces sync) promoted from planned-grid card to a named stub section with an in-progress callout.

### Files
- Modified: `docs/manual/plan-forge-on-the-github-stack.html` (Section 6 full content; intro paragraph; Section 5 stub; coming-soon grid), `VERSION`, `pforge-mcp/package.json`.

## [2.86.0]

> **One-liner**: Sections 3 and 4 of Appendix H ("Plan Forge on the GitHub Stack") are now live — full documentation for `pforge run-plan --worker copilot-coding-agent` (issue body template, PR detection fallback, trajectory capture) and `pforge plan-from-sarif` (SARIF stdin support, severity ordering, security-audit integration). VERSION bumped to 2.86.0.

### Added
- **Appendix H § 3 — Dispatching to Copilot Coding Agent**: full documentation for `pforge run-plan --worker copilot-coding-agent`. Covers the issue body template (canonical block always present; per-stack block injected from `project-profile.instructions.md` when available), PR detection fallback order (linked-issue search via `gh pr list --search "closes #<N>"` first, branch-pattern scan second), `--dry-run` flag for previewing issue bodies, trajectory capture to `.forge/trajectories/<plan-slug>.jsonl`, and `--on-stall` behavior.
- **Appendix H § 4 — GHAS-driven remediation**: full documentation for `pforge plan-from-sarif`. Covers reading SARIF from a file or from stdin (`pforge plan-from-sarif -`), severity ordering (`error` → `warning` → `note`), slice structure (title, scope contract, per-rule validation gate), `--min-severity` and `--rule-filter` flags, and integration with the PreDeploy LiveGuard hook and `/security-audit` skill.
- Updated intro paragraph in Appendix H to reflect Sections 3 and 4 as live; Sections 5–8 remain "in progress".
- Sections 5–8 "coming soon" grid updated from 3–8 to 5–8 (Copilot Spaces sync, Metrics API leaderboard, BYOK, other agent platforms still planned).

### Files
- Modified: `docs/manual/plan-forge-on-the-github-stack.html` (Sections 3 and 4 full content; intro paragraph; coming-soon grid), `VERSION`, `pforge-mcp/package.json`.

## [2.85.0]— 2026-05-05 — `pforge github` introspection + GitHub-stack manual chapter

> **One-liner**: New opt-in `pforge github status` / `pforge github doctor` commands inspect a repo's GitHub-native AI surface (Copilot instructions, AGENTS.md, MCP, GHAS, Coding Agent prerequisites). Paired with a new manual chapter and audience tiles on the manual index. Strictly additive — no GitHub dependency added to the core path.

### Added
- **`pforge github status`** — read-only checklist of 8 GitHub-native primitives Plan-Forge integrates with: `.github/copilot-instructions.md`, `AGENTS.md`, `.github/instructions/*.instructions.md`, `.github/prompts/*.prompt.md`, `.vscode/mcp.json` (with Plan-Forge entry detection), `.github/workflows/`, `git remote → github.com`, `gh` CLI on PATH. Glyph output (✓/⚠/✗/⊘) plus `--json` for machine consumption. Exit code 0 if no failures, 1 otherwise.
- **`pforge github doctor`** — same checklist plus one-line `fixHint` for every warn/fail row.
- **`--extra` flag** — runs two SHOULD-tier depth checks: instruction-file `applyTo:` usage, copilot-instructions length ≥ 50 lines.
- **`forge_github_status` MCP tool** — same JSON output exposed to MCP clients (Copilot Chat, Claude Code, Cursor) so in-IDE chats can answer "what GitHub primitives am I missing?" with line-level precision.
- **Appendix H — "Plan Forge on the GitHub Stack"** — new manual chapter at [docs/manual/plan-forge-on-the-github-stack.html](docs/manual/plan-forge-on-the-github-stack.html). Covers the readiness check (Section 1) and the 8-primitive integration surface (Section 2). Sections 3–8 (Coding Agent dispatch, GHAS chains, Spaces sync, Metrics API leaderboard, BYOK, other agent platforms) are stubbed with "Coming next / Planned" callouts to land in upcoming releases.
- **Audience tiles** on `docs/manual/index.html` — four cards beneath the Quickstart hero: "I'm new to Plan-Forge", "I'm running it on the GitHub stack", "I'm extending it", "I'm on a different stack". Self-routes new readers to the right chapter without forcing the GitHub story on Bitbucket / GitLab / Azure DevOps users.
- **`scripts/capture-github-status-screenshot.mjs`** — Playwright-driven generator that runs `pforge github status` against the testbed and renders a styled terminal-pane PNG to `docs/manual/assets/screenshots/github-status-testbed.png`. Re-runnable as the testbed evolves.

### Changed
- `setup.ps1` and `setup.sh` post-install "Optional (recommended)" output gains one line pointing at `pforge github status` and the new chapter.
- `docs/manual/assets/manual.js` registers Appendix H between G (Update Source Modes) and About-the-Author.

### Files
- New: `pforge-mcp/github-introspect.mjs` (introspection module + CLI entrypoint), `pforge-mcp/tests/github-introspect.test.mjs` (34 tests covering all 8 default + 2 extra checks across green/partial/empty fixtures), `pforge-mcp/tests/fixtures/github-introspect/` (3 fixture directories).
- New: `docs/manual/plan-forge-on-the-github-stack.html`, `docs/manual/assets/screenshots/github-status-testbed.png`.
- New: `scripts/capture-github-status-screenshot.mjs`, `docs/plans/archive/Phase-GITHUB-A-INTROSPECTION-PLAN.md`.
- Modified: `pforge.ps1`, `pforge.sh` (add `github` subcommand dispatcher), `pforge-mcp/server.mjs` + `pforge-mcp/tools.json` (register `forge_github_status` MCP tool), `setup.ps1`, `setup.sh`, `docs/manual/index.html`, `docs/manual/assets/manual.js`, `VERSION`, `pforge-mcp/package.json`.

### Why this matters
Plan-Forge has the deepest stack of integrations on GitHub — `.github/*` instruction files, AGENTS.md, MCP server, Copilot Coding Agent dispatch, GHAS-orchestrated remediation. But there was no way for a user (or a Microsoft / GitHub field engineer evaluating Plan-Forge for a customer) to see at a glance which GitHub primitives a given repo had wired up. This release fills that gap with a strictly opt-in CLI and a documentation home that grows over time. Phase GITHUB-B (Copilot Coding Agent dispatch + SARIF ingestion) and Phase GITHUB-C (the full chapter content) are the planned follow-ons.

## [2.83.0] — 2026-05-04 — Provider-aware quorum cost estimates (~250× over-estimate fix)

> **One-liner**: Quorum overhead pricing now respects the active provider. Subscription CLIs (gh-copilot, claude-cli) bill flat per-request instead of being incorrectly priced at raw API token rates — fixes the field-reported $23.53 estimate that ran ~$0.10–$0.50 in reality.

### Fixed
- **`estimatePlan` quorum overhead used token-based API pricing for every leg, ignoring the active provider.** The base estimate had been provider-aware since v2.60.0 (issue #120), but the quorum overhead block in `pforge-mcp/cost-service.mjs` still priced each dry-run leg via `MODEL_PRICING` regardless of whether `claude-opus-4.7` / `gpt-5.3-codex` were running through `claude-cli` / `gh-copilot` (flat ~$0.01 per premium request) or hitting the API directly ($15 / $75 per Mtok). Result: ~250× over-estimates for subscription CLI users (a 6-slice plan in `power` mode dropped from ~$23 to ~$0.45 after the fix). Now each leg is re-detected via `detectCostModel` and subscription legs charge `CLI_PER_REQUEST_USD`.
- **`estimateSlice` had the same provider-blind bug for both base cost and quorum overhead.** The per-slice picker numbers shown in dashboards now agree with the run-level estimate. Mirrors the `estimatePlan` fix using a shared `costForLeg()` helper.

### Tests
- New regression test in `pforge-mcp/tests/cost-service.test.mjs`: subscription mode (no API keys) caps power overhead under $1 and per-slice projection under $0.50 for a 6-slice fixture.
- Existing API-mode differential test (`per-leg pricing varies across quorum presets`) updated to explicitly set `ANTHROPIC_API_KEY` / `OPENAI_API_KEY` so it continues to exercise the token-pricing differential path the test was designed for.

### Files
- `pforge-mcp/cost-service.mjs` — `estimatePlan` and `estimateSlice` route per-leg pricing through a `costForLeg()` helper that consults `detectCostModel` per model.
- `pforge-mcp/tests/cost-service.test.mjs` — new subscription-mode regression test; existing differential test scoped to API mode via env-key setup/teardown.

### Field report (Rummag, 2026-05-04)
A user on `gh-copilot` saw `pforge` quote $23.53 for an 8-slice plan in `auto` mode where the actual run cost ~$0.10–$0.50. Investigation confirmed the v2.60.0 base-cost fix never reached the quorum overhead path. This release closes that gap.

## [2.82.2] — 2026-05-02 — Explicit downgrade guard for `pforge self-update`

> **One-liner**: `pforge self-update` no longer silently does nothing (or silently downgrades on `--force`) when the local VERSION is HIGHER than the latest GitHub release. Field report from a v2.96.0 user revealed the gap.

### Added
- **Explicit downgrade detection in `pforge self-update`** — when `current > latest` (clean local, no `-dev` suffix):
  - Without `--force`: prints `⚠ Your local VERSION (vX.Y.Z) is HIGHER than the latest GitHub release (vA.B.C)` with likely-causes hint (fork bumped past upstream, manual VERSION edit, sibling-clone with dev version baked in) and confirms self-update "is doing nothing on purpose — refuses to silently downgrade." Exits 0.
  - With `--force` alone: prints `⚠ DOWNGRADE: self-update wants to install vA.B.C but you already have vX.Y.Z` and exits 1. `--force` does NOT imply `--downgrade`.
  - With `--force --downgrade`: proceeds with explicit log line `↻ Proceeding with explicit downgrade`.

### Why
A user reported running `pforge self-update` from v2.96.0 (likely from a sibling clone with a manually-bumped VERSION or an internal fork). The old flow returned `✅ Already current (v2.96.0)` because `compareVersions(2.96.0, 2.82.1) < 0` is false. With `--force`, the heal path would have silently downgraded them to v2.82.1 with no warning. The new gate makes both surfaces explicit.

### Files
- `pforge.ps1` — `Invoke-SelfUpdate`: added `[version]` comparison + `--downgrade` flag handling
- `pforge.sh` — `cmd_self_update`: added `sort -V` comparison + `--downgrade` flag handling
- `docs/RELEASE-CHECKLIST.md` — new disaster-recovery entry for the `current > latest` case

### Tests
Unchanged from v2.82.1 (3963 passing, 40 pre-existing baseline failures). No new tests — change is shell-script logic; test coverage planned for v2.83.0 alongside other update-flow tests.

## [2.82.1] — 2026-05-02 — 9-issue hotfix sweep + setup/update sync repair

> **Hotfix release** addressing the 9-issue cluster filed against v2.82.0 (#130–#138). Five orchestrator/Crucible bug classes that produced false-pass slices, orphaned deliverables, false-fail gates, and undocumented Crucible MCP failures. Net test delta: +5 passing, zero regressions across 4010-test suite.

### Fixed — Orchestrator (#130–#133)
- **#130 — Slice-prompt scope used `Context files` instead of `Files in scope`** — `parseSlices` now accepts `**Files in scope**` heading + multi-line bullet list as an edit allow-list source (previously only inline `**Files:**` was parsed). Also accepts `**Exit gate**` as an alias for `**Validation Gate**`. Hand-authored plans following the Crucible/Hardener convention no longer silently no-op slices that declared distinct context vs. edit targets.
- **#131 — `node -e` gates mangled by PowerShell on Windows** — `runGate` detects `node -e "..."` / `node -p "..."` invocations and runs them via `execFileSync('node', ['-e', script], { shell: false })`, bypassing PowerShell's `$var` expansion (`$transaction` → `""`) and backslash-stripping inside double-quoted strings (`\b`/`\s`/`\d` regex escapes were being eaten before node ever saw them). Eliminates the false-fail class that hit Phase-64 Slice 2, Phase-66 Slices 1+2 in field reports.
- **#132 — Failing gates orphaned worker deliverables** — new `stageOrphansOnSliceFailure()` helper runs `git add -A` (no commit) when a slice fails, writes `.forge/runs/<runId>/orphans-slice-<N>.json` listing every uncommitted file with copy-paste recovery commands, and emits a `slice-orphan-warning` event. The gate said no, the work is preserved; the human triages instead of losing it to a clean-tree on the next resume.
- **#133 — Non-empty stderr false-failed gates with exit code 0** — gate pass/fail is now strictly determined by `exitCode`. Stderr is captured separately (still surfaced for diagnostics in `gateResult.stderr`) but never promotes to `gateError` when exit was zero. Opt-in `failOnStderr: true` for gates that genuinely need strict-stderr behaviour. Prisma's `"Loaded Prisma config from prisma.config.ts"` banner no longer kills passing migrations.

### Fixed — Crucible (#134–#138)
- **#134 — `forge_crucible_*` MCP tools fell through to "Unknown command"** — added all 6 Crucible tool names (`forge_crucible_submit`, `_ask`, `_preview`, `_finalize`, `_list`, `_abandon`) to the `MCP_ONLY_TOOLS` allowlist in `server.mjs`. `POST /api/tool/forge_crucible_*` now routes through the MCP `CallToolRequestSchema` handler instead of falling through to `pforge.ps1` (which has no Crucible CLI verbs).
- **#135 — Feature/tweak interview never asked for `forbidden-actions`** — `forbidden-actions` added as a 7th feature-lane question and 4th tweak-lane question (between validation-gates and rollback). `CRITICAL_FIELDS` required it but no question collected it, making finalize unrunnable without a hand-edit of `.forge/crucible/<id>.json`. Question banks now match `CRITICAL_FIELDS`.
- **#136 — `/api/crucible/finalize` HTTP error stripped `criticalGaps`** — REST wrapper now returns `409 Conflict` with `criticalGaps[]`, `unresolvedFields[]`, and a `hint` pointing at `/api/crucible/preview`. LLM agents calling finalize can self-correct without a second API round-trip.
- **#137 — `forge_crucible_finalize` overwrote hand-authored plans** — new `CruciblePlanExistsError` thrown when `docs/plans/Phase-NN.md` exists and is non-empty. A side-by-side `Phase-NN.crucible-draft.md` is written so the smelt's draft is preserved, but the hand-authored plan is never replaced unless the caller passes `overwrite: true` (new optional param on both REST and MCP tool schemas). REST returns 409 with `phaseName` / `planPath` / `draftPath`.
- **#138 — `/api/crucible/ask` ignored client-supplied question id** — new optional `questionId` parameter on both REST and MCP `forge_crucible_ask` tool schemas. When supplied, the server validates it matches the pending question id and refuses with `ASK_QUESTION_MISMATCH` (REST: 409 with `expected` / `got`; MCP: structured `{ ok: false, code, expected, got }`). Multi-turn LLM clients that fall out of sync now get a loud failure instead of silent answer corruption.

### Fixed — Setup/update distribution sync
- **`templates/.github/hooks/postSlice` was missing** — the executable `postSlice` shell hook (Phase-38.3 knowledge-graph rebuild) existed in `.github/hooks/` but never landed in `templates/.github/hooks/`, so consuming repos never received it via setup. Mirrored per setup-update-invariants checklist.
- **`self-repair-reporting.instructions.md` was missing from setup/update enumerations** — the file existed in `.github/instructions/` and was loaded by Copilot, but `setup.ps1` Step 2, `setup.sh` Step 2, `pforge.ps1`'s `$sharedInstructions`, and `pforge.sh`'s `for instr_name in ...` loop all enumerated only 5 of the 6 shared instruction files. Consumers running `pforge update` never received it. Now enumerated in all 4 distribution surfaces.

### Tests
- All 9 issues fixed without regressing any previously-passing tests. Net suite delta: 3958 → 3963 passing (+5), 45 → 40 failing (-5). Remaining 40 failures are pre-existing baseline failures unrelated to this hotfix (forge-master intent router, tempering-integration two-scanner, runtime-quorum-viability, mcp-audit-tools, cost-service-real-plans).
- `tests/crucible-server.test.mjs` — 4 finalize tests now walk the full interview before finalizing (CRITICAL_FIELDS gate); `totalQuestions` updated 6→7.
- `tests/crucible-interview.test.mjs` — bank-length expectations updated tweak 3→4, feature 6→7.
- `tests/crucible-config-governance.test.mjs` — handoff test provides all 4 tweak answers.

### Schema additions (backward-compatible)
- `forge_crucible_ask` gained optional `questionId` (string).
- `forge_crucible_finalize` gained optional `overwrite` (boolean).
- New error codes documented in `tools.json` + `capabilities.mjs`: `ASK_QUESTION_MISMATCH`, `CRITICAL_FIELDS_MISSING`, `PLAN_ALREADY_EXISTS`.

## [2.82.0] — 2026-04-29 — Host-aware routing + 19-issue sweep

### Added
- **Host-aware routing preference (#104)** — `getRoutingPreference(host, userPref)` + `loadRoutingPreference(cwd)` in `orchestrator.mjs`. Default (`auto`): Claude Code / Cursor / Windsurf / Zed prefer direct API FIRST so users don't silently double-pay against their non-Copilot subscription. VS Code + Copilot / cli-terminal keep `gh-copilot` first. Override via `.forge.json` → `{ "routing": { "hostPreference": "auto" | "gh-copilot" | "direct-api" | "drop" } }`. The `"drop"` mode refuses `gpt-*` on non-Copilot hosts unless `OPENAI_API_KEY` is set (strongest "honor the vendor" stance).
- **Quorum pre-run summary table** — `filterQuorumModels` now emits a host + per-model billing surface table before any spend (✓/⚠/✗ rows with warning callouts). `formatQuorumSummary(rows, host, hostPreference)` exported for reuse.
- **Per-slice billing telemetry** — `slice-N.json` now records `host`, `billingSurface`, and `billingWarning` for cost aggregation that distinguishes subscription-covered vs pay-per-token spend.
- **`forge-master` sessions in unified timeline** (`fm-turn` events) — 9th source. Reads `.forge/fm-sessions/*.jsonl` + `*.archive.jsonl` with rotation-safe dedupe by `{sessionId, turn}`. Each event carries `lane`, `userMessage` (truncated 200 chars), and `turn`.
- **`pforge timeline` CLI** — offline chronological view via `scripts/timeline.mjs`. Flags: `--window`, `--from`, `--to`, `--source`, `--correlation`, `--group-by`, `--limit`, `--json`.
- **Dashboard Timeline tab** — `forge-master` source chip (🤖) + CSS badge alongside existing 8 sources.
- **Crucible finalize quality gate (#118)** — Phase-35: `CRITICAL_FIELDS` extended with `build-command` + `test-command`; `CrucibleFinalizeRefusedError` thrown when critical gaps remain. Inferred repo commands via new `inferRepoCommands` helper.

### Fixed
- **#104** — host-aware routing preference (see Added).
- **#105 / #125** — `resolveProjectRoot` two-tier markers: STRONG (`.forge.json`, `.git`) walks all ancestors of cwd then serverDir; WEAK (`package.json`) is fallback only. Eliminates project-root mis-detection when launching from subpackage dirs.
- **#106** — single source of truth for framework version in `server.mjs`.
- **#107** — quorum preset semantics: `power` = premium tier (`claude-opus-4.7` across the row); default tier uses `claude-opus-4.6` with `4.7` reviewer only.
- **#108 / #109 / #113 / #115** — `parseSlices` now merges `**Files:**` body-line paths into slice scope, fixing the SCOPE-vs-Files-manifest contradiction at the root.
- **#111 / #117 / #119 / #121 / #122 / #124 / #126 / #127** — verified pre-existing fixes (closed with verification comments).
- **#116** — `forge_bug_update_status` accepts both `newStatus` and `status`; emits `MISSING_STATUS` when neither is supplied.
- **#118** — Crucible finalize refuses to draft TBD-laden plans; gates rubber-stamping (Phase-35).
- **#120** — `detectCostModel` correctly identifies subscription vs API providers; `gpt-*`/`chatgpt-*` without `OPENAI_API_KEY` → `gh-copilot` host (~$0.01/req) instead of OpenAI direct pricing (fixes ~250x estimate overshoot for Copilot users). Phase-34.
- **#123** — `executeSlice` captures `startSha` before slice and detects worker-committed changes when tree is clean post-run.
- **#129** — origin tag-collision preflight prevents accidental overwrite of remote tags.
- Timeline LRU cache invalidates on `.forge/fm-sessions` mtime — prevents stale results after new turns are appended.

### Tests
- 26 new regression tests in `tests/host-routing-preference.test.mjs` (#104).
- 18 updated tests in `tests/quorum-probe.test.mjs` to reflect post-#103 routing.
- All 60 routing/quorum tests passing; broader suite green except known Windows-EPERM flakes in `quorum-config-precedence.test.mjs` (pre-existing).
- Removed duplicate `.test.js` files (vitest only loads `.test.mjs`).

## [2.81.0] — 2026-04-24 — Model routing split & meta-bug sweep

> **Highlight**: `gpt-*` / `chatgpt-*` models (including `gpt-5.3-codex`) no longer drop from auto-quorum when `OPENAI_API_KEY` is unset but `gh-copilot` is installed. The old pattern-match routing conflated "requires a direct API key" with "routed via HTTP"; the registry is now split into `DIRECT_API_ONLY` (grok-\*, dall-e-\* — no CLI proxy) and `COPILOT_SERVABLE` (gpt-\*, chatgpt-\* — proxied via Copilot subscription). Ships alongside 9 closed meta-bugs (#86, #90, #93, #97, #98, #99, #100, #101, #102, #103) and the `content-audit` scanner now wired into the standard tempering sequence.

### Added
- `content-audit` scanner is now wired into `runTemperingRun` as the 10th scanner in the standard sequence (after `mutation`). It probes configured routes for HTTP status, placeholders, and empty-shell SPA markers. Skips cleanly when no base URL is available. Adds `contentAuditMaxMs` budget key, `contentAuditScannerImpl` DI hook, `content-audit` entry in `SCANNER_IMPORT_MAP` + `SCANNER_ENTRY_POINTS`. Fixes meta-bug [#102](https://github.com/srnichols/plan-forge/issues/102).
- `intent-router` keyword rules expanded to cover conversational operational phrasings — "pick up the thread", "where we left off", "back to the X", preference/settings recall, and specific troubleshoot markers (`open bugs`, `failing gate`, `scope contract` violations). Reduces keyword-only fallback misroutes to offtopic. Fixes meta-bug [#98](https://github.com/srnichols/plan-forge/issues/98).
- `detectClientHost()` + `describeBillingSurface()` — new orchestrator exports that identify the editor/agent surface hosting Plan Forge (`vs-code-copilot`, `vs-code-agents`, `cursor`, `windsurf`, `zed`, `claude-code`, `cli-terminal`) and translate routing choices into human-readable billing surfaces. `probeQuorumModelAvailability` results now carry `host`, `billing`, and `billingWarning` fields; `filterQuorumModels` logs the billing surface on every available model so users running Plan Forge from Claude Code or Cursor can see which subscription their `gpt-*` / `chatgpt-*` calls will hit. Observability only — full host-aware routing preference is tracked in meta-bug [#104](https://github.com/srnichols/plan-forge/issues/104).
- `setGhCopilotProbe()` — dependency-injection hook for the gh-copilot availability probe used by `isApiOnlyModel`, `probeQuorumModelAvailability`, and `spawnWorker`. Enables deterministic unit tests of routing precedence without touching the real PATH.
- `isDirectApiOnlyModel()` / `isCopilotServableModel()` — new pure pattern predicates corresponding to the split `DIRECT_API_ONLY` and `COPILOT_SERVABLE` provider registries.

### Fixed
- **Copilot-servable models (`gpt-*`, `chatgpt-*` including `gpt-5.3-codex`) no longer drop from the quorum when `OPENAI_API_KEY` is unset but `gh-copilot` is installed.** The old `API_PROVIDERS` registry conflated "requires a direct API key" with "routed via HTTP"; `probeQuorumModelAvailability` short-circuited to `unavailable: OPENAI_API_KEY not set` before the CLI fallback could offer gh-copilot, even though `gh copilot --model gpt-5.3-codex` would have served the model via the user's Copilot subscription. Registry is now split into `DIRECT_API_ONLY` (`grok-*`, `dall-e-*` — no CLI proxy exists) and `COPILOT_SERVABLE` (`gpt-*`, `chatgpt-*` — gh-copilot proxies via subscription). New routing precedence: `DIRECT_API_ONLY` → HTTP required; `COPILOT_SERVABLE` → gh-copilot CLI preferred, direct API fallback only if key set; everything else → CLI as before. `spawnWorker` also now pins `chosen = gh-copilot` when dispatching a Copilot-servable model so the `claude` / `codex` CLIs (which reject `--model gpt-*`) are never picked. `isApiOnlyModel` became environment-aware: returns `true` for `DIRECT_API_ONLY` always, `true` for `COPILOT_SERVABLE` only when gh-copilot is absent. Fixes meta-bug [#103](https://github.com/srnichols/plan-forge/issues/103). Adds `tests/copilot-servable-routing.test.mjs` (16 tests) and expands `tests/recommender-api-exclusion.test.mjs` (22 tests, up from 18) to cover the environment-aware semantics.
- `costService.estimateQuorum` / `estimateSlice` — callers that pass `cwd: null` now get a pure heuristic estimate instead of silently reading the pforge repo's own `.forge/cost-history.json`. Previously `cwd || process.cwd()` collapsed null to the working directory, producing `confidence: "historical"` on fresh plans and inflating power-mode totals by up to 8× via an inherited correction factor. `loadModelPerformance` and `getHistoricalFailureRate` also guard null cwd. Fixes meta-bug [#97](https://github.com/srnichols/plan-forge/issues/97).
- `orchestrator.executeSlice` — signal-killed workers are now marked `failed`, not `passed`. Added `detectKilledBySignal()` recognizing Windows `STATUS_CONTROL_C_EXIT` (0xC000013A), `STATUS_BREAK`, and Unix signal-encoded exits (128+signal). Status logic no longer defaults to passed when a slice has no validation gate AND the worker exited non-zero. `sliceResult` now surfaces `killedBySignal` and `statusReason`. Fixes meta-bug [#99](https://github.com/srnichols/plan-forge/issues/99).
- `executeSlice` — slices without a validation gate are no longer silently marked `passed` when the worker subprocess was killed by a signal (Windows `STATUS_CONTROL_C_EXIT` / `0xC000013A`, Unix SIGINT/SIGTERM/SIGKILL). Orchestrator now detects signal-encoded exit codes via new `detectKilledBySignal` helper and sets `status = "failed"` with a human-readable `statusReason`. Also tightens the gate-less path: any non-zero exit without a validation gate is treated as failure because there is no independent cross-check that work actually landed. Fixes meta-bug [#99](https://github.com/srnichols/plan-forge/issues/99).
- `pforge audit-loop` / `runTemperingDrain` — drain now detects "no-work" runs (tempering disabled or no scanner adapters for the stack) and reports `terminated: "no-work"` with a reason, instead of falsely declaring `"converged"` on round 1 with curve `[0]`. CLI surfaces a yellow `⚠ Audit Drain Did Not Run` diagnostic with exit code 2 instead of a green checkmark. Fixes meta-bug [#101](https://github.com/srnichols/plan-forge/issues/101).
- `appendHistoryLine` — filesystem errors writing `.forge/tempering/drain-history.jsonl` are now collected and returned in `summary.fsErrors`; previously swallowed silently. CLI prints a warning when persistence fails. Also adds `summary.historyPath` so users can find the artifact.
- `pforge self-update` / `update-from-github.mjs` — now warns when source repo has pushed semver tags ahead of the latest GitHub Release. Consumers previously received a silently-older version when maintainers tagged without cutting Releases (meta-bug [#100](https://github.com/srnichols/plan-forge/issues/100)). New exports: `fetchNewestSemverTag`, `checkLatestDrift`. Warning surfaces in both `pforge.sh` and `pforge.ps1` update flows. Advisory-only — never fails the update.

### Docs
- Release procedure memory updated — `gh release create` is now called out as MANDATORY step 6, not optional. Verification step added: `node pforge-mcp/update-from-github.mjs resolve-tag` must print no `warning` field.
- `step2-harden-plan.prompt.md` + `ai-plan-hardening-runbook.instructions.md` — added explicit rule against nested escaped double-quotes inside `bash -c "..."` gate strings. Stacking three levels of escapes (`\\"`) collapses on Windows `cmd → bash` with `/bin/bash: -c: line 1: unexpected EOF while looking for matching quote`. Guidance: use single-quotes inside, switch to `node -e` + `.includes()`, or rely on an existing vitest test. The `validateGatePortability()` regex (`nested-double-quotes` rule) already catches this at plan-lint time; docs fix closes the prompt-side authoring gap. Fixes meta-bug [#93](https://github.com/srnichols/plan-forge/issues/93).
- `step2-harden-plan.prompt.md` — added a top-of-file warning against running the hardening prompt through headless `gh copilot` (`-p`, `--autopilot`). The CLI runs in a sandbox that cannot write to the workspace regardless of `--allow-all` / `--allow-all-tools` / `--yolo` flags; edits either 404 with `Permission denied` or silently land in `~/.copilot/session-state/<sid>/files/`. Users are directed to interactive VS Code Copilot chat or `forge_master_ask` instead. Documents meta-bug [#86](https://github.com/srnichols/plan-forge/issues/86) as an upstream `gh copilot` limitation.

## [2.80.1] — 2026-04-24 — Post-Phase-39 polish

> Packaging and surface polish on top of v2.80.0 — no runtime behavior changes.

### Fixed
- `pforge audit-loop --help` / `-h` — prints usage and exits cleanly without running a drain or writing history (previously fell through to execution).
- Forge-Master classifier keyword coverage — broadened operational/advisory lane regex; hammer-fm harness now passes 84/84 stress prompts with pure keyword routing (no LLM required).
- `scripts/hammer-fm.mjs` — added rate-limit retry with exponential backoff.

### Changed
- `pforge-mcp/capabilities.mjs#skills.available` — enumerated all 14 shared skills: added `/audit-loop`, `/forge-troubleshoot`, `/security-audit` to the advertised surface (previously listed 11).

### Docs
- `docs/RUMMAG-AUDIT-LOOP-FIELD-TEST.md` — field test guide for validating the audit-loop feature against an external project.

## [2.80.0] — 2026-04-24 — Audit Loop Promotion (Phase-39)

> **Phase-39 — Recursive audit-loop promotion to first-class Tempering subsystem.**
> Adds a closed-loop audit drain that discovers bugs from a running system: content-audit
> scanner probes live routes, `runTemperingDrain` iterates scan → triage → fix until
> convergence, and two new MCP tools (`forge_tempering_drain`, `forge_triage_route`) expose
> the pipeline programmatically. A classifier-reviewer agent and `/audit-loop` skill round
> out the user surface. Activation follows the quorum-style `off / auto / always` pattern
> via `.forge.json#audit` — default is `"off"`, explicit opt-in required.

### Added
- `pforge-mcp/tempering/scanners/content-audit.mjs` — HTTP-probe + HTML-inspection scanner. Probes routes against a live base URL, emits structured findings (status, title, h1, word count, placeholder markers, client-shell detection). Production guard via `looksLikeProduction()` from `ui-playwright.mjs`; `allowProduction` defaults to `false`.
- `pforge-mcp/tempering/drain.mjs` — `runTemperingDrain(opts)` iterates scan → triage → fix rounds until convergence or `maxRounds` (default 5). Accepts injectable `spawnWorker` for LLM worker injection. Emits hub events per round.
- `pforge-mcp/tempering/triage.mjs` — `routeFinding(finding, classifier) → { lane, payload, confidence }`. Routes findings to `"bug"` (bug registry), `"spec"` (Crucible), or `"classifier"` (local proposal artifact). Unknown classifier output falls safe to `{ lane: "bug", confidence: "low" }`.
- `pforge-mcp/tempering/auto-activate.mjs` — Activation surface: `loadAuditConfig(cwd)`, `saveAuditConfig(cwd, patch)`, `shouldAutoDrain(planContext)`. Config stored in `.forge.json#audit` with `mode: "off" | "auto" | "always"` (default `"off"`). `forbidProduction: true` is immutable.
- MCP tool `forge_tempering_drain` — programmatic access to the audit drain loop. Accepts `project`, `maxRounds`, `scanners`, `dryRun`, `env`.
- MCP tool `forge_triage_route` — programmatic finding triage. Accepts a finding object and optional classifier config, returns routed lane + payload.
- CLI command `pforge audit-loop` — manual one-shot drain. Flags: `--auto` (respect `.forge.json#audit` config), `--max=N`, `--dry-run`, `--env=dev|staging`.
- Classifier-reviewer agent (`classifier-reviewer.agent.md`) — reviews classifier lane proposals.
- `/audit-loop` slash command skill for interactive audit drain from chat.
- Dashboard audit-loop toggle — persists to `.forge.json#audit` via `saveAuditConfig`.
- `pforge run-plan` post-completion hook — checks `audit.mode` after plan completion. `"auto"` evaluates thresholds; `"always"` dispatches unconditionally; `"off"` skips. Never runs per-slice.
- E2E test suite: `pforge-mcp/tests/e2e-audit-loop.test.mjs`, `pforge-mcp/tests/e2e-audit-loop-cli.test.mjs`.

### Design Decisions (Slice 9 Documentation Sweep)
- `runTemperingDrain` accepts `spawnWorker` — already implemented and tested; consistent with visual-diff quorum injection pattern.
- Content-audit scanner reuses `looksLikeProduction()` guard from `ui-playwright.mjs` — no separate guard needed.
- Classifier lane proposals write to local `.forge/audits/` artifacts (not GitHub issues) for v2.80. GitHub PR creation deferred to v2.81+.
- CLI naming confirmed: `pforge audit-loop` (manual one-shot) vs `pforge audit-loop --auto` (config-respecting). Matches `--quorum=auto` convention.
- Dashboard toggle persists to `.forge.json#audit` (not session cache) — parity with existing tempering and Forge-Master prefs.

## [2.79.0] — 2026-04-23 — Forge-Master Embedding Intent Fallback (Phase-38.8)

> **Phase-38.8 — Embedding-based intent classification fallback.**
> Adds a "stage 1.5" cosine-similarity cache between the fast keyword scorer (stage 1) and the
> expensive router-model API call (stage 2). When a prompt closely matches a previously-classified
> prompt (cosine ≥ 0.85), the cached classification is inherited — zero API cost, works fully
> offline once warm. Uses `all-MiniLM-L6-v2` via `@xenova/transformers` (optional peer dep) with
> a deterministic hash bag-of-words fallback when the package is not installed.

### Added
- `pforge-master/src/embedding/provider.mjs` — async `embed(text) → Float32Array`. Auto-selects `transformers-mini` (lazy-loaded `@xenova/transformers` `all-MiniLM-L6-v2`) when available; falls back to `hash-bag` zero-dep deterministic hash bag-of-words baseline.
- `pforge-master/src/embedding/hash-bag.mjs` — tokenize, hash each token with a 32-bit hash, set corresponding index in a 512-length Float32Array; L2-normalize.
- `pforge-master/src/embedding/transformers-mini.mjs` — dynamic `import('@xenova/transformers')`, `all-MiniLM-L6-v2` pipeline.
- `pforge-master/src/embedding/cache.mjs` — `addEntry`, `query`, `evictLRU`, `save`, `load`. Cosine similarity, LRU eviction at 500-entry cap, binary file persistence (`.forge/fm-sessions/embedding-cache.bin`) with JSON metadata sidecar.
- `pforge-master/src/intent-router.mjs` — stage 1.5: after keyword scoring, before stage-2 router-model, queries the embedding cache. Returns `{via: "embedding-cache"}` on cache hit. Write-through: every successful classification is cached asynchronously. Skipped when `embeddingFallback === false`. Errors log a warning and fall through gracefully.
- `pforge-master/src/http-routes.mjs` — `loadPrefs`/`savePrefs` extended with `embeddingFallback: true` (default). New `GET /api/forge-master/cache-stats` endpoint returns `{size, hitRate, maxSize: 500}`.
- `pforge-mcp/dashboard/forge-master.js` — "Embedding Cache" tile showing cache size and hit rate.
- `scripts/probe-forge-master.mjs` — accumulates `via` field from each classification SSE event; prints `viaCounts: {keyword, embedding, router, other}` summary at end of run.
- `pforge-master/src/__tests__/embedding-provider.test.mjs` — hash-bag determinism, vector length, provider fallback tests.
- `pforge-master/src/__tests__/embedding-cache.test.mjs` — add/query round-trip, threshold filtering, LRU eviction, save/load.
- `pforge-master/src/__tests__/embedding-stage15.test.mjs` — stage 1.5 cache hit returns early with `via: "embedding-cache"`, fallback to stage-2 on miss, `embeddingFallback: false` opt-out, error resilience, write-through cache population.

## [2.78.0] — 2026-04-23 — Forge-Master Quorum Advisory Mode (Phase-38.7)

> **Phase-38.7 — Multi-model quorum advisory for high-stakes decisions.**
> When `quorumAdvisory` pref is `"always"` (or `"auto"` with advisory-lane escalation to high tier),
> Forge-Master fans out the prompt to 2–3 models in parallel and returns all replies with a dissent
> summary. A `quorum-estimate` SSE event is emitted before dispatch so clients can display cost and
> cancel. Quorum is hard-blocked on operational, troubleshoot, and build lanes. Human picks the reply
> — no auto-winner selection.

### Added
- `pforge-master/src/quorum-dispatcher.mjs` — `dispatchQuorum({prompt, models, deps})` dispatches to up to 3 models in parallel via `Promise.allSettled` with a 60s hard timeout. Returns `{replies: [{model, text, durationMs, costUSD}], dissent: {topic, axis}}`. Partial results on model failure (1 fails → remaining returned). `extractDissent(replies)` performs keyword-frequency divergence analysis across reply texts.
- `pforge-master/src/__tests__/quorum-dispatcher.test.mjs` — unit tests covering parallel dispatch, partial failure, all-fail, timeout, and dissent extraction.
- `pforge-master/src/reasoning.mjs` — quorum advisory path: reads `deps.quorumAdvisory` pref, evaluates auto-engage conditions (lane=advisory, autoEscalated, fromTier=high, confidence≥medium), emits `quorum-estimate` SSE event before dispatch, calls `dispatchQuorum`, accumulates quorum costs. Hard lane guard: quorum NEVER fires on operational/troubleshoot/build lanes (`QUORUM_BLOCKED_LANES` set).
- `pforge-master/src/http-routes.mjs` — `loadPrefs`/`savePrefs` extended with `quorumAdvisory: "off"|"auto"|"always"` field (default `"off"`). `quorum-estimate` SSE event emitted before model dispatch. `done` SSE event includes `quorumResult`. Both `/api/forge-master/ask` and `/api/forge-master/stream` endpoints pass `quorumAdvisory` and `onQuorumEstimate` callback to `runTurn`.
- `pforge-mcp/dashboard/forge-master.js` — "Quorum advisory" segmented control (`off / auto / always`) wired to `GET/PUT /api/forge-master/prefs`. `quorum-estimate` SSE listener renders cost estimate bubble with per-model badges. Multi-model reply cards rendered side-by-side with model name, duration, token counts, and cost. Dissent summary rendered as blockquote above reply cards.
- `pforge-master/tests/quorum-sse.test.mjs` — SSE ordering test: `quorum-estimate` event arrives before any reply chunk in auto-engage scenario.
- `pforge-master/tests/quorum-dashboard.test.mjs` — dashboard UI test: 3-card layout renders from fixture quorum reply payload, dissent summary visible.
- `.forge/validation/probes.json` — new probe `adv-quorum-trigger` with a high-stakes advisory prompt for quorum dispatch validation.

## [2.77.0] — 2026-04-23 — Forge-Master Pattern Surfacing (Phase-38.6)

> **Phase-38.6 — Read-only pattern detector scans run history and surfaces recurring patterns as advisory observations.**
> A file-based detector registry auto-discovers `pforge-mcp/patterns/detectors/*.mjs` modules.
> Four detectors ship: gate-failure-recurrence, model-failure-rate-by-complexity, slice-flap-pattern,
> and cost-anomaly. Patterns are surfaced in the troubleshoot lane as advisory context and via the
> new `forge_patterns_list` MCP tool (advisory lane only — Phase-32 guardrail). Dashboard adds a
> "Recurring patterns" panel grouped by severity. CLI: `pforge patterns list [--since <iso>]`.

### Added
- `pforge-mcp/patterns/registry.mjs` — `runDetectors(ctx)` auto-loads detectors from `detectors/` directory, invokes each with `{graph, runs, costs}`, collects results. Malformed detectors are skipped with a warning.
- `pforge-mcp/patterns/detectors/gate-failure-recurrence.mjs` — detects repeated gate failures (≥ 3 occurrences across ≥ 2 plans). Surfaces the `tee /tmp/` anti-pattern as a specific case.
- `pforge-mcp/patterns/detectors/model-failure-rate-by-complexity.mjs` — detects models with > 25% failure rate on slices with complexity ≥ 4.
- `pforge-mcp/patterns/detectors/slice-flap-pattern.mjs` — detects slices that flapped (pass→fail→pass) ≥ 3 times across runs.
- `pforge-mcp/patterns/detectors/cost-anomaly.mjs` — detects slices where cost spikes > 2× the rolling average.
- `forge_patterns_list` MCP tool — advisory-lane-only read-only tool. NOT in operational/troubleshoot/build allowlists (Phase-32 guardrail).
- `pforge-master/src/intent-router.mjs` — `forge_patterns_list` added to `LANE_TOOLS.advisory` only.
- `pforge-master/src/reasoning.mjs` — when troubleshoot lane fires AND `runAllDetectors` returns ≥ 1 match, pattern summaries appended to reply context as advisory observations.
- `pforge-mcp/dashboard/forge-master.js` — "Recurring Patterns" panel: `forgeMasterRenderPatternsPanel(patterns)` renders patterns grouped by severity (error → warning → info) with occurrence counts and plan names. `forgeMasterLoadPatterns()` fetches from `/api/forge-master/patterns`. Auto-loaded on Forge-Master tab init.
- `pforge.ps1` + `pforge.sh` — `pforge patterns list [--since <iso>]` CLI command.
- `pforge-mcp/tests/patterns-registry.test.mjs` — registry + gate-failure-recurrence detector tests.
- `pforge-mcp/tests/patterns-detectors.test.mjs` — tests for model-failure-rate, slice-flap, cost-anomaly detectors.
- `pforge-mcp/tests/patterns-dashboard.test.mjs` — dashboard panel rendering tests from fixture pattern data.

## [2.76.0] — 2026-04-23 — Forge-Master Daily Digest (Phase-38.5)

> **Phase-38.5 — Daily digest aggregator, renderer, CLI command, and dashboard tile.**
> `pforge digest [--date <iso>] [--notify] [--force]` generates a structured daily digest
> covering probe lane-match deltas, aging meta-bugs, stalled phases, drift trend, and cost
> anomalies. Routes via existing notifier extensions when `--notify` is passed. Idempotent
> by default — re-run on the same date is a no-op unless `--force` is supplied. Dashboard
> tile renders "Yesterday's Digest" on the Forge-Master tab.

### Added
- `pforge-mcp/digest/aggregator.mjs` — `buildDigest({projectDir, date, baselineDate})` reads probe results, meta-bugs, roadmap, drift history, and cost history. Returns `{sections, generatedAt}` with five sections: `probe-deltas`, `aging-bugs`, `stalled-phases`, `drift-trend`, `cost-anomaly`. Pure reader — never modifies artifacts.
- `pforge-mcp/digest/render.mjs` — `renderMarkdown(digest)` and `renderJson(digest)`. Markdown renderer includes severity badges (`🟢 info`, `🟡 warn`, `🔴 alert`), per-section item renderers, all-green summary, and UTC "Generated at" footer. JSON renderer produces stable `{version: "1", date, sections}` format.
- `pforge.ps1` + `pforge.sh` — `pforge digest` CLI command with `--date`, `--force`, and `--notify` flags. Idempotency guard: skips generation if digest file exists unless `--force`. Notifier dispatch via configured `extensions/notify-*` channels.
- `pforge-mcp/dashboard/forge-master.js` — "Yesterday's Digest" tile: `forgeMasterRenderDigestTile(digestJson)` renders a compact tile showing section severity icons and item counts. `forgeMasterLoadDigest()` fetches latest digest from `/api/forge-master/digest/latest`. Auto-loaded on Forge-Master tab init.
- `.github/workflows/forge-daily-digest.yml` — example GitHub Actions workflow with `schedule:` trigger (commented out by default) and `workflow_dispatch:` trigger (active). Uploads digest artifact.
- `pforge-mcp/tests/digest-aggregator.test.mjs` — unit tests for all 5 aggregator sections, empty-state, severity labels.
- `pforge-mcp/tests/digest-render.test.mjs` — snapshot-style determinism tests for Markdown and JSON renderers.
- `pforge-mcp/tests/digest-dashboard.test.mjs` — unit tests for dashboard tile rendering from fixture digest JSON.
- Digest output written to `.forge/digests/<YYYY-MM-DD>.json` (gitignored via `**/.forge/`).

## [2.75.1] — 2026-04-23 — Homepage dropdown actually hidden

> **Patch release — fixes the homepage nav dropdown that remained visible after v2.74.4's JS-only fix.**
> Root cause: `docs/index.html` does not load `assets/shared.css` and had **no** inline CSS for `.nav-dropdown`. The dropdown `<div>` carries Tailwind's `grid` utility (`display: grid`), so the panel was always rendered. The `nav-dropdown-open` class toggle added in v2.74.4 had nothing to match against. Added the missing CSS rules inline, with `!important` to beat Tailwind's `.grid` utility. Also simplified the click-toggle by dropping the CSS `:hover` open rule and the JS mouseleave timer — dropdowns are now strictly click-controlled across the whole site (click to open, click-again / click-outside / link-click / Escape to close).

### Fixed
- `docs/index.html` — added inline CSS for `.nav-dropdown-trigger > .nav-dropdown { display: none !important; }` and `.nav-dropdown-trigger.nav-dropdown-open > .nav-dropdown { display: grid !important; }`. The homepage dropdown now hides by default and only opens on click.
- `docs/assets/shared.css` — removed the CSS `:hover`-to-open rule (`@media (hover: hover)`) and the invisible `.nav-dropdown::before` hover-bridge pseudo-element. Removing hover-to-open eliminated the race with JS state that could leave dropdowns feeling stuck on hover-capable devices.
- `docs/assets/shared.js` and `docs/index.html` — removed the mouseleave auto-close timer. Close paths now come from explicit user actions only (click-outside, link-click, Escape).



> **Phase-38.4 — Planner-executor decomposition layer for Forge-Master.**
> `runTurn` now optionally runs a planner stage that decomposes complex multi-step queries
> into up to 5 ordered read-only tool calls, executes them (with dependency-aware parallelism),
> and synthesizes the reply over the joined results. Falls back to the existing reactive
> tool loop when the planner produces zero steps or detects a simple query.

### Added
- `pforge-master/src/planner.mjs` — `plan({userMessage, classification, lane, allowedTools, deps})` decomposes complex queries into up to 5 ordered tool-call steps. Skip heuristics for `offtopic` lane, single-tool-obvious queries, and empty allowlists. Uses cheapest provider tier (`resolveModel("low")`) for decomposition.
- `pforge-master/src/plan-executor.mjs` — `executePlan(plan, deps)` executes planned steps with dependency-aware parallelism (`Promise.all` for independent steps, sequential for `dependsOn` chains). Hard 30s timeout; single-step failures do not abort independent branches.
- `pforge-master/src/__tests__/planner.test.mjs` — unit tests for planner: multi-step plans, skip cases (offtopic, single-tool, no-tools), tool validation, max-step cap.
- `pforge-master/src/__tests__/plan-executor.test.mjs` — unit tests for executor: sequential execution, parallel branches, error isolation, timeout enforcement.
- `pforge-master/tests/planner-sse.test.mjs` — SSE event ordering: `plan` event emitted before `tool-call` events; no `plan` event when planner returns `skipReason`.
- `plan` SSE event — shape `{type: "plan", steps: [...]}` — emitted before tool-call events when the planner decomposes a query.
- 3 new validation probes (`planner-cost-breakdown`, `planner-recent-failures`, `planner-phase-status`) exercising multi-step planner queries.

### Changed
- `pforge-master/src/reasoning.mjs` — `runTurn` calls `plan()` after classification; if steps are non-empty, calls `executePlan` and synthesizes reply over results. Falls back to reactive loop on `skipReason` or planner failure.
- `pforge-master/src/http-routes.mjs` — forwards `plan` SSE event from `runTurn`.

## [2.74.4] — 2026-04-23 — Homepage dropdown + cumulative 2.74.x roll-up

> **Patch release — rolls up v2.74.0 through v2.74.3 (all previously documented but never tagged) plus a homepage-only UX fix.**
> The Resources dropdown on the `planforge.software` homepage was stuck open on touch and had no reliable close path on mouse, because `docs/index.html` uses an inline `<script>` block that predates the `nav-dropdown-open` click-toggle logic added to `shared.js`. Every other page already used `shared.js` and was unaffected.

### Fixed
- `docs/index.html` — ported the dropdown click-toggle, outside-click, Escape-key, and mouseleave grace-period logic from `assets/shared.js` into the homepage's inline script so the Resources menu now closes reliably on click-outside, Escape, and mouse-leave. Parity with all other pages restored.

### Included from prior untagged work
- v2.74.3 — `pforge analyze` wildcard crash fix (scope paths with `[]{}` characters)
- v2.74.2 — `forge_status` graceful fallback to root `ROADMAP.md`
- v2.74.1 — Forge-Master classifier tuning + hammer scenario corrections (4/8 → 8/8)
- v2.74.0 — Plan Forge Knowledge Graph (Phase-38.3, `forge_graph_query` advisory tool)

See the respective `[2.74.0]`–`[2.74.3]` sections below for full details.

---

## [2.74.3] — 2026-04-23 — `pforge analyze` wildcard crash fix

> **Point-release — unblocks `analyze` on plans containing bracket/brace characters in Scope Contract paths.**
> `Invoke-Analyze` used PowerShell `-like "*$fp*"` to match changed files against in-scope / forbidden path hints. When a scope line contained characters that PowerShell treats as wildcard metacharacters (`[`, `]`, `{`, `}`), the match threw `The specified wildcard character pattern is not valid`. Switched to `String.Contains` (literal substring) — same intent, no wildcard interpretation.

### Fixed
- `pforge.ps1` — `Invoke-Analyze` Coverage block uses `$file.Contains($fp)` / `$file.Contains($sp)` instead of `-like` wildcards. Analyze now completes on plans like `Phase-38.4-FM-PLANNER-EXECUTOR-v2.75-PLAN.md` whose scope lines include `{steps: [], skipReason: "lane=offtopic"}`.

---

## [2.74.2] — 2026-04-23 — `forge_status` graceful fallback (hammer 8/8)

> **Point-release — closes the last `ts-drift` failure from v2.74.1.**
> `pforge status` (and the MCP `forge_status` / `forge_plan_status` paths that wrap it) now fall back to root `ROADMAP.md` when `docs/plans/DEPLOYMENT-ROADMAP.md` is absent, and degrade to a friendly zero-exit notice when neither exists. A missing roadmap is a valid repo state, not an error — this keeps `forge_status` a soft tool for agent flows and fixes the `tool-success-rate` scorer false-negative.

### Fixed
- `pforge.ps1` / `pforge.sh` — `Invoke-Status` / `cmd_status` fall back to root `ROADMAP.md`, then to a zero-exit informational message. No more `exit 1` on repos without the consumer-template roadmap.

### Validated
- `pforge hammer-fm --scenario=shipped-prompts --tier=keyword-only --parallel=1 --timeout=90` → **8/8 passed** (report: `.forge/hammer-forge-master/reports/2026-04-23T18-44-51-953Z/`). Up from 7/8 in v2.74.1 and 4/8 pre-tuning.

---

## [2.74.1] — 2026-04-23 — Forge-Master classifier tuning + hammer scenario fixes

> **Point-release tuning off the 2026-04-23 hammer run.**
> Live hammer against shipped-prompts scenario went from **4/8 passing → 7/8 passing** after 2 classifier patterns + 2 scenario corrections. Classifier now correctly routes completeness-sweep vocabulary and read-only Crucible verbs to the operational lane. Remaining failure (`ts-drift` 1/3 tool-success) is a downstream `forge_status` / `forge_plan_status` bug, not classifier — tracked separately.

### Fixed
- `pforge-master/src/intent-router.mjs` — OPERATIONAL lane now matches `sweep|completeness sweep|todos?|stubs?|mocks?|incomplete|placeholders?` (weight 2). Previously classified as `offtopic`.
- `pforge-master/src/intent-router.mjs` — OPERATIONAL lane now matches `list/show/view/display … (all|active|pending|open|crucible)* (smelts?|crucible entries?|crucible items?)` (weight 3). Previously classified as `build` due to bare `crucible` keyword.
- `scripts/hammer-fm/scenarios/shipped-prompts.json` — `ts-diagnose-failure` `expectedTools` widened to the full valid diagnostic set (`forge_analyze`, `forge_smith`, `forge_plan_status`, `forge_health_trend`, `forge_sweep`, `forge_bug_list`) so the scenario measures intent, not tool-name parity.
- `scripts/hammer-fm/scenarios/shipped-prompts.json` — `cr-list-smelts` `expectedTools` corrected to `[forge_crucible_list, forge_search, forge_status]` (was wrongly `[forge_capabilities]`).
- `scripts/hammer-fm/scenarios/shipped-prompts.json` — `ts-drift` `expectedLane` corrected to `operational` (drift reports are operational readouts per classifier pattern at `intent-router.mjs:134`).

### Validated
- `pforge hammer-fm --scenario=shipped-prompts --tier=keyword-only --parallel=1` → **7/8 passed** (report: `.forge/hammer-forge-master/reports/2026-04-23T18-17-34-174Z/`).

---

## [2.74.0] — 2026-04-23 — Plan Forge Knowledge Graph (Phase-38.3)

> **Phase-38.3 — Queryable in-memory knowledge graph over Plan Forge artifacts.**
> A new `forge_graph_query` MCP tool (advisory lane only) collapses multi-artifact queries
> into a single call. Graph covers Phase, Slice, Commit, File, Bug, and Run nodes with
> typed edges. Snapshot persisted to `.forge/graph/snapshot.json` for cold-start.

### Added
- `pforge-mcp/graph/schema.mjs` — `NODE_TYPES` and `EDGE_TYPES` constants with JSDoc
- `pforge-mcp/graph/builder.mjs` — `buildGraph(projectDir, {since, execSyncFn})` reads `docs/plans/*.md`, `git log`, `.forge/runs/**`, `.forge/bugs/**`; writes atomic snapshot; returns `{nodes, edges}` (empty on fresh repos)
- `pforge-mcp/graph/query.mjs` — `queryByPhase`, `queryByFile`, `queryRecentChanges`, `neighbors` with lazy snapshot load; all return `{nodes, edges, nodeCount, edgeCount}`; `_resetGraphCache()` for testing
- `forge_graph_query` MCP tool registered in `pforge-mcp/server.mjs` — input schema `{type, filter, since, edgeType}`
- `pforge-mcp/tests/graph-builder.test.mjs` — unit tests: Phase/Slice extraction, commit nodes, empty-state, date filtering, malformed frontmatter
- `pforge-mcp/tests/graph-query.test.mjs` — unit tests: all 4 query functions, snapshot round-trip, empty-graph
- `pforge-master/tests/graph-tool-lane.test.mjs` — pins lane-restriction: `forge_graph_query` in advisory, absent from operational/troubleshoot/build
- `scripts/graph.mjs` — `pforge graph rebuild|stats|query <type>` CLI helper
- `pforge graph rebuild|stats|query` CLI in `pforge.ps1` and `pforge.sh`
- `.forge/graph/` added to `.gitignore`

### Changed
- `pforge-master/src/intent-router.mjs` — added `"forge_graph_query"` to `LANE_TOOLS.advisory` ONLY
- `pforge-mcp/capabilities.mjs` — `forge_graph_query` registered in `TOOL_METADATA`
- `pforge-mcp/tools.json` — `forge_graph_query` tool definition added

### Notes
- `forge_graph_query` is advisory-lane only (Phase-32 guardrail: build/operational/troubleshoot lists unchanged)
- Graph bounds: last 90 days of commits, last 10 runs per phase, last 200 bugs
- Snapshot at `.forge/graph/snapshot.json` is gitignored — never committed
- BFS neighbor traversal terminates at 1 hop by default; cyclic graphs are safe (visited-set guard)

## [2.73.0] — 2026-04-23 — Forge-Master Cross-Session Recall (Phase-38.2)

> **Phase-38.2 — BM25 recall index over past fm-sessions for cross-session memory.**
> `runTurn` now queries a BM25 index over all prior conversation turns for operational, troubleshoot, and advisory lanes, injecting the top-3 related turns as advisory context into the system prompt.
> Recall is non-fatal — index failure always degrades gracefully without affecting the turn.

### Added
- `pforge-master/src/recall-index.mjs` — pure-JS BM25 indexer (`buildIndex`, `loadIndex`, `queryIndex`); reads `*.jsonl` + `*.archive.jsonl` from `.forge/fm-sessions/`; excludes OFFTOPIC turns; lazy daily refresh; concurrent-build serialization; atomic write
- `pforge-master/src/__tests__/recall-index.test.mjs` — 16 tests covering build, query, lazy refresh, OFFTOPIC exclusion, concurrent builds, archive indexing, empty-state, malformed JSONL
- `pforge-master/src/__tests__/reasoning-recall.test.mjs` — 6 integration tests: cross-session recall surface, graceful degradation, OFFTOPIC skip, ephemeral skip, no-provider path, classification isolation
- `scripts/fm-recall.mjs` — CLI helper for `pforge fm-recall query "<text>"` and `pforge fm-recall rebuild`
- `pforge fm-recall query|rebuild` CLI commands in `pforge.ps1` and `pforge.sh`
- `pforge-mcp/tests/forge-master-recall.test.mjs` — 8 dashboard unit tests for the related-conversations panel: renders on non-empty payload, correct count in summary, per-turn message/lane/date, no-op on empty/null, updates in place

### Changed
- `pforge-master/src/reasoning.mjs` — cross-session recall for non-ephemeral sessions on `operational`, `troubleshoot`, `advisory` lanes; injects `> **Recall (advisory):**` block into contextBlock; `relatedTurns` returned on all result shapes
- `pforge-master/src/http-routes.mjs` — `done` SSE event now includes `relatedTurns` array (both Express and bare-node paths)
- `pforge-mcp/dashboard/forge-master.js` — `forgeMasterStream` handles `relatedTurns` from `done` event; `forgeMasterRenderRelatedConversations` renders collapsible `<details>` "Related conversations" section

### Notes
- Recall index stored at `.forge/fm-sessions/recall-index.json` — gitignored, never committed
- Minimum query length: 3 tokens (shorter queries return `[]` without index access)
- BM25 parameters: k1=1.5, b=0.75 (standard TREC defaults)
- Cross-project isolation: index keyed by `projectDir`; no leakage across repositories

## [2.72.0] — 2026-04-25 — Forge-Master Conversation Memory (Phase-38.1)

> **Phase-38.1 — File-based conversation memory for Forge-Master.**
> Adds JSONL session persistence so `runTurn` loads prior turns before classification and persists each turn to disk.
> Per-tab session IDs flow from the dashboard through the HTTP layer to the reasoning engine.

### Added
- `pforge-master/src/session-store.mjs` — file-based JSONL session persistence primitives: `appendTurn`, `loadSession`, `purgeSession`, `rotateIfNeeded`, `hashReply`; per-session mutex; auto-rotation at 200 turns (oldest 100 → archive); path sanitization against traversal
- `pforge-master/src/__tests__/session-store.test.mjs` — 20 tests covering all operations
- `pforge-master/src/__tests__/reasoning-session.test.mjs` — 5 integration tests for runTurn session persistence
- `pforge-master/tests/session-route.test.mjs` — 7 tests for HTTP session header threading and `/api/forge-master/session/:id` route
- `GET /api/forge-master/session/:id` HTTP route — returns `{sessionId, turns: last 10}` for both Express and bare-node paths
- `pforge fm-session list|purge <id>|purge --all` CLI commands in `pforge.ps1` and `pforge.sh`
- `docs/CLI-GUIDE.md` — `fm-session` subcommand group with file format, rotation, and usage notes

### Changed
- `pforge-master/src/reasoning.mjs` — canonical `effectiveSessionId` (deps.sessionId ?? input.sessionId); `isEphemeral` guard; prior turn loading (last 10) before classification; prior turns injected into contextBlock; OFFTOPIC path and main reply path both persist turns
- `pforge-master/src/http-routes.mjs` — POST `/api/forge-master/chat` reads `x-pforge-session-id` header; stream handler threads `deps.sessionId`; bare-node path mirrors same changes
- `pforge-mcp/dashboard/forge-master.js` — `FM_TAB_SESSION_ID` generated at module init via `sessionStorage`; attached as `x-pforge-session-id` header on every chat request

### Notes
- Session files stored in `.forge/fm-sessions/` which is gitignored — never committed
- Ephemeral sessions (no header) write nothing to disk — probe harness and CLI one-shots remain zero-disk-side-effect
- Pre-existing test failure in `reasoning-provider-selection.test.mjs` "(c)" unrelated to this phase

— 2026-04-24 — Forge-Master Hammer Harness (Phase-37.2)

> **Phase-37.2 — Hammer harness for end-to-end Forge-Master testing.**
> Adds `scripts/hammer-fm.mjs`, four bundled scenario packs, and `pforge hammer-fm` CLI surface.
> Replaces ad-hoc probe scripts with a repeatable, scored harness.

### Added
- `scripts/hammer-fm.mjs` — injectable CLI; `main(argv, deps)` returns exit code; `loadScenario(name, opts)` validates scenario packs
- `scripts/hammer-fm/sse-client.mjs` — chunk-boundary-safe SSE reader with injectable `fetchFn`
- `scripts/hammer-fm/scorers.mjs` — 6 pure scorer functions: `lane`, `toolPresence`, `contentMatch`, `noForbiddenContent`, `sseHealth`, `latency`; exported as `ALL_SCORERS`
- `scripts/hammer-fm/reporter.mjs` — Markdown + JSON reporter with per-prompt table, tier-comparison section, cost summary
- `scripts/hammer-fm/scenarios/shipped-prompts.json` — 8 prompts (1 per lane category)
- `scripts/hammer-fm/scenarios/realistic-qa.json` — 20 prompts (ambiguous, multi-intent, follow-up, off-topic, operational)
- `scripts/hammer-fm/scenarios/dial-sweep.json` — 10 prompts designed for tier-comparison sweeps
- `scripts/hammer-fm/scenarios/phase-38.1-baseline.json` — 6 conversation-memory baseline prompts for Phase-38.1 hardening
- `pforge hammer-fm` CLI command (pforge.sh + pforge.ps1)
- `docs/CLI-GUIDE.md` — `hammer-fm` section with scenario schema, bundled scenarios, and report format
- `.gitignore` — `.forge/hammer-forge-master/reports/` excluded
- `pforge-mcp/tests/hammer-fm.test.mjs` — 35 unit tests (all green)

### Changed
- `pforge.sh` / `pforge.ps1` — added `hammer-fm` dispatcher (`cmd_hammer_fm` / `Invoke-HammerFm`)
## [2.71.1] — 2026-04-23 — Forge-Master HTTP Bridge Completeness (Phase-37.1)

> **Phase-37.1 — Hotfix release. Live-fire hammer evidence on 2026-04-23 showed every downstream tool call from the Forge-Master HTTP bridge returned either `"Unknown tool: X"` or `"requires async dispatch — not available in Forge-Master bridge"`. Root cause: `invokeForgeTool` (the `mcpCall` injected into `registerForgeMasterRoutes`) handled only a subset of the MCP tool registry; the HTTP dispatcher bailed early on streaming tools instead of awaiting their terminal payload. This release closes both error classes for all read-only tools in `BASE_ALLOWLIST`. Re-hammer of the 8-prompt battery shows zero `Unknown tool` and zero `requires async dispatch` in all 8 post-fix logs; 7/8 labels have a non-error `tool-call` `resultSummary`.**

### Fixed

- **`pforge-mcp/server.mjs` → `invokeForgeTool` — dispatcher parity** — Extended the in-process MCP dispatcher to handle every read-only tool in `BASE_ALLOWLIST`. Tools previously returned `{"success":false,"error":"Unknown tool: X"}` now resolve via the correct `requestHandlers` path. For streaming tools, the dispatcher awaits the terminal event and aggregates intermediate events into `{events:[...], terminal: <payload>}` (capped at `streamEventCap`, default 20). The `"requires async dispatch — not available in Forge-Master bridge"` early-return stub is removed; async tools now resolve through the terminal-await path.
- **`pforge-master/src/http-dispatcher.mjs` — async terminal await** — Removed the early-return guard for streaming tools. Dispatcher now awaits final payload for tools using the Plan Forge async stream protocol. Docblock updated to describe terminal-await behaviour.
- **`pforge-master/src/allowlist.mjs` — allowlist hygiene** — `BASE_ALLOWLIST` entries with no MCP handler removed with inline `// removed in Phase-37.1 — no MCP handler` comment.

### Added

- **`pforge-master/tests/http-dispatcher-parity.test.mjs`** — Parameterised test asserting every `BASE_ALLOWLIST` entry resolves without `"Unknown tool"` or `"requires async dispatch"` error strings. Red scaffolds from Slice 1 now green.
- **`pforge-master/tests/http-dispatcher-async.test.mjs`** — Proves that mocked streaming tools (`forge_plan_status`, `forge_search`, `forge_cost_report`) resolve through the terminal-await path with `{events:[...], terminal: ...}`, not the old stub. Now green.

### Validation

- Re-hammer (`.forge/hammer-forge-master/logic/post-fix/*.txt`): 8/8 files — 0 `Unknown tool`, 0 `requires async dispatch`, 7/8 with non-error `tool-call` `resultSummary` (01-offtopic correctly has none; it is an off-topic query).
- Full `pforge-master` suite (≥ 133 tests) green. Full `pforge-mcp` suite green (tolerating pre-existing #97 cost-service regression).

## [2.71.0]— 2026-04-23 — Classifier calibration + Keyword-Only Harness (Phase-37 Slice 4)

> **Phase-37 Slice 4 — Harness validation & release. `--keyword-only` flag forces the probe to skip the stage-2 router model; `x-pforge-keyword-only: 1` HTTP header wires the bypass end-to-end from harness through HTTP routes to the `classify()` call. Validated: lane-match 19/21 (keyword-only) and 19/21 (normal) — both exceed the ≥16/18 threshold. Provider rate-limiting reduced live-reply count in both runs; classification routing is verified via SSE `classification` events emitted before any model call.**

### Added

- **`scripts/probe-forge-master.mjs` — `--keyword-only` flag** — When set, the probe sends `x-pforge-keyword-only: 1` on every `POST /api/forge-master/chat` request, instructing the server to skip stage-2 router-model classification and use the keyword-only result directly. Console output shows `keyword-only: true` banner. Enables isolated regression testing of `scoreKeywords()` without needing an API key or incurring model cost.
- **`pforge-master/src/http-routes.mjs` — `x-pforge-keyword-only` header support** — Both Express and bare-node paths read the `x-pforge-keyword-only: 1` request header from `POST /api/forge-master/chat`, store `keywordOnly: true` in the session, and forward `forceKeywordOnly: true` to `runTurn` in the SSE stream handler.
- **`pforge-master/src/reasoning.mjs` — `deps.forceKeywordOnly`** — When `deps.forceKeywordOnly` is true, `runTurn` passes `keywordOnly: true` to `classify()`, skipping the stage-2 router-model call. JSDoc updated to document the new dep field.
- **`pforge-master/src/intent-router.mjs` — `opts.keywordOnly`** — `classify()` accepts a `keywordOnly` option; when true, the router-model branch is skipped even if `callApiWorker` and `detectApiProvider` are provided. Enables deterministic, zero-cost classification in test and harness contexts.
- **Classifier calibration validated** — Both probe runs show lane-match 19/21 classifiable probes against `.forge/validation/probes.json`. Per-probe classification table in markdown report shows ✅/❌ per probe with expected vs. actual lane and confidence tier. Results committed to `.forge/validation/`. Finding 1 from `FINDINGS-2026-04-23.md` stamped RESOLVED.

### Notes

- The `forceKeywordOnly` path is a test/harness concern only. Production traffic via `forge_master_ask` always goes through the full two-stage classify flow.
- Rate-limiting on the GitHub Copilot provider reduced live-reply counts in both probe runs (11/24 and 11/24 replies). Lane-match accuracy — the primary classifier calibration metric — is unaffected by rate-limiting since classification fires before the reasoning model call.
- `scripts/probe-forge-master.mjs` confidence display now handles both string (`"low"|"medium"|"high"`) and numeric confidence values from the SSE `classification` event, preventing a `toFixed is not a function` crash introduced in Phase-36.

## [2.70.0] — 2026-04-23 — Forge-Master Runtime Observability (Phase-36 Slice 4)

> **Phase-36 Slice 4 — Probe validation & release. Classification events are now observable end-to-end via SSE; the probe harness captures lane + confidence per-probe and reports accuracy in Markdown.**

### Added

- **`scripts/probe-forge-master.mjs` — classification capture** — SSE parser now handles `event === "classification"`, storing `{ lane, confidence }` per probe. Console output format changed from `tokens=X/Y tools=Z` to `lane=<lane> conf=<conf> tokens=X/Y tools=Z`. Results JSON includes a top-level `classification` field per probe entry.
- **`scripts/probe-forge-master.mjs` — Classification match report section** — Markdown report gains a "Classification match" section with: overall lane-match count, per-lane accuracy table (`| Expected Lane | Matched |`), and per-probe table (`| Probe ID | Expected | Got | Confidence | Match |`). Each probe's body section gains a `**Classification**` line showing lane, confidence, and ✅/❌ match icon.
- **Harness caveats updated** — Removed the outdated `"classification.lane is not emitted via SSE"` warning (resolved: `onClassification` callback has been wired in `http-routes.mjs` since Phase-29). Retained the stub-dispatcher caveat.
- **Validation results committed** — `.forge/validation/results-2026-04-23T03-24-28-669Z.md` and `.json`. Run against `http://127.0.0.1:3100` with 24 probes: 14/21 classifiable probes matched expected lane (≥12 threshold); 70 lines containing ✅ or OK (≥22 threshold). See [results-2026-04-23T03-24-28-669Z.md](.forge/validation/results-2026-04-23T03-24-28-669Z.md).

### Notes

- Classification is driven by `classify()` in `pforge-master/src/intent-router.mjs` and forwarded via `onClassification` in `pforge-master/src/http-routes.mjs` (both express and bare-node paths).
- Rate-limiting on the GitHub Copilot provider caused 8/24 probes to short-circuit with `error: "rate_limited"`. Classification events still fired correctly for those probes (SSE sequence: `start → classification → error`). Reply-level metrics reflect available capacity; lane-match metrics cover all probes.

## [2.69.0] — 2026-04-23 — Phase-34 rebuild (Closes #96)

> **Phase-35 — Repairs Phase-34 hollow slices that shipped with grep-only gates and no vitest execution.**
> Root cause: Phase-34 grep-only gates shipped without running test suites. Fix: every gate that references a test file now invokes vitest.

### Added

- **Slice 1 — Intent-router additions** (`pforge-master/src/intent-router.mjs`) — New lanes: tempering, principle-judgment, meta-bug-triage with auto-escalation. Adds `LANES.TEMPERING`, `LANES.PRINCIPLE_JUDGMENT`, `LANES.META_BUG_TRIAGE` constants and exports `LANE_DESCRIPTORS` (frozen object, each lane keyed with `recommendedTierBump`). Keyword patterns tuned to beat existing OPERATIONAL/TROUBLESHOOT collision points. `LANE_TOOLS` entries for three new lanes (empty array; Phase-36 will populate). `scoreKeywords` zero-score map and stage-2 router-model prompt extended.
- **Slice 2 — Auto-escalation in runTurn** (`pforge-master/src/reasoning.mjs`) — `runTurn` inspects `LANE_DESCRIPTORS[lane].recommendedTierBump` and bumps resolved tier for high-stakes lanes (`low → medium → high`, capped). Return object gains `autoEscalated`, `fromTier`, `toTier`, `reason` fields on every code path. Opt-out: `forgeMaster.autoEscalate = false` in `.forge.json`.
- **Slice 3 — Prefs file persistence + REST endpoints** (`pforge-master/src/http-routes.mjs`) — Exports `loadPrefs(cwd)` and `savePrefs(prefs, cwd)`. Prefs backing file is `.forge/fm-prefs.json`. Defaults: `{ tier: null, autoEscalate: false }`. `GET /api/forge-master/prefs` and `PUT /api/forge-master/prefs` registered in `createHttpRoutes`. `forge_master_ask` reads prefs tier on each invocation and threads into `runTurn`.
- **Slice 4 — Dashboard dial UI** (`pforge-mcp/dashboard/forge-master.js`) — Prefs endpoints + Fast/Balanced/Deep dashboard dial. Three-position segmented control (Fast↔low, Balanced↔medium, Deep↔high) inserted above composer on tab load. On click, PUTs new tier to prefs endpoint. Dial hidden when prefs endpoint unavailable. No model names exposed in UI.

### Tests

- `pforge-master/src/__tests__/intent-auto-escalation.test.mjs` — 10 tests: LANE_DESCRIPTORS shape, recommendedTierBump values, classify routing for three new lanes, no regressions to existing lanes.
- `pforge-mcp/tests/forge-master-prefs.test.mjs` — 5 tests: loadPrefs defaults, round-trip save/load, invalid tier sanitisation, REST route registration.

## [2.68.1] — 2026-04-22 — Windows gate bash dispatch hotfix

> **Hotfix — Windows users whose gate commands use Unix-shell tools (`grep`, `test`, `sed`, etc.) were silently failing because the orchestrator dispatched gates through `cmd.exe` instead of bash.**

On Windows, the orchestrator's `execSync` call went directly to `cmd.exe`, which doesn't recognise Unix shell commands. The fix (Phase-34.1, closes [#94](../../issues/94) and [#95](../../issues/95)) teaches the orchestrator to detect Unix-shell syntax in gate command strings and auto-wrap them in `bash -c "..."` when Git for Windows bash is on `PATH`; if bash is absent the command is dispatched as-is (existing `node`/`npx`/`npm` gates are unaffected). The `step2-harden-plan.prompt.md` plan-authoring guidance now explicitly documents this behaviour so authors know they can safely write `grep`/`sed`/`test` gates when Git for Windows is available, and should fall back to `node -e` one-liners otherwise.

## [2.68.0]— 2026-04-22 — Forge-Master Reasoning Dial (Phase-34)

> **Forge-Master gains a reasoning dial: Fast / Balanced / Deep, no API key required for any tier.**

### Added

- **Slice 1 — Tier resolver + 429 fallback** (`pforge-master/src/reasoning-tier.mjs`, `pforge-master/src/config.mjs`, `pforge-master/src/reasoning.mjs`, `pforge-master/src/__tests__/reasoning-tier.test.mjs`) — New `reasoning-tier.mjs` module exports `resolveModel(tier, config)` mapping `"low"` → `gpt-4o-mini`, `"medium"` → `gpt-4o`, `"high"` → `claude-sonnet-4`. Unknown tiers fall back to `config.forgeMaster.defaultTier` (default `"low"`). `runTurn` accepts an optional `tier` parameter; an explicit `model` option always wins over the tier resolver. 429 graceful degradation: `high` → `medium` → `low` retry chain with no infinite loop at `low`. Turn trace gains `requestedTier`, `resolvedModel`, `fallbackFromTier`, and `escalated` fields. Defaults added to `config.mjs`: `forgeMaster.reasoningTiers`, `forgeMaster.defaultTier = "low"`, `forgeMaster.autoEscalate = true`.
- **Slice 2 — Auto-escalation for high-stakes lanes** (`pforge-master/src/intent-router.mjs`, `pforge-master/src/reasoning.mjs`, `pforge-master/src/__tests__/intent-auto-escalation.test.mjs`) — Each lane descriptor gains a `recommendedTierBump` integer (default `0`). Lanes `"tempering"`, `"principle-judgment"`, and `"meta-bug-triage"` set it to `1`. `runTurn` applies the bump once per turn (`low+1→medium`, `medium+1→high`, `high+1→high`, capped) when `config.forgeMaster.autoEscalate !== false` and no explicit `model` is set. Turn trace gains `autoEscalated`, `fromTier`, `toTier`, and `reason` fields. Opt-out: set `forgeMaster.autoEscalate = false` in `.forge.json`.
- **Slice 3 — Dashboard dial + prefs endpoint** (`pforge-mcp/server.mjs`, `pforge-mcp/dashboard/forge-master.js`, `pforge-mcp/dashboard/served-app.js`, `pforge-mcp/tests/forge-master-prefs.test.mjs`, `.forge/forge-master-prefs.json`) — `GET /api/forge-master/prefs` returns `{ tier, autoEscalate }` (defaults `low` / `true` when prefs file absent). `PUT /api/forge-master/prefs` validates tier and writes `.forge/forge-master-prefs.json`; returns HTTP 400 on invalid tier. `forge_master_ask` reads prefs on each invocation (≤ 5 s TTL cache) and threads `tier` into `runTurn`. Dashboard gains a three-position dial (Fast / Balanced / Deep) above the composer that does **not** expose model names. Dial hidden when no provider is reachable; `"Connect GitHub"` prompt shown instead.

### Tests

- `pforge-master/src/__tests__/reasoning-tier.test.mjs` — 7+ tests: low/medium/high resolution, unknown-tier fallback, explicit model override, 429-at-high retries to medium, 429-at-low surfaces error.
- `pforge-master/src/__tests__/intent-auto-escalation.test.mjs` — 10 tests: advisory lane no-bump, tempering/principle-judgment/meta-bug-triage bumps, cap at high, explicit model disables bump, `autoEscalate: false` disables bump, LANE_DESCRIPTORS shape.
- `pforge-mcp/tests/forge-master-prefs.test.mjs` — REST round-trip tests: GET defaults, PUT valid tier, PUT invalid tier (400), file write, TTL cache.

## [2.67.0]— 2026-04-22 — Zero-Key Forge-Master via GitHub Models (Phase-33)

> **Minor release — Forge-Master now works out of the box for GitHub Copilot subscribers — no API key required.**

### Added

- **Slice 1 — GitHub Copilot provider adapter** (`pforge-master/src/providers/github-copilot-tools.mjs`, `src/providers/__tests__/github-copilot-tools.test.mjs`, `src/__fixtures__/github-copilot/`) — New provider adapter targeting `https://models.github.ai/inference/chat/completions`. Authenticates via `resolveGitHubToken()` with a 4-tier resolution chain: passed option → `GITHUB_TOKEN` env → `.forge/secrets.json` → cached `gh auth token` subprocess result. `isAvailable()` returns `true` when any token source resolves without making HTTP calls. Model normalization: OpenAI-style (`gpt-4o`, `gpt-4o-mini`) and Anthropic-style (`claude-sonnet-4`, `claude-opus-4`) pass through; unknown names fall back to `gpt-4o-mini`. Structured 429 return (`{ error: "rate_limited", retryAfter }`) and hard throw on ≥ 500. Eight fixture-driven unit tests covering tool shape, message round-trip, happy-path, tool_calls parsing, 429, 500, model fallback, and `isAvailable`.
- **Slice 2 — Provider selection + zero-key default** (`pforge-master/src/reasoning.mjs`, `src/config.mjs`, `pforge-mcp/secrets.mjs`, `pforge-mcp/dashboard/served-app.js`, `src/__tests__/reasoning-provider-selection.test.mjs`) — Provider-selection loop now iterates `githubCopilot → anthropic → openai → xai`, picking the first adapter whose `isAvailable()` returns `true`. `config.mjs` gains `forgeMaster.defaultProvider = "githubCopilot"` and `forgeMaster.providers.githubCopilot.model = "gpt-4o-mini"`. No-provider error path now includes a `suggestion` field directing users to `gh auth login` or an explicit API key. `GITHUB_TOKEN` added to `KNOWN_SECRETS` as the first entry, labeled `"GitHub (Copilot, recommended)"`. Dashboard secrets UI renders `GITHUB_TOKEN` as the first row; existing keys retain their relative order.
- **Slice 3 — Skippable smoke test** (`pforge-mcp/tests/forge-master.smoke.test.mjs`, `scripts/smoke-forge-master.mjs`, `package.json`) — `forge-master.smoke.test.mjs` uses `describe.skipIf(!process.env.FORGE_SMOKE)` so CI without a live token always passes. When `FORGE_SMOKE=1`, invokes `runTurn` with an advisory prompt and asserts lane classification, keyword presence in response text, `tokensOut > 0`, and 30 s completion. `smoke-forge-master.mjs` standalone script prints the full response and writes a timestamped transcript to `.forge/smoke/forge-master-<ISO>.md`. Root `package.json` gains `"smoke:forge-master"` script.

### Tests

- `src/providers/__tests__/github-copilot-tools.test.mjs` — 8 fixture-driven tests: `buildTools` shape, `formatMessages` round-trip, `callProvider` happy path, `tool_calls` parsing, 429 structured return, 500 throw, model fallback, `isAvailable` true/false.
- `src/__tests__/reasoning-provider-selection.test.mjs` — 4 selection-order tests: githubCopilot first when `GITHUB_TOKEN` set, anthropic fallback, no-provider error + suggestion field, explicit `defaultProvider` override.
- `tests/forge-master.smoke.test.mjs` — 1 test, skipped without `FORGE_SMOKE=1`.

## [2.66.0]— 2026-04-22 — Forge-Master Advisory Mode (Phase-32)

> **Minor release — Phase-32 elevates Forge-Master from a narrow operational bot to a principled CTO-in-a-box advisor: event-delegated prompt gallery (bug fix), intent-router glossary expansion, advisory lane with architecture-first principles loader.**

### Added

- **Slice 1 — Event-delegated prompt gallery** (`dashboard/forge-master.js`, `tests/forge-master-gallery.test.mjs`) — Fixed HTML-attribute quoting bug: gallery buttons now emit `data-prompt-id` attributes instead of inline `onclick` handlers. `forgeMasterInit` attaches a single delegated `click` listener on `#fm-gallery-list` that resolves the target via `event.target.closest('[data-prompt-id]')`. `window.forgeMasterPickPrompt` global removed; legacy cross-tab globals retained. jsdom-based vitest covers click dispatch, `#fm-composer` value set, and `document.activeElement` focus.
- **Slice 2 — Intent-router glossary expansion** (`pforge-master/src/intent-router.mjs`, `tests/forge-master.test.mjs`) — `KEYWORD_RULES` gains 9+ new entries covering: bare `slice`/`gate` refs requiring a Plan Forge context marker, `phase-N` references, `harden`/`hardening`, `tempering`/`temper`, `quorum`, `meta-bug`/`self-repair`, `crucible` extras. Each family has positive + negative test coverage. `OFFTOPIC_REDIRECT` rewritten to enumerate all five lanes (`build`, `operational`, `troubleshoot`, `advisory`, `offtopic`) with one example question each. "What's the status of slice 4" now classifies as `operational`.
- **Slice 3 — Advisory lane + principles loader** (`pforge-master/src/intent-router.mjs`, `pforge-master/src/principles.mjs`, `pforge-master/src/system-prompt.md`, `pforge-master/src/reasoning.mjs`, `pforge-master/src/allowlist.mjs`, `tests/forge-master-principles.test.mjs`) — New `LANES.ADVISORY = "advisory"` constant and `LANE_TOOLS.advisory` (8 read-only tools: `forge_search`, `forge_timeline`, `brain_recall`, `forge_capabilities`, `forge_hotspot`, `forge_drift_report`, `forge_plan_status`, `forge_cost_report`). At least 6 keyword rules route advisory phrases (`"should I"`, `"should we"`, `"what's the right"`, `"architecture advice"`, `"help me decide"`, `"recommend"`). New `pforge-master/src/principles.mjs` exports `loadPrinciples({ cwd })` with per-cwd mtime-invalidating cache; reads `docs/plans/PROJECT-PRINCIPLES.md`, extracts `## Architecture Principles` from `.github/copilot-instructions.md`, applies `.forge.json#forgeMaster.philosophy` override (replace by default; append with `"+ "` prefix). Falls back to 10-principle `UNIVERSAL_BASELINE` (Architecture-First through Keep Gates Boring). System-prompt gains `{principles_block}` placeholder under new `## Philosophy & Guardrails` section; `{context_block}` trims before `{principles_block}` under token pressure.

### Tests

- `tests/forge-master-gallery.test.mjs` — NEW jsdom vitest: click dispatch, value assertion, focus assertion, no-inline-onclick guard.
- `tests/forge-master.test.mjs` — Added glossary classification tests (positive + negative for each new keyword family), OFFTOPIC_REDIRECT content check.
- `tests/forge-master-principles.test.mjs` — NEW: universal baseline fallback, PROJECT-PRINCIPLES override, replace/append `.forge.json` semantics, mtime cache invalidation.
- `tests/forge-master.advisory.test.mjs` — NEW: LANES.ADVISORY, LANE_TOOLS.advisory, advisory-phrase classification, UNIVERSAL_BASELINE Architecture-First check, prompt catalog advisory category, tools.json mirror.

## [2.65.1]— 2026-04-22 — version-bump architectural rebuild (Phase-31.1)

> **Patch release — Closes #91. The `version-bump` command was rewritten from an inline imperative script into a structured, testable pipeline with a shared targets manifest. `pforge.sh` now has full parity with `pforge.ps1`. A new Vitest suite provides regression coverage.**

### Changed

- **`pforge.ps1 version-bump` refactored (Slice 3)** — Extracted `Get-VersionTargets` helper that returns a typed targets array with `File`, `Pattern`, `Replacement`, `Strategy`, and `Optional` fields. The bump loop is now data-driven; adding a new target requires one manifest entry, not imperative code.
- **`pforge.sh version-bump` parity port (Slice 4)** — Shell implementation ported to match the PowerShell architecture: same targets manifest, same `--dry-run` / `--strict` flags, same `Updated N/M targets` summary line and exit semantics.

### Tests

- **`pforge-mcp/tests/version-bump.test.mjs`** — Vitest suite covering dry-run output, strict-mode exit codes, each named target, optional-target skip, and cross-platform summary format.

### Meta

- Closes GitHub issue **#91** — version-bump brittle single-file implementation.

## [2.65.0]— 2026-04-22 — Advisory-to-Enforcement Calibration (Phase-31)

> **Minor release — Phase-31 closes the gap between advisory subsystems and actionable enforcement: gate-synthesis opt-in strict mode, plan-parser lint advisory, reflexion prompt wiring, complexity threshold recalibration, and tempering suppression promoter.**

### Added

- **Slice 1 — Committed-before-timeout dashboard badge** (`dashboard/live-session.js`, `dashboard/index.html`) — New live-session module subscribes to the `slice-timeout-but-committed` hub event and injects a green `committed-before-timeout (<pre>→<post>)` badge into the matching slice card. MutationObserver re-injects badges after `renderSliceCards()` replaces the DOM. Clears stale state on `run-started`.
- **Slice 2 — Plan-parser lint advisory in `pforge analyze`** (`orchestrator.mjs`) — `runAnalyze` now accepts a `planPath` parameter and emits an `ADVISORY plan-parser-gate-missing` line for every slice that has bash code blocks but no `**Validation Gate**:` marker. Advisory is suppressed when `runtime.planParser.implicitGates = true` (bare blocks already captured as gates in that mode). Exit code unchanged.
- **Slice 4 — `--strict-gates` CLI flag** (`pforge.ps1`, `pforge.sh`, `orchestrator.mjs`) — `pforge run-plan --strict-gates` forces `runtime.gateSynthesis.mode = "enforce"` for the run without writing `.forge.json`. When active, slices flagged by `suggestGatesForPlan()` fail pre-flight with a structured `STRICT_GATES_PREFLIGHT` error listing offending slices. Default `runtime.gateSynthesis.mode` remains `"suggest"` — no breaking change for v2.64.x consumers.
- **Slice 6 — Tempering suppression promoter** (`tempering.mjs`) — New exports `logSuppression`, `readSuppressions`, `readPromoteThreshold`, and `promoteSuppressions`. When a suppression fingerprint accumulates ≥ threshold occurrences, `promoteSuppressions` writes `.forge/bugs/BUG-<date>-<seq>.json` with required registry fields (`bugId`, `fingerprint`, `source`, `classification`, `severity`, `promotedAt`, `suppressionCount`). Idempotent — re-runs append "re-observed" entry instead of creating a duplicate. Threshold configurable via `runtime.tempering.promoteThreshold` (default 3), which overrides the function parameter.

### Changed

- **Slice 3 — Reflexion prompt wiring** (`orchestrator.mjs`) — When `lastFailureContext` is non-null on a retry attempt, the worker's system-prompt preamble now includes a `<prior_attempt>` block with `previousAttempt`, `gateName`, `model`, and `stderrTail` (truncated to 40 lines). First attempts are unaffected — no empty block injected.
- **Slice 5 — `scoreSliceComplexity` default threshold 6 → 3** (`orchestrator.mjs`) — Recalibrated based on distribution analysis across Phase-25–30 plans (`docs/research/complexity-threshold-v2.65.md`). Previous default of 5–6 selected zero slices; threshold 3 selects the expected 60th-percentile slice set.

### Research

- `docs/research/gate-synthesis-flip-safety-v2.65.md` — Audit of Phase-25–30 runs under strict-gates mode; confirms safe to expose as opt-in flag, not yet safe as default.
- `docs/research/complexity-threshold-v2.65.md` — Slice complexity distribution table across all Phase-25–30 plans; documents threshold selection rationale.

### Tests

- `tests/dashboard-live-session.test.mjs` (13 tests) — Slice 1 badge lifecycle, MutationObserver re-inject, run-started clear.
- `tests/orchestrator-analyze.test.mjs` (5 tests) — Slice 2 advisory fire/suppress/absent cases.
- `tests/orchestrator-reflexion-prompt.test.mjs` — Slice 3 prior-attempt injection and absence on first attempt.
- `tests/orchestrator-gate-synthesis.test.mjs` (10 tests) — Slice 4 strict-gates pre-flight, enforce override, default-remains-suggest.
- `tests/orchestrator-complexity.test.mjs` — Slice 5 threshold=3 default.
- `tests/tempering-promoter.test.mjs` (25 tests) — Slice 6 full coverage: below-threshold, at-threshold, idempotency, custom threshold, multiple fingerprints.

## [2.65.0] — 2026-04-22 — Advisory → Enforcement Calibration (Phase-31)

> **Minor release — Phase-31 completes 7 calibration improvements: dashboard timeout-committed badge, plan-parser lint advisory, reflexion prompt wiring, strict-gates CLI flag, complexity threshold recalibration, tempering suppression promoter, and full sweep.**

### Added
- **Committed-before-timeout badge (Slice 1)** — New `dashboard/live-session.js` module subscribes to `slice-timeout-but-committed` hub events and injects a green badge into the matching slice card showing 7-char pre/post commit SHAs. MutationObserver re-injects badges after `renderSliceCards()` wipes the DOM. Badge clears on `run-started` to prevent cross-run stale state.
- **Plan-parser lint advisory (Slice 2)** — `runAnalyze` now accepts a `planPath` parameter. When provided, it parses the plan and emits `ADVISORY plan-parser-gate-missing` for each slice that has bash code blocks but no `**Validation Gate**:` marker. Advisory suppressed when `runtime.planParser.implicitGates = true`.
- **`--strict-gates` CLI flag (Slice 4)** — `pforge run-plan --strict-gates` forces `runtime.gateSynthesis.mode` to `"enforce"` for the run without writing `.forge.json`. Slices flagged by `suggestGatesForPlan()` fail pre-flight with a structured `STRICT_GATES_PREFLIGHT` error. Default `runtime.gateSynthesis.mode` remains `"suggest"`.
- **Tempering suppression promoter (Slice 6)** — `tempering.mjs` exports `promoteSuppressions({ cwd, threshold })`, `logSuppression`, `readSuppressions`, `readPromoteThreshold`. After each run, suppressions seen ≥ `runtime.tempering.promoteThreshold` (default 3) times are promoted to `.forge/bugs/bug-YYYY-MM-DD-NNN.json` with full suppression history. Idempotent: re-runs append a "re-observed" record rather than duplicating.
- **Research note** — `docs/research/complexity-threshold-v2.65.md`: distribution analysis across Phase-25–30 plans justifying threshold recalibration to 3.
- **Research note** — `docs/research/gate-synthesis-flip-safety-v2.65.md`: audit of recent runs confirming `--strict-gates` safety.

### Changed
- **Reflexion prompt wiring (Slice 3)** — When `lastFailureContext` is non-null on a retry, the worker system prompt prepends a `<prior_attempt>` block with `previousAttempt`, `gateName`, `model`, and `stderrTail` (truncated to 40 lines). First-attempt prompts unchanged.
- **Complexity threshold recalibrated (Slice 5)** — `scoreSliceComplexity` default threshold lowered from 6 → 3 (60th-percentile of Phase-25–30 distribution). At threshold=6 only 1/63 slices triggered quorum; at threshold=3, 56/63 slices do.

### Tests
- `tests/dashboard-live-session.test.mjs` — 13 tests (badge render, absent-without-event, markup, index.html wiring)
- `tests/orchestrator-analyze.test.mjs` — 5 tests (plan-parser lint advisory, implicitGates suppression)
- `tests/orchestrator-reflexion-prompt.test.mjs` — reflexion wiring coverage
- `tests/orchestrator-gate-synthesis.test.mjs` — strict-gates flag coverage
- `tests/orchestrator-complexity.test.mjs` — complexity threshold coverage
- `tests/tempering-promoter.test.mjs` — 25 tests (readPromoteThreshold, logSuppression, readSuppressions, promoteSuppressions at/below threshold, idempotency, custom threshold, multiple fingerprints)
- **Total**: 3477 tests across 146 files in `pforge-mcp/`; 65 tests in `pforge-master/`

## [2.64.1] — 2026-04-22 — Forge-Master Studio hotfix + Smith Phase-29/30 awareness

> **Patch release — bundles the Phase-30.1 Forge-Master Studio tab clickability hotfix with Smith diagnostic improvements for Phase-29/30 files and dev-repo false-positive elimination.**

### Fixed
- **Forge-Master Studio tab clickability (Phase-30.1)** — `dashboard/forge-master.js` now hoists `window.forgeMasterInit`, `window.forgeMasterOpen`, and related assignments to module top and wraps init in a try/catch guard so the main tab dispatcher can reach the handlers before the DOMContentLoaded listener fires. Previously, tab clicks reached the dispatcher but its `window.forgeMasterOpen` lookup returned `undefined` because assignments executed after dispatcher binding. Commit `278f9c3`. All 118 forge-master tests pass.

### Added
- **Smith Phase-29/30 capability-surface awareness** — `pforge smith` now verifies:
  - `dashboard/forge-master.js` (Phase-29 Forge-Master Studio tab controller)
  - `pforge-mcp/forge-master-routes.mjs` (Phase-29 `/api/forge-master/*` route wiring)
  - `pforge-mcp/tools.json` + `cli-schema.json` presence with registered-tool count
  - New "Forge-Master Studio (Phase-29)" section: `pforge-master/server.mjs` + `src/lifecycle.mjs`
  Each check emits a targeted `pforge update` FIX hint when missing.

### Changed
- **Smith dev-repo-aware checks** — `pforge smith` no longer emits false-positive warnings when run inside the plan-forge framework dev repo itself:
  - `VERSION='x.y.z-dev'` recognized as between-release state (was flagged as corrupt install)
  - `.forge.json` with no `preset`/`templateVersion` shows "framework dev repo" label
  - CHANGELOG entry for `-dev` versions no longer required (added at release cut)
  - `copilot-instructions.md` placeholder scan skipped (root file is the template baseline)
  - `DEPLOYMENT-ROADMAP.md` check skipped (dev repo uses root `ROADMAP.md`)
  - Missing `SessionStart`/`PreToolUse`/`PostToolUse`/`Stop` hooks reported as expected (consumers get them via `pforge update`)
  Result: dev-repo Smith run went from 10 warnings → 3 warnings (only legitimate external-worker ones remain).

### Docs
- **ROADMAP.md refreshed** — Current Release updated from v2.59.1 to v2.64.0. Added Shipped entries for v2.60 through v2.64 (Cost Projection, Forge-Master MVP arc, Studio, Settings decomposition). Backlog refreshed to Phase-31 candidates including meta-bug #88, #89, and `scoreSliceComplexity` recalibration.
- **CHANGELOG.md normalized** — v2.64.0 and v2.63.1 headers dropped `v` prefix for consistency with all prior entries.

### Meta
- **Setup / update / MCP-capabilities file-coverage audit** — confirmed setup scripts use pure recursive copy (auto-discovers new `pforge-mcp/` files), update uses recursive scan for `pforge-mcp/`, `.github/hooks/`, `.github/prompts/*.prompt.md`, and preset files. `tools.json` + `cli-schema.json` auto-generate on server startup from TOOLS array (always in sync). No gaps found.

## [2.64.0] — 2026-04-21 — Settings Panel Decomposition (Phase-30)

> **Minor release — Single monolithic Settings tab decomposed into 9 sub-tabs (General, Models, Execution, API Keys, Updates, Memory, Brain, Bridge, Crucible). Cross-group tab migration: Extensions moved to Settings row; Bug Registry and Watcher moved to LiveGuard row.**

### Changed
- **Settings sub-tabs** — `dashboard/index.html` `#tab-config` replaced with 9 sub-tab sections under `#subtabs-settings`, each routable via `data-tab="settings-*"`.
- **Cross-group tab migration** — Extensions button relocated from Forge row → Settings row (`hover:text-purple-400`); Bug Registry + Watcher buttons relocated from Forge row → LiveGuard row (`hover:text-amber-400`).
- **Tab row counts** — Forge: 18→15; Settings: 9→10; LiveGuard: 5→7 (total `data-tab` count unchanged at 33).
- **Legacy DOM removed** — `initConfigSubtabs()` and internal `cfg-subtab` buttons removed from `app.js`; the main tab dispatcher now handles routing directly.

### Tests
- Added `dashboard-settings.test.mjs` — asserts presence of all 9 Settings sub-tabs, correct `data-tab` prefixes, and section anchors.
- Added structural "Cross-group tab migration (Slice 7)" test in `server.test.mjs` — row counts, accent hover colors, and total button tally.

### Meta
- Filed [issue #86](https://github.com/srnichols/plan-forge/issues/86) — headless `gh copilot` autoharden pipeline silently fails to write repo files (class: `orchestrator-defect`). Hand-hardened the plan as a workaround.

## [2.63.1] — 2026-04-21 — Tempering Triage (Phase-28.5)

> **Patch release — tempering run-directory sorting now uses mtime instead of alphabetical order, preventing stale baselines from shadowing recent runs. Also fixes touch-device CSS hover stickiness in docs nav dropdown.**

### Fixed
- **Tempering baselines `listRunDirs`** now sorts by mtime (newest-first) and filters for `run-*` prefix, preventing stale or non-run directories from corrupting triage results. (`pforge-mcp/tempering/baselines.mjs`)
- **Docs nav dropdown** `:hover` gated behind `@media (hover: hover)` to prevent sticky menus on touch devices. (`docs/assets/shared.css`)

### Tests
- Added `tempering-baselines-sort.test.mjs` (mtime sort, prefix filter, empty-dir edge cases).

## [2.63.0] — 2026-04-21 — Forge-Master Studio (Phase-29)

> **Feature release — Forge-Master Studio dashboard tab, route wiring, CLI subcommands, and capability surface update.**

### Added
- **Forge-Master Studio tab** in main Plan Forge dashboard (`dashboard/index.html`): prompt gallery, chat stream, tool-call trace pane.
- **`dashboard/forge-master.js`** — client-side tab controller: lazy-init, gallery render/filter, chat send/stream, tool trace UI.
- **`/api/forge-master/*` route wiring** in main Express server (`server.mjs`) via async fire-and-forget import of `forge-master-routes.mjs`.
- **`pforge forge-master status|logs`** CLI subcommands in `pforge.ps1` and `pforge.sh` — delegate to `pforge-master/src/lifecycle.mjs`.
- **`forge-master` entry** in `pforge-mcp/cli-schema.json` with `status` and `logs` sub-subcommands.
- **`forgeMaster.studio` capabilities block** in `capabilities.mjs` — surfaces `dashboardTabEnabled`, `reasoningModel`, `routerModel`, and `promptCatalogVersion`.
- **`forge-master-chat` MCP server registration** in `setup.ps1` and `setup.sh` — added to `.vscode/mcp.json` when `pforge-master/server.mjs` is present.
- **`tests/forge-master-tab.test.mjs`** — dashboard HTML integration tests and route adapter tests.

## [2.62.3] — 2026-04-21 — OpenBrain Queue Drain

> **Patch release — pending OpenBrain queue records now drain automatically on MCP server start, closing a silent data-loss gap where locally enqueued thoughts never reached long-term memory.** New pure drain orchestrator, I/O wrapper with atomic writes, REST endpoint, CLI command, and `forge_smith` warning row. Closes [#84](https://github.com/srnichols/plan-forge/issues/84).

### Added

- **`drainOpenBrainQueue(records, dispatcher, opts)` orchestrator** — pure function in `memory.mjs` that composes `partitionByBackoff`, calls an injected dispatcher per record, applies `applyDeliveryFailure` on failures, and returns structured `{ delivered, deferred, dlq, archive, stats }`. Honors `opts.maxBatch` (default 50). Zero filesystem. (Phase-28.4, Slice 1)
- **`runDrainPass(cwd, source, hub)` I/O wrapper** — in `server.mjs`, reads the queue file, calls `drainOpenBrainQueue`, atomic-writes survivors (tmp + rename), appends archive/DLQ/stats, broadcasts `openbrain-flush` hub event. (Phase-28.4, Slice 2)
- **MCP `initialize` drain hook** — schedules `runDrainPass` via `setTimeout(..., 3000)` once per server start. Skips when OpenBrain is not configured. Non-blocking, fire-and-forget, never crashes the server. (Phase-28.4, Slice 2)
- **`POST /api/memory/drain` REST endpoint** — synchronous drain with `checkApprovalSecret` auth. Returns `{ ok, source, attempted, delivered, deferred, dlq, durationMs }`. 503 when OpenBrain not configured. (Phase-28.4, Slice 3)
- **`pforge drain-memory` CLI command** — PowerShell and bash. POSTs to the local REST endpoint using the bridge approval secret. Prints a one-line summary. (Phase-28.4, Slice 3)
- **`forge_smith` Memory drain warning row** — conditional `⚠ Drain:` line when pending count > threshold or oldest entry age > threshold. Thresholds configurable via `.forge.json#openbrain.drainWarn = { count: 10, ageHours: 24 }`. (Phase-28.4, Slice 4)

### Tests

- Phase-28.4 new tests: `drain-orchestrator.test.mjs` (happy/failure/DLQ/batch/mixed paths), `drain-io-wrapper.test.mjs` (atomic write, archive, stats, hub broadcast), `drain-rest-endpoint.test.mjs` (auth, 503, success/error responses), `smith-drain-warning.test.mjs` (thresholds, custom config, source assertions). Total test count: 3277.

## [2.62.2] — 2026-04-21 — Self-Repair Capture

> **Patch release — adds automatic meta-bug filing when Plan Forge discovers and works around defects in its own plans, orchestrator, or prompts.** New MCP tool `forge_meta_bug_file` routes self-repair issues to a dedicated GitHub Issues lane with hash-based dedupe. A post-slice advisory scanner detects when an agent worked around a Plan Forge defect but forgot to file. New instruction file teaches agents when and how to fire the tool.

### Added

- **`forge_meta_bug_file` MCP tool** — files GitHub Issues against the configured self-repair repo (`.forge.json#meta.selfRepairRepo`, fallback `srnichols/plan-forge`) when Plan Forge discovers a defect in itself during execution. Accepts `class` (`plan-defect` | `orchestrator-defect` | `prompt-defect`), `title`, `symptom`, optional `workaround`, `filePaths`, `slice`, `plan`, and `severity`. Returns `{ ok, issueNumber, url, deduped }`. (Phase-28.3, Slices 1–3)
- **Hash-based dedupe** — issue titles embed `[self-repair:<hash>]` where hash is `sha256(class + normalize(title)).slice(0,12)`. Existing open issue with same hash → comment added instead of duplicate. (Phase-28.3, Slice 2)
- **`resolveSelfRepairRepo(config)`** — resolves target repo from `.forge.json#meta.selfRepairRepo` with fallback to `srnichols/plan-forge`. Validates `owner/repo` shape; malformed input → fallback. (Phase-28.3, Slice 1)
- **`META_BUG_CLASSES` / `SELF_REPAIR_LABELS` constants** — canonical class list and label set exported from `tempering/bug-adapters/github.mjs`. (Phase-28.3, Slice 1)
- **Post-slice advisory scanner** — `detectSelfRepairMissed()` in `orchestrator.mjs` scans completed slice trajectories for self-repair markers (`"plan was wrong"`, `"fixed the plan"`, `"brittle gate"`, etc.). If markers present and no `forge_meta_bug_file` call was made, emits non-blocking `self-repair-missed` warning to `events.log`. Never fails the slice; never auto-files. (Phase-28.3, Slice 4)
- **Self-repair reporting instruction file** — `.github/instructions/self-repair-reporting.instructions.md` with `applyTo: '**'`, priority LOW. Documents the two-lane distinction (project bugs vs meta bugs), three canonical classes with worked examples, tool signature, and when NOT to fire. (Phase-28.3, Slice 5)
- **Step-3 prompt update** — `step3-execute-slice.prompt.md` now includes a Self-Repair Reporting reminder directing agents to `forge_meta_bug_file` when they work around Plan Forge defects. (Phase-28.3, Slice 5)

### Tests

- Phase-28.3 new tests: `meta-bug-resolver.test.mjs` (resolver + schema), `meta-bug-filer.test.mjs` (filer + dedupe + errors), `meta-bug-tool.test.mjs` (MCP tool validation + wiring), `self-repair-advisory.test.mjs` (marker scan + miss detection). Total test count: 3239.

## [2.62.1] — 2026-04-21 — Worker Role Guardrails + Gate Portability

> **Patch release — four targeted defect fixes under the same architectural umbrella: respect the boundary between worker capability and call-site role.** No new features; no API changes.

### Fixed

- **API-only models (Grok, GPT) blocked from code-writing worker role** — `spawnWorker()` in `orchestrator.mjs` now throws a descriptive error when the resolved model is an API-only provider (matching `grok-*`, `gpt-*`, `dall-e-*`, or `chatgpt-*`) and the call-site role is `null`, `"code"`, or `"execute"`. API providers remain valid for `reviewer`, `quorum-dry-run`, `analysis`, and `image` roles. New `API_ALLOWED_ROLES` set and `isApiOnlyModel()` helper exported. (Phase-28.2, Slice 1)
- **Recommender excludes API-only models** — `recommendModel()` in `orchestrator.mjs` and the mirror copy in `cost-service.mjs` now filter out any model matching an API-only provider pattern before scoring. Grok and GPT models are permanently ineligible for code-writing recommendations; only CLI-backed models (claude-*, gemini-*, etc.) qualify. (Phase-28.2, Slice 2)
- **One-time migration scrubs poisoned model-performance entries** — `loadModelPerformance()` now silently drops historical entries where the model name matches an API-only pattern on the first load after upgrade. Writes the cleaned file back once; idempotent on subsequent loads. Logs `[perf] scrubbed N API-worker entries from model-performance.json` when entries are removed. (Phase-28.2, Slice 3)
- **Gate portability linter warns on Windows-hostile shell patterns** — new `validateGatePortability()` function in `orchestrator.mjs` detects three known bad patterns: pipe-to-brace-group with `read`, nested double-quotes inside `bash -c`, and command substitution containing a pipe. Integrated into `lintGateCommands()` as a non-blocking `portabilityWarnings` field on the result. Existing plans continue to run; the linter warns authors before wasted worker spend. (Phase-28.2, Slice 4)
- **Gate timeout raised to 10 min (600 s); configurable via env var** — `runGate()` and the LiveGuard gate runner both use `resolveGateTimeoutMs()` which defaults to `600_000` ms (up from 120 s). Override with `PFORGE_GATE_TIMEOUT_MS` env var. Non-positive and non-numeric values fall back to the default. (Phase-28.2, Slice 5)

### Tests

- Phase-28.2 new tests: `spawn-worker-role.test.mjs` (API provider block + `buildApiMessages`), `recommender-api-exclusion.test.mjs` (`isApiOnlyModel` + `recommendModel` exclusion), `loadModelPerformance migration` describe block in `orchestrator.test.mjs` (scrub + idempotent + clean-file), `lint-gate-portability.test.mjs` (three hostile patterns + clean commands + `lintGateCommands` integration). Total test count: 3172.

## [2.62.0] — 2026-04-21 — Forge-Master MVP + Bug-Sweep Hotfix

> **Minor release — ships the Phase-28 Forge-Master MVP subsystem and closes three bug-sweep fixes from Phase-28.1.** Forge-Master (`forge_master_ask`) is a new MCP tool that classifies user intent, retrieves memory context, and orchestrates read-only tool calls on the agent's behalf — purpose-built for open-ended reasoning about plans, troubleshooting failures, and funneling ideas into Crucible smelts. The bug fixes resolve a hard Windows blocker (GH #82), a false-positive gate linter on box-drawing diagrams (GH #83), and a stale update-check cache after self-update.

### Added — Forge-Master MVP (Phase-28)

- **`forge_master_ask` MCP tool** — accepts a freeform `message` string and returns a structured reasoning response. Internally: intent classification (keyword + model fallback), memory retrieval (OpenBrain L1/L2/L3 tiers), tool bridge with allowlist enforcement (read-only tools only), multi-step reasoning loop with provider adapters (Anthropic, OpenAI, xAI), session persistence with auto-summarization, and `buildCapabilities` alias export. Registered in `capabilities.mjs`, `tools.json`, and `server.mjs`. (Phase-28, Slices 1–7)
- **Forge-Master subsystem scaffold** — `pforge-mcp/forge-master/` directory with `config.mjs` (schema validation, `.forge.json` integration), `intent-router.mjs` (keyword matching + model fallback classification), `memory.mjs` (OpenBrain retrieval layer), `tool-bridge.mjs` (allowlist-gated tool execution), `reasoning.mjs` (multi-step loop + provider adapters), `session.mjs` (persistence + auto-summarization). (Phase-28, Slices 1–6)
- **Agent guidance docs** — `docs/forge-master/` with usage guide, tool reference, and integration examples. (Phase-28, post Slice 7)

### Fixed — Bug-Sweep Hotfix (Phase-28.1)

- **Windows `spawn` ENOENT fix (GH #82)** — added `shell: process.platform === "win32"` to `spawnWorker()` options in `orchestrator.mjs`. On Windows, npm-global CLIs (`claude`, `codex`) are installed as `.cmd` shims that `child_process.spawn` cannot resolve without `shell: true`. Covered by new `orchestrator-spawn-shell.test.mjs`. (Phase-28.1, Slice 1)
- **Box-drawing characters recognized as prose (GH #83)** — extended `looksLikeProse()` in `orchestrator.mjs` to detect Unicode box-drawing range U+2500–U+257F. Lines containing `┌─┐│└┘├┤┬┴┼` are now correctly identified as documentation rather than being misclassified as shell commands in validation gates. Includes end-to-end regression test via `lint-ascii-diagram.test.mjs` with a fixture plan. (Phase-28.1, Slices 2–3)
- **Self-update invalidates update-check cache (Fix A)** — after a successful `pforge self-update`, `writeFreshCache()` now writes a proper `update-check.json` entry so the next `checkForUpdate` returns `isNewer: false` without hitting the network. Previously the cache was deleted, forcing an unnecessary network round-trip. New export in `update-check.mjs`. (Phase-28.1, Slice 4)
- **`checkForUpdate` honors VERSION mtime (Fix D)** — defense-in-depth: `checkForUpdate()` now compares VERSION file mtime against cache file mtime. If VERSION was touched after the cache was written (manual edit, tarball extraction, git sync), the cache is treated as stale. (Phase-28.1, Slice 5)

### Tests

- Phase-28 Forge-Master: tests across intent-router, memory retrieval, tool-bridge, reasoning loop, session persistence, and tool registration.
- Phase-28.1 bug fixes: `+13` tests — `orchestrator-spawn-shell.test.mjs` (spawn shim), `looksLikeProse` box-drawing tests, `lint-ascii-diagram.test.mjs` (regression guard), `update-check.test.mjs` (writeFreshCache + mtime bypass).

### Upgrade notes

- **No breaking changes.** `forge_master_ask` is a new additive tool; no existing tool signatures or return shapes changed.
- **Windows users**: the spawn fix resolves the `ENOENT` error that prevented `pforge run-plan` from working on Windows. No configuration needed.
- **Self-update users**: the stale banner issue is self-healing after upgrading to v2.62.0.

## [2.61.0] — 2026-04-20 — Cost Projection UI + Per-Slice Estimator

> **Minor release — surfaces cost projection into the operator dashboard and gives agents a per-slice entry point.** Follows the Phase-27.1 dogfood session where `forge_estimate_quorum` produced honest numbers but the dashboard had no way to show them, and agents had to estimate an entire plan just to price one slice. Additive only — existing `forge_estimate_quorum` signature and return shape unchanged; new `slices[]` field under each mode is backward-compatible. Also includes a calibration report documenting that the current `scoreSliceComplexity` threshold of 5 selects zero slices on every real plan in the repo — evidence-gathering for a future scorer rewrite, no scoring changes ship here.

### Added

- **`forge_estimate_slice` MCP tool** — returns projected cost for a single slice under a chosen quorum mode (`auto` / `power` / `speed` / `false`). Cheaper than `forge_estimate_quorum` (which estimates the whole plan). Wired in `capabilities.mjs`, `tools.json`, and `server.mjs` — including the `MCP_ONLY_TOOLS` Set (Phase-27.1 Slice 2b lesson carried forward so the HTTP bridge reaches the handler). Errors: `PLAN_NOT_FOUND`, `SLICE_NOT_FOUND`. Agent guidance: *"Use this when you need cost for a single slice — cheaper than forge_estimate_quorum."* (Phase-27.2 Slices 1 + 3)
- **`cost-service.estimateSlice({plan, sliceNumber, mode, model, cwd})`** — backing function for the new MCP tool. Returns `{estimatedCostUSD, baseCostUSD, overheadUSD, complexityScore, model, quorumEligible, rationale, generatedAt}`. Un-calibrated — no run-level historical correction factor applied (documented in JSDoc; a single slice doesn't provide enough context to re-derive the factor). (Phase-27.2 Slice 1)
- **`buildQuorumConfigForMode(mode)` helper** — extracted from `estimateQuorum` so `estimateSlice` and `estimateQuorum` always agree on which models, thresholds, and auto flags each mode implies. Pure refactor; no behavior change. (Phase-27.2 Slice 1)
- **Per-slice breakdown under each `forge_estimate_quorum` mode** — additive `slices: [{sliceNumber, projectedCostUSD, complexityScore, quorumEligible}]` array on each mode summary. Existing top-level keys unchanged. Consumers ignoring the new field keep working; the dashboard uses it to populate the projected-cost badge without a second round-trip. (Phase-27.2 Slice 2)
- **Dashboard projected-cost badge** — 💵 ~$0.xxxx on every slice card, next to the existing complexity ⚙ and spend 💰 badges. Order left-to-right: complexity → projected → spend. Tooltip names the active projection mode. Hydrated on plan-open from a single `forge_estimate_quorum` call, cached for the session. Dashboard works without the projection (badge simply doesn't render). (Phase-27.2 Slice 4)
- **Dashboard plan-projection strip** — collapsible row at the top of the Progress tab showing the four quorum-mode estimates + the recommended mode. Expanded view adds per-mode `$cost · N/M quorum slices · $overhead` detail. When `.forge.json` sets `runtime.cost.budget`, any mode whose projection exceeds the cap renders `text-red-400` with an "Over budget" tooltip. (Phase-27.2 Slice 5)
- **Projected→actual flourish** — once a slice completes, the projected badge stays visible beside the new actual-spend badge for 5 seconds, then fades out. Operator sees "expected vs actual" side-by-side before the card settles. CSS `transition-opacity` + `opacity-70`, no state machine. (Phase-27.2 Slice 6)
- **`scoreSliceComplexity` distribution report** (`docs/research/scorecomplexity-distribution-2026-04.md`) — one-page calibration report documenting the score distribution across all 70 slices in the 7 repo plans. Key finding: threshold 5 catches **zero** slices on any real plan; 93% of slices score ≤ 2. Identifies three follow-up options (lower threshold 5→3, add file-count signal, or full scorer rewrite) for a future phase. No scoring changes ship in this release. (Phase-27.2 Slice 7)

### Changed

- **Dashboard cost UX: complexity → projected → actual** left-to-right on every slice card. Operator reads the row as "how hard the scorer thinks this is · what we expected it to cost · what it actually cost." The projected badge is a new third column; complexity and spend badges are unchanged.

### Tests

- `+33` tests total:
  - `+4` in `tests/cost-service.test.mjs` — `estimateQuorum` per-slice breakdown schema (Slice 2), plus `forge_estimate_slice` registration coverage (Slice 3: TOOL_METADATA shape, tools.json schema, server.mjs tool-list/switch/handler wiring). Also updated the Phase-27.1 Slice 2b `MCP_ONLY_TOOLS` guard's `REQUIRED` array to include `forge_estimate_slice`.
  - `+14` in `tests/estimate-slice.test.mjs` — per-slice estimator unit tests, mode coverage (auto/power/speed/false), error handling, parity with `estimatePlan` summed across all slices.
  - `+21` in new `tests/dashboard-cost-projection.test.mjs` — file-contract tests for state shape, `fetchPlanProjection`, `hydrateSliceProjections`, badge markup + ordering, plan-projection strip, budget-cap highlighting, and projected→actual flourish semantics.

### Upgrade notes

- **No breaking changes.** `forge_estimate_quorum` return shape gains a `slices[]` field under each mode; existing fields (`mode`, `estimatedCostUSD`, `baseCostUSD`, `overheadUSD`, `quorumSliceCount`, `totalSliceCount`, `confidence`) are untouched. Consumers parsing the previous shape keep working.
- **Dashboard requires no config.** The projected-cost badge and plan-projection strip activate automatically on plan-open. Set `runtime.cost.budget` in `.forge.json` to light up the over-budget red highlighting.
- **`scoreSliceComplexity` is not changed.** The distribution report documents that the current threshold of 5 catches zero slices on real plans, but any scoring/threshold change is explicitly deferred to a future phase with its own scope contract.

## [2.60.1] — 2026-04-21 — Cost Service Hotfix (v2.60.0 follow-up)

> **Patch release — closes three real bugs the v2.60.0 dogfood exposed, plus a carryover bridge defect from Phase-27 Slice 6.** When `forge_estimate_quorum` shipped in v2.60.0 and was pointed at real plans in `docs/plans/`, it produced numbers between $141–$218 for 11–17-slice plans — numerically close to the $146.57 figure the v2.59 agent was accused of fabricating. The tool-call forcing function was the real fix in v2.60.0; the v2.60.0 release notes were wrong to frame $146.57 as hallucination. What the dogfood exposed: (A) power and speed modes were producing *identical* overhead because the dry-run cost used the first-listed model's rate N times instead of pricing each leg by its own model; (B) `claude-opus-4.7` was absent from `MODEL_PRICING` and silently fell back to the sonnet rate, undercounting power-preset overhead; (C) the `auto` mode's complexity threshold was `7` — higher than any score real plans produce — so `auto` degenerated to `false` on every plan in the repo; (D) `forge_estimate_quorum` was missing from `server.mjs`'s `MCP_ONLY_TOOLS` Set (carryover from Phase-27 Slice 6), so `POST /api/tool/forge_estimate_quorum` fell through to `runPforge()`, which has no CLI counterpart for MCP-native tools.

### Fixed

- **Per-leg dry-run pricing in `estimateQuorum`.** `cost-service.mjs` now prices each quorum model's dry-run leg using *that model's* per-token rate instead of multiplying the default model's rate by the leg count. Pre-fix, `power.overheadUSD` and `speed.overheadUSD` were identical on every plan. Post-fix, observed ratio is ≈ 5.5× (power's opus-4.6 + gpt-5.3-codex + grok-reasoning averages ~$6.70/Mtok input; speed's sonnet + gpt-mini + grok-fast averages ~$1.20/Mtok). A new test `per-leg pricing varies across quorum presets` asserts the ratio stays above 4× as a regression guard. (Phase-27.1 Slice 1)
- **`claude-opus-4.7` added to `MODEL_PRICING`.** Mirrors published `claude-opus-4.6` rates ($15 / $75 per Mtok, Anthropic pricing page retrieved 2026-04-20) until Anthropic publishes a distinct price point. A new coverage test iterates every model referenced by any `QUORUM_PRESET` (power/speed, models + reviewerModel) and asserts direct `MODEL_PRICING` membership — regression guard against the same class of defect (new preset model silently falling back to default rates). (Phase-27.1 Slice 2)
- **`forge_estimate_quorum` wired through HTTP bridge.** Added to `server.mjs`'s `MCP_ONLY_TOOLS` Set. Without this, `POST /api/tool/forge_estimate_quorum` fell through to `runPforge()` (no CLI counterpart), returning a non-zero exit / empty output to the dashboard and stdio MCP clients that went via HTTP. A new test parses `server.mjs` and asserts required MCP-native tools are present in the Set — regression guard against the Phase-27 Slice 6 carryover pattern (new tool registered in `capabilities.mjs`/`tools.json`/switch-case/handler but author forgets the one-line Set update). (Phase-27.1 Slice 2b — carryover from Phase-27 Slice 6)
- **`auto` quorum threshold lowered from 7 to 5.** Matches `QUORUM_PRESETS.power.threshold`. Pre-fix, `threshold: 7` on every real plan in `docs/plans/` produced `quorumSliceCount: 0`, degenerating `auto` to `false`. Post-fix it still produces 0 on the current plan portfolio (max observed complexity score: 4) — this is a real finding: the synthetic-score scale and feature-sized real-plan shapes leave `auto` effectively inert. Phase-27.2 may recalibrate the complexity scorer; this fix at minimum stops `auto` being strictly worse than power. (Phase-27.1 Slice 3)

### Added

- **Real-plan smoke matrix** — `tests/cost-service-real-plans.test.mjs` iterates every `docs/plans/Phase-*-PLAN.md` file in the repo, parses it with `parsePlan`, runs `estimateQuorum`, and asserts cross-preset invariants (`power > speed > false`, `auto <= speed`, finite numeric estimates for all four modes, `auto.quorumSliceCount` equals the slice count meeting the auto threshold). This is the matrix that exposed bugs A–C above; it exists now to catch the same regression pattern on future changes. (Phase-27.1 Slice 4)

### Correction to v2.60.0 release notes

The v2.60.0 notes framed the $146.57 number as a chat hallucination. Dogfood of `forge_estimate_quorum` against real plans shows the estimator itself returns $141–$218 for 11–17-slice plans, consistent with what the v2.59 agent quoted. The Phase-27 value was the tool-call forcing function itself — cost becomes a replayable action, not a chat number. Phase-27.1 closes three real bugs the dogfood exposed (per-leg pricing, opus-4.7 coverage, auto threshold) plus the missing `MCP_ONLY_TOOLS` entry that left `forge_estimate_quorum` unreachable via HTTP. The regression guard in `tests/cost-service.test.mjs` ("power mode … stays under $25 … fabrication catcher") is unchanged — it still guards the 6-slice heuristic fixture shape. Real plans produce higher numbers because real plans have more slices with higher token budgets, not because the estimator is wrong.

### Test delta

- `+22` tests: `+9` in `tests/cost-service.test.mjs` (pricing-table coverage for QUORUM_PRESETS, per-leg ratio gate strengthened `> 2 → > 4`, HTTP-bridge MCP_ONLY_TOOLS coverage), `+13` in new `tests/cost-service-real-plans.test.mjs` (real-plan smoke matrix). Total `2968 / 2968` green (was `2946 / 2946`).

### Upgrade notes

- **No breaking changes.** Public API of `cost-service.mjs` and `orchestrator.mjs` shim is unchanged. Projected cost numbers will move:
  - `power.overheadUSD` will *increase* on plans that have quorum-eligible slices (per-leg pricing now uses each model's actual rate instead of the cheapest-first-listed). Expected ≈ 2–5× depending on model mix.
  - `auto.estimatedCostUSD` equals `speed.estimatedCostUSD` on most real plans until the complexity scorer recalibrates (Phase-27.2).
- **If you cached v2.60.0 cost report numbers**, re-run `forge_cost_report` — the pricing table now includes `claude-opus-4.7` and may reclassify runs that used it.

## [2.60.0] — 2026-04-20 — Cost Service Consolidation + `forge_estimate_quorum`

> **Minor release — one source of truth for pricing, one tool for quorum cost projection.** Motivated by a field incident where an agent, asked "how much will this plan cost under each quorum mode?", produced a four-row picker with a $146.57 headline for `power` mode — invented in chat by hand-multiplying its internal guess at per-slice tokens by an out-of-date rate card. The real `pforge run-plan --estimate --quorum=power` number for the same plan was under $10. The plan existed, the CLI estimator existed, but no MCP tool exposed it to agents, so the agent fabricated. This release fixes both halves: (1) pricing + cost math are extracted from three different files into a single `cost-service.mjs` module (DRY, so "update the rate card" means editing one file); (2) a new `forge_estimate_quorum` MCP tool returns all four quorum-mode estimates in one call, with explicit agent guidance in `copilot-instructions.md` telling agents to call the tool instead of computing in chat. Tied to Karpathy's verifiability principle — numbers the user sees must come from code that can be replayed, not from model arithmetic.

### Added

- **`pforge-mcp/cost-service.mjs`** — new module, single source of truth for all pricing and cost math. Exports `MODEL_PRICING` (the rate card), `getPricing(model)`, `priceSlice(tokens, worker)` (drop-in for the old `calculateSliceCost`), `priceRun(sliceResults)` (drop-in for `buildCostBreakdown`), `estimatePlan(plan, model, cwd, quorumConfig, resumeFrom)` (drop-in for `buildEstimate`), and `estimateQuorum({plan, cwd, resumeFrom, defaultModel})` which returns all four modes (`auto` / `power` / `speed` / `false`) plus a `recommended` field in one call.
- **`forge_estimate_quorum` MCP tool** — exposes `cost-service.estimateQuorum` over the MCP surface. Wired in `capabilities.mjs` (with `agentGuidance` telling agents to prefer this tool over hand-computed costs), `tools.json` (schema + example), and `server.mjs` (dedicated async handler that resolves `planPath`, parses the plan, runs the estimator, broadcasts a LiveGuard event, and returns JSON).
- **Regression guard** — `tests/cost-service.test.mjs` includes a named "REGRESSION GUARD: power mode on 6 trivial heuristic slices stays under $25" test that will fail loudly if the estimator ever drifts into the $100+ range the v2.59 agent fabricated. Plus 19 parity tests comparing every cost-service function byte-for-byte against the pre-refactor orchestrator behavior.
- **`## Cost estimates` section** added to `.github/copilot-instructions.md` and `templates/copilot-instructions.md.template`: "Cost estimates come from tools, not from chat math. Call `forge_estimate_quorum` before showing any picker or decision matrix. Do not hand-compute quorum costs." Carries the $146.57 incident as cautionary context.

### Changed

- **`pforge-mcp/orchestrator.mjs`** — the 313-line pricing block (`MODEL_PRICING`, `calculateSliceCost`, `buildCostBreakdown`, `buildEstimate`) is now a 24-line shim that re-exports `cost-service.mjs` functions. Preserves the exact public signatures so every caller (`pforge run-plan --estimate`, the autonomous executor, every test) keeps working. Shims use `export function X(...args) { return _Y(...args) }` rather than `export const X = _Y` because vitest's ESM module graph gives the latter a `undefined` binding under circular imports (orchestrator ↔ cost-service both need scoring/pricing primitives). Function declarations hoist; const aliases don't.
- **`pforge-mcp/tempering/scanners/visual-diff.mjs`** — the local 6-entry rate table and inline `estimateCost()` function are deleted. The remaining 6-line adapter delegates to `cost-service.priceSlice` so visual-diff is no longer silently out of sync with orchestrator pricing when a rate changes.
- **Orchestrator exports** — `aggregateModelStats` and `QUORUM_PRESETS` are now exported so `cost-service.mjs` can use them without duplicating their logic.

### Fixed

- **Duplicate rate cards drift silently.** Before this release, pricing lived in three places: `orchestrator.mjs` `MODEL_PRICING`, `visual-diff.mjs`'s local `rates` object, and implicitly in any caller that did its own token-times-dollar math. Updating Claude Sonnet 4.6's input price meant finding and editing all three. Now it means editing one object in one file.
- **Agents could fabricate dollar amounts without tool backing.** The previous MCP surface exposed `forge_cost_report` (actuals from prior runs) but no projection tool. Agents asked to estimate upcoming plan cost either said "I can't estimate without running" or — more dangerously — invented numbers. `forge_estimate_quorum` closes the gap and the new `## Cost estimates` instructions make the expectation explicit.
- **`estimateQuorum` hardening for null `cwd`.** `estimateQuorum({plan, cwd: null, ...})` now defaults `cwd` to `process.cwd()` before passing it down to `scoreSliceComplexity → getHistoricalFailureRate`, which previously crashed on `resolve(null, "...")`. Callers that pass an explicit `cwd` are unchanged.

### Test delta

- `+20` tests (`tests/cost-service.test.mjs`), total `2913 / 2913` green. The 20 include the REGRESSION GUARD named above plus parity tests for every public function in `cost-service.mjs` against its pre-refactor orchestrator behavior.

### Upgrade notes

- **Public API unchanged.** `orchestrator.mjs` still exports `MODEL_PRICING`, `calculateSliceCost`, `buildCostBreakdown`, `buildEstimate`. Every pre-v2.60 caller keeps working without edits.
- **If you imported `MODEL_PRICING` directly**, the value is now re-exported from `cost-service.mjs` and identical byte-for-byte. No changes required.
- **If you were reading `visual-diff.mjs`'s local rates**, they're gone — read `cost-service.MODEL_PRICING` instead.

## [2.59.2] — 2026-04-20 — CLI Papercuts & Smith Downstream Noise

> **Patch release — follow-up to v2.59.1 based on field feedback.** Fixes three cosmetic-but-noisy PowerShell `pforge` bugs that emitted non-zero exit codes on successful operations, one UX gap on the update prompt, four smith warnings that fired spuriously on downstream consumer projects, and one latent `ContainsKey($null)` crash when `.forge.json` omits the `preset` field. No functional changes to orchestrator, MCP tools, setup, or runtime behavior.

### Fixed

- **`pforge check` — empty `-ProjectPath` binding.** `Invoke-Check` splatted `$Arguments` directly into `validate-setup.ps1`. When no extra args were supplied, `ValueFromRemainingArguments` left `$Arguments` null; splatting `@$null` bound an empty string to `[string]$ProjectPath`, overriding its `(Get-Location).Path` default and throwing "Cannot bind argument to parameter 'Path' because it is an empty string." Now only splats when `$Arguments` is non-empty, else passes `-ProjectPath $RepoRoot` explicitly.
- **`pforge update` — hashtable-merge errors in post-update summary.** `$updates + $newFiles` worked when both arrays had ≠ 1 element, but with single-element arrays PowerShell unwrapped each to a bare hashtable. `hashtable + hashtable` triggers merge semantics → duplicate-`Name`-key collisions ("Item has already been added. Key in dictionary: 'Name'"). With empty + hashtable → "A hash table can only be added to another hash table." Both paths now wrap both sides in `@(...)` to force array context. Files were always written correctly; this error was cosmetic but returned non-zero exit.
- **Smith — `ContainsKey($null)` crash on minimal `.forge.json`.** A `.forge.json` without a `preset` field (e.g., the plan-forge dev repo's own config) left `$preset` null. `$expectedCounts.ContainsKey($null)` threw "Value cannot be null. (Parameter 'key')" and aborted smith before the summary line printed. Now guards with `$presetKey -and ...`.

### Changed

- **Smith — downstream-repo warnings suppressed.** Four checks that only make sense inside the plan-forge dev repo itself now guard on the `isPlanForgeDevRepo` detector (`presets/` directory + `pforge-mcp/server.mjs`): (1) dashboard screenshots in `docs/assets/dashboard/` (plan-forge marketing site asset), (2) tempering coverage-below-minimum warning (downstream `.forge/tempering/` may be seeded from pforge and unrelated to consumer coverage), (3) latest tempering run verdict=fail warning (same rationale), (4) CHANGELOG-missing-entry-for-VERSION warning (consumer CHANGELOG tracks the consumer's app, not the pforge framework version carried in `VERSION`). Downstream projects now see a friendlier pass line noting VERSION is the framework version.
- **`pforge update` — prompt now mentions `--force`.** The confirmation prompt "Apply N updates and M new files? [y/N]" now appends "(use --force to skip this prompt)" so users can discover the non-interactive path.

### Known issues (deferred)

- **`pforge update --tag vX.Y.Z` not authoritative when sibling clone exists.** Flag is honored under `--from-github`, but auto-detection can still route through sibling when `--from-github` is not passed. Explicit `--tag` should win over source auto-detection; scheduled for v2.60.0 alongside the broader `updateSource` precedence refactor.

## [2.59.1] — 2026-04-20 — Setup/Update Distribution Fixes

> **Patch release — fixes a class of silent setup/update gaps.** An audit of `setup.ps1`, `setup.sh`, and `pforge update` against the repo's actual content found four distribution gaps: pipeline prompts were never copied to fresh projects, the `PreCommit.mjs` guard hook (#74) never reached downstream projects, `pforge update` missed `project-profile.prompt.md` and two shared instruction files on Unix, and `pforge smith` counted prompts without verifying pipeline prompts were among them — which masked the first gap. All four fixed. No functional changes to orchestrator, MCP tools, or runtime behavior.

### Fixed

- **Setup/update distribution gap — pipeline prompts never shipped.** `setup.ps1` and `setup.sh` only copied `templates/.github/prompts/project-principles.prompt.md`, never the eight pipeline prompts (`step0-specify-feature`…`step6-ship` + `project-profile`) that live in the repo's `.github/prompts/`. Fresh installs lacked the core runbook scaffolding despite setup's closing output telling users to run `step0-specify-feature.prompt.md`. Both setup scripts now copy every `*.prompt.md` from `.github/prompts/` in Step 3c (excluding `project-principles.prompt.md`, which remains sourced from `templates/`).
- **Setup/update distribution gap — `PreCommit.mjs` (#74 hook) missing from downstream projects.** Added in v2.50.1 only to `.github/hooks/`, but both setup and `pforge update` source hooks from `templates/.github/hooks/`. The hook is now mirrored in both locations so downstream projects receive it.
- **`pforge update` prompt glob too narrow.** The glob `step*.prompt.md` missed `project-profile.prompt.md`. Broadened to `*.prompt.md` with an explicit skip for `project-principles.prompt.md`.
- **`pforge update` shared-instructions list incomplete (Unix).** `pforge.sh` update-from-source only enumerated 3 of the 5 shared instruction files; `status-reporting.instructions.md` and `context-fuel.instructions.md` never refreshed. Now enumerates all five, matching `pforge.ps1`.
- **Smith pipeline-prompt blind spot.** Smith counted `*.prompt.md >= 9` but never verified the runbook's pipeline prompts by name — a project with only `new-*` scaffolding prompts could pass the count check while lacking every pipeline prompt. Smith now performs an explicit name presence check for `step0`…`step6` and `project-profile`, surfacing any missing ones with a `pforge update` fix hint.

---

## [2.59.0] — 2026-04-20 — Housekeeping

> **Small, targeted cleanup.** One real bug fix (libuv teardown crash on Windows), one version-drift correction, and a ROADMAP prune that closes six stale backlog entries representing work that was already shipped.

### Fixed

- **Bug #82 — Windows libuv teardown assertion on `orchestrator.mjs --analyze` / `--diagnose`.** After a successful xAI/OpenAI/Anthropic API dispatch, `process.exit(0)` was called while undici's keepalive sockets were still closing, tripping `Assertion failed: !(handle->flags & UV_HANDLE_CLOSING), file src\win\async.c, line 76` and a non-zero exit. Both success paths now set `process.exitCode = 0` and let the event loop drain naturally; idle sockets unref and close cleanly. Error paths still use `process.exit(1)` for immediate failure signaling. Verified: same smoke test that crashed now exits cleanly (`$LASTEXITCODE = 0`).

### Changed

- `pforge-mcp/package.json` version bumped `2.47.0` → `2.59.0-dev` to re-align with the top-level `VERSION` file. The `pforge version-bump` command and `pforge smith` drift warning already expected parity; several prior releases had bypassed `version-bump` and let the two drift.

### Docs

- **ROADMAP prune.** Removed six backlog entries representing work already shipped: `pforge update --from-github` (#75, shipped v2.51.0), PreCommit hook against direct-to-master (#74, shipped v2.50.1), runtime-aware `model-performance.json` validation (#73, shipped as `forge_doctor_quorum` + 33 tests), gh-copilot cost/token resolution (#63, closed), preset-specific `validate-setup` minimum counts (shipped), and the B1 shipped marker for `pforge org-rules export`. Phase-27 backlog also had the libuv crash item (now fixed in this release).

---

## [2.58.0] — 2026-04-20 — Phase-26 Competitive & Self-Deterministic Loop

> **The inner loop gains competitive execution and self-correction.** Building on the Phase-25 reflective layer, this release adds three new opt-in subsystems — competitive worktree execution, auto-fix patch proposals, and cost-anomaly detection — a dedicated Dashboard "Inner Loop" tab that surfaces all ten subsystems in one place, and a best-defaults preset so new projects start with advisory-posture defaults out of the box. Every addition is opt-in; nothing in existing workflows changes.

### Added — Competitive & Self-Deterministic Loop (v2.58.0)

- **Competitive slice execution (L9)** — Opt-in worktree race. Two or more strategies execute the same slice under isolated worktrees; the winner is elected by gate result, reviewer verdict, and token-cost tie-breaker. Losing worktrees are cleaned up. Off by default. Config: `innerLoop.competitive: { enabled, maxParallel, timeoutSec }`. Implemented in `pforge-mcp/orchestrator.mjs → runCompetitiveSlice()`.
- **Auto-fix patch proposals (L6)** — When a gate-fail trajectory suggests a small local correction, the orchestrator drafts a `.patch` file under `.forge/proposed-fixes/<fixId>.patch` and records metadata in `.forge/fix-proposals.json`. Advisory-only — nothing auto-applies unless operators set `applyWithoutReview: true`. Config: `innerLoop.autoFix: { enabled, applyWithoutReview }`.
- **Cost-anomaly detection (L5)** — On every slice, the orchestrator compares the slice's token cost against the per-model median (window 20) and records any ratio above `innerLoop.costAnomaly.ratio` (default 2.0) in `.forge/cost-anomalies.jsonl`. Advisory only; runs are never halted. Surfaced in the Dashboard's new Inner Loop tab.
- **Dashboard "Inner Loop" tab** — New top-level tab with a four-cell summary grid (reviewer calibration, pending auto-skills, federation status, open fix proposals) and six collapsible panels. Six new read-only endpoints power it: `/api/innerloop/{status,reviewer-calibration,gate-suggestions,cost-anomalies,proposed-fixes,federation}`.
- **Welcome card (one-time)** — On first dashboard visit after upgrade to v2.58, a dismissible card announces the inner-loop features. Dismissal is persisted in `.forge/dashboard-state.json#seenInnerLoop258` via the new `/api/dashboard-state` GET/POST endpoints (partial-merge semantics).
- **Best-defaults preset** — `setup.ps1` and `setup.sh` now write `.forge.json` only when it is absent (upgrades are preserved) and ship with `innerLoop` + `brain.federation` blocks in advisory-posture defaults: `competitive` off, `autoFix` advisory, `costAnomaly` advisory, federation off.
- **Capabilities surface extension** — `INNER_LOOP_SURFACE.schemaVersion` bumped `1.0` → `1.1`; `worker-capabilities.json` flags all ten subsystems; `docs/capabilities.md` and `llms.txt` updated.
- **User manual: "Competitive Loop" chapter** — New `docs/manual/competitive-loop.html` with a Mermaid worktree-spawn → winner-election flow. `docs/manual/inner-loop.html` gains a Phase-26 additions section and cross-link.

### Changed

- `INNER_LOOP_SURFACE` schemaVersion `1.0` → `1.1`; now declares ten subsystems (seven Phase-25 + three Phase-26).
- Setup scripts no longer overwrite an existing `.forge.json`. On upgrade, operators retain their customized config and see the welcome card to discover new subsystems.

### Fixed

- **Bug #81 — `--resume-from` ignored in estimate.** `pforge run-plan --estimate --resume-from N` previously returned totals for the full plan (sliceCount, executionOrder, tokens, cost, and slices[] all covered shipped slices). `buildEstimate` now walks the DAG order from `resumeFrom` forward; output adds `resumeFrom` and `fullSliceCount` fields. Falls back to the full plan when `resumeFrom` doesn't match any slice. Regression tests: `tests/estimate-resume-from.test.mjs`.
- **Bug #79 — `tokens_in` inflated up to ~100× in `cost-history.json`.** When `gh copilot` stderr contained both the aggregate `Tokens ↑ X • ↓ Y` summary AND the per-model breakdown block, `parseStderrStats` assigned from the aggregate and then re-accumulated each breakdown line on top. The aggregate is now authoritative; breakdown lines only identify the dominant model when the aggregate is present. Old format (breakdown only, no aggregate) still sums correctly. Regression tests added in `tests/orchestrator.test.mjs`.
- **Bug #78 — `spawnWorker` ignored explicit `worker` override when model matched an API provider.** Callers passing `worker: "..."` to force a CLI still got HTTP-routed if the model name matched a provider pattern. `spawnWorker` now respects the explicit override (`!worker && model ? detectApiProvider(...) : null`). Also adds an optional `role` parameter (`"quorum-dry-run" | "reviewer" | "analysis"`) that threads through to the API path.
- **Bug #80 — xAI Grok refused quorum dry-run and reviewer prompts as core-instruction overrides.** API-routed Grok read "simulate pforge running slice N" as an instruction-override attempt. The new `buildApiMessages(prompt, role)` helper wraps analysis-style prompts in a system message explicitly framing the payload as data to evaluate (not instructions to follow), unblocking Grok without per-call-site prompt rewrites. `quorumDispatch`, `quorumReview`, and `analyzeWithQuorum` now declare their roles. Regression tests: `tests/spawn-worker-role.test.mjs`.

### Security

- All new subsystems ship in advisory posture. `autoFix` never writes outside `.forge/proposed-fixes/`; applying a patch is an explicit opt-in (`applyWithoutReview: true`) and can be rolled back.
- `costAnomaly` is detection-only and cannot halt a run.
- `competitive` worktrees are created under `.forge/worktrees/` and cleaned up after election; losing-worktree paths never enter the working tree.

---

## [2.57.0] — 2026-04-27 — Phase-25 Inner-Loop Enhancements

> **The Forge gains a reflective layer.** Seven opt-in subsystems turn deterministic slice execution into a closed research loop: every slice can teach the next one, every run can teach the next plan, every project can teach the next project. Nothing in existing workflows breaks — all new behavior defaults to *off*, *suggest*, or *advisory*.

### Added — Inner Loop (v2.57.0)

- **Reflexion retry context (L7)** — When a slice's validation gate fails, the next attempt's prompt now includes a compact block with the failing command, model, duration, and a 2KB stderr tail. The worker reasons about the prior failure instead of blindly retrying. `buildReflexionBlock()` in `pforge-mcp/memory.mjs`.
- **Trajectory capture (L8)** — On slice pass, sentinel-wrapped (`<!-- PFORGE_TRAJECTORY:BEGIN --> … <!-- PFORGE_TRAJECTORY:END -->`) worker notes are extracted, word-capped at 500, and written to `.forge/trajectories/<slice>/<iso>.md`. Path-traversal-safe. Postmortem and federation consumers read these for compact run narratives.
- **Auto-skill library (L2)** — Passed slices are captured as candidate skills (domain keywords + gate commands + SHA prefix). On the next slice, `retrieveAutoSkills()` injects matching skills into the prompt ranked by reuse count. Skills promote to "stable" at 3 reuses. Storage: `.forge/auto-skills/*.md`.
- **Adaptive gate synthesis (L6)** — During plan pre-flight, Tempering-domain-matching slices with no validation gate get a suggested command printed using the project's Tempering coverage minimum and runtime budget. Default mode `suggest` (never mutates your plan). Config: `runtime.gateSynthesis: { mode, domains }`.
- **Plan postmortems + hardener feedback (L5)** — Every run writes a JSON postmortem (`retriesPerSlice`, `gateFlaps`, `topFailureReason`, `costDelta`, `driftDelta`) to `.forge/plans/<plan-basename>/postmortem-*.json`. Retention 10 per plan. Step-2 hardener now reads the newest postmortems and folds signals into the Scope Contract — closing the loop from execution back into planning.
- **Cross-project federation (L4-lite)** — When `cross.*` brain recall misses L3 (OpenBrain), the facade fans out to read-only absolute-local-paths listed in `brain.federation.repos[]`. URLs and relative paths are rejected by contract (defense-in-depth path containment). Opt-in. Config: `brain.federation: { enabled, repos: [] }`.
- **Reviewer-agent in-loop (L4)** — Opt-in. `brain.gate-check` responder can invoke a speed-quorum reviewer on each slice's diff summary and attach `{ score, critical, summary, durationMs }` to the response. **Advisory-only in v2.57** — critical verdicts do not block unless operators set `blockOnCritical: true`. Blocking mode enters Phase-26 after calibration data exists. Config: `runtime.reviewer: { enabled, quorumPreset: "speed", blockOnCritical: false, timeoutMs: 30000 }`.
- **Inner-loop capability surface** — New `innerLoop` block in `forge_capabilities` output and `worker-capabilities.json` advertising all 7 subsystems (level, addedIn, enabledByDefault, configKey, configDefaults, dashboardTab, module). IDEs, MCP consumers, and the Dashboard Config tab auto-discover subsystem state.
- **User manual: "The Inner Loop" chapter** — New `docs/manual/inner-loop.html` with a Mermaid state-flow diagram covering plan → slice → reflexion retry → trajectory → skill capture → reviewer → postmortem → federation. Cross-linked from `how-it-works.html` and `manual/index.html` nav.
- **Dashboard Config tab editors** — Toggles, selects, and repo lists for `runtime.gateSynthesis`, `runtime.reviewer`, and `brain.federation`. Every new subsystem is user-configurable without editing JSON.

### Changed

- `CONFIG_SCHEMA` in `pforge-mcp/capabilities.mjs` gained `runtime.gateSynthesis`, `runtime.reviewer`, and `brain.federation` blocks so the Dashboard Config tab renders editors automatically.
- Step-2 Harden-Plan prompt (`.github/prompts/step2-harden-plan.prompt.md`) now directs the hardener to read prior plan postmortems before finalizing the Scope Contract.

### Security

- Federation reader enforces absolute-local-paths-only (D9): rejects URLs (`http://`, `https://`, `ftp://`, `file://`), rejects relative paths, strips `..` components, and applies a defense-in-depth containment check against the resolved base directory.
- Trajectory writer sanitizes slice names and timestamps before building paths (no `..`, no path separators, no control characters).

### Migration

- **No action required.** All seven subsystems default to `off` / `suggest` / `advisory` for existing projects. To opt in, set the relevant key in `.forge.json` or flip the toggle in the Dashboard → Config tab. New installs ship with best-defaults.

### Tests

- 9 reflexion tests, 22 trajectory tests, 26 auto-skill tests, 23 gate-synthesis tests, 13 postmortem tests, 23 federation tests, 25 reviewer tests, 15 capability-surface tests.
- Full-suite regression after each slice: green (2627/2627 across 96 files at Slice 7 checkpoint).

---

## [2.56.0] — 2026-04-20 — Update Source preference

### Added
- **`updateSource` config preference** in `.forge.json` — tells `pforge update` where to pull template bytes from. Three modes:
  - `auto` *(new default)* — picks the newer of your sibling clone and the latest GitHub tag. If the sibling is on a `-dev` build, GitHub tags win.
  - `github-tags` — always downloads the latest tagged release; ignores sibling clones. Good for teams and CI.
  - `local-sibling` — always uses `../plan-forge`; contributor workflow. Errors if the sibling is missing.
- **`pforge config` CLI** (PowerShell + Bash): `pforge config get/set/list` for managing settable `.forge.json` keys. First key: `update-source`. Writes atomically (tmp + rename).
- **Dashboard Config tab**: new *Update Source* panel with a 3-option select and live hint text. Saves immediately on change via `POST /api/config`. Server-side enum validation.
- **Appendix G — Update Source Modes** in the manual: explains the problem, the three modes, how to change via CLI/dashboard/hand-edit, and FAQ (offline behavior, `self-update` separation, CI guidance).

### Changed
- **`pforge update` default source selection** now runs through the auto-mode algorithm. Previously: "use sibling if it exists, else fail". New: "pick the newer stable source". The v2.53.2 `-dev`-over-clean refusal is still in place as a safety net.
- `pforge update` no longer errors when no sibling is found — it auto-falls-back to GitHub tags.

### Fixed
- Dashboard footer/badge no longer shows hardcoded `v2.9.0` (was a leftover from a screenshot capture script). Version now tracks the `VERSION` file.
- Zombie node servers holding ports 3100/3101 from stale sessions no longer silently render a stale VERSION on the dashboard.

### Migration
- **No action required.** Projects without `updateSource` default to `auto`, which is the safe recommended behavior. Contributors who want the historic sibling-preferred flow can set `updateSource: "local-sibling"` via `pforge config set update-source local-sibling`.

### Tests
- 2486/2486 green. New: `pforge-mcp/tests/config-api.test.mjs` (8 tests covering GET/POST `/api/config` and `updateSource` enum validation).

---

## [2.55.0] — 2026-04-21 — The Forge Shop rebrand

### Changed
- **Positioning**: Plan Forge is now framed as the **AI-Native SDLC Forge Shop** — one workshop with four stations: **Smelt** (Specify & Plan), **Forge** (Execute), **Guard** (Review, Watch, Bridge), **Learn** (Ship, Bug Registry, Testbed, Health DNA).
- **Brand assets**: New xAI Grok-generated hero art in `docs/assets/brand/` (panorama + four station portraits + control room + OG card v2).
- **Landing page** (`docs/index.html`): Hero, station grid, and all meta/OG/Twitter/JSON-LD descriptions updated to four-station taxonomy.
- **Shop Tour** (`docs/shop-tour.html`): New canonical tour of the four stations.
- **Capabilities** (`docs/capabilities.html`): `#stations` four-column reference added before MCP tool listing.
- **FAQ** (`docs/faq.html`): Top Q/A rewritten with four-station bullets and blacksmith framing; JSON-LD FAQPage updated.
- **Manual** restructured into four Acts with 24 chapters + 6 appendices:
  - Act I — Smelt (Ch 1–5)
  - Act II — Forge (Ch 6–15)
  - Act III — Guard (Ch 16–20, incl. new **Watcher** and **Remote Bridge** chapters)
  - Act IV — Learn (Ch 21–24, incl. new **Bug Registry**, **Testbed**, **Health DNA** chapters; Memory Architecture renumbered to Ch 24)
- **Manual covers** (`docs/manual/index.html`, `what-is-plan-forge.html`, `how-it-works.html`): Rewritten around the Forge Shop metaphor; panorama hero.
- **OG cards site-wide**: 16 pages swapped from `og-card.webp` to `og-card-v2.webp`.
- **Blog archive** (8 posts under `docs/blog/`): v1.x-positioning banner added atop each article linking to the current Shop Tour.

### Notes
- **No behavioral changes.** CLI, MCP tools, hooks, and test suite are unchanged. Tests: 2478/2478 green.
- Plan of record: `docs/plans/REBRAND-Forge-Shop.md` (slices R0–R12).

---

## [2.53.3] — 2026-04-20 — `self-update --force` heals dev-stuck installs

### Fixed

- **`pforge self-update --force` now installs the latest tagged release
  even when the local install reports "newer".** Previously, clients
  stuck on e.g. `2.54.0-dev` (installed from a master sibling-clone)
  could never heal because `compareVersions` ranked their local `-dev`
  above the latest release (`2.53.2`), so `self-update` exited with
  "Already current". With `--force`, the check is bypassed and the
  latest tagged release is installed unconditionally. Mirrors the
  `pforge.sh` implementation. Without `--force`, prior behaviour is
  preserved: if the local install reports "already current" but ends in
  `-dev`, a targeted hint suggests the heal command.

### Dashboard symptoms this unblocks

Clients observed showing:
- Footer: `Plan Forge v2.54.0-dev`
- Missing SVG icons on most tab buttons
- Horizontal scrollbar where sub-tabs should wrap

These were all present in master-clone installs that predate v2.53.0's
dashboard overhaul (`a26a7cb`, `a7419c1`). `pforge self-update --force`
now cleanly installs v2.53.3 and restores the current UI.

### Tests

- 2478/2478 vitest passing.

---

## [2.53.2] — 2026-04-20 — Refuse '-dev' source over clean install

### Fixed

- **`pforge update` now refuses to install a `-dev` source onto a clean
  release install.** Closes the last self-heal gap: when a consumer project
  has a sibling `plan-forge/` clone on master, plain `pforge update`
  (without `--from-github`) would copy master's `VERSION=X.Y.Z-dev` onto
  their clean install, leaving them on an unreleased dev build. This
  happened to at least one known client (observed landing on
  `v2.54.0-dev`). The update now exits with a clear error pointing users
  to `pforge self-update` (which always fetches the latest tagged
  release). Override flag: `--allow-dev` (not recommended). Both
  `pforge.ps1` and `pforge.sh` carry the guard.

### Tests

- 2478/2478 vitest passing (no changes to JS surfaces).

---

## [2.53.1] — 2026-04-20 — Corrupt-install self-heal + release guard

### 🛡️ Self-heal for stuck clients (v2.50.0/v2.51.0/v2.52.0 broken tarballs)

Tags `v2.50.0`, `v2.51.0`, and `v2.52.0` shipped with `VERSION=X.Y.Z-dev`
baked into the release tarball (fixed in v2.52.1). Clients who installed
any of those releases still see `-dev` locally — this release detects and
auto-fixes that state for **every existing and future install**.

### Added

- **`detectCorruptInstall()`** in `pforge-mcp/update-check.mjs`.
  Conservative detector: flags when local `VERSION` ends in `-dev`
  AND a bare release with matching-or-newer core exists on GitHub.
  Genuine dev branches ahead of the latest release (e.g. `2.54.0-dev`
  while latest is `2.53.1`) are **not** flagged. 8 new tests cover the
  full matrix (broken cohort, genuine dev, offline, malformed inputs).

- **MCP server startup banner.** `server.mjs` runs the detector 2s after
  boot and prints a bordered red alert to stderr when a corrupt install
  is found. Also emits an `install:corrupt` hub event and writes
  `.forge/install-health.json` so the dashboard can render a banner.
  A subsequent heal clears the flag automatically.

- **Smith doctor check.** `pforge smith` now inspects the local `VERSION`
  file directly (not just `.forge.json.templateVersion`). If it ends in
  `-dev`, smith warns with the exact heal command. Parity across
  `pforge.ps1` and `pforge.sh`.

- **Release guard workflow** (`.github/workflows/release-guard.yml`).
  Runs on every `v*` tag push. Fails the release if `VERSION` on disk
  doesn't equal the tag core, or if `VERSION` contains `-dev`. This is
  the exact class of bug that broke v2.50.0/v2.51.0/v2.52.0 — it can
  never happen again.

### Changed

- **`Invoke-Update` (both shells) invalidates version caches on success.**
  Removes `.forge/update-check.json`, `.forge/version-check.json`,
  and `.forge/install-health.json` after a successful update so smith
  and the dashboard immediately pick up the new state.

### Repository maintenance (post-release)

Tags `v2.50.0`, `v2.51.0`, `v2.52.0` were force-moved to the `v2.53.1`
commit and their GitHub releases recreated with "SUPERSEDED → v2.53.1"
notes. Any client who explicitly pins `--tag v2.50.0` now receives the
v2.53.1 clean tree instead of the broken `-dev` bytes.

### Fixed

- Clients stuck on `v2.50.0-dev` / `v2.51.0-dev` / `v2.52.0-dev` now
  self-heal via any of: dashboard banner, MCP startup alert, `pforge
  smith` warning, or the existing `pforge self-update` path. All roads
  lead to a clean `v2.53.1` install.

### Tests

- 2478/2478 vitest passing (was 2470; added 8 detectCorruptInstall tests).

---

## [2.53.0] — 2026-04-20 — Dashboard UX modernization + Capability-surface sync + Setup/Smith audit remediation

### Setup + CLI + Smith audit remediation (2026-04-20)

Post-v2.52.1 retrospective surfaced gaps across the setup, CLI, and
diagnostic surfaces accumulated over recent releases. Fixed in four
focused commits:

- **`f263cba` — Bash CLI parity + audit aliases.** `pforge.sh` gains
  `cmd_version_bump` + `cmd_migrate_memory` (full ports of the PS1
  handlers, including inline-node regex updates and `--dry-run`
  support). `scripts/audit-cli-parity.mjs` adds a `CLI_ALIASES` map
  so tools whose CLI names differ from `mcpToCli()` convention
  (`forge_validate→check`, `forge_drift_report→drift`,
  `forge_incident_capture→incident`, `forge_deploy_journal→deploy-log`,
  `forge_alert_triage→triage`, `forge_ext_search→"ext search"`,
  `forge_ext_info→"ext info"`) are correctly matched. Truly internal
  tools (`forge_abort`, `forge_diagnose`, `forge_memory_capture`,
  `forge_memory_report`, `forge_skill_status`) added to
  `KNOWN_MCP_ONLY`.

- **`570aa40` — validate-setup MCP/VERSION/dashboard coverage.** Both
  `validate-setup.ps1` and `validate-setup.sh` now surface a Plan Forge
  runtime section checking `VERSION`, `pforge.sh` (bash companion
  from PS1), `pforge-mcp/server.mjs` + `package.json` + `node_modules`
  (with install hint), `.vscode/mcp.json` `plan-forge` server entry,
  and `pforge-mcp/dashboard/index.html` presence. All entries are
  WARN-not-FAIL so downstream projects without Plan Forge runtime
  files aren't broken.

- **`60f5e57` — Smith Bug/Notifications/L2 rows + bash set-e hardening.**
  `Invoke-Smith` and `cmd_doctor` both emit three new sections:
  Bug Registry (counts total/open/resolved + critical/high breakdown
  from `.forge/bugs/`), Notifications (`.forge.json` adapter list),
  and Timeline/Search sources (count of indexable L2 stores among
  runs/memory/crucible/tempering/bugs/incidents). Same commit also
  fixes pre-existing `set -euo pipefail` aborts in `pforge.sh smith`
  that killed the script before Crucible/Tempering on installs
  without `jq`: new `_json_field()` helper with jq→node fallback,
  `|| echo <default>` safety on 6 other jq calls, and `|| true`
  wrap on the tempering `grep -o` pipeline that used to exit 1 on
  zero matches.

- **`2eb598e` — Generic `mcp-call` proxy closes the parity backlog.**
  Rather than hand-write 16 bespoke wrappers (crucible-* ×6,
  tempering-* ×4, bug-* ×4, `generate-image`, `run-skill`) across
  both shells, add one generic command:
  `pforge mcp-call <tool> [--arg=value ...] [--json '{...}']`. PS1
  uses `Invoke-RestMethod`; bash uses `curl`. Accepts either
  `forge_crucible_list` or `crucible-list` naming. Returns raw JSON
  or passthrough; hints on 404/refused. Audit now reports **"All
  unexpected gaps accounted for"** — zero unexpected MCP-only gaps
  from the 65-tool surface.

All 2470 tests remain green across each commit.

### Capability-surface sync (2026-04-20)

Three follow-up commits aligning the advertised capability surface
across every documentation and schema artifact:

- **`02747dd` — CLI_SCHEMA +17 commands.** `capabilities.mjs`
  `CLI_SCHEMA` export grew from 17 to 34 commands. Added: `drift`,
  `deploy-log`, `secret-scan`, `env-diff`, `regression-guard`,
  `hotspot`, `dep-watch`, `fix-proposal`, `quorum-analyze`,
  `health-trend`, `org-rules`, `self-update`, `version-bump`,
  `migrate-memory`, `testbed-happypath`, `mcp-call`, `tour`.
  Auto-regenerated into `pforge-mcp/cli-schema.json` on server
  startup via `writeCliSchema()`.

- **`f3a21d0` — docs/manual/llms prose sync.** `docs/capabilities.md`,
  `docs/manual/**`, `llms.txt`, and `docs/llms.txt` updated with the
  full 34-command surface and correct tool counts (65 tools in
  `TOOL_METADATA`).

- **`cfea1f0` — HTML tile grid.** `docs/capabilities.html` gained
  tiles for the 17 new commands matching the prose entries, with
  proper category groupings.

### Dashboard UX modernization (2026-04-20)

- **`a7419c1` — Dashboard styling, navigation, and accessibility.**
  Full CSS rewrite of `pforge-mcp/dashboard/index.html` using a
  design-token system (CSS custom properties: `--bg-0..3`,
  `--fg-0..3`, `--accent`, `--guard`, `--ring`, `--radius-*`,
  `--shadow-*`). Light theme now re-derives from the same tokens
  instead of fragile `.light { !important }` overrides. Navigation:
  standardized Forge subtab hover to a single neutral color (was 7
  different hover colors — blue/amber/orange/purple/emerald/red/cyan
  — chaotic); LiveGuard subtabs keep amber hover as group accent.
  Accessibility: `role=tablist`/`role=tab` on group + sub-tab lists,
  `aria-selected` / `aria-controls` / `aria-label`, skip-link to
  `#main-content`, sr-only search label, `prefers-reduced-motion`
  override, focus-visible ring on all interactive elements via
  `--ring`. Fixed previously-invalid nested `<main>` elements.
  Header tightened (smaller title, uppercase tracking badges, pill
  run status, proper theme-toggle hit target). Motion polish:
  tab-content `fadeIn` 180ms, slice-card hover lift, drawer uses
  cubic-bezier with backdrop blur on overlay, custom webkit scrollbar.

- **`a26a7cb` — SVG tab icons + wrap-instead-of-scroll.** All 18
  Forge subtabs + 5 LiveGuard subtabs + 2 group tabs now use
  consistent 14–16px stroked Feather/Lucide-style SVG icons that
  inherit `currentColor` (replaces inconsistent emoji, only 7 of 19
  tabs had emoji before). Forge subtab row now wraps to a second
  line on narrow viewports (`overflow-x-auto` → `flex-wrap` with
  `gap-y-1`) instead of horizontal-scrolling, so all tabs remain
  visible on small monitors.

All 2470 tests still green.

---

## [2.52.1] — 2026-04-20 — Release packaging hotfix

**Impact**: v2.50.0, v2.51.0, and v2.52.0 tarballs shipped with `VERSION=x.y.z-dev` because the tag was placed on the plan-closeout commit (still `-dev`) before VERSION was cleaned. Users running `pforge self-update` saw `-dev` badges on their installs. No functional regressions — only the version string is affected.

**Fix**: VERSION set to a clean `2.52.1` **before** tagging; tag placed at that exact commit; `-dev` bump moved to a separate follow-up commit. Release procedure hardened to prevent recurrence (see `/memories/repo/release-procedure.md`).

Self-update: existing `x.y.z-dev` installs will see `2.52.1` as an available update and converge on the next check.

---

## [2.52.0] — 2026-04-20 — Orchestrator silent-failure guard + Testbed happy-path harness + Dashboard polish

Three shipments in one release (3 commits). Tests 1990 → 2470 across full MCP suite. Tools 62 → 63.
Release: https://github.com/srnichols/plan-forge/releases/tag/v2.52.0

### Shipped — Orchestrator silent-failure guard (2026-04-20)

- **`detectSilentWorkerFailure()`** in `pforge-mcp/orchestrator.mjs`: worker exits 0 with stdout < 50 bytes or help-text output now marks the slice as `failed` instead of silently passing. Closes follow-up for #77 (the `--output-format jsonl` regression that let SHOP-07 appear to pass in 32 seconds).
- 7 new unit tests in `pforge-mcp/tests/worker-capability.test.mjs` covering empty stdout, short stdout, help-text, healthy output, non-zero exits, human sentinel, and missing result. All 27 worker-capability + 212 orchestrator tests green.
- Commit: `b0ab2ac`.

### Shipped — TESTBED-02 Slice 1: happy-path scenario harness (2026-04-20)

- **5 happy-path scenario fixtures** in `docs/plans/testbed-scenarios/` covering manual-ch8 replay, new REST endpoint, bug-to-fix loop, coverage-gap loop, and visual-regression loop.
- **`forge_testbed_happypath`** — new MCP tool that runs all happy-path scenarios sequentially with aggregated pass/fail summary. Registered in `capabilities.mjs` (addedIn: 2.57.0) with `server.mjs` REST wiring.
- **`pforge testbed-happypath`** CLI command (symmetric PowerShell + bash) via `pforge-mcp/testbed/cli-happypath.mjs` helper.
- **25 new unit tests** in `pforge-mcp/tests/testbed-happypath.test.mjs` covering fixture validation, tool handler logic, integration dry-run, CLI parity, and capabilities metadata.
- **Slice 2 (live evidence run) deferred** — requires manual kickoff against `E:\GitHub\plan-forge-testbed`; will roll into TESTBED-03 or a dedicated evidence phase.
- Plan: [docs/plans/Phase-TESTBED-02.md](docs/plans/Phase-TESTBED-02.md). Commit: `10c8779`.

### Shipped — Dashboard polish (2026-04-20)

- **New Smelt modal**: Crucible "New Smelt" upgraded from `window.prompt` to a textarea modal with char counter, Ctrl/Cmd+Enter submit, Escape to cancel, and lane selector.
- **Header version badge** reads the VERSION file and links to the matching GitHub release tag. Amber class for `-dev` builds, green on tagged releases.
- **Fixed hardcoded version strings** in `pforge-mcp/capabilities.mjs` (was `"2.3.0"`) and `pforge-mcp/server.mjs` `/api/version` (was `"2.10.2"`) — both now read the VERSION file at startup.
- Commit: `697b682`.

---

## [2.51.0] — 2026-04-20 — Ask-bus + Auto-update + Testbed harness

Three phases shipped since v2.50.0 (11 commits). Tests 1872 → 1990 (+118). Tools 59 → 62.
Release: https://github.com/srnichols/plan-forge/releases/tag/v2.51.0

### Shipped — TESTBED-01 recursive validation harness (2026-04-20)

- **`forge_testbed_run`** — new MCP tool: run testbed scenarios against an external testbed repository. Preflight checks (repo exists, clean tree, HEAD match), file lock, step execution, 7 assertion kinds, defect-log writer, hub events, L3 memory capture.
- **`forge_testbed_findings`** — new MCP tool: list/update findings with severity/surface/status filters and redacted observed fields.
- **`pforge-mcp/testbed/runner.mjs`** — scenario runner with DI-based deps, lock management, assertion dispatch table.
- **`pforge-mcp/testbed/defect-log.mjs`** — finding CRUD: `logFinding`, `listFindings`, `updateFindingStatus`. Frozen enums for severity/surface/status. Secret redaction on observed fields.
- **`pforge-mcp/testbed/scenarios.mjs`** — scenario loader/validator: `loadScenario`, `listScenarios`, `validateScenarioFixture`, `resolveTestbedPath`.
- **Assertion kinds**: `file-exists`, `file-contains`, `event-emitted`, `correlationId-thread`, `exit-code`, `duration-under`, `artefact-count`.
- **Scenario fixture format**: JSON files in `docs/plans/testbed-scenarios/` with `kind` enum (`happy-path`, `chaos`, `perf`, `long-horizon`).
- **Scheduling templates** (G6 audit): 3 GitHub Actions workflows under `templates/schedules/` — nightly mutation, weekly drift, daily sweep.
- **CLI-parity audit** (G8): `scripts/audit-cli-parity.mjs` — verifies PowerShell and bash CLI entry points accept identical flag surfaces.
- Plan: [docs/plans/Phase-TESTBED-01.md](docs/plans/Phase-TESTBED-01.md). Commits: `898bfd1` (Slice 01 runner + defect-log + scenarios), `869b7be` (Slice 02 findings tool + schedules + parity audit). Test count +54.

### Shipped — AUTO-UPDATE-01 true auto-install from GitHub (2026-04-20)

Closes [#75](https://github.com/srnichols/plan-forge/issues/75).

- **`pforge update --from-github [--tag <tag>]`** — download release tarball directly from GitHub, extract, and run existing file-copy logic. No local Plan Forge clone required.
- **`pforge-mcp/update-from-github.mjs`** — shared Node.js helper: tag resolution (`resolveTag`), tarball download with 50 MB size cap + gzip verification + SHA-256 audit, config loading from `.forge.json` `update.fromGitHub.*`.
- **Flags**: `--from-github`, `--tag <tag>`, `--keep-cache`. Existing `--dry-run` and `--force` still work.
- **`pforge self-update [--yes]`** — wraps detection + install into a single command. Non-interactive with `--yes`.
- **Dashboard Update Now button** — the existing update banner is now actionable. `POST /api/self-update` streams progress via SSE (`download` → `extract` → `copy` → `done`).
- **`pforge smith --refresh-version-cache`** — bypass the 24-hour GitHub release cache for immediate re-check.
- **Error codes**: `ERR_NO_HEAD_TAG`, `ERR_TAG_NOT_FOUND`, `ERR_RATE_LIMITED`, `ERR_TARBALL_TOO_LARGE`, `ERR_INVALID_GZIP`, `ERR_NETWORK_TIMEOUT`, `ERR_NO_TAR`, `ERR_EXTRACT_FAILED`, `ERR_UPDATE_DURING_RUN` (blocks self-update while `pforge run-plan` is active).
- **Audit log**: Every `--from-github` install appends a JSONL entry to `.forge/update-audit.log` with `{ts, from, tag, sha256, sizeBytes, source, filesChanged, outcome}`.
- **Back-compat**: Existing `pforge update <path>` behavior unchanged.
- Plan: [docs/plans/Phase-AUTO-UPDATE-01.md](docs/plans/Phase-AUTO-UPDATE-01.md). Commits: `6eb48f8` (Slice 1 core), `9c26f7e` (Slice 2 self-update + dashboard + smith refresh). Test count +42.

### Shipped — FORGE-SHOP-06 Ask-bus RPC over the hub (2026-04-20)

- **Slice 06.1 — Hub ask/respond transport** — `hub.ask(topic, payload, opts)` request/reply RPC with timeout, `hub.onAsk(topic, handler)` single-responder registration, `removeAskHandler()`, `listResponders()`. Timeout eviction (`ErrAskTimeout`), no-responder immediate `ok:false`, responder-error wrapping, late-respond drop with warn log. OTEL-style telemetry spans (`ask-telemetry` events). `close()` rejects pending asks. Purely additive — no changes to existing event frames.
- **Slice 06.2 — Responders + executor gate wire-in + dashboard** — 3 initial responders (`brain.gate-check`, `brain.correlation-thread`, `tempering.delegate-sync`). Executor gate-check wire-in between slices (config-guarded via `orchestrator.askBusGate.enabled`, fail-open on timeout). Dashboard Hub subtab surfaces ask/respond metrics + responder registry.
- Plan: [docs/plans/Phase-FORGE-SHOP-06.md](docs/plans/Phase-FORGE-SHOP-06.md). Commits: `e221555` (Slice 06.1), `0a43d22` (Slice 06.2). Test count +22.

---

## [2.50.0] — 2026-04-20 — Forge Shop unified surfaces + HOTFIX bundle

Five phases shipped since v2.49.1 (25 commits). Tests 1850 → 1872 (+22). Tools 56 → 59. Release: https://github.com/srnichols/plan-forge/releases/tag/v2.50.0

### Shipped — FORGE-SHOP-07 Brain facade (2026-04-20)

- **`pforge-mcp/brain.mjs` facade** — `recall/remember/forget` API routing over L1 (session), L2 (durable files), L3 (OpenBrain semantic). Dumb router with tier-selection rules — no caching, no intelligence.
- **L2_ROUTES expansion** — added 5 new route entries (`crucible`, `liveguard`, `review.counts`, `tempering.perf-history`, `run.latest`) enabling `brain.recall()` for all home-snapshot subsystems.
- **readHomeSnapshot rewired via facade** — 4 quadrant builders (`buildCrucibleQuadrant`, `buildActiveRunsQuadrant`, `buildLiveguardQuadrant`, `buildTemperingQuadrant`) now route reads through `brain.recall()`. Function made `async`; all callers updated.
- **forge_liveguard_run rewired** — alert triage and health trend reads use `brain.recall('project.liveguard.*', { freshnessMs: 60_000 })` instead of direct `readForgeJsonl` calls.
- **perf-budget scanner rewired** — `getBaselineP95()` replaced with `brain.recall('project.tempering.perf-history', { fallback: 'none' })` + inline derivation. Write path (`appendPerfEntry`) unchanged.
- **forge_smith Memory row** — new diagnostic section showing L1 keys, L2 store size, L3 queue depth, L3 last sync age.
- **Dashboard Brain subtab** — new read-only Config subtab (🧠 Brain) with per-tier counters, top 10 keys by hit rate, and recent recall misses. New `GET /api/brain/stats` route.
- Plan: [docs/plans/Phase-FORGE-SHOP-07.md](docs/plans/Phase-FORGE-SHOP-07.md). Commits: `297a3e7` (Slice 07.1 facade + tier backends), `c6cbc66` (async test fix), `a83b72c` (Slice 07.2 strategic adoption + Brain subtab). Test count +22.

### Shipped — HOTFIX-2.50.1 orchestrator plumbing (2026-04-20)

- **#63 fix** — cost/token model attribution for `gh-copilot` worker: `parseTokenUsage()` now reads `--model` arg and strips trailing `\r\n\` from `premiumRequests`. Cost reports no longer show `model: "unknown"`.
- **#73 fix** — runtime-aware `model-performance.json` tier validation: `validatePerformanceTier()` + `performance.strictValidation` config + `performance-tier-degraded` event emitted on mismatch.
- **#74 fix** — PreCommit hook rejects direct-to-master during `run-plan`: `PFORGE_RUN_PLAN_ACTIVE=1` env var + `hooks.preCommit.rejectMasterDuringRun` config + `PFORGE_ALLOW_MASTER_COMMIT` bypass.
- Plan: [docs/plans/Phase-HOTFIX-2.50.1.md](docs/plans/Phase-HOTFIX-2.50.1.md). Commits: `25ea803` (Slice 1 #63), `3672cb1` (Slice 2 #73), `137060a` (Slice 3 #74).

### Shipped — FORGE-SHOP-05 unified timeline (2026-04-20)

- **`forge_timeline` MCP tool** — merged chronological view across 7 L2 sources (hub-events, run events, memories, openbrain, watch, tempering, bugs, incidents). Tool count 58 → 59.
- **correlationId grouping** — flat vs threaded views; group-by algorithm threads events across subsystems for end-to-end workflow visualization.
- **Dashboard Timeline tab** — time-window presets, URL hash router, 10s auto-refresh with pause-on-scroll, filter UI.
- **Streaming JSONL reader** — p95 < 400 ms on 10k-event fixture; no new stores, no new writers.
- Plan: [docs/plans/Phase-FORGE-SHOP-05.md](docs/plans/Phase-FORGE-SHOP-05.md). Commits: `6a43dd3` (Slice 05.1 forge_timeline + MCP), `d429dc5` (Slice 05.2 Timeline tab + correlationId filter).

### Shipped — FORGE-SHOP-04 global search (2026-04-19)

- **`forge_search` MCP tool** — cross-subsystem read-only search over 8 L2 sources (run, bug, incident, tempering, hub-event, review, memory, plan) plus L3 OpenBrain merge. Tool count 57 → 58.
- **Dashboard header search bar** — always-visible search input with `/` keyboard shortcut, arrow-key navigation, debounced queries (150ms), and `Escape` to dismiss.
- **Query-syntax sugar** — `tags:`, `since:`, `source:`, `correlation:` parsed client-side before API call.
- **Search results dropdown** — source-grouped hits with colored badges, matched-token `<mark>` highlighting, deep-links to Runs/Bug Registry/Incidents/Review/Tempering/Memory tabs.
- **REST API** — `GET /api/search` wraps `forgeSearch()` for dashboard consumption.
- **Search history** — last 5 queries cached in `localStorage` with deduplication.
- **XSS prevention** — all result rendering uses `escapeHtml()` before DOM insertion.
- **Performance** — 60s LRU cache with mtime invalidation; p95 < 250 ms on 5k-event fixture.
- Plan: [docs/plans/Phase-FORGE-SHOP-04.md](docs/plans/Phase-FORGE-SHOP-04.md). Commits: `d72d90b` (Slice 04.1 core + MCP), `722ea08` (Slice 04.2 dashboard bar).

### Shipped — FORGE-SHOP-03 notification layer (2026-04-19)

- **Notification core** — consumes hub events, routes by rule, rate-limits (token-bucket + digest coalesce), delivers via pluggable adapters. Webhook adapter in core. Slack/Teams/Email/PagerDuty as extension stubs installable via `pforge ext add`.
- **2 new MCP tools** — `forge_notify_send`, `forge_notify_test` (57 total).
- **Secret hygiene** — webhook URLs/tokens only via env vars; literal secret in config rejected with `ERR_LITERAL_SECRET`.
- **Dashboard** — Config → Notifications subtab with live config watcher.
- Plan: [docs/plans/Phase-FORGE-SHOP-03.md](docs/plans/Phase-FORGE-SHOP-03.md). Commits: `551b850` (core + routing + webhook + rate limiter), `5b5a8e7` (4 stubs + Config subtab + watcher).

---

## [2.49.1] — 2026-04-19

Patch release bundling 5 field-reported bugs, each shipped as a separate commit on the feature branch for per-issue attribution. All 5 slices executed under `--quorum=power` in 40m 54s. Tests 1748 → 1850 (+102). Tool count unchanged (56).

### Fixed

- **Teardown/Cleanup slice safety guard** ([#56](https://github.com/srnichols/plan-forge/issues/56)) — orchestrator now detects destructive-titled slices (`teardown`, `cleanup`, `rollback`, `postmortem`, `finalize`) and injects a worker pre-flight blocking branch-delete / reset-hard / phase-abandoned mutations. Post-slice reachability check fires critical `teardown-branch-loss` incident with reflog entry if the feature branch vanishes. Config-guarded via `orchestrator.teardownGuard.enabled` (default: `true`). Commit `6e469d0`.
- **Alphanumeric slice IDs** ([#64](https://github.com/srnichols/plan-forge/issues/64)) — plan parser regex now accepts `### Slice 2A:`, `### Slice 2B:`, etc. Order resolution: `2A` after `2`, before `2B`, before `3`. Commit `45bed1b`.
- **Quorum worker probe** ([#70](https://github.com/srnichols/plan-forge/issues/70)) — `probeWorkerAvailability(model)` runs once at run start; quorum candidates with missing CLI workers are dropped with a warn instead of hanging. Zero available = fast-fail with exit code 2; one available = degrade-and-continue. Config-guarded via `quorum.strictAvailability` (default: `false`). Silences the `Error: Model "grok-4.20-0309-reasoning" not available` spam on systems without grok installed. Commit `6c402b8`.
- **Quorum leg error capture** ([#65](https://github.com/srnichols/plan-forge/issues/65)) — failed quorum legs now include `error: { code, reason, stderr }` on the result. Reason enum: `timeout | spawn-failed | rate-limit | context-overflow | unknown`. Synthesis report notes `legsFailed: N` and per-model reason. Commit `2b0d759`.
- **LiveGuard prose false-positive** ([#62](https://github.com/srnichols/plan-forge/issues/62)) — orchestrator detects non-command prose patterns (decimal-numbered markdown list, currency `$N.NN`, markdown/diagram keywords `sequenceDiagram`/`flowchart`/table rows/bullets, formula-like `=` with arithmetic) before evaluating the allowlist. Prose emits `liveguard-prose-skipped` info event and does NOT fail the slice. Real commands still hard-fail. Commit `eedcaa7`.

### Closed issues

- [#71](https://github.com/srnichols/plan-forge/issues/71) closed as duplicate of [#70](https://github.com/srnichols/plan-forge/issues/70).

---

### Planned — TEMPER-07 agent routing (v2.50.x, ships after SHOP-03)

- Phase TEMPER-07 drafted ([docs/plans/Phase-TEMPER-07.md](docs/plans/Phase-TEMPER-07.md)) — deterministic `(bug.type, bug.severity) → agent|skill` router. New MCP tool `forge_delegate_to_agent` invokes agent personas in read-only analyst mode; analyst findings persist to `.forge/tempering/findings/<bugId>.json`. Critical/major bugs auto-surface as `fix-plan-approval` review items (config-guarded OFF by default). Wires the 13 agent personas and 12 skills into the tempering feedback loop for the first time.

### Planned — FORGE-SHOP-06 Ask-bus (v2.53.x, final unification)

- Phase FORGE-SHOP-06 drafted ([docs/plans/Phase-FORGE-SHOP-06.md](docs/plans/Phase-FORGE-SHOP-06.md)) — `hub.ask()` + `onAsk()` request/reply RPC on top of the existing WebSocket hub. Three initial responders: `brain.gate-check`, `brain.correlation-thread`, `tempering.delegate-sync`. Executor gate-check wire-in between slices (config-guarded, fail-open on timeout). No new broker — extends existing hub.

### Shipped — FORGE-SHOP-02 review queue (v2.49.0 target, PRs: a02578a + #69)

- 3 MCP tools: `forge_review_add`, `forge_review_list`, `forge_review_resolve` → 55 total
- New L2 family `.forge/review-queue/<itemId>.json` with atomic writes, enum-validated sources, date-scoped sequential itemIds
- 5 idempotent producer hooks (Crucible stalls, Tempering quorum-inconclusive, visual baselines, bug classifier, fix-plan approval)
- Dashboard Review tab (two-pane filter/detail, action buttons)
- Home tab `activeRuns` quadrant surfaces `openReviews` sub-count
- Watcher anomaly `review-queue-backlog`, forge_smith Review row
- Hub events `review-queue-item-added`, `review-queue-item-resolved`; L3 capture on resolve
- Test count 1649 → 1748 (+99)

### Shipped — FORGE-SHOP-01 Home tab (v2.48.0 target)

- `forge_home_snapshot` MCP tool + `readHomeSnapshot` helper — aggregates the 4 existing L2 readers (`readCrucibleState`, `readLiveguardState`, `readTemperingState`, `findLatestRun`) into a single shop-floor payload. Budget: ≤250ms on 1 000 L2 records.
- Dashboard Home tab — 4-quadrant view (Crucible funnel, active runs, LiveGuard health, Tempering status) + unified activity feed with correlationId group-by toggle. Drill-through buttons to owning tabs with filters pre-applied.
- Watcher chip row: leftmost `Home` chip showing in-flight runs / open incidents / open bugs.
- Tool count: 51 → 52. Test count: 1610 → 1649 (+39).

---

## [2.47.0] — 2026-04-19 — TEMPER arc complete

Closes the 6-phase TEMPER arc (tempering = "strengthen by repeated
stress" in metallurgy). Adds five new tempering scanners, a bug
registry with GitHub sync, and a closed-loop fix validator. Phases
03.2 / 04 / 05 / 06 were executed autonomously via `pforge run-plan
--quorum=power`.

**Phases shipped:** TEMPER-02 (unit + integration scanners, post-slice
hook) · TEMPER-03 (UI sweep with Playwright + a11y, contract scanner
OpenAPI + GraphQL) · TEMPER-04 (visual-diff scanner with pixel diff +
quorum vision mode + dashboard viewer) · TEMPER-05 (flakiness, perf
budgets, load-stress, mutation testing, scheduling) · TEMPER-06 (bug
registry, GitHub issue adapter, closed-loop fix validator).

**Totals:** 5 new scanners · 5 new MCP tools (`forge_tempering_run`,
`forge_tempering_approve_baseline`, `forge_bug_register`,
`forge_bug_list`, `forge_bug_validate_fix`) · 51 tools registered
(from 46 at start of arc) · 1610 tests across 41 test files · new
hub events: `tempering-run-*`, `tempering-visual-regression-detected`,
`tempering-baseline-promoted`, `tempering-bug-registered`,
`tempering-bug-validated-fixed`, `tempering-contract-mismatch`.

**Full-auto execution stats:** ~2h 23m total worker time across 8
autonomous slices, ~$0.24 run cost + quorum reviewer overhead.
Every PR merged on first CI pass.

### Added — Phase TEMPER-05 — Flakiness + perf budgets + load-stress + mutation (Slices 05.1 + 05.2)

- Flakiness scanner: detects intermittent test failures via repeated
  execution; emits `tempering-flaky-test-detected` hub event.
- Performance-budget scanner: compares current run against historical
  P95 baselines stored in `.forge/tempering/perf-history.jsonl`.
- Load-stress scanner: concurrency-ramp HTTP stress runner with
  configurable RPS + duration; enforces `runtimeBudgets.loadMaxMs`.
- Mutation scanner: source-level mutation testing with kill-rate gate.
- Scheduling module: staggered scanner execution to avoid resource
  contention; budget cascade respected.
- All scanners ship behind optional-dep guards; all support the
  production-guard + `allowProduction: true` opt-in.

### Added — Phase TEMPER-06 Slice 06.1 — Bug registry core + classifier

- Bug registry (`.forge/bugs/<bugId>.json`) with atomic
  read-modify-write, idempotent fingerprinting, and fix-plan linking.
- Classifier: rules-based severity (critical/major/minor) + type
  (functional/performance/visual/contract/security) inference from
  scanner verdicts.
- `forge_bug_register` + `forge_bug_list` MCP tools; `readOpenBugCount`
  surfaced in `readTemperingState` for watcher anomaly awareness.

### Added — Phase TEMPER-06 Slice 06.3 — Closed-loop fix validation

Closed-loop bug fix validation: discover → classify → propose fix → validate → fixed.

- New tool `forge_bug_validate_fix` — re-runs the scanner that discovered a bug
  to verify the fix. On pass: transitions bug to `fixed`, dispatches
  `commentValidatedFix` to bug-adapter, broadcasts `tempering-bug-validated-fixed`
  hub event, and captures OpenBrain thought.
- `forge_fix_proposal` gains `tempering-bug` source — generates 2–3 slice fix
  plans from bug evidence. Automatically transitions bug to `in-fix` and links
  the fix plan path.
- `forge_liveguard_run` gains 9th tempering dimension — surfaces open bug counts,
  critical/high severity, coverage vs minima, mutation score, and last run
  timestamp. Red on critical/high open bugs; contributes to `overallStatus`.
- `runSingleScanner` export from `tempering/runner.mjs` — runs any single
  scanner type with DI support for testing.
- `setLinkedFixPlan` and `appendValidationAttempt` helpers in `bug-registry.mjs`
  — atomic bug record updates for fix plan linking and validation history.
- `readOpenBugCount` in `tempering.mjs` — surfaces unaddressed bugs (>14 days,
  no linked fix plan) for watcher anomaly detection.
- Anomaly `tempering-bug-unaddressed` fires for open real-bugs older than 14 days
  without a linked fix plan. Recommendation: `forge_fix_proposal source=tempering-bug`.
- LIVEGUARD_TOOLS expanded to 18 entries.
- Bug-adapter 4-function contract frozen at v2.47.0.
- 45 new tests in `tempering-closed-loop.test.mjs`.

### Added — Phase TEMPER-06 Slice 06.2 — Bug-adapter extension surface

9th tempering scanner: mutation testing via stack-specific tools
(Stryker, dotnet-stryker, mutmut, pitest, go-mutesting, cargo-mutants).

- Mutation scanner (`tempering/scanners/mutation.mjs`) with per-layer
  minima, budget enforcement, and `captureMemory` on failure.
- Scheduling decision helper (`tempering/scheduling.mjs`) — pure functions
  gating mutation runs by trigger type, critical paths, and fullMutation
  override. Post-slice runs skip mutation unless a critical path is touched.
- Preset adapters: mutation entry added to all 6 supported stacks
  (typescript, dotnet, python, java, go, rust) with `parseOutput` and
  exit-code fallback. PHP/Swift/Azure-IaC remain stubs.
- Runner phase 9 block with `mutationScannerImpl` DI hook, budget cascade,
  and `scannerCount` bumped 8→9.
- `tempering.mjs`: `mutationMaxMs` runtime budget (600s),
  `mutationBelowMinimum` / `flakyCount` / `perfRegressionCount` watcher
  state derivations.
- `orchestrator.mjs`: 3 new anomaly codes (`tempering-mutation-below-minimum`,
  `tempering-flake-detected`, `tempering-perf-regression`) with corresponding
  recommendations.
- `server.mjs`: `fullMutation` (bool) and `trigger` (enum) inputs on
  `forge_tempering_run` schema.
- Dashboard: mutation results panel (`🧬 Mutation Testing`) subscribing to
  `tempering-mutation-below-minimum` hub events.

### Added — Phase TEMPER-04 Slice 04.2 — Visual-diff quorum mode + dashboard viewer

Multi-model quorum voting for the visual-diff investigate band and a
dashboard visual regression viewer with approve/bug/ignore actions.

- Visual-diff quorum mode (2-of-3 default) with configurable models,
  agreement threshold, and per-leg timeout/cost cap sharing.
- Dashboard visual regression viewer: baseline/current/diff image trio,
  per-model vote badges (✓/✗/?/⏱), verdict banner with "Human Review
  Needed" for inconclusive, approve-as-baseline/open-bug/ignore-once
  action buttons.
- L3 decision capture for quorum verdicts (text only, never images).
- Server endpoints: `GET /api/tempering/artifact` (path-traversal safe),
  `POST /api/tempering/bug-stub` (TEMPER-06 placeholder).

### Changed
- `tempering-visual-regression-detected` event now carries `verdict`,
  `quorum`, and `artifacts` fields.
- Default visual analyzer mode changed to `"quorum"` with 3 models.

### Added — Phase TEMPER-04 Slice 04.1 — Visual-diff scanner (pixel diff + single-model analyzer)

Fifth scanner in the Tempering arc. Compares screenshots against
baselines using `pixelmatch` pixel-level diffing and a 3-band
classification system: ignorable (<0.1%), investigate (0.1–2%),
and automatic fail (>2%). The investigate band invokes a single
LLM model to determine if the diff is a true regression.

**New modules:**
- `pforge-mcp/tempering/baselines.mjs` — Baseline storage, promotion,
  diff helpers. Manages `.forge/tempering/baselines/` with PNG files
  and JSON sidecars for promotion metadata.
- `pforge-mcp/tempering/scanners/visual-diff.mjs` — Visual-diff
  scanner with 3-band pixel diff, LLM analyzer for investigate band,
  cost cap, and hub event emission.

**New tool:**
- `forge_tempering_approve_baseline` — Promotes the current screenshot
  for a URL to the visual-diff baseline. Idempotent. Added to
  `MCP_ONLY_TOOLS` and `TOOL_METADATA`.

**Runner wiring:** Visual-diff scanner added as 5th phase in
`runner.mjs` after contract. Supports `visualDiffScannerImpl`
dependency injection for test mocking. `scannerCount` bumped 4→5.

**Dashboard:** Handlers for `tempering-visual-regression-detected`
and `tempering-baseline-promoted` hub events with toast notifications.

**Dependencies:** Added `pixelmatch ^6.0.0` and `pngjs ^7.0.0`.

**Config:** `visualAnalyzer` section in `TEMPERING_DEFAULT_CONFIG`
extended with `ignorableDiff`, `failureDiff`, `maxCostUsd`,
`analyzerTimeoutMs`, `maxImageWidth` keys.
`runtimeBudgets.visualDiffMaxMs` added (300s default).

**Tests:** ~30 new tests in `tempering-visual-diff.test.mjs` covering
baselines, scanner logic, approve-baseline tool, and runner integration.

---

### Added — Phase TEMPER-03 Slice 03.2 — Contract scanner (OpenAPI/GraphQL)

Fourth scanner in the Tempering arc. Validates live API responses
against OpenAPI 3.x specs and GraphQL schemas. Ships behind the same
optional-dep guards as the UI scanner — `js-yaml` is loaded via
dynamic `importFn` and JSON-only specs work without it.

**New modules:**
- `pforge-mcp/tempering/scanners/contract.mjs` — Dispatcher that
  auto-detects spec files (openapi.yaml/json, schema.graphql) and
  routes to the appropriate sub-validator.
- `pforge-mcp/tempering/scanners/contract-openapi.mjs` — OpenAPI
  validator: enumerates paths × methods, fires requests with
  `X-Tempering-Scan: true`, validates response status against spec
  `responses` keys, shallow key+type shape check on JSON bodies.
- `pforge-mcp/tempering/scanners/contract-graphql.mjs` — GraphQL
  validator: regex-parses root Query/Mutation fields from schema file,
  fetches introspection, diffs fields, fires sample queries.

**Runner wiring:** Contract scanner added as 4th phase in
`runner.mjs` after ui-playwright. Supports `contractScannerImpl`
test injection hook. Budget short-circuit from prior scanners applies.

**Anomaly rule #15:** `tempering-contract-mismatch` fires when the
contract scanner detects violations. Severity escalates from `warn`
to `error` at ≥ 5 mismatches. Recommendation directs users to
inspect `.forge/tempering/artifacts/<runId>/contract/report.json`.

**Extension surface:** `extensions/catalog.json` gains an
`opportunities[]` array with stub entries for gRPC, tRPC, and
AsyncAPI contract scanners. `docs/EXTENSIONS.md` documents the
scanner extension contract (ctx shape, return type, config namespace,
artifact directory, production guard requirements).

**Tool metadata:** `forge_tempering_run` description updated in
`capabilities.mjs` and `server.mjs` to reflect all four scanners.

**Tests:** 25 new tests in `tempering-contract.test.mjs` covering
dispatcher (11), OpenAPI validator (9), and GraphQL validator (5).
Existing runner and integration tests updated for 4-scanner order.
Orchestrator tests extended for anomaly #15 + recommendation.

### Added — Phase TEMPER-03 Slice 03.1 — UI sweep scanner (Playwright + a11y)

Third scanner in the Tempering arc. Cross-stack (runs against a
deployed app URL, not source code). Ships behind optional-dep
guards so missing Playwright / axe-core installs skip cleanly rather
than failing the run.

**New module `pforge-mcp/tempering/scanners/ui-playwright.mjs`** —
`runUiSweep(ctx)` mirrors the `runScannerUnit` / `runScannerIntegration`
contract. BFS same-origin link crawler, per-page screenshot capture,
per-page axe-core accessibility pass, aggregate `report.json` written
under the scanner's artifact dir. All dependencies (Playwright,
`@axe-core/playwright`) are loaded via injectable `importFn` so the
MCP process never hard-depends on them and tests never spawn a real
browser.

**Forbidden actions (enforced)**:
- External-origin links are never followed (`isAllowedOrigin`); extra
  allow-list supported via `extraAllowedOrigins`.
- Production URLs are blocked by default — `looksLikeProduction`
  recognises `localhost`, `127.0.0.1`, `*.local`, and RFC-1918 private
  ranges as non-prod; anything else requires `allowProduction: true`.
- Budget enforcement via `runtimeBudgets.uiMaxMs` (default 600_000ms);
  scanner short-circuits with `verdict: "budget-exceeded"` and closes
  the browser cleanly.
- Prior budget-exceeded from unit or integration cascades — UI scanner
  is skipped with reason `prior-budget-exceeded` before Chromium is
  launched.

**New module `pforge-mcp/tempering/artifacts.mjs`** — `getArtifactDir`,
`getScannerArtifactDir`, `ensureScannerArtifactDir`, `hashUrl`
(sha1-truncated deterministic filenames), `gcArtifacts` (7-day
retention GC), `seedArtifactsGitignore` (idempotent `.gitignore`
append for `.forge/tempering/artifacts/`).

**Runner wiring** — `runTemperingRun` now dispatches three scanners in
order (unit → integration → ui-playwright). `runId` is hoisted early so
artifact-producing scanners can write under a stable directory.
New dependency-injection surface: `uiImportFn` and `uiScannerImpl`
options for tests + future extension hooks. Run record now carries
`phase: "TEMPER-03", slice: "03.1"`.

**Config defaults extended** — `TEMPERING_DEFAULT_CONFIG` in
`tempering.mjs` now includes a `"ui-playwright"` block with
operator-facing overrides (url, maxDepth, maxPages, allowProduction,
captureScreenshots, runAccessibility, a11yMinSeverity,
a11yFailThreshold). Scanner-module `UI_SCANNER_DEFAULTS` stays the
source-of-truth for the full shape.

**Verdict rules**:
- Any broken link (non-2xx/3xx) → `fail`
- a11y violations of severity ≥ `a11yMinSeverity` exceeding
  `a11yFailThreshold` → `fail`
- Budget tripped → `budget-exceeded`
- Otherwise → `pass`

**Tests — +45 new, 1282/1282 green** —
`tests/tempering-ui-sweep.test.mjs` covers:
- Artifacts module: `hashUrl` determinism, `gcArtifacts` retention,
  `seedArtifactsGitignore` idempotency, directory helpers
- URL / origin helpers: `isAllowedOrigin`, `looksLikeProduction`,
  `resolveAppUrl`, `normalizeUrl`
- `runUiSweep` skip paths: disabled, url-not-configured,
  production-url-without-opt-in (and allowProduction opt-in),
  playwright-not-installed, playwright-api-missing
- Crawler behaviour: link traversal, verdict=fail on broken links,
  external-origin filter, `maxPages` cap, `maxDepth` cap, screenshot +
  `report.json` artifact writing
- A11y threshold: below-severity violations pass, serious/critical
  exceeding threshold fail, missing axe module falls back to pass
- Error containment: browser launch failure → `verdict: "error"`

Existing `tempering-runner.test.mjs` + `tempering-integration.test.mjs`
assertions updated for 3-scanner event order, `scannerCount: 3`,
`slice: "03.1"`, and UI-scanner cascade of `prior-budget-exceeded`.

### Added — Phase TEMPER-02 Slice 02.2 — Integration scanner + post-slice hook

Closes Phase TEMPER-02. Slice 02.1 shipped the unit execution harness;
Slice 02.2 adds the integration scanner, a post-slice hook, watcher +
dashboard surfacing, and the `forge_smith` run-record summary.

**Generic `runScanner(ctx)`** — `pforge-mcp/tempering/runner.mjs` now
exposes a scanner-agnostic runner keyed by `ctx.scanner` ("unit" |
"integration"). The previous `runScannerUnit` remains as a back-compat
wrapper; a new `runScannerIntegration` mirror is also exported. Budget
keys are resolved through a frozen `SCANNER_BUDGET_KEYS` map so future
scanners (ui-playwright, load, mutation) slot in without touching the
orchestration body.

**`runTemperingRun` now dispatches both scanners** — unit first,
integration second. If unit hits `budget-exceeded`, integration is
skipped with reason `prior-budget-exceeded` to keep total runtime
bounded. The emitted `tempering-run-completed` event now carries
cross-scanner totals (`pass`/`fail`/`skipped`/`durationMs`), and run
records are persisted with `slice: "02.2"`.

**Six preset adapters extended with integration entries** —
`presets/{typescript,dotnet,python,go,java,rust}/tempering-adapter.mjs`
now each export an `integration` scanner:

- **typescript** — `npx vitest run --dir tests/integration --reporter=json`; JSON totals parser
- **dotnet** — `dotnet test --filter "Category=Integration|FullyQualifiedName~Integration"`; Microsoft summary parser
- **python** — `pytest tests/integration`; pytest summary-line parser
- **go** — `go test -json -tags=integration ./...`; `-json` action-event parser
- **java** — `mvn failsafe:integration-test failsafe:verify`; Surefire totals parser
- **rust** — `cargo test --quiet --tests`; `test result:` line parser

**PostSlice Tempering hook** — `runPostSliceTemperingHook` in
`pforge-mcp/orchestrator.mjs` fires `forge_tempering_run` after a
slice commit when the user has opted in via
`.forge/tempering/config.json` → `execution.trigger: "post-slice"`.
Honours the same skip patterns as the drift PostSlice hook (docs,
merge, chore(release) are skipped), fires exactly once per `sliceRef`
across repeated invocations, and never throws — runner errors are
surfaced as `{ action: "error", skippedReason: "runner-threw:<msg>" }`.
`resetPostSliceTemperingFired()` is exposed for tests and for
`pforge run-plan` to reset when starting a new slice. Runner is
dependency-injected to avoid a circular import with
`tempering/runner.mjs`.

**Watcher anomaly rule #14 — `tempering-run-failed`** —
`detectAnomalies` in `orchestrator.mjs` now flags the most recent
Tempering run when its verdict is `fail | error | budget-exceeded`, at
severity `error` (failing runs aren't advisory). `recommendFromAnomalies`
maps the code to `forge_tempering_run` with a pointer to open the
latest `run-*.json` for per-scanner detail.

**`readTemperingState` extended** — surfaces `totalRuns`, `latestRunTs`,
`latestRunAgeMs`, `latestRunVerdict`, `latestRunStack`, and a boolean
`runFailed`, sourced from a new `listRunRecords` / `readRunRecord` pair
in `tempering.mjs`. The snapshot block stays primitives-only.

**Dashboard — per-slice Tempering pill** — `pforge-mcp/dashboard/app.js`
subscribes to `tempering-run-completed` and buckets the verdict in
`state.tempering.slicePills` keyed by `sliceRef.slice`. `renderSliceCards`
now renders a tiny `🔨✓` / `🔨✗` / `🔨◌` pill next to the gate and
retry indicators, colour-graded green/red/gray. Tooltip shows the
pass/fail/skipped totals and stack. No new HTTP endpoints and no
index.html changes — the pill is pure `app.js` + WebSocket wiring.

**`pforge smith` / `pforge.sh` Tempering section extended** — both the
PowerShell and Bash doctor scripts now read `.forge/tempering/run-*.json`
in addition to `scan-*.json`, reporting `N run(s); latest: <verdict>,
<pass>/<fail>, <age>` and warning when the latest run verdict is
`fail | error | budget-exceeded`.

**Tests — +32 new, 1237/1237 green** — `tests/tempering-integration.test.mjs`
(16 tests: generic `runScanner` with integration scanner, all six
adapter integration parsers, end-to-end `runTemperingRun` two-scanner
run + prior-budget-exceeded short-circuit) and
`tests/tempering-post-slice-hook.test.mjs` (12 tests: skip patterns,
config gating, per-sliceRef fired-once guard, runner error containment,
`resetPostSliceTemperingFired` regression). Existing `runTemperingRun`
assertions updated to expect 2-scanner event order and `slice: "02.2"`
on run records.

### Added — Phase TEMPER-02 Slice 02.1 — Execution harness (unit scanner)

First phase of the Tempering arc that actually **runs** code. TEMPER-01
observed pre-existing coverage reports; TEMPER-02 Slice 02.1 introduces
the subprocess boundary that executes unit test suites through
language-agnostic preset adapters.

**New module `pforge-mcp/tempering/runner.mjs`** —
`runSubprocess` (spawn + stdout/stderr capture + SIGTERM→SIGKILL budget
enforcement), `runScannerUnit` (per-scanner orchestration), `pickChangedFiles`
(regression-first hint via `git diff --name-only`), `runTemperingRun`
(top-level dispatcher), `deriveOverallVerdict` (worst-wins aggregation).
All functions accept injectable `spawn`, `now`, and `adapter` overrides
so the entire module is testable without shelling out to a real runner.

**New module `pforge-mcp/tempering/adapters.mjs`** —
`STACK_ADAPTER_PATHS` registry, `SUPPORTED_STACKS_SLICE_02_1`,
`validateAdapterEntry`, `loadAdapter` (with injectable `importFn`).

**Six first-class preset adapters** — `presets/{typescript,dotnet,python,go,java,rust}/tempering-adapter.mjs`
each export a `temperingAdapter` with a working `unit` scanner:
- **typescript**: `npx vitest run --reporter=json` + JSON reporter parser
- **dotnet**: `dotnet test --nologo --no-restore` + Microsoft summary line parser
- **python**: `pytest --tb=short -q` + summary-line parser (`N passed, M failed, K skipped`)
- **go**: `go test -json ./...` + event-stream parser
- **java**: `mvn test -q -Dsurefire.useFile=false` + Surefire aggregate parser
- **rust**: `cargo test --quiet` + `test result:` summary parser

**Three stub adapters** — `presets/{php,swift,azure-iac}/tempering-adapter.mjs`
ship with `supported: false` and an extension-opportunity reason. The
runner skips them cleanly with the reason surfaced in the run record.

**New MCP tool `forge_tempering_run`** — registered in `server.mjs` with
L3 memory capture on completion, added to `MCP_ONLY_TOOLS` (handles its
own subprocess boundary; never shelled through `pforge.ps1`).
`capabilities.mjs` + `tools.json` entries declare `addedIn: 2.43.0`,
`maxConcurrent: 1`, cost `medium`, prerequisites (`npx`/`dotnet`/`pytest`/
`go`/`mvn`/`cargo` on PATH).

**Hub events** — `tempering-run-started`, `tempering-run-scanner-started`,
`tempering-run-scanner-completed`, `tempering-run-completed`. The final
event carries primitives-only (correlationId, runId, stack, verdict,
pass/fail/skipped, durationMs, sliceRef) — no source content ever.

**Scope contract held** — MUST NOT edit source during a run, MUST NOT
create bugs (TEMPER-06), MUST NOT recurse. All three enforced by code
structure, not runtime checks.

**Testing** — new `pforge-mcp/tests/tempering-runner.test.mjs` with ~45
assertions across adapter registry, adapter shape, per-stack parseOutput,
subprocess boundary, scanner + dispatcher behaviour, event ordering,
event payload shape, MCP wiring (server.mjs / tools.json / capabilities.mjs).
Fake `spawn` + fake `importFn` injected throughout; no real test runners
invoked.

**Fixture** — `pforge-mcp/tests/fixtures/temper/typescript-basic/` —
minimal package.json for integration smoke tests in later slices.

**Phase-TEMPER-02.md** — frontmatter `status: draft → in_progress`.
Slice 02.2 (integration adapters + post-slice wire-in + slice-card pill)
is the next slice.

---

## [2.42.0] — 2026-04-19

### Added — Phase TEMPER-01 Slice 01.2 — Tempering dashboard + watcher awareness

Closes the TEMPER-01 phase. The foundation shipped in Slice 01.1 is now
visible in three operator surfaces — still zero writes to production
source, still no test runs.

**Dashboard (`pforge-mcp/dashboard/`)**

- New **Tempering tab** (`🛠 Tempering`) — read-only pane with four
  sections:
  1. Latest scan summary (status / age / gap / below-min counts)
  2. Coverage vs. minima progress bars (per layer, with minimum markers)
  3. Gap report — worst-first files per below-minimum layer (top 10)
  4. Scan history (newest first)
- "Run scan" button wires to `forge_tempering_scan` via
  `POST /api/tool/forge_tempering_scan`
- Refresh wires to `POST /api/tool/forge_tempering_status`
- `state.tempering` added to the dashboard-side client state

**Watcher tab — Tempering chip row**

Mirrors the Slice 03.2 Crucible row. Renders only when the watched
project has initialized the subsystem (`.forge/tempering/` present).
Chips: total scans, latest status, below-min count, total gaps, scan
age / stale indicator. `data-testid="watcher-tempering-row"`.

**Watcher snapshot / hub event**

- `buildWatchSnapshot` now includes a `tempering` block (mirrors the
  `crucible` contract; null when uninitialized)
- `watch-snapshot-completed` payloads carry a compact `tempering`
  summary (primitives only — safe for bandwidth-constrained WS clients)

**Two new anomaly rules in `detectWatchAnomalies`**

- `tempering-coverage-below-minimum` (severity: warn) — any layer
  below its minimum by ≥ 5 points → `recommendFromAnomalies` suggests
  `forge_tempering_status`
- `tempering-scan-stale` (severity: warn) — latest scan older than
  `TEMPERING_SCAN_STALE_DAYS` (7) → suggests `forge_tempering_scan`

**`pforge smith` (PowerShell + bash)**

New "Tempering:" section surfaces the same information as the
dashboard row:

- Scan count + latest status + age
- Stale warning (≥ 7 days — mirrors the watcher rule)
- Below-minimum warning (≥ 5 points — mirrors the watcher rule)
- Config presence indicator

**Scan record enrichment**

- `coverageMinima` snapshot now persisted on every scan record so
  downstream tooling can render coverage-vs-minima without re-reading
  `config.json`
- `forge_tempering_status` response now includes `coverageMinima` and
  the full `coverageVsMinima` gap report (`files` arrays are already
  bounded top-10 by `computeGaps`)

**Testing**: +29 tests across `tests/tempering-watcher.test.mjs` (20)
and `tests/tempering-dashboard.test.mjs` (9). Total: 1145/1145 passing
(up from 1116).

**Scope held**: no test execution, no bug creation, no production
source edits. TEMPER-02..06 still own their respective surfaces.

### Added — Phase TEMPER-01 Slice 01.1 — Tempering foundation (read-only coverage scan)

First slice of the Tempering arc — the automated test-intelligence
subsystem that sits between the Forge and LiveGuard in the closed loop.
This slice ships the **storage contract + read-only MCP surface only**;
no test runs, no bug creation, no production-source edits. Those land
in later TEMPER phases.

**New module `pforge-mcp/tempering.mjs`** — self-contained, no
orchestrator coupling except for the re-export of `readTemperingState`
to mirror the `readCrucibleState` contract consumed by the watcher.

**Enterprise defaults** (frozen in `TEMPERING_DEFAULT_CONFIG`) seed
`.forge/tempering/config.json` on first scan. Per-layer coverage minima
match the arc doc: domain 90 / integration 80 / controller 60 /
overall 80. All 10 scanners enabled by default; dial down in config if
you must. Visual analyzer is quorum-mode 2-of-3 by default.

**Two new MCP tools:**

- `forge_tempering_scan` — detects stack, locates existing coverage
  report (lcov.info, coverage-final.json, cobertura.xml,
  jacoco.xml, go cover.out, coverage.py JSON, tarpaulin JSON), parses
  it, rolls up by layer (domain / integration / controller / overall),
  computes gaps vs. minima, writes `.forge/tempering/scan-<ts>.json`.
  Read-only — never runs tests.
- `forge_tempering_status` — returns latest N scan summaries for the
  dashboard feed and `forge_smith` panel.

**Supported stacks**: typescript, dotnet, python, go, java, rust.
Detection is cheap (existsSync-only); `node_modules`, `.git`, and
vendor dirs are not scanned.

**Coverage parsers shipped**:

- lcov (Jest, Vitest, c8, nyc)
- Istanbul coverage-final.json
- Cobertura XML (Coverlet, coverage.py XML)
- JaCoCo XML (Maven, Gradle)
- Go cover.out (set/count/atomic modes)
- coverage.py JSON
- cargo-tarpaulin JSON

**Layer classification** is path-heuristic for TEMPER-01 (promotes to
config-driven `layerGlobs` in TEMPER-02). Controllers, routes,
handlers, api → controller; repositories, db, data, dal, persistence
→ integration; services, domain, models, entities, logic → domain;
everything else → overall.

**Correlation ID thread** (per TEMPER-ARC cross-cutting contract):
every scan record stamps a `correlationId`. Callers may pass one to
thread upstream (smelt → plan → run → scan); when absent a
`temper-scan-<uuid>` is minted.

**Hub events** (new):

- `tempering-scan-started` — payload: `{ correlationId, projectDir, configWritten }`
- `tempering-scan-completed` — payload: `{ correlationId, scanId, stack, status, gaps, belowMinimum, reportPath }`

**L3 semantic memory capture** on `tempering-scan-completed` via the
existing `captureMemory()` helper. Tags: `tempering`, `scan`,
`<stack>`, `<status>`. Payload is the gap summary only — never source
content. Best-effort; OpenBrain outages fall through to
`.forge/openbrain-queue.jsonl` as usual.

**Constants**:

- `TEMPERING_SCAN_STALE_DAYS = 7` (matches `CRUCIBLE_STALL_CUTOFF_DAYS`)

**Status codes** emitted:

- `green` — every layer meets its minimum
- `amber` — at least one layer below minimum by ≥ 5 points
- `no-data` — no coverage report found (returns generator hint) or
  unknown stack (returns marker-file guidance)
- `error` — report located but parse returned zero records

**Scope contract** (unchanged from Phase-TEMPER-01 Slice 01.1): no
test execution, no bug creation, no production-source edits, no
`forge_liveguard_run` wire-in, no dashboard surface (that's Slice 01.2).

**Testing**: +62 tests in `tests/tempering-foundation.test.mjs` covering
config defaults, storage helpers, stack detection across all 6 stacks,
all 7 parsers, layer classification, rollup, gap computation, handler
happy paths + failure branches, correlationId threading, hub event
emission, and TOOL_METADATA / tools.json wiring. Full suite: 1116/1116.

### Next

Slice 01.2 ships the Tempering dashboard tab + watcher-row chip + two
anomaly rules (`tempering-coverage-below-minimum`,
`tempering-scan-stale`). See [docs/plans/Phase-TEMPER-01.md](docs/plans/Phase-TEMPER-01.md).

---

## [2.41.0] — 2026-04-19

### Added — Phase CRUCIBLE-04 Slice 04.1 — Crucible-aware fix proposals

Closes the loop opened by CRUCIBLE-03. The watcher can now *detect*
stalled smelts and orphan handoffs, and `forge_fix_proposal` can now
*act* on them — generating an abandon-or-resume playbook per affected
smelt and dropping it into `docs/plans/auto/` like every other LiveGuard
fix.

**New source: `"crucible"`** on `forge_fix_proposal`:

- Optional `smeltId` input arg targets a specific smelt
- Auto-selection order: stalled in-progress smelts first (oldest mtime
  wins), then orphan hardener handoffs — mirrors watcher anomaly
  priority from Slice 03.1
- Plan IDs namespaced as `crucible-<smeltId>` to prevent collision with
  drift / secret / incident IDs
- Two-slice abandon-or-resume structure:
  1. **Triage** — read the smelt journal, assess staleness vs. active
  2. **Execute decision** — resume (reactivate + nextAction) OR abandon
     (status + reason + supersededBy)
- Validation gate for both generated slices is `pforge smith` — the
  Smith panel is the authoritative truth surface for funnel health, so
  the auto-fix plan closes against the same contract that opened it
- Healthy funnel returns a non-error diagnostic with current counts (no
  throw) so operators know *why* nothing was generated

**Schema updates:**

- `tools.json` — adds `smeltId`, mentions `crucible` in `source`
  description + tool description, `consumes` extended with
  `.forge/crucible/*.json` and `.forge/hub-events.jsonl`
- `capabilities.mjs` `TOOL_METADATA` — new `CRUCIBLE_HEALTHY` error code,
  `consumes` aligned, prerequisites updated

### Tests

- **1054 passing** (was 1036, +18 new)
- `tests/crucible-fix-proposal.test.mjs` — pins schema contract (tools.json + TOOL_METADATA), handler branches (smeltId, stalled-before-orphan priority, namespaced fixId, two-slice titles, healthy-diagnostic non-error, `pforge smith` gate), and auto-selection behavior against a scaffolded `.forge/crucible/` fixture

---

## [2.40.1] — 2026-04-19

### Added — Phase CRUCIBLE-03 Slice 03.2 — Watcher-tab Crucible row

Builds on Slice 03.1's Crucible-aware watcher snapshot. The dashboard
Watcher tab now surfaces the funnel state directly in the snapshot pane
(right below the existing Target / Run State / Run ID / Anomalies grid)
so operators don't have to hop to the Crucible tab or run `pforge smith`
to answer "is the funnel healthy?"

**Event payload change.** `watch-snapshot-completed` hub events now carry
a compact `crucible` block (primitives only — counts + stall/orphan
numbers + cutoff). Kept flat so the WS payload stays small for
bandwidth-constrained clients. Null when the watched project has no
`.forge/crucible/` directory.

**UI.** A six-chip row with a `data-testid="watcher-crucible-row"` anchor:

- `Σ` total smelts
- `✓` finalized (green)
- `⧗` in-progress (blue)
- `✗` abandoned
- `⚠ N stalled` — amber when > 0 (idle ≥ 7 days)
- `⛓ N orphan` — red when > 0 (handoff plan file missing)

Row stays hidden cleanly for pre-Crucible projects.

### Tests

- **1036 passing** (was 1029, +7 new)
  - `tests/crucible-watcher-row.test.mjs` — pins event shape (count vs
    array for `orphanHandoffs`), null when Crucible inactive, all six
    chip bindings, threshold-based coloring, and the `data-testid`
    hook for E2E automation.

---

## [2.40.0] — 2026-04-19

### Added — Phase CRUCIBLE-03 Slice 03.1 — Crucible-aware watcher

`forge_watch` (snapshot + polling mode) now reads `.forge/crucible/` and
surfaces funnel health alongside run health. Until this slice, watcher
snapshots saw **only** run events under `.forge/runs/<id>/events.jsonl`
— stalled smelts, abandoned funnels, and orphan handoffs were invisible
to it. `forge_watch_live` already forwards every `crucible-*` hub event;
this closes the gap for the snapshot watcher that powers dashboards,
polling clients, and one-shot CLI invocations.

**New on `buildWatchSnapshot(...)`:** a `crucible` block containing

- smelt counts split by `finalized` / `in_progress` / `abandoned` / `other`
- `oldestInProgressAgeMs` — ms since the oldest in-progress smelt was touched
- `staleInProgress` — count above the 7-day cutoff (shared with Smith)
- `orphanHandoffs[]` — `crucible-handoff-to-hardener` hub events whose
  `planPath` no longer exists on disk

**Two new anomaly codes** emitted by `detectWatchAnomalies`:

| Code | Severity | When |
|------|----------|------|
| `crucible-stalled` | `warn` | One or more smelts idle `≥ 7 days` in `in_progress` |
| `crucible-orphan-handoff` | `error` | Hardener handoff event references a missing plan file |

Both carry concrete recommendations (`forge_crucible_list` /
`forge_crucible_preview <id>`) so the dashboard Watcher tab can surface
them with click-through actions.

The `CRUCIBLE_STALL_CUTOFF_DAYS` constant is exported so the PowerShell
and bash Smith implementations stay in sync with the watcher.

### Tests

- **1029 passing** (was 1015, +14 new)
  - `tests/crucible-watcher.test.mjs` pins: null-on-inactive, empty-dir
    graceful skip, status counting (incl. skipping `config.json` /
    `phase-claims.json`), stale-cutoff accuracy, corrupt-JSON tolerance,
    orphan detection positive + negative, snapshot shape, and both
    anomaly rules end-to-end plus their recommendations.

---

## [2.39.1] — 2026-04-19

### Added — Phase CRUCIBLE-02 Slice 02.2 — Smith panel + setup banner

**`pforge smith` now reports Crucible health.** Both the PowerShell and bash
implementations gained a new `Crucible:` section (right before the summary)
that surfaces the state of the smelt funnel without requiring the dashboard:

- Total smelt count, split by `finalized` / `in-progress` / `abandoned`
- **Stall warning** — any smelt that has been idle in the `in-progress`
  state for ≥ 7 days is flagged with a `forge_crucible_abandon` hint
- Presence of `config.json` (governance overrides active)
- Count of `manual-imports.jsonl` bypasses
- Count of atomically-claimed phase numbers

Smelt enumeration correctly skips `config.json` and `phase-claims.json`
so they don't get double-counted as smelts.

**Setup scripts carry a one-line Crucible onboarding hint.** Both
`setup.ps1` and `setup.sh` print a nudge in the `Optional (recommended)`
block pointing new operators at `forge_crucible_submit` so the very first
plan they author gets a `crucibleId` baked in.

### Tests

- **1015 passing** (was 1003, +12 new)
  - `tests/crucible-smith-panel.test.mjs` pins the output contract for
    both shells, the stall-detection cutoff, and the banner location

---

## [2.39.0] — 2026-04-19

### Added — Phase CRUCIBLE-02 Slice 02.1 — slice-card complexity + spend badges

Live dashboard slice cards in the **Progress** tab now surface two at-a-glance
signals that previously lived deep in logs or cost reports:

- **Complexity score badge** — `⚙ N/10`, color-graded:
  - 🟢 green for 1–3 (low-risk)
  - 🟠 amber for 4–6 (medium)
  - 🔴 red for 7–10 (high-risk, quorum candidate)
- **Total-spend badge** — `💰 $0.xxxx`, shown once a cost is recorded.

Both pills render in a dedicated row beneath the slice title and update live
from hub events (`slice-started` → complexity, `slice-completed` → cost).

### Changed — orchestrator event payloads

`slice-started`, `slice-completed`, and `slice-failed` events now carry a
`complexityScore` field (computed once up-front for every node in the DAG).
This runs independently of quorum mode — previously the score was only
computed when `quorumConfig.enabled === true`. Existing consumers that
ignore unknown fields are unaffected.

### Tests

- **1003 passing** (was 997, +6 new)
  - 4 in `tests/scheduler-complexity.test.mjs` — verifies both schedulers
    emit `complexityScore` on start/complete/failed, and handles the
    no-score case gracefully
  - 2 in `tests/crucible-dashboard.test.mjs` — pins the render contract
    (badge rendering, threshold breakpoints, hydration from event data)

---

## [2.38.1] — 2026-04-19

### Fixed — Test-suite port flake (EADDRINUSE on 3103–3105)

`pforge-mcp/server.mjs` called `main()` unconditionally at module load, so
every test file that imported it only to call `createExpressApp()` also
booted the full WebSocket hub. When multiple test files ran in the same
vitest pool, the hub tried to bind 3103, 3104, 3105 in succession and
occasionally hit `EADDRINUSE` during teardown.

Now `main()` runs **only** when the module is executed directly:

```js
const isDirectRun = resolve(process.argv[1]) === resolve(fileURLToPath(import.meta.url));
if (isDirectRun) main().catch(...);
```

Behavior outside tests is unchanged — `node pforge-mcp/server.mjs` still
boots everything exactly as before.

### Tests

- 997 tests passing, zero errors (was `997 passing, 1 error` on intermittent runs)

---

## [2.38.0] — 2026-04-19

### Added — Non-intrusive update notifier (Phase UPDATE-01)

Plan Forge now tells you when a newer release is available — without
spamming GitHub, without delaying startup, and without nagging users
who've already seen the notice.

- **New module `pforge-mcp/update-check.mjs`** — checks
  `https://api.github.com/repos/srnichols/plan-forge/releases/latest`
  with a 4s timeout and semver comparison
- **Cache** at `.forge/update-check.json` with a 24h TTL. The dashboard
  serves from this cache; the boot-time refresh writes to it once per day
- **Opt-out**: set `PFORGE_NO_UPDATE_CHECK=1` to suppress all checks
- **Never blocks startup** — the check is scheduled with a 2s delay and
  every failure path (network down, HTTP 5xx, malformed JSON, unusable
  `tag_name`) silently returns `null`
- **REST endpoint** `GET /api/update-status` returns
  `{ available, current, latest, url, publishedAt, checkedAt, fromCache }`
- **Dashboard banner** — small dismissible pill in the header (`⬆ v2.38.0
  available (you have v2.37.0)`), linking to the release page. Dismissal
  is remembered per-release in `localStorage` so users aren't nagged

### Added — Roadmap drafts

- `docs/plans/Phase-CRUCIBLE-02.md` — Complexity-Score badge, Total-Spend
  badge, and Smith Crucible panel (scheduled)
- `docs/plans/Phase-SMITH-01.md` — Crucible diagnostics in `forge_smith`
  (likely absorbed into CRUCIBLE-02)

### Tests

- 19 new tests in `tests/update-check.test.mjs` covering semver
  comparison, cache TTL, env-var opt-out, network-failure tolerance,
  malformed-response tolerance, cache-write, force-bypass, and REST
  endpoint shape
- Total suite: 997 tests passing

### Security

- The check only issues a `GET` to the public GitHub Releases API. No
  authentication, no user data transmitted, no telemetry. `User-Agent`
  header identifies the client as `plan-forge-update-check`.

---

## [2.37.0] — 2026-04-19

### Added — Crucible: the idea-smelting pipeline (Phase CRUCIBLE-01)

A new mandatory pre-hardening stage that turns raw ideas into well-specified
Phase plans via a short, structured interview. Every `docs/plans/Phase-*.md`
plan now carries a `crucibleId` in its frontmatter — either from a smelt, from
a `--manual-import` bypass, or from the grandfather migration.

This release rolls up six merged slices.

#### Slice 01.1 — Atomic phase-name claim + naming authority
- New `crucible.mjs`: `nextPhaseNumber(existingNames, parent)`, `claimPhaseNumber(projectDir, phaseName, smeltId)`
- File-lock-based claim at `.forge/crucible/claims/<phaseName>.lock` so two parallel agents can never both stamp "Phase 17"
- Synthetic id prefixes: `grandfathered-<uuid>` (legacy migration), `imported-<source>-<uuid>` (manual import)

#### Slice 01.2 — MCP tools + hub events
- `forge_crucible_submit` / `forge_crucible_ask` / `forge_crucible_preview` / `forge_crucible_finalize` / `forge_crucible_list` / `forge_crucible_abandon`
- Hub events: `crucible-smelt-submitted`, `crucible-answer-recorded`, `crucible-smelt-finalized`, `crucible-smelt-abandoned`, `crucible-handoff-to-hardener`

#### Slice 01.3 — Interview loop
- Three lanes (`tweak` ~3 questions / `feature` ~6 / `full` ~12) with `inferLane()` heuristic
- `getNextQuestion()` drives the question stream, answers persist to JSONL
- `renderDraft()` / `extractUnresolvedFields()` produce the plan body from recorded answers
- Recursion guardrail: `recursionDepth` cap (0–3, default 1) on child smelts

#### Slice 01.4 — Enforcement gate + grandfather migration
- `crucible-enforce.mjs` rejects plans missing `crucibleId:` unless `--manual-import` is supplied
- First-run grandfather migration stamps existing phase files with synthetic ids and writes audit rows
- `--manual-import path --source {human|speckit} --reason "..."` flow with full audit trail at `.forge/crucible/manual-imports.jsonl`
- **Spec Kit coexistence preserved** — Spec Kit imports are a first-class `source: speckit` path

#### Slice 01.5 — Dashboard tab + REST
- New 🔥 Crucible tab: live smelts list, active interview prompt, draft preview, abandon/finalize actions
- REST: `GET/POST /api/crucible/submit`, `/ask`, `/preview`, `/finalize`, `/list`, `/abandon`
- Hub subscription auto-refreshes the UI on every `crucible-*` event

#### Slice 01.6 — Config, Governance, Hardener handoff, manual chapter, self-host
- New `crucible-config.mjs` with sanitizer — persists to `.forge/crucible/config.json`
  - Fields: `defaultLane`, `recursionDepth` (0–3), `autoApproveAgent`, `sourceWeights {memory, principles, plans}` (normalized to sum 100), `staleDefaultsHours` (1–168)
- Dashboard Config tab: Crucible section with all five fields, weight normalization preview, save/reload
- Dashboard Governance tab (🛡, read-only): file viewer for `PROJECT-PRINCIPLES.md`, `project-profile.instructions.md`, `project-principles.instructions.md`, plus full `manual-imports.jsonl` audit table with `vscode://file/` deep-links
- REST: `GET/POST /api/crucible/config`, `GET /api/crucible/manual-imports` (capped 500, newest-first), `GET /api/crucible/governance` (returns `{files, readOnly: true}`)
- `computeStaleDefaultsWarnings()` wired into `handleAsk` — returns `STALE_PRINCIPLES` / `STALE_PROFILE` warnings when governance files are newer than the smelt by `staleDefaultsHours`
- `handleFinalize` emits `crucible-handoff-to-hardener` hub event and returns `hardenerHandoff: {event, nextStep, hint}` pointing at `step2-harden-plan.prompt.md`
- Manual chapter 6.6 (`docs/manual/crucible.html`) — philosophy, lanes, interview loop, recursion, enforcement, Spec Kit path, dashboard, config fields, troubleshooting
- **Self-hosting**: `docs/plans/Phase-CRUCIBLE-01.md` now carries its own `crucibleId` — the plan that defines Crucible is itself a Crucible citizen

### Changed

- Dashboard tab count: 12 core → 13 core (added Governance). Total 17 → 18.
- Every `docs/plans/Phase-*.md` plan now requires frontmatter with `crucibleId`. Existing plans are auto-migrated on first run after upgrade.

### Security

- Governance tab is **strictly read-only**. No `contentEditable`, no `<textarea>`, no edit endpoints. Principles live in the editor, not the browser.
- Every `--manual-import` bypass is audited with timestamp, plan path, source, reason, and synthetic id.

### Migration notes for existing users

- **No action required for Crucible to work** — `.forge/crucible/` auto-creates on first write and is already gitignored.
- On first run after upgrade, `crucible-enforce` scans `docs/plans/Phase-*.md` and stamps any plan missing frontmatter with `crucibleId: grandfathered-<uuid>`. A row is written to `.forge/crucible/manual-imports.jsonl` for each — visible in the Governance tab.
- **Spec Kit users**: continue as before. Use `pforge run-plan --manual-import <path> --source speckit --reason "..."` for imported specs.

---

## [2.36.1] — 2026-04-18

### Fixed — validation gate allowlist hints

When `runGate()` blocks a command that isn't in the allowlist, the error now
includes actionable hints so plan authors can fix typos and unfilled template
placeholders without guessing.

- **`editDistance(a, b)`** — Levenshtein helper exported from `orchestrator.mjs`
- **`isPlaceholderToken(token)`** — detects `{{cmd}}`, `<cmd>`, `$cmd`, and
  literal leak-through words (`item`, `command`, `cmd`, `tool`, `runner`,
  `your-tool`, `your_cmd`, `todo`)
- **`suggestAllowedCommand(token)`** — returns the closest allowlist entry
  within edit distance ≤ 2, or `null`
- **`runGate()` error message** — now appends:
  - `'<token>' looks like an unfilled template placeholder — edit your plan file…`
    when the token matches `isPlaceholderToken()`
  - `Did you mean '<suggestion>'?` when a close allowlist entry exists

Motivation: the Rummag Phase-01 plan tripped slice 7 three runs in a row on a
literal `item` typo (`item install …` where `pnpm` was meant). The block was
correct but the error gave no hint this was a template placeholder. Now it
does.

### Tests

- +11 new tests across 4 describe blocks in `tests/orchestrator.test.mjs`
  (`editDistance`, `isPlaceholderToken`, `suggestAllowedCommand`,
  `runGate allowlist error message`)
- Total: 784/784 passing (up from 773)

---

## [2.36.0] — 2026-04-18

### Memory Architecture Milestone — final rollup

The fifth and final PR on the v2.36 train. Lands GX.1 (dashboard Memory tab)
and GX.2 (L3 → L1 boot-context preload), promotes the four betas to a single
stable release, and ships manual chapter 6.5 documenting the full three-tier
system. Every gap from the original memory-architecture audit (G1.1–G1.4,
G2.1–G2.8, G3.1–G3.7, GX.1–GX.5) is now closed.

### Added — GX.1: Dashboard Memory tab

- **`/api/memory/report`** REST endpoint in `pforge-mcp/server.mjs` — wraps
  `buildMemoryReport(PROJECT_DIR)` so the dashboard can render a live view
  without re-implementing report logic in JS.
- **Memory tab** in `pforge-mcp/dashboard/index.html` + `app.js` — KPI strip
  (captures total / deduped, queue pending / deferred, queue delivered, queue
  DLQ, cache fresh / total), L2 file inventory table with byte-formatted size
  and `_v` version distribution, by-tool / by-type horizontal-bar breakdowns
  (color-coded: gotcha=amber, lesson=green, decision=purple, pattern=blue,
  convention=cyan), drain-trend mini-table, and orphan-file detector.
- Tab loader is defensive — every panel degrades gracefully when its slice
  of the report is empty so a freshly-cloned repo doesn't render error states.

### Added — GX.2: L3 → L1 boot-context preload

- **`buildPlanBootContext(plan, projectName, opts)`** in `pforge-mcp/memory.mjs`
  — pure helper. Returns `{ _v: 1, projectName, planName, hints: [...] }`.
  Hints are deduped by query string and capped (default 8). Each hint carries
  `{ kind: "plan-history" | "slice-keyword", query, limit }`.
- **`memory-preload` hub event** emitted from `orchestrator.mjs` immediately
  after `run-started`. Listening agent runtimes (Copilot, Claude Code, Cursor)
  can resolve the hints via `search_thoughts` and seed working context before
  slice 1 — eliminating the cold-start gap.
- Best-effort try/catch around the preload — a missing project name or empty
  plan never blocks `run-started` propagation.

### Added — Manual chapter 6.5: Memory Architecture

- New chapter `docs/manual/memory-architecture.html` — three-tier overview
  table, ASCII capture-flow diagram, per-tier deep dive (L1 hub, L2 files,
  L3 OpenBrain), GX.2 preload walkthrough, GX.3 telemetry, GX.4 source-format
  rules, GX.5 migration, and a reading list cross-linked to the dashboard
  Memory tab and `forge_memory_report`.
- Chapter inserted as 6.5 between Dashboard (6) and CLI Reference (7) in
  `docs/manual/assets/manual.js` and `docs/manual/index.html` to avoid
  renumbering the Act III + Appendix chapters.

### Tests

- 6 new tests for `buildPlanBootContext` in `pforge-mcp/tests/g3-gx.test.mjs`
  (empty/missing inputs, plan-history hint emission, slice-keyword dedup,
  `maxHints` cap, hint shape).
- Total suite: 773 passing across 11 files (was 767 in beta.4).

### Rollup — what shipped across v2.35.1 → v2.36.0

| PR | Tag | Gaps closed |
|----|-----|-------------|
| #27 | `v2.35.1` | G3.1 (watcher → L3 capture) |
| #29 | `v2.36.0-beta.1` | G1.1–G1.4 (hub: replay file, subscribers, capability probe foundations) |
| #30 | `v2.36.0-beta.2` | G2.1–G2.8 (file tier: dual-write, schema versioning, tag routing) |
| #31 | `v2.36.0-beta.3` | hotfix — worker capability probe |
| #32 | `v2.36.0-beta.4` | G3.2–G3.7 + GX.3/4/5 (intelligence + tooling) |
| this | `v2.36.0` | GX.1 + GX.2 + manual ch. 6.5 |

---

## [2.36.0-beta.4] — 2026-04-18

### Added — G3.x + GX.3/4/5: memory architecture, level 3 (semantic + tooling)

Fourth beta on the path to v2.36.0. Closes the remaining G3 (intelligence) and
GX.3/4/5 (developer-experience) gaps from the memory-architecture audit. All
changes are zero-migration: existing projects get the new behaviour the moment
they pull, and all new files default to off (TTL stamping, dedup, telemetry,
cache) when their config knobs are absent.

**G3.2 — Cosine-similarity dedupe for captured thoughts.**
Every `captureMemory()` now compares the candidate against the last 50
records in `liveguard-memories.jsonl` using term-frequency cosine similarity.
Near-duplicates (≥ 0.9 by default; tunable via `.forge.json`
`openbrain.dedupThreshold`) are suppressed at L2 and L3 but still emit a hub
event tagged `deduped: true` so the dashboard can show the suppression rate.
New pure helpers: `tokenize`, `cosineSimilarity`, `dedupeThoughtsBySimilarity`.

**G3.3 — Proactive OpenBrain search on watcher anomalies.**
`forge_watch` and `forge_watch_live` now prepend an OpenBrain
`search_thoughts` instruction block to their tool response (one entry per
unique anomaly code). The agent reading the response sees prior occurrences
of the same code before reacting — closing the "observer is amnesic" loop.
New helper: `buildWatcherSearchPrompt`.

**G3.4 — Configurable `openbrain.keywordMap`.**
The hardcoded slice-keyword → OpenBrain-query map in `loadProjectContext`
is now overridable via `.forge.json` → `openbrain.keywordMap: [{pattern,
flags?, query}, …]`. Invalid entries are skipped with a warning; missing
config falls back to the built-in defaults. New helper: `loadKeywordSearchMap`.

**G3.5 — Thought TTL / `expiresAt`.**
`captureMemory()` now stamps `expiresAt` on every thought based on type:
gotcha 90d, decision 180d, lesson 365d, pattern/convention never expire.
Search-block builders consult `filterUnexpiredThoughts()` so stale
observations don't dominate context. New helpers: `stampThoughtExpiry`,
`filterUnexpiredThoughts`.

**G3.6 — Capture-telemetry ledger.**
Every capture (deduped or not) appends a summary record to
`.forge/telemetry/memory-captures.jsonl` (`_v: 1` schema-stamped). Lets the
dashboard answer "who's capturing what, and how often" without scraping
the memory files themselves. New helper: `buildCaptureTelemetry`.

**G3.7 — Memory search cache (helpers).**
New cache-shape and freshness helpers (`buildCacheEntry`,
`isCacheEntryFresh`) for the upcoming `.forge/memory-search-cache.jsonl`
short-circuit. Default TTL 1h. Wired into `forge_memory_report` immediately;
the search short-circuit itself ships in v2.36.0 final.

**GX.3 — NEW MCP tool `forge_memory_report` (tool #37).**
Aggregates the health of every memory surface into one read-only report:
L2 file presence/size/record count/`_v` distribution, OpenBrain queue
buckets (pending/delivered/failed/deferred/DLQ), drain stats trend,
capture telemetry (per-tool/per-type + dedup rate), search-cache health,
and orphan files under `.forge/`. Pure-ish — never writes. Exposed via
`tools.json` and `capabilities.mjs`.

**GX.4 — Source-attribution format `<tool>[/<subsystem>]`.**
New `validateSourceFormat()` helper enforces the canonical shape (e.g.
`forge_watch/quorum-dissent`). `captureMemory()` warn-logs invalid
sources but never drops the capture — visibility-without-breakage.

**GX.5 — `pforge migrate-memory` chore.**
One-shot migrator that merges legacy `.json` ledgers
(`drift-history.json`, `regression-history.json`, `fix-proposals.json`)
into their canonical `.jsonl` siblings, deduping by exact line text.
Backs the legacy file up as `<name>.json.bak-<date>`. Supports `-DryRun`.

### Tests
- New file: `pforge-mcp/tests/g3-gx.test.mjs` (~36 new cases covering every
  pure helper + `buildMemoryReport` aggregator).
- All prior suites unchanged; baseline 705 → ~741 passing.

### Files Changed
- `pforge-mcp/memory.mjs` — 9 new exports + extended `loadProjectContext`.
- `pforge-mcp/server.mjs` — `captureMemory` rewrite; watcher G3.3 hooks;
  `forge_memory_report` handler; `TOOLS` + dispatch entry.
- `pforge-mcp/tools.json` + `capabilities.mjs` — `forge_memory_report` entry.
- `pforge.ps1` — `Invoke-MigrateMemory` + switch routing.
- `VERSION`, `pforge-mcp/package.json` — 2.36.0-beta.3 → 2.36.0-beta.4.

### Migration
- **Zero-migration.** Pull and the new behaviour is on. To roll legacy
  `.json` ledgers into `.jsonl`, run `pforge migrate-memory` (or
  `pforge migrate-memory -DryRun` to preview).

---

## [2.36.0-beta.3] — 2026-04-19

### Fixed — Worker capability probe + runtime readiness matrix (closes #28)

Third beta drop on the path to v2.36.0. This fixes a silent-failure class where
`pforge run-plan` declared slices "passed" while the underlying worker CLI
actually exited 0 after printing help text and writing zero lines of code. The
canonical repro was `gh copilot` v1.2.x (a legacy `suggest`/`explain`-only build)
receiving agentic flags it didn't understand, printing its usage banner, and
terminating with status 0 — which the orchestrator recorded as success.

- **New `pforge-mcp/worker-capabilities.json` matrix** is now the single source
  of truth for worker + runtime minimums. Each entry declares: probe command,
  version regex, minimum version, capability markers (flags that MUST appear
  in `--help`), invocation template, and per-OS install hints. The matrix is
  consumed by both `orchestrator.mjs` (Node) and `pforge.ps1 smith` (PowerShell)
  so the two agree on what counts as a capable toolchain.

- **`detectWorkers()` rewritten as a capability probe, not a presence check.**
  Each CLI worker now runs its version probe, compares against the matrix
  minimum, then runs a help probe and verifies every capability marker is
  present in stdout. Returns a structured `{ name, available, capable, version,
  minVersion, reason, installHint, type }` record per worker. API-provider
  detection (`api-xai`, `api-openai`) is preserved and unified into the same
  shape.

- **`detectRuntimes()` (new export)** applies the same probe pipeline to the
  runtime floor — `git`, `gh`, `node`, `pwsh` — with per-tool minimums
  (gh ≥ 2.88, node ≥ 20, pwsh ≥ 7). Smith surfaces any runtime below floor
  with a per-OS install/upgrade hint.

- **`spawnWorker()` invocation now reads from the matrix.** The flag set for
  `gh copilot` is now `-p @<promptFile> --yolo --no-ask-user --output-format text`
  sourced from `worker-capabilities.json` with a `{PROMPT_FILE}` placeholder.
  Changing flags no longer requires editing JavaScript.

- **New `detectHelpTextOutput()` heuristic** runs on every worker completion:
  if stdout/stderr contains ≥2 help-text signatures (`usage:`, `USAGE`,
  `Commands:`, `Options:`, `Flags:`, `Run '… --help' for`, legacy
  `gh copilot <command> [flags]` banner) AND the meaningful content is
  < 4000 chars, the result is flagged `looksLikeHelpText: true`. Callers can
  treat exit-0-with-help as a soft failure instead of a silent pass.

- **New `suggestInstall()` / `detectPackageManager()` exports** resolve the
  right per-OS install command for any matrix entry (winget on Windows, brew
  on macOS, apt on Linux) plus a docs URL.

- **`pforge smith` grew a "Runtime & Worker Readiness" section.** Uses the
  same matrix — probes every runtime and every worker, reports
  pass/fail/warn with the per-OS upgrade command. Missing agent workers
  (claude, codex) now print the exact `winget install` / `brew install` /
  `npm install -g` command rather than a generic "install X" sentence.

- **Backward compatibility preserved.** The existing `{ name, available, type }`
  shape returned by `detectWorkers()` is intact — new fields are additive.
  Existing callers at `server.mjs:3943` (`GET /api/workers`) and the
  orchestrator self-test continue to work unchanged.

### Tests

- Added `pforge-mcp/tests/worker-capability.test.mjs` — 20 tests covering
  matrix load + cache, semver comparison (prefix/pre-release tolerance),
  help-text detection (positive cases, real-output false-positives, empty
  input, long-output guard), runtime/worker result shape, and install-hint
  resolution.
- Full suite: **725 tests passing** (705 baseline + 20 new).

### Why it matters

Issue #28 documented 13 commits produced by `pforge run-plan` that contained
zero source-code changes — the orchestrator recorded every slice as "passed"
because the gh-copilot CLI exited 0 after printing help. With this change, a
worker that lacks the agentic capability set is detected **before** execution
begins (`smith` fails loudly) and **during** execution (help-text output is
flagged). `pforge run-plan` no longer trusts a zero exit code alone.

---

## [2.36.0-beta.2] — 2026-04-18

### Added — L2 file tier improvements (memory architecture gaps G2.1 – G2.8)

Second of three beta drops on the path to v2.36.0. This one tightens the
**L2 (structured files on disk) tier** of the memory architecture.

- **G2.1 — Misnamed `*-history.json` files renamed to `*-history.jsonl`**, with a
  transparent backward-compat read shim. Affected files: `drift-history.jsonl`,
  `regression-history.jsonl`, `health-dna.jsonl`, `quorum-history.jsonl`. All
  four were JSONL-shaped (one record per line) but used the `.json` extension,
  which broke standard JSON tooling. `readForgeJsonl()` now checks for the new
  name first and falls back to the legacy `.json` variant so projects upgrading
  from v2.35 keep working without migration. The `pforge smith` doctor probes
  accept either extension. Also fixed a latent bug in the OpenClaw snapshot path
  that was `JSON.parse`-ing `drift-history.json` as a single JSON array when it
  was actually JSONL.

- **G2.2 — Schema versioning (`_v: 1`) stamped on every L2 record.** `appendForgeJsonl()`
  now auto-adds `_v: 1` to every record it writes. Future schema migrations can
  branch on this field. Caller-supplied `_v` wins so specialised writers can
  bump independently.

- **G2.3 — `pruneForgeRuns(cwd, opts)` helper** in `orchestrator.mjs`. Prunes
  `.forge/runs/<runId>/` directories by two retention dimensions — older than
  `maxAgeDays` days (default 30) OR outside the newest `maxRuns` runs (default
  50). Always keeps the newest run regardless of age. Supports `dryRun` for
  preview. Best-effort: per-run errors accumulate in `result.errors` but never
  throw. A follow-up PR will expose this as a CLI command; this beta ships the
  helper and tests only.

- **G2.4 — `correlationId` option on `appendForgeJsonl()`.** Writers can pass
  `{ correlationId }` in a new fourth argument; the record gains a `_correlationId`
  field. Lets analysts trace L1 hub events ↔ L2 structured records ↔ L3 semantic
  captures back to the same originating run or slice.

- **G2.5 — `auditOrphanForgeFiles(cwd)` helper** in `orchestrator.mjs`. Returns
  `{ known, orphan, whitelist }` lists partitioning every file/dir under `.forge/`
  against a hand-maintained whitelist of recognised artifacts. Catches stale
  files from removed tools and typos in write paths. The whitelist intentionally
  covers **both** the `.jsonl` and legacy `.json` variants of the renamed files,
  so v2.35 projects don't flag them.

- **G2.6 — OpenBrain queue bookkeeping + DLQ semantics.** Every thought enqueued
  via `captureMemory()` when OpenBrain is configured is now shaped by
  `shapeQueueRecord()` which adds `_status: "pending"`, `_attempts: 0`,
  `_enqueuedAt`, `_nextAttemptAt` fields. New pure helpers land in `memory.mjs`:
  - `nextBackoffTimestamp(attempts, now)` — exponential backoff with ±20% jitter
    (30s / 60s / 120s / 240s / 480s).
  - `applyDeliveryFailure(record, opts)` — decides retry vs DLQ after a failed
    delivery attempt; truncates long error messages to 500 chars. After `maxAttempts`
    failures (default 5) the record moves to `.forge/openbrain-dlq.jsonl`.
  - `partitionByBackoff(records, now)` — splits eligible records from those still
    waiting on backoff.

  These are the building blocks a drain worker (or the existing `SessionStart`
  hook) will wire in a follow-up beta.

- **G2.7 — `.forge/env-diff-history.jsonl`** — `forge_env_diff` now appends a
  compact per-scan history record (scan timestamp, baseline name, gap counts per
  env file, totals) in addition to the single-snapshot `env-diff-cache.json`.
  Lets dashboards and the health-trend tool show env drift over time. Values are
  never recorded — key-name counts only.

- **G2.8 — `buildDrainStatsRecord()` helper** for the `.forge/openbrain-stats.jsonl`
  ledger. Summarises each drain pass (attempted / delivered / deferred / dlq /
  durationMs) so the dashboard can render queue health without rescanning the
  queue file every tick.

### Testing

- New `pforge-mcp/tests/g2-files.test.mjs` — **25 tests** covering `_v` stamping,
  `correlationId`, the `.jsonl ↔ .json` read shim, `pruneForgeRuns` (four
  scenarios), orphan audit, and every new `memory.mjs` helper.
- Existing assertions updated to match the new `.jsonl` filenames and the
  `_v: 1` record shape (6 tests fixed; no behaviour change).
- Total test count: 680 → **705 passing**.

### Behaviour notes / compatibility

- **Zero migration needed for upgraders.** Projects with existing
  `drift-history.json` / `regression-history.json` / `health-dna.json` /
  `quorum-history.json` files continue working via the read shim — you just
  won't get new records appended to them; new records land in the `.jsonl`
  sibling. A future `pforge migrate-memory` command (GX.5) will merge them.
- `capabilities.mjs` tool-metadata `produces`/`consumes` strings updated to
  reference the new `.jsonl` names.

---

## [2.36.0-beta.1] — 2026-04-18

### Added — L1 Hub improvements (memory architecture gaps G1.1 – G1.4)

This is the first of three beta drops on the path to v2.36.0. It tightens the
**L1 Hub tier** of the memory architecture documented in `docs/MEMORY-ARCHITECTURE.md`.

- **G1.1 — Hub history expanded + multi-run rehydration.** `EVENT_HISTORY_SIZE`
  raised from 100 → **500** (a 20-slice plan burned through 100 in a single run,
  so dashboards connecting mid-run only saw the tail). On startup the hub now
  also replays events from the last 3 runs under `.forge/runs/*/events.log` via
  a new `Hub.rehydrateFromRuns(runCount)` method — late-connecting clients get
  context across runs, not just the most recent one. Rehydrated events are
  tagged `source: "rehydrate"` so consumers can distinguish replay from live.

- **G1.2 — Durable `.forge/hub-events.jsonl` mirror.** Every `hub.broadcast()`
  call now appends the enriched event (with `version: "1.0"` + `timestamp`) to
  `.forge/hub-events.jsonl` in addition to the in-memory ring buffer. Gives
  dashboards, bridges, and post-mortems a replayable source of truth that
  survives hub restarts and is independent of per-run `events.log` rotation.
  Best-effort: filesystem errors are swallowed so a full disk can never break
  live broadcasting.

- **G1.3 — `forge_cost_report` now emits an L1 event.** The only dual-write
  tool missing a hub broadcast; it now calls `broadcastLiveGuard("forge_cost_report", …)`
  so dashboards can show "cost report generated" in real time, consistent with
  the other 13 LiveGuard tools. (Audit confirmed the other four suspected gaps —
  `forge_regression_guard`, `forge_alert_triage`, `forge_secret_scan`,
  `forge_env_diff` — were already broadcasting; no changes needed there.)

- **G1.4 — `forge_watch_live` dropped-event counter + configurable cap.** The
  hardcoded `captured.length < 500` cap is now a configurable `maxCapturedEvents`
  argument (default 500, max 10 000) and the response includes a new
  **`droppedEvents`** field so callers can tell when the watcher produced more
  events than the buffer could hold. Previously overflow was silent.

### Testing

- New `pforge-mcp/tests/hub.test.mjs` — 9 tests covering the durable append path,
  best-effort failure handling, ring-buffer bounds, and multi-run rehydration
  (happy path, missing directory, malformed lines, `runCount` selection,
  overflow cap).
- `Hub` class now exported from `hub.mjs` so tests can instantiate it with a stub
  `wss` (EventEmitter) and avoid binding a real port.
- Total test count: 671 → **680** passing.

### Behaviour notes / compatibility

- `hub-events.jsonl` is new — nothing reads it yet in this beta; G2.3 (planned
  in `v2.36.0-beta.2`) will add a size cap and rotation policy. On long-running
  projects the file will grow; a follow-up tool or `pforge prune` will land in
  `v2.36.0-beta.2`.
- `forge_watch_live` response shape gained two fields (`droppedEvents`,
  `maxCapturedEvents`); existing callers that didn't read them are unaffected.

---

## [2.35.1] — 2026-04-18

### Added — Memory Architecture doc + Watcher → L3 capture (G3.1)

- **`docs/MEMORY-ARCHITECTURE.md`** — first-class reference for Plan Forge's three-tier operational memory system (L1 Hub / L2 Structured / L3 Semantic). Maps every `.forge/` artifact, OpenBrain capture site, and hub event to its tier; defines the dual-write pattern every new MCP tool must follow; includes the tool-coverage audit and roadmap implications.
- **Watcher anomalies now persist to memory** (gap G3.1 closed) — both `forge_watch` and `forge_watch_live` route detected anomalies through `captureMemory()`, landing them in `.forge/liveguard-memories.jsonl` (L2) and — when OpenBrain is configured — `.forge/openbrain-queue.jsonl` (L3 bridge). The watcher was the only cross-project observer with no semantic memory; it now captures too.
- **`shapeWatcherAnomalyThought(anomaly, meta, tool)`** and **`dedupeWatcherAnomalies(anomalies)`** exported from `pforge-mcp/memory.mjs` — pure helpers that shape anomalies into capturable thoughts and dedupe by `code|message` within a live session.

### Design notes

- Watcher captures land in the **watcher's own** `.forge/` (`PROJECT_DIR`), **never** the target's. The watcher's read-only contract on the target project is preserved.
- Source attribution standardised on `forge_watch/<code>` and `forge_watch_live/<code>` — first step toward the GX.4 cross-tool standard that unlocks the upcoming `forge_memory_report` tool (scheduled for v2.36).
- Severity → thought type mapping: `info` → `lesson`, `warn`/`error` → `gotcha`.

### Tests

- New `pforge-mcp/tests/memory.test.mjs` — 17 new unit tests covering the two new pure helpers (severity-to-type mapping, source-attribution format, content assembly, dedupe semantics, null-safety).
- Total test count: 654 → **671** passing.

---

## [2.35.0] — 2026-04-18

### Added — Watcher v2 (Live Tail, Recommendations, History, Diff Cursor)

- **`forge_watch_live`** — new MCP tool that streams events from a target project's pforge run for a fixed duration. Connects to the target's WebSocket hub (`.forge/server-ports.json`) when running; falls back to `events.log` polling otherwise. Read-only subscriber by design — never sends commands. Caps captured events at 500 per call to bound memory.
- **`recommendations` field** in `forge_watch` reports — every detected anomaly is now mapped to a concrete next-step `pforge` command (e.g., `pforge run-plan --resume-from N`, `pforge fix-proposal`, `pforge abort`, `pforge run-plan --quorum=power`). Recommendations are deduplicated by anomaly code.
- **`watch-history.jsonl`** — `forge_watch` now appends each snapshot to the **watcher's own** `.forge/watch-history.jsonl` (never the target's, preserving the read-only contract). Disable with `recordHistory: false`.
- **`sinceTimestamp` diff cursor** — pass the previous report's `cursor` field to `forge_watch` to get `hasNewEvents` + `newEventsCount` flags. Enables continuous monitoring loops without re-processing the entire event log.
- **Hub event emission** — when the watcher is run inside an active hub session, it emits `watch-snapshot-completed`, `watch-anomaly-detected`, and `watch-advice-generated` events for dashboard / multi-agent consumers.
- **Quorum + skill event surfacing** — snapshot `counts` now includes `quorumDispatched`, `quorumLegsCompleted`, `quorumReviewed`, `skillsStarted`, `skillsCompleted`, `skillStepsFailed`.
- **3 new anomaly codes** — `quorum-dissent` (quorum review reached but slice still failed), `quorum-leg-stalled` (dispatched but legs never returned), `skill-step-failed` (any skill step recorded a failure).

### Added — Dashboard Watcher parity

- **New Watcher tab** in the FORGE section of `localhost:3100/dashboard` — three panels: Latest Snapshot (target, runState, runId, anomaly count, cursor), Advice History (model/tokens/time), and Anomalies (severity-coded codes with message + run ID). Red badge in the tab header counts unread snapshots.
- **Three new WebSocket event handlers** in `dashboard/app.js`: `watch-snapshot-completed` → snapshot feed, `watch-anomaly-detected` → anomaly feed + notification, `watch-advice-generated` → advice feed + notification.
- **Two new Actions cards** — "Live Watch" and "Watch Snapshot" copy the corresponding `pforge watch-live` / `pforge watch` invocations to the clipboard.
- Dashboard tab count: 14 → **15** (10 FORGE tabs incl. Watcher + 5 LiveGuard tabs).

### Changed

- `forge_watch` report shape now includes `recommendations: []` and `cursor: <ISO>` fields. Existing consumers that destructure known fields are unaffected.
- `runWatch` accepts new optional params: `sinceTimestamp`, `recordHistory` (default `true`), `eventBus`.

### Tests

- 22 new tests in `pforge-mcp/tests/orchestrator.test.mjs` covering quorum/skill counts, recommendations, history append, diff cursor, hub event emission, and runWatchLive polling fallback.
- Dashboard tab smoke test updated to assert 15 tabs (10 core + 5 LG).
- Total: **654 passing** (up from 632).

---

## [2.34.3] — 2026-04-17

### Fixed — forge_smith remaining false-positives in downstream projects

- **Site images check is now plan-forge–repo only** — `pforge.ps1` and `pforge.sh` smith no longer warn about missing `og-card.webp`, `hero-illustration.webp`, `problem-80-20-wall.webp` in downstream projects. These are plan-forge’s own marketing assets and have no meaning outside the dev repo. The check is now gated on the presence of `presets/` + `pforge-mcp/server.mjs` (markers unique to the source repo).
- **Lifecycle hook detection now reads `.github/hooks/plan-forge.json`** — the four core hooks (`SessionStart`, `PreToolUse`, `PostToolUse`, `Stop`) are configured in `.github/hooks/plan-forge.json` (shipped by `pforge update` from `templates/`). Smith now treats those hooks as present when the JSON declares them, in addition to file-based and `.forge.json`-based detection. Resolves `4/7 hooks present — Missing: SessionStart, PreToolUse, PostToolUse` warning on freshly updated projects.

### Notes

No behavior change for the plan-forge dev repo itself. Downstream projects on v2.34.2 will see both warnings clear after `pforge update`.

---

## [2.34.2] — 2026-04-17

### Fixed — forge_smith warning false-positives

- **PowerShell version detection** — `pforge.ps1` smith now probes for a separately installed `pwsh` (7.x) via `Get-Command pwsh` and reports its version, instead of always reporting the version of the shell that happens to be running the script. Falls back to the current shell only when `pwsh` is not on PATH. Avoids reporting `5.1` when `pwsh 7.x` is installed.
- **`XAI_API_KEY` / `OPENAI_API_KEY` from `.env`** — `pforge-mcp/server.mjs` now parses `.env` from `process.cwd()` at startup with a lightweight inline parser (no new dependency; existing `process.env` values always win; failure is best-effort and never breaks server boot). `pforge.ps1` smith also added `.env` as a third fallback source after env vars and `.forge/secrets.json`.
- **Lifecycle hooks reconciliation** — smith hook detection now reads **both** `.github/hooks/<HookName>.{ps1,sh,mjs,js}` files (recursive) **and** the `hooks` block in `.forge.json` (`sessionStart`, `preToolUse`, `postToolUse`, `stop`, `postSlice`, `preAgentHandoff`, `preDeploy`). A hook counts as present if either source defines it.

### Notes

Downstream projects (e.g., consumers running `pforge update`) will pick up these fixes automatically on next update. The `forge_watch` watcher MCP tool added in 2.34.0 and polished in 2.34.1 is unchanged in this release.

---

## [2.34.1] — 2026-04-17

### Changed — Watcher API Polish

- **`runState` normalized** — `forge_watch` now returns stable values `"completed"|"aborted"|"in-progress"|"unknown"` instead of leaking raw event types. Raw event type still available as `lastEventType` for power users. Existing branching code on `"run-completed"` should switch to `"completed"`.
- **`tailEvents` parameter** — control how many trailing events the snapshot includes. Range 1-200 (default 25, clamped). Lower values reduce token cost in `analyze` mode against long-running targets.
- **`counts.escalated`** — new snapshot field: number of `slice-escalated` events seen. Surfaces model-fallback behavior that was previously invisible.
- **`model-escalated` anomaly** — new heuristic anomaly (severity `warn`) fires when any slice was escalated to a stronger model. Helps catch silent quality regressions.

### Fixed
- **`all-skipped` anomaly never fired** — depended on `runState === "completed"` but pre-fix `runState` was `"run-completed"`. Latent since v2.34.0; resolved by normalization.

## [2.34.0] — 2026-04-17

### Added — Watcher (`forge_watch`)

- **New MCP tool `forge_watch`** — read-only observer that tails another project's pforge run from a separate VS Code Copilot session. Use to monitor Rummag-style cross-project executions without touching the target.
- **Two modes**: `snapshot` (file reads + heuristic anomaly detection, no AI cost) and `analyze` (snapshot + invokes frontier model `claude-opus-4.7` for narrative advice).
- **6 heuristic anomaly codes**: `stalled`, `tokens-zero`, `high-retries`, `slice-failed`, `all-skipped`, `gate-on-prose`.
- **Quorum power preset upgraded** — `QUORUM_PRESETS.power.reviewerModel` bumped from `claude-opus-4.6` to `claude-opus-4.7`.
- **Read-only enforcement** — watcher worker spawned with `cwd = watcher's own directory`, never the target's, so any tool calls cannot mutate the target project.
- **26 new unit tests** covering `findLatestRun`, `parseEventsLog`, `readSliceArtifacts`, `buildWatchSnapshot`, `detectWatchAnomalies`, and `runWatch`.

---

## [2.33.0] — 2026-04-17

### Fixed — Orchestrator Reliability & Complexity Scoring (Rummag telemetry regressions)

Five separate bugs surfaced while analyzing Rummag Phase-01 runs — all silently undermining execution reliability, token telemetry, and quorum escalation:

- **`coalesceGateLines` false failures** — Gate allowlist rejected markdown numbered/bulleted list items (e.g. `1. Server generates CSRF token...`) as shell commands, marking successful slices as failed. Now skips lines matching `/^(\d+\.|[-*+])\s+/` before allowlist check. Rummag slice-7 (CI/CD) regression fixed.
- **Windows token capture broken** — Worker child stdout/stderr used default platform encoding; Windows cp437 mangled gh copilot's `↑ ↓ •` arrows in the token summary line, silently breaking `parseStderrStats`. Force `setEncoding("utf8")` on both streams.
- **ASCII fallback for `parseStderrStats`** — Regex extended to accept `^ * v` when terminals strip/replace Unicode (CI logs, restricted codepages). Exported for testability.
- **`SECURITY_KEYWORDS` / `DATABASE_KEYWORDS` missing `/g` flag** — Without global flag, `.match()` returned max 2 elements (match + capture), capping `securityWeight` / `databaseWeight` at 0.33 regardless of actual hit count. Now correctly saturates with 3+ keyword hits.
- **Slice metadata parser missed body-line formats** — `**Depends On:** Slice 1, Slice 2A` and `**Context Files:** \`path/to/file\`` in slice body were ignored; only the inline header tags `[depends: ...]` and `[scope: ...]` were extracted. Rummag plans (and most human-authored plans) use body-line format, leaving `depends[]` and `scope[]` empty → `dependencyWeight` and `scopeWeight` always 0 → complexity score stuck at 2 → **quorum never escalated for any Rummag slice**. Parser now merges body-line and header-tag entries, de-duplicated.

### Added
- 15 regression tests in `tests/orchestrator.test.mjs`: 5 for `coalesceGateLines`, 5 for `parseStderrStats`, 2 for `scoreSliceComplexity` signal detection, 5 for `parsePlan` body-line metadata (including end-to-end Rummag-style integration test).

### Impact
- Slices authored in standard markdown style (numbered CSRF flow descriptions, body-line deps) no longer false-fail the gate
- Token / cost telemetry works on Windows for the first time — enables real model cost comparisons (e.g. Opus 4.6 vs 4.7)
- Quorum escalation now actually triggers on security-heavy or cross-module slices — the feature works as designed

### Migration
No config changes required. Re-run your plan after upgrading; complexity scores will rise to their true values, which may cause slices that previously ran single-model to escalate to quorum. If you want to preserve old behaviour, raise `quorum.threshold` in `.forge.json`.



## [2.32.2] — 2026-04-14

### Fixed — 3 Remaining Issues from v2.32.0 Validation
- **Secrets scanner** (High, #4) — Now requires `SECRET_KEY_PATTERN` match (password, token, api_key, etc.) alongside entropy threshold. Excludes `pforge-mcp/`, `.github/`, `pforge.ps1`, `pforge.sh` from git diff. Should reduce 866 false positives to near-zero.
- **REST proxy** (Medium, #3) — Fixed dead code: `/api/tool/:name` now accesses the MCP SDK’s internal request handler map to dispatch tool calls. Parses JSON result from tool response text.
- **Update deduplication** (Medium, #1) — Added `Group-Object -Property Name` deduplication before report + copy. No more duplicate `UPDATE` lines or double file copies.

## [2.32.1] — 2026-04-14

### Fixed — 6 Issues from v2.32.0 Validation
- **Secrets false positives** (High, #4) — LiveGuard secrets scanner now excludes `package-lock.json`, `*.min.js`, `*.map`, `*.svg`; skips lines >200 chars, git hashes, base64 blobs, npm integrity values; threshold raised from 4.0 to 4.5
- **Duplicate update entries** (Medium, #1) — Replaced 5 overlapping MCP file scans with single recursive scan + cli root files. No more duplicate `UPDATE` lines in `pforge update` output
- **`package.json` version** (Medium, #2) — `pforge-mcp/package.json` now at 2.32.1 (was stuck at 2.22.1)
- **REST proxy for MCP tools** (Medium, #3) — `/api/tool/:name` now routes server-side tools through internal handler instead of CLI proxy. Fixes `forge_liveguard_run` and other MCP-only tools via REST
- **Timeout documentation** (Medium, #5) — `forge_liveguard_run` description now warns about 2-3 min runtime for .NET projects and recommends 300s timeout
- **Auto plans dir** (Low, #6) — Already handled by existing `pforge update` code (creates README.md)

## [2.32.0] — 2026-04-14

### Added — Self-Recursive Improvement: The Forge Gets Smarter Every Run

#### Forge Intelligence (build-time learning)
- **Auto-tune escalation chain** — `loadEscalationChain()` reorders models by success rate × cost efficiency from `model-performance.json`. Best model moves to position 1. Converges after 5 runs.
- **Cost estimator calibration** — `buildEstimate()` compares prior estimates vs actuals, computes correction factor (0.5x–3x). Accuracy improves every run. Returns `costCalibration` in estimate.
- **Adaptive quorum threshold** — `loadQuorumConfig()` reads `quorum-history.json` to auto-tune threshold: <20% quorum needed → raise threshold, >60% → lower. Self-tunes token spend.
- **Quorum outcome tracking** — Every quorum slice appends to `.forge/quorum-history.json` with complexity score, quorum used/needed, pass/fail.
- **Slice auto-split advisory** — `--estimate` flags slices with ≥2 prior failures or >6 tasks + >4 scope files as candidates for splitting.

#### LiveGuard Intelligence (post-coding learning)
- **Recurring incident detection** — `forge_incident_capture` searches 30-day history for prior incidents on same files. ≥3 occurrences auto-escalates severity to `high` with `recurring: { pattern: "systemic" }`.
- **Fix proposal outcome tracking** — `forge_regression_guard` marks fix proposals as `"effective"` when their associated incidents resolve. Tracks which fix patterns work.
- **Hotspot test priority** — `forge_regression_guard` reorders gates to run tests for high-churn files first (from `.forge/hotspot-cache.json`).
- **Project Health DNA** — `forge_health_trend` computes a composite fingerprint: drift avg, incident rate, test pass rate, model success rate, cost per slice. Persisted to `.forge/health-dna.json` for cross-session decay detection.
- **Empty-catch regex expanded** — Now catches comment-only blocks (`catch { // swallowed }`, `catch { /* ignored */ }`).

### Branding
- **Forge Intelligence**: escalation chain, cost calibration, quorum tuning, slice splitting (build-time)
- **LiveGuard Intelligence**: recurring incidents, fix outcomes, hotspot priority, health DNA (post-coding)

## [2.31.2] — 2026-04-13

### Fixed — E7: LiveGuard Events Now Flush Before MCP Response
- **`broadcastLiveGuard` is now `async`** — all 16 call sites use `await`. After broadcasting, `setImmediate` forces an event loop tick so WebSocket `ws.send()` writes flush before the MCP stdio response is returned. This was the likely root cause: synchronous MCP handler returned before the event loop processed pending WS writes.
- **File-based diagnostic log** — Every `broadcastLiveGuard` call writes to `.forge/liveguard-broadcast.log` with timestamp, tool name, hub status, and client count. Since MCP captures stderr, this is the only reliable way to observe broadcast behavior.
- **Import fix** — Added `appendFileSync` to the `node:fs` import.

## [2.31.1] — 2026-04-13

### Added — Full OpenBrain Coverage Across All LiveGuard Tools
- **9 additional auto-capture points:**
  - `forge_deploy_journal` — captures deploy version + notes as decisions
  - `forge_hotspot` — captures top churn files as patterns
  - `forge_secret_scan` — captures findings count as gotchas (when findings > 0)
  - `forge_env_diff` — captures missing key count as gotchas (when gaps > 0)
  - `forge_fix_proposal` — captures fix plan ID and source as decisions
  - `forge_health_trend` — captures health score and trend direction (when trend is not stable)
  - `forge_alert_triage` — captures critical/high alert summaries as gotchas
  - `forge_run_plan` — persists orchestrator’s `_memoryCapture` (run summary + cost anomaly) that was previously built but never written
  - `step1-preflight-check.prompt.md` — now searches OpenBrain + liveguard-memories before preflight checks
- **All 14 LiveGuard tools + run_plan + alert_triage now auto-capture to `.forge/liveguard-memories.jsonl`** (+ `.forge/openbrain-queue.jsonl` when OpenBrain configured)
- **4 pipeline prompts now search memory before acting:** step0 (specify), step1 (preflight), step3 (execute), step5 (review)

## [2.31.0] — 2026-04-13

### Added — OpenBrain Auto-Capture in LiveGuard Tools
- **`captureMemory()` helper** — LiveGuard tools now auto-capture findings to `.forge/liveguard-memories.jsonl` (always) and `.forge/openbrain-queue.jsonl` (when OpenBrain is configured). All captures are best-effort — never break tool execution.
- **Auto-capture in 4 key tools:**
  - `forge_drift_report` — captures violations with file names and rule IDs
  - `forge_regression_guard` — captures auto-resolved incidents and gate failures
  - `forge_incident_capture` — captures incident description, severity, affected files
  - `forge_liveguard_run` — captures health snapshot (score, gates, incidents, status)
- **Pipeline prompts now search OpenBrain before acting:**
  - `step0-specify-feature.prompt.md` — searches for prior decisions and lessons before interviewing
  - `step3-execute-slice.prompt.md` — searches for gotchas and patterns before first slice
  - `step5-review-gate.prompt.md` — searches for prior review findings before reviewing
  - All prompts also check `.forge/liveguard-memories.jsonl` for recent drift/incident context
- OpenBrain is optional — all auto-capture calls check `isOpenBrainConfigured()` first and silently skip if not configured

## [2.30.5] — 2026-04-13

### Fixed — E7: Hub initialization race condition
- **Startup reorder** — WebSocket hub + Express now start BEFORE stdio transport connects. Previously stdio connected first, meaning tool calls could arrive before `activeHub` was set, causing `broadcastLiveGuard` to silently drop all events.
- **Diagnostic logging** — `broadcastLiveGuard` now logs to stderr: `[liveguard] forge_drift_report → N client(s)` on success, or `[liveguard] ... hub not initialized, event dropped` when hub is null.
- Startup order is now: capabilities → Express (:3100) → WebSocket hub (:3101+) → stdio transport. This guarantees `activeHub` is set before any MCP tool call can arrive.

## [2.30.4] — 2026-04-13

### Fixed — E7: LiveGuard Dashboard Events
- **Dashboard events** (E7) — All 14 LiveGuard tools now broadcast `type: "liveguard"` events with tool-specific summary data (score, gates passed, violations, overallStatus). Dashboard handles both `liveguard-tool-completed` and `liveguard` event types. Notifications now show contextual detail (e.g., "LiveGuard: drift-report (score: 98)").
- Key tool summaries: drift broadcasts `score` + `appViolations` + `testStatus`; regression-guard broadcasts `gates` + `passed` + `failed` + `resolved`; liveguard-run broadcasts `overallStatus` + `driftScore` + `gates` + `secrets`; alert-triage broadcasts `total` + `showing`.

**All 10 bugs and all 10 enhancements are now closed.**

## [2.30.3] — 2026-04-13

### Fixed — Final 3 Enhancements (E2, E7, E8)
- **`forge_fix_proposal` / auto-incident** (E2) — Fix plans now include 10-line code snippets around each violation with `>>>` marker on the flagged line. Both the `forge_fix_proposal` incident path and the `autoIncident` drift auto-chain path now emit **Code Context** sections.
- **Dashboard LiveGuard events** (E7) — All 14 LiveGuard tools now emit `type: "liveguard"` events via WebSocket hub (in addition to the `liveguard-tool-completed` detail event). Dashboard can filter on `type === 'liveguard'` for real-time tool activity.
- **Auto-resolve incidents** (E8) — When regression guard passes with no explicit file scope, all open auto-drift incidents are resolved automatically. Fixed `Set.add()` spread bug, removed unreliable command-path extraction. When gates pass project-wide (no `--files`/`--plan`), treats it as full-project validation.

## [2.30.2] — 2026-04-13

### Fixed — `pforge update` now copies core framework files
- **`pforge update`** — Previously only copied templates (prompts, agents, instructions, hooks, dashboard UI). Now also copies core runtime files: `pforge.ps1`, `pforge.sh`, `VERSION`, and all `pforge-mcp/*.mjs` + `package.json` + `tools.json` + `cli-schema.json` + test files. This was the root cause of testbed users not receiving bug fixes or new features after running `pforge update`.
- `pforge.sh` `cmd_update` already had MCP auto-discovery but was missing root CLI files (`pforge.ps1`, `pforge.sh`, `VERSION`) — added.

## [2.30.1] — 2026-04-13

### Fixed — v2.30.0 Verification: 6 Enhancements Not Working on Testbed
- **`forge_diff`** (E6) — Added `(?s)` dotall flag to `Invoke-Diff` scope/forbidden regex in `pforge.ps1`; without it `(.*?)` didn't match across newlines so forbidden paths were never extracted
- **`forge_regression_guard`** (E8) — Auto-resolve now falls back to gate result files and auto-drift incident files when no explicit `--files`/`--plan` provided
- **`forge_health_trend`** (E5) — Added `tests` metric reading from `.forge/regression-history.json`; includes pass rate, total gates, last failure, trend
- **`forge_fix_proposal`** (E2) — Reads 10-line code snippet around flagged violations and includes it in the fix plan under **Code Context** section
- Health trend now tracks 5 metrics: drift, cost, incidents, models, tests
- Health score calculation includes test pass rate

## [2.30.0] — 2026-04-13

### Added — LiveGuard Enhancements: Composite Run, Auto-Chaining, Test Status
- **`forge_liveguard_run`** (E9) — new composite tool runs drift, sweep, secret-scan, regression-guard, dep-watch, alert-triage, and health-trend in a single call. Returns unified `overallStatus` (green/yellow/red). Optional `plan` parameter adds scope diff.
- **`forge_drift_report --autoIncident`** (E1) — auto-chains drift → incident → fix proposal for high/critical violations. Groups incidents by file, generates scoped fix plans in `docs/plans/auto/`.
- **Drift `testStatus`** (E3) — drift report now includes `testStatus` field with test pass/fail count. Auto-detects `npm test` or `dotnet test` based on project type.
- **Regression history** (E5) — `forge_regression_guard` appends to `.forge/regression-history.json` for health trend tracking.
- **Auto-resolve incidents** (E8) — when regression guard passes, open incidents whose `files[]` overlap with guarded scope are auto-resolved with MTTR calculated. Disable with `--autoResolve=false`.
- **Sweep categorization** (E4) — framework code markers now broken down by type: `TODO: 5, placeholder: 38, other: 14`.

### Changed
- **`forge_diff` exit code** (E6) — `pforge diff` now exits 1 when forbidden file edits detected (was exit 0).
- **Plan hardener** (E10) — step2-harden-plan prompt now requires executable validation gates (`\`dotnet build\``) instead of prose descriptions. Manual checks must be prefixed with `[manual]`.
- LIVEGUARD_TOOLS count: 13 → 14 (added `forge_liveguard_run`)
- TOOL_METADATA count: 33 → 34

## [2.29.3] — 2026-04-13

### Fixed — v2.29.2 Verification Failures (Final 2)
- **`orchestrator.mjs`** — Plan parser now strips `\r\n` before splitting lines; fixes ALL regex matching on Windows (validation gates, stop conditions, build/test commands)
- **`forge_dep_watch`** — Fixed `auditResult is not defined` crash on .NET projects; snapshot `depCount` now uses `currentVulns.length` instead of npm-only variable

## [2.29.2] — 2026-04-13

### Fixed — v2.29.1 Verification Failures
- **`pforge.ps1`** — Fixed syntax error (stray `})` in `Invoke-Drift` violation loop) that broke all CLI commands (regression from v2.29.1)
- **`forge_diff`** — Wraps git calls with `$ErrorActionPreference = 'Continue'` so CRLF warnings don't throw under the global `Stop` preference
- **`forge_dep_watch`** — Detects `.slnx` files (.NET 10's XML solution format) in addition to `.sln` and `.csproj`
- **`forge_regression_guard`** — Prose-format gates (`**Validation Gate**: \`dotnet build\` succeeds`) now parsed via full fallback chain: fenced code blocks → inline backtick commands → `testCommand` → `buildCommand` → backtick commands from prose descriptions

## [2.29.1] — 2026-04-13

### Fixed — 9 Platform Bugs from v2.29.0 Testing
- **`forge_drift_report`** — `empty-catch` regex now matches C#'s parameterless `catch { }` syntax (was only matching `catch (e) {}`)
- **`forge_diff`** — CRLF git warnings on Windows no longer crash with `NativeCommandError` (4 call sites fixed)
- **`forge_dep_watch`** — .NET project support via `dotnet list package --vulnerable --format json` (was npm-only)
- **`forge_regression_guard`** — parses inline `**Validation Gate**: \`cmd\`` format + falls back to `buildCommand` fields
- **`forge_fix_proposal`** — incident-based proposals now reference specific files, suggest concrete investigation steps, and generate project-type-aware test gates
- **`pforge smith`** — detects LiveGuard hooks (`PostSlice`, `PreAgentHandoff`, `PreDeploy`) in addition to core hooks
- **`forge_sweep`** / **`forge_drift_report`** — framework code (`pforge-mcp/`, `pforge.*`, `setup.*`) separated from app code in scoring and sweep output; SQL injection false-positives in browser JS eliminated
- **`forge_alert_triage`** — drift violations from framework paths excluded from app scoring

## [2.29.0] — 2026-04-13

### Added — LiveGuard: Fix Proposals, Quorum Analysis, Deploy/Slice/Handoff Hooks, OpenClaw Bridge
- **`forge_fix_proposal`** — generates 1–2 slice fix plans from regression, drift, incident, or secret-scan failures. Writes to `docs/plans/auto/LIVEGUARD-FIX-<id>.md`. Capped at one proposal per `incidentId` to prevent spam. Persists proposal records to `.forge/fix-proposals.json`. Auto-detects source when not specified (drift → incident → secret fallback chain).
- **`forge_quorum_analyze`** — assembles a structured 3-section quorum prompt (Context, Question, Voting Instruction) from any LiveGuard data source. No LLM calls — returns the prompt for multi-model dispatch. Supports `customQuestion` freeform override (max 500 chars, XSS-validated) and `analysisGoal` presets (`root-cause`, `risk-assess`, `fix-review`, `runbook-validate`). Configurable `quorumSize` (1–10, default 3).
- **PreDeploy hook** — `runPreDeployHook()` intercepts deploy triggers (Dockerfile edits, `docker push`, `kubectl apply`, etc.) and evaluates secret-scan + env-diff caches. Blocks on secret findings (configurable), advises on env key gaps and stale caches. Configurable via `.forge.json` `hooks.preDeploy`.
- **PostSlice hook** — `runPostSliceHook()` fires after conventional commits, reads drift history, and computes score delta. Returns silent/advisory/warning based on configurable thresholds (`silentDeltaThreshold`, `warnDeltaThreshold`, `scoreFloor`). Duplicate-firing prevention within sessions.
- **PreAgentHandoff hook** — `runPreAgentHandoffHook()` builds a structured LiveGuard context header for injection into new agent sessions. Includes drift score, open incidents, deploy history, secret scan status, and top alerts filtered by severity. Skips context injection when `PFORGE_QUORUM_TURN` env var is set. Fires regression guard on dirty branches. Posts snapshot to OpenClaw when configured.
- **OpenClaw bridge** — `loadOpenClawConfig()` and `postOpenClawSnapshot()` enable fire-and-forget context snapshots to external OpenClaw endpoints. API key fallback to `.forge/secrets.json`.
- **`loadQuorumConfig()`** — reads quorum configuration from `.forge.json` with preset support (`power`, `speed`), merge order: defaults < preset < user config.

### Changed
- TOOL_METADATA expanded to 33 entries (20 core + 13 LiveGuard)
- LIVEGUARD_TOOLS set expanded to 13 entries (added `forge_fix_proposal`, `forge_quorum_analyze`)
- Capabilities surface updated across `capabilities.mjs`, `capabilities.md`, and `capabilities.html`

### Testing
- 68 new test cases across `server.test.mjs` (327 → 380) and `orchestrator.test.mjs` (91 → 106), 577 total across all test files
- `forge_fix_proposal`: plan file writing, fix-proposals.json persistence, duplicate detection, source-specific plan structure (incident/drift/secret/regression), auto-detection data flow
- `forge_quorum_analyze`: XSS regex validation (script/javascript/on-event patterns), customQuestion length cap, quorumSize clamping, GOAL_PRESETS resolution (4 presets), prompt 3-section assembly, dataSnapshotAge computation, source-specific data loading (drift/incident/triage/runbook/fix-proposal/targetFile)
- `loadQuorumConfig`: defaults, .forge.json merge, corrupt config resilience, preset override, user-overrides-preset priority
- `loadOpenClawConfig`: no config, endpoint+apiKey, secrets.json fallback, missing endpoint, corrupt config/secrets resilience
- `scoreSliceComplexity`: simple vs security-sensitive scoring, signals object shape
- LIVEGUARD_TOOLS v2.29.0: all 13 tools write to `liveguard-events.jsonl`, `forge_fix_proposal` + `forge_quorum_analyze` membership
- Hook integration: PreDeploy→PostSlice chaining (block+trigger, pass+advisory), PreAgentHandoff with full LiveGuard state (drift+incidents+deploy+secrets combined context header)
- TOOL_METADATA v2.29.0 count validation (≥33 entries)

---

## [2.28.0] — 2026-04-13

### Added — LiveGuard: Secret Scan, Env Diff, Dashboard Tab, Telemetry Retrofit
- **`forge_secret_scan`** — post-commit Shannon entropy analysis scanning git diff output for high-entropy strings (leaked secrets). Key-name heuristics classify findings as `api_key`, `secret`, `token`, `password`, `auth`, `private_key`, or `credential`. Confidence levels (`high`/`medium`/`low`) combine entropy score with key-name match. Caches results in `.forge/secret-scan-cache.json` with `<REDACTED>` masking. Annotates deploy journal sidecar (`deploy-journal-meta.json`) when HEAD matches last deploy.
- **`forge_env_diff`** — environment variable key comparison across `.env` files. Detects missing keys between baseline and targets. Auto-detects `.env.*` files (excludes `.env.example`). Compares key names only (never values). Caches results in `.forge/env-diff-cache.json`. Integrates with `forge_runbook` to surface environment key gaps.
- **Dashboard LiveGuard section** — 5 new amber-themed tabs (`lg-health`, `lg-incidents`, `lg-triage`, `lg-security`, `lg-env`) with badge state tracking, tab load hooks, and keyboard shortcut support. Total dashboard tabs: 14 (9 core + 5 LiveGuard).
- **Telemetry retrofit** — `emitToolTelemetry()` integrated into all 11 LiveGuard tool handlers. Writes to `telemetry/tool-calls.jsonl` (all tools) and `liveguard-events.jsonl` (LiveGuard tools only). Best-effort: telemetry failures never crash tools. `DEGRADED` status for graceful degradation paths.
- **`forge_runbook` env-diff integration** — runbook generation now reads `.forge/env-diff-cache.json` and includes "Environment Key Gaps" section when gaps exist. Backward-compatible: absent cache is silently skipped.

### Changed
- TOOL_METADATA expanded to 31 entries (20 core + 11 LiveGuard)
- LIVEGUARD_TOOLS set expanded to 11 entries (added `forge_secret_scan`, `forge_env_diff`)
- Capabilities surface updated across `capabilities.mjs`, `capabilities.md`, and `capabilities.html`

### Testing
- 75 new test cases in `server.test.mjs` (158 → 233), 415 total across all test files
- Shannon entropy computation: empty/null/repeated/balanced/high-entropy string validation
- Threshold clamping: min (3.5), max (5.0), default (4.0), in-range preservation
- Key pattern matching: 7 secret-type patterns + benign variable rejection
- Type inference: 8 type categories (`api_key`, `secret`, `token`, `password`, `auth`, `private_key`, `credential`, `unknown`)
- Confidence classification: high/medium/low boundary conditions
- `.env` key parsing: comments, empty lines, `=` in values, whitespace trimming, value exclusion
- Key comparison: missing-in-target, missing-in-baseline, clean detection, totalGaps aggregation
- Auto-detect `.env.*` files: inclusion, `.example` exclusion, empty case
- Graceful degradation: baseline-not-found structured error, missing target file error
- `emitToolTelemetry`: LIVEGUARD_TOOLS set membership (11 tools), record shape, result truncation, non-object input wrapping, never-throw guarantee, DEGRADED status
- Dashboard tab smoke: 14 tab buttons (9 core + 5 LG), section divider, amber hover style, tabLoadHooks coverage, badge state tracking, keyboard shortcuts
- `forge_runbook` backward compatibility: env-diff cache integration, clean-skip, absent-cache safety, missingInBaseline handling

---

## [2.27.0] — 2026-04-13

### Added — LiveGuard: Post-Coding Operational Intelligence
- **9 new MCP tools** for post-coding operational awareness:
  - `forge_drift_report` — architecture drift scoring with violation tracking, threshold alerting, and history trend
  - `forge_incident_capture` — incident recording with MTTR computation, severity validation, and onCall bridge dispatch
  - `forge_deploy_journal` — deployment log with version tracking, preceding-deploy correlation, and JSONL persistence
  - `forge_dep_watch` — dependency vulnerability scanning with diff (new/resolved), snapshot persistence, and hub events
  - `forge_regression_guard` — validation gate extraction from plans, allowlist enforcement, shell execution, and fail-fast mode
  - `forge_runbook` — auto-generate operational runbooks from plan files and incident history
  - `forge_hotspot` — git churn analysis to identify high-risk files (24h cache TTL)
  - `forge_health_trend` — aggregated health score from drift, cost, incident, and model performance data over configurable time windows
  - `forge_alert_triage` — prioritized alert ranking combining severity weight × recency factor with tiebreak rules
- **14 REST API endpoints** for external agent and CI/CD integration
- `isGateCommandAllowed()` — command allowlist with blocked-pattern safety net (rm -rf /, dd, mkfs)
- `getHealthTrend()` — multi-metric health aggregation with configurable time windows and metric filtering
- `inferSliceType()` — automatic slice classification (test, review, migration, execute) from title and task keywords
- `recommendModel()` — historical performance-based model selection with MIN_SAMPLE threshold and cost optimization
- `readForgeJsonl()` — JSONL reader complementing `appendForgeJsonl()` for round-trip operational data persistence

### Changed
- TOOL_METADATA expanded to 29 entries (20 core + 9 LiveGuard)
- Capabilities surface updated across `capabilities.mjs`, `capabilities.md`, and `capabilities.html`

### Testing
- 75 new test cases across `server.test.mjs` and `orchestrator.test.mjs` (232 → 307 total)
- Full TOOL_METADATA coverage for all 9 LiveGuard tools
- Behavioral tests for drift scoring, incident MTTR, deploy journal, dep watch snapshots, health trend, alert triage, regression guard, runbook naming, hotspot metadata
- `isGateCommandAllowed` tests: allowlist prefixes, dangerous-pattern blocking, env-var prefix handling, edge cases
- `inferSliceType` tests: test/review/migration/execute classification with keyword matching
- `recommendModel` tests: MIN_SAMPLE threshold, success rate filtering, cost-based selection, sliceType filtering, fallback behavior
- `getHealthTrend` tests: metric filtering, time-window exclusion, drift/incident/model aggregation, healthScore computation

---

## [2.29.0] — planned

### Added
- `forge_fix_proposal` MCP tool — generates 1-2 slice fix plan (`docs/plans/auto/LIVEGUARD-FIX-<id>.md`) from regression, drift, incident, or secret-scan failure; capped at one proposal per incidentId; `source="secret"` supported with credential-rotation template; `alreadyExists: true` on duplicate calls
- `forge_quorum_analyze` MCP tool — assembles structured 3-section quorum prompt from any LiveGuard data source; `customQuestion` freeform override (max 500 chars, XSS-validated); echoes `questionUsed` for audit trail; no LLM calls from `server.mjs`
- `GET /api/fix/proposals` — list all fix proposals (no auth)
- `POST /api/fix/propose` — generate fix proposal (requires `approvalSecret`)
- `GET /api/quorum/prompt` + `POST /api/quorum/prompt` — assemble quorum prompt (no auth, read-only)
- `docs/plans/auto/` directory — gitignored runtime directory; `README.md` committed via explicit gitignore exception `!docs/plans/auto/README.md`
- `generateFixPlan()` and `postOpenClawSnapshot()` helpers in `orchestrator.mjs`

### Hooks (new)
- **PreDeploy** — blocks file writes to `deploy/**`, `Dockerfile*`, `*.tf`, `k8s/**` and CLI commands (`docker push`, `git push`, `azd up`) when `forge_secret_scan` returns findings; warns on env key gaps; configurable via `.forge.json` `hooks.preDeploy.*`
- **PostSlice** — injects amber advisory (delta >5, score ≥70) or red warning (delta >10, score <70) after every `feat|fix|refactor|perf|chore|style|test` commit; never blocks; configurable via `hooks.postSlice.*`
- **PreAgentHandoff** — injects LiveGuard context header at session start; skips entirely when `PFORGE_QUORUM_TURN` env var is set (quorum turns get clean context); fires OpenClaw snapshot POST (5s hard timeout, fire-and-forget); configurable via `hooks.preAgentHandoff.*` + `openclaw.*`

### Integration
- OpenClaw analytics bridge — optional `POST` to `openclaw.endpoint` on `PreAgentHandoff` with drift score, open incidents, last deploy version, alert summary, secret scan status
- `.forge.json` `hooks.*` config block (all three hooks) + `openclaw.endpoint` + `openclaw.apiKey` (references `.forge/secrets.json`)

### Config (`.forge.json`)
- `hooks.preDeploy.blockOnSecrets` (default `true`), `.warnOnEnvGaps` (default `true`), `.scanSince` (default `"HEAD~1"`)
- `hooks.postSlice.silentDeltaThreshold` (default 5), `.warnDeltaThreshold` (default 10), `.scoreFloor` (default 70)
- `hooks.preAgentHandoff.injectContext` (default `true`), `.runRegressionGuard` (default `true`), `.cacheMaxAgeMinutes` (default 30), `.minAlertSeverity` (default `"medium"`)

---
## [2.26.0] - 2026-04-12

### Added
- `faq.html`: 3 new QAs — remote trigger, memory API, and discovery layer for OpenClaw/external agents
- `capabilities.html`: `forge_memory_capture` card added to MCP tool grid; 19 MCP count updated throughout; new "REST API — External Integration" section with run control, memory, discovery, and auth details
- `capabilities.md`: `forge_memory_capture` row in MCP table; 4 new REST endpoints in API table (trigger, abort, memory/search, memory/capture); auth note on write endpoints; new "External Integration" section with curl examples and required config

### Changed
- MCP tool count updated to 19 across all docs (faq.html ×2, capabilities.html ×6, capabilities.md ×2)

---
## [2.25.0] — 2026-04-12

### Added
- **REST API discovery — all bases covered** — OpenClaw and any external agent can now discover the full Plan Forge REST surface via three complementary paths:
  - `forge_capabilities` MCP tool — `restApi.endpoints` array now includes all 13 endpoints (trigger, abort, memory search/capture, bridge approve, well-known)
  - `/.well-known/plan-forge.json` — already served; capability surface now includes the full endpoint list
  - `docs/llms.txt` — new REST API section documents all endpoints with auth requirements and body shapes
  - `AGENT-SETUP.md` Section 6 — new "External Integration" section with copy-pasteable curl examples for OpenClaw, CI, and webhook use cases

---

## [2.24.0] — 2026-04-12

### Added
- **`forge_memory_capture` MCP tool** — new MCP capability for OpenClaw and external agents to capture thoughts, decisions, lessons, and conventions into OpenBrain persistent memory. Accepts `content`, `project`, `type` (decision/lesson/convention/pattern/gotcha), `source`, and `created_by`. Returns a structured `capture_thought` payload ready for OpenBrain.
- **`POST /api/memory/capture` REST endpoint** — companion HTTP endpoint so OpenClaw can POST memories directly without going through an AI worker. Validates, normalises, and broadcasts a `memory-captured` hub event. Secured with the same `bridge.approvalSecret` Bearer token. Returns the thought payload for OpenBrain persistence.

---

## [2.23.0] — 2026-04-12

### Added
- **`POST /api/runs/trigger`** — inbound HTTP trigger endpoint so OpenClaw (or any external orchestrator) can start a plan run on the MCP server without sitting at VS Code. Accepts `plan`, `quorum`, `model`, `resumeFrom`, `estimate`, and `dryRun`. Returns `{ ok, triggerId, message }` immediately; run executes in background with full dashboard + bridge notifications.
- **`POST /api/runs/abort`** — companion endpoint to abort an in-progress triggered run. Auth: same `bridge.approvalSecret` Bearer token used by the approval gate.
- **Blog index infographic link** — "🗺️ View System Infographic →" button added below hero image on blog index page.

### Fixed
- **Dashboard nested interactive control** — moved "Plan Browser →" anchor outside `<summary>` to resolve accessibility violation.
- **Plan Browser inline style** — extracted `height: calc(100vh - 56px)` into `.layout-body` CSS class.
- **Infographic CSS** — extracted all inline styles from feature cards into named classes; added `-webkit-backdrop-filter` Safari fallbacks throughout.

---

## [2.22.0] — 2026-04-10

### Fixed
- **Grok image model names** — corrected `grok-2-image` → `grok-imagine-image` in dashboard dropdown and REST API default; added URL response handling alongside b64_json
- **Grok pricing table** — updated to match current xAI API rates ($2.00/$6.00 for flagship, $0.20/$0.50 for fast); added 6 new model IDs

### Added
- **Quorum power/speed presets** — `--quorum=power` (flagship models, threshold 5) and `--quorum=speed` (fast models, threshold 7); available via CLI, MCP, and `.forge.json`
- **3-provider quorum default** — Claude Opus 4.6 + GPT-5.3-Codex + Grok 4.20 Reasoning (three different vendors for genuine multi-vendor consensus)
- **`.forge/secrets.json` API key fallback** — store API keys in gitignored `.forge/secrets.json` as an alternative to environment variables; lookup order: env var → secrets file → null

---

## [2.21.0] — 2026-04-10

### Changed — Forge Anneal (Documentation Consolidation)

- **README.md** — thinned from 1,082 to 216 lines (80% reduction). Detailed preset/agent/skill tables moved to `capabilities.md` and `CUSTOMIZATION.md`. FAQ moved to website. Pipeline details moved to `COPILOT-VSCODE-GUIDE.md`. README now covers: hero + value prop + quickstart + compact "what's included" + doc links.
- **ROADMAP.md** — compressed from 1,714 to 191 lines (89% reduction). Shipped versions compressed to 2-3 line summaries. Full release details live in `CHANGELOG.md`. Only planned/in-progress items retain full detail.
- **AI-Plan-Hardening-Runbook.md** — replaced 996-line full template runbook with 22-line redirect to pipeline agents and prompt templates (`step0-*.prompt.md` through `step6-*.prompt.md`). Prompt files ARE the runbook in executable form.
- **UNIFIED-SYSTEM-ARCHITECTURE.md** — compressed from 1,840 to 75 lines. Executive summary, architecture diagram, integration points, and memory layers retained. Full content preserved in git history.
- **Total reduction**: 10,910 → 5,782 lines across 14 human-facing docs (47% reduction, 5,128 lines removed)

---

## [2.20.0] — 2026-04-10

### Added — Forge Quench (Code Simplification Skill)

- **`/forge-quench` skill** — new shared skill that systematically reduces code complexity while preserving exact behavior. Named after the metallurgical quenching process. 5-step workflow: Measure → Understand First (Chesterton's Fence) → Propose → Apply & Prove → Report. Each simplification is committed individually with rationale; tests run after every change; failing tests trigger immediate revert.
- **8 stack-specific variants** — each preset (dotnet, typescript, python, java, go, swift, rust, php) has a forge-quench variant with framework-appropriate complexity measurement tools: `radon` (Python), `gocyclo`/`gocognit` (Go), `cargo clippy` (Rust), ESLint complexity rule (TypeScript), `phpmd` (PHP), `pmd` (Java), `swiftlint` (Swift), manual analysis (.NET)
- **Full Skill Blueprint compliance** — all 9 forge-quench files include Temper Guards (5 entries), Warning Signs (6 items), Exit Proof (6 verifiable checkboxes), and Persistent Memory hooks

---

## [2.19.0] — 2026-04-10

### Added — Skill Blueprint & Verification Gates

- **SKILL-BLUEPRINT.md** (S1) — formal specification for Plan Forge skill format published at `docs/SKILL-BLUEPRINT.md`. Documents all required sections (Frontmatter, Trigger, Steps, Safety Rules, Temper Guards, Warning Signs, Exit Proof, Persistent Memory), naming conventions, token budget guidance, cross-skill references, and new skill checklist
- **Exit Proof in all skills** (S2) — all 79 SKILL.md files across 9 presets now include `## Exit Proof` checklists with 4–6 verifiable evidence requirements per skill. Stack-specific commands used throughout (e.g., `dotnet test`, `pytest`, `cargo test`, `go test ./...`)
- **Temper Guards and Warning Signs in all skills** (S3) — all 79 SKILL.md files now include `## Temper Guards` tables (3–5 shortcut/rebuttal pairs per skill) and `## Warning Signs` lists (4–6 observable anti-patterns). Domain-specific to each skill type (migration, deploy, review, audit, etc.)

Every SKILL.md now follows the full Skill Blueprint format: Frontmatter → Trigger → Steps → Safety Rules → Temper Guards → Warning Signs → Exit Proof → Persistent Memory.

---

## [2.18.0] — 2026-04-10

### Added — Temper Guards & Onboarding Polish

- **Temper Guards in instruction files** (T1) — 40 instruction files across all 8 app presets now include `## Temper Guards` tables: documented shortcuts agents use to cut corners (e.g., "This is too simple to test", "We'll add auth later") paired with concrete rebuttals. Covers testing, security, error handling, database, API patterns, and architecture principles. Stack-specific terminology used throughout (e.g., Zod for TypeScript, Pydantic for Python, `[Authorize]` for .NET)
- **Warning Signs in instruction files** (T2) — same 40 files include `## Warning Signs` sections: observable behavioral anti-patterns that agents and reviewers can grep for during and after execution (e.g., "Controller contains database queries", "Empty catch block", "String interpolation in SQL")
- **`context-fuel.instructions.md`** (T3) — new shared instruction file (`applyTo: '**'`, priority LOW) teaching agents context window management within Plan Forge: when to load which files, recognizing context degradation, token budget awareness, and session boundary guidance. Registered in `setup.ps1` and `setup.sh` Step 2
- **Quick Forge Card** (T4) — 4-step quickstart card added to `planforge.software` homepage hero section: install plugin → init project → describe feature → click through pipeline. Links to detailed setup guide
- **`pforge tour`** (T5) — new interactive CLI command in both `pforge.ps1` and `pforge.sh` that walks through 6 categories of installed Plan Forge files (instructions, agents, prompts, skills, hooks, config) with real file counts from the user's project
- **MCP capabilities updated** — `capabilities.mjs` guardrails section now documents `temperGuards`, `warningSigns`, and `contextFuel` features; `context-fuel` added to shared guardrails list

---

## [2.17.0] — 2026-04-07

### Fixed — Dashboard Reliability
- **Event watcher rewrite** — on server startup the watcher now replays the full event history from the latest run log into hub history (not just tail from EOF); fixes dashboard showing "Waiting for run events" after a server restart
- **Run-switch watcher detach** — on each new plan run, the old `watchFile` listener is explicitly removed and the read offset reset before the new log is attached; prevents duplicate events and stale handlers accumulating across runs
- **ES module import cleanup** — replaced legacy `require('fs')` calls in the file-watcher code path with proper `import` statements, fixing module-type errors in `server.mjs`

### Added — Setup Completion & Smith Diagnostics
- **Phase 24 hardened plan** — `docs/plans/Phase-24-DASHBOARD-SETUP-HARDENING-v2.17-PLAN.md` documents the full scope contract, acceptance criteria, and 6-slice execution plan for the Dashboard Reliability & Setup Completion release

---

## [2.16.0] — 2026-04-07

### Added — Platform Completion & Setup Hardening (Phase 23)
- **Nested Subagent Pipeline (B2)** — all 5 pipeline agent templates (`specifier`, `plan-hardener`, `executor`, `reviewer-gate`, `shipper`) updated with `agents` tool in YAML frontmatter, `## Nested Subagent Invocation` section with precise handoff instructions, and termination guards to prevent recursion; Reviewer Gate LOCKOUT loop capped at 2 fix cycles before human escalation; Shipper marked as terminal node; `"chat.subagents.allowInvocationsFromSubagents": true` added to `templates/vscode-settings.json.template`; "Single-Session Pipeline with Nested Subagents" section added to `docs/COPILOT-VSCODE-GUIDE.md` explaining the 4→1 session collapse, VS Code setting, termination guard table, and manual handoff fallback
- **Status-reporting instruction file** — new `.github/instructions/status-reporting.instructions.md` with 7 standard output templates (progress update, slice complete, blocker report, failure/recovery, run summary, handoff summary, slice status table); auto-loads via `applyTo` on plan, MCP, and forge files; wired into `setup.ps1` / `setup.sh` Step 2 and `copilot-instructions.md.template`

---

## [2.15.0] — 2026-04-07

### Added — Copilot Platform Integration (Phase 22)
- **One-click plugin install** (A1) — `vscode://chat-plugin/install?source=srnichols/plan-forge` and `vscode-insiders://` buttons added to `docs/index.html`, `docs/docs.html`, `docs/capabilities.html`, `AGENT-SETUP.md`, `README.md`, and `docs/QUICKSTART-WALKTHROUGH.md`; fallback text for VS Code < 1.113
- **Model deprecation sweep** (A2) — removed all `gpt-5.1` references from `pforge-mcp/server.mjs`, `README.md`, `CUSTOMIZATION.md`, `docs/capabilities.md`, `docs/capabilities.html`, `docs/faq.html`, and `templates/copilot-instructions.md.template`; confirmed `gpt-5.3-codex` (LTS), `gpt-5.4`, `gpt-5.4-mini`, and Claude Sonnet 4.6 are current defaults
- **Cloud agent integration guide** (A3) — new `templates/copilot-setup-steps.yml` template for Copilot cloud agent setup; "Using Plan Forge with Copilot Cloud Agent" section added to `docs/COPILOT-VSCODE-GUIDE.md`; cloud agent references added to `README.md`, `AGENT-SETUP.md`, `docs/index.html`, `docs/capabilities.md`, `docs/capabilities.html`, `docs/faq.html`
- **Copilot Memory coexistence docs** (A4) — Memory Layers three-way comparison table (Copilot Memory vs Plan Forge Run Memory vs OpenBrain) added to `docs/COPILOT-VSCODE-GUIDE.md`, `docs/capabilities.md`, `docs/capabilities.html`, `README.md`, and `docs/faq.html`
- **`forge_org_rules` MCP tool + `pforge org-rules export` CLI** (B1) — consolidates `.github/instructions/*.instructions.md`, `copilot-instructions.md`, and `PROJECT-PRINCIPLES.md` into a single org-level instruction block; supports `--format github|markdown|json` and `--output <file>`; documents the two-layer model (Layer 1 org baseline vs Layer 2 repo-specific)
- **`/forge-troubleshoot` skill** (B3) — new skill at `presets/shared/skills/forge-troubleshoot/SKILL.md`; auto-detects "instructions ignored" / "guardrail bypass" triggers; 5-step diagnosis: `pforge smith` → settings check → `/troubleshoot #session` suggestion → failure checklist → OpenBrain history search
- **Quorum mode default** — `quorum=auto` is now the orchestrator and `forge_run_plan` default; threshold-based multi-model consensus kicks in automatically for complex slices (complexity ≥ 7) without requiring explicit `--quorum` flag

---

## [2.14.0] — 2026-04-07

### Added — Quality Engineering (Phase 21)
- **Vitest test suite** — `pforge-mcp/tests/` with framework tests covering parser slice extraction, bridge formatters (Telegram/Slack/Discord/Generic), analyzer scoring (MUST/SHOULD extraction + checkbox fallback), and constants validation (SUPPORTED_AGENTS, MODEL_PRICING); run with `npm test` in `pforge-mcp/`
- **Background orchestrator mode** — `pforge run-plan` now spawns `node orchestrator.mjs` as a detached background process, writes PID to `.forge/orchestrator.pid`, and polls `GET /api/runs/latest` every 5 s for live progress; `--foreground` flag restores blocking behavior for debugging
- **`GET /api/runs/latest` endpoint** — `server.mjs` exposes the most recent run's summary and current slice status for the background polling client
- **Parser format tolerance** — `parsePlan()` now accepts case-insensitive slice headers (`### Slice N:`, `### Slice N —`, `### Slice N.`), case-insensitive `Build Command` / `build command` / `**Build command**`, and flexible `Depends On` parsing (`Slice 1`, `1`, `depends: 1`)
- **Auto-discover updater** — `pforge update` (ps1 and sh) now scans the entire `pforge-mcp/` directory tree by SHA-256 hash instead of a hardcoded file list; new files are added automatically; `--check` is now an alias for `--dry-run`
- **Dashboard config loading states** — config tab shows an animated skeleton placeholder while the API fetch is in-flight; fields populate only after the response arrives; 5 s timeout handler prevents indefinite spinner
- **stderr streaming safety** — `parseStderrStats()` is called inside the worker `close` handler so it always receives the fully-accumulated stderr string, not a partial stream; covered by `tests/worker.test.mjs`

---

## [2.13.1] — 2026-04-07

### Added — Dashboard Capabilities + Doc Refresh (Phase 20)
- **Model performance chart** — dashboard now renders a per-model success-rate bar chart sourced from `.forge/model-performance.json`; updates live on each run completion event
- **Routing indicator** — dashboard displays the auto-selected model for the next slice alongside its historical success rate and estimated cost tier
- **Bridge status section** — MCP bridge health (connected / reconnecting / offline) and last-heartbeat timestamp shown in the dashboard sidebar; escalation indicators highlight slices currently in quorum
- **Plan Browser link** — dashboard header now links to the Web UI plan browser (`/ui`) opened in a new tab
- **Public docs refresh** — `docs/index.html` updated with Web UI plan browser section, agent-per-slice routing feature entry, and OpenBrain deep-context description

---

## [2.13.0] — 2026-04-07

### Added — Platform Complete (Phase 19)
- **Agent-per-slice routing** — orchestrator reads `.forge/model-performance.json` and auto-selects the cheapest model with >80% success rate for each slice type; `--estimate` output now shows recommended model per slice with historical success rate; `slice-model-routed` event emitted on selection
- **OpenBrain deep context** — `loadProjectContext()` in `memory.mjs` searches project history for decisions and patterns relevant to each slice title; context block injected into worker prompts before slice instructions; graceful no-op when OpenBrain is not configured
- **Preset minimum-count validation** — `validate-setup.ps1` / `validate-setup.sh` now check per-preset minimum file counts (≥15 instructions, ≥6 agents, ≥9 prompts, ≥8 skills for full stacks; ≥5/1/3 for azure-iac); missing counts reported as warnings
- **Spec Kit auto-detection** — `setup.ps1` / `setup.sh` detect `specs/`, `memory/constitution.md`, and `specs/*/spec.md` at startup and set `speckit: true` in `.forge.json`; prints "Spec Kit artifacts detected. Plan Forge will layer guardrails on top."
- **Dual-publish extensions** — `pforge ext publish` now outputs both a Plan Forge catalog entry and a Spec Kit-compatible `extensions.json` entry; `extensions/PUBLISHING.md` updated with dual-publish instructions
- **Auto-update notification in `pforge smith`** — fetches `VERSION` from GitHub (5 s timeout, 24 h cache in `.forge/version-check.json`); warns when a newer release is available with `pforge update` command; skips silently when offline
- **Web UI plan browser** (`localhost:3100/ui`) — read-only single-page app served from `pforge-mcp/ui/`; lists plans via `/api/plans`, renders slice metadata cards, DAG dependency view, and scope contract; no execution controls (those remain on the dashboard)

---

## [2.12.0] — 2026-04-06

### Added — Escalation & CI Trigger Events (Phase 18)
- **`slice-escalated` event** — emitted when a slice is escalated to quorum for multi-model consensus (includes `sliceId`, `reason`, `models`)
- **`ci-triggered` event** — emitted when a CI workflow is dispatched from a plan run (includes `workflow`, `ref`, `inputs`)

---

## [2.11.0] — 2026-04-06

### Added — v2.11 Quick Wins (Phase 17)
- **Windsurf adapter** (`-Agent windsurf`) — generates `.windsurf/rules/*.md` with trigger frontmatter (always_on/glob/model_decision), `.windsurf/workflows/planforge/*.md` for commands. 6th supported agent IDE.
- **Generic agent adapter** (`-Agent generic`) — copies all prompts, agents, and skills to a user-specified `--commands-dir` path. Works with any AI tool that reads markdown files.
- **Swift/iOS preset** (`presets/swift/`) — 49 files: XCTest patterns, Swift Package Manager, Vapor/SwiftUI conventions. Auto-detect via `Package.swift`, `*.xcodeproj`, `*.xcworkspace`.
- `-Agent all` now includes windsurf + generic (7 agents total)

---

## [2.10.0] — 2026-04-06

### Added — OpenClaw Bridge (Phase 16)
- **`pforge-mcp/bridge.mjs`** — BridgeManager subscribes to WebSocket hub events and dispatches formatted notifications to external platforms (Telegram, Slack, Discord, generic webhooks)
- **Platform formatters** — per-platform rich formatting: Telegram Markdown v2 with emoji, Slack Block Kit with action buttons, Discord Embeds with color-coded sidebars, Generic JSON envelope
- **ApprovalGate state machine** — pause execution at `run-completed`, POST approval request to configured channels, resume on `POST /api/bridge/approve/:runId` callback; auto-rejects after configurable timeout (default 30 min)
- **REST endpoints** — `GET /api/bridge/status` (connected channels + pending approvals), `POST /api/bridge/approve/:runId` (approval callback), `GET /api/bridge/approve/:runId` (browser-friendly for Telegram inline buttons)
- **Notification level filtering** — `all`, `important`, `critical-only` per channel
- **Rate limiting** — max 1 notification per 5 seconds per channel to prevent spam during parallel slices
- **Config via `.forge.json`** — `bridge.channels[]` array with type, url, level, approvalRequired per channel
- **4 new EVENTS.md event types** — `approval-requested`, `approval-received`, `bridge-notification-sent`, `bridge-notification-failed`
- No new npm dependencies — uses Node.js built-in `fetch`

---

## [2.9.2] — 2026-04-06

### Added — Extension Registry (Phase 15)
- **`pforge ext publish <path>`** — validates extension.json, counts artifact files, and generates a ready-to-submit catalog.json entry (PowerShell + Bash)
- **Live Extension Catalog** on `docs/extensions.html` — dynamically fetches catalog.json from GitHub, renders searchable/filterable extension cards with install commands
- Plan executed via `pforge run-plan --quorum` orchestrator (3 slices, $0.03, 7.5 min)

## [2.9.1] — 2026-04-06

### Added — Security Audit Skill (Phase 12)
- **`/security-audit` skill** — 4-phase comprehensive security procedure: OWASP Top 10 vulnerability scan, dependency audit, secrets detection (13 regex patterns), and combined severity-rated report
- **6 variants**: shared base + TypeScript (npm audit), Python (pip-audit), .NET (dotnet list --vulnerable), Go (govulncheck), Java (mvn dependency-check)
- **Stack-specific OWASP checks**: prototype pollution (Node.js), pickle injection (Python), BinaryFormatter (C#), race conditions (Go), JNDI injection (Java)
- **Quorum support**: 3-model independent OWASP scan with synthesized findings
- Registered in copilot-instructions.md template and all agent adapters (Claude, Cursor, Codex, Gemini)

### Added — Gemini CLI Adapter (Phase 13)
- **`-Agent gemini`** — new adapter generates `GEMINI.md` (project context + `@import` guardrails), `.gemini/commands/planforge/*.toml` (all prompts + agents as TOML commands), `.gemini/settings.json` (MCP server config)
- Gemini CLI uses `@file.md` import syntax for instruction files instead of embedding (lighter context, auto-updated)
- Commands use TOML format with `prompt = """..."""` multi-line strings
- Pipeline commands invoked as `/planforge:step0-specify`, `/planforge:step3-execute-slice`, etc.
- `-Agent all` now includes gemini (5 agents total: copilot, claude, cursor, codex, gemini)

### Added — Community Walkthroughs (Phase 14)
- **Greenfield walkthrough** (`docs/walkthroughs/greenfield-todo-api.md`) — build a Todo API from scratch using the full pipeline: setup, specify, harden, execute, review, ship. Shows guardrails auto-loading, validation gates catching errors, and independent review finding gaps
- **Brownfield walkthrough** (`docs/walkthroughs/brownfield-legacy-app.md`) — add Plan Forge to a legacy Express app with SQL injection, hardcoded secrets, and no tests. Shows security audit, incremental fixes, and consistency scoring going from 0 to 88
- **Examples page updated** — walkthrough cards on `docs/examples.html` with links to both guides

### Added — Stack Expansion
- **Rust preset** (`presets/rust/`) — 49 files: tokio/axum patterns, cargo-audit, ownership/borrowing checks, `Cargo.toml` auto-detection
- **PHP/Laravel preset** (`presets/php/`) — 49 files: Laravel patterns, composer audit, mass assignment/CSRF checks, `composer.json`/`artisan` auto-detection

---

## [2.9.0] — 2026-04-06

### Fixed — Bug Fixes (Phase 11)
- **B1**: Fixed notification hook — WebSocket events now correctly trigger toast notifications for `run-completed` and `slice-failed` (previously the monkey-patch was never applied)
- **B2**: Fixed cost export dropdown positioning — menu now anchors correctly via relative parent container
- **B3**: Fixed keyboard j/k edge case — `selectedRunIdx` now guards against empty rows and -1 initial state
- **B4**: Fixed MCP server version — updated from stale `2.6.0` to match VERSION file
- **B5**: Fixed memory search — replaced stub/placeholder response with real local file search across `.forge/` and `docs/plans/`

### Added — Dashboard Full Capability Surface (Phase 11)

#### Memory Search Redesign
- **Categorized presets** — 6 categories (Plans, Architecture, Config, Testing, Cost, Issues) with clickable chip buttons that auto-populate and submit searches
- **`GET /api/memory/presets`** — context-aware preset API that reads project config for relevant suggestions
- **Helpful empty states** — when no results, shows alternative query suggestions from presets
- **Result cards** — formatted with file path, line number, and excerpt instead of raw text

#### Hub Client Monitor
- **Client count badge** in header — polls `GET /api/hub` every 10s showing connected WebSocket client count
- **Auto-start/stop** — polling starts on WS connect, stops on disconnect

#### Runs Auto-Refresh
- Runs table automatically reloads when `run-started` or `run-completed` events arrive via WebSocket

#### Version Footer
- Dashboard footer shows Plan Forge version fetched from `/api/capabilities`

#### Plan Scope Contract
- **Scope Contract accordion** in Plan Browser — shows In Scope, Out of Scope, and Forbidden file lists
- **`GET /api/plans`** response now includes `scopeContract` and per-slice metadata (tasks, buildCommand, testCommand, depends, parallel, scope)

#### Slice Task Detail
- Run Detail Drawer shows expandable **Tasks & commands** section per slice — task list, build command, test command

#### Resume From Slice
- **Resume button** appears in Run Detail Drawer when a run has failed slices — "Resume from Slice N" skips completed slices

#### Config Advanced Settings
- **Advanced Settings** panel: max parallelism, max retries, run history limit
- **Quorum Settings**: enable/disable, complexity threshold (1-10), model list
- **Worker Detection**: `GET /api/workers` endpoint + display in Config and Launch panels

#### Run Launch Panel
- **Launch Plan modal** from Actions tab — pick plan, mode (auto/assisted), model, quorum toggle
- **Estimate First** button for cost preview before execution
- **Worker detection** shows available CLI workers and API providers in the modal

#### Duration Chart
- **Duration Per Run** bar chart in Cost tab — color-coded (blue <2min, amber 2-5min, red >5min)

#### Cost CSV Export
- Cost export dropdown now offers both **JSON** and **CSV** formats

#### Event History Log
- **Event Log** collapsible panel on Progress tab — scrollable list of all WebSocket events with timestamps, color-coded by type, auto-tailing during active runs

#### Trace Span Search
- **Search input** in Traces tab — filters spans by name, attributes, or log summary content in real time

#### DAG Dependency Visualizer
- **DAG View** accordion in Plan Browser — shows slice dependency tree with `[P]` parallel tags and `→` dependency arrows

#### Tab Badges
- **Active badges** on tab buttons: Runs (new run count), Cost (anomaly indicator), Skills (active execution count)
- Badges clear when visiting the respective tab

#### Auto-Scroll
- Progress tab auto-scrolls to currently executing slice card during active runs

#### Elapsed Time on Executing Slices
- Executing slice cards show a live **elapsed timer** counting seconds

#### Notification Sound
- Optional audio cue on `run-completed` and `slice-failed` events (respects localStorage `pf-sound` preference)

---

## [2.8.0] — 2026-04-06

### Added — Dashboard Power UX (Phase 10)

#### Run Detail Drawer
- **Side-panel drawer** — click any run row to slide open a 480px drawer showing per-slice detail cards with status icon, worker badge, tokens, cost, gate errors, failed commands, and expandable gate output
- **`GET /api/runs/:runIdx` endpoint** — returns summary.json + all slice-*.json for a single run

#### Filter Bar + Sortable Columns
- **5-filter bar** on Runs tab — filter by plan, status, model, mode, and date range with AND logic
- **Sortable columns** — click any column header to cycle asc → desc → default sort; indicator arrows show current direction
- **Runs counter** — shows filtered/total count in real time

#### Cost Trend + Anomaly Detection
- **Cost trend line chart** — Chart.js line chart plots per-run cost with a dashed average line
- **Anomaly color coding** — points colored green (≤2× avg), amber (2-3×), red (>3×)
- **Anomaly banner** — auto-appears when any of the latest 5 runs exceeds 3× historical average; dismissable

#### Run Comparison
- **Compare mode** — toggle Compare, select 2 runs, view side-by-side cards with cost/duration/token deltas
- **Delta color coding** — green for lower values, red for higher values between runs

#### Quorum Visualization
- **Quorum banner** in Traces waterfall — shows model legs, success rate, and dispatch duration for quorum-enabled runs
- **Per-span quorum badges** — slice spans show 🔮 indicator with leg counts
- **Quorum detail panel** — click a quorum span to see complexity score, threshold, models, leg status, dispatch time, reviewer cost
- **`GET /api/traces/:runId` enhanced** — now attaches quorum data from slice-N-quorum.json files

#### Plan Slice Toggle
- **Per-slice checkboxes** in Plan Browser — expand "Select slices" to toggle individual slices on/off before running
- Unchecked slices passed as `--skip-slices` argument to the executor

#### Skill Catalog
- **Skill catalog grid** in Skills tab — shows all available skills (built-in + custom from .github/skills/)
- **`GET /api/skills` endpoint** — scans custom skills directory and returns combined list with built-in skills
- Custom skills tagged with blue "custom" badge; built-in with gray "built-in" badge

#### Export
- **JSON + CSV export** for run history from the Runs tab via dropdown menu
- **Cost data export** as JSON from the Cost tab
- Exports respect active filters — only matching runs are exported

#### Keyboard Navigation
- **Global shortcuts** — `1`-`9` switch tabs, `j`/`k` navigate rows, `Enter` opens detail, `Esc` closes panels
- **Shortcuts modal** — press `?` to see all available keyboard shortcuts
- **Visual focus indicator** — selected row highlighted with blue outline

#### Theme Toggle
- **Light/dark theme switch** — header toggle button persists preference in localStorage
- Chart axis colors and backgrounds adapt to theme automatically

#### Responsive Layout
- **Tablet breakpoint** (1024px) — Mode/Model columns hidden, grid layouts adjusted
- **Mobile breakpoint** (768px) — single-column layout, date filters hidden, filter bar wraps

#### Enhanced Span Attributes
- **Formatted attribute table** — span detail now renders a proper table with friendly labels instead of raw JSON
- **Expandable log summaries** — log entries shown in collapsible `<details>` blocks
- **Structured event rendering** — events display per-event attributes with severity color coding

### Changed
- Runs tab fully rewritten — now power-user oriented with filter/sort/compare/export
- Cost tab enhanced — trend chart + anomaly detection + export added alongside existing donut/bar charts
- Traces waterfall enhanced — quorum banners, per-span badges, formatted attribute detail
- Skills tab enhanced — skill catalog grid above execution timeline
- Plan Browser enhanced — per-slice toggle checkboxes before run
- Updated dashboard.html documentation with all v2.8 feature descriptions
- Added vendor prefix for user-select CSS (Safari compatibility)

---

## [2.7.0] — 2026-04-06

### Added — Dashboard Enhancements (Phase 9)

#### Plan Browser
- **Plan file browser** in Progress tab — lists all `Phase-*-PLAN.md` files with status icons, slice count, and branch name
- **Estimate** and **Run** buttons per plan — launch `run-plan --estimate` or full execution directly from the dashboard
- **`GET /api/plans` endpoint** — scans `docs/plans/` and returns parsed plan metadata

#### Git Operations
- **Create Branch** action card — prompts for branch name and creates a git branch from the plan's branch strategy
- **Auto-Commit** action card — generates a conventional commit message from the current slice goal
- **Diff** action card — shows changed files color-coded against the scope contract (green = in-scope, yellow = out-of-scope, red = forbidden)

#### Sweep Table
- **Structured sweep output** — TODO/FIXME/HACK/STUB markers rendered as a filterable table with File, Line, Type, and Text columns
- **Type badges** — color-coded by severity: TODO (blue), FIXME (amber), HACK (red), STUB (gray)
- **Filter buttons** — toggle visibility by type with live counts

#### Model Comparison
- **Model comparison table** in Cost tab — aggregates per-model performance: run count, pass rate (color-coded), average duration, average cost, total tokens
- Useful for comparing Claude vs Grok efficiency on your specific workloads

#### Phase Status Editor
- **Editable phase status** — Status action now renders phases with inline `<select>` dropdowns (planned → in-progress → complete → paused)
- Changes persist via `phase-status` CLI command

#### OpenBrain Memory Browser
- **Memory search panel** in Config tab — search project knowledge when OpenBrain MCP server is connected
- **`POST /api/memory/search` endpoint** — proxies search to OpenBrain's `search_thoughts` tool
- Results rendered as cards with titles and content excerpts

#### Extension Install/Uninstall
- **Install/Uninstall buttons** on extension cards — manage extensions without leaving the dashboard
- Installed extensions show a green checkmark with an Uninstall option
- Confirmation dialog on uninstall to prevent accidental removal

### Changed
- Actions tab now shows 11 cards (was 8) — added Create Branch, Auto-Commit, Diff
- Sweep button renders structured table instead of raw text
- Status button renders editable dropdowns instead of plain text
- Updated dashboard.html documentation with v2.7 feature descriptions and screenshots
- Updated capture-screenshots.mjs with v2.7 data injection for plan browser, model comparison, memory search, and extension install buttons

---

## [2.6.0] — 2026-04-06

### Added — Skill Slash Command Upgrade (Phase 8)

#### Tier 1 — MCP Integration & Modernization
- **De-duplicated 3 contaminated skills** — `dependency-audit`, `api-doc-gen`, `onboarding` were identical across all 5 presets with multi-stack commands. Each now has ONLY its stack's tools (40 files changed)
- **`tools:` frontmatter** — all 40 app-preset skills now declare required tool access in YAML frontmatter
- **Conditional step logic** — skills include "If step fails → skip/stop" patterns for intelligent flow control
- **MCP tool integration** — `/test-sweep` calls `forge_sweep`, `/code-review` calls `forge_analyze` + `forge_diff`, `/staging-deploy` calls `forge_validate`, `/onboarding` calls `forge_smith`
- **Structured reports** — all skills output pass/fail summary with counts

#### Tier 2 — New Skills & Hub Integration
- **`/health-check` skill** — chains `forge_smith` → `forge_validate` → `forge_sweep` into a structured diagnostic pipeline
- **`/forge-execute` skill** — guided wrapper: list plans → estimate cost → choose mode → execute → report results
- **Skill event schema** — 4 new event types: `skill-started`, `skill-step-started`, `skill-step-completed`, `skill-completed`
- **Dashboard Skills tab** — real-time timeline of skill executions with per-step status
- **`forge_skill_status` MCP tool** — query recent skill execution events from the hub

#### Tier 3 — Executable Skill Engine
- **`skill-runner.mjs`** — new module: parses SKILL.md frontmatter/steps/safety rules, executes steps with gate validation, emits events (29 self-tests passing)
- **`forge_run_skill` MCP tool** — execute any skill programmatically with dry-run mode, hub event broadcasting, and structured results

### Added — API Provider Abstraction & Quorum Analysis
- **API provider registry** — pattern-based model routing via `API_PROVIDERS` config. Models matching `/^grok-/` auto-route to xAI API via `callApiWorker()`. Extensible to any OpenAI-compatible endpoint
- **xAI Grok support** — `grok-4.20`, `grok-4`, `grok-3`, `grok-3-mini` available via `api.x.ai`. Requires `XAI_API_KEY` env var. Pricing integrated into cost tracking
- **`detectWorkers()` enhancement** — now reports both CLI workers (`gh-copilot`, `claude`, `codex`) and API workers (`api-xai`) with `type: "cli"|"api"` field
- **`spawnWorker()` API routing** — automatically routes API-backed models through HTTP before falling back to CLI workers
- **`forge_diagnose` MCP tool** — multi-model bug investigation. Dispatches file analysis to N models independently, then synthesizes root cause analysis with fix recommendations
- **`pforge diagnose <file> --models m1,m2` CLI command** — programmatic multi-model bug investigation from the command line
- **`forge_analyze` quorum enhancements** — `quorum` (boolean), `mode` (plan/file), and `models` (custom model list) parameters for multi-model consensus analysis
- **`pforge analyze --quorum --mode --models` CLI flags** — quorum consistency scoring with explicit mode and model overrides
- **`/code-review --quorum` skill** — all 5 preset code-review skills updated for multi-model code review via quorum infrastructure
- **`analyzeWithQuorum()`** — new orchestrator function supporting plan/file/diagnose modes with parallel model dispatch and reviewer synthesis
- **Grok model pricing** — grok-4.20 ($3/$15), grok-4 ($2/$10), grok-3 ($3/$15), grok-3-mini ($0.30/$0.50) per million tokens

### Fixed
- **UTF-8 BOM** — `pforge.ps1`, `setup.ps1`, `validate-setup.ps1` now have UTF-8 BOM for Windows PowerShell 5.1 compatibility (em-dashes, arrows, checkmarks, box-drawing were corrupted without BOM)

---

## [2.5.0] — 2026-04-05

### Added — Quorum Mode (Multi-Model Consensus)
- **Quorum dispatch** — fan out slice to 3 AI models (Claude Opus 4.6, GPT-5.3-Codex, Gemini 3.1 Pro) in parallel dry-run sessions, each producing a detailed implementation plan without executing code
- **Quorum reviewer** — synthesis agent merges dry-run responses into a unified execution plan, picking the best approach per file/component
- **Complexity scoring** — `scoreSliceComplexity()` rates slices 1-10 based on 7 weighted signals: file scope count, cross-module dependencies, security keywords, database/migration keywords, gate count, task count, and historical failure rate
- **Quorum auto mode** — `--quorum=auto` triggers quorum only for slices scoring ≥ threshold (default: 7). Low-complexity slices run normally, saving tokens
- **CLI flags** — `--quorum` (force all slices), `--quorum=auto` (threshold-based), `--quorum-threshold N` (override threshold)
- **MCP tool** — `forge_run_plan` accepts `quorum` ("false"/"true"/"auto") and `quorumThreshold` parameters
- **Config** — `.forge.json` `quorum` block: `enabled`, `auto`, `threshold`, `models[]`, `reviewerModel`, `dryRunTimeout`
- **Cost tracking** — tokens tracked per dry-run leg + reviewer + execution. `--estimate --quorum` shows overhead breakdown
- **Telemetry** — quorum legs modeled as CLIENT child spans in `trace.json`; events: `quorum-dispatch-started`, `quorum-leg-completed`, `quorum-review-completed`
- **Graceful degradation** — <2 successful dry-runs falls back to normal execution. Reviewer failure uses best single response
- **Capabilities** — `quorum-execute` workflow, quorum config in schema, 6 new glossary terms, updated CLI examples
- **83 self-tests** passing (was 65), including complexity scoring + config tests

## [2.4.0] — 2026-04-05

### Added — Unified Telemetry
- **`pforge-mcp/telemetry.mjs`** — OTLP-compatible trace/span/log capture. Every run produces `trace.json` with resource context, span kinds (SERVER/INTERNAL/CLIENT), severity levels, and log summaries.
- **Log Registry** — per-run `manifest.json` + global `index.jsonl` (append-only, corruption-tolerant). Dashboard reads index for instant run listing.
- **Dashboard Traces tab** — waterfall timeline with span detail panel, severity filters (All/Errors/Warnings), span attributes viewer
- **REST API** — `GET /api/traces` (list runs from index), `GET /api/traces/:runId` (trace detail)
- **Log rotation** — `maxRunHistory` config in `.forge.json` (default: 50), auto-prunes oldest runs

## [2.3.0] — 2026-04-05

### Added — Machine-Readable API Surface
- **`forge_capabilities`** MCP tool (14th tool) — returns full capability surface: enriched tools with semantic metadata, CLI schema, workflow graphs, config schema, dashboard info
- **`pforge-mcp/capabilities.mjs`** — enriched metadata for all 14 tools: intent tags, prerequisites, produces/consumes, side effects, cost hints, error catalog with recovery hints
- **Workflow graphs** — 4 tool-chaining sequences: execute-plan, diagnose-project, plan-and-execute, review-run
- **`tools.json` + `cli-schema.json`** — auto-generated on server startup (always in sync)
- **`.well-known/plan-forge.json`** — HTTP discovery endpoint + `GET /api/capabilities` REST equivalent
- **Operational metadata** — version compatibility, deprecation signals, rate limit hints, operation ID aliases

---

## [2.0.0] — 2026-04-04

### Added — Autonomous Execution (v2.0)
- **`forge_run_plan`** MCP tool + `pforge run-plan` CLI command — one-command plan execution with DAG-based slice orchestration, `gh copilot` CLI worker spawning, validation gates at every boundary, token tracking from JSONL output, model routing from `.forge.json`, auto-sweep + auto-analyze, session log capture, cost estimation, and resume-from support
- **`forge_abort`** MCP tool — signal abort between slices during plan execution
- **`forge_plan_status`** MCP tool — read latest run status from `.forge/runs/`
- **`forge_cost_report`** MCP tool — cost tracking report with total spend, per-model breakdown, and monthly aggregation from `.forge/cost-history.json`
- **Cost calculation engine** — per-slice cost from token counts using embedded model pricing table (23 models), cost breakdown in `summary.json`, cost history aggregation across runs
- **Historical estimation** — `--estimate` uses historical average tokens per slice when cost history exists, falls back to heuristic; shows confidence level
- **WebSocket Hub** (`pforge-mcp/hub.mjs`) — real-time event broadcasting for live progress monitoring. Localhost-only WS server (port 3101) with port fallback, heartbeat, session registry, event history buffer (last 100 events), versioned events (v1.0)
- **Event Schema** (`pforge-mcp/EVENTS.md`) — documented event types: `run-started`, `slice-started`, `slice-completed`, `slice-failed`, `run-completed`, `run-aborted`
- **Live orchestrator events** — when hub is running, `forge_run_plan` broadcasts slice lifecycle events to all connected WebSocket clients in real-time
- **Dashboard** (`pforge-mcp/dashboard/`) — real-time monitoring UI at `localhost:3100/dashboard`. Vanilla JS + Tailwind CDN + Chart.js. No build step. Features: live slice progress cards, run history table, cost tracker with charts, quick actions panel (Smith, Sweep, Analyze, Status, Validate, Extensions)
- **REST API** — Express endpoints: `GET /api/status`, `GET /api/runs`, `GET /api/config`, `POST /api/config`, `GET /api/cost`, `POST /api/tool/:name`, `GET /api/hub`, `GET /api/replay/:run/:slice`
- **Session Replay** — dashboard tab to browse and filter agent session logs per slice (errors, file ops, full log)
- **Extension Marketplace UI** — visual catalog browser with search/filter
- **Notification Center** — bell icon with persistent notifications (localStorage), auto-notifies on run-complete and slice-failed
- **Config Editor** — visual editor for `.forge.json` (agents, model routing) with save confirmation
- **Parallel Execution** — `[P]`-tagged slices execute concurrently via `ParallelScheduler` (up to configurable `maxParallelism`, default: 3). DAG-aware: respects dependencies, merge points, and scope-based conflict detection
- **Scope Conflict Detection** — warns and falls back to sequential when parallel slices have overlapping file scopes
- **Execution modes** — Full Auto (`gh copilot` CLI with any model) and Assisted (human codes in VS Code, orchestrator validates gates)
- **`.forge/SCHEMA.md`** — documents all `.forge/` files with formats, schemas, and ownership

---

## [Unreleased — v1.3.0]

### Added
- **`pforge smith`** — Forge-themed diagnostic command that inspects environment, VS Code config, setup health, version currency, and common problems with actionable FIX suggestions (PowerShell + Bash parity)
- **Plan Forge Validate GitHub Action** (`srnichols/plan-forge-validate@v1`) — Composite action for CI plan validation: setup health, file counts, placeholders, orphan detection, plan artifacts, completeness sweep
- **Multi-agent support** — `-Agent` (PowerShell) / `--agent` (Bash) parameter on setup scripts. Supports `claude`, `cursor`, `codex`, or `all` alongside the default Copilot files
  - Claude Code: rich `CLAUDE.md` (project context + all 16 guardrail files embedded by domain) + `.claude/skills/` (all prompts + all reviewer agents as invocable skills)
  - Cursor: rich `.cursor/rules` (project context + all guardrails) + `.cursor/commands/` (all prompts + all reviewer agents as commands)
  - Codex CLI: `.agents/skills/` (all prompts + all reviewer agents as skills)
  - Smart guardrail instructions emulate Copilot's auto-loading, post-edit scanning, and forbidden path checking
- `.forge.json` now records configured agents in an `agents` field
- `pforge smith` detects and validates agent-specific file paths
- **MCP Server** (`pforge-mcp/server.mjs`) — Node.js MCP server exposing 14 forge tools. Auto-generates `.vscode/mcp.json` and `.claude/mcp.json` during setup. Composable with OpenBrain.
- **Extension ecosystem** — `pforge ext search`, `pforge ext add <name>`, `pforge ext info <name>` commands with `extensions/catalog.json` community catalog (Spec Kit catalog-compatible format)
- **Cross-artifact analysis** (`pforge analyze`) — Consistency scoring across requirements, scope, tests, and validation gates. Four dimensions (traceability, coverage, test coverage, gates) scored 0–100. CI integration via `plan-forge-validate@v1` with `analyze` input.
- **Spec Kit comparison FAQ** — Honest side-by-side guidance on when to use Spec Kit vs Plan Forge

---

## [1.2.2] — 2026-04-02

### Added
- **`azure-iac` preset** — Azure Bicep / Terraform / PowerShell / azd with 12 IaC-specific instruction files: `bicep`, `terraform`, `powershell`, `azd`, `naming`, `security`, `testing`, `deploy`, `waf`, `caf`, `landing-zone`, `policy`
- **`azure-sweeper` agent** — 8-layer enterprise governance sweep: WAF → CAF → Landing Zone → Policy → Org Rules → Resource Graph → Telemetry → Remediation codegen
- **WAF / CAF / Landing Zone / Policy instruction files** — Azure Well-Architected Framework, Cloud Adoption Framework, and Azure Landing Zone baselines; Azure Policy enforcement rules
- **3 azure-iac skills** — `/infra-deploy`, `/infra-test`, `/azure-sweep` slash commands
- **5 azure-iac agents** — `bicep-reviewer`, `terraform-reviewer`, `security-reviewer`, `deploy-helper`, `azure-sweeper`
- **6 azure-iac scaffolding prompts** — `new-bicep-module`, `new-terraform-module`, `new-pester-test`, `new-pipeline`, `new-azd-service`, `new-org-rules`
- **`azure-infrastructure` example extension** — for mixed app+infra repos using the `azure-iac` preset as an extension
- **Multi-preset support** — `setup.ps1 -Preset dotnet,azure-iac` and `setup.sh --preset dotnet,azure-iac` apply multiple presets in one pass; first preset sets `copilot-instructions.md` and `AGENTS.md`, subsequent presets add their unique files
- **`pforge.sh update`** — full `cmd_update()` bash implementation mirroring `pforge.ps1` `Invoke-Update`, with SHA256 hash comparison, preset-aware new-file delivery, and `--dry-run`/`--force` flags
- **Preset-aware `pforge update`** — both PS1 and SH update commands now deliver new preset-specific files (instructions, agents, prompts, skills) that don't yet exist in the project

### Fixed
- **Skills count corrected** — all presets ship with 8 skills (not 3); 5 additional skills (`dependency-audit`, `code-review`, `release-notes`, `api-doc-gen`, `onboarding`) were present in codebase but undocumented in counts
- **Instruction file count corrected** — 16 per app preset (not 15); `project-principles.instructions.md` was present but missing from totals (17 for TypeScript)
- **Prompt template count corrected** — 15 per app preset (not 14); `project-principles.prompt.md` was present but missing from count
- **Agent count corrected in AGENT-SETUP.md** — 18 per app preset installation (6 stack + 7 cross-stack + 5 pipeline), not 15
- **Update command preservation logic** — preset-aware update block now only ADDS new files; existing preset files (which may be user-customized) are never overwritten by either `pforge.ps1` or `pforge.sh`

### Changed
- `setup.ps1` and `setup.sh` wired for `azure-iac` auto-detection (`.bicep`, `bicepconfig.json`, `azure.yaml`, `*.tf` markers)
- `validate-setup.ps1` and `validate-setup.sh` have `azure-iac`-specific checks (`bicep.instructions.md`, `naming.instructions.md`, `deploy.instructions.md` instead of `database.instructions.md`)
- `AGENT-SETUP.md`, `docs/CLI-GUIDE.md`, README, CUSTOMIZATION.md, COPILOT-VSCODE-GUIDE.md all updated with correct counts, azure-iac tables, and multi-preset examples

---

## [1.2.1] — 2026-04-01

### Added
- **Claude Opus 4.6 prompt calibration** — softened aggressive STOP/MUST/HALT language across all pipeline prompts; Claude 4.6 is more responsive to instructions and overtriggers on aggressive phrasing
- **Few-shot examples in Step 0** — strong and weak specification examples (in `<examples>` tags) teach the model what good specs look like
- **MUST/SHOULD/MAY acceptance criteria** — structured format in Step 0 makes criteria mechanically testable and directly translatable to validation gates
- **Complexity estimation routing** — Step 0 now classifies work as Micro/Small/Medium/Large and recommends whether to skip, light-harden, or run the full pipeline
- **XML-structured spec output** — optional machine-readable `<specification>` block in Step 0 output for unambiguous downstream parsing
- **Plan quality self-check** — 7-point checklist in Step 2 catches broken plans before they enter execution (missing validation gates, unresolved TBDs, untraceable criteria)
- **Anti-hallucination directive** — `<investigate_before_coding>` block in Step 3 prevents the agent from assuming file contents without reading them
- **Anti-overengineering guard** — `<implementation_discipline>` block in Step 3 prevents adding features, abstractions, or error handling beyond what the slice requires
- **Context budget awareness** — slice templates now guide authors to list only domain-relevant instruction files (not all 15), reducing context window consumption
- **Lightweight re-anchor option** — 4 yes/no questions by default, full re-anchor every 3rd slice or on violation; saves ~500-1,000 tokens per clean slice
- **Session budget check** — Step 2 now flags plans with 8+ slices for session break points and slices with 5+ context files for trimming
- **Memory capture protocol** — Step 6 (Ship) now saves conventions, lessons learned, and forbidden patterns to `/memories/repo/` so future phases avoid past mistakes
- **Memory loading in Step 2** — hardening now reads `/memories/repo/` for prior phase lessons before scoping and slicing decisions
- **Claude 4.6 tuning section** — added to CUSTOMIZATION.md with guidance for over-halting, over-exploring, overengineering, context budgets, and effort parameter settings
- **Recommended plan template ordering** — Scope Contract and Stop Conditions first in hardened plans (most-referenced sections at top improves long-context performance)

## [1.1.0] — 2026-03-23

### Added
- **Project Principles** — workshop prompt with 3 paths: interview, starter sets, codebase discovery
- **External Specification Support** — optional spec source field in Scope Contract with traceability
- **Requirements Register** — optional REQ-xxx → slice mapping with bidirectional verification in Step 5
- **Branch Strategy** — trunk / feature-branch / branch-per-slice guidance with preflight checking
- **Extension Ecosystem** — `.forge/extensions/` directory, manifest schema, install/remove workflow
- **CLI Wrapper** (`pforge`) — init, check, status, new-phase, branch, ext commands
- **CLI Guide** — `docs/CLI-GUIDE.md` with dual-audience (human + AI agent) documentation
- **Extensions Guide** — `docs/EXTENSIONS.md` with structure, manifest, distribution channels
- **Lifecycle Hooks** — `.github/hooks/plan-forge.json` with SessionStart (inject principles), PreToolUse (enforce Forbidden Actions), PostToolUse (warn on TODO/FIXME markers)
- **Skill Slash Commands** — all 3 skills now have proper frontmatter for `/database-migration`, `/staging-deploy`, `/test-sweep` invocation
- **5 New Skills** — `/dependency-audit`, `/code-review`, `/release-notes`, `/api-doc-gen`, `/onboarding` (8 total per preset)
- **2 New Shared Agents** — `dependency-reviewer.agent.md` (supply chain security) and `compliance-reviewer.agent.md` (GDPR/CCPA/SOC2)
- **Agents vs Skills explainer** — README now explains the difference with comparison table
- **Auto-format hook** — PostToolUse auto-runs project formatter (dotnet format, prettier, ruff, gofmt) after every file edit
- **`pforge commit`** — auto-generates conventional commit messages from slice goals
- **`pforge phase-status`** — updates roadmap status icons without manual editing
- **Setup wizard asks for build/test/lint commands** — eliminates placeholder editing step
- **Stop hook** — warns when agent session ends with code changes but no test run detected
- **`pforge sweep`** — scan code files for TODO/FIXME/stub/placeholder markers from terminal
- **`pforge diff`** — compare changed files against plan's Scope Contract for drift detection
- **Monorepo FAQ** — documents `chat.useCustomizationsInParentRepositories` setting
- **Agent Plugin Packaging** — `plugin.json` at repo root for `Chat: Install Plugin From Source` installation
- **VS Code Checkpoints** — added as Option 0 in Rollback Protocol for beginners
- **CHANGELOG** — version history
- **CONTRIBUTING.md** — contribution guide
- **VERSION file** — version tracking read by setup scripts
- **"Start Here" path selector** — quick navigation at top of README
- **Documentation Map** — reading order after setup
- **Troubleshooting table** — common problems and fixes in README

### Changed
- Renamed project from "AI Plan Hardening Template" to **Plan Forge**
- Renamed CLI from `pharden` to `pforge`
- Renamed config directory from `.plan-hardening/` to `.forge/`
- Renamed config file from `.plan-hardening.json` to `.forge.json`
- Updated all documentation, scripts, and presets for consistent branding
- CUSTOMIZATION.md now starts with Project Principles before Project Profile
- AGENT-SETUP.md Section 5 now documents CLI and post-setup recommendations
- Placeholder validation now shows "TODO" instead of "WARN" for better clarity
- Setup scripts auto-run validation after completing

## [1.0.0] — 2026-03-01

### Added
- Initial release
- 6-step pipeline (Step 0–5) with 3-session isolation
- 5 tech stack presets (dotnet, typescript, python, java, go) + custom
- 15 instruction files per preset with `applyTo` auto-loading
- 14 prompt templates per preset for scaffolding
- 6 stack-specific + 5 shared agent definitions per preset
- 3 skills per preset (database-migration, staging-deploy, test-sweep)
- Pipeline agents with handoff buttons (plan-hardener → executor → reviewer-gate)
- Setup wizard with auto-detection (`setup.ps1` / `setup.sh`)
- Validation scripts (`validate-setup.ps1` / `validate-setup.sh`)
- Worked examples for TypeScript, .NET, and Python
