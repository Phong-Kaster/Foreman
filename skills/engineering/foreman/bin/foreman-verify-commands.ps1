param(
    [string]$RepoRoot = (Get-Location).Path,
    [string]$SettingsPath = "",
    [string]$Out = ".harness/run/evidence/verify-commands.json",
    [string]$LogDir = ".harness/run/evidence/commands",
    [string]$Prior = "",
    [string]$LedgerRef = ""
)

$ErrorActionPreference = "Stop"
Set-Location $RepoRoot
$listPath = ".harness/knowledge/verify-commands.json"
$code = @("--", ".", ":(exclude).harness", ":(exclude).claude", ":(exclude).agents", ":(exclude).gitignore", ":(exclude)skills-lock.json")

function Invoke-Git([string[]]$GitArgs) {
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { $out = & git @GitArgs 2>$null } catch { $out = $null }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    return @{ Out = @($out); Code = $code }
}

function Read-GitBlob([string]$spec) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "git"
    $psi.Arguments = "show `"$spec`""
    $psi.WorkingDirectory = (Get-Location).Path
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $proc = [System.Diagnostics.Process]::Start($psi)
    $text = $proc.StandardOutput.ReadToEnd()
    [void]$proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0) { return $null }
    return $text
}

function Read-Json([string]$text) {
    if (-not $text) { return $null }
    try { return ($text | ConvertFrom-Json) } catch { return $null }
}

function Convert-RuleToRegex([string]$body) {
    $b = $body.Trim()
    if ($b.EndsWith(":*")) { $b = $b.Substring(0, $b.Length - 2) + "*" }
    return "^" + ([Regex]::Escape($b) -replace '\\\*', '.*') + "$"
}

function Test-RuleMatches([string]$rule, [string]$command) {
    $r = $rule.Trim()
    if ($r -eq "Bash" -or $r -eq "Bash(*)") { return $true }
    if ($r -notmatch '^Bash\((.*)\)$') { return $false }
    return ($command -match (Convert-RuleToRegex $Matches[1]))
}

function Test-Allowed([string]$command, $settings) {
    if ($command -match '[`<>;\r\n]|\$\(|\|\||(?<!&)&(?!&)') { return @{ Ok = $false; Why = "only commands joined by && or | are run: no ;, ||, redirection, substitution, background job or second line" } }
    if (-not $settings) { return @{ Ok = $true } }
    $parts = @([Regex]::Split($command, '\s*(?:&&|\|)\s*') | Where-Object { $_.Trim() })
    foreach ($p in $parts) {
        $p = $p.Trim()
        foreach ($d in @($settings.permissions.deny)) { if (Test-RuleMatches "$d" $p) { return @{ Ok = $false; Why = "denied by $d" } } }
        $hit = $false
        foreach ($a in @($settings.permissions.allow)) { if (Test-RuleMatches "$a" $p) { $hit = $true; break } }
        if (-not $hit) { return @{ Ok = $false; Why = "no permission rule allows ``$p``" } }
    }
    $guard = Join-Path $PSScriptRoot "foreman-android-guard.ps1"
    if (Test-Path $guard) {
        $hook = @{ tool_name = "Bash"; tool_input = @{ command = $command } } | ConvertTo-Json -Compress
        $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
        $said = ($hook | & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $guard 2>&1 | Out-String).Trim()
        $guardExit = $LASTEXITCODE
        $ErrorActionPreference = $old
        if ($guardExit -ne 0) { return @{ Ok = $false; Why = "the device guard refuses it: $said" } }
    }
    return @{ Ok = $true }
}

function Find-Bash {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if ($git) {
        $dir = Split-Path $git.Source
        foreach ($rel in @("..\bin\bash.exe", "..\usr\bin\bash.exe", "bash.exe", "..\..\bin\bash.exe")) {
            $p = Join-Path $dir $rel
            if (Test-Path $p) { return (Resolve-Path $p).Path }
        }
    }
    foreach ($p in @("C:\Program Files\Git\bin\bash.exe", "C:\Program Files (x86)\Git\bin\bash.exe")) { if (Test-Path $p) { return $p } }
    return $null
}

function Convert-GlobToRegex([string]$glob) {
    $g = [Regex]::Escape($glob.Replace('\', '/'))
    $g = $g -replace '\\\*\\\*/', '(?:.*/)?' -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*' -replace '\\\?', '[^/]'
    return "^$g$"
}

function Get-TestCount([string]$glob) {
    $rx = Convert-GlobToRegex $glob
    $root = ($glob -split '[*?]')[0]
    $root = if ($root.Contains("/")) { $root.Substring(0, $root.LastIndexOf("/")) } else { "." }
    if (-not (Test-Path $root)) { return 0 }
    $count = 0
    foreach ($f in @(Get-ChildItem $root -Recurse -File -ErrorAction SilentlyContinue)) {
        $rel = ($f.FullName.Substring((Get-Location).Path.Length).TrimStart('\', '/')) -replace '\\', '/'
        if ($rel -notmatch $rx) { continue }
        $count += ([Regex]::Matches([System.IO.File]::ReadAllText($f.FullName), '<testcase\b')).Count
    }
    return $count
}

function Get-CasesPath([string]$name) {
    return (($Out -replace '\.json$', '') + "-tests/" + ($name -replace '[^A-Za-z0-9._-]', '_') + ".txt")
}

function Save-TestCases([string]$glob, [string]$path) {
    $rx = Convert-GlobToRegex $glob
    $root = ($glob -split '[*?]')[0]
    $root = if ($root.Contains("/")) { $root.Substring(0, $root.LastIndexOf("/")) } else { "." }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-ChildItem $root -Recurse -File -ErrorAction SilentlyContinue)) {
        $rel = ($f.FullName.Substring((Get-Location).Path.Length).TrimStart('\', '/')) -replace '\\', '/'
        if ($rel -notmatch $rx) { continue }
        $reader = $null
        try {
            $reader = [System.Xml.XmlReader]::Create($f.FullName)
            $case = ""; $status = ""
            while ($reader.Read()) {
                if ($reader.NodeType -eq "Element") {
                    if ($reader.LocalName -eq "testcase") {
                        $case = ("$($reader.GetAttribute('classname')).$($reader.GetAttribute('name'))" -replace '\s+', ' ').Trim('.')
                        $status = "passed"
                        if ($reader.IsEmptyElement) { $lines.Add("$status`t$case"); $case = "" }
                    }
                    elseif ($case -and $reader.LocalName -eq "skipped") { $status = "skipped" }
                    elseif ($case -and @("failure", "error") -contains $reader.LocalName) { $status = "failed" }
                }
                elseif ($reader.NodeType -eq "EndElement" -and $reader.LocalName -eq "testcase" -and $case) { $lines.Add("$status`t$case"); $case = "" }
            }
        } catch { } finally { if ($reader) { $reader.Close() } }
    }
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    [System.IO.File]::WriteAllLines((Join-Path (Resolve-Path (Split-Path $path)).Path (Split-Path $path -Leaf)), $lines, (New-Object System.Text.UTF8Encoding($false)))
}

function Test-StillValid($prior, [string]$head) {
    if (-not $prior -or "$($prior.status)" -ne "PASS" -or $prior.dirty) { return $false }
    if ($null -ne $prior.tests -and -not (Test-Path (Get-CasesPath "$($prior.name)"))) { return $false }
    $at = "$($prior.sha)"
    if (-not $at) { return $false }
    if ($at -eq $head) { return $true }
    if ((Invoke-Git @("merge-base", "--is-ancestor", $at, "HEAD")).Code -ne 0) { return $false }
    $changed = @((Invoke-Git (@("diff", "--name-only", $at, "HEAD") + $code)).Out | Where-Object { $_ })
    return ($changed.Count -eq 0)
}

function Stop-Tree([int]$id) {
    try { & taskkill /PID $id /T /F 2>$null | Out-Null } catch { }
    $stop = Join-Path $PSScriptRoot "foreman-stop-gradle.ps1"
    if (Test-Path $stop) {
        try {
            $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $stop 2>&1 | Out-Null
            $ErrorActionPreference = $old
        } catch { }
    }
}

function Invoke-Listed($c, [string]$bash) {
    $name = "$($c.name)"
    $safe = ($name -replace '[^A-Za-z0-9._-]', '_')
    $log = Join-Path $LogDir "$safe.log"
    $sh = Join-Path $env:TEMP ("foreman-verify-" + [Guid]::NewGuid().ToString("N") + ".sh")
    $repo = (Get-Location).Path -replace '\\', '/'
    $logUnix = ((Resolve-Path $LogDir).Path -replace '\\', '/') + "/$safe.log"
    $body = "set -o pipefail`ncd '$repo' || exit 97`n" + "( $($c.command) ) < /dev/null > '$logUnix' 2>&1`n"
    [System.IO.File]::WriteAllText($sh, $body, (New-Object System.Text.UTF8Encoding($false)))
    $minutes = 30.0
    if ($c.timeout_minutes) { $minutes = [double]$c.timeout_minutes }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $bash
    $psi.Arguments = "`"" + ($sh -replace '\\', '/') + "`""
    $psi.WorkingDirectory = (Get-Location).Path
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $start = Get-Date
    $proc = [System.Diagnostics.Process]::Start($psi)
    $done = $proc.WaitForExit([int]($minutes * 60000))
    $seconds = [Math]::Round(((Get-Date) - $start).TotalSeconds)
    Remove-Item $sh -ErrorAction SilentlyContinue
    $r = [ordered]@{ name = $name; command = "$($c.command)"; status = ""; exit = $null; seconds = $seconds; tests = $null; reason = ""; log = ($log -replace '\\', '/') }
    if (-not $done) {
        Stop-Tree $proc.Id
        $r.status = "UNKNOWN"; $r.reason = "did not finish within $minutes minutes; stopped"
        return $r
    }
    $r.exit = $proc.ExitCode
    if ($proc.ExitCode -ne 0) { $r.status = "FAIL"; $r.reason = "exit $($proc.ExitCode)"; return $r }
    if ($c.test_results) {
        $r.tests = Get-TestCount "$($c.test_results)"
        if ($r.tests -eq 0) { $r.status = "FAIL"; $r.reason = "exit 0 but ran zero tests ($($c.test_results) holds no testcase)"; return $r }
        Save-TestCases "$($c.test_results)" (Get-CasesPath $name)
    }
    $r.status = "PASS"
    return $r
}

$list = Read-Json $(if (Test-Path $listPath) { Get-Content $listPath -Raw -Encoding UTF8 } else { "" })
$commands = @()
if ($list) { $commands = @($list.commands | Where-Object { $_.name -and $_.command }) }
if ($commands.Count -eq 0) { Write-Output "verification commands: none listed in $listPath"; exit 0 }

if ($LedgerRef) {
    $ledger = Read-Json (Read-GitBlob "$($LedgerRef):.harness/run/verification.json")
    $named = @($ledger.criteria | ForEach-Object { $_.command } | Where-Object { $_ } | Select-Object -Unique)
    $commands = @($commands | Where-Object { $named -contains "$($_.name)" })
}
$priorResults = @{}
$priorDoc = Read-Json $(if ($Prior -and (Test-Path $Prior)) { Get-Content $Prior -Raw -Encoding UTF8 } else { "" })
foreach ($p in @($priorDoc.results)) { if ($p.name) { $priorResults["$($p.name)"] = $p } }

$settings = $null
if ($SettingsPath -and (Test-Path $SettingsPath)) { $settings = Read-Json (Get-Content $SettingsPath -Raw -Encoding UTF8) }
$head = (Invoke-Git @("rev-parse", "HEAD")).Out[0]
$dirty = @((Invoke-Git (@("status", "--porcelain") + $code)).Out | Where-Object { $_ }).Count -gt 0
$bash = Find-Bash
$outDir = Split-Path $Out
if (-not $outDir) { $outDir = "." }
New-Item -ItemType Directory -Force $LogDir | Out-Null

$results = New-Object System.Collections.ArrayList
foreach ($c in $commands) {
    $p = $priorResults["$($c.name)"]
    if ($p -and "$($p.command)" -eq "$($c.command)" -and (Test-StillValid $p $head)) {
        $kept = [ordered]@{}
        foreach ($prop in $p.PSObject.Properties) { $kept[$prop.Name] = $prop.Value }
        $kept.reused = $true
        [void]$results.Add($kept)
        continue
    }
    $allowed = Test-Allowed "$($c.command)" $settings
    if (-not $allowed.Ok) {
        [void]$results.Add([ordered]@{ name = "$($c.name)"; command = "$($c.command)"; status = "REFUSED"; reason = $allowed.Why; sha = $head; dirty = $dirty; reused = $false })
        continue
    }
    if (-not $bash) {
        [void]$results.Add([ordered]@{ name = "$($c.name)"; command = "$($c.command)"; status = "UNKNOWN"; reason = "Git Bash not found"; sha = $head; dirty = $dirty; reused = $false })
        continue
    }
    $r = Invoke-Listed $c $bash
    $r.sha = $head; $r.dirty = $dirty; $r.reused = $false
    [void]$results.Add($r)
}

$doc = [ordered]@{ head = $head; at = (Get-Date).ToString("s"); results = @($results) }
New-Item -ItemType Directory -Force $outDir | Out-Null
$doc | ConvertTo-Json -Depth 5 | Out-File -FilePath $Out -Encoding utf8

$ran = @($results | Where-Object { -not $_.reused }).Count
$reused = @($results | Where-Object { $_.reused }).Count
$bad = @($results | Where-Object { $_.status -ne "PASS" } | ForEach-Object { "$($_.name) $($_.status): $($_.reason)" })
$line = "verification commands: $ran run, $reused reused, $(@($results | Where-Object { $_.status -eq 'PASS' }).Count) PASS"
if ($bad.Count -gt 0) { $line += "; " + ($bad -join "; ") }
Write-Output $line
exit 0
