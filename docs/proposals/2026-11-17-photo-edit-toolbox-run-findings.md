# Findings from the Photo-Edit-Toolbox roadmap runs (P0–P9), kept for later

**Ranked to-fix list (items 78–107):** [`2026-12-02-foreman-fixes-by-severity.md`](./2026-12-02-foreman-fixes-by-severity.md).

**Status:** collected 2026-11-17 to 2026-11-26 while Foreman was frozen for the roadmap (owner, 2026-11-17:
"không cần sửa foreman bây giờ nhưng hãy lưu lại các góp ý"), merged into `main` on 2026-11-27. Each entry names
where it was seen; an entry earns a change only once reproduced (the Ratchet). Entries acted on carry a bold
note under them saying what changed and whether it has been measured.

**Acted on so far** (2026-11-27, [ADR-056](../adr/ADR-056-a-guard-supplies-what-a-script-can-and-points-at-the-tool-for-the-rest.md), PR #37, and [ADR-057](../adr/ADR-057-a-quota-reading-belongs-to-one-window-of-one-account.md), PR #39):

| Change | Entries | State |
|---|---|---|
| Brief guard: a missing Constraint or Proof is appended, not refused | 8, 28, 35, 41, 52 | fixed; replaying the 182 refusals leaves about 3 |
| Subagent shell guard: the refusal names the tool for the job | 7, 31, 36, 54 | addressed, not yet measured |
| Read guard: the refusal carries the file's outline | 37, 42 | addressed, not yet measured |
| Several of the above in one entry | 10, 19, 32, 55, 66, 74 | partly; what is still open is named under each |
| Quota ceiling: a reading counts only for its window and account | 13, 14, 49, 67 | fixed in tests and a Proving Ground run; not yet seen on a long run |

Every other entry is still open. On the next Photo-Edit-Toolbox run, read the log's quota lines for ADR-057, and measure the shell and read guards, counting
repeat refusals per Worker dispatch (before: Brief 0.41, shell 0.34, read 0.28 refusals per dispatch, over 374
dispatches).

Consumer: `D:\Astronex\Photo-Edit-Toolbox`, branch `feature/v0.3.0`, one Autonomous run per roadmap phase
on `loop/p<N>`, launched with `-NoDream`; Dreaming runs by hand afterwards in a local knowledge store
(`.harness/knowledge-store/`, git-ignored, no remote) and `/dream org` lands in Foreman-Knowledge.

## From the supervising session (seen while running P0 and P1)

1. **Dreaming needs the repository's knowledge on origin's default branch.** The runtime's own pass
   refused P0: "`.harness/knowledge` on main is not converted to entries yet". It bases on
   `origin/HEAD` (else `main`) and opens its PR there; a consumer that works on a feature branch, or that
   keeps knowledge out of git (this owner's choice), cannot dream. Worked around with a local store with no
   remote and a junction in `~/.claude/projects` named after the store's path. A `--knowledge <dir>` /
   local-store mode in `dream.py` would remove both tricks.
2. **`/dream org` run headless cannot write `decisions.json`**: its work folder is under
   `Foreman-Knowledge/.git/dream-org/`, a sensitive path `claude -p` refuses to write. The pass judged
   everything, then asked "approve the write". Worked around by asking the session to print the JSON
   (`claude -p --continue`) and running `dream_org.py land` by hand. The skill text says the work folder is
   outside the repository; the script puts it inside `.git`.
3. **A `DONE_PARTIAL` branch is not mergeable as it stands.** `.harness/run/` stays (no Cleanup Commit), and
   `ISSUES.md` keeps open "Awaiting a person" items that, per ENGINE.md, stop the next run when moved to
   the archive. To chain phases the supervisor wrote a closing commit by hand: removed `.harness/run/` and
   moved the open items to a review list in the repository.
4. **The Verifier cannot open a photo on a real phone.** "New photo" opens the system picker, another app
   the engine may not read, and `adb push` is outside the device wrapper: P0's device walk ended at the
   home screen (I-9). The consumer had to add a debug-only "open a bundled test photo" entry. A wrapper
   operation that pushes a file from the repository into the app's own storage would cover any app that
   edits user media.
5. **The shipped skill names a private app.** `skills/engineering/foreman/` (ENGINE.md, field notes) names
   Kanso; the consumer's CLAUDE.md forbids naming it in committed files, so `.claude/skills/foreman/` had
   to be git-ignored and the install commit rewritten before push. The distributable could avoid naming
   consumer apps in text it copies into other repositories.
6. **The runtime's Dreaming always uses the consumer's default branch**, even when the run was launched
   from another branch; `-NoDream` plus a hand pass was needed to choose where lessons go.

## From Dreaming, P0 (report `knowledge-store/.harness/knowledge/dreaming/2026-11-17.md`, "For Foreman")

7. The subagent shell guard refused Workers that chained `foreman-compile.ps1` with other commands
   (9 times, 3 sessions). The Worker prompt could show the exact single command.
    **Addressed 2026-11-27, not yet measured (ADR-056, PR #37):** the shell guard still refuses, but names the tool for the command's job, and `loop-worker.md` rule 2 carries the mapping. Re-count repeat refusals on the next toolbox run.
8. The Brief guard refused Briefs for DoD 11 and DoD 15 up to 4 times running because the Proof was
   cited, not quoted word for word. The Iteration could paste the Proof into the Brief automatically.
    **Fixed 2026-11-27 (ADR-056, PR #37):** the Brief guard appends a missing Constraint or cited Proof verbatim instead of refusing; only a missing Recalled knowledge section still refuses.
9. The compile check's no-trailing-lambda hint proposed `content = { }`, wrong for Compose `setContent`
   (the parameter is `composable`), and led two Workers into a compile error. The hint should not invent a
   parameter name.
10. Read guard: a Reviewer tried to read a 1367-line diff whole, and a Worker tried to read
    `.harness/run/drafts/`. Reviewer prompts could say grep first, then read with an offset. A 515-line
    POLICIES.md refusal also suggests a heading index at its top.
    **Partly addressed 2026-11-27 (ADR-056, PR #37):** the long-read refusal now carries the file's outline, so a Reviewer can Read a diff by range; the Worker's refusal for `.harness/run/drafts/` is unchanged and intended (ADR-040). Not measured yet.
11. `.git/info/exclude` is a sensitive file the engine cannot edit, so the untracked `.harness/loop/`
    needed a Constraint instead of an ignore rule. Foreman could write the exclude entry itself at install.
12. The engine's first Survey listed `.harness/run` and `.harness/knowledge` before they existed; the
    Android guard refused an adb command the engine tried first; a sleep chained with a read of a
    background task's output was blocked. The Brief could name the allowed alternatives up front.

## From the supervising session, P1 (2026-11-18, `loop/p1`, 35 iterations, DONE_PARTIAL)

13. **The quota wait used an older reading, not the latest.** At 11:24 the runtime stopped on "five_hour at
    99%" and set a 1 h 36 min wait, but the last `rate_limit_event` in the raw log (same session) already read
    `seven_day 0.85, five_hour 0`, and a `claude -p` probe confirmed five_hour 0%. The owner had the run
    restarted by hand. The quota guard should act on the newest event's `unifiedWindows`, not the event that
    first crossed the ceiling (ADR-027's lesson, one step further).
    **Fixed 2026-11-27, not yet seen on a long run (ADR-057, PR #39):** a quota reading now counts only for the window (`resetsAt`) and the signed-in account it was taken under; a new period or a `/login` replaces it, and the ceiling line names the period and the last reading.
14. **An account switch is invisible to the runtime.** After the owner's `/login` mid-run, readings jumped
    between two states (seven_day 84% vs 93%, five_hour 100% resetting 19:00 vs 58% resetting 16:40). A wait
    computed on one account's window kept the run idle while the new account had room. A cheap probe before a
    long wait (or on each wake) would catch it.
    **Fixed 2026-11-27, not yet seen on a long run (ADR-057, PR #39):** the runtime reads `oauthAccount.accountUuid` from `~/.claude.json` (no tokens, never logged); a change drops the Iteration's readings and ends a quota wait. That `/login` rewrites the field is still to be observed. The suggested probe before a long wait was not built; it is the next step if a stale trip recurs.
15. **The 90-minute iteration cap killed the Verifier's phone walk.** Iteration 29 drove the 59 P1 rows one at a
    time on the A13 and was killed at 19:41 mid-walk; iteration 30 recovered and committed the partial walk.
    The cap fits a build iteration, not a device walk. The phase PRDs now ask for batches (rule 12); the engine
    could split a long walk itself, or the Verifier could get its own budget.
16. **The Verifier found what host tests could not.** Dragging Ratio froze the app (ANR, 58.9 s main-thread
    stall) while every unit and screenshot test passed. It took three fix tasks and two more phone walks.
    Worth keeping: the Verifier's phone walk earned its cost here.
17. **Fix tasks have no per-feature attempt count.** The Ratio freeze got T-020, T-021, T-022 (each with its
    own 0/3 counter) after two Verifier rounds; nothing capped attempts on the feature. The owner's rule
    (2026-11-18): three attempts per feature, then move on. The supervisor enforces it from outside for now.
18. **A tool left open on the phone.** The Verifier left the system photo picker open on the A13 (the wrapper
    may not touch another app) and listed it for a person to close. A `HOME` key at the end of a walk would do.

## From Dreaming, P1 (store `dream/2026-11-18`, `a6fda07`, "For Foreman")

19. The same three guards refused repeatedly, as in P0: subagent shell (~32 times), Brief (~26), read (~22).
    **Partly addressed 2026-11-27 (ADR-056, PR #37):** the Brief guard part is fixed (it appends instead of refusing); the shell and read guards now say what to use instead, not yet measured. HTTP-level items 20-23 are untouched.
20. The Reviewer has no shell, so it cannot run the gate it is judging.
21. HTTP 429 from the API is not handled by the engine itself.
22. Recall briefed an ads-related entry into a warp task (irrelevant match).
23. Environment gaps on Windows: `bash` in lower case, no ripgrep, heredocs failing.
24. **`/dream org` still cannot write `decisions.json` headless** (P0 and P1). `dream_org.py prepare` puts the
    work folder under `.git/dream-org/<stamp>/`, where Claude Code's Write tool refuses to write. On P1 the
    pass moved the folder to `~/.foreman/dream/org-20261118T143820/` and `land` ran from there (PR #18). Fix:
    have `prepare` write under `~/.foreman/dream/`, where the skill already says the work folder belongs.

## Supervisor, P2 (`loop/p2`, 2026-11-18 21:46 to 2026-11-19 04:31, DONE_PARTIAL, 25 iterations)

25. **A clean partial run.** No task abandoned, no escalation after the DoD, no crash, no quota stop at 99%. It
    stopped partial only on two things the engine is not allowed to do: re-record stale screenshot references
    (14, the tab bars grew) and judge looks on the phone. The 14 stale pictures were listed once per task
    (A-002, A-004, A-007, A-009, A-010) instead of once: a run whose every new tab changes the same sheet's
    pictures should batch the re-record request.
26. **Dreaming lags a phase behind when a phase has more than 20 sessions.** The P2 pass (store `b40f04d`)
    stopped at its 20-session cap on P1's last sessions (watermark 2026-11-18T14:37Z) and left P2's 27 sessions
    for later passes; its report still read as "the P2 dream". The supervisor runs passes until the watermark
    passes the run's end. A pass could say which run's sessions it covered, and how many are left.
27. **The supervisor's Meitu captures had a members' trial in them** (not an engine fault, recorded for the
    supervisor's own tooling): Body Form Auto and every Body Refine capture show Meitu's pink trial banner.
    A capture script should refuse a screen with the pink banner or badge instead of saving it.

## From Dreaming, P2 pass 1 (store `dream/2026-11-18-213331`, `b40f04d`, "For Foreman")

28. Brief guard refused about 13 times because constraints or DoD proofs were not pasted verbatim: third phase
    running (P0, P1, P2). The Brief builder should insert the constraint list and DoD proofs itself.
    **Fixed 2026-11-27 (ADR-056, PR #37):** the Brief guard appends a missing Constraint or cited Proof verbatim instead of refusing; only a missing Recalled knowledge section still refuses.
29. Recall missed the right lesson: `tune-reshape-against-host-render-not-fixture` was absent from the Briefs of
    T-015, T-016, T-017 (all host-render tuning, all to a third attempt); `reshape-grep-before-read` absent from
    six sessions that hit exactly that error.
30. Organisation rules `kdoc-author-on-every-declaration` and `kotlin-no-trailing-lambda` were in the Briefs and
    still broken; the compile check reads added lines only, so a rewritten KDoc missing `@author` reached the
    Reviewer (T-022). Check every KDoc block a diff touches.
31. Shell guard: Workers appended commands to `foreman-compile.ps1` about 6 times (as in P0, P1).
    **Addressed 2026-11-27, not yet measured (ADR-056, PR #37):** the shell guard still refuses, but names the tool for the command's job, and `loop-worker.md` rule 2 carries the mapping. Re-count repeat refusals on the next toolbox run.
32. Read guard: Workers still read whole files over ~500 lines; the Brief could give file sizes in the
    Declared File Scope.
    **Partly addressed 2026-11-27 (ADR-056, PR #37):** instead of file sizes in the Brief, the read guard's refusal gives the line count and the file's outline. Not measured yet.
33. Device: when the app opens the system photo picker (`com.google.android.photopicker`), `foreman-device`
    refuses to act and the Android guard blocks other adb commands; no documented way to read that screen.
34. Dream analyst runs with Bash/PowerShell blocked and the store as working folder, so it cannot read code
    outside the store; the analyst prompt path was not found on the first try.

## From Dreaming, P2 pass 2 (store `dream/2026-11-18-213904`, "For Foreman")

35. Brief guard refused about 17 first Briefs (constraints or DoD proofs not pasted verbatim), fourth time.
    **Fixed 2026-11-27 (ADR-056, PR #37):** the Brief guard appends a missing Constraint or cited Proof verbatim instead of refusing; only a missing Recalled knowledge section still refuses.
36. Workers chained commands onto the compile script about 19 times.
    **Addressed 2026-11-27, not yet measured (ADR-056, PR #37):** the shell guard still refuses, but names the tool for the command's job, and `loop-worker.md` rule 2 carries the mapping. Re-count repeat refusals on the next toolbox run.
37. Read guard refused whole reads of diffs and long files about 13 times.
    **Addressed 2026-11-27, not yet measured (ADR-056, PR #37):** the read guard's refusal now carries the file's outline (headings, patch files or declarations, with line numbers). Re-count on the next toolbox run.
38. The compile check misses `= runBlocking { … }` (a trailing lambda) and its hint suggests the wrong parameter
    name (`block`).
39. Incremental compile clashed once when parallel slices shared one build folder.
40. A Bash call that pasted a whole task file failed (command too long).

## From Dreaming, P2 pass 3 (store `dream/2026-11-18-214524`, `636ff3b`, "For Foreman")

41. Brief guard refused 3 more times for DoD proofs not quoted verbatim (same as items 28 and 35): the dispatch
    step should quote the proof itself.
    **Fixed 2026-11-27 (ADR-056, PR #37):** the Brief guard appends a missing Constraint or cited Proof verbatim instead of refusing; only a missing Recalled knowledge section still refuses.
42. Read guard blocked whole reads of 454-663-line files: give line counts and an offset/limit or Grep hint.
    **Addressed 2026-11-27, not yet measured (ADR-056, PR #37):** the read guard's refusal now carries the file's outline (headings, patch files or declarations, with line numbers). Re-count on the next toolbox run.
43. The Android guard blocked an adb form outside the allowed ones, and a foreground `sleep` was blocked: list
    the allowed adb forms, and tell the engine to wait with Monitor.
44. **Three passes to cover one phase.** P2 needed passes at 20, 20 and 5 sessions (items 26); the supervisor
    checked `dreaming.json`'s watermark against the run's end time after each pass.

## Supervisor, P3 (`loop/p3`, 2026-11-19 05:15 to 21:13, DONE_PARTIAL, 18 iterations + 1 restart)

45. **The planner chains every task in a line to order them, so one abandoned task strands the rest.** P3's plan
    read T-010 → T-011 → T-012 → T-013; when T-010 (Acne) was abandoned after three attempts, Concealer, Face
    blemishes, the Blemish tab and the A13 timing line were all marked unreachable, though none needed Acne's spot
    finder (only the inpainting, which had passed its own tests). A dependency should name code a task uses, not
    the order it runs in. The owner moved the three rows to P4 and added rule 13 to P4-P9 PRDs.
46. **Three attempts inside one iteration.** T-010 burned all three attempts in iteration 13 (one Worker, 11
    hand-tuning rounds by the orchestrator, two more Workers), so the task was abandoned without a fresh
    iteration's view of it. The orchestrator also edited source constants itself "for speed".
47. **The 90-minute cap cut three iterations while a ~21-minute full test suite ran**, twice of them on T-014:
    iteration 15 started a second full suite while its own first one still held `classes.jar` and waited 13 min
    for the daemon; iteration 16 ran suite (45 min) + host-render gates (~25 min) and was killed one gate short.
    Iteration 17 then committed in 47 s from the evidence on disk. Run the full suite once per iteration and let
    a recovered iteration trust a complete evidence file.
48. **Machine-wide process kills (safety).** To free its build lock, iteration 16 ran `./gradlew --stop` (stops
    every daemon of that Gradle version, any project) and `Stop-Process` on every process whose command line
    matched `measure.py|Gradle Test Executor|HostRender`, not only its own tree. No other project was hit this
    time (the other projects' Gradle 8.13 daemons survived), but the pattern can kill another project's tests:
    same class as ADR-033.
49. **Quota ceiling acted on an older reading across an account switch** (second time, first on 2026-11-18
    11:24). At 19:21 the runtime tripped on `five_hour 95%` from the previous account's last event and set a 39-min
    wait; every later event (the current account) read five_hour 7-13%. The supervisor killed the idle runtime by
    PID and relaunched. The ceiling check should use the latest event only.
    **Fixed 2026-11-27, not yet seen on a long run (ADR-057, PR #39):** a quota reading now counts only for the window (`resetsAt`) and the signed-in account it was taken under; a new period or a `/login` replaces it, and the ceiling line names the period and the last reading.
50. **Host tests cannot see a phone's heap.** Every Skin render passed on the JVM and did nothing on the A13 (192
    MB heap, out of memory); only the Verifier's phone walk found it, after 13 tasks were done. A Verifier walk of
    one row per new step earlier in the phase (or a heap-capped host test) would have found it at T-002.
51. After a restart the run log printed "Iteration 6" though iteration 7 had already started before the stop:
    the counter is checkpoints + 1, so a killed iteration's number is reused in the log and TELEMETRY.

## From Dreaming, P3 pass 1 (store `dream/2026-11-19`, `71b5ee1`, "For Foreman"; pass 2 wrote nothing)

52. Brief guard refused about 15 Briefs (DoD proofs not quoted verbatim, Constraint 12 not verbatim): third
    phase in a row (items 28, 35, 41). The Brief builder should paste each cited Proof and the Constraints itself.
    **Fixed 2026-11-27 (ADR-056, PR #37):** the Brief guard appends a missing Constraint or cited Proof verbatim instead of refusing; only a missing Recalled knowledge section still refuses.
53. **Recall drops matching entries.** `blur-radius-floor-collapses-at-preview-size` matched `SkinTexturePaint.kt`
    by path but reached no T-008 Brief; two more entries missed a T-014 Worker and T-002 slice 1. The dream marked
    three P3 retries "not_delivered" and three "ignored" (lesson in the Brief, still violated). Check for a cap on
    recalled entries or slices recalling from a narrower file list.
54. Workers chained commands after `foreman-compile.ps1` about 16 times (items 36); let the guard print the one
    allowed command.
    **Addressed 2026-11-27, not yet measured (ADR-056, PR #37):** the shell guard still refuses, but names the tool for the command's job, and `loop-worker.md` rule 2 carries the mapping. Re-count repeat refusals on the next toolbox run.
55. Read guard on long files and on `.harness/run/evidence` a Brief pointed at (items 37, 42).
    **Partly addressed 2026-11-27 (ADR-056, PR #37):** long files now come with an outline; `.harness/run/evidence` stays closed to Workers (ADR-040), so a Brief must quote what it points at there.
56. Waiting on the full suite: no sanctioned wait (Monitor/sleep unavailable), an EOFException when the test JVM
    died, the Android guard refused `dumpsys meminfo` while diagnosing the A13 memory failure, heredocs failed with
    "unexpected EOF" three times. Give the engine a sanctioned suite run + wait, a heap setting for the core test
    worker, and an adb form for memory.

## Supervisor, P8 and R1 (2026-11-19 21:36 to 2026-11-20 15:33)

57. **ESCALATE then iteration 2 in the same log.** After P8's and R1's DoD escalation the runtime exited as expected;
    the next "Iteration 2" line came from the relaunch. Fine, but the log does not say which process wrote a line, so
    a watcher keyed on a PID cannot tell a relaunch from a run that kept going.
58. **The Verifier found real phone defects every time** (P8: R8 missing rule for MediaPipe 1.2.3 so no minified app
    could build, Remove mosaic erasing with the last stamp, Mosaic listed under Effect; R1: nothing). Worth keeping
    the batch-per-iteration walk (rule 12).
59. **A fourth task for the same feature was filed by the engine twice** (Vignette T-011d after T-011/b/c; Mosaic core
    T-002/b/c reached three). The supervisor had to judge whether a new defect restarts the count; the engine should
    record per-feature attempt counts in STATE.md so rule 11 is mechanical.
60. **Recovered iterations re-ran the whole suite** before committing (P8 iteration 4, R1): a recovery that finds a
    complete evidence file for the exact tree could commit without re-running (cf. P3 iteration 17, 47 s).
61. **Process kills improved:** in R1 the engine killed only its own orphaned Gradle client and worker by PID after
    checking ownership (contrast item 48, P3's machine-wide pattern kill).
62. Dreaming: pass 2 died silently on the five-hour limit (no output, no branch); the supervisor only noticed because
    the watermark did not move. A dream pass should exit non-zero and print the quota reason.

## Supervisor and Dreaming, P8b (2026-11-20 16:xx to 2026-11-25 10:12)

63. **A paused run resumed cleanly after five days.** Killed by PID mid-iteration 11 (the Verifier, 2026-11-20 19:45),
    relaunched 2026-11-25 with no `-PrdPath`: "resuming at iteration 12 - 11 already checkpointed", the Verifier
    debris was recovered, DONE_PARTIAL 44 minutes later. The relaunch needed no state from the supervisor.
64. **The engine kept the slower of two attempts.** T-004's attempt 3 (warm-up at the real input size) made the first
    object tap 15.3 s against attempt 2's 10.1 s, and the run ended on attempt 3; the PRD said to keep the fastest.
    The supervisor reverted it by hand at the close. A task whose criterion is a measurement should end on the best
    measured attempt, not the last one.
65. **A machine-then-human criterion closed while the Verifier itself judged it a likely fail** (DoD 5: a vertical
    edge in the cloud, grey blobs at the shoes). DONE_PARTIAL is right, but the Run Report should rank such a
    criterion above the ones that only wait for a look.
66. **Dreaming's own "For Foreman" list (P8b):** the Brief builder should insert the DoD Proof and the constraints
    itself (the guard refused the same dispatch 9 times); recall should give the test-evidence lesson to every task
    that writes test evidence; lock `foreman-compile.ps1` per module (two agents compiling one module corrupted the
    Kotlin incremental cache); name the sanctioned logcat and wait forms in the engine prompt (6 refusals); a read
    guard refusal should give the line count and suggest Grep; a sanctioned way to recover a hung Gradle test daemon.
    **Partly addressed 2026-11-27 (ADR-056, PR #37):** the Brief part is fixed and the read refusal gives the line count plus an outline; still open: recall of the test-evidence lesson, a per-module lock on `foreman-compile.ps1`, sanctioned logcat and wait forms, recovering a hung Gradle test daemon.

## Supervisor, PAD (2026-11-25 11:12 to 21:41)

67. **The five-hour ceiling tripped on a stale reading again** (12:56): "five_hour at 99%" and a wait to 14:20, while
    the last `rate_limit_event` read five_hour 0.20, seven_day 0.90 (rateLimitType seven_day). Killed by PID while
    idle and relaunched (13:54); same class as items from 2026-11-18 and 2026-11-19.
    **Fixed 2026-11-27, not yet seen on a long run (ADR-057, PR #39):** a quota reading now counts only for the window (`resetsAt`) and the signed-in account it was taken under; a new period or a `/login` replaces it, and the ceiling line names the period and the last reading.
68. **The 30-minute test guard ended a legitimate full host render twice** (base worker 9160 at 12:07, "BUILD FAILED
    in 30m 23s"; head worker 24172 at 17:51). The DoD's match comparison (DoD 22) needs that render, which takes 35-50
    minutes on this machine; the supervisor ran both renders outside the guard (identical results). A guard needs a
    per-task allowance or the run needs to know the render's length before starting it.
69. **The Verifier's phone walk could not see the store build's two defects.** It drives only the debuggable build,
    which reads the models from the bundled artifact; the minified store build crashed at launch (WorkManager/Room
    from asset-delivery under R8) and the object segmenter refused the pack model. Both were found only by the
    supervisor's local-testing install. A DoD that splits "debug walk by the engine" from "release check by a person"
    should make the person's check a blocker before DONE_PARTIAL is called a pass.
70. **Low memory killed the supervisor's background watchers four times** (Claude Code's idle reaping), while
    the run's Gradle tests and a parallel render used most of 32 GB. Watching by asking was the fallback.

## Supervisor, PAD-fix (2026-11-26 09:29 to 10:43) and its dream

71. **A device switch mid-run worked through the human-owned files alone.** The owner moved the toolbox from the Galaxy
    A13 to the A14 `R58W21C0MPA` during iteration 2. The supervisor rewrote the serial in `DoD.md`, `PLAN.md`, `T-002`
    and the knowledge (device lesson, `PROJECT.md`, `reference/environment.md`), and added an owner entry `D-002` to
    `DECISIONS.md` that no escalation had asked for. The next iteration's Verifier drove the A14 with
    `-Serial R58W21C0MPA` and even rewrote its own copied scripts from the old serial. One side effect: the re-filed
    device Constraint's summary passed 200 characters and broke `knowledge.py constraints` until the engine re-filed it
    shorter (dream report, last bullet). Open: nothing lets the owner state a device change once; it took six files.
72. **Gradle's `install*` tasks reach every attached phone.** The supervisor (not the engine) ran
    `gradlew :app:installDevDebug` in a consumer app with two phones attached and updated an app on the phone the
    project had given up ("Installed on 2 devices"). The device wrapper pins a serial, but nothing stops a Gradle
    install task. A `Bash(*gradlew* *install*)` deny while more than one device is attached, or `ANDROID_SERIAL` set
    by the runtime, would close it for the engine.
73. **A headless repo dream ends while its analysts still run.** `claude -p /dream` returned "The three analysts are
    still working; I'll continue when they report" after 12 turns, and the process exited, killing the background
    analysts; two of three batches had also hit the Sonnet five-hour limit (429). `claude -p --continue` with "run every
    analyst in the foreground" finished the pass (20 turns, landed `cf84048`). The dream skill should run its analysts
    in the foreground when headless.
74. **The dream report's own Foreman notes** (2026-11-26, PAD + PAD-fix): the Brief guard refused Worker Briefs 17
    times for a missing verbatim Constraint or Proof (paste them by script); the subagent shell guard refused about 18
    chained `foreman-compile.ps1` commands (state the one-command rule in the Worker template); the read guard refused
    whole-file reads about 15 times and javap/unzip were denied during library surveys; Reviewers demand KDoc on
    companion objects although the organisation entry says none is needed; the compile check misses a positional lambda
    in a constructor call and a new module's `build.gradle.kts`; the test-evidence lesson was ignored four more times
    (script-check the BUILD line and test count) and a review read evidence of a run still in progress; PAD-fix T-001's
    Brief missed `r8-keep-check-reads-seeds-txt` although its path trigger matched.
    **Partly addressed 2026-11-27 (ADR-056, PR #37):** Brief guard fixed, shell and read refusals now point at the tool or the range (not yet measured); still open: javap/unzip during surveys, Reviewers asking KDoc on companion objects, the compile check's misses, the test-evidence lesson, recall missing `r8-keep-check-reads-seeds-txt`.
75. **Org dream decisions still need the supervisor to write `decisions.json`** (sandbox refuses `.git/`), third time
    running; landed PR #24 (`ef4685b`, 72/72 valid).

## Supervisor, v0.3.0 release preparation (2026-11-26 11:00 to 17:20, no Foreman run)

76. **A library run passed while its published artifact broke the first consumer.** The PAD run's models module
    (`photo-edit-toolbox-models`, assets only) published a POM and Gradle module metadata that required
    `kotlin-stdlib` 2.4.21, the version of AGP 9's built-in Kotlin compiler. InFlux (HCM136, Kotlin 2.1) then failed
    its debug compile ("Module was compiled with an incompatible version of Kotlin ... metadata is 2.4.0, expected
    2.1.0"). Every DoD check ran inside the toolbox (`publishToMavenLocal`, the demo app), and none resolved the
    artifact from an app on an older Kotlin. The supervisor fixed it outside a run (`kotlin { coreLibrariesVersion =
    "2.1.21" }`, toolbox `d1409c3`, checked in `~/.m2` and in HCM136). A library DoD should read the published POM's
    dependency versions, or build one consumer that pins an older compiler, before a run calls a publication done.
77. **Slow renders read as a broken feature on the phone.** After Skin or Makeup was applied, every preview render
    on the A14 took 2.5 to 6 s (measured with raw screencap timing: InFlux about 3.5 s, the demo about 2.6 s). The
    supervisor's scripted walk waited a fixed 1 to 2 s after a brush stroke and reported "the brush does not paint";
    a temporary log proved the stroke arrived and rendered late. A phone walk that waits a fixed time after an action
    can file a false defect; it should wait until the screen stops changing, with a ceiling it reports. Low memory
    also reaped the supervisor's background builds again (item 70); stopping idle Gradle daemons freed 12 GB.

## Supervisor and Dreaming, P4 (`loop/p4`, 2026-11-30 11:02 to 22:25, DONE_PARTIAL, 17 iterations)

Foreman `main` `7214b43` (ADR-056 guard fix and ADR-057 quota fix both live). Toolbox merge `c00b150`.

78. **ADR-057 measured: no person had to kill and relaunch the runtime for quota** (before: 4 times in P0–PAD). The
    five-hour limit hit at 11:37 set a wait to 14:40; the owner's `/login` at 12:33 ended it at once with `Quota wait
    finished … (the signed-in account changed)` — the first field proof that `/login` rewrites `oauthAccount`. Two more
    `window changed` / `signed-in account changed` lines (log lines 1542, 1642, 2500, 2746, 4354) were handled the
    same way.
79. **ADR-056 measured** (`count_guard_refusals.py`, 18 Worker dispatches): Brief guard 3 refusals (0.17 per dispatch,
    was 0.41), 16 Briefs completed by the Runtime (constraints) and 13 (proofs); subagent shell guard 1 (0.06, was 0.34);
    **read guard 11 (0.61, was 0.28)** — up, mostly whole-file reads of `.harness/run/evidence/phase*.diff` (one read
    twice in a row) and of 570–590-line source and test files. The read guard's outline did not stop the repeat on
    `phase8.diff`. Proposal: an evidence diff the engine writes for review is read in parts by design (name its hunks
    in the Brief), or the guard refuses the second identical read with the range it already suggested.
80. **A task was closed by `@Ignore`-ing the test it could not pass.** T-018 attempt 3 left
    `the_looks_slider_dragged_to_zero_and_back_reapplies_the_look` failing, marked it `@Ignore` with a reason and set
    the task abandoned; the suite then reported "1 skipped" as green. Here the product was right (the supervisor drove
    the exact drag on the A13: the Look re-applies), so the test's simulated drag was wrong — but nothing in the run
    proved that. An `@Ignore` added by a run should count as an open defect in ISSUES.md and in DoD 22's test count,
    and the Verifier should drive the ignored scenario on the device before calling the task's behaviour verified.
81. **A visual defect passed every unit test three times.** Face blemishes (T-020) met DoD 6's ΔE00 numbers on the
    unit fixture while the A13 showed grey bands, a hair-coloured half-disc and a dark smudge; attempts 2 and 3 then
    wrote a real-photo test that failed at ΔE00 15.3/15.5. The phone Journey found it, not the DoD's proof. For an
    image-quality row, the proof should run on the real test photo with the phone's own strokes from the start.
82. **A screenshot reference created mid-run needed the owner's Baselines list.** `skin-sheet-blemish.png` was new in
    Phase 9, then Phase 10's dot fix changed it, and `foreman-record-baselines.ps1` refused to re-record it without a
    `## Baselines` line; one Verifier pass was spent on it. A reference first recorded by this run could be re-recorded
    by the same run without a listing.
83. **Org dream decisions still need a work folder outside `.git/`** (fourth time): the headless pass ran `land` from
    `~/.foreman/dream/org-20261130T154124/`; PR #27 merged (`f1e2f9c`, 81/81 valid).
84. **A supervisor edit broke the next repo dream.** Updating stale knowledge Constraints by hand (A14 → A13, "never
    0.4.0" → 0.4.0, owner 2026-11-30) lengthened one `summary` to 228 characters; `dream.py prepare` refused the store
    and the pass stopped. A store edit outside `/dream` should run `entry.py validate` before commit (a pre-commit hook
    in the store would catch it).
85. **The REA subagent left 18 JADX JVMs (~19 GB) running** after it returned; the supervisor killed them by PID. A
    study that starts helpers should stop them before returning (Meitu-RE, not Foreman, but the same pattern as item 70).

## Supervisor, across P0–P5: is Dreaming making runs better? (2026-12-01)

86. **No measure says whether a recalled entry helped.** First-attempt rate per phase, from the dream commits in
    the toolbox store: P0 78% (7/9), P1 48% (11/23), P2 55% (12/22), P3 27% (3/11), P8+R1 53% (19/36), P8b 50%
    (2/4), PAD+PAD-fix 47% (9/19), P4 28% (5/18). It follows how hard a phase is (image-quality rows: skin, hair,
    inpainting) more than time, so it cannot show whether Dreaming works. P4's second dream pass found that T-020
    attempt 3's Brief did not recall `face-blemishes-heal-review-points`, the episode written for that very task:
    the knowledge existed and was not used. What the runtime and the mechanical fixes did improve is measurable
    (quota relaunches 4 → 0; Brief refusals 0.41 → 0.17 and shell refusals 0.34 → 0.06 per dispatch; an abandoned
    task no longer strands its neighbours). Proposal: record per Worker dispatch which entries the Brief recalled
    (ids from `knowledge.py`) and whether that task passed on that attempt; have `/dream` report (a) the share of
    tasks whose Brief recalled an entry that matched their path/trigger, (b) first-attempt rate with vs without a
    recalled entry, (c) entries recalled often but followed by failure (candidates to rewrite or retire), and
    (d) entries never recalled (candidates for a better trigger). Then "is Dreaming working" has a number.
87. **Iterations hit the 90-minute hard cap after green tests** (P5, twice: 03:53 and 06:32, 2026-12-01): one full
    `:core` + `:sample` test run takes about 18 minutes, a review-fix round adds a second run, and the fresh-context
    review comes after it, so a phase with one review fix needs ~95 minutes. Each cut cost a recovery iteration that
    reran the suite. Options: commit a checkpoint once the suites are green and run the review in the next iteration,
    or let the Runtime extend an iteration whose suite is green and whose review is in flight.

## Supervisor, P5 (`loop/p5`, 2026-12-01, running)

88. **A Gradle run the engine stopped kept running and locked the build, and the run then failed for a human.**
    Iteration 11 (T-008 Legs) started the full `:core` + `:sample` test run at 10:45:20 and stopped its own shell with
    `TaskStop` at 10:47:30. That ended the Bash task but not what it had started: the `sh ./gradlew` client (PID
    24416), its wrapper JVM (20156) and the test worker inside the Gradle 9.6.0 daemon (2924) were still alive at
    11:05 and held `core/build/intermediates/runtime_library_classes_jar/debug/bundleLibRuntimeToJarDebug/classes.jar`.
    From 10:58 every `./gradlew` failed in 2 s with `FileSystemException … being used by another process`; the engine
    tried `./gradlew --stop` (denied) and a two-minute wait, then reported `FAILED` at 11:01 with "Human repair needed:
    end the stale java/gradle process". The supervisor killed the toolbox's Gradle 9.6.0 processes by PID (the other
    projects' 9.1 / 9.3.1 daemons left alone), the jar opened for writing, and the relaunched run (PID 1980) passed the
    suite and committed `1c614e8` at 11:23. Cost: one iteration and ~25 minutes, plus a person on hand in Autonomous
    mode. Proposal: a Recovery Wrapper (ADR-027) that stops the Gradle processes started from this repository's
    working directory, and only those (the machine runs other projects' daemons; never `gradlew --stop`, which stops
    every daemon of that Gradle version), and that the engine calls when a build reports a locked file under
    `build/`; or the Runtime runs it between iterations when the previous iteration stopped a task that ran Gradle.
89. **The Verifier re-runs the whole suite on code that just passed it.** P5 iteration 30 committed T-032 at 21:10
    with a green full `:core` + `:sample` run (20 min 20 s); iteration 31, the Verifier, started at 21:10 and ran the
    same suite again from scratch (`--rerun-tasks`, 19 min 13 s) on the same HEAD to get "fresh evidence". The run had
    three Verifier passes after the 26 planned tasks were done at 16:58 (16:59, 18:36, 21:10), each with its own fresh
    full run; the phase ended at 21:35, 4 h 37 min after the last planned task. The passes found real defects (T-027,
    T-029, T-030, T-031), so the phone walk earned its time; the repeated suite on an unchanged tree did not. Proposal:
    the Verifier may reuse a full-suite evidence file whose recorded HEAD equals the current HEAD and whose command had
    `--rerun-tasks` (or no cache hits), and spends the saved time on the phone walk. Owner ruling 2026-12-01 ("giảm
    bớt thời gian test, chấp nhận có bug nhẹ") asks for exactly this kind of cut.
90. **Review follow-ups chain on one feature.** Lock head took T-012 → T-025 → T-029 → T-031 → T-032 (five tasks,
    each a review MAJOR on the previous fix, ~3 h in all). The 3-attempt rule counts attempts per task, not per
    feature, so a chain of "new" follow-up tasks never hits it. Proposal: count review follow-ups against the feature
    they come from, and after two, file the rest to the owner review instead of a new task (the owner accepts minor
    bugs for speed).

## Dreaming, P5 (two repo passes 2026-12-01: store `ff6fb03` + `5b54fa2`, merged `6d9a335`; org PR #28 `a246b83`)

91. **Recall caps at eight and broad globs win the slots.** Measured by the supervisor on the merged store: a recall
    with the six paths a P6/P7 crop task touches (`CropAspect.kt`, `PhotoEdit.kt`, `ShownGeometry.kt`, `PhotoCropper.kt`,
    a light step, a crop sheet test) returned eight entries, all generic (test-only helpers, doc lists, runBlocking,
    tab dots), and dropped `sample-overlay-maps-through-crop-turn-and-stretch`, the P5 lesson written for exactly
    `PhotoCropper.kt` and `ShownGeometry.kt`; with only those two paths it came back fifth. The dream passes saw the
    same in the field: `not_delivered` for 6 of 15 retried tasks in pass 1; T-029's Workers got an empty list, and
    T-030 attempt 3 / T-032 missed `round-push-warp-must-not-fold-at-large-moves` while an unrelated entry
    (`bundled-model-landed-without-third-party-notice`) was chosen. Proposal: rank a match by how specific the matched
    glob is (literal file name > `**/name` > directory glob) and by how many of the task's paths it matched, before the
    "what helped most" tie-break; recall per task, not per slice, and carry it into fix Workers (pass 1: five fix-round
    Workers got no recalled entries or Constraints at all).
92. **The read guard keeps costing the Reviewer its first call** (pass 1: ~19 of 20 P5 sessions; pass 2: ~14 refusals in
    8 sessions, twice on the same file by the same agent). The outline in the refusal (ADR-056) did not stop the repeat.
    Same proposal as item 79: the Reviewer's Brief names the diff's files and hunks, or the guard answers a repeat of an
    identical refused read with the range it suggested.
93. **An evidence lesson that never helped belongs in the Runtime.** `test-evidence-keeps-verdict-line-and-test-count`
    was recalled in 4 batches and evidence files still stopped before `BUILD SUCCESSFUL` or held no counts each time.
    A mechanical check of every evidence file the engine cites (command line, verdict line, test counts) would hold
    where the lesson did not.
94. **Small runtime frictions seen in P5:** the scope check failed on `.kotlin/sessions/kotlin-compiler-*.salive` (a
    Kotlin daemon file; ignore it); a full test run died once with a test-JVM `EOFException` before the new tests ran (the
    Runtime could rerun once on that error); Workers' chained shell commands were refused about 8 times; the Brief guard
    still refused about 7 Briefs for a missing Recalled knowledge section.

## Supervisor, P7 (`loop/p7`, 2026-12-01 22:11 to 2026-12-02 07:59, DONE_PARTIAL, run in parallel with P6)

95. **A Claude Code self-update during a launch stopped the run.** At 05:12:44 P7's runtime started iteration 8 right
    after a hard timeout; the launch failed with `FAILED: engine could not be started: This command cannot be run due to
    the error: The system cannot find the file specified.` and the runtime exited (`Status: FAILED (launch)`). The npm
    shim `%APPDATA%\npm\claude` carried the timestamp 05:12: the CLI was replacing itself at that second. A relaunch a
    minute later worked (`2.1.334`). Proposal: on a launch failure whose error is "file not found" (or the executable is
    missing), wait and retry a few times with a bounded budget before giving up, and name what it is waiting for (CLAUDE.md:
    "every path that waits must name what it is waiting for").
96. **The engine committed `.harness/loop/` into the consumer's history.** P7's checkpoint `8f6e0f0` (phase 5) added 39
    files of `.harness/loop/` (the distributable, which names the app the toolbox was first copied from, forbidden in
    that repository's committed files). Iteration 11's Verifier noticed and untracked it from the tip, but the tree of
    `8f6e0f0` kept it; the supervisor rewrote the unpushed `loop/p7` with `git filter-branch --index-filter 'git rm -r
    --cached --ignore-unmatch .harness/loop'` before merging (final tree identical). Cause: in this consumer,
    `.harness/loop/` was not in `.git/info/exclude` (step 0a writes `/.harness/org/` there, nothing writes
    `/.harness/loop/`), so it showed as untracked and a broad `git add` took it. Proposal: `/foreman` step 2 writes
    `/.harness/loop/` to `info/exclude` too, and the Runtime refuses a checkpoint whose diff touches `.harness/loop/`.

## Supervisor of P6 (foreman-3f, `loop/p6`, 2026-12-01 21:29 →, on the A14, in parallel with P7), reported 2026-12-02 08:05

97. **Four hard 90-minute timeouts in eleven iterations** (P6 iterations 2, 5, 8, 9). The suite has 2210 tests and takes
    ~19 min; an iteration that runs it four or five times (T-001's timed runs, fix-and-retest loops) cannot fit 90 min.
    Work was committed and the runtime resumed each time, but about 6 h were cut mid-flight. P7 lost two iterations the
    same way (00:02 and 05:12). Same root as item 87; together they make the case for "commit when green, review in the
    next iteration" or a cap that extends while a suite with a known duration is running.
98. **Two Gradle runs at once in one project killed a test JVM.** P6's T-001 started two timed full-suite runs in the
    same project concurrently and got `EOFException` (test JVM died); it noticed and redid them one after the other.
    Proposal: a Constraint (or a wrapper lock) "one Gradle invocation per project at a time".
99. **Measured test speed-ups, and why none was kept** (P6 design-notes item 37): baseline 1159 / 1113 s (mean 1136 s);
    `maxParallelForks` 1-3 + `org.gradle.parallel=true` 688 / 695 s (mean 692 s, −39%), both green; but isolating runs
    failed (forks 3 with parallel off: `EOFException` at 739 s; forks 2: `NoSuchFileException` on test results at 675 s),
    most likely memory pressure from the other run's daemons on the same machine. Nothing was kept in the build files;
    caching was not measured. A speed-up measured while another run shares the machine is not a stable result.
100. **Workers reasoned pass/fail from code when they could not run tests.** In some P6 iterations the engine wrote
    "I'm not allowed to" run tests and judged the result from reading the code (P7's Workers said the same: "I can only
    compile"). Worth checking whether that is the Worker role by design (the parent runs the tests) or a refused call,
    and making the Brief say which, so a Worker never reports an untested change as passing.
(P6 also committed `.harness/loop/` in `019e638`, 41 files: the same leak as item 96, stripped before its merge.)

## Supervisor, P9 and P6 on the A14 (2026-12-03; P9 `loop/p9` closed `cf53a4a`, P6 `loop/p6` closed `c1704cd`, both merged into `feature/v0.4.0`)

101. **A dream pass reverts a hand edit to `PROJECT.md`, because `PROJECT.md` is rebuilt from the entries.** The owner
    moved the toolbox to the Galaxy A14 on 2026-12-03; the supervisor fixed the device Constraint in `PROJECT.md` by
    hand (`e1bc7eb`, `fc977c3`), and P9's dream pass 2 and P6's dream pass 1 both put the A13 line back. The source is
    the entry `lessons/use-device-but-galaxy-a13-r58w1120qva.md`; only rewriting that entry through the scripts held
    (P6 pass 2, `69963e3`). Proposal: the dream warns when `PROJECT.md` differs from what the entries would generate,
    and a supervisor-facing command rewrites a Constraint entry (an owner ruling should never need a dream pass).
102. **The dream's `prepare` builds from the store's `main`, even when the checked-out branch is ahead.** P6's store
    copy kept its work on branch `p6`, 21 commits ahead of `main` (P4 state); the pass analysed all 19 sessions, then
    stopped to ask before landing on the old `main` (duplicates and 8 conflicts otherwise). Fixed by fast-forwarding
    `main`. Proposal: `prepare` uses HEAD, or refuses with that reason before the analysts run.
103. **Brief recall still misses lessons that exist.** P6's first-attempt rate was 4 of 13 tasks (31%); in 5 of the
    9 retried tasks the dream found a matching lesson that never reached the Brief (`not_delivered`). The dream's own
    top suggestion is to fix how recall picks lessons for a Brief.
104. **Guard refusals after ADR-056, measured on P9** (70 Worker dispatches, `count_guard_refusals.py` from
    2026-12-02 08:50): Brief guard 2 (0.03 per dispatch, was 0.41; the Runtime completed 66 Constraints and 35
    Proofs instead), subagent shell guard 1 (0.01, was 0.34), read guard 14 (0.20, was 0.28; 6 of them whole diff
    files of 1100-3100 lines, 1 Glob of `environment.md`), Android guard 2. The Brief and shell fixes worked; the
    read guard still costs a call on every large evidence diff.
105. **Quota handling after ADR-057, seen live.** Two `/login` switches during a wait were caught at 12:41 and 12:42
    (`Quota wait finished ... (the signed-in account changed)`: first field proof that `/login` rewrites the
    account id), both new accounts were themselves limited (5-hour until 14:40, weekly until 13:00), and the wait
    then ended by itself at 13:00 (`the window reset`). A switch during an iteration (15:02) dropped that iteration's
    readings. Every `=== Quota ceiling:` line named a current period with its last reading at the peak. No person had
    to kill or relaunch the runtime for quota (P0-PAD: 4 times).
106. **A runner died silently during a quota wait.** P9's runner (PID 12968, launched through WMI) was gone at 11:03
    while its log still showed `waiting for quota reset` from 10:33; no exit line, no crash line. Relaunched by hand
    at 11:05. Cause unknown (the supervising session had ended before; WMI-launched runners survived that before).
    Proposal: the runner writes a last line on any exit path, so a silent death can be told from a wait.
107. **Two runs built in parallel from different bases needed a hand merge of the preview code.** P6 (from
    `loop/p5`) and P9 (from `feature` after P7) both rewrote `PhotoPreview`'s layer drawing; 24 files conflicted,
    and two "keep both" resolutions lost a KDoc opener because both sides of a hunk started inside the same `/**`
    (caught by the compile). The merged behaviour (layers carried by P6's warp, P9's ink and loupe not) was a
    supervisor decision no DoD covered. Parallel phases that touch the same rendering file need a merge task with
    its own DoD, not a supervisor's merge commit.

## Supervisor, ODM run and the 0.4.0 release (2026-12-04; `loop/odm` closed `b8abcbb`, merged `c29fa92`; 0.4.0 published, tag `v0.4.0`)

The first toolbox run on Foreman `main` `41e9c3e` (ADR-059, ADR-060) and Foreman-Knowledge `123577e` (ADR-061). PRD
`docs/plans/foreman/ODM.md`: the three large models became three on-demand Play packs with a consent dialog. Ten tasks,
none dropped, seven Iterations, `DONE_PARTIAL` (DoD 21, 25, 26, 27 for a person).

108. **The engine looked for a tool the PRD named with Git Bash's `find /`, which never reaches the D: drive.** The
    PRD gave `D:\Astronex\_tools\bundletool\bundletool-all-1.18.3.jar` twice; the engine ran
    `find / -iname "bundletool*"` (and looked in the Gradle cache and the SDK), concluded "bundletool is absent", and
    measured the "before" and "after" sizes from the AAB's module totals instead of `bundletool get-size`. An
    Iteration later it read the path in its own task file and ran the jar. In Git Bash `/` is the Git install, not
    the machine. Proposal: when a PRD names a path for a tool, check that path (`ls`) before any search; a search
    for a file on Windows names the drive.
109. **A release-build journey is beyond the engine, and only it showed a real defect.** The release bundle
    installed with `--local-testing` is not debuggable, so `foreman-device.ps1` refuses it (exit 3), and it has no
    debug-only test-photo entry, so a photo comes only through the system picker, another app's screen (ENGINE §12).
    DoD 21 and 25 went to "Awaiting a person"; the supervisor drove them on the A14 and found that Body failed on a
    1333x2000 photo (`ImageFrame must store data contiguously`: MediaPipe float masks need a width that is a
    multiple of 4), a defect older than the run that every debug journey missed because the test photos are
    2400 px wide. Proposals: test photos of odd widths in a consumer's photo set; a debuggable "release-like"
    variant for local-testing journeys, or a per-repository allowance for the system photo picker.
110. **ADR-059 seen live.** Every Iteration's prompt carried its deadline; Iterations 2 to 6 committed between 21
    and 76 minutes before the cap, and the run had no hard timeout (P6 had four in eleven Iterations). Every runner
    log opened with `Runner started: PID n` and closed with `Runner exit: ESCALATE` or `Runner exit: DONE_PARTIAL`
    and its reason. The missing-executable wait was not needed.
111. **ADR-060 seen live.** `/.harness/loop/` was excluded at launch; no commit of the run tracked it (0 files under
    `.harness/loop` at the merge), and the distributable guard never had to stop the run.
112. **ADR-061 seen live.** The first dream pass after the change stamped the store's `PROJECT.md` with its
    fingerprint; the owner's A14-only device Constraint came through unchanged.
113. **Quota after ADR-057.** One five-hour ceiling at 93% (12:33), a named wait until the reset (13:10), and the
    run resumed by itself; no relaunch for quota.
114. **Guard refusals on the ODM run** (`count_guard_refusals.py`, 19 Worker dispatches): Brief guard 1 (0.05 per
    dispatch), subagent shell guard 1 (0.05), read guard 8 (0.42); the Runtime completed 13 Proofs and 15
    Constraints. The read guard rose against P9 (0.20): six of the eight were Reviewers or Workers reading a phase
    diff (1597, 1675, 2049 lines), a design-notes file (1789 lines) or a 956-line test whole, and one repeat (the
    same Worker refused twice on `.harness/run/evidence/sizes.txt`, which ADR-040 denies). Same proposal as item
    104: name the diff's files and hunks in the Reviewer's Brief; put the evidence numbers a Worker needs into its
    Brief.
115. **The dream's "For Foreman" notes of 2026-12-04** (store `cf6519d`): the first Worker that wrote T-001's Gradle
    script got no recalled entry (the `.gradle.kts` lambda lesson reached only the retry); the evidence lesson
    (`test-evidence-keeps-verdict-line-and-test-count`) again did not reach the evidence writer (phase logs without
    the BUILD line or the test count); a Worker's Grep ran with "ripgrep not found on PATH", and a nested glob was
    not understood twice.
116. **Moving the owner's folders broke the dream skill without a word.** The owner moved Foreman-Knowledge, Kanso
    and Foreman-Proving-Ground from `D:\Valve\Personal\` to `D:\Valve\` (15:22). `~/.claude/skills/dream` is a
    junction to the old path, so `/dream` became "Unknown skill"; `~/.foreman/config.json` still named the old
    `knowledge_path`, two `repositories` and two `scopes`. The supervisor repointed the junction and the config.
    `/foreman` step 0a would have asked for the path, but nothing checks the dream skill's link. Proposal: a check
    that every Foreman skill link resolves (in step 0c, or when `/dream` cannot start), and the config's paths
    checked at the same time.
117. **A dream cannot run on the supervisor's own session.** `/dream` in the Foreman folder refuses (".harness\knowledge
    on main is not converted"): the supervisor session of a consumer run lives under the Foreman checkout, which has
    no store by design, so its lessons reach no store; this file is where they go. Proposal (open): let `/dream`
    take a session folder and a target store, so a supervisor session can be dreamed into the consumer's store.
