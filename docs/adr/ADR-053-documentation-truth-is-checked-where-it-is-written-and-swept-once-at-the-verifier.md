# Documentation truth is checked where it is written, and swept once, to one bar, at the Verifier

**Status: rejected, 2026-11-16. Both parts failed their gates, and neither is in the distributable.**

- Part 1 was rejected by Gate 1 ([Gate 1 result](#gate-1-result-part-1-is-rejected)).
- Part 2 was rejected by Gate 2 ([Gate 2 result](#gate-2-result-part-2-is-rejected)).

The title states what was proposed, and this record keeps it as measured. What remains of it is this
record and the replay harness in `tests/replay/docs-truth/`.

Kanso has closed fourteen Foreman runs. Their Verifiers ran **31 times**. In three of those runs the
Verifier went round in a loop over the documentation: it found one or more untrue sentences, filed a
task, a Fast Phase fixed it, and the next Verifier, at the Capable tier and with a full rebuild, found
more. `TELEMETRY.tsv` records each loop, counted from the first Verifier pass to the last:

| Run | Verifier passes | Window, first pass to last | Cost in the window | One final pass alone |
|---|---|---|---|---|
| Run 9, Edit screen, 2026-10-19 (`cc0ebef` … `1cfb66a`) | 4 | 69.8 min | $16.48 | 8.5 min, $2.43 |
| Run 10, Stickers, 2026-10-26 (`1e84693` … `18324bf`) | 4 | 59.5 min | $13.18 | 14.5 min, $2.95 |
| Run 14, Curves, 2026-11-11 (`0429684` … `c167d98`) | 3 | 28.5 min | $4.13 | 13.1 min, $2.34 |
| **Total** | **11** | **157.8 min** | **$33.79** | **36.1 min, $7.72** |

So the most any change to this tail can save is **about 122 minutes and $26 over three runs**, around 4%
of Kanso's recorded $607 and 53.1 hours. That is the whole size of the prize, and it is small. It is worth
taking only if taking it costs less than it saves. The proof gates below exist to measure that.

## Why the loop happened: three causes, not one

Each later finding was traced back to the tree of the first Verifier pass of its run.

**A. The sweep was incomplete.** A sentence that was already untrue when pass 1 read the docs was first
reported by a later pass.

- Run 10: `README.md:128` and `docs/features/edit.md:194` say "no pixel is computed". Both are present at
  `5d37d8d`, the tree of pass 1. Pass 3 (`111cdbb`) was the first to report them: the cropper's sticker
  bake does compute pixels, on the main thread.
- Run 14: `docs/features/tool-screen.md:91` was present at the tree of pass 1 (`0429684^`). Pass 1 read
  only `README.md` and `edit.md`. Pass 2 (`4f8df63`) found it through a grep.

**B. The fix was incomplete, and nothing checked the fix against the finding.**

- Run 9: pass 1 (`cc0ebef`, `evidence/v-verifier-2026-10-19.md`) reported the untouched-photo Save sentence
  at `edit.md:224-225`. The fix, T-011 in `837dd85`, rewrote the text around it and kept "Done with no
  change". Pass 2 (`ea3ceb3`) reported the same sentence as untrue, and T-012 (`87a3f9b`) fixed it.
- Run 14: pass 1 reported `README.md:102` for "long press removes one". The fix, T-005, left "long press"
  in the same row. Pass 2 reported the same line again.

The Reviewer of each fix Phase approved the fix. It was given the diff, and the diff was a docs edit with
no defect visible in the diff itself.

**C. The bar moved between passes.**

- Run 9: pass 1 found "no false step/size/format/folder/failure claim". Pass 3 (`d17a7a3`) filed T-013
  for "six places where README and edit.md say less than the code".
- Run 10: pass 4 (`18324bf`) did the opposite with the same class of finding. It logged "seven imprecise
  sentences" in `ISSUES.md` and did not file them.

Each fresh reader set its own threshold. Under ADR-005 a fresh context is the point of the Verifier, and
nothing in `ENGINE.md` or `POLICIES.md` gives the reader a shared definition of a documentation gap.
Today, the only reason docs are checked at all is that the owner wrote a criterion for it into each DoD
(Run 9 criterion 34, "The written record is true"; Run 10 criterion 40; Run 14 criterion 26).

Run 10's pass 2 (`a072a1a`, "two false sentences and three over-claims") was not traced, and is left out
of every count above that names a cause.

## What is proposed

The decision has two parts. Part 1 removes causes A and C at the Verifier. Part 2 removes cause B, and
catches most of A earlier, at the Phase that wrote the sentence. Neither part removes a check that exists
today. The Verifier still re-proves every machine criterion in full on every pass (§11).

### Part 1: the Verifier sweeps once, to one written bar

*Rejected by Gate 1 on 2026-11-16; the proposal is kept below as it was measured.*

1. **The sweep's scope is found by command, not chosen by the reader.** It covers every document the DoD
   names, plus every tracked documentation file (`README*`, `docs/**`, ADRs, and the KDoc of every changed
   source file) that contains a name the run's diff changed. The names are the changed files' basenames,
   the public symbols the diff adds or removes, and the UI strings it changes, all taken from
   `git diff <run base>`. The file list goes into the evidence file, so the next pass can see what the
   last one read. This is the gap behind Run 14's `tool-screen.md:91`.
2. **One bar, written in `POLICIES.md`, given verbatim to every reader in every pass:**
   - *Contradicted*: the code does something the sentence says it does not, or does not do something
     the sentence says it does. This is a gap. It is filed.
   - *Imprecise, or says less than the code*: recorded in `.harness/ISSUES.md` and never filed, in any
     pass.

   With this bar, Run 9's T-013 would have been an `ISSUES.md` entry rather than a fourth pass, and
   Run 10's pass 4 already behaved this way.
3. **Every gap from one pass goes into one filing.** Each entry carries `file:line`, the quoted sentence,
   and the code that contradicts it. The fix Phase therefore receives the full list at once.

### Part 2: the Phase Reviewer checks documentation truth

*Rejected by Gate 2 on 2026-11-16; the proposal is kept below as it was measured.*

1. **What the Reviewer is given.** Besides the combined diff, the Reviewer gets the documentation lines
   the diff adds or edits, and the documentation lines that a grep finds for names the diff changes or
   removes. The grep uses the same name extraction as Part 1.
2. **How findings are classed.** A contradicted sentence is **Critical** and blocks under the existing
   severities in `POLICIES.md`, Review Standards. An imprecise sentence is **Minor**.
3. **A fix Phase is reviewed against its findings.** When a Phase exists to fix Verifier documentation
   findings, the Reviewer receives the finding list verbatim. It checks every entry, and greps for the
   flagged wording across all documentation, not only the flagged line. This is cause B in both runs.
4. **A Phase that touches no documentation pays nothing extra.** If it touches no doc file and the grep
   finds no documented name, the Reviewer gets nothing extra to read.

This is the article *Effective harnesses for long-running agents* (Anthropic) applied to documentation:
a feature is marked as passing only after it has been tested in the session that built it, and the check
is not left to the end.

## The proof that earns the merge

**Decided by the human, 2026-11-16:** proposals 1 and 2 merge into `main` only once they are shown to be
effective, measured rather than expected. The goal is faster, fewer errors and cheaper, with output
quality unchanged. **The gates and thresholds below were confirmed by the human on 2026-11-16**, before
any gate was run. **What would change them:** a gate whose fixture turns out not to measure what it
claims to (for example, a ground-truth sentence later shown to be true), reported with the evidence.

### Gate 1: replaying the Verifier sweep (Part 1)

- **Fixtures.** Three Kanso trees, each the tree its run's first Verifier read: `3d67d3e` (Run 9),
  `5d37d8d` (Run 10), and `0429684^` (Run 14).
- **Ground truth.** For each tree, every *contradicted* sentence that any pass of that run filed **and**
  that is present in that tree. Sentences that a fix introduced do not count. The list is written down
  before anything is replayed.
- **Arms.** The Part 1 sweep is the treatment. Today's reader prompt, on the **same model**, is the
  control. Each arm runs three times per fixture, because a model is not deterministic. The control arm
  separates the effect of the change from the effect of a newer model than the one that ran in October.
- **Pass condition:**
  - mean recall of the treatment ≥ 90%, and every single run ≥ 80%;
  - ≥ 90% of the treatment's reported contradictions are true, as checked by the owner;
  - cost per sweep ≤ 2× the control.
- **If the control already reaches 90%**, today's model has closed cause A by itself, and Part 1 is
  dropped rather than merged.

### Gate 1 result: Part 1 is rejected

Gate 1 ran on 2026-11-16 and failed. Its harness and ground truth are in `tests/replay/docs-truth/`:
`ground-truth.json` was written before any replay, and `replay.ps1` and `score.py` sit beside it. The
treatment text both gates measured is kept in `tests/replay/docs-truth/treatment/`. The gate cost about
$11 of model calls.

**How it ran, and where it departed from the plan above.**

- **Fixtures.** Two fixtures: Run 9's first-Verifier tree `3d67d3e` (12 contradicted sentences) and
  Run 10's `5d37d8d` (13).
- **Run 14 was left out.** Its first Verifier dispatched no reader: DoD 26's own grep found
  `README.md:102`, so there is no control prompt to replay. Its second pass filed sentences that are
  true, which that grep's wording forbade.
- **Each arm ran once, not three times**, on opus at medium effort.
- **Scoring.**
  - A ground-truth sentence counts as found when any finding names its file within three lines.
  - Where the extraction and the report's own citations disagreed, a person's reading decided
    (`adjudicated.json`: R9-06 and R9-12 both arms, R10-05 control).

**Results.**

| | Run 9 control | Run 9 Part 1 | Run 10 control | Run 10 Part 1 | Bar |
|---|---|---|---|---|---|
| Found, any class | 3/12 (25%) | 3/12 (25%) | 6/13 (46%) | 10/13 (77%) | mean ≥ 90%, each ≥ 80% |
| Found and classed *contradicted*, so filed under Part 1's own bar | | 2/12 (17%) | | 7/13 (54%) | |
| Cost per sweep | $2.46 | $3.25 (+32%) | $1.48 | $3.51 (×2.4) | ≤ ×2 |
| Minutes per sweep | 4.6 | 4.2 | 2.4 | 5.6 | |

Part 1 missed the recall bar on both fixtures and the cost bar on Run 10. The owner did not judge
precision: 11 contradictions outside the ground truth in Run 10, listed for that check. Precision could
not have rescued the gate, since recall alone fails it.

**What the numbers say.**

- **The sweep bought nothing on Run 9.**
  - It read every file in scope whole and found the same three sentences as the control, at 32% more
    cost.
  - On Run 10 it found four more, at 2.4 times the cost. The prize this ADR opens with is about $26 over
    three runs. A sweep that costs more on every pass, and does not find enough to end the loop in one
    pass, cannot win that back.
- **The bar lets contradicted sentences through.**
  - Part 1's bar files a *contradicted* sentence and only records an *imprecise* one in `ISSUES.md`.
    The same reader that applies the bar decides which is which, and given the bar it put true
    contradictions in the second class.
  - R10-06 (`README.md:246`, `edit.md:249`: the preview "calls `render(settings, touchedStickerKey)`",
    and the key is never passed) was reported only as imprecise. Under the bar it would have shipped.
    R10-08, "a tap selects a sticker", was too, more arguably.
  - Counted by what the bar would file, Part 1 found 2/12 on Run 9, *fewer* than the control's three,
    and 7/13 on Run 10.
  - So the bar, which looked free, trades a correctness loss for the one Verifier pass it would have
    saved (Run 9's T-013, about $4 and 17 minutes, the only such pass in Kanso's fourteen runs).
- **Recall is if anything overstated.** The only finding that matched R10-12 ("no pixel is computed")
  is about the cropper on out-of-memory, a different claim on an adjacent line. R9-07 matched a finding
  about renders at `EditPanel.kt:111` in the same way.

**Decided by the human, 2026-11-16:** Part 1 stops ("dừng đề xuất 1"). The question put was whether
any part of it makes Foreman cheaper, or more correct at a cost that does not rise much.

| Piece of Part 1 | Cheaper? | More correct? | Verdict |
|---|---|---|---|
| The sweep | No: dearer on every pass | Only on Run 10 | Out |
| The one bar | Saves one pass, once in fourteen runs | Less correct: it lets a contradicted sentence through | Out |
| One filing per pass | No pass in Runs 9, 10 or 14 came from split filings | No | Out |

The third piece also has no failure that earned it, so under the Ratchet it is not doctrine either.

**What would reopen Part 1:**
- A Kanso-style loop whose later passes find sentences the first pass's scope never listed, at a cost
  the per-pass sweep would undercut.
- Or a reader that keeps a contradiction out of the imprecise class reliably. That could be measured on
  these fixtures with `score.py`'s class field, before the bar is proposed again.

### Gate 2: replaying the Reviewer (Part 2)

- **Fixtures, positive.** For each ground-truth sentence, the Phase diff that wrote it or left it stale,
  found with `git log -S`. Also the two incomplete fixes: `837dd85` (Run 9, T-011) and Run 14's T-005
  commit.
- **Fixtures, negative.** At least five Kanso Phase diffs that touched documentation which a later
  Verifier judged true.
- **Arms.** The Part 2 Reviewer against today's Reviewer, on the same model, three runs each.
- **Pass condition:**
  - the treatment blocks ≥ 70% of the positive fixtures at the Phase itself;
  - it blocks **both** incomplete fixes;
  - it raises at most one blocking false positive across all negative fixtures;
  - Reviewer cost rises by ≤ 25% on Phases that touch documentation, and by 0 on Phases that do not.

### Gate 2 result: Part 2 is rejected

Gate 2 ran on 2026-11-16 and failed three of its four conditions. A fourth was not measurable as
written. Part 2 does not merge. The fixtures, scripts and scores are in `tests/replay/docs-truth/gate2/`:
`phases.json` was written before any replay, and `results/` holds `g2-scores.json` and the adjudication.
The gate cost about $33 of model calls.

**How it ran, and where it departed from the plan above.**

- **Fixtures.** Six positive Phases with twelve positive sentences, and five negative Phases, all from
  Kanso. The five positive Phases with a review are `5bf01db`, `1876047`, `133891e` and `5d37d8d` from
  Run 10, and `56eaca3` from Run 14. The sixth, `837dd85`, is Run 9's T-011 fix. The negatives are
  `2de1592`, `a9539a2`, `a168d78`, `cb1107b` and `390856c`.
- **The replay tree.** Each tree is the Phase Commit's files over its parent, with the parent as HEAD.
  Three groups were left out, each for a recorded reason:
  - Run 9's Phases 1 to 6: no transcript of their real Reviewer prompt survives.
  - Run 14's T-005 fix (`8ae996b`): the next Verifier filed sentences that are true. DoD 26's wording
    grep forbade those words, so the fix was not incomplete under the contradiction bar.
  - Every sentence that `phases.json` attributed to the owner's own commits.
- **Arms.**
  - The treatment is the real Reviewer prompt, plus the scope file and the Documentation truth
    paragraph, under this branch's `loop-reviewer`.
  - The control has two samples per Phase: the review the run really got, taken from the Kanso
    transcripts, and one replay of that same prompt today.
  - Both run on the same model and effort (opus, medium; the Capable tier).
  - **Each arm ran once, not three times.** The cost condition failed on eight of the ten paired Phases,
    so more repetitions could not have reversed the verdict.
- **Scoring.**
  - A positive sentence is *blocked* when a CRITICAL finding names its file within three lines of the
    sentence.
  - Every CRITICAL documentation finding outside the positives (48 in the treatment) was read against
    the Kanso code at the Phase Commit. The agent that ran the gate did this reading; the owner has not
    re-read them.

**Results.**

| Condition | Real review | Control replay | Part 2 | Bar | Held? |
|---|---|---|---|---|---|
| Positive sentences blocked | 0/12 | 3/12 | 7/12 (58%) | ≥ 70% | no |
| Positive Phases with a block | 0/6 | 2/6 | 4/6 | | |
| Incomplete fixes blocked | no Reviewer ran | no Reviewer ran | 0 of 1 measurable | both | no |
| Blocking false positives | | | 2 | ≤ 1 | no |
| Reviewer cost, 10 paired Phases | | $12.80, 24.5 min | $18.27, 31.9 min | ≤ +25% | no: +43% cost, +30% time |

**What the numbers say.**

- **The real review understates today's Reviewer.**
  - Measured against the real reviews, Part 2 looked like 7 against 0. Against a replay of the same
    prompt on today's model, it is 7 against 3, so the gain is four sentences over six Phases.
  - The real reviews were not blind to stale documentation either. At `5d37d8d` the real Reviewer filed
    five stale sentences about the cropper and the preview as CRITICAL.
- **The cost is paid on every Phase.**
  - Part 2 cost more on the negative Phases (+50%) than on the positive ones (+38%).
  - Its scope file sent the Reviewer to read old sentences, and the Reviewer then blocked them. Of the 46
    findings that are true contradictions, many were not this Phase's doing:
    - `docs/features/tool-screen.md:87-90` at `a9539a2` had been stale since an earlier run.
    - `docs/features/remove-background.md:105` at `1876047` named the wrong file before the Phase began.
    - Thirteen HSL sentences at `cb1107b` were made stale by that Phase, but the run had already planned
      a documentation Phase (`13cc612`) to rewrite them.
  - Blocking these moves documentation work earlier. It does not remove any.
- **The two false positives are the kind a rule would fix.**
  - `docs/adr/ADR-003…md:40`: an ADR is a historical record, not a description of today.
  - `StickerImage.kt:51`: a KDoc that is true in what it claims. The Reviewer read it as a claim about
    position.
- **The fix Phase.** At `837dd85` Part 2 missed the residue that `phases.json` expected:
  `EditToolRow.kt:74`, the Compare-only KDoc T-011.5 flagged in three other files. It did find a
  different residue: `README.md:34`, "Done renders and opens Result", which is the claim T-011.4 flagged
  in `edit.md`.

**A correction found while scoring.**

- `phases.json` attributed R10-01 (`README.md:82`, `:110`) and R10-02 (`edit.md:51`) to the owner's
  commits. In fact Run 10's Phase 2 (`5bf01db`) made them false when it replaced the tool row with the
  Stickers sheet, and Part 2 blocked both there.
- Counted after the fact, Part 2 blocked 11/16 = 69% and five Phases of six. That is still under the bar.
  Because the correction came after the results were seen, the pre-registered 7/12 stands as the result.

**Decided, 2026-11-16.** The human asked whether Part 2 deserves a place in Foreman on these numbers. It
does not: it misses three bars it was set before it ran. Its gain over today's Reviewer is four sentences
in six Phases. The Verifier's sweep catches those same sentences at the end of the run. The cost is a
Reviewer 43% dearer and 30% slower on every Phase, against an owner goal of faster and cheaper at
unchanged quality. A narrower Part 2 was considered:
- only sentences this Phase wrote or made false are CRITICAL;
- older stale sentences, or those a planned task will rewrite, are MAJOR and go to `ISSUES.md`;
- ADRs are left out of the scope.

It was not measured. Even if it met the cost bar, its gain would still be those four early catches, and
the human asked for the result to be recorded rather than for another round.

**What would reopen Part 2:**
- A real run in which a contradicted sentence passed its Phase and then cost the run at least one more
  Verifier pass that Part 1's single sweep did not prevent.
- Or a model change that makes the Reviewer's extra reading cheap enough to meet the +25% bar.

Reopening starts from the narrower rule above and re-runs this gate on the same fixtures.

### Gate 3: end to end in Foreman-Proving-Ground

This gate follows the owner's rule that a Foreman mechanism is proven there first. One full `/foreman`
run, with a PRD that changes a behaviour the app's `README.md` describes.

**Pass condition:**

- in at least one Phase, the Reviewer blocks a contradicted sentence, and the evidence names it;
- the run's Verifier needs at most 2 passes;
- the run reaches DONE, or DONE_PARTIAL only on criteria that wait for a person's signature;
- the whole run is recorded in `TELEMETRY.tsv`.

### Gate 4: no check is lost

- The diff to the verification steps in `ENGINE.md` and `POLICIES.md` only adds text.
- `verify-distributable` is green: parity, Pester, and the `ENGINE.md` size ceiling.

**Merge** happens when all four gates hold. Their numbers go into this ADR, and its status becomes
accepted. **A gate that fails** is reported with its numbers, the part it tests is revised or dropped,
and nothing merges on reasoning alone.

**Gates 3 and 4 were not run.** Both parts failed the replay gate that came before them, so there was
nothing left to run end to end in Foreman-Proving-Ground. Gate 4 is moot: the distributable is back to
`main`'s text. `verify-distributable` was green on 2026-11-16 after that removal.

## Considered Options

- **Do nothing.** This was the closest call. The whole prize is about 4% of Kanso's spend, and the
  Verifier did end every loop. It was rejected because causes B and C are correctness faults as well as
  costs. A fix that nobody checked against its finding, and a bar that depends on which reader turned up,
  are both ways for an untrue sentence to ship. Run 9 closed with stale KDocs in `ISSUES.md`. If Gate 1's
  control arm passes and Gate 2 shows the Reviewer's cost exceeding the savings, this option wins after
  all, on measurement. **It did, for both parts.**
  - Gate 2 measured the Reviewer's cost at +43% for four earlier catches in six Phases.
  - Gate 1 measured a sweep that cost more on every pass and found no more on Run 9. Its bar let a
    contradicted sentence through.
  - Foreman keeps today's behaviour, and the Verifier's re-check remains what ends a documentation loop.
- **Later Verifier passes re-check only the filed lines.** Rejected. This would be cheaper, but in Run 10
  it would have shipped "no pixel is computed", which only pass 3 found. It lowers quality, and the owner
  ruled that quality must not change.
- **Check documentation only by a grep criterion in the DoD**, as Run 14's criterion 26 did. Rejected.
  A grep finds wording someone thought to forbid. "No pixel is computed" could only be judged false by
  reading the sticker bake.
- **A dedicated docs Phase at the end of the plan.** Rejected. The docs would be written by a Worker that
  did not write the code, they would still need a Reviewer, and this does nothing for cause B.
- **The orchestrator checks documentation every Iteration.** Rejected. The orchestrator reads no source
  code ([ADR-041](./ADR-041-the-iteration-reads-no-source-code-and-a-wiring-worker-writes-shared-files.md)),
  and this check means reading it.

## Consequences

- **Nothing changes in Foreman.** `ENGINE.md`, `POLICIES.md`, `agents/loop-reviewer.md` and
  `capabilities/baseline.json` are byte-for-byte the text on `main` in both distributable copies. The
  script `bin/foreman-doc-scope.ps1` is gone from both. The Reviewer and the Verifier read exactly what
  they read before this ADR, so neither pays anything for it.
- **Kept for a future attempt.** `tests/replay/docs-truth/` holds both gates' fixtures, the replay and
  scoring scripts, the scores and adjudications (`gate2/results/`), and the exact treatment text both
  gates measured (`treatment/`: `ENGINE.md`, `POLICIES.md`, `agents/loop-reviewer.md`,
  `bin/foreman-doc-scope.ps1`). The replay scripts copy the treatment from there, so either gate can be
  re-run on a new model with one command per fixture.
- **What the replays showed about measuring.**
  - A run's own review is a weak control. Today's model, replaying the same prompt, blocked 3 of 12
    where the real reviews blocked none.
  - A finding that matches a sentence by file and line within three lines can be about a different
    claim on an adjacent line.
  - Both lessons belong in the next gate's scoring before its thresholds are set.
- **Not solved:** causes A, B and C all remain.
  - A sweep can miss a sentence.
  - A fix is not checked against its finding.
  - Each fresh Verifier sets its own bar.
  - Their cost in Kanso is about $26 over three of fourteen runs, the prize this ADR opened with. That
    cost is accepted as cheaper than either remedy measured here.
- **Not solved:** Verifier loops that are not about documentation. Run 7 took 4 passes over preview
  names and pictures (`5d0353f`, `b8a37cc`), and Run 3 took 3 over test failures. They may share
  cause A, an incomplete sweep, but that is not shown here and is out of scope.
- **Not solved:** the proof uses one repository, Kanso, with one owner's style of documentation. A
  repository whose docs are thin gains little, and one whose docs are generated may behave differently.
- **Open:** Run 10's pass 2 was not traced to a cause. If it turns out to be a fourth cause, the counts
  above change.
