# A Worker is dispatched only with a complete Brief, and its compile step runs the learned checks

> **Revised in part, 2026-12-07, by [ADR-062](./ADR-062-knowledge-is-kept-by-topic-a-lesson-states-only-its-rule-and-the-runtime-recalls-it-for-every-worker.md):** the Brief guard now writes the Recalled knowledge
> section itself, from `recall` over the Brief's Declared File Scope, Topics and last failure. It refuses
> only a Brief in which it finds neither a scope, Topics nor a Recalled knowledge section.

> **Revised in part, 2026-11-27, by [ADR-056](./ADR-056-a-guard-supplies-what-a-script-can-and-points-at-the-tool-for-the-rest.md):**
> the Brief guard no longer refuses a Brief for a missing Constraint or a cited criterion's missing Proof;
> it appends them verbatim and lets the dispatch go. Only a missing Recalled knowledge section is still
> refused. The reasoning below for checking all three stands.

[ADR-051](./ADR-051-foreman-reaches-knowledge-only-through-foreman-knowledges-three-command-port.md) told
the engine to put every Constraint from `knowledge.py constraints` and the output of `knowledge.py recall`
into every Worker Brief. The first run after it, the Foreman-Proving-Ground Calculator run of 2026-11-13,
shows the engine did not. Measured by the owner on that run's transcripts
(`~/.claude/projects/D--Valve-Personal-Foreman-Proving-Ground`):

- `knowledge.py recall` ran twice, both times as the engine's own check; **0 of 12** Worker Briefs had a
  Recalled knowledge section.
- **8 of 12** Worker Briefs held none of the repository's 8 Constraints, which
  [ADR-016](./ADR-016-constraints-are-never-filtered.md) says every Brief carries verbatim. The engine wrote
  free-form Briefs, not `WORKER-BRIEF.template.md`.
- T-002 went back from review for functions without `@author`, a Constraint its Brief did not carry, and
  `CalculatorKeypad.kt` reached review with 5 trailing lambdas, which an Organisation entry forbids.
- The Verifier opened T-004 because the Worker's tests asserted other cases than the `Proof:` line of the
  DoD criterion they were for. The Brief cited the criterion and did not quote the Proof.
- First-attempt rate: 2 of 4 tasks. The owner's goal is 90%.

Replaying every `loop-worker` dispatch in that transcript directory while building this (14 dispatches,
including other runs on the same repository) agrees: 0 had a Recalled knowledge heading, and 3 quoted any
`Proof:` line.

Every one of these was already an instruction in `ENGINE.md`. An instruction the engine skips under load is
a wish; a rule a script enforces is a rule ([ADR-002](./ADR-002-stateless-iteration-dumb-runtime.md)). So the
instructions stay, and two mechanisms make them hold.

## What was decided

**Decided by the human, 2026-11-13**, three changes:

### 1. The Brief guard

`bin/foreman-brief-guard.ps1` is a `PreToolUse` hook on `Agent` (and `Task`, its older name), compiled by
`run.ps1` into the same matcher as the foreground hook, in both Run Modes. It acts only on a dispatch whose
`subagent_type` is `loop-worker` (a task Worker, a slice or a Wiring Worker), and only where
`.harness/org/skills/dream/scripts/knowledge.py` exists; anywhere else it lets the call through and the run
behaves as before. It refuses the dispatch (exit 2, the reason on stderr, which Claude Code hands to the
engine) unless the prompt contains:

- **every Constraint** `python -I .harness/org/skills/dream/scripts/knowledge.py constraints .harness/knowledge`
  prints, each compared after folding runs of whitespace to one space, so a re-wrapped line still matches;
- a **`Recalled knowledge` heading** with at least one line under it (`recall` prints a line even when
  nothing matches, so an empty section is one nobody filled);
- for every criterion the prompt cites as `DoD N`, `DoD RN` or a range `DoD 3-7`, that criterion's
  **`Proof:` text** from `.harness/run/DoD.md`, folded the same way. A criterion that is only in the
  template's HTML comment, or that `DoD.md` does not have, or that has no `Proof:` line, requires nothing.

The refusal numbers every gap at once and says how to close it: which Constraints are missing (the first
five, by position), the exact `recall` command, and the Proof text to quote. The engine adds them and
dispatches again. The check is mechanical: it never judges whether a Constraint applies or whether the
recalled entries fit.

The Proof clause needed one more change to be satisfiable without the Iteration opening `DoD.md`, which
ADR-040 keeps it from doing for cost: `RESUME.md` now carries each next-Phase criterion with its Proof line,
not the sentence alone.

### 2. Proof first

`WORKER-BRIEF.template.md` quotes each cited criterion with its `Proof:` line beneath it and gains a
*Write first* section; `agents/loop-worker.md` gains a rule: write the tests for those exact Proof cases
first, with the Proof's own inputs and expected results, through the entry point a user would use, then
the code that makes them pass. This is an instruction, not a check: whether a test exercises the Proof is
judgment, which is the Reviewer's.

### 3. The learned checks in the compile step

`bin/foreman-compile.ps1`, the Worker's one command ([ADR-044](./ADR-044-a-worker-compiles-its-own-work-and-runs-nothing-else.md)),
now runs, after a passing compile and only where the port exists,
`python -I .harness/org/skills/dream/scripts/knowledge.py check .harness/knowledge --org .harness/org/entries --repo .`.
`check` is the port's fourth command: it runs every accepted entry that names a check (`trailing_lambda`,
`kdoc_author` at Foreman-Knowledge `5454e97`) on the lines added since `HEAD`. A non-zero exit fails the
compile step with the check's output (`path:line: [entry-id] message`), so the Worker fixes the lines it
added before the Reviewer sees them. Run end to end on a scratch repository with Foreman-Knowledge's
`origin/main` archived into `.harness/org/`: a Kotlin file with `Row(modifier = Modifier) { … }` failed the
step with exit 1 and `CalculatorKeypad.kt:4: [kotlin-no-trailing-lambda] trailing lambda after Row`.

Running `check` means the compile wrapper now reads git (`git diff -U0 HEAD`, `git ls-files --others`),
inside the port. The Worker's own shell is unchanged: the subagent shell guard still lets it run that one
command and nothing else, and the engine is granted no new command (`check` is not in the baseline ledger,
because nothing but the wrapper runs it).

`ENGINE.md` §6.5 now says the port has four commands: `constraints`, `recall` and `add`, which the engine runs, and `check`, which only the wrapper runs.

## Considered Options

- **Only stronger wording in `ENGINE.md`** — rejected: the wording was already there, verbatim, and 8 of 12
  Briefs ignored it. Adding emphasis to an instruction the model skipped is the response ADR-002 exists to
  rule out.
- **The Runtime writes the Brief itself**, from the template, the task file and the port, and the engine
  supplies only the task-specific parts — rejected for now: it moves Brief authoring out of the engine into
  `run.ps1`, which has no subagent dispatch of its own, and would need a new contract for passing the
  engine's parts across. It is the stronger fix, and the closest call; the guard is the smaller step that
  measures whether a checked Brief is enough.
- **Rewrite the prompt in the hook** — append the missing Constraints, recall and Proofs to the dispatch
  through `updatedInput`, as the foreground hook rewrites `run_in_background` — rejected: the hook would run
  `recall` with a file scope it would have to parse out of free-form prose, and an engine whose Briefs are
  silently repaired never learns to write them. A refusal costs one round trip and names the gap.
- **Check the Brief's judgment** — that the Recalled section holds the output for the right paths, or that
  the cited criteria are the task's — rejected: the owner asked for a mechanical check, and a guard that
  judges refuses for reasons the engine cannot reproduce.
- **Run `check` in the Iteration, after the Phase** — rejected: the Worker's context, which wrote the line,
  is the cheapest place to fix it; after the Phase the fix is a re-dispatch counted against the task.
- **A Python re-implementation of the checks inside Foreman** — rejected for the reason ADR-051 rejected
  re-implementing the format: two copies in two repositories drift.

## Consequences

- A Brief without the Constraints, the Recalled section or a cited Proof cannot reach a Worker where
  Foreman-Knowledge is pinned. A refused dispatch costs one Agent call and the engine's rewrite.
- A learned rule with a check is enforced at compile time, on added lines only, so old code a Worker merely
  touched is not its task (Kanso's `main` holds 585 trailing lambdas).
- The compile step can now fail on another Worker's file in the same Phase, as a compile error already
  could; the message says a line outside the Worker's Declared File Scope is another Worker's.
- **Not solved:** a Brief that cites no criterion at all passes the Proof check. The guard cannot know which
  criteria a task should cite; the task file does, and nothing compares the two.
- **Not solved:** the guard fails open. Unreadable input, or a `constraints` call that cannot run (no Python),
  lets the Constraint check through silently; the Recalled and Proof checks still run. Likewise, the compile
  step without a Python says so and passes. A guard that refused every Worker on a broken machine would stop
  the run, which is worse than one unchecked Brief.
- **Not solved:** a Constraint pasted into a blockquote, or with markdown re-flowed inside it, no longer
  matches after folding and is reported missing. The fix is the one the message gives: paste the output
  unedited.
- **Not solved:** `check` exits 1 both for violations and for a crash of the port; the wrapper fails the step
  either way and shows the output, so a broken port blocks Workers until it is fixed.
- **Open:** whether the guard and the compile-step check raise the first-attempt rate from 2 of 4 toward the
  owner's 90% is unmeasured. The next Proving Ground run measures it.

**What would change this.** A run in which the guard refuses a Brief the engine cannot complete (a Proof the
Iteration has no way to read, a Constraint the port prints in a form a Brief cannot carry), which would
mean the check is wrong, not the engine; a run whose Briefs pass the guard and still miss the Constraints'
intent, which would point to the Runtime writing the Brief (the closest-call option above); or the port's
`check` changing meaning under Foreman.
