<#
.SYNOPSIS
    Stand-in for the real `claude` CLI, used by run.Tests.ps1 via run.ps1's -ClaudeCommand seam.

.DESCRIPTION
    Ignores every argument it's given (prompt, --append-system-prompt-file, --settings, ...).
    Each invocation pops one directive from the queue file at $env:FAKE_CLAUDE_QUEUE and reacts.

    Because run.ps1 now always requests --output-format stream-json (the Runtime needs
    `rate_limit_event` for the quota bound, ADR-012), this stub emits real stream-json lines on
    stdout so the Runtime's parser and quota logic are genuinely exercised, not assumed.

    Directives:
      CONTINUE|<reason>        -> stream-json + .harness/run/STATUS.md = CONTINUE
      DONE|<reason>            -> stream-json + .harness/run/STATUS.md = DONE
      ESCALATE|<reason>        -> stream-json + .harness/run/STATUS.md = ESCALATE
      FAILED|<reason>          -> stream-json + .harness/run/STATUS.md = FAILED
      CRASH                    -> emits nothing, writes nothing (a crashed invocation)
      SLEEP:<seconds>          -> sleeps, writes nothing (run-lock / hard-timeout tests)
      IDLE:<seconds>           -> emits one event, then goes silent (idle-timeout tests)
      QUOTA:<pct>|<directive>  -> emits rate_limit_event at <pct> utilization on five_hour,
                                  then behaves as <directive> (e.g. QUOTA:95|CONTINUE|more work)
      QUOTA7:<pct>|<directive> -> same, but the utilization lands on the seven_day window
      WARNED7|<directive>      -> allowed_warning typed seven_day (five_hour 45%, seven_day 88%),
                                  then behaves as <directive>
      REJECTED                 -> rate_limit_event with status=rejected, writes no status
                                  (an invocation the usage limit refused to run)
      RLE:<5h>@<s>[,<7d>@<s>][,<status>,<type>]|<directive>
                               -> one rate_limit_event shaped like the CLI's: five_hour at <5h>%
                                  resetting <s> seconds after this invocation started (negative =
                                  already past; "-@0" leaves five_hour out), seven_day likewise
                                  if given (left out if not),
                                  status/rateLimitType default allowed/five_hour. Chain several to
                                  replay a field sequence, e.g. the 2026-11-25 account switch:
                                  RLE:99@4800,85@90000|RLE:20@11000,90@500000,allowed_warning,seven_day|CONTINUE|x
      ACCOUNT:<id>|<directive> -> rewrites $env:FAKE_CLAUDE_ACCOUNT_FILE as a Claude Code settings file
                                  signed in as <id>, as a `/login` does, then behaves as <directive>
      COMMIT|<directive>       -> writes .harness/run/STATE.md, commits everything (a Stable
                                  Checkpoint), then behaves as <directive>
      FORCEADD:<path>|<directive> -> stages <path> with `git add -f`, past .git/info/exclude, then
                                  behaves as <directive>. Chain it before COMMIT to commit it.
      SETMODE:<mode>|<directive> -> rewrites <git-dir>/foreman-mode, as the Skill does to switch a
                                  live run, then behaves as <directive>
      TOUCH:<path>|<directive> -> appends a byte to <path> (relative to the repo root), as anything
                                  re-recording a screenshot baseline would, then behaves as
                                  <directive>. Chain it before COMMIT to commit the change.
                                  (e.g. SETMODE:Autonomous|CONTINUE|more work)
      CLEAR:<path>|<directive> -> rewrites <path> as "# ISSUES" and one line, as Kanso's Run 2
                                  rewrote .harness/ISSUES.md in 0670172 and dropped five unsigned
                                  items, then behaves as <directive>
      TICK:<path>|<directive>  -> ticks every "- [ ]" box in <path>, as closing signed items in
                                  place would, then behaves as <directive>
      LINGER|<directive>       -> behaves as <directive>, then stays alive for five minutes after its
                                  result, as an engine whose background shell hung would
      REPLACE:<path>:<old>=><new>|<directive> -> replaces the text <old> with <new> in <path>, then
                                  behaves as <directive>
      DREAM:<text>             -> a Dreaming Pass (ADR-054): emits one result whose text is <text>
                                  (e.g. "Pull request: https://github.com/o/r/pull/9") and writes no
                                  status, as `claude -p /dream` does

    An empty or missing queue writes nothing (a crash), so an unconfigured test fails loudly
    rather than silently looping.
#>

# NO param() block, deliberately: this mirrors the real npm `claude.ps1` shim, which has none
# either. A script with parameters makes PowerShell bind `--append-system-prompt-file` as a named
# parameter and fail; with no param block every argument arrives verbatim in $args.

# Record whether the launcher left us "expecting input". The real npm `claude` shim branches on
# $MyInvocation.ExpectingInput and, when true, does `$input | & claude.exe` -- which blocks forever
# if stdin is an inherited pipe that never closes. run.ps1 must therefore hand the engine a
# finite stdin. Observed hanging 11 minutes in the field before this was fixed.
if ($env:FAKE_CLAUDE_STDINLOG) {
    # Drain stdin to completion. The point is not whether stdin is redirected -- with
    # -RedirectStandardInput it IS, and ExpectingInput is therefore True -- but whether it is
    # FINITE. An empty file enumerates to zero items at once; an inherited pipe that never closes
    # would block here forever, which is precisely the hang this guards against.
    $items = @($input)
    try { Add-Content -Path $env:FAKE_CLAUDE_STDINLOG -Value ("stdinItems=" + $items.Count) } catch {}
}

# Optional: record the exact argument vector run.ps1 passed, so a test can assert the
# invocation contract (e.g. that the engine spec travels by file, not inline).
if ($env:FAKE_CLAUDE_ARGLOG) {
    try { Add-Content -Path $env:FAKE_CLAUDE_ARGLOG -Value (($args -join ' ') + " [env CLAUDE_CODE_DISABLE_AUTO_MEMORY=$($env:CLAUDE_CODE_DISABLE_AUTO_MEMORY)]") } catch {}
}

# Optional: record the system prompt file's CONTENT, one block per invocation, each opened by a
# "=====SPEC=====" line. run.ps1 deletes a Stage-cut spec once the engine exits (ADR-046), so the
# path in the argument log cannot be read afterwards.
if ($env:FAKE_CLAUDE_SPECLOG) {
    $i = [Array]::IndexOf([string[]]$args, "--append-system-prompt-file")
    if ($i -ge 0 -and ($i + 1) -lt $args.Count) {
        try { Add-Content -Path $env:FAKE_CLAUDE_SPECLOG -Value ("=====SPEC=====`n" + [System.IO.File]::ReadAllText($args[$i + 1])) } catch {}
    }
}

# Optional: record the working tree as the engine finds it on entry - what ENGINE.md 6.1 inspects
# to decide whether the previous invocation left crash debris.
if ($env:FAKE_CLAUDE_GITSTATUSLOG) {
    $porcelain = @(& git status --porcelain --untracked-files=all 2>$null) -join ';'
    try { Add-Content -Path $env:FAKE_CLAUDE_GITSTATUSLOG -Value ("entry: " + $porcelain) } catch {}
}

$RepoRoot = (Get-Location).Path
$RunDir = Join-Path (Join-Path $RepoRoot ".harness") "run"
if (-not (Test-Path $RunDir)) { New-Item -ItemType Directory -Path $RunDir -Force | Out-Null }

$QueueFile = $env:FAKE_CLAUDE_QUEUE
if (-not $QueueFile -or -not (Test-Path $QueueFile)) { exit 0 }

$lines = @(Get-Content $QueueFile)
if ($lines.Count -eq 0) { exit 0 }

$directive = $lines[0]
$rest = if ($lines.Count -gt 1) { $lines[1..($lines.Count - 1)] } else { @() }
Set-Content -Path $QueueFile -Value $rest

# ---------- emitters ----------
# One clock reading per invocation, so every event of a chain names the same window by the same
# resetsAt, as the CLI's events do (ADR-057).
$InvocationEpoch = [long][Math]::Floor((Get-Date).ToUniversalTime().Subtract([datetime]'1970-01-01').TotalSeconds)

function Emit-RateLimit {
    param([double]$FiveHour, [double]$SevenDay, [string]$Status = "allowed", [string]$Type = "five_hour", [int]$ResetsIn = 600)
    # A rejection resets ~2 s out so the waiting tests stay fast; other readings are ten minutes out,
    # so the window is still current when the Runtime checks the ceiling after the Iteration.
    $resets = $InvocationEpoch + $ResetsIn
    $obj = @{
        type = "rate_limit_event"
        session_id = "fake-session"
        rate_limit_info = @{
            status = $Status
            rateLimitType = $Type
            resetsAt = $resets
            unifiedWindows = @{
                five_hour = @{ utilization = $FiveHour; resetsAt = $resets }
                seven_day = @{ utilization = $SevenDay; resetsAt = $resets }
            }
        }
    }
    Write-Output ($obj | ConvertTo-Json -Depth 6 -Compress)
}

function Emit-Activity {
    param([string]$Text)
    $assistant = @{
        type = "assistant"
        session_id = "fake-session"
        message = @{ content = @( @{ type = "text"; text = $Text } ) }
    }
    Write-Output ($assistant | ConvertTo-Json -Depth 6 -Compress)
}

function Emit-Result {
    $res = @{
        type = "result"; subtype = "success"; is_error = $false; num_turns = 1
        total_cost_usd = 0.001
        usage = @{ input_tokens = 10; output_tokens = 5; cache_read_input_tokens = 0 }
        subagent_stats = @{ spawned = 0; completed = 0; failed = 0 }
    }
    Write-Output ($res | ConvertTo-Json -Depth 6 -Compress)
}

function Write-Status {
    param([string]$Word, [string]$Reason)
    Set-Content -Path (Join-Path $RunDir "STATUS.md") -Value "$Word`n$Reason"
}

# ---------- non-reporting directives ----------
if ($directive -eq "CRASH") { exit 0 }

if ($directive -like "DREAM:*") {
    $res = @{ type = "result"; subtype = "success"; is_error = $false; num_turns = 1; result = $directive.Substring(6) }
    Write-Output ($res | ConvertTo-Json -Depth 4 -Compress)
    exit 0
}

if ($directive -like "SLEEP:*") {
    Start-Sleep -Seconds ([int]($directive.Substring(6)))
    exit 0
}

if ($directive -like "IDLE:*") {
    # One event proves the stream started, then silence: exactly the hang the idle bound catches.
    Emit-Activity "starting work"
    Start-Sleep -Seconds ([int]($directive.Substring(5)))
    exit 0
}

if ($directive -eq "REJECTED") {
    Emit-RateLimit -FiveHour 1.0 -SevenDay 0.5 -Status "rejected" -ResetsIn 2
    exit 0
}

# RLE: field-shaped rate_limit_events, one per prefix, in order.
while ($directive -match '^RLE:([^|]+)\|(.+)$') {
    $spec = $Matches[1] -split ','
    $directive = $Matches[2]
    $windows = @{}
    $position = 0
    foreach ($pair in @($spec | Where-Object { $_ -match '@' })) {
        $pct, $in = $pair -split '@'
        $name = if ($position -eq 0) { "five_hour" } else { "seven_day" }
        $position++
        # "-" leaves the window out, as the CLI does for a window nobody has used this period.
        if ($pct -ne "-") { $windows[$name] = @{ utilization = [double]$pct / 100.0; resetsAt = $InvocationEpoch + [long]$in } }
    }
    $words = @($spec | Where-Object { $_ -notmatch '@' })
    $status = if ($words.Count -ge 1) { $words[0] } else { "allowed" }
    $type = if ($words.Count -ge 2) { $words[1] } else { "five_hour" }
    $top = if ($windows.ContainsKey($type)) { $windows[$type].resetsAt } else { $InvocationEpoch + 600 }
    $obj = @{ type = "rate_limit_event"; session_id = "fake-session"
              rate_limit_info = @{ status = $status; rateLimitType = $type; resetsAt = $top; unifiedWindows = $windows } }
    Write-Output ($obj | ConvertTo-Json -Depth 6 -Compress)
}

# ACCOUNT: a `/login` to another account, written where run.ps1 -AccountFile reads it.
if ($directive -match '^ACCOUNT:([^|]+)\|(.+)$') {
    Set-Content -Path $env:FAKE_CLAUDE_ACCOUNT_FILE -Value ('{"numStartups":3,"oauthAccount":{"accountUuid":"' + $Matches[1] + '","emailAddress":"test@local"}}') -Encoding ascii
    $directive = $Matches[2]
}

# The CLI has THREE statuses, not two: allowed / allowed_warning / rejected. A warned invocation
# was permitted and must never be mistaken for a rejection - doing so would make the Runtime sleep
# for hours on an invocation that simply crashed. WARNED emits the warning and then behaves as the
# following directive, exactly as the real CLI does.
if ($directive -match '^WARNED\|(.+)$') {
    Emit-RateLimit -FiveHour 0.5 -SevenDay 0.2 -Status "allowed_warning"
    $directive = $Matches[1]
}

# SETMODE: stands in for the Skill's `/foreman mode ...` rewriting the Run Mode file while this
# Iteration is still running (ADR-027), then behaves as the following directive.
if ($directive -match '^SETMODE:([A-Za-z]+)\|(.+)$') {
    $gitDir = (& git rev-parse --absolute-git-dir 2>$null).Trim()
    Set-Content -Path (Join-Path $gitDir "foreman-mode") -Value $Matches[1] -Encoding ascii
    $directive = $Matches[2]
}

# TOUCH: changes a file's bytes - here, a screenshot baseline moved by something other than the
# wrapper (ADR-036) - then behaves as the following directive.
if ($directive -match '^TOUCH:([^|]+)\|(.+)$') {
    Add-Content -Path (Join-Path (Get-Location) $Matches[1]) -Value "x" -NoNewline
    $directive = $Matches[2]
}

# CLEAR: regenerates an Issues Report from this run's knowledge alone - the field event of Kanso's
# Run 2 (0670172), which dropped five unsigned items an earlier run had left.
if ($directive -match '^CLEAR:([^|]+)\|(.+)$') {
    Set-Content -Path (Join-Path (Get-Location) $Matches[1]) -Value @("# ISSUES", "", "- No abandoned or unreachable tasks.")
    $directive = $Matches[2]
}

# REPLACE: a literal edit, for a report rewritten so one item stands where another was.
if ($directive -match '^REPLACE:([^:]+):(.+?)=>([^|]*)\|(.+)$') {
    $replacePath = Join-Path (Get-Location) $Matches[1]
    $old = $Matches[2]; $new = $Matches[3]; $directive = $Matches[4]
    Set-Content -Path $replacePath -Value ((Get-Content $replacePath -Raw).Replace($old, $new)) -NoNewline
}

# TICK: closes every unsigned item in place, the way a signed item is meant to leave.
if ($directive -match '^TICK:([^|]+)\|(.+)$') {
    $tickPath = Join-Path (Get-Location) $Matches[1]
    $directive = $Matches[2]
    Set-Content -Path $tickPath -Value ((Get-Content $tickPath) -replace '^(\s*[-*]\s+)\[ \]', '$1[x]')
}

# FORCEADD: stages a path past .git/info/exclude, the one way an excluded file still reaches a commit.
if ($directive -match '^FORCEADD:([^|]+)\|(.+)$') {
    & git add -f -- $Matches[1] 2>$null | Out-Null
    $directive = $Matches[2]
}

# COMMIT: stands in for the engine's Stable Checkpoint - stage everything and commit, exactly as a
# real Iteration ends (ENGINE.md 6) - then behaves as the following directive.
if ($directive -match '^COMMIT\|(.+)$') {
    $directive = $Matches[1]
    Set-Content -Path (Join-Path $RunDir "STATE.md") -Value "checkpointed by fake-claude"
    & git add -A 2>$null | Out-Null
    & git -c user.email=test@local -c user.name=LoopTest commit --quiet -m "loop(phase-0): fake checkpoint" 2>$null | Out-Null
}

# WARNED7: the CLI warns about the SEVEN-day window (from 75%) while five-hour is low - the exact
# event that made a field run sleep until a five-hour reset that could never clear it.
if ($directive -match '^WARNED7\|(.+)$') {
    Emit-RateLimit -FiveHour 0.45 -SevenDay 0.88 -Status "allowed_warning" -Type "seven_day"
    $directive = $Matches[1]
}

# WARNCRASH: warned, then dies without a status. This is the trap: the old code treated any
# non-"allowed" status as a rejection and would wait for a reset instead of counting a crash.
if ($directive -eq "WARNCRASH") {
    Emit-RateLimit -FiveHour 0.5 -SevenDay 0.2 -Status "allowed_warning"
    exit 0
}

# ---------- quota-prefixed directives ----------
$fiveHour = 0.37
$sevenDay = 0.18
$emitQuota = $false

if ($directive -match '^QUOTA7?:([0-9.]+)\|(.+)$') {
    $pct = [double]$Matches[1] / 100.0
    if ($directive.StartsWith("QUOTA7:")) { $sevenDay = $pct } else { $fiveHour = $pct }
    $emitQuota = $true
    $directive = $Matches[2]
}

if ($emitQuota) { Emit-RateLimit -FiveHour $fiveHour -SevenDay $sevenDay }

# LINGER: reports, then does not exit - Kanso's engine on 2026-10-07, whose result came while a
# background shell it had started sat on a malformed heredoc and kept the process alive.
$linger = $false
if ($directive -match '^LINGER\|(.+)$') { $linger = $true; $directive = $Matches[1] }

# ---------- reporting directives ----------
$parts = $directive -split '\|', 2
$word = $parts[0]
$reason = if ($parts.Count -gt 1) { $parts[1] } else { "fake-claude stub" }

Emit-Activity "doing $word work"
Write-Status -Word $word -Reason $reason
Emit-Result
if ($linger) { [Console]::Out.Flush(); Start-Sleep -Seconds 300 }
exit 0
