# Foreman fixes to make, by severity

The owner's to-fix list for Foreman itself, ranked, so it can be read in one place. Each line points at the
evidence in [`2026-11-17-photo-edit-toolbox-run-findings.md`](./2026-11-17-photo-edit-toolbox-run-findings.md)
(item numbers). Collected from the Photo Edit Toolbox runs P4–P9 (2026-11-30 → 2026-12-03); the rows marked
**Fixed** below are done.

**Asked by the owner, 2026-12-02:** "lưu các lỗi cần sửa của foreman vào main để tớ có thể dễ dàng xem lại khi
cần thiết". **Constraint:** the roadmap rule of 2026-11-17 forbids Foreman code changes while the toolbox phases
P0–P9 run; fixing any item below needs the owner's go, a branch from `main`, an ADR where behaviour changes, and a
Proving Ground run before it is called verified.

**Fixed, 2026-12-04** (asked by the owner, 2026-12-03): items 2, 3 and 13 by
[ADR-059](../adr/ADR-059-a-run-does-not-lose-work-or-go-silent-at-the-edge-of-a-bound.md), item 1 by
[ADR-060](../adr/ADR-060-the-runtime-copy-never-enters-the-consumers-history.md), both proven on the Proving
Ground; item 15 by [ADR-061](../adr/ADR-061-a-regeneration-never-undoes-a-hand-edit-to-project-md.md) in
Foreman-Knowledge, proven on a copy of the toolbox's knowledge store. Each row says what was built and what is
still open.

## Severity

- **Stops the run:** the run ends or fails and a person must act.
- **Costs hours:** the run recovers by itself but loses time on every phase.
- **Costs quality:** nothing stops; the work is weaker or a call is wasted.

## The list

| # | Severity | Problem | Seen | Mitigation today | Proposed fix | Items |
|---|---|---|---|---|---|---|
| 1 | Stops the run (policy) | **Fixed (ADR-060):** `run.ps1` excludes `/.harness/loop/` and `/.harness/org/` at launch and stops the run `FAILED` if a commit tracks the copy anyway; open: a branch that already carries it is not cleaned. The engine commits `.harness/loop/` (the distributable) into the consumer's history; in the toolbox it names the app the code was first copied from, which that repository forbids. History had to be rewritten before merging. | P7 `8f6e0f0`, P6 `019e638` | `/.harness/loop/` and `/.harness/org/` added by hand to `.git/info/exclude` in both toolbox clones; nothing protects other consumers | `/foreman` step 2 writes `/.harness/loop/` to `info/exclude` (as step 0a does for `.harness/org/`); the Runtime refuses a checkpoint whose diff touches `.harness/loop/` | 96 |
| 2 | Costs hours | **Fixed (ADR-059):** the prompt names the Iteration's deadline and `ENGINE.md` §6.8 persists green work and defers the review with under 30 minutes left; open: not yet seen on a real 90-minute Iteration. The 90-minute hard cap cuts iterations whose full suite (~19 min, 2210+ tests) runs three or four times: 9 cuts in four phases (P5 ×2, P7 ×2, P6 ×4, P9 ×1); P6 alone lost about 6 h mid-flight. | every phase since P5 | none; the runtime resumes and re-runs the suite | commit a checkpoint as soon as the suite is green and run the review in the next iteration, or let the Runtime extend an iteration whose suite with a known duration is running | 87, 97 |
| 3 | Stops the run | **Fixed (ADR-059):** a missing executable is waited for three times (1, 2, 3 minutes) before `FAILED (launch)`. A Claude Code self-update at the moment of a launch made the runtime exit with `FAILED (launch)` ("cannot find the file specified"); unattended, the run would have stood still until someone looked. | P7, 2026-12-02 05:12 | the supervisor relaunched by hand | on a launch error where the executable is missing, wait and retry a few times within a named budget before giving up | 95 |
| 4 | Stops the run | **Fixed (ADR-063):** `bin/foreman-stop-gradle.ps1` stops this repository's wrapper JVMs and workers and, given the locked file, a daemon holding it that serves no other project; `POLICIES.md` tells the engine to call it; reproduced and freed on a clone of the Proving Ground (2026-12-08); open: not yet seen in a real run. The engine stopped its own test run with `TaskStop`; the Gradle client and test worker survived and locked `classes.jar`; every later build failed, `gradlew --stop` was denied, the run ended `FAILED` asking for a person. | P5, 2026-12-01 11:01 | the supervisor killed that repository's Gradle processes by PID | a Recovery Wrapper that stops only the Gradle processes started from this working directory (never `gradlew --stop`, which stops other projects' daemons), called on a locked file under `build/` or between iterations | 88 |
| 5 | Costs hours | **Fixed (ADR-066, ADR-068):** the Runtime runs the suite once per HEAD and the Verifier reads the result; a task and its follow-ups get the task and two rounds, counted by the Runtime, and what a third round would carry goes to `ISSUES.md`. Replayed on P5 it saves 67 minutes of the 4 h 37 min. Open: not yet seen in a long run. The Verifier re-runs the whole suite on the very HEAD the last iteration proved green; review follow-ups chain on one feature (Lock head: five tasks) and the per-task 3-attempt rule never stops them. P5 ended 4 h 37 min after its last planned task. | P5 | owner's speed ruling: minor review findings go to `owner-review.md`, not new tasks | reuse same-HEAD suite evidence in the Verifier; count review follow-ups per feature and send the rest to the owner after two | 89, 90 |
| 6 | Costs hours | **Fixed (ADR-067):** a hook refuses the engine a second Gradle run of this repository while one is going, and Workers compile one at a time; open: the Runtime's own verification commands against a run left over from the Iteration before. Two Gradle runs at once in one project killed a test JVM (`EOFException`). | P6 T-001 | the engine noticed and redid them one after the other | a Constraint or wrapper lock: one Gradle invocation per project at a time | 98 |
| 7 | Costs quality | Recall returns at most eight entries and broad globs win the slots: the P5 lesson written for `PhotoCropper.kt` / `ShownGeometry.kt` was dropped for a six-path crop task; 6 of 15 retried tasks did not get the entry that matched them; fix-round Workers got no recalled entries. P6: first attempt 4 of 13 tasks (31%), and 5 of the 9 retries had a matching lesson that never reached the Brief. | P5, P6 dream passes | none | rank by how specific the matched glob is and how many paths it matched; recall per task and carry it into fix Workers | 91, 86, 103 |
| 8 | Costs quality | No measure says whether a recalled entry helped, so "is Dreaming working" has no number. | P0–P5 | none | record recalled entry ids per dispatch and whether the task passed; have `/dream` report first-attempt rate with and without a recalled entry | 86 |
| 9 | Costs quality | Workers judge tests they could not run ("I'm not allowed to", "I can only compile") and the parent may take that as a result. | P6, P7 | the parent runs the tests | say in the Brief that the Worker does not run tests and must report "untested" | 100 |
| 10 | Costs quality | The read guard refuses whole-file reads of phase diffs again and again (P5: ~33 refusals; P9: 14 in 70 Worker dispatches, 0.20 per dispatch, 6 of them whole diffs of 1100-3100 lines), twice on the same file by the same agent. | P4, P5, P9 | the refusal carries an outline (ADR-056) | name the diff's files and hunks in the Reviewer's Brief, or answer a repeated identical read with the range already suggested | 79, 92, 104 |
| 11 | Costs quality | An evidence lesson never helped in four batches (evidence files still lacked the verdict line or test counts). | P3–P5 | none | a mechanical Runtime check of every cited evidence file (command, verdict line, counts) | 93 |
| 12 | Costs quality | Small frictions: the scope check trips on `.kotlin/sessions/*.salive`; a test-JVM `EOFException` is not retried once; chained shell commands refused (~8); the Brief guard still refuses ~7 Briefs for a missing Recalled knowledge section (P9: 2 in 70 dispatches after ADR-056, from 0.41 to 0.03 per dispatch). | P5, P9 | none | ignore the Kotlin daemon file; one automatic rerun on that error; see ADR-056 for the guards | 94 |
| 13 | Stops the run | **Fixed (ADR-059):** the log opens with `=== Runner started: PID n ===` and ends with `=== Runner exit: <outcome> ===` on every exit the process lives through; a death from outside is now visible, not prevented. A runner died silently during a quota wait: its log ended at `waiting for quota reset`, with no exit or crash line, and nothing ran until a person looked 30 min later. | P9, 2026-12-03 10:33 | the supervisor relaunched by hand | write a last log line on every exit path, so a silent death can be told from a wait | 106 |
| 14 | Stops the dream | **Fixed (Foreman-Knowledge):** with no remote, a pass starts from the checked-out branch when its own commits are knowledge alone, and stops before reading any session when that branch and `main` both learned; open: a store that has a remote still starts from `origin/main`. `/dream`'s `prepare` builds from the store's `main` even when the checked-out branch is ahead (P6's store: 21 commits); the pass analysed every session, then stopped to ask before landing. | P6 dream | the supervisor fast-forwarded `main` | `prepare` uses HEAD, or refuses with that reason before the analysts run | 102 |
| 15 | Costs quality (policy risk) | **Fixed (ADR-061):** `PROJECT.md` carries a fingerprint and a hand edit stops the next rebuild, naming the source entry; open: the supervisor command that rewrites a Constraint entry. A dream pass rebuilds `PROJECT.md` from the entries, so an owner ruling written into `PROJECT.md` by hand is silently reverted (the A14-only device rule went back to the A13 twice); only the PRD's own rule kept the runs on the right phone. | P9 dream pass 2, P6 dream pass 1 | rewrite the SOURCE entry through the scripts (P6 pass 2) | warn when `PROJECT.md` differs from what the entries generate; a supervisor command that rewrites a Constraint entry | 101 |
| 16 | Costs hours | Two phases run in parallel from different bases rewrote the same rendering code; the merge into the feature branch was a supervisor's hand merge of 24 files, deciding behaviour (layers follow the turn, ink and loupe do not) that no DoD covered. | P6 + P9 merge | the supervisor merged, compiled and ran the full suite | when parallel phases touch the same file, plan a merge task with its own DoD instead of a merge commit | 107 |
| 17 | Costs hours | **Fixed (ADR-066, corrected 2026-12-17):** the Runtime's verification step waited for the Gradle daemon it had started, up to its three-hour idle limit, because the daemon held the output pipe. | Proving Ground, 2026-12-17 | stop the daemon by hand | send the output to a file and wait for the script's process only | - |
| 18 | Costs quality | **Fixed (ADR-056, corrected 2026-12-17):** Claude Code keeps one hook's rewrite of a call, and the foreground hook and the Brief guard both rewrote a Worker's dispatch, so a Worker ran in the background or lost the Constraints, Proofs and recalled knowledge added to its Brief. | Proving Ground, 2026-12-17 | none | the Brief guard alone rewrites a Worker's dispatch | - |

## Suggested order

Items 2, 3 and 13 first: together they are most of the time lost and all are small changes. Item 1 next, before
Foreman runs in another consumer repository, with 15 (an owner ruling must not be undone by a dream). Then 4, 5, 6
and 14. Items 7–12 and 16 when there is time to measure them.

Items 1, 2, 3, 13 and 15 were fixed on 2026-12-04, item 4 on 2026-12-08, items 5, 6 and 14 on 2026-12-17. Items 7 (in
part, by ADR-062), 8 to 12 and 16 remain. Items 17 and 18 were found and fixed while proving 5 and 6.

## What is working and should not be broken

- Quota handling (ADR-057): every five-hour reset and every account switch during P5–P9 was handled without a
  relaunch; on 2026-12-03 it caught two `/login` switches during a wait and one during an iteration (item 105).
- Guard refusals after ADR-056: the Brief and subagent shell guards fell from 0.41 and 0.34 to 0.03 and 0.01 per
  Worker dispatch on P9 (item 104).
- Two runs in parallel on two devices (P6 on the A14, P7/P9 on the A13) did not interfere; P9 then P6 shared the
  A14 one after the other without trouble.
- No escalation other than the DoD approval in any phase.
