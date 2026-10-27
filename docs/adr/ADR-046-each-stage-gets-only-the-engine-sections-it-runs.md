# Each Stage gets only the ENGINE.md sections it runs, cut by markers in ENGINE.md itself

> **Status: Accepted, 2026-10-27.** Two A/B pairs on Kanso (Sonnet, Autonomous) passed both of the human's
> conditions: cheaper per Iteration, no lower output quality
> ([results](../proposals/2026-10-27-prompt-per-stage-quality-ab.md)).

`run.ps1` passed `ENGINE.md` whole to every Iteration as `--append-system-prompt-file`, and the CLI re-sends
the system prompt on every call of that Iteration. On `main` the file is 53,582 bytes. A build Iteration,
the kind that makes up nearly every Iteration of a run, never executes three of its fourteen sections: §5
Bootstrap is the first Iteration's algorithm, §11 Final Verification is the Verifier's, and §14 Run Mode
says of itself that Collaborative mode is "§1–13 exactly as written". Measured per section, those three are
20,364 bytes, about 5,300 tokens, carried by every call of every build Iteration. The Kanso A/B run of
2026-10-20 measured the fixed context of an Orchestrator call at 38,383 tokens before any read, and 32,308
after the token-burn cut (README §4.7), so this one file was the largest part of what remained.

Proposal #9 (`docs/proposals/2026-10-21-hard-proposals-…`) estimated the saving at 10–15k tokens per call
and set its own bar: under about 5k, not worth doing. The measurement put it on that bar, not well above it.

**Decided by the human, 2026-10-27:** build it on a branch, and settle the merge with a test.

## The mechanism

- `ENGINE.md` carries a line `<!-- foreman-omit: <tokens> -->` directly above a heading. The tokens name
  the Stages (`bootstrap`, `build`, `verify`) and Run Modes (`collaborative`, `autonomous`) that do not get
  that section, which runs to the next heading of the same or a higher level. Three markers exist: §5
  omitted for `build verify`, §11 for `build`, §14 for `collaborative`.
- Before each Iteration, `run.ps1` reads the Stage from the signals that already choose the tier
  (`Get-EngineStage`: no `.harness/run/` is the Bootstrap, `Test-DoneCandidate` is the Verifier, anything
  else is a build), writes a cut copy to `%TEMP%`, passes that path instead, and deletes the copy once the
  engine exits. The run log records the Stage, the byte counts and what was omitted.
- An omitted section keeps its heading and gains one line: not loaded for this Iteration, and where in
  `.harness/loop/ENGINE.md` to read it. A cross-reference such as §6.3's "skip to §11" still lands
  somewhere, and an Iteration whose Stage was judged wrongly can read what it lacks. The engine holds
  `Read(**)` in every mode.
- Markers are stripped from the cut copy; a marker inside a fenced block is text and stays.
- `-FullEngineSpec` sends `ENGINE.md` itself, whole: the rollback, and the other arm of any measurement.

Measured against the shipped file, by running `run.ps1` with the test stub in each case:

| Stage | Collaborative | Autonomous |
|---|---|---|
| Bootstrap | 47,687 of 53,687 bytes | whole |
| Build | 33,177 | 38,487 |
| Verify | 37,389 | 42,701 |

About 600 bytes of each difference is line endings (the working tree is CRLF, the cut copy LF), not text.
A Collaborative build call carries about 5,300 fewer tokens; an Autonomous one about 4,000.

## Considered Options

- **Do nothing, by the proposal's own threshold** — the closest call. The token saving sits on the bar,
  and most of it is cache reads, so the money is moderate. What tipped it is the doctrine's own argument
  for the Ratchet (`CONTEXT.md`): text the model does not need makes the text it does need matter less. A
  build Iteration was reading 20 KB of rules for other Stages that it must not act on. The change is
  also small and has a one-flag rollback.
- **Split `ENGINE.md` into a core file and one file per Stage** — rejected. The distributable's parity
  map, `SKILL.md`'s copy list and every reference to "ENGINE.md §n" would multiply, and a person would no
  longer read the contract as one document. Markers keep one file and the Stage cut is derived from it.
- **Keep the Stage-to-section map in `run.ps1`** — rejected. A renumbered or renamed section would
  silently fall out of the map, and the Runtime would be choosing text. A marker moves with its section,
  and the Runtime only follows it (ADR-002).
- **Drop omitted sections without a trace** — rejected. `Test-DoneCandidate` has already missed a
  DONE-candidate shape once (Kanso A/B, 2026-10-20: the PARTIAL-candidate written inside the
  DONE-candidate line). A Verifier launched as a build would then reach §6.3's "skip to §11" and find
  nothing. The pointer costs about 60 tokens per omitted section and turns that case into one Read.
- **Also cut §6.4–§6.9 from the Verifier, and §11 from the Bootstrap** — rejected for now. The Verifier
  files tasks and checkpoints through §6, and it runs one to four times per run, so the saving is small
  against the risk. The Bootstrap classes every criterion by how the Verifier will drive it, which is
  §11's subject.

## Consequences

- Every Iteration of one Stage and Mode gets the same bytes, so the cached prefix still hits across a
  run's build Iterations. A mode switched mid-run (`/foreman mode`) changes the prefix once.
- The Runtime now assembles the system prompt. It is mechanical (markers in, text out) and covered by
  Pester: each Stage, against a synthetic spec and against the shipped `ENGINE.md`, including a
  mutation check (wrongly cutting §11 from the Verifier fails the suite).
- A section added to `ENGINE.md` reaches every Stage unless someone marks it. The safe default is
  to keep text, not drop it.
- **The merge test.** One real comparison on a consumer: two build Iterations from the same commit and
  the same `.harness/run/`, one with `-FullEngineSpec` and one without, both at the same tier. It passes
  when, from each run's `raw.jsonl`, the cut arm's first call carries at least 4,000 fewer input tokens,
  the cut arm never opens `.harness/loop/ENGINE.md`, and both arms reach a checkpoint with build and
  tests green and no Reviewer finding the other arm lacks. It fails if a build Iteration reads a
  pointer's section for anything other than a misjudged Stage, or breaks a rule that lives only in §5,
  §11 or §14.
- **Not solved:** one Iteration per arm cannot separate a quality difference from run-to-run variation;
  it can only catch a rule that went missing. Nothing checks that a new section belongs in every Stage,
  and `POLICIES.md`, read on demand by section, is untouched.
- **What would change this:** a build Iteration that needs a cut section often enough to read it, which
  means a rule lives in the wrong section, or a measured saving well under the 4,000 tokens computed here.
