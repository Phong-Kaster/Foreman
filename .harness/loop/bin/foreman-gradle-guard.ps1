$ErrorActionPreference = "Stop"

try {
    $hook = [Console]::In.ReadToEnd() | ConvertFrom-Json
    if ("$($hook.tool_name)" -ne "Bash" -or "$($hook.agent_type)") { exit 0 }
    $command = "$($hook.tool_input.command)"
    if ($command -notmatch '(?i)gradle|\.(?:sh|bash)\b|foreman-(?:compile|record-baselines|verify-commands)\.ps1') { exit 0 }
    . (Join-Path $PSScriptRoot "bash-common.ps1")
    . (Join-Path $PSScriptRoot "gradle-common.ps1")
} catch { exit 0 }

$repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$root = $repoRoot.TrimEnd('\', '/') + '\'
$freshSeconds = 8
$stopGradle = "powershell -NoProfile -File .harness/loop/bin/foreman-stop-gradle.ps1"
$whyNot = "Two runs at once write the same build outputs and fail each other (java.io.EOFException, or Unable to delete directory ... test-results)."
$writtenScripts = @{}
$shellFunctions = @{}
$script:overlap = $false
$script:nested = $null
$script:startSeen = $false
$script:clearsFirst = $false

function Refuse { exit 0 }

function Deny([string]$why) {
    [Console]::Error.WriteLine("Refused by Foreman's Gradle guard (ADR-067): $why")
    exit 2
}

function New-Reading([bool]$starts, [bool]$left) {
    return [pscustomobject]@{ Starts = $starts; Left = $left }
}

function Resolve-BashPath([string]$path, [string]$dir) {
    $p = $path.Trim('"', "'")
    if (-not $p -or $p -match '[$`*?]' -or $p -eq '-') { return $null }
    if ($p -match '^~(?=/|$)') { $p = $env:USERPROFILE + $p.Substring(1) }
    elseif ($p -match '^/tmp(?=/|$)') { $p = [System.IO.Path]::GetTempPath().TrimEnd('\') + $p.Substring(4) }
    elseif ($p -match '^/([A-Za-z])(?=/|$)') { $p = $Matches[1] + ':\' + $p.Substring(2).TrimStart('/') }
    elseif ($p -notmatch '^[A-Za-z]:[\\/]') {
        if (-not $dir) { return $null }
        $p = Join-Path $dir $p
    }
    try { return [System.IO.Path]::GetFullPath($p).TrimEnd('\') } catch { return $null }
}

function Get-Words([string]$text) {
    return , @([regex]::Matches($text, '"(?:[^"\\]|\\.)*"|''[^'']*''|\S+') | ForEach-Object { $_.Value.Trim('"', "'") })
}

function Test-GradleStart([string]$text, [string]$dir) {
    $words = Get-Words $text
    $project = $null
    for ($i = 1; $i -lt $words.Count; $i++) {
        if ($words[$i] -cmatch '^(?:--version|-v|--help|-h|-\?|--status|--stop)$') { return $false }
        if ($words[$i] -cmatch '^(?:-p|--project-dir)$' -and $i + 1 -lt $words.Count) { $project = $words[$i + 1] }
        elseif ($words[$i] -cmatch '^--project-dir=(.+)$') { $project = $Matches[1] }
    }
    $where = $dir
    if ($project) { $where = Resolve-BashPath $project $dir }
    elseif ($words[0] -match '[\\/]') { $where = Resolve-BashPath ($words[0] -replace '[\\/][^\\/]*$', '/') $dir }
    if (-not $where) { return $true }
    if ($where -ieq $repoRoot) { return $true }
    return ($project -or $words[0] -notmatch '(?i)gradlew') -and $where.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)
}

function Get-ScriptText([string]$path) {
    if (-not $path) { return "" }
    if ($writtenScripts.ContainsKey($path)) { return $writtenScripts[$path] }
    if ([System.IO.Path]::GetExtension($path) -notmatch '(?i)^(?:|\.sh|\.bash)$') { return "" }
    $file = New-Object System.IO.FileInfo($path)
    if (-not $file.Exists -or $file.Length -gt 100KB) { return "" }
    $text = [System.IO.File]::ReadAllText($path)
    if (-not $file.Extension -and $text -notmatch '^#![^\r\n]*sh\b') { return "" }
    return $text
}

function Read-Script([string]$path, [string]$dir, [int]$level) {
    $text = Get-ScriptText (Resolve-BashPath $path $dir)
    if ($text -notmatch '(?i)gradle|\.(?:sh|bash)\b') { return (New-Reading $false $false) }
    return (Read-Line $text $dir ($level + 1))
}

function Test-Line([string]$line, [int]$level) {
    $script:nested = Read-Line $line $script:currentDir $level
}

function Read-Segment([string]$segment, [string]$dir, [int]$level) {
    $none = New-Reading $false $false
    $s = $segment
    while ($s -match '^(?:!|if|then|elif|else|while|until|do)\s+') { $s = $s.Substring($Matches[0].Length) }
    if ($s -match '^(?:function\s+([A-Za-z_][\w-]*)\s*(?:\(\s*\))?|([A-Za-z_][\w-]*)\s*\(\s*\))\s*\{\s([\s\S]*)\}[^}]*$') {
        $shellFunctions["$($Matches[1])$($Matches[2])"] = $Matches[3]
        return $none
    }

    $script:nested = $null
    $script:currentDir = $dir
    $s = Unwrap-Command $s $level
    if ($script:nested) { return $script:nested }
    if (-not $s) { return $none }
    if ($s -match '^\(([\s\S]*)\)[^)]*$' -or $s -match '^\{\s([\s\S]*)\}[^}]*$') { return (Read-Line $Matches[1] $dir ($level + 1)) }

    $first = First-Word $s
    $program = (Program-Name $first) -replace '\.exe$', ''
    switch -Regex ($program) {
        '^gradlew?(?:\.bat|\.cmd)?$' { return (New-Reading (Test-GradleStart $s $dir) $false) }
        '^(?:bash|sh)$' {
            if ($s -match '\s-[a-z]*c\s+(?:"((?:[^"\\]|\\.)*)"|''([^'']*)''|([\s\S]+)$)') { return (Read-Line ($Matches[1] + $Matches[2] + $Matches[3]) $dir ($level + 1)) }
            $words = Get-Words $s
            if ($words -ccontains '-n') { return $none }
            for ($i = 1; $i -lt $words.Count -and $words[$i].StartsWith('-'); $i++) { }
            if ($i -ge $words.Count) { return $none }
            if ((Program-Name $words[$i]) -eq 'gradlew') { return (New-Reading (Test-GradleStart (($words[$i..($words.Count - 1)]) -join ' ') $dir) $false) }
            return (Read-Script $words[$i] $dir $level)
        }
        '^(?:source|\.)$' {
            $words = Get-Words $s
            if ($words.Count -lt 2) { return $none }
            return (Read-Script $words[1] $dir $level)
        }
        '^eval$' {
            if ($s -match '^\S+\s+([\s\S]+)$') { return (Read-Line ($Matches[1].Trim().Trim('"', "'")) $dir ($level + 1)) }
            return $none
        }
        '^cmd$' {
            if ($s -match '\s/{1,2}[cCkK]\s+([\s\S]+)$') { return (Read-Line ($Matches[1].Trim('"')) $dir ($level + 1)) }
            return $none
        }
        '^(?:powershell|pwsh)$' {
            if ($s -match '(?i)\s-File\s+(?:"[^"]*[\\/]|''[^'']*[\\/]|\S*[\\/])?foreman-(?:compile|record-baselines|verify-commands)\.ps1') { return (New-Reading $true $false) }
            if ($s -match '(?i)\s-File\s+\S*foreman-stop-gradle\.ps1' -and -not $script:startSeen) { $script:clearsFirst = $true }
            if ($s -match '(?i)\s-(?:Command|c)\s+([\s\S]+)$') { return (Read-Line ($Matches[1].Trim('"', "'")) $dir ($level + 1)) }
            return $none
        }
    }
    if ($shellFunctions.ContainsKey($first)) { return (Read-Line $shellFunctions[$first] $dir ($level + 1)) }
    if ($first -match '[\\/]') { return (Read-Script $first $dir $level) }
    return $none
}

function Remove-Comments([string]$text) {
    return [regex]::Replace($text, '(?<keep>''[^'']*''|"(?:[^"\\]|\\[\s\S])*"|\\[\s\S])|(?<=^|[\s;&|(])#[^\n]*', '${keep}')
}

function Read-Line([string]$line, [string]$dir, [int]$level) {
    $starts = $false; $running = $false
    if ($level -gt 5) { return (New-Reading $false $false) }
    $line = [regex]::Replace($line, '\$\(\s*cat\s+<<-?\s*([''"\\]?)(\w+)\1[^\n]*\n[\s\S]*?\n\s*\2\s*\)', 'text')
    $parsed = Split-Heredocs $line
    foreach ($h in $parsed.Bodies) {
        if ($h.Line -match '(?<![\d&>])>{1,2}\s*("[^"]+"|''[^'']+''|[^\s;&|<>]+)' -or $h.Line -match '\btee\s+(?:-a\s+)?("[^"]+"|''[^'']+''|[^\s;&|<>]+)') {
            $written = Resolve-BashPath $Matches[1] $dir
            if ($written) { $writtenScripts[$written] = ($h.Body -join "`n") }
        }
    }
    $text = (Remove-Comments $parsed.Text) -replace '\\\r?\n', ' '

    foreach ($m in [regex]::Matches((Remove-SingleQuoted $text), '[$<]\(((?:[^()]|\([^()]*\))*)\)')) {
        $inner = $m.Groups[1].Value
        if ($inner -match '(?i)gradle|\.(?:sh|bash)\b' -and -not $inner.Contains('<<')) {
            if ((Read-Line $inner $dir ($level + 1)).Starts) { $starts = $true }
        }
    }

    $segments = Split-Line $text $true
    $loops = New-Object System.Collections.Stack
    $listEnd = -1; $listDir = $dir; $background = $false
    for ($i = 0; $i -lt $segments.Count; $i++) {
        $s = $segments[$i].Text
        if ($i -gt $listEnd) {
            if ($background) { $dir = $listDir }
            for ($listEnd = $i; $listEnd -lt $segments.Count -and @('and', '|', 'redirect') -ccontains $segments[$listEnd].Operator; $listEnd++) { }
            $listDir = $dir
            $background = $listEnd -lt $segments.Count -and $segments[$listEnd].Operator -eq '&'
        }

        if ($s -match '^(?:for|while|until)\s') { $loops.Push(@{ Starts = $false; Background = $false; Sleeps = $false; Waits = ($s -notmatch '^for\s') }) }
        if ($s -match '^(?:do\s+)?sleep\s') { foreach ($loop in $loops) { $loop.Sleeps = $true } }
        if ($s -match '^wait(?:\s|$)') {
            $running = $false
            foreach ($loop in $loops) { $loop.Background = $false }
            continue
        }
        if ($s -match '^done(?:\s|$)' -and $loops.Count -gt 0) {
            $loop = $loops.Pop()
            if ($loop.Background) { $script:overlap = $true }
            if ($loop.Starts -and $background) { $running = $true }
            if ($loop.Waits -and $loop.Sleeps -and -not $background -and -not $script:startSeen) { $script:clearsFirst = $true }
            continue
        }
        if ($s -match '^(?:cd|pushd)\s+(?:--\s+)?("[^"]*"|''[^'']*''|\S+)') {
            $dir = Resolve-BashPath $Matches[1] $dir
            continue
        }

        $r = Read-Segment $s $dir $level
        if (-not $r.Starts) { continue }
        $starts = $true; $script:startSeen = $true
        foreach ($loop in $loops) { $loop.Starts = $true }
        if ($running) { $script:overlap = $true }
        if ($background -or $r.Left) {
            $running = $true
            foreach ($loop in $loops) { $loop.Background = $true }
        }
    }
    return (New-Reading $starts $running)
}

function Get-RepoGradle {
    try {
        return @(Get-CimInstance Win32_Process -Filter "Name='java.exe' OR Name='javaw.exe'" -ErrorAction Stop | Where-Object { $_.CommandLine -and (Test-IsRepoGradle $_) })
    } catch { return @() }
}

function Test-IsClient($p) { return (Get-NormalCommand $p).IndexOf($root + 'gradle\wrapper\gradle-wrapper.jar', [StringComparison]::OrdinalIgnoreCase) -ge 0 }

function Deny-Running([object[]]$processes) {
    $p = (@($processes | Where-Object { Test-IsClient $_ }) + $processes)[0]
    $age = (Get-Date) - $p.CreationDate
    $for = "{0} min {1:00} s" -f [Math]::Floor($age.TotalMinutes), $age.Seconds
    $doing = ""
    if ($p.CommandLine -match '(?i)gradle-wrapper\.jar"?\s+(?:org\.gradle\.wrapper\.GradleWrapperMain\s+)?(.+)$') {
        $tasks = $Matches[1].Trim()
        if ($tasks.Length -gt 160) { $tasks = $tasks.Substring(0, 160) + '...' }
        $doing = ", running ``$tasks``"
    }
    Deny "a Gradle run of this repository is still going: PID $(Format-Process $p), started $($p.CreationDate.ToString('HH:mm:ss')), $for ago$doing. $whyNot Wait for that run to end and read its result, then run this command; ``tasklist //FI ""PID eq $($p.ProcessId)""`` shows whether it is still alive (Git Bash's ``ps`` does not list it, and a background task reported as completed may have left it running). If it is a run of yours you no longer want, run ``$stopGradle``, then this command again. If you did not start it, only wait."
}

function Find-RunningGradle {
    $found = @(Get-RepoGradle)
    for ($k = 0; $k -lt 6 -and $found.Count -gt 0 -and @($found | Where-Object { Test-IsClient $_ }).Count -eq 0; $k++) {
        Start-Sleep -Milliseconds 500
        $found = @(Get-RepoGradle)
    }
    return , $found
}

function Open-Claim {
    $name = $repoRoot.ToLowerInvariant() -replace '[^a-z0-9]', '-'
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ("foreman-gradle-" + $name.Substring([Math]::Max(0, $name.Length - 100)) + ".claim")
    $deadline = (Get-Date).AddSeconds($freshSeconds + 4)
    while ($true) {
        try { return [System.IO.File]::Open($path, 'OpenOrCreate', 'ReadWrite', 'None') }
        catch [System.IO.IOException] { if ((Get-Date) -ge $deadline) { return $null } }
        catch { return $null }
        Start-Sleep -Milliseconds 100
    }
}

function Get-ClaimAge($claim) {
    $buffer = New-Object byte[] 64
    $read = $claim.Read($buffer, 0, $buffer.Length)
    $ticks = [long]0
    if (-not [long]::TryParse([System.Text.Encoding]::ASCII.GetString($buffer, 0, $read).Trim(), [ref]$ticks)) { return [double]::MaxValue }
    $seconds = ([DateTime]::UtcNow.Ticks - $ticks) / [double][TimeSpan]::TicksPerSecond
    if ($seconds -lt 0) { return [double]::MaxValue }
    return $seconds
}

function Set-Claim($claim) {
    $bytes = [System.Text.Encoding]::ASCII.GetBytes("$([DateTime]::UtcNow.Ticks)")
    $claim.SetLength(0)
    $claim.Write($bytes, 0, $bytes.Length)
    $claim.Flush()
}

try { $startsGradle = (Read-Line $command (Resolve-BashPath "$($hook.cwd)" $repoRoot) 0).Starts } catch { exit 0 }
if ($script:overlap) {
    Deny "this command starts a Gradle run while another one it started is still going. $whyNot Put the tasks in one Gradle command, or run them one after the other with ``&&`` or ``;``."
}
if (-not $startsGradle) { exit 0 }

try {
    $found = if ($script:clearsFirst) { @() } else { Find-RunningGradle }
    if ($found.Count -gt 0) { Deny-Running $found }
    $claim = Open-Claim
    if (-not $claim) { exit 0 }
    $age = Get-ClaimAge $claim
    while (-not $script:clearsFirst) {
        $found = Find-RunningGradle
        if ($found.Count -gt 0) { Deny-Running $found }
        if ($age -ge $freshSeconds) { break }
        Start-Sleep -Milliseconds 500
        $claim.Position = 0
        $age = Get-ClaimAge $claim
    }
    $claim.Position = 0
    Set-Claim $claim
    $claim.Dispose()
} catch { exit 0 }
exit 0
