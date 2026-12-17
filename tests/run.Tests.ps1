<#
.SYNOPSIS
    Unit tests for .harness/loop/run.ps1's mechanics, using a fake `claude` stub so no real API calls,
    no nested-agent invocation, and no dependency on git ever happen.

.DESCRIPTION
    run.ps1 calls git for exactly one thing: verifying the repository has a base commit, because
    the engine branches from HEAD and checkpoints as commits (a fresh repo with everything still
    untracked failed deep inside bootstrap in the field). So a test repo is a real git repo with
    one commit -- everything else about git still belongs to the engine. The fake-claude.ps1 fixture
    (invoked via run.ps1's existing -ClaudeCommand seam) is driven by a queue file so each test can
    script exactly what "the engine" does on each iteration, deterministically.

    run.ps1 is always launched as a genuine child process (powershell -File ...), never dot-sourced
    or called in-process - its internal `exit N` calls would otherwise terminate the test runner
    itself instead of just ending the script.

.NOTES
    Run with: Invoke-Pester -Script @{ Path = 'tests/run.Tests.ps1' }
#>

$RepoRootDir = Split-Path -Parent $PSScriptRoot
$RunPs1 = Join-Path $RepoRootDir ".harness/loop/run.ps1"
$FakeClaude = Join-Path $PSScriptRoot "fixtures\fake-claude.ps1"

function New-TestRepo {
    param([switch]$WithoutEngineSpec, [switch]$WithoutCommit)
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) ("foreman-unit-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 12))
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    if (-not $WithoutEngineSpec) {
        New-Item -ItemType Directory -Path (Join-Path $dir ".harness/loop") -Force | Out-Null
        Set-Content -Path (Join-Path $dir ".harness/loop/ENGINE.md") -Value "# fake engine spec for tests"
    }
    # A real repository with a base commit: run.ps1 refuses to start without one, and refusing is
    # the behaviour under test in "run.ps1 prerequisites".
    Push-Location $dir
    try {
        & git init --quiet 2>$null | Out-Null
        if (-not $WithoutCommit) {
            Set-Content -Path (Join-Path $dir "seed.txt") -Value "base commit for the loop to branch from"
            & git add -A 2>$null | Out-Null
            & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "initial" 2>$null | Out-Null
        }
    } finally { Pop-Location }
    return $dir
}

# The page template the Runtime renders FOREMAN.html from (ADR-034), copied into a test repository.
function Copy-PageTemplate([string]$repo) {
    New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/templates") -Force | Out-Null
    Copy-Item (Join-Path $RepoRootDir ".harness/loop/templates/FOREMAN.template.html") (Join-Path $repo ".harness/loop/templates/")
}

function Set-FakeClaudeQueue {
    param([string]$TestRepo, [string[]]$Directives)
    $queueFile = Join-Path $TestRepo "queue.txt"
    Set-Content -Path $queueFile -Value $Directives
    $env:FAKE_CLAUDE_QUEUE = $queueFile
}

function Invoke-RunPs1 {
    # -NoDream unless a test asks for Dreaming: this machine may have the real dream skill installed,
    # and every other test scripts the engine's invocations one by one (ADR-054).
    param([string]$TestRepo, [string[]]$ExtraArgs = @(), [switch]$WithDream)
    Push-Location $TestRepo
    try {
        $dream = if ($WithDream) { @() } else { @("-NoDream") }
        $args = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $RunPs1, "-ClaudeCommand", $FakeClaude, "-QuietEngine") + $dream + $ExtraArgs
        & powershell @args | Out-Null
        return $LASTEXITCODE
    } finally {
        Pop-Location
    }
}

function Remove-TestRepo {
    param([string]$TestRepo)
    $leaf = Split-Path $TestRepo -Leaf
    Remove-Item -Path $TestRepo -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -Path (Join-Path $env:TEMP "loop-run-$leaf.lock") -Force -ErrorAction SilentlyContinue
    Remove-Item -Path (Join-Path $env:TEMP "loop-run-$leaf.log") -Force -ErrorAction SilentlyContinue
    Remove-Item -Path (Join-Path $env:TEMP "loop-run-$leaf.raw.jsonl") -Force -ErrorAction SilentlyContinue
    Remove-Item Env:\FAKE_CLAUDE_QUEUE -ErrorAction SilentlyContinue
    Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
    Remove-Item Env:\FAKE_CLAUDE_AGENTLOG -ErrorAction SilentlyContinue
    Remove-Item Env:\FAKE_CLAUDE_STDINLOG -ErrorAction SilentlyContinue
}

Describe "run.ps1 status reactions" {

    It "exits 0 (DONE) after CONTINUE, CONTINUE, DONE" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|step one", "CONTINUE|step two", "DONE|all good")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "exits 3 (ESCALATE) immediately when the engine asks a question" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("ESCALATE|need a decision")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5")
            $exit | Should Be 3
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "exits 4 (FAILED) when execution is broken" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("FAILED|environment broken")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5")
            $exit | Should Be 4
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "exits 5 (budget exhausted) when the engine never resolves within MaxIterations" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|a", "CONTINUE|b", "CONTINUE|c")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2")
            $exit | Should Be 5
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "exits 2 (watchdog) after MaxConsecutiveCrashes crashes in a row" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CRASH", "CRASH")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-MaxConsecutiveCrashes", "2", "-CrashBackoffSeconds", "0")
            $exit | Should Be 2
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 prerequisites" {

    It "exits 1 when the repository has no commit yet, without invoking the engine" {
        # Found in the field on a fresh Android repo where everything was still untracked: the
        # engine branches from HEAD and checkpoints as commits, so with no HEAD it failed deep
        # inside bootstrap where the cause was not obvious. Refused here instead.
        $repo = New-TestRepo -WithoutCommit
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|should never run")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5")
            $exit | Should Be 1
            (Test-Path (Join-Path $repo ".harness/run/STATUS.md")) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "exits 1 immediately when .harness/loop/ENGINE.md is missing, without invoking the engine" {
        $repo = New-TestRepo -WithoutEngineSpec
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|should never run")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5")
            $exit | Should Be 1
            (Test-Path (Join-Path $repo ".harness/run/STATUS.md")) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # Windows PowerShell 5.1 turns a native command's stderr into a terminating error under
    # ErrorActionPreference Stop, `2>$null` or not (ADR-037). Reproduced 2026-10-08: an origin/HEAD
    # pointing at a remote branch that is not there made `git rev-list --count origin/main..HEAD` print
    # an error, and the Runtime exited 1 before the first iteration.
    It "survives a git that prints an error, such as an origin/HEAD pointing at a missing branch" {
        $repo = New-TestRepo
        try {
            Push-Location $repo
            try { & git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main 2>$null | Out-Null } finally { Pop-Location }
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 quota bound (ADR-012)" {

    It "stops with exit 6 when the five-hour window is at or above the ceiling" {
        $repo = New-TestRepo
        try {
            # 95% > 90% ceiling. -NoQuotaWait makes the trip a stop rather than a sleep.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("QUOTA:95|CONTINUE|more work", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $exit | Should Be 6
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "stops on the seven-day window too, not only the five-hour one" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("QUOTA7:96|CONTINUE|more work", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $exit | Should Be 6
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "keeps going when utilization is below the ceiling" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("QUOTA:40|CONTINUE|fine", "DONE|all good")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "respects a custom ceiling" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("QUOTA:40|CONTINUE|fine", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait", "-QuotaStopPercent", "30")
            $exit | Should Be 6
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "treats a rejected invocation as a quota stop, NOT as a crash" {
        $repo = New-TestRepo
        try {
            # Three REJECTED in a row would trip the watchdog (exit 2) if they counted as crashes.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("REJECTED", "REJECTED", "REJECTED")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-MaxConsecutiveCrashes", "2", "-NoQuotaWait")
            $exit | Should Be 6
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "treats allowed_warning as a crash when the engine dies, NOT as a quota wait" {
        $repo = New-TestRepo
        try {
            # The trap this test exists for: the CLI has three statuses, and code that checks
            # "status is not allowed" classifies a merely-warned invocation as rejected, then
            # sleeps for hours instead of letting the Watchdog retry. Two warned crashes with a
            # crash limit of 2 must exit 2 (watchdog), never 6 (quota).
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("WARNCRASH", "WARNCRASH")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-MaxConsecutiveCrashes", "2")
            $exit | Should Be 2
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "stops on the CLI's own warning even when reported utilization is below the ceiling" {
        $repo = New-TestRepo
        try {
            # 50% is well under the 90% ceiling, but the CLI warned. It knows the true headroom;
            # the utilization figure available between iterations was measured before this
            # iteration spent anything. A real run went 40% -> 100% inside one iteration.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("WARNED|CONTINUE|more work", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $exit | Should Be 6
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "does not treat a seven-day warning below the ceiling as a five-hour trip" {
        $repo = New-TestRepo
        try {
            # Field run, 2026-09-24: five_hour 45%, seven_day 88%, CLI warning typed seven_day. The
            # Runtime slept until the five-hour reset, which could never clear a seven-day warning.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("WARNED7|CONTINUE|more work", "DONE|kept going")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "still stops on the seven-day window once it reaches the ceiling" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("WARNED7|CONTINUE|more work", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait", "-QuotaStopPercent", "85")
            $exit | Should Be 6
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "stops at the hour budget instead of sleeping past it for a quota reset" {
        $repo = New-TestRepo
        try {
            # QUOTA:95 trips the ceiling; its reset is ~2 s away, beyond a budget of ~0.4 s.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("QUOTA:95|CONTINUE|more work", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-MaxHours", "0.0001")
            $exit | Should Be 5
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "waits for the reset and then continues, instead of stopping" {
        $repo = New-TestRepo
        try {
            # The fixture sets resetsAt ~2s out, so the wait is real but short.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("REJECTED", "DONE|resumed after the wait")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "does not spend an iteration from the budget on a rejected invocation" {
        $repo = New-TestRepo
        try {
            # Budget of 1. The rejection must not consume it, or DONE would never be reached.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("REJECTED", "DONE|used the only budgeted iteration")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "1")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}


Describe "run.ps1 quota readings belong to one window and one account (ADR-057)" {

    # The run log a test reads before Remove-TestRepo deletes it.
    function Get-RunLogText([string]$repo) {
        $log = Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")
        if (Test-Path $log) { return (Get-Content $log -Raw) }
        return ""
    }

    # Photo-Edit-Toolbox PAD, 2026-11-25 12:56: the Runtime tripped on "five_hour at 99%" and set a wait
    # to 14:20 while the newest event read five_hour 20% in a window ending 16:00, under another
    # account. Replayed with the same shape: the 99% window, then the other one.
    It "does not trip on a peak from a window a newer event shows has been replaced" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:99@4800,85@90000|RLE:20@11000,80@500000,allowed_warning,seven_day|CONTINUE|more work", "DONE|kept going")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $text = Get-RunLogText $repo
            $exit | Should Be 0
            $text | Should Match 'quota: the five_hour window changed \(it reset, or another account is signed in\): was 99% until \S+ \S+, now 20% until'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # ADR-027's field event: a window went 40% -> 100% inside one Iteration. Within one window the peak
    # must survive a later, lower reading.
    It "keeps the peak of the same window when a later reading in it is lower" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:95@4800,10@90000|RLE:40@4800,10@90000|CONTINUE|more work", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $text = Get-RunLogText $repo
            $exit | Should Be 6
            $text | Should Match '=== Quota ceiling: five_hour at 95% \(peak of the period ending \S+ \S+; last reading 40% at \S+\)'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "lets a five-hour warning lapse with the window it was given in" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:50@4800,10@90000,allowed_warning,five_hour|RLE:5@9000,10@90000|CONTINUE|more work", "DONE|kept going")
            (Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")) | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "still trips on a five-hour warning in the window it was given in, and says so" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:50@4800,10@90000,allowed_warning,five_hour|RLE:52@4800,10@90000|CONTINUE|more work", "DONE|never reached")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $text = Get-RunLogText $repo
            $exit | Should Be 6
            $text | Should Match "below the ceiling, tripped by the CLI's five-hour warning"
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "ignores a peak whose window has already reset" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:95@-30,10@90000|CONTINUE|more work", "DONE|kept going")
            (Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")) | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # The CLI leaves out a window nobody has used this period (seen in the PAD raw log, 2026-11-19).
    # After an account switch, the old account's five-hour peak must not outlive the switch.
    It "drops a window the newer events no longer report once another window shows a new period" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:95@4800,10@90000|RLE:-@0,12@500000|CONTINUE|more work", "DONE|kept going")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait")
            $text = Get-RunLogText $repo
            $exit | Should Be 0
            $text | Should Match 'quota: the five_hour window is no longer reported \(was 95% until'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # Photo-Edit-Toolbox P1, 2026-11-18: after the owner's /login mid-run, a wait computed on the old
    # account's window kept the run idle while the new account had room.
    It "drops an Iteration's readings when the signed-in account changed during it" {
        $repo = New-TestRepo
        $account = Join-Path $repo "claude.json"
        try {
            Set-Content -Path $account -Value '{"oauthAccount":{"accountUuid":"account-a"}}' -Encoding ascii
            $env:FAKE_CLAUDE_ACCOUNT_FILE = $account
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:95@4800,10@90000|ACCOUNT:account-b|CONTINUE|more work", "DONE|kept going")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait", "-AccountFile", $account)
            $text = Get-RunLogText $repo
            $exit | Should Be 0
            $text | Should Match 'quota: the signed-in account changed during this Iteration'
            # The account is compared, never written to the log.
            $text | Should Not Match 'account-a|account-b'
        } finally { Remove-Item Env:\FAKE_CLAUDE_ACCOUNT_FILE -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
    }

    # Windows PowerShell's ConvertFrom-Json refuses keys that differ only in case, and ~/.claude.json
    # keys its projects by path ("D:/x" and "d:/x"). The account must still be found.
    It "finds the account in a settings file ConvertFrom-Json refuses" {
        $repo = New-TestRepo
        $account = Join-Path $repo "claude.json"
        try {
            Set-Content -Path $account -Value '{"projects":{"D:/x":{},"d:/x":{}},"oauthAccount":{"ccOnboardingFlags":{"a":1},"accountUuid":"account-a"}}' -Encoding ascii
            $env:FAKE_CLAUDE_ACCOUNT_FILE = $account
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:95@4800,10@90000|ACCOUNT:account-b|CONTINUE|more work", "DONE|kept going")
            (Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait", "-AccountFile", $account)) | Should Be 0
        } finally { Remove-Item Env:\FAKE_CLAUDE_ACCOUNT_FILE -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
    }

    It "keeps the readings when the account did not change" {
        $repo = New-TestRepo
        $account = Join-Path $repo "claude.json"
        try {
            Set-Content -Path $account -Value '{"oauthAccount":{"accountUuid":"account-a"}}' -Encoding ascii
            $env:FAKE_CLAUDE_ACCOUNT_FILE = $account
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:95@4800,10@90000|ACCOUNT:account-a|CONTINUE|more work", "DONE|never reached")
            (Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-NoQuotaWait", "-AccountFile", $account)) | Should Be 6
        } finally { Remove-Item Env:\FAKE_CLAUDE_ACCOUNT_FILE -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
    }

    It "ends a quota wait early when another account is signed in, and says why" {
        $repo = New-TestRepo
        $account = Join-Path $repo "claude.json"
        $job = $null
        try {
            Set-Content -Path $account -Value '{"oauthAccount":{"accountUuid":"account-a"}}' -Encoding ascii
            # The window resets 120 s out, so the wait would last about 150 s on its own.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("RLE:95@120,10@90000|CONTINUE|more work", "DONE|resumed on the new account")
            $job = Start-Job -ArgumentList $account -ScriptBlock {
                param($path)
                Start-Sleep -Seconds 12
                Set-Content -Path $path -Value '{"oauthAccount":{"accountUuid":"account-b"}}' -Encoding ascii
            }
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-AccountFile", $account)
            $sw.Stop()
            $text = Get-RunLogText $repo
            $exit | Should Be 0
            $text | Should Match 'Quota wait finished at \S+ \(the signed-in account changed\)'
            $sw.Elapsed.TotalSeconds | Should BeLessThan 90
        } finally {
            if ($job) { Remove-Job $job -Force -ErrorAction SilentlyContinue }
            Remove-TestRepo -TestRepo $repo
        }
    }
}

Describe "run.ps1 timeout bounds (ADR-012)" {

    It "kills a silent invocation on the idle bound and counts it as a crash" {
        $repo = New-TestRepo
        try {
            # Emits one event then goes quiet for 60s. Idle bound of 1 minute fires first.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("IDLE:60", "IDLE:60")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-MaxConsecutiveCrashes", "2", "-MaxIdleMinutes", "1")
            $exit | Should Be 2
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "does not kill an invocation that reports within the idle bound" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|quick", "DONE|quick")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-MaxIdleMinutes", "1")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # Kanso's Run 3, 2026-10-07: one Robolectric test spun for 35 minutes on a preview that never
    # settled; the iteration polled the build log, so the idle bound never fired, and the operator
    # ended the JVM by hand. Stand-ins carry a Gradle test worker's command line: one of this
    # repository, one of another project's, which must be left alone.
    It "ends a Gradle test worker of this repository that runs past its bound, and nobody else's" {
        $repo = New-TestRepo
        $mine = $null; $theirs = $null
        try {
            $marker = "-Dorg.gradle.internal.worker.tmpdir=$repo\app\build\tmp\testDebugUnitTest\work"
            $other = "-Dorg.gradle.internal.worker.tmpdir=D:\elsewhere\app\build\tmp\testDebugUnitTest\work"
            $mine = Start-Process cmd.exe -ArgumentList "/c ping -n 90 127.0.0.1 >nul & rem $marker" -WindowStyle Hidden -PassThru
            $theirs = Start-Process cmd.exe -ArgumentList "/c ping -n 90 127.0.0.1 >nul & rem $other" -WindowStyle Hidden -PassThru
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("LINGER|DONE|a test in the build never finishes")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-ResultGraceSeconds", "8", "-MaxTestWorkerMinutes", "0.02") | Should Be 0
            $mine.HasExited | Should Be $true
            $theirs.HasExited | Should Be $false
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match "test guard: ended Gradle test worker $($mine.Id) of this repository"
        } finally {
            foreach ($p in @($mine, $theirs)) { if ($p -and -not $p.HasExited) { & taskkill /PID $p.Id /T /F 2>$null | Out-Null } }
            Remove-TestRepo -TestRepo $repo
        }
    }

    # Kanso's Run 3, 2026-10-07: the engine's result came at 16:04:46, but a background shell it had
    # started sat on a malformed heredoc and kept its process alive. The Runtime would have waited
    # for the 20-minute idle bound before reading a status that was already written.
    It "ends an engine that reported its result but whose process lingers, and keeps its status" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("LINGER|DONE|reported, then a shell kept the process alive")
            $clock = [System.Diagnostics.Stopwatch]::StartNew()
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-ResultGraceSeconds", "3")
            $clock.Stop()
            $exit | Should Be 0
            ($clock.Elapsed.TotalSeconds -lt 120) | Should Be $true
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match 'Timeout \(after-result\) killed the engine process tree'
            $log | Should Match '=== Status: DONE ==='
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 engine invocation contract" {

    It "passes the engine spec by file, never as an inline argument" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "--append-system-prompt-file"
            # The spec BODY must never appear on the command line - only its path. The marker is
            # the test repo's spec content, not a phrase from the fixed prompt (PowerShell regex
            # is case-insensitive, and the prompt itself names the Execution Engine Specification).
            # By default the path is the Stage-cut copy in %TEMP% (ADR-046).
            $recorded | Should Match "loop-engine-[0-9a-f]{32}\.md"
            $recorded | Should Not Match "fake engine spec"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    # Kanso's Run 3, 2026-10-07: the engine process had the owner's phone-control MCP server and
    # browser server as children, and its init event listed 22 MCP servers - the owner's own, their
    # plugins' and their claude.ai connectors, Google Drive among them. Autonomous mode allows every
    # tool not on the Deny List. Measured on the real CLI the same day: --strict-mcp-config with no
    # --mcp-config leaves 0 servers and 0 MCP tools.
    It "gives the engine no MCP server of the person running it, in either Run Mode" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            try {
                $argLog = Join-Path $repo "args.txt"
                $env:FAKE_CLAUDE_ARGLOG = $argLog
                # Autonomous mode refuses to start without the Deny List (ADR-027).
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $recorded = Get-Content $argLog -Raw
                $recorded | Should Match "--strict-mcp-config"
                $recorded | Should Not Match "--mcp-config"
            } finally {
                Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
                Remove-TestRepo -TestRepo $repo
            }
        }
    }
}

Describe "run.ps1 tells the engine when the Iteration ends (ADR-059)" {

    # Photo-Edit-Toolbox P5, P6, P7 and P9: nine Iterations cut at the 90-minute cap after their tests had
    # gone green. The engine can persist in time only if it knows the deadline.
    It "names the Iteration's start and the time the hard cap ends it, in the prompt" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-MaxIterationMinutes", "75") | Out-Null
            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match 'This Iteration started at \d\d:\d\d and the Runtime ends it at \d\d:\d\d \(local time, 75 minutes\)'
            $m = [regex]::Match($recorded, 'started at (\d\d):(\d\d) and the Runtime ends it at (\d\d):(\d\d)')
            $start = [int]$m.Groups[1].Value * 60 + [int]$m.Groups[2].Value
            $end = [int]$m.Groups[3].Value * 60 + [int]$m.Groups[4].Value
            ((($end - $start) + 1440) % 1440) | Should Be 75
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "the build Stage's spec tells the engine to persist green work before the deadline" {
        $spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw
        $spec | Should Match 'The prompt names the time the Runtime ends this Iteration'
        $spec | Should Match 'With fewer than 30 minutes\s+left, do not start the step'
        $spec | Should Match 'a deferred review \(§6\.8\), that review is the Phase'
    }
}

Describe "A chain of follow-ups gets three tries, like a task (ADR-068)" {

    $LockHead = [ordered]@{
        "T-012" = @("# T-012 - Whole body $([char]0x203A) Lock head (core + sample switch)", "complete", "T-001, T-002", "-")
        "T-025" = @("# T-025 - Lock head follow-up (Phase 14 review)", "complete", "T-012", "T-012")
        "T-029" = @("# T-029 - Lock head: every caller passes every head, unseen far ear tested (Verifier gap, Phase 16 review MAJORs)", "complete", "T-025, T-027 (shares ``core/CHANGELOG.md``)", "T-025")
        "T-031" = @("# T-031 - Lock head box: bound unseen head points (Phase 21 review MAJOR, DoD 13)", "pending", "T-030 (shares ``BodyPin.kt`` and ``core/CHANGELOG.md``)", "T-029")
        "T-032" = @("# T-032 - Lock head box: floor on the reach of an unseen point (Phase 23 review MAJOR, DoD 13)", "pending", "T-031", "T-031")
    }

    function New-Task([string]$title, [string]$status, [string]$dependsOn, [string]$followUpOf) {
        return (@($title, "", "- **Status:** $status", "- **Depends on:** $dependsOn", "- **Follow-up of:** $followUpOf",
            "- **Blocked by decision:** none", "- **Attempts:** 0 / 3", "", "## Description", "", "Fix it.", "") -join "`r`n")
    }

    function Invoke-WithTasks($tasks) {
        $repo = New-TestRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value "- **DONE-candidate:** no"
            if ($null -ne $tasks) {
                $dir = Join-Path $repo ".harness/run/TASKS"
                New-Item -ItemType Directory -Path $dir -Force | Out-Null
                foreach ($id in $tasks.Keys) {
                    $t = $tasks[$id]
                    $text = if ($t -is [array]) { New-Task $t[0] $t[1] $t[2] $t[3] } else { $t }
                    [System.IO.File]::WriteAllText((Join-Path $dir "$id.md"), $text)
                }
            }
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2")
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log"))
            return @{ Exit = $exit; Prompt = (Get-Content $argLog -Raw); Log = @($log | Where-Object { $_ -match 'Follow-up limit' }) }
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    function Assert-NoNotice($run) {
        $run.Exit | Should Be 0
        $run.Prompt | Should Match 'This Iteration started at'
        $run.Prompt | Should Not Match 'Follow-up limit'
        $run.Log.Count | Should Be 0
    }

    It "names T-031, the third round of the Lock head chain, as the Verifier of P5 left it on 2026-12-01 19:23" {
        $tasks = [ordered]@{}
        foreach ($id in @("T-012", "T-025", "T-029", "T-031")) { $tasks[$id] = $LockHead[$id] }
        $run = Invoke-WithTasks $tasks
        $run.Exit | Should Be 0
        $run.Prompt | Should Match '\(local time, \d+ minutes\)\. Follow-up limit: do not run T-031 \(round 3 of the chain T-012, T-025, T-029, T-031\); settle it as ENGINE\.md section 8 says\.'
        $run.Log.Count | Should Be 1
        $run.Log[0] | Should Match 'T-031 \(round 3'
    }

    It "names every task past the limit when all five Lock head tasks exist, and none within it" {
        $run = Invoke-WithTasks $LockHead
        $run.Prompt | Should Match 'do not run T-031 \(round 3 of the chain T-012, T-025, T-029, T-031\) or T-032 \(round 4 of the chain T-012, T-025, T-029, T-031, T-032\);'
        $run.Log.Count | Should Be 1
    }

    It "says nothing at the second round, T-029" {
        $tasks = [ordered]@{ "T-012" = $LockHead["T-012"]; "T-025" = $LockHead["T-025"] }
        $tasks["T-029"] = @($LockHead["T-029"][0], "pending", $LockHead["T-029"][2], "T-025")
        Assert-NoNotice (Invoke-WithTasks $tasks)
    }

    It "counts the findings of one review as one round" {
        $tasks = [ordered]@{ "T-010" = @("# T-010 - Feature", "complete", "-", "-") }
        foreach ($n in 11..15) { $tasks["T-0$n"] = @("# T-0$n - Finding", "pending", "T-010", "T-010") }
        Assert-NoNotice (Invoke-WithTasks $tasks)
    }

    It "counts what a task corrects, not what it waits for: P9's T-024 to T-033" {
        $tasks = [ordered]@{
            "T-024" = @("# T-024 - Placement and preview equals Done", "complete-with-gaps (3 attempts used)", "T-008", "-")
            "T-026" = @("# T-026 - Text preview equals Done", "complete", "T-024", "T-024")
            "T-027" = @("# T-027 - DoD 15 strength and loupe preview", "complete", "T-024", "T-024")
            "T-028" = @("# T-028 - Layers sharp in the live preview again", "complete", "T-026, T-027", "T-026, T-027")
            "T-029" = @("# T-029 - Stickers panel: our own tile art", "complete", "T-028", "T-012, T-013")
            "T-030" = @("# T-030 - A dragged layer stays under the finger", "complete", "T-029", "T-004")
            "T-033" = @("# T-033 - Small layers: corner buttons and body drag both work (review of T-030)", "pending", "T-030", "T-030")
        }
        Assert-NoNotice (Invoke-WithTasks $tasks)
    }

    It "says nothing once the chain is finished, however it finished" {
        $tasks = [ordered]@{}
        foreach ($id in $LockHead.Keys) { $tasks[$id] = $LockHead[$id] }
        $tasks["T-031"] = @($LockHead["T-031"][0], "removed (recorded in ISSUES.md)", "-", "T-029")
        $tasks["T-032"] = @($LockHead["T-032"][0], "abandoned", "-", "T-031")
        Assert-NoNotice (Invoke-WithTasks $tasks)
    }

    It "survives a cycle, a task that follows itself and a parent with no file" {
        Assert-NoNotice (Invoke-WithTasks ([ordered]@{
            "T-001" = @("# T-001 - a", "pending", "-", "T-002")
            "T-002" = @("# T-002 - b", "pending", "-", "T-001")
            "T-003" = @("# T-003 - c", "pending", "-", "T-003")
            "T-004" = @("# T-004 - d", "pending", "-", "T-999")
        }))
    }

    It "reads the field through backticks and extra words, and not through a comment, a dash or a none" {
        $run = Invoke-WithTasks ([ordered]@{
            "T-001" = @("# T-001 - a", "complete", "-", "-   <!-- the task it corrects, T-004 -->")
            "T-002" = @("# T-002 - b", "complete", "-", "``T-001``")
            "T-003" = @("# T-003 - c", "complete", "-", "task ``T-002`` (Phase 3 review, MAJOR)")
            "T-004" = @("# T-004 - d", "in progress (attempt 1 failed)", "-", "T-003's fix, filed by the Verifier")
            "T-005" = @("# T-005 - e", "pending", "-", "- (planned; runs after T-003)")
            "T-006" = @("# T-006 - f", "pending", "-", "none (was T-003 only to serialise edits)")
            "T-007" = "# T-007 - g`r`n`r`n- **Status:** pending`r`n- **Depends on:** T-003`r`n`r`n## Description`r`n`r`nReview of T-003.`r`n"
            "T-008" = "# T-008 - h`r`n`r`n- **Status:** pending`r`n<!--`r`n- **Follow-up of:** T-003`r`n-->`r`n"
            "T-009" = @("# T-009 - i", "pending", "-", "<!-- the task it corrects, such as T-003 -->")
        })
        $run.Exit | Should Be 0
        $run.Prompt | Should Match 'Follow-up limit: do not run T-004 \(round 3 of the chain T-001, T-002, T-003, T-004\); settle'
        $run.Log.Count | Should Be 1
    }

    It "says nothing with no TASKS folder, with an empty one, and before the Bootstrap" {
        Assert-NoNotice (Invoke-WithTasks $null)
        Assert-NoNotice (Invoke-WithTasks ([ordered]@{}))
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Should Be 0
            (Get-Content $argLog -Raw) | Should Not Match 'Follow-up limit'
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "gives the build Stage the limit and the Verifier what it does with a gap past it" {
        $real = [System.IO.File]::ReadAllText((Join-Path $RepoRootDir ".harness/loop/ENGINE.md"))
        foreach ($case in @(@("no", $false), @("yes", $true))) {
            $repo = New-TestRepo
            $specLog = Join-Path $repo "specs.txt"
            try {
                [System.IO.File]::WriteAllText((Join-Path $repo ".harness/loop/ENGINE.md"), $real)
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
                Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value "- **DONE-candidate:** $($case[0])"
                $env:FAKE_CLAUDE_SPECLOG = $specLog
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "1") | Out-Null
                $spec = Get-Content $specLog -Raw
                $spec.Contains("A chain of follow-ups gets three tries in all, like a task") | Should Be $true
                $spec.Contains('A task the prompt names under "Follow-up limit" is not run') | Should Be $true
                $spec.Contains("A gap that would open a third round is not filed") | Should Be $case[1]
            } finally {
                Remove-Item Env:\FAKE_CLAUDE_SPECLOG -ErrorAction SilentlyContinue
                Remove-TestRepo -TestRepo $repo
            }
        }
    }

    It "has the field in the task template, a dash by default, and the pointer where the Reviewer's severities are" {
        $template = [System.IO.File]::ReadAllText((Join-Path $RepoRootDir ".harness/loop/templates/TASK.template.md"))
        [regex]::Replace($template, '(?s)<!--.*?-->', '') | Should Match '(?m)^- \*\*Follow-up of:\*\* -\s*$'
        $policies = [System.IO.File]::ReadAllText((Join-Path $RepoRootDir ".harness/loop/POLICIES.md"))
        $policies | Should Match '(?s)## Review Standards.*No finding on a task already two follow-ups deep becomes a task.*## User-Interface Defects'
    }
}

Describe "run.ps1 writes when its runner starts and when it exits (ADR-059)" {

    # P9, 2026-12-03: the runner's log ended at "waiting for quota reset" at 10:33 and the process was gone
    # at 11:03. Nothing in the log could tell a wait from a death.
    It "opens the log with the runner's PID and closes it with how the run ended" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|one", "DONE|two")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5") | Should Be 0
            $lines = @(Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) | Where-Object { $_.Trim() -ne "" })
            @($lines | Where-Object { $_ -match '^=== Runner started: PID \d+ ===' }).Count | Should Be 1
            $lines[$lines.Count - 1] | Should Match '^=== Runner exit: DONE \(PID \d+\) ==='
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "closes the log with the outcome on a stop the engine did not choose" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|one", "CONTINUE|two")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Should Be 5
            $lines = @(Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) | Where-Object { $_.Trim() -ne "" })
            $lines[$lines.Count - 1] | Should Match '^=== Runner exit: BUDGET \(PID \d+\) ===.*Iteration budget \(2\) exhausted'
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "The runtime copy never enters the consumer's history (ADR-060)" {

    # A consumer that does not track .harness/loop/, as every /foreman install leaves it.
    function New-UntrackedLoopRepo {
        $repo = New-TestRepo
        Push-Location $repo
        try {
            & git rm -r -q --cached .harness/loop 2>$null | Out-Null
            & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "untrack the runtime copy" 2>$null | Out-Null
        } finally { Pop-Location }
        return $repo
    }

    function Get-Exclude([string]$repo) {
        $file = Join-Path $repo ".git/info/exclude"
        if (Test-Path $file) { return @(Get-Content $file) } else { return @() }
    }

    function Get-TrackedLoop([string]$repo) {
        Push-Location $repo
        try { return @(& git ls-tree -r --name-only HEAD -- .harness/loop 2>$null) } finally { Pop-Location }
    }

    # Photo-Edit-Toolbox P7 (8f6e0f0) and P6 (019e638): a checkpoint staged with `git add -A` committed the
    # 41-file runtime copy, because nothing excluded it.
    It "excludes .harness/loop/ and .harness/org/ at launch, so a checkpoint leaves them out" {
        $repo = New-UntrackedLoopRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("COMMIT|CONTINUE|one", "DONE|two")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5") | Should Be 0
            $exclude = Get-Exclude $repo
            ($exclude -contains "/.harness/loop/") | Should Be $true
            ($exclude -contains "/.harness/org/") | Should Be $true
            (Get-TrackedLoop $repo).Count | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "stops FAILED when the runtime copy is committed anyway, before more commits pile on it" {
        $repo = New-UntrackedLoopRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("FORCEADD:.harness/loop/ENGINE.md|COMMIT|CONTINUE|forced", "DONE|must not be reached")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5") | Should Be 4
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match 'distributable guard: \.harness/loop/ committed in [0-9a-f]+ \(1 files\)'
            $log | Should Match '=== Runner exit: FAILED .*git rm -r --cached \.harness/loop'
            @(Get-Content (Join-Path $repo "queue.txt") | Where-Object { $_.Trim() -ne "" }).Count | Should Be 1
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # A worktree reads only the common .git/info/exclude; .git/worktrees/<name>/info/exclude is never read, so
    # an exclude written there did nothing (2026-12-03, planning the Proving Ground trial in a worktree).
    It "writes the exclude git reads, also from a worktree" {
        $repo = New-UntrackedLoopRepo
        $wt = Join-Path ([System.IO.Path]::GetTempPath()) ("foreman-wt-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 12))
        try {
            Push-Location $repo
            try { & git worktree add -q -b trial $wt 2>$null | Out-Null } finally { Pop-Location }
            New-Item -ItemType Directory -Path (Join-Path $wt ".harness/loop") -Force | Out-Null
            Set-Content -Path (Join-Path $wt ".harness/loop/ENGINE.md") -Value "# fake engine spec for tests"
            Set-FakeClaudeQueue -TestRepo $wt -Directives @("COMMIT|CONTINUE|one", "DONE|two")
            Invoke-RunPs1 -TestRepo $wt -ExtraArgs @("-MaxIterations", "5") | Should Be 0
            ((Get-Exclude $repo) -contains "/.harness/loop/") | Should Be $true
            (Get-TrackedLoop $wt).Count | Should Be 0
        } finally {
            Push-Location $repo
            try { & git worktree remove --force $wt 2>$null | Out-Null } finally { Pop-Location }
            Remove-TestRepo -TestRepo $wt
            Remove-TestRepo -TestRepo $repo
        }
    }

    # The Proving Ground commits the Foreman under test on its trial branch (f38b808, 36c42a9).
    It "leaves alone a repository that tracks .harness/loop/ on purpose" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("TOUCH:.harness/loop/ENGINE.md|COMMIT|CONTINUE|one", "DONE|two")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5") | Should Be 0
            ((Get-Exclude $repo) -contains "/.harness/loop/") | Should Be $false
            (Get-TrackedLoop $repo).Count | Should Be 1
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 engine stdin" {

    It 'hands the engine a FINITE stdin, so the npm shim cannot block draining it' {
        # The npm `claude` shim is a PowerShell script:
        #   if ($MyInvocation.ExpectingInput) { $input | & claude.exe $args } else { & claude.exe $args }
        # Redirecting stdout but not stdin leaves the child inheriting the Runtime's stdin. When
        # that is a pipe which never delivers and never closes -- exactly what it is when the
        # Runtime runs from a script or background task, which is how the Skill launches it --
        # draining $input blocks forever and claude.exe is never spawned at all. Measured in the
        # field: 11 minutes alive, 0.3s CPU, zero bytes on stdout AND stderr, no error.
        #
        # Note what is NOT asserted: that stdin is unredirected. With -RedirectStandardInput it is
        # redirected and ExpectingInput stays True. Finiteness is the property that matters.
        # A/B proof of the fix: without it the launch still hung at 45s; with it, 5.1s.
        #
        # -MaxIdleMinutes 1 so a regression fails in about a minute instead of hanging the suite.
        $repo = New-TestRepo
        try {
            $stdinLog = Join-Path $repo "stdin-verdict.txt"
            $env:FAKE_CLAUDE_STDINLOG = $stdinLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-MaxIdleMinutes", "1") | Out-Null

            (Get-Content $stdinLog -Raw).Trim() | Should Be "stdinItems=0"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_STDINLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }
}

Describe "run.ps1 agent definitions" {

    It "materializes the real agent definitions into .claude/agents before invoking" {
        $repo = New-TestRepo
        try {
            # The REAL definitions, not hand-written stand-ins. These were once passed as a
            # --agents JSON argument; the npm claude shim is itself a PowerShell script that
            # re-quotes its arguments, and PowerShell 5.1 mangles embedded double quotes at that
            # hop, so the CLI received unparsable JSON. Files avoid command-line quoting entirely.
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/agents") -Force | Out-Null
            Copy-Item -Path (Join-Path $RepoRootDir ".harness/loop/agents/*.md") -Destination (Join-Path $repo ".harness/loop/agents") -Force

            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $published = Join-Path $repo ".claude\agents"
            (Test-Path (Join-Path $published "loop-worker.md")) | Should Be $true
            (Test-Path (Join-Path $published "loop-reviewer.md")) | Should Be $true
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # ADR-044, 2026-10-20: the Worker has Bash for the compile check alone; foreman-subagent-shell.ps1
    # refuses it every other command, so "no git, no test" stays harness-enforced.
    It "publishes the Worker with Bash, and every command but the compile check is refused by the shell guard" {
        $repo = New-TestRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/agents") -Force | Out-Null
            Copy-Item -Path (Join-Path $RepoRootDir ".harness/loop/agents/*.md") -Destination (Join-Path $repo ".harness/loop/agents") -Force
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $worker = Get-Content (Join-Path $repo ".claude\agents\loop-worker.md") -Raw
            $toolLine = ($worker -split "`n" | Where-Object { $_ -match "^tools:" })
            $toolLine | Should Match "Bash"
            $toolLine | Should Match "Read"
            $guard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-subagent-shell.ps1"
            foreach ($c in @("git status", "./gradlew :app:testDebugUnitTest")) {
                $hook = @{ tool_name = "Bash"; agent_type = "loop-worker"; tool_input = @{ command = $c } } | ConvertTo-Json -Compress
                $null = $hook | & powershell -NoProfile -ExecutionPolicy Bypass -File $guard 2>$null
                $LASTEXITCODE | Should Be 2
            }
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "runs normally when no agent definitions are present" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 -PrdPath staging" {

    It "copies an existing source file onto PRD.md at the repo root" {
        $repo = New-TestRepo
        try {
            $source = Join-Path $repo "external-requirement.txt"
            Set-Content -Path $source -Value "write a hello world notification"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")

            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-PrdPath", $source)

            $exit | Should Be 0
            (Get-Content (Join-Path $repo "PRD.md") -Raw).Trim() | Should Be "write a hello world notification"
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "errors before invoking the engine when the PRD source does not exist" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|should never run")

            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-PrdPath", "does-not-exist.md")

            $exit | Should Be 1
            (Test-Path (Join-Path $repo ".harness/run/STATUS.md")) | Should Be $false
            (Test-Path (Join-Path $repo "PRD.md")) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "leaves an existing PRD.md untouched when -PrdPath is not given" {
        $repo = New-TestRepo
        try {
            Set-Content -Path (Join-Path $repo "PRD.md") -Value "original requirement text"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")

            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5")

            $exit | Should Be 0
            (Get-Content (Join-Path $repo "PRD.md") -Raw).Trim() | Should Be "original requirement text"
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 classifies a launch failure" {

    # feat/proactive-loop already separates a quota rejection from a Crash, and covers it above with
    # a real rate_limit_event rather than by matching text. What it does not separate is an
    # invocation that never STARTED: the exception is caught, downgraded to a warning, and then
    # counted as a Crash because no status file appeared. Three retries against a missing binary.

    It "exits 4 (FAILED) when the engine binary cannot be started, without burning the watchdog" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|must not be reached")
            Push-Location $repo
            try {
                $args = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $RunPs1,
                          "-ClaudeCommand", "claude-does-not-exist-on-this-machine",
                          "-QuietEngine", "-MaxIterations", "5", "-CrashBackoffSeconds", "0", "-LaunchRetrySeconds", "0")
                & powershell @args | Out-Null
                $exit = $LASTEXITCODE
            } finally { Pop-Location }

            # 4, not 2: the Watchdog's crash budget is never spent on it. A missing executable is waited
            # for within its own named budget (ADR-059) - three tries, each logged - and then fails. The
            # queued DONE must be untouched: no engine ever ran.
            $exit | Should Be 4
            $remaining = @(Get-Content (Join-Path $repo "queue.txt") | Where-Object { $_.Trim() -ne "" })
            $remaining.Count | Should Be 1
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            ([regex]::Matches($log, '=== Launch failed, executable missing: waiting 0 s for it to come back, try \d of 3 ===')).Count | Should Be 3
            $log | Should Match '=== Status: FAILED \(launch\) ==='
            $log | Should Not Match 'Crash detected'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # P7, 2026-12-02 05:12:44: a Claude Code self-update replaced the executable at the moment of a launch,
    # the run stopped FAILED (launch), and a launch a minute later worked. The stand-in here is an engine
    # whose file appears a few seconds after the first try.
    It "waits for an engine executable that comes back, and runs it" {
        $repo = New-TestRepo
        $job = $null
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ran once the executable was back")
            $late = Join-Path $repo "late-claude.ps1"
            $job = Start-Job -ScriptBlock { param($from, $to) Start-Sleep -Seconds 4; Copy-Item $from $to } -ArgumentList $FakeClaude, $late
            Push-Location $repo
            try {
                $args = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $RunPs1,
                          "-ClaudeCommand", $late, "-QuietEngine", "-NoDream", "-MaxIterations", "3",
                          "-LaunchRetries", "4", "-LaunchRetrySeconds", "2")
                & powershell @args | Out-Null
                $exit = $LASTEXITCODE
            } finally { Pop-Location }
            $exit | Should Be 0
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match '=== Launch failed, executable missing: waiting 2 s for it to come back, try 1 of 4 ==='
            $log | Should Match '=== Status: DONE ==='
            # The waits spend no iteration: the one that ran is Iteration 1.
            $log | Should Not Match '=== Iteration 2 / 3 ==='
        } finally {
            if ($job) { Remove-Job $job -Force -ErrorAction SilentlyContinue }
            Remove-TestRepo -TestRepo $repo
        }
    }
}

Describe "run.ps1 iteration budget survives a restart" {

    # $iteration was a `for`-loop variable, local to one process. ESCALATE, a Crash-limit and a
    # FAILED all exit the process expecting to be re-run, so the counter reset to 1 every time -
    # a run that escalated five times got 250 iterations, not 50. The fix counts commits already
    # on the branch instead, because ENGINE.md 6 requires every Iteration to end in exactly one.
    #
    # fake-claude never commits (it only writes STATUS.md), so three real commits are made here to
    # stand in for three iterations a PRIOR process already completed before exiting and being
    # re-run - exactly what a restart after ESCALATE or a Crash-limit looks like on disk.

    It "counts prior commits on the branch instead of restarting the budget at 1" {
        $repo = New-TestRepo
        try {
            Push-Location $repo
            try {
                # New-TestRepo's `git init` may name the initial branch "main" or "master"
                # depending on the machine's config - pin it to "main" so the base this run
                # branched from is known, the way run.ps1 itself resolves it.
                $initialBranch = (& git rev-parse --abbrev-ref HEAD).Trim()
                if ($initialBranch -ne "main") { & git branch -m $initialBranch main | Out-Null }
                & git checkout -b loop/restart-budget --quiet | Out-Null
                # The first checkpoint is the bootstrap: it adds DoD.md, which is where the count
                # of this run's iterations starts.
                New-Item -ItemType Directory -Force -Path (Join-Path $repo ".harness/run") | Out-Null
                Set-Content -Path (Join-Path $repo ".harness/run/DoD.md") -Value "# DoD"
                1..3 | ForEach-Object {
                    Set-Content -Path (Join-Path $repo "checkpoint-$_.txt") -Value "iteration $_"
                    & git add -A | Out-Null
                    & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "checkpoint $_" | Out-Null
                }
            } finally { Pop-Location }

            # Three iterations are already checkpointed. A fresh process with MaxIterations 4 must
            # resume at iteration 4, not iteration 1 - so exactly one more CONTINUE exhausts the
            # budget. Unfixed, this queue underruns instead (iteration 2 finds an empty queue,
            # which fake-claude treats as a Crash) and the run stops at exit 2, not exit 5.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|d")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "4")
            $exit | Should Be 5
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # Counting `main..HEAD` charged a new run for an earlier run's unmerged commits: Kanso's Run 8
    # started on Run 7's branch at "Iteration 26 / 50" (2026-10-14). A run's iterations start at the
    # commit that adds DoD.md, so these two build an earlier run on the branch first.

    It "does not charge a new run for an earlier unmerged run's commits" {
        $repo = New-TestRepo
        try {
            Push-Location $repo
            try {
                $initialBranch = (& git rev-parse --abbrev-ref HEAD).Trim()
                if ($initialBranch -ne "main") { & git branch -m $initialBranch main | Out-Null }
                & git checkout -b loop/earlier-run --quiet | Out-Null
                New-Item -ItemType Directory -Force -Path (Join-Path $repo ".harness/run") | Out-Null
                # The earlier run: bootstrap, four iterations, then its run folder cleared.
                Set-Content -Path (Join-Path $repo ".harness/run/DoD.md") -Value "# DoD, earlier run"
                1..5 | ForEach-Object {
                    Set-Content -Path (Join-Path $repo "earlier-$_.txt") -Value "earlier $_"
                    & git add -A | Out-Null
                    & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "earlier $_" | Out-Null
                }
                & git rm -r --quiet .harness/run | Out-Null
                & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "clear the earlier run" | Out-Null
                # The new run: its bootstrap and one more iteration.
                New-Item -ItemType Directory -Force -Path (Join-Path $repo ".harness/run") | Out-Null
                Set-Content -Path (Join-Path $repo ".harness/run/DoD.md") -Value "# DoD, new run"
                1..2 | ForEach-Object {
                    Set-Content -Path (Join-Path $repo "new-$_.txt") -Value "new $_"
                    & git add -A | Out-Null
                    & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "new $_" | Out-Null
                }
            } finally { Pop-Location }

            # Two iterations spent: with a budget of 4, iterations 3 and 4 run and the second ends
            # DONE. Unfixed, the eight commits since main already exceed the budget: exit 5.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|c", "DONE|d")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "4")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "starts at iteration 1 when the earlier run was cleared and the new one has not bootstrapped" {
        $repo = New-TestRepo
        try {
            Push-Location $repo
            try {
                $initialBranch = (& git rev-parse --abbrev-ref HEAD).Trim()
                if ($initialBranch -ne "main") { & git branch -m $initialBranch main | Out-Null }
                & git checkout -b loop/earlier-run --quiet | Out-Null
                New-Item -ItemType Directory -Force -Path (Join-Path $repo ".harness/run") | Out-Null
                Set-Content -Path (Join-Path $repo ".harness/run/DoD.md") -Value "# DoD, earlier run"
                1..3 | ForEach-Object {
                    Set-Content -Path (Join-Path $repo "earlier-$_.txt") -Value "earlier $_"
                    & git add -A | Out-Null
                    & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "earlier $_" | Out-Null
                }
                & git rm -r --quiet .harness/run | Out-Null
                & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "clear the earlier run" | Out-Null
            } finally { Pop-Location }

            # Unfixed, four commits since main exceed a budget of 2 before anything runs: exit 5.
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|a", "DONE|b")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "starts a fresh branch at iteration 1, same as today" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|a", "DONE|b")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2")
            $exit | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 protects the human's half of the Decision Queue" {

    # ESCALATION.md (the engine's questions) and DECISIONS.md (the human's answers) used to be one
    # file with two writers and no signal for when the second one could safely write - an answer
    # written the moment the file appeared was caught mid-write by the engine and logged as
    # "recording the partial decision." Splitting the files only holds if the engine truly cannot
    # write the human's half, and only a permission denial makes that mechanical rather than advisory.

    It "denies the engine Edit and Write on DECISIONS.md" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $recorded = (Get-Content $argLog -Raw)
            $recorded | Should Match "--settings"
            $settingsPath = ($recorded -split '--settings\s+')[1].Split(' ')[0].Trim()
            $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
            # `Should Contain` in this Pester version checks a FILE's content, not collection
            # membership - the plain `-contains` operator is the array-membership check here.
            ($settings.permissions.deny -contains "Edit(.harness/run/DECISIONS.md)") | Should Be $true
            ($settings.permissions.deny -contains "Write(.harness/run/DECISIONS.md)") | Should Be $true
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "provisions DECISIONS.md itself, since the engine that needs it cannot create what it cannot write" {
        $repo = New-TestRepo
        try {
            # ESCALATE, not DONE: the bootstrap DoD gate is what this provisioning exists for. This
            # test once used DONE for convenience, which pinned the defect of re-provisioning after
            # a Cleanup Commit (see "leaves no .harness/run/ behind a DONE").
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("ESCALATE|approve the DoD")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $decisionsFile = Join-Path $repo ".harness/run/DECISIONS.md"
            (Test-Path $decisionsFile) | Should Be $true
            (Get-Content $decisionsFile -Raw) | Should Match "DECISIONS"
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "does not touch an existing DECISIONS.md" {
        # A human may already have written an answer before this invocation - provisioning must
        # never overwrite it.
        $repo = New-TestRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/DECISIONS.md") -Value "## D-001`n`nApproved - ship it."
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            (Get-Content (Join-Path $repo ".harness/run/DECISIONS.md") -Raw) | Should Match "Approved - ship it."
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 pins the top-level Iteration's Model Tier" {

    # The tier map existed to route Workers, and nothing ever applied it to the Iteration itself:
    # --model was passed only when a human supplied -Model, so the Orchestrator - and the Verifier,
    # which POLICIES.md marks "Always Capable, no exception" - ran at whatever the CLI defaults to.
    # Measured on the Calendar-Note alarms run: 979 of 1,215 Orchestrator messages below Capable.

    function Set-TestModels {
        param([string]$TestRepo)
        $json = '{ "fast": { "model": "tier-fast" }, "capable": { "model": "tier-capable" } }'
        Set-Content -Path (Join-Path $TestRepo ".harness/loop/models.json") -Value $json
    }

    # Measured 2026-10-08: by default the engine loaded the operator's six plugins, 92 skills and a
    # SessionStart hook injecting their personal formatting rules; their effortLevel set the engine's.
    It "leaves the operator's own settings out, and takes each tier's effort from models.json" {
        $repo = New-TestRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value "- **Stage:** executing"
            Set-Content -Path (Join-Path $repo ".harness/loop/models.json") -Value '{ "fast": { "model": "tier-fast", "effort": "high" }, "capable": { "model": "tier-capable", "effort": "xhigh" } }'
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "--setting-sources project,local"
            $recorded | Should Match "--effort high"
            $recorded | Should Match "CLAUDE_CODE_DISABLE_AUTO_MEMORY=1"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "passes no effort when the tier names none, and ignores one that is not an effort level" {
        $repo = New-TestRepo
        try {
            Set-Content -Path (Join-Path $repo ".harness/loop/models.json") -Value '{ "fast": { "model": "tier-fast", "effort": "turbo" }, "capable": { "model": "tier-capable" } }'
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            (Get-Content $argLog -Raw) | Should Not Match "--effort"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    # Decided by the human, 2026-10-20: the plan is written at the Capable tier. Before, bootstrap
    # analysts ran Capable but the Iteration that authors DoD.md and PLAN.md from their proposals ran
    # Fast - on the Kanso A/B run the Capable bootstrap wrote 22 criteria against the Fast one's 17.
    It "dispatches the bootstrap Iteration, the one with no .harness/run/ yet, at the Capable tier" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "tier-capable"
            $recorded | Should Not Match "tier-fast"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    # Kanso A/B, routing arm, 2026-10-20: a Stage-based rule kept the first execution Iteration at the
    # Capable tier because STATE.md still read as below after the DoD was approved. The line is verbatim.
    It "returns to the Fast tier once bootstrap has created .harness/run/, whatever Stage still says" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value @(
                "- **Stage:** bootstrap (DoD approval pending, D-001)",
                "- **DONE-candidate:** no")
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "tier-fast"
            $recorded | Should Not Match "tier-capable"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "dispatches an ordinary iteration at the Fast tier from models.json" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value "- **Stage:** executing"
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "--model"
            $recorded | Should Match "tier-fast"
            $recorded | Should Not Match "tier-capable"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    # Kanso's Runs 1, 2 and 4 ended Autonomous runs through a PARTIAL-candidate (ENGINE.md 14.4), and
    # their final Verifier ran at the Fast tier (TELEMETRY.tsv: fast, sonnet) - the same Verifier.
    It "raises the Verifier iteration to Capable for a PARTIAL-candidate too, in the shape Kanso's STATE.md used" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value @(
                "- **DONE-candidate:** no",
                "- **PARTIAL-candidate:** yes (Autonomous mode, ENGINE 14.4): every task is complete, but two criteria need a person")
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "tier-capable"
            $recorded | Should Not Match "tier-fast"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    # Kanso A/B, arm main, 2026-10-20: the engine wrote the PARTIAL-candidate inside the DONE-candidate
    # line, with its reasons and no "yes". The Verifier iteration ran at the Fast tier (TELEMETRY.tsv:
    # 5, DONE_PARTIAL, fast, sonnet, $0.14). The line below is copied from that STATE.md.
    It "raises the Verifier iteration to Capable for a PARTIAL-candidate written inside the DONE-candidate line" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value @(
                "- **Stage:** executing",
                "- **DONE-candidate:** no (PARTIAL-candidate: criterion 14 red until Baselines are listed by path; criterion 11 unsigned)")
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "tier-capable"
            $recorded | Should Not Match "tier-fast"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "keeps the Fast tier when STATE.md records no PARTIAL-candidate" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value @(
                "- **DONE-candidate:** no",
                "- **PARTIAL-candidate:** no")
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "tier-fast"
            $recorded | Should Not Match "tier-capable"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "raises the Verifier iteration to Capable when STATE.md records a DONE-candidate" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            # The exact shape STATE.md uses in the field, bold markers and all.
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value "- **DONE-candidate:** yes, re-confirmed this iteration"
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "tier-capable"
            $recorded | Should Not Match "tier-fast"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "does not raise the tier when STATE.md says the run is NOT a DONE-candidate" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value "- **DONE-candidate:** no"
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            (Get-Content $argLog -Raw) | Should Match "tier-fast"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "lets an explicit -Model override the map, since a human overriding it is not it being ignored" {
        $repo = New-TestRepo
        try {
            Set-TestModels -TestRepo $repo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Model", "human-choice") | Out-Null

            $recorded = Get-Content $argLog -Raw
            $recorded | Should Match "human-choice"
            $recorded | Should Not Match "tier-fast"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "falls back to the CLI default when models.json is absent, rather than failing the run" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2")

            $code | Should Be 0
            (Get-Content $argLog -Raw) | Should Not Match "--model"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }
}

Describe "run.ps1 records what each iteration cost" {

    # run.ps1 measured every iteration's duration and printed it to the console with Write-Host, so
    # after the Calendar-Note run nothing on disk could say which iteration was slow or what any of
    # them cost. The first question asked of that run had to be answered by parsing a debug log out
    # of %TEMP% that survived only by luck.

    It "writes one row per iteration, with the columns needed to find the expensive one" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|working", "DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "4") | Out-Null

            $telemetry = Join-Path $repo ".harness/TELEMETRY.tsv"
            Test-Path $telemetry | Should Be $true
            $rows = @(Get-Content $telemetry)
            $rows[0] | Should Match "iteration"
            $rows[0] | Should Match "seconds"
            $rows[0] | Should Match "cost_usd"
            # header + one row per iteration
            $rows.Count | Should Be 3
            $rows[1] | Should Match "CONTINUE"
            $rows[2] | Should Match "DONE"
        } finally {
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "keeps the rows outside .harness/run/, which the Cleanup Commit deletes" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            Test-Path (Join-Path $repo ".harness/TELEMETRY.tsv") | Should Be $true
            Test-Path (Join-Path $repo ".harness/run/TELEMETRY.tsv") | Should Be $false
        } finally {
            Remove-TestRepo -TestRepo $repo
        }
    }
}

Describe "run.ps1 surfaces an ESCALATE to the human" {

    # ESCALATE stops the loop dead and the run waits on a human who has no idea they are being
    # waited on - about 46 minutes of pure idle across two decisions on the Calendar-Note run. The
    # page built for this, SUGGESTIONS.html's Escalate tab, was the engine's to regenerate and was
    # never regenerated once. The Runtime now renders the queue itself (ADR-034), so the page cannot
    # be stale; these pin that it shows what is pending, and only that.

    It "puts every pending decision on the Needs you tab, and leaves an answered one off" {
        $repo = New-TestRepo
        try {
            Copy-PageTemplate $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/ESCALATION.md") -Value @(
                "# DECISION QUEUE", "", "## D-001 - approve the Definition of Done", "", "- **Status:** pending", "",
                "### Question", "", "Approve it?", "", "---", "",
                "## D-002 - which database", "", "- **Status:** pending", "",
                "## D-003 - an old question", "", "- **Status:** archived")
            Set-Content -Path (Join-Path $repo ".harness/run/DECISIONS.md") -Value @("## D-002", "", "Room.")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("ESCALATE|question")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-NoOpenEscalation") | Should Be 3

            $html = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $html | Should Match 'id="D-001"'
            $html | Should Match 'Approve it\?'
            $html | Should Not Match 'id="D-002"'
            $html | Should Not Match 'id="D-003"'
            $html | Should Match 'data-default-tab="needs"'
            $html | Should Match 'class="count hot">1<'
            $log = Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")
            (Get-Content $log -Raw) | Should Match 'foreman page \(not opened\)'
        } finally {
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "counts the unticked checks an Autonomous run leaves for a person, not the ticked ones" {
        $repo = New-TestRepo
        try {
            Copy-PageTemplate $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/ISSUES.md") -Value @(
                "# ISSUES", "", "## Awaiting a person", "", "Tick these in DECISIONS.md.", "",
                "- [ ] **7 - Empty library.** Open the app with no music.",
                "- [x] **8 - Playing.** Already signed.",
                "- [ ] **9 - Lock screen.** Lock and wake the phone.", "", "## Assumptions", "", "- none")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $html | Should Match 'class="count hot">2<'
            $html | Should Match '<span class="box">'
            $html | Should Match '<span class="box done">'
        } finally {
            Remove-TestRepo -TestRepo $repo
        }
    }

    # The headings Kanso's engines actually wrote: Run 1 "## Awaiting a person (unsigned)", Run 3 a
    # "### Awaiting a person, Run 3" nested in another section. The page counted none of them.
    It "counts every Awaiting-a-person section as the engine titles it, and a nested one once" {
        $repo = New-TestRepo
        try {
            Copy-PageTemplate $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/ISSUES.md") -Value @(
                "# ISSUES", "", "## Awaiting a person (unsigned)", "",
                "- [ ] Run 1 12 - the splash, then Home",
                "- [ ] Run 1 19 - the accent follows the wallpaper", "",
                "## Awaiting a person", "",
                "- [ ] 5 Gallery scroll with 2,000 photos", "",
                "### Awaiting a person, Run 3", "",
                "- [ ] Run 3 10 - the app looks as it did after Run 2", "",
                "## Review notes recorded, not fixed", "", "- T-002: a probe class lives in main")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $html | Should Match 'class="count hot">4<'
            $html | Should Match 'the accent follows the wallpaper'
            $html | Should Match 'looks as it did after Run 2'
        } finally {
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "still exits 3 when the engine queued nothing it could name" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("ESCALATE|question")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-NoOpenEscalation") | Should Be 3
        } finally {
            Remove-TestRepo -TestRepo $repo
        }
    }
}

Describe "run.ps1 Run Mode switch (ADR-027)" {

    # The mode is how much authority the engine holds, so it lives where the engine cannot write it
    # and where the Skill can rewrite it mid-run without leaving a dirty tree the engine would revert
    # as crash debris (ENGINE.md 6.1): the git directory.

    function Get-ModeFile([string]$repo) { Join-Path $repo ".git/foreman-mode" }
    function Get-RunLogText([string]$repo) {
        Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
    }

    It "records -Mode Autonomous in the git directory and logs it on every iteration header" {
        $repo = New-TestRepo
        try {
            # Autonomous permissions compile from the real Deny List, as in any installed runtime.
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
            Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|a", "DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "3", "-Mode", "Autonomous") | Out-Null

            (Get-Content (Get-ModeFile $repo) -TotalCount 1).Trim() | Should Be "Autonomous"
            $headers = @((Get-RunLogText $repo) -split "`n" | Where-Object { $_ -match '=== Iteration' })
            $headers.Count | Should Be 2
            ($headers | Where-Object { $_ -notmatch 'mode Autonomous' }).Count | Should Be 0
            # Never inside the working tree: .harness/run/ existing before bootstrap would skip it.
            (Test-Path (Join-Path $repo ".harness/run/MODE")) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "starts a run that has not bootstrapped in Collaborative, whatever the previous run used" {
        $repo = New-TestRepo
        try {
            Set-Content -Path (Get-ModeFile $repo) -Value "Autonomous"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            (Get-Content (Get-ModeFile $repo) -TotalCount 1).Trim() | Should Be "Collaborative"
            (Get-RunLogText $repo) | Should Match 'mode Collaborative'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "keeps the mode of a run already in progress when relaunched without -Mode" {
        $repo = New-TestRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            # Autonomous permissions compile from the real Deny List, as in any installed runtime.
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
            Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/")
            Set-Content -Path (Get-ModeFile $repo) -Value "Autonomous"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            (Get-Content (Get-ModeFile $repo) -TotalCount 1).Trim() | Should Be "Autonomous"
            (Get-RunLogText $repo) | Should Match 'mode Autonomous'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "picks up a mode switch written mid-run at the next iteration, without being overwritten by -Mode" {
        $repo = New-TestRepo
        try {
            # Autonomous permissions compile from the real Deny List, as in any installed runtime.
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
            Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("SETMODE:Autonomous|CONTINUE|a", "CONTINUE|b", "DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "4", "-Mode", "Collaborative") | Out-Null

            $log = Get-RunLogText $repo
            $log | Should Match 'mode switched: Collaborative -> Autonomous'
            $headers = @($log -split "`n" | Where-Object { $_ -match '=== Iteration' })
            $headers[0] | Should Match 'mode Collaborative'
            $headers[1] | Should Match 'mode Autonomous'
            $headers[2] | Should Match 'mode Autonomous'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "denies the engine Edit and Write on the mode file" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $recorded = (Get-Content $argLog -Raw)
            $settingsPath = ($recorded -split '--settings\s+')[1].Split(' ')[0].Trim()
            $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
            ($settings.permissions.deny -contains "Edit(.git/foreman-mode)") | Should Be $true
            ($settings.permissions.deny -contains "Write(.git/foreman-mode)") | Should Be $true
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "refuses a mode it does not know" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Mode", "Yolo")
            $code | Should Not Be 0
            (Test-Path (Get-ModeFile $repo)) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "run.ps1 dirties the tree with DECISIONS.md, and ENGINE.md 6.1 knows it" {

    # The Runtime provisions DECISIONS.md AFTER the bootstrap Iteration has committed (the directory
    # does not exist before it), so the Iteration after bootstrap always enters on a dirty tree - and
    # ENGINE.md 6.1 used to read any dirty tree as crash debris to salvage or revert. The same holds
    # after every answer the human writes. This pins both halves: the dirt is real, and the spec
    # names it as never-debris.

    It "leaves only Runtime-written files as the dirt the next Iteration finds after a bootstrap checkpoint" {
        $repo = New-TestRepo
        try {
            $statusLog = Join-Path $env:TEMP ("foreman-status-" + (Split-Path $repo -Leaf) + ".txt")
            $env:FAKE_CLAUDE_GITSTATUSLOG = $statusLog
            # The queue file lives outside the repo so it is not itself dirt.
            $queue = Join-Path $env:TEMP ("foreman-queue-" + (Split-Path $repo -Leaf) + ".txt")
            Set-Content -Path $queue -Value @("COMMIT|CONTINUE|bootstrap", "DONE|ok")
            $env:FAKE_CLAUDE_QUEUE = $queue
            Push-Location $repo
            try {
                & powershell -NoProfile -ExecutionPolicy Bypass -File $RunPs1 -ClaudeCommand $FakeClaude -QuietEngine -MaxIterations 3 | Out-Null
            } finally { Pop-Location }

            # DECISIONS.md is provisioned after the bootstrap commit (ADR-025) and TELEMETRY.tsv gains a
            # row after every Iteration (ADR-029): both are Runtime writes the engine must commit, never
            # crash debris. Anything else here would be dirt ENGINE.md 6.1 does not account for.
            $dirt = @(((Get-Content $statusLog)[1] -replace '^entry: ', '') -split ';' | Where-Object { $_ })
            ($dirt -contains "?? .harness/run/DECISIONS.md") | Should Be $true
            @($dirt | Where-Object { $_ -notin @("?? .harness/run/DECISIONS.md", "?? .harness/TELEMETRY.tsv", " M .harness/TELEMETRY.tsv") }).Count | Should Be 0
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_GITSTATUSLOG -ErrorAction SilentlyContinue
            Remove-Item $statusLog, $queue -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "has ENGINE.md 6.1 exempt DECISIONS.md and TELEMETRY.tsv from crash-debris recovery" {
        $spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw
        $recover = ($spec -split '## 6\.1 Recover')[1].Split([string[]]@('## 6.2'), 'None')[0]
        $recover | Should Match 'never debris'
        $recover | Should Match 'DECISIONS\.md'
        $recover | Should Match 'TELEMETRY\.tsv'
    }
}

Describe "Recovery Wrappers (ENGINE.md 14.3, ADR-027)" {

    # Autonomous mode lets the engine take destructive actions only through these wrappers, on the
    # promise that each one is captured first and can be put back. These tests hold them to that:
    # perform the action, then run the recorded restore command and check the original is back.

    $BinDir = Join-Path $RepoRootDir ".harness/loop/bin"

    function Invoke-Wrapper([string]$repo, [string]$name, [string[]]$wrapperArgs) {
        Push-Location $repo
        try {
            & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $BinDir $name) @wrapperArgs 2>&1 | Out-Null
            return $LASTEXITCODE
        } finally { Pop-Location }
    }
    function Get-RestoreCommands([string]$repo) {
        # The leading comma stops PowerShell unrolling a one-element array into a bare string.
        return ,@(Get-Content (Join-Path $repo ".harness/run/RECOVERY.md") | Where-Object { $_ -match '^- \*\*Restore:\*\* `(.+)`$' } | ForEach-Object { $Matches[1] })
    }

    It "trash moves a path outside the repo into .harness/trash and its restore command brings it back" {
        $repo = New-TestRepo
        $outside = Join-Path $env:TEMP ("foreman-outside-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        try {
            New-Item -ItemType Directory -Path (Join-Path $outside "sub") -Force | Out-Null
            Set-Content -Path (Join-Path $outside "sub/data.txt") -Value "precious"

            Invoke-Wrapper $repo "foreman-trash.ps1" @("-Path", $outside) | Should Be 0
            (Test-Path $outside) | Should Be $false

            $restore = Get-RestoreCommands $repo
            $restore.Count | Should Be 1
            Invoke-Expression $restore[0]
            (Get-Content (Join-Path $outside "sub/data.txt")) | Should Be "precious"
        } finally {
            Remove-Item $outside -Recurse -Force -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "trash keeps the captured copy out of git and out of the dirty tree" {
        $repo = New-TestRepo
        $outside = Join-Path $env:TEMP ("foreman-outside-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        try {
            Set-Content -Path $outside -Value "x"
            Invoke-Wrapper $repo "foreman-trash.ps1" @("-Path", $outside) | Should Be 0
            Push-Location $repo
            try { $dirty = @(& git status --porcelain --untracked-files=all) } finally { Pop-Location }
            # Only the ledger is new; the trash is excluded through .git/info/exclude.
            ($dirty | Where-Object { $_ -match 'trash' }).Count | Should Be 0
            ($dirty -join ';') | Should Match 'RECOVERY\.md'
        } finally {
            Remove-Item $outside -Force -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "trash refuses the repository itself and a drive root" {
        $repo = New-TestRepo
        try {
            Invoke-Wrapper $repo "foreman-trash.ps1" @("-Path", $repo) | Should Not Be 0
            Invoke-Wrapper $repo "foreman-trash.ps1" @("-Path", "C:\") | Should Not Be 0
            (Test-Path (Join-Path $repo "seed.txt")) | Should Be $true
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "snapshot captures a file whose restore command undoes a later overwrite" {
        $repo = New-TestRepo
        try {
            $db = Join-Path $repo "notes.db"
            Set-Content -Path $db -Value "original rows"
            Invoke-Wrapper $repo "foreman-snapshot.ps1" @("-Path", $db) | Should Be 0
            Set-Content -Path $db -Value "dropped"

            Invoke-Expression (Get-RestoreCommands $repo)[0]
            (Get-Content $db) | Should Be "original rows"
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "push refuses any branch that is not a Loop Branch" {
        $repo = New-TestRepo
        try {
            Invoke-Wrapper $repo "foreman-push.ps1" @() | Should Not Be 0
            (Test-Path (Join-Path $repo ".harness/run/RECOVERY.md")) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "push records the remote's previous SHA, and its restore command puts the remote back" {
        $repo = New-TestRepo
        $remote = Join-Path $env:TEMP ("foreman-remote-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        try {
            & git init --bare --quiet $remote 2>$null | Out-Null
            Push-Location $repo
            try {
                & git remote add origin $remote
                & git checkout --quiet -b loop/demo 2>$null
                & git push --quiet origin HEAD:refs/heads/loop/demo 2>$null
                $first = (& git rev-parse HEAD).Trim()
                Set-Content -Path "more.txt" -Value "phase 1"
                & git add -A; & git -c user.email=t@l -c user.name=t commit --quiet -m "phase 1"
            } finally { Pop-Location }

            Invoke-Wrapper $repo "foreman-push.ps1" @() | Should Be 0
            Push-Location $repo
            try {
                ((& git ls-remote origin refs/heads/loop/demo) -split '\s+')[0] | Should Not Be $first
                Invoke-Expression (Get-RestoreCommands $repo)[0] 2>$null
                ((& git ls-remote origin refs/heads/loop/demo) -split '\s+')[0] | Should Be $first
            } finally { Pop-Location }
        } finally {
            Remove-Item $remote -Recurse -Force -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }
}

Describe "Gradle stop wrapper (ADR-063)" {

    # Photo-Edit-Toolbox P5: a Gradle run the engine stopped kept its JVMs, they held classes.jar, and
    # the run failed for a person. The wrapper stops what serves this repository and nothing else.
    # Real Gradle is not needed: a copy of powershell.exe named java.exe, whose command line carries
    # the marker a client, worker or daemon has, is what the wrapper sees. One fake holds the file; a
    # daemon "serving another project" listens on loopback for another fake.

    $Wrapper = Join-Path $RepoRootDir ".harness/loop/bin/foreman-stop-gradle.ps1"
    $FakeDir = Join-Path ([System.IO.Path]::GetTempPath()) ("foreman-fakejava-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    New-Item -ItemType Directory -Path $FakeDir -Force | Out-Null
    $FakeJava = Join-Path $FakeDir "java.exe"
    Copy-Item (Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe") $FakeJava

    function Start-FakeJava([string]$body, [string]$marker) {
        return Start-Process -FilePath $FakeJava -ArgumentList @('-NoProfile', '-Command', "`"$body # $marker`"") -PassThru -WindowStyle Hidden
    }
    function Test-Alive($p) { return [bool](Get-Process -Id $p.Id -ErrorAction SilentlyContinue) }
    function Invoke-StopGradle([string]$repo, [string[]]$wrapperArgs) {
        $ErrorActionPreference = 'Continue'
        Push-Location $repo
        try {
            $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $Wrapper @wrapperArgs 2>&1 | Out-String
            return @{ Code = $LASTEXITCODE; Out = $out }
        } finally { Pop-Location }
    }
    function Wait-Until([scriptblock]$condition) {
        for ($i = 0; $i -lt 60 -and -not (& $condition); $i++) { Start-Sleep -Milliseconds 250 }
    }
    function New-HeldJar([string]$repo) {
        $jar = Join-Path $repo "core\build\classes.jar"
        New-Item -ItemType Directory -Path (Split-Path $jar) -Force | Out-Null
        Set-Content -Path $jar -Value "x"
        return $jar
    }

    It "stops this repository's client and worker, and leaves a sibling worktree's and another project's alone" {
        $repo = New-TestRepo
        $sibling = "$repo-wt"
        New-Item -ItemType Directory -Path $sibling -Force | Out-Null
        $fakes = @()
        try {
            $client = Start-FakeJava 'Start-Sleep 120' ("-Xmx64m -jar " + ("$repo\gradle\wrapper\gradle-wrapper.jar" -replace '\\', '/'))
            $worker = Start-FakeJava 'Start-Sleep 120' "-Dorg.gradle.internal.worker.tmpdir=$repo\core\build\tmp\testDebugUnitTest\work"
            $siblingClient = Start-FakeJava 'Start-Sleep 120' ("-jar " + ("$sibling\gradle\wrapper\gradle-wrapper.jar" -replace '\\', '/'))
            $otherWorker = Start-FakeJava 'Start-Sleep 120' "-Dorg.gradle.internal.worker.tmpdir=$sibling\app\build\tmp\test\work"
            $fakes = @($client, $worker, $siblingClient, $otherWorker)
            Start-Sleep -Seconds 2

            $r = Invoke-StopGradle $repo @()
            $r.Code | Should Be 0
            Test-Alive $client | Should Be $false
            Test-Alive $worker | Should Be $false
            Test-Alive $siblingClient | Should Be $true
            Test-Alive $otherWorker | Should Be $true
            $r.Out | Should Match ([regex]::Escape("Gradle client of $repo"))
        } finally {
            $fakes | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
            Remove-Item $sibling -Recurse -Force -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "frees a file a daemon with no other client holds, by stopping that daemon" {
        $repo = New-TestRepo
        $daemon = $null
        try {
            $jar = New-HeldJar $repo
            $daemon = Start-FakeJava "`$f=[IO.File]::Open('$jar','Open','Read','None'); Start-Sleep 120" 'org.gradle.launcher.daemon.bootstrap.GradleDaemon 9.6.0'
            Wait-Until { try { $h = [IO.File]::Open($jar, 'Open', 'ReadWrite', 'None'); $h.Close(); $false } catch { $true } }

            $r = Invoke-StopGradle $repo @('-Path', 'core/build/classes.jar')
            $r.Code | Should Be 0
            Test-Alive $daemon | Should Be $false
            $r.Out | Should Match 'Released'
        } finally {
            if ($daemon) { Stop-Process -Id $daemon.Id -Force -ErrorAction SilentlyContinue }
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "leaves a daemon that also serves another project's client running, names that client, and exits 1" {
        $repo = New-TestRepo
        $sibling = "$repo-wt"
        $fakes = @()
        try {
            $jar = New-HeldJar $repo
            $port = 47000 + (Get-Random -Maximum 2000)
            $daemon = Start-FakeJava "`$f=[IO.File]::Open('$jar','Open','Read','None'); `$l=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$port); `$l.Start(); `$c=`$l.AcceptTcpClient(); Start-Sleep 120" 'org.gradle.launcher.daemon.bootstrap.GradleDaemon 9.6.0'
            $foreign = Start-FakeJava "while (-not `$c) { try { `$c=[Net.Sockets.TcpClient]::new('127.0.0.1',$port) } catch { Start-Sleep -Milliseconds 300 } }; Start-Sleep 120" ("-jar " + ("$sibling\gradle\wrapper\gradle-wrapper.jar" -replace '\\', '/'))
            $fakes = @($daemon, $foreign)
            Wait-Until { @(Get-NetTCPConnection -ErrorAction SilentlyContinue | Where-Object { $_.RemotePort -eq $port -and $_.OwningProcess -eq $foreign.Id }).Count -gt 0 }

            $r = Invoke-StopGradle $repo @('-Path', 'core/build/classes.jar')
            $r.Code | Should Be 1
            Test-Alive $daemon | Should Be $true
            Test-Alive $foreign | Should Be $true
            $r.Out | Should Match 'also serving'
            $r.Out | Should Match ([regex]::Escape("Gradle client of $sibling"))
        } finally {
            $fakes | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "names a holder that is not Gradle, leaves it running, and exits 1" {
        $repo = New-TestRepo
        $editor = $null
        try {
            $jar = New-HeldJar $repo
            $editor = Start-Process powershell -ArgumentList @('-NoProfile', '-Command', "`"`$f=[IO.File]::Open('$jar','Open','Read','None'); Start-Sleep 120`"") -PassThru -WindowStyle Hidden
            Wait-Until { try { $h = [IO.File]::Open($jar, 'Open', 'ReadWrite', 'None'); $h.Close(); $false } catch { $true } }

            $r = Invoke-StopGradle $repo @('-Path', 'core/build/classes.jar')
            $r.Code | Should Be 1
            Test-Alive $editor | Should Be $true
            $r.Out | Should Match 'not a Gradle process'
        } finally {
            if ($editor) { Stop-Process -Id $editor.Id -Force -ErrorAction SilentlyContinue }
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "refuses a path outside the repository before stopping anything" {
        $repo = New-TestRepo
        $outside = Join-Path $env:TEMP ("foreman-outside-" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".jar")
        $client = $null
        try {
            Set-Content -Path $outside -Value "y"
            $client = Start-FakeJava 'Start-Sleep 120' ("-jar " + ("$repo\gradle\wrapper\gradle-wrapper.jar" -replace '\\', '/'))
            Start-Sleep -Seconds 2

            $r = Invoke-StopGradle $repo @('-Path', $outside)
            $r.Code | Should Be 1
            Test-Alive $client | Should Be $true
        } finally {
            if ($client) { Stop-Process -Id $client.Id -Force -ErrorAction SilentlyContinue }
            Remove-Item $outside -Force -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "is granted in the baseline ledger and named in POLICIES.md, and nothing grants --stop" {
        $ledger = Get-Content (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") -Raw | ConvertFrom-Json
        $allow = @($ledger.entries | ForEach-Object { $_.allow })
        ($allow -contains "Bash(powershell -NoProfile -File .harness/loop/bin/foreman-stop-gradle.ps1*)") | Should Be $true
        @($allow | Where-Object { $_ -match '--stop' }).Count | Should Be 0
        $policies = Get-Content (Join-Path $RepoRootDir ".harness/loop/POLICIES.md") -Raw
        $policies | Should Match 'foreman-stop-gradle\.ps1'
    }

    Remove-Item $FakeDir -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "Gradle run guard (ADR-067)" {

    $GuardBin = Join-Path $RepoRootDir ".harness/loop/bin"
    $FakeDir = Join-Path ([System.IO.Path]::GetTempPath()) ("foreman-fakejava-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    New-Item -ItemType Directory -Path $FakeDir -Force | Out-Null
    $FakeJava = Join-Path $FakeDir "java.exe"
    Copy-Item (Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe") $FakeJava

    function New-GuardedRepo {
        $repo = (Get-Item (New-TestRepo)).FullName
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/bin") -Force | Out-Null
        Copy-Item (Join-Path $GuardBin "*.ps1") (Join-Path $repo ".harness/loop/bin")
        return $repo
    }
    function Get-ClaimPath([string]$repo) {
        $name = $repo.ToLowerInvariant() -replace '[^a-z0-9]', '-'
        return Join-Path ([System.IO.Path]::GetTempPath()) ("foreman-gradle-" + $name.Substring([Math]::Max(0, $name.Length - 100)) + ".claim")
    }
    function Remove-GuardedRepo([string]$repo, [object[]]$fakes) {
        $fakes | Where-Object { $_ } | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
        Remove-Item (Get-ClaimPath $repo) -Force -ErrorAction SilentlyContinue
        Remove-TestRepo -TestRepo $repo
    }
    function Start-FakeGradle([string]$marker) {
        $p = Start-Process -FilePath $FakeJava -ArgumentList @('-NoProfile', '-Command', "`"Start-Sleep 180 # $marker`"") -PassThru -WindowStyle Hidden
        for ($i = 0; $i -lt 40 -and -not (Get-CimInstance Win32_Process -Filter "ProcessId=$($p.Id)").CommandLine; $i++) { Start-Sleep -Milliseconds 100 }
        return $p
    }
    function Start-FakeClient([string]$repo, [string]$tasks = ":core:testDebugUnitTest") {
        return Start-FakeGradle ("-Xmx64m -jar " + ($repo -replace '\\', '/') + "/gradle/wrapper/gradle-wrapper.jar $tasks")
    }
    function New-HookInput([string]$repo, [string]$command, [string]$agent = "") {
        $hook = @{ hook_event_name = "PreToolUse"; tool_name = "Bash"; tool_input = @{ command = $command }; cwd = $repo }
        if ($agent) { $hook.agent_type = $agent }
        return ($hook | ConvertTo-Json -Depth 4 -Compress)
    }
    function Invoke-GradleGuard([string]$repo, [string]$command, [string]$agent = "", [switch]$KeepClaim) {
        $ErrorActionPreference = 'Continue'
        if (-not $KeepClaim) { Remove-Item (Get-ClaimPath $repo) -Force -ErrorAction SilentlyContinue }
        $errFile = [System.IO.Path]::GetTempFileName()
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            $null = (New-HookInput $repo $command $agent) | & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo ".harness/loop/bin/foreman-gradle-guard.ps1") 2> $errFile
            return [pscustomobject]@{ Exit = $LASTEXITCODE; Err = ((Get-Content $errFile -Raw) -replace '\s+', ' '); Seconds = $watch.Elapsed.TotalSeconds }
        } finally { Remove-Item $errFile -Force -ErrorAction SilentlyContinue }
    }
    function Start-GradleGuard([string]$repo, [string]$command) {
        $in = Join-Path $FakeDir ([guid]::NewGuid().ToString("N") + ".json")
        [System.IO.File]::WriteAllText($in, (New-HookInput $repo $command))
        $p = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $repo ".harness/loop/bin/foreman-gradle-guard.ps1")) -RedirectStandardInput $in -RedirectStandardError "$in.err" -PassThru -WindowStyle Hidden
        $null = $p.Handle
        return $p
    }

    It "refuses the relaunch of Photo-Edit-Toolbox P6: a script started again after its detached first start was reported completed" {
        $repo = New-GuardedRepo
        $unix = $repo -replace '\\', '/'
        $script = "foreman-time-" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".sh"
        $client = $null
        $body = @('#!/bin/bash', '# usage: time.sh label', "cd $unix", 'L=$1', 'S=$(date +%s)',
            'timeout 1500 ./gradlew :core:cleanTestDebugUnitTest :sample:cleanTestDebugUnitTest :core:testDebugUnitTest :sample:testDebugUnitTest --no-build-cache > .harness/run/evidence/$L.txt 2>&1',
            'echo "exit=$? seconds=$(( $(date +%s)-S ))" >> .harness/run/evidence/$L.txt') -join "`n"
        $first = "cd $unix && mkdir -p .harness/run/evidence && cat > /tmp/$script <<'E'`n$body`nE`nchmod +x /tmp/$script; (/tmp/$script t001-before-1; /tmp/$script t001-before-2) > /dev/null 2>&1 &`necho started"
        $second = "/tmp/$script t001-before-1; /tmp/$script t001-before-2; tail -3 $unix/.harness/run/evidence/t001-before-*.txt"
        try {
            (Invoke-GradleGuard $repo $first).Exit | Should Be 0
            (Test-Path (Get-ClaimPath $repo)) | Should Be $true
            [System.IO.File]::WriteAllText((Join-Path ([System.IO.Path]::GetTempPath()) $script), $body)
            $client = Start-FakeClient $repo ":core:cleanTestDebugUnitTest :core:testDebugUnitTest --no-build-cache"

            $r = Invoke-GradleGuard $repo $second
            $r.Exit | Should Be 2
            $r.Err | Should Match "PID $($client.Id) "
            $r.Err | Should Match 'started \d\d:\d\d:\d\d, \d+ min \d\d s ago'
            $r.Err | Should Match ':core:cleanTestDebugUnitTest :core:testDebugUnitTest --no-build-cache'
            $r.Err | Should Match 'Wait for that run to end'
            $r.Err | Should Match 'foreman-stop-gradle\.ps1'

            Stop-Process -Id $client.Id -Force; $client.WaitForExit()
            (Invoke-GradleGuard $repo $second).Exit | Should Be 0
        } finally {
            Remove-Item (Join-Path ([System.IO.Path]::GetTempPath()) $script) -Force -ErrorAction SilentlyContinue
            Remove-GuardedRepo $repo @($client)
        }
    }

    It "lets one of two starts in the same moment through, and refuses the other once the first one's client appears" {
        $repo = New-GuardedRepo
        $client = $null; $hooks = @()
        try {
            $hooks = @((Start-GradleGuard $repo './gradlew :core:testDebugUnitTest'), (Start-GradleGuard $repo './gradlew :sample:testDebugUnitTest'))
            for ($i = 0; $i -lt 100 -and @($hooks | Where-Object { $_.HasExited }).Count -eq 0; $i++) { Start-Sleep -Milliseconds 100 }
            $done = @($hooks | Where-Object { $_.HasExited })
            $done.Count | Should Be 1
            $done[0].ExitCode | Should Be 0
            $waiting = @($hooks | Where-Object { $_.Id -ne $done[0].Id })[0]
            $waiting.WaitForExit(2500) | Should Be $false
            $client = Start-FakeClient $repo
            $waiting.WaitForExit(20000) | Should Be $true
            $waiting.ExitCode | Should Be 2
        } finally { Remove-GuardedRepo $repo (@($client) + $hooks) }
    }

    It "never refuses for a claim alone: a fresh one costs a bounded wait, a stale, future or unreadable one costs nothing" {
        $repo = New-GuardedRepo
        try {
            $claim = Get-ClaimPath $repo
            Set-Content -Path $claim -Value ([DateTime]::UtcNow.AddSeconds(2).Ticks) -NoNewline -Encoding ascii
            Start-Sleep -Seconds 2
            $fresh = Invoke-GradleGuard $repo './gradlew help' -KeepClaim
            $fresh.Exit | Should Be 0
            ($fresh.Seconds -gt 5) | Should Be $true
            ($fresh.Seconds -lt 20) | Should Be $true
            foreach ($content in @("$([DateTime]::UtcNow.AddMinutes(-5).Ticks)", "$([DateTime]::UtcNow.AddHours(3).Ticks)", "not a number", "")) {
                Set-Content -Path $claim -Value $content -NoNewline -Encoding ascii
                $r = Invoke-GradleGuard $repo './gradlew help' -KeepClaim
                $r.Exit | Should Be 0
                ($r.Seconds -lt 5) | Should Be $true
            }
        } finally { Remove-GuardedRepo $repo @() }
    }

    It "reads a Gradle start behind cd, assignments, wrappers, shells, groups, loops and Foreman's own wrapper" {
        $repo = New-GuardedRepo
        $client = $null
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo "core") -Force | Out-Null
            Set-Content -Path (Join-Path $repo "check.sh") -Value "# don't run twice`ncd core`n../gradlew test"
            $client = Start-FakeClient $repo
            foreach ($c in @(
                './gradlew test', 'gradlew.bat test', 'gradle test', 'cd core && ../gradlew :core:test 2>&1 | tail -20',
                'HOST_RENDER=all ./gradlew test > a.txt 2>&1', 'timeout 1500 ./gradlew test', 'time ./gradlew test', 'nohup ./gradlew test > /dev/null 2>&1 &',
                'bash -c "./gradlew test" > a.txt 2>&1', 'sh ./gradlew test', 'cmd //c "gradlew.bat test"', 'powershell -NoProfile -Command "./gradlew test"',
                '(./gradlew test > a.txt 2>&1; echo done >> a.txt) &', '{ ./gradlew test; echo $?; } > a.txt 2>&1',
                'for p in a b; do ./gradlew $p; done', 'if ! ./gradlew test; then echo red; fi', 'run() { ./gradlew $1; }; run test',
                'out=$(./gradlew test 2>&1)', 'bash check.sh', './check.sh', 'source ./check.sh',
                'powershell -NoProfile -File .harness/loop/bin/foreman-record-baselines.ps1 -Module app',
                "git status`n./gradlew \`n  test")) {
                "$c -> $((Invoke-GradleGuard $repo $c).Exit)" | Should Be "$c -> 2"
            }
        } finally { Remove-GuardedRepo $repo @($client) }
    }

    It "never refuses text that only names gradlew, nor a call that builds nothing" {
        $repo = New-GuardedRepo
        $client = $null
        try {
            $client = Start-FakeClient $repo
            foreach ($c in @(
                'grep -rn "./gradlew test" docs', 'echo "./gradlew a & ./gradlew b"', 'ls -la ./gradlew; cat gradlew | head', 'chmod +x gradlew',
                './gradlew --version', './gradlew --status | grep BUSY', './gradlew help --help', 'which gradle', 'git log --oneline # ./gradlew test',
                'echo x; # then run; ./gradlew test',
                'git commit -m "loop(T-1): run ./gradlew test; ./gradlew lint"',
                "git commit -F - <<'EOF'`nloop(T-1): x`n`n./gradlew :core:testDebugUnitTest`nEOF",
                "git commit -m `"`$(cat <<'EOF'`nloop(T-1): don't say `"x`" (ADR-1)`n./gradlew test`nrun ``./gradlew a`` & ``./gradlew b```nEOF`n)`"",
                "cat > run.sh <<'EOF'`n./gradlew test`nEOF",
                'bash -n run.sh', 'powershell -NoProfile -File .harness/loop/bin/foreman-stop-gradle.ps1',
                'grep -c "BUILD SUCCESSFUL" .harness/run/evidence/gradle.txt')) {
                "$c -> $((Invoke-GradleGuard $repo $c).Exit)" | Should Be "$c -> 0"
            }
        } finally { Remove-GuardedRepo $repo @($client) }
    }

    It "refuses one command that starts two Gradle runs at once, and allows the same runs one after the other" {
        $repo = New-GuardedRepo
        try {
            foreach ($c in @(
                './gradlew a & ./gradlew b', './gradlew a > a.txt 2>&1 & ./gradlew b > b.txt 2>&1 & wait',
                '(./gradlew a; echo a) & sleep 5; ./gradlew b', 'for t in a b; do ./gradlew $t & done; wait', 'bash -c "./gradlew a & ./gradlew b"',
                'run() { ./gradlew $1; }; run a & run b', 'cd core && ../gradlew a & ./gradlew b')) {
                $r = Invoke-GradleGuard $repo $c
                "$c -> $($r.Exit)" | Should Be "$c -> 2"
                $r.Err | Should Match 'one after the other'
            }
            foreach ($c in @(
                './gradlew a && ./gradlew b', './gradlew a; ./gradlew b', './gradlew a 2>&1 | tail -5; ./gradlew b &> b.txt', "./gradlew a`n./gradlew b",
                './gradlew a & wait; ./gradlew b', 'for t in a b; do ./gradlew $t; done', '(./gradlew a; ./gradlew b) > x.txt 2>&1 &', './gradlew a & tail -f a.txt')) {
                "$c -> $((Invoke-GradleGuard $repo $c).Exit)" | Should Be "$c -> 0"
            }
        } finally { Remove-GuardedRepo $repo @() }
    }

    It "ignores another project's client, a sibling worktree's whose path starts the same, and a command that builds elsewhere" {
        $repo = New-GuardedRepo
        $fakes = @()
        try {
            $fakes = @((Start-FakeClient "$repo-wt"), (Start-FakeClient "D:\Other\App"), (Start-FakeGradle "-Dorg.gradle.internal.worker.tmpdir=$repo-wt\core\build\tmp\test\work"))
            (Invoke-GradleGuard $repo './gradlew test').Exit | Should Be 0
            $fakes += Start-FakeClient $repo
            (Invoke-GradleGuard $repo './gradlew test').Exit | Should Be 2
            $wt = "$repo-wt" -replace '\\', '/'
            foreach ($c in @("cd $wt && ./gradlew test", "$wt/gradlew test", "./gradlew -p $wt test")) {
                "$c -> $((Invoke-GradleGuard $repo $c).Exit)" | Should Be "$c -> 0"
            }
        } finally { Remove-GuardedRepo $repo $fakes }
    }

    It "counts a test worker with no client, and the client gradlew.bat starts with a doubled separator, which the stop wrapper now ends too" {
        $repo = New-GuardedRepo
        $fakes = @()
        try {
            $worker = Start-FakeGradle "-Dorg.gradle.internal.worker.tmpdir=$repo\core\build\tmp\testDebugUnitTest\work"
            $fakes = @($worker)
            $r = Invoke-GradleGuard $repo './gradlew test'
            $r.Exit | Should Be 2
            $r.Err | Should Match 'Gradle worker in '
            Stop-Process -Id $worker.Id -Force; $worker.WaitForExit()

            $client = Start-FakeGradle "-jar $repo\\gradle\wrapper\gradle-wrapper.jar :app:compileDebugUnitTestKotlin"
            $fakes += $client
            $r = Invoke-GradleGuard $repo './gradlew test'
            $r.Exit | Should Be 2
            $r.Err | Should Match ([regex]::Escape("(Gradle client of $repo)"))
            Push-Location $repo
            try { & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo ".harness/loop/bin/foreman-stop-gradle.ps1") | Out-Null } finally { Pop-Location }
            [bool](Get-Process -Id $client.Id -ErrorAction SilentlyContinue) | Should Be $false
        } finally { Remove-GuardedRepo $repo $fakes }
    }

    It "lets through a command that first stops the old run or waits for it, a subagent's compile check, and a call it cannot read" {
        $repo = New-GuardedRepo
        $client = $null
        try {
            $client = Start-FakeClient $repo
            foreach ($c in @(
                'powershell -NoProfile -File .harness/loop/bin/foreman-stop-gradle.ps1; ./gradlew test',
                'until grep -q "seconds=" a.txt; do sleep 10; done; ./gradlew test')) {
                "$c -> $((Invoke-GradleGuard $repo $c).Exit)" | Should Be "$c -> 0"
            }
            (Invoke-GradleGuard $repo './gradlew test; until grep -q x a.txt; do sleep 1; done').Exit | Should Be 2
            (Invoke-GradleGuard $repo 'powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1 -Module app' 'loop-worker').Exit | Should Be 0
            $null = 'not json ./gradlew test' | & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo ".harness/loop/bin/foreman-gradle-guard.ps1") 2>$null
            $LASTEXITCODE | Should Be 0
        } finally { Remove-GuardedRepo $repo @($client) }
    }

    It "is wired on Bash in both Run Modes, after the subagent shell guard" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            try {
                $argLog = Join-Path $repo "args.txt"
                $env:FAKE_CLAUDE_ARGLOG = $argLog
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                $commands = @($settings.hooks.PreToolUse | Where-Object { $_.matcher -eq "Bash" } | ForEach-Object { $_.hooks } | ForEach-Object { $_.command })
                @($commands | Where-Object { $_ -match 'bin/foreman-gradle-guard\.ps1' }).Count | Should Be 1
                $commands[0] | Should Match 'foreman-subagent-shell\.ps1'
            } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
        }
    }

    It "leaves the Android guard refusing when the file both guards read commands with is missing" {
        $repo = New-GuardedRepo
        try {
            Remove-Item (Join-Path $repo ".harness/loop/bin/bash-common.ps1")
            $null = (New-HookInput $repo 'adb reboot') | & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo ".harness/loop/bin/foreman-android-guard.ps1") 2>$null
            $LASTEXITCODE | Should Be 2
            (Invoke-GradleGuard $repo './gradlew test').Exit | Should Be 0
        } finally { Remove-GuardedRepo $repo @() }
    }

    Remove-Item $FakeDir -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "run.ps1 in Autonomous mode (ADR-027)" {

    function Get-CompiledSettings([string]$argLog) {
        $recorded = (Get-Content $argLog -Raw)
        $settingsPath = ($recorded -split '--settings\s+')[1].Split(' ')[0].Trim()
        return (Get-Content $settingsPath -Raw | ConvertFrom-Json)
    }
    function Copy-RealBaseline([string]$repo) {
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
        Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
    }
    function Copy-ReportTemplate([string]$repo) { Copy-PageTemplate $repo }

    It "tells the engine its mode in the prompt, never in the system prompt" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Copy-RealBaseline $repo
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", "Autonomous") | Out-Null
            (Get-Content $argLog -Raw) | Should Match "Run Mode: Autonomous\."
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "compiles every tool as allowed, the Deny List and the immutable rules as denied" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Copy-RealBaseline $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/knowledge") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/knowledge/capabilities.json") -Value '{"entries":[{"intent":"repo-specific denial","deny":["Bash(./deploy.sh*)"]}]}'
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", "Autonomous") | Out-Null

            $settings = Get-CompiledSettings $argLog
            ($settings.permissions.allow -contains "Bash") | Should Be $true
            ($settings.permissions.deny -contains "Bash(git push*)") | Should Be $true
            ($settings.permissions.deny -contains "Bash(npm publish*)") | Should Be $true
            ($settings.permissions.deny -contains "Bash(./deploy.sh*)") | Should Be $true
            ($settings.permissions.deny -contains "Write(.harness/loop/**)") | Should Be $true
            ($settings.permissions.deny -contains "Write(.git/foreman-mode)") | Should Be $true
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "leaves Collaborative permissions exactly as the ledgers say" {
        $repo = New-TestRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Copy-RealBaseline $repo
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null

            $settings = Get-CompiledSettings $argLog
            ($settings.permissions.allow -contains "Bash") | Should Be $false
            ($settings.permissions.allow -contains "Bash(git status*)") | Should Be $true
            ($settings.permissions.deny -contains "Bash(npm publish*)") | Should Be $false
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "ends DONE_PARTIAL with exit 7 and a page that git never sees" {
        $repo = New-TestRepo
        try {
            Copy-RealBaseline $repo; Copy-ReportTemplate $repo
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE_PARTIAL|two criteria await a person")
            $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", "Autonomous")
            $code | Should Be 7

            $report = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $report | Should Match 'DONE_PARTIAL'
            $report | Should Match 'two criteria await a person'
            $report | Should Not Match '\{\{'
            Push-Location $repo
            try { (@(& git status --porcelain) -join ';') | Should Not Match 'FOREMAN' } finally { Pop-Location }
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "renders the ledgers into the report, HTML-escaped" {
        $repo = New-TestRepo
        try {
            Copy-RealBaseline $repo; Copy-ReportTemplate $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            $tick = [char]96
            Set-Content -Path (Join-Path $repo ".harness/run/ASSUMPTIONS.md") -Value @("# ASSUMPTIONS", "", "## A-001 - chose Room over SQLDelight", "", "- **Tier:** 2", ("- **Revert:** " + $tick + "git revert abc123" + $tick), "", "Evil <script>alert(1)</script> text")
            Set-Content -Path (Join-Path $repo ".harness/run/RECOVERY.md") -Value @("# RECOVERY", "", "## R-001 - deleted", "", "## R-002 - pushed loop/x")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", "Autonomous") | Out-Null

            $report = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $report | Should Match 'A-001 - chose Room over SQLDelight'
            $report | Should Match '<code>git revert abc123</code>'
            $report | Should Match '&lt;script&gt;'
            $report | Should Not Match '<script>alert'
            $report | Should Match '<dd>1</dd>'
            $report | Should Match '<dd>2</dd>'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "reads DoD.md from history once the Cleanup Commit has removed .harness/run/" {
        $repo = New-TestRepo
        try {
            Copy-RealBaseline $repo; Copy-ReportTemplate $repo
            Push-Location $repo
            try {
                New-Item -ItemType Directory -Path ".harness/run" -Force | Out-Null
                Set-Content -Path ".harness/run/DoD.md" -Value "criterion 7: notes survive a restart"
                & git add -A; & git -c user.email=t@l -c user.name=t commit --quiet -m "phase"
                & git rm -r --quiet .harness/run; & git -c user.email=t@l -c user.name=t commit --quiet -m "cleanup"
            } finally { Pop-Location }
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|verified")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", "Autonomous") | Out-Null

            (Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8) | Should Match 'criterion 7: notes survive a restart'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "backs off past the crash limit instead of stopping" {
        $repo = New-TestRepo
        try {
            Copy-RealBaseline $repo
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CRASH", "CRASH", "CRASH", "DONE|recovered")
            $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "6", "-MaxConsecutiveCrashes", "2", "-CrashBackoffSeconds", "0", "-Mode", "Autonomous")
            $code | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "still stops at the crash limit in Collaborative mode" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CRASH", "CRASH", "CRASH", "DONE|recovered")
            $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "6", "-MaxConsecutiveCrashes", "2", "-CrashBackoffSeconds", "0")
            $code | Should Be 2
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "stops at the hour budget with exit 5 and still writes the page" {
        $repo = New-TestRepo
        try {
            Copy-RealBaseline $repo; Copy-ReportTemplate $repo
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CONTINUE|a", "CONTINUE|b", "CONTINUE|c")
            $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "5", "-MaxHours", "0.00001", "-Mode", "Autonomous")
            $code | Should Be 5
            (Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8) | Should Match 'Hour budget'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "fails cleanly, instead of falling back to Collaborative, when the Deny List is missing" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", "Autonomous")
            $code | Should Be 4
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "writes the page in Collaborative mode too, without the Autonomous warning, and removes the pages it replaced" {
        $repo = New-TestRepo
        try {
            Copy-ReportTemplate $repo
            # Pages the Runtime used to write, excluded from git: left in place they would be read as current.
            Set-Content -Path (Join-Path $repo "RUN-REPORT.html") -Value "<html>an old report</html>"
            Set-Content -Path (Join-Path $repo "DOD.html") -Value "<html>an old checklist</html>"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            $html = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $html | Should Match 'class="warn collaborative"'
            $html | Should Match 'data-default-tab="run"'
            $html | Should Not Match '\{\{'
            (Test-Path (Join-Path $repo "RUN-REPORT.html")) | Should Be $false
            (Test-Path (Join-Path $repo "DOD.html")) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "The spec asks what the PRD makes unnecessary (ADR-028)" {

    # Calendar-Note loop/music-player, 2026-09-24: a music player built on a pristine skeleton kept
    # its Home and Setting screens, a posts API, a weather API and location / exact-alarm permissions -
    # 61 of 99 Kotlin files unreachable from the feature - because every DoD criterion asserted that
    # something existed and none asserted that something was gone. These pin the four places that
    # now ask the question, so a later edit cannot quietly drop one.

    $Spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw
    $Policies = Get-Content (Join-Path $RepoRootDir ".harness/loop/POLICIES.md") -Raw
    $Reviewer = Get-Content (Join-Path $RepoRootDir ".harness/loop/agents/loop-reviewer.md") -Raw
    $DodTemplate = Get-Content (Join-Path $RepoRootDir ".harness/loop/templates/DoD.template.md") -Raw

    It "has bootstrap classify the repository as a template or a product" {
        $bootstrap = ($Spec -split '# 5\. Bootstrap Iteration')[1].Split([string[]]@('# 6. The Iteration'), 'None')[0]
        $bootstrap | Should Match '\*\*template\*\*'
        $bootstrap | Should Match '\*\*product\*\*'
    }

    It "has bootstrap put a Removals section of absence criteria in the DoD" {
        $bootstrap = ($Spec -split '# 5\. Bootstrap Iteration')[1].Split([string[]]@('# 6. The Iteration'), 'None')[0]
        $bootstrap | Should Match 'Removals section'
        $bootstrap | Should Match 'absence'
        $DodTemplate | Should Match '## Removals'
    }

    It "never lets an Autonomous run settle whether a feature stays as an Assumption" {
        $autonomous = ($Spec -split '## 14\.1 Decisions become assumptions')[1].Split([string[]]@('## 14.2'), 'None')[0]
        $autonomous | Should Match 'never an Assumption'
    }

    It "treats dead code as a review finding, in the policy and in the reviewer it is handed to" {
        $Policies | Should Match 'Dead code is a finding'
        $Reviewer | Should Match 'Dead code'
    }
}

Describe "run.ps1 leaves no .harness/run/ behind a DONE" {

    # Calendar-Note, twice: after b5691ce and after bb00487 (loop/music-player-v2, 2026-09-25) the
    # Cleanup Commit removed .harness/run/, the engine then wrote STATUS.md - its last act, which
    # recreates the directory - and the Runtime, having read DONE and deleted STATUS.md, called
    # Ensure-DecisionsFile, found the directory and copied the template back in. The branch that
    # should have been merge-ready had an untracked .harness/run/DECISIONS.md, and ENGINE.md 5 reads
    # "no .harness/run/" as the signal to bootstrap, so the next goal on the branch was told the
    # opposite. The fake engine below does exactly that last act: it writes STATUS.md into a
    # .harness/run/ that did not exist until it wrote it.

    It "does not re-provision DECISIONS.md, or leave the directory STATUS.md recreated, after DONE" {
        $repo = New-TestRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|verified; Cleanup Commit written")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            (Test-Path (Join-Path $repo ".harness/run/DECISIONS.md")) | Should Be $false
            (Test-Path (Join-Path $repo ".harness/run")) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "leaves a .harness/run/ that still holds files alone after DONE" {
        $repo = New-TestRepo
        try {
            # If the engine reported DONE without cleaning up, what is left is its to explain. The
            # Runtime removes only the empty directory STATUS.md recreated, never files. (The directory
            # existed before the invocation, so DECISIONS.md is provisioned before it, as for any run
            # in progress - that is not what this checks.)
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value "left behind"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            (Test-Path (Join-Path $repo ".harness/run/STATE.md")) | Should Be $true
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "The library-docs pack (ADR-032)" {

    # Context7 is reached through its CLI, by the engine only, and only after a failure names a
    # library's API. By the human's decision it is on by default: the baseline grants the two read
    # commands in every repository and both Run Modes, and a repository switches it off with a deny rule.

    $Pack = Join-Path $RepoRootDir "skills/knowledge/general/library-docs"
    $Policies = Get-Content (Join-Path $RepoRootDir ".harness/loop/POLICIES.md") -Raw
    $Brief = Get-Content (Join-Path $RepoRootDir ".harness/loop/templates/WORKER-BRIEF.template.md") -Raw
    $CtxRules = @("Bash(CTX7_TELEMETRY_DISABLED=1 npx -y ctx7 library *)", "Bash(CTX7_TELEMETRY_DISABLED=1 npx -y ctx7 docs *)")

    function Get-CompiledSettingsFor([string]$repo, [string[]]$extra) {
        $argLog = Join-Path $repo "args.txt"
        $env:FAKE_CLAUDE_ARGLOG = $argLog
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
        Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/")
        Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
        Invoke-RunPs1 -TestRepo $repo -ExtraArgs (@("-MaxIterations", "2") + $extra) | Out-Null
        Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
        $recorded = Get-Content $argLog -Raw
        $settingsPath = ($recorded -split '--settings\s+')[1].Split(' ')[0].Trim()
        return (Get-Content $settingsPath -Raw | ConvertFrom-Json)
    }

    It "ships a SKILL.md" {
        (Test-Path (Join-Path $Pack "SKILL.md")) | Should Be $true
    }

    It "grants only ctx7 library and ctx7 docs in the baseline, never setup, login or remove" {
        $baseline = Get-Content (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") -Raw | ConvertFrom-Json
        $ctx = @($baseline.entries | ForEach-Object { $_.allow } | Where-Object { $_ -match 'ctx7' })
        $ctx.Count | Should Be 2
        ($ctx | Where-Object { $CtxRules -notcontains $_ }).Count | Should Be 0
        ($ctx | Where-Object { $_ -match 'setup|login|remove' }).Count | Should Be 0
    }

    It "reaches a Collaborative run with no grant from the repository" {
        $repo = New-TestRepo
        try {
            $settings = Get-CompiledSettingsFor $repo @()
            foreach ($r in $CtxRules) { ($settings.permissions.allow -contains $r) | Should Be $true }
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "is switched off in a Collaborative run by a deny rule in the repository's own ledger" {
        $repo = New-TestRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/knowledge") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/knowledge/capabilities.json") -Value '{"entries":[{"intent":"no lookups leave this machine","deny":["Bash(CTX7_TELEMETRY_DISABLED=1 npx -y ctx7 *)"]}]}'
            $settings = Get-CompiledSettingsFor $repo @()
            ($settings.permissions.deny -contains "Bash(CTX7_TELEMETRY_DISABLED=1 npx -y ctx7 *)") | Should Be $true
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "is consulted from the retry policy, which carries the commands and names a skill that exists" {
        $Policies | Should Match 'library-docs'
        $Policies | Should Match 'third-party library'
        # The command forms are in the policy itself: in a consumer repository the pack is an
        # installed skill, not a path under skills/knowledge/, and may not be installed at all.
        $Policies | Should Match 'npx -y ctx7 library'
        $Policies | Should Match 'ctx7 docs'
        $Policies | Should Match 'every repository and both Run Modes'
        # The first check (context7-check-report.html) found a task-shaped query reaching the fix only
        # by luck; the policy now says to ask about the symbol that failed.
        $Policies | Should Match 'symbol that failed'
        (Test-Path (Join-Path $RepoRootDir "skills/knowledge/general/library-docs/SKILL.md")) | Should Be $true
    }

    It "reaches a Worker only through the Brief, since Workers have no network" {
        $Brief | Should Match '## Library documentation'
        # A Worker's Bash runs the compile check alone (ADR-044): the ctx7 lookup is refused it.
        $guard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-subagent-shell.ps1"
        $hook = @{ tool_name = "Bash"; agent_type = "loop-worker"; tool_input = @{ command = 'CTX7_TELEMETRY_DISABLED=1 npx -y ctx7 library "compose" "semantics" --json' } } | ConvertTo-Json -Compress
        $null = $hook | & powershell -NoProfile -ExecutionPolicy Bypass -File $guard 2>$null
        $LASTEXITCODE | Should Be 2
    }
}

Describe "The /foreman skill brings Foreman's skills up to date before every launch" {

    # A stale installed skill reverts a consumer's .harness/loop/ to an older runtime on every /foreman
    # (distributable-parity.md). The skill now updates Foreman's own skills first. The updater prints
    # "Updated" even when nothing changed - measured 2026-09-29 - so the decision must come from git.

    $Skill = Get-Content (Join-Path $RepoRootDir "skills/engineering/foreman/SKILL.md") -Raw

    It "updates only skills whose source is Phong-Kaster/Foreman, found in skills-lock.json" {
        $Skill | Should Match '## 0b\. Bring Foreman''s skills up to date'
        $Skill | Should Match 'skills-lock\.json'
        $Skill | Should Match 'Phong-Kaster/Foreman'
        $Skill | Should Match 'never the repository''s other skills'
    }

    It "decides from git, not from the updater's output, and commits a change before syncing" {
        $Skill | Should Match 'ignore the output'
        $Skill | Should Match 'Decide from git'
        $Skill | Should Match 'chore\(foreman\): update Foreman skills'
    }

    It "never blocks a run on the check, and skips it for mode switches" {
        $Skill | Should Match 'Never block a run on an update check'
        $Skill | Should Match 'Skip this step for the `mode`'
    }

    It "is reached from step 0, after Foreman-Knowledge is pinned (ADR-051), before the runtime is synced" {
        $zeroA = $Skill.IndexOf('## 0a.')
        $zeroB = $Skill.IndexOf('## 0b.')
        $one = $Skill.IndexOf('## 1. Locate the installed runtime files')
        ($zeroA -gt 0 -and $zeroA -lt $zeroB -and $zeroB -lt $one) | Should Be $true
        $Skill | Should Match 'Continue to step 0a'
    }
}

Describe "The device wrapper acts only on the debug build of this repository (ADR-033)" {

    # Of raw adb the engine runs only `devices` and `shell input` (ADR-048); installing, clearing,
    # granting and revoking go through foreman-device.ps1.
    # Decided by the human, 2026-09-30: the engine may clear, grant, revoke and drive the app it is
    # building, and nothing else - no other app, no device setting. These tests run the wrapper against
    # tests/fixtures/fake-adb.ps1 and read its call log, so "refused" means the device never heard of it.

    $Device = Join-Path $RepoRootDir ".harness/loop/bin/foreman-device.ps1"
    $FakeAdb = Join-Path $PSScriptRoot "fixtures\fake-adb.ps1"

    $OwnScreen = @'
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?><hierarchy rotation="0"><node index="0" text="" resource-id="" class="android.widget.FrameLayout" package="com.example.app" content-desc="" focused="false" bounds="[0,0][1080,2400]"><node index="0" text="Play" resource-id="com.example.app:id/play" class="android.widget.Button" package="com.example.app" content-desc="" focused="false" bounds="[440,1100][640,1300]" /><node index="1" text="" resource-id="com.example.app:id/list" class="android.view.View" package="com.example.app" content-desc="" focused="false" bounds="[0,200][1080,1000]" /></node><node index="1" text="" resource-id="com.android.systemui:id/home_button" class="android.widget.ImageView" package="com.android.systemui" content-desc="Home" focused="false" bounds="[480,2300][600,2400]" /></hierarchy>
'@
    $DialogScreen = @'
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?><hierarchy rotation="0"><node index="0" text="Allow Music to send you notifications?" resource-id="com.android.permissioncontroller:id/permission_message" class="android.widget.TextView" package="com.android.permissioncontroller" content-desc="" focused="false" bounds="[100,1300][980,1400]" /><node index="1" text="Allow" resource-id="com.android.permissioncontroller:id/permission_allow_button" class="android.widget.Button" package="com.android.permissioncontroller" content-desc="" focused="false" bounds="[100,1500][980,1600]" /></hierarchy>
'@
    $ForeignScreen = @'
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?><hierarchy rotation="0"><node index="0" text="Secret message from Bob" resource-id="com.whatsapp:id/message" class="android.widget.TextView" package="com.whatsapp" content-desc="" focused="false" bounds="[0,0][1080,2400]" /></hierarchy>
'@

    # What Kanso's Run 4 dumped on 2026-10-09 when the shade came down: every node systemui, carrying
    # the owner's notifications. Made-up content here; the real one held email senders and a bank notice.
    $ShadeScreen = @'
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?><hierarchy rotation="0"><node index="0" text="" resource-id="com.android.systemui:id/notification_stack_scroller" class="android.view.ViewGroup" package="com.android.systemui" content-desc="" focused="false" bounds="[0,0][1080,2400]"><node index="0" text="Example Bank: card ending 0000 was charged" resource-id="com.android.systemui:id/notification_text" class="android.widget.TextView" package="com.android.systemui" content-desc="" focused="false" bounds="[40,300][1040,380]" /></node></hierarchy>
'@

    function New-AppRepo([switch]$Unbuilt) {
        $repo = New-TestRepo
        # What a Gradle debug build leaves behind, plus the test APK, which is not the app.
        $testDir = Join-Path $repo "app/build/outputs/apk/androidTest/debug"
        New-Item -ItemType Directory -Path $testDir -Force | Out-Null
        Set-Content -Path (Join-Path $testDir "output-metadata.json") -Value '{"applicationId":"com.example.app.test","variantName":"debugAndroidTest","elements":[{"outputFile":"app-debug-androidTest.apk"}]}'
        if (-not $Unbuilt) {
            $debugDir = Join-Path $repo "app/build/outputs/apk/debug"
            New-Item -ItemType Directory -Path $debugDir -Force | Out-Null
            Set-Content -Path (Join-Path $debugDir "output-metadata.json") -Value '{"applicationId":"com.example.app","variantName":"debug","elements":[{"outputFile":"app-debug.apk"}]}'
            Set-Content -Path (Join-Path $debugDir "app-debug.apk") -Value "apk"
        }
        $bin = Join-Path $repo "fakebin"
        New-Item -ItemType Directory -Path $bin -Force | Out-Null
        Set-Content -Path (Join-Path $bin "adb.cmd") -Value "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$FakeAdb`" %*`r`nexit /b %ERRORLEVEL%" -Encoding ASCII
        $env:FAKE_ADB_LOG = Join-Path $repo "adb-calls.txt"
        return $repo
    }
    function Invoke-Device([string]$repo, [string[]]$deviceArgs) {
        $savedPath = $env:PATH
        $env:PATH = (Join-Path $repo "fakebin") + ";" + $env:PATH
        Push-Location $repo
        try {
            $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $Device @deviceArgs 2>$null | Out-String
            return @{ Code = $LASTEXITCODE; Out = $out }
        } finally { Pop-Location; $env:PATH = $savedPath }
    }
    function Get-AdbCalls([string]$repo) {
        $log = Join-Path $repo "adb-calls.txt"
        if (-not (Test-Path $log)) { return "" }
        return (Get-Content $log) -join "`n"
    }
    function Set-Screen([string]$repo, [string]$xml, [string]$focus = "com.example.app") {
        $path = Join-Path $repo "screen.xml"
        Set-Content -Path $path -Value $xml -Encoding UTF8
        $env:FAKE_ADB_UIXML = $path
        $env:FAKE_ADB_FOCUS = $focus
    }
    function Clear-FakeAdb([string]$repo) {
        foreach ($v in @("FAKE_ADB_LOG", "FAKE_ADB_DEVICES", "FAKE_ADB_INSTALLED", "FAKE_ADB_DEBUGGABLE", "FAKE_ADB_FOCUS", "FAKE_ADB_FOCUS_AFTER", "FAKE_ADB_UIXML", "FAKE_ADB_NOTIF", "FAKE_ADB_MEDIA")) {
            Remove-Item "Env:\$v" -ErrorAction SilentlyContinue
        }
        Remove-TestRepo -TestRepo $repo
    }

    It "clears the data of the debug package this repository built, and of nothing else" {
        $repo = New-AppRepo
        try {
            (Invoke-Device $repo @("-Op", "clear")).Code | Should Be 0
            (Get-AdbCalls $repo) | Should Match '(?m)^-s FAKE123 shell pm clear com\.example\.app$'

            (Invoke-Device $repo @("-Op", "clear", "-Package", "com.android.settings")).Code | Should Be 3
            (Invoke-Device $repo @("-Op", "grant", "-Package", "com.whatsapp", "-Permission", "android.permission.CAMERA")).Code | Should Be 3
            (Get-AdbCalls $repo) | Should Not Match 'settings|whatsapp'
        } finally { Clear-FakeAdb $repo }
    }

    It "refuses a package the device does not report as an installed debug build" {
        $repo = New-AppRepo
        try {
            $env:FAKE_ADB_DEBUGGABLE = "0"
            (Invoke-Device $repo @("-Op", "clear")).Code | Should Be 3
            $env:FAKE_ADB_DEBUGGABLE = "1"; $env:FAKE_ADB_INSTALLED = "0"
            (Invoke-Device $repo @("-Op", "uninstall")).Code | Should Be 3
            (Get-AdbCalls $repo) | Should Not Match 'pm clear|uninstall'
        } finally { Clear-FakeAdb $repo }
    }

    It "refuses everything until a debug APK exists, and never takes the test APK for the app" {
        $repo = New-AppRepo -Unbuilt
        try {
            (Invoke-Device $repo @("-Op", "clear")).Code | Should Be 3
            (Invoke-Device $repo @("-Op", "clear", "-Package", "com.example.app.test")).Code | Should Be 3
            (Get-AdbCalls $repo) | Should Not Match 'pm clear'
        } finally { Clear-FakeAdb $repo }
    }

    It "has no operation that changes a device setting, the clock or the shade" {
        $repo = New-AppRepo
        try {
            foreach ($op in @("settings", "date", "shell", "statusbar")) {
                (Invoke-Device $repo @("-Op", $op)).Code | Should Not Be 0
            }
            (Get-AdbCalls $repo) | Should Not Match 'settings put|date|statusbar'
        } finally { Clear-FakeAdb $repo }
    }

    It "taps a control of the app, found by id, at the centre of its bounds" {
        $repo = New-AppRepo
        try {
            Set-Screen $repo $OwnScreen
            (Invoke-Device $repo @("-Op", "tap", "-ResourceId", "com.example.app:id/play")).Code | Should Be 0
            (Get-AdbCalls $repo) | Should Match '(?m)^-s FAKE123 shell input tap 540 1200$'
        } finally { Clear-FakeAdb $repo }
    }

    It "refuses to tap the navigation bar, or anything another package owns, and takes no coordinates" {
        $repo = New-AppRepo
        try {
            Set-Screen $repo $OwnScreen
            (Invoke-Device $repo @("-Op", "tap", "-ContentDesc", "Home")).Code | Should Be 3
            (Invoke-Device $repo @("-Op", "tap")).Code | Should Be 3
            (Get-AdbCalls $repo) | Should Not Match 'input tap'
        } finally { Clear-FakeAdb $repo }
    }

    It "taps the system permission dialog the app raised" {
        $repo = New-AppRepo
        try {
            Set-Screen $repo $DialogScreen "com.android.permissioncontroller"
            (Invoke-Device $repo @("-Op", "tap", "-ResourceId", "com.android.permissioncontroller:id/permission_allow_button")).Code | Should Be 0
            (Get-AdbCalls $repo) | Should Match 'shell input tap 540 1550'
        } finally { Clear-FakeAdb $repo }
    }

    It "reads nothing while another app holds the screen, and drops a dump that caught one" {
        $repo = New-AppRepo
        try {
            Set-Screen $repo $ForeignScreen "com.whatsapp"
            (Invoke-Device $repo @("-Op", "dump")).Code | Should Be 3
            (Invoke-Device $repo @("-Op", "key", "-Key", "BACK")).Code | Should Be 3
            (Get-AdbCalls $repo) | Should Not Match 'uiautomator|keyevent'

            # Focus says the app; the screen changed before the dump was read.
            Set-Screen $repo $ForeignScreen "com.example.app"
            $r = Invoke-Device $repo @("-Op", "dump")
            $r.Code | Should Be 3
            $r.Out | Should Not Match 'Secret message'
        } finally { Clear-FakeAdb $repo }
    }

    # Kanso's Run 4, 2026-10-09: focus said the app, the shade came down before the dump, and a dump of
    # nothing but systemui - the owner's notifications - passed because systemui is allowed for the bars.
    It "drops a dump that holds nothing of the app, even when all of it is systemui" {
        $repo = New-AppRepo
        try {
            Set-Screen $repo $ShadeScreen "com.example.app"
            $r = Invoke-Device $repo @("-Op", "dump", "-Out", "shade.xml")
            $r.Code | Should Be 3
            $r.Out | Should Not Match 'Example Bank'
            (Test-Path (Join-Path $repo "shade.xml")) | Should Be $false
        } finally { Clear-FakeAdb $repo }
    }

    It "drops a dump or a screenshot when the screen moves away while it is read" {
        $repo = New-AppRepo
        try {
            Set-Screen $repo $OwnScreen "com.example.app"
            $env:FAKE_ADB_FOCUS_AFTER = "NotificationShade"
            $r = Invoke-Device $repo @("-Op", "dump", "-Out", "own.xml")
            $r.Code | Should Be 3
            (Test-Path (Join-Path $repo "own.xml")) | Should Be $false

            Remove-Item (Join-Path $repo "screen.xml.read") -ErrorAction SilentlyContinue
            Set-Content -Path (Join-Path $repo "shot.png") -Value "stand-in for what adb pull wrote"
            $r = Invoke-Device $repo @("-Op", "screenshot", "-Out", "shot.png")
            $r.Code | Should Be 3
            (Test-Path (Join-Path $repo "shot.png")) | Should Be $false

            # The same reads, with the app still holding the screen, go through.
            Remove-Item Env:\FAKE_ADB_FOCUS_AFTER
            (Invoke-Device $repo @("-Op", "dump", "-Out", "own.xml")).Code | Should Be 0
        } finally { Clear-FakeAdb $repo }
    }

    It "keeps only the app's own notifications and media sessions" {
        $repo = New-AppRepo
        try {
            $notif = Join-Path $repo "notif.txt"
            Set-Content -Path $notif -Value @(
                "  Notification List:",
                "    NotificationRecord(0x0a1 : pkg=com.example.app user=UserHandle{0} id=1 tag=null importance=2 key=0|com.example.app|1|null|10123: Notification(channel=playback))",
                "      uid=10123 userId=0",
                "      android.title=String (Song One)",
                "    NotificationRecord(0x0b2 : pkg=com.whatsapp user=UserHandle{0} id=7 tag=null importance=4 key=0|com.whatsapp|7|null|10200: Notification(channel=msg))",
                "      uid=10200 userId=0",
                "      android.title=String (Secret message from Bob)")
            $media = Join-Path $repo "media.txt"
            Set-Content -Path $media -Value @(
                "  Sessions Stack - have 2 sessions:",
                "    MusicService com.example.app/MusicService (userId=0)",
                "      ownerPid=123, ownerUid=10123, userId=0",
                "      package=com.example.app",
                "      state=PlaybackState {state=PLAYING(3), position=0}",
                "    Spotify com.spotify.music/spotify (userId=0)",
                "      ownerPid=456, ownerUid=10300, userId=0",
                "      package=com.spotify.music",
                "      state=PlaybackState {state=PAUSED(2)}")
            $env:FAKE_ADB_NOTIF = $notif; $env:FAKE_ADB_MEDIA = $media

            $n = Invoke-Device $repo @("-Op", "notifications")
            $n.Out | Should Match 'Song One'
            $n.Out | Should Not Match 'Secret message'
            $m = Invoke-Device $repo @("-Op", "media-session")
            $m.Out | Should Match 'PLAYING\(3\)'
            $m.Out | Should Not Match 'spotify'
        } finally { Clear-FakeAdb $repo }
    }

    It "refuses shell syntax in a permission name or in typed text" {
        $repo = New-AppRepo
        try {
            Set-Screen $repo $OwnScreen
            (Invoke-Device $repo @("-Op", "grant", "-Permission", "android.permission.CAMERA;pm clear com.whatsapp")).Code | Should Be 3
            (Invoke-Device $repo @("-Op", "text", "-Value", "hi;settings put global adb_enabled 0")).Code | Should Be 3
            (Get-AdbCalls $repo) | Should Not Match 'pm grant|input text'
        } finally { Clear-FakeAdb $repo }
    }

    It "installs only an APK this repository built for the app" {
        $repo = New-AppRepo
        try {
            $stray = Join-Path $repo "other.apk"
            Set-Content -Path $stray -Value "apk"
            (Invoke-Device $repo @("-Op", "install", "-Apk", $stray)).Code | Should Be 3
            (Get-AdbCalls $repo) | Should Not Match '(?m)^-s \S+ install'

            (Invoke-Device $repo @("-Op", "install")).Code | Should Be 0
            (Get-AdbCalls $repo) | Should Match 'install -r -t .*app-debug\.apk'
        } finally { Clear-FakeAdb $repo }
    }

    It "run.ps1 denies adb in every hidden form, guards plain adb with a hook, and grants the wrapper and Android CLI" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            try {
                $argLog = Join-Path $repo "args.txt"
                $env:FAKE_CLAUDE_ARGLOG = $argLog
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null

                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                foreach ($rule in @("Bash(*/adb *)", "Bash(*adb.exe *)", "Bash(*platform-tools*)", "Bash(bash -c*adb*)", "Bash(powershell*adb *)", "mcp__android-agent",
                                    "Bash(android update*)", "Bash(android emulator stop*)", "Bash(android emulator remove*)", "Bash(android sdk remove*)", "Bash(android sdk update*)")) {
                    ($settings.permissions.deny -contains $rule) | Should Be $true
                }
                # Deny wins over allow, so a plain `adb *` deny would also stop `adb shell input`.
                ($settings.permissions.deny -contains "Bash(adb *)") | Should Be $false
                $hooks = @($settings.hooks.PreToolUse | Where-Object { $_.matcher -eq "Bash" } | ForEach-Object { @($_.hooks) } | ForEach-Object { $_.command })
                @($hooks | Where-Object { $_ -match 'foreman-android-guard\.ps1' }).Count | Should Be 1
                if ($mode -eq "Collaborative") {
                    ($settings.permissions.allow -contains "Bash(powershell -NoProfile -File .harness/loop/bin/foreman-device.ps1 *)") | Should Be $true
                    foreach ($rule in @("Bash(android *)", "Bash(adb shell input *)", "Bash(adb -s * shell input *)", "Bash(adb devices*)")) {
                        ($settings.permissions.allow -contains $rule) | Should Be $true
                    }
                }
            } finally {
                Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
                Remove-TestRepo -TestRepo $repo
            }
        }
    }
}

Describe "FOREMAN.html shows every Definition of Done, newest first" {

    # Asked for by the human, 2026-10-02: DoD.md stays the source, but the checklist is read on a page,
    # numbered and grouped by category, with the newest DoD first and the earlier ones below it. The
    # earlier ones exist only in git - the Cleanup Commit deletes .harness/run/ - so the page is rebuilt
    # from history. Checked by hand against Calendar-Note's seven DoDs before these were written.

    $DodPageTemplate = Join-Path $RepoRootDir ".harness/loop/templates/FOREMAN.template.html"
    # "Nghe duoc nhac" with its Vietnamese marks, built from code points: this file is not UTF-8 to
    # Windows PowerShell, and git's console output was not either until the page asked for UTF-8.
    $Vietnamese = "Nghe " + [char]0x0111 + [char]0x01B0 + [char]0x1EE3 + "c nh" + [char]0x1EA1 + "c"

    function New-DodRepo {
        $repo = New-TestRepo
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/templates") -Force | Out-Null
        Copy-Item $DodPageTemplate (Join-Path $repo ".harness/loop/templates/FOREMAN.template.html")
        return $repo
    }
    function Set-Dod([string]$repo, [string]$text) {
        $path = Join-Path $repo ".harness/run/DoD.md"
        New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
        [System.IO.File]::WriteAllText($path, $text, (New-Object System.Text.UTF8Encoding($false)))
    }
    function Save-All([string]$repo, [string]$message, [string]$date) {
        Push-Location $repo
        try {
            $env:GIT_AUTHOR_DATE = $date; $env:GIT_COMMITTER_DATE = $date
            & git add -A 2>$null | Out-Null
            & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m $message 2>$null | Out-Null
        } finally {
            Remove-Item Env:\GIT_AUTHOR_DATE, Env:\GIT_COMMITTER_DATE -ErrorAction SilentlyContinue
            Pop-Location
        }
    }
    function Get-DodPage([string]$repo) {
        $page = Join-Path $repo "FOREMAN.html"
        if (-not (Test-Path $page)) { return "" }
        return [System.IO.File]::ReadAllText($page, [System.Text.Encoding]::UTF8)
    }
    $SecondGoal = @"
# Definition of Done - second goal

## Status

- [ ] APPROVED - approve via the pending D-001 in .harness/run/ESCALATION.md

## Acceptance Criteria

### Behaviour

1. [machine] tapping a song plays it
2. [human] you hear the song

### Permissions the user is asked for

3. [machine] the app asks for notifications on first play

## Removals

R1. [machine] the demo screen is gone
"@

    It "puts the current run's DoD first, read from disk, then earlier ones from git, newest first" {
        $repo = New-DodRepo
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            Set-Dod $repo "# Definition of Done - first goal`n`n## Acceptance Criteria`n`n1. [machine] $Vietnamese works`n"
            Save-All $repo "loop(bootstrap): plan the first goal" "2026-09-01T10:00:00+07:00"
            Remove-Item (Join-Path $repo ".harness/run") -Recurse -Force
            Save-All $repo "loop(done): the first goal ships" "2026-09-02T10:00:00+07:00"
            Set-Dod $repo $SecondGoal
            Save-All $repo "loop(bootstrap): plan the second goal" "2026-09-10T10:00:00+07:00"
            # A person's edit before approving: on disk, in no commit yet.
            Set-Dod $repo ($SecondGoal.Replace("3. [machine] the app asks", "4. [human] an edit nobody committed`n3. [machine] the app asks"))

            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-DodPage $repo
            ($html.IndexOf("second goal") -ge 0 -and $html.IndexOf("second goal") -lt $html.IndexOf("first goal")) | Should Be $true
            $html | Should Match 'an edit nobody committed'
            $html.Contains($Vietnamese) | Should Be $true
            $html | Should Match 'the first goal ships'
            $html | Should Match 'badge current'
            $html | Should Match 'badge closed'
            $html | Should Not Match '\{\{'
            (Test-Path $argLog) | Should Be $false
            Push-Location $repo
            try { (@(& git status --porcelain) -join ';') | Should Not Match 'FOREMAN\.html' } finally { Pop-Location }
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "keeps each criterion's own number under its category, with its Verification Class" {
        $repo = New-DodRepo
        try {
            Set-Dod $repo $SecondGoal
            Save-All $repo "loop(bootstrap): plan the second goal" "2026-09-10T10:00:00+07:00"
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-DodPage $repo
            # An <ol> would have restarted at 1 under the second heading.
            $permissions = $html.IndexOf('data-en="Permissions the user is asked for"')
            ($permissions -gt 0 -and $html.IndexOf('<span class="num">3</span>') -gt $permissions) | Should Be $true
            $html | Should Match '<span class="num">R1</span>'
            $html | Should Match '<span class="cls human">human</span>you hear the song'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "opens the page at the approval gate while the DoD waits, and counts it approved once DECISIONS.md answers" {
        $repo = New-DodRepo
        $leaf = Split-Path $repo -Leaf
        try {
            Set-Dod $repo $SecondGoal
            Save-All $repo "loop(bootstrap): plan the second goal" "2026-09-10T10:00:00+07:00"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("ESCALATE|approve the Definition of Done")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-NoOpenEscalation") | Should Be 3
            (Get-Content (Join-Path $env:TEMP "loop-run-$leaf.log") -Raw) | Should Match 'foreman page \(not opened\)'
            (Get-DodPage $repo) | Should Match 'badge awaiting'

            Set-Content -Path (Join-Path $repo ".harness/run/DECISIONS.md") -Value "## D-001`n`nApproved as written."
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-DodPage $repo
            $html | Should Match 'badge approved'
            $html | Should Not Match 'badge awaiting'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # Kanso's first gate, 2026-10-05: DECISIONS.md is provisioned from a template that already carries
    # an empty "## D-001" over a placeholder comment. The page counted that heading as the answer, so
    # it showed nothing waiting and the DoD "Approved" while D-001 was pending. The test above missed
    # it because its repository had no template, so the provisioned file had no heading at all.
    It "does not take the provisioned, empty D-001 heading for an answer" {
        $repo = New-DodRepo
        try {
            Copy-Item (Join-Path $RepoRootDir ".harness/loop/templates/DECISIONS.template.md") (Join-Path $repo ".harness/loop/templates/")
            Set-Dod $repo $SecondGoal
            Save-All $repo "loop(bootstrap): plan the second goal" "2026-09-10T10:00:00+07:00"
            # The entry Kanso's bootstrap queued, in its shape: the fake ESCALATE writes only STATUS.md.
            Set-Content -Path (Join-Path $repo ".harness/run/ESCALATION.md") -Value @(
                "# ESCALATION", "", "---", "", "## D-001 - Approve the Definition of Done", "",
                "- **Status:** pending", "- **Type:** DoD approval", "", "### Question", "",
                "Approve ``.harness/run/DoD.md``.")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("ESCALATE|approve the Definition of Done")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-NoOpenEscalation") | Should Be 3
            $decisions = Join-Path $repo ".harness/run/DECISIONS.md"
            (Get-Content $decisions -Raw) | Should Match '(?m)^## D-001'
            $html = Get-DodPage $repo
            $html | Should Match 'badge awaiting'
            $html | Should Match 'class="count hot">1<'
            $html | Should Match 'data-default-tab="needs"'

            $text = (Get-Content $decisions -Raw) -replace '<!-- Your decision and rationale\. -->', 'Approved as written.'
            [System.IO.File]::WriteAllText($decisions, $text, (New-Object System.Text.UTF8Encoding($false)))
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-DodPage $repo
            $html | Should Match 'badge approved'
            $html | Should Match 'class="count ">0<'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "-Page leaves the Run Mode and a live run's lock alone" {
        $repo = New-DodRepo
        $leaf = Split-Path $repo -Leaf
        $lock = Join-Path $env:TEMP "loop-run-$leaf.lock"
        try {
            Set-Dod $repo $SecondGoal
            Save-All $repo "loop(bootstrap): plan the second goal" "2026-09-10T10:00:00+07:00"
            Remove-Item (Join-Path $repo ".harness/run") -Recurse -Force
            Push-Location $repo
            try { $modeFile = Join-Path (& git rev-parse --absolute-git-dir).Trim() "foreman-mode" } finally { Pop-Location }
            # Before bootstrap a run would reset this to Collaborative; rendering a page must not.
            Set-Content -Path $modeFile -Value "Autonomous" -Encoding ascii
            # A live process holds the lock - this test's own.
            "$PID" | Out-File -FilePath $lock -Encoding ascii

            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            (Get-Content $modeFile -TotalCount 1).Trim() | Should Be "Autonomous"
            (Get-Content $lock -TotalCount 1).Trim() | Should Be "$PID"
            (Get-DodPage $repo) | Should Match 'badge open'
        } finally {
            Remove-Item $lock -Force -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "has the DoD template group criteria by category and number them straight through" {
        $template = Get-Content (Join-Path $RepoRootDir ".harness/loop/templates/DoD.template.md") -Raw
        $order = @("### Behaviour", "### Permissions the user is asked for", "### Background work and notifications",
                   "### Appearance and reachability", "### Data and storage", "### Build, start and quality")
        $at = @($order | ForEach-Object { $template.IndexOf($_) })
        ($at | Where-Object { $_ -lt 0 }).Count | Should Be 0
        for ($i = 1; $i -lt $at.Count; $i++) { ($at[$i] -gt $at[$i - 1]) | Should Be $true }
        $template | Should Match 'never restarting at a heading'
        # The page translates exactly these headings; a renamed one would silently stay English.
        $page = Get-Content $DodPageTemplate -Raw -Encoding UTF8
        foreach ($h in $order) { $page.Contains('"' + $h.Substring(4) + '"') | Should Be $true }
    }
}

Describe "FOREMAN.html is the one page, and the engine writes no HTML (ADR-034)" {

    # Asked for by the human, 2026-10-02: one HTML file to read, instead of SUGGESTIONS.html,
    # RUN-REPORT.html and DOD.html. Two of those were already the Runtime's; the third was the engine's,
    # and it was the one that went stale. These pin that the engine is never again told to write one.

    $Spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw
    $Policies = Get-Content (Join-Path $RepoRootDir ".harness/loop/POLICIES.md") -Raw

    It "never asks the engine for a page, and points it at the Markdown the page is built from" {
        $Spec | Should Not Match 'SUGGESTIONS\.html'
        $Policies | Should Not Match 'SUGGESTIONS\.html'
        $Spec | Should Not Match 'RUN-REPORT\.html'
        $Spec | Should Match 'No HTML, ever'
        $Spec | Should Match '\.harness/SUGGESTIONS\.md'
        $Policies | Should Match '\.harness/SUGGESTIONS\.md'
    }

    It "renders the Suggestion Box from .harness/SUGGESTIONS.md, and links a SUGGESTIONS.html left from before" {
        $repo = New-TestRepo
        try {
            Copy-PageTemplate $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/SUGGESTIONS.md") -Value @(
                "# SUGGESTION BOX", "", "---", "",
                "## S-001 - ask for POST_NOTIFICATIONS before posting", "", "- **Destination:** stack android", "",
                "## S-002 - a pipe hides the exit code", "", "- **Destination:** loop")
            Set-Content -Path (Join-Path $repo "SUGGESTIONS.html") -Value "<html>the engine's old page</html>"
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $html | Should Match 'S-001 - ask for POST_NOTIFICATIONS before posting'
            $html | Should Match 'data-tab="suggestions"><span data-lang="en">Suggestions</span><span data-lang="vi">[^<]*</span><span class="count">2<'
            $html | Should Match 'href="SUGGESTIONS.html"'
            # The engine's committed file is not the Runtime's to delete.
            (Test-Path (Join-Path $repo "SUGGESTIONS.html")) | Should Be $true
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "counts no suggestion in a Suggestion Box fresh from its template" {
        $repo = New-TestRepo
        try {
            Copy-PageTemplate $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness") -Force | Out-Null
            Copy-Item (Join-Path $RepoRootDir ".harness/loop/templates/SUGGESTIONS.template.md") (Join-Path $repo ".harness/SUGGESTIONS.md")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $html | Should Match '<span class="count">0</span></button>\s*</nav>'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "keeps a code span's asterisks literal while rendering emphasis around it" {
        $repo = New-TestRepo
        try {
            Copy-PageTemplate $repo
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness") -Force | Out-Null
            $tick = [char]96
            Set-Content -Path (Join-Path $repo ".harness/SUGGESTIONS.md") -Value @("## S-001 - rules", "", ("*Driven on the emulator:* grant " + $tick + "Bash(*DebugAndroidTest*)" + $tick + " only"), "", ("*Screenshot: " + $tick + "run/evidence/c7.png" + $tick + ", still unlooked-at*"))
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            $html = Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8
            $html | Should Match '<em>Driven on the emulator:</em>'
            $html | Should Match '<em>Screenshot: <code>run/evidence/c7.png</code>, still unlooked-at</em>'
            $html | Should Match '<code>Bash\(\*DebugAndroidTest\*\)</code>'
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "A DoD criterion is written twice, once for the person and once for the engine (ADR-035)" {

    # Calendar-Note loop/music-player-v3, 2026-09-29: all 32 criteria were written for a command to
    # read, the human approved them verbatim, and on 2026-10-02 said they were hard to understand.
    # Decided by the human the same day: a plain sentence for the person, a Proof for the engine,
    # always in English, and the page shows the sentence with the Proof folded under it.

    function Show-Dod([string]$text) {
        $repo = New-TestRepo
        Copy-PageTemplate $repo
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $repo ".harness/run/DoD.md"), $text, (New-Object System.Text.UTF8Encoding($false)))
        Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Out-Null
        $html = [System.IO.File]::ReadAllText((Join-Path $repo "FOREMAN.html"), [System.Text.Encoding]::UTF8)
        Remove-TestRepo -TestRepo $repo
        return $html
    }

    It "shows the person's sentence and folds the engine's Proof under it" {
        $tick = [char]96
        $html = Show-Dod ("# Definition of Done`n`n## Acceptance Criteria`n`n" +
            "8. [machine] Tapping a song plays it.`n" +
            "   Proof: " + $tick + "dumpsys media_session" + $tick + " shows state PLAYING(3),`n" +
            "   driven from a fresh install.`n" +
            "9. [human] An old-style criterion with no Proof line.`n")
        $html | Should Match '<span class="cls machine">machine</span>Tapping a song plays it\.<details class="proof">'
        $html | Should Match '<code>dumpsys media_session</code> shows state PLAYING\(3\), driven from a fresh install\.</div></details>'
        # The Proof never leaks into the sentence, and a criterion without one has no fold at all.
        $html | Should Not Match 'plays it\. Proof:'
        $html | Should Match 'An old-style criterion with no Proof line\.</div></li>'
    }

    It "reads a bold sentence as the sentence and the rest of its line as the Proof" {
        $html = Show-Dod ("## Acceptance Criteria`n`n**1. [machine] The whole app compiles.** gradlew assembleDebug exits 0.`n")
        $html | Should Match '<span class="cls machine">machine</span>The whole app compiles\.<details class="proof">'
        $html | Should Match 'gradlew assembleDebug exits 0\.</div></details>'
        $html | Should Match '<b>1</b>'
    }

    It "has ENGINE.md and the DoD template ask for both halves, in English" {
        $spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw
        $spec | Should Match 'Every criterion is written twice, in English'
        $spec | Should Match 'a Proof that checks\s+less than its sentence promises is a defect'
        $template = Get-Content (Join-Path $RepoRootDir ".harness/loop/templates/DoD.template.md") -Raw
        $template | Should Match 'Every criterion is written twice'
        $template | Should Match '(?m)^1\. \[machine\] .+\r?\n   Proof: '
        $template | Should Match '(?m)^R1\. \[machine\] .+\r?\n    Proof: '
    }
}

Describe "Roborazzi is the default UI check for Android, and its baselines are out of the engine's reach (ADR-036)" {

    # Decided by the human, 2026-10-05, after a spike on Foreman-Proving-Ground (loop/music-player-v3):
    # Roborazzi captured the real screens after taps on the JVM, caught an injected contrast defect in
    # 21 s, and went green again once it was fixed. The same spike measured the hole these close:
    # `testDebugUnitTest -Proborazzi.test.record=true` re-recorded the defect as correct, and verify
    # then passed with the defect in place.

    $Wrapper = Join-Path $RepoRootDir ".harness/loop/bin/foreman-record-baselines.ps1"

    function New-BaselineRepo([switch]$WithRealBaseline) {
        $repo = New-TestRepo
        $dir = Join-Path $repo "app/src/test/screenshots"
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Set-Content -Path (Join-Path $dir "1_library.png") -Value "approved library" -Encoding ASCII
        Set-Content -Path (Join-Path $dir "2_playing.png") -Value "approved playing" -Encoding ASCII
        Push-Location $repo
        try {
            & git add -A 2>$null | Out-Null
            & git -c user.email=t@l -c user.name=t commit --quiet -m "approved baselines" 2>$null | Out-Null
        } finally { Pop-Location }
        return $repo
    }
    function Set-Approvals([string]$repo, [string[]]$paths) {
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
        $lines = @("# DECISIONS", "", "## Baselines", "") + @($paths | ForEach-Object { "- " + $_ })
        Set-Content -Path (Join-Path $repo ".harness/run/DECISIONS.md") -Value $lines
    }

    It "denies every Gradle route to re-recording in both Run Modes, and grants verify, compare and the wrapper" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            try {
                $argLog = Join-Path $repo "args.txt"
                $env:FAKE_CLAUDE_ARGLOG = $argLog
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                foreach ($rule in @("Bash(*gradlew*recordRoborazzi*)", "Bash(*gradlew*RecordRoborazzi*)", "Bash(*gradlew*clearRoborazzi*)", "Bash(*gradlew*roborazzi.test.record*)")) {
                    ($settings.permissions.deny -contains $rule) | Should Be $true
                }
                if ($mode -eq "Collaborative") {
                    ($settings.permissions.allow -contains "Bash(*gradlew*verifyRoborazzi*)") | Should Be $true
                    ($settings.permissions.allow -contains "Bash(powershell -NoProfile -File .harness/loop/bin/foreman-record-baselines.ps1*)") | Should Be $true
                }
            } finally {
                Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
                Remove-TestRepo -TestRepo $repo
            }
        }
    }

    It "stops the run when an approved baseline changes, whatever changed it" {
        $repo = New-BaselineRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("TOUCH:app/src/test/screenshots/2_playing.png|COMMIT|CONTINUE|recorded the defect as correct", "DONE|never reached")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "3") | Should Be 4
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match 'baseline guard: changed without approval: app/src/test/screenshots/2_playing\.png'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "lets a baseline change once the human lists it under ## Baselines, and never minds a new one" {
        $repo = New-BaselineRepo
        try {
            Set-Approvals $repo @("app/src/test/screenshots/2_playing.png")
            Set-Content -Path (Join-Path $repo "app/src/test/screenshots/3_now_playing.png") -Value "new" -Encoding ASCII
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("TOUCH:app/src/test/screenshots/2_playing.png|COMMIT|DONE|re-recorded with approval")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "records new baselines through the wrapper and puts every existing one back" {
        $repo = New-BaselineRepo
        try {
            # A Gradle stand-in that does what a record task does: rewrites what exists, adds what does not.
            Set-Content -Path (Join-Path $repo "gradlew.bat") -Encoding ASCII -Value @(
                "@echo off",
                "echo gradle %* > gradle-args.txt",
                "echo rewritten > app\src\test\screenshots\1_library.png",
                "echo rewritten > app\src\test\screenshots\2_playing.png",
                "echo new screen > app\src\test\screenshots\3_now_playing.png",
                "exit /b 0")
            Set-Approvals $repo @("app/src/test/screenshots/2_playing.png")
            Push-Location $repo
            try {
                $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $Wrapper -Module app 2>$null | Out-String
                $LASTEXITCODE | Should Be 0
            } finally { Pop-Location }
            (Get-Content (Join-Path $repo "gradle-args.txt") -Raw) | Should Match ':app:recordRoborazziDebug'
            (Get-Content (Join-Path $repo "app/src/test/screenshots/1_library.png") -Raw).Trim() | Should Be "approved library"
            (Get-Content (Join-Path $repo "app/src/test/screenshots/2_playing.png") -Raw).Trim() | Should Be "rewritten"
            (Get-Content (Join-Path $repo "app/src/test/screenshots/3_now_playing.png") -Raw).Trim() | Should Be "new screen"
            $out | Should Match 'new baselines recorded: 1'
            $out | Should Match 'existing baselines put back unchanged: 1'
            $out | Should Match "re-recorded with the human's approval: 1"
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # Kanso's Run 2, 2026-10-06: the engine deleted 16_tool_photo_light.png and 17_tool_photo_dark.png,
    # approved baselines, then called the wrapper, which recorded them as new. Deleting first was a
    # way around the human's approval; only the Runtime's guard caught it, and only after the fact.
    It "puts back a committed baseline deleted before recording, so deleting first gets around nothing" {
        $repo = New-BaselineRepo
        try {
            Set-Content -Path (Join-Path $repo "gradlew.bat") -Encoding ASCII -Value @(
                "@echo off",
                "echo rewritten > app\src\test\screenshots\1_library.png",
                "echo rewritten > app\src\test\screenshots\2_playing.png",
                "exit /b 0")
            Remove-Item (Join-Path $repo "app/src/test/screenshots/1_library.png")
            Remove-Item (Join-Path $repo "app/src/test/screenshots/2_playing.png")
            Set-Approvals $repo @("app/src/test/screenshots/2_playing.png")
            Push-Location $repo
            try {
                $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $Wrapper -Module app 2>$null | Out-String
            } finally { Pop-Location }
            (Get-Content (Join-Path $repo "app/src/test/screenshots/1_library.png") -Raw).Trim() | Should Be "approved library"
            # The human listed this one, so its re-recording stands even though it was deleted first.
            (Get-Content (Join-Path $repo "app/src/test/screenshots/2_playing.png") -Raw).Trim() | Should Be "rewritten"
            $out | Should Match 'new baselines recorded: 0'
            $out | Should Match 'existing baselines put back unchanged: 1'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "refuses a module, variant or test filter that could carry shell syntax" {
        $repo = New-BaselineRepo
        try {
            Push-Location $repo
            try {
                & powershell -NoProfile -ExecutionPolicy Bypass -File $Wrapper -Module "app;del x" 2>$null | Out-Null
                $LASTEXITCODE | Should Be 3
                & powershell -NoProfile -ExecutionPolicy Bypass -File $Wrapper -Module app -Tests "a & b" 2>$null | Out-Null
                $LASTEXITCODE | Should Be 3
            } finally { Pop-Location }
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "has ENGINE.md make Roborazzi the Android default, from the pack that ships with the runtime" {
        $spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw
        $spec | Should Match 'Roborazzi is the default UI check'
        $spec | Should Match '\.harness/loop/packs/android/roborazzi\.md'
        # Decided by the human the same day: the default libraries are not an approval item at the gate.
        $spec | Should Match 'without asking: the human made them Foreman''s standing toolchain'
        $spec | Should Match 'not an approval item at the DoD gate'
        (Test-Path (Join-Path $RepoRootDir ".harness/loop/packs/android/roborazzi.md")) | Should Be $true
        $policies = Get-Content (Join-Path $RepoRootDir ".harness/loop/POLICIES.md") -Raw
        $policies | Should Match 'foreman-record-baselines\.ps1'
    }
}

Describe "Foreman declares what it installs, for itself and for the consumer, and shows both (ADR-036)" {

    # Asked for by the human, 2026-10-05: a section in README and the guide naming every library and
    # repository Foreman uses, why, and where it comes from; Foreman's own tools kept apart from what
    # goes into a consumer repository; and the tools fetched or offered automatically wherever Foreman
    # is installed. One manifest feeds all of it, so these keep the three in step.

    $Deps = Get-Content (Join-Path $RepoRootDir ".harness/loop/dependencies.json") -Raw | ConvertFrom-Json
    $Readme = Get-Content (Join-Path $RepoRootDir "README.md") -Raw -Encoding UTF8
    # The guide is a book of pages (docs/*.html); this section is its own page, and the book's
    # table of contents (docs/assets/guide.js) is what links to it.
    $Guide = Get-Content (Join-Path $RepoRootDir "docs/dependencies.html") -Raw -Encoding UTF8
    $Book = Get-Content (Join-Path $RepoRootDir "docs/assets/guide.js") -Raw -Encoding UTF8
    $Skill = Get-Content (Join-Path $RepoRootDir "skills/engineering/foreman/SKILL.md") -Raw -Encoding UTF8

    It "keeps two groups that never mix, each entry with a reason and a source" {
        @($Deps.foreman).Count | Should BeGreaterThan 0
        @($Deps.consumer.android).Count | Should BeGreaterThan 0
        foreach ($d in @($Deps.foreman) + @($Deps.consumer.android)) {
            "$($d.why)" | Should Not BeNullOrEmpty
            "$($d.repo)" | Should Match '^https://'
        }
        # A library that goes into the consumer's build is never also one of Foreman's own tools.
        $own = @($Deps.foreman | ForEach-Object { $_.name })
        @($Deps.consumer.android | Where-Object { $own -contains $_.name }).Count | Should Be 0
    }

    It "lists every entry, with its source, in README and in both halves of the guide's section" {
        $Readme | Should Match '## What Foreman depends on'
        $Readme | Should Match "### Foreman's own tools"
        $Readme | Should Match '### Libraries Foreman adds to your repository'
        $Guide | Should Match 'id="dependencies"'
        $Book | Should Match '"file": "dependencies\.html"'
        $Readme | Should Match '### Skills Foreman installs into your repository'
        $Guide | Should Match 'id="deps-skills"'
        foreach ($d in @($Deps.foreman) + @($Deps.consumer.android) + @($Deps.skills)) {
            $Readme.Contains($d.name) | Should Be $true
            $Readme.Contains($d.repo) | Should Be $true
            $Guide.Contains("href=`"$($d.repo)`"") | Should Be $true
        }
    }

    It "has /foreman check Foreman's own tools before every launch and ask before installing one" {
        $Skill | Should Match '## 0c\. Make sure Foreman''s own tools are here'
        $Skill | Should Match 'dependencies\.json'
        $Skill | Should Match 'Never install system software unasked'
        $Skill | Should Match '\*\*Do not\s+install those here\.\*\*'
        $zeroC = $Skill.IndexOf('## 0c.'); $one = $Skill.IndexOf('## 1. Locate the installed runtime files')
        ($zeroC -gt 0 -and $zeroC -lt $one) | Should Be $true
    }

    It "ships the manifest and the packs with the runtime, so every install has them" {
        $Skill | Should Match '`dependencies\.json`, `agents/`, `bin/`, `capabilities/`,\s*`packs/`'
        $Deps.consumer.android | Where-Object { $_.default } | ForEach-Object {
            (Test-Path (Join-Path $RepoRootDir $_.pack)) | Should Be $true
        }
    }
}

Describe "/foreman keeps Android CLI current and its skill in every Android repository (ADR-047)" {

    # Decided by the human, 2026-11-06. `android init` installs the skill for the user only, and the
    # engine runs with --setting-sources project,local (ADR-038), so only a project-level install
    # reaches it. These pin the launcher text and the manifest, not the real tool.

    $Deps = Get-Content (Join-Path $RepoRootDir ".harness/loop/dependencies.json") -Raw | ConvertFrom-Json
    $Skill = Get-Content (Join-Path $RepoRootDir "skills/engineering/foreman/SKILL.md") -Raw -Encoding UTF8

    It "declares Android CLI as an optional tool of Foreman's own, checked only in a Kotlin-Gradle repository" {
        $cli = @($Deps.foreman | Where-Object { $_.name -eq 'Android CLI' })
        $cli.Count | Should Be 1
        $cli[0].check | Should Be 'android --version'
        $cli[0].required | Should Be $false
        $cli[0].auto | Should Be $false
        $cli[0].only_when | Should Be 'build.gradle.kts'
        $Skill | Should Match 'when it has `only_when`, only if that\s+file exists at the repository root'
    }

    It "updates the tool and installs its skill at project level in step 0c, never through android init" {
        $zeroC = $Skill.IndexOf('## 0c.'); $one = $Skill.IndexOf('## 1. Locate the installed runtime files')
        $section = $Skill.Substring($zeroC, $one - $zeroC)
        $section | Should Match 'build\.gradle\.kts'
        $section | Should Match '`android update`'
        $section | Should Match 'android skills add android-cli --project=\.\s+--agent=claude-code'
        $section | Should Match 'Not `android init`'
        $section | Should Match 'Never block a run on\s+Android CLI'
    }
}

Describe "/foreman installs Matt Pocock's skills into every consumer repository as its default skills (ADR-049)" {

    # Decided by the human, 2026-11-13: every skill of mattpocock/skills, installed at project level
    # because the engine never reads the user layer (ADR-038), on every launch. Measured that day: the
    # installer is a no-op on a current repository and silently overwrites an edited skill. These pin
    # the manifest and the launcher text, not the real network install.

    $Deps = Get-Content (Join-Path $RepoRootDir ".harness/loop/dependencies.json") -Raw | ConvertFrom-Json
    $Skill = Get-Content (Join-Path $RepoRootDir "skills/engineering/foreman/SKILL.md") -Raw -Encoding UTF8

    It "declares the package in its own group, every skill, at project level for Claude Code" {
        $mp = @($Deps.skills | Where-Object { $_.repo -eq 'https://github.com/mattpocock/skills' })
        $mp.Count | Should Be 1
        $mp[0].default | Should Be $true
        $mp[0].skills | Should Be 'all'
        $mp[0].install | Should Match "add mattpocock/skills --skill '\*' --agent claude-code -y"
        $mp[0].install | Should Not Match '(^| )-g( |$)|--global'
        # Neither one of Foreman's own tools nor a library in the consumer's build.
        @($Deps.foreman + $Deps.consumer.android | Where-Object { $_.name -eq $mp[0].name }).Count | Should Be 0
    }

    It "runs step 0d after the tool check and before the runtime is located, guarding local edits" {
        $zeroC = $Skill.IndexOf('## 0c.'); $zeroD = $Skill.IndexOf("## 0d. Install Foreman's default skills")
        $one = $Skill.IndexOf('## 1. Locate the installed runtime files')
        ($zeroC -gt 0 -and $zeroD -gt $zeroC -and $zeroD -lt $one) | Should Be $true
        $section = $Skill.Substring($zeroD, $one - $zeroD)
        $section | Should Match 'Refuse to overwrite local edits'
        $section | Should Match 'git status --porcelain -- skills-lock\.json \.claude/skills'
        $section | Should Match "chore\(foreman\): install Foreman's default skills"
        $section | Should Match 'Never block a run on a default skill'
    }
}

Describe "The engine runs every Android CLI command but three, and of adb only devices and shell input (ADR-048)" {

    # Decided by the human, 2026-11-06: whatever Android CLI lets an agent do, Foreman lets it do,
    # except `android emulator stop|remove`, `android sdk remove|update` and `android update`, which
    # change what the whole machine shares; raw adb is opened only as far as the android-cli skill uses
    # it. The guard is a regex because a permission glob cannot say "adb, but only shell input".

    $AndroidGuard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-android-guard.ps1"
    $Engine = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw -Encoding UTF8

    function Invoke-AndroidGuard([string]$command) {
        $hook = @{ hook_event_name = "PreToolUse"; tool_name = "Bash"; tool_input = @{ command = $command } } | ConvertTo-Json -Depth 4 -Compress
        $null = $hook | & powershell -NoProfile -ExecutionPolicy Bypass -File $AndroidGuard 2>$null
        return $LASTEXITCODE
    }

    It "lets through Android CLI, adb devices and adb shell input in the forms the skill teaches" {
        foreach ($c in @(
            'android layout --pretty',
            'android --sdk=C:/sdk emulator start foreman-avd',
            'android sdk install platforms/android-34',
            'android skills update',
            'adb devices',
            'adb -s emulator-5556 devices -l',
            'adb shell input tap 152 23',
            'adb -s emulator-5556 shell input swipe 250 400 250 200 500',
            'adb shell input text "Hello%sworld"',
            'adb shell input text "AT\&T"',
            'adb shell input keyevent 66',
            'adb shell input $(android screen resolve --screenshot screen.png --string "tap #34")',
            'cd app && adb shell input tap 1 2',
            'git commit -m "android update and adb kill-server, mentioned in a message"')) {
            (Invoke-AndroidGuard $c) | Should Be 0
        }
    }

    It "refuses the three machine-wide Android CLI groups however they are spelled" {
        foreach ($c in @(
            'android update', 'android -v update',
            'android emulator stop emulator-5554', 'android emulator remove foreman-avd',
            'android sdk remove platforms/android-30', 'android --sdk C:/sdk sdk update',
            'ANDROID_HOME=x android sdk update', 'cmd /c "android update"',
            'x=$(android emulator stop foo)', 'C:/Users/a/AppData/AndroidCLI/android update')) {
            (Invoke-AndroidGuard $c) | Should Be 2
        }
    }

    It "refuses every other adb, a chained second command, and an operator the device's shell would run" {
        foreach ($c in @(
            'adb kill-server', 'adb reboot', 'adb uninstall com.other',
            'adb shell settings put global x 1', 'adb -s emulator-5554 shell pm clear com.x',
            'adb shell input text "a;reboot"', 'adb shell input text a\;reboot',
            'adb shell input tap 1 1; adb reboot', 'echo $(adb kill-server)', 'bash -c "adb kill-server"',
            # What Claude Code 2.1.318 warned `Bash(adb -s * shell input *)` lets through (2026-11-06).
            'adb -s x shell pm clear y shell input z',
            'adb shell input $(android screen resolve --screenshot s.png --string "tap #3; reboot")')) {
            (Invoke-AndroidGuard $c) | Should Be 2
        }
    }

    # The Proving-Ground run, 2026-11-11, verbatim: the Verifier's Journey report, written through a quoted
    # heredoc whose markdown puts `adb -s emulator-5554 shell input tap ...` between backquotes.
    It "lets through text bash never runs: a quoted heredoc body and a single-quoted string" {
        $field = [IO.File]::ReadAllText((Join-Path $RepoRootDir "tests/fixtures/android-guard-journey-report-2026-11-11.sh"), [Text.Encoding]::UTF8)
        (Invoke-AndroidGuard $field) | Should Be 0
        foreach ($c in @(
            (@('cat > r.md <<"EOF"', 'ran `adb reboot` by hand', 'EOF') -join "`n"),
            (@('cat > r.md <<\EOF', '$(adb kill-server) $(android update)', 'EOF') -join "`n"),
            (@('cat > r.md <<-''EOF''', "`t``adb reboot``", "`tEOF") -join "`n"),
            (@('cat > r.md <<''EOF''', 'adb reboot', 'android update', 'EOF', 'adb devices') -join "`n"),
            'echo ''never run `adb reboot` here''',
            'git commit -m ''loop(T-1): $(adb kill-server) is never run''',
            'echo $((1<<2))')) {
            (Invoke-AndroidGuard $c) | Should Be 0
        }
    }

    It "still reads what bash does expand: an unquoted heredoc body, double quotes, eval, and what follows a heredoc" {
        foreach ($c in @(
            (@('cat > r.md <<EOF', '$(adb kill-server)', 'EOF') -join "`n"),
            (@('cat > r.md <<EOF', '`adb reboot`', 'EOF') -join "`n"),
            (@('cat > r.md <<EOF', '$(android update)', 'EOF') -join "`n"),
            (@('cat > r.md <<''EOF''', 'x', 'EOF', 'adb reboot') -join "`n"),
            (@('echo "<<EOF"', 'adb reboot', 'EOF') -join "`n"),
            (@('x=$((1<<A))', 'adb reboot', 'A') -join "`n"),
            (@('echo x # <<EOF', 'adb reboot', 'EOF') -join "`n"),
            'echo "`adb reboot`"',
            'eval ''$(adb kill-server)''',
            'eval "adb reboot"')) {
            (Invoke-AndroidGuard $c) | Should Be 2
        }
    }

    # Measured 2026-11-11: each of the first four passed, because the guard read only the first word.
    It "reads the program a wrapper runs: timeout, env, nohup, xargs and the rest" {
        foreach ($c in @(
            'timeout 5 adb reboot', 'env adb reboot', 'nohup adb reboot', 'echo r | xargs adb reboot',
            'env -i PATH=/x adb reboot', 'xargs -I{} adb -s {} reboot', 'nice -n 5 adb reboot',
            'time adb kill-server', 'exec adb reboot', 'command adb reboot', 'stdbuf -oL adb reboot',
            'winpty adb shell', 'timeout -s KILL 5 nohup env adb reboot', 'watch -n 1 "adb reboot"',
            'env -S "adb reboot"', 'xargs sh -c "adb reboot"', 'timeout 5 android update')) {
            (Invoke-AndroidGuard $c) | Should Be 2
        }
        foreach ($c in @(
            'timeout 60 adb -s emulator-5554 shell input tap 1 2', 'command -v adb',
            'timeout 600 ./gradlew test', 'time ./gradlew assembleDebug', 'env | grep ANDROID',
            'nohup android emulator start foreman-avd', 'env ANDROID_HOME=x android layout')) {
            (Invoke-AndroidGuard $c) | Should Be 0
        }
    }

    It "has the Verifier write Journeys from the real UI, keep them, never weaken them, and drive its own AVD" {
        $Engine | Should Match '## Journeys'
        $Engine | Should Match 'never at\s+Bootstrap'
        $Engine | Should Match '`journeys/<name>\.xml`'
        $Engine | Should Match 'never drops a \*check\* or \*verify\* action'
        $Engine | Should Match 'Drive an emulator from an AVD this repository made'
        $Engine | Should Match 'Never start an AVD\s+you did not make'
        $Engine | Should Match 'Read a screen only while the app under test holds it'
        $Engine | Should Not Match '`adb` itself is denied'
    }
}

Describe "The engine never changes what other projects on the machine share" {
    # Kanso's Run 3, 2026-10-07: after a killed build left the global Gradle cache half-written, the
    # engine ran `./gradlew --stop` (every daemon of that Gradle version on the machine, other
    # projects' builds included) and moved 264 entries, then the whole transforms directory, out of
    # ~/.gradle/caches. The same day it showed it inherits the owner's own MCP servers.

    function Get-SettingsFor([string]$repo, [string]$mode) {
        $argLog = Join-Path $repo "args.txt"
        $env:FAKE_CLAUDE_ARGLOG = $argLog
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
            Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode)
            $recorded = if (Test-Path $argLog) { Get-Content $argLog -Raw } else { "" }
            return [pscustomobject]@{ Exit = $exit; Args = $recorded }
        } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue }
    }

    It "denies stopping Gradle daemons and touching the Gradle cache, in both Run Modes" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            try {
                $run = Get-SettingsFor $repo $mode
                $settingsPath = ($run.Args -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                foreach ($rule in @("Bash(*gradlew*--stop*)", "Bash(*gradle *--stop*)", "Bash(*.gradle*caches*)")) {
                    ($settings.permissions.deny -contains $rule) | Should Be $true
                }
            } finally { Remove-TestRepo -TestRepo $repo }
        }
    }

    # Measured 2026-10-07: one rule holding a backslash makes the CLI ignore the whole settings file,
    # so every deny - DECISIONS.md, the Deny List, adb - stops applying, and nothing reports it.
    It "refuses to run when a ledger rule holds a backslash, instead of silently losing every rule" {
        $repo = New-TestRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/knowledge") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/knowledge/capabilities.json") -Value '{"entries":[{"intent":"keep the build cache","deny":["Bash(*C:\\Users\\me\\.cache*)"]}]}'
            $run = Get-SettingsFor $repo "Collaborative"
            $run.Exit | Should Be 4
            $run.Args | Should Be ""
            (Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw) | Should Match 'backslash'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "ships no backslash in any rule of its own" {
        $baseline = Get-Content (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") -Raw
        $baseline.Contains('\') | Should Be $false
        $runtime = Get-Content (Join-Path $RepoRootDir ".harness/loop/run.ps1") -Raw
        @([regex]::Matches($runtime, '"(?:Bash|Edit|Write|Read)\([^"]*\)"') | Where-Object { $_.Value.Contains('\') }).Count | Should Be 0
    }
}

Describe "Nothing a person still has to check disappears, and a git that cannot answer proves nothing" {
    function New-ChecklistRepo {
        $repo = New-TestRepo
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness") -Force | Out-Null
        Set-Content -Path (Join-Path $repo ".harness/ISSUES.md") -Value @(
            "# ISSUES", "", "## Awaiting a person", "",
            "- [ ] Run 1 12 - kill the app, open it from the launcher: the splash, then Home",
            "- [ ] Run 1 22 - back from a tool goes Home; back again closes the app")
        Push-Location $repo
        try {
            & git add -A 2>$null | Out-Null
            & git -c user.email=t@l -c user.name=t commit --quiet -m "an earlier run left two unsigned items" 2>$null | Out-Null
        } finally { Pop-Location }
        return $repo
    }

    # Kanso's Run 2, 0670172: the Issues Report was regenerated from the run's own knowledge and the
    # five items Run 1 had left unsigned were gone. Nobody noticed until the owner went looking.
    It "stops a run whose iteration drops unsigned items from ISSUES.md" {
        $repo = New-ChecklistRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CLEAR:.harness/ISSUES.md|COMMIT|CONTINUE|regenerated the report", "DONE|never reached")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "3") | Should Be 4
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match 'checklist guard: 2 unsigned item\(s\) left \.harness/ISSUES\.md without being ticked'
            $log | Should Match 'Run 1 12 - kill the app'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # Counting alone passed an iteration that removed one item and added an unrelated one (ADR-037,
    # "Not solved"). An item's id has to survive, open or ticked.
    It "stops a run that swaps an unsigned item for a different one" {
        $repo = New-ChecklistRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("REPLACE:.harness/ISSUES.md:Run 1 12 - kill the app=>Run 9 99 - something else entirely|COMMIT|CONTINUE|swapped", "DONE|never reached")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "3") | Should Be 4
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match 'checklist guard: 1 unsigned item\(s\)'
            $log | Should Match 'Run 1 12 - kill the app'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "lets an item be reworded as long as it keeps its id" {
        $repo = New-ChecklistRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("REPLACE:.harness/ISSUES.md:kill the app=>not driven: close the app fully|COMMIT|DONE|reworded")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "lets an item leave by being ticked in place" {
        $repo = New-ChecklistRepo
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("TICK:.harness/ISSUES.md|COMMIT|DONE|the person signed both")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Should Be 0
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "has ENGINE.md carry unsigned items over instead of regenerating them away" {
        $engine = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw
        $engine | Should Match 'Unsigned items are carried over, never regenerated away'
        $engine | Should Not Match 'ISSUES\.md` — regenerated'
    }

    # Kanso's Run 3, 2026-10-07: the machine was shutting the run down, git failed, and the guard
    # logged all 16 baselines as removed while every one was still on disk.
    It "does not report baselines as removed when git cannot list them" {
        $repo = New-TestRepo
        try {
            $dir = Join-Path $repo "app/src/test/screenshots"
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            Set-Content -Path (Join-Path $dir "1_home.png") -Value "approved home" -Encoding ASCII
            Push-Location $repo
            try {
                & git add -A 2>$null | Out-Null
                & git -c user.email=t@l -c user.name=t commit --quiet -m "approved baseline" 2>$null | Out-Null
            } finally { Pop-Location }
            # Overwriting the index with text makes `git ls-files` fail (appending a byte does not).
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("CLEAR:.git/index|CONTINUE|git is broken now", "DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "3") | Out-Null
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Not Match 'baseline guard: removed'
            $log | Should Match 'baseline guard: git could not list the baselines'
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "A subagent reads only the part of .harness/ its role was given (ADR-040)" {
    # Kanso Run 7, 2026-10-13: across five iterations Workers and Reviewers opened DoD.md whole 15
    # times and PROJECT.md 9 times, though the Brief already carried what they needed; the T-003
    # Worker read DoD.md three times before writing a line. The hook input names the subagent
    # (agent_type) and names nothing on the main engine's own calls - measured on Claude Code 2.1.296.
    $Guard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-read-guard.ps1"
    $Root = "D:/consumer"

    function Invoke-Guard([string]$agent, [string]$tool, [hashtable]$toolInput) {
        $hook = @{ hook_event_name = "PreToolUse"; tool_name = $tool; tool_input = $toolInput; cwd = $Root }
        if ($agent) { $hook.agent_type = $agent }
        $errFile = [System.IO.Path]::GetTempFileName()
        try {
            $out = ($hook | ConvertTo-Json -Depth 5 -Compress) | & powershell -NoProfile -ExecutionPolicy Bypass -File $Guard 2> $errFile
            return [pscustomobject]@{ Exit = $LASTEXITCODE; Out = ($out -join "`n"); Err = (Get-Content $errFile -Raw) }
        } finally { Remove-Item $errFile -Force -ErrorAction SilentlyContinue }
    }

    It "lets the main engine read anything" {
        (Invoke-Guard "" "Read" @{ file_path = "$Root/.harness/run/DoD.md" }).Exit | Should Be 0
    }

    It "refuses a Worker DoD.md, PROJECT.md, ISSUES.md, the run files and the archive, and says where to look" {
        foreach ($p in @(".harness/run/DoD.md", ".harness/knowledge/PROJECT.md", ".harness/ISSUES.md",
                         ".harness/run/PLAN.md", ".harness/run/TASKS/T-003.md", ".harness/archive/ISSUES-run-6.md",
                         ".harness/loop/ENGINE.md")) {
            $r = Invoke-Guard "loop-worker" "Read" @{ file_path = "$Root/$p" }
            $r.Exit | Should Be 2
            $r.Err | Should Match 'read guard'
        }
        (Invoke-Guard "loop-worker" "Read" @{ file_path = "$Root/.harness/run/DoD.md" }).Err | Should Match 'quoted in your Brief'
    }

    It "refuses a Windows path, a relative path and a different letter case the same way" {
        (Invoke-Guard "loop-worker" "Read" @{ file_path = "D:\consumer\.harness\run\DoD.md" }).Exit | Should Be 2
        (Invoke-Guard "loop-worker" "Read" @{ file_path = ".harness/run/DoD.md" }).Exit | Should Be 2
        (Invoke-Guard "loop-worker" "Read" @{ file_path = "$Root/.Harness/Run/dod.MD" }).Exit | Should Be 2
    }

    It "lets a Worker read the code, the reference topics and DOMAIN.md" {
        foreach ($p in @("app/src/main/Main.kt", ".harness/knowledge/reference/compose.md", ".harness/knowledge/DOMAIN.md", ".harness/loop/packs/android/test-kinds.md")) {
            (Invoke-Guard "loop-worker" "Read" @{ file_path = "$Root/$p" }).Exit | Should Be 0
        }
    }

    It "holds a generic subagent to the Worker's set, so dispatching one does not dodge the guard" {
        (Invoke-Guard "general-purpose" "Read" @{ file_path = "$Root/.harness/run/DoD.md" }).Exit | Should Be 2
        (Invoke-Guard "Explore" "Read" @{ file_path = "$Root/.harness/knowledge/PROJECT.md" }).Exit | Should Be 2
    }

    It "lets a Reviewer read the evidence and POLICIES.md, but not DoD.md" {
        (Invoke-Guard "loop-reviewer" "Read" @{ file_path = "$Root/.harness/run/evidence/p1a-run5.log" }).Exit | Should Be 0
        (Invoke-Guard "loop-reviewer" "Read" @{ file_path = "$Root/.harness/loop/POLICIES.md" }).Exit | Should Be 0
        (Invoke-Guard "loop-reviewer" "Read" @{ file_path = "$Root/.harness/run/DoD.md" }).Exit | Should Be 2
    }

    It "lets a bootstrap analyst read the run and knowledge files, but never the archive" {
        (Invoke-Guard "loop-analyst" "Read" @{ file_path = "$Root/.harness/knowledge/PROJECT.md" }).Exit | Should Be 0
        (Invoke-Guard "loop-analyst" "Read" @{ file_path = "$Root/.harness/archive/ISSUES-run-6.md" }).Exit | Should Be 2
    }

    It "refuses a Grep or Glob aimed at .harness/" {
        (Invoke-Guard "loop-worker" "Grep" @{ pattern = "x"; path = ".harness" }).Exit | Should Be 2
        (Invoke-Guard "loop-worker" "Glob" @{ pattern = ".harness/**/*.md" }).Exit | Should Be 2
        (Invoke-Guard "loop-worker" "Grep" @{ pattern = "x"; path = ".harness/knowledge/reference" }).Exit | Should Be 0
    }

    # Measured: a Worker's pattern-only Grep printed lines of DoD.md, PROJECT.md and the archive.
    It "rewrites a Worker's repository-wide Grep to skip .harness/, keeping its own glob" {
        $plain = Invoke-Guard "loop-worker" "Grep" @{ pattern = "SECRET" }
        $plain.Exit | Should Be 0
        ($plain.Out | ConvertFrom-Json).hookSpecificOutput.updatedInput.glob | Should Be '!.harness/**'
        $kt = Invoke-Guard "loop-worker" "Grep" @{ pattern = "SECRET"; glob = "*.kt"; path = "app" }
        ($kt.Out | ConvertFrom-Json).hookSpecificOutput.updatedInput.glob | Should Be '*.kt,!.harness/**'
        ($kt.Out | ConvertFrom-Json).hookSpecificOutput.updatedInput.pattern | Should Be 'SECRET'
        ($kt.Out | ConvertFrom-Json).hookSpecificOutput.PSObject.Properties.Name -contains 'permissionDecision' | Should Be $false
    }

    It "lets the call through when it cannot read its input, rather than breaking every Read" {
        $errFile = [System.IO.Path]::GetTempFileName()
        "not json" | & powershell -NoProfile -ExecutionPolicy Bypass -File $Guard 2> $errFile | Out-Null
        $LASTEXITCODE | Should Be 0
        Remove-Item $errFile -Force
    }

    It "is wired into the engine's settings in both Run Modes, with forward slashes, and keeps the engine out of the archive" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            try {
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                $entry = @($settings.hooks.PreToolUse)[0]
                $entry.matcher | Should Be "Read|Grep|Glob"
                $command = @($entry.hooks)[0].command
                $command | Should Match 'bin/foreman-read-guard\.ps1'
                $command.Contains('\') | Should Be $false
                ($settings.permissions.deny -contains "Read(.harness/archive/**)") | Should Be $true
            } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
        }
    }
}

Describe "Every subagent runs in the foreground, so the Iteration never polls for a Worker" {

    # Kanso Run 9: every Worker came back "Async agent launched" and the Iteration polled - 275 wait
    # calls at 140K context, 59% of a fix phase's context. A foreground Agent call returns the Worker's
    # manifest as its result; the hook makes that the only kind of call the engine can make.

    $hook = Join-Path $RepoRootDir ".harness/loop/bin/foreman-foreground-agents.ps1"

    function Invoke-Hook([string]$json) {
        return ($json | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $hook)
    }

    It "turns a background or unspecified Agent call into a foreground one, and keeps the rest of its input" {
        foreach ($call in @(
                '{"tool_name":"Agent","tool_input":{"description":"d","prompt":"p","subagent_type":"loop-reviewer","model":"sonnet"}}',
                '{"tool_name":"Agent","tool_input":{"description":"d","prompt":"p","run_in_background":true}}',
                '{"tool_name":"Task","tool_input":{"description":"d","prompt":"p"}}')) {
            $out = (Invoke-Hook $call) | ConvertFrom-Json
            $out.hookSpecificOutput.hookEventName | Should Be "PreToolUse"
            $out.hookSpecificOutput.updatedInput.run_in_background | Should Be $false
            $out.hookSpecificOutput.updatedInput.prompt | Should Be "p"
            # No permission decision: every permission rule still applies to the call.
            $out.hookSpecificOutput.permissionDecision | Should BeNullOrEmpty
        }
    }

    It "leaves a Worker's dispatch to the Brief guard, so one hook alone rewrites it" {
        Invoke-Hook '{"tool_name":"Agent","tool_input":{"prompt":"p","subagent_type":"loop-worker"}}' | Should BeNullOrEmpty
    }

    It "leaves a foreground Agent call and every other tool alone" {
        Invoke-Hook '{"tool_name":"Agent","tool_input":{"prompt":"p","run_in_background":false}}' | Should BeNullOrEmpty
        Invoke-Hook '{"tool_name":"Read","tool_input":{"file_path":"a.kt"}}' | Should BeNullOrEmpty
        Invoke-Hook '{"tool_name":"Bash","tool_input":{"command":"sleep 1","run_in_background":true}}' | Should BeNullOrEmpty
    }

    It "is wired into the engine's settings in both Run Modes, with forward slashes" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            try {
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                $entry = @($settings.hooks.PreToolUse | Where-Object { $_.matcher -eq "Agent|Task" })
                $entry.Count | Should Be 1
                $command = @($entry[0].hooks)[0].command
                $command | Should Match 'bin/foreman-foreground-agents\.ps1'
                $command.Contains('\') | Should Be $false
            } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
        }
    }
}

Describe "The engine is given only the tools it works with" {

    # Kanso A/B, 2026-10-20: the first call of an Iteration carried 38,383 tokens before reading
    # anything, every built-in tool's schema among them. Seven saved runs used twelve tools; Monitor,
    # ToolSearch and ScheduleWakeup only ever waited.

    It "passes an explicit tool list that keeps the working tools and drops the waiting ones" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            try {
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $recorded = Get-Content $argLog -Raw
                $recorded | Should Match "--tools Bash,Read,Edit,Write,Glob,Grep,Agent,TaskStop,Skill( |$)"
                foreach ($dropped in @("Monitor", "ToolSearch", "ScheduleWakeup", "WebSearch", "Workflow")) {
                    $recorded | Should Not Match "--tools [^ ]*$dropped"
                }
            } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
        }
    }
}

Describe "A long text file is read in parts, by the engine and by every subagent" {
    # Seven saved Kanso runs, measured 2026-10-20: 125 whole-file reads of text over 20,000 characters,
    # 4.1 million characters in all. Workers read ToolScreen.kt (63 KB) whole at least seven times and
    # the Iteration read ISSUES.md (63 KB) whole; a file read whole is re-sent on every later call.
    $Guard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-read-guard.ps1"

    function Invoke-SizeGuard([string]$root, [string]$agent, [hashtable]$toolInput) {
        $hook = @{ hook_event_name = "PreToolUse"; tool_name = "Read"; tool_input = $toolInput; cwd = $root }
        if ($agent) { $hook.agent_type = $agent }
        $errFile = [System.IO.Path]::GetTempFileName()
        try {
            $out = ($hook | ConvertTo-Json -Depth 5 -Compress) | & powershell -NoProfile -ExecutionPolicy Bypass -File $Guard 2> $errFile
            return [pscustomobject]@{ Exit = $LASTEXITCODE; Out = ($out -join "`n"); Err = (Get-Content $errFile -Raw) }
        } finally { Remove-Item $errFile -Force -ErrorAction SilentlyContinue }
    }

    $root = Join-Path ([System.IO.Path]::GetTempPath()) ("size-guard-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
    New-Item -ItemType Directory -Path (Join-Path $root "app") -Force | Out-Null
    $long = Join-Path $root "app/ToolScreen.kt"
    Set-Content -Path $long -Value (@(1..1200 | ForEach-Object { "    val line$_ = remember { mutableStateOf($_) } // padding" }))
    Set-Content -Path (Join-Path $root "app/Small.kt") -Value "class Small"
    [System.IO.File]::WriteAllBytes((Join-Path $root "app/shot.png"), (New-Object byte[] 90000))

    It "refuses a whole read of a long text file, from a Worker and from the engine itself, and says how to read it" {
        foreach ($agent in @("loop-worker", "")) {
            $r = Invoke-SizeGuard $root $agent @{ file_path = $long }
            $r.Exit | Should Be 2
            $r.Err | Should Match "offset"
            $r.Err | Should Match "limit"
            $r.Err | Should Match "1200 lines"
        }
    }

    # ADR-056: the Photo-Edit-Toolbox runs met this refusal 141 times; a subagent's next call was a Grep or
    # a shell `wc -l` the shell guard refused too. The refusal now carries the file's outline.
    It "gives a long file's outline with line numbers, so the next Read can name its range" {
        $kt = Join-Path $root "app/NoseBridgeWarp.kt"
        Set-Content -Path $kt -Value (@("package x", "", "/** KDoc */", "internal class NoseBridgeWarp(", "    private val a: Int,", ") {") +
            @(1..600 | ForEach-Object { "        val padding$_ = $_ // keeps the file long enough to be refused" }) +
            @("    private fun bend(t: Float): Float = t", "    override fun apply() { }", "}", "data class Bend(val t: Float)"))
        $r = Invoke-SizeGuard $root "loop-worker" @{ file_path = $kt }
        $r.Exit | Should Be 2
        $r.Err | Should Match 'Outline \(line: text\)'
        $r.Err | Should Match '(?m)^  4: internal class NoseBridgeWarp\(\r?$'
        $r.Err | Should Match '(?m)^  607: private fun bend\(t: Float\): Float = t'
        $r.Err | Should Match '(?m)^  608: override fun apply\(\)'
        $r.Err | Should Match '(?m)^  610: data class Bend'
        $r.Err | Should Not Match 'val padding'

        $md = Join-Path $root "POLICIES.md"
        Set-Content -Path $md -Value (@("# POLICIES", "", "## Retry and Abandonment Policy") + @(1..400 | ForEach-Object { "A paragraph of policy text that is long enough to make the file large, line $_." }) + @("### Review Standards", "body"))
        $r = Invoke-SizeGuard $root "loop-reviewer" @{ file_path = $md }
        $r.Err | Should Match '(?m)^  1: # POLICIES\r?$'
        $r.Err | Should Match '(?m)^  3: ## Retry and Abandonment Policy\r?$'
        $r.Err | Should Match '(?m)^  404: ### Review Standards\r?$'

        $patch = Join-Path $root "p3-diff.patch"
        Set-Content -Path $patch -Value (@("diff --git a/core/A.kt b/core/A.kt", "--- a/core/A.kt") + @(1..400 | ForEach-Object { "+    val added$_ = $_ // a line of the change under review" }) + @("diff --git a/core/B.kt b/core/B.kt", "+x"))
        $r = Invoke-SizeGuard $root "loop-reviewer" @{ file_path = $patch }
        $r.Err | Should Match '(?m)^  1: diff --git a/core/A\.kt b/core/A\.kt\r?$'
        $r.Err | Should Match '(?m)^  403: diff --git a/core/B\.kt b/core/B\.kt\r?$'

        # Past 60 entries the outline stops and says how many it left out.
        $many = Join-Path $root "app/Many.kt"
        Set-Content -Path $many -Value (@(1..400 | ForEach-Object { "fun f$_() = $_ // a function per line, enough of them to pass the size limit" }))
        $r = Invoke-SizeGuard $root "loop-worker" @{ file_path = $many }
        $r.Err | Should Match '(?m)^  60: fun f60'
        $r.Err | Should Not Match '(?m)^  61: '
        $r.Err | Should Match '\.\.\. 340 more; Grep for the rest\.'

        # A file with no outline to give (the padding-only ToolScreen.kt) gets the refusal alone.
        (Invoke-SizeGuard $root "loop-worker" @{ file_path = $long }).Err | Should Not Match 'Outline'
    }

    It "lets the same file through when the read names a limit, and lets short files and images through whole" {
        (Invoke-SizeGuard $root "loop-worker" @{ file_path = $long; offset = 400; limit = 300 }).Exit | Should Be 0
        (Invoke-SizeGuard $root "loop-worker" @{ file_path = (Join-Path $root "app/Small.kt") }).Exit | Should Be 0
        (Invoke-SizeGuard $root "loop-worker" @{ file_path = (Join-Path $root "app/shot.png") }).Exit | Should Be 0
        (Invoke-SizeGuard $root "loop-worker" @{ file_path = (Join-Path $root "app/Missing.kt") }).Exit | Should Be 0
    }

    It "resolves a path relative to the repository" {
        (Invoke-SizeGuard $root "loop-reviewer" @{ file_path = "app/ToolScreen.kt" }).Exit | Should Be 2
    }

    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}

Describe "A Phase's file scopes are checked by a script, not by eye (ENGINE.md 6.6)" {
    # The three checks of 6.6 - scopes disjoint, every change inside its task's scope, the union equal to
    # git status - were the Iteration's own reading of manifests against git. One command now answers
    # all three, from the task files' Declared File Scope lines and the working tree.
    $Script = Join-Path $RepoRootDir ".harness/loop/bin/foreman-check-scope.ps1"

    function New-ScopeRepo {
        $r = Join-Path ([System.IO.Path]::GetTempPath()) ("scope-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path (Join-Path $r ".harness/run/TASKS") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $r "app/src") -Force | Out-Null
        Push-Location $r
        try {
            $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
            & git init -q 2>$null; & git config user.email t@t; & git config user.name t
            Set-Content "app/src/A.kt" "a"; Set-Content "app/src/B.kt" "b"; Set-Content "app/src/Nav.kt" "n"
            # The shape Kanso's task files use, verbatim apart from the paths.
            Set-Content ".harness/run/TASKS/T-001.md" "- **Declared File Scope:** ``app/src/A.kt``, ``app/src/ATest.kt`` (tests only in the second)"
            Set-Content ".harness/run/TASKS/T-002.md" "- **Declared File Scope:** ``app/src/B.kt``"
            & git add -A 2>$null; & git commit -q -m base 2>$null
            $ErrorActionPreference = $old
        } finally { Pop-Location }
        return $r
    }
    function Invoke-Scope([string]$repo, [string[]]$a) {
        Push-Location $repo
        try { $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $Script @a 2>&1; return [pscustomobject]@{ Exit = $LASTEXITCODE; Out = ($out -join "`n") } }
        finally { Pop-Location }
    }

    It "passes when every change sits inside the scope of exactly one task of the Phase" {
        $r = New-ScopeRepo
        try {
            Set-Content (Join-Path $r "app/src/A.kt") "a2"; Set-Content (Join-Path $r "app/src/ATest.kt") "t"; Set-Content (Join-Path $r "app/src/B.kt") "b2"
            $res = Invoke-Scope $r @("-Tasks", "T-001,T-002")
            $res.Exit | Should Be 0
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "fails, naming the file, when a change is in no task's scope" {
        $r = New-ScopeRepo
        try {
            Set-Content (Join-Path $r "app/src/A.kt") "a2"; Set-Content (Join-Path $r "app/src/Nav.kt") "n2"
            $res = Invoke-Scope $r @("-Tasks", "T-001,T-002")
            $res.Exit | Should Be 3
            $res.Out | Should Match "app/src/Nav.kt"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "fails when two tasks of the Phase declare the same file" {
        $r = New-ScopeRepo
        try {
            Set-Content (Join-Path $r ".harness/run/TASKS/T-002.md") "- **Declared File Scope:** ``app/src/B.kt``, ``app/src/A.kt``"
            $res = Invoke-Scope $r @("-Tasks", "T-001,T-002")
            $res.Exit | Should Be 3
            $res.Out | Should Match "app/src/A.kt"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "accepts the Wiring Worker's shared files, and ignores .harness/" {
        $r = New-ScopeRepo
        try {
            Set-Content (Join-Path $r "app/src/Nav.kt") "n2"; Set-Content (Join-Path $r ".harness/run/STATE.md") "s"
            $res = Invoke-Scope $r @("-Tasks", "T-001", "-Wiring", "app/src/Nav.kt")
            $res.Exit | Should Be 0
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # Kanso A/B, arm C, 2026-10-20: bootstrap wrote every scope as a list, one path per line, and the
    # Iteration had to rewrite them onto one line before the script could read them. The shape is verbatim.
    It "reads a Declared File Scope written as a list, one path per line" {
        $r = New-ScopeRepo
        try {
            Set-Content (Join-Path $r ".harness/run/TASKS/T-001.md") @(
                "- **Declared File Scope:**",
                "  - ``app/src/A.kt``",
                "  - ``app/src/ATest.kt`` (new)",
                "- **Model Tier:** Fast")
            Set-Content (Join-Path $r "app/src/A.kt") "a2"; Set-Content (Join-Path $r "app/src/ATest.kt") "t"
            $res = Invoke-Scope $r @("-Tasks", "T-001")
            $res.Exit | Should Be 0
            Set-Content (Join-Path $r "app/src/B.kt") "b2"
            (Invoke-Scope $r @("-Tasks", "T-001")).Exit | Should Be 3
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # Same run: the Runtime republishes .harness/loop/agents/ into .claude/agents/ before every Iteration,
    # so a consumer whose committed copy is older shows that file changed. It is the Runtime's, not a
    # Worker's; the Iteration had to overrule the script to see that.
    It "ignores the agent definitions the Runtime publishes, and nothing else under .claude/" {
        $r = New-ScopeRepo
        try {
            New-Item -ItemType Directory -Path (Join-Path $r ".harness/loop/agents") -Force | Out-Null
            New-Item -ItemType Directory -Path (Join-Path $r ".claude/agents") -Force | Out-Null
            Set-Content (Join-Path $r ".harness/loop/agents/loop-analyst.md") "new"
            Set-Content (Join-Path $r ".claude/agents/loop-analyst.md") "new"
            (Invoke-Scope $r @("-Tasks", "T-001")).Exit | Should Be 0
            Set-Content (Join-Path $r ".claude/agents/my-own-agent.md") "x"
            $res = Invoke-Scope $r @("-Tasks", "T-001")
            $res.Exit | Should Be 3
            $res.Out | Should Match "my-own-agent"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "fails on a task file with no Declared File Scope it can read, rather than passing it" {
        $r = New-ScopeRepo
        try {
            Set-Content (Join-Path $r ".harness/run/TASKS/T-002.md") "- **Declared File Scope:** the screen files"
            $res = Invoke-Scope $r @("-Tasks", "T-002")
            $res.Exit | Should Be 3
            $res.Out | Should Match "T-002"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Describe "A Worker can compile its own work, and run nothing else (ADR-044)" {
    # Kanso A/B, arm C, 2026-10-20: both Fast Workers that failed Phase 2 wrote code they could not
    # compile - a missing import, and a test that compared px with dp. Each failure cost a revert and a
    # Capable retry. Decided by the human the same day: a Worker gets one compile check, nothing more.
    $Compile = Join-Path $RepoRootDir ".harness/loop/bin/foreman-compile.ps1"
    $Shell   = Join-Path $RepoRootDir ".harness/loop/bin/foreman-subagent-shell.ps1"

    function Invoke-ShellGuard([string]$agent, [string]$command) {
        $hook = @{ hook_event_name = "PreToolUse"; tool_name = "Bash"; tool_input = @{ command = $command }; cwd = "D:/consumer" }
        if ($agent) { $hook.agent_type = $agent }
        $errFile = [System.IO.Path]::GetTempFileName()
        try {
            $null = ($hook | ConvertTo-Json -Depth 5 -Compress) | & powershell -NoProfile -ExecutionPolicy Bypass -File $Shell 2> $errFile
            return [pscustomobject]@{ Exit = $LASTEXITCODE; Err = (Get-Content $errFile -Raw) }
        } finally { Remove-Item $errFile -Force -ErrorAction SilentlyContinue }
    }

    It "lets a Worker run the compile check, in the exact form the Brief gives" {
        foreach ($c in @(
                "powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1",
                "powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1 -Module app",
                "powershell -NoProfile -ExecutionPolicy Bypass -File .harness/loop/bin/foreman-compile.ps1 -Module core:imagecrop -Variant Debug")) {
            (Invoke-ShellGuard "loop-worker" $c).Exit | Should Be 0
        }
    }

    It "refuses a Worker, or any subagent, every other command - tests, git, and the compile check chained to anything" {
        foreach ($agent in @("loop-worker", "general-purpose")) {
            foreach ($c in @(
                    "./gradlew :app:testDebugUnitTest",
                    "git status",
                    "powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1 -Module app; git push",
                    "powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1 -Module app && ./gradlew test",
                    "powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1 -Module 'app;rm'")) {
                $r = Invoke-ShellGuard $agent $c
                $r.Exit | Should Be 2
                $r.Err | Should Match "foreman-compile"
            }
        }
    }

    # ADR-056: of 128 refusals in the Photo-Edit-Toolbox runs, 4 wrapped the compile check in a `cd` or a
    # `| tail`; the rest used the shell for what Glob, Grep, Read, Edit and Write do. The commands below are
    # the shapes those Workers sent, shortened.
    It "names, in its refusal, the tool that does what the command was for" {
        $cases = [ordered]@{
            "ls D:/a/core/src/main/java/x/reshape/"                                                   = 'use the Glob tool'
            "cd D:/a/sample/src; ls main/java/x/panels | grep -iE vignette"                         = 'use the Glob tool'
            "grep -n Inpaint D:/a/core/src/Inpaint.kt"                                                = 'use the Grep tool'
            'powershell -NoProfile -Command "Select-String -Path D:/a/EditHistory.kt -Pattern fun"'  = 'use the Grep tool'
            "wc -l D:/a/core/src/main/java/x/PhotoPreview.kt D:/a/core/src/main/java/x/PhotoEditor.kt" = 'output_mode `count`'
            'powershell -NoProfile -Command "(Get-Item D:/a/landmarks.json).Length"'                   = 'output_mode `count`'
            "cat D:/a/docs/meitu/p3-skin.md"                                                          = 'use the Read tool with offset and limit'
            "sed -i 's/assertEquals/assertTrue/' D:/a/core/src/test/x/WorkerTest.kt"                  = 'use the Edit tool'
            "cd D:/a/core/src/main/java/x && python - <<'E'`np='SkinColor.kt'`nE"                    = 'use the Edit tool'
            "echo noop"                                                                               = 'say it in your report'
            "cd D:/a && powershell -NoProfile -File D:/a/.harness/loop/bin/foreman-compile.ps1 -Module core" = 'no `cd` first'
            "powershell -NoProfile -File D:/a/.harness/loop/bin/foreman-compile.ps1 -Module core 2>&1 | tail -40" = 'no `\| tail`'
        }
        foreach ($c in $cases.Keys) {
            $r = Invoke-ShellGuard "loop-worker" $c
            $r.Exit | Should Be 2
            # A PowerShell pipe wraps stderr at the console's width, so a space may arrive as a line break.
            $r.Err | Should Match ('a Worker runs one command, alone' -replace ' ', '\s+')
            $r.Err | Should Match ($cases[$c] -replace ' ', '\s+')
        }
        # A command with no tool to point at gets the refusal alone.
        $r = Invoke-ShellGuard "loop-worker" "git status"
        $r.Err | Should Not Match 'use\s+the\s+\w+\s+tool'
    }

    It "leaves the engine's own shell alone" {
        (Invoke-ShellGuard "" "./gradlew :app:testDebugUnitTest").Exit | Should Be 0
    }

    It "gives the Worker definition the shell, and wires the guard in both Run Modes" {
        (Get-Content (Join-Path $RepoRootDir ".harness/loop/agents/loop-worker.md") -TotalCount 5) -join "`n" | Should Match "tools: Read, Write, Edit, Glob, Grep, Bash"
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            try {
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                $entry = @($settings.hooks.PreToolUse | Where-Object { $_.matcher -eq "Bash" })
                $entry.Count | Should Be 1
                @($entry[0].hooks)[0].command | Should Match 'bin/foreman-subagent-shell\.ps1'
                if ($mode -eq "Collaborative") {
                    ($settings.permissions.allow -contains "Bash(powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1*)") | Should Be $true
                }
            } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
        }
    }

    function New-CompileRepo([int]$exitCode, [string[]]$lines) {
        $r = Join-Path ([System.IO.Path]::GetTempPath()) ("compile-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path $r -Force | Out-Null
        $body = @("@echo off", "echo ARGS %*") + @($lines | ForEach-Object { "echo $_" }) + @("exit /b $exitCode")
        Set-Content -Path (Join-Path $r "gradlew.bat") -Value $body -Encoding ascii
        return $r
    }
    function Invoke-Compile([string]$repo, [string[]]$a, [string]$from = "") {
        $bin = Join-Path $repo ".harness/loop/bin"
        New-Item -ItemType Directory -Path $bin -Force | Out-Null
        Copy-Item $Compile $bin -Force
        $where = if ($from) { Join-Path $repo $from } else { $repo }
        New-Item -ItemType Directory -Path $where -Force | Out-Null
        Push-Location $where
        try { $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $bin "foreman-compile.ps1") @a 2>&1; return [pscustomobject]@{ Exit = $LASTEXITCODE; Out = ($out -join "`n") } }
        finally { Pop-Location }
    }

    # Kanso A/B, arm D, 2026-10-21: three Workers dispatched in parallel had their shell start in
    # .harness/, where the Iteration's own shell stood; the relative path failed with exit 127, and the
    # absolute path they tried next was refused by the guard. Compiling must not depend on the shell's cwd.
    It "compiles the repository it belongs to, whatever directory the shell starts in" {
        $r = New-CompileRepo 0 @("BUILD SUCCESSFUL in 2s")
        try {
            $res = Invoke-Compile $r @("-Module", "app") ".harness"
            $res.Exit | Should Be 0
            $res.Out | Should Match "compile check passed"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "lets a Worker name the compile check by its absolute path, and still refuses anything chained to it" {
        foreach ($c in @(
                "powershell -NoProfile -File D:/Valve/Personal/Kanso-ab-d/.harness/loop/bin/foreman-compile.ps1 -Module app",
                "powershell -NoProfile -File /d/Valve/Personal/Kanso-ab-d/.harness/loop/bin/foreman-compile.ps1 -Module app",
                'powershell -NoProfile -File "D:\My Repos\Kanso\.harness\loop\bin\foreman-compile.ps1" -Module app',
                "powershell -NoProfile -File ../.harness/loop/bin/foreman-compile.ps1")) {
            (Invoke-ShellGuard "loop-worker" $c).Exit | Should Be 0
        }
        foreach ($c in @(
                "cd D:/Valve/Personal/Kanso-ab-d && powershell -NoProfile -File .harness/loop/bin/foreman-compile.ps1 -Module app",
                "powershell -NoProfile -File D:/x/.harness/loop/bin/foreman-compile.ps1 -Module app; git push",
                'powershell -NoProfile -File "D:/x/.harness/loop/bin/foreman-compile.ps1"; git status',
                "powershell -NoProfile -File D:/x/evil.ps1",
                "powershell -NoProfile -File D:/x/.harness/loop/bin/foreman-compile.ps1.evil.ps1")) {
            (Invoke-ShellGuard "loop-worker" $c).Exit | Should Be 2
        }
    }

    It "compiles the module's code and its unit tests, and runs no test" {
        $r = New-CompileRepo 0 @("BUILD SUCCESSFUL in 9s")
        try {
            $res = Invoke-Compile $r @("-Module", "app")
            $res.Exit | Should Be 0
            $res.Out | Should Match ":app:compileDebugUnitTestKotlin"
            $res.Out | Should Not Match "testDebugUnitTest "
            $res.Out | Should Match "compile check passed"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "compiles one at a time when three Workers compile at once (ADR-067)" {
        $r = New-CompileRepo 0 @()
        try {
            Set-Content -Path (Join-Path $r "gradlew.bat") -Encoding ascii -Value @(
                '@echo off', 'mkdir "%~dp0busy" 2>nul || (echo e: two compiles at once & exit /b 1)',
                'ping -n 3 127.0.0.1 >nul', 'rmdir "%~dp0busy"', 'echo BUILD SUCCESSFUL in 2s', 'exit /b 0')
            $bin = Join-Path $r ".harness/loop/bin"
            New-Item -ItemType Directory -Path $bin -Force | Out-Null
            Copy-Item $Compile $bin
            $runs = @(1..3 | ForEach-Object {
                $p = Start-Process powershell -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $bin "foreman-compile.ps1"), '-Module', 'app') -RedirectStandardOutput (Join-Path $r "$_.txt") -PassThru -WindowStyle Hidden
                $null = $p.Handle
                $p
            })
            $runs | ForEach-Object { $_.WaitForExit() }
            ($runs | ForEach-Object { $_.ExitCode }) -join ',' | Should Be '0,0,0'
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "reports the compiler's errors and its exit code when the code does not compile" {
        $r = New-CompileRepo 1 @("e: file:///D:/r/app/src/test/AdjustSheetTest.kt:108:30 Unresolved reference 'getOrNull'.", "w: some warning", "BUILD FAILED in 12s")
        try {
            $res = Invoke-Compile $r @("-Module", "app")
            $res.Exit | Should Be 1
            $res.Out | Should Match "AdjustSheetTest.kt:108:30 Unresolved reference 'getOrNull'"
            $res.Out | Should Not Match "some warning"
            $res.Out | Should Match "compile check FAILED"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "refuses a module or variant name that is not a plain name, and a repository it cannot compile" {
        $r = New-CompileRepo 0 @()
        try {
            (Invoke-Compile $r @("-Module", "app;del")).Exit | Should Be 2
            (Invoke-Compile $r @("-Module", "app", "-Variant", "Debug x")).Exit | Should Be 2
            Remove-Item (Join-Path $r "gradlew.bat")
            $res = Invoke-Compile $r @("-Module", "app")
            $res.Exit | Should Be 4
            $res.Out | Should Match "no compile check"
        } finally { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

Describe "run.ps1 sends each Stage only the ENGINE.md sections it uses (ADR-046)" {

    # A spec with every shape the cut has to handle: a marked section with a child, a marked section
    # whose child is also cut, a Mode marker, and a fenced block holding a marker and a heading that
    # are text, not structure.
    $SyntheticSpec = @(
        "# Spec",
        "# 1. Core",
        "core text",
        "<!-- foreman-omit: build verify -->",
        "# 5. Boot",
        "boot text",
        "## 5.1 Boot sub",
        "boot sub text",
        "# 6. Iter",
        "iter text",
        '```',
        "<!-- foreman-omit: build -->",
        "# fenced heading",
        '```',
        "after fence text",
        "<!-- foreman-omit: build -->",
        "# 11. Verify",
        "verify text",
        "## Human requests",
        "hvr text",
        "# 13. Quality",
        "quality text",
        "<!-- foreman-omit: collaborative -->",
        "# 14. Mode",
        "mode text")

    function New-StageRepo([string]$state, [string[]]$spec) {
        $repo = New-TestRepo
        Set-Content -Path (Join-Path $repo ".harness/loop/ENGINE.md") -Value $spec -Encoding UTF8
        # Autonomous mode refuses to start without the Deny List this ledger carries.
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
        Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/")
        if ($state -ne "") {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/run") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/run/STATE.md") -Value $state
        }
        return $repo
    }

    # Runs the queue and returns the system prompt each invocation received, in order.
    function Get-StageSpecs([string]$repo, [string[]]$directives, [string[]]$extra = @()) {
        $specLog = Join-Path $repo "specs.txt"
        $env:FAKE_CLAUDE_SPECLOG = $specLog
        try {
            Set-FakeClaudeQueue -TestRepo $repo -Directives $directives
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs (@("-MaxIterations", "$($directives.Count)") + $extra) | Out-Null
        } finally { Remove-Item Env:\FAKE_CLAUDE_SPECLOG -ErrorAction SilentlyContinue }
        if (-not (Test-Path $specLog)) { return ,@() }
        # The comma keeps a one-spec result an array: PowerShell unrolls it into a string otherwise.
        return ,@(((Get-Content $specLog -Raw) -split "=====SPEC=====\r?\n") | Where-Object { $_.Trim() -ne "" })
    }

    It "cuts Bootstrap and Final Verification from a build Iteration, keeping their headings as pointers" {
        $repo = New-StageRepo "- **DONE-candidate:** no" $SyntheticSpec
        try {
            $spec = (Get-StageSpecs $repo @("DONE|ok"))[0]
            foreach ($kept in @("core text", "iter text", "after fence text", "quality text", "# 5. Boot", "# 11. Verify")) {
                $spec.Contains($kept) | Should Be $true
            }
            foreach ($cut in @("boot text", "5.1 Boot sub", "boot sub text", "verify text", "Human requests", "hvr text", "mode text")) {
                $spec.Contains($cut) | Should Be $false
            }
            $spec.Contains("Not loaded for this Iteration (Stage: build, Run Mode: Collaborative; ADR-046)") | Should Be $true
            # A marker never reaches the engine, but a fenced one is text and stays, with its heading.
            $spec | Should Match "(?m)^<!-- foreman-omit: build -->\r?\n# fenced heading"
            ([regex]::Matches($spec, "foreman-omit")).Count | Should Be 1
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "keeps the Verification Ledger's instructions out of a build Iteration and gives them to the Verifier" {
        $real = [System.IO.File]::ReadAllLines((Join-Path $RepoRootDir ".harness/loop/ENGINE.md"))
        foreach ($case in @(@("- **DONE-candidate:** no", $false), @("- **DONE-candidate:** yes", $true))) {
            $repo = New-StageRepo $case[0] $real
            try {
                $spec = (Get-StageSpecs $repo @("DONE|ok"))[0]
                $spec.Contains("foreman-verify-scope.ps1 -Final") | Should Be $case[1]
                $spec.Contains("Update the ledger as you prove each criterion") | Should Be $case[1]
            } finally { Remove-TestRepo -TestRepo $repo }
        }
    }

    It "gives the Verifier Final Verification and its children, and still no Bootstrap" {
        $repo = New-StageRepo "- **DONE-candidate:** yes" $SyntheticSpec
        try {
            $spec = (Get-StageSpecs $repo @("DONE|ok"))[0]
            foreach ($kept in @("iter text", "verify text", "Human requests", "hvr text", "Stage: verify")) { $spec.Contains($kept) | Should Be $true }
            foreach ($cut in @("boot text", "boot sub text", "mode text")) { $spec.Contains($cut) | Should Be $false }
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "gives the Bootstrap everything but Run Mode, and Run Mode too when the run is Autonomous" {
        $repo = New-StageRepo "" $SyntheticSpec
        try {
            $spec = (Get-StageSpecs $repo @("DONE|ok"))[0]
            foreach ($kept in @("boot text", "boot sub text", "verify text", "hvr text")) { $spec.Contains($kept) | Should Be $true }
            $spec.Contains("mode text") | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
        $repo = New-StageRepo "" $SyntheticSpec
        try {
            $spec = (Get-StageSpecs $repo @("DONE|ok") @("-Mode", "Autonomous"))[0]
            $spec.Contains("mode text") | Should Be $true
            $spec.Contains("Not loaded") | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    # The cached prefix is what makes a re-sent system prompt cheap; a spec that varied between two
    # build Iterations would turn every call's cache read into a cache write.
    It "sends two build Iterations byte-identical specs, and deletes each cut copy after the Iteration" {
        $repo = New-StageRepo "- **DONE-candidate:** no" $SyntheticSpec
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            $specs = Get-StageSpecs $repo @("CONTINUE|one", "DONE|two")
            $specs.Count | Should Be 2
            $specs[0] | Should BeExactly $specs[1]
            $paths = @([regex]::Matches((Get-Content $argLog -Raw), "\S*loop-engine-[0-9a-f]{32}\.md") | ForEach-Object { $_.Value })
            $paths.Count | Should Be 2
            foreach ($p in $paths) { Test-Path $p | Should Be $false }
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    It "sends ENGINE.md itself, whole, under -FullEngineSpec" {
        $repo = New-StageRepo "- **DONE-candidate:** no" $SyntheticSpec
        try {
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            $spec = (Get-StageSpecs $repo @("DONE|ok") @("-FullEngineSpec"))[0]
            foreach ($kept in @("boot text", "verify text", "mode text", "<!-- foreman-omit: build verify -->")) { $spec.Contains($kept) | Should Be $true }
            (Get-Content $argLog -Raw) | Should Match "\.harness[\\/]loop[\\/]ENGINE\.md"
        } finally {
            Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
            Remove-TestRepo -TestRepo $repo
        }
    }

    # The risk the proposal named: a rule a Stage needs, living in a section that Stage does not get.
    # Each Stage below is checked against the shipped ENGINE.md for the sections its algorithm walks.
    $RealSpec = [System.IO.File]::ReadAllLines((Join-Path $RepoRootDir ".harness/loop/ENGINE.md"))
    $AlwaysKept = @("# 1. Identity and Mission", "## Execution Status", "# 7. The Decision Queue",
        "## Abandonment", "## Tiered Mutability", "# 9. The Resume Block", "**Unsigned items are carried over",
        "# 12. Capabilities", "# 13. Quality and Anti-Goals",
        "## 6.1 Recover", "## 6.2 Consume decisions", "## 6.3 Orient", "## 6.4 Select the Phase",
        "## 6.5 Dispatch Workers", "## 6.6 Verify scope, then wire", "## 6.7 Build and Test once",
        "## 6.8 Fresh-Context Review", "## 6.9 Reconcile", "## 6.10 Persist", "## 6.11 Report")
    $BootstrapBody = 'If `.harness/run/` does not exist, this invocation is the Bootstrap'
    $VerifierBody = "this invocation is the **Verifier**"
    $RequestsBody = "The request is a numbered checklist"
    $AutonomousBody = "## 14.1 Decisions become assumptions"

    It "keeps every section a build Iteration walks in the shipped ENGINE.md, and cuts at least 15 KB" {
        $repo = New-StageRepo "- **DONE-candidate:** no" $RealSpec
        try {
            $spec = (Get-StageSpecs $repo @("DONE|ok"))[0]
            foreach ($kept in $AlwaysKept) { $spec.Contains($kept) | Should Be $true }
            foreach ($cut in @($BootstrapBody, $VerifierBody, $RequestsBody, $AutonomousBody)) { $spec.Contains($cut) | Should Be $false }
            $full = (Get-Item (Join-Path $RepoRootDir ".harness/loop/ENGINE.md")).Length
            ($full - [System.Text.Encoding]::UTF8.GetByteCount($spec)) -ge 15000 | Should Be $true
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "keeps the Verifier's whole algorithm in the shipped ENGINE.md, and Run Mode when Autonomous" {
        $repo = New-StageRepo "- **PARTIAL-candidate:** yes" $RealSpec
        try {
            $spec = (Get-StageSpecs $repo @("DONE|ok") @("-Mode", "Autonomous"))[0]
            foreach ($kept in ($AlwaysKept + @($VerifierBody, $RequestsBody, $AutonomousBody, "## 14.4 Ending a run"))) { $spec.Contains($kept) | Should Be $true }
            $spec.Contains($BootstrapBody) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "keeps Bootstrap and Final Verification for the Bootstrap in the shipped ENGINE.md" {
        $repo = New-StageRepo "" $RealSpec
        try {
            $spec = (Get-StageSpecs $repo @("DONE|ok"))[0]
            foreach ($kept in ($AlwaysKept + @($BootstrapBody, $VerifierBody, $RequestsBody))) { $spec.Contains($kept) | Should Be $true }
            $spec.Contains($AutonomousBody) | Should Be $false
        } finally { Remove-TestRepo -TestRepo $repo }
    }
}

Describe "Knowledge is reached only through Foreman-Knowledge's port (ADR-051)" {

    # Decided by the human, 2026-11-13: Foreman calls knowledge.py's three commands and never reads or
    # writes the entry format itself. Measured the same day on a copy: `knowledge.py add` on a
    # hand-written PROJECT.md regenerated it from the one new entry and dropped every earlier
    # Constraint, so PROJECT.md is denied only where the Knowledge is kept as entries, and a repository
    # that has entries but no port does not start.
    $Baseline = Get-Content (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") -Raw | ConvertFrom-Json
    $Deps = Get-Content (Join-Path $RepoRootDir ".harness/loop/dependencies.json") -Raw | ConvertFrom-Json
    $Skill = Get-Content (Join-Path $RepoRootDir "skills/engineering/foreman/SKILL.md") -Raw -Encoding UTF8
    $Spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw -Encoding UTF8
    $Port = "python -I .harness/org/skills/dream/scripts/knowledge.py"

    function New-KnowledgeRepo([switch]$Entries, [switch]$WithPort) {
        $repo = New-TestRepo
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
        Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
        New-Item -ItemType Directory -Path (Join-Path $repo ".harness/knowledge") -Force | Out-Null
        Set-Content -Path (Join-Path $repo ".harness/knowledge/PROJECT.md") -Value "# PROJECT KNOWLEDGE"
        if ($Entries) { New-Item -ItemType Directory -Path (Join-Path $repo ".harness/knowledge/lessons") -Force | Out-Null }
        if ($WithPort) {
            New-Item -ItemType Directory -Path (Join-Path $repo ".harness/org/skills/dream/scripts") -Force | Out-Null
            Set-Content -Path (Join-Path $repo ".harness/org/skills/dream/scripts/knowledge.py") -Value "# port"
            Set-Content -Path (Join-Path $repo ".harness/org/COMMIT") -Value "5db827a1b2c3d4e5f60718293a4b5c6d7e8f9012"
        }
        return $repo
    }

    function Get-CompiledSettings([string]$repo, [string]$mode) {
        $argLog = Join-Path $repo "args.txt"
        $env:FAKE_CLAUDE_ARGLOG = $argLog
        Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
        $code = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode)
        Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue
        if (-not (Test-Path $argLog)) { return [pscustomobject]@{ Code = $code; Settings = $null } }
        $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
        return [pscustomobject]@{ Code = $code; Settings = (Get-Content $settingsPath -Raw | ConvertFrom-Json) }
    }

    $AlwaysDenied = @("Edit(.harness/org/**)", "Write(.harness/org/**)",
        "Edit(.harness/knowledge/lessons/**)", "Write(.harness/knowledge/lessons/**)",
        "Edit(.harness/knowledge/episodes/**)", "Write(.harness/knowledge/episodes/**)",
        "Edit(.harness/knowledge/solutions/**)", "Write(.harness/knowledge/solutions/**)",
        "Edit(.harness/knowledge/topics/**)", "Write(.harness/knowledge/topics/**)")

    It "grants the engine the three commands, each bound to this repository's Knowledge, and nothing else of the port" {
        $rules = @($Baseline.entries | ForEach-Object { $_.allow } | Where-Object { "$_" -match 'knowledge\.py' })
        $rules.Count | Should Be 3
        ($rules -contains "Bash($Port constraints .harness/knowledge*)") | Should Be $true
        ($rules -contains "Bash($Port recall .harness/knowledge *)") | Should Be $true
        ($rules -contains "Bash($Port add .harness/knowledge *)") | Should Be $true
        @($rules | Where-Object { "$_".Contains('\') }).Count | Should Be 0
        # Autonomous mode allows every Bash command, and its Deny List must not take the port away.
        @($Baseline.autonomous.deny | Where-Object { "$_" -match 'python|knowledge' }).Count | Should Be 0
    }

    It "gives a Worker no new command: the subagent shell guard refuses it the port" {
        $shell = Join-Path $RepoRootDir ".harness/loop/bin/foreman-subagent-shell.ps1"
        foreach ($c in @("$Port constraints .harness/knowledge", "$Port add .harness/knowledge .harness/run/drafts/x.md")) {
            $hook = @{ hook_event_name = "PreToolUse"; tool_name = "Bash"; tool_input = @{ command = $c }; cwd = "D:/consumer"; agent_type = "loop-worker" }
            $errFile = [System.IO.Path]::GetTempFileName()
            $null = ($hook | ConvertTo-Json -Depth 5 -Compress) | & powershell -NoProfile -ExecutionPolicy Bypass -File $shell 2> $errFile
            $LASTEXITCODE | Should Be 2
            Remove-Item $errFile -Force -ErrorAction SilentlyContinue
        }
    }

    It "denies writing .harness/org/ and the entry folders in both Run Modes, but leaves a hand-written PROJECT.md to the engine" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-KnowledgeRepo
            try {
                $r = Get-CompiledSettings $repo $mode
                $r.Settings | Should Not BeNullOrEmpty
                foreach ($rule in $AlwaysDenied) { ($r.Settings.permissions.deny -contains $rule) | Should Be $true }
                ($r.Settings.permissions.deny -contains "Write(.harness/knowledge/PROJECT.md)") | Should Be $false
                ($r.Settings.permissions.deny -contains "Edit(.harness/knowledge/PROJECT.md)") | Should Be $false
            } finally { Remove-TestRepo -TestRepo $repo }
        }
    }

    It "denies PROJECT.md once the Knowledge is kept as entries and the port is there, in both Run Modes" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-KnowledgeRepo -Entries -WithPort
            try {
                $r = Get-CompiledSettings $repo $mode
                $r.Settings | Should Not BeNullOrEmpty
                ($r.Settings.permissions.deny -contains "Edit(.harness/knowledge/PROJECT.md)") | Should Be $true
                ($r.Settings.permissions.deny -contains "Write(.harness/knowledge/PROJECT.md)") | Should Be $true
                foreach ($rule in $AlwaysDenied) { ($r.Settings.permissions.deny -contains $rule) | Should Be $true }
                if ($mode -eq "Collaborative") {
                    @($r.Settings.permissions.allow | Where-Object { "$_" -match 'knowledge\.py' }).Count | Should Be 3
                }
            } finally { Remove-TestRepo -TestRepo $repo }
        }
    }

    It "refuses to start a repository whose Knowledge is kept as entries when .harness/org/ has no port" {
        $repo = New-KnowledgeRepo -Entries
        try {
            $r = Get-CompiledSettings $repo "Collaborative"
            $r.Code | Should Be 4
            $r.Settings | Should BeNullOrEmpty
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match 'Launch through /foreman'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "lets a Worker and a Reviewer open recalled entries, never the port, the schema or PROJECT.md" {
        $guard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-read-guard.ps1"
        function Test-Read([string]$agent, [string]$path) {
            $hook = @{ hook_event_name = "PreToolUse"; tool_name = "Read"; tool_input = @{ file_path = "D:/consumer/$path" }; cwd = "D:/consumer"; agent_type = $agent }
            $errFile = [System.IO.Path]::GetTempFileName()
            $null = ($hook | ConvertTo-Json -Depth 5 -Compress) | & powershell -NoProfile -ExecutionPolicy Bypass -File $guard 2> $errFile
            $code = $LASTEXITCODE
            Remove-Item $errFile -Force -ErrorAction SilentlyContinue
            return $code
        }
        foreach ($p in @(".harness/knowledge/lessons/enum-when.md", ".harness/knowledge/episodes/e.md",
                         ".harness/knowledge/solutions/s.md", ".harness/org/entries/code-style/kotlin-no-trailing-lambda.md",
                         ".harness/knowledge/topics/test-evidence.md", ".harness/knowledge/topics/test-evidence/verdict-line.md")) {
            Test-Read "loop-worker" $p | Should Be 0
            Test-Read "loop-reviewer" $p | Should Be 0
        }
        foreach ($p in @(".harness/org/skills/dream/scripts/knowledge.py", ".harness/org/schema/knowledge-entry.md",
                         ".harness/knowledge/PROJECT.md", ".harness/knowledge/dreaming/2026-11-13.md")) {
            Test-Read "loop-worker" $p | Should Be 2
        }
    }

    It "names the Foreman-Knowledge commit the run used, at start and on the This run tab" {
        $repo = New-KnowledgeRepo -WithPort
        try {
            Copy-PageTemplate $repo
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-Page", "-NoOpenEscalation") | Should Be 0
            (Get-Content (Join-Path $repo "FOREMAN.html") -Raw -Encoding UTF8) | Should Match '<dd>5db827a1b2c3</dd>'
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            (Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw) | Should Match 'Knowledge: Foreman-Knowledge @ 5db827a1b2c3d4e5f60718293a4b5c6d7e8f9012'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "names the scopes the repository declared at start, and says so when it declared none (ADR-058)" {
        $repo = New-KnowledgeRepo -WithPort
        try {
            $log = Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            (Get-Content $log -Raw) | Should Match 'scopes: none, so only unscoped organisation entries'
            Set-Content -Path (Join-Path $repo ".harness/org/SCOPES") -Value @("# written by /foreman", "Media3, ads", "imaging")
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
            Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2") | Out-Null
            (Get-Content $log -Raw) | Should Match '\(\.harness/org/\), scopes: ads, imaging, media3'
        } finally { Remove-TestRepo -TestRepo $repo }
    }

    It "declares Python 3 as one of Foreman's own tools, checked for version 3.7 or later, installed only on a yes" {
        $py = @($Deps.foreman | Where-Object { $_.name -eq 'Python 3' })
        $py.Count | Should Be 1
        $py[0].check | Should Match '^python -c '
        $py[0].check | Should Match 'version_info < \(3, 7\)'
        $py[0].auto | Should Be $false
        $py[0].install | Should Match 'winget install'
    }

    It "has /foreman pin Foreman-Knowledge into .harness/org/ first, from origin/main, excluded from git" {
        $zeroA = $Skill.IndexOf('## 0a. Pin Foreman-Knowledge'); $zeroB = $Skill.IndexOf("## 0b. Bring Foreman's skills up to date")
        ($zeroA -gt 0 -and $zeroA -lt $zeroB) | Should Be $true
        $section = $Skill.Substring($zeroA, $zeroB - $zeroA)
        $section | Should Match '~/\.foreman/config\.json'
        $section | Should Match '`knowledge_path`'
        $section | Should Match 'ask the user for the path'
        $section | Should Match 'rev-parse origin/main'
        $section | Should Match 'archive <sha> entries schema skills/dream/scripts'
        $section | Should Match '\.harness/org/COMMIT'
        $section | Should Match '\.harness/org/SCOPES'
        $section | Should Match '`scopes`'
        $section | Should Match 'info/exclude'
        $Skill | Should Match 'continue to step 0a'
    }

    It "has every role write code without comments unless the owner listed the file (ADR-064)" {
        $zeroA = $Skill.IndexOf('## 0a. Pin Foreman-Knowledge'); $zeroB = $Skill.IndexOf("## 0b. Bring Foreman's skills up to date")
        $section = $Skill.Substring($zeroA, $zeroB - $zeroA)
        $section | Should Match '`comments_allowed`'
        $section | Should Match '\.harness/org/COMMENTS_ALLOWED'
        $loop = Join-Path $RepoRootDir ".harness/loop"
        $worker = Get-Content (Join-Path $loop "agents/loop-worker.md") -Raw -Encoding UTF8
        $worker | Should Match 'Write code only, never a comment'
        $worker | Should Match 'wins over any Constraint'
        $reviewer = Get-Content (Join-Path $loop "agents/loop-reviewer.md") -Raw -Encoding UTF8
        $reviewer | Should Match 'the diff adds no comment'
        $reviewer | Should Match 'Never\s+report a missing comment or KDoc'
        (Get-Content (Join-Path $loop "POLICIES.md") -Raw -Encoding UTF8) | Should Match 'Nobody writes a comment in code'
        (Get-Content (Join-Path $loop "templates/WORKER-BRIEF.template.md") -Raw -Encoding UTF8) | Should Match '\*\*Comments allowed:\*\*'
        $Spec | Should Match '\*\*Comments allowed\*\* line'
    }

    # Since ADR-062 the engine no longer runs recall for a Worker: the Brief guard does, over the Brief's own
    # scope, Topics and failure (its own block below runs the --paths, --topics and --error-file it passes).
    It "has the engine take Constraints and new entries from the port, leave recall to the Runtime, and keep today's behaviour without it" {
        $Spec | Should Match ([regex]::Escape("$Port constraints .harness/knowledge"))
        $Spec | Should Match ([regex]::Escape("$Port add .harness/knowledge <draft>"))
        $Spec | Should Match 'otherwise every\s+Constraint in `\.harness/knowledge/PROJECT\.md`'
        $Spec | Should Match 'You do not run `recall` for a Worker: the Runtime runs it'
        $Spec | Should Match '\*\*Topics\*\*'
    }
}

Describe "A Worker is dispatched only with a complete Brief, and its compile step runs the learned checks (ADR-052)" {

    # Foreman-Proving-Ground, Calculator run, 2026-11-13: 0 of 12 Worker Briefs had a Recalled knowledge
    # section, 8 of 12 held none of the repository's 8 Constraints, T-002 went back from review for a
    # rule its Brief did not carry, and the Verifier opened T-004 because the Worker's tests asserted
    # other cases than the criterion's Proof. CalculatorKeypad.kt reached review with 5 trailing lambdas.
    $BriefGuard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-brief-guard.ps1"
    $CompileScript = Join-Path $RepoRootDir ".harness/loop/bin/foreman-compile.ps1"
    $Utf8 = New-Object System.Text.UTF8Encoding $false
    $Dash = [string][char]0x2014; $Minus = [string][char]0x2212; $Times = [string][char]0xD7

    # The port's real output, served by a stand-in for python, so the suite needs no Python.
    $Constraints = @(
        "- **Never** pass a lambda after the closing parenthesis; name it inside them $Dash evidence: ``CalculatorKeypad.kt``",
        "- Every function and class carries KDoc with ``@author Phong-Kaster``, because review sends back",
        "  any declaration that lacks it.") -join "`n"
    $Dod = @(
        "# Definition of Done",
        "<!-- 1. [machine] An example in the template's comment.",
        "     Proof: never cited, never required -->",
        "## Acceptance Criteria",
        "### Behaviour",
        "3. [machine] Adding and subtracting give the right answer, including negative answers.",
        "   Proof: ``CalculatorEngineTest`` presses ``1.5 + 2.25 =`` and reads ``3.75``, and ``2 $Minus 5 =``",
        "   and reads ``-3``, through ``CalculatorEngine.press``.",
        "",
        "4. [machine] Answers never end in a trailing zero.",
        "   Proof: ``6 $Times 2 =`` shows ``12``.",
        "## Removals",
        "R1. [machine] The demo Home screen is gone.",
        "    Proof: ``HomeFragment`` appears nowhere under app/src",
        "## Verification Evidence Required",
        "| 3 | machine | Proof: not a criterion's | n/a |") -join "`n"

    # `recall` answers with $recallOut and exit $recallExit, and copies the file it is given as
    # --error-file to error-copy.txt, so a test can see what the guard passed before it deleted it.
    function New-PythonShim([string[]]$checkOut = @(), [int]$checkExit = 0,
                            [string[]]$recallOut = @("(no entry matches this task's files or error)"), [int]$recallExit = 0) {
        $dir = Join-Path ([System.IO.Path]::GetTempPath()) ("pyshim-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dir "constraints.txt"), $Constraints + "`n", $Utf8)
        [System.IO.File]::WriteAllText((Join-Path $dir "check.txt"), (($checkOut -join "`r`n") + "`r`n"), $Utf8)
        [System.IO.File]::WriteAllText((Join-Path $dir "recall.txt"), (($recallOut -join "`r`n") + "`r`n"), $Utf8)
        Set-Content -Path (Join-Path $dir "check-exit.txt") -Value "$checkExit" -Encoding ascii
        Set-Content -Path (Join-Path $dir "recall-exit.txt") -Value "$recallExit" -Encoding ascii
        Set-Content -Path (Join-Path $dir "python.cmd") -Encoding ascii -Value @(
            "@echo off",
            "echo %*>>""%~dp0calls.txt""",
            "if ""%3""==""check"" goto check",
            "if ""%3""==""recall"" goto recall",
            "type ""%~dp0constraints.txt""",
            "exit /b 0",
            ":check",
            "type ""%~dp0check.txt""",
            "set /p CODE=<""%~dp0check-exit.txt""",
            "exit /b %CODE%",
            ":recall",
            # `shift` moves %0 too, so the shim's own folder is kept before the loop shifts.
            "set ""HERE=%~dp0""",
            "type ""%HERE%recall.txt""",
            ":scan",
            "if ""%~1""=="""" goto done",
            "if ""%~1""==""--error-file"" copy /y ""%~2"" ""%HERE%error-copy.txt"" >nul",
            "shift",
            "goto scan",
            ":done",
            "set /p RCODE=<""%HERE%recall-exit.txt""",
            "exit /b %RCODE%")
        return $dir
    }

    function New-PortRepo([switch]$WithPort, [switch]$WithDod) {
        $r = Join-Path ([System.IO.Path]::GetTempPath()) ("brief-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path (Join-Path $r ".harness/loop/bin") -Force | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $r ".harness/knowledge") -Force | Out-Null
        Copy-Item $BriefGuard (Join-Path $r ".harness/loop/bin/") -Force
        Copy-Item $CompileScript (Join-Path $r ".harness/loop/bin/") -Force
        if ($WithPort) {
            New-Item -ItemType Directory -Path (Join-Path $r ".harness/org/skills/dream/scripts") -Force | Out-Null
            Set-Content -Path (Join-Path $r ".harness/org/skills/dream/scripts/knowledge.py") -Value "# port"
        }
        if ($WithDod) {
            New-Item -ItemType Directory -Path (Join-Path $r ".harness/run") -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $r ".harness/run/DoD.md"), $Dod, $Utf8)
        }
        return $r
    }

    function Invoke-BriefGuard([string]$repo, [string]$shim, [string]$agent, [string]$prompt, [string]$tool = "Agent", [switch]$Unspecified) {
        $hook = @{ hook_event_name = "PreToolUse"; tool_name = $tool; cwd = $repo
                   tool_input = @{ description = "T-002"; prompt = $prompt; subagent_type = $agent } }
        if (-not $Unspecified) { $hook.tool_input.run_in_background = $false }
        # The hook input goes in as UTF-8 bytes and stderr comes back raw, as Claude Code sends and reads
        # them: a PowerShell pipe would re-encode the dashes and wrap stderr at the console's width.
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "powershell.exe"
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"" + (Join-Path $repo ".harness/loop/bin/foreman-brief-guard.ps1") + "`""
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.StandardErrorEncoding = $Utf8; $psi.StandardOutputEncoding = $Utf8
        $psi.EnvironmentVariables["PATH"] = "$shim;" + $env:PATH
        $p = [System.Diagnostics.Process]::Start($psi)
        $stdout = $p.StandardOutput.ReadToEndAsync(); $stderr = $p.StandardError.ReadToEndAsync()
        $bytes = $Utf8.GetBytes(($hook | ConvertTo-Json -Depth 5 -Compress))
        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $p.StandardInput.Close()
        $p.WaitForExit()
        return [pscustomobject]@{ Exit = $p.ExitCode; Err = $stderr.Result; Out = $stdout.Result }
    }

    # The prompt the Worker would receive: the guard's updatedInput when it completed the Brief.
    function Get-UpdatedPrompt($r) {
        if (-not "$($r.Out)".Trim()) { return $null }
        return ($r.Out | ConvertFrom-Json).hookSpecificOutput.updatedInput.prompt
    }

    # A Brief the way WORKER-BRIEF.template.md lays it out, with the port's output pasted and the Proof
    # quoted, its lines wrapped differently from DoD.md: whitespace is folded before comparing.
    function New-Brief([switch]$NoSecondConstraint, [switch]$NoRecalled, [switch]$EmptyRecalled, [switch]$NoProof, [string]$Cites = "DoD 3") {
        $b = @("# WORKER BRIEF - T-002", "", "## Your task", "", "Make the engine add and subtract decimals.", "",
               "## DoD criteria this task cites", "", "- **${Cites}:** Adding and subtracting give the right answer.")
        if (-not $NoProof) {
            $b += "  Proof: ``CalculatorEngineTest`` presses ``1.5 + 2.25 =`` and reads ``3.75``,"
            $b += "  and ``2 $Minus 5 =`` and reads ``-3``, through ``CalculatorEngine.press``."
        }
        $b += @("", "## Constraints (binding, copied verbatim)", "",
                "- **Never** pass a lambda after the closing parenthesis; name it inside them $Dash evidence: ``CalculatorKeypad.kt``")
        if (-not $NoSecondConstraint) {
            $b += "- Every function and class carries KDoc with ``@author Phong-Kaster``, because review sends back any declaration that lacks it."
        }
        if (-not $NoRecalled) {
            $b += @("", "## Recalled knowledge", "")
            if (-not $EmptyRecalled) { $b += "- ``.harness/org/entries/code-style/kotlin-no-trailing-lambda.md`` $Dash lesson $Dash No trailing lambdas (matched: path app/src/main/java/x/CalculatorKeypad.kt)" }
        }
        $b += @("", "## Report back", "", "A manifest, not a payload.")
        return ($b -join "`n")
    }

    It "lets a complete Worker Brief through" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithPort -WithDod
        try {
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-Brief)
            $r.Err | Should BeNullOrEmpty
            $r.Exit | Should Be 0
            # A complete Brief goes out as written: nothing is appended.
            "$($r.Out)".Trim() | Should BeNullOrEmpty
            (Get-Content (Join-Path $shim "calls.txt") -Raw) | Should Match '^-I \.harness/org/skills/dream/scripts/knowledge\.py constraints \.harness/knowledge'
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # ADR-056: the Photo-Edit-Toolbox runs (2026-11-17 to 2026-11-26) were refused 182 times, 153 for a
    # Proof and 62 for a Constraint, each refusal quoting the text the engine then pasted back.
    It "adds a missing Constraint to the Brief, verbatim as the port printed it, and lets the dispatch through" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithPort -WithDod
        try {
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-Brief -NoSecondConstraint)
            $r.Exit | Should Be 0
            $r.Err | Should BeNullOrEmpty
            $prompt = Get-UpdatedPrompt $r
            $prompt.StartsWith((New-Brief -NoSecondConstraint).TrimEnd()) | Should Be $true
            $prompt | Should Match '## Constraints the Brief left out \(binding, verbatim from knowledge\.py constraints; added by the Runtime\)'
            $prompt.Contains("- Every function and class carries KDoc with ``@author Phong-Kaster``, because review sends back`n  any declaration that lacks it.") | Should Be $true
            # The Constraint the Brief already carried is not appended a second time.
            ([regex]::Matches($prompt, '\*\*Never\*\* pass a lambda')).Count | Should Be 1
            # The rest of the dispatch is left as it was.
            $input_ = ($r.Out | ConvertFrom-Json).hookSpecificOutput.updatedInput
            $input_.subagent_type | Should Be "loop-worker"
            $input_.description | Should Be "T-002"
            # The completed Brief passes the guard as it stands.
            (Invoke-BriefGuard $repo $shim "loop-worker" $prompt).Out.Trim() | Should BeNullOrEmpty
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "keeps a Worker in the foreground in the same rewrite, since Claude Code keeps one hook's rewrite of a call" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithPort -WithDod; $bare = New-PortRepo -WithDod
        try {
            foreach ($case in @(@($repo, (New-Brief), $false), @($repo, (New-Brief -NoSecondConstraint), $true), @($bare, "Write the calculator. DoD 3.", $false))) {
                $r = Invoke-BriefGuard $case[0] $shim "loop-worker" $case[1] -Unspecified
                $r.Exit | Should Be 0
                $given = ($r.Out | ConvertFrom-Json).hookSpecificOutput.updatedInput
                $given.run_in_background | Should Be $false
                $given.description | Should Be "T-002"
                ($given.prompt -cne $case[1]) | Should Be $case[2]
            }
            $refused = Invoke-BriefGuard $repo $shim "loop-worker" (New-Brief -NoRecalled) -Unspecified
            $refused.Exit | Should Be 2
            "$($refused.Out)".Trim() | Should BeNullOrEmpty
            "$((Invoke-BriefGuard $repo $shim "loop-reviewer" "Review it." -Unspecified).Out)".Trim() | Should BeNullOrEmpty
        } finally { Remove-Item $repo, $bare, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "refuses a Brief with no Recalled knowledge section, or an empty one" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithPort -WithDod
        try {
            foreach ($brief in @((New-Brief -NoRecalled), (New-Brief -EmptyRecalled))) {
                $r = Invoke-BriefGuard $repo $shim "loop-worker" $brief
                $r.Exit | Should Be 2
                $r.Err | Should Match 'Recalled knowledge: the Brief has no "## Recalled knowledge" section, or it is empty'
                $r.Err | Should Match 'knowledge\.py recall \.harness/knowledge --org \.harness/org/entries --paths'
                $r.Err | Should Not Match 'Constraints:'
            }
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "adds the Proof of a cited criterion the Brief does not quote, verbatim from DoD.md" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithPort -WithDod
        try {
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-Brief -NoProof)
            $r.Exit | Should Be 0
            $r.Err | Should BeNullOrEmpty
            $prompt = Get-UpdatedPrompt $r
            $prompt | Should Match '## Proofs of the cited DoD criteria the Brief left out'
            $prompt.Contains("- DoD 3 Proof: ``CalculatorEngineTest`` presses ``1.5 + 2.25 =`` and reads ``3.75``, and ``2 $Minus 5 =`` and reads ``-3``, through ``CalculatorEngine.press``.") | Should Be $true
            $prompt | Should Not Match '## Constraints the Brief left out'
            # A range cites every criterion in it; DoD 4's Proof is not in the Brief, DoD 3's is.
            $prompt = Get-UpdatedPrompt (Invoke-BriefGuard $repo $shim "loop-worker" (New-Brief -Cites "DoD 3-4"))
            $prompt.Contains("- DoD 4 Proof: ``6 $Times 2 =`` shows ``12``.") | Should Be $true
            $prompt | Should Not Match '- DoD 3 Proof:'
            $prompt = Get-UpdatedPrompt (Invoke-BriefGuard $repo $shim "loop-worker" ((New-Brief) + "`nAlso keep DoD R1 in mind."))
            $prompt | Should Match '- DoD R1 Proof: `HomeFragment` appears nowhere under app/src'
            # A criterion only the template's comment holds, and one DoD.md does not have, add nothing.
            $r = Invoke-BriefGuard $repo $shim "loop-worker" ((New-Brief) + "`nSee DoD 1 and DoD 99.")
            $r.Exit | Should Be 0
            "$($r.Out)".Trim() | Should BeNullOrEmpty
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "refuses only for the Recalled knowledge section, and says the rest is added on the next dispatch" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithPort -WithDod
        try {
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-Brief -NoSecondConstraint -NoRecalled -NoProof)
            $r.Exit | Should Be 2
            $r.Err | Should Match '1\. Recalled knowledge:'
            $r.Err | Should Not Match '2\. '
            $r.Err | Should Match 'The 1 Constraint\(s\) and 1 Proof\(s\) it also lacks are added by the Runtime'
            "$($r.Out)".Trim() | Should BeNullOrEmpty
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "ignores every dispatch that is not a Worker's, and every other tool" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithPort -WithDod
        try {
            foreach ($agent in @("loop-reviewer", "loop-analyst", "general-purpose", "")) {
                (Invoke-BriefGuard $repo $shim $agent "Review T-002. DoD 3.").Exit | Should Be 0
            }
            (Invoke-BriefGuard $repo $shim "loop-worker" "anything" "Read").Exit | Should Be 0
            (Test-Path (Join-Path $shim "calls.txt")) | Should Be $false
            # Task is the Agent tool's older name, and is checked the same way.
            (Invoke-BriefGuard $repo $shim "loop-worker" (New-Brief -NoRecalled) "Task").Exit | Should Be 2
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    # ADR-062: replaying the 889 Worker dispatches of the Photo-Edit-Toolbox roadmap, 65% of Briefs had no
    # recall over their own Declared File Scope, and 147 dropped entries from the one they had (975 in all).
    # The guard now runs recall itself and writes its output, as the port printed it.
    # The port's topic output as the owner chose it after R1's replay (2026-12-07): rule and paths, no summaries,
    # and the ids of the topic's related topics (Foreman-Knowledge 3b93cb7), names only.
    $RecallOut = @(
        "- ``.harness/knowledge/topics/test-evidence.md`` $Dash topic (matched: path app/src/test/x/EngineTest.kt)",
        "  Rule: Keep the command, the BUILD line and the counts $Dash never a cut-off run.",
        "  Related: dod-proof-matches-the-dod",
        "- ``.harness/knowledge/topics/test-evidence/verdict-line.md`` $Dash case (matched: path app/src/test/x/EngineTest.kt)",
        "- ``.harness/org/entries/code-style/kotlin-no-trailing-lambda.md`` $Dash lesson $Dash No trailing lambdas (matched: path app/src/main/java/x/CalculatorKeypad.kt)")

    function New-ScopedBrief([string[]]$Scope = @(), [string[]]$Task = @(), [string[]]$Recalled = $null) {
        $b = @("# WORKER BRIEF - T-002", "", "## Your task", "", "Make the engine add and subtract decimals.") + $Task
        if ($Scope.Count -gt 0) { $b += @("", "## Declared File Scope (write ONLY these)", "") + $Scope }
        $b += @("", "## Constraints (binding, copied verbatim)", "",
                "- **Never** pass a lambda after the closing parenthesis; name it inside them $Dash evidence: ``CalculatorKeypad.kt``",
                "- Every function and class carries KDoc with ``@author Phong-Kaster``, because review sends back any declaration that lacks it.")
        if ($null -ne $Recalled) { $b += @("", "## Recalled knowledge", "") + $Recalled }
        $b += @("", "## Report back", "", "A manifest, not a payload.")
        return ($b -join "`n")
    }

    It "runs recall over the Brief's own scope and writes its output verbatim in place of the engine's" {
        $shim = New-PythonShim -recallOut $RecallOut; $repo = New-PortRepo -WithPort
        try {
            $brief = New-ScopedBrief -Scope @('- `app/src/main/java/x/CalculatorKeypad.kt`', '- `app/src/test/x/EngineTest.kt` (new)') -Recalled @(
                '- `.harness/knowledge/topics/test-evidence/verdict-line.md` - keep the verdict (rewritten by the engine)',
                '- `.harness/knowledge/lessons/kotlin-when-exhaustive.md` - picked by kind of work')
            $r = Invoke-BriefGuard $repo $shim "loop-worker" $brief
            $r.Exit | Should Be 0
            $r.Err | Should BeNullOrEmpty
            $prompt = Get-UpdatedPrompt $r
            $prompt | Should Match '## Recalled knowledge \(knowledge\.py recall over your Declared File Scope; added by the Runtime\)'
            foreach ($line in $RecallOut) { $prompt.Contains($line) | Should Be $true }
            # An entry the port printed is not repeated in the engine's words; one it did not print is kept.
            $prompt | Should Not Match 'rewritten by the engine'
            $prompt | Should Match '### Also named by the Iteration\s+- `\.harness/knowledge/lessons/kotlin-when-exhaustive\.md` - picked by kind of work'
            ([regex]::Matches($prompt, '(?m)^## Recalled knowledge')).Count | Should Be 1
            $prompt.IndexOf("## Recalled knowledge") -lt $prompt.IndexOf("## Report back") | Should Be $true
            (Get-Content (Join-Path $shim "calls.txt") -Raw) | Should Match 'recall \.harness/knowledge --org \.harness/org/entries --paths app/src/main/java/x/CalculatorKeypad\.kt app/src/test/x/EngineTest\.kt'
            # The completed Brief passes the guard as it stands: the same recall, nothing to change.
            "$((Invoke-BriefGuard $repo $shim "loop-worker" $prompt).Out)".Trim() | Should BeNullOrEmpty
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "adds the section when the Brief has none, and reads scopes written loosely" {
        $shim = New-PythonShim -recallOut $RecallOut; $repo = New-PortRepo -WithPort
        try {
            $absolute = ($repo -replace '/', '\') + '\app\src\main\java\x\Abs.kt'
            $brief = New-ScopedBrief -Scope @('- app/src/main/java/x/Bare.kt (new)', '- src/...', "1. $absolute")
            $r = Invoke-BriefGuard $repo $shim "loop-worker" $brief
            $r.Exit | Should Be 0
            $prompt = Get-UpdatedPrompt $r
            $prompt | Should Match '## Recalled knowledge \(knowledge\.py recall over your Declared File Scope; added by the Runtime\)'
            $calls = Get-Content (Join-Path $shim "calls.txt") -Raw
            $calls | Should Match '--paths app/src/main/java/x/Bare\.kt app/src/main/java/x/Abs\.kt\s*$'
            $calls | Should Not Match 'src/\.\.\.'
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "recalls the topics a task names, even with no scope, and reads '-' as none" {
        $shim = New-PythonShim -recallOut $RecallOut; $repo = New-PortRepo -WithPort
        try {
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-ScopedBrief -Task @("", '- **Topics:** `test-evidence`, `public-api-docs`'))
            $r.Exit | Should Be 0
            (Get-UpdatedPrompt $r) | Should Match '## Recalled knowledge \(knowledge\.py recall over your Topics; added by the Runtime\)'
            (Get-Content (Join-Path $shim "calls.txt") -Raw) | Should Match '--topics test-evidence,public-api-docs'
            Remove-Item (Join-Path $shim "calls.txt")
            # No scope, no topics, no section: nothing to recall over, refused as before.
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-ScopedBrief -Task @("", '- **Topics:** -'))
            $r.Exit | Should Be 2
            $r.Err | Should Match 'Recalled knowledge: the Brief has no'
            (Get-Content (Join-Path $shim "calls.txt") -Raw) | Should Not Match ' recall '
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "hands the last attempt's failure to recall as an error file, and deletes it" {
        $shim = New-PythonShim -recallOut $RecallOut; $repo = New-PortRepo -WithPort
        try {
            $failure = "e: CalculatorKeypad.kt:12: 'when' expression must be exhaustive $Dash add the branch"
            $brief = New-ScopedBrief -Scope @('- `app/src/main/java/x/CalculatorKeypad.kt`') -Task @("", "- **Attempt:** 2 of 3", "- **Previous attempt failed with:** $failure", "- **Model Tier:** Capable")
            $r = Invoke-BriefGuard $repo $shim "loop-worker" $brief
            $r.Exit | Should Be 0
            (Get-UpdatedPrompt $r) | Should Match "over your Declared File Scope, the last attempt's failure; added by the Runtime"
            [System.IO.File]::ReadAllText((Join-Path $shim "error-copy.txt"), $Utf8).Trim() | Should Be $failure
            $errorFile = [regex]::Match((Get-Content (Join-Path $shim "calls.txt") -Raw), '--error-file (\S+)').Groups[1].Value
            $errorFile | Should Not BeNullOrEmpty
            (Test-Path -LiteralPath $errorFile) | Should Be $false
            # The template's comment alone is not a failure.
            Remove-Item (Join-Path $shim "calls.txt")
            $brief = New-ScopedBrief -Scope @('- `app/src/main/java/x/CalculatorKeypad.kt`') -Task @("", "- **Previous attempt failed with:** <!-- error tail, when this is a re-dispatch -->")
            (Invoke-BriefGuard $repo $shim "loop-worker" $brief).Exit | Should Be 0
            (Get-Content (Join-Path $shim "calls.txt") -Raw) | Should Not Match '--error-file'
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "falls back to checking the engine's section when the port's recall fails" {
        $shim = New-PythonShim -recallOut @("Traceback: boom") -recallExit 1; $repo = New-PortRepo -WithPort
        try {
            $scope = @('- `app/src/main/java/x/CalculatorKeypad.kt`')
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-ScopedBrief -Scope $scope -Recalled @('- `.harness/knowledge/lessons/a.md` - a'))
            $r.Exit | Should Be 0
            "$($r.Out)".Trim() | Should BeNullOrEmpty
            $r = Invoke-BriefGuard $repo $shim "loop-worker" (New-ScopedBrief -Scope $scope)
            $r.Exit | Should Be 2
            $r.Err | Should Match 'Recalled knowledge: the Brief has no'
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "does nothing where .harness/org/ holds no port" {
        $shim = New-PythonShim; $repo = New-PortRepo -WithDod
        try {
            $r = Invoke-BriefGuard $repo $shim "loop-worker" "Write the calculator. DoD 3."
            $r.Exit | Should Be 0
            $r.Err | Should BeNullOrEmpty
            (Test-Path (Join-Path $shim "calls.txt")) | Should Be $false
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "is wired after the foreground hook on Agent|Task in both Run Modes, with forward slashes" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            try {
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                $entry = @($settings.hooks.PreToolUse | Where-Object { $_.matcher -eq "Agent|Task" })
                $entry.Count | Should Be 1
                $commands = @($entry[0].hooks | ForEach-Object { $_.command })
                $commands.Count | Should Be 2
                $commands[1] | Should Match 'bin/foreman-brief-guard\.ps1'
                $commands[1].Contains('\') | Should Be $false
            } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
        }
    }

    function Invoke-CompileWithShim([string]$repo, [string]$shim) {
        $oldPath = $env:PATH
        Push-Location $repo
        try {
            $env:PATH = "$shim;$oldPath"
            $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo ".harness/loop/bin/foreman-compile.ps1") -Module app 2>&1
            return [pscustomobject]@{ Exit = $LASTEXITCODE; Out = ($out -join "`n") }
        } finally { $env:PATH = $oldPath; Pop-Location }
    }
    function Set-FakeGradle([string]$repo, [int]$exitCode) {
        Set-Content -Path (Join-Path $repo "gradlew.bat") -Encoding ascii -Value @("@echo off", "echo BUILD SUCCESSFUL in 2s", "exit /b $exitCode")
    }

    It "runs the port's check after a passing compile, and a broken learned rule fails the step with its lines" {
        $shim = New-PythonShim -checkOut @(
            "app/src/main/java/x/CalculatorKeypad.kt:41: [kotlin-no-trailing-lambda] a lambda after the closing parenthesis",
            "1 violation(s) in lines you added: fix them, then run the compile check again.") -checkExit 1
        $repo = New-PortRepo -WithPort
        try {
            Set-FakeGradle $repo 0
            $r = Invoke-CompileWithShim $repo $shim
            $r.Exit | Should Be 1
            $r.Out | Should Match 'CalculatorKeypad\.kt:41: \[kotlin-no-trailing-lambda\]'
            $r.Out | Should Match 'knowledge check FAILED \(exit 1\)'
            $r.Out | Should Not Match 'compile check passed'
            (Get-Content (Join-Path $shim "calls.txt") -Raw).Trim() | Should Be "-I .harness/org/skills/dream/scripts/knowledge.py check .harness/knowledge --org .harness/org/entries --repo ."
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "passes when the check passes, and runs no check after a failed compile or without the port" {
        $shim = New-PythonShim -checkExit 0
        $repo = New-PortRepo -WithPort
        $bare = New-PortRepo
        try {
            Set-FakeGradle $repo 0
            $r = Invoke-CompileWithShim $repo $shim
            $r.Exit | Should Be 0
            $r.Out | Should Match 'compile check passed'
            @(Get-Content (Join-Path $shim "calls.txt")).Count | Should Be 1
            Set-FakeGradle $repo 1
            $r = Invoke-CompileWithShim $repo $shim
            $r.Exit | Should Be 1
            $r.Out | Should Match 'compile check FAILED'
            @(Get-Content (Join-Path $shim "calls.txt")).Count | Should Be 1
            Set-FakeGradle $bare 0
            (Invoke-CompileWithShim $bare $shim).Exit | Should Be 0
            @(Get-Content (Join-Path $shim "calls.txt")).Count | Should Be 1
        } finally { Remove-Item $repo, $bare, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "has the Brief quote each Proof and the Worker write the Proof's cases first, and the engine name the port's four commands" {
        $template = Get-Content (Join-Path $RepoRootDir ".harness/loop/templates/WORKER-BRIEF.template.md") -Raw -Encoding UTF8
        $template | Should Match '(?m)^  Proof: '
        $worker = Get-Content (Join-Path $RepoRootDir ".harness/loop/agents/loop-worker.md") -Raw -Encoding UTF8
        $worker | Should Match 'Proof'
        $worker | Should Match 'tests? (for|of) those exact'
        $spec = Get-Content (Join-Path $RepoRootDir ".harness/loop/ENGINE.md") -Raw -Encoding UTF8
        $spec | Should Match 'four commands'
        $spec | Should Match 'foreman-brief-guard\.ps1'
    }
}

Describe "run.ps1 dreaming at the end of a run (ADR-054)" {

    It "starts /dream after DONE and logs the pull request it opened, keeping exit 0" {
        $repo = New-TestRepo
        try {
            $skill = Join-Path $repo "dream-SKILL.md"
            Set-Content -Path $skill -Value "fake skill"
            $env:FAKE_CLAUDE_ARGLOG = Join-Path $repo "args.log"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|goal met", "DREAM:Pull request: https://github.com/o/app/pull/9")
            $code = Invoke-RunPs1 -TestRepo $repo -WithDream -ExtraArgs @("-DreamSkill", $skill)
            $code | Should Be 0
            $calls = @(Get-Content $env:FAKE_CLAUDE_ARGLOG)
            $calls.Count | Should Be 2
            $calls[1] | Should Match "-p /dream"
            $calls[1] | Should Match "--allowedTools"
            $calls[1] | Should Not Match "setting-sources"
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match "dreaming: pull request https://github.com/o/app/pull/9"
        } finally { Remove-TestRepo $repo }
    }

    It "keeps the run's exit code when dreaming fails, and never dreams on ESCALATE" {
        $repo = New-TestRepo
        try {
            $skill = Join-Path $repo "dream-SKILL.md"
            Set-Content -Path $skill -Value "fake skill"
            $env:FAKE_CLAUDE_ARGLOG = Join-Path $repo "args.log"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|goal met", "CRASH")
            Invoke-RunPs1 -TestRepo $repo -WithDream -ExtraArgs @("-DreamSkill", $skill) | Should Be 0
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match "dreaming: no pull request"
            Remove-Item $env:FAKE_CLAUDE_ARGLOG
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("ESCALATE|which colour?")
            Invoke-RunPs1 -TestRepo $repo -WithDream -ExtraArgs @("-DreamSkill", $skill, "-NoOpenEscalation") | Should Be 3
            @(Get-Content $env:FAKE_CLAUDE_ARGLOG).Count | Should Be 1
        } finally { Remove-TestRepo $repo }
    }

    It "skips dreaming, invoking nothing, when the dream skill is not installed" {
        $repo = New-TestRepo
        try {
            $env:FAKE_CLAUDE_ARGLOG = Join-Path $repo "args.log"
            Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|goal met")
            Invoke-RunPs1 -TestRepo $repo -WithDream -ExtraArgs @("-DreamSkill", (Join-Path $repo "missing.md")) | Should Be 0
            @(Get-Content $env:FAKE_CLAUDE_ARGLOG).Count | Should Be 1
            $log = Get-Content (Join-Path $env:TEMP ("loop-run-" + (Split-Path $repo -Leaf) + ".log")) -Raw
            $log | Should Match "dreaming: skipped"
        } finally { Remove-TestRepo $repo }
    }
}

Describe "A Worker does not hand in lines that break a learned rule (ADR-055)" {

    $HandinGuard = Join-Path $RepoRootDir ".harness/loop/bin/foreman-handin-guard.ps1"
    $Utf8 = New-Object System.Text.UTF8Encoding $false

    function New-HandinRepo([switch]$WithoutPort) {
        $r = Join-Path ([System.IO.Path]::GetTempPath()) ("handin-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path (Join-Path $r ".harness/loop/bin") -Force | Out-Null
        Copy-Item $HandinGuard (Join-Path $r ".harness/loop/bin/") -Force
        if (-not $WithoutPort) {
            New-Item -ItemType Directory -Path (Join-Path $r ".harness/org/skills/dream/scripts") -Force | Out-Null
            Set-Content -Path (Join-Path $r ".harness/org/skills/dream/scripts/knowledge.py") -Value "# port"
        }
        return $r
    }
    # A python on PATH that answers `knowledge.py check` with the given lines and exit code.
    function New-CheckShim([string[]]$lines, [int]$exitCode) {
        $dir = Join-Path ([System.IO.Path]::GetTempPath()) ("hshim-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $dir "check.txt"), (($lines -join "`r`n") + "`r`n"), $Utf8)
        Set-Content -Path (Join-Path $dir "python.cmd") -Encoding ascii -Value @(
            "@echo off", "echo %*>>""%~dp0calls.txt""", "type ""%~dp0check.txt""", "exit /b $exitCode")
        return $dir
    }
    # The Worker's own transcript, as Claude Code writes it: one tool_use per Write or Edit.
    function New-Transcript([string]$repo, [string[]]$files) {
        $path = Join-Path $repo "agent.jsonl"
        $records = foreach ($f in $files) {
            @{ type = "assistant"; message = @{ content = @(@{ type = "tool_use"; name = "Edit"; input = @{ file_path = (Join-Path $repo $f) } }) } } | ConvertTo-Json -Depth 8 -Compress
        }
        [System.IO.File]::WriteAllLines($path, [string[]]$records, $Utf8)
        return $path
    }
    function Invoke-Handin([string]$repo, [string]$shim, [string]$agent, [string]$transcript, [string]$id) {
        $hook = @{ hook_event_name = "SubagentStop"; agent_type = $agent; agent_id = $id; agent_transcript_path = $transcript; stop_hook_active = $false }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "powershell.exe"
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"" + (Join-Path $repo ".harness/loop/bin/foreman-handin-guard.ps1") + "`""
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = $Utf8
        $psi.EnvironmentVariables["PATH"] = "$shim;" + $env:PATH
        $p = [System.Diagnostics.Process]::Start($psi)
        $stdout = $p.StandardOutput.ReadToEndAsync(); $null = $p.StandardError.ReadToEndAsync()
        $bytes = $Utf8.GetBytes(($hook | ConvertTo-Json -Compress))
        $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $p.StandardInput.Close()
        $p.WaitForExit()
        return [pscustomobject]@{ Exit = $p.ExitCode; Out = $stdout.Result }
    }

    $Violations = @(
        'app/src/main/java/x/MusicFragment.kt:134: [no-hardcoded-user-facing-text] user-facing text "Pause" is written in Kotlin',
        'app/src/main/java/x/Other.kt:9: [kotlin-no-trailing-lambda] trailing lambda after `Row`',
        '2 violation(s) in lines you added: fix them, then run the compile check again.')

    It "sends a Worker back with the violations in the files it wrote, and not another Worker's" {
        $repo = New-HandinRepo; $shim = New-CheckShim $Violations 1
        $id = "w" + [guid]::NewGuid().ToString("N").Substring(0, 8)
        try {
            $t = New-Transcript $repo @("app\src\main\java\x\MusicFragment.kt")
            $r = Invoke-Handin $repo $shim "loop-worker" $t $id
            $r.Exit | Should Be 0
            $decision = $r.Out | ConvertFrom-Json
            $decision.decision | Should Be "block"
            $decision.reason | Should Match 'MusicFragment\.kt:134'
            $decision.reason | Should Not Match 'Other\.kt'
            $decision.reason | Should Match 'refusal 1 of 3'
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item (Join-Path $env:TEMP "foreman-handin-$id.count") -ErrorAction SilentlyContinue }
    }

    It "lets the stop through when only other files break a rule, after three refusals, for any other agent, and without the port" {
        $repo = New-HandinRepo; $bare = New-HandinRepo -WithoutPort; $shim = New-CheckShim $Violations 1
        $id = "w" + [guid]::NewGuid().ToString("N").Substring(0, 8)
        try {
            $clean = New-Transcript $repo @("app/src/main/java/x/Clean.kt")
            (Invoke-Handin $repo $shim "loop-worker" $clean $id).Out | Should BeNullOrEmpty
            $mine = New-Transcript $repo @("app/src/main/java/x/MusicFragment.kt")
            foreach ($n in 1..3) { ((Invoke-Handin $repo $shim "loop-worker" $mine $id).Out | ConvertFrom-Json).decision | Should Be "block" }
            (Invoke-Handin $repo $shim "loop-worker" $mine $id).Out | Should BeNullOrEmpty
            (Invoke-Handin $repo $shim "loop-reviewer" $mine "r$id").Out | Should BeNullOrEmpty
            (Invoke-Handin $bare $shim "loop-worker" (New-Transcript $bare @("app/src/main/java/x/MusicFragment.kt")) "b$id").Out | Should BeNullOrEmpty
        } finally {
            Remove-Item $repo, $bare, $shim -Recurse -Force -ErrorAction SilentlyContinue
            Remove-Item (Join-Path $env:TEMP "foreman-handin-*$id.count") -ErrorAction SilentlyContinue
        }
    }

    It "lets the stop through when the check passes" {
        $repo = New-HandinRepo; $shim = New-CheckShim @() 0
        try {
            $t = New-Transcript $repo @("app/src/main/java/x/MusicFragment.kt")
            (Invoke-Handin $repo $shim "loop-worker" $t ("w" + [guid]::NewGuid().ToString("N").Substring(0, 8))).Out | Should BeNullOrEmpty
            (Get-Content (Join-Path $shim "calls.txt") -Raw).Trim() | Should Be "-I .harness/org/skills/dream/scripts/knowledge.py check .harness/knowledge --org .harness/org/entries --repo ."
        } finally { Remove-Item $repo, $shim -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "is wired as the SubagentStop hook in both Run Modes, with forward slashes" {
        foreach ($mode in @("Collaborative", "Autonomous")) {
            $repo = New-TestRepo
            $argLog = Join-Path $repo "args.txt"
            $env:FAKE_CLAUDE_ARGLOG = $argLog
            try {
                New-Item -ItemType Directory -Path (Join-Path $repo ".harness/loop/capabilities") -Force | Out-Null
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/capabilities/baseline.json") (Join-Path $repo ".harness/loop/capabilities/baseline.json")
                Set-FakeClaudeQueue -TestRepo $repo -Directives @("DONE|ok")
                Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "2", "-Mode", $mode) | Out-Null
                $settingsPath = ((Get-Content $argLog -Raw) -split '--settings\s+')[1].Split(' ')[0].Trim()
                $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
                $command = @($settings.hooks.SubagentStop)[0].hooks[0].command
                $command | Should Match 'bin/foreman-handin-guard\.ps1'
                $command.Contains('\') | Should Be $false
            } finally { Remove-Item Env:\FAKE_CLAUDE_ARGLOG -ErrorAction SilentlyContinue; Remove-TestRepo -TestRepo $repo }
        }
    }
}

Describe "The Verifier's scope is decided by a script, and DONE needs every criterion PASS-valid at HEAD" {


    $scopeScript = Join-Path $RepoRootDir ".harness/loop/bin/foreman-verify-scope.ps1"
    $profileSrc  = Join-Path $RepoRootDir ".harness/loop/packs/android/verify-profile.json"

    function Invoke-Git2([string]$repo, [string[]]$a) {
        $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
        $o = & git -C $repo @a 2>$null
        $ErrorActionPreference = $old
        return $o
    }
    function Write-F([string]$repo, [string]$rel, [string]$text) {
        $p = Join-Path $repo $rel
        New-Item -ItemType Directory -Force (Split-Path $p) | Out-Null
        [System.IO.File]::WriteAllText($p, $text)
    }
    function Invoke-Scope([string]$repo, [string[]]$extra = @()) {
        $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $scopeScript -RepoRoot $repo @extra 2>&1 | Out-String)
        return @{ Out = $out; Code = $LASTEXITCODE }
    }
    function Read-Scope([string]$repo) {
        return (Get-Content (Join-Path $repo ".harness/run/evidence/verify-scope.json") -Raw | ConvertFrom-Json)
    }
    function Commit-All([string]$repo, [string]$msg) {
        Invoke-Git2 $repo @("add", "-A") | Out-Null
        Invoke-Git2 $repo @("commit", "-q", "-m", $msg) | Out-Null
        return ((Invoke-Git2 $repo @("rev-parse", "HEAD")) | Select-Object -First 1)
    }

    function New-ScopeRepo {
        $repo = Join-Path $env:TEMP ("scope-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory $repo | Out-Null
        Invoke-Git2 $repo @("init", "-q") | Out-Null
        Invoke-Git2 $repo @("config", "user.email", "t@t") | Out-Null
        Invoke-Git2 $repo @("config", "user.name", "t") | Out-Null
        Write-F $repo ".harness/loop/ENGINE.md" "engine v1"
        Write-F $repo ".harness/loop/POLICIES.md" "policies v1"
        New-Item -ItemType Directory -Force (Join-Path $repo ".harness/loop/packs/android") | Out-Null
        Copy-Item $profileSrc (Join-Path $repo ".harness/loop/packs/android/verify-profile.json")
        Write-F $repo "settings.gradle.kts" "rootProject.name = `"t`""
        Write-F $repo "app/build.gradle.kts" "plugins {}"
        Write-F $repo "app/src/main/java/t/save/Saver.kt" "class Saver"
        Write-F $repo "app/src/main/java/t/result/ResultScreen.kt" "class ResultScreen(val s: Saver)"
        Write-F $repo "app/src/main/java/t/other/Other.kt" "class Other"
        Write-F $repo "app/src/main/res/values/strings.xml" "<resources/>"
        Write-F $repo "README.md" "Save writes one photo."
        Write-F $repo ".harness/run/DoD.md" ("# DoD`n`n### Behaviour`n`n1. [machine] Save writes one photo.`n   Proof: SaverTest`n" +
            "2. [machine] The README is true.`n   Proof: read README against the code`n" +
            "3. [machine-then-human] The Result screen reads well.`n   Proof: open Result`n" +
            "4. [machine] Labels are translated.`n   Proof: read strings`n")
        $sha = Commit-All $repo "base"
        Invoke-Scope $repo | Out-Null
        $s = Read-Scope $repo
        $h = @{}; foreach ($p in $s.proof_hashes) { $h["$($p.id)"] = $p.proof_hash }
        $ledger = [ordered]@{
            spec_hash = $s.spec_hash; baseline_sha = $sha
            criteria = @(
                [ordered]@{ id = "1"; proof_kind = "command"; proof_hash = $h["1"]; status = "PASS"; proved_at = $sha; deps = @{ files = @("app/src/main/java/t/save/Saver.kt"); components = @("save"); tags = @(); tests = @("SaverTest") } },
                [ordered]@{ id = "2"; proof_kind = "reading"; proof_hash = $h["2"]; status = "PASS"; proved_at = $sha; deps = @{ files = @("README.md"); components = @("docs"); tags = @(); tests = @() } },
                [ordered]@{ id = "3"; proof_kind = "human"; proof_hash = $h["3"]; status = "SIGNED"; proved_at = $sha; deps = @{ files = @("app/src/main/java/t/result/ResultScreen.kt"); components = @("result"); tags = @(); tests = @() } },
                [ordered]@{ id = "4"; proof_kind = "reading"; proof_hash = $h["4"]; status = "PASS"; proved_at = $sha; deps = @{ files = @("app/src/main/res/values/strings.xml"); components = @("labels"); tags = @("strings"); tests = @() } }
            )
            findings = @()
        }
        Write-F $repo ".harness/run/verification.json" ($ledger | ConvertTo-Json -Depth 6)
        Commit-All $repo "ledger" | Out-Null
        return $repo
    }

    It "verifies FULL when there is no ledger" {
        $repo = New-ScopeRepo
        try {
            Remove-Item (Join-Path $repo ".harness/run/verification.json")
            Commit-All $repo "drop ledger" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "FULL"
            ($s.reasons -join " ") | Should Match "no ledger"
            @($s.prove).Count | Should Be 4
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "carries everything when nothing changed, and lets DONE through" {
        $repo = New-ScopeRepo
        try {
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "INCREMENTAL"
            @($s.prove).Count | Should Be 0
            @($s.carried).Count | Should Be 4
            (@($s.always_rerun) -contains "1") | Should Be $true
            (Invoke-Scope $repo @("-Final")).Code | Should Be 0
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "re-proves only the docs criterion after a documentation typo" {
        $repo = New-ScopeRepo
        try {
            Write-F $repo "README.md" "Save writes exactly one photo."
            Commit-All $repo "typo" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "INCREMENTAL"
            (@($s.prove | ForEach-Object { $_.id }) -join ",") | Should Be "2"
            (Invoke-Scope $repo @("-Final")).Code | Should Be 3
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "follows a changed class to the files that use it, and asks the person again" {
        $repo = New-ScopeRepo
        try {
            Write-F $repo "app/src/main/java/t/save/Saver.kt" "class Saver { fun save() = 1 }"
            Commit-All $repo "fix saver" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $ids = @($s.prove | ForEach-Object { $_.id })
            ($ids -contains "1") | Should Be $true
            ($ids -contains "3") | Should Be $true
            ($ids -contains "2") | Should Be $false
            (@($s.resign_required | ForEach-Object { $_.id }) -contains "3") | Should Be $true
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "goes FULL, and asks every sign-off again, when a changed file maps to no criterion" {
        $repo = New-ScopeRepo
        try {
            Write-F $repo "app/src/main/java/t/other/Other.kt" "class Other { val x = 2 }"
            Commit-All $repo "touch other" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "FULL"
            ($s.reasons -join " ") | Should Match "maps to no criterion"
            (@($s.resign_required | ForEach-Object { $_.id }) -contains "3") | Should Be $true
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "expands through a profile tag, and goes FULL on a build change" {
        $repo = New-ScopeRepo
        try {
            Write-F $repo "app/src/main/res/values/strings.xml" "<resources><string name=`"a`">A</string></resources>"
            Commit-All $repo "string" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "EXPANDED"
            (@($s.prove | ForEach-Object { $_.id }) -contains "4") | Should Be $true

            Write-F $repo "app/build.gradle.kts" "plugins { id(`"x`") }"
            Commit-All $repo "build" | Out-Null
            Invoke-Scope $repo | Out-Null
            (Read-Scope $repo).mode | Should Be "FULL"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "proves only a new criterion when one is added, and goes FULL when the verification method changes" {
        $repo = New-ScopeRepo
        try {
            Add-Content (Join-Path $repo ".harness/run/DoD.md") "5. [machine] Share works.`n   Proof: ShareTest"
            Commit-All $repo "new criterion" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "INCREMENTAL"
            (@($s.prove | ForEach-Object { $_.id }) -join ",") | Should Be "5"

            Write-F $repo ".harness/loop/ENGINE.md" "engine v2"
            Commit-All $repo "engine" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "FULL"
            ($s.reasons -join " ") | Should Match "method changed"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "never lets DONE through on an UNKNOWN, an unsigned human criterion or an open finding" {
        $repo = New-ScopeRepo
        try {
            $path = Join-Path $repo ".harness/run/verification.json"
            $l = Get-Content $path -Raw | ConvertFrom-Json
            $l.criteria[0].status = "UNKNOWN"; $l.criteria[2].status = "PASS"
            $l.findings = @([pscustomobject]@{ id = "F-1"; kind = "Unusable"; state = "open" })
            Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 6)
            Commit-All $repo "bad ledger" | Out-Null
            $r = Invoke-Scope $repo @("-Final")
            $r.Code | Should Be 3
            $r.Out | Should Match "criterion 1: status UNKNOWN"
            $r.Out | Should Match "criterion 3 needs a person's signature"
            $r.Out | Should Match "F-1"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "checks the ledger of the commit before the Cleanup Commit, the way the Runtime's DONE gate does" {
        $repo = New-ScopeRepo
        try {
            Invoke-Git2 $repo @("rm", "-r", "-q", ".harness/run") | Out-Null
            Invoke-Git2 $repo @("commit", "-q", "-m", "cleanup") | Out-Null
            (Invoke-Scope $repo @("-Final", "-LedgerRef", "HEAD~1")).Code | Should Be 0
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    function Get-UnitHash([string]$t) {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $norm = ($t -replace "`r`n", "`n").Trim()
        return (($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($norm)) | ForEach-Object { $_.ToString("x2") }) -join "").Substring(0, 16)
    }
    function Set-DocsLedger([string]$repo, [string[]]$paragraphs) {
        Write-F $repo "README.md" ($paragraphs -join "`n`n")
        $path = Join-Path $repo ".harness/run/verification.json"
        $l = Get-Content $path -Raw | ConvertFrom-Json
        $at = $l.criteria[1].proved_at
        $l.criteria[1].deps.files = @()
        $l.criteria[1].deps | Add-Member -NotePropertyName docs -NotePropertyValue @("README.md") -Force
        $claims = @()
        for ($i = 0; $i -lt $paragraphs.Count; $i++) {
            $claims += [pscustomobject]@{ doc = "README.md"; unit = (Get-UnitHash $paragraphs[$i]); status = "PASS"; proved_at = $at; cites = @($(if ($i -eq 0) { "app/src/main/java/t/save/Saver.kt" } else { "app/src/main/java/t/other/Other.kt" })) }
        }
        $l | Add-Member -NotePropertyName claims -NotePropertyValue $claims -Force
        Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
        Commit-All $repo "docs ledger" | Out-Null
    }

    It "reads again only the sentence that changed, not the whole document" {
        $repo = New-ScopeRepo
        try {
            Set-DocsLedger $repo @("Save writes one photo to the gallery.", "Share hands a cache file to the share sheet.")
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            @($s.prove).Count | Should Be 0
            (Invoke-Scope $repo @("-Final")).Code | Should Be 0

            Write-F $repo "README.md" "Save writes one photo to the gallery.`n`nShare hands a cache file to the system share sheet."
            Commit-All $repo "reword" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            (@($s.prove | ForEach-Object { $_.id }) -join ",") | Should Be "2"
            $c = @($s.claims)[0]
            $c.total | Should Be 2
            $c.carried | Should Be 1
            @($c.reread).Count | Should Be 1
            $c.reread[0].text | Should Match "system share sheet"
            (Invoke-Scope $repo @("-Final")).Code | Should Be 3
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "reads a sentence again when the code it cites has changed, and only that one" {
        $repo = New-ScopeRepo
        try {
            Set-DocsLedger $repo @("Save writes one photo to the gallery.", "Share hands a cache file to the share sheet.")
            Write-F $repo "app/src/main/java/t/save/Saver.kt" "class Saver { fun save() = 1 }"
            Commit-All $repo "saver" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $c = @($s.claims)[0]
            @($c.reread).Count | Should Be 1
            $c.reread[0].why | Should Match "Saver.kt changed"
            $c.carried | Should Be 1
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "reads a sentence again every pass when its claim cites no code" {
        $repo = New-ScopeRepo
        try {
            Set-DocsLedger $repo @("Save writes one photo to the gallery.")
            $path = Join-Path $repo ".harness/run/verification.json"
            $l = Get-Content $path -Raw | ConvertFrom-Json
            $l.claims[0].cites = @()
            Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
            Commit-All $repo "no cites" | Out-Null
            Invoke-Scope $repo | Out-Null
            $c = @((Read-Scope $repo).claims)[0]
            @($c.reread).Count | Should Be 1
            $c.reread[0].why | Should Match "cites no code"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "refuses DONE on a documented file that does not exist, and passes once it does" {
        $repo = New-ScopeRepo
        try {
            Set-DocsLedger $repo @("Saving lives in ``Missing.kt`` and nowhere else.")
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            @($s.lint).Count | Should Be 1
            $r = Invoke-Scope $repo @("-Final")
            $r.Code | Should Be 3
            $r.Out | Should Match "Missing.kt"

            Set-DocsLedger $repo @("Saving lives in ``Saver.kt`` and nowhere else.")
            (Invoke-Scope $repo @("-Final")).Code | Should Be 0
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "carries a claim whose doc names the file without its section" {
        $repo = New-ScopeRepo
        try {
            Set-DocsLedger $repo @("# Title", "## Features", "Save writes one photo to the gallery.")
            $path = Join-Path $repo ".harness/run/verification.json"
            $l = Get-Content $path -Raw | ConvertFrom-Json
            $l.criteria[1].deps.docs = @("README.md#Features")
            foreach ($c in $l.claims) { $c.cites = @("app/src/main/java/t/other/Other.kt") }
            Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
            Commit-All $repo "section" | Out-Null
            Invoke-Scope $repo | Out-Null
            @((Read-Scope $repo).claims)[0].carried | Should Be 1
            (Invoke-Scope $repo @("-Final")).Code | Should Be 0
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "treats a fenced block as one unit, so a changed line in a package tree is read again" {
        $repo = New-ScopeRepo
        try {
            $tree = "Package tree:`n`n" + '```' + "`nt/`n|-- save/    Saving one photo`n|-- other/   Everything else`n" + '```'
            Set-DocsLedger $repo @("Save writes one photo to the gallery.")
            Write-F $repo "README.md" ("Save writes one photo to the gallery.`n`n" + $tree)
            $units = (Invoke-Scope $repo @("-Units", "README.md")).Out | ConvertFrom-Json
            @($units).Count | Should Be 3
            $units[2].text | Should Match "save/    Saving one photo"
            $path = Join-Path $repo ".harness/run/verification.json"
            $l = Get-Content $path -Raw | ConvertFrom-Json
            $at = $l.criteria[1].proved_at
            $l.claims = @($units | ForEach-Object { [pscustomobject]@{ doc = "README.md"; unit = $_.unit; status = "PASS"; proved_at = $at; cites = @("app/src/main/java/t/other/Other.kt") } })
            Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
            Commit-All $repo "tree ledger" | Out-Null
            (Invoke-Scope $repo @("-Final")).Code | Should Be 0

            Write-F $repo "README.md" ("Save writes one photo to the gallery.`n`n" + ($tree -replace "Saving one photo", "Saving and sharing photos"))
            Commit-All $repo "tree note" | Out-Null
            Invoke-Scope $repo | Out-Null
            $c = @((Read-Scope $repo).claims)[0]
            @($c.reread).Count | Should Be 1
            $c.reread[0].text | Should Match "Saving and sharing photos"
            (Invoke-Scope $repo @("-Final")).Code | Should Be 3
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "refuses DONE while a task is abandoned or unreachable, though every criterion is PASS (ADR-068)" {
        $repo = New-ScopeRepo
        try {
            $task = ".harness/run/TASKS/T-002.md"
            $before = Invoke-Scope $repo @("-Final")
            $before.Out | Should Not Match "task T-002"
            foreach ($case in @(@("abandoned", $true), @("unreachable (needs T-001)", $true), @("complete", $false), @("removed (recorded in ISSUES.md)", $false), @("pending <!-- or abandoned -->", $false))) {
                Write-F $repo $task "# T-002 - b`n`n- **Status:** $($case[0])`n"
                Commit-All $repo "task $($case[0])" | Out-Null
                foreach ($extra in @(@(), @("-LedgerRef", "HEAD"))) {
                    $r = Invoke-Scope $repo (@("-Final") + $extra)
                    ($r.Out -match "task T-002 is (abandoned|unreachable)") | Should Be $case[1]
                    if ($case[1]) { $r.Code | Should Be 3 } else { $r.Code | Should Be $before.Code }
                }
            }
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "reads a criterion with accented letters the same from the working tree and from git, so the DONE gate agrees" {
        $repo = New-ScopeRepo
        try {
            $name = "$([char]0x0110)$([char]0x1ED7) Minh"
            $dod = Join-Path $repo ".harness/run/DoD.md"
            [System.IO.File]::WriteAllText($dod, ([System.IO.File]::ReadAllText($dod) -replace "Save writes one photo\.", "Save writes one photo named $name."))
            Commit-All $repo "accented criterion" | Out-Null
            Invoke-Scope $repo | Out-Null
            $hash = (@((Read-Scope $repo).proof_hashes) | Where-Object { "$($_.id)" -eq "1" }).proof_hash
            $path = Join-Path $repo ".harness/run/verification.json"
            $l = Get-Content $path -Raw | ConvertFrom-Json
            $l.criteria[0].proof_hash = $hash
            $sha = Commit-All $repo "noop"
            foreach ($row in $l.criteria) { $row.proved_at = $sha }
            Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
            Commit-All $repo "ledger at the accented criterion" | Out-Null
            (Invoke-Scope $repo @("-Final")).Code | Should Be 0
            $r = Invoke-Scope $repo @("-Final", "-LedgerRef", "HEAD")
            $r.Out | Should Not Match "criterion 1: criterion text or Proof changed"
            $r.Code | Should Be 0
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "does not go FULL because most reading proofs changed together, since a docs criterion reads only its sentences" {
        $repo = New-ScopeRepo
        try {
            Write-F $repo "README.md" "Save writes exactly one photo."
            Write-F $repo "app/src/main/res/values/strings.xml" "<resources><string name=`"a`">A</string></resources>"
            Commit-All $repo "both reading criteria" | Out-Null
            Invoke-Scope $repo | Out-Null
            $s = Read-Scope $repo
            $s.mode | Should Be "EXPANDED"
            $ids = @($s.prove | ForEach-Object { $_.id })
            ($ids -contains "2") | Should Be $true
            ($ids -contains "4") | Should Be $true
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "runs before every Verifier invocation and gates DONE in run.ps1" {
        $src = Get-Content $RunPs1 -Raw
        $src | Should Match '(?s)if \(Test-DoneCandidate\) \{\s+Invoke-VerifyCommands \$settingsPath\s+Invoke-VerifyScope\s+\}'
        $src | Should Match '\$refused = Test-DoneGate \$settingsPath'
    }

    $commandsScript = Join-Path $RepoRootDir ".harness/loop/bin/foreman-verify-commands.ps1"
    function Set-Commands([string]$repo, $commands, $criterionCommand = "unit") {
        Write-F $repo ".harness/knowledge/verify-commands.json" (@{ commands = @($commands) } | ConvertTo-Json -Depth 5)
        $path = Join-Path $repo ".harness/run/verification.json"
        $l = Get-Content $path -Raw | ConvertFrom-Json
        $l.criteria[0] | Add-Member -NotePropertyName command -NotePropertyValue $criterionCommand -Force
        Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
        return (Commit-All $repo "commands")
    }
    function Invoke-Commands([string]$repo, [string[]]$extra = @()) {
        $results = Join-Path $repo ".harness/run/evidence/verify-commands.json"
        $out = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $commandsScript -RepoRoot $repo -Out $results -Prior $results @extra 2>&1 | Out-String)
        $doc = if (Test-Path $results) { Get-Content $results -Raw | ConvertFrom-Json } else { $null }
        return @{ Out = $out; Code = $LASTEXITCODE; Results = @($doc.results); Path = $results }
    }
    function Invoke-Gate([string]$repo, [string]$results) {
        return (Invoke-Scope $repo @("-Final", "-LedgerRef", "HEAD", "-CommandResults", $results))
    }

    It "refuses DONE when a command fails, whatever status the ledger gives its criterion" {
        $repo = New-ScopeRepo
        try {
            Set-Commands $repo @{ name = "unit"; command = "echo broken && exit 3" } | Out-Null
            $r = Invoke-Commands $repo
            $r.Results[0].status | Should Be "FAIL"
            $r.Results[0].exit | Should Be 3
            (Get-Content (Join-Path $repo ".harness/run/evidence/commands/unit.log") -Raw) | Should Match "broken"
            $g = Invoke-Gate $repo $r.Path
            $g.Code | Should Be 3
            $g.Out | Should Match "criterion 1: command unit: FAIL, exit 3"
            Invoke-Scope $repo | Out-Null
            (@((Read-Scope $repo).prove | ForEach-Object { $_.id }) -join ",") | Should Be "1"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "does not run a green command twice on the same code, and runs it again once the code changes" {
        $repo = New-ScopeRepo
        try {
            Set-Commands $repo @{ name = "unit"; command = "echo ran" } | Out-Null
            $first = Invoke-Commands $repo
            $first.Results[0].status | Should Be "PASS"
            $first.Results[0].reused | Should Be $false
            (Invoke-Gate $repo $first.Path).Code | Should Be 0

            Commit-All $repo "evidence only" | Out-Null
            (Invoke-Commands $repo).Results[0].reused | Should Be $true

            Write-F $repo "app/src/main/java/t/other/Other.kt" "class Other2"
            Commit-All $repo "code" | Out-Null
            $g = Invoke-Gate $repo $first.Path
            $g.Out | Should Match "command unit: it passed at .* and files changed since"
            (Invoke-Commands $repo).Results[0].reused | Should Be $false
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "fails a piped command whose first part failed, and a criterion when any command it names fails" {
        $repo = New-ScopeRepo
        try {
            Set-Commands $repo @(@{ name = "build"; command = "echo ok" }, @{ name = "unit"; command = "false | cat" }) @("build", "unit") | Out-Null
            $r = Invoke-Commands $repo
            (@($r.Results | ForEach-Object { $_.status }) -join ",") | Should Be "PASS,FAIL"
            $g = Invoke-Gate $repo $r.Path
            $g.Code | Should Be 3
            $g.Out | Should Match "criterion 1: command unit: FAIL"
            $g.Out | Should Not Match "command build"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "gives a command an empty stdin, since Gradle refuses the invalid one of a windowless run" {
        $repo = New-ScopeRepo
        try {
            Set-Commands $repo @{ name = "unit"; command = "readlink /proc/self/fd/0" } | Out-Null
            (Invoke-Commands $repo).Results[0].status | Should Be "PASS"
            (Get-Content (Join-Path $repo ".harness/run/evidence/commands/unit.log") -Raw) | Should Match "/dev/null"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "fails a test command that ran no test, and stops one that outlasts its limit" {
        $repo = New-ScopeRepo
        try {
            $glob = "app/build/test-results/**/*.xml"
            Set-Commands $repo @(@{ name = "unit"; command = "echo ok"; test_results = $glob }, @{ name = "slow"; command = "sleep 60"; timeout_minutes = 0.05 }) | Out-Null
            Write-F $repo ".gitignore" "app/build/"
            $r = Invoke-Commands $repo
            $r.Results[0].status | Should Be "FAIL"
            $r.Results[0].reason | Should Match "zero tests"
            $r.Results[1].status | Should Be "UNKNOWN"
            $r.Results[1].seconds | Should BeLessThan 30

            Write-F $repo "app/build/test-results/a/TEST-x.xml" "<testsuite><testcase name='a'/><testcase name='b'/></testsuite>"
            $r = Invoke-Commands $repo
            $r.Results[0].status | Should Be "PASS"
            $r.Results[0].tests | Should Be 2
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "runs only what the engine's own permissions allow" {
        $repo = New-ScopeRepo
        try {
            $settings = Join-Path $repo "settings.json"
            Write-F $repo "settings.json" (@{ permissions = @{ allow = @("Bash(echo *)", "Bash(git status:*)", "Bash(adb *)"); deny = @("Bash(echo secret*)") } } | ConvertTo-Json -Depth 4)
            Set-Commands $repo @(
                @{ name = "allowed"; command = "echo yes && git status --short" }, @{ name = "unlisted"; command = "echo yes && touch made" },
                @{ name = "denied"; command = "echo secret" }, @{ name = "redirect"; command = "echo yes > made" },
                @{ name = "substitution"; command = 'echo $(touch made)' }, @{ name = "background"; command = "echo yes & touch made" },
                @{ name = "device"; command = "adb install x.apk" }, @{ name = "masked"; command = "echo yes || echo no" }, @{ name = "sequence"; command = "echo yes; echo no" }) | Out-Null
            $r = Invoke-Commands $repo @("-SettingsPath", $settings)
            (@($r.Results | ForEach-Object { $_.status }) -join ",") | Should Be "PASS,REFUSED,REFUSED,REFUSED,REFUSED,REFUSED,REFUSED,REFUSED,REFUSED"
            Test-Path (Join-Path $repo "made") | Should Be $false
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "ends a run FAILED when the engine reports DONE over a failing command, and DONE when it passes" {
        foreach ($case in @(@("false", 4, "FAIL"), @("echo ok", 0, "PASS"))) {
            $repo = New-ScopeRepo
            try {
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/bin") (Join-Path $repo ".harness/loop/bin") -Recurse
                Write-F $repo ".harness/knowledge/capabilities.json" '{"entries":[{"allow":["Bash(false)","Bash(echo *)"]}]}'
                Write-F $repo ".harness/run/STATE.md" "- **DONE-candidate:** yes"
                Set-Commands $repo @{ name = "unit"; command = $case[0] } | Out-Null
                Write-F $repo ".harness/run/queue.txt" "COMMIT|DONE|every criterion is PASS"
                $env:FAKE_CLAUDE_QUEUE = Join-Path $repo ".harness/run/queue.txt"
                $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "20")
                $log = Get-Content (Join-Path $env:TEMP "loop-run-$(Split-Path $repo -Leaf).log") -Raw
                "exit $exit`n$log" | Should Match "^exit $($case[1])\n"
                $log | Should Match "verification commands: 1 run, 0 reused"
                if ($case[1] -eq 4) { $log | Should Match "DONE refused by the gate: (?s).*criterion 1: command unit: FAIL, exit 1" }
                else { $log | Should Match "verification commands: 0 run, 1 reused, 1 PASS" }
            } finally { Remove-TestRepo -TestRepo $repo }
        }
    }

    It "does not wait for a process a command left running, as Gradle leaves its daemon" {
        $repo = New-ScopeRepo
        $left = Join-Path $repo "left.pid"
        try {
            Set-Commands $repo @{ name = "unit"; command = "powershell -NoProfile -File leave.ps1" } | Out-Null
            Write-F $repo "leave.ps1" @'
$psi = New-Object System.Diagnostics.ProcessStartInfo "powershell.exe", "-NoProfile -Command Start-Sleep 60"
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
[System.IO.File]::WriteAllText("left.pid", "$([System.Diagnostics.Process]::Start($psi).Id)")
'@
            $errors = $null; $tokens = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $RepoRootDir ".harness/loop/run.ps1"), [ref]$tokens, [ref]$errors)
            $source = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq "Invoke-VerifyCommands" }, $true).Extent.Text
            $harness = Join-Path $repo "call.ps1"
            Write-F $repo "call.ps1" @"
function Write-RunLog([string]`$m) { Write-Output "LOG `$m" }
`$LoopDir = '$(Join-Path $RepoRootDir ".harness/loop")'
`$RepoRoot = '$repo'
`$RunDir = '$(Join-Path $repo ".harness/run")'
`$script:CommandResults = Join-Path `$env:TEMP ("loop-verify-commands-" + [Guid]::NewGuid().ToString("N") + ".json")
$source
`$watch = [System.Diagnostics.Stopwatch]::StartNew()
Invoke-VerifyCommands ""
Write-Output "SECONDS `$([int]`$watch.Elapsed.TotalSeconds)"
"@
            $out = Join-Path $repo "call.out"
            $p = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$harness`"" -WorkingDirectory $repo -WindowStyle Hidden -PassThru -RedirectStandardOutput $out
            $p.Handle | Out-Null
            $p.WaitForExit(90000) | Should Be $true
            $text = Get-Content $out -Raw
            $text | Should Match "verification commands: 1 run, 0 reused, 1 PASS"
            [int]([regex]::Match($text, 'SECONDS (\d+)').Groups[1].Value) | Should BeLessThan 40
            Get-Process -Id ([int](Get-Content $left)) -ErrorAction SilentlyContinue | Should Not Be $null
        } finally {
            if (Test-Path $left) { Stop-Process -Id ([int](Get-Content $left)) -Force -ErrorAction SilentlyContinue }
            Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It "lets the Verifier's own -Final pass on a command the Runtime has yet to run, and the gate not" {
        $repo = New-ScopeRepo
        try {
            Set-Commands $repo @{ name = "unit"; command = "echo ran" } | Out-Null
            $own = Invoke-Scope $repo @("-Final")
            $own.Code | Should Be 0
            $own.Out | Should Match "runs these before it accepts DONE: unit"
            $missing = Join-Path $repo "nothing.json"
            (Invoke-Gate $repo $missing).Code | Should Be 3
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    function Set-Criterion([string]$repo, [string]$id, [string]$proof, [hashtable]$fields) {
        $dodPath = Join-Path $repo ".harness/run/DoD.md"
        $lines = [System.IO.File]::ReadAllText($dodPath) -split "`n"
        for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match "^$id\. ") { $lines[$i + 1] = "   Proof: $proof" } }
        [System.IO.File]::WriteAllText($dodPath, ($lines -join "`n"))
        Commit-All $repo "criterion" | Out-Null
        Invoke-Scope $repo | Out-Null
        $hash = "$(@((Read-Scope $repo).proof_hashes | Where-Object { $_.id -eq $id })[0].proof_hash)"
        $path = Join-Path $repo ".harness/run/verification.json"
        $l = Get-Content $path -Raw | ConvertFrom-Json
        $row = @($l.criteria | Where-Object { $_.id -eq $id })[0]
        $row.proof_hash = $hash
        foreach ($k in $fields.Keys) { $row | Add-Member -NotePropertyName $k -NotePropertyValue $fields[$k] -Force }
        Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
        Commit-All $repo "ledger" | Out-Null
    }
    function Set-Row([string]$repo, [string]$id, [hashtable]$fields) {
        $path = Join-Path $repo ".harness/run/verification.json"
        $l = Get-Content $path -Raw | ConvertFrom-Json
        $row = @($l.criteria | Where-Object { $_.id -eq $id })[0]
        foreach ($k in $fields.Keys) { $row | Add-Member -NotePropertyName $k -NotePropertyValue $fields[$k] -Force }
        Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
        return (Commit-All $repo "row")
    }
    function New-KindRepo([string]$proof, [hashtable]$fields) {
        $repo = New-ScopeRepo
        Write-F $repo ".gitignore" "app/build/"
        Write-F $repo "app/build/test-results/unit/TEST-a.xml" ("<testsuite><testcase name='stays_below_the_step' classname='t.save.SaverTest' time='0.1'/>" +
            "<testcase name='left out' classname='t.save.SaverTest'><skipped/></testcase><testcase name='each size[2]' classname='t.save.SaverTest'></testcase></testsuite>")
        Set-Commands $repo @{ name = "unit"; command = "echo ran"; test_results = "app/build/test-results/**/*.xml" } | Out-Null
        Set-Criterion $repo "1" $proof $fields
        return $repo
    }

    It "records which tests ran and which were skipped, and runs again when that record is gone (ADR-069)" {
        $repo = New-KindRepo "SaverTest" @{}
        try {
            $r = Invoke-Commands $repo
            $r.Results[0].tests | Should Be 3
            $cases = Join-Path $repo ".harness/run/evidence/verify-commands-tests/unit.txt"
            ((Get-Content $cases) -join "|") | Should Be "passed`tt.save.SaverTest.stays_below_the_step|skipped`tt.save.SaverTest.left out|passed`tt.save.SaverTest.each size[2]"
            (Invoke-Commands $repo).Results[0].reused | Should Be $true
            Remove-Item $cases
            (Invoke-Commands $repo).Results[0].reused | Should Be $false
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "refuses DONE on a property criterion whose test is not named, did not run or was skipped (ADR-069)" {
        $repo = New-KindRepo "[property] the size written is never above the step" @{}
        try {
            $r = Invoke-Commands $repo
            $g = Invoke-Gate $repo $r.Path
            $g.Code | Should Be 3
            $g.Out | Should Match "criterion 1: \[property\] names no test in proof_tests"

            foreach ($case in @(@("SaverTest.never_written", "did not run"), @("SaverTest.left out", "was skipped"), @("SaverTest.below_the_step", "did not run"))) {
                Set-Row $repo "1" @{ proof_tests = @($case[0]) } | Out-Null
                $g = Invoke-Gate $repo $r.Path
                $g.Code | Should Be 3
                $g.Out | Should Match "criterion 1: \[property\] test $($case[0]) $($case[1])"
            }

            Set-Row $repo "1" @{ proof_tests = @("SaverTest.stays_below_the_step", "t.save.SaverTest#each size") } | Out-Null
            $g = Invoke-Gate $repo $r.Path
            $g.Out | Should Match "PASS-valid"
            $g.Code | Should Be 0

            Set-Commands $repo @{ name = "unit"; command = "echo broken && exit 3"; test_results = "app/build/test-results/**/*.xml" } | Out-Null
            $g = Invoke-Gate $repo (Invoke-Commands $repo).Path
            $g.Code | Should Be 3
            $g.Out | Should Match "criterion 1: command unit: FAIL, exit 3"
            $g.Out | Should Not Match "\[property\]"

            Set-Row $repo "1" @{ command = @() } | Out-Null
            (Invoke-Gate $repo $r.Path).Out | Should Match "\[property\] names no command that runs its tests"
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "asks nothing more of a criterion with no Test Kind, and says so when a kind is misspelt (ADR-069)" {
        foreach ($proof in @("SaverTest", "[example] SaverTest", "[propery] SaverTest")) {
            $repo = New-KindRepo $proof @{}
            try {
                (Invoke-Gate $repo (Invoke-Commands $repo).Path).Code | Should Be 0
                Invoke-Scope $repo | Out-Null
                $s = Read-Scope $repo
                @($s.test_kinds).Count | Should Be 0
                if ($proof -match "propery") { ($s.notes -join " ") | Should Match "criterion 1 names \[propery\], which is no Test Kind" }
                else { ($s.notes -join " ") | Should Not Match "no Test Kind" }
            } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    $saver = "app/src/main/java/t/save/Saver.kt"
    $recording = "app/src/test/resources/recordings/saver.txt"
    function Set-Proved([string]$repo) {
        $head = (Invoke-Git2 $repo @("rev-parse", "HEAD")) | Select-Object -First 1
        $path = Join-Path $repo ".harness/run/verification.json"
        $l = Get-Content $path -Raw | ConvertFrom-Json
        foreach ($c in $l.criteria) { $c.proved_at = "$head" }
        Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
        Commit-All $repo "proved" | Out-Null
    }

    It "accepts a recording of the old output only when it came before the change, on its own (ADR-069)" {
        $fields = @{ proof_tests = @("SaverTest.stays_below_the_step"); recordings = @($recording) }
        foreach ($case in @("before", "together", "after", "between", "never changed", "missing")) {
            $repo = New-KindRepo "[differential] the bytes written stay as they were" $fields
            try {
                switch ($case) {
                    "before"        { Write-F $repo $recording "old"; Commit-All $repo "record" | Out-Null; Write-F $repo $saver "class Saver2"; Commit-All $repo "change" | Out-Null }
                    "together"      { Write-F $repo $recording "new"; Write-F $repo $saver "class Saver2"; Commit-All $repo "both" | Out-Null }
                    "after"         { Write-F $repo $saver "class Saver2"; Commit-All $repo "change" | Out-Null; Write-F $repo $recording "new"; Commit-All $repo "record" | Out-Null }
                    "between"       { Write-F $repo $saver "class Saver2"; Commit-All $repo "change" | Out-Null; Write-F $repo $recording "new"; Commit-All $repo "record" | Out-Null
                                      Write-F $repo $saver "class Saver3"; Commit-All $repo "change again" | Out-Null }
                    "never changed" { Write-F $repo $recording "old"; Commit-All $repo "record" | Out-Null }
                }
                Set-Proved $repo
                $g = Invoke-Gate $repo (Invoke-Commands $repo).Path
                $want = @{ "before" = "PASS-valid"; "together" = "committed together with a production change"; "after" = "after this run had already changed the code it guards"
                           "between" = "after this run had already changed the code it guards"; "never changed" = "nothing that recording .* guards changed after it"; "missing" = "is not committed" }[$case]
                "$case $($g.Out)" | Should Match $want
                "$case $($g.Code)" | Should Be "$case $(if ($case -eq 'before') { 0 } else { 3 })"
            } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    It "asks for a recording when old output is compared, and for none when two paths are (ADR-069)" {
        $tests = @{ proof_tests = @("SaverTest.stays_below_the_step") }
        foreach ($case in @(@("[differential]", 3), @("[differential: old]", 3), @("[differential:paths]", 0))) {
            $repo = New-KindRepo "$($case[0]) preview and saved file agree" $tests
            try {
                $g = Invoke-Gate $repo (Invoke-Commands $repo).Path
                "$($case[0]) $($g.Code)" | Should Be "$($case[0]) $($case[1])"
                if ($case[1] -eq 3) { $g.Out | Should Match "\[differential:old\] names no recording of the old output" }
            } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    It "refuses DONE on an end-to-end criterion driven on a device with no Journey or no report (ADR-069)" {
        $repo = New-KindRepo "SaverTest" @{}
        try {
            Set-Criterion $repo "3" "[e2e] open Result and see two different pictures" @{ proof_kind = "device"; status = "SIGNED" }
            $r = Invoke-Commands $repo
            (Invoke-Gate $repo $r.Path).Out | Should Match "criterion 3: \[e2e\] was driven on a device and names no journey"

            Set-Row $repo "3" @{ journey = "result-shows-two-pictures" } | Out-Null
            $g = Invoke-Gate $repo $r.Path
            $g.Out | Should Match "journeys/result-shows-two-pictures.xml does not exist"
            $g.Out | Should Match "has no report"

            Write-F $repo "journeys/result-shows-two-pictures.xml" "<journey/>"
            Write-F $repo ".harness/run/journeys/result-shows-two-pictures.md" "driven"
            Set-Row $repo "3" @{ deps = @{ files = @("app/src/main/java/t/result/ResultScreen.kt", "journeys/result-shows-two-pictures.xml"); components = @("result"); tags = @(); tests = @() } } | Out-Null
            Set-Proved $repo
            $g = Invoke-Gate $repo (Invoke-Commands $repo).Path
            $g.Out | Should Match "PASS-valid"

            Set-Row $repo "3" @{ proof_kind = "human"; journey = "" } | Out-Null
            (Invoke-Gate $repo (Invoke-Commands $repo).Path).Code | Should Be 0
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "asks for an earlier run's Journey again only when a file it walks changed in this run (ADR-069)" {
        $repo = New-ScopeRepo
        try {
            Write-F $repo "journeys/save-one-photo.xml" "<journey/>"
            Write-F $repo ".harness/knowledge/journeys.json" (@{ journeys = @(@{ name = "save-one-photo"; files = @($saver) }) } | ConvertTo-Json -Depth 5)
            Set-Row $repo "1" @{ deps = @{ files = @($saver, "journeys/save-one-photo.xml"); components = @("save"); tags = @(); tests = @() } } | Out-Null
            Set-Proved $repo
            (Invoke-Scope $repo @("-Final")).Code | Should Be 0

            Write-F $repo $saver "class Saver2"
            $changed = Commit-All $repo "change"
            Set-Proved $repo
            Invoke-Scope $repo | Out-Null
            @((Read-Scope $repo).earlier_journeys)[0].name | Should Be "save-one-photo"
            (Get-Content (Join-Path $repo ".harness/run/evidence/verify-scope.md") -Raw) | Should Match "Earlier Journeys to drive again \(1\)"
            $g = Invoke-Scope $repo @("-Final")
            $g.Code | Should Be 3
            $g.Out | Should Match "earlier Journey save-one-photo: not driven again, though this run changed $saver"

            $path = Join-Path $repo ".harness/run/verification.json"
            foreach ($case in @(@("PASS", "", 0), @("FAIL", "", 3), @("NOT_DRIVEN", "", 3), @("NOT_DRIVEN", "no emulator could start", 0))) {
                $l = Get-Content $path -Raw | ConvertFrom-Json
                $l | Add-Member -NotePropertyName replays -NotePropertyValue @(@{ journey = "save-one-photo"; status = $case[0]; proved_at = $changed; reason = $case[1] }) -Force
                Write-F $repo ".harness/run/verification.json" ($l | ConvertTo-Json -Depth 8)
                Commit-All $repo "replay" | Out-Null
                $g = Invoke-Scope $repo @("-Final")
                "$($case[0]) $($case[1]) $($g.Code)" | Should Be "$($case[0]) $($case[1]) $($case[2])"
                if ($case[1]) { $g.Out | Should Match "save-one-photo was not driven again: no emulator could start" }
            }
        } finally { Remove-Item $repo -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It "ends a run FAILED when the engine reports DONE over a skipped property test, and DONE when it ran (ADR-069)" {
        foreach ($case in @(@("SaverTest.left out", 4), @("SaverTest.stays_below_the_step", 0))) {
            $repo = New-KindRepo "[property] the size written is never above the step" @{ proof_tests = @($case[0]) }
            try {
                Copy-Item (Join-Path $RepoRootDir ".harness/loop/bin") (Join-Path $repo ".harness/loop/bin") -Recurse
                Write-F $repo ".harness/knowledge/capabilities.json" '{"entries":[{"allow":["Bash(echo *)"]}]}'
                Write-F $repo ".harness/run/STATE.md" "- **DONE-candidate:** yes"
                Write-F $repo ".harness/run/queue.txt" "COMMIT|DONE|every criterion is PASS"
                Commit-All $repo "state" | Out-Null
                $env:FAKE_CLAUDE_QUEUE = Join-Path $repo ".harness/run/queue.txt"
                $exit = Invoke-RunPs1 -TestRepo $repo -ExtraArgs @("-MaxIterations", "20")
                $log = Get-Content (Join-Path $env:TEMP "loop-run-$(Split-Path $repo -Leaf).log") -Raw
                "exit $exit`n$log" | Should Match "^exit $($case[1])\n"
                if ($case[1] -eq 4) { $log | Should Match "DONE refused by the gate: (?s).*criterion 1: \[property\] test SaverTest.left out was skipped" }
            } finally { Remove-TestRepo -TestRepo $repo }
        }
    }

    It "has the process ask for a Test Kind from the DoD to the Reviewer, and ships the recipe Workers may read (ADR-069)" {
        $loop = Join-Path $RepoRootDir ".harness/loop"
        $spec = Get-Content (Join-Path $loop "ENGINE.md") -Raw -Encoding UTF8
        foreach ($kind in @("[differential]", "[differential:paths]", "[e2e]", "[property]")) { $spec.Contains("| ``$kind`` |") | Should Be $true }
        $spec | Should Match 'recording Phase of its own'
        $spec | Should Match 'journeys/<name>\.xml'
        $spec | Should Not Match 'journeys/<criterion-id>'
        (Get-Content (Join-Path $loop "agents/loop-reviewer.md") -Raw) | Should Match 'name one plausible wrong version of the code'
        (Get-Content (Join-Path $loop "agents/loop-analyst.md") -Raw) | Should Match 'carry no Test Kind'
        (Get-Content (Join-Path $loop "templates/WORKER-BRIEF.template.md") -Raw) | Should Match 'packs/android/test-kinds\.md'
        $pack = Get-Content (Join-Path $loop "packs/android/test-kinds.md") -Raw
        foreach ($h in @("## Property", "## Differential: the old output", "## Differential: two paths", "## End to end")) { $pack.Contains($h) | Should Be $true }
        $deps = Get-Content (Join-Path $loop "dependencies.json") -Raw | ConvertFrom-Json
        $kotest = @($deps.consumer.android | Where-Object { $_.name -eq "Kotest Property" })[0]
        $kotest.default | Should Be $true
        $pack.Contains("kotest = `"$($kotest.version)`"") | Should Be $true
    }
}
