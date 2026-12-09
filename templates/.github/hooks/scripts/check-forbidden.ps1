<#
.SYNOPSIS
    Plan Forge — PreToolUse Hook
    Blocks file edits to paths listed in the active plan's Forbidden Actions section.
    Twin of check-forbidden.sh; both follow the scope-hint contract of pforge.ps1
    Get-PlanSectionHints / Test-PlanPathHint (meta-bugs #286, #287).
#>
$ErrorActionPreference = 'SilentlyContinue'

# Not $input: that is PowerShell's automatic pipeline enumerator, and the next
# native command (git) emptied it, so every payload check below saw nothing (meta-bug #287).
$hookInput = [Console]::In.ReadToEnd()
$repoRoot = git rev-parse --show-toplevel 2>$null
if (-not $repoRoot) { $repoRoot = "." }
$repoPrefix = ($repoRoot -replace '\\', '/').TrimEnd('/') + '/'

try {
    $payload = $hookInput | ConvertFrom-Json -ErrorAction Stop
}
catch {
    [Console]::Error.WriteLine("Plan Forge hook: malformed JSON input; allowing tool call")
    Write-Output "{}"
    exit 0
}

function Get-ExactPropertyValue([object]$Object, [string]$Name) {
    if ($null -eq $Object) { return $null }
    foreach ($property in $Object.PSObject.Properties) {
        if ([string]::Equals($property.Name, $Name, [System.StringComparison]::Ordinal)) {
            return $property.Value
        }
    }
    return $null
}

function Get-PatchPaths([string]$Content) {
    $paths = @()
    foreach ($line in ($Content -split "\r?\n")) {
        $header = [regex]::Match($line, '^\s*\*{3}\s+(?:Add File|Update File|Delete File|Move to):\s*(.+?)\s*$')
        if ($header.Success) { $paths += $header.Groups[1].Value }
        $diff = [regex]::Match($line, '^\s*\+\+\+ b/(.+?)\s*$')
        if ($diff.Success) { $paths += $diff.Groups[1].Value }
    }
    return @($paths)
}

function Get-ArgumentPaths([object]$Value) {
    if ($null -eq $Value) { return @() }
    if ($Value -is [string]) {
        try {
            $decoded = $Value | ConvertFrom-Json -ErrorAction Stop
            if ($decoded -isnot [string] -or -not [string]::Equals($decoded, $Value, [System.StringComparison]::Ordinal)) {
                return @(Get-ArgumentPaths $decoded)
            }
        }
        catch {
            # Raw patch text is expected to fail JSON parsing.
        }
        return @(Get-PatchPaths $Value)
    }
    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [System.Collections.IDictionary]) {
        $paths = @()
        foreach ($entry in $Value) { $paths += Get-ArgumentPaths $entry }
        return @($paths)
    }

    $paths = @()
    foreach ($property in $Value.PSObject.Properties) {
        if ([regex]::IsMatch($property.Name, '^(filePath|file_path|path|file|filename|target_file)$') -and $property.Value -is [string]) {
            $paths += $property.Value
        }
        elseif ($property.Value -and $property.Value -isnot [string]) {
            $paths += Get-ArgumentPaths $property.Value
        }
    }
    return @($paths)
}

function Resolve-HookPath([string]$Path, [string]$Cwd) {
    $trimmed = $Path.Trim()
    if (-not $Cwd -or [System.IO.Path]::IsPathRooted($trimmed)) { return $trimmed }
    return [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($Cwd, $trimmed))
}

$toolNameValue = Get-ExactPropertyValue $payload "toolName"
if ($null -eq $toolNameValue) { $toolNameValue = Get-ExactPropertyValue $payload "tool_name" }
$toolName = if ($null -eq $toolNameValue) { "" } else { [string]$toolNameValue }
$requestCwd = [string](Get-ExactPropertyValue $payload "cwd")

# Only check file-editing tools
$editTools = @(
    'editFiles', 'create_file', 'replace_string_in_file',
    'insert_edit_into_file', 'multi_replace_string_in_file',
    'edit', 'create', 'str_replace_editor', 'apply_patch', 'Edit', 'Write'
)
if ([Array]::IndexOf($editTools, $toolName) -lt 0) {
    Write-Output "{}"
    exit 0
}

$filePaths = @()
$localPath = Get-ExactPropertyValue $payload "filePath"
if ($localPath -is [string]) { $filePaths += Resolve-HookPath $localPath $requestCwd }
$toolArgs = Get-ExactPropertyValue $payload "toolArgs"
$hasToolArgs = $null -ne $toolArgs
if (-not $hasToolArgs) { $toolArgs = Get-ExactPropertyValue $payload "tool_input" }
foreach ($path in @(Get-ArgumentPaths $toolArgs)) {
    $filePaths += Resolve-HookPath $path $requestCwd
}
$filePaths = @($filePaths | Where-Object { $_ } | Select-Object -Unique)

if ($filePaths.Count -eq 0) {
    Write-Output "{}"
    exit 0
}

# "in-progress" or "ready" when the plan's FIRST status line starts with
# In Progress, or with HARDENED / Ready for execution; '' otherwise.
function Get-PlanStatusTier([string]$Content) {
    $status = [regex]::Match($Content, '(?im)^[ \t]*(?:>[ \t]*)?(?:[-*][ \t]+)?(?:\*\*Status\*\*|\*\*Status:|status:)[^\r\n]*')
    if (-not $status.Success) { return '' }
    $value = ($status.Value -replace '^[^:]*:', '') -replace '^[^A-Za-z0-9]+', ''
    if ($value -match '^in[ -]progress(?![A-Za-z0-9_])') { return 'in-progress' }
    if ($value -match '^(?:hardened|ready for execution)(?![A-Za-z0-9_])') { return 'ready' }
    return ''
}

# Resolve the plan whose Forbidden Actions apply: an explicit .forge/active-plan
# pointer, else the only plan In Progress, else the only plan HARDENED / Ready
# for execution. Several plans in the deciding tier are ambiguous — taking the
# first by name enforced a stale plan's rules on unrelated edits — so nothing
# is enforced then.
$activePlan = $null
$pointer = Join-Path $repoRoot ".forge/active-plan"
if (Test-Path -LiteralPath $pointer -PathType Leaf) {
    $pointed = Get-Content -LiteralPath $pointer -TotalCount 1
    if ($pointed -and $pointed.Trim()) {
        $candidate = Join-Path $repoRoot $pointed.Trim()
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { $activePlan = $candidate }
    }
}
if (-not $activePlan) {
    $inProgress = @()
    $ready = @()
    foreach ($plan in Get-ChildItem -LiteralPath (Join-Path $repoRoot "docs/plans") -Filter "*-PLAN.md" -File -ErrorAction SilentlyContinue) {
        switch (Get-PlanStatusTier (Get-Content -LiteralPath $plan.FullName -Raw)) {
            'in-progress' { $inProgress += $plan.FullName }
            'ready' { $ready += $plan.FullName }
        }
    }
    if ($inProgress.Count -eq 1) { $activePlan = $inProgress[0] }
    elseif ($inProgress.Count -eq 0 -and $ready.Count -eq 1) { $activePlan = $ready[0] }
}

# No single active plan — allow everything
if (-not $activePlan) {
    Write-Output "{}"
    exit 0
}

# Forbidden Actions hints, each section stopping at the next heading. Only
# single-token hints with a letter or digit can name a path; prose such as
# "git push --force" is ignored.
$planContent = Get-Content -LiteralPath $activePlan -Raw
$sectionPattern = '(?m)^#{2,6}[ \t]+Forbidden Actions(?!\w)[^\n]*\n([\s\S]*?)(?=^#{2,6}[ \t]|\z)'
$paths = @()
foreach ($section in [regex]::Matches($planContent, $sectionPattern)) {
    foreach ($token in [regex]::Matches($section.Groups[1].Value, '`([^`\r\n]+)`')) {
        $hint = $token.Groups[1].Value.Trim()
        if ($hint -match '[A-Za-z0-9]' -and $hint -notmatch '\s') { $paths += $hint }
    }
}

$planRel = $activePlan -replace '\\', '/'
if ($planRel.StartsWith($repoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    $planRel = $planRel.Substring($repoPrefix.Length)
}

foreach ($filePath in $filePaths) {
    $normalizedPath = $filePath -replace '\\\\', '/' -replace '\\', '/'
    if ($normalizedPath.StartsWith($repoPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        $normalizedPath = $normalizedPath.Substring($repoPrefix.Length)
    }
    foreach ($fp in $paths) {
        # "*" is the only wildcard; a bare word matches only a whole path segment.
        $hint = $fp -replace '\\', '/'
        if ($hint -match '^[A-Za-z0-9_-]+$') {
            $pattern = '(^|/)' + $hint + '($|/)'
        } else {
            $pattern = [regex]::Escape($hint) -replace '\\\*', '.*'
        }
        if ([regex]::IsMatch($normalizedPath, $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
            $reason = "BLOCKED: '$normalizedPath' matches Forbidden Action '$fp' in the active plan ($planRel). Modifying this path is not allowed."
            $response = [ordered]@{
                permissionDecision = "deny"
                permissionDecisionReason = $reason
                hookSpecificOutput = [ordered]@{
                    hookEventName = "PreToolUse"
                    permissionDecision = "deny"
                    permissionDecisionReason = $reason
                }
            }
            Write-Output ($response | ConvertTo-Json -Depth 4 -Compress)
            exit 0
        }
    }
}

Write-Output "{}"
