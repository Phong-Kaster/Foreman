# foreman-doc-scope.ps1 - which documentation a change can have made untrue (ADR-053).
#
#   powershell -NoProfile -File .harness/loop/bin/foreman-doc-scope.ps1 -Since checkpoint -Out <file>
#   powershell -NoProfile -File .harness/loop/bin/foreman-doc-scope.ps1 -Since run -Docs README.md,docs/features/edit.md -Out <file>
#
# -Since checkpoint  the working tree against HEAD: what one Phase changed (ENGINE.md 6.8, the Reviewer).
# -Since run         the working tree against the parent of the latest loop(bootstrap) commit: what the
#                    whole run changed (ENGINE.md 11, the Verifier's documentation sweep).
# -Since <ref>       any other base, for a replay.
# -Docs              documents to read whole whatever the grep finds - the ones a DoD criterion names.
#
# It writes one Markdown file with four parts:
#   1. the names the change touched: changed source files' base names, the declarations its added and
#      removed lines name, and the Android string values it added or removed;
#   2. the documentation lines the change adds or edits, and the comment lines it adds in source files;
#   3. every line of the documentation that names one of those names, by command, not by a reader's
#      choice: a document nobody thought of is where Run 10's "no pixel is computed" survived three
#      Verifier passes;
#   4. the files to read whole, each with its number of hits.
# Nothing is dropped silently: a part cut at its cap says how many lines it left out.
#
# Documentation is every tracked Markdown file except PRD.md, CLAUDE.md, AGENTS.md (the human's, never
# edited) and .harness/, .agents/, .claude/. Exit 0 with the file written - an empty scope is an answer,
# and the caller then has nothing extra to read. Exit 2: the base could not be resolved.

param(
    [string]$Since = "checkpoint",
    [string]$Docs = "",
    [Parameter(Mandatory = $true)][string]$Out,
    [int]$MaxHitsPerName = 25,
    [int]$MaxLines = 600
)

$ErrorActionPreference = "Stop"
# git writes UTF-8; PowerShell 5.1 decodes native output with the console's code page unless told.
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)

function Invoke-Git([string[]]$gitArgs) {
    $gitArgs = @('-c', 'core.quotepath=off') + $gitArgs
    # PowerShell 5.1 turns native stderr into a terminating error under Stop (ADR-037).
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try { $lines = & git @gitArgs 2>$null } catch { $lines = @() }
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    return [pscustomobject]@{ Lines = @($lines | ForEach-Object { [string]$_ }); Code = $code }
}

$docSpec = @(':(glob)**/*.md', ':(exclude,glob)**/PRD.md', ':(exclude,glob)**/CLAUDE.md',
    ':(exclude,glob)**/AGENTS.md', ':(exclude).harness', ':(exclude).agents', ':(exclude).claude',
    ':(exclude,glob)**/node_modules/**', ':(exclude,glob)**/licenses/**', ':(exclude,glob)**/LICENSE*',
    ':(exclude,glob)**/third_party/**', ':(exclude,glob)**/vendor/**')

# ---------- the base ----------
switch ($Since) {
    "checkpoint" { $base = "HEAD" }
    "run" {
        $boot = Invoke-Git @('log', '-1', '--format=%H', '--grep=^loop(bootstrap)')
        if ($boot.Code -ne 0 -or -not $boot.Lines -or -not $boot.Lines[0]) {
            [Console]::Error.WriteLine("foreman-doc-scope: no loop(bootstrap) commit on this branch; pass -Since <ref>")
            exit 2
        }
        $base = "$($boot.Lines[0])^"
    }
    default { $base = $Since }
}
$resolved = Invoke-Git @('rev-parse', '--verify', '--quiet', "$base^{commit}")
if ($resolved.Code -ne 0 -or -not $resolved.Lines) {
    [Console]::Error.WriteLine("foreman-doc-scope: cannot resolve base '$base'")
    exit 2
}
$baseSha = $resolved.Lines[0].Trim()

# ---------- 1. names ----------
# A name is kept only when it is shaped like code - an inner capital (camelCase, PascalCase with two
# humps), an underscore or a digit - so that a plain English word a declaration happens to share
# ("photo", "render", "Sticker") does not pull every paragraph of the documentation into scope. Measured
# on Kanso Run 10's whole diff: 380 names and 345 doc hits with plain words, most of them prose.
# A string resource value is kept when it has two words or more: documentation quotes UI text.
$names = New-Object 'System.Collections.Generic.HashSet[string]'
function Add-Name([string]$n, [switch]$UiText) {
    if (-not $n) { return }
    $n = $n.Trim()
    if ($n.Length -lt 4) { return }
    if ($UiText) { if ($n.Split(' ').Count -ge 2) { [void]$names.Add($n) }; return }
    if ($n -cmatch '^[A-Za-z_][A-Za-z0-9_]*$' -and ($n -cmatch '[a-z][A-Z]' -or $n -match '_' -or $n -match '\d')) {
        [void]$names.Add($n)
    }
}
# Test sources contribute their file names (documentation names test classes) but not their functions.
function Test-TestPath([string]$p) { return ($p -match '(^|/)(test|tests|androidTest|testFixtures|__tests__)/' -or $p -match '(Test|Tests|_test|\.test|\.spec)\.[A-Za-z]+$') }

$changed = Invoke-Git @('diff', '--name-only', '--no-renames', $baseSha, '--', '.', ':(exclude).harness')
foreach ($f in $changed.Lines) {
    if ($f -match '\.(kt|kts|java|ts|tsx|js|jsx|py|swift|go|rs|cs|dart)$') {
        Add-Name ([System.IO.Path]::GetFileNameWithoutExtension($f))
    }
}

$declaration = '(?:\bfun\s+(?:<[^>]*>\s*)?(?:[A-Za-z_][\w.]*\.)?|\b(?:class|interface|object|typealias|enum\s+class|data\s+class|sealed\s+class|sealed\s+interface|value\s+class|struct|protocol|func|def|function)\s+|\bconst\s+val\s+)([A-Za-z_]\w*)'
$codeDiff = Invoke-Git @('diff', '-U0', '--no-color', '--no-renames', $baseSha, '--', '.', ':(exclude).harness',
    ':(exclude,glob)**/*.md')
$commentLines = New-Object System.Collections.Generic.List[string]
$file = ""; $line = 0
foreach ($l in $codeDiff.Lines) {
    if ($l -match '^\+\+\+ b/(.*)$') { $file = $Matches[1]; continue }
    if ($l -match '^\+\+\+ ') { $file = ""; continue }
    if ($l -match '^@@ -\d+(?:,\d+)? \+(\d+)') { $line = [int]$Matches[1]; continue }
    if ($l.StartsWith('---')) { continue }
    $added = $l.StartsWith('+'); $removed = $l.StartsWith('-')
    if (-not ($added -or $removed)) { continue }
    $body = $l.Substring(1)
    $inTest = Test-TestPath $file
    if (-not $inTest) { foreach ($m in [regex]::Matches($body, $declaration)) { Add-Name $m.Groups[1].Value } }
    if ($body -match '<string\s+name="[^"]+"[^>]*>([^<]{4,})</string>') { Add-Name $Matches[1] -UiText }
    if ($added) {
        $t = $body.TrimStart()
        if ($file -and -not $inTest -and ($t.StartsWith('*') -or $t.StartsWith('/**') -or $t.StartsWith('//')) -and $t.Length -gt 3) {
            $commentLines.Add("${file}:${line}: $($t.Trim())")
        }
        $line++
    }
}

# ---------- 2. documentation the change wrote ----------
$docDiff = Invoke-Git (@('diff', '-U0', '--no-color', '--no-renames', $baseSha, '--') + $docSpec)
$docLines = New-Object System.Collections.Generic.List[string]
$writtenAt = New-Object 'System.Collections.Generic.HashSet[string]'
$file = ""; $line = 0
foreach ($l in $docDiff.Lines) {
    if ($l -match '^\+\+\+ b/(.*)$') { $file = $Matches[1]; continue }
    if ($l -match '^\+\+\+ ') { $file = ""; continue }
    if ($l -match '^@@ -\d+(?:,\d+)? \+(\d+)') { $line = [int]$Matches[1]; continue }
    if ($l.StartsWith('---')) { continue }
    if ($l.StartsWith('+')) {
        $t = $l.Substring(1).Trim()
        if ($file -and $t) { $docLines.Add("${file}:${line}: $t"); [void]$writtenAt.Add("${file}:${line}") }
        $line++
    }
}

# ---------- untracked files: what a Phase created and has not committed yet ----------
# At review time a Worker's new files are untracked, and git diff does not show them. Each is read as
# wholly added. A run's Verifier sees a committed tree, so this finds nothing there.
$untracked = Invoke-Git @('ls-files', '--others', '--exclude-standard', '--', '.', ':(exclude).harness',
    ':(exclude).agents', ':(exclude).claude')
foreach ($u in $untracked.Lines) {
    if (-not $u -or -not (Test-Path -LiteralPath $u -PathType Leaf)) { continue }
    $isDoc = $u -match '\.md$' -and $u -notmatch '(^|/)(PRD|CLAUDE|AGENTS)\.md$' -and $u -notmatch '(^|/)(licenses|third_party|vendor|node_modules)/'
    $isCode = $u -match '\.(kt|kts|java|ts|tsx|js|jsx|py|swift|go|rs|cs|dart)$'
    if (-not ($isDoc -or $isCode)) { continue }
    $content = @()
    try { $content = [System.IO.File]::ReadAllLines((Resolve-Path -LiteralPath $u)) } catch { continue }
    $inTest = Test-TestPath $u
    if ($isCode) { Add-Name ([System.IO.Path]::GetFileNameWithoutExtension($u)) }
    for ($i = 0; $i -lt $content.Count; $i++) {
        $t = $content[$i].Trim()
        if (-not $t) { continue }
        if ($isDoc) { $docLines.Add("${u}:$($i + 1): $t"); [void]$writtenAt.Add("${u}:$($i + 1)"); continue }
        if (-not $inTest) {
            foreach ($m in [regex]::Matches($content[$i], $declaration)) { Add-Name $m.Groups[1].Value }
            if (($t.StartsWith('*') -or $t.StartsWith('/**') -or $t.StartsWith('//')) -and $t.Length -gt 3) {
                $commentLines.Add("${u}:$($i + 1): $t")
            }
        }
    }
}

# ---------- 3. documentation that names what changed ----------
$hits = New-Object System.Collections.Generic.List[string]
$hitsPerFile = @{}
$cutPerName = @{}
if ($names.Count -gt 0) {
    $patternFile = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllLines($patternFile, [string[]]@($names), (New-Object System.Text.UTF8Encoding($false)))
    $grep = Invoke-Git (@('grep', '-n', '-I', '-F', '-w', '-f', $patternFile, '--') + $docSpec)
    Remove-Item $patternFile -Force
    $perName = @{}
    $ordered = @($names | Sort-Object { $_.Length } -Descending)
    foreach ($h in $grep.Lines) {
        if ($h -notmatch '^(.+?):(\d+):(.*)$') { continue }
        $f = $Matches[1]; $n = $Matches[2]; $text = $Matches[3].Trim()
        if ($writtenAt.Contains("${f}:${n}")) { continue }
        $hitName = $ordered | Where-Object { $text -match ('(?<![\w])' + [regex]::Escape($_) + '(?![\w])') } | Select-Object -First 1
        if (-not $hitName) { continue }
        if (-not $perName.ContainsKey($hitName)) { $perName[$hitName] = 0 }
        $perName[$hitName]++
        $hitsPerFile[$f] = 1 + [int]$hitsPerFile[$f]
        if ($perName[$hitName] -gt $MaxHitsPerName) { $cutPerName[$hitName] = 1 + [int]$cutPerName[$hitName]; continue }
        if ($text.Length -gt 220) { $text = $text.Substring(0, 220) + " ..." }
        $hits.Add("${f}:${n} [$hitName] $text")
    }
}

# ---------- write ----------
function Add-Capped($page, [string]$title, $items) {
    $page.Add("## $title ($($items.Count))")
    $page.Add("")
    $shown = [Math]::Min($items.Count, $MaxLines)
    for ($i = 0; $i -lt $shown; $i++) { $page.Add("- $($items[$i])") }
    if ($items.Count -gt $shown) { $page.Add("- **$($items.Count - $shown) more not shown** (cap $MaxLines); read the file(s) whole.") }
    if ($items.Count -eq 0) { $page.Add("(none)") }
    $page.Add("")
}

# For a whole run the reader reads every file in scope whole, so the lines the run wrote are given as
# ranges per file rather than as text: Kanso Run 9's scope was 183,784 bytes with the text, nearly all
# of it a copy of documents the reader opens anyway.
function ConvertTo-Ranges($items) {
    $byFile = [ordered]@{}
    foreach ($it in $items) {
        if ($it -notmatch '^(.+?):(\d+):') { continue }
        if (-not $byFile.Contains($Matches[1])) { $byFile[$Matches[1]] = New-Object System.Collections.Generic.List[int] }
        $byFile[$Matches[1]].Add([int]$Matches[2])
    }
    $result = New-Object System.Collections.Generic.List[string]
    foreach ($f in $byFile.Keys) {
        $nums = @($byFile[$f] | Sort-Object -Unique)
        $parts = New-Object System.Collections.Generic.List[string]
        $start = $nums[0]; $prev = $nums[0]
        foreach ($n in ($nums | Select-Object -Skip 1)) {
            if ($n -eq $prev + 1) { $prev = $n; continue }
            $parts.Add($(if ($start -eq $prev) { "$start" } else { "$start-$prev" })); $start = $n; $prev = $n
        }
        $parts.Add($(if ($start -eq $prev) { "$start" } else { "$start-$prev" }))
        $result.Add("``$f`` - $($nums.Count) lines: $($parts -join ', ')")
    }
    return ,$result
}
if ($Since -eq "run") {
    $docShown = ConvertTo-Ranges $docLines
    $commentShown = ConvertTo-Ranges $commentLines
    $docTitle = "Documentation the run wrote, by file (read each file whole)"
    $commentTitle = "Source files whose comments the run wrote (read those comments against the code)"
} else {
    $docShown = $docLines; $commentShown = $commentLines
    $docTitle = "Documentation lines the change adds or edits"
    $commentTitle = "Comment lines the change adds in source files"
}

$page = New-Object System.Collections.Generic.List[string]
$page.Add("# Documentation scope")
$page.Add("")
$page.Add("Written by ``foreman-doc-scope.ps1 -Since $Since`` against base ``$baseSha`` (ADR-053). The bar is")
$page.Add("POLICIES.md, Documentation Truth.")
$page.Add("")
$sortedNames = @($names | Sort-Object)
$page.Add("## Names the change touched ($($sortedNames.Count))")
$page.Add("")
if ($sortedNames.Count -gt 0) { $page.Add((($sortedNames | ForEach-Object { '`' + $_ + '`' }) -join ', ')) } else { $page.Add("(none)") }
$page.Add("")
Add-Capped $page $docTitle $docShown
Add-Capped $page $commentTitle $commentShown
Add-Capped $page "Documentation lines that name what the change touched" $hits
if ($cutPerName.Count -gt 0) {
    $page.Add("Names with more hits than shown (cap $MaxHitsPerName each): " +
        ((@($cutPerName.Keys | Sort-Object) | ForEach-Object { '`' + $_ + '` +' + $cutPerName[$_] }) -join ', ') +
        ". Their files are in the list below; read them whole.")
    $page.Add("")
}
$whole = [ordered]@{}
foreach ($d in @($Docs -split '[,;]' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) { $whole[$d] = "named by the DoD" }
foreach ($dl in $docLines) { $f = ($dl -split ':')[0]; if (-not $whole.Contains($f)) { $whole[$f] = "edited by the change" } }
foreach ($f in @($hitsPerFile.Keys | Sort-Object { -$hitsPerFile[$_] })) {
    if (-not $whole.Contains($f)) { $whole[$f] = "$($hitsPerFile[$f]) lines name what changed" }
    else { $whole[$f] = $whole[$f] + "; $($hitsPerFile[$f]) lines name what changed" }
}
$page.Add("## Files in scope ($($whole.Count))")
$page.Add("")
if ($whole.Count -eq 0) { $page.Add("(none) - the change touched no documentation and no documented name.") }
foreach ($k in $whole.Keys) { $page.Add("- ``$k`` - $($whole[$k])") }

$dir = Split-Path -Parent $Out
if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
[System.IO.File]::WriteAllText($Out, (($page -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
Write-Output "foreman-doc-scope: $($sortedNames.Count) names, $($docLines.Count) doc lines written, $($hits.Count) doc lines naming them, $($whole.Count) files in scope -> $Out"
exit 0
