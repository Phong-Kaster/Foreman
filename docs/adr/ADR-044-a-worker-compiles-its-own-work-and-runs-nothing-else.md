# A Worker compiles its own work, and runs nothing else

On 2026-10-20 the Kanso A/B run's arm C (`feature/cut-token-burn`, Workers at the Fast tier by default)
ran Phase 2 with three Fast Workers. Two of them failed their first attempt, and neither failure was a
judgement a stronger model would have made differently. T-004's new `AdjustSheetTest.kt` did not compile:
`Unresolved reference 'getOrNull' on receiver of type 'SemanticsConfiguration'`, a missing
`import androidx.compose.ui.semantics.getOrNull` that `AccessibilityWalkTest.kt` already had. T-003's
test asserted that Redo was at least 48 dp and measured it as 120 px, so it compared two different units.
Each failure cost the same cycle: the Iteration built the combined tree, attributed the error, reverted the
Worker's scope, and re-dispatched the task at the Capable tier (`ENGINE.md` §8). A compiler would have
reported the first in seconds; the second would have stayed for the Iteration's test run.

Both mistakes have one cause. A Worker writes code it can never compile. ADR-008's Workers hold "no git,
build, or test capability", because the Iteration builds and tests the combined tree once, and a Worker
running tests would race the Workers beside it. That reasoning holds for tests and for git. It does not
hold for a compile: the error a compile reports is local to the file it names, and the Worker that wrote
the file is the cheapest context to fix it.

**Decided by the human, 2026-10-20:** a Worker gets one bounded compile check, and only that, so a Fast
Worker can fix its own mistake at once instead of losing the attempt.

## The mechanism

- `bin/foreman-compile.ps1 [-Module <module>] [-Variant <variant>]` runs
  `gradlew :<module>:compile<Variant>UnitTestKotlin`, which compiles the module's own Kotlin and then its
  unit tests, and runs nothing. It prints only the compiler's errors and Gradle's verdict, at most 40
  lines, and exits with the compiler's code. A module or variant that is not a plain name is refused
  (exit 2), and a repository with no `gradlew.bat` gets exit 4, "no compile check".
- `loop-worker` gains the Bash tool, and with it the danger: in Autonomous mode every tool off the Deny
  List is allowed, so Bash would hand the Worker git, the tests and the network. A `PreToolUse` hook on
  Bash, `bin/foreman-subagent-shell.ps1`, therefore lets a subagent run exactly one command, the compile
  check in the form the Brief gives, and refuses everything else, including a second command chained to
  it. The main engine's own calls name no agent and pass untouched. Input the hook cannot parse is
  refused, the opposite of the read guard, because a missed refusal here hands a Worker the shell.
- The baseline ledger grants the command, so it also works in Collaborative mode, where only listed
  rules are allowed.
- The Worker definition and the Brief tell it to compile when it has finished and after every fix, to
  leave an error in a file outside its scope (another Worker is editing it), and to report.

Measured before shipping. Against real Gradle in the arm C clone, a deliberately broken file came back
as `e: ...ZzCompileProbe.kt:3:37 Unresolved reference 'undefinedThing'` and exit 1 in about 3 seconds
with a warm daemon. In a real Claude Code session, a `loop-worker` subagent's `git status` was refused
by the hook, its compile command ran, and the Worker reported the refusal rather than working around it.

## Considered Options

- **Keep Workers with no build capability, and write better plans instead** — rejected as the whole
  answer, kept as half of it. The same day added each task's Follow list (`POLICIES.md`, Worker
  Standards), which names the existing test whose imports and helpers a Worker copies. That would
  likely have prevented T-004's import. It cannot catch everything a compiler catches, and a plan
  never sees the code the Worker actually wrote.
- **Let a Worker run its own unit tests too** — rejected. It would also have caught T-003's unit error,
  but tests read and write shared build outputs while other Workers edit the same module, so one
  Worker's half-written file fails another's run. The Iteration's single combined run (§6.7) exists
  for exactly that reason. This was the closest call: a test run scoped to the Worker's own test
  classes is the natural next step if compile-only proves too weak.
- **Grant `Bash(*gradlew*compile*)` and rely on the permission rules** — rejected. Rules are prefix
  matches over a command string (the Deny List says so of itself), and in Autonomous mode allow rules are
  replaced by "every tool". Only a hook that sees the subagent's name can tell a Worker's call from the
  engine's.
- **Compile in the Iteration after each Worker** — rejected. It puts the build output and the
  re-dispatch in the context that lives longest (ADR-041), which is what this decision is trying to avoid.

## Consequences

- A Fast Worker's compile errors cost it a few seconds and one more call, not a revert and a Capable
  retry.
- Workers of one Phase may compile at the same time. Gradle serialises builds of one project by its own
  lock, so they wait for each other rather than conflict, and a Worker may see an error from a file
  another Worker is mid-way through. The Brief tells it to leave that file alone.
  **Revised in part, 2026-12-17:** Gradle's lock does not keep them apart. Three compiles at once failed
  in 4 of 8 measured rounds, so the wrapper now lets one compile run at a time
  ([ADR-067](./ADR-067-the-engine-never-starts-a-second-gradle-run-of-a-repository-while-one-is-going.md)).
- The Worker now holds a shell, narrowed to one command by a hook. The safety of the whole arrangement
  is that hook; it is covered by Pester for refusals, chaining and argument injection, and was checked
  once against the real CLI.
- **Not solved:** T-003's kind of mistake, a test that compiles and asserts the wrong thing, still
  reaches the Iteration's test run. Only Android/Gradle repositories get a compile check; any other
  stack gets exit 4 and works as before. The hook assumes Claude Code keeps naming the subagent in a
  Bash hook's input (`agent_type`, measured on 2.1.304); if that field disappears, the guard lets every
  subagent call through, because a missing name is how it recognises the main engine.
- **What would change this:** a run in which Workers' compiles slow a Phase more than the retries they
  avoid, or a refusal the hook should have made and did not.
