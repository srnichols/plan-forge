#!/usr/bin/env bash
# pforge — CLI wrapper for the Plan Forge Pipeline
# Convenience commands for common pipeline operations.
# Every command shows the equivalent manual steps.

set -euo pipefail

# ─── Find repo root ───────────────────────────────────────────────────
find_repo_root() {
    local dir
    dir="$(pwd)"
    while [ "$dir" != "/" ]; do
        if [ -d "$dir/.git" ]; then
            echo "$dir"
            return 0
        fi
        dir="$(dirname "$dir")"
    done
    echo "ERROR: Not inside a git repository." >&2
    exit 2
}

REPO_ROOT="$(find_repo_root)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ─── Helpers ───────────────────────────────────────────────────────────

# ─── JSON reads (#297) ─────────────────────────────────────────────────
# Node is a Plan Forge prerequisite; Python is not. In Git Bash on Windows,
# the Python on PATH is usually the native Store build, which cannot open /c/... or
# /tmp/... paths, and grep rejects Perl regexes outside UTF-8 locales. File
# paths go in as separate arguments so MSYS converts them for node.exe.
# Prints the value at a dot path: strings as-is, booleans as true/false,
# objects and arrays as JSON; the fallback (default empty) when the value is
# missing or null, or the JSON cannot be read.
_PF_JSON_GET_JS='const fs = require("fs");
const [src, keyPath, fallback = ""] = process.argv.slice(1);
let value;
try {
  value = JSON.parse(fs.readFileSync(src === "-" ? 0 : src, "utf8"));
  for (const key of keyPath ? keyPath.split(".") : []) value = value == null ? undefined : value[key];
} catch { value = undefined; }
if (value === undefined || value === null) process.stdout.write(fallback);
else process.stdout.write(typeof value === "object" ? JSON.stringify(value) : String(value));'

# json_get <file> <dot.path> [fallback]
json_get() {
    if [ -f "$1" ]; then
        node -e "$_PF_JSON_GET_JS" "$1" "$2" "${3:-}" 2>/dev/null || printf '%s' "${3:-}"
    else
        printf '%s' "${3:-}"
    fi
}

# json_pick <dot.path> [fallback] — the same, reading JSON from stdin.
json_pick() {
    node -e "$_PF_JSON_GET_JS" - "$1" "${2:-}" 2>/dev/null || printf '%s' "${2:-}"
}

print_manual_steps() {
    local title="$1"; shift
    echo ""
    echo "Equivalent manual steps ($title):"
    local i=1
    for step in "$@"; do
        echo "  $i. $step"
        i=$((i + 1))
    done
    echo ""
}

# ─── .gitignore Manager (Issue #211) ───────────────────────────────────
# Seed/refresh a marker-delimited managed block in the consumer's .gitignore
# so runtime artifacts under .forge/ never get committed. Idempotent — user
# content outside the markers is preserved. Twin of setup.sh's
# pf_update_gitignore (and pforge.ps1's Update-PlanForgeGitignore).
pf_update_gitignore() {
    local repo_root="$1"
    local gitignore="$repo_root/.gitignore"
    local begin="# >>> plan-forge managed (do not edit between markers) >>>"
    local end="# <<< plan-forge managed <<<"
    local body
    body="${begin}
# Runtime / cache / telemetry produced by pforge — never commit.
# This block is refreshed by setup + 'pforge self-update'. Issue #211.
**/.forge/
.forge/secrets.json
pforge-mcp/node_modules/
pforge-mcp/cli-schema.json
pforge-mcp/.vitest-results.json
pforge-master/node_modules/
pforge-sdk/node_modules/
${end}"

    if [ -f "$gitignore" ]; then
        if grep -qF "$begin" "$gitignore"; then
            local tmp
            tmp="$(mktemp)"
            # The block goes in through the environment: BSD awk (macOS) refuses a newline in a -v value, and the
            # block has several lines (#427).
            PF_GI_BEGIN="$begin" PF_GI_END="$end" PF_GI_BODY="$body" awk '
              BEGIN { in_block = 0; begin = ENVIRON["PF_GI_BEGIN"]; end = ENVIRON["PF_GI_END"]; body = ENVIRON["PF_GI_BODY"] }
              {
                if (index($0, begin) == 1 && !in_block) { in_block = 1; print body; next }
                if (index($0, end) == 1 && in_block) { in_block = 0; next }
                if (!in_block) print
              }
            ' "$gitignore" > "$tmp"
            if ! cmp -s "$gitignore" "$tmp"; then
                mv "$tmp" "$gitignore"
                echo "  ✅ Refreshed plan-forge managed block in .gitignore"
            else
                rm -f "$tmp"
                echo "  ✓ .gitignore plan-forge block already current"
            fi
        else
            if [ -s "$gitignore" ] && [ -n "$(tail -c 1 "$gitignore")" ]; then
                echo "" >> "$gitignore"
            fi
            echo "" >> "$gitignore"
            printf "%s\n" "$body" >> "$gitignore"
            echo "  ✅ Appended plan-forge managed block to .gitignore"
        fi
    else
        printf "%s\n" "$body" > "$gitignore"
        echo "  ✅ Created .gitignore with plan-forge managed block"
    fi

    if [ -d "$repo_root/.git" ]; then
        local tracked
        tracked="$(cd "$repo_root" && git ls-files .forge 2>/dev/null | head -1)"
        if [ -n "$tracked" ]; then
            echo ""
            echo "⚠  Files under .forge/ are currently tracked by git but the managed"
            echo "   .gitignore now excludes them. Clean up with:"
            echo "     git rm -r --cached .forge"
            echo "     git commit -m \"chore(pforge): untrack .forge/ runtime artifacts\""
            echo ""
        fi
    fi
}

# Runs `npm install` in a package directory and says what happened. On failure it shows the end of npm's own
# output, which this script used to send to /dev/null, so "failed" never said why (#420). Twin of
# Install-NpmDependencies in pforge.ps1.
pf_npm_install() {
    local dir="$1" label="$2" log rc=0
    log="$(mktemp)"
    (cd "$dir" && npm install --loglevel=error) >"$log" 2>&1 || rc=$?
    if [[ $rc -eq 0 ]]; then
        echo "  ✅ npm install complete"
    else
        echo "  ⚠️  npm install failed (exit $rc) — run manually: cd $label && npm install"
        tail -n 8 "$log" | sed 's/^/     /'
    fi
    rm -f "$log"
}

# Installs the dependencies of one framework package (pforge-mcp or pforge-master) in a project, when it has a
# package.json. Update runs it for a package whose files it changed, and with --force for both even when it
# changed none. It used to return before the install whenever every file was current, so a project whose
# dependencies were wrong for another reason, such as a file: link an older installer left or an install that
# failed, was never repaired. Self-update's second pass runs with --force, so it could not repair it either (#428).
pf_install_framework_deps() {
    local root="$1" pkg="$2" heading="$2"
    [[ -f "$root/$pkg/package.json" ]] || return 0
    if [[ "$pkg" == pforge-mcp ]]; then heading="MCP"; fi
    echo ""
    echo "Installing $heading dependencies..."
    pf_npm_install "$root/$pkg" "$pkg"
}

# A framework package that has a package.json and no node_modules is what a failed install leaves behind. Update
# does not install when nothing changed, so it says how to.
pf_hint_missing_framework_deps() {
    local root="$1" pkg
    for pkg in pforge-mcp pforge-master; do
        if [[ -f "$root/$pkg/package.json" && ! -d "$root/$pkg/node_modules" ]]; then
            echo "  ⚠️  $pkg has no node_modules. Run 'pforge update --force' to install it, or: cd $pkg && npm install"
        fi
    done
}

show_help() {
    cat <<'EOF'

pforge — Plan Forge Pipeline CLI

COMMANDS:
  init              Bootstrap project with setup wizard (delegates to setup.sh)
  check             Validate setup (delegates to validate-setup.sh)
  status            Show all phases from DEPLOYMENT-ROADMAP.md with status
  new-phase <name>  Create a new phase plan file and add to roadmap
  branch <plan>     Create branch matching plan's declared Branch Strategy
  commit <plan> <N> Commit with conventional message from slice N's goal
  phase-status <plan> <status>  Update phase status in roadmap (planned|in-progress|complete|paused)
  sweep             Scan for TODO/FIXME/stub/placeholder markers in code files
  diff <plan>       Compare changed files against plan's Scope Contract
  ext install <p>   Install extension from path
  ext list          List installed extensions
  ext remove <name> Remove an installed extension
  ext publish <p>   Validate and generate catalog entry for publishing
  update [source]   Update framework files from Plan Forge source (keeps guidance files you edited)
                      Flags: --dry-run, --yes/-y (no prompt), --force (no prompt; re-apply the same version and reinstall dependencies), --overwrite-customized (replace edited guidance; backups kept)
  self-update       Check for and install the latest Plan Forge release from GitHub
                      Flags: --force (heal), --downgrade (with --force), --yes/-y, --dry-run, --verify (run check + smith after),
                             --overwrite-customized
  analyze <plan>    Cross-artifact analysis — requirement traceability, test coverage, scope compliance
                      Flags: --quorum[=<preset>] or --models m1,m2 (multi-model review, also of source files), --mode plan|file
  diagnose <file>   Multi-model bug investigation — root causes and fixes. Flags: --models m1,m2, --quorum=<preset>
  run-plan <plan>   Execute a hardened plan — spawn CLI workers, validate at every boundary, track tokens
  cost              Print token cost and verified-outcome scorecard. Flags: --scorecard, --runs <n>
  eval export       Export offline Foundry-evaluation JSONL. Flags: --run, --out, --include-content
  foundry register  Preview/apply an external-agent registration. Flags: --dry-run (default), --apply
  foundry eval      Run an advisory stored-response evaluation. Flags: --run, --include-content, --fail-on-fail
  org-rules export  Export org custom instructions from .github/instructions/ for GitHub org settings
  drift             Score codebase against architecture guardrail rules — track drift over time
  incident <desc>   Capture an incident — record description, severity, affected files, and optional resolvedAt for MTTR
  deploy-log <ver>  Record a deployment — log version, deployer, optional notes, and optional slice reference
  triage            Triage open alerts — rank incidents and drift violations by priority
  regression-guard  Run validation gates from plan files — guard against regressions when files change
  runbook <plan>    Generate an operational runbook from a hardened plan file
  hotspot           Identify git churn hotspots — most frequently changed files
  secret-scan       Scan recent commits for leaked secrets using Shannon entropy analysis
  env-diff          Compare environment variable keys across .env files — detect missing keys
  health-trend      Health trend analysis — drift, cost, incidents, model performance over time
  quorum-analyze    Assemble a quorum analysis prompt from LiveGuard data for multi-model dispatch
  testbed-happypath Run all happy-path testbed scenarios sequentially with aggregated pass/fail summary
  smith             Inspect your forge — environment, VS Code config, setup health, and common problems
  hammer-fm         Run Forge-Master hammer harness against a live dashboard (see: pforge hammer-fm --help)
  fm-session list              List active Forge-Master conversation sessions
  fm-session purge <id>        Purge a specific session (active + archive)
  fm-session purge --all       Purge all sessions
  fm-recall query <text>       Query the cross-session recall index (top-3 results)
  fm-recall rebuild            Rebuild the recall index from all fm-sessions
  timeline                     Unified chronological event timeline (hub-events, runs, bugs, forge-master, …)
    --window <15m|1h|6h|24h|7d|30d>  Time window (default: 24h)
    --source <name,...>               Comma-separated source filter
    --correlation <id>               Filter to a single correlationId thread
    --group-by <time|correlation>    Group mode (default: time)
    --limit <n>                      Max events (default: 100)
    --json                           Output raw JSON
  graph rebuild                Rebuild the knowledge graph snapshot
  graph stats                  Print node count by type from graph snapshot
  graph query [type]           Query the knowledge graph (phase, file, recent-changes, neighbors)
  patterns list [--since <iso>] List recurring patterns detected across plan runs
  lattice index [--since <sha>] Build or update the Lattice code-graph index
  lattice stat               Show Lattice index statistics
  lattice query [--query <q>] [--language <l>] [--kind <k>] [--limit <n>] Search the Lattice chunk index
  lattice callers <name> [--limit <n>] Find all callers of a symbol
  lattice blast <name|--id <id>> [--direction <callees|callers|both>] [--depth <n>] BFS call-graph traversal
  audit export      Export audit events from .forge/runs/ as JSONL or CSV
    --since <ISO>   Only events on or after this timestamp
    --until <ISO>   Only events on or before this timestamp
    --type <name>   Filter by event type (repeatable)
    --run <id>      Scope to a single run directory ID
    --format <fmt>  Output format: json (default, JSONL) or csv
  audit-loop        Run audit drain loop — discover bugs from the running system
    --auto          Respect config mode (off/auto/always); without this, always runs one drain
    --max=N         Override maximum rounds (default: 5)
    --dry-run       Show what would happen without triage side effects
    --env=ENV       Set environment (dev, staging; production is forbidden)
  github <sub>      Inspect the GitHub-native AI surface (status | doctor | metrics)
  team activity     Show recent shared Plan Forge runs from .forge/team-activity.jsonl
  sync-spaces       Push active plan, instructions, and tool catalog to a GitHub Copilot Space
  sync-memories     Generate .github/copilot-memory-hints.md from forge decisions (trajectory notes, auto-skills, brain)
  sync-instructions Generate .github/copilot-instructions.md from forge project context (profile, principles, config)
  version-bump <v>  Update VERSION, package.json, docs/README/ROADMAP version badges to v<version>
  pending           List, diff, apply or discard guidance updates pforge update saved instead of overwriting your edits
  migrate-memory    Merge legacy *-history.json ledgers into canonical .jsonl siblings (idempotent)
  drain-memory      Drain pending OpenBrain queue records to the configured OpenBrain server
  forge-home-cleanup Archive ephemeral .forge/ files (logs, tmp, release notes) and prune old archive slots
  mcp-call <tool>   Invoke any MCP tool by name (e.g. forge_crucible_list) via the local MCP server
  tour              Guided walkthrough of your installed Plan Forge files
  help              Show this help message

OPTIONS:
  --dry-run         Show what would be done without making changes
  --force           Skip confirmation prompts
  --help            Show help for a specific command

EXAMPLES:
  ./pforge.sh init --preset dotnet
  ./pforge.sh init --preset dotnet,azure-iac
  ./pforge.sh status
  ./pforge.sh new-phase user-auth
  ./pforge.sh new-phase user-auth --dry-run
  ./pforge.sh branch docs/plans/Phase-1-USER-AUTH-PLAN.md
  ./pforge.sh run-plan docs/plans/Phase-1-AUTH-PLAN.md
  ./pforge.sh run-plan docs/plans/Phase-1-AUTH-PLAN.md --estimate
  ./pforge.sh run-plan docs/plans/Phase-1-AUTH-PLAN.md --assisted
  ./pforge.sh ext list
  ./pforge.sh org-rules export
  ./pforge.sh org-rules export --format markdown --output org-rules.md
  ./pforge.sh update ../plan-forge
  ./pforge.sh update --dry-run
  ./pforge.sh update --check

EOF
}

# ─── Command: init ─────────────────────────────────────────────────────
cmd_init() {
    print_manual_steps "init" \
        "Run: ./setup.sh (with your preferred parameters)" \
        "Follow the interactive wizard"
    local script="$REPO_ROOT/setup.sh"
    if [ ! -f "$script" ]; then
        echo "ERROR: setup.sh not found at $script" >&2
        exit 1
    fi
    bash "$script" "$@"
}

# ─── Command: check ────────────────────────────────────────────────────
cmd_check() {
    print_manual_steps "check" \
        "Run: ./validate-setup.sh" \
        "Review the output for any missing files"
    local script="$REPO_ROOT/validate-setup.sh"
    if [ ! -f "$script" ]; then
        echo "ERROR: validate-setup.sh not found at $script" >&2
        exit 1
    fi
    bash "$script" "$@"
}

# ─── Command: status ───────────────────────────────────────────────────
cmd_status() {
    print_manual_steps "status" \
        "Open docs/plans/DEPLOYMENT-ROADMAP.md" \
        "Review the Phases section for status icons"

    local roadmap="$REPO_ROOT/docs/plans/DEPLOYMENT-ROADMAP.md"
    if [ ! -f "$roadmap" ]; then
        # Fall back to root ROADMAP.md; if neither exists, degrade to a
        # friendly notice and exit 0 (missing roadmap is a valid state,
        # not an error). Keeps forge_status a soft tool for agent flows.
        local alt_roadmap="$REPO_ROOT/ROADMAP.md"
        if [ -f "$alt_roadmap" ]; then
            roadmap="$alt_roadmap"
        else
            echo ""
            echo "No roadmap file found."
            echo "  Looked for: docs/plans/DEPLOYMENT-ROADMAP.md, ROADMAP.md"
            echo "  Create one with 'pforge init' or 'pforge new-phase <name>'."
            echo ""
            return 0
        fi
    fi

    echo ""
    echo "Phase Status (from $(basename "$roadmap")):"
    echo "─────────────────────────────────────────────"

    local current_phase="" current_goal=""
    while IFS= read -r line; do
        if [[ "$line" =~ ^###[[:space:]]+(Phase[[:space:]]+[0-9]+.*) ]]; then
            current_phase="${BASH_REMATCH[1]}"
        elif [[ "$line" =~ \*\*Goal\*\*:[[:space:]]*(.+) ]]; then
            current_goal="${BASH_REMATCH[1]}"
        elif [[ "$line" =~ \*\*Status\*\*:[[:space:]]*(.+) ]]; then
            if [ -n "$current_phase" ]; then
                echo "  $current_phase  ${BASH_REMATCH[1]}"
                [ -n "$current_goal" ] && echo "    $current_goal"
                current_phase="" current_goal=""
            fi
        fi
    done < "$roadmap"
    echo ""
}

# ─── Command: new-phase ────────────────────────────────────────────────
cmd_new_phase() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Phase name required." >&2
        echo "  Usage: pforge new-phase <name>" >&2
        exit 1
    fi

    local phase_name="$1"
    local dry_run=false
    for arg in "$@"; do
        [ "$arg" = "--dry-run" ] && dry_run=true
    done

    # The plan file is named from the phase name, so each character a file name cannot hold becomes a "-": a "/" or "\"
    # made a path into a folder that is not there, and a ":" an alternate data stream on Windows (#431). The name stays
    # as typed inside the plan and the roadmap. sed, not tr: BSD and GNU tr differ when the second set is shorter.
    local upper_name
    upper_name="$(printf '%s' "$phase_name" | tr '[:lower:] ' '[:upper:]-' | sed 's#[/\\:*?"<>|]#-#g')"

    local plans_dir="$REPO_ROOT/docs/plans"
    local next_num=1
    for f in "$plans_dir"/Phase-*-PLAN.md; do
        [ -f "$f" ] || continue
        local basename
        basename="$(basename "$f")"
        if [[ "$basename" =~ Phase-([0-9]+) ]]; then
            local num="${BASH_REMATCH[1]}"
            [ "$num" -ge "$next_num" ] && next_num=$((num + 1))
        fi
    done

    local file_name="Phase-${next_num}-${upper_name}-PLAN.md"
    local file_path="$plans_dir/$file_name"

    print_manual_steps "new-phase" \
        "Create file: docs/plans/$file_name" \
        "Add phase entry to docs/plans/DEPLOYMENT-ROADMAP.md" \
        "Fill in the plan using Step 1 (Draft) from the runbook"

    if $dry_run; then
        echo "[DRY RUN] Would create: $file_path"
        echo "[DRY RUN] Would add Phase $next_num entry to DEPLOYMENT-ROADMAP.md"
        return 0
    fi

    cat > "$file_path" <<TEMPLATE
# Phase $next_num: $phase_name

> **Roadmap Reference**: [DEPLOYMENT-ROADMAP.md](./DEPLOYMENT-ROADMAP.md) → Phase $next_num
> **Status**: 📋 Planned

---

## Overview

(Describe what this phase delivers)

---

## Prerequisites

- [ ] (list prerequisites)

## Acceptance Criteria

- [ ] (list measurable criteria)

---

## Execution Slices

(To be added during Plan Hardening — Step 2)
TEMPLATE
    echo "CREATED  $file_path"

    # Add entry to roadmap
    local roadmap="$REPO_ROOT/docs/plans/DEPLOYMENT-ROADMAP.md"
    if [ -f "$roadmap" ]; then
        local entry
        entry=$(cat <<ENTRY

---

### Phase ${next_num}: $phase_name
**Goal**: (one-line description)
**Plan**: [$file_name](./$file_name)
**Status**: 📋 Planned
ENTRY
)
        if grep -q "## Completed Phases" "$roadmap"; then
            # awk, not sed: an s command cannot take a replacement that spans lines, and sed stopped with "unterminated s
            # command" (#429). The entry holds the user's phase name too, and sed reads an & in a replacement as the matched text.
            ENTRY="$entry" awk '/## Completed Phases/ { print ENVIRON["ENTRY"]; print "" } { print }' "$roadmap" > "$roadmap.tmp"
            mv "$roadmap.tmp" "$roadmap"
        else
            echo "$entry" >> "$roadmap"
        fi
        echo "UPDATED  DEPLOYMENT-ROADMAP.md (added Phase $next_num)"
    fi
}

# ─── Command: branch ───────────────────────────────────────────────────
cmd_branch() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Plan file path required." >&2
        echo "  Usage: pforge branch <plan-file>" >&2
        exit 1
    fi

    local plan_file="$1"
    local dry_run=false
    for arg in "$@"; do
        [ "$arg" = "--dry-run" ] && dry_run=true
    done

    [ ! -f "$plan_file" ] && plan_file="$REPO_ROOT/$plan_file"
    if [ ! -f "$plan_file" ]; then
        echo "ERROR: Plan file not found: $1" >&2
        exit 1
    fi

    local branch_name
    branch_name="$(sed -n 's/.*\*\*Branch\*\*:[[:space:]]*`\([^`]*\).*/\1/p' "$plan_file" 2>/dev/null | head -1 || true)"
    if [ -z "$branch_name" ]; then
        branch_name="$(sed -n 's/.*\*\*Branch\*\*:[[:space:]]*"\([^"]*\).*/\1/p' "$plan_file" 2>/dev/null | head -1 || true)"
    fi

    if [ -z "$branch_name" ] || [ "$branch_name" = "trunk" ]; then
        echo "No branch strategy declared (or trunk). No branch to create."
        return 0
    fi

    print_manual_steps "branch" \
        "Read the Branch Strategy section in your plan" \
        "Run: git checkout -b $branch_name"

    if $dry_run; then
        echo "[DRY RUN] Would create branch: $branch_name"
        return 0
    fi

    git checkout -b "$branch_name"
    echo "CREATED  branch: $branch_name"
}

# ─── Command: commit ───────────────────────────────────────────────────
cmd_commit() {
    if [ $# -lt 2 ]; then
        echo "ERROR: Plan file and slice number required." >&2
        echo "  Usage: pforge commit <plan-file> <slice-number>" >&2
        exit 1
    fi

    local plan_file="$1"
    local slice_num="$2"
    local dry_run=false
    for arg in "$@"; do
        [ "$arg" = "--dry-run" ] && dry_run=true
    done

    [ ! -f "$plan_file" ] && plan_file="$REPO_ROOT/$plan_file"
    if [ ! -f "$plan_file" ]; then
        echo "ERROR: Plan file not found: $1" >&2
        exit 1
    fi

    local plan_name
    plan_name="$(basename "$plan_file" .md)"

    # Extract phase number
    local phase_num=""
    if [[ "$plan_name" =~ Phase-([0-9]+) ]]; then
        phase_num="${BASH_REMATCH[1]}"
    fi

    # Extract slice goal
    local slice_goal="slice $slice_num"
    local goal_line
    goal_line="$(grep -A1 "### Slice.*${slice_num}" "$plan_file" | head -2 || true)"
    if [[ "$goal_line" =~ Slice[[:space:]]*[0-9.]*${slice_num}[[:space:]]*[:\—–-][[:space:]]*(.+) ]]; then
        slice_goal="${BASH_REMATCH[1]}"
    elif echo "$goal_line" | grep -q '^\*\*Goal\*\*:'; then
        slice_goal="$(echo "$goal_line" | grep '^\*\*Goal\*\*:' | sed 's/\*\*Goal\*\*:[[:space:]]*//')"
    fi

    # Build commit message
    local scope
    if [ -n "$phase_num" ]; then
        scope="phase-$phase_num/slice-$slice_num"
    else
        scope="slice-$slice_num"
    fi
    local commit_msg="feat($scope): $slice_goal"

    print_manual_steps "commit" \
        "Read slice $slice_num goal from the plan" \
        "Run: git add -A" \
        "Run: git commit -m \"$commit_msg\""

    if $dry_run; then
        echo "[DRY RUN] Would commit with message:"
        echo "  $commit_msg"
        return 0
    fi

    git add -A
    git commit -m "$commit_msg"
    echo "COMMITTED  $commit_msg"
}

# ─── Command: phase-status ─────────────────────────────────────────────
cmd_phase_status() {
    if [ $# -lt 2 ]; then
        echo "ERROR: Plan file and status required." >&2
        echo "  Usage: pforge phase-status <plan-file> <status>" >&2
        echo "  Status: planned | in-progress | complete | paused" >&2
        exit 1
    fi

    local plan_file="$1"
    local new_status="$2"

    local status_text
    case "$new_status" in
        planned)     status_text="📋 Planned" ;;
        in-progress) status_text="🚧 In Progress" ;;
        complete)    status_text="✅ Complete" ;;
        paused)      status_text="⏸️ Paused" ;;
        *)
            echo "ERROR: Invalid status '$new_status'. Use: planned, in-progress, complete, paused" >&2
            exit 1
            ;;
    esac

    local plan_basename
    plan_basename="$(basename "$plan_file")"

    local roadmap="$REPO_ROOT/docs/plans/DEPLOYMENT-ROADMAP.md"
    if [ ! -f "$roadmap" ]; then
        echo "ERROR: DEPLOYMENT-ROADMAP.md not found." >&2
        exit 1
    fi

    print_manual_steps "phase-status" \
        "Open docs/plans/DEPLOYMENT-ROADMAP.md" \
        "Find the phase entry for $plan_basename" \
        "Change **Status**: to $status_text"

    # Update the status line following the plan link
    if grep -q "$plan_basename" "$roadmap"; then
        if [[ "$(uname)" == "Darwin" ]]; then
            sed -i '' "/$plan_basename/{n;s/\*\*Status\*\*:.*/\*\*Status\*\*: $status_text/;}" "$roadmap"
        else
            sed -i "/$plan_basename/{n;s/\*\*Status\*\*:.*/\*\*Status\*\*: $status_text/;}" "$roadmap"
        fi
        echo "UPDATED  $plan_basename → $status_text"
    else
        echo "WARN: Could not find $plan_basename in roadmap. Update manually."
    fi
}

# ─── Command: sweep ────────────────────────────────────────────────────
cmd_sweep() {
    print_manual_steps "sweep" \
        "Search code files for: TODO, FIXME, HACK, stub, placeholder, mock data, will be replaced" \
        "Review each finding and resolve or document"

    echo ""
    echo "Completeness Sweep — scanning for deferred-work markers:"
    echo "─────────────────────────────────────────────────────────"

    local total=0
    local framework_total=0
    local fw_todo=0 fw_fixme=0 fw_hack=0 fw_placeholder=0 fw_stub=0 fw_other=0
    local pattern='TODO|FIXME|HACK|will be replaced|placeholder|stub|mock data|Simulate|Seed with sample'
    local framework_pattern='^(pforge-(mcp|sdk|master)/|pforge\.(ps1|sh)$|setup\.(ps1|sh)$|validate-setup\.(ps1|sh)$)'

    while IFS= read -r -d '' file; do
        local results
        results="$(grep -niE "$pattern" "$file" 2>/dev/null || true)"
        if [ -n "$results" ]; then
            local rel_path="${file#"$REPO_ROOT/"}"
            local is_framework=false
            if echo "$rel_path" | grep -qE "$framework_pattern"; then
                is_framework=true
            fi
            while IFS= read -r line; do
                if [ "$is_framework" = true ]; then
                    framework_total=$((framework_total + 1))
                    case "$line" in
                        *TODO*)        fw_todo=$((fw_todo + 1)) ;;
                        *FIXME*)       fw_fixme=$((fw_fixme + 1)) ;;
                        *HACK*)        fw_hack=$((fw_hack + 1)) ;;
                        *placeholder*) fw_placeholder=$((fw_placeholder + 1)) ;;
                        *stub*)        fw_stub=$((fw_stub + 1)) ;;
                        *)             fw_other=$((fw_other + 1)) ;;
                    esac
                else
                    echo "  $rel_path:$line"
                    total=$((total + 1))
                fi
            done <<< "$results"
        fi
    done < <(find "$REPO_ROOT" -type f \( -name "*.cs" -o -name "*.ts" -o -name "*.tsx" -o -name "*.js" -o -name "*.py" -o -name "*.go" -o -name "*.java" -o -name "*.kt" -o -name "*.rs" -o -name "*.sql" -o -name "*.sh" -o -name "*.ps1" \) \
        ! -path "*/node_modules/*" ! -path "*/.git/*" ! -path "*/bin/*" ! -path "*/obj/*" ! -path "*/dist/*" ! -path "*/vendor/*" ! -path "*/__pycache__/*" \
        -print0)

    echo ""
    if [ "$total" -eq 0 ]; then
        echo "SWEEP CLEAN — zero deferred-work markers found in app code."
    else
        echo "FOUND $total deferred-work marker(s) in app code. Resolve before Step 5 (Review Gate)."
    fi
    if [ "$framework_total" -gt 0 ]; then
        local breakdown=""
        [ "$fw_todo" -gt 0 ] && breakdown="${breakdown}TODO: $fw_todo, "
        [ "$fw_fixme" -gt 0 ] && breakdown="${breakdown}FIXME: $fw_fixme, "
        [ "$fw_hack" -gt 0 ] && breakdown="${breakdown}HACK: $fw_hack, "
        [ "$fw_placeholder" -gt 0 ] && breakdown="${breakdown}placeholder: $fw_placeholder, "
        [ "$fw_stub" -gt 0 ] && breakdown="${breakdown}stub: $fw_stub, "
        [ "$fw_other" -gt 0 ] && breakdown="${breakdown}other: $fw_other, "
        breakdown="${breakdown%, }"
        echo "  ($framework_total marker(s) in framework code — $breakdown)"
    fi
}

# ─── Plan scope hints (shared by diff + analyze) ───────────────────────
# Backticked hints from every "## <Heading>" section of a plan, each section
# stopping at the next heading. The previous awk range ended on its own
# heading line, so both lists were always empty here — while pforge.ps1 ran
# the section to EOF (meta-bugs #283, #286). Only single-token hints with a
# letter or digit can name a path; prose such as "git push --force" or "*" is
# ignored. Twin of pforge.ps1 Get-PlanSectionHints and the check-forbidden hooks.
plan_section_hints() {
    printf '%s\n' "$1" | awk -v heading="$2" '
        /^##+[ \t]/ {
            text = $0
            sub(/^##+[ \t]+/, "", text)
            after = substr(text, length(heading) + 1, 1)
            in_section = (index(text, heading) == 1 && after !~ /[A-Za-z0-9_]/)
            next
        }
        in_section { print }
    ' | grep -oE '`[^`]+`' | tr -d '`' \
      | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
      | grep -v '[[:space:]]' | grep '[A-Za-z0-9]' || true
}

# One ERE per hint line, in order. Hints are literal text with "*" as the only
# wildcard; a bare word (letters, digits, "_", "-") matches only a whole path
# segment, so prose tokens such as `true` or `0` cannot match arbitrary paths.
# Same rule as pforge.ps1 Test-PlanPathHint (meta-bug #286).
plan_hint_regexes() {
    [ -n "$1" ] || return 0
    printf '%s\n' "$1" | sed -E \
        -e 's#\\#/#g' \
        -e 's/[].[^$+?(){}|]/\\&/g' \
        -e 's/\*/.*/g' \
        -e 's#^[A-Za-z0-9_-]+$#(^|/)&($|/)#'
}

# Fill the parallel FORBIDDEN_HINTS/FORBIDDEN_RES and INSCOPE_HINTS/INSCOPE_RES
# arrays once per command. Compiling per file × hint took minutes on large plans.
load_plan_scope_hints() {
    local hints regexes hint re
    FORBIDDEN_HINTS=(); FORBIDDEN_RES=(); INSCOPE_HINTS=(); INSCOPE_RES=()
    hints="$(plan_section_hints "$1" "Forbidden Actions")"
    regexes="$(plan_hint_regexes "$hints")"
    while IFS= read -r hint && IFS= read -r re <&3; do
        [ -n "$hint" ] || continue
        FORBIDDEN_HINTS+=("$hint"); FORBIDDEN_RES+=("$re")
    done <<< "$hints" 3<<< "$regexes"
    hints="$(plan_section_hints "$1" "In Scope")"
    regexes="$(plan_hint_regexes "$hints")"
    while IFS= read -r hint && IFS= read -r re <&3; do
        [ -n "$hint" ] || continue
        INSCOPE_HINTS+=("$hint"); INSCOPE_RES+=("$re")
    done <<< "$hints" 3<<< "$regexes"
}

# Set PLAN_VERDICT (forbidden | in-scope | unplanned) and PLAN_VERDICT_HINT for
# one changed file, case-insensitively. A plan without In Scope hints allows
# every non-forbidden file. Twin of pforge.ps1 Get-PlanScopeVerdict.
plan_scope_verdict() {
    local file="$1" i n had_nocasematch=0
    PLAN_VERDICT="unplanned"; PLAN_VERDICT_HINT=""
    shopt -q nocasematch && had_nocasematch=1
    shopt -s nocasematch
    n=${#FORBIDDEN_RES[@]}
    for ((i = 0; i < n; i++)); do
        if [[ "$file" =~ ${FORBIDDEN_RES[$i]} ]]; then
            PLAN_VERDICT="forbidden"; PLAN_VERDICT_HINT="${FORBIDDEN_HINTS[$i]}"
            break
        fi
    done
    if [ "$PLAN_VERDICT" != "forbidden" ]; then
        n=${#INSCOPE_RES[@]}
        [ "$n" -eq 0 ] && PLAN_VERDICT="in-scope"
        for ((i = 0; i < n; i++)); do
            if [[ "$file" =~ ${INSCOPE_RES[$i]} ]]; then PLAN_VERDICT="in-scope"; break; fi
        done
    fi
    [ "$had_nocasematch" -eq 1 ] || shopt -u nocasematch
}

# ─── Command: diff ─────────────────────────────────────────────────────
cmd_diff() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Plan file required." >&2
        echo "  Usage: pforge diff <plan-file>" >&2
        exit 1
    fi

    local plan_file="$1"
    [ ! -f "$plan_file" ] && plan_file="$REPO_ROOT/$plan_file"
    if [ ! -f "$plan_file" ]; then
        echo "ERROR: Plan file not found: $1" >&2
        exit 1
    fi

    print_manual_steps "diff" \
        "Run: git diff --name-only" \
        "Compare changed files against plan's In Scope and Forbidden Actions sections"

    # Get changed files
    local changed
    changed="$(git diff --name-only 2>/dev/null; git diff --cached --name-only 2>/dev/null)"
    changed="$(echo "$changed" | sort -u | grep -v '^$' || true)"

    if [ -z "$changed" ]; then
        echo "No changed files detected."
        return 0
    fi

    local plan_content
    plan_content="$(cat "$plan_file")"
    load_plan_scope_hints "$plan_content"

    echo ""
    local file_count
    file_count="$(echo "$changed" | wc -l | tr -d ' ')"
    echo "Scope Drift Check — $file_count changed file(s) vs plan:"
    echo "───────────────────────────────────────────────────────────"

    local violations=0
    local out_of_scope=0

    while IFS= read -r file; do
        [ -z "$file" ] && continue
        plan_scope_verdict "$file"
        case "$PLAN_VERDICT" in
            forbidden)
                echo "  🔴 FORBIDDEN  $file  (matches: $PLAN_VERDICT_HINT)"
                violations=$((violations + 1))
                ;;
            in-scope)
                echo "  ✅ IN SCOPE   $file"
                ;;
            *)
                echo "  🟡 UNPLANNED  $file  (not in Scope Contract)"
                out_of_scope=$((out_of_scope + 1))
                ;;
        esac
    done <<< "$changed"

    echo ""
    if [ "$violations" -gt 0 ]; then
        echo "DRIFT DETECTED — $violations forbidden file(s) touched."
        exit 1
    elif [ "$out_of_scope" -gt 0 ]; then
        echo "POTENTIAL DRIFT — $out_of_scope file(s) not in Scope Contract. May need amendment."
    else
        echo "ALL CHANGES IN SCOPE — no drift detected."
    fi
}

# ─── Command: ext ──────────────────────────────────────────────────────
cmd_ext() {
    if [ $# -eq 0 ]; then
        echo "Extension commands:"
        echo "  ext search [query]   Search the community catalog"
        echo "  ext add <name>       Download and install from catalog"
        echo "  ext info <name>      Show extension details"
        echo "  ext install <path>   Install extension from local path"
        echo "  ext list             List installed extensions"
        echo "  ext remove <name>    Remove an installed extension"
        echo "  ext publish <path>   Validate and generate catalog entry for publishing"
        return 0
    fi

    local subcmd="$1"; shift
    case "$subcmd" in
        search)  cmd_ext_search "$@" ;;
        add)     cmd_ext_add "$@" ;;
        info)    cmd_ext_info "$@" ;;
        install) cmd_ext_install "$@" ;;
        list)    cmd_ext_list ;;
        remove)  cmd_ext_remove "$@" ;;
        publish) cmd_ext_publish "$@" ;;
        *)
            echo "ERROR: Unknown ext command: $subcmd" >&2
            echo "  Available: search, add, info, install, list, remove, publish" >&2
            exit 1
            ;;
    esac
}

# ─── Catalog Helpers ───────────────────────────────────────────────────
CATALOG_URL="https://raw.githubusercontent.com/srnichols/plan-forge/master/extensions/catalog.json"

get_ext_catalog() {
    local local_catalog="$REPO_ROOT/extensions/catalog.json"
    if [ -f "$local_catalog" ]; then
        cat "$local_catalog"
        return 0
    fi
    curl -sS --max-time 10 "$CATALOG_URL" 2>/dev/null || {
        echo "ERROR: Could not fetch extension catalog." >&2
        return 1
    }
}

cmd_ext_search() {
    local query="${*:-}"
    local catalog
    catalog="$(get_ext_catalog)" || return 1

    echo ""
    if [ -n "$query" ]; then
        echo "Plan Forge Extension Catalog — matching '$query':"
    else
        echo "Plan Forge Extension Catalog:"
    fi
    echo "───────────────────────────────────────────────────────"

    # Parse with grep/sed (no jq dependency)
    local found=0
    local ids
    ids="$(printf '%s' "$catalog" | node -e 'const ids = []; const walk = (v) => { if (Array.isArray(v)) v.forEach(walk); else if (v && typeof v === "object") for (const [k, x] of Object.entries(v)) { if (k === "id" && typeof x === "string") ids.push(x); else walk(x); } }; walk(JSON.parse(require("fs").readFileSync(0, "utf8"))); console.log(ids.join("\n"));' 2>/dev/null || true)"

    for id in $ids; do
        local name desc category verified
        # Extract fields for this extension
        name="$(echo "$catalog" | grep -A1 "\"$id\"" | grep '"name"' | head -1 | sed 's/.*"name":[[:space:]]*"//' | sed 's/".*//' || echo "$id")"
        desc="$(echo "$catalog" | grep -A20 "\"id\":[[:space:]]*\"$id\"" | grep '"description"' | head -1 | sed 's/.*"description":[[:space:]]*"//' | sed 's/".*//' || true)"
        category="$(echo "$catalog" | grep -A25 "\"id\":[[:space:]]*\"$id\"" | grep '"category"' | head -1 | sed 's/.*"category":[[:space:]]*"//' | sed 's/".*//' || true)"

        # Filter by query if provided
        if [ -n "$query" ]; then
            local q_lower
            q_lower="$(echo "$query" | tr '[:upper:]' '[:lower:]')"
            local match=false
            echo "$name $desc $category $id" | tr '[:upper:]' '[:lower:]' | grep -q "$q_lower" && match=true
            [ "$match" = false ] && continue
        fi

        echo "  ✅ $id  [$category]"
        echo "     $desc"
        found=$((found + 1))
    done

    if [ "$found" -eq 0 ]; then
        echo "  No extensions found$([ -n "$query" ] && echo " matching '$query'")."
    fi
    echo ""
    echo "Use 'pforge ext info <name>' for details, 'pforge ext add <name>' to install."
}

cmd_ext_add() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Extension name required." >&2
        echo "  Usage: pforge ext add <name>" >&2
        echo "  Browse: pforge ext search" >&2
        exit 1
    fi

    local ext_name="$1"
    local catalog
    catalog="$(get_ext_catalog)" || return 1

    # Check if extension exists in catalog
    if ! echo "$catalog" | grep -q "\"id\":[[:space:]]*\"$ext_name\""; then
        echo "ERROR: Extension '$ext_name' not found in catalog." >&2
        echo "  Run 'pforge ext search' to see available extensions." >&2
        exit 1
    fi

    # Extract download URL and path_in_repo
    local download_url path_in_repo
    download_url="$(echo "$catalog" | grep -A30 "\"id\":[[:space:]]*\"$ext_name\"" | grep '"download_url"' | head -1 | sed 's/.*"download_url":[[:space:]]*"//' | sed 's/".*//')"
    path_in_repo="$(echo "$catalog" | grep -A30 "\"id\":[[:space:]]*\"$ext_name\"" | grep '"path_in_repo"' | head -1 | sed 's/.*"path_in_repo":[[:space:]]*"//' | sed 's/".*//')"

    echo ""
    echo "Installing: $ext_name"

    local temp_dir
    temp_dir="$(mktemp -d)/planforge-ext-$ext_name"
    mkdir -p "$temp_dir"

    # Download
    if [ -n "$download_url" ]; then
        local zip_file="$temp_dir/repo.zip"
        echo "  Downloading..."
        curl -sL "$download_url" -o "$zip_file" || {
            echo "ERROR: Download failed." >&2
            rm -rf "$temp_dir"
            exit 1
        }
        unzip -q "$zip_file" -d "$temp_dir" 2>/dev/null

        if [ -n "$path_in_repo" ]; then
            # Find extracted root (ZIP has repo-branch/ prefix)
            local repo_dir
            repo_dir="$(find "$temp_dir" -maxdepth 1 -type d ! -name "$(basename "$temp_dir")" | head -1)"
            local ext_source="$repo_dir/$path_in_repo"
            if [ ! -d "$ext_source" ]; then
                echo "ERROR: Path '$path_in_repo' not found in archive." >&2
                rm -rf "$temp_dir"
                exit 1
            fi
            cmd_ext_install "$ext_source"
        else
            cmd_ext_install "$temp_dir"
        fi
    fi

    rm -rf "$temp_dir"
    echo ""
    echo "Extension '$ext_name' installed from catalog."
}

cmd_ext_info() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Extension name required." >&2
        echo "  Usage: pforge ext info <name>" >&2
        exit 1
    fi

    local ext_name="$1"
    local catalog
    catalog="$(get_ext_catalog)" || return 1

    if ! echo "$catalog" | grep -q "\"id\":[[:space:]]*\"$ext_name\""; then
        echo "ERROR: Extension '$ext_name' not found in catalog." >&2
        exit 1
    fi

    # Extract fields
    local block
    block="$(echo "$catalog" | grep -A40 "\"id\":[[:space:]]*\"$ext_name\"")"
    local name desc author version category license repository
    name="$(echo "$block" | grep '"name"' | head -1 | sed 's/.*"name":[[:space:]]*"//' | sed 's/".*//')"
    desc="$(echo "$block" | grep '"description"' | head -1 | sed 's/.*"description":[[:space:]]*"//' | sed 's/".*//')"
    author="$(echo "$block" | grep '"author"' | head -1 | sed 's/.*"author":[[:space:]]*"//' | sed 's/".*//')"
    version="$(echo "$block" | grep '"version"' | head -1 | sed 's/.*"version":[[:space:]]*"//' | sed 's/".*//')"
    category="$(echo "$block" | grep '"category"' | head -1 | sed 's/.*"category":[[:space:]]*"//' | sed 's/".*//')"
    license="$(echo "$block" | grep '"license"' | head -1 | sed 's/.*"license":[[:space:]]*"//' | sed 's/".*//')"
    repository="$(echo "$block" | grep '"repository"' | head -1 | sed 's/.*"repository":[[:space:]]*"//' | sed 's/".*//')"

    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║  $name"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo ""
    echo "  ID:          $ext_name"
    echo "  Version:     $version"
    echo "  Author:      $author"
    echo "  Category:    $category"
    echo "  License:     $license"
    echo ""
    echo "  $desc"
    echo ""
    echo "  Repository:  $repository"
    echo ""
    echo "  Install: pforge ext add $ext_name"
}

cmd_ext_install() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Extension path required." >&2
        echo "  Usage: pforge ext install <path>" >&2
        exit 1
    fi

    local ext_path="$1"
    [ ! -d "$ext_path" ] && ext_path="$REPO_ROOT/$ext_path"

    if [ ! -f "$ext_path/extension.json" ]; then
        echo "ERROR: extension.json not found in $ext_path" >&2
        exit 1
    fi

    local ext_name
    ext_name="$(json_get "$ext_path/extension.json" name)"

    print_manual_steps "ext install" \
        "Copy extension folder to .forge/extensions/$ext_name/" \
        "Copy files from instructions/ → .github/instructions/" \
        "Copy files from agents/ → .github/agents/" \
        "Copy files from prompts/ → .github/prompts/"

    local dest_dir="$REPO_ROOT/.forge/extensions/$ext_name"
    mkdir -p "$dest_dir"
    cp -r "$ext_path/"* "$dest_dir/"
    echo "COPIED   extension to $dest_dir"

    for ft in instructions agents prompts; do
        local src_dir="$dest_dir/$ft"
        local dest_base="$REPO_ROOT/.github/$ft"
        if [ -d "$src_dir" ]; then
            mkdir -p "$dest_base"
            for f in "$src_dir"/*; do
                [ -f "$f" ] || continue
                local fname
                fname="$(basename "$f")"
                if [ ! -f "$dest_base/$fname" ]; then
                    cp "$f" "$dest_base/$fname"
                    echo "  INSTALL  .github/$ft/$fname"
                else
                    echo "  SKIP     .github/$ft/$fname (exists)"
                fi
            done
        fi
    done

    echo ""
    echo "Extension '$ext_name' installed."
}

cmd_ext_list() {
    print_manual_steps "ext list" \
        "Open .forge/extensions/extensions.json" \
        "Review the extensions array"

    local ext_json="$REPO_ROOT/.forge/extensions/extensions.json"
    if [ ! -f "$ext_json" ]; then
        echo "No extensions installed."
        return 0
    fi

    local count
    count="$(json_get "$ext_json" extensions.length 0)"

    if [ "$count" = "0" ]; then
        echo "No extensions installed."
        return 0
    fi

    echo ""
    echo "Installed Extensions:"
    echo "─────────────────────"
    node -e 'const { extensions = [] } = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
for (const e of extensions) console.log(`  ${e.name} v${e.version}  (installed ${e.installedDate || "unknown"})`);' "$ext_json" 2>/dev/null \
        || echo "  (could not read $ext_json)"
    echo ""
}

cmd_ext_remove() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Extension name required." >&2
        echo "  Usage: pforge ext remove <name>" >&2
        exit 1
    fi

    local ext_name="$1"
    local force=false
    for arg in "$@"; do
        [ "$arg" = "--force" ] && force=true
    done

    local ext_dir="$REPO_ROOT/.forge/extensions/$ext_name"
    if [ ! -f "$ext_dir/extension.json" ]; then
        echo "ERROR: Extension '$ext_name' not found." >&2
        exit 1
    fi

    if ! $force; then
        read -rp "Remove extension '$ext_name'? (y/N) " confirm
        [ "$confirm" != "y" ] && [ "$confirm" != "Y" ] && echo "Cancelled." && return 0
    fi

    print_manual_steps "ext remove" \
        "Remove extension files from .github/instructions/, .github/agents/, .github/prompts/" \
        "Delete .forge/extensions/$ext_name/" \
        "Update .forge/extensions/extensions.json"

    # Remove installed files listed in manifest
    for ft in instructions agents prompts; do
        local src_dir="$ext_dir/$ft"
        if [ -d "$src_dir" ]; then
            for f in "$src_dir"/*; do
                [ -f "$f" ] || continue
                local fname
                fname="$(basename "$f")"
                local target="$REPO_ROOT/.github/$ft/$fname"
                if [ -f "$target" ]; then
                    rm "$target"
                    echo "  REMOVE  .github/$ft/$fname"
                fi
            done
        fi
    done

    rm -rf "$ext_dir"
    echo "  REMOVE  .forge/extensions/$ext_name/"

    echo ""
    echo "Extension '$ext_name' removed."
}

cmd_ext_publish() {
    if [ $# -eq 0 ]; then
        echo "ERROR: Extension path required." >&2
        echo "  Usage: pforge ext publish <path>" >&2
        echo "  Validates extension.json and prints the catalog entry to submit." >&2
        exit 1
    fi

    local ext_path="$1"
    [ ! -d "$ext_path" ] && ext_path="$REPO_ROOT/$ext_path"

    if [ ! -f "$ext_path/extension.json" ]; then
        echo "ERROR: extension.json not found in $ext_path" >&2
        exit 1
    fi

    # Extract all required fields
    local ext_json_file="$ext_path/extension.json"
    local id name description author version download_url repository license category effect

    _ext_field() { json_get "$ext_json_file" "$1"; }

    id="$(_ext_field id)"
    name="$(_ext_field name)"
    description="$(_ext_field description)"
    author="$(_ext_field author)"
    version="$(_ext_field version)"
    download_url="$(_ext_field download_url)"
    repository="$(_ext_field repository)"
    license="$(_ext_field license)"
    category="$(_ext_field category)"
    effect="$(_ext_field effect)"

    local errors=0

    # Validate required fields
    for field_name in id name description author version download_url repository license category effect; do
        eval "field_val=\$$field_name"
        if [ -z "$field_val" ]; then
            echo "  MISSING  $field_name (required in extension.json)"
            errors=$((errors + 1))
        fi
    done

    # Validate category
    case "$category" in
        code|docs|process|integration|visibility) ;;
        "")  ;;  # already reported above
        *)
            echo "  INVALID  category '$category' — must be one of: code, docs, process, integration, visibility"
            errors=$((errors + 1))
            ;;
    esac

    # Validate effect
    case "$effect" in
        "Read-only"|"Read+Write") ;;
        "") ;;  # already reported above
        *)
            echo "  INVALID  effect '$effect' — must be 'Read-only' or 'Read+Write'"
            errors=$((errors + 1))
            ;;
    esac

    # Validate README
    if [ ! -f "$ext_path/README.md" ]; then
        echo "  MISSING  README.md (recommended for catalog)"
        errors=$((errors + 1))
    fi

    if [ "$errors" -gt 0 ]; then
        echo ""
        echo "ERROR: $errors validation error(s) — fix extension.json before publishing." >&2
        exit 1
    fi

    # Extract optional provides counts
    local inst_count agents_count prompts_count skills_count
    inst_count="$(json_get "$ext_json_file" provides.instructions 0)"
    agents_count="$(json_get "$ext_json_file" provides.agents 0)"
    prompts_count="$(json_get "$ext_json_file" provides.prompts 0)"
    skills_count="$(json_get "$ext_json_file" provides.skills 0)"

    local speckit_compat
    speckit_compat="$(json_get "$ext_json_file" speckit_compatible)"
    [ -z "$speckit_compat" ] && speckit_compat="false"

    local planforge_ver
    planforge_ver="$(json_get "$ext_json_file" planforge_version)"
    [ -z "$planforge_ver" ] && planforge_ver=">=1.2.0"

    local tags_json
    tags_json="$(json_get "$ext_json_file" tags '[]')"

    local now
    now="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "$(date -u +%Y-%m-%dT%H:%M:%SZ)")"

    # Build Spec Kit files arrays (instructions→rules, agents→agents)
    local speckit_rules speckit_agents
    speckit_rules="$(node -e 'const { files = {} } = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")); process.stdout.write(JSON.stringify([...(files.instructions || []), ...(files.rules || [])]));' "$ext_json_file" 2>/dev/null || echo "[]")"
    speckit_agents="$(json_get "$ext_json_file" files.agents '[]')"

    echo ""
    echo "✓ Validation passed — extension is ready to publish."
    echo ""
    echo "Plan Forge Catalog Entry:"
    echo "────────────────────────────────────────────────────────────────"
    echo "Add to extensions/catalog.json in a fork of srnichols/plan-forge:"
    cat <<EOF
    "$id": {
      "name": "$name",
      "id": "$id",
      "description": "$description",
      "author": "$author",
      "version": "$version",
      "download_url": "$download_url",
      "repository": "$repository",
      "license": "$license",
      "category": "$category",
      "effect": "$effect",
      "requires": {
        "planforge_version": "$planforge_ver"
      },
      "provides": {
        "instructions": $inst_count,
        "agents": $agents_count,
        "prompts": $prompts_count,
        "skills": $skills_count
      },
      "tags": $tags_json,
      "speckit_compatible": $speckit_compat,
      "verified": false,
      "created_at": "$now",
      "updated_at": "$now"
    }
EOF
    echo "────────────────────────────────────────────────────────────────"
    echo ""
    echo "Spec Kit Catalog Entry:"
    echo "────────────────────────────────────────────────────────────────"
    echo "Add to your Spec Kit extensions.json:"
    cat <<EOF
{
  "name": "$id",
  "version": "$version",
  "description": "$description",
  "files": {
    "rules": $speckit_rules,
    "agents": $speckit_agents
  }
}
EOF
    echo "────────────────────────────────────────────────────────────────"
    echo ""
    echo "Next steps:"
    echo "  1. Fork https://github.com/srnichols/plan-forge"
    echo "  2. Edit extensions/catalog.json — add the Plan Forge entry above"
    echo "  3. Open a PR with title: feat(catalog): add $id"
    echo "     Link your extension repository in the PR description."
    echo "  4. If Spec Kit compatible, add the Spec Kit entry to your Spec Kit extensions.json"
    echo ""
    echo "  Full guide: extensions/PUBLISHING.md"
}

# ─── Command: update ───────────────────────────────────────────────────
# Sets and maps are held in strings, one member or "key<TAB>value" per line, the string starting with a newline
# (`local set=$'\n'`; add with `set+="$member"$'\n'`). `declare -A` is Bash 4.0+, and macOS ships Bash 3.2 (#427).
_pf_set_has() {
    local nl=$'\n'
    case "$1" in *"$nl$2$nl"*) return 0 ;; esac
    return 1
}

# Puts the value of key $2 in map $1 into the variable named by $3, empty when the key is not there. The newline
# and tab sit in variables because $'...' inside a quoted ${...#...} is read differently by Bash 3.2 and 4.
_pf_map_get() {
    local nl=$'\n' tab=$'\t' rest
    rest=${1#*"$nl$2$tab"}
    if [ "$rest" = "$1" ]; then
        rest=""
    else
        rest=${rest%%"$nl"*}
    fi
    printf -v "$3" '%s' "$rest"
}

_pf_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | cut -d' ' -f1
    else
        shasum -a 256 "$1" | cut -d' ' -f1
    fi
}

# ─── Update guard (#280) ──────────────────────────────────────────────
# Guidance files (instructions, prompts, agents, skills, hooks, automations, runbooks) go
# through pforge-mcp/update-guard.mjs, as in pforge.ps1. It replaces only files
# the project has not changed, keeps customized ones (saving the new version
# under .forge/update-pending/), and renders setup's placeholders.
_PF_GUIDANCE_PATH_RE='^(\.github/(prompts|instructions|agents|skills|hooks|automations)/|docs/plans/)'

# _pf_guidance_source <source-root> <path in project> <variable> [preset...]
# Puts the file the release keeps for a guidance file of the project into <variable>, empty when it keeps none. The
# order is update-plan.mjs's (#443): the active presets' copies, shared, the shared skills (they sit in
# presets/shared/skills, not in .github/skills), templates, and only then the source root's own .github, which is this
# repository's working copy and not what projects receive. pforge.ps1 does the same in Get-GuidanceSourceCandidates.
_pf_guidance_source() {
    local source_path="$1" dst_rel="$2" out_var="$3" found="" p cand
    shift 3
    for p in "$@"; do
        p="${p// /}"
        [ "$p" = "custom" ] && continue
        cand="$source_path/presets/$p/$dst_rel"
        if [ -f "$cand" ]; then found="$cand"; break; fi
    done
    if [ -z "$found" ]; then
        local rest=("$source_path/presets/shared/$dst_rel")
        case "$dst_rel" in .github/skills/*) rest+=("$source_path/presets/shared/skills/${dst_rel#.github/skills/}") ;; esac
        rest+=("$source_path/templates/$dst_rel" "$source_path/$dst_rel")
        for cand in "${rest[@]}"; do
            if [ -f "$cand" ]; then found="$cand"; break; fi
        done
    fi
    printf -v "$out_var" '%s' "$found"
}

# Prints the guard to use: the source's copy (its index knows the newest shipped
# versions), else the project's installed copy (e.g. when the source is an older
# release). Prints nothing when Node or both copies are missing; update then
# compares guidance files byte for byte, as releases before the guard did.
_pf_resolve_update_guard() {
    command -v node >/dev/null 2>&1 || return 0
    local root
    for root in "$1" "$2"; do
        if [ -f "$root/pforge-mcp/update-guard.mjs" ] && [ -f "$root/pforge-mcp/shipped-guidance-hashes.json" ]; then
            echo "$root/pforge-mcp/update-guard.mjs"
            return 0
        fi
    done
}

# _pf_update_guard <guard> <plan|apply> <source-root> <project-root> [flags...] -- <"src|dst|name">...
# Runs the guard on the listed entries and prints its tab-separated output.
# Paths go to Node relative to the two roots, so no shell has to translate them.
_pf_update_guard() {
    local guard="$1" mode="$2" src_root="$3" proj_root="$4"
    shift 4
    local flags=()
    while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do flags+=("$1"); shift; done
    [ "$#" -gt 0 ] && shift
    local list entry src dst rc=0
    list="$(mktemp)"
    for entry in "$@"; do
        src="${entry%%|*}"
        dst="${entry#*|}"; dst="${dst%%|*}"
        printf '%s\t%s\n' "${src#"$src_root"/}" "${dst#"$proj_root"/}"
    done > "$list"
    node "$guard" "$mode" --source "$src_root" --project "$proj_root" --list "$list" ${flags[@]+"${flags[@]}"} || rc=$?
    rm -f "$list"
    return "$rc"
}

# _pf_update_needed <src> <dst> — mirrors Test-UpdateNeeded in pforge.ps1 (#280).
# Updaters before the guard copied guidance files with setup's placeholders
# unrendered; such a file matches the source byte for byte. While the guard is
# active (_pf_fillable_tokens is set by cmd_update), a guidance Markdown file
# that still holds a placeholder .forge.json can fill is offered too.
_pf_update_needed() {
    local src="$1" dst="$2" rel token
    [ "$(_pf_sha256 "$src")" != "$(_pf_sha256 "$dst")" ] && return 0
    [ -n "${_pf_fillable_tokens:-}" ] || return 1
    case "$dst" in *.md) ;; *) return 1 ;; esac
    rel="${dst#"$REPO_ROOT"/}"
    [[ "$rel" =~ $_PF_GUIDANCE_PATH_RE ]] || return 1
    while IFS= read -r token; do
        if [ -n "$token" ] && grep -qF -- "$token" "$dst"; then return 0; fi
    done <<< "$_pf_fillable_tokens"
    return 1
}

# Removes the release tarball and extract dir that 'update --from-github'
# downloaded, unless --keep-cache (#298). Reads cmd_update's locals, so it is
# safe to call on every exit path.
# Add missing modelRouting / hooks defaults to .forge.json (pforge-mcp/migrate-forge-config.mjs,
# shared with pforge.ps1). Idempotent, so it also runs when the install is already current.
# The JSON result of a Node helper run with 2>&1: the last line starting with "{",
# or the last line when there is none (so an error message still surfaces). Node
# can print deprecation warnings after the JSON, which made `tail -1` read a warning.
_pf_last_json() {
    awk '/^[[:space:]]*\{/ { j = $0 } { l = $0 } END { print (j != "" ? j : l) }'
}

_pf_migrate_forge_config() {
    local project_root="$1" source_root="$2" migrator="" candidate="" key=""
    for candidate in "$project_root/pforge-mcp/migrate-forge-config.mjs" "$source_root/pforge-mcp/migrate-forge-config.mjs"; do
        if [ -f "$candidate" ]; then migrator="$candidate"; break; fi
    done
    [ -n "$migrator" ] || return 0
    while IFS= read -r key; do
        [ -n "$key" ] && echo "  ✅ Added $key to .forge.json"
    done < <(node "$migrator" --project "$project_root" 2>/dev/null | tr -d '\r' || true)
    return 0
}

_pf_gh_cleanup() {
    $from_github || return 0
    [ -n "$gh_tarball" ] || return 0
    _PF_UPDATE_CACHE_PATHS=("$gh_tarball" "$gh_extract_dir")
    if $keep_cache; then
        echo "  Cache preserved (--keep-cache): $gh_tarball"
        return 0
    fi
    local removed=false
    if [ -f "$gh_tarball" ]; then rm -f "$gh_tarball"; removed=true; fi
    if [ -n "$gh_extract_dir" ] && [ -d "$gh_extract_dir" ]; then rm -rf "$gh_extract_dir"; removed=true; fi
    if $removed; then echo "  Cleaned up cache files."; fi
    return 0
}

cmd_update() {
    local dry_run=false force=false source_path="" from_github=false keep_cache=false gh_tag="" allow_dev=false overwrite_customized=false
    # --yes only answers the confirmation prompt; --force also re-applies the same version.
    local auto_yes=false
    # Read by cmd_self_update: whether files were applied, and what the second pass needs.
    _PF_UPDATE_APPLIED=0
    _PF_UPDATE_WRAPPER_CHANGED=false
    _PF_UPDATE_SOURCE_DIR=""
    _PF_UPDATE_CACHE_PATHS=()

    for arg in "$@"; do
        case "$arg" in
            --dry-run|--check) dry_run=true ;;
            --force)   force=true ;;
            --yes|-y)  auto_yes=true ;;
            --overwrite-customized) overwrite_customized=true ;;
            --from-github) from_github=true ;;
            --keep-cache) keep_cache=true ;;
            --allow-dev) allow_dev=true ;;
            --tag) ;; # value consumed below
            --*) ;;
            *)
                if [ -z "$source_path" ] && [ -d "$arg" ]; then
                    source_path="$(cd "$arg" && pwd)"
                fi
                ;;
        esac
    done

    # Parse --tag <value>
    local prev=""
    for arg in "$@"; do
        if [ "$prev" = "--tag" ]; then
            gh_tag="$arg"
        fi
        prev="$arg"
    done

    local gh_extract_dir="" gh_tarball="" gh_sha256="" gh_size_bytes="" resolved_tag=""

    if $from_github; then
        local node_helper="$REPO_ROOT/pforge-mcp/update-from-github.mjs"
        if [ ! -f "$node_helper" ]; then
            echo "ERROR: Node helper not found at $node_helper" >&2
            echo "  Ensure pforge-mcp/update-from-github.mjs exists." >&2
            exit 1
        fi

        # Resolve tag
        echo "Resolving release tag from GitHub..."
        local tag_args=("resolve-tag")
        if [ -n "$gh_tag" ]; then tag_args+=("--tag" "$gh_tag"); fi
        local tag_result
        tag_result="$(node "$node_helper" "${tag_args[@]}" 2>&1 | _pf_last_json)"
        local tag_ok
        tag_ok="$(printf '%s' "$tag_result" | json_pick ok)"
        if [ "$tag_ok" != "True" ] && [ "$tag_ok" != "true" ]; then
            local err_code err_msg
            err_code="$(printf '%s' "$tag_result" | json_pick code ERR_UNKNOWN)"
            err_msg="$(printf '%s' "$tag_result" | json_pick message "$tag_result")"
            echo "ERROR: $err_code — $err_msg" >&2
            exit 1
        fi
        resolved_tag="$(printf '%s' "$tag_result" | json_pick tag)"
        echo "  Tag: $resolved_tag"

        # Drift warning — source repo has a newer tag than the latest Release
        local drift_msg
        drift_msg="$(printf '%s' "$tag_result" | json_pick warning.message)"
        if [ -n "$drift_msg" ]; then
            echo "" >&2
            echo "WARNING: Release/tag drift detected" >&2
            echo "  $drift_msg" >&2
            echo "" >&2
        fi

        # Download tarball
        echo "Downloading release tarball..."
        local dl_result
        dl_result="$(node "$node_helper" download --tag "$resolved_tag" --project-dir "$REPO_ROOT" 2>&1 | _pf_last_json)"
        local dl_ok
        dl_ok="$(printf '%s' "$dl_result" | json_pick ok)"
        if [ "$dl_ok" != "True" ] && [ "$dl_ok" != "true" ]; then
            local err_code err_msg
            err_code="$(printf '%s' "$dl_result" | json_pick code ERR_UNKNOWN)"
            err_msg="$(printf '%s' "$dl_result" | json_pick message "$dl_result")"
            echo "ERROR: $err_code — $err_msg" >&2
            exit 1
        fi
        gh_tarball="$(printf '%s' "$dl_result" | json_pick path)"
        gh_sha256="$(printf '%s' "$dl_result" | json_pick sha256)"
        gh_size_bytes="$(printf '%s' "$dl_result" | json_pick sizeBytes)"
        echo "  Downloaded: $gh_tarball ($gh_size_bytes bytes)"
        echo "  SHA-256: $gh_sha256"

        # Extract tarball
        command -v tar >/dev/null 2>&1 || { echo "ERROR: ERR_NO_TAR — tar not found. Install tar for your platform." >&2; exit 1; }
        if command -v cygpath >/dev/null 2>&1; then
            gh_tarball="$(cygpath -u "$gh_tarball")"
        fi
        local safe_name
        safe_name="$(echo "$resolved_tag" | sed 's/[^a-zA-Z0-9._-]/_/g')"
        gh_extract_dir="$(dirname "$gh_tarball")/update-$safe_name"
        rm -rf "$gh_extract_dir"
        mkdir -p "$gh_extract_dir"

        echo "Extracting tarball..."
        if ! tar xzf "$gh_tarball" -C "$gh_extract_dir" 2>&1; then
            echo "ERROR: ERR_EXTRACT_FAILED — tar extraction failed." >&2
            exit 1
        fi

        # Find top-level directory
        local top_dirs
        top_dirs="$(find "$gh_extract_dir" -mindepth 1 -maxdepth 1 -type d 2>/dev/null)"
        local dir_count
        dir_count="$(echo "$top_dirs" | grep -c . 2>/dev/null || echo 0)"
        if [ "$dir_count" -eq 1 ]; then
            source_path="$(echo "$top_dirs" | head -1)"
        else
            source_path="$gh_extract_dir"
        fi
        echo "  Extracted to: $source_path"
        echo ""

    else
        # ─── Existing local source detection ──────────────────────
        for arg in "$@"; do
            case "$arg" in
                --*) ;;
                *)
                    if [ -z "$source_path" ] && [ -d "$arg" ]; then
                        source_path="$(cd "$arg" && pwd)"
                    fi
                    ;;
            esac
        done

        # v2.56.0 — read updateSource preference from .forge.json
        local update_source_pref="auto"
        local pref_config_path="$REPO_ROOT/.forge.json"
        if [ -f "$pref_config_path" ]; then
            local pref_raw
            pref_raw="$(json_get "$pref_config_path" updateSource)"
            case "$pref_raw" in auto|github-tags|local-sibling) ;; *) pref_raw="" ;; esac
            if [ -n "$pref_raw" ]; then update_source_pref="$pref_raw"; fi
        fi

        # Find sibling clone (if any)
        local sibling_path=""
        if [ -z "$source_path" ]; then
            local parent
            parent="$(dirname "$REPO_ROOT")"
            for candidate in "$parent/plan-forge" "$parent/Plan-Forge"; do
                if [ -f "$candidate/VERSION" ]; then
                    sibling_path="$(cd "$candidate" && pwd)"
                    break
                fi
            done
        fi

        if [ -z "$source_path" ]; then
            case "$update_source_pref" in
                github-tags)
                    if [ -n "$sibling_path" ]; then
                        echo "  Note: updateSource='github-tags' — ignoring sibling clone at $sibling_path"
                    fi
                    echo "  Using GitHub tagged release (updateSource='github-tags')"
                    from_github=true
                    ;;
                local-sibling)
                    if [ -n "$sibling_path" ]; then
                        source_path="$sibling_path"
                    else
                        echo "ERROR: updateSource='local-sibling' but no sibling clone found." >&2
                        echo "  Change '.forge.json' updateSource to 'auto' or 'github-tags', or clone:" >&2
                        echo "    git clone https://github.com/srnichols/plan-forge.git ../plan-forge" >&2
                        exit 1
                    fi
                    ;;
                *)
                    # auto — prefer GitHub tags if sibling is on -dev
                    if [ -n "$sibling_path" ]; then
                        local sibling_ver=""
                        sibling_ver="$(tr -d '[:space:]' < "$sibling_path/VERSION" 2>/dev/null || echo "")"
                        if echo "$sibling_ver" | grep -qE -- '-dev\b'; then
                            echo "  Note: sibling clone is on -dev ($sibling_ver); using GitHub tagged release instead"
                            echo "  (set updateSource='local-sibling' in .forge.json to always use sibling)"
                            from_github=true
                        else
                            source_path="$sibling_path"
                        fi
                    else
                        echo "  No sibling clone found — using GitHub tagged release"
                        from_github=true
                    fi
                    ;;
            esac

            # If auto/github-tags flipped us, recurse back into the --from-github branch logic.
            if [ -z "$source_path" ] && $from_github; then
                # Remove any existing --from-github to avoid duplicates, then append once.
                local filtered_args=()
                for arg in "$@"; do
                    [ "$arg" = "--from-github" ] || filtered_args+=("$arg")
                done
                cmd_update ${filtered_args[@]+"${filtered_args[@]}"} "--from-github"
                return $?
            fi
        fi

        if [ -z "$source_path" ]; then
            echo "ERROR: Plan Forge source not found." >&2
            echo "  Provide the path to your Plan Forge clone:" >&2
            echo "    ./pforge.sh update /path/to/plan-forge" >&2
            echo "  Or use --from-github to download from GitHub:" >&2
            echo "    ./pforge.sh update --from-github" >&2
            echo "  Or clone it next to your project:" >&2
            echo "    git clone https://github.com/srnichols/plan-forge.git ../plan-forge" >&2
            exit 1
        fi
    fi

    print_manual_steps "update" \
        "Clone/pull the latest Plan Forge template repo" \
        "Compare .forge.json templateVersion with the source VERSION" \
        "Copy updated framework files (prompts, agents, skills, hooks, runbook)" \
        "Skip files that don't exist in the target (user hasn't adopted that feature)" \
        "Never overwrite copilot-instructions.md, project-profile, project-principles, or plan files"

    # ─── Read versions ────────────────────────────────────────────
    local source_version
    source_version="$(tr -d '[:space:]' < "$source_path/VERSION")"

    local config_path="$REPO_ROOT/.forge.json"
    local current_version="unknown" current_preset_raw="custom"

    local preset_note=""
    current_preset_raw=""
    if [ -f "$config_path" ]; then
        current_version="$(node -p "JSON.parse(require('node:fs').readFileSync(0,'utf8')).templateVersion || 'unknown'" < "$config_path")"
        current_preset_raw="$(node -p "const config=JSON.parse(require('node:fs').readFileSync(0,'utf8')); Array.isArray(config.preset) ? config.preset.join(',') : (config.preset || '')" < "$config_path")"
    fi
    # No .forge.json (or no preset in it): detect the stack like setup --auto-detect,
    # rather than assuming "custom" and replacing stack guidance with shared copies.
    if [ -z "$current_preset_raw" ]; then
        current_preset_raw="custom"
        local _detector="" _candidate="" _detected=""
        for _candidate in "$source_path/pforge-mcp/detect-preset.mjs" "$REPO_ROOT/pforge-mcp/detect-preset.mjs"; do
            if [ -f "$_candidate" ]; then _detector="$_candidate"; break; fi
        done
        if [ -n "$_detector" ]; then
            _detected="$(node "$_detector" --project "$REPO_ROOT" --fields 2>/dev/null | tail -n 1)"
            if [ -n "${_detected%%|*}" ]; then
                current_preset_raw="${_detected%%|*}"
                if [ -n "${_detected#*|}" ]; then
                    preset_note=" (detected from ${_detected#*|}; add \"preset\": \"$current_preset_raw\" to .forge.json to pin it)"
                else
                    preset_note=" (no .forge.json preset and no stack markers found)"
                fi
            fi
        fi
    fi

    echo ""
    echo "Plan Forge Update"
    echo "─────────────────────────────────────────────"
    echo "  Source:   $source_path"
    echo "  Current:  v$current_version"
    echo "  Latest:   v$source_version"
    echo "  Preset:   $current_preset_raw$preset_note"
    echo ""

    # v2.53.1 — refuse to install a '-dev' source over a clean install.
    # Catches the "local sibling clone on master" case where `pforge update`
    # would otherwise drag a consumer onto unreleased dev bytes.
    local source_is_dev=false current_is_dev=false
    if echo "$source_version" | grep -qE -- '-dev\b'; then source_is_dev=true; fi
    if [ "$current_version" = "unknown" ] || echo "$current_version" | grep -qE -- '-dev\b'; then current_is_dev=true; fi
    if $source_is_dev && ! $current_is_dev && ! $allow_dev; then
        echo "REFUSED: source VERSION '$source_version' is a '-dev' build."
        echo "  Your current install (v$current_version) is a clean release —"
        echo "  installing this source would downgrade you into unreleased code."
        echo ""
        echo "  Most likely cause: your source path points to a local clone"
        echo "    on master. Use 'pforge self-update' instead — it always"
        echo "    pulls the latest tagged release from GitHub."
        echo ""
        echo "  Override (not recommended): re-run with --allow-dev"
        _pf_gh_cleanup
        return 1
    fi

    if [ "$current_version" = "$source_version" ] && ! $force; then
        echo "Already up to date (v$current_version). Use --force to re-apply."
        pf_hint_missing_framework_deps "$REPO_ROOT"
        $dry_run || _pf_migrate_forge_config "$REPO_ROOT" "$source_path"
        _pf_gh_cleanup
        return 0
    fi

    # ─── Never-update list (relative paths) ───────────────────────
    local _never_update=(
        ".github/copilot-instructions.md"
        ".github/instructions/project-profile.instructions.md"
        ".github/instructions/project-principles.instructions.md"
        "docs/plans/DEPLOYMENT-ROADMAP.md"
        "docs/plans/PROJECT-PRINCIPLES.md"
        "AGENTS.md"
        ".forge.json"
    )

    # ─── Change tracking arrays: "src|dst|name" tuples ────────────
    local _updates=() _new_files=()
    # Package files the release no longer ships; moved to .forge/update-backups/ on apply.
    local _removals=()

    # ─── Presets + update guard (needed below) ─────────────────────
    local _presets=()
    IFS=',' read -ra _presets <<< "${current_preset_raw// /}"
    # #280: resolve the update guard before scanning, so guidance files are
    # offered only when the guard can keep the project's edits.
    local update_guard
    update_guard="$(_pf_resolve_update_guard "$source_path" "$REPO_ROOT")"

    # ─── Delegate scan to update-plan.mjs (#299, Phase-UPDATE-CORE) ──────
    # The category-by-category scan now lives in one place — update-plan.mjs
    # — so both shells see identical UPDATE/NEW classification for every
    # category (prompts, agents, instructions, runbook, preset, skills,
    # hooks, mcp, sdk, master, cli, validation, core).
    local update_plan_script="$source_path/pforge-mcp/update-plan.mjs"
    if [ ! -f "$update_plan_script" ]; then
        echo "ERROR: The update source doesn't have pforge-mcp/update-plan.mjs." >&2
        echo "  This source predates the version of pforge.sh you're running." >&2
        echo "  Run 'pforge self-update', or point --from-github at a newer release." >&2
        _pf_gh_cleanup
        return 1
    fi

    local plan_rc=0 plan_json=""
    plan_json="$(node "$update_plan_script" plan --source "$source_path" --project "$REPO_ROOT" --presets "${current_preset_raw// /}" --json --removals)" || plan_rc=$?
    if [ "$plan_rc" -ne 0 ]; then
        echo "ERROR: update-plan.mjs failed (exit code $plan_rc):" >&2
        echo "$plan_json" | sed 's/^/  /' >&2
        _pf_gh_cleanup
        return 1
    fi

    # Map operations back into _updates / _new_files, matching the shape the
    # confirm/apply/guard/pending machinery below already expects. Node parses
    # the JSON (#297 — never Python or PCRE grep); paths are already posix/rel.
    local _offered=$'\n' _is_guided=$'\n'
    local _op_action _op_src _op_dst _op_guided
    while IFS=$'\t' read -r _op_action _op_src _op_dst _op_guided; do
        [ -z "$_op_action" ] && continue
        if [ "$_op_action" = "remove" ]; then _removals+=("$_op_dst"); continue; fi
        local _full_src="$source_path/$_op_src" _full_dst="$REPO_ROOT/$_op_dst"
        _offered+="$_op_dst"$'\n'
        # Guided only when a guard can apply it; without one, guidance files
        # are replaced when they differ, as releases before the guard did.
        if [ "$_op_guided" = "1" ] && [ -n "$update_guard" ]; then _is_guided+="$_full_dst"$'\n'; fi
        if [ "$_op_action" = "new" ]; then
            _new_files+=("$_full_src|$_full_dst|$_op_dst")
        else
            _updates+=("$_full_src|$_full_dst|$_op_dst")
        fi
    done < <(printf '%s' "$plan_json" | node -e '
const plan = JSON.parse(require("fs").readFileSync(0, "utf8"));
for (const op of plan.operations) {
  // "-" for a missing src: read collapses adjacent tabs (tab is IFS whitespace), shifting every later field.
  process.stdout.write([op.action, op.src ?? "-", op.dst, op.guided ? "1" : "0"].join("\t") + "\n");
}
')

    # ─── Recover KEEP candidates update-plan.mjs's scan already excludes ──
    # `guidedEntry()` classifies during the scan itself and drops "customized"
    # (hand-edited) files from `operations` entirely — there's no byte for the
    # operator to see "you changed it" unless we re-probe guidance files the
    # project already has that the plan didn't offer.
    local _kept_candidates=()
    if [ -n "$update_guard" ]; then
        local _guidance_dir _dst_dir _f _dst_rel _nu_skip nu _src_file
        for _guidance_dir in ".github/prompts" ".github/instructions" ".github/agents" ".github/skills" ".github/hooks" "docs/plans"; do
            _dst_dir="$REPO_ROOT/$_guidance_dir"
            [ -d "$_dst_dir" ] || continue
            while IFS= read -r -d '' _f; do
                _dst_rel="${_f#"$REPO_ROOT"/}"
                _pf_set_has "$_offered" "$_dst_rel" && continue
                _nu_skip=false
                for nu in "${_never_update[@]}"; do
                    [ "$nu" = "$_dst_rel" ] && _nu_skip=true && break
                done
                $_nu_skip && continue
                _pf_guidance_source "$source_path" "$_dst_rel" _src_file ${_presets[@]+"${_presets[@]}"}
                [ -z "$_src_file" ] && continue
                _kept_candidates+=("$_src_file|$_f|$_dst_rel")
            done < <(find "$_dst_dir" -type f -print0 2>/dev/null)
        done
    fi

    # ─── #280: guidance files go through the update guard ────────
    # The guard classifies every guidance entry: unchanged copies are updated,
    # files the project edited are kept (the new version goes to
    # .forge/update-pending/), and files already matching are dropped.
    local entry _e_dst _e_rel _act
    local _kept=() _guided=()
    for entry in ${_updates[@]+"${_updates[@]}"} ${_new_files[@]+"${_new_files[@]}"}; do
        _e_dst="${entry#*|}"; _e_dst="${_e_dst%%|*}"
        _pf_set_has "$_is_guided" "$_e_dst" && _guided+=("$entry")
    done
    local _guard_candidates=(${_guided[@]+"${_guided[@]}"} ${_kept_candidates[@]+"${_kept_candidates[@]}"})
    if [ "${#_guard_candidates[@]}" -gt 0 ] && [ -z "$update_guard" ]; then
        echo "  Update guard not available (needs Node and pforge-mcp/update-guard.mjs); guidance files are replaced when they differ."
    fi
    if [ "${#_guard_candidates[@]}" -gt 0 ] && [ -n "$update_guard" ]; then
        local _plan_out
        if ! _plan_out="$(_pf_update_guard "$update_guard" plan "$source_path" "$REPO_ROOT" -- "${_guard_candidates[@]}")"; then
            echo "ERROR: the update guard could not classify guidance files; nothing was changed." >&2
            _pf_gh_cleanup
            return 1
        fi
        local _guard_action=$'\n' _verdict
        while IFS=$'\t' read -r _act _e_rel; do
            [ -n "$_e_rel" ] && _guard_action+="$_e_rel"$'\t'"$_act"$'\n'
        done <<< "$_plan_out"
        # Mirrors PS1's Invoke-Update exactly: a guided _updates/_new_files
        # entry survives only if the guard still calls it update/new; any
        # other verdict (same, or a recovery candidate guessed from the wrong
        # preset) just drops the entry — it is not reclassified into the other
        # bucket. Only "customized" entries become KEEP, from the combined
        # guided + recovered-candidate set.
        local _upd2=() _new2=()
        for entry in ${_updates[@]+"${_updates[@]}"}; do
            _e_dst="${entry#*|}"; _e_dst="${_e_dst%%|*}"
            if ! _pf_set_has "$_is_guided" "$_e_dst"; then _upd2+=("$entry"); continue; fi
            _pf_map_get "$_guard_action" "${_e_dst#"$REPO_ROOT"/}" _verdict
            [ "$_verdict" = "update" ] && _upd2+=("$entry")
        done
        for entry in ${_new_files[@]+"${_new_files[@]}"}; do
            _e_dst="${entry#*|}"; _e_dst="${_e_dst%%|*}"
            if ! _pf_set_has "$_is_guided" "$_e_dst"; then _new2+=("$entry"); continue; fi
            _pf_map_get "$_guard_action" "${_e_dst#"$REPO_ROOT"/}" _verdict
            [ "$_verdict" = "new" ] && _new2+=("$entry")
        done
        _updates=(${_upd2[@]+"${_upd2[@]}"})
        _new_files=(${_new2[@]+"${_new2[@]}"})
        for entry in ${_guard_candidates[@]+"${_guard_candidates[@]}"}; do
            _e_dst="${entry#*|}"; _e_dst="${_e_dst%%|*}"
            _is_guided+="$_e_dst"$'\n'
            _pf_map_get "$_guard_action" "${_e_dst#"$REPO_ROOT"/}" _verdict
            [ "$_verdict" = "customized" ] && _kept+=("$entry")
        done
        if $overwrite_customized && [ "${#_kept[@]}" -gt 0 ]; then
            for entry in "${_kept[@]}"; do
                _updates+=("$entry (customized; your version is backed up first)")
            done
            _kept=()
        fi
    fi

    # ─── Report ───────────────────────────────────────────────────
    if [ "${#_updates[@]}" -eq 0 ] && [ "${#_new_files[@]}" -eq 0 ] && [ "${#_removals[@]}" -eq 0 ] && [ "${#_kept[@]}" -eq 0 ] && [ "$current_version" = "$source_version" ]; then
        echo "All framework files are up to date."
        # Nothing to copy means the release is installed; self-update reads this.
        $dry_run || _PF_UPDATE_APPLIED=1
        $dry_run || _pf_migrate_forge_config "$REPO_ROOT" "$source_path"
        # The dependencies are installed with --force even though no file changed (#428). Without it, update returned
        # above, where the missing-dependency hint is printed.
        if $force && ! $dry_run; then
            pf_install_framework_deps "$REPO_ROOT" pforge-mcp
            pf_install_framework_deps "$REPO_ROOT" pforge-master
        fi
        _pf_gh_cleanup
        return 0
    fi

    echo "Changes found:"
    for entry in ${_updates[@]+"${_updates[@]}"}; do
        echo "  UPDATE  ${entry##*|}"
    done
    for entry in ${_new_files[@]+"${_new_files[@]}"}; do
        echo "  NEW     ${entry##*|}"
    done
    for entry in ${_removals[@]+"${_removals[@]}"}; do
        echo "  REMOVE  $entry"
    done
    if [ "${#_removals[@]}" -gt 0 ]; then
        echo "  Removed files are no longer part of Plan Forge; each is kept under .forge/update-backups/."
    fi
    for entry in ${_kept[@]+"${_kept[@]}"}; do
        _e_dst="${entry#*|}"; _e_dst="${_e_dst%%|*}"
        echo "  KEEP    ${entry##*|} (you changed it; the new version goes to .forge/update-pending/${_e_dst#"$REPO_ROOT"/})"
    done
    if [ "${#_kept[@]}" -gt 0 ]; then
        echo "  After updating, compare and merge with 'pforge pending', or use --overwrite-customized to replace kept files (each is backed up under .forge/update-backups/)."
    fi
    echo ""
    echo "Protected (never updated):"
    echo "  .github/copilot-instructions.md, project-profile, project-principles,"
    echo "  DEPLOYMENT-ROADMAP.md, AGENTS.md, plan files, .forge.json"
    echo ""

    if $dry_run; then
        echo "DRY RUN — no files were changed."
        _pf_gh_cleanup
        return 0
    fi

    # ─── Confirm ──────────────────────────────────────────────────
    if ! $force && ! $auto_yes; then
        # No input (end of file) must cancel, not end the script through set -e.
        local _removal_note=""
        [ "${#_removals[@]}" -gt 0 ] && _removal_note=" and remove ${#_removals[@]} old files"
        read -rp "Apply ${#_updates[@]} updates and ${#_new_files[@]} new files$_removal_note? [y/N] (use --yes to skip this prompt) " confirm || confirm=""
        case "$confirm" in
            y|Y|yes|Yes) ;;
            *) echo "Cancelled."; _pf_gh_cleanup; return 0 ;;
        esac
    fi

    # ─── Apply updates ────────────────────────────────────────────
    for entry in ${_updates[@]+"${_updates[@]}"}; do
        local src="${entry%%|*}" rest="${entry#*|}"
        local dst="${rest%%|*}" name="${rest##*|}"
        _pf_set_has "$_is_guided" "$dst" && continue
        cp "$src" "$dst"
        echo "  ✅ Updated $name"
    done

    # ─── Apply new files ──────────────────────────────────────────
    for entry in ${_new_files[@]+"${_new_files[@]}"}; do
        local src="${entry%%|*}" rest="${entry#*|}"
        local dst="${rest%%|*}" name="${rest##*|}"
        _pf_set_has "$_is_guided" "$dst" && continue
        mkdir -p "$(dirname "$dst")"
        cp "$src" "$dst"
        echo "  ✅ Added $name"
    done
    if [ "${#_removals[@]}" -gt 0 ]; then
        printf '%s\n' "${_removals[@]}" | node "$update_plan_script" remove --project "$REPO_ROOT"
    fi

    # ─── Apply guidance files through the update guard (#280) ────
    local _guided_apply=() _guard_flags=() _apply_out _res _detail _note
    for entry in ${_updates[@]+"${_updates[@]}"} ${_new_files[@]+"${_new_files[@]}"} ${_kept[@]+"${_kept[@]}"}; do
        _e_dst="${entry#*|}"; _e_dst="${_e_dst%%|*}"
        _pf_set_has "$_is_guided" "$_e_dst" && _guided_apply+=("$entry")
    done
    if [ "${#_guided_apply[@]}" -gt 0 ]; then
        $overwrite_customized && _guard_flags+=("--overwrite-customized")
        if ! _apply_out="$(_pf_update_guard "$update_guard" apply "$source_path" "$REPO_ROOT" ${_guard_flags[@]+"${_guard_flags[@]}"} -- "${_guided_apply[@]}")"; then
            echo "ERROR: the update guard failed while writing guidance files." >&2
            _pf_gh_cleanup
            return 1
        fi
        while IFS=$'\t' read -r _res _e_rel _detail; do
            case "$_res" in
                added)     echo "  ✅ Added $_e_rel" ;;
                # A package.json that kept ranges the project raised says which (#435).
                updated)   _note=""; if [ -n "$_detail" ]; then _note=" ($_detail)"; fi; echo "  ✅ Updated $_e_rel$_note" ;;
                overwrote) echo "  ✅ Updated $_e_rel (your version backed up to $_detail)" ;;
                kept)      echo "  📝 Kept $_e_rel (customized); new version saved to $_detail" ;;
            esac
        done <<< "$_apply_out"
    fi

    # ─── Update .forge.json templateVersion ───────────────────────
    if [ -f "$config_path" ]; then
        local config_tmp
        config_tmp="$(mktemp "${config_path}.update.XXXXXX")"
        if ! node -e "const fs=require('node:fs'); const config=JSON.parse(fs.readFileSync(0,'utf8')); config.templateVersion=process.argv[1]; process.stdout.write(JSON.stringify(config,null,2)+'\n')" "$source_version" < "$config_path" > "$config_tmp"; then
            rm -f "$config_tmp"
            echo "ERROR: Could not update $config_path; the original config was preserved." >&2
            _pf_gh_cleanup
            return 1
        fi
        mv "$config_tmp" "$config_path"
        echo "  ✅ Updated .forge.json templateVersion to $source_version"

        # Add missing modelRouting / hooks defaults. Shared with pforge.ps1 (#299).
        _pf_migrate_forge_config "$REPO_ROOT" "$source_path"
    fi

    # ─── Refresh consumer .gitignore managed block (Issue #211) ───────
    pf_update_gitignore "$REPO_ROOT"

    echo ""
    echo "Update complete: v$current_version → v$source_version"
    _PF_UPDATE_APPLIED=1
    _PF_UPDATE_SOURCE_DIR="$source_path"
    echo "Run 'pforge check' to validate the updated setup."

    # v2.53.1 — invalidate version caches so smith/dashboard pick up fresh state.
    for cache_rel in ".forge/version-check.json" ".forge/install-health.json"; do
        rm -f "$REPO_ROOT/$cache_rel" 2>/dev/null || true
    done
    # Write a fresh update-check.json so the next check returns isNewer=false
    # without hitting the network (Fix A — self-update invalidates cache).
    node --input-type=module -e "
import { writeFreshCache } from './pforge-mcp/update-check.mjs';
writeFreshCache(process.argv[1], process.argv[2]);
" "$REPO_ROOT" "$source_version" 2>/dev/null || true

    # Check if MCP files were updated — remind to reinstall deps
    local mcp_updated=false
    for entry in ${_updates[@]+"${_updates[@]}"} ${_new_files[@]+"${_new_files[@]}"}; do
        local entry_name="${entry##*|}"
        if [[ "$entry_name" == pforge-mcp/* ]]; then
            mcp_updated=true
            break
        fi
    done
    # With --force the dependencies are installed even when no file of the package changed (#428).
    if [ "$mcp_updated" = true ] || $force; then
        pf_install_framework_deps "$REPO_ROOT" pforge-mcp
    fi
    if [ "$mcp_updated" = true ]; then
        # Detect if MCP server is running and advise restart
        if curl -s --max-time 2 "http://localhost:3100/api/status" >/dev/null 2>&1; then
            echo ""
            echo "⚠️  MCP server is running on port 3100 — restart it to pick up changes."
            echo "  Stop the current server, then: node pforge-mcp/server.mjs"
        fi
    fi

    # Auto-install pforge-master dependencies if its files were updated.
    # pforge-master declares @modelcontextprotocol/sdk + ws as runtime deps,
    # so missing node_modules breaks the forge-master-chat MCP stdio server.
    local fm_updated=false
    for entry in ${_updates[@]+"${_updates[@]}"} ${_new_files[@]+"${_new_files[@]}"}; do
        local entry_name="${entry##*|}"
        if [[ "$entry_name" == pforge-master/* ]]; then
            fm_updated=true
            break
        fi
    done
    if [ "$fm_updated" = true ] || $force; then
        pf_install_framework_deps "$REPO_ROOT" pforge-master
    fi

    # Check if CLI itself was updated
    local cli_updated=false
    for entry in ${_updates[@]+"${_updates[@]}"} ${_new_files[@]+"${_new_files[@]}"}; do
        local entry_name="${entry##*|}"
        if [ "$entry_name" = "pforge.ps1" ] || [ "$entry_name" = "pforge.sh" ]; then
            cli_updated=true
            break
        fi
    done
    _PF_UPDATE_WRAPPER_CHANGED=$cli_updated
    if [ "$cli_updated" = true ]; then
        echo ""
        echo "ℹ️  CLI scripts (pforge.ps1/pforge.sh) were updated."
        echo "  The new version is already on disk. No restart needed."
    fi

    # Bootstrap nudge: when SDK or Forge-Master files are NEW (not just updated)
    # AND the wrapper was self-updated, the consumer was almost certainly on a
    # pre-v3.19 wrapper that didn't know to copy these subpackages. The current
    # run *did* copy them, but in pathological cases (interrupted run, partial
    # copy) a second invocation is the safest heal. Scoped to subpackage adds.
    local new_subpkg_count=0
    for entry in ${_new_files[@]+"${_new_files[@]}"}; do
        local entry_name="${entry##*|}"
        if [[ "$entry_name" == pforge-sdk/* || "$entry_name" == pforge-master/* ]]; then
            new_subpkg_count=$((new_subpkg_count + 1))
        fi
    done
    if [ "$new_subpkg_count" -gt 0 ] && [ "$cli_updated" = true ]; then
        echo ""
        echo "ℹ️  Newly added: pforge-sdk and/or pforge-master subpackages ($new_subpkg_count file(s))."
        echo "  These weren't shipped to consumers before v3.19.0. Run 'pforge smith' to confirm,"
        echo "  or 'pforge self-update' once more if anything still validates missing."
    fi

    # ─── --from-github: audit log + cleanup ──────────────────────
    if $from_github && ! $dry_run; then
        local files_changed=$(( ${#_updates[@]} + ${#_new_files[@]} ))
        local audit_json="{\"tag\":\"$resolved_tag\",\"sha256\":\"$gh_sha256\",\"sizeBytes\":$gh_size_bytes,\"source\":\"manual\",\"filesChanged\":$files_changed,\"outcome\":\"success\"}"
        echo "$audit_json" | node "$REPO_ROOT/pforge-mcp/update-from-github.mjs" audit --project-dir "$REPO_ROOT" >/dev/null 2>&1 || true
    fi
    _pf_gh_cleanup
}

# Parses `analyze` / `diagnose` arguments into ANALYSIS_* globals. Flags may come
# before or after the target; the first non-flag token is the target. --models
# implies a quorum run. Twin of Get-AnalysisArgs in pforge.ps1.
parse_analysis_args() {
    ANALYSIS_TARGET="" ANALYSIS_MODE="" ANALYSIS_MODELS="" ANALYSIS_QUORUM="" ANALYSIS_PRESET=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --quorum)   ANALYSIS_QUORUM=1 ;;
            --quorum=*) ANALYSIS_QUORUM=1; ANALYSIS_PRESET="${1#--quorum=}" ;;
            --mode|--models)
                if [ $# -lt 2 ]; then
                    echo "ERROR: $1 requires a value." >&2
                    exit 1
                fi
                if [ "$1" = "--mode" ]; then ANALYSIS_MODE="$2"; else ANALYSIS_MODELS="$2"; ANALYSIS_QUORUM=1; fi
                shift ;;
            --*)
                echo "ERROR: Unknown option '$1'." >&2
                exit 1 ;;
            *)  if [ -z "$ANALYSIS_TARGET" ]; then ANALYSIS_TARGET="$1"; fi ;;
        esac
        shift
    done
}

# Prints the target relative to the current directory, then the repo root; exits 1 when missing.
resolve_analysis_target() {
    local target="$1" label="$2"
    if [ -f "$target" ]; then echo "$target"; return; fi
    if [ -f "$REPO_ROOT/$target" ]; then echo "$REPO_ROOT/$target"; return; fi
    echo "ERROR: $label not found: $target" >&2
    exit 1
}

# Multi-model runs live in the orchestrator (pforge-mcp/orchestrator/analysis-cli.mjs),
# which validates --mode and the preset and writes .forge/analysis/<name>-<ts>.json.
run_analysis_orchestrator() {
    local command="$1" target="$2"
    local node_args=("$REPO_ROOT/pforge-mcp/orchestrator.mjs" "--$command" "$target")
    if [ -n "$ANALYSIS_MODE" ];   then node_args+=("--mode" "$ANALYSIS_MODE"); fi
    if [ -n "$ANALYSIS_MODELS" ]; then node_args+=("--models" "$ANALYSIS_MODELS"); fi
    if [ -n "$ANALYSIS_PRESET" ]; then node_args+=("--preset" "$ANALYSIS_PRESET"); fi
    node "${node_args[@]}"
    exit $?
}

# ─── Command: diagnose ─────────────────────────────────────────────────
cmd_diagnose() {
    parse_analysis_args "$@"
    if [ -z "$ANALYSIS_TARGET" ]; then
        echo "ERROR: Source file required." >&2
        echo "  Usage: pforge diagnose <file> [--models m1,m2] [--quorum=<preset>]" >&2
        echo "  Example: pforge diagnose src/services/billing.ts" >&2
        exit 1
    fi
    if [ -n "$ANALYSIS_MODE" ]; then
        echo "ERROR: --mode applies to pforge analyze only." >&2
        exit 1
    fi
    local file
    file="$(resolve_analysis_target "$ANALYSIS_TARGET" "Source file")" || exit 1
    print_manual_steps "diagnose" \
        "Send the file to each quorum model for an independent bug investigation" \
        "Synthesize root causes and fixes with the reviewer model" \
        "Save the report to .forge/analysis/diagnose-*"
    run_analysis_orchestrator "diagnose" "$file"
}

# ─── Command: analyze ──────────────────────────────────────────────────
# The "- [ ] text" items under "## Acceptance Criteria", one per line, up to the next "---" or "##"
# heading (meta-bug #387). Reads the plan on stdin.
analyze_checkbox_criteria() {
    awk '
        done { next }
        tolower($0) ~ /## acceptance criteria/ { in_section = 1; next }
        in_section && ($0 ~ /^[[:space:]]*---[[:space:]]*$/ || $0 ~ /^##[[:space:]]/) { done = 1; next }
        in_section && match($0, /^[[:space:]]*-[[:space:]]*\[[ xX]\][[:space:]]*/) {
            item = substr($0, RLENGTH + 1)
            sub(/[[:space:]]+$/, "", item)
            if (length(item) > 0) print item
        }
    '
}

# The text of every "- **MUST**: text" line (pass MUST) or "- **SHOULD**: text" line (pass SHOULD) of
# the plan on stdin, one per line, read the way pforge.ps1 reads them (meta-bugs #376, #389): the marker
# is matched in capitals only, and a line with nothing after it is not a criterion. A trailing carriage
# return goes with the trailing space.
analyze_marked_criteria() {
    sed -nE "s/^[[:space:]]*[-*][[:space:]]*\*\*$1\*\*[[:space:]:]+(.+)\$/\1/p" | sed -E 's/[[:space:]]+$//'
}

# The MUST criteria of a plan, one per line, read the way pforge.ps1 reads them
# (meta-bugs #376, #387): "- **MUST**: text" lines and, for a plan with no MUST or SHOULD
# line at all, the "- [ ] text" items under "## Acceptance Criteria". Reads the plan on stdin.
analyze_must_criteria() {
    local plan must should_count
    plan="$(tr -d '\r')"
    must="$(printf '%s\n' "$plan" | analyze_marked_criteria MUST)"
    if [ -n "$must" ]; then
        printf '%s\n' "$must"
        return 0
    fi
    should_count="$(printf '%s\n' "$plan" | grep -cE '^[[:space:]]*[-*][[:space:]]*\*\*SHOULD\*\*[[:space:]:]+.' || true)"
    if [ "$should_count" -gt 0 ]; then
        return 0
    fi
    printf '%s\n' "$plan" | analyze_checkbox_criteria
}

# Sets the variable named by $2 to the number of non-empty lines in $1. It starts no process: under Git Bash
# on Windows each one costs a good part of a second, and a count made with grep or wc was one of dozens in an
# analyze run (meta-bug #389).
analyze_count_lines() {
    local line count=0
    while IFS= read -r line; do
        if [ -n "$line" ]; then
            count=$((count + 1))
        fi
    done <<< "$1"
    printf -v "$2" '%d' "$count"
}

# The criteria no slice refers to, in the order given (meta-bug #389): the rule of Get-UntracedCriteria
# in pforge.ps1. A slice runs from its "## / ### / #### Slice N" heading to the next heading of the same
# or a higher level; deeper headings stay inside it and a line inside a code fence is never a heading. It
# refers to a criterion when it contains one of the criterion's significant words: the distinct words of
# more than four letters, digits or underscores, split at any other character and compared without regard
# to case. A criterion with no such word has nothing to judge by and counts as traced. $1 is a file of
# criteria; the plan is read on stdin. LC_ALL=C keeps the word and case rules byte-for-byte ASCII, as in
# pforge.ps1.
analyze_untraced_criteria() {
    tr -d '\r' | LC_ALL=C awk -v criteria_file="$1" '
        function heading_depth(line) {
            if (match(line, /^#+/) && substr(line, RLENGTH + 1, 1) ~ /[ \t]/) return RLENGTH
            return 0
        }
        function is_slice_heading(line, depth,    rest, after) {
            if (depth < 2 || depth > 4) return 0
            rest = substr(line, depth + 1)
            if (!match(rest, /^[ \t]+Slice[ \t]+[0-9]+/)) return 0
            after = substr(rest, RSTART + RLENGTH, 1)
            return (after == "" || after !~ /[A-Za-z0-9_]/)
        }
        BEGIN {
            count = 0
            while ((getline criterion < criteria_file) > 0) {
                count++
                text[count] = criterion
                cleaned = tolower(criterion)
                gsub(/[^a-z0-9_]+/, " ", cleaned)
                words = split(cleaned, parts, " ")
                keywords[count] = 0
                for (w = 1; w <= words; w++) {
                    if (length(parts[w]) > 4 && !((count, parts[w]) in seen)) {
                        seen[count, parts[w]] = 1
                        keywords[count]++
                        key[count, keywords[count]] = parts[w]
                    }
                }
            }
            close(criteria_file)
            slices = 0; in_slice = 0; in_fence = 0; slice_depth = 0
        }
        {
            line = tolower($0)
            if ($0 ~ /^[ \t]*(```|~~~)/) {
                in_fence = !in_fence
                if (in_slice) body[slices] = body[slices] "\n" line
                next
            }
            if (in_fence) {
                if (in_slice) body[slices] = body[slices] "\n" line
                next
            }
            depth = heading_depth($0)
            if (is_slice_heading($0, depth)) {
                slices++
                in_slice = 1
                slice_depth = depth
                body[slices] = line
            } else if (in_slice && depth > 0 && depth <= slice_depth) {
                in_slice = 0
            } else if (in_slice) {
                body[slices] = body[slices] "\n" line
            }
        }
        END {
            for (i = 1; i <= count; i++) {
                if (keywords[i] == 0) continue
                traced = 0
                for (s = 1; s <= slices && !traced; s++) {
                    for (k = 1; k <= keywords[i]; k++) {
                        if (index(body[s], key[i, k]) > 0) { traced = 1; break }
                    }
                }
                if (!traced) print text[i]
            }
        }
    '
}

# The files pforge.ps1 treats as the project's tests: everything under the usual test
# directories, plus any file named like a test. -prune keeps find out of dependency and
# build trees instead of walking them (meta-bug #319); the directory list mirrors
# $script:AnalyzeSkipDirs in pforge.ps1.
analyze_test_files() {
    local test_dir
    {
        for test_dir in tests test __tests__ spec Tests Test src/test src/tests; do
            [ -d "$REPO_ROOT/$test_dir" ] || continue
            find "$REPO_ROOT/$test_dir" \( -type d \( -name node_modules -o -name .git -o -name bin -o -name obj -o -name dist -o -name vendor \) -prune \) -o -type f -print 2>/dev/null || true
        done
        find "$REPO_ROOT" \( -type d \( -name node_modules -o -name .git -o -name bin -o -name obj -o -name dist -o -name vendor \) -prune \) -o -type f \( -iname "*.test.*" -o -iname "*.spec.*" -o -iname "*Tests.cs" -o -iname "*Test.java" -o -iname "*_test.go" -o -iname "test_*.py" -o -iname "*_test.py" \) -print 2>/dev/null || true
    } | sort -fu
}

# The criteria no test file matches, in plan order (meta-bug #376). A criterion is tested
# when some test file contains at least two of its first three words longer than four
# characters, case-insensitively: the rule of Get-UntestedMustCriteria in pforge.ps1.
# $1 is a file of criteria, $2 a file listing the test files; everything is read inside
# one awk process, so the number of files never reaches an argument-length limit.
analyze_untested_criteria() {
    awk -v criteria_file="$1" -v tests_file="$2" '
        BEGIN {
            count = 0
            while ((getline criterion < criteria_file) > 0) {
                count++
                text[count] = criterion
                cleaned = criterion
                gsub(/[^[:alnum:]_[:space:]]/, "", cleaned)
                words = split(cleaned, parts, /[[:space:]]+/)
                keywords[count] = 0
                for (w = 1; w <= words && keywords[count] < 3; w++) {
                    if (length(parts[w]) > 4) {
                        keywords[count]++
                        key[count, keywords[count]] = tolower(parts[w])
                    }
                }
                tested[count] = 0
            }
            close(criteria_file)
            remaining = count
            while (remaining > 0 && (getline path < tests_file) > 0) {
                for (i = 1; i <= count; i++) for (k = 1; k <= 3; k++) found[i, k] = 0
                while ((getline line < path) > 0) {
                    lower = tolower(line)
                    for (i = 1; i <= count; i++) {
                        if (tested[i]) continue
                        for (k = 1; k <= keywords[i]; k++) {
                            if (!found[i, k] && index(lower, key[i, k]) > 0) found[i, k] = 1
                        }
                    }
                }
                close(path)
                for (i = 1; i <= count; i++) {
                    if (tested[i]) continue
                    hits = 0
                    for (k = 1; k <= keywords[i]; k++) hits += found[i, k]
                    if (hits >= 2) { tested[i] = 1; remaining-- }
                }
            }
            for (i = 1; i <= count; i++) if (!tested[i]) print text[i]
        }
    '
}

cmd_analyze() {
    parse_analysis_args "$@"
    if [ -z "$ANALYSIS_TARGET" ]; then
        echo "ERROR: Plan file required." >&2
        echo "  Usage: pforge analyze <plan-file> [--quorum[=<preset>]] [--models m1,m2] [--mode plan|file]" >&2
        exit 1
    fi
    local plan_file
    plan_file="$(resolve_analysis_target "$ANALYSIS_TARGET" "Plan file")" || exit 1

    if [ -n "$ANALYSIS_QUORUM" ]; then
        print_manual_steps "analyze --quorum" \
            "Send the plan or source file to each quorum model for an independent review" \
            "Synthesize the reviews with the reviewer model" \
            "Save the report to .forge/analysis/"
        run_analysis_orchestrator "analyze" "$plan_file"
    fi

    # The scorer reads its target as a plan; a source file used to be scored as an empty
    # plan after a slow repo-wide scan (meta-bug #319). Twin of the pforge.ps1 check:
    # .md/.markdown are plans unless --mode says otherwise.
    local analyze_mode="$ANALYSIS_MODE"
    if [ -z "$analyze_mode" ]; then
        case "$(echo "$plan_file" | tr '[:upper:]' '[:lower:]')" in
            *.md|*.markdown) analyze_mode="plan" ;;
            *)               analyze_mode="file" ;;
        esac
    fi
    if [ "$analyze_mode" != "plan" ]; then
        echo "ERROR: pforge analyze scores plan files only; '$ANALYSIS_TARGET' was read as a source file (mode '$analyze_mode')." >&2
        echo "  For a code review, run: pforge analyze $ANALYSIS_TARGET --quorum   (multi-model; spends tokens)" >&2
        echo "  For a bug investigation, run: pforge diagnose $ANALYSIS_TARGET" >&2
        echo "  To score a Markdown file as a plan, pass --mode plan." >&2
        exit 1
    fi

    print_manual_steps "analyze" \
        "Parse plan for requirements, slices, gates, scope" \
        "Cross-reference git changes against scope contract" \
        "Match acceptance criteria against test files" \
        "Score traceability, coverage, completeness, gates"

    local plan_content
    plan_content="$(cat "$plan_file")"
    local plan_name
    plan_name="$(basename "$plan_file" .md)"

    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║       Plan Forge — Analyze                                   ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo ""
    echo "Plan: $plan_name"
    echo ""

    local score_trace=0 score_coverage=0 score_tests=0 score_gates=0

    # ═══════════════════════════════════════════════════════════════
    # 1. TRACEABILITY
    # ═══════════════════════════════════════════════════════════════
    echo "Traceability:"

    # The criteria are read once, by the rules of pforge.ps1, and counted from what was read, so what is
    # counted is what is scored. The counts start no process (see analyze_count_lines).
    local must_text should_text must_count should_count slice_count
    must_text="$(analyze_marked_criteria MUST <<< "$plan_content")"
    should_text="$(analyze_marked_criteria SHOULD <<< "$plan_content")"
    analyze_count_lines "$must_text" must_count
    analyze_count_lines "$should_text" should_count
    # grep -c prints its own 0 on no match (exit 1); "|| echo 0" appended a
    # second line and broke the arithmetic below.
    # Accept h2/h3/h4 headers to match the canonical parser at
    # pforge-mcp/orchestrator/plan-parser.mjs (/^#{2,4}\s+Slice\s+\d+\b/).
    slice_count=$(echo "$plan_content" | grep -cE '^#{2,4}[[:space:]]+Slice[[:space:]]+[0-9]' || true)
    local total_criteria=$((must_count + should_count))
    # With no MUST or SHOULD line the "- [ ]" items under "## Acceptance Criteria" are the
    # criteria, all counted as MUST, as in pforge.ps1 (#387).
    if [ "$total_criteria" -eq 0 ]; then
        must_text="$(analyze_checkbox_criteria <<< "$plan_content")"
        analyze_count_lines "$must_text" must_count
        total_criteria=$must_count
    fi
    local trace_judged=false
    if [ "$total_criteria" -gt 0 ]; then
        echo "  ✅ $total_criteria acceptance criteria ($must_count MUST, $should_count SHOULD)"
        # Twin of the pforge.ps1 step (meta-bug #389): a criterion counts only when a slice refers to
        # it. This used to score 25/25 for any plan with criteria, whatever its slices said.
        trace_judged=true
        local criteria_listing untraced_criteria untraced_total criterion
        criteria_listing="$(mktemp)"
        {
            [ -z "$must_text" ] || printf '%s\n' "$must_text"
            [ -z "$should_text" ] || printf '%s\n' "$should_text"
        } > "$criteria_listing"
        untraced_criteria="$(analyze_untraced_criteria "$criteria_listing" <<< "$plan_content")"
        rm -f "$criteria_listing"
        analyze_count_lines "$untraced_criteria" untraced_total
        echo "  ✅ $((total_criteria - untraced_total))/$total_criteria acceptance criteria traced to a slice"
        while IFS= read -r criterion; do
            [ -n "$criterion" ] || continue
            if [ "${#criterion}" -gt 70 ]; then
                criterion="${criterion:0:70}..."
            fi
            echo "  ⚠️  No slice mentions: $criterion"
        done <<< "$untraced_criteria"
        score_trace=$((25 * (total_criteria - untraced_total) / total_criteria))
    else
        if echo "$plan_content" | grep -qiE 'acceptance criteria|definition of done'; then
            echo "  ✅ Acceptance criteria section detected (non-standard format)"
            score_trace=15
        else
            echo "  ⚠️  No MUST/SHOULD criteria found"
        fi
    fi

    if [ "$slice_count" -gt 0 ]; then
        echo "  ✅ $slice_count execution slices found"
        # The floor for a plan with no criteria to judge; a plan whose criteria nothing traces scores 0.
        if [ "$trace_judged" != true ] && [ "$score_trace" -eq 0 ]; then
            score_trace=10
        fi
    else
        echo "  ⚠️  No execution slices found"
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 2. SCOPE COMPLIANCE
    # ═══════════════════════════════════════════════════════════════
    echo "Coverage:"

    local changed_files
    changed_files="$(git diff --name-only 2>/dev/null; git diff --cached --name-only 2>/dev/null)"
    changed_files="$(echo "$changed_files" | sort -u | grep -v '^$' || true)"
    local total_changed
    total_changed="$(echo "$changed_files" | grep -c '.' || true)"

    local violations=0 out_of_scope=0 in_scope=0

    if [ "$total_changed" -gt 0 ]; then
        load_plan_scope_hints "$plan_content"

        while IFS= read -r file; do
            [ -z "$file" ] && continue
            plan_scope_verdict "$file"
            case "$PLAN_VERDICT" in
                forbidden) violations=$((violations + 1)) ;;
                in-scope)  in_scope=$((in_scope + 1)) ;;
                *)         out_of_scope=$((out_of_scope + 1)) ;;
            esac
        done <<< "$changed_files"

        echo "  ✅ $total_changed changed files analyzed"
        [ "$violations" -gt 0 ] && echo "  ❌ $violations forbidden file(s) touched"
        [ "$out_of_scope" -gt 0 ] && echo "  ⚠️  $out_of_scope file(s) outside Scope Contract"
        [ "$violations" -eq 0 ] && [ "$out_of_scope" -eq 0 ] && echo "  ✅ All changes within Scope Contract"

        score_coverage=$((25 * in_scope / total_changed))
        [ "$violations" -gt 0 ] && score_coverage=$((score_coverage > 10 ? score_coverage - 10 : 0))
    else
        echo "  ✅ No uncommitted changes (analyzing plan structure only)"
        score_coverage=25
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 3. CRITERION → TEST TRACEABILITY
    # ═══════════════════════════════════════════════════════════════
    echo "Test Coverage:"

    # Twin of the pforge.ps1 step (meta-bug #376): a MUST criterion counts only when a
    # test file matches it. This used to count test files and MUST criteria and score
    # any plan with at least one of each 25/25.
    local criteria_file tests_file must_total test_file_count tested_must untested untested_count criterion
    criteria_file="$(mktemp)"
    tests_file="$(mktemp)"
    printf '%s\n' "$plan_content" | analyze_must_criteria > "$criteria_file"
    analyze_test_files > "$tests_file"
    must_total="$(wc -l < "$criteria_file" | tr -d ' ')"
    test_file_count="$(wc -l < "$tests_file" | tr -d ' ')"

    if [ "$must_total" -gt 0 ]; then
        untested="$(analyze_untested_criteria "$criteria_file" "$tests_file")"
        untested_count=0
        if [ -n "$untested" ]; then
            untested_count="$(printf '%s\n' "$untested" | wc -l | tr -d ' ')"
        fi
        tested_must=$((must_total - untested_count))
        echo "  ✅ $tested_must/$must_total MUST criteria have matching tests"
        while IFS= read -r criterion; do
            [ -n "$criterion" ] || continue
            if [ "${#criterion}" -gt 70 ]; then
                criterion="${criterion:0:70}..."
            fi
            echo "  ⚠️  No test found for: $criterion"
        done <<< "$untested"
        score_tests=$((25 * tested_must / must_total))
    else
        echo "  ⚠️  No MUST criteria to trace (plan may use alternate format)"
        score_tests=15
    fi

    if [ "$test_file_count" -gt 0 ]; then
        echo "  ✅ $test_file_count test file(s) found in project"
    else
        echo "  ⚠️  No test files found"
    fi
    rm -f "$criteria_file" "$tests_file"

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 4. VALIDATION GATES
    # ═══════════════════════════════════════════════════════════════
    echo "Validation Gates:"

    local gates_found=0
    gates_found=$(echo "$plan_content" | grep -ciE 'validation gate|build.*pass|test.*pass|\- \[ \].*build|\- \[ \].*test' || true)

    if [ "$gates_found" -gt 0 ]; then
        echo "  ✅ $gates_found validation gate reference(s) found"
        score_gates=25
    elif [ "$slice_count" -gt 0 ]; then
        echo "  ⚠️  Slices found but no explicit validation gates"
        score_gates=10
    else
        echo "  ⚠️  No validation gates found"
        score_gates=0
    fi

    # Gate command lint — the parser contract run-plan's pre-flight enforces.
    # Twin of the pforge.ps1 analyze block; the plan and module paths travel
    # through env vars and a file:// URL so no path needs shell quoting.
    local lint_js='const { pathToFileURL } = await import("node:url"); const m = await import(pathToFileURL(process.env.PFORGE_LINT_MODULE).href); const r = m.lintGateCommands(process.env.PFORGE_LINT_PLAN, process.env.PFORGE_LINT_CWD); for (const e of r.errors) console.log("E " + e.message); for (const w of r.warnings) console.log("W " + w.message); console.log("LINT_OK");'
    local lint_out=""
    if [ -f "$REPO_ROOT/pforge-mcp/orchestrator/gate-helpers.mjs" ]; then
        lint_out="$(PFORGE_LINT_MODULE="$REPO_ROOT/pforge-mcp/orchestrator/gate-helpers.mjs" \
            PFORGE_LINT_PLAN="$plan_file" PFORGE_LINT_CWD="$REPO_ROOT" \
            node --input-type=module -e "$lint_js" 2>/dev/null || true)"
    fi
    if [[ $'\n'"$lint_out"$'\n' == *$'\nLINT_OK\n'* ]]; then
        local lint_errors lint_warnings
        lint_errors="$(printf '%s\n' "$lint_out" | grep -c '^E ' || true)"
        lint_warnings="$(printf '%s\n' "$lint_out" | grep -c '^W ' || true)"
        if [ "${lint_errors:-0}" -gt 0 ]; then
            echo "  ❌ Gate lint: $lint_errors error(s) — plan will fail at runtime"
            printf '%s\n' "$lint_out" | sed -n 's/^E /     /p'
            score_gates=$((score_gates > 5 * lint_errors ? score_gates - 5 * lint_errors : 0))
        fi
        if [ "${lint_warnings:-0}" -gt 0 ]; then
            echo "  ⚠️  Gate lint: $lint_warnings warning(s)"
            printf '%s\n' "$lint_out" | sed -n 's/^W /     /p'
            score_gates=$((score_gates > 2 * lint_warnings ? score_gates - 2 * lint_warnings : 0))
        fi
        if [ "${lint_errors:-0}" -eq 0 ] && [ "${lint_warnings:-0}" -eq 0 ]; then
            echo "  ✅ Gate lint: all commands pass pre-flight checks"
        fi
    fi

    # Deferred work markers in changed files
    local marker_count=0
    if [ "$total_changed" -gt 0 ]; then
        while IFS= read -r file; do
            [ -z "$file" ] && continue
            local full_path="$REPO_ROOT/$file"
            if [ -f "$full_path" ]; then
                local mc
                mc=$(grep -ciE 'TODO|FIXME|HACK|stub|placeholder|mock data' "$full_path" 2>/dev/null || true)
                marker_count=$((marker_count + ${mc:-0}))
            fi
        done <<< "$changed_files"
    fi

    if [ "$marker_count" -eq 0 ]; then
        echo "  ✅ 0 deferred-work markers in changed files"
    else
        echo "  ⚠️  $marker_count deferred-work marker(s) in changed files"
        score_gates=$((score_gates > 5 ? score_gates - 5 : 0))
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # CONSISTENCY SCORE
    # ═══════════════════════════════════════════════════════════════
    local total_score=$((score_trace + score_coverage + score_tests + score_gates))

    echo "Consistency Score: $total_score/100"
    echo "  - Traceability: $score_trace/25"
    echo "  - Coverage: $score_coverage/25"
    echo "  - Test Coverage: $score_tests/25"
    echo "  - Gates: $score_gates/25"

    echo ""
    echo "────────────────────────────────────────────────────"
    echo "  ${total_criteria:-0} requirements  |  $slice_count slices  |  ${total_changed:-0} files  |  $total_score% consistent"
    echo "────────────────────────────────────────────────────"

    if [ "$total_score" -lt 60 ]; then
        echo ""
        echo "ANALYSIS FAILED — score below 60%."
        exit 1
    elif [ "$total_score" -lt 80 ]; then
        echo ""
        echo "ANALYSIS WARNING — score below 80%."
        exit 0
    else
        echo ""
        echo "ANALYSIS PASSED — strong consistency."
        exit 0
    fi
}

# ─── Command: self-update (Phase AUTO-UPDATE-01 Slice 2) ──────────────
# When the update replaced pforge.sh itself, this shell ran the OLD update
# logic, which does not know about anything a newer release added (for example
# .github/automations in 3.31). Re-run update from the same downloaded release
# with the NEW wrapper so those reach the project too. Files the first pass
# already wrote are identical, so they are left alone.
_pf_self_update_second_pass() {
    [ "${_PF_UPDATE_WRAPPER_CHANGED:-false}" = true ] || return 0
    [ -n "${_PF_UPDATE_SOURCE_DIR:-}" ] && [ -d "$_PF_UPDATE_SOURCE_DIR" ] || return 0
    [ -f "$REPO_ROOT/pforge.sh" ] || return 0
    echo ""
    echo "Applying the new release's update steps (pforge.sh itself was updated)..."
    if ! bash "$REPO_ROOT/pforge.sh" update "$_PF_UPDATE_SOURCE_DIR" --force --yes; then
        echo "  ⚠ The second update pass failed. Run 'pforge update' once more to finish." >&2
    fi
}

_pf_self_update_clear_cache() {
    local path
    for path in ${_PF_UPDATE_CACHE_PATHS[@]+"${_PF_UPDATE_CACHE_PATHS[@]}"}; do
        [ -n "$path" ] && [ -e "$path" ] && rm -rf "$path"
    done
    return 0
}

cmd_self_update() {
    print_manual_steps "self-update" \
        "Force-refresh the update check (bypass 24h cache)" \
        "If a newer version exists, prompt for confirmation" \
        "Delegate to 'pforge update --from-github --tag <latest>'" \
        "With --verify: run 'pforge check' + 'pforge smith' in subprocesses after a successful update"

    local auto_yes=false dry_run=false force_heal=false verify=false overwrite_customized=false
    for arg in "$@"; do
        case "$arg" in
            --yes|-y) auto_yes=true ;;
            --dry-run) dry_run=true ;;
            --force) force_heal=true ;;
            --verify) verify=true ;;
            --overwrite-customized) overwrite_customized=true ;;
        esac
    done

    # Read autoUpdate.enabled from .forge.json (default false)
    local au_enabled=false
    if [ -f "$REPO_ROOT/.forge.json" ]; then
        local au_val
        au_val="$(json_get "$REPO_ROOT/.forge.json" autoUpdate.enabled false)"
        [ "$au_val" = "True" ] || [ "$au_val" = "true" ] && au_enabled=true
    fi
    if [ "$au_enabled" = false ]; then
        echo "  ℹ Auto-update is opt-in; this is a manual invocation."
        echo "    Set autoUpdate.enabled = true in .forge.json to suppress this notice."
    fi

    # Force-refresh update check via node helper
    local node_helper="$REPO_ROOT/pforge-mcp/update-check.mjs"
    if [ ! -f "$node_helper" ]; then
        echo "ERROR: update-check.mjs not found at $node_helper" >&2
        exit 1
    fi

    echo "Checking for updates (force refresh)..."
    # The INSTALLED Plan Forge version comes from .forge.json's templateVersion —
    # NOT the project-root VERSION file, which in most consumer projects holds
    # the consumer's OWN application version (reading it misreports e.g. an app
    # at 3.32.0 as "Plan Forge 3.32.0" and blocks self-update as a downgrade).
    local current_version=""
    if [ -f "$REPO_ROOT/.forge.json" ]; then
        current_version="$(json_get "$REPO_ROOT/.forge.json" templateVersion)"
    fi
    if [ -z "$current_version" ] && [ -f "$REPO_ROOT/VERSION" ]; then
        # Fallback: Plan Forge's own dev repo (no .forge.json) or a legacy
        # install missing templateVersion — there the root VERSION is Plan Forge's.
        current_version="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
    fi
    [ -z "$current_version" ] && current_version="unknown"

    # runSelfUpdateCheck says why a check could not be made, and answers from the last check's cache when GitHub cannot
    # be asked (#446). It words all of it, so both shells print what it says. What reaches the case below has to be its
    # JSON: a check that did not run must not read as "current" (meta-bug: client stuck on v2.66.0 saw 'Already current'
    # after an API failure). `|| true` lets a node that failed (an update-check.mjs without runSelfUpdateCheck, say) reach
    # that check instead of ending the script, under set -e, with no message.
    local check_script="import { runSelfUpdateCheck } from './pforge-mcp/update-check.mjs'; console.log(JSON.stringify(await runSelfUpdateCheck({ currentVersion: process.argv[1], projectDir: process.argv[2] })));"
    local check_result
    check_result="$(node --input-type=module -e "$check_script" "$current_version" "$REPO_ROOT" 2>&1 | _pf_last_json)" || true
    case "$check_result" in
        "{"*) ;;
        *)
            echo "ERROR: Failed to parse update check output: $check_result" >&2
            exit 1
            ;;
    esac

    local check_failed
    check_failed="$(printf '%s' "$check_result" | json_pick checkFailed false)"

    local is_newer
    is_newer="$(printf '%s' "$check_result" | json_pick isNewer false)"

    local latest_ver
    latest_ver="$(printf '%s' "$check_result" | json_pick latest)"

    # Check-failed path: tell the user the check didn't complete, and why, instead of claiming they're current.
    # Without a version there is no tag to install either, so --force cannot go on: it built the tag "v" from the
    # missing version and the download then said "Tag 'v' not found".
    if { [ "$check_failed" = "True" ] || [ "$check_failed" = "true" ]; } || [ -z "$latest_ver" ]; then
        local check_reason
        check_reason="$(printf '%s' "$check_result" | json_pick reason.message)"
        [ -n "$check_reason" ] || check_reason="GitHub API unreachable, rate-limited, or timed out."
        echo "  ⚠ Could not check for updates — $check_reason" >&2
        echo "    Your local version is v$current_version. This is NOT a confirmation that it is current." >&2
        if $force_heal; then
            echo "    --force installs the latest release, so it needs a successful check to know which one that is." >&2
        fi
        exit 2
    fi

    # GitHub could not be asked just now, but the last check's answer is still fresh: use it, and say so.
    local check_notice
    check_notice="$(printf '%s' "$check_result" | json_pick notice)"
    if [ -n "$check_notice" ]; then
        echo "  ⚠ GitHub could not be asked for a fresh check — $(printf '%s' "$check_result" | json_pick liveCheckFailed.message)"
        echo "    $check_notice"
    fi

    # v2.53.3 — with --force, install the latest tagged release even when the
    # local install reports 'newer' (the classic "stuck on 2.54.0-dev copied
    # from a master sibling-clone" case). Without --force, preserve prior
    # behaviour: stop when already current.
    if [ "$is_newer" != "True" ] && [ "$is_newer" != "true" ] && ! $force_heal; then
        echo "  ✅ Already current (v$current_version)"
        if echo "$current_version" | grep -qE -- '-dev\b' && [ -n "$latest_ver" ]; then
            echo ""
            echo "  ℹ Your local VERSION ends in '-dev' but the latest tagged release is v$latest_ver."
            echo "    If this is an accidental install from a master clone, heal with:"
            echo "      pforge self-update --force"
        fi
        # v2.82.2 — explicit downgrade detection: warn when local VERSION is
        # HIGHER than the latest release (clean local, no -dev suffix).
        if [ -n "$latest_ver" ] && ! echo "$current_version" | grep -qE -- '-dev\b'; then
            local cur_core latest_core highest
            cur_core="$(echo "$current_version" | cut -d- -f1)"
            latest_core="$(echo "$latest_ver" | cut -d- -f1)"
            highest="$(printf '%s\n%s\n' "$cur_core" "$latest_core" | sort -V | tail -n1)"
            if [ "$highest" = "$cur_core" ] && [ "$cur_core" != "$latest_core" ]; then
                echo ""
                echo "  ⚠  Your local VERSION (v$current_version) is HIGHER than the latest GitHub release (v$latest_ver)."
                echo "    This usually means: a fork bumped past upstream, a manual VERSION edit, or a"
                echo "    sibling-clone install from a branch with a higher dev version baked in."
                echo "    'pforge self-update' is doing nothing on purpose — it refuses to silently downgrade."
                echo "    To force a downgrade anyway: pforge self-update --force --downgrade"
            fi
        fi
        exit 0
    fi

    local latest_tag="v$latest_ver"
    if [ "$is_newer" = "True" ] || [ "$is_newer" = "true" ]; then
        echo "  ⬆ New release available: $latest_tag (you have v$current_version)"
    else
        # v2.82.2 — force-heal path: distinguish heal-from-dev vs. real downgrade.
        local is_real_downgrade=false
        if [ -n "$latest_ver" ] && ! echo "$current_version" | grep -qE -- '-dev\b'; then
            local cur_core latest_core highest
            cur_core="$(echo "$current_version" | cut -d- -f1)"
            latest_core="$(echo "$latest_ver" | cut -d- -f1)"
            highest="$(printf '%s\n%s\n' "$cur_core" "$latest_core" | sort -V | tail -n1)"
            if [ "$highest" = "$cur_core" ] && [ "$cur_core" != "$latest_core" ]; then
                is_real_downgrade=true
            fi
        fi
        if $is_real_downgrade; then
            local allow_downgrade=false
            for a in "$@"; do [ "$a" = "--downgrade" ] && allow_downgrade=true; done
            echo ""
            echo "  ⚠  DOWNGRADE: self-update wants to install $latest_tag but you already have v$current_version."
            echo "    --force does NOT imply --downgrade. Re-run with: pforge self-update --force --downgrade"
            if ! $allow_downgrade; then exit 1; fi
            echo "  ↻ Proceeding with explicit downgrade (--downgrade): $latest_tag over v$current_version"
        else
            echo "  ↻ Forcing heal to latest tagged release: $latest_tag (you have v$current_version)"
        fi
    fi

    if $dry_run; then
        echo "  [dry-run] Would run: pforge update --from-github --tag $latest_tag"
        exit 0
    fi

    # Prompt unless --yes
    if [ "$auto_yes" = false ]; then
        printf "  Install %s now? [Y/n] " "$latest_tag"
        read -r answer
        if [ -n "$answer" ] && echo "$answer" | grep -qvi '^y'; then
            echo "  Cancelled."
            exit 0
        fi
    fi

    echo ""
    # The user confirmed above (or passed --yes), so update must not ask again:
    # unattended, its unanswered prompt cancelled the install while self-update
    # reported success.
    local update_args=(--from-github --tag "$latest_tag" --yes --keep-cache)
    $force_heal && update_args+=(--force)
    $overwrite_customized && update_args+=(--overwrite-customized)
    cmd_update "${update_args[@]}"

    if [ "${_PF_UPDATE_APPLIED:-0}" != 1 ]; then
        _pf_self_update_clear_cache
        echo "" >&2
        echo "  ✗ self-update: $latest_tag was not installed — the update did not apply any files (see above)." >&2
        exit 1
    fi
    _pf_self_update_second_pass
    _pf_self_update_clear_cache

    # --verify: run 'pforge check' + 'pforge smith' in subprocesses so the
    # just-updated wrapper code is exercised. Exits non-zero if either fails.
    if $verify; then
        echo ""
        echo "──────────────────────────────────────────────────────────────"
        echo "--verify: running 'pforge check' + 'pforge smith' (subprocess)"
        echo "──────────────────────────────────────────────────────────────"

        local pforge_script="$REPO_ROOT/pforge.sh"
        if [ ! -f "$pforge_script" ]; then
            echo "  ⚠ Cannot run --verify: pforge.sh not found at $pforge_script" >&2
            exit 1
        fi

        local check_exit=0 smith_exit=0
        echo ""
        echo "▶ pforge check"
        bash "$pforge_script" check || check_exit=$?

        echo ""
        echo "▶ pforge smith"
        bash "$pforge_script" smith || smith_exit=$?

        echo ""
        if [ "$check_exit" -eq 0 ] && [ "$smith_exit" -eq 0 ]; then
            echo "  ✅ --verify: check + smith both passed"
        else
            echo "  ⚠ --verify: check exit=$check_exit, smith exit=$smith_exit" >&2
            echo "    The update completed, but verification reported issues. Review output above." >&2
            exit 1
        fi
    fi
}

# ─── Command: doctor ───────────────────────────────────────────────────
cmd_doctor() {
    # Phase AUTO-UPDATE-01 Slice 2 — --refresh-version-cache flag
    for arg in "$@"; do
        if [ "$arg" = "--refresh-version-cache" ]; then
            local cleared=0
            local vc_file="$REPO_ROOT/.forge/version-check.json"
            local uc_file="$REPO_ROOT/.forge/update-check.json"
            [ -f "$vc_file" ] && rm -f "$vc_file" && cleared=$((cleared + 1))
            [ -f "$uc_file" ] && rm -f "$uc_file" && cleared=$((cleared + 1))
            if [ "$cleared" -gt 0 ]; then
                echo "  ✅ Version cache cleared ($cleared file(s) deleted) — next check will hit GitHub API."
            else
                echo "  ℹ No cache to clear."
            fi
            return 0
        fi
    done

    print_manual_steps "smith" \
        "Check that required tools are installed (git, VS Code, bash)" \
        "Verify VS Code settings for Copilot agent mode" \
        "Validate .forge.json and file counts per preset" \
        "Check version currency against Plan Forge source" \
        "Scan for common problems (duplicates, orphans, broken references)"

    local d_pass=0 d_fail=0 d_warn=0

    doctor_pass()  { echo "  ✅ $1"; d_pass=$((d_pass + 1)); }
    doctor_fail()  { echo "  ❌ $1"; [ -n "${2:-}" ] && echo "     FIX: $2"; d_fail=$((d_fail + 1)); }
    doctor_warn()  { echo "  ⚠️  $1"; [ -n "${2:-}" ] && echo "     FIX: $2"; d_warn=$((d_warn + 1)); }

    # JSON field reader with graceful fallback: prefers jq, falls back to
    # node -p (always available since Plan Forge requires Node). Never
    # fails under `set -e` even if the field is missing.
    _json_field() {
        local file="$1" field="$2"
        if [ ! -f "$file" ]; then return 0; fi
        if command -v jq >/dev/null 2>&1; then
            jq -r ".${field} // \"\"" "$file" 2>/dev/null || true
        else
            FIELD="$field" FILE="$file" node -e '
              try{const c=JSON.parse(require("fs").readFileSync(process.env.FILE,"utf8"));
                  const keys=process.env.FIELD.split(".");
                  let v=c; for(const k of keys){if(v==null)break; v=v[k];}
                  process.stdout.write(v==null?"":String(v));}
              catch(e){process.stdout.write("");}
            ' 2>/dev/null || true
        fi
    }

    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║       Plan Forge — The Smith                                  ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo ""

    # Detect whether this is the plan-forge dev repo itself. Several checks
    # only make sense in the dev repo — dashboard screenshots, site images,
    # CHANGELOG entries per framework bump, tempering coverage minima.
    # Downstream projects carry VERSION/.forge/ but shouldn't be graded on them.
    local is_planforge_dev=0
    if [ -d "$REPO_ROOT/presets" ] && [ -f "$REPO_ROOT/pforge-mcp/server.mjs" ]; then
        is_planforge_dev=1
    fi

    # ═══════════════════════════════════════════════════════════════
    # 1. ENVIRONMENT
    # ═══════════════════════════════════════════════════════════════
    echo "Environment:"

    # Git
    if command -v git &>/dev/null; then
        local git_ver
        git_ver="$(git --version 2>/dev/null | sed 's/git version //')"
        doctor_pass "git $git_ver"
    else
        doctor_fail "git not found" "Install from https://git-scm.com/downloads"
    fi

    # VS Code CLI
    if command -v code &>/dev/null; then
        local code_ver
        code_ver="$(code --version 2>/dev/null | head -1)"
        doctor_pass "code (VS Code CLI) ${code_ver:-found}"
    elif command -v code-insiders &>/dev/null; then
        doctor_pass "code-insiders (VS Code CLI) found"
    else
        doctor_warn "VS Code CLI not in PATH (optional)" "Open VS Code → Cmd+Shift+P → 'Shell Command: Install code in PATH'"
    fi

    # Bash version
    local bash_ver="${BASH_VERSION:-unknown}"
    doctor_pass "bash $bash_ver"

    # Optional: GitHub CLI
    if command -v gh &>/dev/null; then
        local gh_ver
        gh_ver="$(gh --version 2>/dev/null | head -1 | sed 's/gh version //' | sed 's/ .*//')"
        doctor_pass "gh (GitHub CLI) $gh_ver"
    else
        doctor_warn "gh (GitHub CLI) not found (optional)" "Install from https://cli.github.com/"
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 2. VS CODE CONFIGURATION
    # ═══════════════════════════════════════════════════════════════
    echo "VS Code Configuration:"

    local settings_path="$REPO_ROOT/.vscode/settings.json"
    if [ -f "$settings_path" ]; then
        # .vscode/settings.json is JSONC (#252). Drop whole-line // comments
        # before grepping so a commented-out setting is not reported as
        # configured. Only leading-// lines go, so "https://…" values survive.
        # Settings buried in a /* */ block still read as present — accepted,
        # since the shipped template uses line comments only.
        local settings_body
        settings_body="$(sed 's_^[[:space:]]*//.*$__' "$settings_path" 2>/dev/null)"

        # Check for key settings (basic grep — no jq dependency required)
        if grep -q '"chat.agent.enabled"' <<< "$settings_body"; then
            if grep -q '"chat.agent.enabled":[[:space:]]*true' <<< "$settings_body" || grep -q '"chat.agent.enabled": true' <<< "$settings_body"; then
                doctor_pass "chat.agent.enabled = true"
            else
                doctor_fail "chat.agent.enabled = false" "Set to true in .vscode/settings.json"
            fi
        else
            doctor_pass "chat.agent.enabled (default — OK)"
        fi

        if grep -q '"chat.useCustomizationsInParentRepositories"' <<< "$settings_body"; then
            if grep -q '"chat.useCustomizationsInParentRepositories": true' <<< "$settings_body"; then
                doctor_pass "chat.useCustomizationsInParentRepositories = true"
            else
                doctor_warn "chat.useCustomizationsInParentRepositories is not true" "Set to true for monorepo support"
            fi
        else
            doctor_warn "chat.useCustomizationsInParentRepositories not set" 'Add "chat.useCustomizationsInParentRepositories": true to .vscode/settings.json'
        fi

        if grep -q '"chat.promptFiles"' <<< "$settings_body"; then
            if grep -q '"chat.promptFiles": true' <<< "$settings_body"; then
                doctor_pass "chat.promptFiles = true"
            else
                doctor_warn "chat.promptFiles is not true" "Set to true to enable prompt template discovery"
            fi
        else
            doctor_warn "chat.promptFiles not set" 'Add "chat.promptFiles": true to .vscode/settings.json'
        fi
    else
        doctor_warn ".vscode/settings.json not found" "Run 'pforge init' or create it manually"
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 3. SETUP HEALTH
    # ═══════════════════════════════════════════════════════════════
    echo "Setup Health:"

    local config_path="$REPO_ROOT/.forge.json"
    local preset="unknown"
    local template_version="unknown"

    if [ -f "$config_path" ]; then
        # Parse with grep/sed (no jq dependency)
        preset="$(grep -o '"preset"[^,}]*' "$config_path" | sed 's/"preset":[[:space:]]*"//' | sed 's/"//' || echo "unknown")"
        template_version="$(grep -o '"templateVersion"[^,}]*' "$config_path" | sed 's/"templateVersion":[[:space:]]*"//' | sed 's/"//' || echo "unknown")"
        local label_bits=""
        [ -n "$preset" ] && [ "$preset" != "unknown" ] && label_bits="preset: $preset"
        if [ -n "$template_version" ] && [ "$template_version" != "unknown" ]; then
            [ -n "$label_bits" ] && label_bits="$label_bits, v$template_version" || label_bits="v$template_version"
        fi
        if [ $is_planforge_dev -eq 1 ] && [ -z "$label_bits" ]; then
            label_bits="framework dev repo"
        fi
        if [ -n "$label_bits" ]; then
            doctor_pass ".forge.json valid ($label_bits)"
        else
            doctor_pass ".forge.json valid"
        fi

        # Check configured agents
        local configured_agents
        configured_agents="$(grep -o '"agents"[^,}]*' "$config_path" | sed 's/"agents":[[:space:]]*"//' | sed 's/"//' || echo "copilot")"
        [ -z "$configured_agents" ] && configured_agents="copilot"

        IFS=',' read -ra agent_arr <<< "$configured_agents"
        for ag in "${agent_arr[@]}"; do
            ag="$(echo "$ag" | tr -d ' ')"
            case "$ag" in
                copilot)
                    [ -f "$REPO_ROOT/.github/copilot-instructions.md" ] \
                        && doctor_pass "Agent: copilot (configured)" \
                        || doctor_warn "Agent: copilot configured but .github/copilot-instructions.md missing"
                    ;;
                claude)
                    [ -f "$REPO_ROOT/CLAUDE.md" ] \
                        && doctor_pass "Agent: claude (CLAUDE.md + .claude/skills/)" \
                        || doctor_warn "Agent: claude configured but CLAUDE.md missing" "Re-run setup with --agent claude"
                    ;;
                cursor)
                    [ -f "$REPO_ROOT/.cursor/rules" ] \
                        && doctor_pass "Agent: cursor (.cursor/rules + commands/)" \
                        || doctor_warn "Agent: cursor configured but .cursor/rules missing" "Re-run setup with --agent cursor"
                    ;;
                codex)
                    [ -d "$REPO_ROOT/.agents/skills" ] \
                        && doctor_pass "Agent: codex (.agents/skills/)" \
                        || doctor_warn "Agent: codex configured but .agents/skills/ missing" "Re-run setup with --agent codex"
                    ;;
            esac
        done
    else
        doctor_fail ".forge.json not found" "Run 'pforge init' to bootstrap your project"
    fi

    local copilot_instr="$REPO_ROOT/.github/copilot-instructions.md"
    if [ -f "$copilot_instr" ]; then
        doctor_pass ".github/copilot-instructions.md exists"
    else
        doctor_fail ".github/copilot-instructions.md missing" "Run 'pforge init' to create it"
    fi

    # File count checks (use first preset for multi-preset)
    local preset_key="${preset%%,*}"
    local exp_instr=3 exp_agents=5 exp_prompts=7 exp_skills=0
    case "$preset_key" in
        dotnet|typescript|python|java|go|swift|azure-iac)
            exp_instr=15; exp_agents=17; exp_prompts=9; exp_skills=8 ;;
        custom)
            exp_instr=3; exp_agents=5; exp_prompts=7; exp_skills=0 ;;
    esac

    if [ "$preset_key" != "unknown" ]; then
        local instr_count=0 agent_count=0 prompt_count=0 skill_count=0

        [ -d "$REPO_ROOT/.github/instructions" ] && instr_count=$(find "$REPO_ROOT/.github/instructions" -name "*.instructions.md" -type f 2>/dev/null | wc -l | tr -d ' ')
        [ -d "$REPO_ROOT/.github/agents" ]       && agent_count=$(find "$REPO_ROOT/.github/agents" -name "*.agent.md" -type f 2>/dev/null | wc -l | tr -d ' ')
        [ -d "$REPO_ROOT/.github/prompts" ]      && prompt_count=$(find "$REPO_ROOT/.github/prompts" -name "*.prompt.md" -type f 2>/dev/null | wc -l | tr -d ' ')
        [ -d "$REPO_ROOT/.github/skills" ]       && skill_count=$(find "$REPO_ROOT/.github/skills" -name "SKILL.md" -type f 2>/dev/null | wc -l | tr -d ' ')

        [ "$instr_count" -ge "$exp_instr" ] \
            && doctor_pass "$instr_count instruction files (expected: >=$exp_instr for $preset_key)" \
            || doctor_warn "$instr_count instruction files (expected: >=$exp_instr for $preset_key)" "Run 'pforge self-update' to get missing files"

        [ "$agent_count" -ge "$exp_agents" ] \
            && doctor_pass "$agent_count agent definitions (expected: >=$exp_agents for $preset_key)" \
            || doctor_warn "$agent_count agent definitions (expected: >=$exp_agents for $preset_key)" "Run 'pforge self-update' to get missing agents"

        [ "$prompt_count" -ge "$exp_prompts" ] \
            && doctor_pass "$prompt_count prompt templates (expected: >=$exp_prompts for $preset_key)" \
            || doctor_warn "$prompt_count prompt templates (expected: >=$exp_prompts for $preset_key)" "Run 'pforge self-update' to get missing prompts"

        # Pipeline prompts — presence check by name (count alone can pass with
        # only scaffolding prompts; pipeline prompts power the runbook).
        if [ -d "$REPO_ROOT/.github/prompts" ]; then
            local missing_pipeline=""
            local _p
            for _p in "step0-specify-feature.prompt.md" "step1-preflight-check.prompt.md" "step2-harden-plan.prompt.md" "step3-execute-slice.prompt.md" "step4-completeness-sweep.prompt.md" "step5-review-gate.prompt.md" "step6-ship.prompt.md" "project-profile.prompt.md"; do
                if [ ! -f "$REPO_ROOT/.github/prompts/$_p" ]; then
                    missing_pipeline="${missing_pipeline}${_p} "
                fi
            done
            if [ -z "$missing_pipeline" ]; then
                doctor_pass "Pipeline prompts present (step0-step6 + project-profile)"
            else
                doctor_warn "Missing pipeline prompts: ${missing_pipeline}" "Run 'pforge self-update' to install missing pipeline prompts"
            fi
        fi

        [ "$skill_count" -ge "$exp_skills" ] \
            && doctor_pass "$skill_count skills (expected: >=$exp_skills for $preset_key)" \
            || doctor_warn "$skill_count skills (expected: >=$exp_skills for $preset_key)" "Run 'pforge self-update' to get missing skills"
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 4. VERSION CURRENCY
    # ═══════════════════════════════════════════════════════════════
    echo "Version Currency:"

    # v2.53.1 — corrupt-install detection. If local VERSION file ends in '-dev',
    # flag as possible corrupt install from a broken release tarball
    # (v2.50.0/v2.51.0/v2.52.0 shipped with '-dev' VERSION baked in).
    if [ -f "$REPO_ROOT/VERSION" ]; then
        local local_version
        local_version="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
        if echo "$local_version" | grep -qE -- '-dev\b'; then
            if [ $is_planforge_dev -eq 1 ]; then
                doctor_pass "Local VERSION='$local_version' (framework dev repo — between-release state)"
            else
                local bare_core
                bare_core="${local_version#v}"
                bare_core="${bare_core%%-*}"
                doctor_warn "Local VERSION='$local_version' ends in '-dev' — possible corrupt install from a broken release tarball (bare v$bare_core may have shipped with '-dev' baked in)" "Run 'pforge self-update --force' to heal"
            fi
        fi
    fi

    local source_version=""
    local version_check_cache="$REPO_ROOT/.forge/version-check.json"
    local cache_valid=false

    # Try cache first (skip network call if < 24h old)
    if [ -f "$version_check_cache" ]; then
        local cached_ver cached_at cache_age_s
        cached_ver="$(json_get "$version_check_cache" latestVersion)"
        cached_at="$(json_get "$version_check_cache" checkedAt)"
        if [ -n "$cached_ver" ] && [ -n "$cached_at" ]; then
            cache_age_s=$(( $(date +%s) - $(date -d "$cached_at" +%s 2>/dev/null || date -j -f "%Y-%m-%dT%H:%M:%S" "${cached_at%%.*}" +%s 2>/dev/null || echo 0) ))
            if [ "$cache_age_s" -lt 86400 ] 2>/dev/null; then
                source_version="$cached_ver"
                cache_valid=true
            fi
        fi
    fi

    # Fetch from GitHub API if cache is stale or missing
    if [ "$cache_valid" = false ]; then
        local api_url="https://api.github.com/repos/srnichols/plan-forge/releases/latest"
        local gh_response
        # set -e ends the script on a failed request (offline, rate-limited, timed out); the else branch below is the fallback for that
        gh_response="$(curl -sf --max-time 5 -H 'User-Agent: plan-forge-smith' "$api_url" 2>/dev/null)" || gh_response=""
        if [ -n "$gh_response" ]; then
            source_version="$(printf '%s' "$gh_response" | json_pick tag_name | sed 's/^v//')"
            if [ -n "$source_version" ]; then
                mkdir -p "$REPO_ROOT/.forge"
                printf '{"checkedAt":"%s","latestVersion":"%s"}\n' \
                    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$source_version" > "$version_check_cache"
            fi
        else
            # Fall back to local source repo if offline
            local parent_dir
            parent_dir="$(dirname "$REPO_ROOT")"
            for candidate in "$parent_dir/plan-forge" "$parent_dir/Plan-Forge"; do
                if [ -f "$candidate/VERSION" ]; then
                    source_version="$(cat "$candidate/VERSION" | tr -d '[:space:]')"
                    break
                fi
            done
        fi
    fi

    # In the framework dev repo, .forge.json has no templateVersion; VERSION is authoritative.
    if [ $is_planforge_dev -eq 1 ] && [ -n "$local_version" ]; then
        template_version="$local_version"
    fi

    if [ -n "$source_version" ]; then
        if [ "$template_version" = "$source_version" ]; then
            doctor_pass "Up to date (v$template_version)"
        elif [ "$template_version" = "unknown" ] || [ -z "$template_version" ]; then
            if [ $is_planforge_dev -eq 1 ]; then
                doctor_pass "Framework dev repo (v${local_version:-unknown}, latest release v$source_version)"
            else
                doctor_warn "Cannot determine installed version (.forge.json missing templateVersion)"
            fi
        elif [ $is_planforge_dev -eq 1 ] && echo "$template_version" | grep -qE -- '-dev\b'; then
            doctor_pass "Framework dev repo (v$template_version ahead of last release v$source_version)"
        else
            doctor_warn "Installed v$template_version — latest is v$source_version" "Run 'pforge self-update' to upgrade"
        fi
        if [ "$cache_valid" = true ]; then
            local cache_min=$(( cache_age_s / 60 ))
            echo "     (cached ${cache_min}m ago)"
        fi
    else
        doctor_pass "Installed v$template_version (GitHub unreachable and no local source — skipping currency check)"
    fi

    # #302 — guidance updates pforge update saved instead of overwriting the project's edits.
    local pending_count=0
    if [ -d "$REPO_ROOT/.forge/update-pending" ]; then
        pending_count=$(find "$REPO_ROOT/.forge/update-pending" -type f 2>/dev/null | wc -l | tr -d ' ')
    fi
    if [ "$pending_count" -gt 0 ]; then
        doctor_warn "$pending_count pending guidance update(s) in .forge/update-pending/ (your edited copies were kept)" "Review with 'pforge pending'"
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 4a. AUTO-UPDATE STATUS (Phase AUTO-UPDATE-01 Slice 2)
    # ═══════════════════════════════════════════════════════════════
    echo "Auto-update:"

    local au_enabled=false
    if [ -f "$REPO_ROOT/.forge.json" ]; then
        local au_val
        au_val="$(json_get "$REPO_ROOT/.forge.json" autoUpdate.enabled false)"
        [ "$au_val" = "True" ] || [ "$au_val" = "true" ] && au_enabled=true
    fi

    local au_cache_age="no cache" au_last_tag="unknown" au_checked_at="never"
    local update_cache_file="$REPO_ROOT/.forge/update-check.json"
    if [ -f "$update_cache_file" ]; then
        # update-check.mjs writes `latest`; older files used `latestVersion`.
        au_last_tag="$(json_get "$update_cache_file" latest)"
        [ -z "$au_last_tag" ] && au_last_tag="$(json_get "$update_cache_file" latestVersion)"
        au_checked_at="$(json_get "$update_cache_file" checkedAt)"
        if [ -n "$au_checked_at" ]; then
            local au_age_s=$(( $(date +%s) - $(date -d "$au_checked_at" +%s 2>/dev/null || date -j -f "%Y-%m-%dT%H:%M:%S" "${au_checked_at%%.*}" +%s 2>/dev/null || echo 0) ))
            au_cache_age="$(( au_age_s / 60 ))m"
        fi
        [ -n "$au_last_tag" ] && au_last_tag="v$au_last_tag" || au_last_tag="unknown"
        [ -z "$au_checked_at" ] && au_checked_at="never"
    fi

    local enabled_label="disabled (opt-in)"
    $au_enabled && enabled_label="enabled"

    doctor_pass "Auto-update: $enabled_label | Cache age: $au_cache_age | Last tag: $au_last_tag | Last check: $au_checked_at"
    echo "     Tip: Run 'pforge self-update' to check + install, or 'pforge smith --refresh-version-cache' to clear cache"

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 4b. MCP SERVER
    # ═══════════════════════════════════════════════════════════════
    echo "MCP Server:"

    local mcp_server="$REPO_ROOT/pforge-mcp/server.mjs"
    if [ -f "$mcp_server" ]; then
        doctor_pass "pforge-mcp/server.mjs exists"

        [ -f "$REPO_ROOT/pforge-mcp/package.json" ] \
            || doctor_warn "pforge-mcp/package.json missing" "Copy from Plan Forge template"

        if [ -d "$REPO_ROOT/pforge-mcp/node_modules" ]; then
            doctor_pass "MCP dependencies installed"
        else
            doctor_warn "MCP dependencies not installed" "Run: cd pforge-mcp && npm install"
        fi

        if [ -f "$REPO_ROOT/.vscode/mcp.json" ]; then
            if grep -q '"plan-forge"' "$REPO_ROOT/.vscode/mcp.json" 2>/dev/null; then
                doctor_pass ".vscode/mcp.json has 'plan-forge' server entry"
            else
                doctor_warn ".vscode/mcp.json missing 'plan-forge' entry" "Re-run setup or add manually"
            fi
            # forge-master-chat is the second MCP server entry (Phase-29
            # chat bridge). Only required when pforge-master/server.mjs is
            # present — only warn if both conditions disagree.
            if [ -f "$REPO_ROOT/pforge-master/server.mjs" ]; then
                if grep -q '"forge-master-chat"' "$REPO_ROOT/.vscode/mcp.json" 2>/dev/null; then
                    doctor_pass ".vscode/mcp.json has 'forge-master-chat' server entry"
                else
                    doctor_warn ".vscode/mcp.json missing 'forge-master-chat' entry" "Re-run setup or add manually — Forge-Master chat tab won't connect without it"
                fi
            fi
        else
            doctor_warn ".vscode/mcp.json not found" "Run setup to generate MCP config"
        fi
    else
        doctor_pass "MCP server not installed (optional — run setup to add)"
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 4b-ii. IMAGE GENERATION STACK
    # ═══════════════════════════════════════════════════════════════
    if [ -f "$mcp_server" ]; then
        echo "Image Generation:"

        # Check for sharp (format conversion)
        if [ -d "$REPO_ROOT/pforge-mcp/node_modules/sharp" ]; then
            doctor_pass "sharp installed (WebP, PNG, AVIF conversion)"
        else
            doctor_warn "sharp not installed — image format conversion disabled" "Run: cd pforge-mcp && npm install sharp"
        fi

        # Check for API keys (env vars + .forge/secrets.json fallback)
        local has_xai="${XAI_API_KEY:+1}"
        local has_openai="${OPENAI_API_KEY:+1}"
        local secrets_src=""

        # Fallback: check .forge/secrets.json
        local secrets_file="$REPO_ROOT/.forge/secrets.json"
        if [ -f "$secrets_file" ]; then
            if [ -z "$has_xai" ] && node -e "const s=JSON.parse(require('fs').readFileSync('$secrets_file','utf8'));process.exit(s.XAI_API_KEY?0:1)" 2>/dev/null; then
                has_xai=1; secrets_src=" (from .forge/secrets.json)"
            fi
            if [ -z "$has_openai" ] && node -e "const s=JSON.parse(require('fs').readFileSync('$secrets_file','utf8'));process.exit(s.OPENAI_API_KEY?0:1)" 2>/dev/null; then
                has_openai=1; secrets_src=" (from .forge/secrets.json)"
            fi
        fi

        if [ -n "$has_xai" ] && [ -n "$has_openai" ]; then
            doctor_pass "XAI_API_KEY set (Grok Aurora)$secrets_src"
            doctor_pass "OPENAI_API_KEY set (DALL-E)$secrets_src"
        elif [ -n "$has_xai" ]; then
            doctor_pass "XAI_API_KEY set (Grok Aurora)$secrets_src"
            doctor_pass "OPENAI_API_KEY not set (DALL-E unavailable — optional)"
        elif [ -n "$has_openai" ]; then
            doctor_pass "OPENAI_API_KEY set (DALL-E)$secrets_src"
            doctor_pass "XAI_API_KEY not set (Grok Aurora unavailable — optional)"
        else
            doctor_warn "No image API keys configured" "Set XAI_API_KEY or OPENAI_API_KEY env var, or add to .forge/secrets.json"
        fi

        # Check Node.js version (sharp requires >= 18.17.0)
        if command -v node &>/dev/null; then
            local node_ver
            node_ver="$(node --version 2>/dev/null | sed 's/^v//')"
            local node_major="${node_ver%%.*}"
            local node_rest="${node_ver#*.}"
            local node_minor="${node_rest%%.*}"
            # Floor = plan-forge-mcp engines.node; end-of-life dates from node-support.mjs.
            local ns_fields="" ns_status="" ns_floor="22.12.0" ns_eol="" ns_days=""
            if [ -f "$REPO_ROOT/pforge-mcp/node-support.mjs" ]; then
                ns_fields="$(node "$REPO_ROOT/pforge-mcp/node-support.mjs" --fields 2>/dev/null | tail -n 1)"
            fi
            if [ -n "$ns_fields" ]; then
                IFS='|' read -r ns_status ns_floor ns_eol ns_days <<< "$ns_fields"
            elif { [ "$node_major" -gt 22 ] || { [ "$node_major" -eq 22 ] && [ "$node_minor" -ge 12 ]; }; } 2>/dev/null; then
                ns_status="ok"
            else
                ns_status="below-floor"
            fi
            case "$ns_status" in
                below-floor) doctor_fail "Node.js v$node_ver — plan-forge-mcp requires >= $ns_floor" "Upgrade to an LTS release (Node 24 or newer) from https://nodejs.org/" ;;
                eol)         doctor_warn "Node.js v$node_ver reached end of life on $ns_eol and no longer gets security fixes" "Upgrade to Node 24 or newer from https://nodejs.org/" ;;
                eol-soon)
                    doctor_pass "Node.js v$node_ver (plan-forge-mcp requires >= $ns_floor)"
                    doctor_warn "Node.js $node_major reaches end of life on $ns_eol ($ns_days days)" "Plan an upgrade to Node 24 or newer"
                    ;;
                *)           doctor_pass "Node.js v$node_ver (plan-forge-mcp requires >= $ns_floor)" ;;
            esac
        else
            doctor_fail "Node.js not found — required for image generation" "Install from https://nodejs.org/"
        fi

        echo ""
    fi

    # ═══════════════════════════════════════════════════════════════
    # 4d. MCP RUNTIME DEPENDENCIES
    # ═══════════════════════════════════════════════════════════════
    if [ -f "$mcp_server" ]; then
        echo "MCP Runtime:"

        # Granular dependency checks
        # npm workspaces (root package.json declares pforge-mcp as a workspace) HOIST
        # dependencies to <repo>/node_modules. Standalone installs (cd pforge-mcp && npm i)
        # land them in pforge-mcp/node_modules. Probe both so smith works in either layout.
        local mcp_deps_dir="$REPO_ROOT/pforge-mcp/node_modules"
        local root_deps_dir="$REPO_ROOT/node_modules"
        _resolve_mcp_dep() {
            # echoes resolved path or nothing
            local dep_name="$1"
            if [ -d "$mcp_deps_dir/$dep_name" ]; then
                echo "$mcp_deps_dir/$dep_name"
            elif [ -d "$root_deps_dir/$dep_name" ]; then
                echo "$root_deps_dir/$dep_name"
            fi
        }
        if [ -d "$mcp_deps_dir" ] || [ -d "$root_deps_dir" ]; then
            # Critical deps
            local critical_deps=("@modelcontextprotocol/sdk:MCP SDK (protocol layer)" "express:Express (dashboard + REST API)" "ws:ws (WebSocket hub for real-time events)")
            for entry in "${critical_deps[@]}"; do
                local dep_name="${entry%%:*}"
                local dep_label="${entry#*:}"
                local dep_path
                dep_path=$(_resolve_mcp_dep "$dep_name")
                if [ -n "$dep_path" ]; then
                    local dep_pkg="$dep_path/package.json"
                    if [ -f "$dep_pkg" ]; then
                        local dep_ver
                        dep_ver=$(_json_field "$dep_pkg" version)
                        [ -z "$dep_ver" ] && dep_ver="?"
                        doctor_pass "$dep_label v$dep_ver"
                    else
                        doctor_pass "$dep_label installed"
                    fi
                else
                    doctor_fail "$dep_label missing" "Run: npm install (root) or cd pforge-mcp && npm install"
                fi
            done

            # Optional deps
            local pw_path
            pw_path=$(_resolve_mcp_dep "playwright")
            if [ -n "$pw_path" ]; then
                doctor_pass "Playwright (screenshot capture)"
            else
                doctor_warn "Playwright (screenshot capture) not installed (optional)" "Run: cd pforge-mcp && npm install playwright"
            fi
        fi

        # MCP version sync — only meaningful inside the Plan Forge repo itself.
        # In a consuming project the root VERSION file holds the HOST app's
        # version, so the two numbers are different namespaces and following the
        # suggested fix would overwrite Plan Forge's version identity (meta-bug #253).
        local mcp_pkg_path="$REPO_ROOT/pforge-mcp/package.json"
        local version_path="$REPO_ROOT/VERSION"
        local root_pkg_name=""
        if [ -f "$REPO_ROOT/package.json" ]; then
            root_pkg_name=$(_json_field "$REPO_ROOT/package.json" name)
        fi
        if [ "$root_pkg_name" = "plan-forge" ] && [ -f "$mcp_pkg_path" ] && [ -f "$version_path" ]; then
            local mcp_ver repo_ver
            mcp_ver=$(_json_field "$mcp_pkg_path" version)
            repo_ver=$(cat "$version_path" | tr -d '[:space:]')
            if [ "$mcp_ver" = "$repo_ver" ]; then
                doctor_pass "MCP server version v$mcp_ver matches VERSION file"
            else
                doctor_warn "MCP server v$mcp_ver but VERSION file says v$repo_ver" "Update version in pforge-mcp/package.json"
            fi
        fi

        # Phase-29: Forge-Master subsystem (routes + client bridge)
        local forge_master_routes="$REPO_ROOT/pforge-mcp/forge-master-routes.mjs"
        if [ -f "$forge_master_routes" ]; then
            doctor_pass "forge-master-routes.mjs (Phase-29 route wiring)"
        else
            doctor_warn "pforge-mcp/forge-master-routes.mjs missing (Phase-29)" "Re-run 'pforge self-update' to restore Forge-Master routes"
        fi

        # Auto-generated capability surface (regenerated on server start)
        local tools_json="$REPO_ROOT/pforge-mcp/tools.json"
        local cli_schema="$REPO_ROOT/pforge-mcp/cli-schema.json"
        if [ -f "$tools_json" ] && [ -f "$cli_schema" ]; then
            local tool_count
            tool_count=$(grep -c '"name"' "$tools_json" 2>/dev/null || echo 0)
            doctor_pass "tools.json + cli-schema.json ($tool_count MCP tools registered)"
        else
            doctor_warn "tools.json or cli-schema.json missing" "Start the MCP server once to auto-generate: node pforge-mcp/server.mjs"
        fi

        echo ""
    fi

    # ═══════════════════════════════════════════════════════════════
    # 4d-ii. FORGE-MASTER STUDIO (Phase-29)
    # ═══════════════════════════════════════════════════════════════
    local forge_master_dir="$REPO_ROOT/pforge-master"
    if [ -d "$forge_master_dir" ]; then
        echo "Forge-Master Studio (Phase-29):"

        if [ -f "$forge_master_dir/server.mjs" ]; then
            doctor_pass "pforge-master/server.mjs"
        else
            doctor_warn "pforge-master/server.mjs missing" "Re-run 'pforge self-update' to restore"
        fi

        if [ -f "$forge_master_dir/src/lifecycle.mjs" ]; then
            doctor_pass "pforge-master/src/lifecycle.mjs (status/logs backend)"
        else
            doctor_warn "pforge-master/src/lifecycle.mjs missing" "'pforge forge-master status|logs' will fail"
        fi

        # pforge-master declares @modelcontextprotocol/sdk + ws as RUNTIME
        # deps. setup.sh + pforge.sh self-update both auto-run npm install
        # here, but verify post-hoc — a stale install or skipped update will
        # silently fail at server start.
        if [ -f "$forge_master_dir/package.json" ]; then
            if [ -d "$forge_master_dir/node_modules" ]; then
                doctor_pass "pforge-master dependencies installed"
            else
                doctor_warn "pforge-master/node_modules missing" "Run: cd pforge-master && npm install"
            fi
        fi

        echo ""
    fi

    # ═══════════════════════════════════════════════════════════════
    # 4d-iii. PFORGE-SDK (shared helper library)
    # ═══════════════════════════════════════════════════════════════
    # pforge-sdk is a helper library shipped alongside pforge-mcp. It has
    # NO runtime deps (intentional) — code in pforge-mcp imports it via
    # relative paths like '../../pforge-sdk/src/...'. Missing files here
    # crash opt-in features (lattice, notifications, hallmark, memory-upgrade,
    # forge-master chat). Validation is presence-only.
    local forge_sdk_dir="$REPO_ROOT/pforge-sdk"
    if [ -d "$forge_sdk_dir" ]; then
        echo "pforge-sdk:"
        if [ -f "$forge_sdk_dir/src/client.mjs" ]; then
            doctor_pass "pforge-sdk/src/client.mjs"
        else
            doctor_warn "pforge-sdk/src/client.mjs missing" "Re-run 'pforge self-update' to restore — deep imports from pforge-mcp will fail"
        fi
        echo ""
    fi

    # ═══════════════════════════════════════════════════════════════
    # 4e. DASHBOARD & SITE ASSETS
    # ═══════════════════════════════════════════════════════════════
    local dashboard_html="$REPO_ROOT/pforge-mcp/dashboard/index.html"
    local dashboard_js="$REPO_ROOT/pforge-mcp/dashboard/app.js"
    if [ -f "$dashboard_html" ] || [ -f "$dashboard_js" ]; then
        echo "Dashboard:"

        if [ -f "$dashboard_html" ]; then doctor_pass "dashboard/index.html"
        else doctor_warn "dashboard/index.html missing" "MCP dashboard will not render"; fi

        if [ -f "$dashboard_js" ]; then doctor_pass "dashboard/app.js"
        else doctor_warn "dashboard/app.js missing" "MCP dashboard has no frontend logic"; fi

        # Phase-29: Forge-Master Studio tab controller
        local dashboard_forge_master_js="$REPO_ROOT/pforge-mcp/dashboard/forge-master.js"
        if [ -f "$dashboard_forge_master_js" ]; then doctor_pass "dashboard/forge-master.js (Forge-Master Studio tab)"
        else doctor_warn "dashboard/forge-master.js missing (Phase-29)" "Re-run 'pforge self-update' to restore Forge-Master Studio tab"; fi

        # Dashboard screenshots for docs — only inside the plan-forge dev repo.
        if [ $is_planforge_dev -eq 1 ]; then
            local screenshot_dir="$REPO_ROOT/docs/assets/dashboard"
            if [ -d "$screenshot_dir" ]; then
                local expected_screenshots=("progress.png" "runs.png" "cost.png" "actions.png" "config.png" "traces.png" "skills.png" "replay.png" "extensions.png")
                local found_count=0 missing_names=""
                for ss in "${expected_screenshots[@]}"; do
                    if [ -f "$screenshot_dir/$ss" ]; then
                        found_count=$((found_count + 1))
                    else
                        [ -n "$missing_names" ] && missing_names="$missing_names, "
                        missing_names="$missing_names$ss"
                    fi
                done
                if [ $found_count -eq ${#expected_screenshots[@]} ]; then
                    doctor_pass "$found_count dashboard screenshots in docs/assets/dashboard/"
                else
                    local missing_count=$(( ${#expected_screenshots[@]} - found_count ))
                    doctor_warn "Missing $missing_count screenshot(s): $missing_names" "Run: node pforge-mcp/capture-screenshots.mjs"
                fi
            else
                doctor_warn "docs/assets/dashboard/ not found" "Run: node pforge-mcp/capture-screenshots.mjs to generate"
            fi
        fi

        # Site images — only relevant inside the plan-forge dev repo itself.
        # These are plan-forge marketing assets; downstream projects don't need them.
        local site_assets="$REPO_ROOT/docs/assets"
        if [ $is_planforge_dev -eq 1 ] && [ -d "$site_assets" ]; then
            local site_images=("og-card.webp" "hero-illustration.webp" "problem-80-20-wall.webp")
            local si_missing=""
            for img in "${site_images[@]}"; do
                [ ! -f "$site_assets/$img" ] && { [ -n "$si_missing" ] && si_missing="$si_missing, "; si_missing="$si_missing$img"; }
            done
            if [ -z "$si_missing" ]; then
                doctor_pass "${#site_images[@]} site images (WebP)"
            else
                doctor_warn "Missing site image(s): $si_missing" "Generate with forge_generate_image MCP tool"
            fi
        fi

        echo ""
    fi

    # ═══════════════════════════════════════════════════════════════
    # 4f. LIFECYCLE HOOKS
    # ═══════════════════════════════════════════════════════════════
    local hooks_dir="$REPO_ROOT/.github/hooks"
    local hooks_json="$hooks_dir/plan-forge.json"
    local forge_config="$REPO_ROOT/.forge.json"
    local hook_config_present=0 hooks_json_present=0
    if [ -f "$forge_config" ]; then
        local hooks_cfg_raw
        hooks_cfg_raw="$(_json_field "$forge_config" "hooks")"
        if [ -n "$hooks_cfg_raw" ] && [ "$hooks_cfg_raw" != "false" ] && [ "$hooks_cfg_raw" != "null" ]; then
            hook_config_present=1
        fi
    fi
    if [ -f "$hooks_json" ]; then
        local hooks_json_raw
        hooks_json_raw="$(_json_field "$hooks_json" "hooks")"
        if [ -n "$hooks_json_raw" ] && [ "$hooks_json_raw" != "false" ] && [ "$hooks_json_raw" != "null" ]; then
            hooks_json_present=1
        fi
    fi
    if [ -d "$hooks_dir" ] || [ $hook_config_present -eq 1 ] || [ $hooks_json_present -eq 1 ]; then
        echo "Lifecycle Hooks:"
        # One check for both shells, no jq needed: hook-status.mjs prints "Hook|sources" per hook.
        local expected_hooks=() hook_count=0 hook_missing="" _hs_row _hs_name _hs_src _hs_cli=""
        for _hs_cli in "$REPO_ROOT/pforge-mcp/hook-status.mjs" "$SCRIPT_DIR/pforge-mcp/hook-status.mjs" ""; do
            [ -z "$_hs_cli" ] || [ -f "$_hs_cli" ] && break
        done
        if [ -n "$_hs_cli" ]; then
            while IFS= read -r _hs_row; do
                [ -z "$_hs_row" ] && continue
                _hs_name="${_hs_row%%|*}"; _hs_src="${_hs_row#*|}"
                expected_hooks+=("$_hs_name")
                if [ -n "$_hs_src" ]; then
                    hook_count=$((hook_count + 1))
                else
                    [ -n "$hook_missing" ] && hook_missing="$hook_missing, "
                    hook_missing="$hook_missing$_hs_name"
                fi
            done < <(node "$_hs_cli" --project "$REPO_ROOT" 2>/dev/null | tr -d '\r')
        fi
        if [ ${#expected_hooks[@]} -eq 0 ]; then
            doctor_warn "Could not check lifecycle hooks (pforge-mcp/hook-status.mjs missing)" "Run 'pforge self-update'"
        elif [ $hook_count -eq ${#expected_hooks[@]} ]; then
            doctor_pass "$hook_count/${#expected_hooks[@]} lifecycle hooks present"
        elif [ $hook_count -gt 0 ]; then
            if [ $is_planforge_dev -eq 1 ]; then
                doctor_pass "Hooks missing locally (expected in framework dev repo — consumers get them via 'pforge self-update'): $hook_missing"
            else
                doctor_warn "$hook_count/${#expected_hooks[@]} hooks — missing: $hook_missing" "Run 'pforge self-update' to install missing hooks"
            fi
        else
            if [ $is_planforge_dev -eq 1 ]; then
                doctor_pass "No lifecycle hooks in framework dev repo (consumers get them via 'pforge self-update')"
            else
                doctor_warn "No lifecycle hooks found" "Run 'pforge self-update' to install hooks"
            fi
        fi
        echo ""
    fi

    # ═══════════════════════════════════════════════════════════════
    # 4g. EXTENSIONS & SPEC KIT
    # ═══════════════════════════════════════════════════════════════
    local catalog_path="$REPO_ROOT/extensions/catalog.json"
    if [ -f "$catalog_path" ]; then
        echo "Extensions:"
        local ext_count
        ext_count=$(jq -r '.extensions | length // 0' "$catalog_path" 2>/dev/null || echo 0)
        if [ $? -eq 0 ]; then
            doctor_pass "Extension catalog valid ($ext_count extension(s))"
            local speckit_compat
            speckit_compat=$(jq -r '.speckit_compatible // false' "$catalog_path" 2>/dev/null || echo false)
            if [ "$speckit_compat" = "true" ]; then
                doctor_pass "Spec Kit compatible"
            fi
        else
            doctor_fail "extensions/catalog.json has invalid JSON" "Fix the JSON syntax"
        fi
        echo ""
    fi

    # ═══════════════════════════════════════════════════════════════
    # 4h. VERSION & CHANGELOG SYNC
    # ═══════════════════════════════════════════════════════════════
    echo "Version & Changelog:"

    local version_path="$REPO_ROOT/VERSION"
    local changelog_path="$REPO_ROOT/CHANGELOG.md"
    local current_ver=""

    if [ $is_planforge_dev -ne 1 ]; then
        # A project's own VERSION / CHANGELOG are its business — older installs copied
        # Plan Forge's there and updates never refreshed them, so they are not the
        # installed version. That comes from the packages, which must also agree.
        local consistency_helper="$REPO_ROOT/pforge-mcp/install-consistency.mjs"
        if [ -f "$consistency_helper" ] && command -v node >/dev/null 2>&1; then
            local consistency_lines
            consistency_lines=$(node "$consistency_helper" --project "$REPO_ROOT" 2>/dev/null | node -e '
const r = JSON.parse(require("fs").readFileSync(0, "utf8"));
if (!r.frameworkVersion) process.exit(0);
if (r.issues.length === 0) console.log(["pass", "Plan Forge v" + r.frameworkVersion + " installed (packages agree)", "-"].join("\t"));
for (const i of r.issues) console.log(["warn", i.message, i.fix].join("\t"));
' 2>/dev/null || true)
            local c_kind c_msg c_fix
            while IFS=$'\t' read -r c_kind c_msg c_fix; do
                [ -z "$c_kind" ] && continue
                if [ "$c_kind" = "pass" ]; then doctor_pass "$c_msg"; else doctor_warn "$c_msg" "$c_fix"; fi
            done <<< "$consistency_lines"
        fi
        if [ -f "$version_path" ]; then
            doctor_pass "Project VERSION: $(tr -d '[:space:]' < "$version_path") (your project's file; Plan Forge does not change it)"
        fi
        if [ -f "$changelog_path" ]; then doctor_pass "CHANGELOG.md present (tracks your project, not Plan Forge)"; fi
    else
        if [ -f "$version_path" ]; then
            current_ver=$(cat "$version_path" | tr -d '[:space:]')
            doctor_pass "VERSION: $current_ver"
        else
            doctor_warn "VERSION file not found"
        fi

        if [ -f "$changelog_path" ]; then
            if grep -qiE "\[v?${current_ver}\]|## v?${current_ver}" "$changelog_path" 2>/dev/null; then
                doctor_pass "CHANGELOG.md has entry for v$current_ver"
            elif echo "$current_ver" | grep -qE -- '-dev\b'; then
                doctor_pass "CHANGELOG.md present (v$current_ver is between-release; entry added at release cut)"
            else
                # Framework repo: VERSION == release cadence, so every bump needs a CHANGELOG line.
                doctor_warn "CHANGELOG.md missing entry for v$current_ver" "Add a '## [$current_ver] — <date>' section with release notes"
            fi
        else
            doctor_warn "CHANGELOG.md not found"
        fi
    fi

    echo ""

    # ═══════════════════════════════════════════════════════════════
    # 4c. QUORUM MODE
    # ═══════════════════════════════════════════════════════════════
    local config_path="$REPO_ROOT/.forge.json"
    if [ -f "$config_path" ]; then
        local quorum_enabled quorum_auto quorum_threshold quorum_models quorum_reviewer
        quorum_enabled=$(jq -r '.quorum.enabled // false' "$config_path" 2>/dev/null || echo false)
        if [ "$quorum_enabled" != "null" ] && [ "$quorum_enabled" != "false" ] || jq -e '.quorum' "$config_path" >/dev/null 2>&1; then
            echo "Quorum Mode:"
            quorum_enabled=$(jq -r '.quorum.enabled // false' "$config_path" 2>/dev/null || echo false)
            quorum_auto=$(jq -r '.quorum.auto // true' "$config_path" 2>/dev/null || echo true)
            quorum_threshold=$(jq -r '.quorum.threshold // 5' "$config_path" 2>/dev/null || echo 5)
            quorum_models=$(jq -r '.quorum.models // [] | join(", ")' "$config_path" 2>/dev/null || echo "")
            quorum_reviewer=$(jq -r '.quorum.reviewerModel // "default (claude-opus-5.5)"' "$config_path" 2>/dev/null || echo "default (claude-opus-5.5)")

            if [ "$quorum_enabled" = "true" ]; then
                if [ "$quorum_auto" = "true" ]; then
                    doctor_pass "Quorum enabled — mode: auto (threshold: $quorum_threshold)"
                else
                    doctor_pass "Quorum enabled — mode: forced (all slices)"
                fi
            else
                doctor_pass "Quorum disabled (configure in .forge.json to enable)"
            fi

            if [ -n "$quorum_models" ] && [ "$quorum_models" != "" ]; then
                doctor_pass "Quorum models: $quorum_models"
            else
                doctor_warn "Quorum models not configured" "Add models array to .forge.json quorum block"
            fi

            # Threshold sanity
            if [ -n "$quorum_threshold" ]; then
                if [ "$quorum_threshold" -lt 3 ] 2>/dev/null || [ "$quorum_threshold" -gt 9 ] 2>/dev/null; then
                    doctor_warn "Quorum threshold $quorum_threshold is unusual (recommended: 5-8)" "Most projects use threshold 6-8 for balanced cost/quality"
                fi
            fi

            doctor_pass "Reviewer model: $quorum_reviewer"
            echo ""
        fi
    fi

    # ═══════════════════════════════════════════════════════════════
    # 5. COMMON PROBLEMS
    # ═══════════════════════════════════════════════════════════════
    echo "Common Problems:"

    local problems_found=false

    # 5a. Duplicate instruction files (case-insensitive)
    if [ -d "$REPO_ROOT/.github/instructions" ]; then
        local dupes
        dupes="$(find "$REPO_ROOT/.github/instructions" -name "*.instructions.md" -type f -exec basename {} \; 2>/dev/null | tr '[:upper:]' '[:lower:]' | sort | uniq -d)"
        if [ -n "$dupes" ]; then
            doctor_fail "Duplicate instruction files detected: $dupes" "Remove duplicates from .github/instructions/"
            problems_found=true
        fi
    fi

    # 5b. Orphaned agents in AGENTS.md
    local agents_md="$REPO_ROOT/AGENTS.md"
    local agents_dir="$REPO_ROOT/.github/agents"
    if [ -f "$agents_md" ] && [ -d "$agents_dir" ]; then
        local referenced
        referenced="$(grep -oE '[a-z0-9-]+\.agent\.md' "$agents_md" 2>/dev/null | sort -u)"
        for ref in $referenced; do
            if [ ! -f "$agents_dir/$ref" ]; then
                doctor_warn "AGENTS.md references '$ref' but file not found in .github/agents/" "Remove from AGENTS.md or run 'pforge self-update'"
                problems_found=true
            fi
        done
    fi

    # 5c. Instruction files missing applyTo
    if [ -d "$REPO_ROOT/.github/instructions" ]; then
        for f in "$REPO_ROOT/.github/instructions/"*.instructions.md; do
            [ -f "$f" ] || continue
            if head -5 "$f" | grep -q '^---' && ! grep -q 'applyTo' "$f"; then
                local fname
                fname="$(basename "$f")"
                doctor_warn "$fname has frontmatter but no applyTo pattern" "Add 'applyTo: **' or a specific glob pattern"
                problems_found=true
            fi
        done
    fi

    # 5d. Unresolved placeholders in copilot-instructions.md
    # Skipped in the framework dev repo: the root file IS the template baseline.
    if [ -f "$copilot_instr" ] && [ $is_planforge_dev -eq 0 ]; then
        local ph_count=0
        local ph_list=""
        for ph in '<YOUR PROJECT NAME>' '<YOUR TECH STACK>' '<YOUR BUILD COMMAND>' '<YOUR TEST COMMAND>' '<YOUR LINT COMMAND>' '<YOUR DEV COMMAND>' '<DATE>'; do
            if grep -qF "$ph" "$copilot_instr" 2>/dev/null; then
                ph_count=$((ph_count + 1))
                ph_list="${ph_list:+$ph_list, }$ph"
            fi
        done
        if [ "$ph_count" -gt 0 ]; then
            doctor_warn "copilot-instructions.md has $ph_count unresolved placeholder(s): $ph_list" "Edit .github/copilot-instructions.md and fill in your project details"
            problems_found=true
        fi
    fi

    # 5e. Roadmap missing
    # Skipped in the framework dev repo: it uses root ROADMAP.md, not DEPLOYMENT-ROADMAP.md (consumer template).
    if [ ! -f "$REPO_ROOT/docs/plans/DEPLOYMENT-ROADMAP.md" ] && [ $is_planforge_dev -eq 0 ]; then
        doctor_warn "DEPLOYMENT-ROADMAP.md not found" "Run 'pforge init' or create docs/plans/DEPLOYMENT-ROADMAP.md"
        problems_found=true
    fi

    if [ "$problems_found" = false ]; then
        doctor_pass "No common problems detected"
    fi

    # ═══════════════════════════════════════════════════════════════
    # CRUCIBLE (v2.37 / Phase CRUCIBLE-02 Slice 02.2)
    # ═══════════════════════════════════════════════════════════════
    # The Crucible funnel (forge_crucible_submit → ask → preview → finalize)
    # persists every smelt under .forge/crucible/ and every manual-import
    # bypass into .forge/crucible/manual-imports.jsonl. Surfacing the counts
    # here gives the forge operator a one-glance answer to "is the Crucible
    # gate healthy?" without having to open the dashboard.
    echo ""
    echo "Crucible:"
    crucible_dir="$REPO_ROOT/.forge/crucible"
    if [ -d "$crucible_dir" ]; then
        smelt_count=0
        in_progress=0
        finalized=0
        abandoned=0
        stale_in_progress=0
        stale_cutoff=$(( $(date +%s) - 7*24*60*60 ))

        for f in "$crucible_dir"/*.json; do
            [ -e "$f" ] || continue
            base=$(basename "$f")
            # Skip non-smelt files
            case "$base" in
                config.json|phase-claims.json) continue ;;
            esac
            smelt_count=$((smelt_count + 1))
            # Best-effort status read via grep — avoids a jq dependency
            status=$(grep -o '"status"[[:space:]]*:[[:space:]]*"[^"]*"' "$f" 2>/dev/null | head -1 | sed 's/.*"\([^"]*\)"$/\1/')
            case "$status" in
                in_progress) in_progress=$((in_progress + 1))
                    # Stat portably: mtime in seconds
                    mtime=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f" 2>/dev/null || echo 0)
                    if [ "$mtime" -gt 0 ] && [ "$mtime" -lt "$stale_cutoff" ]; then
                        stale_in_progress=$((stale_in_progress + 1))
                    fi
                    ;;
                finalized) finalized=$((finalized + 1)) ;;
                abandoned) abandoned=$((abandoned + 1)) ;;
            esac
        done

        if [ "$smelt_count" -eq 0 ]; then
            doctor_pass "No smelts yet — run 'forge_crucible_submit' to start the funnel"
        else
            doctor_pass "$smelt_count smelt(s): $finalized finalized, $in_progress in-progress, $abandoned abandoned"
            if [ "$stale_in_progress" -gt 0 ]; then
                doctor_warn "$stale_in_progress in-progress smelt(s) idle for 7+ days" "Abandon them with 'forge_crucible_abandon' or resume via the dashboard"
            fi
        fi

        # Config file — Slice 01.5
        if [ -f "$crucible_dir/config.json" ]; then
            doctor_pass "Crucible config present — governance overrides active"
        fi

        # Manual-import audit trail — Slice 01.4
        if [ -f "$crucible_dir/manual-imports.jsonl" ]; then
            mi_count=$(wc -l < "$crucible_dir/manual-imports.jsonl" 2>/dev/null | tr -d ' ')
            if [ "${mi_count:-0}" -gt 0 ]; then
                doctor_pass "$mi_count manual-import bypass(es) recorded"
            fi
        fi

        # Phase claims — atomic phase-number allocation
        if [ -f "$crucible_dir/phase-claims.json" ]; then
            # Count unique phase IDs in claims array — grep is sufficient
            claim_count=$(grep -o '"phaseNumber"[[:space:]]*:' "$crucible_dir/phase-claims.json" 2>/dev/null | wc -l | tr -d ' ')
            doctor_pass "${claim_count:-0} phase number(s) claimed atomically"
        fi
    else
        doctor_pass "Crucible inactive — no .forge/crucible/ directory yet"
    fi

    # ═══════════════════════════════════════════════════════════════
    # TEMPERING (Phase TEMPER-01 Slice 01.2)
    # ═══════════════════════════════════════════════════════════════
    # The Tempering subsystem (forge_tempering_scan → forge_tempering_status)
    # parses existing coverage reports and flags layers below configured
    # minima. Surfacing freshness + gap counts here gives the forge operator
    # a one-glance answer to "is my test coverage honest?" without having
    # to open the dashboard.
    echo ""
    echo "Tempering:"
    tempering_dir="$REPO_ROOT/.forge/tempering"
    if [ -d "$tempering_dir" ]; then
        # Find the newest scan-*.json by mtime
        latest_scan=""
        scan_count=0
        for f in "$tempering_dir"/scan-*.json; do
            [ -e "$f" ] || continue
            scan_count=$((scan_count + 1))
            if [ -z "$latest_scan" ] || [ "$f" -nt "$latest_scan" ]; then
                latest_scan="$f"
            fi
        done

        if [ "$scan_count" -eq 0 ]; then
            doctor_pass "No Tempering scans yet — run 'forge_tempering_scan' to establish a baseline"
        else
            # Extract status + gap count — best-effort grep, no jq dep.
            status=$(grep -o '"status"[[:space:]]*:[[:space:]]*"[^"]*"' "$latest_scan" 2>/dev/null | head -n1 | sed 's/.*"\([^"]*\)"$/\1/' || echo "")
            [ -z "$status" ] && status="unknown"
            gap_count=$({ grep -o '"layer"[[:space:]]*:' "$latest_scan" 2>/dev/null || true; } | wc -l | tr -d ' ')

            # Age in days from mtime — portable across GNU/BSD stat.
            if stat -c %Y "$latest_scan" >/dev/null 2>&1; then
                mtime=$(stat -c %Y "$latest_scan")
            else
                mtime=$(stat -f %m "$latest_scan" 2>/dev/null || echo "0")
            fi
            now=$(date +%s)
            age_days=$(( (now - mtime) / 86400 ))

            doctor_pass "$scan_count scan(s); latest: $status, ${gap_count:-0} gap(s), $age_days day(s) old"

            # Stale-scan warning mirrors the `tempering-scan-stale` watcher rule.
            if [ "$age_days" -ge 7 ]; then
                doctor_warn "Latest scan is $age_days days old" "Re-run 'forge_tempering_scan' — coverage drifts fast"
            fi

            # Below-minimum warning — count gap records with gap ≥ 5.
            # Only surface inside the plan-forge dev repo — downstream projects may
            # have `.forge/tempering/` state seeded from pforge but unrelated to
            # their own coverage.
            below_min=$(awk '/"gap"[[:space:]]*:/ { gsub(/[^0-9.]/,"",$0); if ($0+0 >= 5) c++ } END { print c+0 }' "$latest_scan" 2>/dev/null)
            if [ "${below_min:-0}" -gt 0 ] && [ $is_planforge_dev -eq 1 ]; then
                doctor_warn "$below_min coverage layer(s) below minimum by ≥ 5 points" "Run 'forge_tempering_status' to inspect the gap report"
            fi
        fi

        if [ -f "$tempering_dir/config.json" ]; then
            doctor_pass "Tempering config present — enterprise minima active"
        fi

        # TEMPER-02 Slice 02.2 — summarise the latest Tempering run
        # record (`run-*.json`). Mirrors the PowerShell equivalent.
        latest_run=""
        run_count=0
        for f in "$tempering_dir"/run-*.json; do
            [ -e "$f" ] || continue
            run_count=$((run_count + 1))
            if [ -z "$latest_run" ] || [ "$f" -nt "$latest_run" ]; then
                latest_run="$f"
            fi
        done
        if [ "$run_count" -gt 0 ]; then
            run_verdict=$(grep -o '"verdict"[[:space:]]*:[[:space:]]*"[^"]*"' "$latest_run" 2>/dev/null | tail -n1 | sed 's/.*"\([^"]*\)"$/\1/')
            [ -z "$run_verdict" ] && run_verdict="unknown"
            scanner_count=$(grep -o '"scanner"[[:space:]]*:' "$latest_run" 2>/dev/null | wc -l | tr -d ' ')
            run_pass=$(awk 'BEGIN{s=0} /"pass"[[:space:]]*:[[:space:]]*[0-9]+/ { match($0,/[0-9]+/); s+=substr($0,RSTART,RLENGTH) } END{print s}' "$latest_run" 2>/dev/null)
            run_fail=$(awk 'BEGIN{s=0} /"fail"[[:space:]]*:[[:space:]]*[0-9]+/ { match($0,/[0-9]+/); s+=substr($0,RSTART,RLENGTH) } END{print s}' "$latest_run" 2>/dev/null)
            if stat -c %Y "$latest_run" >/dev/null 2>&1; then
                run_mtime=$(stat -c %Y "$latest_run")
            else
                run_mtime=$(stat -f %m "$latest_run" 2>/dev/null || echo "0")
            fi
            run_age_min=$(( ($(date +%s) - run_mtime) / 60 ))
            doctor_pass "$run_count run(s); latest: $run_verdict, ${run_pass:-0} pass / ${run_fail:-0} fail across ${scanner_count:-0} scanner(s), $run_age_min min old"
            case "$run_verdict" in
                fail|error|budget-exceeded)
                    if [ $is_planforge_dev -eq 1 ]; then
                        doctor_warn "Latest Tempering run verdict=$run_verdict" "Open $(basename "$latest_run") for per-scanner detail"
                    fi
                    ;;
            esac
        fi
    else
        doctor_pass "Tempering inactive — no .forge/tempering/ directory yet"
    fi

    # ═══════════════════════════════════════════════════════════════
    # BUG REGISTRY (Phase BUG-01+)
    # ═══════════════════════════════════════════════════════════════
    echo ""
    printf "\033[36mBug Registry:\033[0m\n"

    local bugs_dir="$REPO_ROOT/.forge/bugs"
    if [ -d "$bugs_dir" ]; then
        local bug_files=()
        while IFS= read -r -d '' f; do bug_files+=("$f"); done < <(find "$bugs_dir" -maxdepth 1 -type f -name '*.json' -print0 2>/dev/null)
        if [ ${#bug_files[@]} -eq 0 ]; then
            doctor_pass "Bug registry empty — no open bugs tracked"
        else
            local total=${#bug_files[@]} open=0 resolved=0 critical=0 high=0
            for bf in "${bug_files[@]}"; do
                local status sev
                status=$(grep -oE '"status"[[:space:]]*:[[:space:]]*"[^"]+"' "$bf" 2>/dev/null | head -1 | sed -E 's/.*"([^"]+)"$/\1/' | tr '[:upper:]' '[:lower:]')
                sev=$(grep -oE '"severity"[[:space:]]*:[[:space:]]*"[^"]+"' "$bf" 2>/dev/null | head -1 | sed -E 's/.*"([^"]+)"$/\1/' | tr '[:upper:]' '[:lower:]')
                case "$status" in
                    resolved|closed|fixed) resolved=$((resolved+1)) ;;
                    *) open=$((open+1)) ;;
                esac
                case "$sev" in
                    critical) critical=$((critical+1)) ;;
                    high) high=$((high+1)) ;;
                esac
            done
            doctor_pass "$total total; $open open, $resolved resolved ($critical critical, $high high)"
            if [ "$critical" -gt 0 ]; then
                doctor_warn "$critical critical bug(s) open" "Run 'forge_bug_list --severity=critical' via MCP to triage"
            fi
        fi
    else
        doctor_pass "Bug registry inactive — no .forge/bugs/ directory yet"
    fi

    # ═══════════════════════════════════════════════════════════════
    # NOTIFICATIONS (Phase NOTIFY-01+)
    # ═══════════════════════════════════════════════════════════════
    echo ""
    printf "\033[36mNotifications:\033[0m\n"

    local forge_cfg="$REPO_ROOT/.forge.json"
    if [ -f "$forge_cfg" ]; then
        if grep -q '"notifications"' "$forge_cfg"; then
            # Extract adapter keys under notifications (best-effort, no jq dependency)
            local adapters
            adapters=$(NOTIFY_FILE="$forge_cfg" node -e '
              try { const c=JSON.parse(require("fs").readFileSync(process.env.NOTIFY_FILE,"utf8"));
                    const n=c.notifications||{};
                    const keys=Object.keys(n).filter(k=>k!=="enabled"&&n[k]);
                    process.stdout.write(keys.join(", "));
              } catch(e){ process.stdout.write(""); }
            ' 2>/dev/null)
            if [ -n "$adapters" ]; then
                doctor_pass "Configured: $adapters"
            else
                doctor_pass "notifications block present — no adapters configured"
            fi
        else
            doctor_pass "No notifications block — adapters inactive (optional)"
        fi
    else
        doctor_pass "No .forge.json — notifications inactive (optional)"
    fi

    # ═══════════════════════════════════════════════════════════════
    # L2 TIMELINE / SEARCH SOURCES (Phase SEARCH-01+)
    # ═══════════════════════════════════════════════════════════════
    echo ""
    printf "\033[36mTimeline / Search sources:\033[0m\n"

    local l2_paths=(".forge/runs" ".forge/memory" ".forge/crucible" ".forge/tempering" ".forge/bugs" ".forge/incidents")
    local l2_total=${#l2_paths[@]} l2_active=0
    for rel in "${l2_paths[@]}"; do
        local p="$REPO_ROOT/$rel"
        if [ -d "$p" ]; then
            local n
            n=$(find "$p" -type f 2>/dev/null | head -1)
            if [ -n "$n" ]; then l2_active=$((l2_active+1)); fi
        fi
    done
    doctor_pass "$l2_active of $l2_total L2 source(s) with indexable events"

    # ═══════════════════════════════════════════════════════════════
    # SUMMARY
    # ═══════════════════════════════════════════════════════════════
    echo ""
    echo "────────────────────────────────────────────────────"
    echo "  Results:  $d_pass passed  |  $d_fail failed  |  $d_warn warnings"
    echo "────────────────────────────────────────────────────"

    if [ "$d_fail" -gt 0 ]; then
        echo ""
        echo "Fix the $d_fail issue(s) above for the best Plan Forge experience."
        exit 1
    elif [ "$d_warn" -gt 0 ]; then
        echo ""
        echo "$d_warn warning(s) — review the suggestions above."
        exit 0
    else
        echo ""
        echo "Your forge is ready. Happy smithing!"
        exit 0
    fi
}

# ─── Command: run-plan ─────────────────────────────────────────────────
cmd_run_plan() {
    if [ $# -lt 1 ]; then
        echo "ERROR: Missing plan path" >&2
        echo "Usage: pforge run-plan <plan-file> [--estimate] [--assisted] [--model <name>] [--worker <name>] [--resume-from <N>] [--dry-run] [--foreground] [--no-quorum] [--quorum] [--quorum=auto] [--quorum-threshold <N>] [--with-grok] [--with-grok-cli] [--strict-gates] [--manual-import [--manual-import-source <human|speckit|grandfather>] [--manual-import-reason <text>]] [--only-slices <expr>] [--no-tempering]" >&2
        exit 1
    fi

    local plan_path="$1"
    shift
    local full_plan_path="$REPO_ROOT/$plan_path"

    if [ ! -f "$full_plan_path" ]; then
        echo "ERROR: Plan file not found: $plan_path" >&2
        exit 1
    fi

    # Parse flags
    local estimate=false
    local assisted=false
    local dry_run=false
    local foreground=false
    local model=""
    local worker=""
    local resume_from=""
    local quorum_arg=""
    local quorum_threshold=""
    local manual_import=false
    local manual_import_source=""
    local manual_import_reason=""
    local strict_gates=false
    local with_grok=""
    local only_slices=""
    local no_tempering=false

    while [ $# -gt 0 ]; do
        case "$1" in
            --estimate)     estimate=true ;;
            --assisted)     assisted=true ;;
            --dry-run)      dry_run=true ;;
            --foreground)   foreground=true ;;
            --no-quorum)    quorum_arg="--no-quorum" ;;
            --quorum=*)     quorum_arg="$1" ;;
            --quorum)       quorum_arg="--quorum" ;;
            --manual-import) manual_import=true ;;
            --strict-gates)  strict_gates=true ;;
            --with-grok)     [ -z "$with_grok" ] && with_grok="--with-grok" ;;
            --with-grok-cli) with_grok="--with-grok-cli" ;;
            --no-tempering)  no_tempering=true ;;
            --only-slices)
                shift
                if [ -z "$1" ]; then echo "ERROR: --only-slices requires a value" >&2; exit 1; fi
                only_slices="$1" ;;
            --manual-import-source)
                shift
                if [ -z "$1" ]; then echo "ERROR: --manual-import-source requires a value" >&2; exit 1; fi
                manual_import_source="$1" ;;
            --manual-import-reason)
                shift
                if [ -z "$1" ]; then echo "ERROR: --manual-import-reason requires a value" >&2; exit 1; fi
                manual_import_reason="$1" ;;
            --model)
                shift
                if [ -z "$1" ] || [ "${1#-}" != "$1" ]; then
                    echo "ERROR: --model requires a value" >&2; exit 1
                fi
                model="$1" ;;
            --worker)
                shift
                if [ -z "$1" ] || [ "${1#-}" != "$1" ]; then
                    echo "ERROR: --worker requires a value" >&2; exit 1
                fi
                worker="$1" ;;
            --resume-from)
                shift
                if [ -z "$1" ] || [ "${1#-}" != "$1" ]; then
                    echo "ERROR: --resume-from requires a value" >&2; exit 1
                fi
                resume_from="$1" ;;
            --quorum-threshold)
                shift
                if [ -z "$1" ]; then
                    echo "ERROR: --quorum-threshold requires a value" >&2; exit 1
                fi
                quorum_threshold="$1" ;;
        esac
        shift
    done

    if [[ "$quorum_arg" == --quorum=* ]]; then
        local quorum_val="${quorum_arg#--quorum=}"
        local enums_cli_qm="$REPO_ROOT/pforge-mcp/bin/enums-cli.mjs"
        if command -v node >/dev/null 2>&1 && [ -f "$enums_cli_qm" ]; then
            local valid_qmodes=() qm_line
            while IFS= read -r qm_line; do
                if [ -n "$qm_line" ]; then valid_qmodes+=("$qm_line"); fi
            done < <(node "$enums_cli_qm" --enum QUORUM_MODES 2>/dev/null)
            if [ ${#valid_qmodes[@]} -gt 0 ]; then
                local qm_valid=false
                for qm in "${valid_qmodes[@]}"; do
                    if [ "$quorum_val" = "$qm" ]; then qm_valid=true; break; fi
                done
                if [ "$qm_valid" = false ]; then
                    printf "ERROR: Invalid --quorum mode '%s'. Valid: %s\n" "$quorum_val" "$(IFS=', '; echo "${valid_qmodes[*]}")" >&2
                    exit 1
                fi
            fi
        fi
    fi

    local mode="auto"
    if [ "$assisted" = true ]; then mode="assisted"; fi

    print_manual_steps "run-plan" \
        "Parse plan to extract slices and validation gates" \
        "Execute each slice via CLI worker (gh copilot) or human (assisted mode)" \
        "Validate build/test gates at each slice boundary" \
        "Write results to .forge/runs/<timestamp>/"

    # Build node args
    local node_args=("$REPO_ROOT/pforge-mcp/orchestrator.mjs" "--run" "$full_plan_path" "--mode" "$mode")
    if [ "$estimate" = true ]; then node_args+=("--estimate"); fi
    if [ "$dry_run" = true ]; then node_args+=("--dry-run"); fi
    if [ -n "$model" ]; then node_args+=("--model" "$model"); fi
    if [ -n "$worker" ]; then node_args+=("--worker" "$worker"); fi
    if [ -n "$resume_from" ]; then node_args+=("--resume-from" "$resume_from"); fi
    if [ -n "$quorum_arg" ]; then node_args+=("$quorum_arg"); fi
    if [ -n "$quorum_threshold" ]; then node_args+=("--quorum-threshold" "$quorum_threshold"); fi
    if [ "$manual_import" = true ]; then node_args+=("--manual-import"); fi
    if [ "$strict_gates" = true ]; then node_args+=("--strict-gates"); fi
    if [ -n "$with_grok" ]; then node_args+=("$with_grok"); fi
    if [ -n "$manual_import_source" ]; then node_args+=("--manual-import-source" "$manual_import_source"); fi
    if [ -n "$manual_import_reason" ]; then node_args+=("--manual-import-reason" "$manual_import_reason"); fi
    if [ -n "$only_slices" ]; then node_args+=("--only-slices" "$only_slices"); fi
    if [ "$no_tempering" = true ]; then node_args+=("--no-tempering"); fi

    echo ""
    if [ "$estimate" = true ]; then
        echo "Estimating cost for: $plan_path"
        echo ""
        node "${node_args[@]}"
    elif [ "$dry_run" = true ]; then
        echo "Dry run for: $plan_path"
        echo ""
        node "${node_args[@]}"
    elif [ "$foreground" = true ]; then
        # Blocking mode — useful for debugging or CI pipelines
        if [ "$assisted" = true ]; then
            echo "Starting assisted execution (foreground): $plan_path"
            echo "You code in VS Code, orchestrator validates gates."
        else
            echo "Starting full auto execution (foreground): $plan_path"
        fi
        echo ""
        node "${node_args[@]}"
    else
        # Background mode — default for interactive use
        if [ "$assisted" = true ]; then
            echo "Starting assisted execution (background): $plan_path"
            echo "You code in VS Code, orchestrator validates gates."
        else
            echo "Starting full auto execution (background): $plan_path"
        fi
        echo ""
        # Issue #188 (v2.96.3): redirect stdout+stderr to log files and detach
        # the child so a silent crash leaves a diagnostic trail. Previously
        # the child inherited the shell's stdio handles and could die
        # silently with no captured output the moment the parent exited.
        local orch_logs_dir=".forge/orchestrator-logs"
        mkdir -p "$orch_logs_dir" 2>/dev/null || true
        local stamp
        stamp="$(date -u +%Y%m%d-%H%M%S)"
        local stdout_log="$orch_logs_dir/orch-$stamp.stdout.log"
        local stderr_log="$orch_logs_dir/orch-$stamp.stderr.log"
        nohup node "${node_args[@]}" >"$stdout_log" 2>"$stderr_log" </dev/null &
        local bg_pid=$!
        disown "$bg_pid" 2>/dev/null || true
        # Record PID to .forge/last-orch.pid so chain runners and external
        # tooling can attach without scraping echo output.
        mkdir -p ".forge" 2>/dev/null || true
        printf "%s" "$bg_pid" > ".forge/last-orch.pid" 2>/dev/null || true
        echo "Orchestrator running in background  PID: $bg_pid"
        echo "Monitor : pforge status"
        echo "Logs    : .forge/runs/ (latest sub-directory)"
        echo "Stdout  : $stdout_log"
        echo "Stderr  : $stderr_log"
        echo "Stop    : kill $bg_pid"
    fi
}

# ─── Command: org-rules ────────────────────────────────────────────────
cmd_org_rules() {
    local subcmd="${1:-export}"
    local format="github"
    local out_file=""
    shift 2>/dev/null || true

    while [ $# -gt 0 ]; do
        case "$1" in
            --format)      format="$2"; shift 2 ;;
            --format=*)    format="${1#--format=}"; shift ;;
            --output)      out_file="$2"; shift 2 ;;
            --output=*)    out_file="${1#--output=}"; shift ;;
            *) shift ;;
        esac
    done

    if [ "$subcmd" != "export" ]; then
        echo "ERROR: Unknown org-rules sub-command '$subcmd'. Use: export" >&2
        exit 1
    fi

    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║       Plan Forge — Org Rules Export                          ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo ""

    # Try MCP server REST API (port 3100) first
    if command -v curl >/dev/null 2>&1; then
        local body="{\"format\":\"${format}\"}"
        [ -n "$out_file" ] && body="{\"format\":\"${format}\",\"output\":\"${out_file}\"}"
        local http_code
        # set -e ends the script when no server answers; the inline Node.js export below is the fallback for that
        http_code=$(curl -s -o /tmp/pforge_org_rules_out.txt -w "%{http_code}" \
            -X POST "http://localhost:3100/api/tool/org-rules" \
            -H "Content-Type: application/json" \
            -d "$body" --max-time 5 2>/dev/null) || http_code=""
        if [ "$http_code" = "200" ]; then
            if [ -n "$out_file" ]; then
                echo "  ✅ Org rules exported to: $out_file"
            else
                cat /tmp/pforge_org_rules_out.txt
            fi
            rm -f /tmp/pforge_org_rules_out.txt
            return 0
        fi
        rm -f /tmp/pforge_org_rules_out.txt
    fi

    # Fallback: inline Node.js
    if ! command -v node >/dev/null 2>&1; then
        echo "ERROR: node not found. Install Node.js or start the MCP server (pforge-mcp/server.mjs)." >&2
        exit 1
    fi

    ORG_RULES_FORMAT="$format" ORG_RULES_OUTPUT="$out_file" node -e "
const fs=require('fs'),path=require('path'),cwd=process.cwd();
const fmt=process.env.ORG_RULES_FORMAT||'github';
const outFile=process.env.ORG_RULES_OUTPUT||'';
const instrDir=path.join(cwd,'.github','instructions');
const instrFiles=fs.existsSync(instrDir)?fs.readdirSync(instrDir).filter(f=>f.endsWith('.instructions.md')).sort().map(f=>path.join(instrDir,f)):[];
function stripFrontmatter(raw){return raw.replace(/^---[\s\S]*?---\s*/m,'').trim();}
const parts=[];
instrFiles.forEach(f=>{const body=stripFrontmatter(fs.readFileSync(f,'utf8'));if(body)parts.push(body);});
const ci=path.join(cwd,'.github','copilot-instructions.md');
if(fs.existsSync(ci))parts.push(stripFrontmatter(fs.readFileSync(ci,'utf8')));
const pp=path.join(cwd,'PROJECT-PRINCIPLES.md');
if(fs.existsSync(pp))parts.push(fs.readFileSync(pp,'utf8').trim());
const out=parts.join('\n\n---\n\n');
if(outFile){fs.writeFileSync(outFile,out,'utf8');console.log('Exported to: '+outFile);}
else{process.stdout.write(out+'\n');}
"
}

# ─── Command: incident ─────────────────────────────────────────────────
cmd_incident() {
    local description="${1:-}"
    if [ -z "$description" ]; then
        echo "ERROR: description is required. Usage: pforge incident \"<description>\" [--severity S] [--files f1,f2] [--resolved-at ISO]" >&2
        exit 1
    fi
    shift

    local severity="medium"
    local files=""
    local resolved_at=""

    while [ $# -gt 0 ]; do
        case "$1" in
            --severity)    severity="$2";    shift 2 ;;
            --files)       files="$2";       shift 2 ;;
            --resolved-at) resolved_at="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "incident" \
        "Build incident payload (description, severity, files, resolvedAt)" \
        "POST to /api/incident on the MCP server" \
        "Append record to .forge/incidents.jsonl" \
        "Dispatch bridge notification if onCall configured in .forge.json"

    local port=3100

    # Build JSON payload using node to avoid manual escaping
    local payload
    payload=$(node -e "
      const p = {
        description: process.env.INC_DESC,
        severity: process.env.INC_SEV || 'medium',
        files: process.env.INC_FILES ? process.env.INC_FILES.split(',').map(f => f.trim()).filter(Boolean) : [],
      };
      if (process.env.INC_RESOLVED) p.resolvedAt = process.env.INC_RESOLVED;
      console.log(JSON.stringify(p));
    " INC_DESC="$description" INC_SEV="$severity" INC_FILES="$files" INC_RESOLVED="$resolved_at")

    local response
    response=$(curl -sf -X POST "http://localhost:${port}/api/incident" \
        -H "Content-Type: application/json" \
        -d "$payload") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      const sev_colors = { critical: '\x1b[31m', high: '\x1b[33m', medium: '\x1b[33m', low: '\x1b[37m' };
      const sc = sev_colors[d.severity] || '\x1b[37m';
      console.log('\n\u{1F6A8} Incident Captured');
      console.log('   ID:          ' + d.id);
      console.log('   Description: ' + d.description);
      console.log('   Severity:    ' + sc + d.severity + '\x1b[0m');
      console.log('   Captured at: ' + d.capturedAt);
      if (d.resolvedAt) {
        const mttrMin = Math.round(d.mttr / 60000 * 10) / 10;
        console.log('   Resolved at: \x1b[32m' + d.resolvedAt + '\x1b[0m');
        console.log('   MTTR:        \x1b[32m' + mttrMin + ' minutes\x1b[0m');
      } else {
        console.log('   MTTR:        \x1b[90mpending (supply --resolved-at when resolved)\x1b[0m');
      }
      if (d.files && d.files.length > 0) console.log('   Files:       ' + d.files.join(', '));
      console.log('   Saved to:    \x1b[90m.forge/incidents.jsonl\x1b[0m');
    "
}

# ─── Command: deploy-log ──────────────────────────────────────────────
cmd_deploy_log() {
    local version="${1:-}"
    if [ -z "$version" ]; then
        echo "ERROR: version is required. Usage: pforge deploy-log \"<version>\" [--by CI] [--notes \"...\"] [--slice S]" >&2
        exit 1
    fi
    shift

    local by="unknown"
    local notes=""
    local slice=""

    while [ $# -gt 0 ]; do
        case "$1" in
            --by)    by="$2";    shift 2 ;;
            --notes) notes="$2"; shift 2 ;;
            --slice) slice="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "deploy-log" \
        "Build deploy payload (version, by, notes, slice)" \
        "POST to /api/deploy-journal on the MCP server" \
        "Append record to .forge/deploy-journal.jsonl"

    local port=3100

    local payload
    payload=$(node -e "
      const p = {
        version: process.env.DPL_VER,
        by: process.env.DPL_BY || 'unknown',
      };
      if (process.env.DPL_NOTES) p.notes = process.env.DPL_NOTES;
      if (process.env.DPL_SLICE) p.slice = process.env.DPL_SLICE;
      console.log(JSON.stringify(p));
    " DPL_VER="$version" DPL_BY="$by" DPL_NOTES="$notes" DPL_SLICE="$slice")

    local response
    response=$(curl -sf -X POST "http://localhost:${port}/api/deploy-journal" \
        -H "Content-Type: application/json" \
        -d "$payload") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('\n\u{1F680} Deploy Recorded');
      console.log('   ID:          ' + d.id);
      console.log('   Version:     ' + d.version);
      console.log('   By:          ' + d.by);
      console.log('   Deployed at: ' + d.deployedAt);
      if (d.notes) console.log('   Notes:       ' + d.notes);
      if (d.slice) console.log('   Slice:       ' + d.slice);
      console.log('   Saved to:    \x1b[90m.forge/deploy-journal.jsonl\x1b[0m');
    "
}

# ─── Command: triage ───────────────────────────────────────────────────
cmd_triage() {
    local min_severity="low"
    local max_results=20
    while [ $# -gt 0 ]; do
        case "$1" in
            --min-severity) min_severity="$2"; shift 2 ;;
            --max)          max_results="$2";  shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "triage" \
        "Read open incidents from .forge/incidents.jsonl" \
        "Read latest drift violations from .forge/drift-history.json" \
        "Score each alert: severity_weight * recency_factor" \
        "Rank by priority (tiebreak: more recent first)"

    local port=3100
    local response
    response=$(curl -sf "http://localhost:${port}/api/triage?minSeverity=${min_severity}&max=${max_results}") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('\n\u{1F6A8} Alert Triage (' + d.showing + '/' + d.total + ' alerts, min-severity: ' + d.minSeverity + ')');
      console.log('');
      if (d.alerts.length === 0) {
        console.log('   \x1b[32mNo open alerts found.\x1b[0m');
      } else {
        const sev_colors = { critical: '\x1b[31m', high: '\x1b[33m', medium: '\x1b[33m', low: '\x1b[37m' };
        for (const a of d.alerts) {
          const sc = sev_colors[a.severity] || '\x1b[37m';
          const icon = a.source === 'incident' ? '\u{1F6A8}' : '\u{1F4CA}';
          console.log('   ' + icon + ' ' + sc + '[' + a.severity + '] ' + a.description + '\x1b[0m');
          console.log('      \x1b[90mPriority: ' + a.priority + '  Source: ' + a.source + '  ID: ' + a.id + '\x1b[0m');
        }
      }
      console.log('');
      console.log('   \x1b[90mGenerated: ' + d.generatedAt + '\x1b[0m');
    "
}

# ─── Command: runbook ──────────────────────────────────────────────────
cmd_runbook() {
    local plan=""
    local no_incidents=false

    while [ $# -gt 0 ]; do
        case "$1" in
            --no-incidents) no_incidents=true; shift ;;
            --*) shift ;;
            *)
                if [ -z "$plan" ]; then plan="$1"; fi
                shift
                ;;
        esac
    done

    if [ -z "$plan" ]; then
        echo "ERROR: plan file is required. Usage: ./pforge.sh runbook <plan-file> [--no-incidents]" >&2
        exit 1
    fi

    print_manual_steps "runbook" \
        "Parse the plan file (slices, scope contract, gates)" \
        "Collect recent incidents from .forge/incidents.jsonl (unless --no-incidents)" \
        "Render a structured Markdown runbook" \
        "Save to .forge/runbooks/<plan-name>-runbook.md"

    local port=3100
    local include_incidents="true"
    if [ "$no_incidents" = "true" ]; then include_incidents="false"; fi

    local payload
    payload=$(node -e "
      console.log(JSON.stringify({ plan: process.env.RB_PLAN, includeIncidents: process.env.RB_INC === 'true' }));
    " RB_PLAN="$plan" RB_INC="$include_incidents")

    local response
    response=$(curl -sf -X POST "http://localhost:${port}/api/runbook" \
        -H "Content-Type: application/json" \
        -d "$payload") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('\n\u{1F4D6} Runbook Generated');
      console.log('   File:   ' + d.runbook);
      console.log('   Slices: ' + d.slices);
      console.log('   At:     \x1b[90m' + d.generatedAt + '\x1b[0m');
    "
}

# ─── Command: hotspot ──────────────────────────────────────────────────
cmd_hotspot() {
    local top=10
    local since="6 months ago"
    while [ $# -gt 0 ]; do
        case "$1" in
            --top)   top="$2";   shift 2 ;;
            --since) since="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "hotspot" \
        "Run git log to collect file change frequency" \
        "Rank files by number of commits" \
        "Cache results in .forge/hotspot-cache.json (24h TTL)" \
        "Return top N hotspot files"

    local port=3100
    local encoded_since
    encoded_since=$(node -e "process.stdout.write(encodeURIComponent('${since}'))")
    local response
    response=$(curl -sf "http://localhost:${port}/api/hotspots?top=${top}&since=${encoded_since}") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('\n\u{1F525} Git Churn Hotspots');
      console.log('   Since:       ' + d.since);
      console.log('   Total files: ' + d.totalFiles);
      console.log('   Showing:     ' + d.showing);
      console.log('');
      d.hotspots.forEach((h, i) => {
        const bar = '\u2588'.repeat(Math.min(h.commits, 40));
        console.log('   ' + (i + 1) + '. \x1b[33m' + h.file + ' (' + h.commits + ' commits)\x1b[0m');
        console.log('      \x1b[33m' + bar + '\x1b[0m');
      });
      console.log('');
      console.log('   Cached at: \x1b[90m' + d.generatedAt + '\x1b[0m');
    "
}

# ─── Command: secret-scan ──────────────────────────────────────────────
cmd_secret_scan() {
    local since="HEAD~1"
    local threshold="4.0"
    while [ $# -gt 0 ]; do
        case "$1" in
            --since)     since="$2";     shift 2 ;;
            --threshold) threshold="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "secret-scan" \
        "Run git diff to collect changed lines" \
        "Compute Shannon entropy for token-like strings" \
        "Flag findings above threshold ($threshold)" \
        "Cache results in .forge/secret-scan-cache.json"

    local port=3100
    local response
    response=$(curl -sf "http://localhost:${port}/api/secret-scan") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      if (d.cache === null) {
        console.log('\n\u{1F50D} Secret Scan Results');
        console.log('   No scan results yet. Run forge_secret_scan to populate.');
      } else {
        console.log('\n\u{1F50D} Secret Scan Results');
        console.log('   Since:         ' + d.since);
        console.log('   Threshold:     ' + d.threshold);
        console.log('   Scanned files: ' + d.scannedFiles);
        if (d.clean) {
          console.log('   Status:        \x1b[32m\u2705 Clean — no secrets detected\x1b[0m');
        } else {
          console.log('   Status:        \x1b[33m\u26A0 ' + d.findings.length + ' finding(s)\x1b[0m');
          d.findings.forEach(f => {
            console.log('      \x1b[31m' + f.file + ':' + f.line + ' [' + f.confidence + '] entropy=' + f.entropyScore + ' type=' + f.type + '\x1b[0m');
          });
        }
        console.log('');
        console.log('   Scanned at: \x1b[90m' + d.scannedAt + '\x1b[0m');
      }
    "
}

# ─── Command: env-diff ──────────────────────────────────────────────────
cmd_env_diff() {
    local baseline=".env"
    local files=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --baseline) baseline="$2"; shift 2 ;;
            --files)    files="$2";    shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "env-diff" \
        "Read baseline $baseline and compare key names" \
        "Detect missing keys across target .env files" \
        "Cache results in .forge/env-diff-cache.json (key names only, no values)"

    local port=3100
    local response
    response=$(curl -sf "http://localhost:${port}/api/env/diff") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      if (d.cache === null) {
        console.log('\n\u{1F50E} Environment Key Diff');
        console.log('   No diff data yet. Run forge_env_diff to populate.');
      } else {
        console.log('\n\u{1F50E} Environment Key Diff');
        console.log('   Baseline:       ' + d.baseline);
        console.log('   Files compared: ' + d.filesCompared);
        if (d.summary.clean) {
          console.log('   Status:        \x1b[32m\u2705 Clean — all keys aligned\x1b[0m');
        } else {
          console.log('   Status:        \x1b[33m\u26A0 ' + d.summary.totalGaps + ' gap(s) found\x1b[0m');
          d.pairs.forEach(p => {
            if ((p.missingInTarget && p.missingInTarget.length) || (p.missingInBaseline && p.missingInBaseline.length)) {
              console.log('   --- ' + p.file + ' ---');
              (p.missingInTarget || []).forEach(k => console.log('      \x1b[31mMissing in target: ' + k + '\x1b[0m'));
              (p.missingInBaseline || []).forEach(k => console.log('      \x1b[33mMissing in baseline: ' + k + '\x1b[0m'));
            }
          });
        }
        console.log('');
        console.log('   Scanned at: \x1b[90m' + d.scannedAt + '\x1b[0m');
      }
    "
}

# ─── Command: fix-proposal ──────────────────────────────────────────────
cmd_fix_proposal() {
    local source=""
    local incident_id=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --source)      source="$2";      shift 2 ;;
            --incident-id) incident_id="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "fix-proposal" \
        "Read LiveGuard data (drift, incidents, secrets, regression)" \
        "Generate 1-2 slice fix plan" \
        "Write to docs/plans/auto/LIVEGUARD-FIX-<id>.md" \
        "Append record to .forge/fix-proposals.json"

    local port=3100
    local body="{}"
    if [ -n "$source" ] && [ -n "$incident_id" ]; then
        body="{\"source\":\"${source}\",\"incidentId\":\"${incident_id}\"}"
    elif [ -n "$source" ]; then
        body="{\"source\":\"${source}\"}"
    elif [ -n "$incident_id" ]; then
        body="{\"incidentId\":\"${incident_id}\"}"
    fi
    local response
    response=$(curl -sf -X POST -H "Content-Type: application/json" -d "$body" "http://localhost:${port}/api/fix/propose") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('\n\u{1F527} Fix Proposal');
      if (d.error) {
        console.log('   \x1b[33m' + d.error + '\x1b[0m');
      } else if (d.alreadyExists) {
        console.log('   \x1b[90mAlready exists: ' + d.plan + '\x1b[0m');
      } else {
        console.log('   Fix ID:   ' + d.fixId);
        console.log('   Source:   ' + d.source);
        console.log('   Plan:     \x1b[32m' + d.plan + '\x1b[0m');
        console.log('   Slices:   ' + (d.sliceCount || 'unknown'));
      }
    "
}

# ─── Command: quorum-analyze ───────────────────────────────────────────
cmd_quorum_analyze() {
    local source=""
    local goal=""
    local custom_question=""
    local quorum_size=3
    while [ $# -gt 0 ]; do
        case "$1" in
            --source)          source="$2";          shift 2 ;;
            --goal)            goal="$2";             shift 2 ;;
            --custom-question) custom_question="$2";  shift 2 ;;
            --quorum-size)     quorum_size="$2";      shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "quorum-analyze" \
        "Read LiveGuard data from .forge/ (source: ${source:-all})" \
        "Assemble 3-section prompt (context, question, voting instruction)" \
        "Return structured prompt object for multi-model dispatch"

    local port=3100
    local body="{\"quorumSize\":${quorum_size}}"
    if [ -n "$custom_question" ]; then
        if [ -n "$source" ]; then
            body="{\"source\":\"${source}\",\"customQuestion\":\"${custom_question}\",\"quorumSize\":${quorum_size}}"
        else
            body="{\"customQuestion\":\"${custom_question}\",\"quorumSize\":${quorum_size}}"
        fi
    elif [ -n "$goal" ]; then
        if [ -n "$source" ]; then
            body="{\"source\":\"${source}\",\"analysisGoal\":\"${goal}\",\"quorumSize\":${quorum_size}}"
        else
            body="{\"analysisGoal\":\"${goal}\",\"quorumSize\":${quorum_size}}"
        fi
    elif [ -n "$source" ]; then
        body="{\"source\":\"${source}\",\"quorumSize\":${quorum_size}}"
    fi

    local response
    response=$(curl -sf -X POST -H "Content-Type: application/json" -d "$body" "http://localhost:${port}/api/quorum/prompt") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('\n\u{1F50E} Quorum Analyze');
      if (d.error) {
        console.log('   \x1b[33m' + d.error + '\x1b[0m');
      } else {
        console.log('   Question:  ' + d.questionUsed);
        console.log('   Tokens:    ~' + d.promptTokenEstimate);
        console.log('   Models:    ' + (d.suggestedModels || []).join(', '));
        console.log('   Data age:  \x1b[90m' + d.dataSnapshotAge + '\x1b[0m');
        console.log('');
        console.log('   \x1b[32mPrompt assembled — pipe to quorum runner or copy from JSON output.\x1b[0m');
      }
    "
}

# ─── Command: eval ─────────────────────────────────────────────────────
cmd_eval() {
    local subcommand="${1:-}"
    if [ "$subcommand" != "export" ]; then
        echo "Usage: pforge eval export [--format foundry-jsonl] [--run <id|latest>] [--out <file>] [--include-content]" >&2
        exit 1
    fi
    shift
    (
        cd "$REPO_ROOT" || exit 1
        node "$REPO_ROOT/pforge-mcp/eval-export.mjs" --cwd "$REPO_ROOT" "$@"
    )
}

# ─── Command: foundry ──────────────────────────────────────────────────
cmd_foundry() {
    local subcommand="${1:-}"
    shift 2>/dev/null || true
    case "$subcommand" in
        register)
            node "$REPO_ROOT/pforge-mcp/foundry/register.mjs" --cwd "$REPO_ROOT" "$@"
            ;;
        eval)
            node "$REPO_ROOT/pforge-mcp/foundry/evals.mjs" --cwd "$REPO_ROOT" "$@"
            ;;
        *)
            echo "Usage: pforge foundry register [--dry-run|--apply] | eval --run <id|latest> --include-content [--fail-on-fail]" >&2
            exit 1
            ;;
    esac
}

# ─── Command: cost ─────────────────────────────────────────────────────
cmd_cost() {
    local scorecard_only=false
    local runs=20
    while [ $# -gt 0 ]; do
        case "$1" in
            --scorecard) scorecard_only=true; shift ;;
            --runs)
                if [ -z "${2:-}" ]; then
                    echo "ERROR: --runs requires a value." >&2
                    exit 1
                fi
                runs="$2"
                shift 2
                ;;
            --runs=*) runs="${1#--runs=}"; shift ;;
            *)
                echo "ERROR: Unknown cost option '$1'." >&2
                echo "Usage: pforge cost [--scorecard] [--runs <n>]" >&2
                exit 1
                ;;
        esac
    done

    (
        cd "$REPO_ROOT" || exit 1
        node --input-type=module -e '
import { getCostReport } from "./pforge-mcp/orchestrator/forge-io.mjs";
import { buildRunScorecard } from "./pforge-mcp/cost-service.mjs";
const [cwd, scorecardFlag, runLimit] = process.argv.slice(1);
const parsedRuns = Number(runLimit);
if (!Number.isInteger(parsedRuns) || parsedRuns < 1 || parsedRuns > 100) {
  process.stderr.write("ERROR: --runs must be an integer from 1 to 100.\n");
  process.exit(1);
}
const scorecard = buildRunScorecard({ cwd, maxRuns: parsedRuns });
const report = getCostReport(cwd);
const output = scorecardFlag.toLowerCase() === "true"
  ? scorecard
  : { ...report, scorecard };
process.stdout.write(JSON.stringify(output, null, 2) + "\n");
' "$REPO_ROOT" "$scorecard_only" "$runs"
    )
}

# ─── Command: health-trend ─────────────────────────────────────────────
cmd_health_trend() {
    local days=30
    local metrics=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --days)    days="$2";    shift 2 ;;
            --metrics) metrics="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "health-trend" \
        "Read .forge/ operational data (drift, cost, incidents, model performance)" \
        "Filter to requested time window ($days days)" \
        "Compute per-metric summaries and overall health score" \
        "Report trend direction"

    local port=3100
    local uri="http://localhost:${port}/api/health-trend?days=${days}"
    if [ -n "$metrics" ]; then
        uri="${uri}&metrics=${metrics}"
    fi
    local response
    response=$(curl -sf "$uri") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('\n\u{1F3E5} Health Trend (' + d.days + '-day window)');
      const sc = d.healthScore;
      const color = sc >= 80 ? '\x1b[32m' : sc >= 50 ? '\x1b[33m' : '\x1b[31m';
      console.log('   Health Score: ' + color + (sc != null ? sc + '/100' : 'N/A') + '\x1b[0m');
      console.log('   Trend:        ' + d.trend);
      console.log('   Data Points:  ' + d.dataPoints);
      console.log('');
      if (d.drift) {
        console.log('   Drift:');
        console.log('     Snapshots: ' + d.drift.snapshots + '  Avg: ' + (d.drift.avg != null ? d.drift.avg : 'N/A') + '  Trend: ' + d.drift.trend);
      }
      if (d.cost) {
        console.log('   Cost:');
        console.log('     Runs: ' + d.cost.runs + '  Total: \$' + d.cost.totalUsd + '  Avg/run: \$' + d.cost.avgPerRun);
      }
      if (d.incidents) {
        console.log('   Incidents:');
        console.log('     Total: ' + d.incidents.total + '  Open: ' + d.incidents.open + '  Resolved: ' + d.incidents.resolved);
      }
      if (d.models) {
        console.log('   Models:');
        console.log('     Total slices: ' + d.models.totalSlices);
      }
      console.log('');
      console.log('   Generated: \x1b[90m' + d.generatedAt + '\x1b[0m');
    "
}

# ─── Command: drift ────────────────────────────────────────────────────
cmd_drift() {
    local threshold=70
    while [ $# -gt 0 ]; do
        case "$1" in
            --threshold) threshold="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    print_manual_steps "drift" \
        "Scan source files for architecture rule violations" \
        "Score codebase (100 minus penalties)" \
        "Compare against .forge/drift-history.json" \
        "Report trend: improving / stable / degrading"

    local port=3100
    local response
    response=$(curl -sf "http://localhost:${port}/api/drift?threshold=${threshold}") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
      const color = d.score >= ${threshold} ? '\x1b[32m' : '\x1b[31m';
      console.log('\n\u{1F4CA} Drift Score: ' + color + d.score + '/100\x1b[0m');
      console.log('   Trend: ' + d.trend + ' (\u0394' + d.delta + ')');
      console.log('   Files scanned: ' + d.filesScanned);
      console.log('   Violations: ' + d.violations.length);
      console.log('   History entries: ' + d.historyLength);
      d.violations.forEach(v => {
        const vc = v.severity === 'critical' ? '\x1b[31m' : '\x1b[33m';
        console.log('   \u26A0 ' + vc + '[' + v.severity + '] ' + v.file + ':' + v.line + ' ' + v.rule + '\x1b[0m');
      });
    "
}

# ─── Command: dep-watch ────────────────────────────────────────────────
# Bash mirror of Invoke-DepWatch in pforge.ps1 (parity gap closed in Phase
# `installer-validators-and-shim`). MCP API client — server must be running
# on localhost:3100.
cmd_dep_watch() {
    print_manual_steps "dep-watch" \
        "Run npm audit / pip-audit to scan dependencies" \
        "Diff against previous snapshot (.forge/dep-watch.json)" \
        "Report new and resolved vulnerabilities"

    local port=3100
    local response
    response=$(curl -sf -X POST "http://localhost:${port}/api/deps/watch/run") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }
    echo "$response" | node -e "
      const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
      console.log('\n\u{1F50D} Dependency Watch');
      console.log('   Total:    ' + d.total);
      const newColor = d.new_count > 0 ? '\x1b[31m' : '\x1b[32m';
      console.log('   New:      ' + newColor + d.new_count + '\x1b[0m');
      console.log('   Resolved: \x1b[32m' + d.resolved_count + '\x1b[0m');
      if (d.new_vulnerabilities && d.new_vulnerabilities.length > 0) {
        console.log('\n   \x1b[31mNew Vulnerabilities:\x1b[0m');
        d.new_vulnerabilities.forEach(v => {
          console.log('   - ' + v.package + ' (' + v.severity + '): ' + v.title);
        });
      }
      if (d.resolved && d.resolved.length > 0) {
        console.log('\n   \x1b[32mResolved:\x1b[0m');
        d.resolved.forEach(v => {
          console.log('   - ' + v.package + ': ' + v.title);
        });
      }
      console.log('\n   Snapshot: .forge/dep-watch.json');
    "
}

# ─── Command: regression-guard ──────────────────────────────────────────
cmd_regression_guard() {
    local files=""
    local plan=""
    local fail_fast="false"

    while [ $# -gt 0 ]; do
        case "$1" in
            --files)     files="$2";     shift 2 ;;
            --plan)      plan="$2";      shift 2 ;;
            --fail-fast) fail_fast="true"; shift ;;
            *) shift ;;
        esac
    done

    print_manual_steps "regression-guard" \
        "Extract validation gate commands from plan files in docs/plans/" \
        "Check each command against the gate allowlist" \
        "Execute allowed commands and report passed/failed results" \
        "Return structured result with per-gate status"

    local port=3100

    local payload
    payload=$(node -e "
      const p = { files: process.env.RG_FILES ? process.env.RG_FILES.split(',').map(f => f.trim()).filter(Boolean) : [], failFast: process.env.RG_FAIL_FAST === 'true' };
      if (process.env.RG_PLAN) p.plan = process.env.RG_PLAN;
      console.log(JSON.stringify(p));
    " RG_FILES="$files" RG_FAIL_FAST="$fail_fast" RG_PLAN="$plan")

    local response
    response=$(curl -sf -X POST "http://localhost:${port}/api/regression-guard" \
        -H "Content-Type: application/json" \
        -d "$payload") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      const ok = d.success;
      const icon = ok ? '\u2705' : '\u274C';
      const color = ok ? '\x1b[32m' : '\x1b[31m';
      console.log('\n' + icon + ' Regression Guard: ' + color + (ok ? 'PASSED' : 'FAILED') + '\x1b[0m');
      console.log('   Gates checked: ' + d.gatesChecked);
      console.log('   \x1b[32mPassed:        ' + d.passed + '\x1b[0m');
      if (d.failed > 0) console.log('   \x1b[31mFailed:        ' + d.failed + '\x1b[0m');
      if (d.blocked > 0) console.log('   \x1b[33mBlocked:       ' + d.blocked + '\x1b[0m');
      if (d.skipped > 0) console.log('   \x1b[90mSkipped:       ' + d.skipped + '\x1b[0m');
      (d.results || []).forEach(r => {
        if (r.status === 'failed') {
          console.log('   \u274C Slice ' + r.sliceNumber + ' [' + r.planFile + ']: ' + r.sliceTitle);
          if (r.output) console.log('      \x1b[90m' + r.output + '\x1b[0m');
        } else if (r.status === 'blocked') {
          console.log('   \u26A0 Slice ' + r.sliceNumber + ' [' + r.planFile + ']: BLOCKED \u2014 ' + r.reason);
        }
      });
    "

    # Exit non-zero if any gates failed
    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      process.exit(d.success ? 0 : 1);
    " || exit 1
}

# ─── Command: tour ─────────────────────────────────────────────────────
cmd_tour() {
    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║           Welcome to Plan Forge — Guided Tour               ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo ""

    local instr_dir="$REPO_ROOT/.github/instructions"
    local agents_dir="$REPO_ROOT/.github/agents"
    local prompts_dir="$REPO_ROOT/.github/prompts"
    local skills_dir="$REPO_ROOT/.github/skills"
    local hooks_dir="$REPO_ROOT/.github/hooks"
    local forge_json="$REPO_ROOT/.forge.json"

    local sections=(
        "1|6|Instruction Files (.github/instructions/)|These auto-load in Copilot based on the file type you're editing.|They contain coding standards, security rules, testing patterns, and Temper Guards.|Each file has an 'applyTo' pattern — e.g., database.instructions.md loads for *.sql files.|$instr_dir|*.instructions.md|file"
        "2|6|Agent Definitions (.github/agents/)|Specialized AI reviewer personas — each focuses on one concern.|Agents are read-only: they audit code but can't edit files.|Invoke via the agent picker dropdown in Copilot Chat.|$agents_dir|*.agent.md|file"
        "3|6|Prompt Templates (.github/prompts/)|Scaffolding recipes and pipeline step prompts.|Attach in Copilot Chat to generate consistent code patterns.|Step prompts (step0–step6) guide the full pipeline workflow.|$prompts_dir|*.prompt.md|file"
        "4|6|Skills (.github/skills/)|Multi-step executable procedures invoked with / slash commands.|Each skill chains tool calls with validation between steps.|Examples: /database-migration, /test-sweep, /security-audit|$skills_dir||dir"
        "5|6|Lifecycle Hooks (.github/hooks/)|Automatic actions during agent sessions — no manual activation needed.|SessionStart: injects project context. PostToolUse: warns on TODOs.|PreToolUse: blocks edits to forbidden files. Stop: warns if no tests ran.|$hooks_dir||file"
        "6|6|Configuration (.forge.json)|Project config — preset, build/test commands, model routing, and extensions.|The orchestrator reads this to know how to execute your plans.|Edit directly or use the dashboard Config tab at localhost:3100/dashboard.|$forge_json||json"
    )

    for section in "${sections[@]}"; do
        IFS='|' read -r num total title desc1 desc2 desc3 dir_path pattern mode <<< "$section"

        printf "\033[33m[%s/%s] %s\033[0m\n" "$num" "$total" "$title"
        echo ""
        printf "  \033[37m%s\033[0m\n" "$desc1"
        printf "  \033[37m%s\033[0m\n" "$desc2"
        printf "  \033[37m%s\033[0m\n" "$desc3"
        echo ""

        if [ "$mode" = "json" ]; then
            if [ -f "$dir_path" ]; then
                printf "  \033[32mFound: %s\033[0m\n" "$(basename "$dir_path")"
                read -rp "  Press Enter to show key fields, or 's' to skip: " choice
                if [ "$choice" != "s" ]; then
                    local pname tpreset tstack
                    pname=$(node -e "try{const j=JSON.parse(require('fs').readFileSync('$dir_path','utf8'));console.log(j.projectName||'(not set)')}catch{console.log('(parse error)')}" 2>/dev/null)
                    tpreset=$(node -e "try{const j=JSON.parse(require('fs').readFileSync('$dir_path','utf8'));console.log(j.preset||'(not set)')}catch{console.log('(parse error)')}" 2>/dev/null)
                    tstack=$(node -e "try{const j=JSON.parse(require('fs').readFileSync('$dir_path','utf8'));console.log(j.stack||'(not set)')}catch{console.log('(parse error)')}" 2>/dev/null)
                    echo "    Project: $pname"
                    echo "    Preset:  $tpreset"
                    echo "    Stack:   $tstack"
                fi
            else
                printf "  \033[33mNot found — run 'pforge init' first\033[0m\n"
            fi
        elif [ -d "$dir_path" ]; then
            local count=0
            if [ "$mode" = "dir" ]; then
                count=$(find "$dir_path" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | wc -l | tr -d ' ')
            elif [ -n "$pattern" ]; then
                count=$(find "$dir_path" -maxdepth 1 -name "$pattern" -type f 2>/dev/null | wc -l | tr -d ' ')
            fi
            printf "  \033[32mFound: %s items\033[0m\n" "$count"
            read -rp "  Press Enter to list them, or 's' to skip: " choice
            if [ "$choice" != "s" ]; then
                if [ "$mode" = "dir" ]; then
                    find "$dir_path" -maxdepth 1 -mindepth 1 -type d -exec basename {} \; 2>/dev/null | sort | while read -r f; do
                        echo "    • $f"
                    done
                elif [ -n "$pattern" ]; then
                    find "$dir_path" -maxdepth 1 -name "$pattern" -type f -exec basename {} \; 2>/dev/null | sort | while read -r f; do
                        echo "    • $f"
                    done
                fi
            fi
        else
            printf "  \033[33mNot found — run 'pforge init' first\033[0m\n"
        fi

        echo ""
        if [ "$num" -lt "$total" ]; then
            read -rp "  Press Enter to continue: "
        fi
        echo ""
    done

    echo "═══════════════════════════════════════════════════════════════"
    printf "  \033[32mTour complete! Next steps:\033[0m\n"
    echo ""
    echo "  • Run 'pforge smith' to verify your forge health"
    echo "  • Select the Specifier agent in Copilot Chat to plan your first feature"
    echo "  • Read the walkthrough: docs/QUICKSTART-WALKTHROUGH.md"
    echo "═══════════════════════════════════════════════════════════════"
    echo ""
}

# ─── Command: pending (#302) ───────────────────────────────────────────
cmd_pending() {
    local helper="$REPO_ROOT/pforge-mcp/update-pending.mjs"
    if [ ! -f "$helper" ]; then
        echo "ERROR: pforge-mcp/update-pending.mjs not found. Run 'pforge self-update' to install it." >&2
        exit 1
    fi
    node "$helper" "$@" --project "$REPO_ROOT"
}

# ─── Command: version-bump ─────────────────────────────────────────────
# Pure-bash port of Invoke-VersionBump from pforge.ps1.
# Supports --dry-run (preview unified diffs, no writes) and --strict
# (promote every unmatched pattern to a hard failure).
cmd_version_bump() {
    local new_version="" dry_run=0 strict=0
    for arg in "$@"; do
        case "$arg" in
            --dry-run) dry_run=1 ;;
            --strict)  strict=1 ;;
            -*)        ;;
            *)         [ -z "$new_version" ] && new_version="$arg" ;;
        esac
    done

    if [ -z "$new_version" ]; then
        printf "\033[31mERROR: Version required.\033[0m\n" >&2
        printf "\033[33m  Usage: pforge version-bump <version>\033[0m\n" >&2
        printf "\033[33m  Example: pforge version-bump 2.14.0\033[0m\n" >&2
        exit 1
    fi

    local short_version today
    short_version="$(printf '%s' "$new_version" | sed -E 's/\.[0-9]+$//')"
    today="${PFORGE_TEST_TODAY:-$(date +%Y-%m-%d)}"

    # Parallel arrays — one entry per target (index.html appears twice)
    local target_files target_strategies target_patterns target_replaces target_descs target_optional target_validates
    target_files=(VERSION "package.json" "pforge-mcp/package.json" "pforge-master/package.json" "docs/index.html" "docs/index.html" "README.md" "ROADMAP.md")
    target_strategies=(Overwrite RegexReplace RegexReplace RegexReplace RegexReplace RegexReplace RegexReplace RegexReplace)
    target_patterns=("" '"version":[[:space:]]*"[^"]+"' '"version":[[:space:]]*"[^"]+"' '"version":[[:space:]]*"[^"]+"' 'Dogfooded · v[0-9.]+' '>v[0-9.]+</div>' 'v1\.0 → v[0-9.]+' '\*\*v[0-9.]+\*\* \([0-9]{4}-[0-9]{2}-[0-9]{2}\)')
    target_replaces=("" "\"version\": \"$new_version\"" "\"version\": \"$new_version\"" "\"version\": \"$new_version\"" "Dogfooded · v$new_version" ">v$short_version</div>" "v1.0 → v$short_version" "**v$new_version** ($today)")
    target_descs=("VERSION file" "root package.json" "MCP package.json" "Forge-Master package.json" "index.html hero badge" "index.html stats card" "README track record" "ROADMAP current release")
    target_optional=(0 0 0 0 0 0 1 0)
    # validate: substring that MUST be present after each write (short_version for targets that write the truncated form)
    target_validates=("$new_version" "$new_version" "$new_version" "$new_version" "$new_version" "$short_version" "$short_version" "$new_version")

    local total=${#target_files[@]}
    local written=0 warned=0 failed=0 dry_would_update=0 dry_warnings=0

    printf "\n\033[36mVersion Bump: → v%s\033[0m\n" "$new_version"
    printf "\033[90m─────────────────────────────────────\033[0m\n"

    local i=0
    while [ "$i" -lt "$total" ]; do
        local file="${target_files[$i]}"
        local strategy="${target_strategies[$i]}"
        local p="${target_patterns[$i]}"
        local r="${target_replaces[$i]}"
        local desc="${target_descs[$i]}"
        local optional="${target_optional[$i]}"
        local validate="${target_validates[$i]}"
        local filepath="$REPO_ROOT/$file"

        if [ ! -f "$filepath" ]; then
            if [ "$optional" -eq 1 ]; then
                printf "  \033[90m⏭️  %s not found (optional, skipping)\033[0m\n" "$file"
            elif [ "$strict" -eq 1 ] && [ "$dry_run" -eq 0 ]; then
                printf "  \033[31m❌ %s not found (strict mode)\033[0m\n" "$desc" >&2
                failed=$((failed + 1))
            else
                printf "  \033[33m⚠️  %s not found\033[0m\n" "$file"
                if [ "$dry_run" -eq 1 ]; then
                    dry_warnings=$((dry_warnings + 1))
                else
                    warned=$((warned + 1))
                fi
            fi
            i=$((i + 1))
            continue
        fi

        if [ "$dry_run" -eq 1 ]; then
            local tmpfile diffout
            tmpfile="$(mktemp)"
            diffout="$(mktemp)"
            if [ "$strategy" = "Overwrite" ]; then
                printf '%s' "$new_version" > "$tmpfile"
                dry_would_update=$((dry_would_update + 1))
                diff -u "$filepath" "$tmpfile" > "$diffout" || true
                sed -e "1s|^--- .*|--- a/$file|" -e "2s|^+++ .*|+++ b/$file|" "$diffout"
            else
                if grep -Eq "$p" "$filepath"; then
                    sed -E "s|$p|$r|g" "$filepath" > "$tmpfile"
                    dry_would_update=$((dry_would_update + 1))
                    diff -u "$filepath" "$tmpfile" > "$diffout" || true
                    sed -e "1s|^--- .*|--- a/$file|" -e "2s|^+++ .*|+++ b/$file|" "$diffout"
                else
                    if [ "$optional" -eq 1 ]; then
                        printf "  \033[90m⏭️  %s — pattern not found (optional)\033[0m\n" "$desc"
                    else
                        printf "  \033[33m⚠️  %s — pattern not found\033[0m\n" "$desc"
                        dry_warnings=$((dry_warnings + 1))
                    fi
                fi
            fi
            rm -f "$tmpfile" "$diffout"
        else
            if [ "$strategy" = "Overwrite" ]; then
                printf '%s' "$new_version" > "$filepath"
                if grep -Fq "$validate" "$filepath"; then
                    printf "  \033[32m✅ %s\033[0m\n" "$desc"
                    written=$((written + 1))
                else
                    printf "  \033[31m❌ %s — post-write validation failed: %s\033[0m\n" "$desc" "$filepath" >&2
                    failed=$((failed + 1))
                fi
            else
                if grep -Eq "$p" "$filepath"; then
                    sed -i.bak -E "s|$p|$r|g" "$filepath"
                    rm -f "$filepath.bak"
                    if grep -Fq "$validate" "$filepath"; then
                        printf "  \033[32m✅ %s\033[0m\n" "$desc"
                        written=$((written + 1))
                    else
                        printf "  \033[31m❌ %s — post-write validation failed: %s\033[0m\n" "$desc" "$filepath" >&2
                        failed=$((failed + 1))
                    fi
                else
                    if [ "$optional" -eq 1 ]; then
                        if [ "$strict" -eq 1 ]; then
                            printf "  \033[31m❌ %s — pattern not found (strict mode)\033[0m\n" "$desc" >&2
                            failed=$((failed + 1))
                        else
                            printf "  \033[90m⏭️  %s — pattern not found (optional)\033[0m\n" "$desc"
                            warned=$((warned + 1))
                        fi
                    else
                        if [ "$strict" -eq 1 ]; then
                            printf "  \033[31m❌ %s — pattern not found (strict mode)\033[0m\n" "$desc" >&2
                            failed=$((failed + 1))
                        else
                            printf "  \033[33m⚠️  %s — pattern not found\033[0m\n" "$desc"
                            warned=$((warned + 1))
                        fi
                    fi
                fi
            fi
        fi

        i=$((i + 1))
    done

    printf "\n"

    if [ "$dry_run" -eq 1 ]; then
        printf "(dry-run) would update %d/%d targets, %d warning(s)\n" "$dry_would_update" "$total" "$dry_warnings"
        return 0
    fi

    if [ "$failed" -gt 0 ]; then
        printf "\033[31mUpdated %d/%d targets, %d failure(s)\033[0m\n" "$written" "$total" "$failed" >&2
        exit 1
    elif [ "$warned" -gt 0 ]; then
        printf "\033[33mUpdated %d/%d targets, 0 failure(s)\033[0m\n" "$written" "$total" >&2
    else
        printf "\033[32mUpdated %d/%d targets, 0 failure(s)\033[0m\n" "$written" "$total"
    fi
}

# ─── Command: drain-memory (Phase-28.4 v2.62.3) ───────────────────────
cmd_drain_memory() {
    print_manual_steps "drain-memory" \
        "POST to http://localhost:3100/api/memory/drain with bridge secret" \
        "Drain pending OpenBrain queue records via the running MCP server" \
        "Print summary of delivered/deferred/dlq counts"

    local port=3100

    # Read bridge secret
    local secret=""
    local secret_path="$REPO_ROOT/.forge/bridge-secret"
    if [ -f "$secret_path" ]; then
        secret=$(cat "$secret_path" | tr -d '[:space:]')
    fi
    if [ -z "$secret" ] && [ -n "$PFORGE_BRIDGE_SECRET" ]; then
        secret="$PFORGE_BRIDGE_SECRET"
    fi

    local auth_header=""
    if [ -n "$secret" ]; then
        auth_header="-H \"Authorization: Bearer ${secret}\""
    fi

    local response
    response=$(eval curl -sf -X POST "http://localhost:${port}/api/memory/drain" \
        -H "\"Content-Type: application/json\"" \
        ${auth_header}) || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      if (d.ok) {
        console.log('');
        console.log('\x1b[36m\u{1F4E4} Drain Memory\x1b[0m');
        console.log('   Attempted: ' + d.attempted);
        console.log('   \x1b[32mDelivered: ' + d.delivered + '\x1b[0m');
        const defColor = d.deferred > 0 ? '\x1b[33m' : '';
        const defReset = d.deferred > 0 ? '\x1b[0m' : '';
        console.log('   ' + defColor + 'Deferred:  ' + d.deferred + defReset);
        const dlqColor = d.dlq > 0 ? '\x1b[31m' : '';
        const dlqReset = d.dlq > 0 ? '\x1b[0m' : '';
        console.log('   ' + dlqColor + 'DLQ:       ' + d.dlq + dlqReset);
        console.log('   \x1b[90mDuration:  ' + d.durationMs + 'ms\x1b[0m');
        console.log('');
      } else {
        console.error('\x1b[31mERROR: Drain failed — ' + (d.error || 'unknown') + '\x1b[0m');
        process.exit(1);
      }
    "
}

# ─── Command: brain (Phase-OPENBRAIN-PROMOTION Slice 5) ────────────────
# Subcommands:
#   pforge brain status [--ping]   — local config check; --ping queries endpoint
#   pforge brain hint              — print install options
#
# Mirrors pforge-mcp/memory.mjs#isOpenBrainConfigured: scans
# .vscode/mcp.json and .claude/mcp.json for 'openbrain' or 'open-brain'.
# Never throws; never mutates user config.

_test_openbrain_configured() {
    local cwd="$1"
    local p
    for p in "$cwd/.vscode/mcp.json" "$cwd/.claude/mcp.json"; do
        if [ -f "$p" ]; then
            if grep -qE 'openbrain|open-brain' "$p" 2>/dev/null; then
                echo "$p"
                return 0
            fi
        fi
    done
    return 1
}

cmd_brain_status() {
    local do_ping=false
    local arg
    for arg in "$@"; do
        if [ "$arg" = "--ping" ]; then do_ping=true; fi
    done

    local cwd="$REPO_ROOT"
    [ -z "$cwd" ] && cwd="$(pwd)"

    echo ""
    printf '\033[0;36m%s\033[0m\n' "Plan Forge — Brain status (L3 OpenBrain memory)"
    echo ""

    local cfg_path
    if cfg_path="$(_test_openbrain_configured "$cwd")"; then
        printf '\033[0;32m%s\033[0m\n' "  ✓ OpenBrain detected in: $cfg_path"
        printf '\033[0;32m%s\033[0m\n' "  L3 status: configured — Reflexion / Auto-skills / Federation are active."

        if [ "$do_ping" = true ]; then
            echo ""
            printf '\033[0;33m%s\033[0m\n' "  --ping: opt-in endpoint check is not yet wired (Slice 5 is local-only by default)."
            printf '\033[0;90m%s\033[0m\n' "          To verify the endpoint responds, restart your MCP host and inspect the dashboard."
        fi
    else
        printf '\033[0;33m%s\033[0m\n' "  ⚠ OpenBrain NOT configured."
        printf '\033[0;33m%s\033[0m\n' "  L3 status: inert — Reflexion / Auto-skills / Federation will not capture across sessions."
        echo ""
        printf '\033[0;36m%s\033[0m\n' "  Run 'pforge brain hint' to see install options."
    fi
    echo ""
}

cmd_brain_hint() {
    echo ""
    printf '\033[0;36m%s\033[0m\n' "================================================================"
    printf '\033[0;36m%s\033[0m\n' " Recommended: Enable Persistent Memory (OpenBrain)"
    printf '\033[0;36m%s\033[0m\n' "================================================================"
    echo ""
    echo "Plan Forge ships with L1 (Hub) + L2 (.forge/*.jsonl) memory."
    echo "The L3 layer — cross-session semantic memory that powers Reflexion"
    echo "lessons, Auto-skills, and cross-project Federation — requires"
    echo "OpenBrain, a self-hosted MCP server. Plan Forge works without it,"
    echo "but the inner loop only improves over time when L3 is present."
    echo ""
    printf '\033[0;33m%s\033[0m\n' "OpenBrain deploy options:"
    echo "  - Docker Compose       ~5 min   Free                Local dev / single machine"
    echo "  - Supabase Cloud       ~10 min  ~\$0.10-\$0.30/mo     Solo / small team, zero ops"
    echo "  - Kubernetes / Azure   ~30 min  Cloud rates         Teams, federation across repos"
    echo ""
    printf '\033[0;36m%s\033[0m\n' "Full walkthrough:  https://srnichols.github.io/OpenBrain"
    printf '\033[0;90m%s\033[0m\n' "Source repo:       https://github.com/srnichols/OpenBrain"
    echo ""
    printf '\033[0;32m%s\033[0m\n' "After installing, run 'pforge brain status' to confirm Plan Forge sees it."
    echo ""
}

cmd_brain() {
    local sub="${1:-}"
    shift || true
    case "$sub" in
        status) cmd_brain_status "$@" ;;
        hint)   cmd_brain_hint ;;
        test)   cmd_brain_test "$@" ;;
        replay) cmd_brain_replay "$@" ;;
        *)
            echo "Usage: pforge brain <subcommand>"
            echo ""
            echo "Subcommands:"
            echo "  status [--ping]              Check whether OpenBrain (L3 memory) is configured"
            echo "  hint                         Print OpenBrain install options"
            echo "  test                         Round-trip a marker thought through capture + search"
            echo "  replay <source> [opts]       Bulk-load a queue.jsonl or markdown source into OpenBrain"
            echo ""
            echo "Replay options:  --dry-run   --project <name>   --rate <ms>   --max <n>"
            echo ""
            echo "See also: pforge drain-memory, https://srnichols.github.io/OpenBrain"
            exit 1
            ;;
    esac
}

# ─── Subcommands: brain test / brain replay (v3.6.0) ────────────────────
# Mirror Invoke-BrainTest / Invoke-BrainReplay in pforge.ps1. Both delegate to
# the running MCP server REST endpoints. Requires the MCP server to be running
# on localhost:3100 and an OpenBrain SSE entry in .vscode/mcp.json.

cmd_brain_test() {
    print_manual_steps "brain test" \
        "POST to http://localhost:3100/api/brain/test with bridge secret" \
        "Capture a unique marker thought via OpenBrain capture_thought" \
        "Immediately search for the marker via search_thoughts; report round-trip"

    local port=3100

    local secret=""
    local secret_path="$REPO_ROOT/.forge/bridge-secret"
    if [ -f "$secret_path" ]; then
        secret=$(cat "$secret_path" | tr -d '[:space:]')
    fi
    if [ -z "$secret" ] && [ -n "$PFORGE_BRIDGE_SECRET" ]; then
        secret="$PFORGE_BRIDGE_SECRET"
    fi

    local auth_header=""
    if [ -n "$secret" ]; then
        auth_header="-H \"Authorization: Bearer ${secret}\""
    fi

    local project="plan-forge"
    if [ -f "$REPO_ROOT/.forge.json" ] && command -v node >/dev/null 2>&1; then
        project=$(node -e "try { const c=JSON.parse(require('fs').readFileSync('$REPO_ROOT/.forge.json','utf8')); process.stdout.write(c.projectName || 'plan-forge'); } catch { process.stdout.write('plan-forge'); }")
    fi

    local body
    body=$(printf '{"project":"%s"}' "$project")

    local response
    response=$(eval curl -sf -X POST "http://localhost:${port}/api/brain/test" \
        -H "\"Content-Type: application/json\"" \
        ${auth_header} \
        -d "'$body'") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      console.log('');
      if (d.ok) console.log('\x1b[32m🧠 Brain Test — round-trip OK\x1b[0m');
      else      console.log('\x1b[31m🧠 Brain Test — FAILED\x1b[0m');
      console.log('   Endpoint:  ' + (d.endpoint || ''));
      console.log('   Marker:    ' + (d.marker || ''));
      console.log('   Duration:  ' + (d.durationMs || 0) + 'ms');
      if (d.ok) {
        console.log('   \x1b[32mCaptured:  id=' + (d.capturedId || '(unknown)') + '\x1b[0m');
      } else {
        console.log('   \x1b[31mError:     ' + (d.error || 'search returned no hit for the marker') + '\x1b[0m');
        process.exit(1);
      }
      console.log('');
    "
}

cmd_brain_replay() {
    print_manual_steps "brain replay" \
        "POST to http://localhost:3100/api/brain/replay with the source path" \
        "Normalize the source into capture_thought payloads" \
        "Stream the payloads via SSE with rate-limit + retries" \
        "Write per-record receipt log to .forge/openbrain-replay-<ts>.jsonl"

    if [ "$#" -lt 1 ]; then
        echo "Usage: pforge brain replay <source> [--dry-run] [--project <name>] [--rate <ms>] [--max <n>]"
        echo ""
        echo "  <source>   path (absolute or relative to project root) to a .jsonl queue file,"
        echo "             a single .md file, or a directory of .md files"
        echo ""
        exit 1
    fi

    local source="$1"
    shift
    local dry_run="false"
    local project=""
    local rate=""
    local max_records=""

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --dry-run) dry_run="true"; shift ;;
            --project) project="$2"; shift 2 ;;
            --rate)    rate="$2"; shift 2 ;;
            --max)     max_records="$2"; shift 2 ;;
            *) echo "Unknown option: $1" >&2; shift ;;
        esac
    done

    if [ -z "$project" ]; then
        project="plan-forge"
        if [ -f "$REPO_ROOT/.forge.json" ] && command -v node >/dev/null 2>&1; then
            project=$(node -e "try { const c=JSON.parse(require('fs').readFileSync('$REPO_ROOT/.forge.json','utf8')); process.stdout.write(c.projectName || 'plan-forge'); } catch { process.stdout.write('plan-forge'); }")
        fi
    fi

    local port=3100
    local secret=""
    local secret_path="$REPO_ROOT/.forge/bridge-secret"
    if [ -f "$secret_path" ]; then
        secret=$(cat "$secret_path" | tr -d '[:space:]')
    fi
    if [ -z "$secret" ] && [ -n "$PFORGE_BRIDGE_SECRET" ]; then
        secret="$PFORGE_BRIDGE_SECRET"
    fi

    local auth_header=""
    if [ -n "$secret" ]; then
        auth_header="-H \"Authorization: Bearer ${secret}\""
    fi

    # Build JSON body via node to avoid escaping pain
    local body
    body=$(node -e "
      const o = { source: process.argv[1], project: process.argv[2], dryRun: process.argv[3]==='true' };
      if (process.argv[4]) o.rate = Number(process.argv[4]);
      if (process.argv[5]) o.maxRecords = Number(process.argv[5]);
      process.stdout.write(JSON.stringify(o));
    " "$source" "$project" "$dry_run" "$rate" "$max_records")

    local response
    response=$(eval curl -sf -X POST "http://localhost:${port}/api/brain/replay" \
        -H "\"Content-Type: application/json\"" \
        --max-time 0 \
        ${auth_header} \
        -d "'$body'") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      const label = d.dryRun ? 'DRY RUN' : 'live';
      console.log('');
      if (d.ok) console.log('\x1b[32m🧠 Brain Replay (' + label + ') — OK\x1b[0m');
      else      console.log('\x1b[33m🧠 Brain Replay (' + label + ') — partial / failed\x1b[0m');
      console.log('   Source:    ' + d.sourceType + ' — ' + d.source);
      console.log('   Endpoint:  ' + d.endpoint);
      console.log('   Attempted: ' + d.attempted);
      console.log('   \x1b[32mSent:      ' + d.sent + '\x1b[0m');
      const failedColor = d.failed > 0 ? '\x1b[31m' : '';
      const failedReset = d.failed > 0 ? '\x1b[0m' : '';
      console.log('   ' + failedColor + 'Failed:    ' + d.failed + failedReset);
      console.log('   Skipped:   ' + d.skipped);
      console.log('   \x1b[90mDuration:  ' + d.durationMs + 'ms\x1b[0m');
      if (d.receiptLog) console.log('   \x1b[90mReceipt:   ' + d.receiptLog + '\x1b[0m');
      if (d.samples && d.samples.length > 0) {
        console.log('');
        console.log('   \x1b[36mSamples:\x1b[0m');
        for (const s of d.samples) console.log('     [' + s.index + '] ' + s.content);
      }
      if (d.failures && d.failures.length > 0) {
        console.log('');
        console.log('   \x1b[31mFailures (first ' + Math.min(5, d.failures.length) + '):\x1b[0m');
        for (const f of d.failures.slice(0, 5)) console.log('     [' + f.index + '] ' + f.error + ' — ' + f.contentPreview);
      }
      console.log('');
      if (d.failed > 0) process.exit(1);
    "
}


# ─── Command: migrate-memory (GX.5 v2.36) ──────────────────────────────
# Port of Invoke-MigrateMemory from pforge.ps1. Merges legacy `*-history.json`
# ledgers into their canonical `.jsonl` siblings. Idempotent; safe to re-run.
# Backs up the legacy file as `<name>.json.bak-<date>` before removing it.
# Pass `--dry-run` to preview without touching files.
cmd_migrate_memory() {
    echo ""
    printf "\033[36m─── pforge migrate-memory (GX.5 v2.36) ───\033[0m\n"
    echo ""

    local forge_dir="$REPO_ROOT/.forge"
    if [ ! -d "$forge_dir" ]; then
        printf "\033[33m  ℹ  No .forge/ directory found at %s — nothing to migrate.\033[0m\n" "$REPO_ROOT"
        return 0
    fi

    local dry_run="false"
    for a in "$@"; do
        case "$a" in
            --dry-run|-DryRun) dry_run="true" ;;
        esac
    done

    FORGE_DIR="$forge_dir" DRY_RUN="$dry_run" node -e '
const fs=require("fs"),path=require("path");
const forgeDir=process.env.FORGE_DIR,dryRun=process.env.DRY_RUN==="true";
const pairs=[
  {legacy:"drift-history.json",canonical:"drift-history.jsonl"},
  {legacy:"regression-history.json",canonical:"regression-history.jsonl"},
  {legacy:"fix-proposals.json",canonical:"fix-proposals.jsonl"},
];
const stamp=new Date().toISOString().slice(0,10);
let migrated=0,skipped=0,merged=0;
for(const p of pairs){
  const lp=path.join(forgeDir,p.legacy),cp=path.join(forgeDir,p.canonical);
  if(!fs.existsSync(lp)){console.log(`  \x1b[90m· ${p.legacy}: not present, skipping.\x1b[0m`);skipped++;continue;}
  const legacyLines=fs.readFileSync(lp,"utf8").split(/\r?\n/).filter(l=>l&&l.trim().length>0);
  const canonicalLines=fs.existsSync(cp)?fs.readFileSync(cp,"utf8").split(/\r?\n/).filter(l=>l&&l.trim().length>0):[];
  const seen=new Set();const combined=[];
  for(const l of canonicalLines){if(!seen.has(l)){seen.add(l);combined.push(l);}}
  let newFromLegacy=0;
  for(const l of legacyLines){if(!seen.has(l)){seen.add(l);combined.push(l);newFromLegacy++;}}
  if(dryRun){console.log(`  \x1b[33m[dry-run] ${p.legacy} -> ${p.canonical}: would merge ${newFromLegacy} new of ${legacyLines.length} legacy line(s); total after = ${combined.length}\x1b[0m`);continue;}
  try{
    fs.writeFileSync(cp,combined.join("\n"));
    let bak=`${lp}.bak-${stamp}`;
    if(fs.existsSync(bak)){bak=`${bak}-${Math.random().toString(36).slice(2,8)}`;}
    fs.renameSync(lp,bak);
    console.log(`  \x1b[32m✅ ${p.legacy} -> ${p.canonical}: merged ${newFromLegacy} new line(s); legacy backed up as ${path.basename(bak)}\x1b[0m`);
    migrated++;merged+=newFromLegacy;
  }catch(e){console.log(`  \x1b[31m❌ Failed to migrate ${p.legacy}: ${e.message}\x1b[0m`);}
}
console.log("");
if(dryRun)console.log("\x1b[33m─── dry-run complete — no files modified ───\x1b[0m");
else console.log(`\x1b[36m─── migrate-memory complete: ${migrated} migrated, ${skipped} skipped, ${merged} new line(s) merged ───\x1b[0m`);
'
}

# ─── Command: forge-home-cleanup (Issue #203) ──────────────────────────
# Moves ephemeral .forge/ files to .forge/archive/<YYYY-MM>/ and optionally
# prunes old archive slots. Mirrors Invoke-ForgeHomeCleanup in pforge.ps1.
#
# Usage:
#   pforge forge-home-cleanup [--dry-run] [--no-confirm] [--max-age-days=90]
cmd_forge_home_cleanup() {
    local script_path
    script_path="$(dirname "$0")/scripts/forge-home-cleanup.mjs"
    if [ ! -f "$script_path" ]; then
        printf "\033[31mERROR: forge-home-cleanup.mjs not found at %s\033[0m\n" "$script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
    exit $?
}

# ─── Command: local-recall ──────────────────────────────────────────────
# Manage and inspect the persisted TF-IDF index used by forge_local_search.
# Mirrors Invoke-LocalRecall in pforge.ps1.
#
# Usage:
#   pforge local-recall status [--path=<dir>]
#   pforge local-recall warm   [--path=<dir>]
#   pforge local-recall clear  [--path=<dir>]
cmd_local_recall() {
    local sub="${1:-status}"
    shift 2>/dev/null || true

    local path_arg=""
    for a in "$@"; do
        case "$a" in --path=*) path_arg="${a#--path=}";; esac
    done

    local mcp_dir
    mcp_dir="$(dirname "$0")/pforge-mcp"

    case "$sub" in
        status)
            local status_script
            status_script="$(mktemp /tmp/pforge-lr-XXXXXX.mjs)"
            cat > "$status_script" <<'EOJS'
import { getIndexStatus } from './local-recall.mjs';
const cwd = process.argv[2] || process.cwd();
const s = getIndexStatus(cwd);
const staleness = s.exists ? (s.stale === true ? 'stale' : s.stale === false ? 'fresh' : 'unknown') : 'n/a';
console.log('');
console.log('Local Recall Index Status');
console.log('=========================');
console.log('Index exists : ' + (s.exists ? 'yes' : 'no'));
if (s.exists) {
  console.log('Version      : ' + (s.version ?? 'unknown'));
  console.log('Built at     : ' + (s.builtAt ?? 'unknown'));
  console.log('Corpus size  : ' + (s.corpusSize ?? 0) + ' thoughts');
  console.log('Freshness    : ' + staleness);
  console.log('Cache file   : ' + s.cacheFile);
} else {
  console.log('');
  console.log('Run "pforge local-recall warm" to pre-build the index,');
  console.log('or run forge_local_search to build it on demand.');
}
console.log('');
EOJS
            (cd "$mcp_dir" && node "$status_script" "$path_arg")
            local rc=$?
            rm -f "$status_script"
            exit $rc
            ;;
        warm)
            local warm_script
            warm_script="$(mktemp /tmp/pforge-lr-warm-XXXXXX.mjs)"
            cat > "$warm_script" <<'EOJS'
import { searchLocalThoughts, getIndexStatus } from './local-recall.mjs';
const cwd = process.argv[2] || process.cwd();
console.log('');
console.log('Warming TF-IDF index cache...');
await searchLocalThoughts('_warm_', { cwd, limit: 1, noCache: false });
const s = getIndexStatus(cwd);
if (s.exists) {
  console.log('Index built. ' + (s.corpusSize ?? 0) + ' thought' + ((s.corpusSize ?? 0) === 1 ? '' : 's') + ' indexed.');
  console.log('Cache file: ' + s.cacheFile);
} else {
  console.log('No thoughts found in .forge/ — index not built (empty corpus).');
}
console.log('');
EOJS
            (cd "$mcp_dir" && node "$warm_script" "$path_arg")
            local rc=$?
            rm -f "$warm_script"
            exit $rc
            ;;
        clear)
            local clear_script
            clear_script="$(mktemp /tmp/pforge-lr-clear-XXXXXX.mjs)"
            cat > "$clear_script" <<'EOJS'
import { clearPersistedIndex } from './local-recall.mjs';
const cwd = process.argv[2] || process.cwd();
clearPersistedIndex(cwd);
console.log('');
console.log('TF-IDF index cache cleared.');
console.log('It will be rebuilt on the next forge_local_search call.');
console.log('');
EOJS
            (cd "$mcp_dir" && node "$clear_script" "$path_arg")
            local rc=$?
            rm -f "$clear_script"
            exit $rc
            ;;
        *)
            printf "\033[33mUsage: pforge local-recall <subcommand>\033[0m\n"
            printf "\n"
            printf "Subcommands:\n"
            printf "  status  Show TF-IDF index cache info (default)\n"
            printf "  warm    Pre-build the index for zero-cost first search\n"
            printf "  clear   Delete the cache to force a fresh rebuild\n"
            printf "\n"
            exit 1
            ;;
    esac
}

# ─── Command: embeddings ────────────────────────────────────────────────
# Manage and inspect the local semantic-search embedding backend.
# Mirrors Invoke-Embeddings in pforge.ps1.
#
# Usage:
#   pforge embeddings status [--path=<dir>]
#   pforge embeddings install
cmd_embeddings() {
    local sub="${1:-status}"
    shift 2>/dev/null || true

    case "$sub" in
        status)
            local path_arg=""
            for a in "$@"; do
                case "$a" in --path=*) path_arg="${a#--path=}";; esac
            done
            local mcp_dir
            mcp_dir="$(dirname "$0")/pforge-mcp"
            local status_script
            status_script="$(mktemp /tmp/pforge-emb-XXXXXX.mjs)"
            cat > "$status_script" <<'EOJS'
import { isNeuralEmbeddingAvailable, readLocalThoughts } from './local-recall.mjs';
import { readFileSync, existsSync } from 'node:fs';
import { resolve, join } from 'node:path';
const cwd = process.argv[2] || process.cwd();
const neural = await isNeuralEmbeddingAvailable();
let version = null;
if (neural) {
  try {
    const p = join(cwd, 'node_modules', '@xenova', 'transformers', 'package.json');
    if (existsSync(p)) version = JSON.parse(readFileSync(p,'utf-8')).version ?? null;
  } catch {}
}
const thoughts = readLocalThoughts(cwd);
let configured = 'auto';
try {
  const fj = JSON.parse(readFileSync(resolve(cwd,'.forge','forge.json'),'utf-8'));
  if (fj?.embeddingBackend) configured = fj.embeddingBackend;
} catch {}
const effective = configured === 'tfidf' ? 'tfidf'
  : configured === 'neural' ? (neural ? 'neural' : 'tfidf')
  : (neural ? 'neural' : 'tfidf');
console.log('');
console.log('Embedding Backend Status');
console.log('========================');
console.log('Active backend : ' + effective);
console.log('Neural avail.  : ' + (neural ? 'yes (v' + (version ?? 'unknown') + ')' : 'no'));
console.log('Model          : Xenova/all-MiniLM-L6-v2');
console.log('Corpus size    : ' + thoughts.length + ' thoughts in .forge/');
console.log('Configured     : ' + configured + ' (in .forge.json embeddingBackend)');
if (!neural) {
  console.log('');
  console.log('To enable neural embeddings:');
  console.log('  cd pforge-mcp && npm install --save-optional @xenova/transformers');
}
console.log('');
EOJS
            (cd "$mcp_dir" && node "$status_script" "$path_arg")
            local rc=$?
            rm -f "$status_script"
            exit $rc
            ;;
        install)
            printf "\033[36mInstalling @xenova/transformers as optional dependency...\033[0m\n"
            local mcp_dir
            mcp_dir="$(dirname "$0")/pforge-mcp"
            (cd "$mcp_dir" && npm install --save-optional @xenova/transformers)
            local rc=$?
            if [ $rc -ne 0 ]; then
                printf "\033[31mERROR: npm install failed (exit %d)\033[0m\n" "$rc" >&2
                exit $rc
            fi
            printf "\n\033[36mPre-downloading all-MiniLM-L6-v2 model...\033[0m\n"
            local warmup_script
            warmup_script="$(mktemp /tmp/pforge-emb-warm-XXXXXX.mjs)"
            cat > "$warmup_script" <<'EOJS'
import { pipeline } from '@xenova/transformers';
const embedder = await pipeline('feature-extraction', 'Xenova/all-MiniLM-L6-v2', { quantized: true });
const out = await embedder('test', { pooling: 'mean', normalize: true });
console.log('Model ready. Embedding dim: ' + out.data.length);
EOJS
            (cd "$mcp_dir" && node "$warmup_script")
            local rc2=$?
            rm -f "$warmup_script"
            if [ $rc2 -eq 0 ]; then
                printf "\033[32mNeural embeddings installed and ready.\033[0m\n"
                printf "Run 'pforge embeddings status' to verify.\n"
            else
                printf "\033[33mWARNING: Model warmup failed — embeddings may still work on first use.\033[0m\n"
            fi
            exit 0
            ;;
        *)
            printf "\033[33mUsage: pforge embeddings <subcommand>\033[0m\n"
            printf "\n"
            printf "Subcommands:\n"
            printf "  status   Show active embedding backend and corpus size\n"
            printf "  install  Install @xenova/transformers for neural embeddings\n"
            printf "\n"
            exit 1
            ;;
    esac
}
# Generic proxy for any MCP tool exposed by the running pforge-mcp server
# on :3100. Covers crucible-*, tempering-*, bug-*, generate-image,
# run-skill, skill-status, and every future tool without needing a
# bespoke CLI wrapper per tool. Mirrors Invoke-McpCall in pforge.ps1.
#
# Usage:
#   pforge mcp-call <tool_name> [--arg=value ...] [--json '{"key":"val"}']
cmd_mcp_call() {
    if [ $# -lt 1 ]; then
        printf "\033[31mERROR: Tool name required.\033[0m\n" >&2
        printf "\033[33m  Usage: pforge mcp-call <tool_name> [--arg=value ...] [--json '{...}']\033[0m\n" >&2
        printf "\033[33m  Example: pforge mcp-call forge_crucible_list\033[0m\n" >&2
        exit 1
    fi

    local tool_name="$1"
    shift

    # Normalize: accept either "forge_crucible_list" or "crucible-list".
    case "$tool_name" in
        forge_*) ;;
        *) tool_name="forge_${tool_name//-/_}" ;;
    esac

    # Assemble params. --key=value pairs, or --json '{...}' override.
    local json_payload=""
    local kv_pairs=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --json)
                json_payload="${2:-}"
                shift 2
                ;;
            --*=*)
                kv_pairs+=("$1")
                shift
                ;;
            *)
                shift
                ;;
        esac
    done

    local body
    if [ -n "$json_payload" ]; then
        body="$json_payload"
    else
        body=$(PAIRS="${kv_pairs[*]-}" node -e '
          const pairs=(process.env.PAIRS||"").split(" ").filter(Boolean);
          const obj={};
          for(const p of pairs){const m=p.match(/^--([^=]+)=(.*)$/);if(m)obj[m[1]]=m[2];}
          process.stdout.write(JSON.stringify(obj));
        ' 2>/dev/null || echo "{}")
    fi

    local url="http://localhost:3100/api/tool/${tool_name}"
    local response http_code
    if ! command -v curl >/dev/null 2>&1; then
        printf "\033[31mERROR: curl not found — required for mcp-call.\033[0m\n" >&2
        exit 1
    fi
    response=$(curl -s -o /tmp/pforge-mcp-call.$$ -w "%{http_code}" \
        -X POST "$url" \
        -H "Content-Type: application/json" \
        -d "$body" \
        --max-time 30 2>/dev/null || echo "000")
    http_code="$response"
    local body_out=""
    [ -f /tmp/pforge-mcp-call.$$ ] && body_out=$(cat /tmp/pforge-mcp-call.$$) && rm -f /tmp/pforge-mcp-call.$$

    case "$http_code" in
        200)
            echo "$body_out"
            ;;
        404)
            printf "\033[31mERROR: Unknown tool '%s'. The MCP server returned 404.\033[0m\n" "$tool_name" >&2
            printf "\033[33m  Tip: run 'pforge mcp-call forge_capabilities' to list available tools.\033[0m\n" >&2
            exit 1
            ;;
        000)
            printf "\033[31mERROR: Plan Forge MCP server not running on localhost:3100.\033[0m\n" >&2
            printf "\033[33m  Start it via VS Code (.vscode/mcp.json) or 'cd pforge-mcp && npm start'.\033[0m\n" >&2
            exit 1
            ;;
        *)
            printf "\033[31mERROR: HTTP %s\033[0m\n" "$http_code" >&2
            [ -n "$body_out" ] && echo "$body_out" >&2
            exit 1
            ;;
    esac
}

# ─── Command: testbed-happypath ────────────────────────────────────────
cmd_testbed_happypath() {
    echo ""
    echo "╔══════════════════════════════════════════════════════════════╗"
    echo "║       Plan Forge — Testbed Happy-Path Runner                 ║"
    echo "╚══════════════════════════════════════════════════════════════╝"
    echo ""

    local node_args=("$REPO_ROOT/pforge-mcp/testbed/cli-happypath.mjs" "--project-dir" "$REPO_ROOT")

    for arg in "$@"; do
        case "$arg" in
            --dry-run) node_args+=("--dry-run") ;;
            --testbed-path=*) node_args+=("--testbed-path" "${arg#--testbed-path=}") ;;
            *) node_args+=("$arg") ;;
        esac
    done

    echo "Running happy-path scenarios..."
    if node "${node_args[@]}"; then
        echo "All happy-path scenarios passed."
    else
        echo "Some scenarios failed." >&2
        exit 1
    fi
}

# ─── pforge config (v2.56.0) ──────────────────────────────────────────
# Minimal CLI for reading/writing `.forge.json` enum keys.
# Supported keys: update-source (jsonKey: updateSource; values: auto|github-tags|local-sibling)
cmd_config() {
    local action="${1:-}"
    local key="${2:-}"
    local value="${3:-}"
    local config_path="$REPO_ROOT/.forge.json"

    if [ -z "$action" ] || [ "$action" = "help" ] || [ "$action" = "--help" ]; then
        echo ""
        echo "pforge config"
        echo "─────────────────────────────────────────────"
        echo "  pforge config get <key>          Read a value from .forge.json"
        echo "  pforge config set <key> <value>  Write a value to .forge.json"
        echo "  pforge config list               Show all settable keys"
        echo ""
        echo "Settable keys:"
        echo "  update-source"
        echo "    Where pforge update pulls template bytes from."
        echo "    Values: auto, github-tags, local-sibling  (default: auto)"
        return 0
    fi

    # Map CLI key → JSON key + allowed values
    local json_key="" allowed="" default_value=""
    case "$key" in
        update-source) json_key="updateSource"; allowed="auto github-tags local-sibling"; default_value="auto" ;;
        "")            : ;;
        *)
            if [ "$action" != "list" ]; then
                echo "ERROR: unknown config key '$key'" >&2
                echo "  Run 'pforge config' to see available keys." >&2
                exit 1
            fi
            ;;
    esac

    case "$action" in
        list)
            local cur_val=""
            if [ -f "$config_path" ]; then
                cur_val="$(json_get "$config_path" updateSource)"
            fi
            if [ -z "$cur_val" ]; then cur_val="(unset → auto)"; fi
            printf "  %-18s  %s\n" "update-source" "$cur_val"
            ;;
        get)
            if [ -z "$json_key" ]; then
                echo "ERROR: missing key — usage: pforge config get <key>" >&2; exit 1
            fi
            local val=""
            if [ -f "$config_path" ]; then
                val="$(json_get "$config_path" "$json_key")"
            fi
            if [ -z "$val" ]; then val="$default_value"; fi
            echo "$val"
            ;;
        set)
            if [ -z "$json_key" ]; then
                echo "ERROR: missing key — usage: pforge config set <key> <value>" >&2; exit 1
            fi
            if [ -z "$value" ]; then
                echo "ERROR: missing value — usage: pforge config set $key <value>" >&2
                echo "  Allowed: $allowed" >&2
                exit 1
            fi
            local ok=false
            for a in $allowed; do [ "$a" = "$value" ] && ok=true; done
            if ! $ok; then
                echo "ERROR: '$value' is not a valid value for '$key'" >&2
                echo "  Allowed: $allowed" >&2
                exit 1
            fi
            # Merge into existing JSON atomically
            local tmp="$config_path.tmp"
            node -e 'const fs = require("fs");
const [file, tmp, key, value] = process.argv.slice(1);
let data = {};
if (fs.existsSync(file)) {
  try { data = JSON.parse(fs.readFileSync(file, "utf8")); }
  catch (e) { console.error(`ERROR: .forge.json is malformed: ${e.message}`); process.exit(1); }
}
data[key] = value;
fs.writeFileSync(tmp, JSON.stringify(data, null, 2) + "\n");' "$config_path" "$tmp" "$json_key" "$value" || exit 1
            mv "$tmp" "$config_path"
            echo "  ✅ $json_key = $value"
            ;;
        *)
            echo "ERROR: unknown action '$action' — expected get|set|list" >&2; exit 1
            ;;
    esac
}

# ─── Command: skills (Phase-26 Slice 8) ───────────────────────────────
cmd_skills() {
    local sub="${1:-}"; shift 2>/dev/null || true
    local memory_module="$REPO_ROOT/pforge-mcp/memory.mjs"

    if [ -z "$sub" ] || [ "$sub" = "help" ] || [ "$sub" = "--help" ]; then
        echo ""
        echo "pforge skills — auto-skill promotion (Phase-26 Slice 8)"
        echo "─────────────────────────────────────────────"
        echo "  pforge skills pending [--threshold N] [--json]"
        echo "  pforge skills accept <sha256Prefix>"
        echo "  pforge skills reject <sha256Prefix> [--reason <text>]"
        echo "  pforge skills defer  <sha256Prefix>"
        echo "  pforge skills promote --auto-promote [--threshold N]"
        return 0
    fi

    if [ ! -f "$memory_module" ]; then
        echo "ERROR: pforge-mcp/memory.mjs not found at $memory_module" >&2
        exit 1
    fi
    local module_url="file://$memory_module"

    case "$sub" in
        pending)
            local threshold_arg="undefined"
            local as_json=0
            while [ $# -gt 0 ]; do
                case "$1" in
                    --threshold) threshold_arg="$2"; shift 2 ;;
                    --json)      as_json=1; shift ;;
                    *)           shift ;;
                esac
            done
            local output
            output=$(MODULE_URL="$module_url" THRESHOLD="$threshold_arg" node -e '
                import(process.env.MODULE_URL).then(m => {
                  const t = process.env.THRESHOLD === "undefined" ? undefined : Number(process.env.THRESHOLD);
                  const skills = m.listPendingAutoSkills({ cwd: process.cwd(), threshold: t });
                  process.stdout.write(JSON.stringify(skills, null, 2));
                }).catch(e => { console.error(e.message); process.exit(1); });
            ') || exit $?
            if [ "$as_json" = "1" ]; then
                echo "$output"
            else
                local count
                count=$(echo "$output" | node -e 'let d=""; process.stdin.on("data",c=>d+=c).on("end",()=>{try{const a=JSON.parse(d);process.stdout.write(String(a.length));}catch{process.stdout.write("0");}});')
                if [ "$count" = "0" ]; then
                    echo "No auto-skills pending promotion."
                    return 0
                fi
                echo ""
                echo "Pending auto-skills ($count)"
                echo "$output" | node -e 'let d=""; process.stdin.on("data",c=>d+=c).on("end",()=>{const a=JSON.parse(d);for(const s of a){console.log(`  ${s.sha256Prefix}  reused ${s.reuseCount}×  ${s.summary}`);}});'
                echo ""
                echo "Use 'pforge skills accept <prefix>' to promote, or 'pforge skills promote --auto-promote' to accept all."
            fi
            ;;
        accept)
            local prefix="${1:-}"
            if [ -z "$prefix" ]; then
                echo "ERROR: sha256Prefix required — usage: pforge skills accept <prefix>" >&2; exit 1
            fi
            local output
            output=$(MODULE_URL="$module_url" PREFIX="$prefix" node -e '
                import(process.env.MODULE_URL).then(m => {
                  const r = m.acceptAutoSkill({ cwd: process.cwd(), sha256Prefix: process.env.PREFIX });
                  process.stdout.write(JSON.stringify(r));
                  if (!r.ok) process.exit(2);
                }).catch(e => { console.error(e.message); process.exit(1); });
            ')
            local rc=$?
            if [ $rc -eq 0 ]; then
                echo "✅ Promoted: $(echo "$output" | node -e 'let d=""; process.stdin.on("data",c=>d+=c).on("end",()=>{process.stdout.write(JSON.parse(d).promotedPath||"");});')"
            else
                echo "ERROR: $output" >&2; exit $rc
            fi
            ;;
        reject)
            local prefix="${1:-}"; shift 2>/dev/null || true
            if [ -z "$prefix" ]; then
                echo "ERROR: sha256Prefix required — usage: pforge skills reject <prefix>" >&2; exit 1
            fi
            local reason=""
            while [ $# -gt 0 ]; do
                case "$1" in
                    --reason) reason="$2"; shift 2 ;;
                    *)        shift ;;
                esac
            done
            local output
            output=$(MODULE_URL="$module_url" PREFIX="$prefix" REASON="$reason" node -e '
                import(process.env.MODULE_URL).then(m => {
                  const r = m.rejectAutoSkill({ cwd: process.cwd(), sha256Prefix: process.env.PREFIX, reason: process.env.REASON || "" });
                  process.stdout.write(JSON.stringify(r));
                  if (!r.ok) process.exit(2);
                }).catch(e => { console.error(e.message); process.exit(1); });
            ')
            local rc=$?
            if [ $rc -eq 0 ]; then
                echo "✅ Rejected: $(echo "$output" | node -e 'let d=""; process.stdin.on("data",c=>d+=c).on("end",()=>{process.stdout.write(JSON.parse(d).rejectedPath||"");});')"
            else
                echo "ERROR: $output" >&2; exit $rc
            fi
            ;;
        defer)
            local prefix="${1:-}"
            if [ -z "$prefix" ]; then
                echo "ERROR: sha256Prefix required — usage: pforge skills defer <prefix>" >&2; exit 1
            fi
            local output
            output=$(MODULE_URL="$module_url" PREFIX="$prefix" node -e '
                import(process.env.MODULE_URL).then(m => {
                  const r = m.deferAutoSkill({ cwd: process.cwd(), sha256Prefix: process.env.PREFIX });
                  process.stdout.write(JSON.stringify(r));
                  if (!r.ok) process.exit(2);
                }).catch(e => { console.error(e.message); process.exit(1); });
            ')
            local rc=$?
            if [ $rc -eq 0 ]; then
                echo "⏳ Deferred until: $(echo "$output" | node -e 'let d=""; process.stdin.on("data",c=>d+=c).on("end",()=>{process.stdout.write(JSON.parse(d).deferredUntil||"");});')"
            else
                echo "ERROR: $output" >&2; exit $rc
            fi
            ;;
        promote)
            local auto_promote=0
            local threshold_arg="undefined"
            while [ $# -gt 0 ]; do
                case "$1" in
                    --auto-promote) auto_promote=1; shift ;;
                    --threshold)    threshold_arg="$2"; shift 2 ;;
                    *)              shift ;;
                esac
            done
            if [ $auto_promote -ne 1 ]; then
                echo "ERROR: --auto-promote flag required for non-interactive bulk promotion." >&2
                echo "  Use 'pforge skills pending' to review candidates first." >&2
                exit 1
            fi
            local output
            output=$(MODULE_URL="$module_url" THRESHOLD="$threshold_arg" node -e '
                import(process.env.MODULE_URL).then(m => {
                  const t = process.env.THRESHOLD === "undefined" ? undefined : Number(process.env.THRESHOLD);
                  const pending = m.listPendingAutoSkills({ cwd: process.cwd(), threshold: t });
                  const results = [];
                  for (const s of pending) {
                    results.push(m.acceptAutoSkill({ cwd: process.cwd(), sha256Prefix: s.sha256Prefix }));
                  }
                  process.stdout.write(JSON.stringify({ count: pending.length, results }, null, 2));
                }).catch(e => { console.error(e.message); process.exit(1); });
            ') || exit $?
            local count
            count=$(echo "$output" | node -e 'let d=""; process.stdin.on("data",c=>d+=c).on("end",()=>{process.stdout.write(String(JSON.parse(d).count||0));});')
            echo "✅ Auto-promoted $count skill(s)."
            ;;
        *)
            echo "ERROR: unknown skills subcommand '$sub'" >&2
            echo "  Run 'pforge skills' for usage." >&2
            exit 1
            ;;
    esac
}

# ─── Command Router ────────────────────────────────────────────────────
cmd_forge_master() {
    local sub="${1:-}"
    local lifecycle_path="$REPO_ROOT/pforge-master/src/lifecycle.mjs"
    if [[ ! -f "$lifecycle_path" ]]; then
        echo "ERROR: pforge-master not found at $lifecycle_path" >&2
        exit 1
    fi
    case "$sub" in
        status) node "$lifecycle_path" status ;;
        logs)   node "$lifecycle_path" logs ;;
        observe)
            local observe_sub="${2:-}"
            local observer_path="$REPO_ROOT/pforge-master/src/observer-loop.mjs"
            if [[ ! -f "$observer_path" ]]; then
                echo "ERROR: observer-loop.mjs not found at $observer_path" >&2
                exit 1
            fi
            case "$observe_sub" in
                start)  node "$observer_path" start ;;
                stop)   node "$observer_path" stop ;;
                status) node "$observer_path" status ;;
                *)
                    echo "Usage: pforge forge-master observe <start|stop|status>" >&2
                    exit 1
                    ;;
            esac
            ;;
        *)
            echo "Usage: pforge forge-master <status|logs|observe>" >&2
            exit 1
            ;;
    esac
}

# ─── Command: fm-session ───────────────────────────────────────────
cmd_fm_session() {
    local sub="${1:-}"
    local fm_dir="$REPO_ROOT/.forge/fm-sessions"
    case "$sub" in
        list)
            if [[ ! -d "$fm_dir" ]]; then
                echo "No fm-sessions directory found at $fm_dir"
                exit 0
            fi
            local found=0
            for f in "$fm_dir"/*.jsonl; do
                [[ "$f" == *.archive.jsonl ]] && continue
                [[ -f "$f" ]] || continue
                local id
                id="$(basename "$f" .jsonl)"
                local turns
                turns="$(wc -l < "$f" | tr -d ' ')"
                printf "  %-40s %4s turn(s)\n" "$id" "$turns"
                found=1
            done
            [[ "$found" -eq 0 ]] && echo "No active sessions found."
            ;;
        purge)
            local target="${2:-}"
            if [[ "$target" == "--all" ]]; then
                if [[ -d "$fm_dir" ]]; then
                    rm -rf "$fm_dir"
                    echo "All fm-sessions purged."
                else
                    echo "No fm-sessions directory to purge."
                fi
            elif [[ -n "$target" ]]; then
                local safe
                safe="$(echo "$target" | tr -cd 'A-Za-z0-9._-')"
                if [[ "$safe" != "$target" ]]; then
                    echo "ERROR: invalid session id '$target'" >&2; exit 1
                fi
                local removed=0
                [[ -f "$fm_dir/$safe.jsonl" ]] && { rm -f "$fm_dir/$safe.jsonl"; ((removed++)); }
                [[ -f "$fm_dir/$safe.archive.jsonl" ]] && { rm -f "$fm_dir/$safe.archive.jsonl"; ((removed++)); }
                if [[ "$removed" -gt 0 ]]; then
                    echo "Purged session '$safe'."
                else
                    echo "Session '$safe' not found."
                fi
            else
                echo "Usage: pforge fm-session purge <id> | purge --all" >&2; exit 1
            fi
            ;;
        *)
            echo "Usage: pforge fm-session <list | purge <id> | purge --all>" >&2; exit 1
            ;;
    esac
}

# ─── Command: fm-recall ────────────────────────────────────────────
cmd_fm_recall() {
    local script_path="$REPO_ROOT/scripts/fm-recall.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: fm-recall script not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

# ─── Command: timeline ───────────────────────────────────────────────
cmd_timeline() {
    local script_path="$REPO_ROOT/scripts/timeline.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: timeline script not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

# ─── Command: patterns ───────────────────────────────────────────
cmd_patterns() {
    local script_path="$REPO_ROOT/scripts/patterns.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: patterns script not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

# ─── Command: lattice ────────────────────────────────────────────
cmd_lattice() {
    local sub="${1:-}"
    local port=3100

    _lattice_mcp_tool() {
        local tool_name="$1"
        local body="${2:-{}}"
        local response
        response=$(curl -sf -X POST "http://localhost:$port/api/tool/$tool_name" \
            -H "Content-Type: application/json" \
            -d "$body" 2>/dev/null) || {
            echo "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" >&2
            exit 1
        }
        echo "$response"
    }

    case "$sub" in
        index)
            local since=""
            shift
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --since) since="$2"; shift 2 ;;
                    *) shift ;;
                esac
            done
            local body="{}"
            [[ -n "$since" ]] && body="{\"since\":\"$since\"}"
            local result; result=$(_lattice_mcp_tool "forge_lattice_index" "$body")
            echo ""
            echo "🕸 Lattice Index"
            echo "   Files indexed: $(echo "$result" | node -e "process.stdin.resume();let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{try{const r=JSON.parse(d);console.log(r.filesIndexed??0)}catch{console.log(0)}})")"
            echo "$result" | node -e "process.stdin.resume();let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{try{const r=JSON.parse(d);console.log('   Chunks:       ',r.chunks??0,'\n   Edges:        ',r.edges??0,'\n   Anvil hits:   ',r.anvilHits??0,'\n   Anvil misses: ',r.anvilMisses??0)}catch{}})"
            echo ""
            ;;
        stat)
            local result; result=$(_lattice_mcp_tool "forge_lattice_stat" "{}")
            echo "$result" | node -e "
process.stdin.resume();let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{
try{const r=JSON.parse(d);
console.log('\n🕸 Lattice Stat');
console.log('   Chunks:        ',r.chunks??0);
console.log('   Edges:         ',r.edges??0);
console.log('   Index bytes:   ',r.indexBytes??0);
console.log('   Anvil hit rate:',r.anvilHitRate??0);
console.log('   Last indexed:  ',r.lastIndexedAt??'never');
console.log('   Chunker:       ',(r.chunkerImpl??'?')+' v'+(r.chunkerVersion??'?'));
if(r.languages){console.log('   Languages:');Object.entries(r.languages).forEach(([k,v])=>console.log('    ',k,v))}
console.log('')}catch(e){console.error('parse error',e.message)}
})"
            ;;
        query)
            local query="" language="" kind="" limit=""
            shift
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --query)    query="$2";    shift 2 ;;
                    --language) language="$2"; shift 2 ;;
                    --kind)     kind="$2";     shift 2 ;;
                    --limit)    limit="$2";    shift 2 ;;
                    *) shift ;;
                esac
            done
            local body="{\"query\":\"$query\""
            [[ -n "$language" ]] && body+=",\"language\":\"$language\""
            [[ -n "$kind" ]]     && body+=",\"kind\":\"$kind\""
            [[ -n "$limit" ]]    && body+=",\"limit\":$limit"
            body+="}"
            local result; result=$(_lattice_mcp_tool "forge_lattice_query" "$body")
            echo "$result" | node -e "
process.stdin.resume();let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{
try{const r=JSON.parse(d);
console.log(r.message??'');
(r.chunks??[]).forEach(c=>console.log('  ['+c.id+']',c.name.padEnd(30),c.filePath,'('+c.kind+')'));
}catch(e){console.error(d)}
})"
            ;;
        callers)
            local name="${2:-}"
            local limit=""
            shift 2 || shift
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --limit) limit="$2"; shift 2 ;;
                    *) shift ;;
                esac
            done
            if [[ -z "$name" ]]; then
                echo "Usage: pforge lattice callers <symbol-name> [--limit <n>]" >&2
                exit 1
            fi
            local body="{\"name\":\"$name\""
            [[ -n "$limit" ]] && body+=",\"limit\":$limit"
            body+="}"
            local result; result=$(_lattice_mcp_tool "forge_lattice_callers" "$body")
            echo "$result" | node -e "
process.stdin.resume();let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{
try{const r=JSON.parse(d);
console.log(r.message??'');
(r.chunks??[]).forEach(c=>console.log('  ['+c.id+']',c.name.padEnd(30),c.filePath));
}catch(e){console.error(d)}
})"
            ;;
        blast)
            local name="" chunk_id="" direction="both" depth="" limit=""
            shift
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --id)        chunk_id="$2";   shift 2 ;;
                    --direction) direction="$2";  shift 2 ;;
                    --depth)     depth="$2";      shift 2 ;;
                    --limit)     limit="$2";      shift 2 ;;
                    --*)         shift ;;
                    *)           name="$1";       shift ;;
                esac
            done
            local body="{\"direction\":\"$direction\""
            [[ -n "$chunk_id" ]] && body+=",\"chunkId\":\"$chunk_id\""
            [[ -n "$name" ]]     && body+=",\"name\":\"$name\""
            [[ -n "$depth" ]]    && body+=",\"depth\":$depth"
            [[ -n "$limit" ]]    && body+=",\"limit\":$limit"
            body+="}"
            local result; result=$(_lattice_mcp_tool "forge_lattice_blast" "$body")
            echo "$result" | node -e "
process.stdin.resume();let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{
try{const r=JSON.parse(d);
console.log(r.message??'');
(r.nodes??[]).forEach(n=>console.log('  [d='+n.distance+']','['+n.id+']',n.name.padEnd(30),n.filePath));
if((r.unresolvedNames??[]).length)console.log('  Unresolved:',r.unresolvedNames.join(', '));
}catch(e){console.error(d)}
})"
            ;;
        *)
            echo "Usage: pforge lattice <index|stat|query|callers|blast>"
            echo ""
            echo "Subcommands:"
            echo "  index [--since <sha>]           Build or update the code-graph index"
            echo "  stat                            Show index statistics"
            echo "  query [--query <q>] [--language <l>] [--kind <k>] [--limit <n>]"
            echo "  callers <name> [--limit <n>]    Find callers of a symbol"
            echo "  blast [<name>|--id <id>] [--direction callees|callers|both] [--depth <n>]"
            exit 1
            ;;
    esac
}

# ─── Command: anvil ──────────────────────────────────────────────
cmd_anvil() {
    local sub="${1:-}"
    local port=3100

    _anvil_mcp_tool() {
        local tool_name="$1"
        local body="${2:-{}}"
        local response
        response=$(curl -sf -X POST "http://localhost:${port}/api/tool/${tool_name}" \
            -H "Content-Type: application/json" \
            -d "$body") || {
            echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
            exit 1
        }
        echo "$response"
    }

    case "$sub" in
        stat)
            _anvil_mcp_tool "forge_anvil_stat" '{}' | node -e "
              const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
              console.log('');
              console.log('\u{1F527} Anvil Cache Stat');
              console.log('   Entries:     ' + d.entries);
              console.log('   Total bytes: ' + d.totalBytes);
              if (d.perTool && Object.keys(d.perTool).length > 0) {
                console.log('   Per-tool:');
                for (const [k,v] of Object.entries(d.perTool)) {
                  console.log('     ' + k.padEnd(30) + ' hits=' + String(v.hits).padStart(4) + '  misses=' + String(v.misses).padStart(4) + '  cached=' + String(v.count).padStart(4));
                }
              }
              console.log('');
            "
            ;;
        clear)
            local tool_filter=""
            local older_than_ms=""
            shift
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --tool)        tool_filter="$2";  shift 2 ;;
                    --olderThanMs) older_than_ms="$2"; shift 2 ;;
                    *) shift ;;
                esac
            done
            local body="{}"
            if [[ -n "$tool_filter" && -n "$older_than_ms" ]]; then
                body="{\"tool\":\"$tool_filter\",\"olderThanMs\":$older_than_ms}"
            elif [[ -n "$tool_filter" ]]; then
                body="{\"tool\":\"$tool_filter\"}"
            elif [[ -n "$older_than_ms" ]]; then
                body="{\"olderThanMs\":$older_than_ms}"
            fi
            _anvil_mcp_tool "forge_anvil_clear" "$body" | node -e "
              const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
              console.log('Deleted ' + d.deleted + ' cache entry(ies).');
            "
            ;;
        rebuild)
            local since=""
            shift
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --since) since="$2"; shift 2 ;;
                    *) shift ;;
                esac
            done
            if [[ -z "$since" ]]; then
                echo "Usage: pforge anvil rebuild --since <git-sha>" >&2
                exit 1
            fi
            _anvil_mcp_tool "forge_anvil_rebuild" "{\"since\":\"$since\"}" | node -e "
              const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
              console.log('Invalidated ' + d.invalidated + ' cache entry(ies).');
              if (d.changedFiles && d.changedFiles.length > 0) {
                console.log('Changed files:');
                d.changedFiles.forEach(f => console.log('  - ' + f));
              }
            "
            ;;
        dlq)
            local dlq_sub="${2:-}"
            case "$dlq_sub" in
                list)
                    local limit=""
                    shift 2
                    while [[ $# -gt 0 ]]; do
                        case "$1" in
                            --limit) limit="$2"; shift 2 ;;
                            *) shift ;;
                        esac
                    done
                    local body="{}"
                    [[ -n "$limit" ]] && body="{\"limit\":$limit}"
                    _anvil_mcp_tool "forge_anvil_dlq_list" "$body" | node -e "
                      const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
                      console.log('DLQ total: ' + d.total);
                      if (d.items && d.items.length > 0) {
                        d.items.forEach(r => console.log('  [' + r.id + '] ' + r.toolName + ' @ ' + r.failedAt));
                      } else {
                        console.log('  (no entries)');
                      }
                    "
                    ;;
                drain)
                    local id_filter=""
                    local tool_filter2=""
                    shift 2
                    while [[ $# -gt 0 ]]; do
                        case "$1" in
                            --id)   id_filter="$2";   shift 2 ;;
                            --tool) tool_filter2="$2"; shift 2 ;;
                            *) shift ;;
                        esac
                    done
                    local body="{}"
                    if [[ -n "$id_filter" && -n "$tool_filter2" ]]; then
                        body="{\"id\":\"$id_filter\",\"tool\":\"$tool_filter2\"}"
                    elif [[ -n "$id_filter" ]]; then
                        body="{\"id\":\"$id_filter\"}"
                    elif [[ -n "$tool_filter2" ]]; then
                        body="{\"tool\":\"$tool_filter2\"}"
                    fi
                    _anvil_mcp_tool "forge_anvil_dlq_drain" "$body" | node -e "
                      const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
                      console.log('Drained ' + d.drained + ' DLQ record(s).');
                    "
                    ;;
                *)
                    echo "Usage: pforge anvil dlq <list|drain>" >&2
                    exit 1
                    ;;
            esac
            ;;
        *)
            echo "Usage: pforge anvil <stat|clear|rebuild|dlq>"
            echo ""
            echo "Subcommands:"
            echo "  stat                              Show cache statistics"
            echo "  clear [--tool <n>] [--olderThanMs <ms>]  Delete cache entries"
            echo "  rebuild --since <sha>             Invalidate stale entries"
            echo "  dlq list [--limit <n>]            List DLQ records"
            echo "  dlq drain [--id <id>] [--tool <n>]  Drain DLQ records"
            exit 1
            ;;
    esac
}

# ─── Command: hallmark ───────────────────────────────────────────
cmd_hallmark() {
    local sub="${1:-}"
    local id="${2:-}"
    local port=3100

    _hallmark_mcp_tool() {
        local tool_name="$1"
        local body="${2:-{}}"
        local response
        response=$(curl -sf -X POST "http://localhost:${port}/api/tool/${tool_name}" \
            -H "Content-Type: application/json" \
            -d "$body") || {
            echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
            exit 1
        }
        echo "$response"
    }

    case "$sub" in
        show)
            local body="{}"
            [[ -n "$id" ]] && body="{\"id\":\"$id\"}"
            _hallmark_mcp_tool "forge_hallmark_show" "$body" | node -e "
              const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
              if (d.error) { console.error('ERROR: ' + d.message); process.exit(1); }
              console.log(JSON.stringify(d, null, 2));
            "
            ;;
        verify)
            if [[ -z "$id" ]]; then
                echo "Usage: pforge hallmark verify <id>" >&2
                exit 1
            fi
            _hallmark_mcp_tool "forge_hallmark_verify" "{\"id\":\"$id\"}" | node -e "
              const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
              if (!d.ok) { console.error('ERROR: ' + d.message); process.exit(1); }
              const color = d.drift ? '\x1b[33m' : '\x1b[32m';
              console.log(color + '[' + d.id + '] ' + d.message + '\x1b[0m');
              if (d.driftDetail) {
                console.log('  Stored:  ' + d.driftDetail.storedHash);
                console.log('  Current: ' + d.driftDetail.currentHash);
              }
            "
            ;;
        *)
            echo "Usage: pforge hallmark <show|verify> [id]"
            echo ""
            echo "Subcommands:"
            echo "  show [<id>]    Show a hallmark (omit id to list all)"
            echo "  verify <id>    Verify a hallmark and report drift"
            exit 1
            ;;
    esac
}

# ─── Command: graph ────────────────────────────────────────────────
cmd_graph() {
    local script_path="$REPO_ROOT/scripts/graph.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: graph script not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

# ─── Command: digest ───────────────────────────────────────────────
cmd_digest() {
    local script_path="$REPO_ROOT/scripts/digest.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: digest script not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

# ─── Command: hammer-fm ────────────────────────────────────────────
cmd_hammer_fm() {
    local script_path="$REPO_ROOT/scripts/hammer-fm.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: hammer-fm harness not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

# ─── Command: plan-from-sarif ─────────────────────────────────────
cmd_plan_from_sarif() {
    local script_path="$REPO_ROOT/pforge-mcp/sarif-to-plan.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: sarif-to-plan script not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

# ─── Command: audit export (Phase-OTEL-AUDIT-EXPORT Slice 10) ─────
cmd_audit_export() {
    local since=""
    local until=""
    local types=()
    local run_id=""
    local format="json"

    while [ $# -gt 0 ]; do
        case "$1" in
            --help|-h)
                cat <<'EOF'
Usage: pforge audit export [options]

Export audit events from .forge/runs/ as JSONL or CSV.
Reads events.log files written by the orchestrator — streaming,
never loads all events into memory.

Options:
  --since <ISO>     Only events on or after this timestamp (inclusive).
  --until <ISO>     Only events on or before this timestamp (inclusive).
  --type <name>     Filter by event type (repeatable, e.g. --type slice-start --type gate-pass).
  --run <id>        Scope to a single run directory ID.
  --format <fmt>    Output format: json (default, JSONL) or csv.
  --help, -h        Show this help and exit.

Examples:
  pforge audit export                                  # All events as JSONL
  pforge audit export --since 2026-05-01               # Events from May onwards
  pforge audit export --format csv > audit.csv         # CSV to file
  pforge audit export --type gate-pass --type gate-fail
  pforge audit export --run 20260507T120000Z           # Single run

See docs/CLI-GUIDE.md for the full audit export reference.
EOF
                return 0
                ;;
            --since=*) since="${1#--since=}"; shift ;;
            --since)   since="$2"; shift 2 ;;
            --until=*) until="${1#--until=}"; shift ;;
            --until)   until="$2"; shift 2 ;;
            --type=*)  types+=("${1#--type=}"); shift ;;
            --type)    types+=("$2"); shift 2 ;;
            --run=*)   run_id="${1#--run=}"; shift ;;
            --run)     run_id="$2"; shift 2 ;;
            --format=*) format="${1#--format=}"; shift ;;
            --format)  format="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    if [ "$format" != "json" ] && [ "$format" != "csv" ]; then
        echo "ERROR: --format must be 'json' or 'csv', got '$format'" >&2
        exit 1
    fi

    # Build JS type array
    local type_array_js="[]"
    if [ ${#types[@]} -gt 0 ]; then
        local escaped=""
        for t in "${types[@]}"; do
            [ -n "$escaped" ] && escaped="$escaped,"
            escaped="$escaped\"$t\""
        done
        type_array_js="[$escaped]"
    fi

    local since_js="undefined"
    [ -n "$since" ] && since_js="\"$since\""
    local until_js="undefined"
    [ -n "$until" ] && until_js="\"$until\""
    local run_js="undefined"
    [ -n "$run_id" ] && run_js="\"$run_id\""

    node --input-type=module -e "
import { exportAudit } from './pforge-mcp/audit-export.mjs';
for await (const line of exportAudit({
  cwd: process.cwd(),
  since: $since_js,
  until: $until_js,
  type: $type_array_js,
  run: $run_js,
  format: \"$format\"
})) { console.log(line); }
"
}

# ─── Command: audit-loop (Phase-39 Slice 7) ───────────────────────
cmd_audit_loop() {
    local auto_mode=false
    local max_rounds=""
    local dry_run=false
    local env_name="dev"

    while [ $# -gt 0 ]; do
        case "$1" in
            --help|-h)
                cat <<'EOF'
Usage: pforge audit-loop [options]

Run the tempering audit drain loop — discover bugs by re-probing until
findings converge to zero or the max-rounds cap fires.

Options:
  --auto            Respect audit.mode in .forge.json; exit early when no
                    auto-activation signals trip. Default: always run.
  --max=N           Cap the drain at N rounds (default: 5).
  --dry-run         Print the plan; write no artifacts and run no drain.
  --env=NAME        Target environment (dev|staging). 'production' is forbidden.
  --help, -h        Show this help and exit.

Examples:
  pforge audit-loop                          # Run drain now (manual trigger)
  pforge audit-loop --auto                   # Only run if signals trip
  pforge audit-loop --dry-run                # Preview without side effects
  pforge audit-loop --max=3 --env=staging    # Cap rounds, target staging

See docs/CLI-GUIDE.md for the full audit-loop reference.
EOF
                return 0
                ;;
            --auto)     auto_mode=true; shift ;;
            --dry-run)  dry_run=true; shift ;;
            --max=*)    max_rounds="${1#--max=}"; shift ;;
            --max)      max_rounds="$2"; shift 2 ;;
            --env=*)    env_name="${1#--env=}"; shift ;;
            --env)      env_name="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    if [ "$env_name" = "production" ]; then
        echo "ERROR: Audit loop is forbidden in production (forbidProduction: true)." >&2
        exit 1
    fi

    print_manual_steps "audit-loop" \
        "Load audit activation config from .forge.json" \
        "Evaluate auto-activation thresholds (if --auto)" \
        "Run tempering drain loop (up to maxRounds rounds)" \
        "Triage each finding into bug / spec / classifier lanes" \
        "Write drain curve to .forge/tempering/drain-history.jsonl"

    local port=3100

    if [ "$auto_mode" = "true" ]; then
        local config
        config=$(curl -sf "http://localhost:${port}/api/audit/config") || {
            echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
            exit 1
        }
        local mode
        mode=$(echo "$config" | node -e "const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));console.log(d.mode||'off')")
        echo ""
        echo -e "\xF0\x9F\x94\x8D Audit Loop (mode: $mode)"
        if [ "$mode" = "off" ]; then
            echo "   Audit loop is disabled (mode: off). Set audit.mode in .forge.json to 'auto' or 'always'."
            return 0
        fi
    fi

    local payload="{\"env\":\"${env_name}\",\"dryRun\":${dry_run}}"
    if [ -n "$max_rounds" ]; then
        payload="{\"env\":\"${env_name}\",\"dryRun\":${dry_run},\"maxRounds\":${max_rounds}}"
    fi

    local response
    response=$(curl -sf -X POST "http://localhost:${port}/api/audit/drain" \
        -H "Content-Type: application/json" \
        -d "$payload") || {
        echo "ERROR: MCP server not running on port ${port}. Start with: node pforge-mcp/server.mjs" >&2
        exit 1
    }

    echo "$response" | node -e "
      const d = JSON.parse(require('fs').readFileSync('/dev/stdin', 'utf8'));
      if (d.dryRun) {
        console.log('\n\u{1F4CB} Dry Run — would run drain with maxRounds=' + d.maxRounds);
        process.exit(0);
      }
      const s = d.summary || {};
      const terminated = s.terminated || 'unknown';
      if (terminated === 'no-work') {
        console.log('\n\u26A0 Audit Drain Did Not Run');
        console.log('   Reason: ' + (s.reason || 'unknown'));
        console.log('   No scanners executed. Check .forge/tempering/config.json (enabled/scanners) and that an adapter exists for your stack.');
        if (s.historyPath) console.log('   History: ' + s.historyPath);
        if (s.fsErrors) {
          console.log('   Filesystem errors:');
          for (const e of s.fsErrors) console.log('     ' + e.op + ' ' + e.path + ': ' + e.message);
        }
        process.exit(2);
      }
      if (terminated === 'aborted') {
        console.log('\n\u26D4 Audit Drain Aborted');
        console.log('   Rounds:   ' + (s.totalRounds || 0));
        if (s.historyPath) console.log('   History: ' + s.historyPath);
        process.exit(1);
      }
      console.log('\n\u2705 Audit Drain Complete');
      console.log('   Rounds:   ' + (s.totalRounds || 0));
      console.log('   Outcome:  ' + terminated);
      console.log('   Curve:    ' + (s.drainCurve || []).join(' -> '));
      if (s.historyPath) console.log('   History: ' + s.historyPath);
      if (s.fsErrors) {
        console.log('   WARNING: Failed to persist some drain history lines:');
        for (const e of s.fsErrors) console.log('     ' + e.op + ' ' + e.path + ': ' + e.message);
      }
    "
}

# ─── Command: sync-memories ───────────────────────────────────────────────────
cmd_sync_memories() {
    local dry_run=false
    local force=false
    local limit=""
    local since=""
    local output=""

    while [ $# -gt 0 ]; do
        case "$1" in
            --help|-h)
                cat <<'EOF'
Usage: pforge sync-memories [flags]

Generate .github/copilot-memory-hints.md from forge decisions so Copilot
Memory can auto-discover project context.

FLAGS:
  --dry-run           Show rendered hints without writing the file
  --force             Re-write even if content is unchanged
  --limit N           Max entries per section (default: 10)
  --since <iso>       Only include hints newer than this date
  --output <path>     Override output path (default: .github/copilot-memory-hints.md)

SOURCES:
  .forge/trajectories/**/*.md   Worker trajectory notes from plan runs
  .forge/skills-auto/*.md       Auto-skill patterns from passing slices
  .forge/brain/**/*.json        Brain L2 decision entries

OUTPUT:
  .github/copilot-memory-hints.md   Copilot Memory auto-discovers this file

EXAMPLES:
  pforge sync-memories
  pforge sync-memories --dry-run
  pforge sync-memories --limit 20 --since 2026-01-01
  pforge sync-memories --force --output docs/memory-hints.md
EOF
                return 0
                ;;
            --dry-run)  dry_run=true; shift ;;
            --force)    force=true; shift ;;
            --limit=*)  limit="${1#--limit=}"; shift ;;
            --limit)    limit="$2"; shift 2 ;;
            --since=*)  since="${1#--since=}"; shift ;;
            --since)    since="$2"; shift 2 ;;
            --output=*) output="${1#--output=}"; shift ;;
            --output)   output="$2"; shift 2 ;;
            *)          shift ;;
        esac
    done

    local module_file="$REPO_ROOT/pforge-mcp/sync-memories.mjs"
    if [ ! -f "$module_file" ]; then
        echo "ERROR: sync-memories.mjs not found at $module_file" >&2
        exit 1
    fi

    # Build JSON opts string
    local opts_json
    opts_json=$(node -e "
      const opts = {
        projectRoot: $(node -e "process.stdout.write(JSON.stringify('$REPO_ROOT'))"),
        dryRun: $dry_run,
        force: $force
      };
      if ('$limit') opts.limit = Number('$limit');
      if ('$since') opts.since = '$since';
      if ('$output') opts.output = '$output';
      process.stdout.write(JSON.stringify(opts));
    ")

    echo ""
    if [ "$dry_run" = true ]; then
        echo "📋 Dry Run — pforge sync-memories"
    else
        echo "🧠 Syncing forge decisions to Copilot Memory hints..."
    fi

    node "$module_file" "$opts_json"
}

# ─── Command: sync-instructions ───────────────────────────────────────────────
cmd_sync_instructions() {
    local dry_run=false
    local force=false
    local no_principles=false
    local no_profile=false
    local no_extras=false
    local output=""

    while [ $# -gt 0 ]; do
        case "$1" in
            --help|-h)
                cat <<'EOF'
Usage: pforge sync-instructions [flags]

Generate .github/copilot-instructions.md from forge project context so GitHub
Copilot receives project-specific custom instructions in every conversation.

FLAGS:
  --dry-run           Show rendered instructions without writing the file
  --force             Re-write even if content is unchanged
  --no-principles     Skip the Project Principles section
  --no-profile        Skip the Project Profile section
  --no-extras         Skip extra .github/instructions/*.instructions.md files
  --output <path>     Override output path (default: .github/copilot-instructions.md)

SOURCES:
  .github/instructions/project-profile.instructions.md   Project profile
  docs/plans/PROJECT-PRINCIPLES.md                       Project principles (primary)
  .github/instructions/project-principles.instructions.md  Principles fallback
  .github/instructions/*.instructions.md                 Extra project instructions
  .forge.json                                            Forge configuration

OUTPUT:
  .github/copilot-instructions.md   GitHub Copilot reads this automatically

EXAMPLES:
  pforge sync-instructions
  pforge sync-instructions --dry-run
  pforge sync-instructions --force --no-extras
  pforge sync-instructions --output docs/instructions-preview.md
EOF
                return 0
                ;;
            --dry-run)        dry_run=true; shift ;;
            --force)          force=true; shift ;;
            --no-principles)  no_principles=true; shift ;;
            --no-profile)     no_profile=true; shift ;;
            --no-extras)      no_extras=true; shift ;;
            --output=*)       output="${1#--output=}"; shift ;;
            --output)         output="$2"; shift 2 ;;
            *)                shift ;;
        esac
    done

    local module_file="$REPO_ROOT/pforge-mcp/sync-instructions.mjs"
    if [ ! -f "$module_file" ]; then
        echo "ERROR: sync-instructions.mjs not found at $module_file" >&2
        exit 1
    fi

    # Build JSON opts string
    local opts_json
    opts_json=$(node -e "
      const opts = {
        projectRoot: $(node -e "process.stdout.write(JSON.stringify('$REPO_ROOT'))"),
        dryRun: $dry_run,
        force: $force,
        noPrinciples: $no_principles,
        noProfile: $no_profile,
        noExtras: $no_extras
      };
      if ('$output') opts.output = '$output';
      process.stdout.write(JSON.stringify(opts));
    ")

    echo ""
    if [ "$dry_run" = true ]; then
        echo "📋 Dry Run — pforge sync-instructions"
    else
        echo "📝 Syncing forge project context to Copilot Instructions..."
    fi

    node "$module_file" "$opts_json"
}

# ─── Command: sync-spaces ─────────────────────────────────────────────
cmd_sync_spaces() {
    local space_ref=""
    local org_slug=""
    local dry_run=false
    local force=false
    local no_instructions=false

    while [ $# -gt 0 ]; do
        case "$1" in
            --help|-h)
                cat <<'EOF'
Usage: pforge sync-spaces [flags]

Push Plan Forge artifacts to a GitHub Copilot Space.

FLAGS:
  --space <owner/name>  Target Copilot Space (overrides .forge.json)
  --org <slug>          Broadcast to all org Spaces tagged 'plan-forge-sync'
  --dry-run             Show what would be uploaded without calling the API
  --force               Re-upload all files even if SHA is unchanged
  --no-instructions     Skip .github/instructions files

PAYLOAD:
  plan-forge/active-plan.md           Active plan from .forge/active-plan
  plan-forge/instructions/<name>.md   All .github/instructions/*.instructions.md
  plan-forge/project-profile.md       project-profile.instructions.md
  plan-forge/tool-catalog.md          MCP tool catalog from tools.json

CONFIG:
  .forge.json → github.spacesTarget   Default 'owner/name' when --space is omitted

EXAMPLES:
  pforge sync-spaces --space acme-org/plan-forge-hub
  pforge sync-spaces --org acme-org --dry-run
  pforge sync-spaces --force
EOF
                return 0
                ;;
            --space=*) space_ref="${1#--space=}"; shift ;;
            --space)   space_ref="$2"; shift 2 ;;
            --org=*)   org_slug="${1#--org=}"; shift ;;
            --org)     org_slug="$2"; shift 2 ;;
            --dry-run) dry_run=true; shift ;;
            --force)   force=true; shift ;;
            --no-instructions) no_instructions=true; shift ;;
            *) shift ;;
        esac
    done

    local module_file="$REPO_ROOT/pforge-mcp/spaces-sync.mjs"
    if [ ! -f "$module_file" ]; then
        echo "ERROR: spaces-sync.mjs not found at $module_file" >&2
        exit 1
    fi

    # Build JSON opts string
    local opts_json
    opts_json=$(node -e "
      const opts = {
        projectRoot: $(node -e "process.stdout.write(JSON.stringify('$REPO_ROOT'))"),
        dryRun: $dry_run,
        force: $force,
        noInstructions: $no_instructions
      };
      if ('$space_ref') opts.spaceRef = '$space_ref';
      if ('$org_slug') opts.org = '$org_slug';
      process.stdout.write(JSON.stringify(opts));
    ")

    echo ""
    if [ "$dry_run" = true ]; then
        echo "📋 Dry Run — pforge sync-spaces"
    else
        echo "🚀 Syncing to Copilot Space..."
    fi

    node "$module_file" "$opts_json"
}

cmd_team() {
    local sub="${1:-}"
    shift 2>/dev/null || true
    case "$sub" in
        activity)
            local limit=20 since=""
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --limit) limit="$2"; shift 2 ;;
                    --since) since="$2"; shift 2 ;;
                    *) shift ;;
                esac
            done
            local url="http://localhost:3100/api/team-activity?limit=${limit}"
            [[ -n "$since" ]] && url+="&since=${since}"
            local result
            result=$(curl -sf "$url") || { echo "Error connecting to forge server (is it running?)"; exit 1; }
            local count
            count=$(echo "$result" | node -e "const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8')); process.stdout.write(String(d.count))")
            if [[ "$count" -eq 0 ]]; then
                echo "No team activity recorded yet."
            else
                echo "$result" | node -e "
const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
d.activities.forEach(a=>{
  const s=a.status==='completed'?'✅':a.status==='aborted'?'⚠️':'❌';
  console.log(s, a.timestamp, a.plan, '--', a.operator, '$'+Number(a.cost_usd||0).toFixed(2));
});"
            fi
            ;;
        dashboard)
            local limit=50
            while [[ $# -gt 0 ]]; do
                case "$1" in
                    --limit) limit="$2"; shift 2 ;;
                    *) shift ;;
                esac
            done
            local url="http://localhost:3100/api/team-dashboard?limit=${limit}"
            local result
            result=$(curl -sf "$url") || { echo "Error connecting to forge server (is it running? pforge smith)"; exit 1; }
            echo "$result" | node -e "
const d=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8'));
if(!d.ok){console.error('Error:',d.error);process.exit(1);}
const s=d.summary||{};
const risk=d.conflict_risk||{};
const riskLabel=risk.level==='high'?'🔴':risk.level==='medium'?'🟡':risk.level==='low'?'🟢':'⚪';
console.log('');
console.log('👥 Team Dashboard');
console.log('  Runs today:    ',s.total_runs_today??0);
console.log('  Active (24 h): ',s.active_operators??0);
console.log('  Cost today:   \$'+Number(s.total_cost_usd||0).toFixed(2));
console.log('  Success rate:  ',s.success_rate!=null?s.success_rate+'%':'—');
console.log('');
console.log(riskLabel+' Risk ['+risk.level+']: '+risk.message);
console.log('');
console.log('Developers:');
(d.operators||[]).forEach(op=>{
  const name=(op.operator||'unknown').split('<')[0].trim();
  const rate=op.runs_total>0?Math.round(op.runs_completed/op.runs_total*100)+'%':'—';
  const cost=op.total_cost_usd>0?'\$'+Number(op.total_cost_usd).toFixed(2):'—';
  console.log(' ',name,'runs:'+op.runs_total+'(today:'+op.runs_today+')','success:'+rate,'cost:'+cost);
});"
            ;;
        *)
            echo "Usage: pforge team activity [--limit N] [--since ISO]"
            ;;
    esac
}

# ─── Command: github ───────────────────────────────────────────────────
cmd_github() {
    local sub="${1:-}"
    shift 2>/dev/null || true

    if [[ -z "$sub" || "$sub" == "--help" || "$sub" == "-h" || "$sub" == "help" ]]; then
        cat <<'EOF'

pforge github — Inspect the GitHub-native AI surface

SUBCOMMANDS:
  status            Print a checklist of GitHub-native primitives Plan-Forge integrates with
  doctor            Same as status, plus one-line fix hints for warn/fail rows
  metrics           Manage GitHub Copilot usage metrics (pull | --help)
  review delegate   Delegate the current branch's PR review to the Copilot Coding Agent

OPTIONS:
  --project <dir>   Project root to inspect (default: current directory)
  --json            Emit structured JSON to stdout
  --extra           Run optional depth checks (instruction-file applyTo, etc.)

EXAMPLES:
  pforge github status
  pforge github doctor --extra
  pforge github status --json | jq .summary
  pforge github metrics pull --org myorg

EOF
        return 0
    fi

    if [[ "$sub" == "metrics" ]]; then
        local metrics_sub="${1:-}"
        shift 2>/dev/null || true

        if [[ -z "$metrics_sub" || "$metrics_sub" == "--help" || "$metrics_sub" == "-h" || "$metrics_sub" == "help" ]]; then
            cat <<'EOF'

pforge github metrics — Manage GitHub Copilot usage metrics

SUBCOMMANDS:
  pull              Fetch Copilot metrics from the GitHub API and persist locally

OPTIONS (pull):
  --org <name>       GitHub org slug (required)
  --since <date>     ISO date or shorthand like '30d' (default: 30d)
  --until <date>     ISO date upper bound (default: today)
  --store-dir <dir>  JSONL store directory (default: .forge/metrics)
  --json             Emit result summary as JSON

EXAMPLES:
  pforge github metrics pull --org myorg
  pforge github metrics pull --org myorg --since 7d
  pforge github metrics pull --org myorg --since 2024-01-01 --until 2024-01-31 --json

EOF
            return 0
        fi

        if [[ "$metrics_sub" != "pull" ]]; then
            echo "ERROR: unknown subcommand 'pforge github metrics $metrics_sub'. Try 'pforge github metrics --help'." >&2
            exit 1
        fi

        # ── metrics pull ─────────────────────────────────────────────────
        local org="" since="" until="" store_dir="" json_output=false
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --org)       org="$2";       shift 2 ;;
                --since)     since="$2";     shift 2 ;;
                --until)     until="$2";     shift 2 ;;
                --store-dir) store_dir="$2"; shift 2 ;;
                --json)      json_output=true; shift ;;
                *) shift ;;
            esac
        done

        if [[ -z "$org" ]]; then
            echo "ERROR: --org is required. Usage: pforge github metrics pull --org <orgname>" >&2
            exit 1
        fi

        local metrics_script="${REPO_ROOT}/pforge-mcp/github-metrics.mjs"
        if [[ ! -f "$metrics_script" ]]; then
            echo "ERROR: github-metrics.mjs not found at $metrics_script" >&2
            exit 1
        fi

        [[ -z "$store_dir" ]] && store_dir="$(pwd)/.forge/metrics"
        local since_arg="${since:-30d}"
        local until_arg="${until:-}"

        local pull_inline
        pull_inline=$(cat <<'JSEOF'
import { pullMetrics, writeMetrics } from './pforge-mcp/github-metrics.mjs';
const [org, since, until, storeDir] = process.argv.slice(1);
try {
  const records = pullMetrics({ org, since, until: until || undefined });
  const result  = writeMetrics(records, { storeDir });
  const summary = { ok: true, org, fetched: records.length, written: result.written, skipped: result.skipped };
  console.log(JSON.stringify(summary));
} catch (e) {
  process.stderr.write(JSON.stringify({ ok: false, error: e.message, name: e.name }) + '\n');
  process.exit(1);
}
JSEOF
)

        local raw_out node_exit
        pushd "$REPO_ROOT" >/dev/null || true
        raw_out=$(node --input-type=module -e "$pull_inline" "$org" "$since_arg" "$until_arg" "$store_dir" 2>&1)
        node_exit=$?
        popd >/dev/null || true

        local last_line
        last_line=$(printf '%s\n' "$raw_out" | grep -v '^$' | tail -1)

        if $json_output; then
            echo "$last_line"
        else
            echo "$last_line" | node -e "
try {
  const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8').trim());
  if (d.ok) {
    console.log('\u2705 Fetched ' + d.fetched + \" records for org '\" + d.org + \"'\");
    if (d.written && d.written.length > 0) console.log('   Written:  ' + d.written.join(', '));
    if (d.skipped && d.skipped.length > 0) console.log('   Skipped (already stored): ' + d.skipped.join(', '));
  } else {
    process.stderr.write('ERROR: ' + (d.error || 'unknown error') + '\n');
    process.exit(1);
  }
} catch (err) {
  process.stderr.write('ERROR: Failed to parse output from github-metrics.mjs\n');
  process.exit(1);
}"
        fi
        exit $node_exit
    fi

    if [[ "$sub" == "review" ]]; then
        local review_sub="${1:-}"
        shift 2>/dev/null || true

        if [[ "$review_sub" != "delegate" ]]; then
            cat <<'EOF'

pforge github review — Agentic code review delegation

SUBCOMMANDS:
  delegate          Delegate current branch's PR review to the Copilot Coding Agent

EXAMPLES:
  pforge github review delegate

EOF
            return 0
        fi

        # ── review delegate ───────────────────────────────────────────────
        local criteria_json="null"
        local criteria_list=()
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --criteria) criteria_list+=("$2"); shift 2 ;;
                *) shift ;;
            esac
        done
        if [[ ${#criteria_list[@]} -gt 0 ]]; then
            criteria_json=$(printf '%s\n' "${criteria_list[@]}" | node -e "
const lines=[];process.stdin.on('data',d=>lines.push(d.toString()));
process.stdin.on('end',()=>console.log(JSON.stringify(lines.join('').split('\n').filter(Boolean))));")
        fi

        local delegate_inline
        delegate_inline=$(cat <<JSEOF
import { delegateReview, ReviewDelegateNoPrError, ReviewDelegateAuthError } from './pforge-mcp/github-review-delegate.mjs';
const criteria = $criteria_json;
try {
  const result = delegateReview({ criteria: criteria || undefined });
  console.log(JSON.stringify(result));
} catch (e) {
  const code = e instanceof ReviewDelegateNoPrError ? 'NO_PR' : e instanceof ReviewDelegateAuthError ? 'AUTH_ERROR' : 'ERROR';
  process.stderr.write(JSON.stringify({ ok: false, error: e.message, code }) + '\n');
  process.exit(1);
}
JSEOF
)
        local raw_out node_exit
        pushd "$REPO_ROOT" >/dev/null || true
        raw_out=$(node --input-type=module -e "$delegate_inline" 2>&1)
        node_exit=$?
        popd >/dev/null || true

        local last_line
        last_line=$(printf '%s\n' "$raw_out" | grep -v '^$' | tail -1)

        echo "$last_line" | node -e "
try {
  const d = JSON.parse(require('fs').readFileSync('/dev/stdin','utf8').trim());
  if (d.ok) {
    console.log('\u2705 ' + d.message);
  } else {
    const emoji = d.code === 'NO_PR' ? '\u26a0\ufe0f' : '\u274c';
    process.stderr.write(emoji + ' ' + (d.error || 'unknown error') + '\n');
    process.exit(1);
  }
} catch (err) {
  process.stderr.write('ERROR: Unexpected output from delegateReview\n');
  process.exit(1);
}"
        exit $node_exit
    fi

    local script="${REPO_ROOT}/pforge-mcp/github-introspect.mjs"
    if [[ ! -f "$script" ]]; then
        echo "ERROR: github-introspect.mjs not found at $script" >&2
        exit 1
    fi

    # Default --project to caller's CWD (not the framework REPO_ROOT) unless
    # the user already supplied --project explicitly.
    local has_project=0
    for a in "$@"; do
        case "$a" in
            --project|--project=*) has_project=1; break ;;
        esac
    done

    local args=("$script")
    if [[ $has_project -eq 0 ]]; then
        args+=(--project "$(pwd)")
    fi
    if [[ "$sub" == "doctor" ]]; then
        args+=(--doctor)
    fi
    if [[ $# -gt 0 ]]; then
        args+=("$@")
    fi

    node "${args[@]}"
}

# ─── Command: crucible (Phase CRUCIBLE-IMPORT-CLI Slice 3) ────────────────
# Dispatch for the "crucible" command — delegates to crucible-import.mjs.
cmd_crucible() {
    local script_path="$REPO_ROOT/pforge-mcp/crucible-import.mjs"
    if [[ ! -f "$script_path" ]]; then
        echo "ERROR: crucible-import script not found at $script_path" >&2
        exit 1
    fi
    node "$script_path" "$@"
}

COMMAND="${1:-help}"
shift 2>/dev/null || true

# The dispatch is one brace group that ends in `exit`, so bash parses all of it
# before running a command and never reads this file again. `pforge update`
# overwrites pforge.sh in place; bash would otherwise resume reading the new
# file at a stale offset and fail with a syntax error after a successful update.
{
case "$COMMAND" in
    init)         cmd_init "$@" ;;
    check)        cmd_check "$@" ;;
    status)       cmd_status ;;
    new-phase)    cmd_new_phase "$@" ;;
    branch)       cmd_branch "$@" ;;
    commit)       cmd_commit "$@" ;;
    phase-status) cmd_phase_status "$@" ;;
    sweep)        cmd_sweep ;;
    diff)         cmd_diff "$@" ;;
    ext)          cmd_ext "$@" ;;
    update)       cmd_update "$@" ;;
    analyze)      cmd_analyze "$@" ;;
    diagnose)     cmd_diagnose "$@" ;;
    run-plan)     cmd_run_plan "$@" ;;
    eval)         cmd_eval "$@" ;;
    foundry)      cmd_foundry "$@" ;;
    cost)         cmd_cost "$@" ;;
    org-rules)    cmd_org_rules "$@" ;;
    drift)        cmd_drift "$@" ;;
    incident)     cmd_incident "$@" ;;
    deploy-log)   cmd_deploy_log "$@" ;;
    triage)       cmd_triage "$@" ;;
    regression-guard) cmd_regression_guard "$@" ;;
    runbook)      cmd_runbook "$@" ;;
    hotspot)      cmd_hotspot "$@" ;;
    secret-scan)  cmd_secret_scan "$@" ;;
    dep-watch)    cmd_dep_watch "$@" ;;
    env-diff)     cmd_env_diff "$@" ;;
    fix-proposal)    cmd_fix_proposal "$@" ;;
    quorum-analyze)  cmd_quorum_analyze "$@" ;;
    health-trend)    cmd_health_trend "$@" ;;
    smith)        cmd_doctor "$@" ;;
    testbed-happypath) cmd_testbed_happypath "$@" ;;
    self-update)  cmd_self_update "$@" ;;
    version-bump) cmd_version_bump "$@" ;;
    pending)      cmd_pending "$@" ;;
    migrate-memory) cmd_migrate_memory "$@" ;;
    drain-memory) cmd_drain_memory "$@" ;;
    forge-home-cleanup) cmd_forge_home_cleanup "$@" ;;
    embeddings)   cmd_embeddings "$@" ;;
    local-recall) cmd_local_recall "$@" ;;
    brain)        cmd_brain "$@" ;;
    mcp-call)     cmd_mcp_call "$@" ;;
    tour)         cmd_tour ;;
    config)       cmd_config "$@" ;;
    skills)       cmd_skills "$@" ;;
    forge-master) cmd_forge_master "$@" ;;
    hammer-fm)    cmd_hammer_fm "$@" ;;
    audit-loop)   cmd_audit_loop "$@" ;;
    audit)
        sub="${1:-}"
        case "$sub" in
            export) shift; cmd_audit_export "$@" ;;
            ""|--*)
                # Phase-43: `pforge audit` runs forge_master_audit.
                since="7d"
                tier="high"
                schedule=""
                on_incident=""
                while [ $# -gt 0 ]; do
                    case "$1" in
                        --since) since="$2"; shift 2 ;;
                        --tier) tier="$2"; shift 2 ;;
                        --schedule) schedule="$2"; shift 2 ;;
                        --on-incident) on_incident="1"; shift ;;
                        *) shift ;;
                    esac
                done
                if [ -n "$schedule" ]; then
                    echo ""
                    echo "To schedule '$schedule' audits, add to crontab:"
                    echo "  0 9 * * * cd $(pwd) && pforge audit --since 7d >> .forge/audit.log 2>&1"
                    echo "Or, on Windows, register a scheduled task:"
                    echo "  schtasks /create /tn 'Plan Forge $schedule audit' /tr 'pforge audit --since 7d' /sc $schedule /st 09:00"
                    echo ""
                    exit 0
                fi
                if [ -n "$on_incident" ]; then
                    echo ""
                    echo "To trigger audits from incident channels, wire your alerting hook to:"
                    echo "  pforge audit --since 24h --tier high"
                    echo "Examples:"
                    echo "  - PagerDuty webhook → pforge audit --since 24h"
                    echo "  - GitHub Actions on incident label → pforge audit --since 24h"
                    echo ""
                    exit 0
                fi
                cmd_mcp_call forge_master_audit "--tier=$tier" "--since=$since"
                ;;
            *)
                echo "Usage: pforge audit [--since 7d] [--tier high|medium|low] [--schedule daily] [--on-incident]"
                echo ""
                echo "Subcommands:"
                echo "  (default)  Run a Forge-Master audit (forge_master_audit)"
                echo "  export     Export audit events from .forge/runs/ as JSONL or CSV"
                echo ""
                echo "Flags (default audit):"
                echo "  --since <window>     Time window (e.g. 7d, 24h) — default: 7d"
                echo "  --tier <tier>        Reasoning tier: high|medium|low — default: high"
                echo "  --schedule <freq>    Print guidance for setting up a scheduled audit"
                echo "  --on-incident        Print guidance for incident-triggered audits"
                echo ""
                echo "See also: pforge audit-loop, pforge audit export"
                exit 1
                ;;
        esac
        ;;
    fm-session)   cmd_fm_session "$@" ;;
    fm-recall)    cmd_fm_recall "$@" ;;
    timeline)     cmd_timeline "$@" ;;
    patterns)     cmd_patterns "$@" ;;
    lattice)      cmd_lattice "$@" ;;
    graph)        cmd_graph "$@" ;;
    digest)       cmd_digest "$@" ;;
    plan-from-sarif) cmd_plan_from_sarif "$@" ;;
    sync-spaces)  cmd_sync_spaces "$@" ;;
    sync-memories) cmd_sync_memories "$@" ;;
    sync-instructions) cmd_sync_instructions "$@" ;;
    github)       cmd_github "$@" ;;
    team)         cmd_team "$@" ;;
    crucible)     cmd_crucible "$@" ;;
    anvil)        cmd_anvil "$@" ;;
    hallmark)     cmd_hallmark "$@" ;;
    help|--help)  show_help ;;
    *)
        echo "ERROR: Unknown command '$COMMAND'" >&2
        show_help
        exit 1
        ;;
esac
exit $?
}
