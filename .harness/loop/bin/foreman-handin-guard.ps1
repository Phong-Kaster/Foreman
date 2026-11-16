# foreman-handin-guard.ps1 - a SubagentStop hook: a Worker does not hand in lines that break a learned rule.
#
# Earned by the Foreman-Proving-Ground music run, 2026-11-16 (loop/music-player-screen): 1 task in 5 passed
# on its first attempt. T-001 and T-002 each needed another Worker for trailing lambdas, and T-001 went back
# from review for labels written in Kotlin, all with the rule in the Worker's Brief. The compile step
# already reported the learned checks (ADR-052), but a Worker could report back with them still failing,
# and every such report cost a retry.
#
# When a `loop-worker` stops, this runs Foreman-Knowledge's `knowledge.py check` and keeps only the
# violations in files that Worker wrote itself (its Write and Edit calls, read from its own transcript):
# a line another Worker is writing at the same moment is not this Worker's to fix. If any remain, it
# refuses the stop with `{"decision": "block", "reason": ...}` and Claude Code hands the reason to the
# Worker, which fixes the lines and compiles again. Measured 2026-11-16 on Claude Code 2.1.325: for
# SubagentStop, that JSON makes the subagent continue; an exit code 2 with the reason on stderr did not.
#
# At most three refusals per Worker: a rule the Worker cannot satisfy (a false alarm, a line it may not
# change) must not hold the Phase forever. After the third, the Worker reports, and the violations reach
# the Iteration's own build and the Reviewer as before.
#
# Active only where Foreman-Knowledge's port is there (.harness/org/skills/dream/scripts/knowledge.py).
# Every other subagent, input this script cannot read, or a port that cannot run lets the stop through.

$ErrorActionPreference = "Stop"
$MaxRefusals = 3

try {
    $buffer = New-Object System.IO.MemoryStream
    [Console]::OpenStandardInput().CopyTo($buffer)
    $hook = [System.Text.Encoding]::UTF8.GetString($buffer.ToArray()).TrimStart([char]0xFEFF) | ConvertFrom-Json
} catch { exit 0 }
if ($hook.agent_type -ne "loop-worker") { exit 0 }

$repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
if (-not (Test-Path -LiteralPath (Join-Path $repoRoot ".harness/org/skills/dream/scripts/knowledge.py") -PathType Leaf)) { exit 0 }

# The files this Worker wrote, repository-relative with forward slashes, lower-cased for comparing.
function ConvertTo-RepoPath([string]$path) {
    $full = $path -replace '\\', '/'
    $root = ($repoRoot -replace '\\', '/').TrimEnd('/') + '/'
    if ($full.ToLowerInvariant().StartsWith($root.ToLowerInvariant())) { $full = $full.Substring($root.Length) }
    return $full.TrimStart('/').ToLowerInvariant()
}
$written = @{}
try {
    $transcript = [string]$hook.agent_transcript_path
    if (-not $transcript -or -not (Test-Path -LiteralPath $transcript)) { exit 0 }
    foreach ($line in [System.IO.File]::ReadLines($transcript, [System.Text.Encoding]::UTF8)) {
        if ($line -notmatch '"tool_use"') { continue }
        $record = $line | ConvertFrom-Json
        foreach ($part in @($record.message.content)) {
            if ($part.type -eq "tool_use" -and @("Write", "Edit", "MultiEdit") -contains $part.name -and $part.input.file_path) {
                $written[(ConvertTo-RepoPath ([string]$part.input.file_path))] = $true
            }
        }
    }
} catch { exit 0 }
if ($written.Count -eq 0) { exit 0 }

try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
Set-Location -LiteralPath $repoRoot
$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
try { $out = @(& python -I ".harness/org/skills/dream/scripts/knowledge.py" check ".harness/knowledge" --org ".harness/org/entries" --repo "." 2>&1) } catch { exit 0 }
$code = $LASTEXITCODE
$ErrorActionPreference = $old
if ($code -eq 0) { exit 0 }

$mine = @($out | ForEach-Object { "$_" } | Where-Object {
    $_ -match '^(?<path>[^:]+):\d+: \[' -and $written.ContainsKey((ConvertTo-RepoPath $Matches['path']))
})
if ($mine.Count -eq 0) { exit 0 }

$countFile = Join-Path $env:TEMP ("foreman-handin-" + ($hook.agent_id -replace '[^A-Za-z0-9_-]', '') + ".count")
$count = 0
try { if (Test-Path $countFile) { $count = [int](Get-Content $countFile -Raw) } } catch { $count = 0 }
if ($count -ge $MaxRefusals) { exit 0 }
Set-Content -Path $countFile -Value ($count + 1) -Encoding ascii

$shown = @($mine | Select-Object -First 30)
$reason = "Not yet: $($mine.Count) line(s) you wrote break a rule this repository or the organisation already learned " +
    "(refusal $($count + 1) of $MaxRefusals). Fix each one in your own file, run the compile check again until it " +
    "passes, then report:`n" + ($shown -join "`n")
if ($mine.Count -gt $shown.Count) { $reason += "`n... $($mine.Count - $shown.Count) more; the compile check lists them all." }
$json = @{ decision = "block"; reason = $reason } | ConvertTo-Json -Compress
[Console]::Out.Write($json)
exit 0
