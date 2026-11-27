# foreman-brief-guard.ps1 - a PreToolUse hook on Agent: a Worker is dispatched only with a Brief that
# carries what ADR-016, ADR-051 and ADR-052 say every Brief carries.
#
# Earned by the Foreman-Proving-Ground Calculator run, 2026-11-13: 0 of 12 Worker Briefs had a Recalled
# knowledge section, 8 of 12 held none of the repository's 8 Constraints, and the Briefs that cited a DoD
# criterion did not quote its Proof. T-002 went back from review for functions without `@author`, a
# Constraint its Brief did not carry, and the Verifier opened T-004 because the Worker's tests asserted
# other cases than the criterion's Proof. ENGINE.md already asked for all three; the engine wrote
# free-form Briefs instead. A rule enforced by a script is a rule (ADR-002).
#
# Active only when Foreman-Knowledge's port is there (.harness/org/skills/dream/scripts/knowledge.py);
# without it the hook lets every dispatch through and a run behaves as before. On a `loop-worker`
# dispatch it checks that the Brief (the dispatch prompt):
#
#   (a) contains every Constraint `knowledge.py constraints .harness/knowledge` prints, verbatim, compared
#       after folding whitespace;
#   (b) has a "Recalled knowledge" heading with something under it;
#   (c) for every criterion it cites as `DoD N` (or a range, `DoD 3-7`), contains that criterion's
#       `Proof:` text from .harness/run/DoD.md, verbatim, compared after folding whitespace.
#
# It is a mechanical check and judges nothing: what a Constraint means, or whether the recalled entries
# fit, is not its business. Every other dispatch - a Reviewer, an analyst, any other agent - passes
# untouched.
#
# What a script can supply, it supplies (ADR-056): a missing Constraint or a cited criterion's missing
# Proof is appended to the Brief, verbatim, under a heading of its own, and the dispatch goes ahead with
# the completed prompt (`updatedInput`, measured on Claude Code 2.1.332: the Worker receives the appended
# text). Refusing for them cost a dispatch each: the Photo-Edit-Toolbox runs (P0 to PAD-fix, 2026-11-17 to
# 2026-11-26) were refused 182 times, 153 for a Proof and 62 for a Constraint, and each refusal already
# quoted the text the engine then pasted back. Only a missing Recalled knowledge section is still refused
# (exit 2, stderr to the engine): recall needs the task's Declared File Scope, which the guard cannot know.
#
# Input this script cannot read, or a port that cannot run, lets the dispatch through: a guard that
# refused every Worker would stop the run, which is worse than one Brief it could not check.

$ErrorActionPreference = "Stop"

try {
    # Read stdin as UTF-8 bytes: a Constraint holds em-dashes and arrows, and the console's code page
    # would turn them into something no Constraint contains.
    $buffer = New-Object System.IO.MemoryStream
    [Console]::OpenStandardInput().CopyTo($buffer)
    # A byte-order mark, which a PowerShell pipe writes and ConvertFrom-Json refuses, is dropped.
    $hook = [System.Text.Encoding]::UTF8.GetString($buffer.ToArray()).TrimStart([char]0xFEFF) | ConvertFrom-Json
} catch { exit 0 }
# The port's output is read, and the refusal written, as UTF-8 too.
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

if (@("Agent", "Task") -notcontains "$($hook.tool_name)") { exit 0 }
if ("$($hook.tool_input.subagent_type)" -ne "loop-worker") { exit 0 }

# The repository is the one this script lives in (.harness/loop/bin/), as for foreman-compile.ps1.
$repoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$port = Join-Path $repoRoot ".harness/org/skills/dream/scripts/knowledge.py"
if (-not (Test-Path -LiteralPath $port -PathType Leaf)) { exit 0 }

function Format-Folded([string]$text) { return ($text -replace '\s+', ' ').Trim() }

$brief = "$($hook.tool_input.prompt)"
$folded = Format-Folded $brief
# $missing is what refuses the dispatch; $addConstraints and $addProofs are appended to the Brief.
$missing = New-Object System.Collections.Generic.List[string]
$addConstraints = New-Object System.Collections.Generic.List[string]
$addProofs = New-Object System.Collections.Generic.List[string]

# (a) Every Constraint, verbatim. The port prints one "- " bullet per Constraint, a long one continued
# on indented lines.
$constraints = New-Object System.Collections.Generic.List[string]
$portRan = $false
Push-Location -LiteralPath $repoRoot
try {
    $old = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try {
        $out = @(& python -I ".harness/org/skills/dream/scripts/knowledge.py" constraints ".harness/knowledge" 2>$null)
        $portRan = ($LASTEXITCODE -eq 0)
    } catch { $portRan = $false }
    $ErrorActionPreference = $old
} finally { Pop-Location }
if ($portRan) {
    $current = $null
    foreach ($line in $out) {
        $line = "$line"
        if ($line.StartsWith("- ")) {
            if ($null -ne $current) { $constraints.Add($current) }
            $current = $line.Substring(2)
        } elseif ($null -ne $current -and $line.Trim()) {
            $current += "`n" + $line
        }
    }
    if ($null -ne $current) { $constraints.Add($current) }
    for ($i = 0; $i -lt $constraints.Count; $i++) {
        $want = Format-Folded $constraints[$i]
        # Appended as the port printed it: the bullet, its continuation lines and their indent.
        if ($want -and -not $folded.Contains($want)) { $addConstraints.Add("- " + $constraints[$i]) }
    }
}

# (b) A Recalled knowledge section, with something under it: recall prints a line even when nothing
# matches, so an empty section is one nobody filled.
$recalled = [regex]::Match($brief, '(?ims)^[ \t]{0,3}#{1,6}[ \t]*Recalled knowledge\b[^\r\n]*\r?\n(.*?)(?=^[ \t]{0,3}#{1,6}[ \t]|\z)')
if (-not $recalled.Success -or -not $recalled.Groups[1].Value.Trim()) {
    $missing.Add("Recalled knowledge: the Brief has no ""## Recalled knowledge"" section, or it is empty. Paste under that heading the whole output of ``python -I .harness/org/skills/dream/scripts/knowledge.py recall .harness/knowledge --org .harness/org/entries --paths <every file of the Declared File Scope>`` (with ``--error-file <the failing output>`` on a re-dispatch), as it came (ADR-051).")
}

# (c) Every cited criterion's Proof, verbatim. A criterion is a numbered line "N. [class] ..." or
# "RN. [class] ..."; its Proof is the indented "Proof:" line under it and the indented lines that
# continue it, up to a blank line. The template's own example sits in an HTML comment, which is dropped.
$dodPath = Join-Path $repoRoot ".harness/run/DoD.md"
if (Test-Path -LiteralPath $dodPath -PathType Leaf) {
    $dod = [System.IO.File]::ReadAllText($dodPath, [System.Text.Encoding]::UTF8)
    $dod = [regex]::Replace($dod, '(?s)<!--.*?-->', '')
    $proofs = @{}
    $criterion = $null; $proof = $null
    foreach ($line in ($dod -split "\r?\n")) {
        $start = [regex]::Match($line, '^\s*(R?\d+)\.\s+\[')
        if ($start.Success) {
            if ($null -ne $proof) { $proofs[$criterion] = $proof }
            $criterion = $start.Groups[1].Value; $proof = $null
            continue
        }
        $indented = $line -match '^\s+\S'
        if ($null -ne $proof) {
            if ($indented) { $proof += " " + $line.Trim(); continue }
            $proofs[$criterion] = $proof; $proof = $null
        }
        $p = [regex]::Match($line, '^\s+Proof:\s*(.*)$')
        if ($p.Success -and $null -ne $criterion -and -not $proofs.ContainsKey($criterion)) { $proof = $p.Groups[1].Value; continue }
        # A heading, a table row or any other unindented text ends the criterion.
        if ($line.Trim() -and -not $indented) { $criterion = $null }
    }
    if ($null -ne $proof) { $proofs[$criterion] = $proof }

    $cited = New-Object System.Collections.Generic.List[string]
    # "DoD 3", "DoD R1", and a range "DoD 3-7" with a hyphen or an en dash.
    $citation = '\bDoD\s+(R?)(\d+)(?:\s*(?:-|' + [char]0x2013 + ')\s*(\d+))?\b'
    foreach ($m in [regex]::Matches($brief, $citation)) {
        $prefix = $m.Groups[1].Value; $from = [int]$m.Groups[2].Value
        $to = if ($m.Groups[3].Success -and -not $prefix) { [Math]::Min([int]$m.Groups[3].Value, $from + 200) } else { $from }
        for ($n = $from; $n -le $to; $n++) { $id = "$prefix$n"; if (-not $cited.Contains($id)) { $cited.Add($id) } }
    }
    foreach ($id in $cited) {
        if (-not $proofs.ContainsKey($id)) { continue }
        $want = Format-Folded $proofs[$id]
        if ($want -and -not $folded.Contains($want)) { $addProofs.Add("- DoD ${id} Proof: $($proofs[$id])") }
    }
}

if ($missing.Count -gt 0) {
    $message = @("Refused by Foreman's Brief guard (ADR-052): this Worker Brief is missing what every Brief carries. Add it and dispatch the Worker again; nothing else changed.")
    $n = 0
    foreach ($item in $missing) { $n++; $message += "$n. $item" }
    if ($addConstraints.Count + $addProofs.Count -gt 0) {
        $message += "The $($addConstraints.Count) Constraint(s) and $($addProofs.Count) Proof(s) it also lacks are added by the Runtime when you dispatch again (ADR-056); you need not paste them."
    }
    [Console]::Error.WriteLine(($message -join "`n"))
    exit 2
}

if ($addConstraints.Count + $addProofs.Count -eq 0) { exit 0 }

# Complete the Brief and let the dispatch go ahead. No permission decision is returned, so the call still
# passes every permission rule as before (the read guard rewrites a Grep the same way, ADR-040).
$added = @()
if ($addConstraints.Count -gt 0) {
    $added += @("", "## Constraints the Brief left out (binding, verbatim from knowledge.py constraints; added by the Runtime)", "")
    $added += $addConstraints
}
if ($addProofs.Count -gt 0) {
    $added += @("", "## Proofs of the cited DoD criteria the Brief left out (verbatim from .harness/run/DoD.md; added by the Runtime)", "",
                "Write these exact cases as your tests first, as for every Proof your Brief quotes.", "")
    $added += $addProofs
}
$hook.tool_input.prompt = $brief.TrimEnd() + "`n" + ($added -join "`n") + "`n"
[Console]::Out.WriteLine((@{ hookSpecificOutput = @{ hookEventName = "PreToolUse"; updatedInput = $hook.tool_input } } | ConvertTo-Json -Depth 8 -Compress))
exit 0
