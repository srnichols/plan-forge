<#
.SYNOPSIS
    pforge — CLI wrapper for the Plan Forge Pipeline

.DESCRIPTION
    Convenience commands for common pipeline operations. Every command
    shows the equivalent manual steps so non-CLI users can learn.

.EXAMPLE
    .\pforge.ps1 help
    .\pforge.ps1 init -Preset dotnet -ProjectPath .
    .\pforge.ps1 check
    .\pforge.ps1 status
    .\pforge.ps1 new-phase user-auth
    .\pforge.ps1 branch docs/plans/Phase-1-USER-AUTH-PLAN.md
#>

param(
    [Parameter(Position = 0)]
    [string]$Command,

    [Parameter(Position = 1, ValueFromRemainingArguments)]
    [string[]]$Arguments
)

$ErrorActionPreference = 'Stop'

# Every file this script reads is UTF-8. Windows PowerShell 5.1 reads a file with no byte order mark in the
# system code page unless told otherwise, and PowerShell 7 already reads UTF-8, so this changes nothing there
# (#432, as #417 did for setup.ps1). It is a copy, so the caller's own defaults are left alone.
$PSDefaultParameterValues = @{} + $PSDefaultParameterValues
$PSDefaultParameterValues['Get-Content:Encoding'] = 'UTF8'

# ─── Issue #296: Windows PowerShell 5.1 started by a Node process (VS Code,
# ─── Copilot CLI) can inherit PowerShell 7's PSModulePath. 5.1 then imports
# ─── PowerShell 7's Core-only Microsoft.PowerShell.Utility, which lacks 5.1's
# ─── script functions such as Get-FileHash. Keep 5.1 on its own module paths.
if ($PSVersionTable.PSEdition -eq 'Desktop' -and $env:PSModulePath) {
    $env:PSModulePath = (($env:PSModulePath -split ';') | Where-Object { $_ -and $_ -notmatch '(^|\\)PowerShell\\' }) -join ';'
}

# ─── Issue #196: force UTF-8 console output so box-drawing chars (╔═╗║),
# ─── checkmarks (✓⚠✅⚠️), and other Unicode survive when stdout is captured
# ─── by execSync/spawn (e.g., orchestrator.mjs::runAutoAnalyze). Without
# ─── this, PowerShell encodes Write-Host output via the OEM codepage
# ─── (CP437/CP850), Node decodes it as UTF-8, and multi-byte sequences
# ─── collapse to U+FFFD — permanent data loss in summary.analyze.output.
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8
} catch {
    # Some constrained PS hosts (PSReadLine restricted mode) reject this.
    # Failing silently is correct — the analyzer still works, just with
    # mangled glyphs on Windows when captured. Same as pre-#196 behavior.
}

# ─── Find repo root ───────────────────────────────────────────────────
function Find-RepoRoot {
    $dir = Get-Location
    while ($dir) {
        if (Test-Path (Join-Path $dir ".git")) { return $dir.ToString() }
        $parent = Split-Path $dir -Parent
        if ($parent -eq $dir) { break }
        $dir = $parent
    }
    Write-Host "ERROR: Not inside a git repository." -ForegroundColor Red
    exit 2
}

$RepoRoot = Find-RepoRoot

# ─── Helpers ───────────────────────────────────────────────────────────
function Write-ManualSteps([string]$Title, [string[]]$Steps) {
    Write-Host ""
    Write-Host "Equivalent manual steps ($Title):" -ForegroundColor DarkGray
    $i = 1
    foreach ($s in $Steps) {
        Write-Host "  $i. $s" -ForegroundColor DarkGray
        $i++
    }
    Write-Host ""
}

# Text goes to disk as UTF-8 without a byte order mark in every PowerShell. Set-Content and Add-Content with no
# -Encoding write the system code page in Windows PowerShell 5.1, which wrote an em dash as byte 0x97 and an
# arrow as "?", and its -Encoding UTF8 adds a BOM, which Node's JSON.parse rejects (#432, #417). These write what
# PowerShell 7's Set-Content and Add-Content do: UTF-8, and a newline after the value unless -NoNewline. They are
# the same two functions setup.ps1 has; a test holds the pair together.
function Write-Utf8File([string]$Path, $Value, [switch]$NoNewline) {
    $text = if ($null -eq $Value) { '' } elseif ($Value -is [array]) { $Value -join [Environment]::NewLine } else { [string]$Value }
    if (-not $NoNewline -and $null -ne $Value) { $text += [Environment]::NewLine }
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    [System.IO.File]::WriteAllText($full, $text, (New-Object System.Text.UTF8Encoding $false))
}

function Add-Utf8Content([string]$Path, [string]$Value) {
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    [System.IO.File]::AppendAllText($full, $Value + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding $false))
}

# ─── JSONC (Issue #252) ────────────────────────────────────────────────
# .vscode/settings.json is JSONC — comments and trailing commas are legal
# there. Windows PowerShell 5.1's ConvertFrom-Json rejects both; pwsh 7.6
# accepts them. Strip the JSONC ourselves so the result does not depend on
# which host the user happens to be running.
#
# These scanners walk characters rather than matching a regex, because a
# regex cannot tell a comment from its lookalike inside a string literal:
# "https://x" holds a `//` that is not a comment, and "a,b," holds a comma
# that is not a trailing comma.

<#
.SYNOPSIS
    Copy one JSON string literal, starting at the opening quote, honouring
    backslash escapes. Returns the index just past the closing quote.
#>
function Copy-JsonStringLiteral {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][int]$Start,
        [Parameter(Mandatory)][System.Text.StringBuilder]$Builder
    )
    $len = $Text.Length
    $i = $Start
    [void]$Builder.Append($Text[$i]); $i++
    while ($i -lt $len) {
        $ch = $Text[$i]
        [void]$Builder.Append($ch)
        $i++
        if ($ch -eq '\') {
            if ($i -lt $len) { [void]$Builder.Append($Text[$i]); $i++ }
            continue
        }
        if ($ch -eq '"') { break }
    }
    return $i
}

<#
.SYNOPSIS
    Remove // line comments and /* */ block comments from JSONC text,
    leaving string literals and line structure untouched.
#>
function Remove-JsoncComment {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $out = [System.Text.StringBuilder]::new($Text.Length)
    $len = $Text.Length
    $i = 0
    while ($i -lt $len) {
        $ch = $Text[$i]
        if ($ch -eq '"') {
            $i = Copy-JsonStringLiteral -Text $Text -Start $i -Builder $out
            continue
        }
        if ($ch -eq '/' -and ($i + 1) -lt $len) {
            $next = $Text[$i + 1]
            if ($next -eq '/') {
                # Stop AT the newline so line numbers survive for error text.
                while ($i -lt $len -and $Text[$i] -ne "`n") { $i++ }
                continue
            }
            if ($next -eq '*') {
                $i += 2
                while (($i + 1) -lt $len -and -not ($Text[$i] -eq '*' -and $Text[$i + 1] -eq '/')) { $i++ }
                $i = [Math]::Min($i + 2, $len)
                continue
            }
        }
        [void]$out.Append($ch)
        $i++
    }
    return $out.ToString()
}

<#
.SYNOPSIS
    Drop commas that are followed only by whitespace and a closing } or ],
    skipping over string literals.
#>
function Remove-JsoncTrailingComma {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $out = [System.Text.StringBuilder]::new($Text.Length)
    $len = $Text.Length
    $i = 0
    while ($i -lt $len) {
        $ch = $Text[$i]
        if ($ch -eq '"') {
            $i = Copy-JsonStringLiteral -Text $Text -Start $i -Builder $out
            continue
        }
        if ($ch -eq ',') {
            $j = $i + 1
            while ($j -lt $len -and [char]::IsWhiteSpace($Text[$j])) { $j++ }
            if ($j -lt $len -and ($Text[$j] -eq '}' -or $Text[$j] -eq ']')) {
                $i++
                continue
            }
        }
        [void]$out.Append($ch)
        $i++
    }
    return $out.ToString()
}

<#
.SYNOPSIS
    Parse JSONC (JSON with comments and trailing commas) — the dialect VS Code
    uses for settings.json. Throws on genuinely malformed JSON, as ConvertFrom-Json does.
#>
function ConvertFrom-Jsonc {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)

    $stripped = Remove-JsoncTrailingComma -Text (Remove-JsoncComment -Text $Text)
    return ($stripped | ConvertFrom-Json)
}

# ─── .gitignore Manager (Issue #211) ───────────────────────────────────
# Seed/refresh a marker-delimited managed block in the consumer's .gitignore
# so runtime artifacts under .forge/ never get committed. Idempotent — user
# content outside the markers is preserved. Twin of setup.ps1's function.
function Update-PlanForgeGitignore([string]$RepoRoot) {
    $gitignorePath = Join-Path $RepoRoot ".gitignore"
    $beginMarker = "# >>> plan-forge managed (do not edit between markers) >>>"
    $endMarker   = "# <<< plan-forge managed <<<"
    $nl = [Environment]::NewLine
    $managedBody = @(
        $beginMarker,
        "# Runtime / cache / telemetry produced by pforge — never commit.",
        "# This block is refreshed by setup + 'pforge self-update'. Issue #211.",
        "**/.forge/",
        ".forge/secrets.json",
        "pforge-mcp/node_modules/",
        "pforge-mcp/cli-schema.json",
        "pforge-mcp/.vitest-results.json",
        "pforge-master/node_modules/",
        "pforge-sdk/node_modules/",
        $endMarker
    ) -join $nl

    if (Test-Path $gitignorePath) {
        $content = Get-Content $gitignorePath -Raw
        if ($null -eq $content) { $content = '' }
        if ($content -match [regex]::Escape($beginMarker)) {
            $pattern = [regex]::Escape($beginMarker) + "[\s\S]*?" + [regex]::Escape($endMarker)
            $updated = [regex]::Replace($content, $pattern, { param($m) $managedBody })
            if ($updated -ne $content) {
                Write-Utf8File $gitignorePath $updated -NoNewline
                Write-Host "  ✅ Refreshed plan-forge managed block in .gitignore" -ForegroundColor Green
            } else {
                Write-Host "  ✓ .gitignore plan-forge block already current" -ForegroundColor DarkGray
            }
        } else {
            $separator = if ($content.Length -eq 0 -or $content.EndsWith("`n")) { "" } else { $nl }
            Add-Utf8Content $gitignorePath ($separator + $nl + $managedBody)
            Write-Host "  ✅ Appended plan-forge managed block to .gitignore" -ForegroundColor Green
        }
    } else {
        Write-Utf8File $gitignorePath $managedBody
        Write-Host "  ✅ Created .gitignore with plan-forge managed block" -ForegroundColor Green
    }

    $gitDir = Join-Path $RepoRoot ".git"
    if (Test-Path $gitDir) {
        Push-Location $RepoRoot
        try {
            $tracked = & git ls-files .forge 2>$null | Select-Object -First 1
            if ($tracked) {
                Write-Host ""
                Write-Host "⚠  Files under .forge/ are currently tracked by git but the managed" -ForegroundColor Yellow
                Write-Host "   .gitignore now excludes them. Clean up with:" -ForegroundColor Yellow
                Write-Host "     git rm -r --cached .forge" -ForegroundColor Cyan
                Write-Host "     git commit -m `"chore(pforge): untrack .forge/ runtime artifacts`"" -ForegroundColor Cyan
                Write-Host ""
            }
        } catch {
            Write-Verbose "Skipped .forge git-tracking check: $($_.Exception.Message)"
        }
        finally { Pop-Location }
    }
}

function Show-Help {
    Write-Host ""
    Write-Host "pforge — Plan Forge Pipeline CLI" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "COMMANDS:" -ForegroundColor Yellow
    Write-Host "  init              Bootstrap project with setup wizard (delegates to setup.ps1)"
    Write-Host "  check             Validate setup (delegates to validate-setup.ps1)"
    Write-Host "  status            Show all phases from DEPLOYMENT-ROADMAP.md with status"
    Write-Host "  new-phase <name>  Create a new phase plan file and add to roadmap"
    Write-Host "  branch <plan>     Create branch matching plan's declared Branch Strategy"
    Write-Host "  commit <plan> <N> Commit with conventional message from slice N's goal"
    Write-Host "  phase-status <plan> <status>  Update phase status in roadmap (planned|in-progress|complete|paused)"
    Write-Host "  sweep             Scan for TODO/FIXME/stub/placeholder markers in code files"
    Write-Host "  diff <plan>       Compare changed files against plan's Scope Contract"
    Write-Host "  ext install <p>   Install extension from path"
    Write-Host "  ext list          List installed extensions"
    Write-Host "  ext remove <name> Remove an installed extension"
    Write-Host "  update [source]   Update framework files from Plan Forge source (keeps guidance files you edited)"
    Write-Host "                      Flags: --dry-run, --yes/-y (no prompt), --force (no prompt; re-apply the same version and reinstall dependencies), --overwrite-customized (replace edited guidance; backups kept)"
    Write-Host "  self-update       Check for and install the latest Plan Forge release from GitHub"
    Write-Host "                      Flags: --force (heal), --downgrade (with --force), --yes/-y, --dry-run, --verify (run check + smith after),"
    Write-Host "                             --overwrite-customized"
    Write-Host "  analyze <plan>    Cross-artifact analysis — requirement traceability, test coverage, scope compliance"
    Write-Host "                      Flags: --quorum[=<preset>] or --models m1,m2 (multi-model review, also of source files), --mode plan|file"
    Write-Host "  diagnose <file>   Multi-model bug investigation — root causes and fixes. Flags: --models m1,m2, --quorum=<preset>"
    Write-Host "  run-plan <plan>   Execute a hardened plan — spawn CLI workers, validate at every boundary, track tokens"
    Write-Host "  cost              Print token cost and verified-outcome scorecard. Flags: --scorecard, --runs <n>"
    Write-Host "  eval export       Export offline Foundry-evaluation JSONL. Flags: --run, --out, --include-content"
    Write-Host "  foundry register  Preview/apply an external-agent registration. Flags: --dry-run (default), --apply"
    Write-Host "  foundry eval      Run an advisory stored-response evaluation. Flags: --run, --include-content, --fail-on-fail"
    Write-Host "  version-bump <v>  Update version across all files (VERSION, package.json, docs, README)"
    Write-Host "  pending           List, diff, apply or discard guidance updates pforge update saved instead of overwriting your edits"
    Write-Host "  smith             Inspect your forge — environment, VS Code config, setup health, and common problems"
    Write-Host "  org-rules export  Export org custom instructions from .github/instructions/ for GitHub org settings"
    Write-Host "  drift             Score codebase against architecture guardrail rules — track drift over time"
    Write-Host "  incident <desc>   Capture an incident — record description, severity, affected files, and optional resolvedAt for MTTR"
    Write-Host "  deploy-log <ver>  Record a deployment — log version, deployer, optional notes, and optional slice reference"
    Write-Host "  triage            Triage open alerts — rank incidents and drift violations by priority"
    Write-Host "  regression-guard  Run validation gates from plan files — guard against regressions when files change"
    Write-Host "  runbook <plan>    Generate an operational runbook from a hardened plan file"
    Write-Host "  hotspot           Identify git churn hotspots — most frequently changed files"
    Write-Host "  secret-scan       Scan recent commits for leaked secrets using Shannon entropy analysis"
    Write-Host "  env-diff          Compare environment variable keys across .env files — detect missing keys"
    Write-Host "  health-trend      Health trend analysis — drift, cost, incidents, model performance over time"
    Write-Host "  quorum-analyze    Assemble a quorum analysis prompt from LiveGuard data for multi-model dispatch"
    Write-Host "  testbed-happypath Run all happy-path testbed scenarios sequentially with aggregated pass/fail summary"
    Write-Host "  migrate-memory    Migrate legacy .forge/memory/ entries into the L2 brain store"
    Write-Host "  drain-memory      Drain pending OpenBrain queue records to the configured OpenBrain server"
    Write-Host "  forge-home-cleanup Archive ephemeral .forge/ files (logs, tmp, release notes) and prune old archive slots"
    Write-Host "  mcp-call <tool>   Invoke any MCP tool by name (e.g. forge_crucible_list) via the local MCP server"
    Write-Host "  tour              Guided walkthrough of your installed Plan Forge files"
    Write-Host "  hammer-fm         Run Forge-Master hammer harness against a live dashboard (see: pforge hammer-fm --help)"
    Write-Host "  fm-session list              List active Forge-Master conversation sessions"
    Write-Host "  fm-session purge <id>        Purge a specific session (active + archive)"
    Write-Host "  fm-session purge --all       Purge all sessions"
    Write-Host "  fm-recall query <text>       Query the cross-session recall index (top-3 results)"
    Write-Host "  fm-recall rebuild            Rebuild the recall index from all fm-sessions"
    Write-Host "  timeline                     Unified chronological event timeline (hub-events, runs, bugs, forge-master, …)"
    Write-Host "    --window <15m|1h|6h|24h|7d|30d>  Time window (default: 24h)"
    Write-Host "    --source <name,...>               Comma-separated source filter"
    Write-Host "    --correlation <id>               Filter to a single correlationId thread"
    Write-Host "    --group-by <time|correlation>    Group mode (default: time)"
    Write-Host "    --limit <n>                      Max events (default: 100)"
    Write-Host "    --json                           Output raw JSON"
    Write-Host "  graph rebuild                Rebuild the knowledge graph snapshot"
    Write-Host "  graph stats                  Print node count by type from graph snapshot"
    Write-Host "  graph query [type]           Query the knowledge graph (phase, file, recent-changes, neighbors)"
    Write-Host "  patterns list [--since <iso>] List recurring patterns detected across plan runs"
    Write-Host "  lattice index [--since <sha>] Build or update the Lattice code-graph index"
    Write-Host "  lattice stat               Show Lattice index statistics"
    Write-Host "  lattice query [--query <q>] [--language <l>] [--kind <k>] [--limit <n>] Search the Lattice chunk index"
    Write-Host "  lattice callers <name> [--limit <n>] Find all callers of a symbol"
    Write-Host "  lattice blast <name|--id <id>> [--direction <callees|callers|both>] [--depth <n>] BFS call-graph traversal"
    Write-Host "  audit export      Export audit events from .forge/runs/ as JSONL or CSV"
    Write-Host "    --since <ISO>   Only events on or after this timestamp"
    Write-Host "    --until <ISO>   Only events on or before this timestamp"
    Write-Host "    --type <name>   Filter by event type (repeatable)"
    Write-Host "    --run <id>      Scope to a single run ID"
    Write-Host "    --format <fmt>  Output format: json (default) or csv"
    Write-Host "  audit-loop        Run audit drain loop — discover bugs from the running system"
    Write-Host "    --auto          Respect config mode (off/auto/always); without this, always runs one drain"
    Write-Host "    --max=N         Override maximum rounds (default: 5)"
    Write-Host "    --dry-run       Show what would happen without triage side effects"
    Write-Host "    --env=ENV       Set environment (dev, staging; production is forbidden)"
    Write-Host "  crucible <sub>    Manage Crucible smelts (import, status) — use 'pforge crucible --help' for details"
    Write-Host "  sync-spaces       Push active plan, instructions, and tool catalog to a GitHub Copilot Space"
    Write-Host "  sync-memories     Generate .github/copilot-memory-hints.md from forge decisions (trajectory notes, auto-skills, brain)"
    Write-Host "  sync-instructions Generate .github/copilot-instructions.md from forge project context (profile, principles, config)"
    Write-Host "  github <sub>      Inspect the GitHub-native AI surface (status | doctor | metrics)"
    Write-Host "  team activity     Show recent shared Plan Forge runs from .forge/team-activity.jsonl"
    Write-Host "  team dashboard    Show multi-developer coordination stats and conflict-risk summary"
    Write-Host "  help              Show this help message"
    Write-Host ""
    Write-Host "OPTIONS:" -ForegroundColor Yellow
    Write-Host "  --dry-run         Show what would be done without making changes"
    Write-Host "  --force           Skip confirmation prompts"
    Write-Host "  --help            Show help for a specific command"
    Write-Host ""
    Write-Host "EXAMPLES:" -ForegroundColor Yellow
    Write-Host "  .\pforge.ps1 init -Preset dotnet"
    Write-Host "  .\pforge.ps1 init -Preset azure-iac"
    Write-Host "  .\pforge.ps1 init -Preset dotnet,azure-iac"
    Write-Host "  .\pforge.ps1 status"
    Write-Host "  .\pforge.ps1 new-phase user-auth"
    Write-Host "  .\pforge.ps1 new-phase user-auth --dry-run"
    Write-Host "  .\pforge.ps1 branch docs/plans/Phase-1-USER-AUTH-PLAN.md"
    Write-Host "  .\pforge.ps1 run-plan docs/plans/Phase-1-AUTH-PLAN.md"
    Write-Host "  .\pforge.ps1 run-plan docs/plans/Phase-1-AUTH-PLAN.md --estimate"
    Write-Host "  .\pforge.ps1 run-plan docs/plans/Phase-1-AUTH-PLAN.md --assisted"
    Write-Host "  .\pforge.ps1 ext list"
    Write-Host "  .\pforge.ps1 update ../plan-forge"
    Write-Host "  .\pforge.ps1 update --dry-run"
    Write-Host "  .\pforge.ps1 update --check"
    Write-Host "  .\pforge.ps1 org-rules export"
    Write-Host "  .\pforge.ps1 org-rules export --format markdown --output org-rules.md"
    Write-Host ""
}

# ─── Command: init ─────────────────────────────────────────────────────
function Invoke-Init {
    Write-ManualSteps "init" @(
        "Run: .\setup.ps1 (with your preferred parameters)"
        "Follow the interactive wizard"
    )
    $setupScript = Join-Path $RepoRoot "setup.ps1"
    if (-not (Test-Path $setupScript)) {
        Write-Host "ERROR: setup.ps1 not found at $setupScript" -ForegroundColor Red
        exit 1
    }
    & $setupScript @Arguments
}

# ─── Command: check ────────────────────────────────────────────────────
function Invoke-Check {
    Write-ManualSteps "check" @(
        "Run: .\validate-setup.ps1"
        "Review the output for any missing files"
    )
    $validateScript = Join-Path $RepoRoot "validate-setup.ps1"
    if (-not (Test-Path $validateScript)) {
        Write-Host "ERROR: validate-setup.ps1 not found at $validateScript" -ForegroundColor Red
        exit 1
    }
    # Bug A fix: $Arguments is null when no extra args are supplied. Splatting
    # `@$null` binds empty string to `[string]$ProjectPath`, clobbering its
    # `(Get-Location).Path` default. Only splat when Arguments actually exist.
    if ($Arguments -and $Arguments.Count -gt 0) {
        & $validateScript @Arguments
    } else {
        & $validateScript -ProjectPath $RepoRoot
    }
}

# ─── Command: status ───────────────────────────────────────────────────
function Invoke-Status {
    Write-ManualSteps "status" @(
        "Open docs/plans/DEPLOYMENT-ROADMAP.md"
        "Review the Phases section for status icons"
    )
    $roadmap = Join-Path $RepoRoot "docs/plans/DEPLOYMENT-ROADMAP.md"
    if (-not (Test-Path $roadmap)) {
        # Fall back to root ROADMAP.md (used by the framework dev repo and some
        # consumers) so tools calling `pforge status` get a useful readout
        # instead of a non-zero exit. If neither exists, degrade to a friendly
        # notice and exit 0 — a repo without a roadmap is a valid state, not
        # an error. (Keeps forge_status a "soft" tool for agent flows.)
        $altRoadmap = Join-Path $RepoRoot "ROADMAP.md"
        if (Test-Path $altRoadmap) {
            $roadmap = $altRoadmap
        } else {
            Write-Host ""
            Write-Host "No roadmap file found." -ForegroundColor Yellow
            Write-Host "  Looked for: docs/plans/DEPLOYMENT-ROADMAP.md, ROADMAP.md" -ForegroundColor DarkGray
            Write-Host "  Create one with 'pforge init' or 'pforge new-phase <name>'." -ForegroundColor DarkGray
            Write-Host ""
            return
        }
    }

    Write-Host ""
    Write-Host "Phase Status (from $([System.IO.Path]::GetFileName($roadmap))):" -ForegroundColor Cyan
    Write-Host "─────────────────────────────────────────────" -ForegroundColor DarkGray

    $lines = Get-Content $roadmap
    $currentPhase = $null
    $currentGoal = $null

    foreach ($line in $lines) {
        if ($line -match '###\s+(Phase\s+\d+.*)') {
            $currentPhase = $Matches[1].Trim()
        }
        elseif ($line -match '\*\*Goal\*\*:\s*(.+)') {
            $currentGoal = $Matches[1].Trim()
        }
        elseif ($line -match '\*\*Status\*\*:\s*(.+)') {
            $status = $Matches[1].Trim()
            if ($currentPhase) {
                Write-Host "  $currentPhase" -ForegroundColor White -NoNewline
                Write-Host "  $status" -ForegroundColor Yellow
                if ($currentGoal) {
                    Write-Host "    $currentGoal" -ForegroundColor DarkGray
                }
                $currentPhase = $null
                $currentGoal = $null
            }
        }
    }
    Write-Host ""
}

# ─── Command: new-phase ────────────────────────────────────────────────
function Invoke-NewPhase {
    if (-not $Arguments -or $Arguments.Count -eq 0) {
        Write-Host "ERROR: Phase name required." -ForegroundColor Red
        Write-Host "  Usage: pforge new-phase <name>" -ForegroundColor Yellow
        exit 1
    }

    $phaseName = $Arguments[0]
    $dryRun = $Arguments -contains '--dry-run'
    # The plan file is named from the phase name, so each character a file name cannot hold becomes a "-": a "/" or "\"
    # made a path into a folder that is not there, and a ":" an alternate data stream on Windows (#431). The name stays
    # as typed inside the plan and the roadmap.
    $upperName = ($phaseName.ToUpper() -replace '\s+', '-') -replace '[\\/:*?"<>|]', '-'

    # Find next phase number
    $plansDir = Join-Path $RepoRoot "docs/plans"
    $existing = Get-ChildItem -Path $plansDir -Filter "Phase-*-PLAN.md" -ErrorAction SilentlyContinue
    $nextNum = 1
    foreach ($f in $existing) {
        if ($f.Name -match 'Phase-(\d+)') {
            $num = [int]$Matches[1]
            if ($num -ge $nextNum) { $nextNum = $num + 1 }
        }
    }

    $fileName = "Phase-$nextNum-$upperName-PLAN.md"
    $filePath = Join-Path $plansDir $fileName

    Write-ManualSteps "new-phase" @(
        "Create file: docs/plans/$fileName"
        "Add phase entry to docs/plans/DEPLOYMENT-ROADMAP.md"
        "Fill in the plan using Step 1 (Draft) from the runbook"
    )

    if ($dryRun) {
        Write-Host "[DRY RUN] Would create: $filePath" -ForegroundColor Yellow
        Write-Host "[DRY RUN] Would add Phase $nextNum entry to DEPLOYMENT-ROADMAP.md" -ForegroundColor Yellow
        return
    }

    # Create plan file
    $template = @"
# Phase $nextNum`: $phaseName

> **Roadmap Reference**: [DEPLOYMENT-ROADMAP.md](./DEPLOYMENT-ROADMAP.md) → Phase $nextNum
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
"@

    Write-Utf8File $filePath $template
    Write-Host "CREATED  $filePath" -ForegroundColor Green

    # Add entry to roadmap
    $roadmap = Join-Path $RepoRoot "docs/plans/DEPLOYMENT-ROADMAP.md"
    if (Test-Path $roadmap) {
        $roadmapContent = Get-Content $roadmap -Raw
        $entry = @"

---

### Phase ${nextNum}: $phaseName
**Goal**: (one-line description)
**Plan**: [$fileName](./$fileName)
**Status**: 📋 Planned
"@
        # Insert before "## Completed Phases" if it exists, otherwise append. The entry goes in through an evaluator: a
        # replacement string has its $& and $$ expanded, which rewrote a phase name that holds them.
        if ($roadmapContent -match '## Completed Phases') {
            $roadmapContent = [regex]::Replace($roadmapContent, '## Completed Phases', { param($m) "$entry`n`n## Completed Phases" }, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        }
        else {
            $roadmapContent += $entry
        }
        Write-Utf8File $roadmap $roadmapContent -NoNewline
        Write-Host "UPDATED  DEPLOYMENT-ROADMAP.md (added Phase $nextNum)" -ForegroundColor Green
    }
}

# ─── Command: branch ───────────────────────────────────────────────────
function Invoke-Branch {
    if (-not $Arguments -or $Arguments.Count -eq 0) {
        Write-Host "ERROR: Plan file path required." -ForegroundColor Red
        Write-Host "  Usage: pforge branch <plan-file>" -ForegroundColor Yellow
        exit 1
    }

    $planFile = $Arguments[0]
    $dryRun = $Arguments -contains '--dry-run'

    if (-not (Test-Path $planFile)) {
        $planFile = Join-Path $RepoRoot $planFile
    }
    if (-not (Test-Path $planFile)) {
        Write-Host "ERROR: Plan file not found: $($Arguments[0])" -ForegroundColor Red
        exit 1
    }

    $content = Get-Content $planFile -Raw

    # Extract branch name from Branch Strategy section
    $branchName = $null
    if ($content -match '\*\*Branch\*\*:\s*`([^`]+)`') {
        $branchName = $Matches[1]
    }
    elseif ($content -match '\*\*Branch\*\*:\s*"([^"]+)"') {
        $branchName = $Matches[1]
    }

    if (-not $branchName -or $branchName -eq 'trunk') {
        Write-Host "No branch strategy declared (or trunk). No branch to create." -ForegroundColor Yellow
        return
    }

    Write-ManualSteps "branch" @(
        "Read the Branch Strategy section in your plan"
        "Run: git checkout -b $branchName"
    )

    if ($dryRun) {
        Write-Host "[DRY RUN] Would create branch: $branchName" -ForegroundColor Yellow
        return
    }

    git checkout -b $branchName
    Write-Host "CREATED  branch: $branchName" -ForegroundColor Green
}

# ─── Command: commit ───────────────────────────────────────────────────
function Invoke-Commit {
    if (-not $Arguments -or $Arguments.Count -lt 2) {
        Write-Host "ERROR: Plan file and slice number required." -ForegroundColor Red
        Write-Host "  Usage: pforge commit <plan-file> <slice-number>" -ForegroundColor Yellow
        exit 1
    }

    $planFile = $Arguments[0]
    $sliceNum = $Arguments[1]
    $dryRun = $Arguments -contains '--dry-run'

    if (-not (Test-Path $planFile)) {
        $planFile = Join-Path $RepoRoot $planFile
    }
    if (-not (Test-Path $planFile)) {
        Write-Host "ERROR: Plan file not found: $($Arguments[0])" -ForegroundColor Red
        exit 1
    }

    $content = Get-Content $planFile -Raw
    $planName = [System.IO.Path]::GetFileNameWithoutExtension($planFile)

    # Extract phase number from filename (Phase-N-...)
    $phaseNum = ""
    if ($planName -match 'Phase-(\d+)') { $phaseNum = $Matches[1] }

    # Extract slice goal from "### Slice N..." or "### Slice N.X — Title"
    $sliceGoal = "slice $sliceNum"
    if ($content -match "###\s+Slice\s+[\d.]*${sliceNum}\s*[:\—–-]\s*(.+)") {
        $sliceGoal = $Matches[1].Trim()
    }
    elseif ($content -match "###\s+Slice\s+[\d.]*${sliceNum}\s*\n\*\*Goal\*\*:\s*(.+)") {
        $sliceGoal = $Matches[1].Trim()
    }

    # Build conventional commit message
    $scope = if ($phaseNum) { "phase-$phaseNum/slice-$sliceNum" } else { "slice-$sliceNum" }
    $commitMsg = "feat($scope): $sliceGoal"

    Write-ManualSteps "commit" @(
        "Read slice $sliceNum goal from the plan"
        "Run: git add -A"
        "Run: git commit -m `"$commitMsg`""
    )

    if ($dryRun) {
        Write-Host "[DRY RUN] Would commit with message:" -ForegroundColor Yellow
        Write-Host "  $commitMsg" -ForegroundColor White
        return
    }

    git add -A
    git commit -m $commitMsg
    Write-Host "COMMITTED  $commitMsg" -ForegroundColor Green
}

# ─── Command: phase-status ─────────────────────────────────────────────
function Invoke-PhaseStatus {
    if (-not $Arguments -or $Arguments.Count -lt 2) {
        Write-Host "ERROR: Plan file and status required." -ForegroundColor Red
        Write-Host "  Usage: pforge phase-status <plan-file> <status>" -ForegroundColor Yellow
        Write-Host "  Status: planned | in-progress | complete | paused" -ForegroundColor Yellow
        exit 1
    }

    $planFile = $Arguments[0]
    $newStatus = $Arguments[1].ToLower()

    $statusMap = @{
        'planned'     = '📋 Planned'
        'in-progress' = '🚧 In Progress'
        'complete'    = '✅ Complete'
        'paused'      = '⏸️ Paused'
    }

    if (-not $statusMap.ContainsKey($newStatus)) {
        Write-Host "ERROR: Invalid status '$newStatus'. Use: planned, in-progress, complete, paused" -ForegroundColor Red
        exit 1
    }

    $statusText = $statusMap[$newStatus]

    # Find the plan's filename to match in roadmap
    $planBaseName = [System.IO.Path]::GetFileName($planFile)

    $roadmap = Join-Path $RepoRoot "docs/plans/DEPLOYMENT-ROADMAP.md"
    if (-not (Test-Path $roadmap)) {
        Write-Host "ERROR: DEPLOYMENT-ROADMAP.md not found." -ForegroundColor Red
        exit 1
    }

    Write-ManualSteps "phase-status" @(
        "Open docs/plans/DEPLOYMENT-ROADMAP.md"
        "Find the phase entry for $planBaseName"
        "Change **Status**: to $statusText"
    )

    $content = Get-Content $roadmap -Raw
    # Match the status line following the plan link
    $pattern = "(\*\*Plan\*\*:\s*\[$planBaseName\][^\n]*\n\*\*Status\*\*:\s*).+"
    if ($content -match $pattern) {
        $content = $content -replace $pattern, "`${1}$statusText"
        Write-Utf8File $roadmap $content -NoNewline
        Write-Host "UPDATED  $planBaseName → $statusText" -ForegroundColor Green
    }
    else {
        Write-Host "WARN: Could not find status line for $planBaseName in roadmap. Update manually." -ForegroundColor Yellow
    }
}

# ─── Command: ext ──────────────────────────────────────────────────────
function Invoke-Ext {
    if (-not $Arguments -or $Arguments.Count -eq 0) {
        Write-Host "Extension commands:" -ForegroundColor Cyan
        Write-Host "  ext search [query]  Search the community catalog"
        Write-Host "  ext add <name>      Download and install from catalog"
        Write-Host "  ext info <name>     Show extension details"
        Write-Host "  ext install <path>  Install extension from local path"
        Write-Host "  ext list            List installed extensions"
        Write-Host "  ext remove <name>   Remove an installed extension"
        return
    }

    $subCmd = $Arguments[0]
    $extArgs = if ($Arguments.Count -gt 1) { $Arguments[1..($Arguments.Count - 1)] } else { @() }

    switch ($subCmd) {
        'search'  { Invoke-ExtSearch $extArgs }
        'add'     { Invoke-ExtAdd $extArgs }
        'info'    { Invoke-ExtInfo $extArgs }
        'install' { Invoke-ExtInstall $extArgs }
        'list'    { Invoke-ExtList }
        'remove'  { Invoke-ExtRemove $extArgs }
        'publish' { Invoke-ExtPublish $extArgs }
        default   {
            Write-Host "ERROR: Unknown ext command: $subCmd" -ForegroundColor Red
            Write-Host "  Available: search, add, info, install, list, remove, publish" -ForegroundColor Yellow
        }
    }
}

# ─── Catalog Helpers ───────────────────────────────────────────────────
$script:CatalogUrl = "https://raw.githubusercontent.com/srnichols/plan-forge/master/extensions/catalog.json"

function Get-ExtCatalog {
    # Try local catalog first, then remote
    $localCatalog = Join-Path $RepoRoot "extensions/catalog.json"
    if (Test-Path $localCatalog) {
        return Get-Content $localCatalog -Raw | ConvertFrom-Json
    }
    try {
        $response = Invoke-RestMethod -Uri $script:CatalogUrl -TimeoutSec 10
        return $response
    }
    catch {
        Write-Host "ERROR: Could not fetch extension catalog." -ForegroundColor Red
        Write-Host "  Check your internet connection or try again later." -ForegroundColor Yellow
        return $null
    }
}

function Invoke-ExtSearch([string[]]$args_) {
    Write-ManualSteps "ext search" @(
        "Fetch the community catalog from GitHub"
        "Filter by query (or show all)"
        "Display matching extensions"
    )

    $query = if ($args_ -and $args_.Count -gt 0) { $args_ -join ' ' } else { '' }
    $catalog = Get-ExtCatalog
    if (-not $catalog) { return }

    $extensions = $catalog.extensions.PSObject.Properties | ForEach-Object { $_.Value }

    if ($query) {
        $q = $query.ToLower()
        $extensions = $extensions | Where-Object {
            $_.name.ToLower().Contains($q) -or
            $_.description.ToLower().Contains($q) -or
            ($_.tags -and ($_.tags -join ',').ToLower().Contains($q)) -or
            ($_.category -and $_.category.ToLower().Contains($q))
        }
    }

    if ($extensions.Count -eq 0) {
        Write-Host "No extensions found$(if ($query) { " matching '$query'" })." -ForegroundColor Yellow
        return
    }

    Write-Host ""
    Write-Host "Plan Forge Extension Catalog$(if ($query) { " — matching '$query'" }):" -ForegroundColor Cyan
    Write-Host "───────────────────────────────────────────────────────" -ForegroundColor DarkGray

    foreach ($ext in $extensions) {
        $compat = if ($ext.speckit_compatible -eq $true) { " [Spec Kit Compatible]" } else { "" }
        $verified = if ($ext.verified -eq $true) { "✅" } else { "  " }
        Write-Host "  $verified $($ext.id)" -ForegroundColor White -NoNewline
        Write-Host "  v$($ext.version)" -ForegroundColor DarkGray -NoNewline
        Write-Host "  [$($ext.category)]" -ForegroundColor DarkCyan -NoNewline
        Write-Host "$compat" -ForegroundColor Green
        Write-Host "     $($ext.description)" -ForegroundColor Gray
    }

    Write-Host ""
    Write-Host "Use 'pforge ext info <name>' for details, 'pforge ext add <name>' to install." -ForegroundColor DarkGray
}

function Invoke-ExtAdd([string[]]$args_) {
    if (-not $args_ -or $args_.Count -eq 0) {
        Write-Host "ERROR: Extension name required." -ForegroundColor Red
        Write-Host "  Usage: pforge ext add <name>" -ForegroundColor Yellow
        Write-Host "  Browse: pforge ext search" -ForegroundColor Yellow
        exit 1
    }

    $extName = $args_[0]
    $catalog = Get-ExtCatalog
    if (-not $catalog) { return }

    $ext = $catalog.extensions.PSObject.Properties[$extName]
    if (-not $ext) {
        Write-Host "ERROR: Extension '$extName' not found in catalog." -ForegroundColor Red
        Write-Host "  Run 'pforge ext search' to see available extensions." -ForegroundColor Yellow
        exit 1
    }
    $ext = $ext.Value

    Write-Host ""
    Write-Host "Installing: $($ext.name) v$($ext.version)" -ForegroundColor Cyan
    Write-Host "  $($ext.description)" -ForegroundColor Gray
    Write-Host ""

    # Download
    $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) "planforge-ext-$extName-$(Get-Date -Format 'yyyyMMddHHmmss')"
    New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

    try {
        if ($ext.path_in_repo) {
            # Clone just the needed path via sparse checkout or download ZIP + extract subfolder
            $zipUrl = $ext.download_url
            $zipFile = Join-Path $tempDir "repo.zip"
            Write-Host "  Downloading from $($ext.repository)..." -ForegroundColor DarkGray
            Invoke-WebRequest -Uri $zipUrl -OutFile $zipFile -UseBasicParsing
            Expand-Archive -Path $zipFile -DestinationPath $tempDir -Force

            # Find the extracted path (ZIP contains repo-name-branch/ prefix)
            $extractedDirs = Get-ChildItem -Path $tempDir -Directory | Where-Object { $_.Name -ne '__MACOSX' }
            $repoRoot = $extractedDirs | Select-Object -First 1
            $extSourcePath = Join-Path $repoRoot.FullName $ext.path_in_repo

            if (-not (Test-Path $extSourcePath)) {
                Write-Host "ERROR: Path '$($ext.path_in_repo)' not found in downloaded archive." -ForegroundColor Red
                return
            }
        }
        elseif ($ext.download_url -match '\.zip$') {
            $zipFile = Join-Path $tempDir "ext.zip"
            Write-Host "  Downloading $($ext.download_url)..." -ForegroundColor DarkGray
            Invoke-WebRequest -Uri $ext.download_url -OutFile $zipFile -UseBasicParsing
            Expand-Archive -Path $zipFile -DestinationPath $tempDir -Force
            $extSourcePath = $tempDir
        }
        else {
            # Git clone
            Write-Host "  Cloning $($ext.repository)..." -ForegroundColor DarkGray
            git clone --depth 1 $ext.repository $tempDir 2>$null
            $extSourcePath = $tempDir
        }

        # Delegate to existing install logic
        Invoke-ExtInstall @($extSourcePath)
        Write-Host ""
        Write-Host "Extension '$extName' installed from catalog." -ForegroundColor Green
    }
    finally {
        # Cleanup temp
        if (Test-Path $tempDir) {
            Remove-Item $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-ExtInfo([string[]]$args_) {
    if (-not $args_ -or $args_.Count -eq 0) {
        Write-Host "ERROR: Extension name required." -ForegroundColor Red
        Write-Host "  Usage: pforge ext info <name>" -ForegroundColor Yellow
        exit 1
    }

    $extName = $args_[0]
    $catalog = Get-ExtCatalog
    if (-not $catalog) { return }

    $ext = $catalog.extensions.PSObject.Properties[$extName]
    if (-not $ext) {
        Write-Host "ERROR: Extension '$extName' not found in catalog." -ForegroundColor Red
        exit 1
    }
    $ext = $ext.Value

    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  $($ext.name)" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  ID:          $($ext.id)" -ForegroundColor White
    Write-Host "  Version:     $($ext.version)" -ForegroundColor White
    Write-Host "  Author:      $($ext.author)" -ForegroundColor White
    Write-Host "  Category:    $($ext.category)" -ForegroundColor DarkCyan
    Write-Host "  Effect:      $($ext.effect)" -ForegroundColor White
    Write-Host "  License:     $($ext.license)" -ForegroundColor White
    Write-Host "  Verified:    $(if ($ext.verified) { '✅ Yes' } else { 'No' })" -ForegroundColor White
    if ($ext.speckit_compatible -eq $true) {
        Write-Host "  Spec Kit:    ✅ Compatible" -ForegroundColor Green
    }
    Write-Host ""
    Write-Host "  $($ext.description)" -ForegroundColor Gray
    Write-Host ""

    if ($ext.provides) {
        Write-Host "  Provides:" -ForegroundColor Yellow
        if ($ext.provides.instructions) { Write-Host "    $($ext.provides.instructions) instruction files" }
        if ($ext.provides.agents) { Write-Host "    $($ext.provides.agents) agent definitions" }
        if ($ext.provides.prompts) { Write-Host "    $($ext.provides.prompts) prompt templates" }
        if ($ext.provides.skills) { Write-Host "    $($ext.provides.skills) skills" }
    }

    if ($ext.tags) {
        Write-Host ""
        Write-Host "  Tags: $($ext.tags -join ', ')" -ForegroundColor DarkGray
    }

    Write-Host ""
    Write-Host "  Repository:  $($ext.repository)" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  Install: pforge ext add $($ext.id)" -ForegroundColor Green
}

function Invoke-ExtInstall([string[]]$args_) {
    if (-not $args_ -or $args_.Count -eq 0) {
        Write-Host "ERROR: Extension path required." -ForegroundColor Red
        Write-Host "  Usage: pforge ext install <path-to-extension>" -ForegroundColor Yellow
        exit 1
    }

    $extPath = $args_[0]
    if (-not (Test-Path $extPath)) {
        $extPath = Join-Path $RepoRoot $extPath
    }

    $manifestPath = Join-Path $extPath "extension.json"
    if (-not (Test-Path $manifestPath)) {
        Write-Host "ERROR: extension.json not found in $extPath" -ForegroundColor Red
        exit 1
    }

    $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
    $extName = $manifest.name

    Write-ManualSteps "ext install" @(
        "Copy extension folder to .forge/extensions/$extName/"
        "Copy files from instructions/ → .github/instructions/"
        "Copy files from agents/ → .github/agents/"
        "Copy files from prompts/ → .github/prompts/"
    )

    # Copy extension to .forge/extensions/
    $destDir = Join-Path $RepoRoot ".forge/extensions/$extName"
    if (-not (Test-Path $destDir)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    Copy-Item -Path "$extPath/*" -Destination $destDir -Recurse -Force
    Write-Host "COPIED   extension to $destDir" -ForegroundColor Green

    # Install files
    $fileTypes = @(
        @{ Key = 'instructions'; Dest = '.github/instructions' }
        @{ Key = 'agents';       Dest = '.github/agents' }
        @{ Key = 'prompts';      Dest = '.github/prompts' }
    )

    foreach ($ft in $fileTypes) {
        $srcDir = Join-Path $destDir $ft.Key
        if (Test-Path $srcDir) {
            $destBase = Join-Path $RepoRoot $ft.Dest
            if (-not (Test-Path $destBase)) {
                New-Item -ItemType Directory -Path $destBase -Force | Out-Null
            }
            Get-ChildItem -Path $srcDir -File | ForEach-Object {
                $dst = Join-Path $destBase $_.Name
                if (-not (Test-Path $dst)) {
                    Copy-Item $_.FullName $dst
                    Write-Host "  INSTALL  $($ft.Dest)/$($_.Name)" -ForegroundColor Green
                }
                else {
                    Write-Host "  SKIP     $($ft.Dest)/$($_.Name) (exists)" -ForegroundColor Yellow
                }
            }
        }
    }

    # Merge MCP server config if extension declares one
    if ($manifest.files.mcp) {
        $mcpSrc = Join-Path $destDir $manifest.files.mcp
        if (Test-Path $mcpSrc) {
            $mcpDst = Join-Path $RepoRoot ".vscode/mcp.json"
            $mcpSrcJson = Get-Content $mcpSrc -Raw | ConvertFrom-Json

            if (Test-Path $mcpDst) {
                # Merge: add new servers without overwriting existing ones
                $mcpDstJson = Get-Content $mcpDst -Raw | ConvertFrom-Json
                if (-not $mcpDstJson.servers) {
                    $mcpDstJson | Add-Member -NotePropertyName 'servers' -NotePropertyValue ([PSCustomObject]@{}) -Force
                }
                foreach ($serverName in $mcpSrcJson.servers.PSObject.Properties.Name) {
                    if (-not $mcpDstJson.servers.PSObject.Properties[$serverName]) {
                        $mcpDstJson.servers | Add-Member -NotePropertyName $serverName -NotePropertyValue $mcpSrcJson.servers.$serverName -Force
                        Write-Host "  MERGE  .vscode/mcp.json → added '$serverName' server" -ForegroundColor Green
                    }
                    else {
                        Write-Host "  SKIP   .vscode/mcp.json → '$serverName' server already exists" -ForegroundColor Yellow
                    }
                }
                Write-Utf8File $mcpDst ($mcpDstJson | ConvertTo-Json -Depth 10)
            }
            else {
                # No existing mcp.json — just copy it
                $vscodeDir = Join-Path $RepoRoot ".vscode"
                if (-not (Test-Path $vscodeDir)) {
                    New-Item -ItemType Directory -Path $vscodeDir -Force | Out-Null
                }
                Copy-Item $mcpSrc $mcpDst
                Write-Host "  CREATE .vscode/mcp.json" -ForegroundColor Green
            }
        }
    }

    # Update extensions.json
    $extJsonPath = Join-Path $RepoRoot ".forge/extensions/extensions.json"
    if (Test-Path $extJsonPath) {
        $extJson = Get-Content $extJsonPath -Raw | ConvertFrom-Json
    }
    else {
        $extJson = [PSCustomObject]@{
            description = "Installed Plan Forge extensions"
            version     = "1.0.0"
            extensions  = @()
        }
    }

    $existing = $extJson.extensions | Where-Object { $_.name -eq $extName }
    if (-not $existing) {
        $entry = [PSCustomObject]@{
            name          = $extName
            version       = $manifest.version
            installedDate = (Get-Date -Format 'yyyy-MM-dd')
        }
        $extJson.extensions = @($extJson.extensions) + $entry
        Write-Utf8File $extJsonPath ($extJson | ConvertTo-Json -Depth 5)
    }

    Write-Host ""
    Write-Host "Extension '$extName' installed." -ForegroundColor Green
}

function Invoke-ExtList {
    Write-ManualSteps "ext list" @(
        "Open .forge/extensions/extensions.json"
        "Review the extensions array"
    )

    $extJsonPath = Join-Path $RepoRoot ".forge/extensions/extensions.json"
    if (-not (Test-Path $extJsonPath)) {
        Write-Host "No extensions installed." -ForegroundColor Yellow
        return
    }

    $extJson = Get-Content $extJsonPath -Raw | ConvertFrom-Json
    if (-not $extJson.extensions -or $extJson.extensions.Count -eq 0) {
        Write-Host "No extensions installed." -ForegroundColor Yellow
        return
    }

    Write-Host ""
    Write-Host "Installed Extensions:" -ForegroundColor Cyan
    Write-Host "─────────────────────" -ForegroundColor DarkGray
    foreach ($ext in $extJson.extensions) {
        Write-Host "  $($ext.name) v$($ext.version)  (installed $($ext.installedDate))" -ForegroundColor White
    }
    Write-Host ""
}

function Invoke-ExtRemove([string[]]$args_) {
    if (-not $args_ -or $args_.Count -eq 0) {
        Write-Host "ERROR: Extension name required." -ForegroundColor Red
        Write-Host "  Usage: pforge ext remove <name>" -ForegroundColor Yellow
        exit 1
    }

    $extName = $args_[0]
    $forceFlag = $args_ -contains '--force'

    Write-ManualSteps "ext remove" @(
        "Remove extension files from .github/instructions/, .github/agents/, .github/prompts/"
        "Delete .forge/extensions/$extName/"
        "Update .forge/extensions/extensions.json"
    )

    # Read manifest to know which files to remove
    $extDir = Join-Path $RepoRoot ".forge/extensions/$extName"
    $manifestPath = Join-Path $extDir "extension.json"
    if (-not (Test-Path $manifestPath)) {
        Write-Host "ERROR: Extension '$extName' not found." -ForegroundColor Red
        exit 1
    }

    if (-not $forceFlag) {
        $confirm = Read-Host "Remove extension '$extName'? (y/N)"
        if ($confirm -notin @('y', 'Y', 'yes')) {
            Write-Host "Cancelled." -ForegroundColor Yellow
            return
        }
    }

    $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json

    # Remove installed files
    $fileTypes = @(
        @{ Key = 'instructions'; Dest = '.github/instructions' }
        @{ Key = 'agents';       Dest = '.github/agents' }
        @{ Key = 'prompts';      Dest = '.github/prompts' }
    )

    foreach ($ft in $fileTypes) {
        if ($manifest.files.PSObject.Properties[$ft.Key]) {
            foreach ($fileName in $manifest.files.($ft.Key)) {
                $filePath = Join-Path $RepoRoot "$($ft.Dest)/$fileName"
                if (Test-Path $filePath) {
                    Remove-Item $filePath
                    Write-Host "  REMOVE  $($ft.Dest)/$fileName" -ForegroundColor Red
                }
            }
        }
    }

    # Remove extension directory
    Remove-Item $extDir -Recurse -Force
    Write-Host "  REMOVE  .forge/extensions/$extName/" -ForegroundColor Red

    # Update extensions.json
    $extJsonPath = Join-Path $RepoRoot ".forge/extensions/extensions.json"
    if (Test-Path $extJsonPath) {
        $extJson = Get-Content $extJsonPath -Raw | ConvertFrom-Json
        $extJson.extensions = @($extJson.extensions | Where-Object { $_.name -ne $extName })
        Write-Utf8File $extJsonPath ($extJson | ConvertTo-Json -Depth 5)
    }

    Write-Host ""
    Write-Host "Extension '$extName' removed." -ForegroundColor Green
}

function Invoke-ExtPublish([string[]]$args_) {
    if (-not $args_ -or $args_.Count -eq 0) {
        Write-Host "ERROR: Extension path required." -ForegroundColor Red
        Write-Host "  Usage: pforge ext publish <path-to-extension>" -ForegroundColor Yellow
        exit 1
    }

    $extPath = $args_[0]
    if (-not (Test-Path $extPath)) {
        $extPath = Join-Path $RepoRoot $extPath
    }

    $manifestPath = Join-Path $extPath "extension.json"
    if (-not (Test-Path $manifestPath)) {
        Write-Host "ERROR: extension.json not found in $extPath" -ForegroundColor Red
        exit 1
    }

    $manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json

    # Validate required fields
    $required = @('name', 'version', 'description', 'author')
    foreach ($field in $required) {
        if (-not $manifest.$field) {
            Write-Host "ERROR: extension.json is missing required field: '$field'" -ForegroundColor Red
            exit 1
        }
    }

    $extId = $manifest.name
    $now   = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ssZ')

    # Count artifact files from the extension's subdirectories
    $countDir = {
        param($subDir)
        $dir = Join-Path $extPath $subDir
        if (Test-Path $dir) { @(Get-ChildItem -Path $dir -File -ErrorAction SilentlyContinue).Count } else { 0 }
    }

    $instructionCount = & $countDir 'instructions'
    $agentCount       = & $countDir 'agents'
    $promptCount      = & $countDir 'prompts'
    $skillCount       = & $countDir 'skills'

    # Fall back to manifest.files arrays when directories are absent
    if ($instructionCount -eq 0 -and $manifest.files.instructions) { $instructionCount = @($manifest.files.instructions).Count }
    if ($agentCount       -eq 0 -and $manifest.files.agents)       { $agentCount       = @($manifest.files.agents).Count }
    if ($promptCount      -eq 0 -and $manifest.files.prompts)      { $promptCount      = @($manifest.files.prompts).Count }

    $minVersion = if ($manifest.minTemplateVersion) { $manifest.minTemplateVersion } else { "1.2.0" }
    if ($minVersion -notmatch '>=') { $minVersion = ">=$minVersion" }

    $repoUrl = if ($manifest.repository) { $manifest.repository } else { "https://github.com/<you>/<your-extension>" }

    $catalogEntry = [ordered]@{
        name               = if ($manifest.displayName) { $manifest.displayName } else { $extId }
        id                 = $extId
        description        = $manifest.description
        author             = $manifest.author
        version            = $manifest.version
        download_url       = if ($manifest.download_url) { $manifest.download_url } else { "$repoUrl/archive/refs/tags/v$($manifest.version).zip" }
        repository         = $repoUrl
        license            = if ($manifest.license) { $manifest.license } else { "MIT" }
        category           = if ($manifest.category) { $manifest.category } else { "code" }
        effect             = if ($manifest.effect) { $manifest.effect } else { "Read+Write" }
        requires           = [ordered]@{ planforge_version = $minVersion }
        provides           = [ordered]@{
            instructions = $instructionCount
            agents       = $agentCount
            prompts      = $promptCount
            skills       = $skillCount
        }
        tags               = if ($manifest.tags) { $manifest.tags } else { @() }
        speckit_compatible = if ($null -ne $manifest.speckit_compatible) { $manifest.speckit_compatible } else { $false }
        verified           = $false
        created_at         = $now
        updated_at         = $now
    }

    $jsonEntry = $catalogEntry | ConvertTo-Json -Depth 5

    # Build Spec Kit-compatible entry
    $speckitRules  = if ($manifest.files.instructions) { @($manifest.files.instructions) } else { @() }
    $speckitAgents = if ($manifest.files.agents)       { @($manifest.files.agents) }       else { @() }
    $speckitEntry  = [ordered]@{
        name        = $extId
        version     = $manifest.version
        description = $manifest.description
        files       = [ordered]@{
            rules  = $speckitRules
            agents = $speckitAgents
        }
    }
    $speckitJson = $speckitEntry | ConvertTo-Json -Depth 5

    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║  Publishing: $extId" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Plan Forge Catalog Entry:" -ForegroundColor Yellow
    Write-Host "─────────────────────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "Add to extensions/catalog.json in a fork of srnichols/plan-forge:" -ForegroundColor White
    Write-Host ""
    Write-Host """$extId"": $jsonEntry" -ForegroundColor White
    Write-Host ""
    Write-Host "Spec Kit Catalog Entry:" -ForegroundColor Yellow
    Write-Host "─────────────────────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "Add to your Spec Kit extensions.json:" -ForegroundColor White
    Write-Host ""
    Write-Host $speckitJson -ForegroundColor White
    Write-Host ""
    Write-Host "─────────────────────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "Next steps to publish:" -ForegroundColor Cyan
    Write-Host "  1. Fork   https://github.com/srnichols/plan-forge" -ForegroundColor White
    Write-Host "  2. Edit   extensions/catalog.json — add the Plan Forge entry above" -ForegroundColor White
    Write-Host "  3. Open PR with title: feat(catalog): add $extId" -ForegroundColor White
    Write-Host "  4. Link to your extension's repository in the PR description" -ForegroundColor White
    Write-Host "  5. If Spec Kit compatible, add the Spec Kit entry to your Spec Kit extensions.json" -ForegroundColor White
    Write-Host ""
    Write-Host "See extensions/PUBLISHING.md for full submission guidelines." -ForegroundColor DarkGray
}

# ─── Command: sweep ────────────────────────────────────────────────────
function Invoke-Sweep {
    Write-ManualSteps "sweep" @(
        "Search code files for: TODO, FIXME, HACK, stub, placeholder, mock data, will be replaced"
        "Review each finding and resolve or document"
    )

    Write-Host ""
    Write-Host "Completeness Sweep — scanning for deferred-work markers:" -ForegroundColor Cyan
    Write-Host "─────────────────────────────────────────────────────────" -ForegroundColor DarkGray

    $patterns = @('TODO', 'FIXME', 'HACK', 'will be replaced', 'placeholder', 'stub', 'mock data', 'Simulate', 'Seed with sample')
    $patternRegex = ($patterns | ForEach-Object { [regex]::Escape($_) }) -join '|'

    $codeExtensions = @('*.cs', '*.ts', '*.tsx', '*.js', '*.jsx', '*.py', '*.go', '*.java', '*.kt', '*.rb', '*.rs', '*.sql', '*.sh', '*.ps1')
    $total = 0
    $frameworkTotal = 0
    $fwCategories = @{ TODO = 0; FIXME = 0; HACK = 0; placeholder = 0; stub = 0; other = 0 }

    foreach ($ext in $codeExtensions) {
        Get-ChildItem -Path $RepoRoot -Filter $ext -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notmatch '(node_modules|bin|obj|dist|\.git|vendor|__pycache__)' } |
            ForEach-Object {
                $findings = Select-String -Path $_.FullName -Pattern $patternRegex -CaseSensitive:$false
                $relPath = $_.FullName.Substring($RepoRoot.Length + 1)
                $isFramework = $relPath -match '^(pforge-(mcp|sdk|master)[/\\]|pforge\.(ps1|sh)$|setup\.(ps1|sh)$|validate-setup\.(ps1|sh)$)'
                foreach ($m in $findings) {
                    $relDisplay = $m.Path.Substring($RepoRoot.Length + 1)
                    if ($isFramework) {
                        $frameworkTotal++
                        $line = $m.Line
                        if ($line -match '\bTODO\b') { $fwCategories['TODO']++ }
                        elseif ($line -match '\bFIXME\b') { $fwCategories['FIXME']++ }
                        elseif ($line -match '\bHACK\b') { $fwCategories['HACK']++ }
                        elseif ($line -match 'placeholder') { $fwCategories['placeholder']++ }
                        elseif ($line -match 'stub') { $fwCategories['stub']++ }
                        else { $fwCategories['other']++ }
                    } else {
                        Write-Host "  $relDisplay`:$($m.LineNumber): $($m.Line.Trim())" -ForegroundColor Yellow
                        $total++
                    }
                }
            }
    }

    Write-Host ""
    if ($total -eq 0) {
        Write-Host "SWEEP CLEAN — zero deferred-work markers found in app code." -ForegroundColor Green
    }
    else {
        Write-Host "FOUND $total deferred-work marker(s) in app code. Resolve before Step 5 (Review Gate)." -ForegroundColor Red
    }
    if ($frameworkTotal -gt 0) {
        $breakdown = ($fwCategories.GetEnumerator() | Where-Object { $_.Value -gt 0 } | ForEach-Object { "$($_.Key): $($_.Value)" }) -join ', '
        Write-Host "  ($frameworkTotal marker(s) in framework code — $breakdown)" -ForegroundColor DarkGray
    }
}

# ─── Plan scope hints (shared by diff + analyze) ───────────────────────
# Backticked hints from every "## <Heading>" section of a plan, each section
# stopping at the next heading. The previous pattern lacked (?m), so "^" never
# matched mid-file and the section ran to EOF — every later slice scope became
# a "forbidden" path (meta-bugs #283, #286). Only single-token hints with a
# letter or digit can name a path; prose such as "git push --force" or "*" is
# ignored. Twin of pforge.sh plan_section_hints and the check-forbidden hooks.
function Get-PlanSectionHints([string]$PlanContent, [string]$Heading) {
    $pattern = '(?m)^#{2,6}[ \t]+' + [regex]::Escape($Heading) + '(?!\w)[^\n]*\n([\s\S]*?)(?=^#{2,6}[ \t]|\z)'
    $hints = @()
    foreach ($section in [regex]::Matches($PlanContent, $pattern)) {
        foreach ($token in [regex]::Matches($section.Groups[1].Value, '`([^`\r\n]+)`')) {
            $hint = $token.Groups[1].Value.Trim()
            if ($hint -match '[A-Za-z0-9]' -and $hint -notmatch '\s') { $hints += $hint }
        }
    }
    return , $hints
}

# Plan path hints are literal text with "*" as the only wildcard; -like also
# read "[...]" as a character class, so a backticked "[parallel-safe]" tag
# matched nearly every path (meta-bug #286). A bare word (letters, digits,
# "_", "-") matches only a whole path segment, so prose tokens such as `true`
# or `0` cannot match arbitrary paths.
function Test-PlanPathHint([string]$File, [string]$Hint) {
    $normalizedHint = $Hint -replace '\\', '/'
    if ($normalizedHint -match '^[A-Za-z0-9_-]+$') {
        $pattern = '(^|/)' + $normalizedHint + '($|/)'
    } else {
        $pattern = [regex]::Escape($normalizedHint) -replace '\\\*', '.*'
    }
    return [regex]::IsMatch(($File -replace '\\', '/'), $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

# Verdict for one changed file: forbidden (with the matching hint), in-scope,
# or unplanned. A plan without In Scope hints allows every non-forbidden file.
function Get-PlanScopeVerdict([string]$File, [string[]]$ForbiddenHints, [string[]]$InScopeHints) {
    foreach ($hint in $ForbiddenHints) {
        if (Test-PlanPathHint $File $hint) { return @{ Verdict = 'forbidden'; Hint = $hint } }
    }
    if ($InScopeHints.Count -eq 0) { return @{ Verdict = 'in-scope' } }
    foreach ($hint in $InScopeHints) {
        if (Test-PlanPathHint $File $hint) { return @{ Verdict = 'in-scope' } }
    }
    return @{ Verdict = 'unplanned' }
}

# ─── Command: diff ─────────────────────────────────────────────────────
function Invoke-Diff {
    if (-not $Arguments -or $Arguments.Count -eq 0) {
        Write-Host "ERROR: Plan file required." -ForegroundColor Red
        Write-Host "  Usage: pforge diff <plan-file>" -ForegroundColor Yellow
        exit 1
    }

    $planFile = $Arguments[0]
    if (-not (Test-Path $planFile)) {
        $planFile = Join-Path $RepoRoot $planFile
    }
    if (-not (Test-Path $planFile)) {
        Write-Host "ERROR: Plan file not found: $($Arguments[0])" -ForegroundColor Red
        exit 1
    }

    Write-ManualSteps "diff" @(
        "Run: git diff --name-only"
        "Compare changed files against plan's In Scope and Forbidden Actions sections"
    )

    # Get changed files (temporarily lower ErrorActionPreference so git CRLF warnings don't throw)
    $savedEAP = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $changedFiles = @()
    $changedFiles += (git diff --name-only 2>&1 | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
    $changedFiles += (git diff --cached --name-only 2>&1 | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
    $ErrorActionPreference = $savedEAP
    $changedFiles = $changedFiles | Sort-Object -Unique | Where-Object { $_ }

    if ($changedFiles.Count -eq 0) {
        Write-Host "No changed files detected." -ForegroundColor Yellow
        return
    }

    $planContent = Get-Content -LiteralPath $planFile -Raw
    $inScopePaths = Get-PlanSectionHints $planContent 'In Scope'
    $forbiddenPaths = Get-PlanSectionHints $planContent 'Forbidden Actions'

    Write-Host ""
    Write-Host "Scope Drift Check — $($changedFiles.Count) changed file(s) vs plan:" -ForegroundColor Cyan
    Write-Host "───────────────────────────────────────────────────────────" -ForegroundColor DarkGray

    $violations = 0
    $outOfScope = 0

    foreach ($file in $changedFiles) {
        $verdict = Get-PlanScopeVerdict $file $forbiddenPaths $inScopePaths
        switch ($verdict.Verdict) {
            'forbidden' {
                Write-Host "  🔴 FORBIDDEN  $file  (matches: $($verdict.Hint))" -ForegroundColor Red
                $violations++
            }
            'in-scope' { Write-Host "  ✅ IN SCOPE   $file" -ForegroundColor Green }
            default {
                Write-Host "  🟡 UNPLANNED  $file  (not in Scope Contract)" -ForegroundColor Yellow
                $outOfScope++
            }
        }
    }

    Write-Host ""
    if ($violations -gt 0) {
        Write-Host "DRIFT DETECTED — $violations forbidden file(s) touched." -ForegroundColor Red
        exit 1
    }
    elseif ($outOfScope -gt 0) {
        Write-Host "POTENTIAL DRIFT — $outOfScope file(s) not in Scope Contract. May need amendment." -ForegroundColor Yellow
    }
    else {
        Write-Host "ALL CHANGES IN SCOPE — no drift detected." -ForegroundColor Green
    }
}

# ─── Command: update ───────────────────────────────────────────────────
# ─── Update guard (#280) ──────────────────────────────────────────────
# Guidance files (instructions, prompts, agents, skills, hooks, automations, runbooks) go
# through pforge-mcp/update-guard.mjs from the update source. It replaces only
# files the project has not changed, keeps customized ones (saving the new
# version under .forge/update-pending/), and renders setup's placeholders.
$script:GuidancePathPattern = '^(\.github/(prompts|instructions|agents|skills|hooks|automations)/|docs/plans/)'

function Select-GuidedFiles([object[]]$Items, [string]$SourceRoot, [string]$ProjectRoot) {
    foreach ($item in $Items) {
        if (-not $item.Dst.StartsWith($ProjectRoot, [StringComparison]::OrdinalIgnoreCase)) { continue }
        if (-not $item.Src.StartsWith($SourceRoot, [StringComparison]::OrdinalIgnoreCase)) { continue }
        $dstRel = $item.Dst.Substring($ProjectRoot.Length).TrimStart('\', '/').Replace('\', '/')
        if ($dstRel -notmatch $script:GuidancePathPattern) { continue }
        $item.Guided = $true
        $item.DstRel = $dstRel
        $item.SrcRel = $item.Src.Substring($SourceRoot.Length).TrimStart('\', '/').Replace('\', '/')
        $item
    }
}

# The guard to use: the source's copy (its index knows the newest shipped
# versions), else the project's installed copy (e.g. when the source is an older
# release). $null when Node or both copies are missing; update then compares
# guidance files byte for byte, as releases before the guard did.
function Resolve-UpdateGuard([string]$SourceRoot, [string]$ProjectRoot) {
    if (-not (Get-Command node -ErrorAction SilentlyContinue)) { return $null }
    foreach ($root in @($SourceRoot, $ProjectRoot)) {
        $guard = Join-Path $root 'pforge-mcp/update-guard.mjs'
        if ((Test-Path $guard) -and (Test-Path (Join-Path $root 'pforge-mcp/shipped-guidance-hashes.json'))) { return $guard }
    }
    return $null
}

# #280: updaters before the guard copied guidance files with setup's
# placeholders unrendered. Such a file matches the source byte for byte, so a
# hash compare alone never offers it again; while the guard is active, a
# guidance Markdown file that still holds a placeholder .forge.json can fill
# is offered too, and the guard renders it (or keeps it, if it was edited).
function Test-UpdateNeeded([string]$Src, [string]$Dst) {
    if ((Get-FileHash $Src -Algorithm SHA256).Hash -ne (Get-FileHash $Dst -Algorithm SHA256).Hash) { return $true }
    if (-not $script:FillablePlaceholders -or -not $Dst.EndsWith('.md', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    if (-not $Dst.StartsWith($RepoRoot, [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $rel = $Dst.Substring($RepoRoot.Length).TrimStart('\', '/').Replace('\', '/')
    if ($rel -notmatch $script:GuidancePathPattern) { return $false }
    $text = [IO.File]::ReadAllText($Dst)
    foreach ($token in $script:FillablePlaceholders) { if ($text.Contains($token)) { return $true } }
    return $false
}

# Removes the release tarball and extract dir that 'update --from-github' downloaded,
# unless --keep-cache (#298). The paths live in $script: scope because the nested
# Fetch-GitHubSource helper sets them.
# Add missing modelRouting / hooks defaults to .forge.json (pforge-mcp/migrate-forge-config.mjs,
# shared with pforge.sh). Idempotent, so it also runs when the install is already current.
# The JSON result of a Node helper run with 2>&1: the last line starting with "{",
# or the last line when there is none (so an error message still surfaces). Node
# can print deprecation warnings after the JSON, which made -Last 1 read a warning.
function Select-LastJsonLine {
    param([Parameter(ValueFromPipeline)] $Line)
    begin { $last = $null; $json = $null }
    process {
        $text = "$Line"
        $last = $text
        if ($text -match '^\s*\{') { $json = $text }
    }
    end { if ($null -ne $json) { $json } else { $last } }
}

function Invoke-ForgeConfigMigration([string]$ProjectRoot, [string]$SourceRoot) {
    $migrator = @((Join-Path $ProjectRoot "pforge-mcp/migrate-forge-config.mjs"), (Join-Path $SourceRoot "pforge-mcp/migrate-forge-config.mjs")) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $migrator) { return }
    foreach ($key in @(& node $migrator --project $ProjectRoot 2>$null)) {
        if ($key) { Write-Host "  ✅ Added $key to .forge.json" -ForegroundColor Green }
    }
}

function Clear-GitHubUpdateCache([switch]$KeepCache) {
    if (-not $script:ghTarball) { return }
    if ($KeepCache) {
        Write-Host "  Cache preserved (--keep-cache): $script:ghTarball" -ForegroundColor DarkGray
        return
    }
    $removed = $false
    foreach ($path in @($script:ghTarball, $script:ghExtractDir)) {
        if ($path -and (Test-Path $path)) { Remove-Item -Recurse -Force $path; $removed = $true }
    }
    if ($removed) { Write-Host "  Cleaned up cache files." -ForegroundColor DarkGray }
}

function Invoke-UpdateGuard([string]$Guard, [string]$Mode, [object[]]$Items, [string]$SourceRoot, [string]$ProjectRoot, [switch]$OverwriteCustomized) {
    $list = [IO.Path]::GetTempFileName()
    try {
        $lines = ($Items | ForEach-Object { "$($_.SrcRel)`t$($_.DstRel)" }) -join "`n"
        [IO.File]::WriteAllText($list, "$lines`n", [Text.UTF8Encoding]::new($false))
        $guardArgs = @($Guard, $Mode, '--source', $SourceRoot, '--project', $ProjectRoot, '--list', $list)
        if ($OverwriteCustomized) { $guardArgs += '--overwrite-customized' }
        # stdout only: under Windows PowerShell 5.1, merging a native command's
        # stderr with 2>&1 throws when $ErrorActionPreference is Stop.
        $out = & node @guardArgs
        if ($LASTEXITCODE -ne 0) { throw "update guard failed with exit code $LASTEXITCODE" }
        $result = [ordered]@{}
        foreach ($line in @($out)) {
            $parts = "$line" -split "`t"
            if ($parts.Count -ge 2) { $result[$parts[1]] = @{ Action = $parts[0]; Detail = $(if ($parts.Count -ge 3) { $parts[2] } else { '' }) } }
        }
        return $result
    } finally {
        Remove-Item $list -ErrorAction SilentlyContinue
    }
}

# Runs `npm install` for a package and says what happened. A native command's non-zero exit does not throw, so
# the try/catch this replaces reported every failed install as complete (#420). The status is read from
# $LASTEXITCODE, and the end of npm's own output says why it failed. Under 'Stop', Windows PowerShell 5.1 turns
# the first line a native command writes to stderr into a terminating error, which would report an install
# that only warned as failed and keep all but one line of the reason, so npm runs under 'Continue' here.
# npm runs inside the package: `npm install --prefix <dir>` installs the package in the current directory into
# <dir>, which added a file: dependency on that directory to the package.json, or failed outright where the
# current directory has no package.json (#422). The caller's directory is restored by name: Push-Location
# puts the current directory on the location stack before it tries to move, so a package directory that is
# missing would leave an entry behind for the caller's own Pop-Location to find.
function Install-NpmDependencies([string]$PackageDir, [string]$Label) {
    $ErrorActionPreference = 'Continue'
    $output = @()
    $exitCode = 0
    $global:LASTEXITCODE = 0
    $origin = (Get-Location).Path
    try {
        Set-Location -LiteralPath $PackageDir -ErrorAction Stop
        $output = @(& npm install --loglevel=error 2>&1)
        $exitCode = $LASTEXITCODE
    } catch {
        $output = @($_.Exception.Message)
        $exitCode = 1
    } finally {
        Set-Location -LiteralPath $origin
    }
    if ($exitCode -eq 0) {
        Write-Host "  ✅ npm install complete" -ForegroundColor Green
        return
    }
    Write-Host "  ⚠️  npm install failed (exit $exitCode) — run manually: cd $Label && npm install" -ForegroundColor Yellow
    foreach ($line in @($output | Select-Object -Last 8)) { Write-Host "     $line" -ForegroundColor DarkGray }
}

# Installs the dependencies of one framework package (pforge-mcp or pforge-master) in a project, when it has a
# package.json. Update runs it for a package whose files it changed, and with --force for both even when it
# changed none. It used to return before the install whenever every file was current, so a project whose
# dependencies were wrong for another reason, such as a file: link an older installer left or an install that
# failed, was never repaired. Self-update's second pass runs with --force, so it could not repair it either (#428).
function Install-FrameworkDependencies([string]$ProjectRoot, [string]$Package) {
    $packageDir = Join-Path $ProjectRoot $Package
    if (-not (Test-Path (Join-Path $packageDir "package.json"))) { return }
    $heading = if ($Package -eq 'pforge-mcp') { 'MCP' } else { $Package }
    Write-Host ""
    Write-Host "Installing $heading dependencies..." -ForegroundColor DarkCyan
    Install-NpmDependencies $packageDir $Package
}

# A framework package that has a package.json and no node_modules is what a failed install leaves behind. Update
# does not install when nothing changed, so it says how to.
function Write-MissingDependencyHint([string]$ProjectRoot) {
    foreach ($package in @('pforge-mcp', 'pforge-master')) {
        $packageDir = Join-Path $ProjectRoot $package
        if ((Test-Path (Join-Path $packageDir "package.json")) -and -not (Test-Path (Join-Path $packageDir "node_modules"))) {
            Write-Host "  ⚠️  $package has no node_modules. Run 'pforge update --force' to install it, or: cd $package; npm install" -ForegroundColor Yellow
        }
    }
}

# Where the release keeps a guidance file the project has, in the order update-plan.mjs offers it (#443): the active
# preset's copy, shared, the shared skills (they sit in presets/shared/skills, not in .github/skills), templates, and
# only then the source root's own .github, which is this repository's working copy and not what projects receive.
# pforge.sh does the same in _pf_guidance_source.
function Get-GuidanceSourceCandidates([string]$SourcePath, [string]$DstRel, [string[]]$Presets) {
    $candidates = @()
    foreach ($p in @($Presets | Where-Object { $_ -ne 'custom' })) {
        $candidates += (Join-Path $SourcePath "presets/$p/$DstRel")
    }
    $candidates += (Join-Path $SourcePath "presets/shared/$DstRel")
    if ($DstRel -like '.github/skills/*') {
        $candidates += (Join-Path $SourcePath ('presets/shared/skills/' + $DstRel.Substring('.github/skills/'.Length)))
    }
    $candidates += (Join-Path $SourcePath "templates/$DstRel")
    $candidates += (Join-Path $SourcePath $DstRel)
    return $candidates
}

function Invoke-Update {
    Write-ManualSteps "update" @(
        "Clone/pull the latest Plan Forge template repo"
        "Compare .forge.json templateVersion with the source VERSION"
        "Copy updated framework files (prompts, agents, skills, hooks, runbook)"
        "Skip files that don't exist in the target (user hasn't adopted that feature)"
        "Never overwrite copilot-instructions.md, project-profile, project-principles, or plan files"
    )

    $dryRun = $Arguments -contains '--dry-run' -or $Arguments -contains '--check'
    $forceUpdate = $Arguments -contains '--force'
    # --yes only answers the confirmation prompt; --force also re-applies the same version.
    $autoYes = $Arguments -contains '--yes' -or $Arguments -contains '-y'
    $overwriteCustomized = $Arguments -contains '--overwrite-customized'
    $fromGitHub = $Arguments -contains '--from-github'
    $keepCache = $Arguments -contains '--keep-cache'
    # Read by Invoke-SelfUpdate: whether files were applied, and what the second pass needs.
    $script:UpdateApplied = $false
    $script:UpdateWrapperChanged = $false
    $script:UpdateSourceDir = $null

    # Parse --tag <value>
    $ghTag = $null
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        if ($Arguments[$i] -eq '--tag' -and ($i + 1) -lt $Arguments.Count) {
            $ghTag = $Arguments[$i + 1]
            break
        }
    }

    # ─── --from-github path ──────────────────────────────────────
    $sourcePath = $null
    $script:ghExtractDir = $null
    $script:ghTarball = $null
    $script:ghResolvedTag = $null
    $script:ghSha256 = $null
    $script:ghSizeBytes = $null

    # Helper: fetch + extract tarball for a resolved tag, returns source path.
    function Fetch-GitHubSource {
        param([string]$RequestedTag)
        $nodeHelper = Join-Path $RepoRoot "pforge-mcp/update-from-github.mjs"
        if (-not (Test-Path $nodeHelper)) {
            Write-Host "ERROR: Node helper not found at $nodeHelper" -ForegroundColor Red
            Write-Host "  Ensure pforge-mcp/update-from-github.mjs exists." -ForegroundColor Yellow
            exit 1
        }

        Write-Host "Resolving release tag from GitHub..." -ForegroundColor DarkCyan
        $tagArgs = @("resolve-tag")
        if ($RequestedTag) { $tagArgs += @("--tag", $RequestedTag) }
        $tagResult = & node $nodeHelper @tagArgs 2>&1 | Select-LastJsonLine
        try { $tagJson = $tagResult | ConvertFrom-Json } catch {
            Write-Host "ERROR: Failed to parse tag resolution output: $tagResult" -ForegroundColor Red
            exit 1
        }
        if (-not $tagJson.ok) {
            Write-Host "ERROR: $($tagJson.code) — $($tagJson.message)" -ForegroundColor Red
            exit 1
        }
        $resolvedTag = $tagJson.tag
        Write-Host "  Tag: $resolvedTag" -ForegroundColor White

        # Drift warning — source repo has a newer tag than the latest Release
        if ($tagJson.warning -and $tagJson.warning.message) {
            Write-Host ""
            Write-Host "WARNING: Release/tag drift detected" -ForegroundColor Yellow
            Write-Host "  $($tagJson.warning.message)" -ForegroundColor Yellow
            Write-Host ""
        }

        Write-Host "Downloading release tarball..." -ForegroundColor DarkCyan
        $dlArgs = @("download", "--tag", $resolvedTag, "--project-dir", $RepoRoot)
        $dlResult = & node $nodeHelper @dlArgs 2>&1 | Select-LastJsonLine
        try { $dlJson = $dlResult | ConvertFrom-Json } catch {
            Write-Host "ERROR: Failed to parse download output: $dlResult" -ForegroundColor Red
            exit 1
        }
        if (-not $dlJson.ok) {
            Write-Host "ERROR: $($dlJson.code) — $($dlJson.message)" -ForegroundColor Red
            exit 1
        }
        $script:ghTarball = $dlJson.path
        $script:ghResolvedTag = $resolvedTag
        $script:ghSha256 = $dlJson.sha256
        $script:ghSizeBytes = $dlJson.sizeBytes
        Write-Host "  Downloaded: $($dlJson.path) ($($dlJson.sizeBytes) bytes)" -ForegroundColor White
        Write-Host "  SHA-256: $($dlJson.sha256)" -ForegroundColor DarkGray

        $safeName = $resolvedTag -replace '[^a-zA-Z0-9._-]', '_'
        $script:ghExtractDir = Join-Path (Split-Path $script:ghTarball -Parent) "update-$safeName"
        if (Test-Path $script:ghExtractDir) { Remove-Item -Recurse -Force $script:ghExtractDir }
        New-Item -ItemType Directory -Path $script:ghExtractDir -Force | Out-Null

        Write-Host "Extracting tarball..." -ForegroundColor DarkCyan
        try {
            & tar xzf $script:ghTarball -C $script:ghExtractDir 2>&1
            if ($LASTEXITCODE -ne 0) {
                Write-Host "ERROR: tar extraction failed (exit code $LASTEXITCODE)." -ForegroundColor Red
                Write-Host "  Ensure 'tar' is available (Windows 10+ includes tar.exe)." -ForegroundColor Yellow
                exit 1
            }
        } catch {
            Write-Host "ERROR: ERR_NO_TAR — tar not found." -ForegroundColor Red
            Write-Host "  Windows 10+ ships tar.exe. Ensure it is on your PATH." -ForegroundColor Yellow
            exit 1
        }

        $topDirs = Get-ChildItem -Path $script:ghExtractDir -Directory
        if ($topDirs.Count -ge 1) {
            $result = $topDirs[0].FullName
        } else {
            $result = $script:ghExtractDir
        }
        Write-Host "  Extracted to: $result" -ForegroundColor White
        Write-Host ""
        return $result
    }

    if ($fromGitHub) {
        $sourcePath = Fetch-GitHubSource -RequestedTag $ghTag
    } else {
        # ─── Locate source (positional path → preference → sibling → github fallback) ──
        foreach ($arg in $Arguments) {
            if ($arg -notlike '--*' -and (Test-Path $arg)) {
                $sourcePath = (Resolve-Path $arg).Path
                break
            }
        }

        # v2.56.0 — read updateSource preference from .forge.json (auto | github-tags | local-sibling)
        $updateSourcePref = "auto"
        $prefConfigPath = Join-Path $RepoRoot ".forge.json"
        if (Test-Path $prefConfigPath) {
            try {
                $prefConfig = Get-Content $prefConfigPath -Raw | ConvertFrom-Json
                if ($prefConfig.updateSource) {
                    $prefVal = [string]$prefConfig.updateSource
                    if ($prefVal -in @("auto", "github-tags", "local-sibling")) {
                        $updateSourcePref = $prefVal
                    }
                }
            } catch { /* malformed config → default to auto */ }
        }

        # Find sibling clone (if any)
        $siblingPath = $null
        if (-not $sourcePath) {
            $candidates = @(
                (Join-Path (Split-Path $RepoRoot -Parent) "plan-forge"),
                (Join-Path (Split-Path $RepoRoot -Parent) "Plan-Forge")
            )
            foreach ($c in $candidates) {
                if (Test-Path (Join-Path $c "VERSION")) { $siblingPath = $c; break }
            }
        }

        if (-not $sourcePath) {
            switch ($updateSourcePref) {
                "github-tags" {
                    # Team-pinned: always use GitHub, ignore sibling
                    if ($siblingPath) {
                        Write-Host "  Note: updateSource='github-tags' — ignoring sibling clone at $siblingPath" -ForegroundColor DarkGray
                    }
                    Write-Host "  Using GitHub tagged release (updateSource='github-tags')" -ForegroundColor DarkCyan
                    $fromGitHub = $true
                }
                "local-sibling" {
                    # Contributor-pinned: sibling or bust
                    if ($siblingPath) {
                        $sourcePath = $siblingPath
                    } else {
                        Write-Host "ERROR: updateSource='local-sibling' but no sibling clone found." -ForegroundColor Red
                        Write-Host "  Change '.forge.json' updateSource to 'auto' or 'github-tags', or clone:" -ForegroundColor Yellow
                        Write-Host "    git clone https://github.com/srnichols/plan-forge.git ../plan-forge" -ForegroundColor Yellow
                        exit 1
                    }
                }
                default {
                    # Auto mode — prefer the source with the newer STABLE release
                    if ($siblingPath) {
                        $siblingVer = $null
                        try { $siblingVer = (Get-Content (Join-Path $siblingPath "VERSION") -Raw).Trim() } catch { Write-Verbose "Could not read sibling VERSION at ${siblingPath}: $($_.Exception.Message)" }
                        $siblingIsDev = $siblingVer -match '-dev\b'

                        # Fetch latest tag via node helper (cached 24h in .forge/update-check.json)
                        $latestTagVer = $null
                        $nodeHelperProbe = Join-Path $RepoRoot "pforge-mcp/update-from-github.mjs"
                        if (Test-Path $nodeHelperProbe) {
                            try {
                                $tagProbe = & node $nodeHelperProbe resolve-tag 2>&1 | Select-LastJsonLine
                                $tagProbeJson = $tagProbe | ConvertFrom-Json
                                if ($tagProbeJson.ok -and $tagProbeJson.tag) {
                                    $latestTagVer = ($tagProbeJson.tag -replace '^v', '').Trim()
                                }
                            } catch { /* network down or helper missing → fall back to sibling */ }
                        }

                        if ($latestTagVer -and $siblingIsDev) {
                            # Sibling is on master (-dev). If the latest tag is a clean release, prefer it.
                            Write-Host "  Note: sibling clone is on -dev ($siblingVer); latest tagged release is v$latestTagVer" -ForegroundColor DarkGray
                            Write-Host "  Using GitHub tagged release (set updateSource='local-sibling' in .forge.json to always use sibling)" -ForegroundColor DarkCyan
                            $fromGitHub = $true
                        } elseif ($latestTagVer -and $siblingVer) {
                            # Both clean. Compare — use whichever is newer (ties go to sibling for speed).
                            $nodeCmp = Join-Path $RepoRoot "pforge-mcp/update-check.mjs"
                            $cmpResult = 0
                            if (Test-Path $nodeCmp) {
                                try {
                                    $cmpStr = & node -e "import('$($nodeCmp -replace '\\', '/')').then(m=>{console.log(m.compareVersions('$siblingVer','$latestTagVer'))})" 2>$null | Select-Object -Last 1
                                    $cmpResult = [int]$cmpStr
                                } catch { $cmpResult = 0 }
                            }
                            if ($cmpResult -lt 0) {
                                Write-Host "  Note: sibling clone (v$siblingVer) is behind latest tag (v$latestTagVer)" -ForegroundColor DarkGray
                                Write-Host "  Using GitHub tagged release (run 'git pull' in $siblingPath to dogfood master)" -ForegroundColor DarkCyan
                                $fromGitHub = $true
                            } else {
                                $sourcePath = $siblingPath
                            }
                        } else {
                            # No network / helper missing → use sibling
                            $sourcePath = $siblingPath
                        }
                    } else {
                        # No sibling at all → auto-fallback to GitHub (v2.56.0: was an error before)
                        Write-Host "  No sibling clone found — using GitHub tagged release" -ForegroundColor DarkCyan
                        $fromGitHub = $true
                    }
                }
            }
        }

        # If auto mode flipped us to GitHub, fetch + extract the tarball now.
        if (-not $sourcePath -and $fromGitHub) {
            $sourcePath = Fetch-GitHubSource -RequestedTag $ghTag
        }

        if (-not $sourcePath) {
            Write-Host "ERROR: Plan Forge source not found." -ForegroundColor Red
            Write-Host "  Provide the path to your Plan Forge clone:" -ForegroundColor Yellow
            Write-Host "    .\pforge.ps1 update C:\path\to\plan-forge" -ForegroundColor Yellow
            Write-Host "  Or use --from-github to download from GitHub:" -ForegroundColor Yellow
            Write-Host "    .\pforge.ps1 update --from-github" -ForegroundColor Yellow
            Write-Host "  Or clone it next to your project:" -ForegroundColor Yellow
            Write-Host "    git clone https://github.com/srnichols/plan-forge.git ../plan-forge" -ForegroundColor Yellow
            exit 1
        }
    }

    # ─── Read versions ───────────────────────────────────────────
    $sourceVersion = (Get-Content (Join-Path $sourcePath "VERSION") -Raw).Trim()
    $configPath = Join-Path $RepoRoot ".forge.json"
    $currentVersion = "unknown"
    $currentPreset = $null
    $presetNote = ""

    if (Test-Path $configPath) {
        $config = Get-Content $configPath -Raw | ConvertFrom-Json
        $currentVersion = $config.templateVersion
        $currentPreset = $config.preset
    }
    # No .forge.json (or no preset in it): detect the stack like setup -AutoDetect,
    # rather than assuming "custom" and replacing stack guidance with shared copies.
    if (-not $currentPreset) {
        $currentPreset = "custom"
        $detector = @((Join-Path $sourcePath "pforge-mcp/detect-preset.mjs"), (Join-Path $RepoRoot "pforge-mcp/detect-preset.mjs")) | Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($detector) {
            $detected = (& node $detector --project $RepoRoot --fields 2>$null | Select-Object -Last 1)
            if ($detected -match '^([\w-]+)\|(.*)$') {
                $currentPreset = $Matches[1]
                $presetNote = if ($Matches[2]) { " (detected from $($Matches[2]); add ""preset"": ""$($Matches[1])"" to .forge.json to pin it)" } else { " (no .forge.json preset and no stack markers found)" }
            }
        }
    }

    # v2.53.1 — refuse to install a '-dev' source over a clean install.
    # Catches the "local sibling clone on master" case where `pforge update`
    # would otherwise drag a consumer onto unreleased dev bytes.
    $allowDev = $Arguments -contains '--allow-dev'
    $sourceIsDev = $sourceVersion -match '-dev\b'
    $currentIsDev = ($currentVersion -match '-dev\b') -or ($currentVersion -eq 'unknown')
    if ($sourceIsDev -and -not $currentIsDev -and -not $allowDev) {
        Write-Host ""
        Write-Host "REFUSED: source VERSION '$sourceVersion' is a '-dev' build." -ForegroundColor Red
        Write-Host "  Your current install (v$currentVersion) is a clean release —" -ForegroundColor Yellow
        Write-Host "  installing this source would downgrade you into unreleased code." -ForegroundColor Yellow
        Write-Host ""
        Write-Host "  Most likely cause: your source path points to a local clone" -ForegroundColor DarkGray
        Write-Host "    on master. Use 'pforge self-update' instead — it always" -ForegroundColor DarkGray
        Write-Host "    pulls the latest tagged release from GitHub." -ForegroundColor DarkGray
        Write-Host ""
        Write-Host "  Override (not recommended): re-run with --allow-dev" -ForegroundColor DarkGray
        Clear-GitHubUpdateCache -KeepCache:$keepCache
        exit 1
    }

    Write-Host ""
    Write-Host "Plan Forge Update" -ForegroundColor Cyan
    Write-Host "─────────────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host "  Source:   $sourcePath" -ForegroundColor White
    Write-Host "  Current:  v$currentVersion" -ForegroundColor White
    Write-Host "  Latest:   v$sourceVersion" -ForegroundColor White
    Write-Host "  Preset:   $currentPreset$presetNote" -ForegroundColor White
    Write-Host ""

    if ($currentVersion -eq $sourceVersion -and -not $forceUpdate) {
        Write-Host "Already up to date (v$currentVersion). Use --force to re-apply." -ForegroundColor Green
        Write-MissingDependencyHint $RepoRoot
        if (-not $dryRun) { Invoke-ForgeConfigMigration -ProjectRoot $RepoRoot -SourceRoot $sourcePath }
        Clear-GitHubUpdateCache -KeepCache:$keepCache
        return
    }

    # ─── Delegate scan to update-plan.mjs (#299, Phase-UPDATE-CORE) ───────
    # NEVER UPDATE: User-customized files
    $neverUpdate = @(
        ".github/copilot-instructions.md",
        ".github/instructions/project-profile.instructions.md",
        ".github/instructions/project-principles.instructions.md",
        "docs/plans/DEPLOYMENT-ROADMAP.md",
        "docs/plans/PROJECT-PRINCIPLES.md",
        "AGENTS.md",
        ".forge.json"
    )

    # #280: resolve the update guard before scanning, so guidance files are
    # offered only when the guard can keep the project's edits.
    $updateGuard = Resolve-UpdateGuard -SourceRoot $sourcePath -ProjectRoot $RepoRoot

    # Normalise preset: .forge.json may store a single string or a comma-separated list
    $presets = @()
    if ($currentPreset -is [System.Array]) {
        $presets = $currentPreset
    } elseif ($currentPreset -match ',') {
        $presets = $currentPreset -split ',' | ForEach-Object { $_.Trim() }
    } else {
        $presets = @($currentPreset)
    }

    # #299: the category-by-category scan now lives in one place — update-plan.mjs
    # — so both shells see identical UPDATE/NEW classification for every category.
    $updatePlanScript = Join-Path $sourcePath "pforge-mcp/update-plan.mjs"
    if (-not (Test-Path $updatePlanScript)) {
        Write-Host "ERROR: The update source doesn't have pforge-mcp/update-plan.mjs." -ForegroundColor Red
        Write-Host "  This source predates the version of pforge.ps1 you're running." -ForegroundColor Yellow
        Write-Host "  Run 'pforge self-update', or point --from-github at a newer release." -ForegroundColor Yellow
        Clear-GitHubUpdateCache -KeepCache:$keepCache
        exit 1
    }

    $planArgs = @($updatePlanScript, "plan", "--source", $sourcePath, "--project", $RepoRoot, "--presets", ($presets -join ','), "--json", "--removals")
    # Capture stdout only — merging stderr (2>&1) can interleave with stdout on
    # Windows PowerShell 5.1 and corrupt the JSON (see Invoke-UpdateGuard).
    $planJsonLines = @(& node @planArgs)
    if ($LASTEXITCODE -ne 0) {
        Write-Host "ERROR: update-plan.mjs failed (exit code $LASTEXITCODE):" -ForegroundColor Red
        foreach ($line in $planJsonLines) { if ($line) { Write-Host "  $line" -ForegroundColor Yellow } }
        Clear-GitHubUpdateCache -KeepCache:$keepCache
        exit 1
    }
    try {
        $plan = ($planJsonLines -join "`n") | ConvertFrom-Json
    } catch {
        Write-Host "ERROR: Could not parse update-plan.mjs JSON output." -ForegroundColor Red
        Clear-GitHubUpdateCache -KeepCache:$keepCache
        exit 1
    }

    # Map operations back into $updates / $newFiles, matching the shape the
    # confirm/apply/guard/pending machinery below already expects.
    $updates = @()
    $newFiles = @()
    # Package files the release no longer ships; moved to .forge/update-backups/ on apply.
    $removals = @()
    foreach ($op in @($plan.operations)) {
        if (-not $op) { continue }
        if ($op.action -eq 'remove') { $removals += $op.dst; continue }
        $entry = @{
            Src    = Join-Path $sourcePath $op.src
            Dst    = Join-Path $RepoRoot $op.dst
            Name   = $op.dst
            # Guided only when a guard can apply it; without one, guidance files
            # are replaced when they differ, as releases before the guard did.
            Guided = ([bool]$op.guided -and [bool]$updateGuard)
            DstRel = $op.dst
            SrcRel = $op.src
        }
        if ($op.action -eq 'new') { $newFiles += $entry } else { $updates += $entry }
    }

    # ─── Recover KEEP candidates update-plan.mjs's scan already excludes ──
    # `guidedEntry()` classifies during the scan itself and drops "customized"
    # (hand-edited) files from `operations` entirely — there's no byte for the
    # operator to see "you changed it" unless we re-probe guidance files the
    # project already has that the plan didn't offer.
    $keptCandidatesList = [System.Collections.Generic.List[object]]::new()
    if ($updateGuard) {
        $offeredDst = @{}
        foreach ($op in @($plan.operations)) { if ($op) { $offeredDst[$op.dst] = $true } }
        foreach ($dir in @('.github/prompts', '.github/instructions', '.github/agents', '.github/skills', '.github/hooks', 'docs/plans')) {
            $dstDir = Join-Path $RepoRoot $dir
            if (-not (Test-Path $dstDir)) { continue }
            Get-ChildItem -Path $dstDir -File -Recurse | ForEach-Object {
                $dstRel = $_.FullName.Substring($RepoRoot.Length).TrimStart('\', '/').Replace('\', '/')
                if ($offeredDst.ContainsKey($dstRel) -or $neverUpdate -contains $dstRel) { return }
                $srcFile = Get-GuidanceSourceCandidates $sourcePath $dstRel $presets | Where-Object { Test-Path $_ } | Select-Object -First 1
                if (-not $srcFile) { return }
                $srcRel = $srcFile.Substring($sourcePath.Length).TrimStart('\', '/').Replace('\', '/')
                $keptCandidatesList.Add(@{ Src = $srcFile; Dst = $_.FullName; Name = $dstRel; Guided = $true; DstRel = $dstRel; SrcRel = $srcRel })
            }
        }
    }
    $keptCandidates = @($keptCandidatesList)

    # ─── Guard pass: split guided files into update vs. keep-customized ───
    $kept = @()
    $guided = @(@($updates + $newFiles) | Where-Object { $_.Guided })
    $guardCandidates = @($guided + $keptCandidates)
    if ($guardCandidates.Count -gt 0 -and -not $updateGuard) {
        Write-Host "  Update guard not available (needs Node and pforge-mcp/update-guard.mjs); guidance files are replaced when they differ." -ForegroundColor DarkGray
    }
    if ($guardCandidates.Count -gt 0 -and $updateGuard) {
        $guardPlan = Invoke-UpdateGuard -Guard $updateGuard -Mode plan -Items $guardCandidates -SourceRoot $sourcePath -ProjectRoot $RepoRoot
        $updates = @($updates | Where-Object { -not $_.Guided -or $guardPlan[$_.DstRel].Action -eq 'update' })
        $newFiles = @($newFiles | Where-Object { -not $_.Guided -or $guardPlan[$_.DstRel].Action -eq 'new' })
        $kept = @($guardCandidates | Where-Object { $guardPlan[$_.DstRel].Action -eq 'customized' })
        if ($overwriteCustomized -and $kept.Count -gt 0) {
            foreach ($k in $kept) { $k.Name = "$($k.Name) (customized; your version is backed up first)" }
            $updates = @($updates + $kept)
            $kept = @()
        }
    }

    # ─── Report ───────────────────────────────────────────────────
    if ($updates.Count -eq 0 -and $newFiles.Count -eq 0 -and $removals.Count -eq 0 -and $kept.Count -eq 0 -and $currentVersion -eq $sourceVersion) {
        Write-Host "All framework files are up to date." -ForegroundColor Green
        # Nothing to copy means the release is installed; self-update reads this.
        if (-not $dryRun) { $script:UpdateApplied = $true }
        if (-not $dryRun) { Invoke-ForgeConfigMigration -ProjectRoot $RepoRoot -SourceRoot $sourcePath }
        # The dependencies are installed with --force even though no file changed (#428). Without it, update returned
        # above, where the missing-dependency hint is printed.
        if ($forceUpdate -and -not $dryRun) {
            Install-FrameworkDependencies -ProjectRoot $RepoRoot -Package 'pforge-mcp'
            Install-FrameworkDependencies -ProjectRoot $RepoRoot -Package 'pforge-master'
        }
        Clear-GitHubUpdateCache -KeepCache:$keepCache
        return
    }

    Write-Host "Changes found:" -ForegroundColor Yellow
    foreach ($u in $updates) {
        Write-Host "  UPDATE  $($u.Name)" -ForegroundColor Cyan
    }
    foreach ($n in $newFiles) {
        Write-Host "  NEW     $($n.Name)" -ForegroundColor Green
    }
    foreach ($r in $removals) {
        Write-Host "  REMOVE  $r" -ForegroundColor Magenta
    }
    if ($removals.Count -gt 0) {
        Write-Host "  Removed files are no longer part of Plan Forge; each is kept under .forge/update-backups/." -ForegroundColor DarkGray
    }
    foreach ($k in $kept) {
        Write-Host "  KEEP    $($k.Name) (you changed it; the new version goes to .forge/update-pending/$($k.DstRel))" -ForegroundColor Yellow
    }
    if ($kept.Count -gt 0) {
        Write-Host "  After updating, compare and merge with 'pforge pending', or use --overwrite-customized to replace kept files (each is backed up under .forge/update-backups/)." -ForegroundColor DarkGray
    }
    Write-Host ""
    Write-Host "Protected (never updated):" -ForegroundColor DarkGray
    Write-Host "  .github/copilot-instructions.md, project-profile, project-principles," -ForegroundColor DarkGray
    Write-Host "  DEPLOYMENT-ROADMAP.md, AGENTS.md, plan files, .forge.json" -ForegroundColor DarkGray
    Write-Host ""

    if ($dryRun) {
        Write-Host "DRY RUN — no files were changed." -ForegroundColor Yellow
        Clear-GitHubUpdateCache -KeepCache:$keepCache
        return
    }

    # ─── Confirm ──────────────────────────────────────────────────
    if (-not $forceUpdate -and -not $autoYes) {
        $removalNote = if ($removals.Count -gt 0) { " and remove $($removals.Count) old files" } else { "" }
        $confirm = Read-Host "Apply $($updates.Count) updates and $($newFiles.Count) new files$removalNote? [y/N] (use --yes to skip this prompt)"
        if ($confirm -notin @('y', 'Y', 'yes', 'Yes')) {
            Write-Host "Cancelled." -ForegroundColor Yellow
            Clear-GitHubUpdateCache -KeepCache:$keepCache
            return
        }
    }

    # ─── Apply ────────────────────────────────────────────────────
    # Issue #177: track whether the running wrapper script (pforge.ps1) is
    # itself among the updates. If yes, the in-memory copy of this script
    # is now stale — warn the operator to re-invoke any subsequent command.
    $wrapperSelfUpdated = $false
    foreach ($u in @($updates | Where-Object { -not $_.Guided })) {
        if ($u.Name -in @("pforge.ps1", "pforge.sh")) { $wrapperSelfUpdated = $true }
        Copy-Item -Path $u.Src -Destination $u.Dst -Force
        Write-Host "  ✅ Updated $($u.Name)" -ForegroundColor Green
    }
    foreach ($n in @($newFiles | Where-Object { -not $_.Guided })) {
        $parentDir = Split-Path $n.Dst -Parent
        if (-not (Test-Path $parentDir)) { New-Item -ItemType Directory -Path $parentDir -Force | Out-Null }
        Copy-Item -Path $n.Src -Destination $n.Dst
        Write-Host "  ✅ Added $($n.Name)" -ForegroundColor Green
    }
    if ($removals.Count -gt 0) {
        $removals -join "`n" | & node $updatePlanScript remove --project $RepoRoot
    }
    $guidedToApply = @(@($updates + $newFiles) | Where-Object { $_.Guided }) + $kept
    if ($guidedToApply.Count -gt 0) {
        $applied = Invoke-UpdateGuard -Guard $updateGuard -Mode apply -Items $guidedToApply -SourceRoot $sourcePath -ProjectRoot $RepoRoot -OverwriteCustomized:$overwriteCustomized
        foreach ($rel in $applied.Keys) {
            $r = $applied[$rel]
            switch ($r.Action) {
                'added'     { Write-Host "  ✅ Added $rel" -ForegroundColor Green }
                'updated'   {
                    # A package.json that kept ranges the project raised says which (#435).
                    $note = if ($r.Detail) { " ($($r.Detail))" } else { '' }
                    Write-Host "  ✅ Updated $rel$note" -ForegroundColor Green
                }
                'overwrote' { Write-Host "  ✅ Updated $rel (your version backed up to $($r.Detail))" -ForegroundColor Green }
                'kept'      { Write-Host "  📝 Kept $rel (customized); new version saved to $($r.Detail)" -ForegroundColor Yellow }
            }
        }
    }

    # ─── Update .forge.json version + migrate new fields ─────────
    if (Test-Path $configPath) {
        $config = Get-Content $configPath -Raw | ConvertFrom-Json
        $config.templateVersion = $sourceVersion

        Write-Utf8File $configPath ($config | ConvertTo-Json -Depth 10)
        Write-Host "  ✅ Updated .forge.json templateVersion to $sourceVersion" -ForegroundColor Green

        # Add missing modelRouting / hooks defaults. Shared with pforge.sh (#299).
        Invoke-ForgeConfigMigration -ProjectRoot $RepoRoot -SourceRoot $sourcePath
    }

    # ─── Create docs/plans/auto/ if missing (v2.29+) ─────────────
    $autoPlansDir = Join-Path $RepoRoot "docs/plans/auto"
    if (-not (Test-Path $autoPlansDir)) {
        New-Item -ItemType Directory -Path $autoPlansDir -Force | Out-Null
        $autoReadme = Join-Path $autoPlansDir "README.md"
        Write-Utf8File $autoReadme @"
# Auto-Generated Plans

This directory contains plans auto-generated by LiveGuard tools (e.g. ``forge_fix_proposal``).

Files in this directory (except this README) are gitignored — they are runtime artifacts, not source-controlled plans.
"@
        Write-Host "  ✅ Created docs/plans/auto/" -ForegroundColor Green
    }

    # ─── Refresh consumer .gitignore managed block (Issue #211) ───────
    Update-PlanForgeGitignore -RepoRoot $RepoRoot

    Write-Host ""
    Write-Host "Update complete: v$currentVersion → v$sourceVersion" -ForegroundColor Green
    Write-Host "Run 'pforge check' to validate the updated setup." -ForegroundColor DarkGray
    $script:UpdateApplied = $true
    $script:UpdateWrapperChanged = $wrapperSelfUpdated
    $script:UpdateSourceDir = $sourcePath

    # Issue #177: when the wrapper itself was updated, the running PowerShell
    # session is still executing the OLD code. Subsequent commands will use
    # the NEW wrapper, but anything the operator does in this session won't.
    if ($wrapperSelfUpdated) {
        Write-Host ""
        Write-Host "⚠  The pforge CLI wrapper was updated in place." -ForegroundColor Yellow
        Write-Host "   This session is still running the OLD wrapper code." -ForegroundColor Yellow
        Write-Host "   Open a NEW terminal before running additional pforge commands." -ForegroundColor Yellow
    }

    # v2.53.1 — invalidate version caches so smith/dashboard pick up fresh state.
    # Prevents stale "update available" banners after a successful heal.
    foreach ($cacheFile in @(".forge/version-check.json", ".forge/install-health.json")) {
        $cachePath = Join-Path $RepoRoot $cacheFile
        if (Test-Path $cachePath) {
            try { Remove-Item -Force $cachePath -ErrorAction SilentlyContinue } catch { Write-Verbose "Could not remove stale cache ${cachePath}: $($_.Exception.Message)" }
        }
    }
    # Write a fresh update-check.json so the next check returns isNewer=false
    # without hitting the network (Fix A — self-update invalidates cache).
    try {
        $freshCacheScript = @"
import { writeFreshCache } from './pforge-mcp/update-check.mjs';
writeFreshCache(process.argv[1], process.argv[2]);
"@
        & node --input-type=module -e $freshCacheScript $RepoRoot $sourceVersion 2>&1 | Out-Null
    } catch {
        Write-Verbose "Could not write fresh update-check cache (best-effort): $($_.Exception.Message)"
    }

    # Auto-install MCP dependencies if MCP files were updated.
    # Bugs B & C fix: wrap both in @() so a single-hashtable $updates or
    # $newFiles doesn't unwrap into a bare hashtable (which triggers either
    # "hash table can only be added to another hash table" or, worse, a
    # hashtable-merge with a 'Name' key collision).
    $mcpUpdated = @(@($updates) + @($newFiles) | Where-Object { $_.Name -like "pforge-mcp/*" })
    # With --force the dependencies are installed even when no file of the package changed (#428).
    if ($mcpUpdated -or $forceUpdate) {
        Install-FrameworkDependencies -ProjectRoot $RepoRoot -Package 'pforge-mcp'
    }
    if ($mcpUpdated) {
        # Detect if MCP server is running and advise restart
        try {
            $null = Invoke-RestMethod -Uri "http://localhost:3100/api/status" -Method GET -TimeoutSec 2 -ErrorAction Stop
            Write-Host ""
            Write-Host "⚠️  MCP server is running on port 3100 — restart it to pick up changes." -ForegroundColor Yellow
            Write-Host "  Stop the current server, then: node pforge-mcp/server.mjs" -ForegroundColor Yellow
        } catch {
            # Not running — no action needed
        }
    }

    # Auto-install pforge-master dependencies if its files were updated.
    # pforge-master declares @modelcontextprotocol/sdk + ws as runtime deps,
    # so missing node_modules breaks the forge-master-chat MCP stdio server.
    $fmUpdated = @(@($updates) + @($newFiles) | Where-Object { $_.Name -like "pforge-master/*" })
    if ($fmUpdated -or $forceUpdate) {
        Install-FrameworkDependencies -ProjectRoot $RepoRoot -Package 'pforge-master'
    }

    # Check if CLI itself was updated — inform user
    $cliUpdated = @(@($updates) + @($newFiles) | Where-Object { $_.Name -eq 'pforge.ps1' -or $_.Name -eq 'pforge.sh' })
    if ($cliUpdated) {
        Write-Host ""
        Write-Host "ℹ️  CLI scripts (pforge.ps1/pforge.sh) were updated." -ForegroundColor Cyan
        Write-Host "  The new version is already on disk. No restart needed." -ForegroundColor DarkGray
    }

    # Bootstrap nudge: when SDK or Forge-Master files are NEW (not just updated)
    # AND the wrapper was self-updated, the consumer was almost certainly on a
    # pre-v3.19 wrapper that didn't know to copy these subpackages. The current
    # run *did* copy them (the new loop is in the on-disk source we extracted),
    # but in pathological cases (interrupted run, partial copy) a second invocation
    # is the safest heal. Issue #177-style advisory, scoped to subpackage adds.
    $newSubpkgFiles = @(@($newFiles) | Where-Object { $_.Name -like "pforge-sdk/*" -or $_.Name -like "pforge-master/*" })
    if ($newSubpkgFiles -and $wrapperSelfUpdated) {
        Write-Host ""
        Write-Host "ℹ️  Newly added: pforge-sdk and/or pforge-master subpackages ($($newSubpkgFiles.Count) file(s))." -ForegroundColor Cyan
        Write-Host "  These weren't shipped to consumers before v3.19.0. Run 'pforge smith' to confirm," -ForegroundColor DarkGray
        Write-Host "  or 'pforge self-update' once more if anything still validates missing." -ForegroundColor DarkGray
    }

    # ─── --from-github: audit log + cleanup ──────────────────────
    if ($fromGitHub -and -not $dryRun) {
        $filesChanged = ($updates.Count + $newFiles.Count)
        $auditEntry = @{
            tag = $script:ghResolvedTag
            sha256 = $script:ghSha256
            sizeBytes = $script:ghSizeBytes
            source = "manual"
            filesChanged = $filesChanged
            outcome = "success"
        } | ConvertTo-Json -Compress
        $auditEntry | & node (Join-Path $RepoRoot "pforge-mcp/update-from-github.mjs") audit --project-dir $RepoRoot 2>&1 | Out-Null
    }
    if ($fromGitHub) { Clear-GitHubUpdateCache -KeepCache:$keepCache }
}

# ─── Command: analyze ──────────────────────────────────────────────────
# Dependency and build-output directories never hold the project's own tests.
$script:AnalyzeSkipDirs = @('node_modules', 'bin', 'obj', 'dist', '.git', 'vendor')

# Walks $Root without descending into $script:AnalyzeSkipDirs. Get-ChildItem -Recurse
# enumerated every bin/obj/node_modules file before filtering, so analyze timed out
# on a .NET solution (meta-bug #319). Hidden entries and reparse points are skipped,
# matching Get-ChildItem -Recurse without -Force / -FollowSymlink.
function Get-AnalyzeFiles {
    param([string]$Root, [string[]]$NamePatterns = @())
    $skipAttrs = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::ReparsePoint
    $pending = [System.Collections.Generic.Stack[System.IO.DirectoryInfo]]::new()
    $pending.Push([System.IO.DirectoryInfo]::new($Root))
    while ($pending.Count -gt 0) {
        $dir = $pending.Pop()
        try { $entries = @($dir.EnumerateFileSystemInfos()) } catch { continue }
        foreach ($entry in $entries) {
            if ($entry.Attributes -band $skipAttrs) { continue }
            if ($entry -is [System.IO.DirectoryInfo]) {
                if ($script:AnalyzeSkipDirs -notcontains $entry.Name) { $pending.Push($entry) }
                continue
            }
            if ($NamePatterns.Count -eq 0) { $entry; continue }
            foreach ($pattern in $NamePatterns) {
                if ($entry.Name -like $pattern) { $entry; break }
            }
        }
    }
}

# The MUST criteria that no test file matches, in plan order. A criterion is tested when
# some test file contains at least two of its first three words longer than four
# characters. Each test file is read once, however many criteria go unmatched: reading
# every file again for every unmatched criterion took 72 s on a large worktree and
# timed the MCP wrapper out (meta-bug #351).
function Get-UntestedMustCriteria {
    param([string[]]$Criteria, $TestFiles)
    $pending = [System.Collections.Generic.List[object]]::new()
    for ($i = 0; $i -lt $Criteria.Count; $i++) {
        # Extract key terms from the criterion for fuzzy matching
        $keywords = @($Criteria[$i] -replace '[^\w\s]', '' -split '\s+' | Where-Object { $_.Length -gt 4 } | Select-Object -First 3)
        $pending.Add([pscustomobject]@{ Index = $i; Keywords = $keywords })
    }
    $tested = @{}
    foreach ($tf in $TestFiles) {
        if ($pending.Count -eq 0) { break }
        # -LiteralPath: on Windows PowerShell 5.1 a "[id]" route directory made -Path a
        # wildcard, which hid the provider's -Raw parameter and aborted analyze (meta-bug #284).
        $testContent = Get-Content -LiteralPath $tf.FullName -Raw -ErrorAction SilentlyContinue
        if (-not $testContent) { continue }
        for ($p = $pending.Count - 1; $p -ge 0; $p--) {
            $matchCount = 0
            foreach ($keyword in $pending[$p].Keywords) { if ($testContent -match $keyword) { $matchCount++ } }
            if ($matchCount -ge 2) { $tested[$pending[$p].Index] = $true; $pending.RemoveAt($p) }
        }
    }
    for ($i = 0; $i -lt $Criteria.Count; $i++) {
        if (-not $tested.ContainsKey($i)) { $Criteria[$i] }
    }
}

# The text of each execution slice, one string per slice: from its "## / ### / #### Slice N" heading to the
# next heading of the same or a higher level. Deeper headings stay inside it, and a line inside a code fence
# is never a heading. The Acceptance Criteria section is not a slice, which is what lets a criterion go
# untraced (meta-bug #389).
function Get-AnalyzeSliceTexts {
    param([string]$PlanContent)
    $slices = [System.Collections.Generic.List[string]]::new()
    $current = $null
    $currentDepth = 0
    $inFence = $false
    foreach ($line in ($PlanContent -split "`r?`n")) {
        if ($line -match '^\s*(```|~~~)') {
            $inFence = -not $inFence
            if ($null -ne $current) { [void]$current.AppendLine($line) }
            continue
        }
        if ($inFence) {
            if ($null -ne $current) { [void]$current.AppendLine($line) }
            continue
        }
        $depth = 0
        if ($line -match '^(#+)\s') { $depth = $Matches[1].Length }
        if ([regex]::IsMatch($line, '^#{2,4}\s+Slice\s+\d+\b')) {
            if ($null -ne $current) { $slices.Add($current.ToString()) }
            $current = [System.Text.StringBuilder]::new()
            $currentDepth = $depth
            [void]$current.AppendLine($line)
        }
        elseif ($null -ne $current -and $depth -gt 0 -and $depth -le $currentDepth) {
            $slices.Add($current.ToString())
            $current = $null
        }
        elseif ($null -ne $current) {
            [void]$current.AppendLine($line)
        }
    }
    if ($null -ne $current) { $slices.Add($current.ToString()) }
    $slices.ToArray()
}

# The criteria no slice refers to, in the order given. A slice refers to a criterion when it contains one of
# the criterion's significant words: the distinct words of more than four letters, digits or underscores,
# split at any other character and compared without regard to case, so `getPricing(model)` yields getpricing
# and model. A criterion with no such word has nothing to judge by and counts as traced. A criterion used to
# be searched for in the plan it was read from, so every one was found (meta-bug #389).
function Get-UntracedCriteria {
    param([string[]]$Criteria, [string[]]$SliceTexts)
    $texts = @($SliceTexts | ForEach-Object { $_.ToLowerInvariant() })
    foreach ($criterion in $Criteria) {
        $words = @([regex]::Split($criterion.ToLowerInvariant(), '[^a-z0-9_]+') | Where-Object { $_.Length -gt 4 } | Select-Object -Unique)
        if ($words.Count -eq 0) { continue }
        $traced = $false
        foreach ($text in $texts) {
            foreach ($word in $words) {
                if ($text.Contains($word)) { $traced = $true; break }
            }
            if ($traced) { break }
        }
        if (-not $traced) { $criterion }
    }
}

# Parses `analyze` / `diagnose` arguments. Flags may come before or after the target;
# the first non-flag token is the target. --models implies a quorum run.
function Get-AnalysisArgs {
    $parsed = @{ Target = $null; Mode = $null; Models = $null; Quorum = $false; Preset = $null }
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        $arg = [string]$Arguments[$i]
        if ($arg -eq '--quorum') { $parsed.Quorum = $true; continue }
        if ($arg -like '--quorum=*') { $parsed.Quorum = $true; $parsed.Preset = $arg.Substring('--quorum='.Length); continue }
        if ($arg -eq '--mode' -or $arg -eq '--models') {
            if (($i + 1) -ge $Arguments.Count) {
                Write-Host "ERROR: $arg requires a value." -ForegroundColor Red
                exit 1
            }
            $i++
            # From a PowerShell prompt an unquoted "m1,m2" binds as an array and arrives
            # space-joined in [string[]]$Arguments; model names never contain spaces.
            if ($arg -eq '--mode') { $parsed.Mode = [string]$Arguments[$i] } else { $parsed.Models = ([string]$Arguments[$i]).Trim() -replace '\s+', ','; $parsed.Quorum = $true }
            continue
        }
        if ($arg.StartsWith('--')) {
            Write-Host "ERROR: Unknown option '$arg'." -ForegroundColor Red
            exit 1
        }
        if (-not $parsed.Target) { $parsed.Target = $arg }
    }
    return $parsed
}

# Resolves a target relative to the current directory, then the repo root; exits 1 when missing.
function Resolve-AnalysisTarget([string]$Target, [string]$Label) {
    if (Test-Path -LiteralPath $Target) { return $Target }
    $fromRoot = Join-Path $RepoRoot $Target
    if (Test-Path -LiteralPath $fromRoot) { return $fromRoot }
    Write-Host "ERROR: $Label not found: $Target" -ForegroundColor Red
    exit 1
}

# Multi-model runs live in the orchestrator (pforge-mcp/orchestrator/analysis-cli.mjs),
# which validates --mode and the preset and writes .forge/analysis/<name>-<ts>.json.
function Invoke-AnalysisOrchestrator([string]$Command, [string]$Target, [hashtable]$Parsed) {
    $nodeArgs = @((Join-Path $RepoRoot 'pforge-mcp/orchestrator.mjs'), "--$Command", $Target)
    if ($Parsed.Mode)   { $nodeArgs += @('--mode', $Parsed.Mode) }
    if ($Parsed.Models) { $nodeArgs += @('--models', $Parsed.Models) }
    if ($Parsed.Preset) { $nodeArgs += @('--preset', $Parsed.Preset) }
    & node @nodeArgs
    exit $LASTEXITCODE
}

# ─── Command: diagnose ─────────────────────────────────────────────────
function Invoke-Diagnose {
    $parsed = Get-AnalysisArgs
    if (-not $parsed.Target) {
        Write-Host "ERROR: Source file required." -ForegroundColor Red
        Write-Host "  Usage: pforge diagnose <file> [--models m1,m2] [--quorum=<preset>]" -ForegroundColor Yellow
        Write-Host "  Example: pforge diagnose src/services/billing.ts" -ForegroundColor Yellow
        exit 1
    }
    if ($parsed.Mode) {
        Write-Host "ERROR: --mode applies to pforge analyze only." -ForegroundColor Red
        exit 1
    }
    $file = Resolve-AnalysisTarget $parsed.Target 'Source file'
    Write-ManualSteps "diagnose" @(
        "Send the file to each quorum model for an independent bug investigation"
        "Synthesize root causes and fixes with the reviewer model"
        "Save the report to .forge/analysis/diagnose-*"
    )
    Invoke-AnalysisOrchestrator 'diagnose' $file $parsed
}

function Invoke-Analyze {
    $parsed = Get-AnalysisArgs
    if (-not $parsed.Target) {
        Write-Host "ERROR: Plan file required." -ForegroundColor Red
        Write-Host "  Usage: pforge analyze <plan-file> [--quorum[=<preset>]] [--models m1,m2] [--mode plan|file]" -ForegroundColor Yellow
        Write-Host "  Example: pforge analyze docs/plans/Phase-1-AUTH-PLAN.md" -ForegroundColor Yellow
        exit 1
    }
    $planFile = Resolve-AnalysisTarget $parsed.Target 'Plan file'

    if ($parsed.Quorum) {
        Write-ManualSteps "analyze --quorum" @(
            "Send the plan or source file to each quorum model for an independent review"
            "Synthesize the reviews with the reviewer model"
            "Save the report to .forge/analysis/"
        )
        Invoke-AnalysisOrchestrator 'analyze' $planFile $parsed
    }

    # The scorer reads its target as a plan; a source file used to be scored as an empty
    # plan after a slow repo-wide scan (meta-bug #319). Mirrors resolveAnalyzeMode in
    # pforge-mcp/analyze-mode.mjs: .md/.markdown are plans unless --mode says otherwise.
    $analyzeMode = $parsed.Mode
    if (-not $analyzeMode) {
        $analyzeMode = if ([System.IO.Path]::GetExtension($planFile) -in @('.md', '.markdown')) { 'plan' } else { 'file' }
    }
    if ($analyzeMode -ne 'plan') {
        Write-Host "ERROR: pforge analyze scores plan files only; '$($parsed.Target)' was read as a source file (mode '$analyzeMode')." -ForegroundColor Red
        Write-Host "  For a code review, run: pforge analyze $($parsed.Target) --quorum   (multi-model; spends tokens)" -ForegroundColor Yellow
        Write-Host "  For a bug investigation, run: pforge diagnose $($parsed.Target)" -ForegroundColor Yellow
        Write-Host "  To score a Markdown file as a plan, pass --mode plan." -ForegroundColor Yellow
        exit 1
    }

    Write-ManualSteps "analyze" @(
        "Parse plan file for requirements, slices, validation gates, scope contract"
        "Cross-reference git changes against scope contract"
        "Match acceptance criteria against test files"
        "Score traceability, coverage, completeness, and gates"
    )

    $planContent = Get-Content -LiteralPath $planFile -Raw
    $planName = [System.IO.Path]::GetFileNameWithoutExtension($planFile)

    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║       Plan Forge — Analyze                                   ║" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Plan: $planName" -ForegroundColor Cyan
    Write-Host ""

    $scoreTrace = 0; $scoreMax_Trace = 25
    $scoreCoverage = 0; $scoreMax_Coverage = 25
    $scoreComplete = 0; $scoreMax_Complete = 25
    $scoreGates = 0; $scoreMax_Gates = 25

    # ═══════════════════════════════════════════════════════════════
    # 1. REQUIREMENT → SLICE TRACEABILITY
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Traceability:" -ForegroundColor Cyan

    # Extract MUST and SHOULD criteria. Only horizontal whitespace may sit around the marker and before the
    # text: \s also matches a newline, so a marker with nothing after its colon took the next line as its
    # text, which pforge.sh (it reads line by line) does not (meta-bug #407).
    $mustCriteria = [regex]::Matches($planContent, '(?m)^[ \t]*[-*][ \t]*\*\*MUST\*\*[: \t]+(.+)') | ForEach-Object { $_.Groups[1].Value.Trim() }
    $shouldCriteria = [regex]::Matches($planContent, '(?m)^[ \t]*[-*][ \t]*\*\*SHOULD\*\*[: \t]+(.+)') | ForEach-Object { $_.Groups[1].Value.Trim() }
    $allCriteria = @()
    if ($mustCriteria) { $allCriteria += $mustCriteria }
    if ($shouldCriteria) { $allCriteria += $shouldCriteria }

    # Fix 9: Also parse checkbox format as fallback criteria. A regex pre-check used to
    # skip this loop whenever the first line under the heading was a checkbox, which is
    # the layout the fallback exists for (meta-bug #387).
    if ($allCriteria.Count -eq 0) {
        $inAC = $false
        foreach ($line in $planContent -split "`n") {
            if ($line -match '(?i)## Acceptance Criteria') { $inAC = $true; continue }
            if ($inAC -and $line -match '^\s*---\s*$|^##\s') { break }
            if ($inAC -and $line -match '^\s*-\s*\[[ x]\]\s*(.+)') { $allCriteria += $Matches[1].Trim() }
        }
        if ($allCriteria.Count -gt 0) {
            $mustCriteria = $allCriteria  # Treat all checkboxes as MUST for scoring
        }
    }

    # Extract slice references — accept h2/h3/h4 headers to match the canonical
    # parser at pforge-mcp/orchestrator/plan-parser.mjs (/^#{2,4}\s+Slice\s+\d+\b/).
    # Slice titles commonly use an em-dash separator (### Slice N — Title); the
    # regex anchors on the leading digit so the separator is irrelevant.
    $sliceCount = ([regex]::Matches($planContent, '(?m)^#{2,4}\s+Slice\s+\d+\b')).Count

    if ($allCriteria.Count -gt 0) {
        # A criterion is traced when a slice refers to it. It used to be searched for in the plan it was read
        # from, which always matched (and any "Traces to:" in the plan matched every one), so this step scored
        # 25/25 whatever the slices said (meta-bug #389).
        $untracedCriteria = @(Get-UntracedCriteria -Criteria $allCriteria -SliceTexts @(Get-AnalyzeSliceTexts $planContent))
        $tracedCount = $allCriteria.Count - $untracedCriteria.Count
        Write-Host "  ✅ $($allCriteria.Count) acceptance criteria found ($($mustCriteria.Count) MUST, $($shouldCriteria.Count) SHOULD)" -ForegroundColor Green
        Write-Host "  ✅ $tracedCount/$($allCriteria.Count) acceptance criteria traced to a slice" -ForegroundColor $(if ($untracedCriteria.Count -eq 0) { 'Green' } else { 'Yellow' })
        foreach ($u in $untracedCriteria) {
            $short = if ($u.Length -gt 70) { $u.Substring(0,70) + "..." } else { $u }
            Write-Host "  ⚠️  No slice mentions: $short" -ForegroundColor Yellow
        }
        $scoreTrace = [Math]::Floor((25 * $tracedCount) / $allCriteria.Count)
    }
    else {
        Write-Host "  ⚠️  No MUST/SHOULD criteria found in plan" -ForegroundColor Yellow
        # Try alternate format — look for acceptance criteria section
        if ($planContent -match '(?i)acceptance criteria|definition of done') {
            Write-Host "  ✅ Acceptance criteria section detected (non-standard format)" -ForegroundColor Green
            $scoreTrace = 15
        }
    }

    if ($sliceCount -gt 0) {
        Write-Host "  ✅ $sliceCount execution slices found" -ForegroundColor Green
        # "Slices defined" is part of Traceability (CLI-GUIDE: criteria exist, slices defined, criteria mapped
        # to slices). A plan with slices and nothing to trace earns the floor pforge.sh has always given it,
        # not 0 (meta-bug #408); a plan whose criteria nothing traces still scores 0.
        if ($allCriteria.Count -eq 0 -and $scoreTrace -eq 0) { $scoreTrace = 10 }
    }
    else {
        Write-Host "  ⚠️  No execution slices found (## / ### / #### Slice N pattern)" -ForegroundColor Yellow
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 2. SCOPE COMPLIANCE
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Coverage:" -ForegroundColor Cyan

    # Get changed files (temporarily lower ErrorActionPreference so git CRLF warnings don't throw)
    $savedEAP = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $changedFiles = @()
    $changedFiles += (git diff --name-only 2>&1 | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
    $changedFiles += (git diff --cached --name-only 2>&1 | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
    $ErrorActionPreference = $savedEAP
    $changedFiles = $changedFiles | Sort-Object -Unique | Where-Object { $_ }

    # Extract scope
    $inScopePaths = Get-PlanSectionHints $planContent 'In Scope'
    $forbiddenPaths = Get-PlanSectionHints $planContent 'Forbidden Actions'

    $violations = 0; $outOfScope = 0; $inScope = 0
    foreach ($file in $changedFiles) {
        switch ((Get-PlanScopeVerdict $file $forbiddenPaths $inScopePaths).Verdict) {
            'forbidden' { $violations++ }
            'in-scope' { $inScope++ }
            default { $outOfScope++ }
        }
    }

    $totalChanged = $changedFiles.Count
    if ($totalChanged -gt 0) {
        Write-Host "  ✅ $totalChanged changed files analyzed" -ForegroundColor Green
        if ($violations -gt 0) {
            Write-Host "  ❌ $violations forbidden file(s) touched" -ForegroundColor Red
        }
        if ($outOfScope -gt 0) {
            Write-Host "  ⚠️  $outOfScope file(s) outside Scope Contract" -ForegroundColor Yellow
        }
        if ($violations -eq 0 -and $outOfScope -eq 0) {
            Write-Host "  ✅ All changes within Scope Contract" -ForegroundColor Green
        }
        $scoreCoverage = [Math]::Floor(25 * ($inScope / [Math]::Max($totalChanged, 1)))
        if ($violations -gt 0) { $scoreCoverage = [Math]::Max(0, $scoreCoverage - 10) }
    }
    else {
        Write-Host "  ✅ No uncommitted changes (analyzing plan structure only)" -ForegroundColor Green
        $scoreCoverage = 25
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 3. CRITERION → TEST TRACEABILITY
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Test Coverage:" -ForegroundColor Cyan

    $testDirs = @('tests', 'test', '__tests__', 'spec', 'Tests', 'Test', 'src/test', 'src/tests')
    $testExtensions = @('*.test.*', '*.spec.*', '*Tests.cs', '*Test.java', '*_test.go', 'test_*.py', '*_test.py')

    $testFiles = @()
    foreach ($td in $testDirs) {
        $testDir = Join-Path $RepoRoot $td
        if (Test-Path -LiteralPath $testDir -PathType Container) {
            $testFiles += Get-AnalyzeFiles -Root $testDir
        }
    }
    # Also search project root with test patterns
    $testFiles += Get-AnalyzeFiles -Root $RepoRoot -NamePatterns $testExtensions
    $testFiles = @($testFiles | Sort-Object -Property FullName -Unique)

    $testedMust = 0; $untestedMust = @()
    if ($mustCriteria -and $mustCriteria.Count -gt 0) {
        $untestedMust = @(Get-UntestedMustCriteria -Criteria $mustCriteria -TestFiles $testFiles)
        $testedMust = $mustCriteria.Count - $untestedMust.Count
        Write-Host "  ✅ $testedMust/$($mustCriteria.Count) MUST criteria have matching tests" -ForegroundColor $(if ($testedMust -eq $mustCriteria.Count) { 'Green' } else { 'Yellow' })
        foreach ($u in $untestedMust) {
            $short = if ($u.Length -gt 70) { $u.Substring(0,70) + "..." } else { $u }
            Write-Host "  ⚠️  No test found for: $short" -ForegroundColor Yellow
        }
    }
    else {
        Write-Host "  ⚠️  No MUST criteria to trace (plan may use alternate format)" -ForegroundColor Yellow
    }

    if ($testFiles.Count -gt 0) {
        Write-Host "  ✅ $($testFiles.Count) test file(s) found in project" -ForegroundColor Green
    }
    else {
        Write-Host "  ⚠️  No test files found" -ForegroundColor Yellow
    }

    $scoreComplete_tests = if ($mustCriteria -and $mustCriteria.Count -gt 0) {
        [Math]::Floor(25 * ($testedMust / $mustCriteria.Count))
    } else { 15 }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 4. SLICE → GATE COMPLETENESS
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Validation Gates:" -ForegroundColor Cyan

    $gatePatterns = @('Validation Gates', 'validation gate', 'build.*pass', 'test.*pass', '\- \[ \].*build', '\- \[ \].*test')
    $gatesFound = 0
    foreach ($p in $gatePatterns) {
        $gatesFound += ([regex]::Matches($planContent, $p, 'IgnoreCase')).Count
    }

    if ($gatesFound -gt 0) {
        Write-Host "  ✅ $gatesFound validation gate reference(s) found" -ForegroundColor Green
        $scoreGates = 25
    }
    elseif ($sliceCount -gt 0) {
        Write-Host "  ⚠️  Slices found but no explicit validation gates" -ForegroundColor Yellow
        $scoreGates = 10
    }
    else {
        Write-Host "  ⚠️  No validation gates found" -ForegroundColor Yellow
        $scoreGates = 0
    }

    # Gate command lint — the parser contract run-plan's pre-flight enforces.
    # Paths travel through env vars and a file:// URL: import('E:/...') is not a
    # valid ESM specifier on Windows, so this lint was silently skipped there.
    $savedEAP = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $env:PFORGE_LINT_MODULE = Join-Path $RepoRoot 'pforge-mcp/orchestrator/gate-helpers.mjs'
        $env:PFORGE_LINT_PLAN = (Resolve-Path -LiteralPath $planFile).Path
        $env:PFORGE_LINT_CWD = $RepoRoot
        $lintScript = "const { pathToFileURL } = await import('node:url'); const m = await import(pathToFileURL(process.env.PFORGE_LINT_MODULE).href); process.stdout.write(JSON.stringify(m.lintGateCommands(process.env.PFORGE_LINT_PLAN, process.env.PFORGE_LINT_CWD)));"
        $lintOutput = node --input-type=module -e $lintScript 2>$null
        $lintResult = ($lintOutput -join "`n") | ConvertFrom-Json -ErrorAction SilentlyContinue
        if ($lintResult) {
            if ($lintResult.errors.Count -gt 0) {
                Write-Host "  ❌ Gate lint: $($lintResult.errors.Count) error(s) — plan will fail at runtime" -ForegroundColor Red
                foreach ($e in $lintResult.errors) {
                    Write-Host "     $($e.message)" -ForegroundColor Red
                }
                $scoreGates = [Math]::Max(0, $scoreGates - (5 * $lintResult.errors.Count))
            }
            if ($lintResult.warnings.Count -gt 0) {
                Write-Host "  ⚠️  Gate lint: $($lintResult.warnings.Count) warning(s)" -ForegroundColor Yellow
                foreach ($w in $lintResult.warnings) {
                    Write-Host "     $($w.message)" -ForegroundColor Yellow
                }
                $scoreGates = [Math]::Max(0, $scoreGates - (2 * $lintResult.warnings.Count))
            }
            if ($lintResult.errors.Count -eq 0 -and $lintResult.warnings.Count -eq 0) {
                Write-Host "  ✅ Gate lint: all commands pass pre-flight checks" -ForegroundColor Green
            }
        }
    } catch {
        # Gate lint is advisory — don't block analyze on lint failures
    } finally {
        $ErrorActionPreference = $savedEAP
        Remove-Item Env:PFORGE_LINT_MODULE, Env:PFORGE_LINT_PLAN, Env:PFORGE_LINT_CWD -ErrorAction SilentlyContinue
    }

    # Check for completeness markers (deferred work)
    $sweepPatterns = @('TODO', 'FIXME', 'HACK', 'stub', 'placeholder', 'mock data')
    $sweepRegex = ($sweepPatterns | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $markerCount = 0
    foreach ($file in $changedFiles) {
        $fullPath = Join-Path $RepoRoot $file
        if (Test-Path -LiteralPath $fullPath) {
            $markerCount += (Select-String -LiteralPath $fullPath -Pattern $sweepRegex -CaseSensitive:$false -ErrorAction SilentlyContinue).Count
        }
    }

    if ($markerCount -eq 0) {
        Write-Host "  ✅ 0 deferred-work markers in changed files" -ForegroundColor Green
    }
    else {
        Write-Host "  ⚠️  $markerCount deferred-work marker(s) in changed files" -ForegroundColor Yellow
        $scoreGates = [Math]::Max(0, $scoreGates - 5)
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # CONSISTENCY SCORE
    # ═══════════════════════════════════════════════════════════════
    $totalScore = $scoreTrace + $scoreCoverage + $scoreComplete_tests + $scoreGates
    $maxScore = 100

    Write-Host "Consistency Score: $totalScore/$maxScore" -ForegroundColor $(if ($totalScore -ge 80) { 'Green' } elseif ($totalScore -ge 60) { 'Yellow' } else { 'Red' })
    Write-Host "  - Traceability: $scoreTrace/$scoreMax_Trace" -ForegroundColor $(if ($scoreTrace -ge 20) { 'Green' } else { 'Yellow' })
    Write-Host "  - Coverage: $scoreCoverage/$scoreMax_Coverage" -ForegroundColor $(if ($scoreCoverage -ge 20) { 'Green' } else { 'Yellow' })
    Write-Host "  - Test Coverage: $scoreComplete_tests/$scoreMax_Complete" -ForegroundColor $(if ($scoreComplete_tests -ge 20) { 'Green' } else { 'Yellow' })
    Write-Host "  - Gates: $scoreGates/$scoreMax_Gates" -ForegroundColor $(if ($scoreGates -ge 20) { 'Green' } else { 'Yellow' })

    Write-Host ""
    Write-Host "────────────────────────────────────────────────────" -ForegroundColor Gray
    $summaryItems = @()
    if ($allCriteria) { $summaryItems += "$($allCriteria.Count) requirements" }
    if ($sliceCount -gt 0) { $summaryItems += "$sliceCount slices" }
    if ($totalChanged -gt 0) { $summaryItems += "$totalChanged files" }
    $summaryItems += "$totalScore% consistent"
    Write-Host "  $($summaryItems -join '  |  ')" -ForegroundColor $(if ($totalScore -ge 80) { 'Green' } elseif ($totalScore -ge 60) { 'Yellow' } else { 'Red' })
    Write-Host "────────────────────────────────────────────────────" -ForegroundColor Gray

    if ($totalScore -lt 60) {
        Write-Host ""
        Write-Host "ANALYSIS FAILED — score below 60%. Review gaps above." -ForegroundColor Red
        exit 1
    }
    elseif ($totalScore -lt 80) {
        Write-Host ""
        Write-Host "ANALYSIS WARNING — score below 80%. Consider addressing gaps." -ForegroundColor Yellow
        exit 0
    }
    else {
        Write-Host ""
        Write-Host "ANALYSIS PASSED — strong consistency." -ForegroundColor Green
        exit 0
    }
}

# ─── Command: smith ────────────────────────────────────────────────────
# Time since a cache timestamp, compared in UTC. ConvertFrom-Json turns an ISO
# "...Z" string into a UTC DateTime; subtracting that from local Get-Date ignored
# the offset, so ages were off by the machine's UTC offset.
function Get-TimeSince($Timestamp) {
    if ($Timestamp -is [datetime]) { return [datetime]::UtcNow - $Timestamp.ToUniversalTime() }
    return [datetime]::UtcNow - [datetimeoffset]::Parse("$Timestamp", [Globalization.CultureInfo]::InvariantCulture).UtcDateTime
}

function Invoke-Smith {
    # Phase AUTO-UPDATE-01 Slice 2 — --refresh-version-cache flag
    if ($Arguments -contains '--refresh-version-cache') {
        $cleared = 0
        $vcFile = Join-Path $RepoRoot ".forge/version-check.json"
        $ucFile = Join-Path $RepoRoot ".forge/update-check.json"
        if (Test-Path $vcFile) { Remove-Item $vcFile -Force; $cleared++ }
        if (Test-Path $ucFile) { Remove-Item $ucFile -Force; $cleared++ }
        if ($cleared -gt 0) {
            Write-Host "  ✅ Version cache cleared ($cleared file(s) deleted) — next check will hit GitHub API." -ForegroundColor Green
        } else {
            Write-Host "  ℹ No cache to clear." -ForegroundColor DarkGray
        }
        return
    }

    Write-ManualSteps "smith" @(
        "Check that required tools are installed (git, VS Code, PowerShell)"
        "Verify VS Code settings for Copilot agent mode"
        "Validate .forge.json and file counts per preset"
        "Check version currency against Plan Forge source"
        "Scan for common problems (duplicates, orphans, broken references)"
    )

    $doc = @{ Pass = 0; Fail = 0; Warn = 0 }

    function Doctor-Pass([string]$Msg) {
        Write-Host "  ✅ $Msg" -ForegroundColor Green
        $doc.Pass++
    }
    function Doctor-Fail([string]$Msg, [string]$Fix = '') {
        Write-Host "  ❌ $Msg" -ForegroundColor Red
        if ($Fix) { Write-Host "     FIX: $Fix" -ForegroundColor Yellow }
        $doc.Fail++
    }
    function Doctor-Warn([string]$Msg, [string]$Fix = '') {
        Write-Host "  ⚠️  $Msg" -ForegroundColor Yellow
        if ($Fix) { Write-Host "     FIX: $Fix" -ForegroundColor DarkYellow }
        $doc.Warn++
    }

    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║       Plan Forge — The Smith                                  ║" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""

    # Detect whether this is the plan-forge dev repo itself (has presets/ and
    # pforge-mcp/server.mjs). Several checks below only make sense in the dev
    # repo — e.g. dashboard screenshots for the marketing site, CHANGELOG
    # entries for every framework version bump, and tempering coverage minima
    # seeded from plan-forge's own `.forge/tempering/` state. Downstream
    # consumer projects carry VERSION/.forge/ but shouldn't be graded on them.
    $isPlanForgeDevRepo = (Test-Path (Join-Path $RepoRoot "presets") -PathType Container) -and (Test-Path (Join-Path $RepoRoot "pforge-mcp/server.mjs") -PathType Leaf)

    # ═══════════════════════════════════════════════════════════════
    # 1. ENVIRONMENT
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Environment:" -ForegroundColor Cyan

    # Git
    $gitVersion = git --version 2>$null
    if ($LASTEXITCODE -eq 0 -and $gitVersion) {
        $ver = ($gitVersion -replace 'git version ', '').Trim()
        Doctor-Pass "git $ver"
    }
    else {
        Doctor-Fail "git not found" "Install from https://git-scm.com/downloads"
    }

    # VS Code CLI
    $codeCmd = Get-Command code -ErrorAction SilentlyContinue
    if ($codeCmd) {
        $codeVer = (code --version 2>$null | Select-Object -First 1)
        if ($codeVer) {
            Doctor-Pass "code (VS Code CLI) $codeVer"
        }
        else {
            Doctor-Pass "code (VS Code CLI) found"
        }
    }
    else {
        $codeInsiders = Get-Command code-insiders -ErrorAction SilentlyContinue
        if ($codeInsiders) {
            Doctor-Pass "code-insiders (VS Code CLI) found"
        }
        else {
            Doctor-Warn "VS Code CLI not in PATH (optional)" "Open VS Code → Ctrl+Shift+P → 'Shell Command: Install code in PATH'"
        }
    }

    # PowerShell version — prefer separately installed pwsh (7.x) over current shell.
    # If pforge.ps1 is invoked via Windows PowerShell 5.1 (powershell.exe) on a system
    # that also has pwsh installed, surface the pwsh version so the user sees the
    # modern runtime they should be using, not the legacy one this script happens to run in.
    $pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
    $pwshVer = $null
    if ($pwshCmd) {
        try {
            $pwshVer = (& $pwshCmd.Source -NoProfile -NoLogo -Command '$PSVersionTable.PSVersion.ToString()' 2>$null).Trim()
        } catch { $pwshVer = $null }
    }

    $currentShellVer = $PSVersionTable.PSVersion.ToString()
    $currentShellMajor = $PSVersionTable.PSVersion.Major

    if ($pwshVer) {
        $pwshMajor = 0
        try { $pwshMajor = [int]($pwshVer -split '\.')[0] } catch { $pwshMajor = 0 }
        $shellNote = ""
        if ($currentShellMajor -lt 7) {
            $shellNote = " — running shell is $currentShellVer; pwsh is preferred"
        }
        if ($pwshMajor -ge 7) {
            Doctor-Pass "PowerShell $pwshVer (pwsh)$shellNote"
        } elseif ($pwshMajor -ge 5) {
            Doctor-Warn "PowerShell $pwshVer (pwsh, 7.x recommended)$shellNote" "Install latest from https://aka.ms/powershell"
        } else {
            Doctor-Fail "PowerShell $pwshVer (pwsh, 5.1+ required)" "Install from https://aka.ms/powershell"
        }
    } else {
        if ($currentShellMajor -ge 7) {
            Doctor-Pass "PowerShell $currentShellVer"
        } elseif ($currentShellMajor -ge 5) {
            Doctor-Warn "PowerShell $currentShellVer (7.x recommended — pwsh not detected on PATH)" "Install pwsh from https://aka.ms/powershell"
        } else {
            Doctor-Fail "PowerShell $currentShellVer (5.1+ required)" "Install from https://aka.ms/powershell"
        }
    }

    # Optional: GitHub CLI
    $ghCmd = Get-Command gh -ErrorAction SilentlyContinue
    if ($ghCmd) {
        $ghVer = (gh --version 2>$null | Select-Object -First 1) -replace 'gh version ', '' -replace ' .*', ''
        Doctor-Pass "gh (GitHub CLI) $ghVer"
    }
    else {
        Doctor-Warn "gh (GitHub CLI) not found (optional — useful for PRs and branch protection)" "Install from https://cli.github.com/"
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 1b. RUNTIME & WORKER READINESS (issue #28)
    # ═══════════════════════════════════════════════════════════════
    # Reads pforge-mcp/worker-capabilities.json (single source of truth) and
    # verifies each worker/runtime meets the minimum version AND exposes the
    # agentic capability flags. Without this, gh-copilot v1.2.x silently printed
    # help text and orchestrator recorded "passed" with zero code changes.
    Write-Host "Runtime & Worker Readiness:" -ForegroundColor Cyan

    $matrixPath = Join-Path $PSScriptRoot 'pforge-mcp/worker-capabilities.json'
    if (-not (Test-Path $matrixPath)) {
        Doctor-Warn "worker-capabilities.json not found — skipping capability probe" "Re-run setup to restore pforge-mcp/"
    }
    else {
        try {
            $matrix = Get-Content $matrixPath -Raw | ConvertFrom-Json
        }
        catch {
            Doctor-Fail "worker-capabilities.json is malformed: $($_.Exception.Message)" "git checkout pforge-mcp/worker-capabilities.json"
            $matrix = $null
        }

        if ($matrix) {
            $pforgeOs = if ($IsWindows -or $env:OS -eq 'Windows_NT') { 'windows' }
                        elseif ($IsMacOS) { 'macos' }
                        else { 'linux' }

            function Compare-SemVer([string]$a, [string]$b) {
                $pa = ($a -replace '^v', '').Split('.-+')[0..2] | ForEach-Object { [int]($_ -replace '\D','') }
                $pb = ($b -replace '^v', '').Split('.-+')[0..2] | ForEach-Object { [int]($_ -replace '\D','') }
                for ($i = 0; $i -lt 3; $i++) {
                    $av = if ($pa[$i]) { $pa[$i] } else { 0 }
                    $bv = if ($pb[$i]) { $pb[$i] } else { 0 }
                    if ($av -ne $bv) { return [Math]::Sign($av - $bv) }
                }
                return 0
            }

            function Probe-MatrixTool([string]$name, $spec, [bool]$isRuntime) {
                $cmdName = $spec.probe.command
                $cmd = Get-Command $cmdName -ErrorAction SilentlyContinue
                $installHint = if ($spec.install.$pforgeOs) { $spec.install.$pforgeOs } else { $spec.install.docs }

                if (-not $cmd) {
                    if ($isRuntime -and $spec.required) {
                        Doctor-Fail "$name not found on PATH (required runtime)" $installHint
                    } elseif ($isRuntime) {
                        Doctor-Warn "$name not found on PATH (optional)" $installHint
                    } else {
                        Doctor-Warn "$name not found on PATH (agent worker)" $installHint
                    }
                    return
                }

                # Version probe
                $versionArgs = @($spec.probe.versionArgs)
                $versionOut = try { & $cmdName @versionArgs 2>&1 | Out-String } catch { '' }
                $version = $null
                if ($spec.versionRegex -and $versionOut -match $spec.versionRegex) {
                    $version = $Matches[1]
                }

                # Min-version check
                if ($version -and $spec.minVersion -and (Compare-SemVer $version $spec.minVersion) -lt 0) {
                    Doctor-Fail "$name v$version is older than required v$($spec.minVersion)" $installHint
                    return
                }

                # Capability marker probe (workers only)
                if (-not $isRuntime -and $spec.probe.capabilityMarkers -and $spec.probe.capabilityMarkers.Count -gt 0) {
                    # Filter out $null and empty strings — when JSON omits the
                    # helpArgs property, $spec.probe.helpArgs is $null and bare
                    # @($null) has Count == 1 (PowerShell array-of-one-null),
                    # which would invoke gh with no args (general help banner)
                    # and silently break the Issue #210 fallback below. The
                    # Where-Object filter collapses null/empty entries so the
                    # Count test correctly detects "no helpArgs declared".
                    $helpArgs = @($spec.probe.helpArgs | Where-Object { $_ })
                    # Issue #210: when helpArgs is omitted, reuse the versionArgs output so
                    # auth-style probes (e.g. `gh auth status`) work without an extra exec.
                    $helpOut = if ($helpArgs.Count -gt 0) {
                        try { & $cmdName @helpArgs 2>&1 | Out-String } catch { '' }
                    } else {
                        $versionOut
                    }
                    $missing = @()
                    foreach ($marker in $spec.probe.capabilityMarkers) {
                        if ($helpOut -notmatch [regex]::Escape($marker)) { $missing += $marker }
                    }
                    if ($missing.Count -gt 0) {
                        $verLabel = if ($version) { "v$version" } else { "(version unknown)" }
                        Doctor-Fail "$name $verLabel lacks agentic flags: $($missing -join ', ') (issue #28)" $installHint
                        return
                    }
                }

                $verDisplay = if ($version) { "v$version" } else { "(version unknown)" }
                $suffix = if (-not $isRuntime) { " (agentic capable)" } else { "" }
                Doctor-Pass "$name $verDisplay$suffix"
            }

            foreach ($rt in $matrix.runtimes.PSObject.Properties) {
                Probe-MatrixTool -name $rt.Name -spec $rt.Value -isRuntime $true
            }
            foreach ($wk in $matrix.workers.PSObject.Properties) {
                Probe-MatrixTool -name $wk.Name -spec $wk.Value -isRuntime $false
            }
        }
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 2. VS CODE CONFIGURATION
    # ═══════════════════════════════════════════════════════════════
    Write-Host "VS Code Configuration:" -ForegroundColor Cyan

    $settingsPath = Join-Path $RepoRoot ".vscode/settings.json"
    if (Test-Path $settingsPath) {
        try {
            $settings = ConvertFrom-Jsonc -Text (Get-Content $settingsPath -Raw)

            # chat.agent.enabled (may not exist in newer VS Code where it's default)
            if ($null -ne $settings.'chat.agent.enabled') {
                if ($settings.'chat.agent.enabled' -eq $true) {
                    Doctor-Pass "chat.agent.enabled = true"
                }
                else {
                    Doctor-Fail "chat.agent.enabled = false" 'Set to true in .vscode/settings.json'
                }
            }
            else {
                Doctor-Pass "chat.agent.enabled (default — OK)"
            }

            # chat.useCustomizationsInParentRepositories
            if ($null -ne $settings.'chat.useCustomizationsInParentRepositories') {
                if ($settings.'chat.useCustomizationsInParentRepositories' -eq $true) {
                    Doctor-Pass "chat.useCustomizationsInParentRepositories = true"
                }
                else {
                    Doctor-Warn "chat.useCustomizationsInParentRepositories = false" 'Set to true for monorepo support'
                }
            }
            else {
                Doctor-Warn "chat.useCustomizationsInParentRepositories not set" 'Add "chat.useCustomizationsInParentRepositories": true to .vscode/settings.json'
            }

            # chat.promptFiles
            if ($null -ne $settings.'chat.promptFiles') {
                if ($settings.'chat.promptFiles' -eq $true) {
                    Doctor-Pass "chat.promptFiles = true"
                }
                else {
                    Doctor-Warn "chat.promptFiles is not true" 'Set to true to enable prompt template discovery'
                }
            }
            else {
                Doctor-Warn "chat.promptFiles not set" 'Add "chat.promptFiles": true to .vscode/settings.json'
            }
        }
        catch {
            # Comments and trailing commas are already tolerated, so reaching
            # here means the file is malformed as JSONC too.
            Doctor-Fail ".vscode/settings.json is not valid JSONC" "Fix the syntax in .vscode/settings.json (comments and trailing commas are allowed)"
        }
    }
    else {
        Doctor-Warn ".vscode/settings.json not found" "Run 'pforge init' or create it manually"
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 3. SETUP HEALTH
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Setup Health:" -ForegroundColor Cyan

    $configPath = Join-Path $RepoRoot ".forge.json"
    $preset = 'unknown'
    $templateVersion = 'unknown'

    if (Test-Path $configPath) {
        try {
            $config = Get-Content $configPath -Raw | ConvertFrom-Json
            $preset = $config.preset
            $templateVersion = $config.templateVersion
            $labelBits = @()
            if ($preset) { $labelBits += "preset: $preset" }
            if ($templateVersion) { $labelBits += "v$templateVersion" }
            if ($isPlanForgeDevRepo -and $labelBits.Count -eq 0) { $labelBits += "framework dev repo" }
            $label = if ($labelBits.Count -gt 0) { " ($($labelBits -join ', '))" } else { "" }
            Doctor-Pass ".forge.json valid$label"

            # Check configured agents
            $configuredAgents = @('copilot')
            if ($config.agents) {
                if ($config.agents -is [System.Array]) {
                    $configuredAgents = $config.agents
                } elseif ($config.agents -is [string]) {
                    $configuredAgents = @($config.agents)
                }
            }

            foreach ($ag in $configuredAgents) {
                switch ($ag) {
                    'copilot' {
                        if (Test-Path (Join-Path $RepoRoot ".github/copilot-instructions.md")) {
                            Doctor-Pass "Agent: copilot (configured)"
                        } else {
                            Doctor-Warn "Agent: copilot configured but .github/copilot-instructions.md missing"
                        }
                    }
                    'claude' {
                        if (Test-Path (Join-Path $RepoRoot "CLAUDE.md")) {
                            Doctor-Pass "Agent: claude (CLAUDE.md + .claude/skills/)"
                        } else {
                            Doctor-Warn "Agent: claude configured but CLAUDE.md missing" "Re-run setup with -Agent claude"
                        }
                    }
                    'cursor' {
                        if (Test-Path (Join-Path $RepoRoot ".cursor/rules")) {
                            Doctor-Pass "Agent: cursor (.cursor/rules + commands/)"
                        } else {
                            Doctor-Warn "Agent: cursor configured but .cursor/rules missing" "Re-run setup with -Agent cursor"
                        }
                    }
                    'codex' {
                        if (Test-Path (Join-Path $RepoRoot ".agents/skills")) {
                            Doctor-Pass "Agent: codex (.agents/skills/)"
                        } else {
                            Doctor-Warn "Agent: codex configured but .agents/skills/ missing" "Re-run setup with -Agent codex"
                        }
                    }
                }
            }
        }
        catch {
            Doctor-Fail ".forge.json has invalid JSON" "Delete and re-run 'pforge init'"
            $preset = 'unknown'
        }
    }
    else {
        Doctor-Fail ".forge.json not found" "Run 'pforge init' to bootstrap your project"
    }

    # copilot-instructions.md
    $copilotInstr = Join-Path $RepoRoot ".github/copilot-instructions.md"
    if (Test-Path $copilotInstr) {
        Doctor-Pass ".github/copilot-instructions.md exists"
    }
    else {
        Doctor-Fail ".github/copilot-instructions.md missing" "Run 'pforge init' to create it"
    }

    # File count expectations per preset
    $expectedCounts = @{
        'dotnet'     = @{ instructions = 15; agents = 17; prompts = 9; skills = 8 }
        'typescript' = @{ instructions = 15; agents = 17; prompts = 9; skills = 8 }
        'python'     = @{ instructions = 15; agents = 17; prompts = 9; skills = 8 }
        'java'       = @{ instructions = 15; agents = 17; prompts = 9; skills = 8 }
        'go'         = @{ instructions = 15; agents = 17; prompts = 9; skills = 8 }
        'swift'      = @{ instructions = 15; agents = 17; prompts = 9; skills = 8 }
        'azure-iac'  = @{ instructions = 15; agents = 17; prompts = 9; skills = 8 }
        'custom'     = @{ instructions = 3;  agents = 5;  prompts = 7; skills = 0 }
    }

    # Handle multi-preset (e.g., "dotnet,azure-iac")
    $presetKey = $preset
    if ($preset -match ',') {
        $presetKey = ($preset -split ',')[0].Trim()
    }

    # Guard: ContainsKey($null) throws "Value cannot be null. (Parameter 'key')".
    # A .forge.json without a `preset` field (e.g., the plan-forge dev repo's
    # own minimal config) leaves $preset null.
    if ($presetKey -and $expectedCounts.ContainsKey($presetKey)) {
        $expected = $expectedCounts[$presetKey]

        $instrDir = Join-Path $RepoRoot ".github/instructions"
        $agentsDir = Join-Path $RepoRoot ".github/agents"
        $promptsDir = Join-Path $RepoRoot ".github/prompts"
        $skillsDir = Join-Path $RepoRoot ".github/skills"

        # Instructions
        $instrCount = 0
        if (Test-Path $instrDir) {
            $instrCount = (Get-ChildItem -Path $instrDir -Filter "*.instructions.md" -File).Count
        }
        if ($instrCount -ge $expected.instructions) {
            Doctor-Pass "$instrCount instruction files (expected: >=$($expected.instructions) for $presetKey)"
        }
        else {
            Doctor-Warn "$instrCount instruction files (expected: >=$($expected.instructions) for $presetKey)" "Run 'pforge self-update' to get missing files"
        }

        # Agents
        $agentCount = 0
        if (Test-Path $agentsDir) {
            $agentCount = (Get-ChildItem -Path $agentsDir -Filter "*.agent.md" -File).Count
        }
        if ($agentCount -ge $expected.agents) {
            Doctor-Pass "$agentCount agent definitions (expected: >=$($expected.agents) for $presetKey)"
        }
        else {
            Doctor-Warn "$agentCount agent definitions (expected: >=$($expected.agents) for $presetKey)" "Run 'pforge self-update' to get missing agents"
        }

        # Prompts
        $promptCount = 0
        if (Test-Path $promptsDir) {
            $promptCount = (Get-ChildItem -Path $promptsDir -Filter "*.prompt.md" -File).Count
        }
        if ($promptCount -ge $expected.prompts) {
            Doctor-Pass "$promptCount prompt templates (expected: >=$($expected.prompts) for $presetKey)"
        }
        else {
            Doctor-Warn "$promptCount prompt templates (expected: >=$($expected.prompts) for $presetKey)" "Run 'pforge self-update' to get missing prompts"
        }

        # Pipeline prompts — presence check by name (the count alone can pass with
        # only scaffolding prompts present; pipeline prompts power the runbook).
        if (Test-Path $promptsDir) {
            $requiredPipeline = @(
                'step0-specify-feature.prompt.md',
                'step1-preflight-check.prompt.md',
                'step2-harden-plan.prompt.md',
                'step3-execute-slice.prompt.md',
                'step4-completeness-sweep.prompt.md',
                'step5-review-gate.prompt.md',
                'step6-ship.prompt.md',
                'project-profile.prompt.md'
            )
            $presentPipeline = Get-ChildItem -Path $promptsDir -Filter "*.prompt.md" -File | Select-Object -ExpandProperty Name
            $missingPipeline = $requiredPipeline | Where-Object { $_ -notin $presentPipeline }
            if ($missingPipeline.Count -eq 0) {
                Doctor-Pass "Pipeline prompts present (step0-step6 + project-profile)"
            } else {
                Doctor-Warn "Missing pipeline prompts: $($missingPipeline -join ', ')" "Run 'pforge self-update' to install missing pipeline prompts"
            }
        }

        # Skills
        $skillCount = 0
        if (Test-Path $skillsDir) {
            $skillCount = (Get-ChildItem -Path $skillsDir -Recurse -Filter "SKILL.md" -File).Count
        }
        if ($skillCount -ge $expected.skills) {
            Doctor-Pass "$skillCount skills (expected: >=$($expected.skills) for $presetKey)"
        }
        else {
            Doctor-Warn "$skillCount skills (expected: >=$($expected.skills) for $presetKey)" "Run 'pforge self-update' to get missing skills"
        }
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 4. VERSION CURRENCY
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Version Currency:" -ForegroundColor Cyan

    # v2.53.1 — corrupt-install detection. If local VERSION file ends in '-dev'
    # AND .forge.json templateVersion disagrees, flag as corrupt. This catches
    # clients stuck on broken v2.50.0/v2.51.0/v2.52.0 tarballs that shipped
    # VERSION='X.Y.Z-dev' inside the release.
    $localVersionFile = Join-Path $RepoRoot "VERSION"
    $localVersion = $null
    if (Test-Path $localVersionFile) {
        $localVersion = (Get-Content $localVersionFile -Raw).Trim()
    }
    if ($localVersion -and $localVersion -match '-dev\b') {
        if ($isPlanForgeDevRepo) {
            # Between-release state in the framework dev repo is expected.
            Doctor-Pass "Local VERSION='$localVersion' (framework dev repo — between-release state)"
        } else {
            $bareCore = ($localVersion -replace '^v', '') -split '-' | Select-Object -First 1
            Doctor-Warn "Local VERSION='$localVersion' ends in '-dev' — possible corrupt install from a broken release tarball (bare v$bareCore may have shipped with '-dev' baked in)" "Run 'pforge self-update --force' to heal"
        }
    }

    $sourceVersion = $null
    $versionCheckCacheFile = Join-Path $RepoRoot ".forge/version-check.json"
    $cacheMaxAgeHours = 24

    # Try cache first (skip network call if < 24h old)
    $cacheValid = $false
    if (Test-Path $versionCheckCacheFile) {
        try {
            $cache = Get-Content $versionCheckCacheFile -Raw | ConvertFrom-Json
            $cacheAge = Get-TimeSince $cache.checkedAt
            if ($cacheAge.TotalHours -lt $cacheMaxAgeHours -and $cache.latestVersion) {
                $sourceVersion = $cache.latestVersion
                $cacheValid = $true
            }
        }
        catch {
            Write-Verbose "Could not parse version-check cache (will refetch): $($_.Exception.Message)"
        }
    }

    # Fetch from GitHub API if cache is stale or missing
    if (-not $cacheValid) {
        try {
            $apiUrl = "https://api.github.com/repos/srnichols/plan-forge/releases/latest"
            $response = Invoke-RestMethod -Uri $apiUrl -Headers @{ 'User-Agent' = 'plan-forge-smith' } -TimeoutSec 5 -ErrorAction Stop
            $sourceVersion = $response.tag_name -replace '^v', ''
            # Persist cache
            $forgeDir = Join-Path $RepoRoot ".forge"
            if (-not (Test-Path $forgeDir)) { New-Item -ItemType Directory -Path $forgeDir | Out-Null }
            Write-Utf8File $versionCheckCacheFile (@{ checkedAt = (Get-Date -Format 'o'); latestVersion = $sourceVersion } | ConvertTo-Json)
        }
        catch {
            # Fall back to local source repo if offline
            $candidates = @(
                (Join-Path (Split-Path $RepoRoot -Parent) "plan-forge"),
                (Join-Path (Split-Path $RepoRoot -Parent) "Plan-Forge")
            )
            foreach ($c in $candidates) {
                $vFile = Join-Path $c "VERSION"
                if (Test-Path $vFile) {
                    $sourceVersion = (Get-Content $vFile -Raw).Trim()
                    break
                }
            }
        }
    }

    # In the framework dev repo, .forge.json has no templateVersion field;
    # the authoritative installed version is the VERSION file itself.
    if ($isPlanForgeDevRepo -and $localVersion) {
        $templateVersion = $localVersion
    }

    if ($sourceVersion) {
        if ($templateVersion -eq $sourceVersion) {
            Doctor-Pass "Up to date (v$templateVersion)"
        }
        elseif ($templateVersion -eq 'unknown' -or [string]::IsNullOrWhiteSpace($templateVersion)) {
            if ($isPlanForgeDevRepo) {
                Doctor-Pass "Framework dev repo (v$localVersion, latest release v$sourceVersion)"
            } else {
                Doctor-Warn "Cannot determine installed version (.forge.json missing templateVersion)"
            }
        }
        elseif ($isPlanForgeDevRepo -and ($templateVersion -match '-dev\b')) {
            Doctor-Pass "Framework dev repo (v$templateVersion ahead of last release v$sourceVersion)"
        }
        else {
            Doctor-Warn "Installed v$templateVersion — latest is v$sourceVersion" "Run 'pforge self-update' to upgrade"
        }
        if ($cacheValid) {
            $cacheAge = Get-TimeSince (Get-Content $versionCheckCacheFile -Raw | ConvertFrom-Json).checkedAt
            Write-Host "     (cached $([math]::Round($cacheAge.TotalMinutes))m ago)" -ForegroundColor DarkGray
        }
    }
    else {
        Doctor-Pass "Installed v$templateVersion (GitHub unreachable and no local source — skipping currency check)"
    }

    # #302 — guidance updates pforge update saved instead of overwriting the project's edits.
    $pendingDir = Join-Path $RepoRoot ".forge/update-pending"
    $pendingCount = if (Test-Path $pendingDir) { @(Get-ChildItem $pendingDir -Recurse -File -ErrorAction SilentlyContinue).Count } else { 0 }
    if ($pendingCount -gt 0) {
        Doctor-Warn "$pendingCount pending guidance update(s) in .forge/update-pending/ (your edited copies were kept)" "Review with 'pforge pending'"
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 4a. AUTO-UPDATE STATUS (Phase AUTO-UPDATE-01 Slice 2)
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Auto-update:" -ForegroundColor Cyan

    $auEnabled = $false
    $forgeJsonPath = Join-Path $RepoRoot ".forge.json"
    if (Test-Path $forgeJsonPath) {
        try {
            $fj = Get-Content $forgeJsonPath -Raw | ConvertFrom-Json
            if ($fj.autoUpdate -and $fj.autoUpdate.enabled -eq $true) { $auEnabled = $true }
        } catch {
            Write-Verbose "Could not parse .forge.json for autoUpdate setting: $($_.Exception.Message)"
        }
    }

    $updateCacheFile = Join-Path $RepoRoot ".forge/update-check.json"
    $auCacheAge = $null
    $auLastTag = $null
    $auCheckedAt = $null
    if (Test-Path $updateCacheFile) {
        try {
            $auCache = Get-Content $updateCacheFile -Raw | ConvertFrom-Json
            $auCheckedAt = $auCache.checkedAt
            # update-check.mjs writes `latest`; older files used `latestVersion`.
            $auLastTag = if ($auCache.latest) { $auCache.latest } else { $auCache.latestVersion }
            if ($auCheckedAt) {
                $auCacheAge = [math]::Round((Get-TimeSince $auCheckedAt).TotalMinutes)
            }
        } catch {
            Write-Verbose "Could not parse update-check.json: $($_.Exception.Message)"
        }
    }

    $enabledLabel = if ($auEnabled) { "enabled" } else { "disabled (opt-in)" }
    $cacheLabel = if ($auCacheAge -ne $null) { "${auCacheAge}m" } else { "no cache" }
    $tagLabel = if ($auLastTag) { "v$auLastTag" } else { "unknown" }
    $tsLabel = if ($auCheckedAt) { $auCheckedAt } else { "never" }

    Doctor-Pass "Auto-update: $enabledLabel | Cache age: $cacheLabel | Last tag: $tagLabel | Last check: $tsLabel"
    Write-Host "     Tip: Run 'pforge self-update' to check + install, or 'pforge smith --refresh-version-cache' to clear cache" -ForegroundColor DarkGray

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 4b. MCP SERVER
    # ═══════════════════════════════════════════════════════════════
    Write-Host "MCP Server:" -ForegroundColor Cyan

    $mcpServer = Join-Path $RepoRoot "pforge-mcp/server.mjs"
    $mcpPkg = Join-Path $RepoRoot "pforge-mcp/package.json"
    $vscodeMcp = Join-Path $RepoRoot ".vscode/mcp.json"

    if (Test-Path $mcpServer) {
        Doctor-Pass "pforge-mcp/server.mjs exists"

        if (-not (Test-Path $mcpPkg)) {
            Doctor-Warn "pforge-mcp/package.json missing" "Copy from Plan Forge template or run setup again"
        }

        $mcpNodeModules = Join-Path $RepoRoot "pforge-mcp/node_modules"
        if (Test-Path $mcpNodeModules) {
            Doctor-Pass "MCP dependencies installed"
        } else {
            Doctor-Warn "MCP dependencies not installed" "Run: cd pforge-mcp && npm install"
        }

        if (Test-Path $vscodeMcp) {
            $mcpContent = Get-Content $vscodeMcp -Raw
            if ($mcpContent -match '"plan-forge"') {
                Doctor-Pass ".vscode/mcp.json has 'plan-forge' server entry"
            } else {
                Doctor-Warn ".vscode/mcp.json missing 'plan-forge' entry" "Re-run setup or add manually"
            }
            # forge-master-chat is the second MCP server entry (Phase-29 chat
            # bridge). It's only needed when pforge-master/server.mjs is
            # present, so only warn if both conditions disagree.
            $fmServerForMcpCheck = Join-Path $RepoRoot "pforge-master/server.mjs"
            if (Test-Path $fmServerForMcpCheck) {
                if ($mcpContent -match '"forge-master-chat"') {
                    Doctor-Pass ".vscode/mcp.json has 'forge-master-chat' server entry"
                } else {
                    Doctor-Warn ".vscode/mcp.json missing 'forge-master-chat' entry" "Re-run setup or add manually — Forge-Master chat tab won't connect without it"
                }
            }
        } else {
            Doctor-Warn ".vscode/mcp.json not found" "Run setup to generate MCP config"
        }
    } else {
        Doctor-Pass "MCP server not installed (optional — run setup to add)"
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 4b-ii. IMAGE GENERATION STACK
    # ═══════════════════════════════════════════════════════════════
    if (Test-Path $mcpServer) {
        Write-Host "Image Generation:" -ForegroundColor Cyan

        # Check for sharp (format conversion)
        $sharpPath = Join-Path $RepoRoot "pforge-mcp/node_modules/sharp"
        if (Test-Path $sharpPath) {
            Doctor-Pass "sharp installed (WebP, PNG, AVIF conversion)"
        } else {
            Doctor-Warn "sharp not installed — image format conversion disabled" "Run: cd pforge-mcp && npm install sharp"
        }

        # Check for API keys (env vars + .forge/secrets.json + .env file fallback)
        $hasXai = -not [string]::IsNullOrEmpty($env:XAI_API_KEY)
        $hasOpenAi = -not [string]::IsNullOrEmpty($env:OPENAI_API_KEY)

        # Fallback 1: .forge/secrets.json
        $secretsPath = Join-Path $RepoRoot ".forge/secrets.json"
        $secretsSrc = ""
        if (-not $hasXai -or -not $hasOpenAi) {
            if (Test-Path $secretsPath) {
                try {
                    $secrets = Get-Content $secretsPath -Raw | ConvertFrom-Json
                    if (-not $hasXai -and $secrets.XAI_API_KEY) { $hasXai = $true; $secretsSrc = " (from .forge/secrets.json)" }
                    if (-not $hasOpenAi -and $secrets.OPENAI_API_KEY) { $hasOpenAi = $true; $secretsSrc = " (from .forge/secrets.json)" }
                } catch {
                    Write-Verbose "Could not parse .forge/secrets.json: $($_.Exception.Message)"
                }
            }
        }

        # Fallback 2: .env file at repo root (KEY=value lines, # comments allowed)
        $envFilePath = Join-Path $RepoRoot ".env"
        if ((-not $hasXai -or -not $hasOpenAi) -and (Test-Path $envFilePath)) {
            try {
                Get-Content $envFilePath | ForEach-Object {
                    $line = $_.Trim()
                    if ($line -and -not $line.StartsWith('#') -and $line.Contains('=')) {
                        $eq = $line.IndexOf('=')
                        $k = $line.Substring(0, $eq).Trim()
                        $v = $line.Substring($eq + 1).Trim().Trim('"').Trim("'")
                        if (-not $hasXai -and $k -eq 'XAI_API_KEY' -and $v) { $script:_xaiFromEnv = $v; $hasXai = $true; $secretsSrc = " (from .env)" }
                        if (-not $hasOpenAi -and $k -eq 'OPENAI_API_KEY' -and $v) { $script:_openAiFromEnv = $v; $hasOpenAi = $true; $secretsSrc = " (from .env)" }
                    }
                }
            } catch {
                Write-Verbose "Could not parse .env file: $($_.Exception.Message)"
            }
        }

        if ($hasXai -and $hasOpenAi) {
            Doctor-Pass "XAI_API_KEY set (Grok Aurora)$secretsSrc"
            Doctor-Pass "OPENAI_API_KEY set (DALL-E)$secretsSrc"
        } elseif ($hasXai) {
            Doctor-Pass "XAI_API_KEY set (Grok Aurora)$secretsSrc"
            Doctor-Pass "OPENAI_API_KEY not set (DALL-E unavailable — optional)"
        } elseif ($hasOpenAi) {
            Doctor-Pass "OPENAI_API_KEY set (DALL-E)$secretsSrc"
            Doctor-Pass "XAI_API_KEY not set (Grok Aurora unavailable — optional)"
        } else {
            Doctor-Warn "No image API keys configured" "Set XAI_API_KEY or OPENAI_API_KEY env var, or add to .forge/secrets.json"
        }

        # Check Node.js version (sharp requires >= 18.17.0)
        $nodeCmd = Get-Command node -ErrorAction SilentlyContinue
        if ($nodeCmd) {
            $nodeVer = (node --version 2>$null) -replace '^v', ''
            $nodeParts = $nodeVer -split '\.'
            $nodeMajor = [int]$nodeParts[0]
            $nodeMinor = if ($nodeParts.Count -gt 1) { [int]$nodeParts[1] } else { 0 }
            # Floor = plan-forge-mcp engines.node; end-of-life dates from node-support.mjs.
            $ns = $null
            $nodeSupport = Join-Path $RepoRoot "pforge-mcp/node-support.mjs"
            if (Test-Path $nodeSupport) {
                try { $ns = (& node $nodeSupport 2>$null | Select-Object -Last 1) | ConvertFrom-Json } catch { $ns = $null }
            }
            if (-not $ns) {
                $fallbackOk = $nodeMajor -gt 22 -or ($nodeMajor -eq 22 -and $nodeMinor -ge 12)
                $ns = [pscustomobject]@{ version = $nodeVer; floor = "22.12.0"; status = $(if ($fallbackOk) { "ok" } else { "below-floor" }); eol = $null; daysLeft = $null }
            }
            switch ($ns.status) {
                "below-floor" { Doctor-Fail "Node.js v$($ns.version) — plan-forge-mcp requires >= $($ns.floor)" "Upgrade to an LTS release (Node 24 or newer) from https://nodejs.org/" }
                "eol"         { Doctor-Warn "Node.js v$($ns.version) reached end of life on $($ns.eol) and no longer gets security fixes" "Upgrade to Node 24 or newer from https://nodejs.org/" }
                "eol-soon"    {
                    Doctor-Pass "Node.js v$($ns.version) (plan-forge-mcp requires >= $($ns.floor))"
                    Doctor-Warn "Node.js $nodeMajor reaches end of life on $($ns.eol) ($($ns.daysLeft) days)" "Plan an upgrade to Node 24 or newer"
                }
                default       { Doctor-Pass "Node.js v$($ns.version) (plan-forge-mcp requires >= $($ns.floor))" }
            }
        } else {
            Doctor-Fail "Node.js not found — required for image generation" "Install from https://nodejs.org/"
        }

        Write-Host ""
    }

    # ═══════════════════════════════════════════════════════════════
    # 4d. MCP RUNTIME DEPENDENCIES
    # ═══════════════════════════════════════════════════════════════
    if (Test-Path $mcpServer) {
        Write-Host "MCP Runtime:" -ForegroundColor Cyan

        # Granular dependency checks
        # npm workspaces (root package.json declares pforge-mcp as a workspace) HOIST
        # dependencies to <repo>/node_modules. Standalone installs (cd pforge-mcp && npm i)
        # land them in pforge-mcp/node_modules. Probe both so smith works in either layout.
        $mcpDepsDir = Join-Path $RepoRoot "pforge-mcp/node_modules"
        $rootDepsDir = Join-Path $RepoRoot "node_modules"
        $resolveDep = {
            param($depName)
            $local = Join-Path $mcpDepsDir $depName
            if (Test-Path $local) { return $local }
            $hoisted = Join-Path $rootDepsDir $depName
            if (Test-Path $hoisted) { return $hoisted }
            return $null
        }
        if ((Test-Path $mcpDepsDir) -or (Test-Path $rootDepsDir)) {
            $criticalDeps = @(
                @{ Name = "@modelcontextprotocol/sdk"; Label = "MCP SDK (protocol layer)" },
                @{ Name = "express"; Label = "Express (dashboard + REST API)" },
                @{ Name = "ws"; Label = "ws (WebSocket hub for real-time events)" }
            )
            foreach ($dep in $criticalDeps) {
                $depPath = & $resolveDep $dep.Name
                if ($depPath) {
                    # Try to read version
                    $depPkgPath = Join-Path $depPath "package.json"
                    if (Test-Path $depPkgPath) {
                        try {
                            $depPkg = Get-Content $depPkgPath -Raw | ConvertFrom-Json
                            Doctor-Pass "$($dep.Label) v$($depPkg.version)"
                        } catch { Doctor-Pass "$($dep.Label) installed" }
                    } else { Doctor-Pass "$($dep.Label) installed" }
                } else {
                    Doctor-Fail "$($dep.Label) missing" "Run: npm install (root) or cd pforge-mcp && npm install"
                }
            }

            # Optional deps
            $optionalDeps = @(
                @{ Name = "playwright"; Label = "Playwright (screenshot capture)" }
            )
            foreach ($dep in $optionalDeps) {
                $depPath = & $resolveDep $dep.Name
                if ($depPath) {
                    Doctor-Pass "$($dep.Label)"
                } else {
                    Doctor-Warn "$($dep.Label) not installed (optional)" "Run: cd pforge-mcp && npm install playwright"
                }
            }
        }

        # MCP version sync — only meaningful inside the Plan Forge repo itself.
        # In a consuming project the root VERSION file holds the HOST app's
        # version, so the two numbers are different namespaces and following the
        # suggested fix would overwrite Plan Forge's version identity (meta-bug #253).
        $mcpPkgPath = Join-Path $RepoRoot "pforge-mcp/package.json"
        $versionPath = Join-Path $RepoRoot "VERSION"
        $rootPkgPath = Join-Path $RepoRoot "package.json"
        $isPlanForgeRepo = $false
        if (Test-Path $rootPkgPath) {
            try { $isPlanForgeRepo = ((Get-Content $rootPkgPath -Raw | ConvertFrom-Json).name -eq 'plan-forge') } catch { $isPlanForgeRepo = $false }
        }
        if ($isPlanForgeRepo -and (Test-Path $mcpPkgPath) -and (Test-Path $versionPath)) {
            try {
                $mcpPkg = Get-Content $mcpPkgPath -Raw | ConvertFrom-Json
                $mcpVer = $mcpPkg.version
                $repoVer = (Get-Content $versionPath -Raw).Trim()
                if ($mcpVer -eq $repoVer) {
                    Doctor-Pass "MCP server version v$mcpVer matches VERSION file"
                } else {
                    Doctor-Warn "MCP server v$mcpVer but VERSION file says v$repoVer" "Update version in pforge-mcp/package.json"
                }
            } catch {
                Write-Verbose "Could not compare MCP package.json with VERSION file: $($_.Exception.Message)"
            }
        }

        # Phase-29: Forge-Master subsystem (routes + client bridge)
        $forgeMasterRoutes = Join-Path $RepoRoot "pforge-mcp/forge-master-routes.mjs"
        if (Test-Path $forgeMasterRoutes) {
            Doctor-Pass "forge-master-routes.mjs (Phase-29 route wiring)"
        } else {
            Doctor-Warn "pforge-mcp/forge-master-routes.mjs missing (Phase-29)" "Re-run 'pforge self-update' to restore Forge-Master routes"
        }

        # Auto-generated capability surface (regenerated on server start)
        $toolsJson = Join-Path $RepoRoot "pforge-mcp/tools.json"
        $cliSchema = Join-Path $RepoRoot "pforge-mcp/cli-schema.json"
        if ((Test-Path $toolsJson) -and (Test-Path $cliSchema)) {
            try {
                $toolsArr = Get-Content $toolsJson -Raw | ConvertFrom-Json
                Doctor-Pass "tools.json + cli-schema.json ($($toolsArr.Count) MCP tools registered)"
            } catch {
                Doctor-Warn "tools.json / cli-schema.json present but unreadable" "Start the MCP server to regenerate: node pforge-mcp/server.mjs"
            }
        } else {
            Doctor-Warn "tools.json or cli-schema.json missing" "Start the MCP server once to auto-generate: node pforge-mcp/server.mjs"
        }

        Write-Host ""
    }

    # ═══════════════════════════════════════════════════════════════
    # 4d-ii. FORGE-MASTER STUDIO (Phase-29)
    # ═══════════════════════════════════════════════════════════════
    $forgeMasterDir = Join-Path $RepoRoot "pforge-master"
    $forgeMasterServer = Join-Path $forgeMasterDir "server.mjs"
    $forgeMasterLifecycle = Join-Path $forgeMasterDir "src/lifecycle.mjs"
    if (Test-Path $forgeMasterDir) {
        Write-Host "Forge-Master Studio (Phase-29):" -ForegroundColor Cyan

        if (Test-Path $forgeMasterServer) { Doctor-Pass "pforge-master/server.mjs" }
        else { Doctor-Warn "pforge-master/server.mjs missing" "Re-run 'pforge self-update' to restore" }

        if (Test-Path $forgeMasterLifecycle) { Doctor-Pass "pforge-master/src/lifecycle.mjs (status/logs backend)" }
        else { Doctor-Warn "pforge-master/src/lifecycle.mjs missing" "'pforge forge-master status|logs' will fail" }

        # pforge-master declares @modelcontextprotocol/sdk + ws as RUNTIME deps
        # (not just dev). setup.ps1/pforge.ps1 self-update both auto-run
        # `npm install` here, but verify post-hoc — a stale install or skipped
        # update will silently fail at server start.
        $forgeMasterModules = Join-Path $forgeMasterDir "node_modules"
        $forgeMasterPkg = Join-Path $forgeMasterDir "package.json"
        if (Test-Path $forgeMasterPkg) {
            if (Test-Path $forgeMasterModules) {
                Doctor-Pass "pforge-master dependencies installed"
            } else {
                Doctor-Warn "pforge-master/node_modules missing" "Run: cd pforge-master && npm install"
            }
        }

        Write-Host ""
    }

    # ═══════════════════════════════════════════════════════════════
    # 4d-iii. PFORGE-SDK (shared helper library)
    # ═══════════════════════════════════════════════════════════════
    # pforge-sdk is a helper library shipped alongside pforge-mcp. It has
    # NO runtime deps (intentional) — code in pforge-mcp imports it via
    # relative paths like '../../pforge-sdk/src/...'. Missing files here
    # crash opt-in features (lattice, notifications, hallmark, memory-upgrade,
    # forge-master chat). Validation is presence-only.
    $forgeSdkDir = Join-Path $RepoRoot "pforge-sdk"
    $forgeSdkClient = Join-Path $forgeSdkDir "src/client.mjs"
    if (Test-Path $forgeSdkDir) {
        Write-Host "pforge-sdk:" -ForegroundColor Cyan
        if (Test-Path $forgeSdkClient) {
            Doctor-Pass "pforge-sdk/src/client.mjs"
        } else {
            Doctor-Warn "pforge-sdk/src/client.mjs missing" "Re-run 'pforge self-update' to restore — deep imports from pforge-mcp will fail"
        }
        Write-Host ""
    }

    # ═══════════════════════════════════════════════════════════════
    # 4e. DASHBOARD & SITE ASSETS
    # ═══════════════════════════════════════════════════════════════
    $dashboardHtml = Join-Path $RepoRoot "pforge-mcp/dashboard/index.html"
    $dashboardJs = Join-Path $RepoRoot "pforge-mcp/dashboard/app.js"
    if ((Test-Path $dashboardHtml) -or (Test-Path $dashboardJs)) {
        Write-Host "Dashboard:" -ForegroundColor Cyan

        if (Test-Path $dashboardHtml) { Doctor-Pass "dashboard/index.html" }
        else { Doctor-Warn "dashboard/index.html missing" "MCP dashboard will not render" }

        if (Test-Path $dashboardJs) { Doctor-Pass "dashboard/app.js" }
        else { Doctor-Warn "dashboard/app.js missing" "MCP dashboard has no frontend logic" }

        # Phase-29: Forge-Master Studio tab controller
        $dashboardForgeMasterJs = Join-Path $RepoRoot "pforge-mcp/dashboard/forge-master.js"
        if (Test-Path $dashboardForgeMasterJs) { Doctor-Pass "dashboard/forge-master.js (Forge-Master Studio tab)" }
        else { Doctor-Warn "dashboard/forge-master.js missing (Phase-29)" "Re-run 'pforge self-update' to restore Forge-Master Studio tab" }

        # Dashboard screenshots for docs — only inside the plan-forge dev repo.
        # Downstream consumers don't need to populate docs/assets/dashboard/.
        if ($isPlanForgeDevRepo) {
            $screenshotDir = Join-Path $RepoRoot "docs/assets/dashboard"
            if (Test-Path $screenshotDir) {
                $expectedScreenshots = @("progress.png", "runs.png", "cost.png", "actions.png", "config.png", "traces.png", "skills.png", "replay.png", "extensions.png")
                $found = (Get-ChildItem -Path $screenshotDir -Filter "*.png" -File).Name
                $missing = $expectedScreenshots | Where-Object { $_ -notin $found }
                if ($missing.Count -eq 0) {
                    Doctor-Pass "$($expectedScreenshots.Count) dashboard screenshots in docs/assets/dashboard/"
                } else {
                    Doctor-Warn "Missing $($missing.Count) screenshot(s): $($missing -join ', ')" "Run: node pforge-mcp/capture-screenshots.mjs"
                }
            } else {
                Doctor-Warn "docs/assets/dashboard/ not found" "Run: node pforge-mcp/capture-screenshots.mjs to generate"
            }
        }

        # Site images — only relevant inside the plan-forge dev repo itself.
        # These are plan-forge's marketing assets (og-card, hero, etc.); downstream projects
        # never need them. Detect dev-repo by presence of presets/ + pforge-mcp/server.mjs.
        $siteAssetsDir = Join-Path $RepoRoot "docs/assets"
        if ($isPlanForgeDevRepo -and (Test-Path $siteAssetsDir)) {
            $siteImages = @("og-card.webp", "hero-illustration.webp", "problem-80-20-wall.webp")
            $siteMissing = $siteImages | Where-Object { -not (Test-Path (Join-Path $siteAssetsDir $_)) }
            if ($siteMissing.Count -eq 0) {
                Doctor-Pass "$($siteImages.Count) site images (WebP)"
            } else {
                Doctor-Warn "Missing site image(s): $($siteMissing -join ', ')" "Generate with forge_generate_image MCP tool"
            }
        }

        Write-Host ""
    }

    # ═══════════════════════════════════════════════════════════════
    # 4f. LIFECYCLE HOOKS
    # ═══════════════════════════════════════════════════════════════
    # Hooks can come from THREE sources:
    #   1. Filesystem: .github/hooks/<HookName>.{ps1,sh,mjs,js,md}
    #   2. Config: .forge.json -> hooks.{preDeploy,postSlice,preAgentHandoff,...} (camelCase)
    #   3. Config: .github/hooks/plan-forge.json -> hooks.{SessionStart,PreToolUse,...} (PascalCase)
    # Smith reconciles all three — a hook is "present" if ANY source defines it.
    $hooksDir = Join-Path $RepoRoot ".github/hooks"
    $hasHookFiles = Test-Path $hooksDir
    $hookConfig = $null
    if (Test-Path $configPath) {
        try {
            $cfgForHooks = Get-Content $configPath -Raw | ConvertFrom-Json
            if ($cfgForHooks.hooks) { $hookConfig = $cfgForHooks.hooks }
        } catch {
            Write-Verbose "Could not parse .forge.json for hook config: $($_.Exception.Message)"
        }
    }

    # Source 3: .github/hooks/plan-forge.json (shipped by `pforge update` from templates/)
    $hooksJsonConfig = $null
    $hooksJsonPath = Join-Path $hooksDir "plan-forge.json"
    if (Test-Path $hooksJsonPath) {
        try {
            $hooksJsonRaw = Get-Content $hooksJsonPath -Raw | ConvertFrom-Json
            if ($hooksJsonRaw.hooks) { $hooksJsonConfig = $hooksJsonRaw.hooks }
        } catch {
            Write-Verbose "Could not parse .github/hooks/plan-forge.json: $($_.Exception.Message)"
        }
    }

    if ($hasHookFiles -or $hookConfig -or $hooksJsonConfig) {
        Write-Host "Lifecycle Hooks:" -ForegroundColor Cyan
        # One check for both shells: pforge-mcp/hook-status.mjs prints "Hook|sources" per hook.
        $allExpectedHooks = @()
        $hookCount = 0
        $hookSources = @{}
        $hookStatusCli = @((Join-Path $RepoRoot "pforge-mcp/hook-status.mjs"), (Join-Path $PSScriptRoot "pforge-mcp/hook-status.mjs")) | Where-Object { Test-Path $_ } | Select-Object -First 1
        if ($hookStatusCli) {
            foreach ($row in @(& node $hookStatusCli --project $RepoRoot 2>$null)) {
                $parts = "$row" -split '\|', 2
                if (-not $parts[0]) { continue }
                $allExpectedHooks += $parts[0]
                if ($parts.Count -gt 1 -and $parts[1]) {
                    $hookCount++
                    $hookSources[$parts[0]] = $parts[1] -replace ',', '+'
                }
            }
        }
        if ($allExpectedHooks.Count -eq 0) {
            Doctor-Warn "Could not check lifecycle hooks (pforge-mcp/hook-status.mjs missing)" "Run 'pforge self-update'"
        } elseif ($hookCount -eq $allExpectedHooks.Count) {
            Doctor-Pass "$hookCount/$($allExpectedHooks.Count) lifecycle hooks present (core + LiveGuard)"
        } elseif ($hookCount -gt 0) {
            $hookMissing = $allExpectedHooks | Where-Object { -not $hookSources.ContainsKey($_) }
            Doctor-Pass "$hookCount/$($allExpectedHooks.Count) hooks present"
            if ($hookMissing.Count -gt 0) {
                if ($isPlanForgeDevRepo) {
                    # Framework dev repo ships hooks via templates/.github/hooks/ — the dev repo itself doesn't consume them.
                    Doctor-Pass "Hooks missing locally (expected in framework dev repo — consumers get them via 'pforge self-update'): $($hookMissing -join ', ')"
                } else {
                    Doctor-Warn "Missing hooks: $($hookMissing -join ', ')" "Run 'pforge self-update' to install missing hook files, or add entries under 'hooks' in .forge.json"
                }
            }
        } else {
            if ($isPlanForgeDevRepo) {
                Doctor-Pass "No lifecycle hooks in framework dev repo (consumers get them via 'pforge self-update')"
            } else {
                Doctor-Warn "No lifecycle hooks found" "Run 'pforge self-update' to install hooks, or define them under 'hooks' in .forge.json"
            }
        }
        Write-Host ""
    }

    # ═══════════════════════════════════════════════════════════════
    # 4g. EXTENSIONS & SPEC KIT
    # ═══════════════════════════════════════════════════════════════
    $catalogPath = Join-Path $RepoRoot "extensions/catalog.json"
    if (Test-Path $catalogPath) {
        Write-Host "Extensions:" -ForegroundColor Cyan
        try {
            $catalog = Get-Content $catalogPath -Raw | ConvertFrom-Json
            $extCount = 0
            if ($catalog.extensions) { $extCount = $catalog.extensions.Count }
            Doctor-Pass "Extension catalog valid ($extCount extension(s))"

            if ($catalog.speckit_compatible -eq $true) {
                Doctor-Pass "Spec Kit compatible"
            }
        } catch {
            Doctor-Fail "extensions/catalog.json has invalid JSON" "Fix the JSON syntax"
        }
        Write-Host ""
    }

    # ═══════════════════════════════════════════════════════════════
    # 4h. VERSION & CHANGELOG SYNC
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Version & Changelog:" -ForegroundColor Cyan

    $versionPath = Join-Path $RepoRoot "VERSION"
    $changelogPath = Join-Path $RepoRoot "CHANGELOG.md"

    if (-not $isPlanForgeDevRepo) {
        # A project's own VERSION / CHANGELOG are its business — older installs copied
        # Plan Forge's there and updates never refreshed them, so they are not the
        # installed version. That comes from the packages, which must also agree.
        $consistencyHelper = Join-Path $RepoRoot "pforge-mcp/install-consistency.mjs"
        $consistency = $null
        if (Test-Path $consistencyHelper) {
            try { $consistency = (& node $consistencyHelper --project $RepoRoot 2>$null | Select-LastJsonLine) | ConvertFrom-Json } catch { $consistency = $null }
        }
        if ($consistency -and $consistency.frameworkVersion) {
            if (@($consistency.issues).Count -eq 0) {
                Doctor-Pass "Plan Forge v$($consistency.frameworkVersion) installed (packages agree)"
            } else {
                foreach ($issue in @($consistency.issues)) { Doctor-Warn $issue.message $issue.fix }
            }
        }
        if (Test-Path $versionPath) { Doctor-Pass "Project VERSION: $((Get-Content $versionPath -Raw).Trim()) (your project's file; Plan Forge does not change it)" }
        if (Test-Path $changelogPath) { Doctor-Pass "CHANGELOG.md present (tracks your project, not Plan Forge)" }
    } elseif (Test-Path $versionPath) {
        $currentVer = (Get-Content $versionPath -Raw).Trim()
        Doctor-Pass "VERSION: $currentVer"
    } else {
        Doctor-Warn "VERSION file not found"
    }

    if ($isPlanForgeDevRepo -and (Test-Path $changelogPath)) {
        $clContent = Get-Content $changelogPath -Raw
        if ($clContent -match "\[v?$([regex]::Escape($currentVer))\]|## v?$([regex]::Escape($currentVer))") {
            Doctor-Pass "CHANGELOG.md has entry for v$currentVer"
        } elseif ($currentVer -match '-dev\b') {
            # Between-release state — '-dev' versions don't ship a CHANGELOG entry until cut.
            Doctor-Pass "CHANGELOG.md present (v$currentVer is between-release; entry added at release cut)"
        } else {
            # Framework repo: VERSION == release cadence, so every bump needs a CHANGELOG line.
            Doctor-Warn "CHANGELOG.md missing entry for v$currentVer" "Add a '## [$currentVer] — <date>' section with release notes"
        }
    } elseif ($isPlanForgeDevRepo) {
        Doctor-Warn "CHANGELOG.md not found"
    }

    Write-Host ""

    # ═══════════════════════════════════════════════════════════════
    # 4c. QUORUM MODE
    # ═══════════════════════════════════════════════════════════════
    if (Test-Path $configPath) {
        try {
            $config = Get-Content $configPath -Raw | ConvertFrom-Json
            if ($config.quorum) {
                Write-Host "Quorum Mode:" -ForegroundColor Cyan
                $q = $config.quorum
                $enabled = if ($q.enabled) { "enabled" } else { "disabled" }
                $auto = if ($q.auto) { "auto (threshold: $($q.threshold))" } else { "forced (all slices)" }
                Doctor-Pass "Quorum $enabled — mode: $auto"

                # Check models
                if ($q.models -and $q.models.Count -gt 0) {
                    $modelList = $q.models -join ", "
                    Doctor-Pass "Quorum models: $modelList"

                    # Verify each model is available in gh copilot
                    $ghAvailable = Get-Command "gh" -ErrorAction SilentlyContinue
                    if ($ghAvailable) {
                        foreach ($m in $q.models) {
                            $testResult = & gh copilot -- -p "ping" --model $m --no-ask-user 2>&1 | Out-String
                            if ($testResult -match "not available") {
                                Doctor-Warn "Quorum model '$m' not available in gh copilot" "Run 'gh copilot -- --help' to see available models, or update .forge.json"
                            }
                        }
                    }
                } else {
                    Doctor-Warn "Quorum models not configured" "Add models array to .forge.json quorum block"
                }

                # Threshold sanity check (default raised to 5 on 2026-05-21)
                if ($q.threshold -and ($q.threshold -lt 3 -or $q.threshold -gt 9)) {
                    Doctor-Warn "Quorum threshold $($q.threshold) is unusual (recommended: 5-8)" "Most projects use threshold 5-8 for balanced cost/quality"
                }

                # Reviewer model
                if ($q.reviewerModel) {
                    Doctor-Pass "Reviewer model: $($q.reviewerModel)"
                } else {
                    Doctor-Pass "Reviewer model: default (claude-opus-5.5)"
                }

                Write-Host ""
            }
        } catch {
            Write-Verbose "Could not parse quorum config: $($_.Exception.Message)"
        }
    }

    # ═══════════════════════════════════════════════════════════════
    # 5. COMMON PROBLEMS
    # ═══════════════════════════════════════════════════════════════
    Write-Host "Common Problems:" -ForegroundColor Cyan

    $problemsFound = $false

    # 5a. Duplicate instruction files (same base name, different case)
    $instrDir = Join-Path $RepoRoot ".github/instructions"
    if (Test-Path $instrDir) {
        $instrFiles = Get-ChildItem -Path $instrDir -Filter "*.instructions.md" -File
        $lowerNames = @{}
        foreach ($f in $instrFiles) {
            $lower = $f.Name.ToLower()
            if ($lowerNames.ContainsKey($lower)) {
                Doctor-Fail "Duplicate instruction: $($f.Name) and $($lowerNames[$lower])" "Remove one of the duplicates from .github/instructions/"
                $problemsFound = $true
            }
            else {
                $lowerNames[$lower] = $f.Name
            }
        }
    }

    # 5b. Orphaned agents — referenced in AGENTS.md but file missing
    $agentsMdPath = Join-Path $RepoRoot "AGENTS.md"
    $agentsDir = Join-Path $RepoRoot ".github/agents"
    if ((Test-Path $agentsMdPath) -and (Test-Path $agentsDir)) {
        $agentsMdContent = Get-Content $agentsMdPath -Raw
        $referencedAgents = [regex]::Matches($agentsMdContent, '`([^`]+\.agent\.md)`') | ForEach-Object { $_.Groups[1].Value }
        $actualAgents = Get-ChildItem -Path $agentsDir -Filter "*.agent.md" -File | ForEach-Object { $_.Name }

        foreach ($ref in $referencedAgents) {
            if ($ref -notin $actualAgents) {
                Doctor-Warn "AGENTS.md references '$ref' but file not found in .github/agents/" "Remove from AGENTS.md or run 'pforge self-update'"
                $problemsFound = $true
            }
        }
    }

    # 5c. Instruction files with missing or broken applyTo frontmatter
    if (Test-Path $instrDir) {
        foreach ($f in (Get-ChildItem -Path $instrDir -Filter "*.instructions.md" -File)) {
            $content = Get-Content $f.FullName -Raw
            if ($content -match '^---\s*\n') {
                if ($content -notmatch 'applyTo\s*:') {
                    Doctor-Warn "$($f.Name) has frontmatter but no applyTo pattern" "Add 'applyTo: **' or a specific glob pattern"
                    $problemsFound = $true
                }
            }
        }
    }

    # 5d. copilot-instructions.md still has placeholders
    # Skipped in the framework dev repo: the root file IS the template baseline
    # that downstream projects receive — it's supposed to contain placeholders.
    if ((Test-Path $copilotInstr) -and -not $isPlanForgeDevRepo) {
        $ciContent = Get-Content $copilotInstr -Raw
        $placeholders = @('<YOUR PROJECT NAME>', '<YOUR TECH STACK>', '<YOUR BUILD COMMAND>', '<YOUR TEST COMMAND>', '<YOUR LINT COMMAND>', '<YOUR DEV COMMAND>', '<DATE>')
        $foundPlaceholders = @()
        foreach ($ph in $placeholders) {
            if ($ciContent -match [regex]::Escape($ph)) {
                $foundPlaceholders += $ph
            }
        }
        if ($foundPlaceholders.Count -gt 0) {
            Doctor-Warn "copilot-instructions.md has $($foundPlaceholders.Count) unresolved placeholder(s): $($foundPlaceholders -join ', ')" "Edit .github/copilot-instructions.md and fill in your project details"
            $problemsFound = $true
        }
    }

    # 5e. Roadmap file missing
    # Skipped in the framework dev repo: it uses root ROADMAP.md, not DEPLOYMENT-ROADMAP.md (which is a consumer template).
    $roadmapPath = Join-Path $RepoRoot "docs/plans/DEPLOYMENT-ROADMAP.md"
    if (-not (Test-Path $roadmapPath) -and -not $isPlanForgeDevRepo) {
        Doctor-Warn "DEPLOYMENT-ROADMAP.md not found" "Run 'pforge init' or create docs/plans/DEPLOYMENT-ROADMAP.md"
        $problemsFound = $true
    }

    if (-not $problemsFound) {
        Doctor-Pass "No common problems detected"
    }

    # ═══════════════════════════════════════════════════════════════
    # 6. ORCHESTRATOR STATUS
    # ═══════════════════════════════════════════════════════════════
    Write-Host ""
    Write-Host "Orchestrator:" -ForegroundColor White

    $runsDir = Join-Path $RepoRoot ".forge/runs"
    if (Test-Path $runsDir) {
        $runDirs = Get-ChildItem -Path $runsDir -Directory | Sort-Object Name -Descending
        if ($runDirs.Count -gt 0) {
            $latestRun = $runDirs[0]
            $summaryPath = Join-Path $latestRun.FullName "summary.json"
            if (Test-Path $summaryPath) {
                $summary = Get-Content $summaryPath -Raw | ConvertFrom-Json
                $runStatus = $summary.status
                $passed = $summary.results.passed
                $failed = $summary.results.failed
                $report = $summary.report
                if ($runStatus -eq 'completed') {
                    Doctor-Pass "Last run: $report"
                } else {
                    Doctor-Warn "Last run: $runStatus ($passed passed, $failed failed)"
                }
            } else {
                Doctor-Warn "Last run has no summary (may be in-progress)" "Check .forge/runs/ for details"
            }
            Doctor-Pass "$($runDirs.Count) run(s) in .forge/runs/"
        } else {
            Doctor-Pass "No runs yet — use 'pforge run-plan <plan>' to execute a plan"
        }
    } else {
        Doctor-Pass "Orchestrator ready — use 'pforge run-plan <plan>' to execute a plan"
    }

    # Check orchestrator.mjs exists
    $orchestratorPath = Join-Path $RepoRoot "pforge-mcp/orchestrator.mjs"
    if (Test-Path $orchestratorPath) {
        Doctor-Pass "pforge-mcp/orchestrator.mjs present"
    } else {
        Doctor-Warn "pforge-mcp/orchestrator.mjs not found" "Run setup again or update from Plan Forge source"
    }

    # ═══════════════════════════════════════════════════════════════
    # 7. FORGE + LIVEGUARD INTELLIGENCE
    # ═══════════════════════════════════════════════════════════════
    $forgeDir = Join-Path $RepoRoot ".forge"
    if (Test-Path $forgeDir) {
        Write-Host ""
        Write-Host "Intelligence:" -ForegroundColor Cyan

        # Forge Intelligence: model performance → escalation tuning
        $perfFile = Join-Path $forgeDir "model-performance.json"
        if (Test-Path $perfFile) {
            try {
                $perf = Get-Content $perfFile -Raw | ConvertFrom-Json
                $perfCount = if ($perf -is [System.Array]) { $perf.Count } else { 0 }
                if ($perfCount -ge 5) {
                    Doctor-Pass "Model performance: $perfCount records — escalation chain auto-tuning active"
                } elseif ($perfCount -gt 0) {
                    Doctor-Pass "Model performance: $perfCount record(s) — need 5+ for auto-tuning"
                }
            } catch { Doctor-Pass "Model performance file present" }
        }

        # Cost calibration
        $costFile = Join-Path $forgeDir "cost-history.json"
        if (Test-Path $costFile) {
            Doctor-Pass "Cost history present — estimate calibration active"
        }

        # Quorum history → adaptive threshold
        $quorumFile = Join-Path $forgeDir "quorum-history.jsonl"
        if (-not (Test-Path $quorumFile)) { $quorumFile = Join-Path $forgeDir "quorum-history.json" } # G2.1 legacy
        if (Test-Path $quorumFile) {
            Doctor-Pass "Quorum history present — adaptive threshold active"
        }

        # LiveGuard Intelligence
        $regHistory = Join-Path $forgeDir "regression-history.jsonl"
        if (-not (Test-Path $regHistory)) { $regHistory = Join-Path $forgeDir "regression-history.json" } # G2.1 legacy
        if (Test-Path $regHistory) {
            Doctor-Pass "Regression history present — test trend tracking active"
        }

        $healthDna = Join-Path $forgeDir "health-dna.jsonl"
        if (-not (Test-Path $healthDna)) { $healthDna = Join-Path $forgeDir "health-dna.json" } # G2.1 legacy
        if (Test-Path $healthDna) {
            Doctor-Pass "Health DNA present — decay detection active"
        }

        $lgMemories = Join-Path $forgeDir "liveguard-memories.jsonl"
        if (Test-Path $lgMemories) {
            $memCount = (Get-Content $lgMemories | Measure-Object).Count
            Doctor-Pass "LiveGuard memories: $memCount captured finding(s)"
        }

        $obQueue = Join-Path $forgeDir "openbrain-queue.jsonl"
        if (Test-Path $obQueue) {
            $queueCount = (Get-Content $obQueue | Measure-Object).Count
            Doctor-Pass "OpenBrain queue: $queueCount thought(s) pending ingestion"
        }

        # Tool count check
        $toolsJson = Join-Path $RepoRoot "pforge-mcp/tools.json"
        if (Test-Path $toolsJson) {
            try {
                $tools = Get-Content $toolsJson -Raw | ConvertFrom-Json
                $toolCount = if ($tools -is [System.Array]) { $tools.Count } else { 0 }
                $lgTools = $tools | Where-Object { $_.name -match 'drift|incident|dep_watch|regression|runbook|hotspot|health_trend|alert_triage|deploy_journal|secret_scan|env_diff|fix_proposal|quorum_analyze|liveguard_run' }
                $lgCount = if ($lgTools) { @($lgTools).Count } else { 0 }
                Doctor-Pass "$toolCount MCP tools ($lgCount LiveGuard) in tools.json"
            } catch {
                Write-Verbose "Could not parse .forge/tools.json: $($_.Exception.Message)"
            }
        }
    }

    # ═══════════════════════════════════════════════════════════════
    # 8. CRUCIBLE (v2.37 / Phase CRUCIBLE-02 Slice 02.2)
    # ═══════════════════════════════════════════════════════════════
    # The Crucible funnel (forge_crucible_submit → ask → preview → finalize)
    # persists every smelt under .forge/crucible/ and every manual-import
    # bypass into .forge/crucible/manual-imports.jsonl. Surfacing the counts
    # here gives the forge operator a one-glance answer to "is the Crucible
    # gate healthy?" without having to open the dashboard.
    $crucibleDir = Join-Path $RepoRoot ".forge/crucible"
    Write-Host ""
    Write-Host "Crucible:" -ForegroundColor Cyan

    if (Test-Path $crucibleDir) {
        $smeltFiles = @(Get-ChildItem -Path $crucibleDir -Filter "*.json" -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notin @("config.json", "phase-claims.json") })

        if ($smeltFiles.Count -eq 0) {
            Doctor-Pass "No smelts yet — run 'forge_crucible_submit' to start the funnel"
        } else {
            $counts = @{ in_progress = 0; finalized = 0; abandoned = 0; other = 0 }
            foreach ($f in $smeltFiles) {
                try {
                    $smelt = Get-Content $f.FullName -Raw | ConvertFrom-Json
                    $st = if ($smelt.status) { "$($smelt.status)" } else { "other" }
                    if ($counts.ContainsKey($st)) { $counts[$st]++ } else { $counts.other++ }
                } catch { $counts.other++ }
            }
            Doctor-Pass "$($smeltFiles.Count) smelt(s): $($counts.finalized) finalized, $($counts.in_progress) in-progress, $($counts.abandoned) abandoned"

            # Stalled in-progress smelts ≥ 7 days old are worth surfacing — likely
            # abandoned but never explicitly closed, which clutters the dashboard.
            $staleCutoff = (Get-Date).AddDays(-7)
            $stale = @($smeltFiles | Where-Object { $_.LastWriteTime -lt $staleCutoff } |
                ForEach-Object {
                    try {
                        $s = Get-Content $_.FullName -Raw | ConvertFrom-Json
                        if ($s.status -eq "in_progress") { $_ }
                    } catch {
                        Write-Verbose "Could not parse smelt file $($_.FullName): $($_.Exception.Message)"
                    }
                })
            if ($stale.Count -gt 0) {
                Doctor-Warn "$($stale.Count) in-progress smelt(s) idle for 7+ days" "Abandon them with 'forge_crucible_abandon' or resume via the dashboard"
            }
        }

        # Config file — Slice 01.5
        $cfgFile = Join-Path $crucibleDir "config.json"
        if (Test-Path $cfgFile) {
            Doctor-Pass "Crucible config present — governance overrides active"
        }

        # Manual-import audit trail — Slice 01.4
        $manualLog = Join-Path $crucibleDir "manual-imports.jsonl"
        if (Test-Path $manualLog) {
            $mImports = @(Get-Content $manualLog -ErrorAction SilentlyContinue)
            if ($mImports.Count -gt 0) {
                Doctor-Pass "$($mImports.Count) manual-import bypass(es) recorded"
            }
        }

        # Phase claims — atomic phase-number allocation
        $phaseClaims = Join-Path $crucibleDir "phase-claims.json"
        if (Test-Path $phaseClaims) {
            try {
                $claims = Get-Content $phaseClaims -Raw | ConvertFrom-Json
                $claimCount = if ($claims.claims) { @($claims.claims).Count } else { 0 }
                Doctor-Pass "$claimCount phase number(s) claimed atomically"
            } catch {
                Write-Verbose "Could not parse phase-claims.json: $($_.Exception.Message)"
            }
        }
    } else {
        Doctor-Pass "Crucible inactive — no .forge/crucible/ directory yet"
    }

    # ═══════════════════════════════════════════════════════════════
    # 9. TEMPERING (Phase TEMPER-01 Slice 01.2)
    # ═══════════════════════════════════════════════════════════════
    # The Tempering subsystem (forge_tempering_scan → forge_tempering_status)
    # parses existing coverage reports and flags layers below configured
    # minima. Surfacing freshness + gap counts here gives the forge operator
    # a one-glance answer to "is my test coverage honest?" without having
    # to open the dashboard.
    $temperingDir = Join-Path $RepoRoot ".forge/tempering"
    Write-Host ""
    Write-Host "Tempering:" -ForegroundColor Cyan

    if (Test-Path $temperingDir) {
        $scanFiles = @(Get-ChildItem -Path $temperingDir -Filter "scan-*.json" -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending)

        if ($scanFiles.Count -eq 0) {
            Doctor-Pass "No Tempering scans yet — run 'forge_tempering_scan' to establish a baseline"
        } else {
            $latest = $scanFiles[0]
            try {
                $scan = Get-Content $latest.FullName -Raw | ConvertFrom-Json
                $status = if ($scan.status) { "$($scan.status)" } else { "unknown" }
                $ageDays = [Math]::Floor(((Get-Date) - $latest.LastWriteTime).TotalDays)
                $gapCount = if ($scan.coverageVsMinima) { @($scan.coverageVsMinima).Count } else { 0 }
                Doctor-Pass "$($scanFiles.Count) scan(s); latest: $status, $gapCount gap(s), $ageDays day(s) old"

                # Stale-scan warning mirrors the watcher anomaly rule
                # `tempering-scan-stale` (7-day cutoff).
                if ($ageDays -ge 7) {
                    Doctor-Warn "Latest scan is $ageDays days old" "Re-run 'forge_tempering_scan' — coverage drifts fast"
                }

                # Below-minimum warning mirrors the `tempering-coverage-below-minimum`
                # watcher rule (≥ 5-point gap). Only surface inside the plan-forge
                # dev repo — downstream projects may have `.forge/tempering/`
                # state seeded from pforge but unrelated to their own coverage.
                if ($scan.coverageVsMinima -and $isPlanForgeDevRepo) {
                    $belowMin = @($scan.coverageVsMinima | Where-Object { $_.gap -ge 5 })
                    if ($belowMin.Count -gt 0) {
                        Doctor-Warn "$($belowMin.Count) coverage layer(s) below minimum by ≥ 5 points" "Run 'forge_tempering_status' to inspect the gap report"
                    }
                }
            } catch {
                Doctor-Warn "Latest scan record could not be parsed" "File: $($latest.Name)"
            }
        }

        # Config file — seeded on first scan, never overwritten.
        $tempCfg = Join-Path $temperingDir "config.json"
        if (Test-Path $tempCfg) {
            Doctor-Pass "Tempering config present — enterprise minima active"
        }

        # TEMPER-02 Slice 02.2 — run record summary. Each
        # `run-*.json` is produced by forge_tempering_run (post-slice hook
        # or manual). We report the latest verdict so operators spot a
        # failing slice without digging into the dashboard.
        $runFiles = @(Get-ChildItem -Path $temperingDir -Filter "run-*.json" -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending)
        if ($runFiles.Count -gt 0) {
            $latestRun = $runFiles[0]
            try {
                $run = Get-Content $latestRun.FullName -Raw | ConvertFrom-Json
                $verdict = if ($run.verdict) { "$($run.verdict)" } else { "unknown" }
                $runAgeMin = [Math]::Floor(((Get-Date) - $latestRun.LastWriteTime).TotalMinutes)
                $scannerCount = if ($run.scanners) { @($run.scanners).Count } else { 0 }
                $totalPass = 0; $totalFail = 0
                if ($run.scanners) {
                    foreach ($sc in $run.scanners) {
                        if ($sc.pass) { $totalPass += $sc.pass }
                        if ($sc.fail) { $totalFail += $sc.fail }
                    }
                }
                Doctor-Pass "$($runFiles.Count) run(s); latest: $verdict, $totalPass pass / $totalFail fail across $scannerCount scanner(s), $runAgeMin min old"
                if (($verdict -eq "fail" -or $verdict -eq "error" -or $verdict -eq "budget-exceeded") -and $isPlanForgeDevRepo) {
                    Doctor-Warn "Latest Tempering run verdict=$verdict" "Open $($latestRun.Name) for per-scanner detail"
                }
            } catch {
                Doctor-Warn "Latest run record could not be parsed" "File: $($latestRun.Name)"
            }
        }
    } else {
        Doctor-Pass "Tempering inactive — no .forge/tempering/ directory yet"
    }

    # ═══════════════════════════════════════════════════════════════
    # BUG REGISTRY (Phase BUG-01+)
    # ═══════════════════════════════════════════════════════════════
    Write-Host ""
    Write-Host "Bug Registry:" -ForegroundColor Cyan

    $bugsDir = Join-Path $RepoRoot ".forge/bugs"
    if (Test-Path $bugsDir) {
        $bugFiles = @(Get-ChildItem -Path $bugsDir -Filter "*.json" -File -ErrorAction SilentlyContinue)
        if ($bugFiles.Count -eq 0) {
            Doctor-Pass "Bug registry empty — no open bugs tracked"
        } else {
            $open = 0; $resolved = 0; $critical = 0; $high = 0
            foreach ($bf in $bugFiles) {
                try {
                    $bug = Get-Content $bf.FullName -Raw | ConvertFrom-Json
                    $status = if ($bug.status) { "$($bug.status)".ToLower() } else { "open" }
                    if ($status -eq "resolved" -or $status -eq "closed" -or $status -eq "fixed") { $resolved++ } else { $open++ }
                    $sev = if ($bug.severity) { "$($bug.severity)".ToLower() } else { "" }
                    if ($sev -eq "critical") { $critical++ }
                    elseif ($sev -eq "high") { $high++ }
                } catch {
                    Write-Verbose "Could not parse bug file $($bf.FullName): $($_.Exception.Message)"
                }
            }
            Doctor-Pass "$($bugFiles.Count) total; $open open, $resolved resolved ($critical critical, $high high)"
            if ($critical -gt 0) {
                Doctor-Warn "$critical critical bug(s) open" "Run 'forge_bug_list --severity=critical' via MCP to triage"
            }
        }
    } else {
        Doctor-Pass "Bug registry inactive — no .forge/bugs/ directory yet"
    }

    # ═══════════════════════════════════════════════════════════════
    # NOTIFICATIONS (Phase NOTIFY-01+)
    # ═══════════════════════════════════════════════════════════════
    Write-Host ""
    Write-Host "Notifications:" -ForegroundColor Cyan

    $forgeCfg = Join-Path $RepoRoot ".forge.json"
    if (Test-Path $forgeCfg) {
        try {
            $cfg = Get-Content $forgeCfg -Raw | ConvertFrom-Json
            if ($cfg.notifications) {
                $adapterNames = @()
                foreach ($prop in $cfg.notifications.PSObject.Properties) {
                    if ($prop.Name -ne 'enabled' -and $prop.Value) {
                        $adapterNames += $prop.Name
                    }
                }
                if ($adapterNames.Count -gt 0) {
                    Doctor-Pass "Configured: $($adapterNames -join ', ')"
                } else {
                    Doctor-Pass "notifications block present — no adapters configured"
                }
            } else {
                Doctor-Pass "No notifications block — adapters inactive (optional)"
            }
        } catch {
            Doctor-Warn ".forge.json invalid JSON — notifications check skipped" "Validate the file with a JSON parser"
        }
    } else {
        Doctor-Pass "No .forge.json — notifications inactive (optional)"
    }

    # ═══════════════════════════════════════════════════════════════
    # L2 TIMELINE / SEARCH SOURCES (Phase SEARCH-01+)
    # ═══════════════════════════════════════════════════════════════
    # The unified timeline+search surface indexes events from these L2
    # stores. Missing directories don't fail the smith — they just mean
    # that source contributes no events yet.
    Write-Host ""
    Write-Host "Timeline / Search sources:" -ForegroundColor Cyan

    $l2Sources = @(
        @{ Path = ".forge/runs";         Label = "runs" },
        @{ Path = ".forge/memory";       Label = "memories" },
        @{ Path = ".forge/crucible";     Label = "crucible" },
        @{ Path = ".forge/tempering";    Label = "tempering" },
        @{ Path = ".forge/bugs";         Label = "bugs" },
        @{ Path = ".forge/incidents";    Label = "incidents" }
    )
    $activeCount = 0
    foreach ($src in $l2Sources) {
        $p = Join-Path $RepoRoot $src.Path
        if (Test-Path $p) {
            $n = @(Get-ChildItem -Path $p -File -Recurse -ErrorAction SilentlyContinue).Count
            if ($n -gt 0) { $activeCount++ }
        }
    }
    Doctor-Pass "$activeCount of $($l2Sources.Count) L2 source(s) with indexable events"

    # ═══════════════════════════════════════════════════════════════
    # SUMMARY
    # ═══════════════════════════════════════════════════════════════
    Write-Host ""
    Write-Host "────────────────────────────────────────────────────" -ForegroundColor Gray
    $summaryColor = if ($doc.Fail -gt 0) { 'Red' } elseif ($doc.Warn -gt 0) { 'Yellow' } else { 'Green' }
    Write-Host "  Results:  $($doc.Pass) passed  |  $($doc.Fail) failed  |  $($doc.Warn) warnings" -ForegroundColor $summaryColor
    Write-Host "────────────────────────────────────────────────────" -ForegroundColor Gray

    if ($doc.Fail -gt 0) {
        Write-Host ""
        Write-Host "Fix the $($doc.Fail) issue(s) above for the best Plan Forge experience." -ForegroundColor Red
        exit 1
    }
    elseif ($doc.Warn -gt 0) {
        Write-Host ""
        Write-Host "$($doc.Warn) warning(s) — review the suggestions above." -ForegroundColor Yellow
        exit 0
    }
    else {
        Write-Host ""
        Write-Host "Your forge is ready. Happy smithing!" -ForegroundColor Green
        exit 0
    }
}

# ─── Command: run-plan ─────────────────────────────────────────────────
function Invoke-RunPlan {
    if ($Arguments.Count -lt 1) {
        Write-Host "ERROR: Missing plan path" -ForegroundColor Red
        Write-Host "Usage: pforge run-plan <plan-file> [--estimate] [--assisted] [--model <name>] [--worker <name>] [--resume-from <N>] [--dry-run] [--foreground] [--no-quorum] [--quorum] [--quorum=auto] [--quorum-threshold <N>] [--with-grok] [--with-grok-cli] [--strict-gates] [--manual-import [--manual-import-source <human|speckit|grandfather>] [--manual-import-reason <text>]] [--only-slices <expr>] [--no-tempering]" -ForegroundColor Yellow
        exit 1
    }

    # Issue #181: scan all args for the first non-flag token instead of always
    # using $Arguments[0]. Previously `pforge run-plan --quorum=power plan.md`
    # treated "--quorum=power" as the plan path and crashed.
    # Flags that consume the NEXT arg as their value — skip past them when
    # hunting for the plan path.
    $valueConsumingFlags = @(
        '--model', '--worker', '--resume-from', '--quorum-threshold',
        '--manual-import-source', '--manual-import-reason', '--only-slices'
    )
    $planPath = $null
    $i = 0
    while ($i -lt $Arguments.Count) {
        $arg = $Arguments[$i]
        if ($valueConsumingFlags -contains $arg) {
            $i += 2  # skip flag + its value
            continue
        }
        if ($arg.StartsWith('--')) {
            $i += 1  # bare boolean flag
            continue
        }
        $planPath = $arg
        break
    }
    if (-not $planPath) {
        Write-Host "ERROR: Missing plan path (saw only flags)" -ForegroundColor Red
        Write-Host "Usage: pforge run-plan <plan-file> [--estimate] [--assisted] [--model <name>] [--worker <name>] ..." -ForegroundColor Yellow
        exit 1
    }
    $fullPlanPath = Join-Path $RepoRoot $planPath
    if (-not (Test-Path $fullPlanPath)) {
        Write-Host "ERROR: Plan file not found: $planPath" -ForegroundColor Red
        exit 1
    }

    # Parse flags
    $estimate    = $Arguments -contains '--estimate'
    $assisted    = $Arguments -contains '--assisted'
    $dryRun      = $Arguments -contains '--dry-run'
    $foreground  = $Arguments -contains '--foreground'
    $noQuorum    = $Arguments -contains '--no-quorum'
    $manualImport = $Arguments -contains '--manual-import'
    $strictGates = $Arguments -contains '--strict-gates'
    $withGrok    = $Arguments -contains '--with-grok'
    $withGrokCli = $Arguments -contains '--with-grok-cli'
    $model       = $null
    $resumeFrom  = $null
    $quorumArg   = $null
    $quorumThreshold = $null
    $manualImportSource = $null
    $manualImportReason = $null
    $onlySlices = $null
    $worker = $null
    $noTempering = $Arguments -contains '--no-tempering'

    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        if ($Arguments[$i] -eq '--model' -and ($i + 1) -lt $Arguments.Count) {
            $model = $Arguments[$i + 1]
        }
        if ($Arguments[$i] -eq '--worker' -and ($i + 1) -lt $Arguments.Count) {
            $worker = $Arguments[$i + 1]
        }
        if ($Arguments[$i] -eq '--resume-from' -and ($i + 1) -lt $Arguments.Count) {
            $resumeFrom = $Arguments[$i + 1]
        }
        if ($Arguments[$i] -like '--quorum*') {
            $quorumArg = $Arguments[$i]
        }
        if ($Arguments[$i] -eq '--quorum-threshold' -and ($i + 1) -lt $Arguments.Count) {
            $quorumThreshold = $Arguments[$i + 1]
        }
        if ($Arguments[$i] -eq '--manual-import-source' -and ($i + 1) -lt $Arguments.Count) {
            $manualImportSource = $Arguments[$i + 1]
        }
        if ($Arguments[$i] -eq '--manual-import-reason' -and ($i + 1) -lt $Arguments.Count) {
            $manualImportReason = $Arguments[$i + 1]
        }
        if ($Arguments[$i] -eq '--only-slices' -and ($i + 1) -lt $Arguments.Count) {
            $onlySlices = $Arguments[$i + 1]
        }
    }

    if ($quorumArg -like '--quorum=*') {
        $quorumVal = $quorumArg.Substring(9)
        $enumsCli = Join-Path $RepoRoot "pforge-mcp/bin/enums-cli.mjs"
        if (Test-Path $enumsCli) {
            $validModes = @(node $enumsCli --enum QUORUM_MODES 2>$null)
            if ($validModes.Count -gt 0 -and $quorumVal -notin $validModes) {
                Write-Host "ERROR: Invalid --quorum mode '$quorumVal'. Valid: $($validModes -join ', ')" -ForegroundColor Red
                exit 1
            }
        }
    }

    $mode = if ($assisted) { 'assisted' } else { 'auto' }

    Write-ManualSteps "run-plan" @(
        "Parse plan to extract slices and validation gates"
        "Execute each slice via CLI worker (gh copilot) or human (assisted mode)"
        "Validate build/test gates at each slice boundary"
        "Write results to .forge/runs/<timestamp>/"
    )

    # Build node args
    $nodeArgs = @(
        (Join-Path $RepoRoot 'pforge-mcp/orchestrator.mjs'),
        '--run', $fullPlanPath,
        '--mode', $mode
    )
    if ($estimate)        { $nodeArgs += '--estimate' }
    if ($dryRun)          { $nodeArgs += '--dry-run' }
    if ($model)           { $nodeArgs += '--model'; $nodeArgs += $model }
    if ($worker)          { $nodeArgs += '--worker'; $nodeArgs += $worker }
    if ($resumeFrom)      { $nodeArgs += '--resume-from'; $nodeArgs += $resumeFrom }
    if ($noQuorum)        { $nodeArgs += '--no-quorum' }
    elseif ($quorumArg)   { $nodeArgs += $quorumArg }
    if ($quorumThreshold) { $nodeArgs += '--quorum-threshold'; $nodeArgs += $quorumThreshold }
    if ($manualImport)    { $nodeArgs += '--manual-import' }
    if ($strictGates)     { $nodeArgs += '--strict-gates' }
    if ($withGrokCli)     { $nodeArgs += '--with-grok-cli' }
    elseif ($withGrok)    { $nodeArgs += '--with-grok' }
    if ($manualImportSource) { $nodeArgs += '--manual-import-source'; $nodeArgs += $manualImportSource }
    if ($manualImportReason) { $nodeArgs += '--manual-import-reason'; $nodeArgs += $manualImportReason }
    if ($onlySlices)      { $nodeArgs += '--only-slices'; $nodeArgs += $onlySlices }
    if ($noTempering)     { $nodeArgs += '--no-tempering' }

    # Delegate to orchestrator
    Write-Host ""
    if ($estimate) {
        Write-Host "Estimating cost for: $planPath" -ForegroundColor Cyan
        Write-Host ""
        & node @nodeArgs
    } elseif ($dryRun) {
        Write-Host "Dry run for: $planPath" -ForegroundColor Cyan
        Write-Host ""
        & node @nodeArgs
    } elseif ($foreground) {
        # Blocking mode — useful for debugging or CI pipelines
        if ($assisted) {
            Write-Host "Starting assisted execution (foreground): $planPath" -ForegroundColor Cyan
            Write-Host "You code in VS Code, orchestrator validates gates." -ForegroundColor DarkGray
        } else {
            Write-Host "Starting full auto execution (foreground): $planPath" -ForegroundColor Cyan
        }
        Write-Host ""
        & node @nodeArgs
    } else {
        # Background mode — default for interactive use
        if ($assisted) {
            Write-Host "Starting assisted execution (background): $planPath" -ForegroundColor Cyan
            Write-Host "You code in VS Code, orchestrator validates gates." -ForegroundColor DarkGray
        } else {
            Write-Host "Starting full auto execution (background): $planPath" -ForegroundColor Cyan
        }
        Write-Host ""
        # Issue #197 (v3.3.3): spawn a hidden pwsh host instead of node directly.
        # Start-Process node -WindowStyle Hidden loses the console handle on Windows;
        # gh copilot CLI then silently dies on startup because it requires an attached
        # console (TTY). A hidden pwsh process allocates its own console, which node
        # and gh copilot inherit, so the worker survives and events flow normally.
        # Output (stdout + stderr merged via *>&1) is captured by Tee-Object.
        # Prior approach (Issue #188 / v2.96.3): separate -RedirectStandardOutput /
        # -RedirectStandardError on a bare node process — that fixed EPIPE crashes
        # but did not restore the console handle that gh copilot requires.
        $pidDir = Join-Path (Get-Location) '.forge'
        if (-not (Test-Path $pidDir)) { New-Item -ItemType Directory -Path $pidDir -Force | Out-Null }
        $orchLogsDir = Join-Path $pidDir 'orchestrator-logs'
        if (-not (Test-Path $orchLogsDir)) { New-Item -ItemType Directory -Path $orchLogsDir -Force | Out-Null }
        $stamp = (Get-Date -Format 'yyyyMMdd-HHmmss')
        $orchLog = Join-Path $orchLogsDir "orch-$stamp.log"  # combined stdout+stderr

        $innerCmd = Get-BackgroundHostCommand -NodeArgs $nodeArgs -LogPath $orchLog

        $proc = Start-Process -FilePath 'pwsh' -PassThru -WindowStyle Hidden `
            -ArgumentList '-NoProfile', '-NoLogo', '-NonInteractive', '-Command', $innerCmd
        # Record PID to .forge/last-orch.pid so chain runners and external tooling
        # can attach without scraping Write-Host output (which bypasses stdout).
        try {
            Set-Content -Path (Join-Path $pidDir 'last-orch.pid') -Value $proc.Id -NoNewline -Encoding ASCII
        } catch {
            Write-Verbose "Could not write .forge/last-orch.pid (non-fatal): $($_.Exception.Message)"
        }
        Write-Host "Orchestrator running in background  PID: $($proc.Id)" -ForegroundColor Green
        Write-Host "Monitor : pforge status" -ForegroundColor DarkGray
        Write-Host "Logs    : .forge/runs/ (latest sub-directory)" -ForegroundColor DarkGray
        Write-Host "Log     : $orchLog" -ForegroundColor DarkGray
        Write-Host "Stop    : Stop-Process -Id $($proc.Id)" -ForegroundColor DarkGray
    }
}

# The command the hidden pwsh host runs for background run-plan: node in the
# foreground with merged output teed to the log. Single-quoting each arg keeps
# paths with spaces intact. A hidden console uses the OEM code page, so without
# the UTF-8 setting node's output reached the log as mojibake.
function Get-BackgroundHostCommand {
    param([string[]]$NodeArgs, [string]$LogPath)
    $quote = { param($value) "'" + ($value -replace "'", "''") + "'" }
    $quotedNodeArgs = ($NodeArgs | ForEach-Object { & $quote $_ }) -join ' '
    return "[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new(`$false); & node $quotedNodeArgs *>&1 | Tee-Object -FilePath $(& $quote $LogPath)"
}

# ─── Command: version-bump (Fix 3 + Fix 10) ───────────────────────────
function Get-VersionTargets {
    param([string]$newVersion)
    return @(
        [PSCustomObject]@{ File = "VERSION";                    Strategy = 'Overwrite';    Pattern = $null;                                   Replace = $null;                                                                                            Desc = "VERSION file";              Optional = $false },
        [PSCustomObject]@{ File = "package.json";               Strategy = 'RegexReplace'; Pattern = '"version":\s*"[^"]+"';                  Replace = "`"version`": `"$newVersion`"";                                                                   Desc = "root package.json";         Optional = $false },
        [PSCustomObject]@{ File = "pforge-mcp/package.json";    Strategy = 'RegexReplace'; Pattern = '"version":\s*"[^"]+"';                  Replace = "`"version`": `"$newVersion`"";                                                                   Desc = "MCP package.json";          Optional = $false },
        [PSCustomObject]@{ File = "pforge-master/package.json"; Strategy = 'RegexReplace'; Pattern = '"version":\s*"[^"]+"';                  Replace = "`"version`": `"$newVersion`"";                                                                   Desc = "Forge-Master package.json"; Optional = $false },
        [PSCustomObject]@{ File = "docs/index.html";            Strategy = 'RegexReplace'; Pattern = 'Dogfooded · v[\d.]+';                   Replace = "Dogfooded · v$newVersion";                                                                       Desc = "index.html hero badge";     Optional = $false },
        [PSCustomObject]@{ File = "docs/index.html";            Strategy = 'RegexReplace'; Pattern = '>v[\d.]+</div>';                        Replace = ">v$($newVersion -replace '\.\d+$', '')</div>";                                                   Desc = "index.html stats card";     Optional = $false },
        [PSCustomObject]@{ File = "README.md";                  Strategy = 'RegexReplace'; Pattern = 'v1\.0 → v[\d.]+';                       Replace = "v1.0 → v$($newVersion -replace '\.\d+$', '')";                                                  Desc = "README track record";       Optional = $true  },
        [PSCustomObject]@{ File = "ROADMAP.md";                 Strategy = 'RegexReplace'; Pattern = '\*\*v[\d.]+\*\* \(\d{4}-\d{2}-\d{2}\)'; Replace = "**v$newVersion** ($(Get-Date -Format 'yyyy-MM-dd'))"; Desc = "ROADMAP current release";    Optional = $false }
    )
}

# ─── Command: pending (#302) ───────────────────────────────────────────
function Invoke-Pending {
    $helper = Join-Path $RepoRoot "pforge-mcp/update-pending.mjs"
    if (-not (Test-Path $helper)) {
        Write-Host "ERROR: pforge-mcp/update-pending.mjs not found. Run 'pforge self-update' to install it." -ForegroundColor Red
        exit 1
    }
    & node $helper @Arguments --project $RepoRoot
    exit $LASTEXITCODE
}

function Invoke-VersionBump {
    if ($Arguments.Count -lt 1) {
        Write-Host "ERROR: Version required." -ForegroundColor Red
        Write-Host "  Usage: pforge version-bump <version>" -ForegroundColor Yellow
        Write-Host "  Example: pforge version-bump 2.14.0" -ForegroundColor Yellow
        exit 1
    }

    $newVersion = $Arguments[0]
    Write-Host ""
    Write-Host "Version Bump: → v$newVersion" -ForegroundColor Cyan
    Write-Host "─────────────────────────────────────" -ForegroundColor DarkGray

    $targets = Get-VersionTargets $newVersion

    $updated = 0
    foreach ($t in $targets) {
        $filePath = Join-Path $RepoRoot $t.File
        if (Test-Path $filePath) {
            switch ($t.Strategy) {
                'Overwrite' {
                    Write-Utf8File $filePath $newVersion -NoNewline
                    Write-Host "  ✅ $($t.Desc)" -ForegroundColor Green
                    $updated++
                }
                'RegexReplace' {
                    $content = Get-Content $filePath -Raw
                    if ($content -match $t.Pattern) {
                        $content = $content -replace $t.Pattern, $t.Replace
                        Write-Utf8File $filePath $content -NoNewline
                        Write-Host "  ✅ $($t.Desc)" -ForegroundColor Green
                        $updated++
                    } else {
                        if ($t.Optional) {
                            Write-Host "  ⏭️  $($t.Desc) — pattern not found (optional)" -ForegroundColor DarkGray
                        } else {
                            Write-Host "  ⚠️  $($t.Desc) — pattern not found" -ForegroundColor Yellow
                        }
                    }
                }
                default { throw "Unknown version-bump strategy '$($t.Strategy)' for target '$($t.File)'." }
            }
        } else {
            if ($t.Optional) {
                Write-Host "  ⏭️  $($t.File) not found (optional, skipping)" -ForegroundColor DarkGray
            } else {
                Write-Host "  ⚠️  $($t.File) not found" -ForegroundColor Yellow
            }
        }
    }

    Write-Host ""
    Write-Host "Updated $updated/$($targets.Count) targets to v$newVersion" -ForegroundColor Green
    Write-Host "Don't forget: Update CHANGELOG.md manually with release notes." -ForegroundColor DarkGray
}

# ─── Command: org-rules ────────────────────────────────────────────────
function Invoke-OrgRules {
    # Parse sub-command and flags
    $subCmd   = if ($Arguments.Count -gt 0) { $Arguments[0] } else { 'export' }
    $format   = 'github'
    $outFile  = $null

    for ($i = 1; $i -lt $Arguments.Count; $i++) {
        if ($Arguments[$i] -eq '--format' -and ($i + 1) -lt $Arguments.Count) {
            $format = $Arguments[$i + 1]; $i++
        } elseif ($Arguments[$i] -like '--format=*') {
            $format = $Arguments[$i].Substring(9)
        } elseif ($Arguments[$i] -eq '--output' -and ($i + 1) -lt $Arguments.Count) {
            $outFile = $Arguments[$i + 1]; $i++
        } elseif ($Arguments[$i] -like '--output=*') {
            $outFile = $Arguments[$i].Substring(9)
        }
    }

    if ($subCmd -ne 'export') {
        Write-Host "ERROR: Unknown org-rules sub-command '$subCmd'. Use: export" -ForegroundColor Red
        exit 1
    }

    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║       Plan Forge — Org Rules Export                          ║" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""

    # Try the MCP server REST API first (port 3100)
    $serverUrl = "http://localhost:3100/api/tool/org-rules"
    $body = @{ format = $format } | ConvertTo-Json
    if ($outFile) { $body = @{ format = $format; output = $outFile } | ConvertTo-Json }

    try {
        $response = Invoke-RestMethod -Uri $serverUrl -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 5
        if ($outFile) {
            Write-Host "  ✅ Org rules exported to: $outFile" -ForegroundColor Green
        } else {
            Write-Host $response
        }
        return
    } catch {
        # Server not running — fall back to inline Node.js
    }

    # Fallback: run inline node script
    $nodeScript = @'
const fs=require('fs'),path=require('path'),cwd=process.cwd();
const fmt=process.env.ORG_RULES_FORMAT||'github';
const outFile=process.env.ORG_RULES_OUTPUT||'';
const instrDir=path.join(cwd,'.github','instructions');
const instrFiles=fs.existsSync(instrDir)?fs.readdirSync(instrDir).filter(f=>f.endsWith('.instructions.md')).sort().map(f=>path.join(instrDir,f)):[];
const versionFile=path.join(cwd,'VERSION');
const version=fs.existsSync(versionFile)?fs.readFileSync(versionFile,'utf8').trim():'unknown';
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
'@

    $env:ORG_RULES_FORMAT = $format
    $env:ORG_RULES_OUTPUT  = if ($outFile) { $outFile } else { '' }

    node -e $nodeScript

    Remove-Item Env:ORG_RULES_FORMAT -ErrorAction SilentlyContinue
    Remove-Item Env:ORG_RULES_OUTPUT  -ErrorAction SilentlyContinue
}

# ─── Command: incident ─────────────────────────────────────────────────
function Invoke-Incident {
    $description = if ($Arguments.Count -gt 0) { $Arguments[0] } else { $null }
    if (-not $description) {
        Write-Host "ERROR: description is required. Usage: pforge incident `"<description>`" [--severity S] [--files f1,f2] [--resolved-at ISO]" -ForegroundColor Red
        exit 1
    }

    $severity   = "medium"
    $files      = @()
    $resolvedAt = $null

    for ($i = 1; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--severity' {
                if (($i + 1) -lt $Arguments.Count) { $severity = $Arguments[$i + 1]; $i++ }
            }
            '--files' {
                if (($i + 1) -lt $Arguments.Count) { $files = $Arguments[$i + 1] -split ','; $i++ }
            }
            '--resolved-at' {
                if (($i + 1) -lt $Arguments.Count) { $resolvedAt = $Arguments[$i + 1]; $i++ }
            }
        }
    }

    Write-ManualSteps "incident" @(
        "Build incident payload (description, severity, files, resolvedAt)"
        "POST to /api/incident on the MCP server"
        "Append record to .forge/incidents.jsonl"
        "Dispatch bridge notification if onCall configured in .forge.json"
    )

    $port = 3100
    $payload = @{ description = $description; severity = $severity; files = $files }
    if ($resolvedAt) { $payload.resolvedAt = $resolvedAt }
    $body = $payload | ConvertTo-Json -Compress

    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/incident" -Method POST `
            -ContentType "application/json" -Body $body -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F6A8} Incident Captured" -ForegroundColor Red
        Write-Host "   ID:          $($response.id)" -ForegroundColor White
        Write-Host "   Description: $($response.description)" -ForegroundColor White
        $severityColor = switch ($response.severity) { 'critical' { 'Red' } 'high' { 'DarkYellow' } 'medium' { 'Yellow' } default { 'White' } }
        Write-Host "   Severity:    $($response.severity)" -ForegroundColor $severityColor
        Write-Host "   Captured at: $($response.capturedAt)" -ForegroundColor White
        if ($response.resolvedAt) {
            $mttrMin = [math]::Round($response.mttr / 60000, 1)
            Write-Host "   Resolved at: $($response.resolvedAt)" -ForegroundColor Green
            Write-Host "   MTTR:        $mttrMin minutes" -ForegroundColor Green
        } else {
            Write-Host "   MTTR:        pending (supply --resolved-at when resolved)" -ForegroundColor DarkGray
        }
        if ($response.files -and $response.files.Count -gt 0) {
            Write-Host "   Files:       $($response.files -join ', ')" -ForegroundColor White
        }
        Write-Host "   Saved to:    .forge/incidents.jsonl" -ForegroundColor DarkGray
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: deploy-log ──────────────────────────────────────────────
function Invoke-DeployLog {
    $version = if ($Arguments.Count -gt 0) { $Arguments[0] } else { $null }
    if (-not $version) {
        Write-Host "ERROR: version is required. Usage: pforge deploy-log `"<version>`" [--by CI] [--notes `"...`"] [--slice S]" -ForegroundColor Red
        exit 1
    }

    $by    = "unknown"
    $notes = $null
    $slice = $null

    for ($i = 1; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--by' {
                if (($i + 1) -lt $Arguments.Count) { $by = $Arguments[$i + 1]; $i++ }
            }
            '--notes' {
                if (($i + 1) -lt $Arguments.Count) { $notes = $Arguments[$i + 1]; $i++ }
            }
            '--slice' {
                if (($i + 1) -lt $Arguments.Count) { $slice = $Arguments[$i + 1]; $i++ }
            }
        }
    }

    Write-ManualSteps "deploy-log" @(
        "Build deploy payload (version, by, notes, slice)"
        "POST to /api/deploy-journal on the MCP server"
        "Append record to .forge/deploy-journal.jsonl"
    )

    $port = 3100
    $payload = @{ version = $version; by = $by }
    if ($notes) { $payload.notes = $notes }
    if ($slice) { $payload.slice = $slice }
    $body = $payload | ConvertTo-Json -Compress

    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/deploy-journal" -Method POST `
            -ContentType "application/json" -Body $body -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F680} Deploy Recorded" -ForegroundColor Cyan
        Write-Host "   ID:          $($response.id)" -ForegroundColor White
        Write-Host "   Version:     $($response.version)" -ForegroundColor White
        Write-Host "   By:          $($response.by)" -ForegroundColor White
        Write-Host "   Deployed at: $($response.deployedAt)" -ForegroundColor White
        if ($response.notes) {
            Write-Host "   Notes:       $($response.notes)" -ForegroundColor White
        }
        if ($response.slice) {
            Write-Host "   Slice:       $($response.slice)" -ForegroundColor White
        }
        Write-Host "   Saved to:    .forge/deploy-journal.jsonl" -ForegroundColor DarkGray
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: triage ──────────────────────────────────────────────────
function Invoke-Triage {
    $minSeverity = "low"
    $maxResults  = 20
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--min-severity' { if (($i + 1) -lt $Arguments.Count) { $minSeverity = $Arguments[$i + 1]; $i++ } }
            '--max'          { if (($i + 1) -lt $Arguments.Count) { $maxResults  = [int]$Arguments[$i + 1]; $i++ } }
        }
    }

    Write-ManualSteps "triage" @(
        "Read open incidents from .forge/incidents.jsonl"
        "Read latest drift violations from .forge/drift-history.json"
        "Score each alert: severity_weight * recency_factor"
        "Rank by priority (tiebreak: more recent first)"
    )

    $port = 3100
    try {
        $uri = "http://localhost:$port/api/triage?minSeverity=$minSeverity&max=$maxResults"
        $response = Invoke-RestMethod -Uri $uri -Method GET -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F6A8} Alert Triage ($($response.showing)/$($response.total) alerts, min-severity: $($response.minSeverity))" -ForegroundColor Cyan
        Write-Host ""
        if ($response.alerts.Count -eq 0) {
            Write-Host "   No open alerts found." -ForegroundColor Green
        } else {
            foreach ($a in $response.alerts) {
                $sevColor = switch ($a.severity) { 'critical' { 'Red' } 'high' { 'DarkYellow' } 'medium' { 'Yellow' } default { 'White' } }
                $sourceIcon = if ($a.source -eq 'incident') { "`u{1F6A8}" } else { "`u{1F4CA}" }
                Write-Host "   $sourceIcon [$($a.severity)] $($a.description)" -ForegroundColor $sevColor
                Write-Host "      Priority: $($a.priority)  Source: $($a.source)  ID: $($a.id)" -ForegroundColor DarkGray
            }
        }
        Write-Host ""
        Write-Host "   Generated: $($response.generatedAt)" -ForegroundColor DarkGray
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: runbook ────────────────────────────────────────────────────
function Invoke-Runbook {
    $plan          = $null
    $noIncidents   = $false

    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--no-incidents' { $noIncidents = $true }
            default {
                if (-not $plan -and -not $Arguments[$i].StartsWith('--')) {
                    $plan = $Arguments[$i]
                }
            }
        }
    }

    if (-not $plan) {
        Write-Host "ERROR: plan file is required. Usage: .\pforge.ps1 runbook <plan-file> [--no-incidents]" -ForegroundColor Red
        exit 1
    }

    Write-ManualSteps "runbook" @(
        "Parse the plan file (slices, scope contract, gates)"
        "Collect recent incidents from .forge/incidents.jsonl (unless --no-incidents)"
        "Render a structured Markdown runbook"
        "Save to .forge/runbooks/<plan-name>-runbook.md"
    )

    $port = 3100
    $payload = @{ plan = $plan; includeIncidents = (-not $noIncidents) } | ConvertTo-Json -Compress

    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/runbook" -Method POST `
            -ContentType "application/json" -Body $payload -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F4D6} Runbook Generated" -ForegroundColor Green
        Write-Host "   File:   $($response.runbook)" -ForegroundColor White
        Write-Host "   Slices: $($response.slices)" -ForegroundColor White
        Write-Host "   At:     $($response.generatedAt)" -ForegroundColor DarkGray
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: hotspot ──────────────────────────────────────────────────
function Invoke-Hotspot {
    $top   = 10
    $since = "6 months ago"
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--top'   { if (($i + 1) -lt $Arguments.Count) { $top = [int]$Arguments[$i + 1]; $i++ } }
            '--since' { if (($i + 1) -lt $Arguments.Count) { $since = $Arguments[$i + 1]; $i++ } }
        }
    }

    Write-ManualSteps "hotspot" @(
        "Run git log to collect file change frequency"
        "Rank files by number of commits"
        "Cache results in .forge/hotspot-cache.json (24h TTL)"
        "Return top N hotspot files"
    )

    $port = 3100
    try {
        $encodedSince = [System.Uri]::EscapeDataString($since)
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/hotspots?top=$top&since=$encodedSince" -Method GET -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F525} Git Churn Hotspots" -ForegroundColor Cyan
        Write-Host "   Since:       $($response.since)" -ForegroundColor White
        Write-Host "   Total files: $($response.totalFiles)" -ForegroundColor White
        Write-Host "   Showing:     $($response.showing)" -ForegroundColor White
        Write-Host ""
        $rank = 1
        foreach ($h in $response.hotspots) {
            $bar = "`u{2588}" * [math]::Min($h.commits, 40)
            Write-Host "   $rank. $($h.file) ($($h.commits) commits)" -ForegroundColor Yellow
            Write-Host "      $bar" -ForegroundColor DarkYellow
            $rank++
        }
        Write-Host ""
        Write-Host "   Cached at: $($response.generatedAt)" -ForegroundColor DarkGray
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: dep-watch ────────────────────────────────────────────────
function Invoke-DepWatch {
    Write-ManualSteps "dep-watch" @(
        "Run npm audit / pip-audit to scan dependencies"
        "Diff against previous snapshot (.forge/dep-watch.json)"
        "Report new and resolved vulnerabilities"
    )

    $port = 3100
    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/deps/watch/run" -Method POST -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F50D} Dependency Watch" -ForegroundColor Cyan
        Write-Host "   Total:    $($response.total)" -ForegroundColor White
        Write-Host "   New:      $($response.new_count)" -ForegroundColor $(if ($response.new_count -gt 0) { 'Red' } else { 'Green' })
        Write-Host "   Resolved: $($response.resolved_count)" -ForegroundColor Green
        Write-Host ""
        if ($response.new_vulnerabilities -and $response.new_vulnerabilities.Count -gt 0) {
            Write-Host "   New Vulnerabilities:" -ForegroundColor Red
            foreach ($v in $response.new_vulnerabilities) {
                Write-Host "   - $($v.package) ($($v.severity)): $($v.title)" -ForegroundColor Yellow
            }
            Write-Host ""
        }
        if ($response.resolved -and $response.resolved.Count -gt 0) {
            Write-Host "   Resolved:" -ForegroundColor Green
            foreach ($v in $response.resolved) {
                Write-Host "   - $($v.package): $($v.title)" -ForegroundColor DarkGreen
            }
            Write-Host ""
        }
        Write-Host "   Snapshot: .forge/dep-watch.json" -ForegroundColor DarkGray
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: secret-scan ──────────────────────────────────────────────
function Invoke-SecretScan {
    $since     = "HEAD~1"
    $threshold = 4.0
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--since'     { if (($i + 1) -lt $Arguments.Count) { $since = $Arguments[$i + 1]; $i++ } }
            '--threshold' { if (($i + 1) -lt $Arguments.Count) { $threshold = [double]$Arguments[$i + 1]; $i++ } }
        }
    }

    Write-ManualSteps "secret-scan" @(
        "Run git diff to collect changed lines"
        "Compute Shannon entropy for token-like strings"
        "Flag findings above threshold ($threshold)"
        "Cache results in .forge/secret-scan-cache.json"
    )

    $port = 3100
    try {
        $encodedSince = [System.Uri]::EscapeDataString($since)
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/secret-scan" -Method GET -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F50D} Secret Scan Results" -ForegroundColor Cyan
        if ($null -eq $response.cache) {
            Write-Host "   No scan results yet. Run forge_secret_scan to populate." -ForegroundColor DarkGray
        } else {
            Write-Host "   Since:         $($response.since)" -ForegroundColor White
            Write-Host "   Threshold:     $($response.threshold)" -ForegroundColor White
            Write-Host "   Scanned files: $($response.scannedFiles)" -ForegroundColor White
            if ($response.clean) {
                Write-Host "   Status:        `u{2705} Clean — no secrets detected" -ForegroundColor Green
            } else {
                Write-Host "   Status:        `u{26A0} $($response.findings.Count) finding(s)" -ForegroundColor Yellow
                foreach ($f in $response.findings) {
                    Write-Host "      $($f.file):$($f.line) [$($f.confidence)] entropy=$($f.entropyScore) type=$($f.type)" -ForegroundColor Red
                }
            }
            Write-Host ""
            Write-Host "   Scanned at: $($response.scannedAt)" -ForegroundColor DarkGray
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: env-diff ─────────────────────────────────────────────────
function Invoke-EnvDiff {
    $baseline = ".env"
    $files = ""
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--baseline' { if (($i + 1) -lt $Arguments.Count) { $baseline = $Arguments[$i + 1]; $i++ } }
            '--files'    { if (($i + 1) -lt $Arguments.Count) { $files = $Arguments[$i + 1]; $i++ } }
        }
    }

    Write-ManualSteps "env-diff" @(
        "Read baseline $baseline and compare key names"
        "Detect missing keys across target .env files"
        "Cache results in .forge/env-diff-cache.json (key names only, no values)"
    )

    $port = 3100
    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/env/diff" -Method GET -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F50E} Environment Key Diff" -ForegroundColor Cyan
        if ($null -eq $response.cache) {
            Write-Host "   No diff data yet. Run forge_env_diff to populate." -ForegroundColor DarkGray
        } else {
            Write-Host "   Baseline:       $($response.baseline)" -ForegroundColor White
            Write-Host "   Files compared: $($response.filesCompared)" -ForegroundColor White
            if ($response.summary.clean) {
                Write-Host "   Status:         `u{2705} Clean — all keys aligned" -ForegroundColor Green
            } else {
                Write-Host "   Status:         `u{26A0} $($response.summary.totalGaps) gap(s) found" -ForegroundColor Yellow
                foreach ($pair in $response.pairs) {
                    if (($pair.missingInTarget -and $pair.missingInTarget.Count -gt 0) -or ($pair.missingInBaseline -and $pair.missingInBaseline.Count -gt 0)) {
                        Write-Host "   --- $($pair.file) ---" -ForegroundColor White
                        foreach ($k in $pair.missingInTarget) {
                            Write-Host "      Missing in target: $k" -ForegroundColor Red
                        }
                        foreach ($k in $pair.missingInBaseline) {
                            Write-Host "      Missing in baseline: $k" -ForegroundColor Yellow
                        }
                    }
                }
            }
            Write-Host ""
            Write-Host "   Scanned at: $($response.scannedAt)" -ForegroundColor DarkGray
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: fix-proposal ──────────────────────────────────────────────
function Invoke-FixProposal {
    $source = ""
    $incidentId = ""
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--source'      { if (($i + 1) -lt $Arguments.Count) { $source = $Arguments[$i + 1]; $i++ } }
            '--incident-id' { if (($i + 1) -lt $Arguments.Count) { $incidentId = $Arguments[$i + 1]; $i++ } }
        }
    }

    Write-ManualSteps "fix-proposal" @(
        "Read LiveGuard data (drift, incidents, secrets, regression)"
        "Generate 1-2 slice fix plan"
        "Write to docs/plans/auto/LIVEGUARD-FIX-<id>.md"
        "Append record to .forge/fix-proposals.json"
    )

    $port = 3100
    try {
        $body = @{}
        if ($source)     { $body["source"]     = $source }
        if ($incidentId) { $body["incidentId"] = $incidentId }
        $json = $body | ConvertTo-Json -Compress
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/fix/propose" `
            -Method POST -Body $json -ContentType "application/json" -ErrorAction Stop

        Write-Host ""
        Write-Host "`u{1F527} Fix Proposal" -ForegroundColor Cyan
        if ($response.error) {
            Write-Host "   $($response.error)" -ForegroundColor Yellow
        } elseif ($response.alreadyExists) {
            Write-Host "   Already exists: $($response.plan)" -ForegroundColor DarkGray
        } else {
            Write-Host "   Fix ID:   $($response.fixId)" -ForegroundColor White
            Write-Host "   Source:   $($response.source)" -ForegroundColor White
            Write-Host "   Plan:     $($response.plan)" -ForegroundColor Green
            Write-Host "   Slices:   $($response.sliceCount)" -ForegroundColor White
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: quorum-analyze ───────────────────────────────────────────
function Invoke-QuorumAnalyze {
    $source = ""
    $goal = ""
    $customQuestion = ""
    $quorumSize = 3
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--source'          { if (($i + 1) -lt $Arguments.Count) { $source = $Arguments[$i + 1]; $i++ } }
            '--goal'            { if (($i + 1) -lt $Arguments.Count) { $goal = $Arguments[$i + 1]; $i++ } }
            '--custom-question' { if (($i + 1) -lt $Arguments.Count) { $customQuestion = $Arguments[$i + 1]; $i++ } }
            '--quorum-size'     { if (($i + 1) -lt $Arguments.Count) { $quorumSize = [int]$Arguments[$i + 1]; $i++ } }
        }
    }

    Write-ManualSteps "quorum-analyze" @(
        "Read LiveGuard data from .forge/ (source: $( if ($source) { $source } else { 'all' } ))"
        "Assemble 3-section prompt (context, question, voting instruction)"
        "Return structured prompt object for multi-model dispatch"
    )

    $port = 3100
    try {
        $body = @{ quorumSize = $quorumSize }
        if ($source)         { $body["source"]         = $source }
        if ($customQuestion) { $body["customQuestion"]  = $customQuestion }
        elseif ($goal)       { $body["analysisGoal"]    = $goal }
        $json = $body | ConvertTo-Json -Compress
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/quorum/prompt" `
            -Method POST -Body $json -ContentType "application/json" -ErrorAction Stop

        Write-Host ""
        Write-Host "`u{1F50E} Quorum Analyze" -ForegroundColor Cyan
        if ($response.error) {
            Write-Host "   $($response.error)" -ForegroundColor Yellow
        } else {
            Write-Host "   Question:  $($response.questionUsed)" -ForegroundColor White
            Write-Host "   Tokens:    ~$($response.promptTokenEstimate)" -ForegroundColor White
            Write-Host "   Models:    $($response.suggestedModels -join ', ')" -ForegroundColor White
            Write-Host "   Data age:  $($response.dataSnapshotAge)" -ForegroundColor DarkGray
            Write-Host ""
            Write-Host "   Prompt assembled — pipe to quorum runner or copy from JSON output." -ForegroundColor Green
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: eval ────────────────────────────────────────────────────
function Invoke-Eval {
    $subcommand = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    if ($subcommand -ne 'export') {
        Write-Host "Usage: pforge eval export [--format foundry-jsonl] [--run <id|latest>] [--out <file>] [--include-content]" -ForegroundColor Yellow
        exit 1
    }
    $evalArgs = @($Arguments | Select-Object -Skip 1)
    Push-Location $RepoRoot
    try {
        & node (Join-Path $RepoRoot 'pforge-mcp/eval-export.mjs') '--cwd' $RepoRoot @evalArgs
    } finally {
        Pop-Location
    }
    exit $LASTEXITCODE
}

# ─── Command: foundry ─────────────────────────────────────────────────
function Invoke-Foundry {
    $subcommand = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    $foundryArgs = @($Arguments | Select-Object -Skip 1)
    $module = switch ($subcommand) {
        'register' { Join-Path $RepoRoot 'pforge-mcp/foundry/register.mjs' }
        'eval'     { Join-Path $RepoRoot 'pforge-mcp/foundry/evals.mjs' }
        default {
            Write-Host "Usage: pforge foundry register [--dry-run|--apply] | eval --run <id|latest> --include-content [--fail-on-fail]" -ForegroundColor Yellow
            exit 1
        }
    }
    Push-Location $RepoRoot
    try {
        & node $module '--cwd' $RepoRoot @foundryArgs
    } finally {
        Pop-Location
    }
    exit $LASTEXITCODE
}

# ─── Command: cost ────────────────────────────────────────────────────
function Invoke-Cost {
    $scorecardOnly = $false
    $runs = 20
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        $argument = $Arguments[$i]
        if ($argument -eq '--scorecard') {
            $scorecardOnly = $true
            continue
        }
        if ($argument -eq '--runs') {
            if (($i + 1) -ge $Arguments.Count) {
                Write-Host "ERROR: --runs requires a value." -ForegroundColor Red
                exit 1
            }
            $runs = $Arguments[++$i]
            continue
        }
        if ($argument.StartsWith('--runs=')) {
            $runs = $argument.Substring(7)
            continue
        }
        Write-Host "ERROR: Unknown cost option '$argument'." -ForegroundColor Red
        Write-Host "Usage: pforge cost [--scorecard] [--runs <n>]" -ForegroundColor Yellow
        exit 1
    }

    $costScript = @'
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
'@
    Push-Location $RepoRoot
    try {
        & node --input-type=module -e $costScript $RepoRoot "$scorecardOnly" "$runs"
    } finally {
        Pop-Location
    }
    exit $LASTEXITCODE
}

# ─── Command: health-trend ─────────────────────────────────────────────
function Invoke-HealthTrend {
    $days = 30
    $metrics = ""
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--days'    { if (($i + 1) -lt $Arguments.Count) { $days = [int]$Arguments[$i + 1]; $i++ } }
            '--metrics' { if (($i + 1) -lt $Arguments.Count) { $metrics = $Arguments[$i + 1]; $i++ } }
        }
    }

    Write-ManualSteps "health-trend" @(
        "Read .forge/ operational data (drift, cost, incidents, model performance)"
        "Filter to requested time window ($days days)"
        "Compute per-metric summaries and overall health score"
        "Report trend direction"
    )

    $port = 3100
    try {
        $uri = "http://localhost:$port/api/health-trend?days=$days"
        if ($metrics) { $uri += "&metrics=$metrics" }
        $response = Invoke-RestMethod -Uri $uri -Method GET -ErrorAction Stop
        Write-Host ""
        Write-Host "`u{1F3E5} Health Trend ($($response.days)-day window)" -ForegroundColor Cyan
        Write-Host "   Health Score: $(if ($null -ne $response.healthScore) { $response.healthScore } else { 'N/A' })/100" -ForegroundColor $(if ($response.healthScore -ge 80) { 'Green' } elseif ($response.healthScore -ge 50) { 'Yellow' } else { 'Red' })
        Write-Host "   Trend:        $($response.trend)" -ForegroundColor White
        Write-Host "   Data Points:  $($response.dataPoints)" -ForegroundColor White
        Write-Host ""
        if ($response.drift) {
            Write-Host "   Drift:" -ForegroundColor Yellow
            Write-Host "     Snapshots: $($response.drift.snapshots)  Avg: $(if ($null -ne $response.drift.avg) { $response.drift.avg } else { 'N/A' })  Trend: $($response.drift.trend)"
        }
        if ($response.cost) {
            Write-Host "   Cost:" -ForegroundColor Yellow
            Write-Host "     Runs: $($response.cost.runs)  Total: `$$($response.cost.totalUsd)  Avg/run: `$$($response.cost.avgPerRun)"
        }
        if ($response.incidents) {
            Write-Host "   Incidents:" -ForegroundColor Yellow
            Write-Host "     Total: $($response.incidents.total)  Open: $($response.incidents.open)  Resolved: $($response.incidents.resolved)"
        }
        if ($response.models) {
            Write-Host "   Models:" -ForegroundColor Yellow
            Write-Host "     Total slices: $($response.models.totalSlices)"
        }
        Write-Host ""
        Write-Host "   Generated: $($response.generatedAt)" -ForegroundColor DarkGray
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: drift ────────────────────────────────────────────────────
function Invoke-Drift {
    $threshold = 70
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        if ($Arguments[$i] -eq '--threshold' -and ($i + 1) -lt $Arguments.Count) {
            $threshold = [int]$Arguments[$i + 1]; $i++
        }
    }

    Write-ManualSteps "drift" @(
        "Scan source files for architecture rule violations"
        "Score codebase (100 minus penalties)"
        "Compare against .forge/drift-history.json"
        "Report trend: improving / stable / degrading"
    )

    $port = 3100
    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/drift?threshold=$threshold" -Method GET -ErrorAction Stop
        Write-Host "`n`u{1F4CA} Drift Score: $($response.score)/100" -ForegroundColor $(if ($response.score -ge $threshold) { 'Green' } else { 'Red' })
        Write-Host "   Trend: $($response.trend) ($([char]0x0394)$($response.delta))"
        Write-Host "   Files scanned: $($response.filesScanned)"
        Write-Host "   Violations: $($response.violations.Count)"
        Write-Host "   History entries: $($response.historyLength)"
        if ($response.violations.Count -gt 0) {
            foreach ($v in $response.violations) {
                $color = if ($v.severity -eq 'critical') { 'Red' } else { 'Yellow' }
                Write-Host "   `u{26A0} [$($v.severity)] $($v.file):$($v.line) $($v.rule)" -ForegroundColor $color
            }
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: regression-guard ──────────────────────────────────────────
function Invoke-RegressionGuard {
    $files    = @()
    $plan     = $null
    $failFast = $false

    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch ($Arguments[$i]) {
            '--files' {
                if (($i + 1) -lt $Arguments.Count) { $files = $Arguments[$i + 1] -split ','; $i++ }
            }
            '--plan' {
                if (($i + 1) -lt $Arguments.Count) { $plan = $Arguments[$i + 1]; $i++ }
            }
            '--fail-fast' { $failFast = $true }
        }
    }

    Write-ManualSteps "regression-guard" @(
        "Extract validation gate commands from plan files in docs/plans/"
        "Check each command against the gate allowlist"
        "Execute allowed commands and report passed/failed results"
        "Return structured result with per-gate status"
    )

    $port = 3100
    $payload = @{ files = $files; failFast = $failFast }
    if ($plan) { $payload.plan = $plan }
    $body = $payload | ConvertTo-Json -Compress

    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/regression-guard" -Method POST `
            -ContentType "application/json" -Body $body -ErrorAction Stop
        Write-Host ""
        $icon = if ($response.success) { "`u{2705}" } else { "`u{274C}" }
        $color = if ($response.success) { 'Green' } else { 'Red' }
        Write-Host "$icon Regression Guard: $(if ($response.success) { 'PASSED' } else { 'FAILED' })" -ForegroundColor $color
        Write-Host "   Gates checked: $($response.gatesChecked)"
        Write-Host "   Passed:        $($response.passed)"  -ForegroundColor Green
        if ($response.failed -gt 0) {
            Write-Host "   Failed:        $($response.failed)"  -ForegroundColor Red
        }
        if ($response.blocked -gt 0) {
            Write-Host "   Blocked:       $($response.blocked)" -ForegroundColor Yellow
        }
        if ($response.skipped -gt 0) {
            Write-Host "   Skipped:       $($response.skipped)" -ForegroundColor DarkGray
        }
        foreach ($r in $response.results) {
            if ($r.status -eq 'failed') {
                Write-Host "   `u{274C} Slice $($r.sliceNumber) [$($r.planFile)]: $($r.sliceTitle)" -ForegroundColor Red
                if ($r.output) { Write-Host "      $($r.output)" -ForegroundColor DarkGray }
            } elseif ($r.status -eq 'blocked') {
                Write-Host "   `u{26A0} Slice $($r.sliceNumber) [$($r.planFile)]: BLOCKED — $($r.reason)" -ForegroundColor Yellow
            }
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: drain-memory (Phase-28.4 v2.62.3) ───────────────────────
function Invoke-DrainMemory {
    Write-ManualSteps "drain-memory" @(
        "POST to http://localhost:3100/api/memory/drain with bridge secret"
        "Drain pending OpenBrain queue records via the running MCP server"
        "Print summary of delivered/deferred/dlq counts"
    )

    $port = 3100
    $repoRoot = $RepoRoot
    if (-not $repoRoot) { $repoRoot = (Get-Location).Path }

    # Read bridge secret
    $secret = $null
    $secretPath = Join-Path $repoRoot ".forge" "bridge-secret"
    if (Test-Path $secretPath) {
        $secret = (Get-Content -LiteralPath $secretPath -Raw).Trim()
    }
    if (-not $secret) { $secret = $env:PFORGE_BRIDGE_SECRET }

    $headers = @{ 'Content-Type' = 'application/json' }
    if ($secret) { $headers['Authorization'] = "Bearer $secret" }

    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/memory/drain" -Method POST -Headers $headers -ErrorAction Stop
        if ($response.ok) {
            Write-Host ""
            Write-Host "`u{1F4E4} Drain Memory" -ForegroundColor Cyan
            Write-Host "   Attempted: $($response.attempted)" -ForegroundColor White
            Write-Host "   Delivered: $($response.delivered)" -ForegroundColor Green
            Write-Host "   Deferred:  $($response.deferred)" -ForegroundColor $(if ($response.deferred -gt 0) { 'Yellow' } else { 'White' })
            Write-Host "   DLQ:       $($response.dlq)" -ForegroundColor $(if ($response.dlq -gt 0) { 'Red' } else { 'White' })
            Write-Host "   Duration:  $($response.durationMs)ms" -ForegroundColor DarkGray
            Write-Host ""
        } else {
            Write-Host "ERROR: Drain failed — $($response.error)" -ForegroundColor Red
            exit 1
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: brain (Phase-OPENBRAIN-PROMOTION Slice 5) ────────────────
# Subcommands:
#   pforge brain status [--ping]   — local config check; --ping queries the endpoint
#   pforge brain hint              — print install options (same content as setup wizard)
#
# Reads .vscode/mcp.json and .claude/mcp.json for an 'openbrain' or 'open-brain'
# server entry — mirrors pforge-mcp/memory.mjs#isOpenBrainConfigured exactly.
# Never throws on missing files; never mutates user config.

function Test-OpenBrainConfigured([string]$cwd) {
    $paths = @(
        (Join-Path $cwd ".vscode/mcp.json"),
        (Join-Path $cwd ".claude/mcp.json")
    )
    foreach ($p in $paths) {
        if (Test-Path $p) {
            try {
                $content = Get-Content -LiteralPath $p -Raw -ErrorAction Stop
                if ($content -match 'openbrain' -or $content -match 'open-brain') {
                    return @{ Configured = $true; ConfigPath = $p }
                }
            } catch {
                Write-Verbose "Could not read config file ${p} during OpenBrain detection: $($_.Exception.Message)"
            }
        }
    }
    return @{ Configured = $false; ConfigPath = $null }
}

function Invoke-BrainStatus {
    $doPing = ($Arguments -contains '--ping')
    $cwd = $RepoRoot
    if (-not $cwd) { $cwd = (Get-Location).Path }

    Write-Host ""
    Write-Host "Plan Forge — Brain status (L3 OpenBrain memory)" -ForegroundColor Cyan
    Write-Host ""

    $result = Test-OpenBrainConfigured $cwd
    if ($result.Configured) {
        Write-Host "  ✓ OpenBrain detected in: $($result.ConfigPath)" -ForegroundColor Green
        Write-Host "  L3 status: configured — Reflexion / Auto-skills / Federation are active." -ForegroundColor Green

        if ($doPing) {
            Write-Host ""
            Write-Host "  --ping: opt-in endpoint check is not yet wired (Slice 5 is local-only by default)." -ForegroundColor DarkYellow
            Write-Host "          To verify the endpoint responds, restart your MCP host and inspect the dashboard." -ForegroundColor DarkGray
        }
    } else {
        Write-Host "  ⚠ OpenBrain NOT configured." -ForegroundColor Yellow
        Write-Host "  L3 status: inert — Reflexion / Auto-skills / Federation will not capture across sessions." -ForegroundColor Yellow
        Write-Host ""
        Write-Host "  Run 'pforge brain hint' to see install options." -ForegroundColor Cyan
    }
    Write-Host ""
}

function Invoke-BrainHint {
    Write-Host ""
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host " Recommended: Enable Persistent Memory (OpenBrain)" -ForegroundColor Cyan
    Write-Host "================================================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Plan Forge ships with L1 (Hub) + L2 (.forge/*.jsonl) memory."
    Write-Host "The L3 layer — cross-session semantic memory that powers Reflexion"
    Write-Host "lessons, Auto-skills, and cross-project Federation — requires"
    Write-Host "OpenBrain, a self-hosted MCP server. Plan Forge works without it,"
    Write-Host "but the inner loop only improves over time when L3 is present."
    Write-Host ""
    Write-Host "OpenBrain deploy options:" -ForegroundColor Yellow
    Write-Host "  - Docker Compose       ~5 min   Free                Local dev / single machine"
    Write-Host "  - Supabase Cloud       ~10 min  ~`$0.10-`$0.30/mo     Solo / small team, zero ops"
    Write-Host "  - Kubernetes / Azure   ~30 min  Cloud rates         Teams, federation across repos"
    Write-Host ""
    Write-Host "Full walkthrough:  https://srnichols.github.io/OpenBrain" -ForegroundColor Cyan
    Write-Host "Source repo:       https://github.com/srnichols/OpenBrain" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "After installing, run 'pforge brain status' to confirm Plan Forge sees it." -ForegroundColor Green
    Write-Host ""
}

function Invoke-Brain {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    # Strip the subcommand from $Arguments so child handlers see the right tail.
    if ($Arguments.Count -gt 0) {
        $script:Arguments = @($Arguments | Select-Object -Skip 1)
    }
    switch ($sub) {
        'status'  { Invoke-BrainStatus }
        'hint'    { Invoke-BrainHint }
        'test'    { Invoke-BrainTest }
        'replay'  { Invoke-BrainReplay }
        default {
            Write-Host "Usage: pforge brain <subcommand>" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Subcommands:"
            Write-Host "  status [--ping]              Check whether OpenBrain (L3 memory) is configured"
            Write-Host "  hint                         Print OpenBrain install options"
            Write-Host "  test                         Round-trip a marker thought through capture + search"
            Write-Host "  replay <source> [opts]       Bulk-load a queue.jsonl or markdown source into OpenBrain"
            Write-Host ""
            Write-Host "Replay options:  --dry-run   --project <name>   --rate <ms>   --max <n>"
            Write-Host ""
            Write-Host "See also: pforge drain-memory, https://srnichols.github.io/OpenBrain"
            exit 1
        }
    }
}

# ─── Subcommands: brain test / brain replay (v3.6.0) ────────────────────
# Both delegate to the running MCP server REST endpoints (matches drain-memory
# pattern). Requires the MCP server to be running on localhost:3100 and an
# OpenBrain SSE entry in .vscode/mcp.json or .claude/mcp.json.

function Invoke-BrainTest {
    Write-ManualSteps "brain test" @(
        "POST to http://localhost:3100/api/brain/test with bridge secret"
        "Capture a unique marker thought via OpenBrain capture_thought"
        "Immediately search for the marker via search_thoughts; report round-trip"
    )

    $port = 3100
    $repoRoot = $RepoRoot
    if (-not $repoRoot) { $repoRoot = (Get-Location).Path }

    $secret = $null
    $secretPath = Join-Path $repoRoot ".forge" "bridge-secret"
    if (Test-Path $secretPath) {
        $secret = (Get-Content -LiteralPath $secretPath -Raw).Trim()
    }
    if (-not $secret) { $secret = $env:PFORGE_BRIDGE_SECRET }

    $headers = @{ 'Content-Type' = 'application/json' }
    if ($secret) { $headers['Authorization'] = "Bearer $secret" }

    # Project tag — read from .forge.json when available
    $project = "plan-forge"
    $forgeConfig = Join-Path $repoRoot ".forge.json"
    if (Test-Path $forgeConfig) {
        try {
            $cfg = Get-Content -LiteralPath $forgeConfig -Raw | ConvertFrom-Json
            if ($cfg.projectName) { $project = $cfg.projectName }
        } catch {
            Write-Verbose "Could not parse .forge.json for project name: $($_.Exception.Message)"
        }
    }

    $body = @{ project = $project } | ConvertTo-Json -Compress

    try {
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/brain/test" -Method POST -Headers $headers -Body $body -ErrorAction Stop
        Write-Host ""
        if ($response.ok) {
            Write-Host "🧠 Brain Test — round-trip OK" -ForegroundColor Green
        } else {
            Write-Host "🧠 Brain Test — FAILED" -ForegroundColor Red
        }
        Write-Host "   Endpoint:  $($response.endpoint)" -ForegroundColor DarkGray
        Write-Host "   Marker:    $($response.marker)" -ForegroundColor White
        Write-Host "   Duration:  $($response.durationMs)ms" -ForegroundColor DarkGray
        if ($response.ok) {
            Write-Host "   Captured:  id=$($response.capturedId)" -ForegroundColor Green
        } else {
            $msg = if ($response.error) { $response.error } else { "search returned no hit for the marker" }
            Write-Host "   Error:     $msg" -ForegroundColor Red
            Write-Host ""
            exit 1
        }
        Write-Host ""
    } catch {
        Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "       Is the MCP server running on port $port? Start with: node pforge-mcp/server.mjs" -ForegroundColor DarkGray
        exit 1
    }
}

function Invoke-BrainReplay {
    Write-ManualSteps "brain replay" @(
        "POST to http://localhost:3100/api/brain/replay with the source path"
        "Normalize the source into capture_thought payloads"
        "Stream the payloads via SSE with rate-limit + retries"
        "Write per-record receipt log to .forge/openbrain-replay-<ts>.jsonl"
    )

    if ($Arguments.Count -lt 1) {
        Write-Host "Usage: pforge brain replay <source> [--dry-run] [--project <name>] [--rate <ms>] [--max <n>]" -ForegroundColor Yellow
        Write-Host ""
        Write-Host "  <source>   path (absolute or relative to project root) to a .jsonl queue file,"
        Write-Host "             a single .md file, or a directory of .md files"
        Write-Host ""
        exit 1
    }

    $source = $Arguments[0]
    $dryRun = $false
    $project = $null
    $rate = $null
    $maxRecords = $null

    $i = 1
    while ($i -lt $Arguments.Count) {
        $a = $Arguments[$i]
        switch ($a) {
            '--dry-run' { $dryRun = $true; $i++ }
            '--project' { $project = $Arguments[$i + 1]; $i += 2 }
            '--rate'    { $rate = [int]$Arguments[$i + 1]; $i += 2 }
            '--max'     { $maxRecords = [int]$Arguments[$i + 1]; $i += 2 }
            default     { Write-Host "Unknown option: $a" -ForegroundColor Yellow; $i++ }
        }
    }

    $port = 3100
    $repoRoot = $RepoRoot
    if (-not $repoRoot) { $repoRoot = (Get-Location).Path }

    $secret = $null
    $secretPath = Join-Path $repoRoot ".forge" "bridge-secret"
    if (Test-Path $secretPath) {
        $secret = (Get-Content -LiteralPath $secretPath -Raw).Trim()
    }
    if (-not $secret) { $secret = $env:PFORGE_BRIDGE_SECRET }

    $headers = @{ 'Content-Type' = 'application/json' }
    if ($secret) { $headers['Authorization'] = "Bearer $secret" }

    if (-not $project) {
        $project = "plan-forge"
        $forgeConfig = Join-Path $repoRoot ".forge.json"
        if (Test-Path $forgeConfig) {
            try {
                $cfg = Get-Content -LiteralPath $forgeConfig -Raw | ConvertFrom-Json
                if ($cfg.projectName) { $project = $cfg.projectName }
            } catch {
                Write-Verbose "Could not parse .forge.json for project name: $($_.Exception.Message)"
            }
        }
    }

    $body = @{ source = $source; project = $project; dryRun = $dryRun }
    if ($null -ne $rate) { $body.rate = $rate }
    if ($null -ne $maxRecords) { $body.maxRecords = $maxRecords }
    $bodyJson = $body | ConvertTo-Json -Compress

    try {
        # Replay can take a while for large sources — disable timeout
        $response = Invoke-RestMethod -Uri "http://localhost:$port/api/brain/replay" -Method POST -Headers $headers -Body $bodyJson -TimeoutSec 0 -ErrorAction Stop
        Write-Host ""
        $label = if ($response.dryRun) { "DRY RUN" } else { "live" }
        if ($response.ok) {
            Write-Host "🧠 Brain Replay ($label) — OK" -ForegroundColor Green
        } else {
            Write-Host "🧠 Brain Replay ($label) — partial / failed" -ForegroundColor Yellow
        }
        Write-Host "   Source:    $($response.sourceType) — $($response.source)" -ForegroundColor White
        Write-Host "   Endpoint:  $($response.endpoint)" -ForegroundColor DarkGray
        Write-Host "   Attempted: $($response.attempted)" -ForegroundColor White
        Write-Host "   Sent:      $($response.sent)" -ForegroundColor Green
        $failedColor = if ($response.failed -gt 0) { 'Red' } else { 'White' }
        Write-Host "   Failed:    $($response.failed)" -ForegroundColor $failedColor
        Write-Host "   Skipped:   $($response.skipped)" -ForegroundColor White
        Write-Host "   Duration:  $($response.durationMs)ms" -ForegroundColor DarkGray
        if ($response.receiptLog) {
            Write-Host "   Receipt:   $($response.receiptLog)" -ForegroundColor DarkGray
        }
        if ($response.samples -and $response.samples.Count -gt 0) {
            Write-Host ""
            Write-Host "   Samples:" -ForegroundColor Cyan
            foreach ($s in $response.samples) {
                Write-Host "     [$($s.index)] $($s.content)" -ForegroundColor DarkGray
            }
        }
        if ($response.failures -and $response.failures.Count -gt 0) {
            Write-Host ""
            Write-Host "   Failures (first $($response.failures.Count)):" -ForegroundColor Red
            foreach ($f in $response.failures | Select-Object -First 5) {
                Write-Host "     [$($f.index)] $($f.error) — $($f.contentPreview)" -ForegroundColor DarkGray
            }
        }
        Write-Host ""
        if ($response.failed -gt 0) { exit 1 }
    } catch {
        Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "       Is the MCP server running on port $port? Start with: node pforge-mcp/server.mjs" -ForegroundColor DarkGray
        exit 1
    }
}


# ─── Command: migrate-memory (GX.5 v2.36) ──────────────────────────────
function Invoke-MigrateMemory {
    # GX.5: one-shot merge of legacy `*-history.json` and other misnamed
    # `.json` ledgers into their canonical `.jsonl` siblings. Idempotent;
    # safe to re-run. Always backs up the legacy file as `<name>.json.bak-<date>`
    # before removing it. Pass `-DryRun` to preview without touching files.
    Write-Host ""
    Write-Host "─── pforge migrate-memory (GX.5 v2.36) ───" -ForegroundColor Cyan
    Write-Host ""

    $repoRoot = $RepoRoot
    if (-not $repoRoot) { $repoRoot = (Get-Location).Path }
    $forgeDir = Join-Path $repoRoot ".forge"
    if (-not (Test-Path $forgeDir)) {
        Write-Host "  ℹ  No .forge/ directory found at $repoRoot — nothing to migrate." -ForegroundColor Yellow
        return
    }

    # Look at remaining args for -DryRun flag
    $dryRun = $false
    if ($Arguments) {
        foreach ($a in $Arguments) {
            if ($a -eq '-DryRun' -or $a -eq '--dry-run') { $dryRun = $true }
        }
    }

    # Pairs to migrate: legacy .json → canonical .jsonl
    $pairs = @(
        @{ Legacy = "drift-history.json";      Canonical = "drift-history.jsonl" },
        @{ Legacy = "regression-history.json"; Canonical = "regression-history.jsonl" },
        @{ Legacy = "fix-proposals.json";      Canonical = "fix-proposals.jsonl" }
    )

    $stamp = (Get-Date -Format "yyyy-MM-dd")
    $migrated = 0; $skipped = 0; $merged = 0

    foreach ($p in $pairs) {
        $legacyPath    = Join-Path $forgeDir $p.Legacy
        $canonicalPath = Join-Path $forgeDir $p.Canonical
        $hasLegacy     = Test-Path $legacyPath
        $hasCanonical  = Test-Path $canonicalPath

        if (-not $hasLegacy) {
            Write-Host "  · $($p.Legacy): not present, skipping." -ForegroundColor DarkGray
            $skipped++
            continue
        }

        $legacyLines = @()
        try {
            $legacyLines = Get-Content -LiteralPath $legacyPath -ErrorAction Stop |
                Where-Object { $_ -and $_.Trim().Length -gt 0 }
        } catch {
            Write-Host "  ❌ Could not read $($p.Legacy): $_" -ForegroundColor Red
            continue
        }

        $canonicalLines = @()
        if ($hasCanonical) {
            try {
                $canonicalLines = Get-Content -LiteralPath $canonicalPath -ErrorAction Stop |
                    Where-Object { $_ -and $_.Trim().Length -gt 0 }
            } catch {
                Write-Verbose "Could not read canonical thoughts file ${canonicalPath}: $($_.Exception.Message)"
            }
        }

        # Dedupe by exact line text (records are JSON; equal text == equal record)
        $seen = New-Object 'System.Collections.Generic.HashSet[string]'
        $combined = New-Object 'System.Collections.Generic.List[string]'
        foreach ($line in $canonicalLines) { if ($seen.Add($line)) { $combined.Add($line) | Out-Null } }
        $newFromLegacy = 0
        foreach ($line in $legacyLines) {
            if ($seen.Add($line)) { $combined.Add($line) | Out-Null; $newFromLegacy++ }
        }

        if ($dryRun) {
            Write-Host "  [dry-run] $($p.Legacy) -> $($p.Canonical): would merge $newFromLegacy new of $($legacyLines.Count) legacy line(s); total after = $($combined.Count)" -ForegroundColor Yellow
            continue
        }

        # Write merged canonical
        try {
            Write-Utf8File $canonicalPath ($combined -join "`n")
            # Rename legacy to .bak-<date>
            $bakPath = "$legacyPath.bak-$stamp"
            if (Test-Path $bakPath) { $bakPath = "$legacyPath.bak-$stamp-$([guid]::NewGuid().ToString('N').Substring(0,6))" }
            Move-Item -LiteralPath $legacyPath -Destination $bakPath -Force
            Write-Host "  ✅ $($p.Legacy) -> $($p.Canonical): merged $newFromLegacy new line(s); legacy backed up as $(Split-Path $bakPath -Leaf)" -ForegroundColor Green
            $migrated++
            $merged += $newFromLegacy
        } catch {
            Write-Host "  ❌ Failed to migrate $($p.Legacy): $_" -ForegroundColor Red
        }
    }

    Write-Host ""
    if ($dryRun) {
        Write-Host "─── dry-run complete — no files modified ───" -ForegroundColor Yellow
    } else {
        Write-Host "─── migrate-memory complete: $migrated migrated, $skipped skipped, $merged new line(s) merged ───" -ForegroundColor Cyan
    }
}

# ─── Command: forge-home-cleanup (Issue #203) ──────────────────────────
# Moves ephemeral .forge/ files (logs, tmp, release-notes, meta-bug drafts)
# to .forge/archive/<YYYY-MM>/ and optionally prunes old archive slots.
#
# Usage:
#   pforge forge-home-cleanup [--dry-run] [--no-confirm] [--max-age-days=90]
function Invoke-ForgeHomeCleanup {
    $scriptPath = Join-Path $PSScriptRoot "scripts\forge-home-cleanup.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: forge-home-cleanup.mjs not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    $nodeArgs = @($scriptPath) + $Arguments
    & node @nodeArgs
    exit $LASTEXITCODE
}

# ─── Command: local-recall ──────────────────────────────────────────────
# Manage and inspect the persistent TF-IDF index cache for forge_local_search.
#
# Usage:
#   pforge local-recall status [--path=<dir>]
#   pforge local-recall warm [--path=<dir>]
#   pforge local-recall clear [--path=<dir>]
#
# Subcommands:
#   status  Show TF-IDF index cache existence, corpus size, and freshness.
#   warm    Pre-build the index so the first forge_local_search call has zero rebuild cost.
#   clear   Delete the cache file to force a fresh rebuild on next search.
function Invoke-LocalRecall {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "status" }
    $rest = @($Arguments | Select-Object -Skip 1)

    $pathArg = ""
    foreach ($a in $rest) {
        if ($a -match '^--path=(.+)$') { $pathArg = $Matches[1]; break }
    }

    $scriptDir = Join-Path $PSScriptRoot "pforge-mcp"

    switch ($sub) {
        'status' {
            $statusScript = @"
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
  console.log('or run "pforge local-recall search <query>" to build it on demand.');
}
console.log('');
"@
            $tmpFile = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.mjs'
            Set-Content -Path $tmpFile -Value $statusScript -Encoding UTF8
            try {
                Push-Location $scriptDir
                & node $tmpFile $pathArg
                $exitCode = $LASTEXITCODE
                Pop-Location
            } finally {
                Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue
            }
            exit $exitCode
        }
        'warm' {
            $warmScript = @"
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
"@
            $tmpFile = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.mjs'
            Set-Content -Path $tmpFile -Value $warmScript -Encoding UTF8
            try {
                Push-Location $scriptDir
                & node $tmpFile $pathArg
                $exitCode = $LASTEXITCODE
                Pop-Location
            } finally {
                Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue
            }
            exit $exitCode
        }
        'clear' {
            $clearScript = @"
import { clearPersistedIndex } from './local-recall.mjs';
const cwd = process.argv[2] || process.cwd();
clearPersistedIndex(cwd);
console.log('');
console.log('TF-IDF index cache cleared.');
console.log('It will be rebuilt on the next forge_local_search call.');
console.log('');
"@
            $tmpFile = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.mjs'
            Set-Content -Path $tmpFile -Value $clearScript -Encoding UTF8
            try {
                Push-Location $scriptDir
                & node $tmpFile $pathArg
                $exitCode = $LASTEXITCODE
                Pop-Location
            } finally {
                Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue
            }
            exit $exitCode
        }
        default {
            Write-Host "Usage: pforge local-recall <subcommand>" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Subcommands:"
            Write-Host "  status  Show TF-IDF index cache info (default)"
            Write-Host "  warm    Pre-build the index for zero-cost first search"
            Write-Host "  clear   Delete the cache to force a fresh rebuild"
            Write-Host ""
            exit 1
        }
    }
}

# Manage and inspect the local semantic-search embedding backend.
#
# Usage:
#   pforge embeddings status [--path=<dir>]
#   pforge embeddings install
#
# Subcommands:
#   status   Report which backend (tfidf or neural) is active, whether
#            @xenova/transformers is installed, and local corpus size.
#   install  Install @xenova/transformers as an optional dependency and
#            pre-download the all-MiniLM-L6-v2 model.
function Invoke-Embeddings {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "status" }
    $rest = @($Arguments | Select-Object -Skip 1)

    switch ($sub) {
        'status' {
            # Resolve optional --path arg
            $pathArg = ""
            foreach ($a in $rest) {
                if ($a -match '^--path=(.+)$') { $pathArg = $Matches[1]; break }
            }
            $scriptDir = Join-Path $PSScriptRoot "pforge-mcp"
            $statusScript = @"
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
  } catch { /* optional dep — version stays null */ }
}
const thoughts = readLocalThoughts(cwd);
let configured = 'auto';
try {
  const fj = JSON.parse(readFileSync(resolve(cwd,'.forge','forge.json'),'utf-8'));
  if (fj?.embeddingBackend) configured = fj.embeddingBackend;
} catch { /* optional config — fall through to default 'auto' */ }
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
"@
            $tmpFile = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.mjs'
            Set-Content -Path $tmpFile -Value $statusScript -Encoding UTF8
            try {
                $nodeArgs = @("--input-type=module")
                if ($pathArg) { $nodeArgs += $pathArg }
                Push-Location $scriptDir
                $env:NODE_PATH = Join-Path $scriptDir "node_modules"
                & node $tmpFile $pathArg
                $exitCode = $LASTEXITCODE
                Pop-Location
            } finally {
                Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue
            }
            exit $exitCode
        }
        'install' {
            Write-Host "Installing @xenova/transformers as optional dependency..." -ForegroundColor Cyan
            $mcpDir = Join-Path $PSScriptRoot "pforge-mcp"
            Push-Location $mcpDir
            & npm install --save-optional @xenova/transformers
            $exitCode = $LASTEXITCODE
            Pop-Location
            if ($exitCode -ne 0) {
                Write-Host "ERROR: npm install failed (exit $exitCode)" -ForegroundColor Red
                exit $exitCode
            }
            Write-Host ""
            Write-Host "Pre-downloading all-MiniLM-L6-v2 model..." -ForegroundColor Cyan
            $warmupScript = @"
import { pipeline } from '@xenova/transformers';
const embedder = await pipeline('feature-extraction', 'Xenova/all-MiniLM-L6-v2', { quantized: true });
const out = await embedder('test', { pooling: 'mean', normalize: true });
console.log('Model ready. Embedding dim: ' + out.data.length);
"@
            $tmpFile2 = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.mjs'
            Set-Content -Path $tmpFile2 -Value $warmupScript -Encoding UTF8
            try {
                Push-Location $mcpDir
                & node $tmpFile2
                $exitCode = $LASTEXITCODE
                Pop-Location
            } finally {
                Remove-Item $tmpFile2 -Force -ErrorAction SilentlyContinue
            }
            if ($exitCode -eq 0) {
                Write-Host "Neural embeddings installed and ready." -ForegroundColor Green
                Write-Host "Run 'pforge embeddings status' to verify."
            } else {
                Write-Host "WARNING: Model warmup failed — embeddings may still work on first use." -ForegroundColor Yellow
            }
            exit 0
        }
        default {
            Write-Host "Usage: pforge embeddings <subcommand>" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Subcommands:"
            Write-Host "  status   Show active embedding backend and corpus size"
            Write-Host "  install  Install @xenova/transformers for neural embeddings"
            Write-Host ""
            exit 1
        }
    }
}
# Generic proxy for any MCP tool exposed by the running pforge-mcp server
# on :3100. Covers crucible-*, tempering-*, bug-*, generate-image,
# run-skill, skill-status, and every future tool without needing a
# bespoke CLI wrapper per tool.
#
# Usage:
#   pforge mcp-call <tool_name> [--arg=value ...] [--json '{"key":"val"}']
#
# Examples:
#   pforge mcp-call forge_crucible_list
#   pforge mcp-call forge_crucible_submit --title="Add pagination" --description="..."
#   pforge mcp-call forge_bug_register --json '{"severity":"high","title":"x"}'
function Invoke-McpCall {
    if ($Arguments.Count -lt 1) {
        Write-Host "ERROR: Tool name required." -ForegroundColor Red
        Write-Host "  Usage: pforge mcp-call <tool_name> [--arg=value ...] [--json '{...}']" -ForegroundColor Yellow
        Write-Host "  Example: pforge mcp-call forge_crucible_list" -ForegroundColor Yellow
        exit 1
    }

    $toolName = $Arguments[0]
    # Normalize: accept either "forge_crucible_list" or "crucible-list".
    if ($toolName -notmatch '^forge_') {
        $toolName = "forge_" + ($toolName -replace '-', '_')
    }

    # Build params from remaining args. Two forms supported:
    #   --key=value    → params.key = value
    #   --json '{...}' → params = parsed JSON (overrides key/value form)
    $params = @{}
    $jsonPayload = $null
    for ($i = 1; $i -lt $Arguments.Count; $i++) {
        $a = $Arguments[$i]
        if ($a -eq '--json' -and ($i + 1) -lt $Arguments.Count) {
            $jsonPayload = $Arguments[$i + 1]
            $i++
        } elseif ($a -match '^--([^=]+)=(.*)$') {
            $params[$Matches[1]] = $Matches[2]
        }
    }

    $body = if ($jsonPayload) { $jsonPayload } else { ($params | ConvertTo-Json -Depth 10 -Compress) }
    $url = "http://localhost:3100/api/tool/$toolName"

    try {
        $response = Invoke-RestMethod -Uri $url -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 30
        if ($response -is [string]) { Write-Host $response }
        else { $response | ConvertTo-Json -Depth 10 }
    } catch {
        $status = $null
        try { $status = $_.Exception.Response.StatusCode.value__ } catch { Write-Verbose "Could not extract HTTP status code from exception: $($_.Exception.Message)" }
        if ($status -eq 404) {
            Write-Host "ERROR: Unknown tool '$toolName'. The MCP server returned 404." -ForegroundColor Red
            Write-Host "  Tip: run 'pforge mcp-call forge_capabilities' to list available tools." -ForegroundColor Yellow
        } elseif ($_.Exception.Message -match 'connection|refused|No connection') {
            Write-Host "ERROR: Plan Forge MCP server not running on localhost:3100." -ForegroundColor Red
            Write-Host "  Start it via VS Code (.vscode/mcp.json) or 'cd pforge-mcp && npm start'." -ForegroundColor Yellow
        } else {
            Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
        }
        exit 1
    }
}

# ─── Command: tour ─────────────────────────────────────────────────────
function Invoke-Tour {
    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║           Welcome to Plan Forge — Guided Tour               ║" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""

    $instrDir  = Join-Path $RepoRoot ".github/instructions"
    $agentsDir = Join-Path $RepoRoot ".github/agents"
    $promptsDir = Join-Path $RepoRoot ".github/prompts"
    $skillsDir = Join-Path $RepoRoot ".github/skills"
    $hooksDir  = Join-Path $RepoRoot ".github/hooks"
    $forgeJson = Join-Path $RepoRoot ".forge.json"

    $sections = @(
        @{
            Num = 1; Total = 6; Title = "Instruction Files (.github/instructions/)"
            Desc = "These auto-load in Copilot based on the file type you're editing.`nThey contain coding standards, security rules, testing patterns, and Temper Guards.`nEach file has an 'applyTo' pattern — e.g., database.instructions.md loads for *.sql files."
            Dir = $instrDir; Filter = "*.instructions.md"
        },
        @{
            Num = 2; Total = 6; Title = "Agent Definitions (.github/agents/)"
            Desc = "Specialized AI reviewer personas — each focuses on one concern.`nAgents are read-only: they audit code but can't edit files.`nInvoke via the agent picker dropdown in Copilot Chat."
            Dir = $agentsDir; Filter = "*.agent.md"
        },
        @{
            Num = 3; Total = 6; Title = "Prompt Templates (.github/prompts/)"
            Desc = "Scaffolding recipes and pipeline step prompts.`nAttach in Copilot Chat to generate consistent code patterns.`nStep prompts (step0–step6) guide the full pipeline workflow."
            Dir = $promptsDir; Filter = "*.prompt.md"
        },
        @{
            Num = 4; Total = 6; Title = "Skills (.github/skills/)"
            Desc = "Multi-step executable procedures invoked with / slash commands.`nEach skill chains tool calls with validation between steps.`nExamples: /database-migration, /test-sweep, /security-audit"
            Dir = $skillsDir; Filter = $null
        },
        @{
            Num = 5; Total = 6; Title = "Lifecycle Hooks (.github/hooks/)"
            Desc = "Automatic actions during agent sessions — no manual activation needed.`nSessionStart: injects project context. PostToolUse: warns on TODOs.`nPreToolUse: blocks edits to forbidden files. Stop: warns if no tests ran."
            Dir = $hooksDir; Filter = $null
        },
        @{
            Num = 6; Total = 6; Title = "Configuration (.forge.json)"
            Desc = "Project config — preset, build/test commands, model routing, and extensions.`nThe orchestrator reads this to know how to execute your plans.`nEdit directly or use the dashboard Config tab at localhost:3100/dashboard."
            Dir = $null; Filter = $null; File = $forgeJson
        }
    )

    foreach ($section in $sections) {
        Write-Host "[$($section.Num)/$($section.Total)] $($section.Title)" -ForegroundColor Yellow
        Write-Host ""
        foreach ($line in ($section.Desc -split "`n")) {
            Write-Host "  $line" -ForegroundColor Gray
        }
        Write-Host ""

        # Count and list files
        if ($section.Dir -and (Test-Path $section.Dir)) {
            if ($section.Filter) {
                $files = Get-ChildItem -Path $section.Dir -Filter $section.Filter -File | Sort-Object Name
            } else {
                $files = Get-ChildItem -Path $section.Dir -Directory | Sort-Object Name
            }
            $count = $files.Count
            Write-Host "  Found: $count items" -ForegroundColor Green

            $showList = Read-Host "  Press Enter to list them, or 's' to skip"
            if ($showList -ne 's') {
                foreach ($f in $files) {
                    Write-Host "    • $($f.Name)" -ForegroundColor White
                }
            }
        } elseif ($section.File) {
            if (Test-Path $section.File) {
                Write-Host "  Found: $($section.File | Split-Path -Leaf)" -ForegroundColor Green
                $showContent = Read-Host "  Press Enter to show key fields, or 's' to skip"
                if ($showContent -ne 's') {
                    try {
                        $json = Get-Content $section.File -Raw | ConvertFrom-Json
                        if ($json.projectName) { Write-Host "    Project: $($json.projectName)" -ForegroundColor White }
                        if ($json.preset)      { Write-Host "    Preset:  $($json.preset)" -ForegroundColor White }
                        if ($json.stack)        { Write-Host "    Stack:   $($json.stack)" -ForegroundColor White }
                        if ($json.gateCommands) {
                            Write-Host "    Build:   $($json.gateCommands.build)" -ForegroundColor White
                            Write-Host "    Test:    $($json.gateCommands.test)" -ForegroundColor White
                        }
                    } catch {
                        Write-Host "    (could not parse .forge.json)" -ForegroundColor DarkYellow
                    }
                }
            } else {
                Write-Host "  Not found — run 'pforge init' first" -ForegroundColor DarkYellow
            }
        } else {
            Write-Host "  Not found — run 'pforge init' first" -ForegroundColor DarkYellow
        }

        Write-Host ""
        if ($section.Num -lt $section.Total) {
            $null = Read-Host "  Press Enter to continue"
        }
        Write-Host ""
    }

    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  Tour complete! Next steps:" -ForegroundColor Green
    Write-Host ""
    Write-Host "  • Run 'pforge smith' to verify your forge health" -ForegroundColor White
    Write-Host "  • Select the Specifier agent in Copilot Chat to plan your first feature" -ForegroundColor White
    Write-Host "  • Read the walkthrough: docs/QUICKSTART-WALKTHROUGH.md" -ForegroundColor White
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
}

# ─── Command: self-update ──────────────────────────────────────────────
# When the update replaced pforge.ps1 itself, this session ran the OLD update
# logic, which does not know about anything a newer release added (for example
# .github/automations in 3.31). Re-run update from the same downloaded release
# with the NEW wrapper so those reach the project too. Files the first pass
# already wrote are identical, so they are left alone.
function Invoke-SelfUpdateSecondPass {
    if (-not $script:UpdateWrapperChanged -or -not $script:UpdateSourceDir -or -not (Test-Path $script:UpdateSourceDir)) { return }
    $pforgeScript = Join-Path $RepoRoot "pforge.ps1"
    if (-not (Test-Path $pforgeScript)) { return }
    Write-Host ""
    Write-Host "Applying the new release's update steps (pforge.ps1 itself was updated)..." -ForegroundColor DarkCyan
    $hostExe = (Get-Process -Id $PID).Path
    & $hostExe -NoProfile -ExecutionPolicy Bypass -File $pforgeScript update $script:UpdateSourceDir --force --yes
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  ⚠ The second update pass exited $LASTEXITCODE. Run 'pforge update' once more to finish." -ForegroundColor Yellow
    }
}

function Invoke-SelfUpdate {
    Write-ManualSteps "self-update" @(
        "Force-refresh the update check (bypass 24h cache)"
        "If a newer version exists, prompt for confirmation"
        "Delegate to 'pforge update --from-github --tag <latest>'"
        "With --verify: run 'pforge check' + 'pforge smith' in subprocesses after a successful update"
    )

    $autoYes = $Arguments -contains '--yes' -or $Arguments -contains '-y'
    $dryRun = $Arguments -contains '--dry-run'
    $forceUpdate = $Arguments -contains '--force'
    $verify = $Arguments -contains '--verify'

    # Read autoUpdate.enabled from .forge.json (default false)
    $autoUpdateEnabled = $false
    $forgeJson = Join-Path $RepoRoot ".forge.json"
    if (Test-Path $forgeJson) {
        try {
            $cfg = Get-Content $forgeJson -Raw | ConvertFrom-Json
            if ($cfg.autoUpdate -and $cfg.autoUpdate.enabled -eq $true) {
                $autoUpdateEnabled = $true
            }
        } catch {
            Write-Verbose "Could not parse .forge.json for auto-update setting: $($_.Exception.Message)"
        }
    }
    if (-not $autoUpdateEnabled) {
        Write-Host "  ℹ Auto-update is opt-in; this is a manual invocation." -ForegroundColor DarkGray
        Write-Host "    Set autoUpdate.enabled = true in .forge.json to suppress this notice." -ForegroundColor DarkGray
    }

    # Force-refresh update check via node helper
    $nodeHelper = Join-Path $RepoRoot "pforge-mcp/update-check.mjs"
    if (-not (Test-Path $nodeHelper)) {
        Write-Host "ERROR: update-check.mjs not found at $nodeHelper" -ForegroundColor Red
        exit 1
    }

    Write-Host "Checking for updates (force refresh)..." -ForegroundColor DarkCyan
    # runSelfUpdateCheck says why a check could not be made, and answers from the last check's cache when GitHub cannot
    # be asked (#446). It words all of it, so both shells print what it says. A check that did not run must not read as
    # "current" (meta-bug: client stuck on v2.66.0 saw 'Already current' after an API failure).
    $checkScript = @"
import { runSelfUpdateCheck } from './pforge-mcp/update-check.mjs';
console.log(JSON.stringify(await runSelfUpdateCheck({ currentVersion: process.argv[1], projectDir: process.argv[2] })));
"@
    # The INSTALLED Plan Forge version comes from .forge.json's templateVersion —
    # NOT the project-root VERSION file, which in most consumer projects holds
    # the consumer's OWN application version. Reading VERSION here misreports a
    # project at (say) app-version 3.32.0 as "Plan Forge 3.32.0", which then
    # blocks self-update as a false downgrade.
    $currentVersion = $null
    if (Test-Path $forgeJson) {
        try {
            $tvCfg = Get-Content $forgeJson -Raw | ConvertFrom-Json
            if ($tvCfg.templateVersion) { $currentVersion = ([string]$tvCfg.templateVersion).Trim() }
        } catch { Write-Verbose "Could not read templateVersion from .forge.json: $($_.Exception.Message)" }
    }
    if (-not $currentVersion) {
        # Fallback: Plan Forge's own dev repo (no .forge.json) or a legacy
        # install missing templateVersion — there the root VERSION is Plan Forge's.
        $pfVersionFile = Join-Path $RepoRoot "VERSION"
        if (Test-Path $pfVersionFile) { $currentVersion = (Get-Content $pfVersionFile -Raw).Trim() }
    }
    if (-not $currentVersion) { $currentVersion = "unknown" }
    $checkResult = & node --input-type=module -e $checkScript $currentVersion $RepoRoot 2>&1 | Select-LastJsonLine
    try {
        $checkJson = $checkResult | ConvertFrom-Json
    } catch {
        Write-Host "ERROR: Failed to parse update check output: $checkResult" -ForegroundColor Red
        exit 1
    }

    # Check-failed path: tell the user the check didn't complete, and why, instead of claiming they're current.
    # Without a version there is no tag to install either, so --force cannot go on: it built the tag "v" from the
    # missing version and the download then said "Tag 'v' not found".
    if ($checkJson.checkFailed -or -not $checkJson.latest) {
        $checkReason = if ($checkJson.reason.message) { $checkJson.reason.message } else { "GitHub API unreachable, rate-limited, or timed out." }
        Write-Host "  ⚠ Could not check for updates — $checkReason" -ForegroundColor Yellow
        Write-Host "    Your local version is v$currentVersion. This is NOT a confirmation that it is current." -ForegroundColor Yellow
        if ($forceUpdate) {
            Write-Host "    --force installs the latest release, so it needs a successful check to know which one that is." -ForegroundColor Yellow
        }
        exit 2
    }

    # GitHub could not be asked just now, but the last check's answer is still fresh: use it, and say so.
    if ($checkJson.notice) {
        Write-Host "  ⚠ GitHub could not be asked for a fresh check — $($checkJson.liveCheckFailed.message)" -ForegroundColor Yellow
        Write-Host "    $($checkJson.notice)" -ForegroundColor Yellow
    }

    # v2.53.3 — with --force, install the latest tagged release even when the
    # local install reports 'newer' (the classic "stuck on a 2.54.0-dev build
    # copied from a master sibling-clone" case). Without --force, preserve the
    # original behaviour: stop when already current.
    if (-not $checkJson.isNewer -and -not $forceUpdate) {
        Write-Host "  ✅ Already current (v$currentVersion)" -ForegroundColor Green
        if ($currentVersion -match '-dev\b' -and $checkJson.latest) {
            Write-Host ""
            Write-Host "  ℹ Your local VERSION ends in '-dev' but the latest tagged release is v$($checkJson.latest)." -ForegroundColor Yellow
            Write-Host "    If this is an accidental install from a master clone, heal with:" -ForegroundColor Yellow
            Write-Host "      pforge self-update --force" -ForegroundColor Yellow
        }
        # v2.82.2 — explicit downgrade detection: warn (don't silently say
        # "current") when local VERSION is HIGHER than the latest release.
        # Detected via update-check.mjs returning isNewer=false WITH a non-null
        # latest AND the current core (-dev stripped) being numerically greater.
        if (-not ($currentVersion -match '-dev\b') -and $checkJson.latest) {
            $currentCore = ($currentVersion -split '-')[0]
            $latestCore  = ($checkJson.latest -split '-')[0]
            try {
                if ([version]$currentCore -gt [version]$latestCore) {
                    Write-Host ""
                    Write-Host "  ⚠  Your local VERSION (v$currentVersion) is HIGHER than the latest GitHub release (v$($checkJson.latest))." -ForegroundColor Yellow
                    Write-Host "    This usually means: a fork bumped past upstream, a manual VERSION edit, or a" -ForegroundColor DarkGray
                    Write-Host "    sibling-clone install from a branch with a higher dev version baked in." -ForegroundColor DarkGray
                    Write-Host "    'pforge self-update' is doing nothing on purpose — it refuses to silently downgrade." -ForegroundColor DarkGray
                    Write-Host "    To force a downgrade anyway: pforge self-update --force --downgrade" -ForegroundColor DarkGray
                }
            } catch { /* non-semver core — skip the check */ }
        }
        exit 0
    }

    $latestTag = "v$($checkJson.latest)"
    if ($checkJson.isNewer) {
        Write-Host "  ⬆ New release available: $latestTag (you have v$currentVersion)" -ForegroundColor Yellow
    } else {
        # v2.82.2 — force-heal path: distinguish heal-from-dev vs. real downgrade.
        $isRealDowngrade = $false
        if (-not ($currentVersion -match '-dev\b') -and $checkJson.latest) {
            $currentCore = ($currentVersion -split '-')[0]
            $latestCore  = ($checkJson.latest -split '-')[0]
            try { $isRealDowngrade = [version]$currentCore -gt [version]$latestCore } catch { Write-Verbose "Could not compare versions as [version] (treating as not-downgrade): $($_.Exception.Message)" }
        }
        if ($isRealDowngrade) {
            $allowDowngrade = $Arguments -contains '--downgrade'
            Write-Host ""
            Write-Host "  ⚠  DOWNGRADE: self-update wants to install $latestTag but you already have v$currentVersion." -ForegroundColor Red
            Write-Host "    --force does NOT imply --downgrade. Re-run with: pforge self-update --force --downgrade" -ForegroundColor Yellow
            if (-not $allowDowngrade) { exit 1 }
            Write-Host "  ↻ Proceeding with explicit downgrade (--downgrade): $latestTag over v$currentVersion" -ForegroundColor Yellow
        } else {
            Write-Host "  ↻ Forcing heal to latest tagged release: $latestTag (you have v$currentVersion)" -ForegroundColor Yellow
        }
    }

    if ($dryRun) {
        Write-Host "  [dry-run] Would run: pforge update --from-github --tag $latestTag" -ForegroundColor DarkGray
        exit 0
    }

    # Prompt unless --yes
    if (-not $autoYes) {
        $answer = Read-Host "  Install $latestTag now? [Y/n]"
        if ($answer -and $answer -notmatch '^[Yy]') {
            Write-Host "  Cancelled." -ForegroundColor Gray
            exit 0
        }
    }

    # Delegate to existing update --from-github. The user confirmed above (or
    # passed --yes), so update must not ask again: unattended, its unanswered
    # prompt cancelled the install while self-update reported success.
    Write-Host "" -ForegroundColor White
    $updateArgs = @('--from-github', '--tag', $latestTag, '--yes', '--keep-cache')
    if ($forceUpdate) { $updateArgs += '--force' }
    if ($Arguments -contains '--overwrite-customized') { $updateArgs += '--overwrite-customized' }
    $script:Arguments = $updateArgs
    Invoke-Update

    if (-not $script:UpdateApplied) {
        Clear-GitHubUpdateCache
        Write-Host ""
        Write-Host "  ✗ self-update: $latestTag was not installed — the update did not apply any files (see above)." -ForegroundColor Red
        exit 1
    }
    Invoke-SelfUpdateSecondPass
    Clear-GitHubUpdateCache

    # --verify: run 'pforge check' + 'pforge smith' in subprocesses so the
    # just-updated wrapper code is exercised (the running session still has
    # the OLD wrapper loaded in memory — see Issue #177 self-update note).
    # Exits non-zero if either check or smith fail, so the verify request
    # is honored end-to-end.
    if ($verify) {
        Write-Host ""
        Write-Host "──────────────────────────────────────────────────────────────" -ForegroundColor DarkCyan
        Write-Host "--verify: running 'pforge check' + 'pforge smith' (subprocess)" -ForegroundColor Cyan
        Write-Host "──────────────────────────────────────────────────────────────" -ForegroundColor DarkCyan

        $pforgeScript = Join-Path $RepoRoot "pforge.ps1"
        if (-not (Test-Path $pforgeScript)) {
            Write-Host "  ⚠ Cannot run --verify: pforge.ps1 not found at $pforgeScript" -ForegroundColor Yellow
            exit 1
        }

        Write-Host ""
        Write-Host "▶ pforge check" -ForegroundColor Cyan
        & pwsh -NoProfile -ExecutionPolicy Bypass -File $pforgeScript check
        $checkExit = $LASTEXITCODE

        Write-Host ""
        Write-Host "▶ pforge smith" -ForegroundColor Cyan
        & pwsh -NoProfile -ExecutionPolicy Bypass -File $pforgeScript smith
        $smithExit = $LASTEXITCODE

        Write-Host ""
        if ($checkExit -eq 0 -and $smithExit -eq 0) {
            Write-Host "  ✅ --verify: check + smith both passed" -ForegroundColor Green
        } else {
            Write-Host "  ⚠ --verify: check exit=$checkExit, smith exit=$smithExit" -ForegroundColor Yellow
            Write-Host "    The update completed, but verification reported issues. Review output above." -ForegroundColor Yellow
            exit 1
        }
    }
}

# ─── Command: testbed-happypath ────────────────────────────────────────
function Invoke-TestbedHappypath {
    Write-Host ""
    Write-Host "╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
    Write-Host "║       Plan Forge — Testbed Happy-Path Runner                 ║" -ForegroundColor Cyan
    Write-Host "╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
    Write-Host ""

    $nodeArgs = @("$RepoRoot/pforge-mcp/testbed/cli-happypath.mjs", "--project-dir", $RepoRoot)

    if ($DryRun) { $nodeArgs += "--dry-run" }

    foreach ($a in $Arguments) {
        if ($a -eq '--dry-run') { $nodeArgs += "--dry-run" }
        elseif ($a -match '^--testbed-path=(.+)$') { $nodeArgs += "--testbed-path"; $nodeArgs += $Matches[1] }
        elseif ($a -match '^--testbed-path$') { /* next arg handled by node */ $nodeArgs += "--testbed-path" }
        else { $nodeArgs += $a }
    }

    Write-Host "Running happy-path scenarios..." -ForegroundColor DarkGray
    & node $nodeArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Some scenarios failed." -ForegroundColor Red
        exit 1
    }
    Write-Host "All happy-path scenarios passed." -ForegroundColor Green
}

# ─── pforge config (v2.56.0) ──────────────────────────────────────────
# Minimal CLI for reading/writing `.forge.json` keys that have enum schemas.
# Current supported keys: updateSource (auto|github-tags|local-sibling).
function Invoke-Config {
    $action = if ($Arguments.Count -ge 1) { $Arguments[0] } else { '' }
    $key    = if ($Arguments.Count -ge 2) { $Arguments[1] } else { '' }
    $value  = if ($Arguments.Count -ge 3) { $Arguments[2] } else { '' }

    $configPath = Join-Path $RepoRoot ".forge.json"

    # Schema of settable keys (extend here when adding new enum keys)
    $schema = @{
        'update-source' = @{
            jsonKey = 'updateSource'
            allowed = @('auto', 'github-tags', 'local-sibling')
            default = 'auto'
            summary = 'Where pforge update pulls template bytes from.'
        }
    }

    if ($action -eq '' -or $action -eq 'help' -or $action -eq '--help') {
        Write-Host ""
        Write-Host "pforge config" -ForegroundColor Cyan
        Write-Host "─────────────────────────────────────────────" -ForegroundColor DarkGray
        Write-Host "  pforge config get <key>          Read a value from .forge.json"
        Write-Host "  pforge config set <key> <value>  Write a value to .forge.json"
        Write-Host "  pforge config list               Show all settable keys"
        Write-Host ""
        Write-Host "Settable keys:" -ForegroundColor White
        foreach ($k in $schema.Keys) {
            Write-Host "  $k" -ForegroundColor Yellow
            Write-Host "    $($schema[$k].summary)" -ForegroundColor DarkGray
            Write-Host "    Values: $($schema[$k].allowed -join ', ')  (default: $($schema[$k].default))" -ForegroundColor DarkGray
        }
        return
    }

    if ($action -eq 'list') {
        $current = @{}
        if (Test-Path $configPath) {
            try { $current = Get-Content $configPath -Raw | ConvertFrom-Json } catch { Write-Verbose "Could not parse .forge.json in 'config list': $($_.Exception.Message)" }
        }
        foreach ($k in $schema.Keys) {
            $jk = $schema[$k].jsonKey
            $val = if ($current.$jk) { $current.$jk } else { "(unset → $($schema[$k].default))" }
            Write-Host ("  {0,-18}  {1}" -f $k, $val)
        }
        return
    }

    if (-not $schema.ContainsKey($key)) {
        Write-Host "ERROR: unknown config key '$key'" -ForegroundColor Red
        Write-Host "  Run 'pforge config' to see available keys." -ForegroundColor Yellow
        exit 1
    }
    $spec = $schema[$key]

    # Load current config
    $current = [ordered]@{}
    if (Test-Path $configPath) {
        try {
            $parsed = Get-Content $configPath -Raw | ConvertFrom-Json
            foreach ($p in $parsed.PSObject.Properties) { $current[$p.Name] = $p.Value }
        } catch {
            Write-Host "ERROR: .forge.json is malformed: $($_.Exception.Message)" -ForegroundColor Red
            exit 1
        }
    }

    switch ($action) {
        'get' {
            $val = if ($current.Contains($spec.jsonKey)) { $current[$spec.jsonKey] } else { $spec.default }
            Write-Host $val
        }
        'set' {
            if ($value -eq '') {
                Write-Host "ERROR: missing value — usage: pforge config set $key <value>" -ForegroundColor Red
                Write-Host "  Allowed: $($spec.allowed -join ', ')" -ForegroundColor Yellow
                exit 1
            }
            if ($value -notin $spec.allowed) {
                Write-Host "ERROR: '$value' is not a valid value for '$key'" -ForegroundColor Red
                Write-Host "  Allowed: $($spec.allowed -join ', ')" -ForegroundColor Yellow
                exit 1
            }
            $current[$spec.jsonKey] = $value

            # Write atomically: temp file → rename
            $tmpPath = "$configPath.tmp"
            try {
                Write-Utf8File $tmpPath (([pscustomobject]$current) | ConvertTo-Json -Depth 10) -NoNewline
                Move-Item -Path $tmpPath -Destination $configPath -Force
            } catch {
                if (Test-Path $tmpPath) { Remove-Item $tmpPath -Force -ErrorAction SilentlyContinue }
                Write-Host "ERROR: failed to write .forge.json: $($_.Exception.Message)" -ForegroundColor Red
                exit 1
            }
            Write-Host "  ✅ $($spec.jsonKey) = $value" -ForegroundColor Green
        }
        default {
            Write-Host "ERROR: unknown action '$action' — expected get|set|list" -ForegroundColor Red
            exit 1
        }
    }
}

# ─── Command: skills (Phase-26 Slice 8) ───────────────────────────────
function Invoke-Skills {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    $rest = if ($Arguments.Count -gt 1) { @($Arguments[1..($Arguments.Count - 1)]) } else { @() }

    if (-not $sub -or $sub -eq "help" -or $sub -eq "--help") {
        Write-Host ""
        Write-Host "pforge skills — auto-skill promotion (Phase-26 Slice 8)"
        Write-Host "─────────────────────────────────────────────"
        Write-Host "  pforge skills pending [--threshold N] [--json]"
        Write-Host "  pforge skills accept <sha256Prefix>"
        Write-Host "  pforge skills reject <sha256Prefix> [--reason <text>]"
        Write-Host "  pforge skills defer  <sha256Prefix>"
        Write-Host "  pforge skills promote --auto-promote [--threshold N]"
        return
    }

    $memoryModule = Join-Path $PSScriptRoot "pforge-mcp/memory.mjs"
    if (-not (Test-Path $memoryModule)) {
        Write-Host "ERROR: pforge-mcp/memory.mjs not found at $memoryModule" -ForegroundColor Red
        exit 1
    }
    $moduleUrl = "file:///" + ($memoryModule -replace '\\', '/')

    switch ($sub) {
        'pending' {
            $threshold = $null
            $asJson = $false
            for ($i = 0; $i -lt $rest.Count; $i++) {
                switch ($rest[$i]) {
                    '--threshold' { if (($i + 1) -lt $rest.Count) { $threshold = [int]$rest[$i + 1]; $i++ } }
                    '--json'      { $asJson = $true }
                }
            }
            $thresholdArg = if ($null -ne $threshold) { $threshold } else { "undefined" }
            $script = @"
import("$moduleUrl").then(m => {
  const skills = m.listPendingAutoSkills({ cwd: process.cwd(), threshold: $thresholdArg });
  process.stdout.write(JSON.stringify(skills, null, 2));
}).catch(e => { console.error(e.message); process.exit(1); });
"@
            $output = node -e $script
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            if ($asJson) {
                Write-Output $output
            } else {
                $skills = $output | ConvertFrom-Json
                if (-not $skills -or $skills.Count -eq 0) {
                    Write-Host "No auto-skills pending promotion." -ForegroundColor Yellow
                    return
                }
                Write-Host ""
                Write-Host "Pending auto-skills ($($skills.Count))" -ForegroundColor Cyan
                foreach ($s in $skills) {
                    Write-Host ("  {0}  reused {1}×  {2}" -f $s.sha256Prefix, $s.reuseCount, $s.summary)
                }
                Write-Host ""
                Write-Host "Use 'pforge skills accept <prefix>' to promote, or 'pforge skills promote --auto-promote' to accept all."
            }
        }
        'accept' {
            if ($rest.Count -eq 0) {
                Write-Host "ERROR: sha256Prefix required — usage: pforge skills accept <prefix>" -ForegroundColor Red; exit 1
            }
            $prefix = $rest[0]
            $script = @"
import("$moduleUrl").then(m => {
  const r = m.acceptAutoSkill({ cwd: process.cwd(), sha256Prefix: "$prefix" });
  process.stdout.write(JSON.stringify(r));
  if (!r.ok) process.exit(2);
}).catch(e => { console.error(e.message); process.exit(1); });
"@
            $output = node -e $script
            if ($LASTEXITCODE -eq 0) {
                $r = $output | ConvertFrom-Json
                Write-Host "✅ Promoted: $($r.promotedPath)" -ForegroundColor Green
            } else {
                Write-Host "ERROR: $output" -ForegroundColor Red; exit $LASTEXITCODE
            }
        }
        'reject' {
            if ($rest.Count -eq 0) {
                Write-Host "ERROR: sha256Prefix required — usage: pforge skills reject <prefix>" -ForegroundColor Red; exit 1
            }
            $prefix = $rest[0]
            $reason = ""
            for ($i = 1; $i -lt $rest.Count; $i++) {
                if ($rest[$i] -eq "--reason" -and ($i + 1) -lt $rest.Count) { $reason = $rest[$i + 1]; $i++ }
            }
            $reasonJson = ($reason | ConvertTo-Json -Compress)
            $script = @"
import("$moduleUrl").then(m => {
  const r = m.rejectAutoSkill({ cwd: process.cwd(), sha256Prefix: "$prefix", reason: $reasonJson });
  process.stdout.write(JSON.stringify(r));
  if (!r.ok) process.exit(2);
}).catch(e => { console.error(e.message); process.exit(1); });
"@
            $output = node -e $script
            if ($LASTEXITCODE -eq 0) {
                $r = $output | ConvertFrom-Json
                Write-Host "✅ Rejected: $($r.rejectedPath)" -ForegroundColor Green
            } else {
                Write-Host "ERROR: $output" -ForegroundColor Red; exit $LASTEXITCODE
            }
        }
        'defer' {
            if ($rest.Count -eq 0) {
                Write-Host "ERROR: sha256Prefix required — usage: pforge skills defer <prefix>" -ForegroundColor Red; exit 1
            }
            $prefix = $rest[0]
            $script = @"
import("$moduleUrl").then(m => {
  const r = m.deferAutoSkill({ cwd: process.cwd(), sha256Prefix: "$prefix" });
  process.stdout.write(JSON.stringify(r));
  if (!r.ok) process.exit(2);
}).catch(e => { console.error(e.message); process.exit(1); });
"@
            $output = node -e $script
            if ($LASTEXITCODE -eq 0) {
                $r = $output | ConvertFrom-Json
                Write-Host "⏳ Deferred until: $($r.deferredUntil)" -ForegroundColor Yellow
            } else {
                Write-Host "ERROR: $output" -ForegroundColor Red; exit $LASTEXITCODE
            }
        }
        'promote' {
            $autoPromote = $false
            $threshold = $null
            for ($i = 0; $i -lt $rest.Count; $i++) {
                switch ($rest[$i]) {
                    '--auto-promote' { $autoPromote = $true }
                    '--threshold'    { if (($i + 1) -lt $rest.Count) { $threshold = [int]$rest[$i + 1]; $i++ } }
                }
            }
            if (-not $autoPromote) {
                Write-Host "ERROR: --auto-promote flag required for non-interactive bulk promotion." -ForegroundColor Red
                Write-Host "  Use 'pforge skills pending' to review candidates first." -ForegroundColor Yellow
                exit 1
            }
            $thresholdArg = if ($null -ne $threshold) { $threshold } else { "undefined" }
            $script = @"
import("$moduleUrl").then(m => {
  const pending = m.listPendingAutoSkills({ cwd: process.cwd(), threshold: $thresholdArg });
  const results = [];
  for (const s of pending) {
    results.push(m.acceptAutoSkill({ cwd: process.cwd(), sha256Prefix: s.sha256Prefix }));
  }
  process.stdout.write(JSON.stringify({ count: pending.length, results }, null, 2));
}).catch(e => { console.error(e.message); process.exit(1); });
"@
            $output = node -e $script
            if ($LASTEXITCODE -ne 0) { Write-Host $output -ForegroundColor Red; exit $LASTEXITCODE }
            $r = $output | ConvertFrom-Json
            Write-Host "✅ Auto-promoted $($r.count) skill(s)." -ForegroundColor Green
        }
        default {
            Write-Host "ERROR: unknown skills subcommand '$sub'" -ForegroundColor Red
            Write-Host "  Run 'pforge skills' for usage."; exit 1
        }
    }
}

# ─── Command: crucible ─────────────────────────────────────────────────
function Invoke-Crucible {
    $importerPath = Join-Path $RepoRoot "pforge-mcp/crucible-import.mjs"
    if (-not (Test-Path $importerPath)) {
        Write-Host "ERROR: crucible-import.mjs not found at $importerPath" -ForegroundColor Red
        exit 1
    }
    # No sub or --help → print crucible help and exit 0
    if ($Arguments.Count -eq 0 -or ($Arguments.Count -eq 1 -and ($Arguments[0] -eq '--help' -or $Arguments[0] -eq '-h'))) {
        node $importerPath --help
        exit 0
    }
    node $importerPath @Arguments
    exit $LASTEXITCODE
}

# ─── Command Router ────────────────────────────────────────────────────
function Invoke-ForgeMaster {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    $lifecyclePath = Join-Path $RepoRoot "pforge-master/src/lifecycle.mjs"
    if (-not (Test-Path $lifecyclePath)) {
        Write-Host "ERROR: pforge-master not found at $lifecyclePath" -ForegroundColor Red
        exit 1
    }
    switch ($sub) {
        'status' { node $lifecyclePath status }
        'logs'   { node $lifecyclePath logs }
        'observe' {
            $observeSub = if ($Arguments.Count -gt 1) { $Arguments[1] } else { "" }
            $observerPath = Join-Path $RepoRoot "pforge-master/src/observer-loop.mjs"
            if (-not (Test-Path $observerPath)) {
                Write-Host "ERROR: observer-loop.mjs not found at $observerPath" -ForegroundColor Red
                exit 1
            }
            switch ($observeSub) {
                'start'  { node $observerPath start }
                'stop'   { node $observerPath stop }
                'status' { node $observerPath status }
                default  {
                    Write-Host "Usage: pforge forge-master observe <start|stop|status>" -ForegroundColor Yellow
                    exit 1
                }
            }
        }
        default  {
            Write-Host "Usage: pforge forge-master <status|logs|observe>" -ForegroundColor Yellow
            exit 1
        }
    }
}

# ─── Command: fm-recall ────────────────────────────────────────────
function Invoke-FmRecall {
    $scriptPath = Join-Path $RepoRoot "scripts/fm-recall.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: fm-recall script not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    node $scriptPath @Arguments
}

# ─── Command: timeline ─────────────────────────────────────────────
function Invoke-Timeline {
    $scriptPath = Join-Path $RepoRoot "scripts/timeline.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: timeline script not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    node $scriptPath @Arguments
}

# ─── Command: graph ────────────────────────────────────────────────
function Invoke-Graph {
    $scriptPath = Join-Path $RepoRoot "scripts/graph.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: graph script not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    node $scriptPath @Arguments
}

# ─── Command: patterns ─────────────────────────────────────────────
function Invoke-Patterns {
    $scriptPath = Join-Path $RepoRoot "scripts/patterns.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: patterns script not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    node $scriptPath @Arguments
}

# ─── Command: lattice ───────────────────────────────────────────────
function Invoke-Lattice {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    $port = 3100

    function Invoke-LatticeRest($toolName, $bodyHash) {
        $body = $bodyHash | ConvertTo-Json -Compress
        try {
            $response = Invoke-RestMethod -Uri "http://localhost:$port/api/tool/$toolName" -Method POST -Body $body -ContentType "application/json" -ErrorAction Stop
            return $response
        } catch {
            Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
            exit 1
        }
    }

    switch ($sub) {
        'index' {
            $since = $null
            for ($i = 1; $i -lt $Arguments.Count; $i++) {
                switch ($Arguments[$i]) {
                    '--since' { if (($i+1) -lt $Arguments.Count) { $since = $Arguments[$i+1]; $i++ } }
                }
            }
            $body = @{}
            if ($since) { $body.since = $since }
            $result = Invoke-LatticeRest "forge_lattice_index" $body
            Write-Host ""
            Write-Host "`u{1F578} Lattice Index" -ForegroundColor Cyan
            Write-Host "   Files indexed: $($result.filesIndexed)" -ForegroundColor White
            Write-Host "   Chunks:        $($result.chunks)" -ForegroundColor White
            Write-Host "   Edges:         $($result.edges)" -ForegroundColor White
            Write-Host "   Anvil hits:    $($result.anvilHits)" -ForegroundColor White
            Write-Host "   Anvil misses:  $($result.anvilMisses)" -ForegroundColor White
            Write-Host ""
        }
        'stat' {
            $result = Invoke-LatticeRest "forge_lattice_stat" @{}
            Write-Host ""
            Write-Host "`u{1F578} Lattice Stat" -ForegroundColor Cyan
            Write-Host "   Chunks:         $($result.chunks)" -ForegroundColor White
            Write-Host "   Edges:          $($result.edges)" -ForegroundColor White
            Write-Host "   Index bytes:    $($result.indexBytes)" -ForegroundColor White
            Write-Host "   Anvil hit rate: $($result.anvilHitRate)" -ForegroundColor White
            Write-Host "   Last indexed:   $($result.lastIndexedAt)" -ForegroundColor White
            Write-Host "   Chunker:        $($result.chunkerImpl) v$($result.chunkerVersion)" -ForegroundColor White
            if ($result.languages -and ($result.languages | Get-Member -MemberType NoteProperty)) {
                Write-Host "   Languages:" -ForegroundColor White
                $result.languages.PSObject.Properties | ForEach-Object {
                    Write-Host ("     {0,-10} {1}" -f $_.Name, $_.Value)
                }
            }
            Write-Host ""
        }
        'query' {
            $query = ""; $language = $null; $kind = $null; $limit = $null
            for ($i = 1; $i -lt $Arguments.Count; $i++) {
                switch ($Arguments[$i]) {
                    '--query'    { if (($i+1) -lt $Arguments.Count) { $query    = $Arguments[$i+1]; $i++ } }
                    '--language' { if (($i+1) -lt $Arguments.Count) { $language = $Arguments[$i+1]; $i++ } }
                    '--kind'     { if (($i+1) -lt $Arguments.Count) { $kind     = $Arguments[$i+1]; $i++ } }
                    '--limit'    { if (($i+1) -lt $Arguments.Count) { $limit    = [int]$Arguments[$i+1]; $i++ } }
                }
            }
            $body = @{ query = $query }
            if ($language) { $body.language = $language }
            if ($kind)     { $body.kind     = $kind }
            if ($null -ne $limit) { $body.limit = $limit }
            $result = Invoke-LatticeRest "forge_lattice_query" $body
            Write-Host $result.message -ForegroundColor Cyan
            if ($result.chunks -and $result.chunks.Count -gt 0) {
                $result.chunks | ForEach-Object {
                    Write-Host ("  [{0}] {1,-30} {2} ({3})" -f $_.id, $_.name, $_.filePath, $_.kind)
                }
            }
        }
        'callers' {
            $name = if ($Arguments.Count -gt 1) { $Arguments[1] } else { "" }
            $limit = $null
            for ($i = 2; $i -lt $Arguments.Count; $i++) {
                switch ($Arguments[$i]) {
                    '--limit' { if (($i+1) -lt $Arguments.Count) { $limit = [int]$Arguments[$i+1]; $i++ } }
                }
            }
            if (-not $name) {
                Write-Host "Usage: pforge lattice callers <symbol-name> [--limit <n>]" -ForegroundColor Yellow
                exit 1
            }
            $body = @{ name = $name }
            if ($null -ne $limit) { $body.limit = $limit }
            $result = Invoke-LatticeRest "forge_lattice_callers" $body
            Write-Host $result.message -ForegroundColor Cyan
            if ($result.chunks -and $result.chunks.Count -gt 0) {
                $result.chunks | ForEach-Object {
                    Write-Host ("  [{0}] {1,-30} {2}" -f $_.id, $_.name, $_.filePath)
                }
            }
        }
        'blast' {
            $name = $null; $chunkId = $null; $direction = "both"; $depth = $null; $limit = $null
            for ($i = 1; $i -lt $Arguments.Count; $i++) {
                switch ($Arguments[$i]) {
                    '--id'        { if (($i+1) -lt $Arguments.Count) { $chunkId   = $Arguments[$i+1]; $i++ } }
                    '--direction' { if (($i+1) -lt $Arguments.Count) { $direction = $Arguments[$i+1]; $i++ } }
                    '--depth'     { if (($i+1) -lt $Arguments.Count) { $depth     = [int]$Arguments[$i+1]; $i++ } }
                    '--limit'     { if (($i+1) -lt $Arguments.Count) { $limit     = [int]$Arguments[$i+1]; $i++ } }
                    default       { if (-not $Arguments[$i].StartsWith('--')) { $name = $Arguments[$i] } }
                }
            }
            $body = @{ direction = $direction }
            if ($chunkId) { $body.chunkId = $chunkId }
            if ($name)    { $body.name    = $name }
            if ($null -ne $depth) { $body.depth = $depth }
            if ($null -ne $limit) { $body.limit = $limit }
            $result = Invoke-LatticeRest "forge_lattice_blast" $body
            Write-Host $result.message -ForegroundColor Cyan
            if ($result.nodes -and $result.nodes.Count -gt 0) {
                $result.nodes | ForEach-Object {
                    Write-Host ("  [d=$($_.distance)] [{0}] {1,-30} {2}" -f $_.id, $_.name, $_.filePath)
                }
            }
            if ($result.unresolvedNames -and $result.unresolvedNames.Count -gt 0) {
                Write-Host "  Unresolved: $($result.unresolvedNames -join ', ')" -ForegroundColor DarkGray
            }
        }
        default {
            Write-Host "Usage: pforge lattice <index|stat|query|callers|blast>" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Subcommands:"
            Write-Host "  index [--since <sha>]           Build or update the code-graph index"
            Write-Host "  stat                            Show index statistics"
            Write-Host "  query [--query <q>] [--language <l>] [--kind <k>] [--limit <n>]"
            Write-Host "  callers <name> [--limit <n>]    Find callers of a symbol"
            Write-Host "  blast [<name>|--id <chunk-id>] [--direction callees|callers|both] [--depth <n>]"
            exit 1
        }
    }
}

# ─── Command: anvil ────────────────────────────────────────────────
function Invoke-Anvil {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    $port = 3100

    function Invoke-McpToolRest($toolName, $bodyHash) {
        $body = $bodyHash | ConvertTo-Json -Compress
        try {
            $response = Invoke-RestMethod -Uri "http://localhost:$port/api/tool/$toolName" -Method POST -Body $body -ContentType "application/json" -ErrorAction Stop
            return $response
        } catch {
            Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
            exit 1
        }
    }

    switch ($sub) {
        'stat' {
            $result = Invoke-McpToolRest "forge_anvil_stat" @{}
            Write-Host ""
            Write-Host "`u{1F527} Anvil Cache Stat" -ForegroundColor Cyan
            Write-Host "   Entries:     $($result.entries)" -ForegroundColor White
            Write-Host "   Total bytes: $($result.totalBytes)" -ForegroundColor White
            if ($result.perTool -and ($result.perTool | Get-Member -MemberType NoteProperty)) {
                Write-Host "   Per-tool:" -ForegroundColor White
                $result.perTool.PSObject.Properties | ForEach-Object {
                    $t = $_.Value
                    Write-Host ("     {0,-30} hits={1,4}  misses={2,4}  cached={3,4}" -f $_.Name, $t.hits, $t.misses, $t.count)
                }
            }
            Write-Host ""
        }
        'clear' {
            $toolFilter = $null
            $olderThanMs = $null
            for ($i = 1; $i -lt $Arguments.Count; $i++) {
                switch ($Arguments[$i]) {
                    '--tool'       { if (($i+1) -lt $Arguments.Count) { $toolFilter = $Arguments[$i+1]; $i++ } }
                    '--olderThanMs' { if (($i+1) -lt $Arguments.Count) { $olderThanMs = [int64]$Arguments[$i+1]; $i++ } }
                }
            }
            $body = @{}
            if ($toolFilter) { $body.tool = $toolFilter }
            if ($null -ne $olderThanMs) { $body.olderThanMs = $olderThanMs }
            $result = Invoke-McpToolRest "forge_anvil_clear" $body
            Write-Host "Deleted $($result.deleted) cache entry(ies)." -ForegroundColor Green
        }
        'rebuild' {
            $since = $null
            for ($i = 1; $i -lt $Arguments.Count; $i++) {
                switch ($Arguments[$i]) {
                    '--since' { if (($i+1) -lt $Arguments.Count) { $since = $Arguments[$i+1]; $i++ } }
                }
            }
            if (-not $since) {
                Write-Host "Usage: pforge anvil rebuild --since <git-sha>" -ForegroundColor Yellow
                exit 1
            }
            $result = Invoke-McpToolRest "forge_anvil_rebuild" @{ since = $since }
            Write-Host "Invalidated $($result.invalidated) cache entry(ies)." -ForegroundColor Green
            if ($result.changedFiles -and $result.changedFiles.Count -gt 0) {
                Write-Host "Changed files:" -ForegroundColor White
                $result.changedFiles | ForEach-Object { Write-Host "  - $_" }
            }
        }
        'dlq' {
            $dlqSub = if ($Arguments.Count -gt 1) { $Arguments[1] } else { "" }
            switch ($dlqSub) {
                'list' {
                    $limit = $null
                    for ($i = 2; $i -lt $Arguments.Count; $i++) {
                        switch ($Arguments[$i]) {
                            '--limit' { if (($i+1) -lt $Arguments.Count) { $limit = [int]$Arguments[$i+1]; $i++ } }
                        }
                    }
                    $body = @{}
                    if ($null -ne $limit) { $body.limit = $limit }
                    $result = Invoke-McpToolRest "forge_anvil_dlq_list" $body
                    Write-Host "DLQ total: $($result.total)" -ForegroundColor Cyan
                    if ($result.items -and $result.items.Count -gt 0) {
                        $result.items | ForEach-Object {
                            Write-Host "  [$($_.id)] $($_.toolName) @ $($_.failedAt)"
                        }
                    } else {
                        Write-Host "  (no entries)" -ForegroundColor DarkGray
                    }
                }
                'drain' {
                    $idFilter = $null
                    $toolFilter = $null
                    for ($i = 2; $i -lt $Arguments.Count; $i++) {
                        switch ($Arguments[$i]) {
                            '--id'   { if (($i+1) -lt $Arguments.Count) { $idFilter   = $Arguments[$i+1]; $i++ } }
                            '--tool' { if (($i+1) -lt $Arguments.Count) { $toolFilter = $Arguments[$i+1]; $i++ } }
                        }
                    }
                    $body = @{}
                    if ($idFilter)   { $body.id   = $idFilter }
                    if ($toolFilter) { $body.tool = $toolFilter }
                    $result = Invoke-McpToolRest "forge_anvil_dlq_drain" $body
                    Write-Host "Drained $($result.drained) DLQ record(s)." -ForegroundColor Green
                }
                default {
                    Write-Host "Usage: pforge anvil dlq <list|drain>" -ForegroundColor Yellow
                    exit 1
                }
            }
        }
        default {
            Write-Host "Usage: pforge anvil <stat|clear|rebuild|dlq>" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Subcommands:"
            Write-Host "  stat                         Show cache statistics"
            Write-Host "  clear [--tool <n>] [--olderThanMs <ms>]  Delete cache entries"
            Write-Host "  rebuild --since <sha>        Invalidate stale entries"
            Write-Host "  dlq list [--limit <n>]       List DLQ records"
            Write-Host "  dlq drain [--id <id>] [--tool <n>]  Drain DLQ records"
            exit 1
        }
    }
}

# ─── Command: hallmark ─────────────────────────────────────────────
function Invoke-Hallmark {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    $id  = if ($Arguments.Count -gt 1) { $Arguments[1] } else { "" }
    $port = 3100

    function Invoke-McpToolRest2($toolName, $bodyHash) {
        $body = $bodyHash | ConvertTo-Json -Compress
        try {
            $response = Invoke-RestMethod -Uri "http://localhost:$port/api/tool/$toolName" -Method POST -Body $body -ContentType "application/json" -ErrorAction Stop
            return $response
        } catch {
            Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
            exit 1
        }
    }

    switch ($sub) {
        'show' {
            $body = if ($id) { @{ id = $id } } else { @{} }
            $result = Invoke-McpToolRest2 "forge_hallmark_show" $body
            if ($result.error) {
                Write-Host "ERROR: $($result.message)" -ForegroundColor Red
                exit 1
            }
            Write-Host ($result | ConvertTo-Json -Depth 10)
        }
        'verify' {
            if (-not $id) {
                Write-Host "Usage: pforge hallmark verify <id>" -ForegroundColor Yellow
                exit 1
            }
            $result = Invoke-McpToolRest2 "forge_hallmark_verify" @{ id = $id }
            if ($result.ok) {
                $color = if ($result.drift) { 'Yellow' } else { 'Green' }
                Write-Host "[$($result.id)] $($result.message)" -ForegroundColor $color
                if ($result.driftDetail) {
                    Write-Host "  Stored: $($result.driftDetail.storedHash)" -ForegroundColor DarkGray
                    Write-Host "  Current: $($result.driftDetail.currentHash)" -ForegroundColor DarkGray
                }
            } else {
                Write-Host "ERROR: $($result.message)" -ForegroundColor Red
                exit 1
            }
        }
        default {
            Write-Host "Usage: pforge hallmark <show|verify> [id]" -ForegroundColor Yellow
            Write-Host ""
            Write-Host "Subcommands:"
            Write-Host "  show [<id>]    Show a hallmark (omit id to list all)"
            Write-Host "  verify <id>    Verify a hallmark and report drift"
            exit 1
        }
    }
}

# ─── Command: fm-session ───────────────────────────────────────────
function Invoke-FmSession {
    $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
    $fmDir = Join-Path $RepoRoot ".forge/fm-sessions"
    switch ($sub) {
        'list' {
            if (-not (Test-Path $fmDir)) {
                Write-Host "No fm-sessions directory found at $fmDir" -ForegroundColor Yellow
                exit 0
            }
            $files = Get-ChildItem $fmDir -Filter "*.jsonl" | Where-Object { $_.Name -notmatch "\.archive\.jsonl$" }
            if ($files.Count -eq 0) {
                Write-Host "No active sessions found." -ForegroundColor Yellow
            } else {
                $files | ForEach-Object {
                    $id = $_.BaseName
                    $turns = (Get-Content $_.FullName | Measure-Object).Count
                    Write-Host ("  {0,-40} {1,4} turn(s)" -f $id, $turns)
                }
            }
        }
        'purge' {
            $target = if ($Arguments.Count -gt 1) { $Arguments[1] } else { "" }
            if ($target -eq '--all') {
                if (Test-Path $fmDir) {
                    Remove-Item $fmDir -Recurse -Force
                    Write-Host "All fm-sessions purged." -ForegroundColor Green
                } else {
                    Write-Host "No fm-sessions directory to purge." -ForegroundColor Yellow
                }
            } elseif ($target) {
                $safe = $target -replace '[^A-Za-z0-9._-]', ''
                if ($safe -ne $target) {
                    Write-Host "ERROR: invalid session id '$target'" -ForegroundColor Red; exit 1
                }
                $active  = Join-Path $fmDir "$safe.jsonl"
                $archive = Join-Path $fmDir "$safe.archive.jsonl"
                $removed = 0
                if (Test-Path $active)  { Remove-Item $active  -Force; $removed++ }
                if (Test-Path $archive) { Remove-Item $archive -Force; $removed++ }
                if ($removed -gt 0) {
                    Write-Host "Purged session '$safe'." -ForegroundColor Green
                } else {
                    Write-Host "Session '$safe' not found." -ForegroundColor Yellow
                }
            } else {
                Write-Host "Usage: pforge fm-session purge <id> | purge --all" -ForegroundColor Yellow
                exit 1
            }
        }
        default {
            Write-Host "Usage: pforge fm-session <list | purge <id> | purge --all>" -ForegroundColor Yellow
            exit 1
        }
    }
}

# ─── Command: digest ───────────────────────────────────────────────
function Invoke-Digest {
    $scriptPath = Join-Path $RepoRoot "scripts/digest.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: digest script not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    node $scriptPath @Arguments
}

# ─── Command: hammer-fm ────────────────────────────────────────────
function Invoke-HammerFm {
    $scriptPath = Join-Path $RepoRoot "scripts/hammer-fm.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: hammer-fm harness not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    node $scriptPath @Arguments
}

# ─── Command: plan-from-sarif ──────────────────────────────────────
function Invoke-PlanFromSarif {
    $scriptPath = Join-Path $RepoRoot "pforge-mcp/sarif-to-plan.mjs"
    if (-not (Test-Path $scriptPath)) {
        Write-Host "ERROR: sarif-to-plan script not found at $scriptPath" -ForegroundColor Red
        exit 1
    }
    node $scriptPath @Arguments
}

# ─── Command: audit export (Phase-OTEL-AUDIT-EXPORT Slice 9) ──────
function Invoke-AuditExport {
    $since  = $null
    $until  = $null
    $types  = @()
    $runId  = $null
    $format = "json"

    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch -Regex ($Arguments[$i]) {
            '^(--help|-h)$' {
                Write-Host "Usage: pforge audit export [options]"
                Write-Host ""
                Write-Host "Export audit events from .forge/runs/ as JSONL or CSV."
                Write-Host "Reads events.log files written by the orchestrator — streaming,"
                Write-Host "never loads all events into memory."
                Write-Host ""
                Write-Host "Options:"
                Write-Host "  --since <ISO>     Only events on or after this timestamp (inclusive)."
                Write-Host "  --until <ISO>     Only events on or before this timestamp (inclusive)."
                Write-Host "  --type <name>     Filter by event type (repeatable, e.g. --type slice-start --type gate-pass)."
                Write-Host "  --run <id>        Scope to a single run directory ID."
                Write-Host "  --format <fmt>    Output format: json (default, JSONL) or csv."
                Write-Host "  --help, -h        Show this help and exit."
                Write-Host ""
                Write-Host "Examples:"
                Write-Host "  pforge audit export                                  # All events as JSONL"
                Write-Host "  pforge audit export --since 2026-05-01               # Events from May onwards"
                Write-Host "  pforge audit export --format csv > audit.csv         # CSV to file"
                Write-Host "  pforge audit export --type gate-pass --type gate-fail"
                Write-Host "  pforge audit export --run 20260507T120000Z           # Single run"
                Write-Host ""
                Write-Host "See docs/CLI-GUIDE.md for the full audit export reference."
                return
            }
            '^--since=(.+)$'  { $since = $Matches[1] }
            '^--since$'       { if (($i + 1) -lt $Arguments.Count) { $since = $Arguments[$i + 1]; $i++ } }
            '^--until=(.+)$'  { $until = $Matches[1] }
            '^--until$'       { if (($i + 1) -lt $Arguments.Count) { $until = $Arguments[$i + 1]; $i++ } }
            '^--type=(.+)$'   { $types += $Matches[1] }
            '^--type$'        { if (($i + 1) -lt $Arguments.Count) { $types += $Arguments[$i + 1]; $i++ } }
            '^--run=(.+)$'    { $runId = $Matches[1] }
            '^--run$'         { if (($i + 1) -lt $Arguments.Count) { $runId = $Arguments[$i + 1]; $i++ } }
            '^--format=(.+)$' { $format = $Matches[1] }
            '^--format$'      { if (($i + 1) -lt $Arguments.Count) { $format = $Arguments[$i + 1]; $i++ } }
        }
    }

    if ($format -ne "json" -and $format -ne "csv") {
        Write-Host "ERROR: --format must be 'json' or 'csv', got '$format'" -ForegroundColor Red
        exit 1
    }

    # Build the node invocation arguments
    $nodeArgs = @(
        "--input-type=module"
        "-e"
    )

    $typeArrayJs = "[]"
    if ($types.Count -gt 0) {
        $escaped = ($types | ForEach-Object { "`"$_`"" }) -join ","
        $typeArrayJs = "[$escaped]"
    }

    $sinceJs = if ($since) { "`"$since`"" } else { "undefined" }
    $untilJs = if ($until) { "`"$until`"" } else { "undefined" }
    $runJs   = if ($runId) { "`"$runId`"" } else { "undefined" }

    $script = @"
import { exportAudit } from "./pforge-mcp/audit-export.mjs";
for await (const line of exportAudit({
  cwd: process.cwd(),
  since: $sinceJs,
  until: $untilJs,
  type: $typeArrayJs,
  run: $runJs,
  format: "$format"
})) { console.log(line); }
"@

    $nodeArgs += $script
    & node @nodeArgs
}

# ─── Command: audit-loop (Phase-39 Slice 7) ───────────────────────
function Invoke-AuditLoop {
    $autoMode = $false
    $maxRounds = $null
    $dryRun   = $false
    $env      = "dev"

    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        switch -Regex ($Arguments[$i]) {
            '^(--help|-h)$' {
                Write-Host "Usage: pforge audit-loop [options]"
                Write-Host ""
                Write-Host "Run the tempering audit drain loop — discover bugs by re-probing until"
                Write-Host "findings converge to zero or the max-rounds cap fires."
                Write-Host ""
                Write-Host "Options:"
                Write-Host "  --auto            Respect audit.mode in .forge.json; exit early when no"
                Write-Host "                    auto-activation signals trip. Default: always run."
                Write-Host "  --max=N           Cap the drain at N rounds (default: 5)."
                Write-Host "  --dry-run         Print the plan; write no artifacts and run no drain."
                Write-Host "  --env=NAME        Target environment (dev|staging). 'production' is forbidden."
                Write-Host "  --help, -h        Show this help and exit."
                Write-Host ""
                Write-Host "Examples:"
                Write-Host "  pforge audit-loop                          # Run drain now (manual trigger)"
                Write-Host "  pforge audit-loop --auto                   # Only run if signals trip"
                Write-Host "  pforge audit-loop --dry-run                # Preview without side effects"
                Write-Host "  pforge audit-loop --max=3 --env=staging    # Cap rounds, target staging"
                Write-Host ""
                Write-Host "See docs/CLI-GUIDE.md for the full audit-loop reference."
                return
            }
            '^--auto$'      { $autoMode = $true }
            '^--dry-run$'   { $dryRun = $true }
            '^--max=(\d+)$' { $maxRounds = [int]$Matches[1] }
            '^--max$'       { if (($i + 1) -lt $Arguments.Count) { $maxRounds = [int]$Arguments[$i + 1]; $i++ } }
            '^--env=(.+)$'  { $env = $Matches[1] }
            '^--env$'       { if (($i + 1) -lt $Arguments.Count) { $env = $Arguments[$i + 1]; $i++ } }
        }
    }

    if ($env -eq "production") {
        Write-Host "ERROR: Audit loop is forbidden in production (forbidProduction: true)." -ForegroundColor Red
        exit 1
    }

    Write-ManualSteps "audit-loop" @(
        "Load audit activation config from .forge.json"
        "Evaluate auto-activation thresholds (if --auto)"
        "Run tempering drain loop (up to maxRounds rounds)"
        "Triage each finding into bug / spec / classifier lanes"
        "Write drain curve to .forge/tempering/drain-history.jsonl"
    )

    $port = 3100
    $payload = @{
        env    = $env
        dryRun = $dryRun
    }
    if ($maxRounds) { $payload.maxRounds = $maxRounds }

    if ($autoMode) {
        try {
            $configUri = "http://localhost:$port/api/audit/config"
            $config = Invoke-RestMethod -Uri $configUri -Method GET -ErrorAction Stop
            Write-Host ""
            Write-Host "`u{1F50D} Audit Loop (mode: $($config.mode))" -ForegroundColor Cyan
            if ($config.mode -eq "off") {
                Write-Host "   Audit loop is disabled (mode: off). Set audit.mode in .forge.json to 'auto' or 'always'." -ForegroundColor Yellow
                return
            }
        } catch {
            Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
            exit 1
        }
    }

    try {
        $drainUri  = "http://localhost:$port/api/audit/drain"
        $body      = $payload | ConvertTo-Json -Compress
        $response  = Invoke-RestMethod -Uri $drainUri -Method POST -ContentType "application/json" -Body $body -ErrorAction Stop
        Write-Host ""
        if ($dryRun) {
            Write-Host "`u{1F4CB} Dry Run — would run drain with maxRounds=$($response.maxRounds)" -ForegroundColor Yellow
        } elseif ($response.summary.terminated -eq "no-work") {
            Write-Host "`u{26A0} Audit Drain Did Not Run" -ForegroundColor Yellow
            Write-Host "   Reason: $($response.summary.reason)" -ForegroundColor Yellow
            Write-Host "   No scanners executed. Check .forge/tempering/config.json (enabled/scanners) and that an adapter exists for your stack." -ForegroundColor Yellow
            if ($response.summary.historyPath) {
                Write-Host "   History: $($response.summary.historyPath)" -ForegroundColor DarkGray
            }
            if ($response.summary.fsErrors) {
                Write-Host "   Filesystem errors:" -ForegroundColor Red
                foreach ($e in $response.summary.fsErrors) {
                    Write-Host "     $($e.op) $($e.path): $($e.message)" -ForegroundColor Red
                }
            }
            exit 2
        } elseif ($response.summary.terminated -eq "aborted") {
            Write-Host "`u{26D4} Audit Drain Aborted" -ForegroundColor Red
            Write-Host "   Rounds:   $($response.summary.totalRounds)" -ForegroundColor White
            if ($response.summary.historyPath) {
                Write-Host "   History: $($response.summary.historyPath)" -ForegroundColor DarkGray
            }
            exit 1
        } else {
            Write-Host "`u{2705} Audit Drain Complete" -ForegroundColor Green
            Write-Host "   Rounds:   $($response.summary.totalRounds)" -ForegroundColor White
            Write-Host "   Outcome:  $($response.summary.terminated)" -ForegroundColor White
            Write-Host "   Curve:    $($response.summary.drainCurve -join ' -> ')" -ForegroundColor White
            if ($response.summary.historyPath) {
                Write-Host "   History: $($response.summary.historyPath)" -ForegroundColor DarkGray
            }
            if ($response.summary.fsErrors) {
                Write-Host "   WARNING: Failed to persist some drain history lines:" -ForegroundColor Yellow
                foreach ($e in $response.summary.fsErrors) {
                    Write-Host "     $($e.op) $($e.path): $($e.message)" -ForegroundColor Yellow
                }
            }
        }
    } catch {
        Write-Host "ERROR: MCP server not running on port $port. Start with: node pforge-mcp/server.mjs" -ForegroundColor Red
        exit 1
    }
}

# ─── Command: sync-memories ───────────────────────────────────────────────────
function Invoke-SyncMemories {
    # pforge sync-memories — Generate .github/copilot-memory-hints.md from forge decisions.
    # Flags: --dry-run, --force, --limit N, --since <iso>, --output <path>
    $dryRun  = $false
    $force   = $false
    $limit   = $null
    $since   = $null
    $output  = $null

    $i = 0
    while ($i -lt $Arguments.Count) {
        switch -Regex ($Arguments[$i]) {
            '^--dry-run$'        { $dryRun = $true }
            '^--force$'          { $force = $true }
            '^--limit$'          { if (($i + 1) -lt $Arguments.Count) { $limit = [int]$Arguments[$i + 1]; $i++ } }
            '^--limit=(\d+)$'    { $limit = [int]$Matches[1] }
            '^--since$'          { if (($i + 1) -lt $Arguments.Count) { $since = $Arguments[$i + 1]; $i++ } }
            '^--since=(.+)$'     { $since = $Matches[1] }
            '^--output$'         { if (($i + 1) -lt $Arguments.Count) { $output = $Arguments[$i + 1]; $i++ } }
            '^--output=(.+)$'    { $output = $Matches[1] }
            '^(-h|--help)$'      {
                Write-Host ""
                Write-Host "pforge sync-memories — Generate .github/copilot-memory-hints.md from forge decisions" -ForegroundColor Cyan
                Write-Host ""
                Write-Host "USAGE:" -ForegroundColor Yellow
                Write-Host "  pforge sync-memories [flags]"
                Write-Host ""
                Write-Host "FLAGS:" -ForegroundColor Yellow
                Write-Host "  --dry-run           Show rendered hints without writing the file"
                Write-Host "  --force             Re-write even if content is unchanged"
                Write-Host "  --limit N           Max entries per section (default: 10)"
                Write-Host "  --since <iso>       Only include hints newer than this date"
                Write-Host "  --output <path>     Override output path (default: .github/copilot-memory-hints.md)"
                Write-Host ""
                Write-Host "SOURCES:" -ForegroundColor Yellow
                Write-Host "  .forge/trajectories/**/*.md   Worker trajectory notes from plan runs"
                Write-Host "  .forge/skills-auto/*.md       Auto-skill patterns from passing slices"
                Write-Host "  .forge/brain/**/*.json        Brain L2 decision entries"
                Write-Host ""
                Write-Host "OUTPUT:" -ForegroundColor Yellow
                Write-Host "  .github/copilot-memory-hints.md   Copilot Memory auto-discovers this file"
                Write-Host ""
                Write-Host "EXAMPLES:" -ForegroundColor Yellow
                Write-Host "  pforge sync-memories"
                Write-Host "  pforge sync-memories --dry-run"
                Write-Host "  pforge sync-memories --limit 20 --since 2026-01-01"
                Write-Host "  pforge sync-memories --force --output docs/memory-hints.md"
                Write-Host ""
                return
            }
        }
        $i++
    }

    $moduleFile = Join-Path $RepoRoot "pforge-mcp\sync-memories.mjs"
    if (-not (Test-Path $moduleFile)) {
        Write-Host "ERROR: sync-memories.mjs not found at $moduleFile" -ForegroundColor Red
        exit 1
    }

    $opts = @{
        projectRoot = $RepoRoot
        dryRun      = $dryRun
        force       = $force
    }
    if ($null -ne $limit)  { $opts.limit = $limit }
    if ($null -ne $since)  { $opts.since = $since }
    if ($null -ne $output) { $opts.output = $output }

    $optsJson = $opts | ConvertTo-Json -Compress

    Write-Host ""
    if ($dryRun) {
        Write-Host "`u{1F4CB} Dry Run — pforge sync-memories" -ForegroundColor Yellow
    } else {
        Write-Host "`u{1F9E0} Syncing forge decisions to Copilot Memory hints..." -ForegroundColor Cyan
    }

    $nodeResult = & node $moduleFile $optsJson 2>&1
    $exitCode   = $LASTEXITCODE

    $nodeResult | ForEach-Object { Write-Host $_ }

    if ($exitCode -ne 0) {
        exit $exitCode
    }
}

# ─── Command: sync-instructions ───────────────────────────────────────────────
function Invoke-SyncInstructions {
    # pforge sync-instructions — Generate .github/copilot-instructions.md from forge project context.
    # Flags: --dry-run, --force, --no-principles, --no-profile, --no-extras, --output <path>
    $dryRun       = $false
    $force        = $false
    $noPrinciples = $false
    $noProfile    = $false
    $noExtras     = $false
    $output       = $null

    $i = 0
    while ($i -lt $Arguments.Count) {
        switch -Regex ($Arguments[$i]) {
            '^--dry-run$'        { $dryRun = $true }
            '^--force$'          { $force = $true }
            '^--no-principles$'  { $noPrinciples = $true }
            '^--no-profile$'     { $noProfile = $true }
            '^--no-extras$'      { $noExtras = $true }
            '^--output$'         { if (($i + 1) -lt $Arguments.Count) { $output = $Arguments[$i + 1]; $i++ } }
            '^--output=(.+)$'    { $output = $Matches[1] }
            '^(-h|--help)$'      {
                Write-Host ""
                Write-Host "pforge sync-instructions — Generate .github/copilot-instructions.md from forge project context" -ForegroundColor Cyan
                Write-Host ""
                Write-Host "USAGE:" -ForegroundColor Yellow
                Write-Host "  pforge sync-instructions [flags]"
                Write-Host ""
                Write-Host "FLAGS:" -ForegroundColor Yellow
                Write-Host "  --dry-run           Show rendered instructions without writing the file"
                Write-Host "  --force             Re-write even if content is unchanged"
                Write-Host "  --no-principles     Skip the Project Principles section"
                Write-Host "  --no-profile        Skip the Project Profile section"
                Write-Host "  --no-extras         Skip extra .github/instructions/*.instructions.md files"
                Write-Host "  --output <path>     Override output path (default: .github/copilot-instructions.md)"
                Write-Host ""
                Write-Host "SOURCES:" -ForegroundColor Yellow
                Write-Host "  .github/instructions/project-profile.instructions.md   Project profile"
                Write-Host "  docs/plans/PROJECT-PRINCIPLES.md                       Project principles (primary)"
                Write-Host "  .github/instructions/project-principles.instructions.md  Principles fallback"
                Write-Host "  .github/instructions/*.instructions.md                 Extra project instructions"
                Write-Host "  .forge.json                                            Forge configuration"
                Write-Host ""
                Write-Host "OUTPUT:" -ForegroundColor Yellow
                Write-Host "  .github/copilot-instructions.md   GitHub Copilot reads this automatically"
                Write-Host ""
                Write-Host "EXAMPLES:" -ForegroundColor Yellow
                Write-Host "  pforge sync-instructions"
                Write-Host "  pforge sync-instructions --dry-run"
                Write-Host "  pforge sync-instructions --force --no-extras"
                Write-Host "  pforge sync-instructions --output docs/instructions-preview.md"
                Write-Host ""
                return
            }
        }
        $i++
    }

    $moduleFile = Join-Path $RepoRoot "pforge-mcp\sync-instructions.mjs"
    if (-not (Test-Path $moduleFile)) {
        Write-Host "ERROR: sync-instructions.mjs not found at $moduleFile" -ForegroundColor Red
        exit 1
    }

    $opts = @{
        projectRoot   = $RepoRoot
        dryRun        = $dryRun
        force         = $force
        noPrinciples  = $noPrinciples
        noProfile     = $noProfile
        noExtras      = $noExtras
    }
    if ($null -ne $output) { $opts.output = $output }

    $optsJson = $opts | ConvertTo-Json -Compress

    Write-Host ""
    if ($dryRun) {
        Write-Host "`u{1F4CB} Dry Run — pforge sync-instructions" -ForegroundColor Yellow
    } else {
        Write-Host "`u{1F4DD} Syncing forge project context to Copilot Instructions..." -ForegroundColor Cyan
    }

    $nodeResult = & node $moduleFile $optsJson 2>&1
    $exitCode   = $LASTEXITCODE

    $nodeResult | ForEach-Object { Write-Host $_ }

    if ($exitCode -ne 0) {
        exit $exitCode
    }
}

# ─── Command: sync-spaces ─────────────────────────────────────────────
function Invoke-SyncSpaces {
    # pforge sync-spaces — Push plan, instructions, and tool catalog to a GitHub Copilot Space.
    # Flags: --space <owner/name>, --org <slug>, --dry-run, --force, --no-instructions
    $spaceRef       = $null
    $orgSlug        = $null
    $dryRun         = $false
    $force          = $false
    $noInstructions = $false

    $i = 0
    while ($i -lt $Arguments.Count) {
        switch -Regex ($Arguments[$i]) {
            '^--space$'          { if (($i + 1) -lt $Arguments.Count) { $spaceRef = $Arguments[$i + 1]; $i++ } }
            '^--space=(.+)$'     { $spaceRef = $Matches[1] }
            '^--org$'            { if (($i + 1) -lt $Arguments.Count) { $orgSlug = $Arguments[$i + 1]; $i++ } }
            '^--org=(.+)$'       { $orgSlug = $Matches[1] }
            '^--dry-run$'        { $dryRun = $true }
            '^--force$'          { $force = $true }
            '^--no-instructions$'{ $noInstructions = $true }
            '^(-h|--help)$'      {
                Write-Host ""
                Write-Host "pforge sync-spaces — Push Plan Forge artifacts to a GitHub Copilot Space" -ForegroundColor Cyan
                Write-Host ""
                Write-Host "USAGE:" -ForegroundColor Yellow
                Write-Host "  pforge sync-spaces [flags]"
                Write-Host ""
                Write-Host "FLAGS:" -ForegroundColor Yellow
                Write-Host "  --space <owner/name>  Target Copilot Space (overrides .forge.json)"
                Write-Host "  --org <slug>          Broadcast to all org Spaces tagged 'plan-forge-sync'"
                Write-Host "  --dry-run             Show what would be uploaded without calling the API"
                Write-Host "  --force               Re-upload all files even if SHA is unchanged"
                Write-Host "  --no-instructions     Skip .github/instructions files"
                Write-Host ""
                Write-Host "PAYLOAD:" -ForegroundColor Yellow
                Write-Host "  plan-forge/active-plan.md           Active plan from .forge/active-plan"
                Write-Host "  plan-forge/instructions/<name>.md   All .github/instructions/*.instructions.md"
                Write-Host "  plan-forge/project-profile.md       project-profile.instructions.md"
                Write-Host "  plan-forge/tool-catalog.md          MCP tool catalog from tools.json"
                Write-Host ""
                Write-Host "CONFIG:" -ForegroundColor Yellow
                Write-Host "  .forge.json → github.spacesTarget   Default 'owner/name' when --space is omitted"
                Write-Host ""
                Write-Host "EXAMPLES:" -ForegroundColor Yellow
                Write-Host "  pforge sync-spaces --space acme-org/plan-forge-hub"
                Write-Host "  pforge sync-spaces --org acme-org --dry-run"
                Write-Host "  pforge sync-spaces --force"
                Write-Host ""
                return
            }
        }
        $i++
    }

    $moduleFile = Join-Path $RepoRoot "pforge-mcp\spaces-sync.mjs"
    if (-not (Test-Path $moduleFile)) {
        Write-Host "ERROR: spaces-sync.mjs not found at $moduleFile" -ForegroundColor Red
        exit 1
    }

    $opts = @{
        projectRoot    = $RepoRoot
        dryRun         = $dryRun
        force          = $force
        noInstructions = $noInstructions
    }
    if ($spaceRef)  { $opts.spaceRef = $spaceRef }
    if ($orgSlug)   { $opts.org = $orgSlug }

    $optsJson = $opts | ConvertTo-Json -Compress

    Write-Host ""
    if ($dryRun) {
        Write-Host "`u{1F4CB} Dry Run — pforge sync-spaces" -ForegroundColor Yellow
    } else {
        Write-Host "`u{1F680} Syncing to Copilot Space..." -ForegroundColor Cyan
    }

    $nodeResult = & node $moduleFile $optsJson 2>&1
    $exitCode   = $LASTEXITCODE

    $nodeResult | ForEach-Object { Write-Host $_ }

    if ($exitCode -ne 0) {
        exit $exitCode
    }
}

function Invoke-Team {
    $sub = if ($Arguments -and $Arguments.Count -gt 0) { $Arguments[0] } else { '' }
    [string[]]$rest = if ($Arguments -and $Arguments.Count -gt 1) { @($Arguments[1..($Arguments.Count - 1)]) } else { @() }

    if ($sub -eq 'activity') {
        $limit = 20
        $since = $null
        for ($i = 0; $i -lt $rest.Count; $i++) {
            if ($rest[$i] -eq '--limit' -and $i + 1 -lt $rest.Count) { $limit = [int]$rest[$i + 1]; $i++; continue }
            if ($rest[$i] -eq '--since' -and $i + 1 -lt $rest.Count) { $since = $rest[$i + 1]; $i++; continue }
        }
        $url = "http://localhost:3100/api/team-activity?limit=$limit"
        if ($since) { $url += "&since=$since" }
        try {
            $result = Invoke-RestMethod -Uri $url -Method GET
            if ($result.activities.Count -eq 0) {
                Write-Host "No team activity recorded yet."
            } else {
                $result.activities | ForEach-Object {
                    $status = if ($_.status -eq 'completed') { '✅' } elseif ($_.status -eq 'aborted') { '⚠️' } else { '❌' }
                    $cost = if ($null -ne $_.cost_usd) { '$' + ([double]$_.cost_usd).ToString('0.00') } else { '—' }
                    Write-Host "$status $($_.timestamp) $($_.plan) — $($_.operator) $cost"
                }
            }
        } catch {
            Write-Host "Error: $_"
            exit 1
        }
    } elseif ($sub -eq 'dashboard') {
        $limit = 50
        for ($i = 0; $i -lt $rest.Count; $i++) {
            if ($rest[$i] -eq '--limit' -and $i + 1 -lt $rest.Count) { $limit = [int]$rest[$i + 1]; $i++; continue }
        }
        $url = "http://localhost:3100/api/team-dashboard?limit=$limit"
        try {
            $d = Invoke-RestMethod -Uri $url -Method GET
            if (-not $d.ok) { Write-Host "Error: $($d.error)"; exit 1 }

            $s = $d.summary
            $risk = $d.conflict_risk
            $riskColor = switch ($risk.level) {
                'high'   { 'Red' }
                'medium' { 'Yellow' }
                'low'    { 'Green' }
                default  { 'Gray' }
            }

            Write-Host ""
            Write-Host "👥 Team Dashboard" -ForegroundColor Cyan
            Write-Host "  Runs today:      $($s.total_runs_today)"
            Write-Host "  Active (24 h):   $($s.active_operators)"
            Write-Host "  Cost today:      `$$($s.total_cost_usd.ToString('0.00'))"
            Write-Host "  Success rate:    $(if ($null -ne $s.success_rate) { "$($s.success_rate)%" } else { '—' })"
            Write-Host ""
            Write-Host "Risk: [$($risk.level.ToUpper())] $($risk.message)" -ForegroundColor $riskColor
            Write-Host ""
            Write-Host "Developers:" -ForegroundColor Yellow
            $d.operators | ForEach-Object {
                $name = ($_.operator -split '<')[0].Trim()
                $rate = if ($_.runs_total -gt 0) { "$([Math]::Round($_.runs_completed / $_.runs_total * 100))%" } else { '—' }
                $cost = if ($_.total_cost_usd -gt 0) { "`$$($_.total_cost_usd.ToString('0.00'))" } else { '—' }
                Write-Host "  $name  runs:$($_.runs_total)(today:$($_.runs_today))  success:$rate  cost:$cost"
            }
        } catch {
            Write-Host "Error: $_  (is the forge server running? pforge smith)"
            exit 1
        }
    } else {
        Write-Host "Usage: pforge team activity [--limit N] [--since ISO]"
        Write-Host "       pforge team dashboard [--limit N]"
    }
}

# ─── Command: github ───────────────────────────────────────────────────
function Invoke-Github {
    # Subcommands: status | doctor | metrics | --help
    $sub = if ($Arguments -and $Arguments.Count -gt 0) { $Arguments[0] } else { '' }
    [string[]]$rest = if ($Arguments -and $Arguments.Count -gt 1) { @($Arguments[1..($Arguments.Count - 1)]) } else { @() }

    if ($sub -eq '' -or $sub -eq '--help' -or $sub -eq '-h' -or $sub -eq 'help') {
        Write-Host ""
        Write-Host "pforge github — Inspect the GitHub-native AI surface" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "SUBCOMMANDS:" -ForegroundColor Yellow
        Write-Host "  status            Print a checklist of GitHub-native primitives Plan-Forge integrates with"
        Write-Host "  doctor            Same as status, plus one-line fix hints for warn/fail rows"
        Write-Host "  metrics           Manage GitHub Copilot usage metrics (pull | --help)"
        Write-Host "  review delegate   Delegate the current branch's PR review to the Copilot Coding Agent"
        Write-Host ""
        Write-Host "OPTIONS:" -ForegroundColor Yellow
        Write-Host "  --project <dir>   Project root to inspect (default: current directory)"
        Write-Host "  --json            Emit structured JSON to stdout"
        Write-Host "  --extra           Run optional depth checks (instruction-file applyTo, etc.)"
        Write-Host ""
        Write-Host "EXAMPLES:" -ForegroundColor Yellow
        Write-Host "  pforge github status"
        Write-Host "  pforge github doctor --extra"
        Write-Host "  pforge github status --json | ConvertFrom-Json"
        Write-Host "  pforge github metrics pull --org myorg"
        Write-Host ""
        return
    }

    if ($sub -eq 'review') {
        $reviewSub = if ($rest.Count -gt 0) { $rest[0] } else { '' }
        [string[]]$reviewRest = if ($rest.Count -gt 1) { @($rest[1..($rest.Count - 1)]) } else { @() }

        if ($reviewSub -ne 'delegate') {
            Write-Host "pforge github review — Agentic code review delegation" -ForegroundColor Cyan
            Write-Host ""
            Write-Host "SUBCOMMANDS:" -ForegroundColor Yellow
            Write-Host "  delegate          Delegate current branch's PR review to the Copilot Coding Agent"
            Write-Host ""
            Write-Host "EXAMPLES:" -ForegroundColor Yellow
            Write-Host "  pforge github review delegate"
            Write-Host ""
            return
        }

        # ── review delegate ───────────────────────────────────────────────
        $criteriaJson = 'null'
        $i = 0
        $criteriaList = @()
        while ($i -lt $reviewRest.Count) {
            if ($reviewRest[$i] -eq '--criteria' -and $i + 1 -lt $reviewRest.Count) {
                $criteriaList += $reviewRest[$i + 1]
                $i += 2
            } else {
                $i++
            }
        }
        if ($criteriaList.Count -gt 0) {
            $criteriaJson = ($criteriaList | ConvertTo-Json -Compress)
        }

        $delegateInline = @"
import { delegateReview, ReviewDelegateNoPrError, ReviewDelegateAuthError } from './pforge-mcp/github-review-delegate.mjs';
const criteria = $criteriaJson;
try {
  const result = delegateReview({ criteria: criteria || undefined });
  console.log(JSON.stringify(result));
} catch (e) {
  const code = e instanceof ReviewDelegateNoPrError ? 'NO_PR' : e instanceof ReviewDelegateAuthError ? 'AUTH_ERROR' : 'ERROR';
  process.stderr.write(JSON.stringify({ ok: false, error: e.message, code }) + '\n');
  process.exit(1);
}
"@
        Push-Location $RepoRoot
        try {
            $rawOut = & node --input-type=module -e $delegateInline 2>&1
        } finally {
            Pop-Location
        }
        $nodeExit = $LASTEXITCODE

        $lastLine = ($rawOut | Where-Object { $_ }) | Select-Object -Last 1
        try { $parsed = $lastLine | ConvertFrom-Json } catch { $parsed = $null }

        if ($parsed -and $parsed.ok) {
            Write-Host "✅ $($parsed.message)" -ForegroundColor Green
        } elseif ($parsed -and -not $parsed.ok) {
            $emoji = if ($parsed.code -eq 'NO_PR') { '⚠️' } else { '❌' }
            Write-Host "$emoji $($parsed.error)" -ForegroundColor Red
            exit 1
        } else {
            Write-Host "ERROR: Unexpected output from delegateReview" -ForegroundColor Red
            $rawOut | ForEach-Object { Write-Host $_ }
            exit 1
        }
        exit $nodeExit
    }

    if ($sub -eq 'metrics') {
        [string[]]$restArr = @($rest)
        $metricsSub  = if ($restArr.Count -gt 0) { $restArr[0] } else { '' }
        [string[]]$metricsRest = if ($restArr.Count -gt 1) { @($restArr[1..($restArr.Count - 1)]) } else { @() }

        if ($metricsSub -eq '' -or $metricsSub -eq '--help' -or $metricsSub -eq '-h' -or $metricsSub -eq 'help') {
            Write-Host ""
            Write-Host "pforge github metrics — Manage GitHub Copilot usage metrics" -ForegroundColor Cyan
            Write-Host ""
            Write-Host "SUBCOMMANDS:" -ForegroundColor Yellow
            Write-Host "  pull              Fetch Copilot metrics from the GitHub API and persist locally"
            Write-Host ""
            Write-Host "OPTIONS (pull):" -ForegroundColor Yellow
            Write-Host "  --org <name>       GitHub org slug (required)"
            Write-Host "  --since <date>     ISO date or shorthand like '30d' (default: 30d)"
            Write-Host "  --until <date>     ISO date upper bound (default: today)"
            Write-Host "  --store-dir <dir>  JSONL store directory (default: .forge/metrics)"
            Write-Host "  --json             Emit result summary as JSON"
            Write-Host ""
            Write-Host "EXAMPLES:" -ForegroundColor Yellow
            Write-Host "  pforge github metrics pull --org myorg"
            Write-Host "  pforge github metrics pull --org myorg --since 7d"
            Write-Host "  pforge github metrics pull --org myorg --since 2024-01-01 --until 2024-01-31 --json"
            Write-Host ""
            return
        }

        if ($metricsSub -ne 'pull') {
            Write-Host "ERROR: unknown subcommand 'pforge github metrics $metricsSub'. Try 'pforge github metrics --help'." -ForegroundColor Red
            exit 1
        }

        # ── metrics pull ──────────────────────────────────────────────────
        $org = ''; $since = ''; $until = ''; $storeDir = ''; $jsonOutput = $false
        $i = 0
        while ($i -lt $metricsRest.Count) {
            switch ($metricsRest[$i]) {
                '--org'       { $org      = $metricsRest[++$i] }
                '--since'     { $since    = $metricsRest[++$i] }
                '--until'     { $until    = $metricsRest[++$i] }
                '--store-dir' { $storeDir = $metricsRest[++$i] }
                '--json'      { $jsonOutput = $true }
            }
            $i++
        }

        if (-not $org) {
            Write-Host "ERROR: --org is required. Usage: pforge github metrics pull --org <orgname>" -ForegroundColor Red
            exit 1
        }

        $metricsScript = Join-Path $RepoRoot "pforge-mcp/github-metrics.mjs"
        if (-not (Test-Path $metricsScript)) {
            Write-Host "ERROR: github-metrics.mjs not found at $metricsScript" -ForegroundColor Red
            exit 1
        }

        if (-not $storeDir) { $storeDir = Join-Path (Get-Location).Path '.forge/metrics' }
        $sinceArg = if ($since) { $since } else { '30d' }
        $untilArg = if ($until) { $until } else { '' }

        $pullInline = @"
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
"@
        Push-Location $RepoRoot
        try {
            $rawOut = & node --input-type=module -e $pullInline $org $sinceArg $untilArg $storeDir 2>&1
        } finally {
            Pop-Location
        }
        $nodeExit = $LASTEXITCODE

        $lastLine = ($rawOut | Where-Object { $_ }) | Select-Object -Last 1
        try {
            $parsed = $lastLine | ConvertFrom-Json
        } catch {
            Write-Host "ERROR: Failed to parse output from github-metrics.mjs" -ForegroundColor Red
            $rawOut | ForEach-Object { Write-Host $_ }
            exit 1
        }

        if ($jsonOutput) {
            Write-Output ($parsed | ConvertTo-Json -Depth 5)
        } elseif ($parsed.ok) {
            Write-Host "✅ Fetched $($parsed.fetched) records for org '$($parsed.org)'" -ForegroundColor Green
            if ($parsed.written -and $parsed.written.Count -gt 0) {
                Write-Host "   Written:  $($parsed.written -join ', ')" -ForegroundColor DarkCyan
            }
            if ($parsed.skipped -and $parsed.skipped.Count -gt 0) {
                Write-Host "   Skipped (already stored): $($parsed.skipped -join ', ')" -ForegroundColor DarkGray
            }
        } else {
            Write-Host "ERROR: $($parsed.error)" -ForegroundColor Red
            exit 1
        }
        exit $nodeExit
    }

    if ($sub -ne 'status' -and $sub -ne 'doctor') {
        Write-Host "ERROR: unknown subcommand 'pforge github $sub'. Try 'pforge github --help'." -ForegroundColor Red
        exit 1
    }

    $script = Join-Path $RepoRoot "pforge-mcp/github-introspect.mjs"
    if (-not (Test-Path $script)) {
        Write-Host "ERROR: github-introspect.mjs not found at $script" -ForegroundColor Red
        exit 1
    }

    # Default --project to caller's CWD (not the framework RepoRoot) so users
    # inspecting their own project get the right answer.
    $hasProject = $false
    foreach ($a in $rest) { if ($a -eq '--project' -or $a.StartsWith('--project=')) { $hasProject = $true; break } }
    $cliArgs = @($script)
    if (-not $hasProject) { $cliArgs += @('--project', (Get-Location).Path) }
    if ($sub -eq 'doctor') { $cliArgs += '--doctor' }
    if ($rest -and $rest.Count -gt 0) { $cliArgs += $rest }

    & node @cliArgs
    exit $LASTEXITCODE
}

switch ($Command) {
    'init'         { Invoke-Init }
    'check'        { Invoke-Check }
    'status'       { Invoke-Status }
    'new-phase'    { Invoke-NewPhase }
    'branch'       { Invoke-Branch }
    'commit'       { Invoke-Commit }
    'phase-status' { Invoke-PhaseStatus }
    'sweep'        { Invoke-Sweep }
    'diff'         { Invoke-Diff }
    'ext'          { Invoke-Ext }
    'update'       { Invoke-Update }
    'self-update'  { Invoke-SelfUpdate }
    'analyze'      { Invoke-Analyze }
    'diagnose'     { Invoke-Diagnose }
    'run-plan'     { Invoke-RunPlan }
    'eval'         { Invoke-Eval }
    'foundry'      { Invoke-Foundry }
    'cost'         { Invoke-Cost }
    'org-rules'    { Invoke-OrgRules }
    'drift'        { Invoke-Drift }
    'incident'     { Invoke-Incident }
    'deploy-log'   { Invoke-DeployLog }
    'triage'       { Invoke-Triage }
    'regression-guard' { Invoke-RegressionGuard }
    'runbook'      { Invoke-Runbook }
    'hotspot'      { Invoke-Hotspot }
    'dep-watch'    { Invoke-DepWatch }
    'secret-scan'  { Invoke-SecretScan }
    'env-diff'        { Invoke-EnvDiff }
    'fix-proposal'    { Invoke-FixProposal }
    'quorum-analyze'  { Invoke-QuorumAnalyze }
    'health-trend'    { Invoke-HealthTrend }
    'version-bump' { Invoke-VersionBump }
    'pending'      { Invoke-Pending }
    'smith'        { Invoke-Smith }
    'testbed-happypath' { Invoke-TestbedHappypath }
    'forge-home-cleanup' { Invoke-ForgeHomeCleanup }
    'embeddings'   { Invoke-Embeddings }
    'local-recall' { Invoke-LocalRecall }
    'migrate-memory' { Invoke-MigrateMemory }
    'drain-memory' { Invoke-DrainMemory }
    'brain'        { Invoke-Brain }
    'mcp-call'     { Invoke-McpCall }
    'tour'         { Invoke-Tour }
    'config'       { Invoke-Config }
    'skills'       { Invoke-Skills }
    'forge-master' { Invoke-ForgeMaster }
    'hammer-fm'    { Invoke-HammerFm }
    'audit-loop'   { Invoke-AuditLoop }
    'audit'        {
        $sub = if ($Arguments.Count -gt 0) { $Arguments[0] } else { "" }
        switch ($sub) {
            'export' {
                $script:Arguments = @($Arguments | Select-Object -Skip 1)
                Invoke-AuditExport
            }
            default {
                # Phase-43: `pforge audit` runs forge_master_audit.
                # Flag forms (--since, --tier, --schedule, --on-incident) are
                # parsed here; everything else falls through to old export help.
                if ($sub -ne "" -and -not $sub.StartsWith("--")) {
                    Write-Host "Usage: pforge audit [--since 7d] [--tier high|medium|low] [--schedule daily] [--on-incident]" -ForegroundColor Yellow
                    Write-Host ""
                    Write-Host "Subcommands:"
                    Write-Host "  (default)  Run a Forge-Master audit (forge_master_audit)"
                    Write-Host "  export     Export audit events from .forge/runs/ as JSONL or CSV"
                    Write-Host ""
                    Write-Host "Flags (default audit):"
                    Write-Host "  --since <window>     Time window (e.g. 7d, 24h) — default: 7d"
                    Write-Host "  --tier <tier>        Reasoning tier: high|medium|low — default: high"
                    Write-Host "  --schedule <freq>    Print guidance for setting up a scheduled audit"
                    Write-Host "  --on-incident        Print guidance for incident-triggered audits"
                    Write-Host ""
                    Write-Host "See also: pforge audit-loop, pforge audit export"
                    exit 1
                }
                # Parse flags
                $since = "7d"
                $tier = "high"
                $schedule = $null
                $onIncident = $false
                for ($i = 0; $i -lt $Arguments.Count; $i++) {
                    $a = $Arguments[$i]
                    if ($a -eq '--since' -and ($i + 1) -lt $Arguments.Count) { $since = $Arguments[$i + 1]; $i++ }
                    elseif ($a -eq '--tier' -and ($i + 1) -lt $Arguments.Count) { $tier = $Arguments[$i + 1]; $i++ }
                    elseif ($a -eq '--schedule' -and ($i + 1) -lt $Arguments.Count) { $schedule = $Arguments[$i + 1]; $i++ }
                    elseif ($a -eq '--on-incident') { $onIncident = $true }
                }
                if ($schedule) {
                    Write-Host ""
                    Write-Host "To schedule '$schedule' audits, register a Windows scheduled task:" -ForegroundColor Cyan
                    Write-Host "  schtasks /create /tn 'Plan Forge $schedule audit' /tr 'pforge audit --since 7d' /sc $schedule /st 09:00" -ForegroundColor Gray
                    Write-Host "Or, on Linux/macOS, add to crontab:" -ForegroundColor Cyan
                    Write-Host "  0 9 * * * cd $RepoRoot && pforge audit --since 7d >> .forge/audit.log 2>&1" -ForegroundColor Gray
                    Write-Host ""
                    exit 0
                }
                if ($onIncident) {
                    Write-Host ""
                    Write-Host "To trigger audits from incident channels, wire your alerting hook to:" -ForegroundColor Cyan
                    Write-Host "  pforge audit --since 24h --tier high" -ForegroundColor Gray
                    Write-Host "Examples:" -ForegroundColor Cyan
                    Write-Host "  - PagerDuty webhook → pforge audit --since 24h"
                    Write-Host "  - GitHub Actions on incident label → pforge audit --since 24h"
                    Write-Host ""
                    exit 0
                }
                # Run the audit via MCP
                $script:Arguments = @("forge_master_audit",
                                      "--tier=$tier",
                                      "--since=$since")
                Invoke-McpCall
            }
        }
    }
    'fm-session'   { Invoke-FmSession }
    'fm-recall'    { Invoke-FmRecall }
    'timeline'     { Invoke-Timeline }
    'patterns'     { Invoke-Patterns }
    'lattice'      { Invoke-Lattice }
    'graph'        { Invoke-Graph }
    'digest'       { Invoke-Digest }
    'plan-from-sarif' { Invoke-PlanFromSarif }
    'sync-spaces'     { Invoke-SyncSpaces }
    'sync-memories'   { Invoke-SyncMemories }
    'sync-instructions' { Invoke-SyncInstructions }
    'crucible'        { Invoke-Crucible }
    'github'       { Invoke-Github }
    'team'         { Invoke-Team }
    'anvil'        { Invoke-Anvil }
    'hallmark'     { Invoke-Hallmark }
    'help'         { Show-Help }
    ''             { Show-Help }
    '--help'       { Show-Help }
    default {
        Write-Host "ERROR: Unknown command '$Command'" -ForegroundColor Red
        Show-Help
        exit 1
    }
}
