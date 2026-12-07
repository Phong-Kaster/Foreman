# The Runtime recalls for every Worker from the Brief's own scope

> **Superseded 2026-12-07** by [ADR-062](../adr/ADR-062-knowledge-is-kept-by-topic-a-lesson-states-only-its-rule-and-the-runtime-recalls-it-for-every-worker.md)
> (decision 5) and [the plan](./2026-12-07-topic-knowledge-plan.md) (step F1). The guard design below is kept as
> written, and the plan adds `Topics:` to it. Its three questions take the recommended answers. Checking it with
> the owner showed a second loss further down: Workers opened 6 of 2219 listed entries.

**Status:** proposal, 2026-12-04, waiting for the owner's approval. No code is written until the owner
agrees. Fixes row 7 of [`2026-12-02-foreman-fixes-by-severity.md`](./2026-12-02-foreman-fixes-by-severity.md)
in part: the part that lives in Foreman (cause 3 below). It would become ADR-062 and revise ADR-052 and
ADR-056.

## The problem, measured

The dreams of the Photo-Edit-Toolbox roadmap keep finding the same thing. A lesson that matched a task
existed in the store, and the Worker never saw it (`not_delivered`). This happened in 34 places across 21
dream reports. P5 had 6 of 15 retried tasks with a matching lesson that never arrived, P6 had 5 of 9
(findings 86, 91, 103, 115).

Replaying the 889 distinct `loop-worker` dispatches in `~/.claude/projects/D--Astronex-Photo-Edit-Toolbox`
and `…-p6` (P0 to the ODM run, scripts in the session scratchpad) shows where most of the lessons were
lost. They were lost **between the port and the Brief**, not inside the port:

| What happened before the dispatch | Briefs | Share |
|---|---|---|
| `knowledge.py recall` ran over this Brief's own Declared File Scope (or over more files than that) | 231 | 26% |
| … and the Brief carried exactly the entries it printed | 64 | 7% |
| … and the Brief dropped at least one of them (975 entries in all) | 147 | 17% |
| No recall in the session covered this Brief's scope | 574 | 65% |
| … and no recall touched even one of its files | 321 | 36% |
| The Brief has no Declared File Scope a script can read | 84 | 9% |

The engine runs recall once, then reuses the result for slices, fix-round Workers and neighbouring
tasks. It also abridges the list, rewrites the summaries ("doc lists."), or writes "none apply
(one-line KDoc edit)". One example is a sample-test Brief: the port printed 8 entries and the Brief kept
4, and the 4 it dropped included `negative-assertion-reads-the-neutral-return-first` and
`record-the-tool-verdict-line-in-evidence`. The Brief guard (ADR-052) passes all of this, because it
checks only that a `## Recalled knowledge` heading has something under it.

Caveat on the numbers: "covered" means a recall whose `--paths` held every scope file. A recall over a
whole task and a Brief for one slice of it count as covered, so part of the "dropped" figure could be the
engine trimming legitimately to the slice. The 574 "not covered" cases have no such excuse.

ADR-052 already settled that the guard checks the Brief. ADR-056 settled that what a script can supply,
the guard supplies. The one exception left was recall, "because recall needs the task's Declared File
Scope, which the guard cannot know". It can know. The Declared File Scope is a section of the Brief,
and a tolerant parse (below) reads paths from 837 of the 889 Briefs (94%). The other 52 have no such
heading.

## The proposal

### 1. The guard runs recall itself and writes the section

On every `loop-worker` dispatch, `bin/foreman-brief-guard.ps1`:

1. Reads the paths in the Brief's Declared File Scope (rules in section 2).
2. Reads the text under `Previous attempt failed with:`, if any, writes it to a temporary file and passes
   it as `--error-file` (102 of the 889 Briefs carry it).
3. Runs `python -I .harness/org/skills/dream/scripts/knowledge.py recall .harness/knowledge --org
   .harness/org/entries --paths <scope> [--error-file <tmp>]`, the same command ENGINE.md §6.5 asks the
   engine to run.
4. Replaces the body of the Brief's `## Recalled knowledge` section with the port's output, verbatim,
   under the heading `## Recalled knowledge (knowledge.py recall over your Declared File Scope; added by
   the Runtime)`. If the Brief has no such section, it adds one.
5. Keeps any line the engine wrote that names an entry not in the port's output, under `### Also named by
   the Iteration`. This preserves the picks by `when.tasks` from PROJECT.md's index, which ENGINE.md
   still asks for and which a script cannot make. Entries are matched by id, so a rewritten summary of an
   entry the port also printed is dropped as a duplicate.
6. Lets the dispatch go with `updatedInput`, the same way the missing Constraints and Proofs are added
   today. The completed Brief is what the Worker's transcript records: 286 subagent transcripts of the
   toolbox already hold the Runtime's appended headings, so a dream sees what was delivered.

Because the recall is run per dispatch, every slice, fix-round Worker and retry gets the recall for its
own files and its own error. That removes the reuse problem without the engine having to remember.

### 2. Reading the scope

- The section starts at a heading of any level whose text begins `Declared File Scope`, with any suffix
  ("(write ONLY these)" was common). It ends at the next heading.
- Paths are taken from backticked tokens. If there are none, they are taken from bullet or numbered lines
  that hold something path-like (`a/b.kt`, `docs/API.md`). A trailing note such as `(new)` is dropped.
- Backslashes become `/`, and an absolute path under the repository root becomes repository-relative.
- Nothing readable leaves the dispatch as today: refused only when no Recalled knowledge section exists,
  passed otherwise. The guard writes nothing it cannot ground in the Brief.

### 3. What the engine stops doing

- ENGINE.md §6.5, "recalled knowledge" bullet: the Runtime fills the section from the Declared File Scope.
  The engine adds only the paths of PROJECT.md index entries whose `tasks` name this kind of work, and
  no longer runs `knowledge.py recall` per Worker (one tool call saved per dispatch). This shortens
  doctrine. The failure that earns it is the table above.
- `templates/WORKER-BRIEF.template.md`: the section's comment says the same thing.
- The refusal for a missing Recalled knowledge section is gone whenever the scope is readable. Today
  that refusal is the only one the Brief guard still makes (P9: 2 in 70 dispatches).

### 4. Failure handling, unchanged in spirit

- If the port cannot run or returns non-zero, the Brief passes untouched, exactly as for `constraints`
  today. A guard that blocked every Worker would stop the run.
- The temporary error file goes under `%TEMP%` and is deleted in a `finally`.
- Output is UTF-8 throughout, as in the existing guard.

## What this fixes and what it does not

| Cause (from the 2026-12-04 analysis) | Fixed here? |
|---|---|
| 3. The engine does not paste the port's output whole, and reuses one recall for several Workers | **Yes** |
| 4. The 8-entry cap, where broad entries win the slots (T-020 had 8 entries and missed its own episode) | No: ranking in Foreman-Knowledge `match.py` (narrowest glob first since `3f106f0`, 2026-12-02) |
| 1. A lesson's `when.paths` is pinned to the file where it was learned (`skin-paint-…` misses Blemish) | No: how `/dream` writes triggers |
| 2. A lesson about a kind of work (evidence, DoD proof) never matches a code Worker's files | No: needs a trigger by role, or a Runtime check instead of a lesson (finding 93) |

So this is a necessary fix, but not a sufficient one. Once the Runtime delivers what the port returns,
every remaining `not_delivered` points at the port or at the trigger, and the next fix can be aimed
correctly.

## Considered options

- **Stronger wording in ENGINE.md.** Rejected. §6.5 already says "the whole output … pasted as it came",
  and 65% of Briefs had no recall over their own files. An instruction skipped under load is a wish
  (ADR-002, ADR-052).
- **The guard compares the section with the port and refuses on a mismatch.** Rejected. Every refusal
  costs a dispatch, and refusing for things a script could supply cost the toolbox 182 refusals before
  ADR-056.
- **The Worker runs recall itself.** Rejected. A Worker's only command is its compile check (ADR-040).
  Widening that, and spending the Worker's context on it, buys nothing the guard cannot do before the
  Worker starts.
- **A Runtime command that builds the whole Brief from the task file.** This was the closest call. It
  would fix the free-form Briefs at the root, but it is a much larger change to how the engine works,
  and the guard already holds the seam (`updatedInput`) for this one section. Worth revisiting if the
  other sections (Follow, Reference topics, Open issues) prove to drift the same way.

## Changes when approved

Each change in `.harness/loop/` is copied to `skills/engineering/foreman/` in the same commit
(`.claude/distributable-parity.md`).

| File | Change |
|---|---|
| `.harness/loop/bin/foreman-brief-guard.ps1` | Steps 1 to 6 above, replacing check (b) |
| `.harness/loop/ENGINE.md` §6.5 | The recalled-knowledge bullet shortened, as in section 3 |
| `.harness/loop/templates/WORKER-BRIEF.template.md` | The section's comment |
| `tests/run.Tests.ps1` (Brief guard block, ~line 4183) | The new cases below |
| `docs/adr/ADR-062-…md` | New ADR; revision notes at the top of ADR-052 and ADR-056 |
| `README.md` (Brief guard row, ~line 762), `docs/how-it-works.html` (EN + VI), `CONTEXT.md` "Brief Guard", `docs/architecture.md` | Describe the new behaviour |

Pester cases (no network, a fake port as the existing block uses):

1. Scope with backticked paths, no section: section added with the port's output verbatim.
2. Engine section with a rewritten subset: replaced. An extra entry id the port did not print is kept
   under "Also named by the Iteration".
3. Heading `Declared File Scope (write ONLY these)` and bare paths with `(new)`: parsed.
4. `Previous attempt failed with:` text: reaches the port as `--error-file`, and the file is gone after.
5. Port exits non-zero: Brief unchanged, dispatch passes.
6. No readable scope and no section: refused as today. No readable scope with a section: passes.
7. Non-ASCII in an entry summary survives the round trip.

## How it is verified

1. **Replay offline:** run the new guard over the 889 recorded dispatches with the store of the same
   date, then count Briefs whose section equals the port's output (expected: every Brief with a readable
   scope).
2. **Proving Ground run** (owner rule: every new Foreman mechanism is proven there), on a `test/…` branch
   from `main`, never merged. Check that Worker transcripts carry the Runtime's section and that no
   dispatch is refused for recall.
3. **Next toolbox phase:** compare the dream's `not_delivered` count per retried task with P5 (6/15) and
   P6 (5/9). The ones that remain should all be causes 1, 2 or 4.

## Questions for the owner

1. **Keep the engine's extra lines** (section 1, step 5), or let the Runtime's section be the only one?
   Recommended: keep them. They are the only route for `when.tasks` picks until cause 2 is fixed.
2. **Log what each dispatch recalled now** (task, attempt, slice, entry ids into a TSV), or leave that to
   row 8? Recommended: leave it to row 8. The subagent transcripts already carry the delivered section,
   so the dream can count from them.
3. **A Brief with no readable scope:** pass as today, or refuse it so the engine adds one? Recommended:
   pass as today. 52 of 889 is small, and a new refusal goes against ADR-056.

**Not solved by this proposal:** causes 1, 2 and 4, and whether a delivered entry actually helps (row 8).

**Effort when approved:** about 2 to 3 hours for the guard, tests, docs and ADR, plus one Proving Ground
run.
