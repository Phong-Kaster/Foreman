# foreman-compile.ps1 - the one command a Worker may run: compile its module's code and unit tests (ADR-044).
#
#   powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1 [-Module app] [-Variant Debug]
#
# It compiles and runs nothing: no test, no app, and no git of the Worker's choosing. The Iteration still builds and tests the
# combined tree once (ENGINE.md 6.7); this only lets a Worker see a compile error in seconds and fix it
# itself, instead of the Iteration reverting its work and re-dispatching it at the Capable tier.
#
# Earned by the Kanso A/B run, arm C, 2026-10-20: both Fast Workers that failed Phase 2 failed on what a
# compiler would have said at once - T-004's test lacked `import androidx.compose.ui.semantics.getOrNull`,
# and T-003's test compared 120 px with 48 dp. Decided by the human the same day: a compile check, and
# only that. Since 2026-11-13 it also runs Foreman-Knowledge's learned checks on what compiled (ADR-052).
#
# Other Workers may be editing other files at the same moment: an error in a file outside your Declared
# File Scope is theirs, not yours. Exit codes: the compiler's own (0 passed); when the code compiled,
# the knowledge check's own (ADR-052, below; 0 passed); 2 a malformed argument; 4 no compile check
# exists for this repository. The output's last line always says which check failed.
#
# It does read git, once the code compiles and only where Foreman-Knowledge's port is pinned: the
# knowledge check diffs the tree against HEAD to find the lines added. That is the port's own read,
# inside this script; the Worker's shell still runs nothing but this command.

param(
    [string]$Module = "app",
    [string]$Variant = "Debug"
)

$ErrorActionPreference = "Stop"

# Plain names only: these become one Gradle task path, never a command line of the caller's choosing.
if ($Module -notmatch '^[A-Za-z0-9_-]+(:[A-Za-z0-9_-]+)*$') { [Console]::Error.WriteLine("foreman-compile: -Module must be a plain module path such as app or core:imagecrop."); exit 2 }
if ($Variant -notmatch '^[A-Za-z0-9]+$') { [Console]::Error.WriteLine("foreman-compile: -Variant must be a plain variant name such as Debug."); exit 2 }

# The repository is the one this script lives in (.harness/loop/bin/), never the shell's working directory:
# Workers dispatched in parallel had their shell start in .harness/, where the Iteration's stood, and the
# relative path failed with exit 127 (Kanso A/B, arm D, 2026-10-21).
$repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
Set-Location -LiteralPath $repoRoot
$gradlew = Join-Path $repoRoot "gradlew.bat"
if (-not (Test-Path $gradlew)) {
    Write-Output "foreman-compile: no compile check for this repository (no gradlew.bat at its root). Report that you could not compile."
    exit 4
}

# compile<Variant>UnitTestKotlin compiles the module's own Kotlin first, then its unit tests.
$task = ":" + $Module + ":compile" + $Variant + "UnitTestKotlin"
$name = $repoRoot.ToLowerInvariant() -replace '[^a-z0-9]', '-'
$turn = New-Object System.Threading.Mutex($false, ("Local\foreman-compile-" + $name.Substring([Math]::Max(0, $name.Length - 180))))
$mine = $false
try { $mine = $turn.WaitOne([TimeSpan]::FromSeconds(360)) } catch [System.Threading.AbandonedMutexException] { $mine = $true }
$old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
try { $out = & $gradlew $task "--console=plain" "-q" 2>&1 } catch { $out = @("$_") } finally { if ($mine) { $turn.ReleaseMutex() } }
$code = $LASTEXITCODE
$ErrorActionPreference = $old

# Only what a Worker acts on: the errors, and Gradle's own verdict. Warnings would cost context and change nothing.
$keep = @($out | ForEach-Object { "$_" } | Where-Object { $_ -match '^(e: |.*error:|\* What went wrong|BUILD (SUCCESSFUL|FAILED))' })
$keep | Select-Object -First 40 | ForEach-Object { Write-Output $_ }
if ($keep.Count -gt 40) { Write-Output "... $($keep.Count - 40) more lines; fix the first errors and compile again." }

Write-Output "task: $task"
if ($code -ne 0) {
    Write-Output "foreman-compile: compile check FAILED (exit $code). Fix the errors in your own files and compile again."
    exit $code
}

# Code that compiles can still break a rule this repository or the organisation already learned. Where
# Foreman-Knowledge's port is pinned (ADR-051), its `check` runs every learned rule that has a check on
# the lines added since HEAD, and a violation fails this step like a compile error, so the Worker fixes
# it before the Reviewer sees it (ADR-052). Earned by the Foreman-Proving-Ground Calculator run,
# 2026-11-13: CalculatorKeypad.kt reached review with 5 trailing lambdas the organisation forbids.
# Without the port, or without a Python to run it, the step is the compile check alone, as before.
$port = Join-Path $repoRoot ".harness/org/skills/dream/scripts/knowledge.py"
if (Test-Path -LiteralPath $port -PathType Leaf) {
    # The port writes UTF-8; read it, and pass its lines on, as UTF-8 (a message quotes code with an ellipsis).
    try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    $ran = $true
    try { $check = @(& python -I ".harness/org/skills/dream/scripts/knowledge.py" check ".harness/knowledge" --org ".harness/org/entries" --repo "." 2>&1) } catch { $ran = $false; $check = @("$_") }
    $checkCode = $LASTEXITCODE
    $ErrorActionPreference = $old
    if (-not $ran) {
        Write-Output "foreman-compile: compile check passed. The knowledge check could not run (no python on this machine), so learned rules were not checked; say so in your report."
        exit 0
    }
    if ($checkCode -ne 0) {
        @($check | ForEach-Object { "$_" }) | Select-Object -First 40 | ForEach-Object { [Console]::Out.WriteLine($_) }
        if ($check.Count -gt 40) { Write-Output "... $($check.Count - 40) more lines; fix the first ones and compile again." }
        Write-Output "foreman-compile: knowledge check FAILED (exit $checkCode). The code compiles, but the lines above break a rule this repository or the organisation already learned. Fix them in your own files and compile again; a line in a file outside your Declared File Scope is another Worker's."
        exit $checkCode
    }
}
Write-Output "foreman-compile: compile check passed."
exit 0
