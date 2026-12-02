# Foreman fixes to make, by severity

The owner's to-fix list for Foreman itself, ranked, so it can be read in one place. Each line points at the
evidence in [`2026-11-17-photo-edit-toolbox-run-findings.md`](./2026-11-17-photo-edit-toolbox-run-findings.md)
(item numbers). Collected from the Photo Edit Toolbox runs P4–P9 (2026-11-30 → 2026-12-02); nothing here is
fixed yet.

**Asked by the owner, 2026-12-02:** "lưu các lỗi cần sửa của foreman vào main để tớ có thể dễ dàng xem lại khi
cần thiết". **Constraint:** the roadmap rule of 2026-11-17 forbids Foreman code changes while the toolbox phases
P0–P9 run; fixing any item below needs the owner's go, a branch from `main`, an ADR where behaviour changes, and a
Proving Ground run before it is called verified.

## Severity

- **Stops the run:** the run ends or fails and a person must act.
- **Costs hours:** the run recovers by itself but loses time on every phase.
- **Costs quality:** nothing stops; the work is weaker or a call is wasted.

## The list

| # | Severity | Problem | Seen | Mitigation today | Proposed fix | Items |
|---|---|---|---|---|---|---|
| 1 | Stops the run (policy) | The engine commits `.harness/loop/` (the distributable) into the consumer's history; in the toolbox it names the app the code was first copied from, which that repository forbids. History had to be rewritten before merging. | P7 `8f6e0f0`, P6 `019e638` | `/.harness/loop/` and `/.harness/org/` added by hand to `.git/info/exclude` in both toolbox clones; nothing protects other consumers | `/foreman` step 2 writes `/.harness/loop/` to `info/exclude` (as step 0a does for `.harness/org/`); the Runtime refuses a checkpoint whose diff touches `.harness/loop/` | 96 |
| 2 | Costs hours | The 90-minute hard cap cuts iterations whose full suite (~19 min, 2210+ tests) runs three or four times: 9 cuts in four phases (P5 ×2, P7 ×2, P6 ×4, P9 ×1); P6 alone lost about 6 h mid-flight. | every phase since P5 | none; the runtime resumes and re-runs the suite | commit a checkpoint as soon as the suite is green and run the review in the next iteration, or let the Runtime extend an iteration whose suite with a known duration is running | 87, 97 |
| 3 | Stops the run | A Claude Code self-update at the moment of a launch made the runtime exit with `FAILED (launch)` ("cannot find the file specified"); unattended, the run would have stood still until someone looked. | P7, 2026-12-02 05:12 | the supervisor relaunched by hand | on a launch error where the executable is missing, wait and retry a few times within a named budget before giving up | 95 |
| 4 | Stops the run | The engine stopped its own test run with `TaskStop`; the Gradle client and test worker survived and locked `classes.jar`; every later build failed, `gradlew --stop` was denied, the run ended `FAILED` asking for a person. | P5, 2026-12-01 11:01 | the supervisor killed that repository's Gradle processes by PID | a Recovery Wrapper that stops only the Gradle processes started from this working directory (never `gradlew --stop`, which stops other projects' daemons), called on a locked file under `build/` or between iterations | 88 |
| 5 | Costs hours | The Verifier re-runs the whole suite on the very HEAD the last iteration proved green; review follow-ups chain on one feature (Lock head: five tasks) and the per-task 3-attempt rule never stops them. P5 ended 4 h 37 min after its last planned task. | P5 | owner's speed ruling: minor review findings go to `owner-review.md`, not new tasks | reuse same-HEAD suite evidence in the Verifier; count review follow-ups per feature and send the rest to the owner after two | 89, 90 |
| 6 | Costs hours | Two Gradle runs at once in one project killed a test JVM (`EOFException`). | P6 T-001 | the engine noticed and redid them one after the other | a Constraint or wrapper lock: one Gradle invocation per project at a time | 98 |
| 7 | Costs quality | Recall returns at most eight entries and broad globs win the slots: the P5 lesson written for `PhotoCropper.kt` / `ShownGeometry.kt` was dropped for a six-path crop task; 6 of 15 retried tasks did not get the entry that matched them; fix-round Workers got no recalled entries. | P5 dream passes | none | rank by how specific the matched glob is and how many paths it matched; recall per task and carry it into fix Workers | 91, 86 |
| 8 | Costs quality | No measure says whether a recalled entry helped, so "is Dreaming working" has no number. | P0–P5 | none | record recalled entry ids per dispatch and whether the task passed; have `/dream` report first-attempt rate with and without a recalled entry | 86 |
| 9 | Costs quality | Workers judge tests they could not run ("I'm not allowed to", "I can only compile") and the parent may take that as a result. | P6, P7 | the parent runs the tests | say in the Brief that the Worker does not run tests and must report "untested" | 100 |
| 10 | Costs quality | The read guard refuses whole-file reads of phase diffs again and again (P5: ~33 refusals), twice on the same file by the same agent. | P4, P5 | the refusal carries an outline (ADR-056) | name the diff's files and hunks in the Reviewer's Brief, or answer a repeated identical read with the range already suggested | 79, 92 |
| 11 | Costs quality | An evidence lesson never helped in four batches (evidence files still lacked the verdict line or test counts). | P3–P5 | none | a mechanical Runtime check of every cited evidence file (command, verdict line, counts) | 93 |
| 12 | Costs quality | Small frictions: the scope check trips on `.kotlin/sessions/*.salive`; a test-JVM `EOFException` is not retried once; chained shell commands refused (~8); the Brief guard still refuses ~7 Briefs for a missing Recalled knowledge section. | P5 | none | ignore the Kotlin daemon file; one automatic rerun on that error; see ADR-056 for the guards | 94 |

## Suggested order

Items 2 and 3 first: together they are most of the time lost and both are small changes. Item 1 next, before
Foreman runs in another consumer repository. Then 4, 5 and 6. Items 7–12 when there is time to measure them.

## What is working and should not be broken

- Quota handling (ADR-057): every five-hour reset and every account switch during P5–P9 was handled without a
  relaunch.
- Two runs in parallel on two devices (P6 on the A14, P7/P9 on the A13) did not interfere.
- No escalation other than the DoD approval in any phase.
