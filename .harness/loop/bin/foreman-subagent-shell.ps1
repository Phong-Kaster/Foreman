# foreman-subagent-shell.ps1 - a PreToolUse hook on Bash: a subagent may run the compile check and
# nothing else (ADR-044).
#
# A Worker holds no git and no test capability; since 2026-10-20 it holds one compile check,
# bin/foreman-compile.ps1, so it can fix its own compile errors before the Iteration builds. Giving it the
# Bash tool for that would otherwise give it every command its permission rules allow - in Autonomous
# mode, everything off the Deny List. So every Bash call a subagent makes passes through here, and only
# the exact command the Brief gives is let through: no other command, no second command chained to it,
# no argument that is not a plain name. The main engine's own calls name no agent and pass untouched.
#
# Exit 2 refuses the call; Claude Code hands stderr to the subagent. Input this script cannot parse is
# refused too: unlike the read guard, a missed refusal here would hand a Worker the shell.

$ErrorActionPreference = "Stop"

try {
    $raw = [Console]::In.ReadToEnd()
    $hook = $raw | ConvertFrom-Json
} catch {
    [Console]::Error.WriteLine("Refused by Foreman's subagent shell guard: the call could not be read.")
    exit 2
}

if (-not "$($hook.agent_type)") { exit 0 }
if ("$($hook.tool_name)" -ne "Bash") { exit 0 }

$command = "$($hook.tool_input.command)".Trim()
# The script may be named relatively or absolutely - a parallel Worker's shell can start outside the
# repository root (Kanso A/B, arm D, 2026-10-21) - but the path must end in .harness/loop/bin/foreman-compile.ps1
# and hold no character that could end the command and start another. A quoted path may hold spaces.
$path = '(?:"[^"`$;&|<>]*[\\/]\.harness[\\/]loop[\\/]bin[\\/]foreman-compile\.ps1"|(?:[^\s"''`$;&|<>]*[\\/])?\.harness[\\/]loop[\\/]bin[\\/]foreman-compile\.ps1)'
$allowed = '^powershell(\.exe)? -NoProfile( -ExecutionPolicy Bypass)? -File ' + $path + '( -Module [A-Za-z0-9_:-]+)?( -Variant [A-Za-z0-9]+)?$'
if ($command -cmatch $allowed) { exit 0 }

$own = ((Join-Path (Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent) ".harness/loop/bin/foreman-compile.ps1") -replace '\\', '/')

# The refusal names the tool that does what the command was for (ADR-056). Of the 128 refusals the
# Photo-Edit-Toolbox runs met (2026-11-17 to 2026-11-26), 4 put a `cd` before the compile check or a
# `| tail` after it; the rest used the shell to look at or change files - commands opening with `cd ... &&`
# (46), `ls` (17), `wc` (16), PowerShell one-liners (11), `grep` (10), `echo` (10), `sed` (6), `cat` (5),
# a few `head`, `tail` and `python` - which the Worker's own tools already do. Matched on the command's
# first word after any leading `cd`.
$first = (($command -replace '^(cd|Set-Location|pushd)\s+("[^"]*"|\S+)\s*(&&|;)\s*', '') -split '\s+', 2)[0].ToLowerInvariant()
# A PowerShell one-liner is judged by the cmdlet it runs: `powershell -Command "Select-String ..."`.
$inner = [regex]::Match($command, '(?i)^(powershell|pwsh)(\.exe)?\s.*?-Command\s+["'']?\s*(\(?\s*)?([A-Za-z-]+)')
if ($first -match '^(powershell|pwsh)(\.exe)?$' -and $inner.Success) { $first = $inner.Groups[4].Value.ToLowerInvariant() }
$hint = switch -Regex ($first) {
    '^(ls|dir|find|tree|get-childitem|gci)$'               { "To list files, use the Glob tool (a pattern such as ``core/src/**/*.kt``)." }
    '^(grep|rg|egrep|findstr|select-string|sls)$'          { "To search, use the Grep tool (``-n`` for line numbers, ``glob`` to narrow the files)." }
    '^(wc|measure-object|get-item|gi)$'                      { "To count lines, use the Grep tool with pattern ``^`` and output_mode ``count``; a Read refused as too long also gives the line count." }
    '^(cat|head|tail|less|more|type|get-content|gc)$'      { "To read, use the Read tool with offset and limit; to create a file, the Write tool." }
    '^(sed|awk|perl|python|python3|py|node|tee)$'          { "To change a file, use the Edit tool (or Write for a new file); a script that edits files is refused." }
    '^(echo|printf|write-output|write-host|true|:)$'       { "Nothing needs echoing: say it in your report instead." }
    default { "" }
}
if ($command -match 'foreman-compile\.ps1') {
    $hint = "Run the compile check exactly as given, alone: its output is already trimmed to the first 40 lines and ends with a line saying whether it passed, so it needs no ``| tail``, no ``2>&1`` and no ``cd`` first (the path is absolute)."
}
$message = "Refused by Foreman's subagent shell guard (ADR-044): a Worker runs one command, alone and with nothing chained to it: ``powershell -NoProfile -File $own -Module <module>``. It has no git and no test; the Iteration builds and tests the combined tree."
if ($hint) { $message += " $hint" }
[Console]::Error.WriteLine($message)
exit 2
