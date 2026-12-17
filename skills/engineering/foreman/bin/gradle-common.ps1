function Test-IsJava($p) { return $p.Name -match '^javaw?\.exe$' }

# Git Bash's gradlew hands the JVM mixed paths (D:/Repo/gradle/...); gradlew.bat hands it D:\Repo\...
function Get-NormalCommand($p) { return ($p.CommandLine -replace '[\\/]+', '\') }

function Test-IsRepoGradle($p) {
    if (-not (Test-IsJava $p)) { return $false }
    $cmd = Get-NormalCommand $p
    if ($cmd.IndexOf($root + 'gradle\wrapper\gradle-wrapper.jar', [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    return $cmd.IndexOf('-Dorg.gradle.internal.worker.tmpdir=' + $root, [StringComparison]::OrdinalIgnoreCase) -ge 0
}

# Says whose process it is, which is what a person deciding whether to end it needs; the JVM options
# in front of that run to thousands of characters.
function Format-Process($p) {
    $cmd = $p.CommandLine
    if ($cmd -match '(?i)([A-Za-z]:[\\/][^\s"]*?)[\\/]+gradle[\\/]wrapper[\\/]gradle-wrapper\.jar') {
        $what = "Gradle client of $($Matches[1] -replace '/', '\')"
    } elseif ($cmd -match '-Dorg\.gradle\.internal\.worker\.tmpdir=([^\s"]+)') {
        $what = "Gradle worker in $($Matches[1])"
    } elseif ($cmd -match 'org\.gradle\.launcher\.daemon\.bootstrap\.GradleDaemon\s+(\S+)') {
        $what = "Gradle daemon $($Matches[1])"
    } else {
        $what = if ($cmd.Length -gt 200) { $cmd.Substring(0, 200) + '...' } else { $cmd }
    }
    return "$($p.ProcessId) $($p.Name) ($what)"
}
