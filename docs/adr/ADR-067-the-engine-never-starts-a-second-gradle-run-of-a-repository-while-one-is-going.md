# The engine never starts a second Gradle run of a repository while one is going, and Workers compile one at a time

On 2026-12-01 the Photo-Edit-Toolbox P6 run measured its suites before a change. At 14:47:15Z the
engine wrote `/tmp/time.sh`, a script holding `timeout 1500 ./gradlew :core:cleanTestDebugUnitTest …
--no-build-cache`, and started it with `(/tmp/time.sh t001-before-1; /tmp/time.sh t001-before-2) >
/dev/null 2>&1 &` inside a background call. The shell returned at once, so the CLI reported the task
**completed** after 0.7 s while Gradle ran on. The engine checked with `ps aux | grep -c gradle` and
read `0`, because Git Bash's `ps` does not list Windows JVMs. At 14:47:30Z, 15.2 s after the first
start, it started `/tmp/time.sh t001-before-1; /tmp/time.sh t001-before-2` again. Both runs wrote the same
`build/`, both died with `java.io.EOFException`, after 22 min 13 s and 19 min 35 s, and the
measurement was done a third time from 15:10.

It was not the only one. On 2026-11-19 a suite that had passed the 600 s limit was moved to the background,
the engine stopped only the loop that was polling it, and started the same suite at 09:59:03:
`EOFException`, `BUILD FAILED in 21m 30s`, and the next run failed in 5 s until `core/build/test-results` was
deleted. In five more places the engine started Gradle 1 to 4 s after a `TaskStop` of a Gradle run, which
ends the shell and not the client (ADR-063).

The failure was reproduced on a clone of Foreman-Proving-Ground: two `./gradlew :app:testDebugUnitTest
--rerun` started 3 s apart, and the second failed with `Unable to delete directory
'…\test-results\testDebugUnitTest\binary'`. Started 15 s apart, the same two passed. `EOFException`
itself did not reproduce; that the two runs overwrite each other's binary test results is the likely cause, not a
measured one.

## A hook refuses the second start

`bin/foreman-gradle-guard.ps1` is a third `PreToolUse` hook on `Bash`, in both Run Modes. When the command
starts Gradle in this repository and a Gradle run of this repository is going, it exits 2 and names the
process: PID, start time, age, tasks, and the two ways on (wait for it, or end it with
`foreman-stop-gradle.ps1` if it is a run of the engine's own). It also refuses one command that starts two
runs at once (`./gradlew a & ./gradlew b`).

**It reads scripts, because the field command did not contain the word Gradle.** The second call of P6 is
`/tmp/time.sh t001-before-1; …`. The guard follows a `.sh` or `.bash` file, `bash -c`, `source`, a shell
function, a subshell, `$( )` and Foreman's own Gradle wrappers, and a script written by heredoc earlier in
the same command. It reads with the same code as the Android guard (ADR-048), now in `bin/bash-common.ps1`.
A commit message, a `grep`, an `echo` or `./gradlew --version` is not a start. Replayed over the 2,406
commands of the two toolbox folders that pass its first test, it found 905 starts, 18 of them with no `gradlew` in
the text; the 169 commands that name `gradlew` and were not counted as starts were read by eye and none
of them was one.

**"Going" is a process, not a task state.** A run is the client JVM holding this repository's
`gradle-wrapper.jar`, or a test worker whose temporary directory is in this repository: the same test
ADR-063's stop wrapper uses, now shared in `bin/gradle-common.ps1`. A daemon's command line names no repository,
so a daemon is never a reason to refuse. A worker with no client gets 3 s to go away. Another project's
run is not a reason either, nor a worktree whose path starts with the same letters.

Sharing that test exposed a defect in it. The current `gradlew.bat` starts its client with
`-jar "<repo>\\gradle\wrapper\gradle-wrapper.jar"`, with two backslashes, so ADR-063's wrapper never
recognised a client started through `gradlew.bat`, which is how `foreman-compile.ps1` and
`foreman-record-baselines.ps1` start every one. Both now compare paths with repeated separators collapsed.

**The moment before the client exists is covered by a claim.** Hooks of two background calls can both run
before either client is visible. The guard opens one claim file per repository in `%TEMP%` exclusively and
writes the time in it. A second start that finds a claim younger than 8 s waits for a client to appear and is refused
if one does; if none does it goes ahead. A claim alone never refuses, so a stale one costs nothing and a
fresh one whose command never started Gradle costs at most 8 s.

**It fails open.** Broken input, an unreadable command, a missing shared file or a failed process
listing lets the command through. The loss it prevents is twenty minutes of a run; a guard that refuses every Gradle
call because it broke would cost the whole run. The Android guard goes on failing closed.

It costs a median 318 ms on a Bash call that has nothing to do with Gradle, of which 192 ms is PowerShell
starting, and 751 ms on one that starts Gradle (15 calls each, 2026-12-17).

## Workers compile one at a time

ADR-044 accepted parallel Workers compiling the same repository because "Gradle serialises builds of one project
by its own lock, so they wait for each other rather than conflict". That is not what happens. In the two
toolbox folders, 42 of 848 Worker compiles overlapped another's: 10 of them failed (24%), against 100 of the
806 that ran alone (12%). Three failures carry the message `Storage for […] is already registered`,
which is a clash and not an error in the code; all three overlapped.

Measured on the clone with three `foreman-compile.ps1` at once after touching three source files, 4 of 8
rounds had failures and 9 of 24 compiles failed, on code that compiles: `NoSuchFileException` in
`kspCaches`, `already registered`, and once `Unresolved reference 'MainActivity'`, which a Worker would
set out to fix. The wrapper now takes a named mutex per repository around its Gradle call, waits at most
360 s for it, and goes ahead without it after that. With it, 8 of 8 rounds passed, 24 of 24 compiles, and each round ended in
29 to 70 s; without it, rounds took 37 to 95 s.

## Considered Options

- **A sentence in `POLICIES.md`: check for a running Gradle before starting one** — rejected: the engine did
  check, with `ps`, and the check answered `0`. A rule enforced by a script is a rule, a rule living only in a
  prompt is a wish (ADR-002).
- **Read only the text of the command** — rejected: it misses the one event that earned the guard.
- **Ask `./gradlew --status` for a busy daemon** — rejected: it lists every project's daemons of that Gradle
  version and names no project, so another repository's build would refuse this one's. It also takes seconds.
- **A lock file held for the length of the run** — the closest call. It would cover a plain `gradle` and a
  build through the Tooling API. Rejected because a hook ends before the command starts: something else
  would have to hold and release the lock, every Gradle call would have to go through a wrapper, and a lock left by a
  killed run would refuse the next one. The process itself is the lock that cannot go stale.
- **Stop the running build and let the new one through** — rejected: the run that is going may be minutes
  from its result, and may be a person's.
- **Make the second call wait in the hook until the first run ends** — rejected: the suites here take up to 20
  minutes, the engine would pay for a silent wait, and in P6 the second run was not wanted at all.
- **Count only the client and not the worker** — rejected: a test run started from Android Studio or a plain
  `gradle` shows no wrapper client, and its worker is the process that holds the files.
- **Put the Gradle guard on subagents too** — rejected: a subagent can run only the compile check, which now
  takes its turn. Refusing a Worker because its sibling compiles would send it back with nothing to do.
- **Give every Worker its own project cache and build directory** — rejected: a first compile would be
  cold for each, longer than the wait it replaces.

## Consequences

- A person's own `./gradlew` in a terminal makes the engine wait. The message says to only wait when the
  engine did not start the run.
- A command that first runs `foreman-stop-gradle.ps1`, or first loops on `sleep` until something is true,
  is let through without the process check, because the state it will meet is not the state at the hook.
- ADR-044's sentence about Gradle's own lock is replaced by this record; its decision stands.
- `bash-common.ps1` and `gradle-common.ps1` are required by the guards and the stop wrapper. `/foreman`
  copies the whole of `bin/`, and the Android guard refuses with a reinstall message if its file is missing.
- **Not solved: the Runtime's own verification commands.** `foreman-verify-commands.ps1` (ADR-066) is
  started by the Runtime, so no hook sees it, and a client detached in the Iteration before can still be going when it
  starts. A clash there reads as a `FAIL`: it blocks `DONE` and is run again on the next pass, so it can cost an
  Iteration and cannot pass anything wrongly. It has not been seen in a run. The first time it is, the
  Runtime should wait for this repository's client before it starts.
- **Not solved: what has no recognisable process or text.** A plain `gradle` or an Android Studio build
  without a test worker, a script behind a variable (`"$S/run.sh"`), a Python launcher, a script with no
  known extension, and a start delayed behind `sleep` by more than 8 s are not seen.
- **Not solved: a Worker's compile against a Gradle run the engine left in the background.** The mutex orders
  compiles among themselves only.
- A Worker that waits for its siblings' compiles needs a long Bash timeout. `loop-worker.md` already tells it to pass
  600 s, and it does: 1,570 of 1,570 Worker compiles in the toolbox's transcripts carry it. A hook that enforced it
  was written for this change and removed, since no compile would have been different.

## Proven on the Proving Ground, 2026-12-17

A run of three independent helpers, one Worker each (branch `test/one-gradle-and-rounds-067`, run branch
`loop/three-text-helpers`, `DONE` with 11 of 11 criteria). Two Workers' compiles overlapped, started 5 s apart
(08:20:05-08:20:16 and 08:20:10-08:20:20 UTC), and both passed. No Gradle run of the engine was refused, and none needed
to be.

The guard itself was met by a real `claude` 2.1.351 on that clone: told to start `time.sh a` in the background and
`time.sh b` straight after, it was refused the second with the first one's PID, waited until `tasklist` no longer
listed it, ran the script again and got exit 0.
