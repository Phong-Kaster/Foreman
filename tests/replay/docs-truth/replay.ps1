# replay.ps1 - one replay of the Verifier's documentation reader on a Kanso fixture (ADR-053, Gate 1).
#
#   powershell -NoProfile -File tests/replay/docs-truth/replay.ps1 -Fixture run9 -Arm control -Rep 1 -Work <dir>
#
# Arms, both on the same model and effort (models.json, capable) so that only the change differs:
#   control    the reader prompt the real Verifier sent on that run (prompts/control-<fixture>.txt, taken
#              verbatim from the Kanso transcript; only the repository path is a placeholder), with the
#              fixture tree's own agent definition of that day as system prompt.
#   treatment  the prompt ENGINE.md 11 now asks for (prompts/treatment-<fixture>.txt), this branch's
#              loop-reviewer as system prompt, this branch's .harness/loop/ in the tree, and the scope
#              file foreman-doc-scope.ps1 writes.
# Each arm reads its own clone of the Kanso repository at the fixture tree, under -Work.
# Writes <Work>/out/<fixture>-<arm>-<rep>.json: the CLI's JSON result (text, cost, duration, turns).

param(
    [Parameter(Mandatory = $true)][ValidateSet("run9", "run10")][string]$Fixture,
    [Parameter(Mandatory = $true)][ValidateSet("control", "treatment")][string]$Arm,
    [int]$Rep = 1,
    [Parameter(Mandatory = $true)][string]$Work,
    [string]$Kanso = "D:\Valve\Personal\Kanso",
    [string]$Model = "opus",
    [string]$Effort = "medium"
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
# The treatment is the text both gates measured, kept here after ADR-053 rejected it.
$treat = (Resolve-Path (Join-Path $here "treatment")).Path
$truth = Get-Content -Raw -Encoding UTF8 (Join-Path $here "ground-truth.json") | ConvertFrom-Json
$fx = $truth.fixtures.$Fixture

function Invoke-Native([scriptblock]$block) {
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { & $block 2>$null | Out-Null } catch { }
    $ErrorActionPreference = $old
}

# ---------- the clone ----------
$clone = Join-Path $Work "$Fixture-$Arm"
$lock = Join-Path $Work "$Fixture-$Arm.ready"
if (-not (Test-Path $lock)) {
    if (Test-Path $clone) { Remove-Item -Recurse -Force $clone }
    $sha = (& git -C $Kanso rev-parse $fx.tree).Trim()
    Invoke-Native { git clone -q --no-checkout $Kanso $clone }
    Invoke-Native { git -C $clone -c advice.detachedHead=false checkout -q $sha }
    if ($Arm -eq "treatment") {
        foreach ($f in "ENGINE.md", "POLICIES.md") { Copy-Item -Force (Join-Path $treat $f) (Join-Path $clone ".harness\loop\$f") }
        Copy-Item -Force (Join-Path $treat "agents\*") (Join-Path $clone ".harness\loop\agents\")
        Copy-Item -Force (Join-Path $treat "bin\*") (Join-Path $clone ".harness\loop\bin\")
        Push-Location $clone
        try {
            & powershell -NoProfile -File ".harness/loop/bin/foreman-doc-scope.ps1" -Since run -Docs ($fx.docs -join ",") -Out ".harness/run/evidence/v-doc-scope.md" | Write-Host
            if ($LASTEXITCODE -ne 0) { throw "foreman-doc-scope failed in $clone" }
        } finally { Pop-Location }
    }
    New-Item -ItemType File -Force $lock | Out-Null
}

# ---------- prompt and system prompt ----------
if ($Arm -eq "control") {
    $promptFile = Join-Path $here $fx.control_prompt
    $agentFile = Join-Path $clone ".harness\loop\agents\$($fx.control_agent).md"
} else {
    $promptFile = Join-Path $here "prompts\treatment-$Fixture.txt"
    $agentFile = Join-Path $treat "agents\loop-reviewer.md"
}
$prompt = (Get-Content -Raw -Encoding UTF8 $promptFile).Replace("{{REPO}}", $clone)
$agent = Get-Content -Raw -Encoding UTF8 $agentFile
$agent = [regex]::Replace($agent, '(?s)^---.*?---\s*', '')
$sysFile = Join-Path $Work "sys-$Fixture-$Arm.md"
[System.IO.File]::WriteAllText($sysFile, $agent, (New-Object System.Text.UTF8Encoding($false)))

# ---------- run ----------
$outDir = Join-Path $Work "out"
New-Item -ItemType Directory -Force $outDir | Out-Null
$out = Join-Path $outDir "$Fixture-$Arm-$Rep.json"
$promptPath = Join-Path $Work "prompt-$Fixture-$Arm.txt"
[System.IO.File]::WriteAllText($promptPath, $prompt, (New-Object System.Text.UTF8Encoding($false)))

Push-Location $clone
try {
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $raw = Get-Content -Raw -Encoding UTF8 $promptPath | & claude -p --model $Model --effort $Effort `
        --system-prompt-file $sysFile --tools "Read,Glob,Grep" --allowedTools "Read,Glob,Grep" `
        --setting-sources "project,local" --strict-mcp-config --no-session-persistence `
        --output-format json 2>$null
    $ErrorActionPreference = $old
} finally { Pop-Location }
[System.IO.File]::WriteAllText($out, ($raw -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
try {
    $j = ($raw -join "`n") | ConvertFrom-Json
    Write-Host ("{0}-{1}-{2}: cost `${3:N2}, {4:N1} min, {5} turns, {6} chars" -f $Fixture, $Arm, $Rep, $j.total_cost_usd, ($j.duration_ms / 60000), $j.num_turns, $j.result.Length)
} catch { Write-Host "$Fixture-$Arm-${Rep}: output is not JSON; see $out" }
