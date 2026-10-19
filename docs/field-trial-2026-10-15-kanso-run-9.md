# Field notes: Kanso Run 9 (working log, not yet a field trial)

> **Finished 2026-10-19 12:30, `DONE_PARTIAL`** at Iteration 19 of 50. Outcome, cost and the five
> findings of the last day are in [the final section](#resumed-2026-10-19-the-verifier-to-done_partial).

Run 9 of Kanso: "the Edit screen becomes a real editor". Branch `loop/kanso-real-editor`, Autonomous,
both tiers at effort medium, Claude Code 2.1.300. Started 2026-10-15 14:50 (PID 7024), relaunched
after D-001 at 15:14 (PID 24460).

Raw evidence: `%TEMP%\loop-run-Kanso.log` and `%TEMP%\loop-run-Kanso.raw.jsonl`. Run 9 begins at
line 4611 of the raw stream (the first `init` before "Bootstrapping Run 9"). Earlier lines belong to
Run 8.

Each entry gives what happened, the evidence, what it cost, and whether it is Foreman's fault or the
engine's own slip.

---

## Bugs (Foreman's)

### B-1: the engine cannot reliably wait for its own subagents

- **What:** in Iterations 1 and 2, all 10 `Agent` calls (4 analysts, 5 Workers, 1 reviewer) returned
  `Async agent launched successfully` instead of a result. Claude Code 2.1.300 runs a subagent in the
  background unless the call passes `run_in_background: false`, and nothing in Foreman tells the
  engine to pass it.
- **How the engine coped:** with hand-rolled polling. It looped until a file the Worker was expected
  to write existed, then guessed with `sleep 20` or `sleep 60`. It grepped Claude Code's internal
  transcripts under `%TEMP%\claude\D--Valve-Personal-Kanso\<session>\tasks\` for
  `"stop_reason":"end_turn"`. It tried `sleep 150` and `sleep 45`, which Claude Code blocked. It
  called `Monitor` with no schema loaded (`InputValidationError: ... description is missing`).
- **Risk:** "the file exists" is not "the Worker is done". An iteration can build, review or commit
  while a Worker is still writing. Phase 1 (`30df435`) came out clean (703 tests, reviewed), so no
  damage was observed.
- **Self-corrected, not fixed:** in Iteration 3 the engine passed `run_in_background: false` on all
  four T-002 slices, and each returned a `[Subagent hand-back]` report. That was the engine's own
  choice in that iteration. Every iteration starts fresh, so the next one can regress.
- **Gap in doctrine:** `ENGINE.md:93` says a background subagent dies when the turn ends, but never
  says how to keep one in the foreground.

## Minor obstacles

- **M-1:** two compound bootstrap reads were denied by the permission layer (`... head -c 3000; ls
  .harness/archive; git log --oneline`). The engine split them and re-ran within seconds. Cause not
  reproduced.
- **M-2 (engine slip):** three heredoc quoting errors (`unexpected EOF while looking for matching
  '`) while writing task files. Each was retried through a Python script.
- **M-3:** one `ripgrep` timed out after 20 s, and one `Read` hit a path that does not exist. Both
  were harmless.

## Lesson from the human (2026-10-15): execution is not the scarce resource

The human's reading: the scarce resources are review, validation, understanding and maintenance.
Foreman is good at execution and weak at all four. Kanso's numbers support it:

- **Review:** Phase 1 (`30df435`) is 18 Kotlin files, +980 production lines and +1,339 test lines,
  reviewed by one reviewer in one pass. Its findings were deferred to later tasks, not fixed (B-1 also
  means the reviewer may have been read before it finished).
- **Validation:** `.harness/ISSUES.md` has 61 unticked human checks across Runs 3-8 (17, 2, 2, 18, 12, 10), and 0 ticked.
  Every run ends `DONE_PARTIAL` and adds more.
- **Understanding:** the reasoning (DoD, assumptions, history) lives in `.harness/run/`, which is
  deleted at the end of every run.
- **Maintenance:** later runs clean up after earlier ones: Run 3 (previews), Run 4 (one class per
  file), Run 9 (removes Run 8's apply-one-change-at-a-time workaround).

Candidate responses, ranked: cap a Phase at what a person can review (~300-400 production lines, with
a "how to read this diff" note); make unsigned checks block or warn the next `/foreman`; add a
maintainability reviewer whose findings are fixed in-phase; keep a decision log in `knowledge/`.
Nothing here is doctrine yet.

## Log after 16:30

<!-- appended as the run goes -->

- 16:50 Phase 2 committed (`28adca7`). Iteration 3's Workers ran in the foreground
  (`run_in_background: false`); its review findings were fixed in-phase, not deferred.
- Iteration 4: one shell command exited 2 after printing Kotlin source (engine slip, M-class).
- 17:41 Phase 3 committed (`319c028`). The fresh-context review caught a real DoD 4 defect that
  every test missed: the conflated filter preview dropped any render whose intensity had moved on,
  so on the A13 the photo would freeze during a drag (tests use a fast fake processor). It was fixed
  in-phase (`ToolViewModel.kt:514` now publishes whenever the filter is unchanged). This counts in
  favour of the reviewer.
- **M-4:** the Phase 3 commit body is empty apart from the co-author line. Phases 1 and 2 carried
  their evidence and review summary. The commit-message contract is not enforced.
- 18:16 Phase 4 committed (`e93d8d3`): a real cropper with handles, drag and pinch. 18:17 the owner
  paused the run after Iteration 5 while it waited out the five-hour quota (92%); `59f2581` keeps
  `.harness/run/` on the branch. The 2026-10-15 raw logs were gone from `%TEMP%` by the next morning.

## Resumed 2026-10-16

- 10:51 relaunched (PID 13072, Claude Code 2.1.301), resuming at Iteration 7 of 50; skills already
  current. The raw stream restarts here, so `loop-run-Kanso.raw.jsonl` holds only the resumed part.
- **B-1 regressed, as predicted:** Iteration 7 (fast tier, sonnet) launched two Workers at 10:53:09
  and 10:53:22 without `run_in_background: false`; both returned `Async agent launched`. The engine
  then waited blind with `timeout 100 bash -c 'sleep 90'` and `timeout 280 bash -c 'sleep 270'`,
  which also gets around Claude Code's block on long foreground sleeps. Iteration 3's
  self-correction did not carry over.
- 11:46 Phase 5 committed (`94027e9`, T-005 and T-006 together): Done opens a Result screen with
  Share, Save and Go home. **B-1 did no damage here:** all four Workers (two production slices, two
  test slices) reported `completed` in the raw stream before the commit; the blind sleeps simply
  happened to be long enough. Review fixes were applied in-phase; 19 approved baselines re-recorded.
  Iteration 7 took 55 min.
- 11:46 the runtime waits 2 h 34 min for quota. Verified against the raw event: `rateLimitType`
  `five_hour` at 91%, `seven_day` 28%, so the wait is the right window (not the Calendar-Note bug).
- 19:11-19:36 **ADR-041 test** (Foreman branch `experiment/engine-reads-no-source`, installed in Kanso as
  `11bd90f`, one iteration via `-MaxIterations 10`). Phase 6 committed (`99ad635`, build green), all nine
  tasks complete, DONE-candidate recorded. Iteration 10 cost $6.69 in 24.7 min (Sonnet $0.91, Opus $5.78)
  against Iteration 7's $14.52 in 55 min. Orchestrator: 36 turns, cache read 1.9M (Iteration 7: 107
  turns, 15.4M), peak context 96K (230K), zero source files read; its only repository reads were the
  Iteration 9 debris diff during Recover, a docs grep and six screenshots. Not shown: a separate Wiring
  Worker (the shared ADR and docs went to an ordinary Worker), and a like-for-like task (Phase 6 is docs
  and pictures, Phase 5 was Kotlin). B-1 persisted (all four agents in the background, `sleep 15` polls).
  M-4 repeated: the Phase 6 commit body is empty.

## Resumed 2026-10-19: the Verifier to DONE_PARTIAL

- 11:19 relaunched (PID 20288, Claude Code 2.1.301) after two `chore(foreman)` commits: Iteration 10's
  telemetry and agent prompts left uncommitted (`28df773`), and the skill update that brought ADR-041
  from `main` (`3d67d3e`, `ENGINE.md`, `POLICIES.md`, worker prompt and `run.ps1` hash-identical to
  Foreman `5b23092`). The two commits moved the counter from 10 to 12, so the run resumed at Iteration 13.
- 12:30 `Status: DONE_PARTIAL` at Iteration 19 (`1cfb66a`); branch pushed as `2d26273`.

| Iter | Tier | What | Time | Cost | Five-hour quota after |
|---|---|---|---|---|---|
| 13 | opus | Verifier: R6 and criterion 34 gaps, Phase 7 filed | 10 min | $5.88 | 38% (from 13%) |
| 14 | sonnet | Phase 7 (`837dd85`): Saved rename, docs | 20 min | $0.76 | 46% |
| 15 | opus | Verifier: one false doc sentence, Phase 8 filed | 5 min | $2.36 | |
| 16 | sonnet | Phase 8 (`87a3f9b`) | 5 min | $0.21 | |
| 17 | opus | Verifier: no false sentence, four that "say less", Phase 9 filed | 13 min | $3.80 | 75% |
| 18 | sonnet | Phase 9 (`2a272fe`) | 8 min | $1.04 | 81% |
| 19 | opus | Verifier: all green, `DONE_PARTIAL` | 9 min | $2.43 | 92% |

The day cost $16.48 in 70 min of engine time and 79 points of the five-hour window. Run 9 in total:
$70.37 over 5 h 54 min recorded, plus Iteration 9, which left no telemetry row when the machine shut
down. Final state: 812 unit tests, lint, assemble and `verifyRoborazziDebug` green on a fresh run. Not
`DONE` because of Tier-3 assumptions A-001 (Loop Branch, not `main`; criterion 29), A-003 (Back from
Result keeps the undo stack; criterion 11) and A-009 (R6 removes "Saved" as a screen name only), and
because criteria 20-23 and 34 await a person.

### B-1 held for a third day, and it hides cost

All four Iteration 14 Workers were launched without `run_in_background: false`. Two Verifiers this
time waited with a `Monitor` and an `until grep -q "EXIT="` loop on their own Gradle log rather than a
blind sleep, which is better, but the Workers were still polled. New on this day: **the cost of a
background Worker does not appear in the iteration's result.** Iteration 14 recorded $0.76 while four
Workers helped change 31 files (`837dd85`) and the five-hour window rose eight points (38% to 46%).
`TELEMETRY.tsv` and every cost figure built on it undercount any iteration with background Workers.
The same column undercounts cache reads in general: it logs the orchestrator's only (Iteration 13:
5.9 M logged, 11.2 M in the result's `modelUsage`).

### B-2: the orchestrator edited source code, against ADR-041

Iteration 14's orchestrator ran `git mv strings_saved*.xml` and a ten-pattern `sed` rename of the
`saved_*` string ids across `app/src` itself (11:30:03-11:30:10), before launching any Worker. The
Verifier had written the instruction into the plan ("Iteration first: `git mv` ..."), so the breach
came from the engine's own handoff, not from the human. No damage: the grep afterwards found no
`saved_` left and the build was green. ADR-041 forbids reading source in the Iteration; nothing stops
the Verifier from planning work for the Iteration that does exactly that.

### B-3: the Issues Report cannot be archived

The Verifier tried to move Runs 1-8's settled notes out of the 67 KB `.harness/ISSUES.md` into
`.harness/archive/` with `Write`, was denied, and left the file whole, "as in Run 7". The archive
step ADR-040 describes has now been refused in two runs, and the report grows every run.

### B-4: criterion 34 is enforced as "complete", not "true"

The DoD asks that the Edit docs be **true**. Each Verifier used a fresh Capable reader, and each
found something new: seven problems (Iteration 13), one false sentence (15), then no false sentence
but four that "say less than the code does" (17). Each finding cleared the DONE-candidate and filed a
Phase. Three docs-only phases and three Verifiers cost about $10 and some 45 points of quota, and
none of it touched behaviour. The run converged, but only because the fourth reader happened to
accept. Nothing fixes the bar a fresh reader holds the docs to, so a run can loop on it.

### B-5: an open notification shade means "in use", so the A13 was never driven

The owner connected the A13 at 11:22 for the device criteria. Iteration 19's Verifier reported "the
A13 showed the notification shade, so it was not driven", and criteria 20-23 went to the human
checklist. This is Run 8's lesson 3 again ("in use" judged by focus), with a new trigger: the shade
is system UI, not another app. Three runs in a row have now skipped the owner's phone.

### Smaller

- Workers' `Grep`/`Glob` with brace patterns returned nothing, three times in a row (11:30:25-48);
  each fell back to one file at a time. Cause not reproduced.
- `Timeout (after-result) killed the engine process tree` after Iterations 17 and 19: harmless, the
  status stood.
- M-4 half-recurred: the four Verifier commits carry full bodies, but each Phase commit's body is
  one paragraph with no review summary (`837dd85`, `87a3f9b`, `2a272fe`).
