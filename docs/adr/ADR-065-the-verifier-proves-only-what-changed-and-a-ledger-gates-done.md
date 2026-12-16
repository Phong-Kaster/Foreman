# The Verifier proves only what changed, a docs criterion a sentence at a time, and a ledger gates DONE

Kanso Run 9 (2026-10-19) ended `DONE_PARTIAL` at Iteration 19 after four Verifier passes. Each pass re-proved
all 40 criteria from scratch and re-read 285-395 KB of source: 64 of the day's 79 five-hour points. The
build and the tests cost under 2 KB of context a pass. The cost was the reading: each pass sent a fresh
Capable reader through `README.md` and `docs/features/edit.md` against the code to find the two or three
sentences the last Phase had rewritten, and each fresh reader raised the bar the previous one had set (three
docs-only Phases and three Verifiers, about $10 and some 45 points of quota). Nothing in the Verifier told it
what had already been proved or what had changed since.

## The decision

The Runtime decides what the Verifier must prove; the Verifier proves it and records the proof.

- **A ledger.** `.harness/run/verification.json` holds, per criterion, a status (`PASS`, `FAIL`, `UNKNOWN`,
  `SIGNED`), the revision it was proved at, and its dependencies: files, components, profile tags, test
  classes. Before every Verifier invocation `bin/foreman-verify-scope.ps1` compares the changes since each
  proof with it and writes a scope: **FULL** (anything uncertain, a build change, a missing ledger, a changed
  verification method, a changed file no criterion claims), **INCREMENTAL** (only criteria whose dependencies
  changed) or **EXPANDED** (also those sharing a tagged risk or a component). The Verifier may widen the scope
  it is given and never narrow it; an unproved criterion is `UNKNOWN`, never `PASS`.
- **A gate on DONE.** `foreman-verify-scope.ps1 -Final` exits 0 only when every criterion is `PASS` or
  `SIGNED` and valid at HEAD, no False or Unusable finding is open, and nothing is `UNKNOWN`. The Runtime runs
  it against the commit before the Cleanup Commit and refuses a `DONE` that fails (`run.ps1`,
  `Test-DoneGate`). A rule enforced by a script is a rule, a rule living only in a prompt is a wish (ADR-002).
- **A docs criterion is proved a sentence at a time.** A criterion that asks whether a document is true
  declares `deps.docs` (`file.md`, or `file.md#Heading` for one section). The ledger's `claims` hold one row
  per sentence: the hash of its normalised text, a status, the revision, and `cites`, the files whose code
  the Verifier read to back it. A sentence is a paragraph, a list item or a table row. The scope lists only
  the sentences to read again: new or changed, status not PASS, a cited file changed, **citing nothing**, or
  naming a backticked file that resolves to no tracked file. The rest are carried. `-Units <doc>` prints a
  document's sentences with their hashes, so the Verifier never computes one by hand.
- **The reference check is code.** Whether every file a document names exists needs no model. It runs in the
  scope script, costs no tokens, and fails `-Final` on a dead reference. This is the deterministic half of
  "the documents are true", and it is the half the other team's harness has also kept.

`ENGINE.md` §11 carries the Verifier's side of this. Only the Verifier reads it: a build Iteration's spec
leaves §11 out ([ADR-046](./ADR-046-each-stage-gets-only-the-engine-sections-it-runs.md)). Every line is
earned by Run 9; none is an anticipated problem (ADR-019). Two lines were added when the work was brought
onto `main` on 2026-12-16, each earned since: the Verifier writes the ledger as it proves each criterion,
because the Runtime ends an Iteration at the time the prompt names and Photo-Edit-Toolbox P6 lost about six
hours to Iterations cut mid-flight
([ADR-059](./ADR-059-a-run-does-not-lose-work-or-go-silent-at-the-edge-of-a-bound.md)); and a criterion a
Journey drove lists its `journeys/<criterion-id>.xml`, so a change to the screens it walks reopens it
([ADR-048](./ADR-048-the-engine-uses-android-cli-in-full-but-three-machine-wide-commands-and-the-verifier-drives-devices-with-journeys.md)).

## What replaying Run 9 found

The first version of this, written on 2026-10-21 and kept in a stash, scoped a docs criterion as a whole and
carried a *cost signal*: when more than half of the reading proofs were in scope, the script chose FULL,
because a narrowed pass would then cost about the same. Replayed on Run 9's four real Verifier passes
(`3d67d3e`, `837dd85`, `87a3f9b`, `2a272fe`) with a ledger built from the DoD and each pass's committed
evidence, that signal forced FULL on passes 2, 3 and 4. Criteria 32, 33 and 34 are the only reading proofs
(as the replay classed them), and every docs Phase touched all three, so three of three was in scope each
time. The signal had never been earned by a failure and it cancelled the whole mechanism on the one run that
earned the mechanism. It is removed, and the narrowing moves inside the docs criterion, to the sentence.

Without it the same replay reads, of 82 sentences across the two documents, 14 to 67 on pass 2, 5 to 62 on
pass 3 and 8 to 62 on pass 4, against all of them in the run as it happened. The low end assumes every
sentence cites the code it concerns; the high end assumes a sentence cites only the files and classes it
names. A real Verifier lands between, so the quality of `cites` decides the saving. That is why a claim that
cites nothing is read again every pass: otherwise an uncited claim never goes stale, and a ledger that cannot
go stale is the failure the other team's cache had (below).

## What the Proving Ground run found

Run on 2026-12-16 on Foreman-Proving-Ground, branch `test/verifier-scope-065` (run branch `loop/initials`), at
the normal tiers: a `String.initials()` helper, seven criteria, one of them a documentation criterion over
README's "Features" and "Package tree" sections. Two false README sentences were planted before the run so
the first Verifier pass would have gaps; the builder corrected both in Phase 1, before any Verifier saw them,
but the first pass found three other false notes and stale screenshot references, so a second pass happened
anyway.

| Iteration | Stage | Scope | Seconds | Turns | Tokens | Cost |
|---|---|---|---|---|---|---|
| 4 | first Verifier pass | FULL, no ledger: 7 criteria | 299 | 30 | 1,328,361 | $2.01 |
| 6 | second Verifier pass | INCREMENTAL: 2 to prove, 5 carried; 2 of 10 document units to read | 135 | 23 | 814,779 | $1.08 |

The second pass cost 54% of the first and took 45% of its time, while still running the whole command set.
One run is not a measurement of the saving: there is no FULL second pass to compare with. It ended
`DONE_PARTIAL`, naming criterion 6, whose three screenshot references the earlier Tip run had left unrecorded
and only a person may approve.

It also found two defects in the scope script, both fixed here, each with a Pester test that fails without the
fix:

- **A fenced block was not a unit at all.** README's package tree sits in a code fence, and the script
  skipped fenced lines, so the tree's notes were neither carried nor read again: the first pass's finding,
  a false `domain/` note, lived in exactly that block. A fenced block is now one unit.
- **The DONE gate read the Definition of Done in the wrong encoding.** The gate reads the commit before the
  Cleanup Commit through `git show`, whose output PowerShell decoded with the console's code page, while the
  working tree was read as ANSI. Criterion 3 contains "Đỗ Minh", so the two readings hashed it differently, and
  `-Final -LedgerRef HEAD` reported "criterion text or Proof changed" on a criterion nobody had changed: a
  run whose DoD has a Vietnamese or French letter could never have been accepted as `DONE`. Both readings
  are now UTF-8. This changes the hash of any criterion with a letter outside ASCII; no ledger outside the
  test branches exists yet.

A second run the same day (`test/verifier-scope-065-done`, run branch `loop/initials-extension`), with both fixes
and the screenshot check left out of its PRD, ended `DONE`: the gate accepted a Definition of Done whose third
criterion contains "Đỗ Minh". It took three Verifier passes:

| Iteration | Scope | Seconds | Turns | Tokens | Cost |
|---|---|---|---|---|---|
| 3 | FULL: 7 criteria, 8 of 8 units | 233 | 20 | 1,314,823 | $1.90 |
| 5 | INCREMENTAL: 6 to prove, 1 carried, 8 of 8 units | 247 | 11 | 476,024 | $2.25 |
| 7 | INCREMENTAL: 1 to prove, 6 carried, 1 of 8 units | 96 | 15 | 746,350 | $1.18 |

The second pass saved nothing. Part of that is right, since the fix rewrote the helper four criteria rest on;
the rest was a third defect. The first pass wrote its claims with `doc` as `README.md` where the criterion
says `README.md#Features`, the script compared the two as text, and no claim matched. A claim now matches on
the file and the sentence's hash, with its own test.

That defect also bought something. Reading the whole README again, the second pass found two false folder
notes in the package tree that the first pass had recorded as true, citing one file for the entire block.
With the claim matched, that wrong `PASS` would have been carried to the end.

The run also showed a gap that is not this ADR's: the Proving Ground's own lesson
`kdoc-author-tag-on-every-function` still told every Brief to write KDoc, against
[ADR-064](./ADR-064-foreman-writes-no-comment-in-code-unless-the-owner-allows-it.md); it was retired on the
test branch only, because the owner decided that rule changes no consumer repository.

## History

Written on `feature/verifier-proves-once` in October 2026 (`bada2ad`), never merged, and carried for seven
weeks in a stash under the number ADR-045, which `main` never used. Brought onto a branch from `main` on
2026-12-16 at the owner's request. The port changed no decision: the Run 9 replay below, run with the
original script and with the ported one on the same clone of Kanso, printed the same mode and the same
criteria for every pass. The ported script carries no comments
([ADR-064](./ADR-064-foreman-writes-no-comment-in-code-unless-the-owner-allows-it.md)).

## Considered Options

- **The stash as written: scope a docs criterion as a whole, keep the cost signal.** Rejected: the replay
  above. It chose FULL on every later pass of the run it was built for.
- **Drop the model's reading of documents, as the other team's harness did (their ADR-042).** Their gate is
  code only; they turned off the model that read logic and design because its score swung and cost quota,
  and they no longer check that a document matches the code. Rejected for Foreman: a criterion such as "the
  written record is true" is what this product verifies and what a person signs; removing the check would
  remove the claim. This was the closest call, and the reason we took their other half: every check that can
  be code is code, so the model reads only what has to be read.
- **Run every step every pass, and cache by a fingerprint of the inputs (their approach).** Rejected for the
  reading proofs: a fingerprint says "unchanged, skip", which is the all-or-nothing choice that cost Run 9
  its quota, and it needs every input declared. Their ADR-043 records what happens when one is not: a rule
  outside the hashed inputs hit the cache and never ran, and an empty test suite stayed green. The ledger
  inherits that risk in its dependency lists, which is why an unmapped changed file, a tag no criterion
  carries and a claim citing nothing all fall to "read it", never to "carried".
- **Lower the cost signal's threshold, or compute it over sentences.** Rejected: a tuning of a number nothing
  had earned. With one criterion left to read, the share is 0 or 1 whatever the threshold, so the signal says
  nothing the scope does not already say.
- **A hand-kept `CLAIMS.md` of sentence rows.** Rejected: the stash's `ENGINE.md` told the Verifier to prove
  a docs criterion "through `.harness/run/CLAIMS.md` where it has rows", and no such file existed in the
  engine, a template or any run. The ledger holds the same thing where the script can read it.
- **Have the Runtime run the verification commands, so the Verifier only judges what needs reading.** Not
  rejected, deferred: it is proposal #10, it changes the Verifier's role (ADR-005, `ENGINE.md` §11), and it
  gets its own ADR, ADR-066, once this one is merged. This decision is the part of #8 that does not depend on it.

## Consequences

- A Verifier pass after the first reads the sentences the scope lists instead of whole documents, and runs
  the command set as before: build, all tests, lint and screenshots still run every pass, because they are
  cheap and are not what cost Run 9 its quota.
- The Verifier now owes the ledger: a row per criterion it proves and a claim per sentence it reads, with
  `cites`. A Verifier that writes thin dependencies or empty `cites` makes the next scope wider (read again)
  or hides a change (a dependency left out), so the first is safe and the second is the standing risk.
- A document's sentence that cites a file is read again when that file changes, however unrelated the change.
  The one-hop rule has the same shape: when a view-model changes it pulls about 15 criteria into scope, all of
  them command proofs the command set re-runs anyway. It costs little and makes INCREMENTAL look wider than it
  is.
- `-Final` is a second reason a run can end `FAILED` that has nothing to do with the engine's own report.
  A ledger the Verifier wrote badly can refuse a true `DONE`; the refusal lists why, and the engine reads it
  as gaps.
- New distributable surface to keep identical in both copies: `bin/foreman-verify-scope.ps1`,
  `packs/android/verify-profile.json`, `templates/verification.template.json`, the baseline ledger entry.

**Decided by the owner, 2026-12-16:** prove it on Foreman-Proving-Ground at the normal tiers (an Opus
Verifier, which is what costs quota today), not on the Sonnet-only Kanso A/B of 2026-10-23, and merge this
before #10 starts. **What would change it:** a Proving Ground run that produces fewer than two Verifier
passes, which measures nothing about this decision; the Kanso A/B is then the next test.

**Decided by the human, 2026-10-23:** go the way the other harness goes where it can (code is the gate, the
model cannot overrule a failing command), and keep a model's reading of documents but narrowed to the
sentences that changed. **What would overturn this:** a run on Foreman-Proving-Ground, or the A/B planned in
[`docs/proposals/2026-10-23-verifier-ab-experiment.md`](../proposals/2026-10-23-verifier-ab-experiment.md), shows B leaving more false document sentences or more
criteria wrongly `PASS` than the control, or shows no Verifier saving beyond the run-to-run spread; or the
Verifier's `cites` turn out habitually empty or wrong, so that the saving is only ever the uncited low end.

- **Not solved:** the saving is measured on two small runs: a later Verifier pass cost between 54% and 119% of
  the first, with no FULL later pass to compare it against, and no five-hour points read. The effect on the quality
  of the code that comes out is not known, and the sums above
  mix a smaller scope with smaller fixes.
- **Not solved:** a wrong `PASS` is carried like a right one until a file it cites changes. The second run showed
  one, on a package tree proved against a single cited file. Two such cases in real runs would justify making the
  script refuse a block that cites fewer files than it names.
- **Not solved:** the risk profile exists for Android and was checked against Kanso only; a stack with no
  profile is verified FULL every pass.
- **Not solved:** nothing checks that a claim's `cites` are the files that actually decide the sentence. A
  Verifier can cite `settings.gradle.kts` and the sentence is carried forever.
- **Not solved:** the replay's ledger is synthetic, its dependency lists derived by rule from the DoD text
  rather than written by a Verifier, so INCREMENTAL's width on a real run is unknown.
- **Open:** whether the one-hop rule should stop at test files, which would shrink INCREMENTAL without
  hiding a change the command set does not already re-run.
