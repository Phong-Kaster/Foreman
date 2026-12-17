function Split-Line([string]$line, [bool]$groups) {
    $segments = New-Object System.Collections.ArrayList; $current = New-Object System.Text.StringBuilder
    $single = $false; $double = $false; $depth = 0; $before = [char]';'
    for ($i = 0; $i -lt $line.Length; $i++) {
        $c = $line[$i]
        if ($c -eq '\' -and -not $single -and $i + 1 -lt $line.Length) {
            [void]$current.Append($c); [void]$current.Append($line[$i + 1]); $before = $c; $i++; continue
        }
        if ($c -eq "'" -and -not $double) { $single = -not $single }
        elseif ($c -eq '"' -and -not $single) { $double = -not $double }
        elseif (-not $single -and $c -eq '$' -and $i + 1 -lt $line.Length -and $line[$i + 1] -eq '(') { $depth++ }
        elseif (-not $single -and $c -eq ')' -and $depth -gt 0) { $depth-- }
        elseif ($groups -and -not $single -and -not $double -and $c -eq '(' -and $before -ne '$') { $depth++ }
        elseif ($groups -and -not $single -and -not $double -and $c -eq '{' -and ';&|(){'.IndexOf($before) -ge 0 -and $i + 1 -lt $line.Length -and [char]::IsWhiteSpace($line[$i + 1])) { $depth++ }
        elseif ($groups -and -not $single -and -not $double -and $c -eq '}' -and $depth -gt 0 -and ';&)}'.IndexOf($before) -ge 0) { $depth-- }
        elseif (-not $single -and -not $double -and $depth -eq 0 -and ($c -eq ';' -or $c -eq '&' -or $c -eq '|' -or $c -eq "`n" -or $c -eq "`r")) {
            $next = if ($i + 1 -lt $line.Length) { $line[$i + 1] } else { [char]0 }
            $operator = [string]$c
            if ($c -eq '&') {
                if ($before -eq '&' -or $before -eq '|' -or $next -eq '&') { $operator = 'and' }
                elseif ($before -eq '>' -or $before -eq '<' -or $next -eq '>') { $operator = 'redirect' }
            }
            [void]$segments.Add([pscustomobject]@{ Text = $current.ToString().Trim(); Operator = $operator })
            [void]$current.Clear(); $before = if ($c -eq "`n" -or $c -eq "`r") { [char]';' } else { $c }; continue
        }
        [void]$current.Append($c)
        if ($c -eq "`n") { $before = [char]';' } elseif (-not [char]::IsWhiteSpace($c)) { $before = $c }
    }
    [void]$segments.Add([pscustomobject]@{ Text = $current.ToString().Trim(); Operator = '' })
    return , @($segments | Where-Object { $_.Text })
}

# Split a command line into its segments at ; & | && || and newlines, outside quotes and outside $( ).
function Split-Segments([string]$line) {
    return , @((Split-Line $line $false) | ForEach-Object { $_.Text })
}

# Leading VAR=value assignments do not change which program runs.
function Strip-Assignments([string]$segment) {
    return ($segment -replace '^(?:[A-Za-z_][A-Za-z0-9_]*=(?:"[^"]*"|''[^'']*''|\S*)\s+)+', '')
}

function First-Word([string]$segment) {
    if ($segment -match '^\s*("[^"]*"|''[^'']*''|\S+)') { return $Matches[1].Trim('"', "'") }
    return ""
}

function Program-Name([string]$word) {
    return ($word -split '[\\/]')[-1].ToLowerInvariant()
}

# ---------- text bash never runs ----------
#
# The Proving-Ground run, 2026-11-11: the Verifier wrote its Journey report with `cat > 4.md <<'EOF'`, and
# the markdown backquotes around `adb -s emulator-5554 shell input tap ...` in that body were refused as a
# substitution. A quoted heredoc's body and a single-quoted string are literal to bash, so they are not
# read for substitutions; an unquoted heredoc's body still expands $( ) and backquotes, so it is. No
# heredoc body is a command, so none is split into segments.

# The heredocs a line opens, outside quotes and outside any ( ): `<<` inside $(( )) is a shift, and a
# heredoc missed here leaves its body read as commands, which can only refuse more.
function Find-Heredocs([string]$line) {
    $single = $false; $double = $false; $depth = 0
    for ($i = 0; $i -lt $line.Length; $i++) {
        $c = $line[$i]
        if ($c -eq '\' -and -not $single) { $i++; continue }
        if ($c -eq "'" -and -not $double) { $single = -not $single; continue }
        if ($c -eq '"' -and -not $single) { $double = -not $double; continue }
        if ($single -or $double) { continue }
        if ($c -eq '(') { $depth++; continue }
        if ($c -eq ')' -and $depth -gt 0) { $depth--; continue }
        if ($c -eq '#' -and ($i -eq 0 -or [char]::IsWhiteSpace($line[$i - 1]))) { return }
        if ($depth -eq 0 -and $c -eq '<' -and $i + 1 -lt $line.Length -and $line[$i + 1] -eq '<' -and
            -not ($i + 2 -lt $line.Length -and $line[$i + 2] -eq '<') -and -not ($i -gt 0 -and $line[$i - 1] -eq '<')) {
            $m = [regex]::Match($line.Substring($i + 2), '^(-?)[ \t]*(?:''([^'']+)''|"([^"]+)"|\\([A-Za-z0-9_.-]+)|([A-Za-z0-9_.-]+))')
            if ($m.Success) {
                [pscustomobject]@{
                    Word   = $m.Groups[2].Value + $m.Groups[3].Value + $m.Groups[4].Value + $m.Groups[5].Value
                    Dash   = ($m.Groups[1].Value -eq '-')
                    Quoted = (-not $m.Groups[5].Success)
                }
                $i += 1 + $m.Length
            }
        }
    }
}

# Splits a command into what bash parses (heredoc bodies taken out) and the bodies it still expands.
function Split-Heredocs([string]$command) {
    $text = @(); $expanded = @(); $bodies = @(); $open = New-Object System.Collections.ArrayList
    foreach ($l in ($command -split "`n")) {
        if ($open.Count -gt 0) {
            $h = $open[0]
            $probe = $l.TrimEnd("`r"); if ($h.Dash) { $probe = $probe.TrimStart("`t") }
            if ($probe -ceq $h.Word) { $open.RemoveAt(0) }
            else {
                $h.Body.Add($l)
                if (-not $h.Quoted) { $expanded += $l }
            }
            continue
        }
        $text += $l
        foreach ($h in @(Find-Heredocs $l.TrimEnd("`r"))) {
            $h | Add-Member -NotePropertyName Line -NotePropertyValue $l
            $h | Add-Member -NotePropertyName Body -NotePropertyValue (New-Object System.Collections.Generic.List[string])
            $bodies += $h
            [void]$open.Add($h)
        }
    }
    return [pscustomobject]@{ Text = ($text -join "`n"); Expanded = ($expanded -join "`n"); Bodies = $bodies }
}

# The text with every single-quoted string emptied; inside double quotes a ' is an ordinary character.
function Remove-SingleQuoted([string]$text) {
    $out = New-Object System.Text.StringBuilder; $single = $false; $double = $false
    for ($i = 0; $i -lt $text.Length; $i++) {
        $c = $text[$i]
        if ($single) { if ($c -eq "'") { $single = $false; [void]$out.Append("''") }; continue }
        if ($c -eq '\' -and $i + 1 -lt $text.Length) { [void]$out.Append($c); [void]$out.Append($text[$i + 1]); $i++; continue }
        if ($c -eq '"') { $double = -not $double }
        elseif ($c -eq "'" -and -not $double) { $single = $true; continue }
        [void]$out.Append($c)
    }
    return $out.ToString()
}

# ---------- a program that runs the program after it ----------
#
# Measured 2026-11-11: `timeout 5 adb reboot`, `env adb reboot`, `nohup adb reboot` and `xargs adb
# reboot` all passed, because the guard looked only at the first word. Each wrapper below is taken off,
# with its options and the option values it consumes, until the program it runs is first. Each entry
# lists the options that take a separate value.
$wrappers = @{
    'env'     = @('-u', '--unset', '-C', '--chdir')
    'timeout' = @('-s', '--signal', '-k', '--kill-after')
    'nice'    = @('-n', '--adjustment')
    'stdbuf'  = @('-i', '-o', '-e', '--input', '--output', '--error')
    'xargs'   = @('-a', '--arg-file', '-d', '--delimiter', '-E', '-I', '-L', '--max-lines', '-n', '--max-args', '-P', '--max-procs', '-s', '--max-chars')
    'exec'    = @('-a')
    'nohup'   = @(); 'setsid' = @(); 'time' = @(); 'command' = @(); 'winpty' = @(); 'watch' = @('-n', '--interval')
}

function Unwrap-Command([string]$s, [int]$level) {
    for ($round = 0; $round -lt 8; $round++) {
        $s = Strip-Assignments $s
        $tokens = @([regex]::Matches($s, '"(?:[^"\\]|\\.)*"|''[^'']*''|\S+'))
        if ($tokens.Count -eq 0) { return "" }
        $name = (Program-Name ($tokens[0].Value.Trim('"', "'"))) -replace '\.exe$', ''
        if (-not $wrappers.ContainsKey($name)) { return $s }
        $k = 1; $positional = if ($name -eq 'timeout') { 1 } else { 0 }
        while ($k -lt $tokens.Count) {
            $t = $tokens[$k].Value
            if ($name -eq 'env' -and $t -match '^[A-Za-z_][A-Za-z0-9_]*=') { $k++; continue }
            if ($t -eq '--') { $k++; break }
            if ($t.Length -gt 1 -and $t.StartsWith('-')) {
                # `command -v adb` prints where adb is; it runs nothing.
                if ($name -eq 'command' -and $t -cmatch '^-[a-zA-Z]*[vV]') { return "" }
                # `env -S "adb reboot"` splits its argument into the command line.
                if ($name -eq 'env' -and ($t -ceq '-S' -or $t -eq '--split-string')) {
                    if ($k + 1 -lt $tokens.Count) { Test-Line ($s.Substring($tokens[$k + 1].Index).Trim().Trim('"', "'")) ($level + 1) }
                    return ""
                }
                if ($wrappers[$name] -ccontains $t) { $k += 2 } else { $k++ }
                continue
            }
            if ($positional -gt 0) { $positional--; $k++; continue }
            break
        }
        if ($k -ge $tokens.Count) { return "" }
        $rest = $s.Substring($tokens[$k].Index)
        # watch hands its words to `sh -c`, so a quoted command is still a command line.
        if ($name -eq 'watch') { Test-Line ($rest.Trim().Trim('"', "'")) ($level + 1); return "" }
        $s = $rest
    }
    Refuse "the command nests wrappers too deeply to read."
}
