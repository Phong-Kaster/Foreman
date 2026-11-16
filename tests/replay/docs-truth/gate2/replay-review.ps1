# replay-review.ps1 - one replay of a Phase Reviewer on a Kanso phase (ADR-053, Gate 2).
#
#   powershell -NoProfile -File tests/replay/docs-truth/gate2/replay-review.ps1 -Phase r10p4 -Arm treatment -Rep 1 -Work <dir>
#
# The tree: the phase commit's files in the working tree over its parent as HEAD (the Phase checkpoint), so
# `git diff HEAD` and the untracked files are the phase's change, as at review time. STATE, RESUME and
# HISTORY under .harness/run/ come from the parent: the engine writes them at Persist, after the review.
# Arms, same model and effort (models.json, capable):
#   control    the reviewer prompt the run really sent (prompts/review-<phase>.txt), the commit's own
#              loop-reviewer as system prompt.
#   treatment  the same prompt plus the Documentation truth paragraph ENGINE.md 6.8 now asks for, this
#              branch's loop-reviewer as system prompt and .harness/loop/ in the tree, and the scope file
#              foreman-doc-scope.ps1 -Since checkpoint writes. A phase with no real review (kind "fix") uses
#              prompts/treatment-<phase>.txt, written to 6.8's shape.
# Writes <Work>/out/<phase>-<arm>-<rep>.json: the CLI's JSON result.

param(
    [Parameter(Mandatory = $true)][string]$Phase,
    [Parameter(Mandatory = $true)][ValidateSet("control", "treatment")][string]$Arm,
    [int]$Rep = 1,
    [Parameter(Mandatory = $true)][string]$Work,
    [string]$Kanso = "D:\Valve\Personal\Kanso",
    [string]$Model = "opus",
    [string]$Effort = "medium",
    [switch]$PrepareOnly
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$utf8 = New-Object System.Text.UTF8Encoding($false)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
# The treatment is the text both gates measured, kept after ADR-053 rejected it.
$treat = (Resolve-Path (Join-Path $here "..\treatment")).Path
$fx = (Get-Content -Raw -Encoding UTF8 (Join-Path $here "phases.json") | ConvertFrom-Json).phases | Where-Object { $_.id -eq $Phase }
if (-not $fx) { throw "no phase $Phase in phases.json" }
$n = if ($Phase -match 'p(\d+)$') { $Matches[1] } else { "x" }

function Invoke-Native([scriptblock]$block) {
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { & $block 2>$null | Out-Null } catch { }
    $ErrorActionPreference = $old
}

# ---------- the clone ----------
$clone = Join-Path $Work "g2-$Phase-$Arm"
$lock = "$clone.ready"
if (-not (Test-Path $lock)) {
    if (Test-Path $clone) { Remove-Item -Recurse -Force $clone }
    $sha = (& git -C $Kanso rev-parse $fx.commit).Trim()
    Invoke-Native { git clone -q --no-checkout $Kanso $clone }
    Invoke-Native { git -C $clone -c advice.detachedHead=false checkout -q $sha }
    Invoke-Native { git -C $clone reset -q --mixed "$sha^" }
    foreach ($f in ".harness/run/STATE.md", ".harness/run/RESUME.md", ".harness/run/HISTORY.md") {
        & git -C $clone cat-file -e "HEAD:$f" 2>$null
        if ($LASTEXITCODE -eq 0) { Invoke-Native { git -C $clone checkout -q HEAD -- $f } }
        elseif (Test-Path (Join-Path $clone $f)) { Remove-Item -Force (Join-Path $clone $f) }
    }
    if ($fx.kind -eq "fix") {
        $diff = & git -C $clone -c core.quotepath=off diff HEAD -- . ":(exclude).harness"
        New-Item -ItemType Directory -Force (Join-Path $clone ".harness\run\evidence") | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $clone ".harness\run\evidence\phase$n.diff"), (($diff -join "`n") + "`n"), $utf8)
    }
    if ($Arm -eq "treatment") {
        foreach ($f in "ENGINE.md", "POLICIES.md") { Copy-Item -Force (Join-Path $treat $f) (Join-Path $clone ".harness\loop\$f") }
        Copy-Item -Force (Join-Path $treat "agents\*") (Join-Path $clone ".harness\loop\agents\")
        New-Item -ItemType Directory -Force (Join-Path $clone ".harness\loop\bin") | Out-Null
        Copy-Item -Force (Join-Path $treat "bin\*") (Join-Path $clone ".harness\loop\bin\")
        Push-Location $clone
        try {
            & powershell -NoProfile -File ".harness/loop/bin/foreman-doc-scope.ps1" -Since checkpoint -Out ".harness/run/evidence/p$n-doc-scope.md" | Write-Host
            if ($LASTEXITCODE -ne 0) { throw "foreman-doc-scope failed in $clone" }
        } finally { Pop-Location }
    }
    New-Item -ItemType File -Force $lock | Out-Null
}
if ($PrepareOnly) { return }

# ---------- prompt and system prompt ----------
if ($fx.kind -eq "fix") {
    if ($Arm -eq "control") { throw "$Phase had no Phase Reviewer; its control arm is recorded, not replayed" }
    $prompt = Get-Content -Raw -Encoding UTF8 (Join-Path $here "prompts\treatment-$Phase.txt")
} else {
    $prompt = Get-Content -Raw -Encoding UTF8 (Join-Path $here "prompts\review-$Phase.txt")
    if ($Arm -eq "treatment") {
        $prompt = $prompt.TrimEnd() + "`n`nDocumentation truth (POLICIES.md, Documentation Truth; ADR-053): .harness/run/evidence/p$n-doc-scope.md lists the documentation and comment lines this Phase wrote and the documentation lines that name what it changed; check every line it lists against the code.`n"
    }
}
$prompt = $prompt.Replace("{{REPO}}", $clone)
$agentFile = if ($Arm -eq "control") { Join-Path $clone ".harness\loop\agents\loop-reviewer.md" } else { Join-Path $treat "agents\loop-reviewer.md" }
$agent = [regex]::Replace((Get-Content -Raw -Encoding UTF8 $agentFile), '(?s)^---.*?---\s*', '')
$sysFile = Join-Path $Work "g2-sys-$Phase-$Arm.md"
[System.IO.File]::WriteAllText($sysFile, $agent, $utf8)
$promptPath = Join-Path $Work "g2-prompt-$Phase-$Arm.txt"
[System.IO.File]::WriteAllText($promptPath, $prompt, $utf8)

# ---------- run ----------
$outDir = Join-Path $Work "out"
New-Item -ItemType Directory -Force $outDir | Out-Null
$result = Join-Path $outDir "$Phase-$Arm-$Rep.json"
Push-Location $clone
try {
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $raw = Get-Content -Raw -Encoding UTF8 $promptPath | & claude -p --model $Model --effort $Effort `
        --system-prompt-file $sysFile --tools "Read,Glob,Grep" --allowedTools "Read,Glob,Grep" `
        --setting-sources "project,local" --strict-mcp-config --no-session-persistence `
        --output-format json 2>$null
    $ErrorActionPreference = $old
} finally { Pop-Location }
[System.IO.File]::WriteAllText($result, ($raw -join "`n"), $utf8)
try {
    $j = ($raw -join "`n") | ConvertFrom-Json
    Write-Host ("{0}-{1}-{2}: cost `${3:N2}, {4:N1} min, {5} turns, {6} chars" -f $Phase, $Arm, $Rep, $j.total_cost_usd, ($j.duration_ms / 60000), $j.num_turns, $j.result.Length)
} catch { Write-Host "$Phase-$Arm-${Rep}: output is not JSON; see $result" }
