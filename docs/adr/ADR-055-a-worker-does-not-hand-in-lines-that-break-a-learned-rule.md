# A Worker does not hand in lines that break a learned rule

[ADR-052](./ADR-052-a-worker-is-dispatched-only-with-a-complete-brief-and-its-compile-step-runs-the-learned-checks.md)
made the Worker's compile step run Foreman-Knowledge's learned checks, so a trailing lambda or a missing
`@author` fails the step the way a compile error does. It did not make the Worker act on it. The
Foreman-Proving-Ground music run (2026-11-16, `loop/music-player-screen`) had 1 task in 5 right on its
first attempt. Its Dreaming Pass (Proving Ground PR #4) put the retries down to rules the Workers already
had: T-001 and T-002 each needed another Worker for trailing lambdas, with the rule in their Briefs
(`ignored`), and T-001 went back from the Phase 1 review for `"Play"`, `"Pause"` and `"Previous"` written
in Kotlin with no German translation, which no check could see.

Two failures, two changes.

**A Worker cannot report while a learned check fails on a file it wrote.** `bin/foreman-handin-guard.ps1`
is a `SubagentStop` hook. When a `loop-worker` stops, it runs `knowledge.py check` and keeps only the
violations in files that Worker wrote itself, read from its own transcript's `Write` and `Edit` calls, so a
line another Worker is writing at the same moment is never this one's to fix. If any remain, it answers
`{"decision": "block", "reason": …}` with the lines, and the Worker fixes them and compiles again before
it reports. At most three refusals per Worker, so a rule it cannot satisfy (a false alarm, a line it may not
change) never holds the Phase; after the third it reports, and the Iteration's build and the Reviewer see
what is left, as before. Without Foreman-Knowledge's port, every stop goes through.

**The text rule became a check.** Foreman-Knowledge gained two checks: `hardcoded_ui_string` (words a
person reads given as a string literal inside a `@Composable` function: `Text("Play")`,
`contentDescription = "Close"`, `val playLabel = if (playing) "Pause" else "Play"`; never in a preview,
a test or file-level sample data) on the new organisation entry `ui/no-hardcoded-user-facing-text`, and
`string_in_every_locale` (a string added to `res/values/strings.xml` that a `values-<locale>/strings.xml`
beside it lacks) on the existing `build/translatable-string-in-every-locale`. Both run at the compile step
and so at hand-in. Measured before shipping: the T-001 version of `MusicFragment.kt` (`b9fc680`) gives
3 lines, Kanso's `app/src` 0, and the Proving Ground's skeleton 5, each a real hardcoded label.

## Considered Options

- **A stronger line in the Worker's prompt** — rejected: the rule was already in every Brief, and the run is
  the measurement of what a prompt does. A rule enforced by a script is a rule (ADR-002).
- **Have the Iteration re-run the checks after the Phase and re-dispatch** — what happened in the music
  run, at the cost of a Worker per retry. The hook moves the same fix into the Worker that wrote the line,
  while it still holds the context.
- **Exit code 2 from the hook, as the Brief guard refuses a dispatch** — tried first and rejected:
  measured on Claude Code 2.1.325, a `SubagentStop` hook's exit 2 with the reason on stderr let the subagent
  stop; the JSON `decision: block` sent it back, and its next stop carried `stop_hook_active: true`.
- **Check every violation in the tree, not only the Worker's files** — rejected: Workers of one Phase write
  at the same time, and one would be held for another's line.
- **Refuse without a limit** — rejected: a false alarm would then stop the whole Phase, which costs more
  than one unfixed line the Reviewer still sees.

## Consequences

- `run.ps1` writes a `SubagentStop` hook into the compiled settings in both Run Modes; the Pester suite
  covers the refusal, another Worker's lines, the three-refusal limit, another agent, a missing port and the
  wiring. Proven with a real `claude -p`: a Haiku `loop-worker` that wrote `numbers.forEach { println(it) }`
  was sent back once and reported `numbers.forEach(action = { println(it) })`.
- `agents/loop-worker.md` tells the Worker the check runs again when it stops.
- **Not solved:** a Worker that does not run the compile step at all meets the check only at hand-in, with
  no compiler output; the hook names the lines and asks it to compile.
- **Not solved:** the refusal count lives in `%TEMP%` per agent id and is never cleaned; the files are a few
  bytes each.
- **Open:** whether the first-attempt rate rises. The next Proving Ground run measures it against the music
  run's 1 in 5.

**What would change this.** A run where the hook refuses a Worker three times for a line that is right, which
would mean the check needs narrowing, not the hook; or a Claude Code release that changes what a
`SubagentStop` hook's output does, which the wiring test would not catch and a real run would.
