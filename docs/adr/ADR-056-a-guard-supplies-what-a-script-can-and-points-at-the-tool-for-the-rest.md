# A guard supplies what a script can, and points at the tool for the rest

> **Revised in part, 2026-12-07, by [ADR-062](./ADR-062-knowledge-is-kept-by-topic-a-lesson-states-only-its-rule-and-the-runtime-recalls-it-for-every-worker.md):** recall was the one thing left that the guard refused
> for rather than supplied, "because recall needs the task's Declared File Scope, which the guard cannot
> know". It can: the scope is a section of the Brief, readable in 837 of 889 recorded toolbox Briefs. The
> guard now supplies recall too.

The Photo-Edit-Toolbox roadmap ran nine Autonomous runs (P0 to PAD-fix, `D:\Astronex\Photo-Edit-Toolbox`,
`loop/p0` … `loop/pad-fix`, 2026-11-17 to 2026-11-26). Every Dreaming report of those runs named the same three
guards again, and the findings file kept for later
([docs/proposals/2026-11-17-photo-edit-toolbox-run-findings.md](../proposals/2026-11-17-photo-edit-toolbox-run-findings.md), items 7, 8, 10, 19, 28, 31, 35–37, 41, 42,
52, 54, 55, 66, 74) said each time that the guards were right and the engine kept walking into them. Read
from the 698 transcripts of that project on 2026-11-27, with each refusal counted once by its tool call:

- **The Brief guard** ([ADR-052](./ADR-052-a-worker-is-dispatched-only-with-a-complete-brief-and-its-compile-step-runs-the-learned-checks.md))
  refused 182 Worker dispatches: 153 for a cited criterion's Proof not quoted verbatim, 62 for a Constraint
  not pasted verbatim, 3 for a missing Recalled knowledge section (one refusal can name several). Every one
  of those refusals already quoted the text the Brief lacked, and the engine's next call pasted it back. A
  refusal there checked nothing a person would want checked; it was a round trip that copied text from the
  hook's stderr into the next prompt.
- **The subagent shell guard** ([ADR-044](./ADR-044-a-worker-compiles-its-own-work-and-runs-nothing-else.md))
  refused 128 Worker commands. The Dreaming reports summarised them as "Workers chained commands onto
  `foreman-compile.ps1`", and that turned out to be wrong: only 4 did (a `cd` before it, a `| tail` after
  it). The other 124 used the shell to look at or change files — commands opening with `cd … &&` (46), `ls`
  (17), `wc` (16), PowerShell one-liners such as `Select-String` (11), `grep` (10), `echo` (10), `sed` (6),
  `cat` (5) — all of which the Worker's own Glob, Grep, Read, Edit and Write already do. The refusal named
  the one command allowed, but not what to use instead, so the Worker often tried a second shell form.
- **The read guard** ([ADR-040](./ADR-040-a-subagent-reads-only-what-its-role-was-given-and-knowledge-is-read-in-parts.md))
  refused 141 whole reads of files over 24 KB, 132 of them by a subagent: Kotlin sources
  (`NoseBridgeWarp.kt` 11 times, `RatioHeadWarp.kt` 8), `POLICIES.md` and `PROJECT.md` 7 times each, and a
  Reviewer's `p3-diff.patch` 7 times. The refusal gave the line count and said "Grep, then Read with offset
  and limit"; the subagent's next call was a Grep, or a `wc -l` the shell guard then refused as well.

None of the three is loosened. Each changes what happens after it fires.

## What was decided

**The Brief guard completes the Brief where a script can.** A Constraint `knowledge.py constraints` prints,
or the Proof of a criterion the Brief cites, that the Brief lacks is appended to it verbatim — the
Constraints as the port printed them, the Proofs as `- DoD N Proof: …` — under headings of their own that
say the Runtime added them, and the dispatch goes ahead. The hook returns the completed prompt as
`updatedInput` with no permission decision, so the call still passes every permission rule, the way the read
guard already rewrites a repository-wide Grep. Measured before relying on it, on Claude Code 2.1.332: a
`PreToolUse` hook on `Agent` that returned `updatedInput` with text appended to `prompt` delivered that text
to the subagent (the subagent transcript's first user message carried the hook's marker). Only a missing or
empty Recalled knowledge section is still refused: recall needs the task's Declared File Scope, which the
guard cannot know, and ADR-051 wants the engine to add the entries whose kind-of-task trigger fits. That
refusal says the Constraints and Proofs it also lacked will be added on the next dispatch.

**The shell guard's refusal names the tool for the job.** It still refuses every command but the compile
check, alone. The refusal now reads the command's first word, after any leading `cd …&&` and inside a
`powershell -Command "…"`, and adds one line: Glob for `ls`/`dir`/`Get-ChildItem`, Grep for
`grep`/`rg`/`Select-String`, Grep with pattern `^` and output_mode `count` for `wc`/`Measure-Object`/`Get-Item`,
Read with offset and limit for `cat`/`head`/`tail`, Edit or Write for `sed`/`awk`/`python`/`perl`, "say it in
your report" for `echo`. A compile check wrapped in anything is told it needs no `cd`, `2>&1` or `| tail`:
its output is already the first 40 lines and ends with a pass-or-fail line. `loop-worker.md` rule 2 now
carries the same mapping, so the first attempt can be the right one.

**The read guard's refusal carries the file's outline.** For a Markdown file its headings to level four,
for a patch its `diff --git` lines, for source in the common languages its declarations (functions,
classes, objects, interfaces, records; for PowerShell `function`, `Describe`, `Context`, `It`), each with its
line number, at most 60 and then "… N more; Grep for the rest". The next call can Read the range it needs
without a search first. A file with nothing to outline gets the refusal as before.

## Considered Options

- **Keep refusing, and make the message more insistent** — rejected: the Brief guard's refusal already
  quoted every missing line and the engine still left them out on the next Worker, about 20 times a phase
  for nine phases. Text the engine is asked to copy is text a script can copy.
- **A Brief builder script the engine runs before every dispatch** (`foreman-brief.ps1 --task T-007`,
  printing the whole Brief) — the closest call. It would also fill the Recalled knowledge section from the
  task file's Declared File Scope, which the hook cannot. Rejected for now because it is a second path to
  the same prompt that the engine may skip, and the hook catches every dispatch whether or not it ran; it
  is the next step if the 3 recall refusals grow, or if recall quality (findings 29, 53: matching entries
  that never reached the Brief) is traced to the engine's own `recall` call.
- **Let the Worker run read-only shell commands (`ls`, `wc -l`, `grep`)** — rejected: ADR-044 refuses the
  shell because, in Autonomous mode, every command off the Deny List is otherwise allowed, and an allow-list
  of "harmless" forms is exactly the matcher problem ADR-022 and ADR-048 met (`adb shell input "a;reboot"`).
  The Worker's tools already do each of those jobs, safely.
- **Have the read guard allow the read with a `limit` it adds itself** — rejected: the Read tool's output
  does not say it was cut short, so a subagent handed the first 400 lines of a file could take them for the
  whole file and edit on that belief. A refusal with an outline costs one call and leaves no such doubt.

## Consequences

- The engine no longer learns, from refusals, to paste Constraints and Proofs. ENGINE.md still asks for
  them, and the guard completes what it leaves out; a Brief that grows the same appended block every
  dispatch costs the Worker those lines once, which is what ADR-016 wanted it to carry anyway.
- A Proof is appended in DoD.md's text, joined onto one line, under a heading of its own rather than under
  the criterion it belongs to. The Worker reads both; the Brief template's layout is the engine's job.
- The outline is a regex, not a parser: a declaration written oddly (an annotation on its own line before
  `fun` is fine; a multi-line modifier list is not) is left out, and a Kotlin file of top-level `val`s gets no
  outline at all. It is a hint for the next Read, never a claim about the file.
- The tool mapping is matched on the command's first word. A command that opens with something unlisted
  gets the bare refusal, as before.
- **Proven on the Proving Ground, 2026-11-27** (`loop/duration-text`, Autonomous, 3 iterations, 12 minutes,
  DONE_PARTIAL only for three stale About/Tip screenshot baselines from an earlier run): the fix Worker's
  first Brief lacked all 8 Constraints and its Recalled knowledge section; the guard refused for the recall
  alone, said the Constraints would be added, and the re-dispatch reached the Worker with the 8 Constraints
  appended (read from the subagent's transcript). Two Worker dispatches, no shell or read refusal. That shows
  the mechanism working in a real run, not a lower rate: two dispatches are too few, and a task of two short
  files gives the read guard nothing to refuse.
- **What the Brief guard's count would have been is known without another run.** The guard is a mechanical
  check, so its verdict on a given Brief does not vary: of the 182 Photo-Edit-Toolbox refusals, 3 named the
  Recalled knowledge section, and only those would be refused now, if the engine wrote the same Briefs.
- **Not solved:** the shell and read guards refuse exactly what they refused before; this change only aims
  at the attempt after a refusal, and at the Worker's first attempt through `loop-worker.md`. Whether their
  counts fall is unmeasured. The next Photo-Edit-Toolbox run is where to read them again, counting
  **repeat** refusals (a refusal followed by another in the same subagent), the part this change targets.
- **Measured on two later toolbox runs.** P9 (70 Worker dispatches): Brief 0.03, subagent shell 0.01, read 0.20
  refusals per dispatch, against 0.41, 0.34 and 0.28 before this change (item 104 of the findings file). ODM
  (2026-12-04, 19 dispatches): Brief 0.05, shell 0.05, read 0.42, with one repeat read refusal on a file ADR-040
  denies (item 114). The Brief and shell guards stay down; the read guard does not, because Reviewers still read
  whole phase diffs.
- **Corrected 2026-12-17: one hook rewrites a Worker's dispatch, not two.** When two hooks return `updatedInput` for one
  call, Claude Code keeps the one that finishes last and drops the other whole (measured on 2.1.351 with two
  hooks of set delays). The foreground hook and this guard both rewrote a Worker's dispatch, so it lost either its
  foreground flag or the Constraints, Proofs and recalled knowledge this guard had added. On the Proving Ground all
  three first Workers ran in the background. Now the foreground hook leaves `loop-worker` alone and this guard writes
  both changes: a real dispatch went from background in 2 of 2 tries to foreground in 3 of 3, with the added sections
  in the Worker's prompt. How many earlier Workers lost their additions is not known. A third hook that rewrites the
  same call would bring the fault back; no test forbids one.
- **Not solved:** the other guard findings of the same file stay open — the Android guard's missing logcat,
  meminfo and wait forms (items 43, 56, 66), and the 30-minute test guard ending a legitimate 35–50-minute
  render (item 68).
