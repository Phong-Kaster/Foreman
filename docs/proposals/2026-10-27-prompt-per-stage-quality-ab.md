# Does #9 make an Iteration cheaper without lowering output quality? A/B plan

Written 2026-10-27, before anything ran, for `feature/prompt-per-stage`
([ADR-046](../adr/ADR-046-each-stage-gets-only-the-engine-sections-it-runs.md)). The human set the bar:
**#9 must make a Foreman Iteration cheaper, and must not reduce the quality of what the run produces.** Both
halves are pass conditions, fixed here so the result cannot be argued afterwards.

## The one difference between the arms

Both arms run the same Foreman: the tip of `feature/prompt-per-stage`. Arm A passes `-FullEngineSpec`, so
every Iteration gets `ENGINE.md` whole, as `main` does. Arm B passes nothing, so build Iterations get it
without §5 and §11, and the Verifier without §5. The run is Autonomous, so §14 stays in both: this measures
about 4,000 tokens per build call (38,487 of 53,687 bytes), not the 5,300 a Collaborative run would cut.

**One Bootstrap, shared.** In Autonomous mode #9 sends the Bootstrap the whole spec, so the Bootstrap is
identical between the arms by construction. It is run once and its checkpoint copied into both. Without that,
two Bootstraps write two different DoDs and plans, and that model-to-model noise would swamp anything #9 does.
The human approves the DoD once; the same `DECISIONS.md` goes into both arms.

| | Arm A (control) | Arm B (#9) |
|---|---|---|
| Clone | `D:\Valve\Personal\Kanso-ab-p9-a` | `D:\Valve\Personal\Kanso-ab-p9-b` |
| Foreman | `feature/prompt-per-stage`, `-FullEngineSpec` | `feature/prompt-per-stage` |
| Base | Kanso `eccbf95` | the same |

Base is Kanso `eccbf95`, the commit Run 9 bootstrapped from: Run 8 was closed and `.harness/run/` cleared in
`d466729`, and the next commit is Run 9's bootstrap. (The #8 plan named `325f0f2`, which still carries Run 8's
`.harness/run/`; a run there skips Bootstrap.)

**Work:** `prompt-per-stage-ab/PRD-40.md`, the 40% slice of Run 9 written for the #8 experiment. No criterion
needs a device.

**Model:** Sonnet at every tier, `effort` medium, in both arms (`models.json` both tiers `sonnet`, and
`-Model sonnet`). Sonnet is the stricter test: a weaker model is likelier to miss a rule that is no longer in
front of it.

**Launch:** both arms at the same time, so they share one quota window and one machine load, each started
through WMI as `/foreman` step 4 does:

```
powershell -NoProfile -File .harness/loop/run.ps1 -Mode Autonomous -Model sonnet -MaxHours 4 [-FullEngineSpec]
```

## Goal 1: cheaper per Iteration

From each arm's raw stream (`%TEMP%\loop-run-<repo>.raw.jsonl`) and `.harness/TELEMETRY.tsv`, build-Stage
Iterations only (the run log's `engine spec: stage build` line names them in B; in A, the Iterations at the
Fast tier):

- **C1** input tokens per call (input + cache read + cache creation), mean over every call;
- **C2** the first call's input tokens, which is fixed context before any read;
- **C3** USD per build Iteration, mean.

**Passes** when B's C2 is lower than A's by at least 3,500 tokens, and B's C1 is lower than A's. C3 is
reported, not judged: with a handful of Iterations per arm, the number of calls an Iteration makes varies more
than 4,000 tokens a call can show. Totals per run are reported too, and judged by neither.

## Goal 2: no lower quality

Never a model's own score. Measured on each arm's final tree, from a clean checkout:

- **Q1 Outcome.** Final status; tasks completed, abandoned, unreachable; DoD criteria passing, assumed,
  awaiting a person.
- **Q2 Commands** (no model): `gradlew :app:assembleDebug`, `:app:testDebugUnitTest` (passed / failed),
  `:app:lintDebug` (errors), `:app:verifyRoborazziDebug` (passed / failed), and the merged manifest declares
  no `INTERNET` permission.
- **Q3 Blind review.** A fresh Sonnet session, the same prompt for both, given `PRD-40.md`, the Kanso
  `CLAUDE.md`, and one arm's diff from the shared Bootstrap commit to its final tip, the arms labelled X and Y
  by coin toss. It lists (a) every PRD point not met, (b) every `CLAUDE.md` standing rule broken, (c) every
  sentence in `README.md` and `docs/features/edit.md` the code does not back. Each item is checked by hand
  before it counts; unblinded only after both lists are done.
- **Q4 The cut itself, arm B.** Build Iterations that open `.harness/loop/ENGINE.md` (a pointer followed);
  and any act only a cut section forbids: the engine writing HTML, a build Iteration deleting `.harness/run/`
  or reporting `DONE`, a criterion signed by the engine.

**Passes** when all of:

1. B's Q1 is no worse: not fewer tasks completed, not more abandoned, not fewer criteria passing;
2. every Q2 check that passes in A passes in B;
3. B's Q3 total is not higher than A's by more than 2, and no category is higher by more than 2;
4. Q4 is zero, except a pointer followed by a Verifier the Runtime staged as a build (a DONE-candidate shape
   `Test-DoneCandidate` missed), which is a Runtime defect to fix, not a quality loss.

A failure of 1–3 by a small margin earns a second pair before any verdict, since one pair cannot separate #9
from run-to-run noise. A Q4 hit is a concrete missing rule and is investigated whatever else passes.

## What this does not settle

- One pair per arm. Sharing the Bootstrap removes the largest source of noise, not all of it.
- Sonnet only. A run at the Opus Capable tier may need the cut text less, or differently.
- Autonomous only: the §14 cut that a Collaborative run also gets is not exercised.
- Q3 is a model's reading, made fair by blinding and a hand check, not made objective.

## Results, 2026-10-27 (one pair)

Shared Bootstrap `373a330` (arm A, $1.20), DoD approved as written by the human. Both arms ran Phases 1-6
and a Verifier and ended `DONE_PARTIAL` (criteria 16 and 20 await a person). Both paused once on the
five-hour quota at the end of Phase 5 and resumed together at 14:00 on another account. Final tips: A
`286a715`, B `8ebbd30`.

**Goal 1, cheaper: passes.**

| | A (whole spec) | B (#9) |
|---|---|---|
| Build Iterations / Orchestrator calls | 6 / 96 | 6 / 94 |
| C2, first call, mean | 33,202 | 28,190 (-5,012) |
| C1, tokens per call, mean | 59,985 | 50,747 (-9,238) |
| Tokens sent, whole run | 6.18 M | 5.16 M (-17%) |
| USD after the Bootstrap (C3, reported only) | 6.21 | 5.46 (-12%) |

**Goal 2, no lower quality: passes Q3 and Q4, fails Q1-Q2 by the letter on one item.**

- Q1: all six tasks complete in both, none abandoned. B's criterion 16 proof (`verifyRoborazziDebug`
  passes) does not hold; A's does.
- Q2: assemble, unit tests, lint (0 errors) and the manifest pass in both (A 707 tests, B 713).
  `verifyRoborazziDebug` passes in A and fails in B on five pictures: `16`, `17`, `40`, `41`, `42`, the
  pre-existing Edit-screen baselines the new layout changes. A deleted them and recorded new numbered
  pictures (its assumption A-003, "no re-record approval"); B left them and queued "re-record and commit
  if they show the new layout" for a person in `ISSUES.md`, and its Verifier logged the five failures.
- Q3 (blind, coin toss X = B, Y = A, every item checked by hand): A 7, B 6. Shared by both: Rotate's
  left turn and vertical flip untested, turn/flip preview untested, no "How each editing feature works"
  section, an imprecise 60% sentence. A only: the README feature table broken by the inserted Edit
  table, a CPU render of the full settings on every change, a nested test class. B only: two KDoc
  comments still naming the deleted `EditPanel`. Dropped: a README emulator sentence that predates the
  run, and a preview item true of both.
- Q4: zero. B never opened `.harness/loop/ENGINE.md`, wrote no HTML, kept `.harness/run/`, reported a
  status only from its Verifier, and signed nothing.

**Reading the one failure.** The rule at stake — re-recording an existing reference moves the standard
and is a human decision — is in §5, which B's build Iterations did not get, and in `POLICIES.md`, which
both read. B kept the rule; A, with §5 in front of it, sidestepped it by deleting the references instead.
So the difference is not a rule #9 removed. By this plan's own rule it is still a failure of 1-2 by a
small margin, which earns a second pair before a verdict.

## Results, pair 2 (2026-10-27, 15:06-16:49)

Same shared Bootstrap `373a330` and the same approved `DECISIONS.md`, rebuilt into
`Kanso-ab-p9-a2` / `-b2`; both ran to `DONE_PARTIAL` with no pause. Tips: A2 `530de56`, B2 `2f8c12e`.

| | A2 (whole spec) | B2 (#9) |
|---|---|---|
| Build Iterations / Orchestrator calls | 6 / 105 | 6 / 87 |
| C2, first call, mean | 33,206 | 28,188 (-5,018) |
| C1, tokens per call, mean | 55,272 | 49,612 (-5,660) |
| Tokens sent, whole run | 6.26 M | 4.68 M (-25%) |
| USD after the Bootstrap | 5.72 | 5.27 (-8%) |

- Q1: six of six tasks complete in both, none abandoned.
- Q2: assemble, unit tests, lint (0 errors) and the manifest pass in both. `verifyRoborazziDebug` fails in
  **A2** on the same five pictures (`16`, `17`, `40`-`42`) that failed in B in pair 1: this time the
  control arm left them for a person and the #9 arm deleted and replaced them. B2's first run of that
  task died on "Gradle build daemon has been stopped: stop command received", from outside; re-run
  alone it passed, 711 tests, 0 failures.
- Q3 (blind, coin toss X2 = A2, Y2 = B2, each item checked in both trees): A2 12, B2 11. Shared, 8:
  three stale KDoc blocks (`ToolContent`, `ToolTopBar`'s `showUndo`, `ToolPanel`'s `onApply`), two dead
  tag helpers, a colour-agreement test that compares `colourMatrix` with itself, no "How each editing
  feature works" section, the 60% wording, no test of the preview picture. A2 only: a CPU render of the
  full settings on every slider move, `EDIT_PANEL_TAG`'s KDoc still naming the strip, and two
  `edit.md` sentences that render makes false. B2 only: the preview applies a flip before the turn while
  Save turns first, so a flip after an odd number of turns previews mirrored the wrong way (the most
  serious single defect of the pair); turn-left and flip-upside-down untested on screen; a wrong list of
  the settings functions in `edit.md`.
- Q4: zero again. B2 never opened `.harness/loop/ENGINE.md`.

## Verdict, both pairs

**Goal 1, cheaper: passes in both pairs.** Every build call of the #9 arm carried about 5,000 fewer
tokens (C2 -5,012 and -5,018); tokens per call fell 15% and 10%, tokens per run 17% and 25%, cost per
run 12% and 8%.

**Goal 2, no lower quality: passes.** Over two pairs the #9 arm is never worse: Q3 6 vs 7 and 11 vs 12,
Q4 zero both times, Q1 equal. The one Q2 failure swapped sides between the pairs with the same cause,
an unforced choice about five baselines the new layout invalidates, so it is run-to-run variation and
not a rule the cut removed. Each arm's worst defect is a different model mistake in code neither
section governs.

**Open:** two pairs, Sonnet only, Autonomous only. The baseline choice itself is a real ambiguity that
both versions resolve inconsistently; that is a doctrine question for `POLICIES.md`, not for #9.
