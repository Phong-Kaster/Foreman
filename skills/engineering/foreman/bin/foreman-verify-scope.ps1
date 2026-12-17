param(
    [string]$RepoRoot = (Get-Location).Path,
    [switch]$Final,
    [string]$LedgerRef = "",
    [string]$ForceFull = "",
    [string]$Units = "",
    [string]$CommandResults = ""
)

$ErrorActionPreference = "Stop"
Set-Location $RepoRoot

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

function Get-TextHash([string]$text) {
    $norm = ($text -replace "`r`n", "`n").Trim()
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($norm)
    return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") }) -join "").Substring(0, 16)
}

function Read-RepoText([string]$path) {
    if ($LedgerRef) {
        return (Read-GitBlob "$($LedgerRef):$path")
    }
    if (-not (Test-Path $path)) { return $null }
    return (Get-Content $path -Raw -Encoding UTF8)
}

function Get-AbandonedTasks {
    $dir = ".harness/run/TASKS"
    if ($LedgerRef) { $paths = @((Invoke-Git @("ls-tree", "--name-only", $LedgerRef, "$dir/")).Out) }
    else { $paths = @(Get-ChildItem $dir -Filter "T-*.md" -File -ErrorAction SilentlyContinue | ForEach-Object { "$dir/$($_.Name)" }) }
    foreach ($path in $paths) {
        if ("$path" -notmatch '/(T-\d+[a-z]?)\b[^/]*\.md$') { continue }
        $id = $Matches[1]
        $text = [Regex]::Replace("$(Read-RepoText $path)", '(?s)<!--.*?-->', '')
        if ($text -match '(?im)^[ \t*-]*Status:?\**:?[ \t`*]*(abandoned|unreachable)\b') { "task $id is $($Matches[1].ToLowerInvariant())" }
    }
}

function Convert-GlobToRegex([string]$glob) {
    $g = [Regex]::Escape(($glob -replace '\\', '/'))
    $g = $g -replace '\\\*\\\*/', '(?:.*/)?' -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*' -replace '\\\?', '[^/]'
    return "^$g$"
}

function Test-Glob([string]$path, $globs) {
    foreach ($g in @($globs)) { if ($g -and ($path -match (Convert-GlobToRegex $g))) { return $true } }
    return $false
}

$head = (Invoke-Git @("rev-parse", "HEAD")).Out[0]
$specText = ""
foreach ($f in @(".harness/loop/ENGINE.md", ".harness/loop/POLICIES.md")) { if (Test-Path $f) { $specText += (Get-Content $f -Raw -Encoding UTF8) } }
$specHash = Get-TextHash $specText

$dodText = Read-RepoText ".harness/run/DoD.md"
$dod = [ordered]@{}
if ($dodText) {
    $current = $null
    foreach ($line in ($dodText -split "`n")) {
        if ($line -match '^\s*(\d+|R\d+)\.\s*\[([a-z-]+)\]') {
            $current = $Matches[1]; $dod[$current] = @{ Class = $Matches[2]; Text = $line }
        } elseif ($line -match '^\s*#' -or $line -match '^\s*<!--') {
            $current = $null
        } elseif ($current) {
            $dod[$current].Text += "`n" + $line
        }
    }
}

$ledgerText = Read-RepoText ".harness/run/verification.json"
$ledger = $null
if ($ledgerText) { try { $ledger = $ledgerText | ConvertFrom-Json } catch { $ledger = $null } }

$profile = $null
foreach ($p in @(Get-ChildItem ".harness/loop/packs" -Recurse -Filter "verify-profile.json" -ErrorAction SilentlyContinue)) {
    $candidate = Get-Content $p.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($d in @($candidate.detect)) { if (Test-Path $d) { $profile = $candidate; break } }
    if ($profile) { break }
}

$full = New-Object System.Collections.ArrayList
$uncertain = $false
$scope = [ordered]@{}
$expanded = $false
$signoffs = New-Object System.Collections.ArrayList
$carried = New-Object System.Collections.ArrayList
$notes = New-Object System.Collections.ArrayList
$claimRows = New-Object System.Collections.ArrayList
$lint = New-Object System.Collections.ArrayList

function Add-Scope([string]$id, [string]$why) { if (-not $scope.Contains($id)) { $scope[$id] = $why } }

$diffCache = @{}
function Get-Changes([string]$at) {
    if (-not $diffCache.ContainsKey($at)) {
        $changes = New-Object System.Collections.ArrayList
        foreach ($l in (Invoke-Git @("diff", "--name-status", "-M", $at, "HEAD")).Out) {
            if (-not $l) { continue }
            $parts = $l -split "`t"
            $kind = $parts[0].Substring(0, 1)
            if ($kind -eq "R" -or $kind -eq "C") { [void]$changes.Add(@{ Kind = $kind; Path = $parts[2]; Old = $parts[1] }) }
            else { [void]$changes.Add(@{ Kind = $kind; Path = $parts[1]; Old = $parts[1] }) }
        }
        $diffCache[$at] = $changes
    }
    return $diffCache[$at]
}

function Get-DocUnits([string]$spec) {
    $path = $spec; $heading = ""
    if ($spec.Contains("#")) { $path = $spec.Substring(0, $spec.IndexOf("#")); $heading = $spec.Substring($spec.IndexOf("#") + 1).Trim() }
    if (-not (Test-Path $path)) { return $null }
    $lines = @((Get-Content $path -Raw -Encoding UTF8) -replace "`r`n", "`n" -split "`n")
    $from = 0; $to = $lines.Count - 1
    if ($heading) {
        $from = -1; $level = 0
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^(#+)\s+(.*?)\s*#*\s*$' -and $Matches[2] -eq $heading) { $from = $i + 1; $level = $Matches[1].Length; break }
        }
        if ($from -lt 0) { return $null }
        for ($i = $from; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^(#+)\s' -and $Matches[1].Length -le $level) { $to = $i - 1; break }
        }
    }
    $unitList = New-Object System.Collections.ArrayList
    $buf = New-Object System.Collections.ArrayList; $start = 0; $fence = $false
    $block = New-Object System.Collections.ArrayList; $blockStart = 0
    $flush = {
        if ($buf.Count -gt 0) {
            $t = (($buf -join " ") -replace '\s+', ' ').Trim()
            if ($t) { [void]$unitList.Add(@{ Hash = (Get-TextHash $t); Text = $t; Line = $start }) }
            $buf.Clear()
        }
    }
    for ($i = $from; $i -le $to; $i++) {
        $l = $lines[$i]
        if ($l -match '^\s*(```|~~~)') {
            & $flush
            if ($fence) {
                $t = (($block | ForEach-Object { $_.TrimEnd() }) -join "`n").Trim()
                if ($t) { [void]$unitList.Add(@{ Hash = (Get-TextHash $t); Text = $t; Line = $blockStart }) }
                $block.Clear()
            } else { $blockStart = $i + 2 }
            $fence = -not $fence; continue
        }
        if ($fence) { [void]$block.Add($l); continue }
        if ($l -match '^\s*$' -or $l -match '^#+\s' -or $l -match '^\s*\|[\s:|-]+\|?\s*$') { & $flush; continue }
        $startsNew = ($l -match '^\s*([-*+]|\d+\.)\s') -or ($l -match '^\s*\|')
        if ($startsNew) { & $flush }
        if ($buf.Count -eq 0) { $start = $i + 1 }
        [void]$buf.Add($l)
        if ($l -match '^\s*\|') { & $flush }
    }
    & $flush
    return @($unitList)
}

$trackedFiles = $null
function Get-UnresolvedRefs([string]$text, $ignore) {
    if ($null -eq $script:trackedFiles) { $script:trackedFiles = @((Invoke-Git @("ls-files")).Out | Where-Object { $_ }) }
    $bad = @()
    foreach ($m in [Regex]::Matches($text, '`([^`]+)`')) {
        $tok = ($m.Groups[1].Value.Trim() -replace ':\d+(-\d+)?$', '')
        if ($tok -notmatch '^[\w./\-*]+\.(kt|kts|java|md|xml|json|toml|ps1|yml|yaml|gradle|properties)$') { continue }
        if (@($ignore) -contains $tok) { continue }
        $ok = $false
        if ($tok.Contains("*")) {
            $rx = Convert-GlobToRegex ("**/" + $tok)
            foreach ($f in $script:trackedFiles) { if ($f -match $rx -or $f -match (Convert-GlobToRegex $tok)) { $ok = $true; break } }
        } else {
            foreach ($f in $script:trackedFiles) { if ($f -eq $tok -or $f.EndsWith("/" + $tok)) { $ok = $true; break } }
        }
        if (-not $ok) { $bad += $tok }
    }
    return @($bad | Select-Object -Unique)
}

if ($Units) {
    $u = Get-DocUnits $Units
    if ($null -eq $u) { Write-Output "no such document or section: $Units"; exit 4 }
    $u | ForEach-Object { [ordered]@{ line = $_.Line; unit = $_.Hash; text = $_.Text } } | ConvertTo-Json -Compress
    exit 0
}

if ($ForceFull) { [void]$full.Add("forced: $ForceFull") }
if (-not $profile) { [void]$full.Add("no verification profile for this stack"); $uncertain = $true }
$results = @{}; $pending = @()
$resultsText = if ($CommandResults) { if (Test-Path $CommandResults) { Get-Content $CommandResults -Raw -Encoding UTF8 } else { "" } } else { Read-RepoText ".harness/run/evidence/verify-commands.json" }
if ($resultsText) { try { foreach ($c in @(($resultsText | ConvertFrom-Json).results)) { if ($c.name) { $results["$($c.name)"] = $c } } } catch { } }

$noImpact = @(".harness/**", ".claude/**", ".agents/**", ".gitignore", "skills-lock.json")
function Get-CommandProblem([string]$name) {
    if (-not $results.ContainsKey($name)) {
        if ($CommandResults) { return "the Runtime did not run it; .harness/knowledge/verify-commands.json has no command of that name" }
        $script:pending += $name
        return ""
    }
    $c = $results[$name]
    if ("$($c.status)" -ne "PASS") { return "$($c.status), $($c.reason)" }
    if ($c.dirty) { return "it passed on uncommitted changes" }
    $at = "$($c.sha)"
    if (-not $at -or (Invoke-Git @("merge-base", "--is-ancestor", $at, "HEAD")).Code -ne 0) { return "it passed at $at, which is not an ancestor of HEAD" }
    if (@(Get-Changes $at | Where-Object { -not (Test-Glob $_.Path $noImpact) -or -not (Test-Glob $_.Old $noImpact) }).Count -gt 0) { return "it passed at $at, and files changed since" }
    return ""
}

if (-not $ledger) { [void]$full.Add("no ledger: no trustworthy baseline") }
if ($dod.Count -eq 0) { [void]$full.Add("DoD.md has no criteria the scope can read"); $uncertain = $true }

$rows = @{}
if ($ledger) {
    foreach ($r in @($ledger.criteria)) { $rows["$($r.id)"] = $r }
    if ("$($ledger.spec_hash)" -ne $specHash) { [void]$full.Add("verification method changed: ENGINE.md/POLICIES.md hash $($ledger.spec_hash) -> $specHash") }
}

if (-not $LedgerRef) {
    $dirty = @((Invoke-Git @("status", "--porcelain")).Out | Where-Object { $_ } | ForEach-Object { $_.Substring(3).Trim('"') -replace '^.* -> ', '' })
    $dirty = @($dirty | Where-Object { -not (Test-Glob $_ $profile.no_impact) })
    if ($dirty.Count -gt 0) { [void]$full.Add("uncommitted changes outside .harness/: $($dirty -join ', ')"); $uncertain = $true }
}

if ($ledger -and $profile) {
    foreach ($id in $dod.Keys) {
        if (-not $rows.ContainsKey($id)) { Add-Scope $id "new criterion"; continue }
        $r = $rows[$id]
        if ("$($r.proof_hash)" -ne (Get-TextHash $dod[$id].Text)) { Add-Scope $id "criterion text or Proof changed" }
        if (@("PASS", "SIGNED") -notcontains "$($r.status)") { Add-Scope $id "status $($r.status)" }
        foreach ($name in @($r.command | Where-Object { $_ })) {
            $problem = Get-CommandProblem $name
            if ($problem) { Add-Scope $id "command ${name}: $problem" }
        }
    }
    foreach ($id in $rows.Keys) { if (-not $dod.Contains($id)) { [void]$notes.Add("criterion $id is in the ledger but no longer in the DoD: archived, not proved") } }

    $allChanged = @{}
    foreach ($id in @($dod.Keys)) {
        if (-not $rows.ContainsKey($id)) { continue }
        $r = $rows[$id]
        $at = "$($r.proved_at)"
        if (-not $at -or (Invoke-Git @("merge-base", "--is-ancestor", $at, "HEAD")).Code -ne 0) {
            Add-Scope $id "evidence revision $at is not an ancestor of HEAD"; continue
        }
        foreach ($c in (Get-Changes $at)) { $allChanged[$c.Path] = $c }
    }

    $rowsByFile = @{}; $rowsByTag = @{}; $rowsByTest = @{}
    foreach ($id in $rows.Keys) {
        $r = $rows[$id]
        foreach ($f in @($r.deps.files)) { if ($f) { if (-not $rowsByFile.ContainsKey($f)) { $rowsByFile[$f] = @() }; $rowsByFile[$f] += $id } }
        foreach ($t in @($r.deps.tags)) { if ($t) { if (-not $rowsByTag.ContainsKey($t)) { $rowsByTag[$t] = @() }; $rowsByTag[$t] += $id } }
        foreach ($t in @($r.deps.tests)) { if ($t) { if (-not $rowsByTest.ContainsKey($t)) { $rowsByTest[$t] = @() }; $rowsByTest[$t] += $id } }
    }
    $docFiles = @{}
    foreach ($id in $rows.Keys) { foreach ($d in @($rows[$id].deps.docs)) { if ($d) { $docFiles[($d -split '#')[0]] = $true } } }
    $hitByFile = @{}
    foreach ($path in $allChanged.Keys) {
        $c = $allChanged[$path]
        if (Test-Glob $path $profile.no_impact) { continue }
        $hits = @()
        foreach ($p in @($path, $c.Old)) { if ($rowsByFile.ContainsKey($p)) { $hits += $rowsByFile[$p] } }

        foreach ($tagName in $profile.global_tags.PSObject.Properties.Name) {
            if (Test-Glob $path $profile.global_tags.$tagName) {
                if (@($profile.full_on_tags) -contains $tagName) { [void]$full.Add("$path changed: tag '$tagName' re-proves everything") }
                elseif ($rowsByTag.ContainsKey($tagName)) { $hits += $rowsByTag[$tagName]; $expanded = $true }
                else { [void]$full.Add("$path carries tag '$tagName' and no criterion maps it: the dependency map is incomplete"); $uncertain = $true }
            }
        }

        $ext = [System.IO.Path]::GetExtension($path)
        if (@($profile.reference_extensions) -contains $ext) {
            foreach ($sym in @([System.IO.Path]::GetFileNameWithoutExtension($path), [System.IO.Path]::GetFileNameWithoutExtension($c.Old)) | Select-Object -Unique) {
                foreach ($ref in (Invoke-Git @("grep", "-l", "-w", $sym, "HEAD", "--")).Out) {
                    if (-not $ref) { continue }
                    $refPath = $ref -replace '^HEAD:', ''
                    if ($rowsByFile.ContainsKey($refPath)) { $hits += $rowsByFile[$refPath] }
                }
            }
        }

        if (Test-Glob $path $profile.test_paths) {
            $cls = [System.IO.Path]::GetFileNameWithoutExtension($path)
            if ($rowsByTest.ContainsKey($cls)) { $hits += $rowsByTest[$cls] }
            if ($hits.Count -eq 0) { [void]$notes.Add("$path is a test no criterion cites: the command set runs it"); continue }
        }

        if ($hits.Count -eq 0 -and $docFiles.ContainsKey($path)) { continue }
        if ($hits.Count -eq 0) { [void]$full.Add("$path changed and maps to no criterion: impact unknown"); $uncertain = $true; continue }
        $hitByFile[$path] = @($hits | Select-Object -Unique)
    }

    foreach ($path in $hitByFile.Keys) {
        foreach ($id in $hitByFile[$path]) {
            if (-not $dod.Contains($id)) { continue }
            $at = "$($rows[$id].proved_at)"
            if ($diffCache.ContainsKey($at) -and (@($diffCache[$at] | Where-Object { $_.Path -eq $path }).Count -gt 0)) { Add-Scope $id "$path changed since $($at.Substring(0, [Math]::Min(7, $at.Length)))" }
        }
    }

    foreach ($id in @($dod.Keys)) {
        if (-not $rows.ContainsKey($id)) { continue }
        foreach ($spec in @($rows[$id].deps.docs)) {
            if (-not $spec) { continue }
            $docUnits = Get-DocUnits $spec
            if ($null -eq $docUnits) {
                Add-Scope $id "$spec is missing, or has no such section"
                [void]$claimRows.Add(@{ id = $id; doc = $spec; total = 0; carried = 0; reread = @(); missing = $true })
                continue
            }
            $reread = New-Object System.Collections.ArrayList; $carriedUnits = 0
            foreach ($u in $docUnits) {
                $claim = $null
                foreach ($c in @($ledger.claims)) { if (("$($c.doc)" -split '#')[0] -eq ($spec -split '#')[0] -and "$($c.unit)" -eq $u.Hash) { $claim = $c; break } }
                $why = ""
                if (-not $claim) { $why = "new or changed sentence" }
                elseif ("$($claim.status)" -ne "PASS") { $why = "claim status $($claim.status)" }
                elseif (@(@($claim.cites) | Where-Object { $_ }).Count -eq 0) { $why = "claim cites no code, so nothing says when it goes stale" }
                else {
                    $cat = "$($claim.proved_at)"
                    if (-not $cat -or (Invoke-Git @("merge-base", "--is-ancestor", $cat, "HEAD")).Code -ne 0) { $why = "claim proved at $cat, not an ancestor of HEAD" }
                    else {
                        foreach ($ch in (Get-Changes $cat)) {
                            foreach ($cited in @($claim.cites)) { if ($cited -and ($cited -eq $ch.Path -or $cited -eq $ch.Old)) { $why = "cited $cited changed since $($cat.Substring(0, [Math]::Min(7, $cat.Length)))"; break } }
                            if ($why) { break }
                        }
                    }
                }
                $bad = @(Get-UnresolvedRefs $u.Text $ledger.ignore_refs)
                if ($bad.Count -gt 0) { $why = "reference does not resolve: $($bad -join ', ')"; [void]$lint.Add(@{ id = $id; doc = $spec; line = $u.Line; refs = $bad }) }
                if ($why) { [void]$reread.Add(@{ line = $u.Line; unit = $u.Hash; text = $u.Text; why = $why }) } else { $carriedUnits++ }
            }
            if ($reread.Count -gt 0) { Add-Scope $id "$($reread.Count) of $($docUnits.Count) sentences of $spec to read again" }
            [void]$claimRows.Add(@{ id = $id; doc = $spec; total = $docUnits.Count; carried = $carriedUnits; reread = @($reread); missing = $false })
        }
    }

    $components = @{}
    foreach ($id in @($scope.Keys)) { if ($rows.ContainsKey($id)) { foreach ($k in @($rows[$id].deps.components)) { if ($k) { $components[$k] = $true } } } }
    foreach ($id in $rows.Keys) {
        if ($scope.Contains($id) -or -not $dod.Contains($id)) { continue }
        foreach ($k in @($rows[$id].deps.components)) { if ($k -and $components.ContainsKey($k)) { Add-Scope $id "shares component '$k' with a criterion in scope"; $expanded = $true; break } }
    }

    foreach ($id in $rows.Keys) {
        $r = $rows[$id]
        if ("$($r.status)" -ne "SIGNED") { continue }
        if ($scope.Contains($id)) { [void]$signoffs.Add(@{ id = $id; reason = $scope[$id] }) }
        elseif ($uncertain) { [void]$signoffs.Add(@{ id = $id; reason = "impact of the latest changes is unknown" }) }
    }
}

$mode = if ($full.Count -gt 0) { "FULL" } elseif ($expanded) { "EXPANDED" } else { "INCREMENTAL" }
if ($mode -eq "FULL") { foreach ($id in $dod.Keys) { Add-Scope $id "FULL" } }
if ($mode -eq "FULL") {
    foreach ($cr in $claimRows) {
        if ($cr.missing) { continue }
        $have = @($cr.reread | ForEach-Object { $_.unit })
        foreach ($u in @(Get-DocUnits $cr.doc)) { if ($have -notcontains $u.Hash) { $cr.reread = @($cr.reread) + @(@{ line = $u.Line; unit = $u.Hash; text = $u.Text; why = "FULL" }) } }
        $cr.carried = 0
    }
}
foreach ($id in $dod.Keys) {
    if (-not $scope.Contains($id) -and $rows.ContainsKey($id)) { [void]$carried.Add(@{ id = $id; status = "$($rows[$id].status)"; proved_at = "$($rows[$id].proved_at)" }) }
}
$commandProofs = @($rows.Keys | Where-Object { $dod.Contains($_) -and "$($rows[$_].proof_kind)" -eq "command" -and -not $rows[$_].command })

$residual = @(
    "Dependencies are file-level plus one grep hop and declared components; impact through reflection, runtime configuration or generated code is not seen.",
    "The Runtime's commands run on every change; a behaviour no test or Proof command covers is only re-checked when its criterion is in scope."
)

if ($Final) {
    $blockers = New-Object System.Collections.ArrayList
    if ($full.Count -gt 0) { foreach ($f in $full) { [void]$blockers.Add($f) } }
    foreach ($id in $scope.Keys) { [void]$blockers.Add("criterion ${id}: $($scope[$id])") }
    if ($ledger) {
        foreach ($f in @($ledger.findings)) {
            if (@("False", "Unusable") -contains "$($f.kind)" -and "$($f.state)" -ne "fixed") { [void]$blockers.Add("finding $($f.id) ($($f.kind)) is not fixed") }
        }
    }
    foreach ($id in $dod.Keys) {
        if ($dod[$id].Class -like "*human*" -and $rows.ContainsKey($id) -and "$($rows[$id].status)" -ne "SIGNED") { [void]$blockers.Add("criterion $id needs a person's signature") }
    }
    foreach ($cr in $claimRows) {
        if ($cr.reread.Count -gt 0) { [void]$blockers.Add("criterion $($cr.id): $($cr.reread.Count) sentence(s) of $($cr.doc) not proved at HEAD") }
    }
    foreach ($id in $dod.Keys) {
        if (-not $rows.ContainsKey($id) -or -not $rows[$id].command) { continue }
        foreach ($name in @($rows[$id].command | Where-Object { $_ })) {
            $problem = Get-CommandProblem $name
            if ($problem) { [void]$blockers.Add("criterion ${id}: command ${name}: $problem") }
        }
    }
    foreach ($task in @(Get-AbandonedTasks)) { [void]$blockers.Add($task) }
    foreach ($l in $lint) { [void]$blockers.Add("criterion $($l.id): $($l.doc) line $($l.line) cites $($l.refs -join ', '), which resolves to no file") }
    $blockers = @($blockers | Select-Object -Unique)
    $unseen = @($dod.Keys | Where-Object { $rows.ContainsKey($_) -and "$($rows[$_].proof_kind)" -eq "command" -and -not $rows[$_].command })
    if ($unseen.Count -gt 0) { Write-Output "Proved by the Verifier's own run, no command named: $($unseen -join ', ')" }
    $pending = @($pending | Select-Object -Unique)
    if ($pending.Count -gt 0) { Write-Output "The Runtime runs these before it accepts DONE: $($pending -join ', ')" }
    if ($blockers.Count -eq 0) { Write-Output "PASS-valid at HEAD ${head}: every criterion's evidence holds."; exit 0 }
    Write-Output "Not PASS-valid at HEAD ${head}:"
    $blockers | ForEach-Object { Write-Output " - $_" }
    exit 3
}

if ($LedgerRef) { exit 0 }

$decision = [ordered]@{
    head            = $head
    mode            = $mode
    reasons         = @($full)
    spec_hash       = $specHash
    profile         = if ($profile) { $profile.stack } else { "" }
    prove           = @($scope.Keys | ForEach-Object { [ordered]@{ id = $_; why = $scope[$_] } })
    always_rerun    = @($commandProofs)
    carried         = @($carried)
    resign_required = @($signoffs)
    proof_hashes    = $(foreach ($id in $dod.Keys) { [ordered]@{ id = $id; class = $dod[$id].Class; proof_hash = (Get-TextHash $dod[$id].Text) } })
    claims          = @($claimRows | ForEach-Object { [ordered]@{ id = $_.id; doc = $_.doc; total = $_.total; carried = $_.carried; reread = @($_.reread) } })
    lint            = @($lint)
    notes           = @($notes)
    residual_risk   = $residual
}
$evidence = Join-Path ".harness/run" "evidence"
New-Item -ItemType Directory -Force $evidence | Out-Null
$decision | ConvertTo-Json -Depth 6 | Out-File -FilePath (Join-Path $evidence "verify-scope.json") -Encoding utf8

$md = @("# Verification scope", "", "- **Mode:** $mode", "- **HEAD:** $head")
if ($full.Count -gt 0) { $md += "- **Why FULL:**"; $md += @($full | ForEach-Object { "  - $_" }) }
$md += "- **Prove ($($scope.Count)):** " + (@($scope.Keys | ForEach-Object { "$_ ($($scope[$_]))" }) -join "; ")
if ($commandProofs.Count -gt 0) { $md += "- **Run these proofs yourself, every pass (no listed command):** " + ($commandProofs -join ", ") }
if ($results.Count -gt 0) {
    $md += "- **The Runtime ran, do not run again:**"
    foreach ($name in $results.Keys) { $c = $results[$name]; $md += "  - $name $($c.status) at $($c.sha)" + $(if ($c.reason) { " ($($c.reason))" }) + ", log $($c.log)" }
}
$md += "- **Carried, still valid ($($carried.Count)):** " + (@($carried | ForEach-Object { "$($_.id)@$($_.proved_at.Substring(0, [Math]::Min(7, $_.proved_at.Length)))" }) -join ", ")
foreach ($cr in $claimRows) {
    if ($cr.missing) { $md += "- **Docs criterion $($cr.id), $($cr.doc):** missing; prove it whole."; continue }
    $md += "- **Docs criterion $($cr.id), $($cr.doc):** read $($cr.reread.Count) of $($cr.total) sentences again, carry $($cr.carried)."
    foreach ($u in @($cr.reread | Select-Object -First 40)) { $md += "  - line $($u.line) ($($u.why)): " + $u.text.Substring(0, [Math]::Min(140, $u.text.Length)) }
    if ($cr.reread.Count -gt 40) { $md += "  - ... $($cr.reread.Count - 40) more in verify-scope.json" }
}
if ($signoffs.Count -gt 0) { $md += "- **Sign-offs to ask again:** " + (@($signoffs | ForEach-Object { "$($_.id) ($($_.reason))" }) -join "; ") }
if ($notes.Count -gt 0) { $md += "- **Notes:**"; $md += @($notes | ForEach-Object { "  - $_" }) }
$md += "- **Residual risk:**"; $md += @($residual | ForEach-Object { "  - $_" })
$md += ""
$md += "This scope is a floor. Widen it when the proof shows more is affected; never narrow it."
$md -join "`n" | Out-File -FilePath (Join-Path $evidence "verify-scope.md") -Encoding utf8
$sentRead = 0; $sentTotal = 0
foreach ($cr in $claimRows) { $sentRead += $cr.reread.Count; $sentTotal += $cr.total }
Write-Output "verification scope: $mode, $($scope.Count) to prove, $($carried.Count) carried, $sentRead of $sentTotal doc sentences to read"
exit 0
