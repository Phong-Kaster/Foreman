<#
.SYNOPSIS
    Stop the Gradle processes of THIS repository that outlived the build that started them, and free a
    file under the repository that one of them still holds.

.DESCRIPTION
    Stopping a Gradle run does not stop Gradle. Photo-Edit-Toolbox P5, 2026-12-01: the engine ended its
    own test run with TaskStop; the shell went, but the `sh ./gradlew` client, its wrapper JVM and a
    test worker of the daemon lived on and held core/build/.../classes.jar. Every later build failed in
    2 s with "being used by another process", `./gradlew --stop` was denied (it stops every daemon of
    that Gradle version on the machine, other projects' builds included), and the run ended FAILED for a
    person, who killed the toolbox's Gradle processes by PID.

    This does what that person did, and nothing a person would have had to check first:

      1. Always: stop every wrapper JVM (`gradle/wrapper/gradle-wrapper.jar` of this repository) and
         every Gradle worker whose work directory is inside this repository. Their command lines name
         the repository, so another project's never match. The `sh ./gradlew` parent exits on its own.
      2. With -Path: ask Windows (the Restart Manager) which processes still hold that file, and stop a
         holder only if it is a Gradle daemon with no live connection to any process but this
         repository's and the Kotlin compile daemon. A daemon's command line names no repository; its
         loopback connections to its clients and workers do. Any other holder - a daemon serving another project, the Kotlin
         daemon, an IDE, an editor - is named and left alone, and the exit code is 1: that is a repair
         for a person.

    Never `gradlew --stop`, never a daemon that is not holding this repository's file.

.EXAMPLE
    powershell -NoProfile -File .harness/loop/bin/foreman-stop-gradle.ps1
.EXAMPLE
    powershell -NoProfile -File .harness/loop/bin/foreman-stop-gradle.ps1 -Path core/build/intermediates/runtime_library_classes_jar/debug/bundleLibRuntimeToJarDebug/classes.jar
#>
param([string]$Path)

. (Join-Path $PSScriptRoot "recovery-common.ps1")

$repoRoot = Get-RepoRoot
# The trailing separator is load-bearing: D:\Repo must not match a sibling worktree D:\Repo-wt.
$root = $repoRoot.TrimEnd('\', '/') + '\'

function Get-Processes {
    return @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine })
}

function Test-IsJava($p) { return $p.Name -match '^javaw?\.exe$' }

# Git Bash's gradlew hands the JVM mixed paths (D:/Repo/gradle/...); gradlew.bat hands it D:\Repo\...
function Get-NormalCommand($p) { return ($p.CommandLine -replace '/', '\') }

function Test-IsRepoGradle($p) {
    if (-not (Test-IsJava $p)) { return $false }
    $cmd = Get-NormalCommand $p
    if ($cmd.IndexOf($root + 'gradle\wrapper\gradle-wrapper.jar', [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
    return $cmd.IndexOf('-Dorg.gradle.internal.worker.tmpdir=' + $root, [StringComparison]::OrdinalIgnoreCase) -ge 0
}

function Test-IsDaemon($p) {
    return (Test-IsJava $p) -and $p.CommandLine.IndexOf('org.gradle.launcher.daemon.bootstrap.GradleDaemon', [StringComparison]::Ordinal) -ge 0
}

# Says whose process it is, which is what a person deciding whether to end it needs; the JVM options
# in front of that run to thousands of characters.
# The Kotlin compile daemon is a service a Gradle daemon calls, shared by every project on the
# machine; its connection says nothing about whom the Gradle daemon is building for. Measured
# 2026-12-08 on a clone of Foreman-Proving-Ground: the Gradle daemon the clone started had the Kotlin
# daemon it had spawned as its only peer, which, counted as another project, would have kept every
# Kotlin project's daemon from ever being stopped here.
function Test-IsKotlinDaemon($p) {
    return (Test-IsJava $p) -and $p.CommandLine.IndexOf('org.jetbrains.kotlin.daemon.KotlinCompileDaemon', [StringComparison]::Ordinal) -ge 0
}

function Format-Process($p) {
    $cmd = $p.CommandLine
    if ($cmd -match '(?i)([A-Za-z]:[\\/][^\s"]*?)[\\/]gradle[\\/]wrapper[\\/]gradle-wrapper\.jar') {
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

function Stop-One($p, [string]$why) {
    try {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop
        Wait-Process -Id $p.ProcessId -Timeout 15 -ErrorAction SilentlyContinue
        Write-Host "Stopped $why $(Format-Process $p)"
        return $true
    } catch {
        if (-not (Get-Process -Id $p.ProcessId -ErrorAction SilentlyContinue)) { return $true }  # already gone
        Write-Host "Could not stop $why $(Format-Process $p): $_"
        return $false
    }
}

# The processes at the other end of a process's loopback TCP connections. A Gradle daemon talks to its
# client and to its workers this way. -1 stands for a peer this side cannot name, which counts as
# somebody else's.
function Get-LoopbackPeers([int]$processId) {
    # Connections are told apart by address and port, never by State. Measured 2026-12-08 on the
    # owner's machine: of one live loopback connection, the client's half read Listen and the daemon's
    # half read blank, one second after both had read Established; a filter on Established then saw no
    # connection at all, and a daemon serving another project was stopped.
    $all = @(Get-NetTCPConnection -ErrorAction SilentlyContinue)
    $loopback = '^(127\.|::1$|::ffff:127\.)'
    $peers = @()
    foreach ($c in ($all | Where-Object { $_.OwningProcess -eq $processId -and $_.RemotePort -ne 0 -and $_.RemoteAddress -match $loopback })) {
        $other = $all | Where-Object { $_.LocalPort -eq $c.RemotePort -and $_.RemotePort -eq $c.LocalPort -and $_.LocalAddress -match $loopback } | Select-Object -First 1
        if (-not $other) { $peers += -1; continue }
        if ($other.OwningProcess -ne $processId) { $peers += [int]$other.OwningProcess }
    }
    return ,@($peers | Select-Object -Unique)
}

# Which processes hold a file open: the Restart Manager, the API Windows Installer uses to ask the same
# question. Read-only; it ends no process.
function Get-FileHolders([string]$file) {
    if (-not ('ForemanRestartManager' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class ForemanRestartManager {
    [StructLayout(LayoutKind.Sequential)]
    struct RM_UNIQUE_PROCESS { public int dwProcessId; public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime; }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct RM_PROCESS_INFO {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string strServiceShortName;
        public int ApplicationType;
        public uint AppStatus;
        public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)] public bool bRestartable;
    }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmStartSession(out uint handle, int flags, StringBuilder key);
    [DllImport("rstrtmgr.dll")]
    static extern int RmEndSession(uint handle);
    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmRegisterResources(uint handle, uint nFiles, string[] files, uint nApps, RM_UNIQUE_PROCESS[] apps, uint nServices, string[] services);
    [DllImport("rstrtmgr.dll")]
    static extern int RmGetList(uint handle, out uint needed, ref uint count, [In, Out] RM_PROCESS_INFO[] info, ref uint reasons);

    public static int[] Holders(string path) {
        uint handle;
        int rc = RmStartSession(out handle, 0, new StringBuilder(64));
        if (rc != 0) throw new InvalidOperationException("RmStartSession failed: " + rc);
        try {
            rc = RmRegisterResources(handle, 1, new string[] { path }, 0, null, 0, null);
            if (rc != 0) throw new InvalidOperationException("RmRegisterResources failed: " + rc);
            for (int attempt = 0; attempt < 5; attempt++) {
                uint needed = 0, count = 0, reasons = 0;
                rc = RmGetList(handle, out needed, ref count, null, ref reasons);
                if (rc == 0) return new int[0];
                if (rc != 234) throw new InvalidOperationException("RmGetList failed: " + rc);
                RM_PROCESS_INFO[] info = new RM_PROCESS_INFO[needed];
                count = needed;
                rc = RmGetList(handle, out needed, ref count, info, ref reasons);
                if (rc == 234) continue;  // the list grew between the two calls
                if (rc != 0) throw new InvalidOperationException("RmGetList failed: " + rc);
                List<int> ids = new List<int>();
                for (int i = 0; i < count; i++) ids.Add(info[i].Process.dwProcessId);
                return ids.ToArray();
            }
            throw new InvalidOperationException("RmGetList kept changing");
        } finally { RmEndSession(handle); }
    }
}
'@
    }
    return ,@([ForemanRestartManager]::Holders($file))
}

# --- Check -Path before anything is stopped, so a refusal stops nothing ---
$file = $null
if ($Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { Write-Error "No such file: $Path"; exit 1 }
    $file = (Resolve-Path -LiteralPath $Path).Path
    if (-not $file.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
        Write-Error "Refusing: $file is outside this repository ($repoRoot). Only a file of this repository's own build is freed here."
        exit 1
    }
}

# --- 1. This repository's own Gradle processes ---
$stoppedAny = $false
$ok = $true
foreach ($p in (Get-Processes | Where-Object { Test-IsRepoGradle $_ })) {
    $stoppedAny = $true
    if (-not (Stop-One $p "this repository's Gradle process")) { $ok = $false }
}
if (-not $stoppedAny) { Write-Host "No Gradle client or worker of this repository was running." }

if (-not $file) {
    if ($ok) { exit 0 } else { exit 1 }
}

# --- 2. Whatever still holds the file ---
# The daemon's half of a connection to a client just stopped lingers for a moment; let it go first.
if ($stoppedAny) { Start-Sleep -Seconds 2 }

# The live processes, by id, as of now.
function Get-ProcessTable {
    $t = @{}
    foreach ($p in (Get-Processes)) { $t[[int]$p.ProcessId] = $p }
    return $t
}

# Whom a daemon serves besides this repository, read three times: one reading that shows another
# process is enough to leave the daemon alone. A peer that has exited serves nothing, nor does the
# Kotlin compile daemon; a peer this side cannot name counts as another project's. The direction of a
# connection tells nothing: measured the same day, the Kotlin daemon and the client both connect to a
# port the Gradle daemon listens on, and the daemon connects out to its test worker.
function Get-ForeignPeers([int]$daemonId) {
    $found = @{}
    for ($k = 0; $k -lt 3; $k++) {
        if ($k -gt 0) { Start-Sleep -Milliseconds 400 }
        $table = Get-ProcessTable
        $peers = Get-LoopbackPeers $daemonId
        foreach ($peer in @($peers)) {
            if ($peer -eq -1) { $found['-1'] = 'an unnamed process'; continue }
            $q = $table[[int]$peer]
            if (-not $q -or (Test-IsRepoGradle $q) -or (Test-IsKotlinDaemon $q)) { continue }
            $found["$peer"] = Format-Process $q
        }
    }
    return ,@($found.Values)
}

# Each holder is judged once. A daemon found serving another project stays refused for the rest of this
# call, however a later reading looks: the check exists to never stop it, not to stop it eventually.
$verdicts = @{}
$deadline = (Get-Date).AddSeconds(15)
while ($true) {
    $listed = Get-FileHolders $file
    $holders = @(@($listed) | Where-Object { $_ -ne $PID })
    if ($holders.Count -eq 0) { Write-Host "Released: $file"; exit 0 }

    $table = Get-ProcessTable
    foreach ($id in $holders) {
        $p = $table[[int]$id]
        if (-not $p -or $verdicts.ContainsKey([int]$id)) { continue }
        if (Test-IsRepoGradle $p) {
            $verdicts[[int]$id] = if (Stop-One $p "this repository's Gradle process") { '' } else { "$(Format-Process $p) (could not be stopped)" }
        } elseif (-not (Test-IsDaemon $p)) {
            $verdicts[[int]$id] = "$(Format-Process $p) (not a Gradle process)"
        } else {
            $foreign = Get-ForeignPeers ([int]$id)
            if (@($foreign).Count -gt 0) {
                $verdicts[[int]$id] = "$(Format-Process $p) (a Gradle daemon also serving: $(@($foreign) -join '; '))"
            } else {
                $verdicts[[int]$id] = if (Stop-One $p "the Gradle daemon holding this repository's file") { '' } else { "$(Format-Process $p) (could not be stopped)" }
            }
        }
    }
    # Waiting longer changes nothing once every holder left is one this call refused.
    if (@($holders | Where-Object { $table.ContainsKey([int]$_) -and -not $verdicts[[int]$_] }).Count -eq 0 -and
        @($holders | Where-Object { $verdicts[[int]$_] }).Count -gt 0) { break }
    if ((Get-Date) -ge $deadline) { break }
    Start-Sleep -Milliseconds 500
}

$listed = Get-FileHolders $file
if (@(@($listed) | Where-Object { $_ -ne $PID }).Count -eq 0) { Write-Host "Released: $file"; exit 0 }
Write-Host "Still held: $file"
foreach ($r in ($verdicts.Values | Where-Object { $_ })) { Write-Host "  left running: $r" }
Write-Host "A person has to end these, or close the program holding the file; never gradlew --stop."
exit 1
