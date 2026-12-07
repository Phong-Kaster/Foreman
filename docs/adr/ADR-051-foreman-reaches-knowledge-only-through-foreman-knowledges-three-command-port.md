# Foreman reaches Knowledge only through Foreman-Knowledge's three-command port, and never reads or writes the entry format itself

> **Revised in part, 2026-12-07, by [ADR-062](./ADR-062-knowledge-is-kept-by-topic-a-lesson-states-only-its-rule-and-the-runtime-recalls-it-for-every-worker.md):** `recall` also takes `--topics` and prints a Topic's rule
> verbatim, and the Brief guard runs it for every Worker instead of the engine. The port keeps its
> commands and its meaning; the reasoning below for reaching Knowledge only through it stands.

Until now every Worker Brief carried "every Constraint from `PROJECT.md`, verbatim", and the Iteration
met that by copying the file. On Kanso that file is 34 KB, almost all of it Constraints, and it went
into every Brief whole: recall was "everything, every time". It still did not reach the agents that
needed it. Over 175 of Kanso's sessions, Foreman's read guard refused 29 subagent reads of
`reference/constraints-verbatim.md` (29 KB, past the 12 KB topic cap) and 21 of `PROJECT.md`: agents went
looking for the Knowledge their Brief should have handed them. The Kotlin `'when' expression must be
exhaustive` failure came back after the editing-tool enum gained HSL, then CURVES, then LIGHTNESS, each
Worker meeting it fresh, although the trap was known after the first. P4 of the Dreaming plan
([2026-11-11-dreaming-plan.md](../proposals/2026-11-11-dreaming-plan.md)) turned that Knowledge into
entries with triggers, and a trial of Foreman-Knowledge's `match.py` on a task touching `CurvesPanel.kt`
and `README.md` recalled 5 entries, each relevant to those files, against the whole 34 KB the Brief
would otherwise have carried.

[ADR-050](./ADR-050-dreaming-lives-in-foreman-knowledge-and-curates-knowledge-out-of-band.md) put the
Knowledge Entry schema in Foreman-Knowledge and made `PROJECT.md` a generated file. What it left open
was how Foreman, which runs the Briefs, talks to a format another repository owns.

## What was decided

**Decided by the human, 2026-11-13.** Foreman reaches Knowledge only through three commands of
Foreman-Knowledge's `skills/dream/scripts/knowledge.py`, whose docstring is the contract:

```text
python -I .harness/org/skills/dream/scripts/knowledge.py constraints .harness/knowledge
python -I .harness/org/skills/dream/scripts/knowledge.py recall .harness/knowledge --org .harness/org/entries --paths <files…> [--error-file <log>]
python -I .harness/org/skills/dream/scripts/knowledge.py add .harness/knowledge <draft.md>
```

`constraints` prints every Constraint, verbatim and in order, and reads a hand-written `PROJECT.md` the
same way as entries, so ADR-016 holds on both. `recall` prints the summary line of every entry whose
`when.paths` matches a file of the task or whose `when.errors` text is in its error. `add` validates a
draft the engine wrote, files it in the folder its kind names and regenerates `PROJECT.md`; it refuses an
invalid draft without writing anything, and refuses any Organisation Knowledge. Foreman never parses a
frontmatter, never globs a trigger, and never lays out `PROJECT.md`: everything behind the three
commands can change without Foreman changing, as long as the commands keep their meaning.

### How Foreman uses it

- **`/foreman` pins Foreman-Knowledge per launch**, before anything else (SKILL.md step 0a). It reads the
  clone's path from `~/.foreman/config.json` (`knowledge_path`), asks the human when it is missing or not
  a git repository and remembers the answer, fetches, takes `origin/main`'s SHA, and replaces
  `.harness/org/` wholesale with that commit's `entries/`, `schema/` and `skills/dream/scripts/` through
  `git archive`, never the clone's working tree. `.harness/org/COMMIT` records the SHA; `run.ps1` prints
  it at start and shows it on the This run tab of `FOREMAN.html`. `.harness/org/` is excluded through
  `info/exclude`. A commit with no `knowledge.py` predates the port and is not materialized.
- **The Brief** takes its Constraints from `constraints` and gains a *Recalled knowledge* section from
  `recall` over its Declared File Scope, with `--error-file` on a re-dispatch, plus the index entries whose
  `tasks` trigger names its kind of work, which needs meaning a script does not have. The Reviewer's
  Constraints come from the same command.
- **The engine records** a Constraint, Lesson or Episode as a draft in the schema
  (`.harness/org/schema/knowledge-entry.md`) under `.harness/run/drafts/`, filed with `add` — **only once
  the repository's Knowledge is kept as entries** (`lessons/`, `episodes/` or `solutions/` exists). Reference
  topics are written as before.
- **Without `.harness/org/`** — no Foreman-Knowledge, no Python, a launch that skipped `/foreman` — today's
  behaviour stands: Constraints from `PROJECT.md`, no recall, `PROJECT.md` kept by hand.
- **The Runtime enforces the writing side.** `Edit` and `Write` are denied on `.harness/org/**` and the
  three entry folders in both Run Modes, and on `PROJECT.md` wherever the Knowledge is kept as entries. A
  repository whose Knowledge is in entries but whose `.harness/org/` holds no port does not start: nothing
  could read or write its Knowledge. The three commands are a baseline grant, bound to
  `.harness/knowledge`; Autonomous mode's Deny List leaves them alone. A Worker gets nothing new — the
  subagent shell guard still holds it to the compile check — but the read guard now lets it, and the
  Reviewer, open the entries its Brief recalls.

### Found while building it: `add` erases a hand-written PROJECT.md

Measured 2026-11-13 on a scratch copy: `knowledge.py add` on a repository whose `PROJECT.md` was still
hand-written (two Constraints, a commands section, a Reference index) wrote the one new lesson and
regenerated `PROJECT.md` from it alone. Both earlier Constraints, the commands and the index were gone, and
`constraints` then printed one line. That is why the port writes only where entries exist, and why the
`PROJECT.md` deny is conditional rather than the unconditional one first planned: an unconditional deny
would leave a hand-written repository nowhere to record a Constraint, and an unconditional `add` would
erase it. A repository moves into entries in its first Dreaming Pass, which is the migration the plan
already gave that pass.

## Considered Options

- **A — Foreman calls Foreman-Knowledge's individual scripts** (`match.py`, `project.py`, `entry.py`)
  directly — rejected: Foreman would know which script does what, their arguments and their output, so a
  refactor inside Foreman-Knowledge would break Foreman. The three-command port is the same scripts behind
  one stable surface. This was the closest call: it needed nothing written, and `match.py` already existed.
- **B — a PowerShell re-implementation of the format inside Foreman** — rejected: two copies of the
  entry parser, the trigger matcher and the `PROJECT.md` layout, in two languages, owned by two
  repositories, drifting apart — the exact divergence ADR-050 names as what would reopen Dreaming's home.
  It would have spared the Python dependency.
- **C — the port (chosen).** Its cost is accepted: Foreman now depends on Python 3, declared in
  `dependencies.json` with Foreman's own tools (ADR-036) and checked at launch. It is optional: without it
  a run keeps its Knowledge by hand as before.

## Consequences

- `ENGINE.md` grew by about 2 KB (§5 step 4, §6.3, §6.5, §6.8, §6.10, §8), each new line naming the Kanso
  evidence above. `POLICIES.md` Knowledge Layout gained the entry folders, Dreaming's files and
  `.harness/org/`, and the paragraph on the port.
- A run reads Organisation Knowledge at the commit its launch pinned. A run resumed by a later launch
  reads that launch's commit; the page shows which.
- Every Brief's Constraints now cost one shell call; recall costs one per Worker dispatch.
- **Not solved:** an `add` on a hand-written `PROJECT.md` still erases it if anything runs it there. Foreman
  only avoids running it; `knowledge.py` itself should refuse, which is Foreman-Knowledge's change to make.
- **Not solved:** in a repository kept as entries, a reference topic the engine adds reaches `PROJECT.md`'s
  Reference index only at the next `add` or Dreaming Pass, and only if it carries the frontmatter summary
  `project.py` reads. The port has no command that regenerates `PROJECT.md` alone.
- **Not solved:** Foreman-Knowledge's conversion (`convert.py`) keeps the Constraints, the repository
  class and the Reference index, and drops a `## Toolchain` section; a converted repository's verified
  commands must live in a reference topic, or `RESUME.md` is the only place left that carries them.
- **Open:** `origin/main` of Foreman-Knowledge does not yet hold `knowledge.py` (it is on `feat/p5-recall`
  at 2026-11-13), so until that merges every launch materializes nothing and runs behave as before.
- **Open:** whether recall by `paths` and `errors` alone, with `tasks` left to the engine's judgment,
  catches what the 34 KB Brief caught is unmeasured; it is P7's first-attempt rate that will say.

- **Extended by [ADR-052](./ADR-052-a-worker-is-dispatched-only-with-a-complete-brief-and-its-compile-step-runs-the-learned-checks.md), 2026-11-13:** the port gained a fourth command, `check`, which only the Worker's compile wrapper runs; and the first run after this ADR showed the engine skipping the Constraints and recall it describes, so a hook now refuses a Worker Brief without them.

**What would change this.** The port's meaning changing under Foreman (a command renamed, its output
reshaped) without a matching change here; Python becoming a burden on a machine Foreman must run on; or a
measured run in which recall missed a trap the whole-file Brief would have carried.
