# A Gradle build the engine stopped is ended by a wrapper that stops only what serves this repository

Photo-Edit-Toolbox's P5 run, 2026-12-01 (finding 88 in
[`2026-11-17-photo-edit-toolbox-run-findings.md`](../proposals/2026-11-17-photo-edit-toolbox-run-findings.md)):
Iteration 11 started the full `:core` + `:sample` test run at 10:45:20 and ended its own shell with
`TaskStop` at 10:47:30. That ended the Bash task and nothing it had started. The `sh ./gradlew` client
(PID 24416), its wrapper JVM (20156) and the test worker of the Gradle 9.6.0 daemon (2924) were still
alive at 11:05, holding
`core/build/intermediates/runtime_library_classes_jar/debug/bundleLibRuntimeToJarDebug/classes.jar`.
From 10:58 every `./gradlew` failed in 2 seconds with `FileSystemException … being used by another
process`. The engine tried `./gradlew --stop`, which ADR-037 denies because it stops every daemon of
that Gradle version on the machine, waited two minutes, and reported `FAILED` at 11:01: "Human repair
needed: end the stale java/gradle process". The supervisor killed the toolbox's Gradle 9.6.0 processes
by PID, leaving the other projects' 9.1 and 9.3.1 daemons alone, and the relaunched run passed the
suite at 11:23. One Iteration and about 25 minutes were lost, and an Autonomous run needed a person.

The same thing was reproduced on 2026-12-08 on a clone of Foreman-Proving-Ground's `main`
(`7f5ec63`). `./gradlew testDebugUnitTest` was started from Git Bash. Once its test worker was up, only
the outermost shell was stopped, which is what `TaskStop` does. Eight seconds later the inner `bash`,
the wrapper JVM and the test worker were all still alive. With the client gone, the Restart Manager
reported the Gradle 9.1.0 daemon still holding
`app/build/intermediates/compile_app_classes_jar/debug/bundleDebugClassesToCompileJar/classes.jar`,
and the test worker holding `R.jar` and the runtime classes jar.

## The decision

`bin/foreman-stop-gradle.ps1` does what the supervisor did, and refuses where the supervisor would have
had to look first.

1. **Always**, it stops every wrapper JVM and every Gradle worker whose command line names this
   repository: `<repo>/gradle/wrapper/gradle-wrapper.jar` for a client (Git Bash's `gradlew` writes it
   with forward slashes, `gradlew.bat` with backslashes), `-Dorg.gradle.internal.worker.tmpdir=<repo>\`
   for a worker. The repository root is matched with a trailing separator, so `D:\Repo` never matches a
   sibling worktree `D:\Repo-wt`. The `sh ./gradlew` parent exits by itself once its JVM is gone,
   measured on the clone.
2. **With `-Path <file>`**, which must be inside the repository, it asks the Windows Restart Manager
   (`rstrtmgr.dll`, read-only, the API Windows Installer uses for the same question) which processes
   hold that file. A holder that is this repository's client or worker is stopped. A holder that is a
   Gradle daemon is stopped only if, across three readings, none of its loopback connections leads to
   a process other than this repository's own or the Kotlin compile daemon. Any other holder, such as a
   daemon serving another project, an IDE or an editor, is named with whose process it is, left
   running, and the wrapper exits 1.

A daemon's command line names no repository, so its connections are the only evidence of whom it is
building for. Three measurements on the owner's machine on 2026-12-08 shaped how they are read:

- **`State` is not trusted.** Of one live loopback connection between two fake processes, the
  client's half read `Listen` and the daemon's half read blank, one second after both had read
  `Established`. The first version filtered on `Established`. In 7 of 41 rounds of that test,
  it then saw no connection and stopped a daemon that was serving another project.
  Connections are now told apart by address and port alone. A daemon judged to serve another project
  stays refused for the rest of the call: the first version re-judged every half second for twenty
  seconds, so a single bad reading out of forty was enough to stop the daemon.
- **The Kotlin compile daemon is not a client.** The Gradle daemon the clone started had only one
  peer, the Kotlin daemon it had spawned. Counted as another project, it would have kept every Kotlin
  project's daemon, the toolbox's included, from ever being stopped. The Kotlin daemon is shared by
  every project and says nothing about whom the Gradle daemon is building for.
- **The direction of a connection says nothing either.** Sampled every half second through a real
  build, the client and the Kotlin daemon both connect to a port the Gradle daemon listens on, and the
  daemon connects out to its test worker. Neither side of the line falls where a rule would need it
  to.

`POLICIES.md` gains one line in the Retry and Abandonment Policy, earned by finding 88. It names the
error, says to run the wrapper after stopping a Gradle run and on that error, and forbids `--stop` and
killing a Java process by PID by hand. If the wrapper exits 1, the run reports `FAILED` and names the
processes the wrapper named. `baseline.json` grants the wrapper permanently, so Collaborative mode
has it too. Autonomous mode already allows it.

## Considered Options

- **Let the engine `taskkill` the processes itself.** Rejected: in Autonomous mode nothing stops it,
  and this is exactly the choice the supervisor made by hand only after reading which Gradle version
  each daemon ran. An engine that reads "the java process holding the file" and ends the daemon serving
  another project has broken ADR-037's rule that nothing other projects share is touched.
- **End every daemon of the repository's Gradle version.** Rejected: that is `--stop` with extra
  steps. Measured on 2026-12-08, the machine had two Gradle 9.1.0 daemons, the clone's and another
  project's on a different JDK. A rule by version would have ended both.
- **Have the Runtime stop the repository's Gradle processes between Iterations.** Not done now. It
  would not have saved P5. That Iteration hit the lock within itself and reported `FAILED`, and
  `run.ps1` ends the run on `FAILED`. The case it would cover, an Iteration cut by the 90-minute bound
  while a build runs, has not yet been seen to leave a lock behind. It needs no new mechanism if it
  ever does: the Runtime would call the same script. This was the closest call.
- **Find the holder with `handle.exe` (Sysinternals).** Rejected: it is not on every machine, it asks
  for a licence prompt the first time, and the Restart Manager answers the same question with no
  install.
- **Judge a daemon by the direction of its connections** (count only connections into a port it
  listens on). Rejected on measurement, above.

## Consequences

- A Gradle run the engine abandons no longer needs a person when only this repository's processes
  hold its outputs. On the clone, the wrapper freed `R.jar` held by the test worker and `classes.jar`
  held by the daemon, and each could then be opened for writing. Every JVM that predated the test,
  including another project's Gradle 9.1.0 daemon and a 9.3.1 daemon running another project's tests,
  was still alive afterwards.
- A daemon that holds this repository's file while it serves another project is still a person's
  repair, but now the person is told which daemon it is and which project it serves.
- Stopping a Gradle daemon costs the next build its warm-up, tens of seconds. The wrapper only stops a
  daemon that is holding a file of this repository's build.
- The Pester suite covers the wrapper with fake processes: a copy of `powershell.exe` named
  `java.exe`, whose command line carries the client, worker or daemon marker. One fake holds the file,
  and another fake listens on loopback for a daemon "serving another project". The repository's
  client and worker are stopped. A sibling worktree's client and another project's worker survive. A
  daemon with no client is stopped. A daemon with another project's client survives and is named. A
  non-Gradle holder is named. A path outside the repository is refused before anything stops.
- **Open:** the wrapper is Windows-only, like `run.ps1`. A `run.sh` would need its own way to find
  the holder of a file (`lsof`, `fuser`).
- **Open:** a peer that cannot be named counts as another project's, which is the safe direction. If
  the connection table loses a live peer row often enough, a daemon of this repository alone will be
  refused and handed to a person. In 40 rounds after the fix, the daemon serving another project
  was kept and its client named every time, but that was measured only on the owner's machine.
- **Open:** the line in `POLICIES.md` relies on the engine noticing the error and calling the
  wrapper. Not yet seen in a real run: nothing makes the engine call it, and a run that ignores the
  line fails exactly as P5 did.
