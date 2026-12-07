# foreman-read-guard.ps1 - a PreToolUse hook that keeps a subagent out of the files it was not
# meant to read (ADR-040).
#
# Every Read, Grep and Glob the engine or one of its subagents makes passes through here first. The
# hook input names the subagent (`agent_type`) on a subagent's call and names nothing on the main
# engine's own calls, measured on Claude Code 2.1.296. The main engine is governed by ENGINE.md and
# its permission rules, so its calls pass untouched. A subagent may read the repository's code freely
# and, under .harness/, only what its role needs:
#
#   loop-worker    .harness/knowledge/reference/**, .harness/knowledge/DOMAIN.md, and the Knowledge
#                  Entries a Brief's recall names: .harness/knowledge/lessons|episodes|solutions|topics/**
#                  and .harness/org/entries/** (ADR-051)
#   loop-reviewer  the Worker's set, .harness/run/evidence/**, .harness/loop/POLICIES.md
#   loop-analyst   everything under .harness/ except .harness/archive/**
#   anything else  the Worker's set - an engine cannot dodge the guard by dispatching a generic agent
#
# Kanso Run 7, Iteration 5 is what earned it: the T-003 Worker read DoD.md three times and the whole
# PROJECT.md before writing a line, and the Reviewers and Workers of five iterations opened DoD.md
# whole 15 times between them. Every token read is re-sent on every later call of that context.
#
# It also refuses a whole read of any long text file, from anyone (see below).
#
# Exit 2 refuses the call; Claude Code hands stderr to the subagent, so the message says where the
# information it wanted lives instead. Any input this script cannot parse is let through: a guard
# that broke every Read would stop the run, which is worse than one missed refusal.

$ErrorActionPreference = "Stop"

try {
    $raw = [Console]::In.ReadToEnd()
    $hook = $raw | ConvertFrom-Json
} catch { exit 0 }

$tool = "$($hook.tool_name)"
$input_ = $hook.tool_input

# A long text file is read in parts, by every caller - the main engine included. Seven saved Kanso
# runs (measured 2026-10-20) made 125 whole-file reads of text over 20,000 characters, 4.1 million
# characters in all: Workers read ToolScreen.kt (63 KB) whole at least seven times, and the Iteration
# read ISSUES.md (63 KB) whole. Whatever is read stays in that context and is re-sent on every later
# call. Images are left alone: the model sees their pixels, not their bytes.
$WholeReadLimitBytes = 24000
if ($tool -eq "Read" -and $null -eq $input_.limit) {
    $path = "$($input_.file_path)"
    if ($path -and -not [System.IO.Path]::IsPathRooted($path) -and $hook.cwd) { $path = Join-Path "$($hook.cwd)" $path }
    $ext = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
    if ($path -and (@(".png", ".jpg", ".jpeg", ".gif", ".webp", ".pdf", ".ipynb") -notcontains $ext) -and (Test-Path -LiteralPath $path -PathType Leaf)) {
        $size = (Get-Item -LiteralPath $path).Length
        if ($size -gt $WholeReadLimitBytes) {
            $all = @()
            try { $all = [System.IO.File]::ReadAllLines($path) } catch { }
            $message = "Refused by Foreman's read guard: $([System.IO.Path]::GetFileName($path)) is $($all.Length) lines ($([Math]::Floor($size / 1024)) KB), too long to read whole. Grep for what you need, then Read with offset and limit (a few hundred lines at a time)."
            # The refusal carries the file's outline, so the next call can Read the right range straight
            # away (ADR-056): the Photo-Edit-Toolbox runs met this refusal 141 times, 132 of them from a
            # subagent, on Kotlin sources, POLICIES.md, PROJECT.md and a Reviewer's diff, and the usual
            # next step was a Grep or a shell `wc -l` the subagent shell guard then refused as well.
            $declaration = switch -Regex ($ext) {
                '^\.(md|markdown)$' { '^#{1,4}\s+\S' }
                '^\.(patch|diff)$'  { '^diff --git ' }
                '^\.(kt|kts|java|scala|swift|dart|cs|go|rs|c|cc|cpp|h|hpp|gradle|groovy)$' {
                    '^\s{0,8}(@\w+\s+)*((public|private|protected|internal|override|open|abstract|sealed|data|enum|inline|suspend|static|final|annotation|value|companion|const|operator|infix|tailrec|external|actual|expect|fun|func|fn)\s+)*(fun|class|object|interface|struct|enum|trait|impl|record|typealias)\b' }
                '^\.(py)$'          { '^\s{0,8}(async\s+)?(def|class)\s' }
                '^\.(ps1|psm1)$'    { '^\s{0,4}((function|filter)\s|(Describe|Context|It)\s+["''])' }
                '^\.(ts|tsx|js|jsx|mjs|cjs)$' { '^\s{0,4}(export\s+)?(default\s+)?(async\s+)?(function|class|interface|type|enum)\s' }
                default { '' }
            }
            if ($declaration -and $all.Length -gt 0) {
                $outline = New-Object System.Collections.Generic.List[string]
                $count = 0
                for ($i = 0; $i -lt $all.Length; $i++) {
                    if ($all[$i] -cmatch $declaration) {
                        $count++
                        if ($outline.Count -lt 60) {
                            $text = $all[$i].Trim()
                            if ($text.Length -gt 110) { $text = $text.Substring(0, 110) + "..." }
                            $outline.Add("  $($i + 1): $text")
                        }
                    }
                }
                if ($outline.Count -gt 0) {
                    $message += "`nOutline (line: text); Read from the line you need with offset and limit:`n" + ($outline -join "`n")
                    if ($count -gt $outline.Count) { $message += "`n  ... $($count - $outline.Count) more; Grep for the rest." }
                }
            }
            try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }
            [Console]::Error.WriteLine($message)
            exit 2
        }
    }
}

$agent = "$($hook.agent_type)"
if (-not $agent) { exit 0 }
$target = switch ($tool) {
    "Read" { "$($input_.file_path)" }
    "Grep" { "$($input_.path)" }
    "Glob" { "$($input_.path)" }
    default { "" }
}

# A Glob pattern can name .harness/ itself while its path is the repository root.
$pattern = if ($tool -eq "Glob") { "$($input_.pattern)" } else { "" }

$root = "$($hook.cwd)"
if (-not $root) { $root = (Get-Location).Path }

function ConvertTo-RepoPath([string]$p) {
    if (-not $p) { return "" }
    $p = $p -replace '\\', '/'
    $r = ($root -replace '\\', '/').TrimEnd('/')
    if ($p -match '^[A-Za-z]:/' -or $p.StartsWith('/')) {
        if ($p.ToLowerInvariant().StartsWith($r.ToLowerInvariant() + '/')) { $p = $p.Substring($r.Length + 1) }
        elseif ($p.ToLowerInvariant() -eq $r.ToLowerInvariant()) { $p = "" }
    }
    $p = $p -replace '^\./', ''
    return $p.TrimEnd('/')
}

$rel = ConvertTo-RepoPath $target
$candidates = @($rel)
if ($pattern) {
    $candidates += if ($rel) { "$rel/$($pattern -replace '\\', '/')" } else { ($pattern -replace '\\', '/') }
}

# A Brief names recalled entries by path and a Worker opens the ones that apply (ADR-051), a topic's other
# cases among them (ADR-062); the
# Constraints among them are already quoted in the Brief, so reading them again costs only tokens.
$workerAllowed = @('.harness/knowledge/reference', '.harness/knowledge/reference/*', '.harness/knowledge/domain.md',
    '.harness/knowledge/lessons/*', '.harness/knowledge/episodes/*', '.harness/knowledge/solutions/*',
    '.harness/knowledge/topics/*',
    '.harness/org/entries/*')
$allowed = switch ($agent) {
    "loop-analyst"  { @('.harness/*') }
    "loop-reviewer" { $workerAllowed + @('.harness/run/evidence', '.harness/run/evidence/*', '.harness/loop/policies.md') }
    default         { $workerAllowed }
}

function Test-Refused([string]$path) {
    $p = $path.ToLowerInvariant()
    # Only .harness/ is guarded; the repository's code is every subagent's to read.
    if (-not ($p -eq '.harness' -or $p.StartsWith('.harness/') -or $p.StartsWith('**/.harness') -or $p.StartsWith('.harness*'))) { return $false }
    if ($p.StartsWith('.harness/archive')) { return $true }
    foreach ($a in $allowed) { if ($p -like $a) { return $false } }
    return $true
}

foreach ($c in $candidates) {
    if ($c -and (Test-Refused $c)) {
        # A Glob outside .harness/ that still lists files inside it shows names, never contents, and
        # reading any of them is refused here; only a pattern or path aimed at .harness/ is refused.
        $hint = switch -Wildcard ($c.ToLowerInvariant()) {
            "*dod.md*"     { "The DoD criteria your task cites are quoted in your Brief (or your review prompt)." }
            "*project.md*" { "The Constraints and the Knowledge Entries your task recalls are in your Brief; conventions live in .harness/knowledge/reference/<topic>.md, listed in your Brief." }
            "*issues*"     { "Open issues that touch your files are quoted in your Brief." }
            default        { "Everything your role needs from .harness/ is in your Brief or prompt; read the repository's code instead." }
        }
        [Console]::Error.WriteLine("Refused by Foreman's read guard (ADR-040): $agent may not read $c. $hint")
        exit 2
    }
}

# A Grep over the repository, or any folder above .harness/, returns matching lines from every file
# beneath it: measured, a Worker's pattern-only Grep printed lines of DoD.md, PROJECT.md and the
# archive. Unless the role may read all of .harness/, the search is rewritten to skip it. Its own glob
# is kept: "!.harness/**" joins it after a comma, and both apply (measured on 2.1.296). No permission
# decision is returned, so the call still passes every permission rule as before.
if ($tool -eq "Grep" -and $agent -ne "loop-analyst" -and -not $rel.ToLowerInvariant().StartsWith('.harness/')) {
    $glob = "$($input_.glob)"
    $exclude = '!.harness/**'
    $input_ | Add-Member -NotePropertyName glob -NotePropertyValue ($(if ($glob) { "$glob,$exclude" } else { $exclude })) -Force
    @{ hookSpecificOutput = @{ hookEventName = "PreToolUse"; updatedInput = $input_ } } | ConvertTo-Json -Depth 8 -Compress
}
exit 0
