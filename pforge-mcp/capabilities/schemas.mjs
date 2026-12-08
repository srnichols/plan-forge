/**
 * Plan Forge — CLI Schema and Config Schema
 *
 * Extracted from capabilities.mjs (Phase-51 Slice 2) to reduce module size.
 * These are re-exported by capabilities.mjs as part of the public surface.
 *
 * @module capabilities/schemas
 */
import { DEFAULT_GROK_ADDIN_MODEL, DEFAULT_QUORUM_MODELS, DEFAULT_QUORUM_REVIEWER_MODEL } from "../orchestrator/constants.mjs";

// ─── CLI Schema ───────────────────────────────────────────────────────

export const CLI_SCHEMA = {
  commands: {
    smith: { description: "Diagnose environment + setup health", args: [], flags: {}, examples: ["pforge smith"] },
    check: { description: "Validate setup files", args: [], flags: {}, examples: ["pforge check"] },
    status: { description: "Show phase status from roadmap", args: [], flags: {}, examples: ["pforge status"] },
    eval: {
      description: "Export offline evaluation artifacts from Plan Forge run results",
      subcommands: {
        export: {
          description: "Export one Foundry-compatible JSONL row per slice without network access",
          args: [],
          flags: {
            "--format": {
              type: "string",
              enum: ["foundry-jsonl"],
              default: "foundry-jsonl",
              description: "Output format",
            },
            "--run": { type: "string", default: "latest", description: "Run directory id, or latest" },
            "--out": { type: "path", description: "Write JSONL to this workspace-relative file; otherwise print to stdout" },
            "--include-content": {
              type: "boolean",
              default: false,
              description: "Include redacted, truncated plan query and last-attempt worker stdout response",
            },
          },
          examples: [
            "pforge eval export --format foundry-jsonl --run latest",
            "pforge eval export --run latest --out .forge/evals/latest.jsonl --include-content",
          ],
        },
      },
      examples: ["pforge eval export --run latest"],
    },
    foundry: {
      description: "Optional Microsoft Foundry observability registration and advisory evaluation commands",
      subcommands: {
        register: {
          description: "Preview or apply an external-agent registration; defaults to dry-run",
          args: [],
          flags: {
            "--dry-run": { type: "boolean", default: true, description: "Print the redacted request without sending it" },
            "--apply": { type: "boolean", default: false, description: "Send the registration request" },
          },
          examples: [
            "pforge foundry register",
            "pforge foundry register --apply",
          ],
        },
        eval: {
          description: "Run an advisory evaluation over exported slice query/response rows",
          args: [],
          flags: {
            "--run": { type: "string", default: "latest", description: "Plan Forge run directory id, or latest" },
            "--include-content": {
              type: "boolean",
              default: false,
              description: "Explicitly permit redacted query/response egress for quality evaluation",
            },
            "--fail-on-fail": { type: "boolean", default: false, description: "Return non-zero when a completed evaluation has failed rows" },
          },
          examples: [
            "pforge foundry eval --run latest --include-content",
            "pforge foundry eval --run latest --include-content --fail-on-fail",
          ],
        },
      },
      examples: ["pforge foundry register --dry-run"],
    },
    cost: {
      description: "Print actual model cost and the bounded outcome scorecard from recent run artifacts",
      args: [],
      flags: {
        "--scorecard": { type: "boolean", description: "Print only the outcome scorecard" },
        "--runs": { type: "number", description: "Recent run directories to include (default: 20, max: 100)" },
      },
      examples: ["pforge cost", "pforge cost --scorecard", "pforge cost --scorecard --runs 50"],
    },
    sweep: { description: "Scan for TODO/FIXME markers", args: [], flags: {}, examples: ["pforge sweep"] },
    "new-phase": {
      description: "Create a new phase plan + roadmap entry",
      args: [{ name: "name", type: "string", required: true, description: "Phase name (e.g., user-auth)" }],
      flags: { "--dry-run": { type: "boolean", description: "Preview without creating" } },
      examples: ["pforge new-phase user-auth", "pforge new-phase user-auth --dry-run"],
    },
    branch: {
      description: "Create git branch from plan's Branch Strategy",
      args: [{ name: "plan", type: "path", required: true }],
      flags: { "--dry-run": { type: "boolean" } },
      examples: ["pforge branch docs/plans/Phase-1-AUTH-PLAN.md"],
      note: "CLI-only — not available as MCP tool. Use via terminal.",
    },
    commit: {
      description: "Auto-generate conventional commit from slice goal",
      args: [
        { name: "plan", type: "path", required: true },
        { name: "slice", type: "number", required: true },
      ],
      flags: { "--dry-run": { type: "boolean" } },
      examples: ["pforge commit docs/plans/Phase-1.md 2"],
      note: "CLI-only — not available as MCP tool.",
    },
    "phase-status": {
      description: "Update phase status in DEPLOYMENT-ROADMAP.md",
      args: [
        { name: "plan", type: "path", required: true },
        { name: "status", type: "string", required: true, enum: ["planned", "in-progress", "complete", "paused"] },
      ],
      flags: {},
      examples: ["pforge phase-status docs/plans/Phase-1.md complete"],
      note: "CLI-only — not available as MCP tool.",
    },
    diff: {
      description: "Compare changes against plan's Scope Contract",
      args: [{ name: "plan", type: "path", required: true }],
      flags: {},
      examples: ["pforge diff docs/plans/Phase-1-AUTH-PLAN.md"],
    },
    analyze: {
      description: "Cross-artifact consistency scoring (0-100); with --quorum or --models, a multi-model review of a plan or source file",
      args: [{ name: "plan", type: "path", required: true }],
      flags: {
        "--quorum": { type: "boolean|string", description: "Multi-model review instead of the score; --quorum=<preset> picks power, speed or power-gov" },
        "--models": { type: "string", description: "Comma-separated model list for the multi-model review (implies --quorum)" },
        "--mode": { type: "string", enum: ["plan", "file"], description: "Default: plan for .md/.markdown, file otherwise. File mode needs --quorum" },
      },
      examples: [
        "pforge analyze docs/plans/Phase-1-AUTH-PLAN.md",
        "pforge analyze docs/plans/Phase-1-AUTH-PLAN.md --quorum=power",
        "pforge analyze src/services/billing.ts --quorum",
      ],
    },
    diagnose: {
      description: "Multi-model bug investigation of a source file — root causes and fix recommendations",
      args: [{ name: "file", type: "path", required: true }],
      flags: {
        "--models": { type: "string", description: "Comma-separated model list override" },
        "--quorum": { type: "string", description: "--quorum=<preset> picks power, speed or power-gov" },
      },
      examples: ["pforge diagnose src/services/billing.ts", "pforge diagnose src/auth/token-validator.ts --models grok-4.7,claude-sonnet-5.5"],
    },
    "run-plan": {
      description: "Execute a hardened plan automatically or interactively",
      args: [{ name: "plan", type: "path", required: true }],
      flags: {
        "--estimate": { type: "boolean", description: "Cost prediction only" },
        "--assisted": { type: "boolean", description: "Human codes, orchestrator validates gates" },
        "--model": { type: "string", description: "Model override (e.g., claude-sonnet-5.5)" },
        "--resume-from": { type: "number", description: "Skip completed slices, resume from N" },
        "--dry-run": { type: "boolean", description: "Parse and validate without executing" },
        "--quorum": { type: "boolean|auto", description: "Force quorum on all slices, or 'auto' for threshold-based" },
        "--quorum-threshold": { type: "number", description: "Override complexity threshold (1-10, default: 6)" },
      },
      examples: [
        "pforge run-plan docs/plans/Phase-1.md",
        "pforge run-plan docs/plans/Phase-1.md --estimate",
        "pforge run-plan docs/plans/Phase-1.md --assisted",
        "pforge run-plan docs/plans/Phase-1.md --model claude-sonnet-5.5",
        "pforge run-plan docs/plans/Phase-1.md --resume-from 3",
        "pforge run-plan docs/plans/Phase-1.md --quorum",
        "pforge run-plan docs/plans/Phase-1.md --quorum=auto",
        "pforge run-plan docs/plans/Phase-1.md --quorum=auto --quorum-threshold 8",
        "pforge run-plan docs/plans/Phase-1.md --estimate --quorum",
      ],
    },
    ext: {
      description: "Extension management",
      subcommands: {
        search: { description: "Search extension catalog", args: [{ name: "query", type: "string", required: false }] },
        add: { description: "Install extension", args: [{ name: "name", type: "string", required: true }] },
        info: { description: "Extension details", args: [{ name: "name", type: "string", required: true }] },
        list: { description: "List installed extensions", args: [] },
        remove: { description: "Remove extension", args: [{ name: "name", type: "string", required: true }] },
      },
      examples: ["pforge ext search azure", "pforge ext add azure-infrastructure", "pforge ext list"],
    },
    config: {
      description: "Read or write settable keys in .forge.json (v2.56.0+). Writes are atomic (tmp + rename). Use this instead of editing .forge.json by hand for schema-validated keys.",
      subcommands: {
        get: { description: "Read a value", args: [{ name: "key", type: "string", required: true }] },
        set: { description: "Write a value", args: [{ name: "key", type: "string", required: true }, { name: "value", type: "string", required: true }] },
        list: { description: "Show all settable keys and their current values", args: [] },
      },
      settableKeys: {
        "update-source": {
          jsonKey: "updateSource",
          allowed: ["auto", "github-tags", "local-sibling"],
          default: "auto",
          description: "Where `pforge update` pulls template bytes from. `auto` picks the newer of sibling clone and GitHub tag; `github-tags` ignores siblings; `local-sibling` always uses ../plan-forge (contributor workflow).",
        },
      },
      examples: [
        "pforge config get update-source",
        "pforge config set update-source github-tags",
        "pforge config list",
      ],
    },
    update: {
      description: "Update framework files from Plan Forge source. v2.56.0+ auto-selects source: picks newer of local sibling clone and latest GitHub tag (configurable via `updateSource` in .forge.json: auto|github-tags|local-sibling). Use `pforge self-update` to force-pull the latest GitHub release. Never clone the Plan Forge repo just to run an update — that's the first-time install path.",
      args: [{ name: "source", type: "path", required: false, description: "Optional explicit Plan Forge source path. Leave empty to use auto-mode." }],
      flags: {
        "--dry-run": { type: "boolean", description: "Preview changes without writing" },
        "--from-github": { type: "boolean", description: "Force GitHub tagged release source (ignore sibling clone)" },
        "--tag": { type: "string", description: "Specific tag to pull (e.g. v2.56.0); implies --from-github" },
        "--allow-dev": { type: "boolean", description: "Bypass the -dev-over-clean-release refusal guard" },
      },
      examples: [
        "pforge update                  # auto: newer of sibling or latest tag (v2.56.0+)",
        "pforge update --dry-run        # preview only, no writes",
        "pforge update --from-github    # force GitHub release source",
        "pforge self-update             # alias for latest GitHub release, overwrites existing install",
      ],
    },
    incident: {
      description: "Capture an incident — record description, severity, affected files, and optional resolution time for MTTR tracking",
      args: [{ name: "description", type: "string", required: true, description: "Short description of the incident" }],
      flags: {
        "--severity": { type: "string", enum: ["low", "medium", "high", "critical"], description: "Incident severity (default: medium)" },
        "--files": { type: "string", description: "Comma-separated list of affected file paths" },
        "--resolved-at": { type: "string", description: "ISO 8601 resolution timestamp for MTTR calculation (e.g., 2024-01-01T02:30:00Z)" },
      },
      examples: [
        'pforge incident "API latency spike on /checkout"',
        'pforge incident "Database connection pool exhausted" --severity high',
        'pforge incident "Deploy failed" --severity critical --files src/deploy.ts,infra/k8s.yaml',
        'pforge incident "Resolved: API latency" --resolved-at 2024-01-01T02:30:00Z',
      ],
    },
    triage: {
      description: "Triage open alerts — rank incidents and drift violations by priority (severity × recency). Read-only.",
      args: [],
      flags: {
        "--min-severity": { type: "string", enum: ["low", "medium", "high", "critical"], description: "Minimum severity to include (default: low)" },
        "--max": { type: "number", description: "Maximum number of alerts to return (default: 20)" },
      },
      examples: [
        "pforge triage",
        "pforge triage --min-severity high",
        "pforge triage --min-severity medium --max 10",
      ],
    },
    runbook: {
      description: "Generate a human-readable operational runbook from a hardened plan file — includes slices, scope, gates, and recent incidents",
      args: [{ name: "plan", type: "path", required: true, description: "Path to the plan file (e.g., docs/plans/Phase-1-AUTH-PLAN.md)" }],
      flags: {
        "--no-incidents": { type: "boolean", description: "Exclude recent incidents from the runbook" },
      },
      examples: [
        "pforge runbook docs/plans/Phase-1-AUTH-PLAN.md",
        "pforge runbook docs/plans/Phase-1-AUTH-PLAN.md --no-incidents",
      ],
    },
    // ─── LiveGuard CLI commands (v2.27+) ───
    drift: {
      description: "Score codebase against architecture guardrails — track drift over time",
      args: [],
      flags: { "--threshold": { type: "number", description: "Minimum acceptable score (default 70)" } },
      examples: ["pforge drift", "pforge drift --threshold 80"],
    },
    "deploy-log": {
      description: "Record a deployment — version, deployer, optional notes, slice ref",
      args: [{ name: "version", type: "string", required: true }],
      flags: {
        "--notes": { type: "string", description: "Deployment notes" },
        "--slice": { type: "string", description: "Related slice reference" },
      },
      examples: ["pforge deploy-log 2.52.1", "pforge deploy-log 2.52.1 --notes \"packaging hotfix\""],
    },
    "secret-scan": {
      description: "Scan recent commits for leaked secrets using Shannon entropy analysis",
      args: [],
      flags: { "--depth": { type: "number", description: "Number of commits to scan (default 20)" } },
      examples: ["pforge secret-scan", "pforge secret-scan --depth 50"],
    },
    "env-diff": {
      description: "Compare environment variable keys across .env files — detect missing keys",
      args: [],
      flags: {},
      examples: ["pforge env-diff"],
    },
    "regression-guard": {
      description: "Run validation gates from plan files — guard against regressions when files change",
      args: [],
      flags: {},
      examples: ["pforge regression-guard"],
    },
    hotspot: {
      description: "Identify git churn hotspots — most frequently changed files",
      args: [],
      flags: { "--top": { type: "number", description: "Top N files (default 20)" } },
      examples: ["pforge hotspot", "pforge hotspot --top 10"],
    },
    "dep-watch": {
      description: "Dependency vulnerability + freshness watcher",
      args: [],
      flags: {},
      examples: ["pforge dep-watch"],
    },
    "fix-proposal": {
      description: "Generate a fix-proposal plan for a drift or incident finding",
      args: [{ name: "finding-id", type: "string", required: true }],
      flags: {},
      examples: ["pforge fix-proposal drift-2026-04-19-001"],
    },
    "quorum-analyze": {
      description: "Assemble a quorum analysis prompt from LiveGuard data for multi-model dispatch",
      args: [],
      flags: {},
      examples: ["pforge quorum-analyze"],
    },
    "health-trend": {
      description: "Health trend analysis — drift, cost, incidents, model performance over time",
      args: [],
      flags: { "--window": { type: "string", description: "Time window (7d, 30d, 90d; default 30d)" } },
      examples: ["pforge health-trend", "pforge health-trend --window 7d"],
    },
    "org-rules": {
      description: "Export org custom instructions from .github/instructions/ for GitHub org settings",
      args: [{ name: "subcommand", type: "string", required: true, enum: ["export"] }],
      flags: {
        "--format": { type: "string", enum: ["github"], description: "Output format" },
        "--output": { type: "path", description: "Write to file instead of stdout" },
      },
      examples: ["pforge org-rules export", "pforge org-rules export --output org-rules.md"],
    },
    // ─── Version + release CLI (v2.33+) ───
    "self-update": {
      description: "Check for and install the latest Plan Forge release from GitHub",
      args: [],
      flags: {
        "--force": { type: "boolean", description: "Skip prompts" },
        "--dry-run": { type: "boolean", description: "Show what would happen" },
      },
      examples: ["pforge self-update", "pforge self-update --dry-run"],
    },
    "version-bump": {
      description: "Update VERSION, package.json, docs/README/ROADMAP version badges",
      args: [{ name: "version", type: "string", required: true }],
      flags: {},
      examples: ["pforge version-bump 2.53.0"],
    },
    "pending": {
      description: "List, diff, apply or discard guidance updates pforge update saved in .forge/update-pending/ instead of overwriting your edits",
      args: [
        { name: "subcommand", type: "string", required: false, enum: ["list", "diff", "apply", "discard"] },
        { name: "path", type: "string", required: false },
      ],
      flags: {
        "--all": { type: "boolean", description: "apply/discard every pending update" },
        "--yes": { type: "boolean", description: "Make the change (apply/discard are dry runs without it)" },
      },
      examples: ["pforge pending", "pforge pending diff .github/instructions/git-workflow.instructions.md", "pforge pending apply --all --yes"],
    },
    "migrate-memory": {
      description: "Merge legacy *-history.json ledgers into canonical .jsonl siblings (idempotent)",
      args: [],
      flags: { "--dry-run": { type: "boolean", description: "Preview without modifying files" } },
      examples: ["pforge migrate-memory", "pforge migrate-memory --dry-run"],
    },
    "drain-memory": {
      description: "Drain pending OpenBrain queue records via the local MCP server REST endpoint",
      args: [],
      flags: {},
      examples: ["pforge drain-memory"],
    },
    // ─── Testbed CLI (v2.52+) ───
    "testbed-happypath": {
      description: "Run all happy-path testbed scenarios sequentially with aggregated pass/fail summary",
      args: [],
      flags: {
        "--dry-run": { type: "boolean", description: "List scenarios without executing" },
        "--testbed-path": { type: "path", description: "Path to the testbed repository" },
      },
      examples: ["pforge testbed-happypath", "pforge testbed-happypath --dry-run"],
    },
    // ─── Generic MCP proxy (v2.53+) ───
    "mcp-call": {
      description: "Invoke any MCP tool by name via the local MCP server on :3100 — covers tools without dedicated CLI wrappers",
      args: [{ name: "tool", type: "string", required: true, description: "Tool name (e.g., forge_crucible_list or crucible-list)" }],
      flags: {
        "--json": { type: "string", description: "JSON payload to send as params" },
      },
      examples: [
        "pforge mcp-call forge_crucible_list",
        "pforge mcp-call forge_bug_register --json '{\"severity\":\"high\",\"title\":\"x\"}'",
        "pforge mcp-call crucible-submit --title=\"Pagination\" --description=\"...\"",
      ],
    },
    // ─── OpenBrain L3 memory helpers (v3.6.0; brain test/replay receipt fix in v3.6.1) ───
    brain: {
      description: "OpenBrain (L3 memory) helpers — local config check, install hint, round-trip self-test, and replay of capture-only records",
      args: [
        { name: "subcommand", type: "string", required: true, description: "One of: status, hint, test, replay" },
        { name: "source", type: "string", required: false, description: "(replay only) Path to a .jsonl queue file, a single .md file, or a directory of .md files" },
      ],
      flags: {
        "--ping": { type: "boolean", description: "(status only) Probe the OpenBrain endpoint after local config check" },
        "--dry-run": { type: "boolean", description: "(replay only) Preview records without sending to OpenBrain" },
        "--project": { type: "string", description: "(replay only) Override project tag (defaults to .forge.json projectName or 'plan-forge')" },
        "--rate": { type: "number", description: "(replay only) Rate-limit between sends in milliseconds" },
        "--max": { type: "number", description: "(replay only) Cap on number of records to replay" },
      },
      examples: [
        "pforge brain status",
        "pforge brain status --ping",
        "pforge brain hint",
        "pforge brain test",
        "pforge brain replay .forge/openbrain-queue.jsonl",
        "pforge brain replay docs/plans/Phase-X-PLAN.md --dry-run",
      ],
    },
    tour: {
      description: "Guided walkthrough of your installed Plan Forge files",
      args: [],
      flags: {},
      examples: ["pforge tour"],
    },
    help: { description: "Show help", args: [], flags: {}, examples: ["pforge help"] },
  },
  server: {
    description: "MCP server commands (run directly with node)",
    commands: {
      start: { description: "Start MCP server (stdio + Express + WebSocket)", command: "node pforge-mcp/server.mjs" },
      "dashboard-only": { description: "Start dashboard + REST API without MCP stdio", command: "node pforge-mcp/server.mjs --dashboard-only" },
    },
  },
};

// ─── Config Schema ────────────────────────────────────────────────────

export const CONFIG_SCHEMA = {
  $schema: "http://json-schema.org/draft-07/schema#",
  title: ".forge.json",
  description:
    "Plan Forge configuration. The optional local OpenAI-compatible provider uses " +
    "PFORGE_LOCAL_BASE_URL (default http://127.0.0.1:11434/v1), optional " +
    "PFORGE_LOCAL_API_KEY, and PFORGE_LOCAL_TIMEOUT_MS (default 300000 ms). " +
    "These provider values are environment variables, not persisted .forge.json keys.",
  type: "object",
  properties: {
    pipelineVersion: { type: "string", description: "Pipeline version", default: "2.0" },
    templateVersion: { type: "string", description: "Plan Forge template version" },
    projectName: { type: "string", description: "Project name (used for OpenBrain memory scoping)" },
    preset: { type: "string", enum: ["dotnet", "typescript", "python", "java", "go", "swift", "rust", "php", "azure-iac", "custom"] },
    azure: {
      type: "object",
      description: "Azure OpenAI and Microsoft Foundry authentication configuration",
      properties: {
        entraScope: {
          type: "string",
          default: "https://cognitiveservices.azure.com/.default",
          description:
            "Microsoft Entra token scope for Azure inference. The default is for Azure OpenAI resource endpoints; " +
            "use https://ai.azure.com/.default for Foundry resource or project endpoints when required.",
        },
      },
    },
    pricing: {
      type: "object",
      description: "Operator-owned provider pricing overrides",
      properties: {
        azureRouter: {
          type: "object",
          description:
            "Azure model-router input-token fee. The dated null default means the official public fee " +
            "was unavailable during verification, so estimated cost reports mark the fee unknown.",
          properties: {
            inputFeePerMTokens: {
              type: ["number", "null"],
              minimum: 0,
              default: null,
              description: "Router fee in USD per one million input tokens; null preserves unknown attribution.",
            },
            asOf: {
              type: "string",
              format: "date",
              default: "2026-12-07",
              description: "Date on which the configured router fee was verified.",
            },
          },
        },
      },
    },
    agents: { type: "array", items: { type: "string", enum: ["claude", "cursor", "codex"] }, description: "Configured agent adapters" },
    modelRouting: {
      type: "object",
      properties: {
        execute: { type: "string", description: "Model for slice execution" },
        review: { type: "string", description: "Model for reviews" },
        default: {
          type: "string",
          description: "Advisory list — any key in cost-service MODEL_PRICING is accepted at runtime; loadModelRouting() does not validate against this enum.",
          enum: ["auto", "claude-opus-5.5", "claude-sonnet-5.5", "claude-fable-5.1", "claude-fable-5", "claude-sonnet-5", "claude-haiku-4.5", "gpt-6-astra", "gpt-6.1-sol", "gpt-6-sol", "gpt-6-luna", "gpt-5.6-sol", "gpt-5.6-luna", "gpt-5.3-codex", "gemini-3.8-flash", "grok-4.7", "grok-4.6", "kimi-k3", "mai-code-1.1-flash"],
          default: "auto",
        },
      },
    },
    maxParallelism: { type: "number", default: 3, minimum: 1, maximum: 10, description: "Max concurrent parallel slices" },
    maxRetries: { type: "number", default: 1, minimum: 0, maximum: 5, description: "Gate failure retry attempts" },
    toolProfiles: { type: ["string", "array"], items: { type: "string", enum: ["core", "bugs", "liveguard", "tempering", "crucible", "memory", "code-intel", "team", "full"] }, default: ["core"], description: "Which MCP tool profiles the server lists at start. 'core' (plan execution, status, cost, search, diagnostics) is always listed; agents load more with forge_tool_profile. 'full' lists every tool. Env override: PFORGE_TOOL_PROFILE=bugs,liveguard." },
    gateRunner: { type: "string", enum: ["host", "devcontainer"], default: "host", description: "Where validation gates run. 'devcontainer' runs each gate inside the project's Dev Container (devcontainer exec), so gates use the toolchain in .devcontainer/devcontainer.json; the container starts once per run and the gate tool preflight checks inside it. Needs the Dev Containers CLI (npm install -g @devcontainers/cli) and Docker; PFORGE_DEVCONTAINER_CLI points at a specific CLI." },
    gatePreflight: { type: "string", enum: ["warn", "block", "off"], default: "warn", description: "Before a run, check that every validation gate's tools are installed (on PATH or in node_modules/.bin). warn: print the missing ones; block: refuse to start; off: skip. A gate that fails because its command is not installed is reported as gate-unrunnable and not retried." },
    gateAllowedPrefixes: { type: "array", items: { type: "string" }, default: [], description: "Extra commands a validation gate may start with, beyond the built-in list (npm, node, pytest, Invoke-Pester and the like). An entry is a command (\"helm\") or a command and subcommand (\"terraform validate\", \"az bicep\"), so a project can allow the read-only part of a tool and not the rest. Matching is case-insensitive and reads the start of the gate line. This is not a sandbox: the built-in list already admits bash, node, npx and rm, each of which can run anything. The regression guard also refuses a short list of destructive patterns (rm -rf /, mkfs, dd to a device) whatever is listed; a run's own gates are not checked against it. Up to 100 entries of one to three plain words; an entry with shell syntax is ignored." },
    resumeOnRetry: { type: "boolean", default: true, description: "A slice retry resumes the worker's previous session (Copilot CLI --session-id, SDK resumeSession) instead of starting cold, so it keeps the context it already built. A failed resume starts a fresh session. Env override: PFORGE_RESUME_ON_RETRY=0|1." },
    maxRunHistory: { type: "number", default: 50, minimum: 1, description: "Max run directories to retain" },
    maxRunAgeDays: { type: "number", default: 30, minimum: 1, description: "Max age of a run directory in days; runs are pruned when they fail EITHER this or maxRunHistory" },
    runIsolation: { type: "string", enum: ["branch", "none"], default: "branch", description: "Auto-mode runs work on their own pforge/run/<plan>-<time> branch, so a failed slice never lands on your branch. \"none\" runs on the current branch. Env override: PFORGE_RUN_ISOLATION." },
    runIntegration: { type: "string", enum: ["fast-forward", "pull-request", "none"], default: "fast-forward", description: "What happens to the run branch when every slice passes: fast-forward your branch to it, push it and open a pull request (needs gh and an origin remote), or leave it for you to merge." },
    draftPullRequest: { type: "boolean", default: true, description: "With runIntegration \"pull-request\", open the pull request as a draft." },
    impactGate: {
      type: "object",
      description: "After a slice's own gate passes, run the tests related to the files it changed (changed tests, tests named after changed files, Lattice blast radius). Also accepts a mode string.",
      properties: {
        mode: { type: "string", enum: ["block", "warn", "off"], default: "block", description: "block: a failing related test fails the slice; warn: record it only; off: skip." },
        command: { type: "string", description: "Test command with a {files} placeholder, for stacks Plan Forge cannot detect (e.g. \"bundle exec rspec {files}\"). Detected: vitest, jest, pytest, go test, dotnet test." },
        maxTests: { type: "number", default: 40, minimum: 1, description: "Most related test files run per slice." },
      },
    },
    permissions: {
      type: "object",
      description: "Worker permission decisions for request kinds the SDK does not pre-classify.",
      properties: {
        unknownKinds: {
          type: "string",
          enum: ["reject", "approve"],
          default: "reject",
          description: "Default decision for unrecognised SDK permission request kinds. 'reject' is fail-closed; 'approve' is an explicit compatibility opt-in.",
        },
      },
    },
    scope: {
      type: "object",
      description: "Slice scope enforcement. Forbidden-path hits fail in every mode.",
      properties: {
        enforce: {
          type: "string",
          enum: ["off", "warn", "strict"],
          default: "warn",
          description: "off: preserve the legacy all-outside-scope check; warn: preserve pass/fail and record mixed violations; strict: fail every path outside scope plus allowExtra.",
        },
        allowExtra: {
          type: "array",
          items: { type: "string" },
          default: ["**/package-lock.json", "**/pnpm-lock.yaml", "**/yarn.lock"],
          description: "Repo-relative globs accepted in addition to each slice's [scope:] list. They are not a replacement for declared feature scope.",
        },
      },
    },
    telemetry: {
      type: "object",
      description: "OpenTelemetry correlation identity. Prompt and completion capture is intentionally unsupported.",
      properties: {
        agentId: {
          type: "string",
          description: "Stable gen_ai.agent.id for external trace registration. Defaults at runtime to plan-forge/<projectName>.",
          default: "plan-forge/<projectName>",
        },
      },
    },
    foundry: {
      type: "object",
      description: "Optional Microsoft Foundry external-agent registration and evaluation. Disabled and offline by default.",
      properties: {
        enabled: {
          type: "boolean",
          default: false,
          description: "Explicit opt-in for Foundry commands; false prevents every adapter request.",
        },
        projectEndpoint: {
          type: "string",
          format: "uri",
          description: "Foundry project endpoint, for example https://RESOURCE.services.ai.azure.com/api/projects/PROJECT.",
        },
        agentName: {
          type: "string",
          description: "External-agent registration name; defaults from projectName when omitted.",
        },
        agentDescription: {
          type: "string",
          description: "Human-readable external-agent registration description.",
        },
        evaluationModel: {
          type: "string",
          description: "Azure OpenAI deployment used by the coherence evaluator. Environment fallbacks: FOUNDRY_EVALUATION_MODEL, AZURE_AI_MODEL_DEPLOYMENT_NAME.",
        },
        requestTimeoutMs: {
          type: "number",
          minimum: 1,
          default: 30000,
          description: "Per-request Foundry HTTP timeout.",
        },
        pollIntervalMs: {
          type: "number",
          minimum: 1,
          default: 5000,
          description: "Evaluation status polling interval.",
        },
        pollTimeoutMs: {
          type: "number",
          minimum: 1,
          default: 600000,
          description: "Maximum evaluation polling duration.",
        },
      },
    },
    quorum: {
      type: "object",
      description: "Multi-model consensus configuration (v2.5; models refreshed 2026-09-30)",
      properties: {
        enabled: { type: "boolean", default: false, description: "Master switch for quorum mode" },
        auto: { type: "boolean", default: true, description: "When enabled, only quorum high-complexity slices" },
        threshold: { type: "number", default: 5, minimum: 1, maximum: 10, description: "Complexity score threshold for auto mode (raised 3→5 on 2026-05-21 — threshold=3 was triggering quorum on ~89% of slices)" },
        preset: { type: "string", enum: ["speed", "power", "power-gov", "false"], description: "Optional named preset (overrides models/threshold/reviewerModel). Equivalent to CLI --quorum=<name>." },
        models: { type: "array", items: { type: "string" }, default: [...DEFAULT_QUORUM_MODELS], description: "Models for dry-run fan-out (used when no preset is selected)" },
        reviewerModel: { type: "string", default: DEFAULT_QUORUM_REVIEWER_MODEL, description: "Model for synthesis review" },
        dryRunTimeout: { type: "number", default: 300000, description: "Timeout per dry-run worker (ms)" },
        strictAvailability: { type: "boolean", default: false, description: "When true, fast-fail (exit 2) if any configured model is unavailable. When false (default), drop unavailable models and continue if ≥1 remain" },
        includeGrok: { type: ["boolean", "string"], enum: [false, true, "api", "cli"], default: false, description: `Additively append a Grok member to the quorum (${DEFAULT_GROK_ADDIN_MODEL} by default). 'api'/true = Copilot-served on Copilot hosts with xAI API fallback when XAI_API_KEY is set; 'cli' = Grok Build CLI (flat subscription). Purely additive — never removes existing members; no-op when no route is available. CLI equivalents: --with-grok / --with-grok-cli.` },
        grokModel: { type: "string", default: DEFAULT_GROK_ADDIN_MODEL, description: `Model used for the includeGrok add-in member (default: flagship ${DEFAULT_GROK_ADDIN_MODEL}).` },
      },
    },
    extensions: { type: "array", items: { type: "string" }, description: "Installed extensions" },
    routing: {
      type: "object",
      description: "Worker routing switches",
      properties: {
        grokCli: { type: "string", enum: ["off", "auto", "prefer"], default: "auto", description: "Route Grok-servable models through the Grok Build CLI when 'prefer'. 'auto' (default) uses the CLI if available." },
        copilotSdk: { type: "string", enum: ["off", "prefer"], default: "prefer", description: "Route Copilot-servable models (gpt-*, Copilot Grok) through @github/copilot-sdk instead of spawning the Copilot CLI. Default 'prefer' (about a third cheaper per turn, falls back to the CLI if the SDK cannot start); 'off' always spawns the CLI." },
        autoTier: { type: "string", enum: ["complexity", "efficiency", "balance", "intelligence", "off"], default: "complexity", description: "For slices on model 'auto': run them on the Copilot SDK and let it pick the model for a tier. 'complexity' (default) maps the slice complexity score to efficiency (1-3), balance (4-6) or intelligence (7-10); a tier name fixes it; 'off' keeps auto slices on the Copilot CLI's default model." },
      },
    },
    hooks: {
      type: "object",
      description: "LiveGuard hook configuration (v2.29)",
      properties: {
        preDeploy: {
          type: "object",
          properties: {
            enabled: { type: "boolean", default: true, description: "Enable or disable the PreDeploy hook" },
            blockOnSecrets: { type: "boolean", default: true, description: "Block deploy when secrets detected" },
            warnOnEnvGaps: { type: "boolean", default: true, description: "Warn on env key gaps" },
            scanSince: { type: "string", default: "HEAD~1", description: "Git range for secret scan" },
          },
        },
        postSlice: {
          type: "object",
          properties: {
            silentDeltaThreshold: { type: "number", default: 5, description: "Drift delta below this is silent" },
            warnDeltaThreshold: { type: "number", default: 10, description: "Drift delta above this is a warning" },
            scoreFloor: { type: "number", default: 70, description: "Score below this triggers red warning" },
          },
        },
        preAgentHandoff: {
          type: "object",
          properties: {
            injectContext: { type: "boolean", default: true, description: "Inject LiveGuard context on session start" },
            runRegressionGuard: { type: "boolean", default: true, description: "Run regression guard on handoff" },
            cacheMaxAgeMinutes: { type: "number", default: 30, description: "Max cache age before re-running tools" },
            minAlertSeverity: { type: "string", default: "medium", description: "Minimum severity for injected alerts" },
          },
        },
      },
    },
    openclaw: {
      type: "object",
      description: "OpenClaw analytics bridge — optional POST on PreAgentHandoff (v2.29)",
      properties: {
        endpoint: { type: "string", description: "OpenClaw ingest endpoint URL" },
        apiKey: { type: "string", description: "API key (or use .forge/secrets.json OPENCLAW_API_KEY)" },
      },
    },
    // Phase-25 v2.57 inner-loop subsystems (all opt-in; existing users see no change)
    runtime: {
      type: "object",
      description: "Phase-25 v2.57 inner-loop runtime configuration (opt-in subsystems)",
      properties: {
        gateSynthesis: {
          type: "object",
          description: "Phase-25 L6 — adaptive gate synthesis from Tempering minima. Suggest-only by default; never mutates plans.",
          properties: {
            mode: { type: "string", enum: ["off", "suggest", "enforce"], default: "suggest", description: "off=silent, suggest=print advisory, enforce=track in .forge/gate-suggestions.jsonl (Phase-26)" },
            domains: { type: "array", items: { type: "string", enum: ["domain", "integration", "controller"] }, default: ["domain", "integration", "controller"], description: "Which Tempering profiles to emit suggestions for" },
          },
        },
        reviewer: {
          type: "object",
          description: "Phase-25 L4 — opt-in speed-quorum reviewer that scores slice diffs inside brain.gate-check. Advisory-only in v2.57.",
          properties: {
            enabled: { type: "boolean", default: false, description: "Master switch (opt-in)" },
            quorumPreset: { type: "string", enum: ["speed", "power"], default: "speed", description: "Which quorum preset to use (D5 default: speed)" },
            blockOnCritical: { type: "boolean", default: false, description: "When true, critical verdicts block the next slice. Advisory-only (false) in v2.57 per D6" },
            timeoutMs: { type: "number", default: 30000, minimum: 1, description: "Max time to wait for reviewer response" },
          },
        },
      },
    },
    brain: {
      type: "object",
      description: "Phase-25 L2/L4 memory subsystem configuration",
      properties: {
        federation: {
          type: "object",
          description: "Phase-25 L4-lite — cross-project read-only memory federation. Opt-in; absolute local paths only (D9).",
          properties: {
            enabled: { type: "boolean", default: false, description: "Master switch (opt-in)" },
            repos: { type: "array", items: { type: "string" }, default: [], description: "Absolute local repo paths. Relative paths and URL schemes (http/https/ssh/git) are rejected" },
          },
        },
      },
    },
  },
};
