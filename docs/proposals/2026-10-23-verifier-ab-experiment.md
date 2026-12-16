# Does #8 cut cost without costing output quality? A/B plan, not yet run

Written 2026-10-23, after proposal #8 was restored from the stash onto `feature/verifier-proves-once` and
reshaped by what the Kanso Run 9 replay and the other team's harness showed. Nothing here has been run
against a model. The question the human asked: **does this cut cost without trading away the quality of the
code that comes out?** The replay below answers a narrower one (what the scope script decides); the
experiment answers the real one.

## What #8 is now (the change under test)

- `bin/foreman-verify-scope.ps1`: FULL / INCREMENTAL / EXPANDED from a ledger, the diff since each proof and
  the stack's risk profile; `-Final` refuses a `DONE` not PASS-valid at HEAD; `-Units <doc>[#Heading]` prints a
  document's sentences with their hashes.
- A docs criterion (`deps.docs`) is proved a sentence at a time: the ledger's `claims` carry one row per
  sentence (hash, status, `cites`). A sentence is read again when it is new or changed, when its claim is not
  PASS, when a file it cites changed, when it cites nothing, or when a backticked file it names resolves to no
  tracked file. The reference check is code and costs no tokens.
- Removed: the "cost signal" that forced FULL when most reading proofs were in scope. The Kanso replay showed
  it forced FULL on every pass, because only three criteria were reading proofs and a docs phase touched all
  three; it had never been earned by a failure.

## What the replay showed (offline, no quota)

Kanso Run 9's four Verifier passes, replayed through the script on the real commits (`3d67d3e`, `837dd85`,
`87a3f9b`, `2a272fe`) with a synthetic ledger built from the DoD text and each pass's committed evidence:

| Pass | Original | With the cost signal | Without it, docs by sentence |
|---|---|---|---|
| 2 | all 40 criteria, whole documents | FULL | EXPANDED, 14 to 67 of 82 sentences |
| 3 | all 40 | FULL | INCREMENTAL, 5 to 62 of 82 |
| 4 | all 40 | FULL | INCREMENTAL, 8 to 62 of 82 |

The low end assumes every sentence cites the code it concerns; the high end assumes only the files and
classes a sentence names. A real Verifier lands between, so **the quality of `cites` decides the saving**.
What the replay does not show: tokens, quota points, or any saving in reading code (the KB figure it
prints counts whole cited files and exceeded the original in pass 2, so it is not evidence). The script is
`verifier-ab-experiment/replay.py`; run it as `python replay.py <clone-of-Kanso> C` (or `D`). It expects a
clone of Kanso whose `loop/kanso-real-editor` history is present, and installs the scope script from the
Foreman checkout path hard-coded at its top.

## What the other team's harness showed

From their `verify-contract.md`, `environment.md`, ADR-042 and ADR-043 (their words, relayed 2026-10-23):

- Their gate is code only: build, tests, lints, spec and wiring checks. They **turned off** the model that
  read business logic and design (ADR-042: its score swung and cost quota), and they do **not** check that
  documents match code; they say regaining that would need a deterministic gate.
- Criteria are commands in a config file, exit 0 passes; the model cannot overrule a failing command; what a
  person sees wrong becomes a new gate.
- They run every step; cost is cut by a fingerprint cache over five inputs and a fail-fast pass over changed
  files. Their ADR-043: a rule outside the hashed inputs hit the cache and never ran, and an empty test suite
  stayed green until `tests-actually-ran` / `min_tests` were added.
- They have no measured quota saving.

What we took: code is the gate, and a missing dependency must fall to "read it", not "carried". What we added:
reading by sentence, because Foreman sells verified claims about documents and cannot drop that check.

## The experiment

**Arms.** Same PRD, same base commit, same model, same effort; only the Foreman under test differs.

| Arm | Clone | Foreman | Setup commit |
|---|---|---|---|
| A (control) | `D:\Valve\Personal\Kanso-ab-verify-a`, branch `ab-verify-a` | `main` (no #8) | `885bb69` |
| B | `D:\Valve\Personal\Kanso-ab-verify-b`, branch `ab-verify-b` | `feature/verifier-proves-once` | `1c203cc` |

Both clones start from Kanso `325f0f2` (the commit before Run 9's bootstrap), carry `.harness/loop/` from
the arm's Foreman, and differ from each other in nothing else. They are local only and are not in this
repository. If a clone is missing, or arm B's `.harness/loop/` no longer matches the branch tip, rebuild it:
clone Kanso, `git checkout -b ab-verify-<a|b> 325f0f2`, replace `.harness/loop/` with
`git archive <ref> .harness/loop` (`main` for A, the branch tip for B), set `capable.model` to `"sonnet"` in
`.harness/loop/models.json`, copy `verifier-ab-experiment/PRD-40.md` to `PRD.md` and `local.properties` from the
Kanso checkout, commit.

**Model.** Sonnet at every tier, no Opus anywhere (human, 2026-10-23): `models.json` says `sonnet` for both
tiers in both arms, and the run passes `-Model sonnet`.

**Work.** About 40% of Run 9: `PRD-40.md` keeps the fixed 60% photo and the row of four tools, the Rotate and
Adjust sheets, live preview, session settings, Undo, the floating pill, and the rewrite of `README.md` and
`docs/features/edit.md`. It drops the real cropper, Compare, Done and Result, the Discard prompt, the ADR,
`CONTEXT.md` and every device check. Roughly 16 of Run 9's 40 criteria; the cut is the operator's guess, not a
measured share. The documents stay in because they are what claims narrow.

**Launch** (from the clone root, one arm at a time; start through WMI as `/foreman` step 4 does, so the process
outlives the session):

```
powershell -NoProfile -File .harness/loop/run.ps1 -Mode Autonomous -Model sonnet -MaxHours <h>
```

Suggested: sequential, A then B, `-MaxHours 4`, one run per arm. Record the five-hour window's reading at the
start of each arm: the two arms land in different windows and that number is the only way to correct for it.

**Cost measures** (from each clone's `.harness/TELEMETRY.tsv`, rows added after the setup commit, and the raw
stream `%TEMP%\loop-run-<repo>.raw.jsonl`): tokens, USD and quota points of the Verifier Iterations only; the
number of Verifier Iterations to the end; wall time.

**Quality measures** (never a model's own score, which the other team found unstable). Run the same procedure
on both final trees, from a clean checkout:

1. the whole test suite, `lintDebug` and the screenshot tests: pass / fail counts;
2. the scope script's reference lint over `README.md` and `docs/features/edit.md`: unresolved files;
3. false document sentences left after the run: a fresh **Sonnet** reader, given the same prompt and the same
   two documents for both arms, lists every sentence the code does not back; count them;
4. what the Verifier let through: criteria PASS at the end that fail on a fresh full re-proof of the final
   tree (a FULL scope run by hand, same Sonnet);
5. for B only: how many times `-Final` refused a `DONE`, and whether each refusal was right.

**Failure conditions, fixed before running.** B fails if it leaves more false document sentences or more
criteria wrongly PASS than A, or if its Verifier Iterations are not cheaper than A's by a margin larger than
the run-to-run spread seen in A's own Iterations. B passing on one run is weak evidence; see below.

## What this plan does not settle

- One run per arm cannot separate a real saving from run-to-run variation; a second pair is the cheapest fix.
- If B's Verifier writes poor `cites` (empty, or the wrong files), the result measures that habit, not the
  design; read B's `claims` before reading its cost.
- The slice has two documents and few phases, so it may not produce two Verifier passes at all; if A ends in
  one pass there is nothing to narrow and the run says nothing about #8.
- The Opus-free setting changes how many gaps the Verifier finds, so the numbers do not transfer to a run at
  the Capable tier.
- The quality procedure in 3 and 4 still has to be written down as a script; until then it is by hand.
- Nothing here measures #9 or #10.
