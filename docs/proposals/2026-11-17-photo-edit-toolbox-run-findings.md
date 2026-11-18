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
