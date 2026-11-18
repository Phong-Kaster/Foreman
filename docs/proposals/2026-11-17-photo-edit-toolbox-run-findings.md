# Findings from the Photo-Edit-Toolbox roadmap runs (P0–P9), kept for later

**Status:** collected, not acted on. Owner, 2026-11-17: "không cần sửa foreman bây giờ nhưng hãy lưu lại
các góp ý". Each entry names where it was seen; nothing here has been reproduced in Foreman's own tests
yet, so each needs that before it earns a change (the Ratchet). Appended after every phase's Dreaming pass.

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
8. The Brief guard refused Briefs for DoD 11 and DoD 15 up to 4 times running because the Proof was
   cited, not quoted word for word. The Iteration could paste the Proof into the Brief automatically.
9. The compile check's no-trailing-lambda hint proposed `content = { }`, wrong for Compose `setContent`
   (the parameter is `composable`), and led two Workers into a compile error. The hint should not invent a
   parameter name.
10. Read guard: a Reviewer tried to read a 1367-line diff whole, and a Worker tried to read
    `.harness/run/drafts/`. Reviewer prompts could say grep first, then read with an offset. A 515-line
    POLICIES.md refusal also suggests a heading index at its top.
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
14. **An account switch is invisible to the runtime.** After the owner's `/login` mid-run, readings jumped
    between two states (seven_day 84% vs 93%, five_hour 100% resetting 19:00 vs 58% resetting 16:40). A wait
    computed on one account's window kept the run idle while the new account had room. A cheap probe before a
    long wait (or on each wake) would catch it.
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
29. Recall missed the right lesson: `tune-reshape-against-host-render-not-fixture` was absent from the Briefs of
    T-015, T-016, T-017 (all host-render tuning, all to a third attempt); `reshape-grep-before-read` absent from
    six sessions that hit exactly that error.
30. Organisation rules `kdoc-author-on-every-declaration` and `kotlin-no-trailing-lambda` were in the Briefs and
    still broken; the compile check reads added lines only, so a rewritten KDoc missing `@author` reached the
    Reviewer (T-022). Check every KDoc block a diff touches.
31. Shell guard: Workers appended commands to `foreman-compile.ps1` about 6 times (as in P0, P1).
32. Read guard: Workers still read whole files over ~500 lines; the Brief could give file sizes in the
    Declared File Scope.
33. Device: when the app opens the system photo picker (`com.google.android.photopicker`), `foreman-device`
    refuses to act and the Android guard blocks other adb commands; no documented way to read that screen.
34. Dream analyst runs with Bash/PowerShell blocked and the store as working folder, so it cannot read code
    outside the store; the analyst prompt path was not found on the first try.

## From Dreaming, P2 pass 2 (store `dream/2026-11-18-213904`, "For Foreman")

35. Brief guard refused about 17 first Briefs (constraints or DoD proofs not pasted verbatim), fourth time.
36. Workers chained commands onto the compile script about 19 times.
37. Read guard refused whole reads of diffs and long files about 13 times.
38. The compile check misses `= runBlocking { … }` (a trailing lambda) and its hint suggests the wrong parameter
    name (`block`).
39. Incremental compile clashed once when parallel slices shared one build folder.
40. A Bash call that pasted a whole task file failed (command too long).

## From Dreaming, P2 pass 3 (store `dream/2026-11-18-214524`, `636ff3b`, "For Foreman")

41. Brief guard refused 3 more times for DoD proofs not quoted verbatim (same as items 28 and 35): the dispatch
    step should quote the proof itself.
42. Read guard blocked whole reads of 454-663-line files: give line counts and an offset/limit or Grep hint.
43. The Android guard blocked an adb form outside the allowed ones, and a foreground `sleep` was blocked: list
    the allowed adb forms, and tell the engine to wait with Monitor.
44. **Three passes to cover one phase.** P2 needed passes at 20, 20 and 5 sessions (items 26); the supervisor
    checked `dreaming.json`'s watermark against the run's end time after each pass.
