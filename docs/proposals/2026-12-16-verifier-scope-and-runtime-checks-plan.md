# Plan: the Verifier proves only what changed (#8), and the Runtime runs the checks (#10)

**Built 2026-12-16:** #8 as ADR-065 (PR #56), #10 as ADR-066. What the runs showed is in those two ADRs.

Written 2026-12-16, asked by the owner: "tớ muốn làm phần #8 … và #10 … lên kế hoạch để bắt đầu làm phần này".
**Status: plan, nothing built yet.** It picks up
[the 2026-10-21 proposals](./2026-10-21-hard-proposals-verify-scope-stage-prompt-runtime-verify.md) #8 and #10 and
the work that already exists for #8.

## Why, measured

- Kanso Run 9 (2026-10-19): four Verifier passes each re-proved all 40 criteria and re-read 285–395 KB of source.
  They used **64 of the day's 79 five-hour points**. Build and tests cost under 2 KB of context a pass; the
  re-reading cost the rest (`docs/field-trial-2026-10-15-kanso-run-9.md`).
- Photo-Edit-Toolbox P5 (2026-12-01): the Verifier re-ran the whole 20-minute suite on the HEAD the last Iteration
  had just proved green. P5 ended 4 h 37 min after its last planned task (findings 89, fix list row 5).

#8 stops the re-reading; #10 stops the re-running, and makes a command's result something no model can overrule.

## What already exists

| What | Where | State |
|---|---|---|
| #8 built: `bin/foreman-verify-scope.ps1` (449 lines; FULL / INCREMENTAL / EXPANDED, `-Final`, `-Units`), `packs/android/verify-profile.json`, `templates/verification.template.json`, `ENGINE.md` §11 rewrite, `Invoke-VerifyScope` and `Test-DoneGate` in `run.ps1`, 319 lines of Pester | commit `bada2ad`, local branch `feature/verifier-proves-once` (recreated 2026-12-16 at `3364eb9` so git does not prune it; not on GitHub) | never merged; 107 commits behind `main` (`run.ps1` +530 lines, `ENGINE.md` +103 since) |
| A/B plan, `PRD-40.md`, `replay.py` | commit `3364eb9` | never run; the two Kanso clones no longer exist |
| Draft ADR "a docs criterion is proved a sentence at a time, and a ledger gates DONE" | stash `43c00c7` (`stash-0.patch`) | number 045 never used on `main`; becomes ADR-065 |
| Run 9's four Verifier commits (`3d67d3e`, `837dd85`, `87a3f9b`, `2a272fe`) and its base `325f0f2` | `D:\Valve\Kanso` | present, so the replay can run again |

## Steps, in order

### 1. Restore #8 on a branch from `main` (1–2 h)

1. `git checkout main && git pull --ff-only`, then `git checkout -b feature/verifier-scope`.
2. `git cherry-pick bada2ad 3364eb9`; resolve conflicts in `run.ps1`, `ENGINE.md` §11 and `tests/run.Tests.ps1`
   against today's `main`.
3. New code carries no comments (ADR-064, the owner's rule): remove the comments from the restored script, the
   profile and the template before committing. The JSON `_comment` keys become the ADR's text.
4. Pester green; parity green; `replay.py` on Run 9 reproduces the 2026-10-23 table (pass 2 EXPANDED 14–67 of 82
   sentences, pass 3 INCREMENTAL 5–62, pass 4 INCREMENTAL 8–62). A different table means the port changed
   behaviour: stop and find out why.

### 2. Bring #8 up to what Foreman became since October (½–1 day)

| Since then | What #8 must do about it |
|---|---|
| ADR-046: each Stage gets only its sections | The ledger instructions live in §11, so only the Verifier pays for them; a Pester test asserts a build Iteration's spec omits them |
| ADR-048: Journeys drive `machine-then-human` criteria | `proof_kind: device`; the Journey file is a `deps.files` entry, so a UI change re-opens it |
| ADR-059: the Iteration's deadline | A Verifier near its deadline writes the ledger for what it proved before stopping, so the next pass carries it |
| ADR-055/064: learned checks | `-Final` does not re-run them; the Verifier's command set already includes the compile wrapper's check |
| `DONE_PARTIAL` (§14.4) | `-Final` gates `DONE` only; a `DONE_PARTIAL` lists the criteria not PASS-valid, from the ledger |

Then **ADR-065** (from the draft, with its replay numbers and its open points), links from `docs/architecture.md`
(§11 and the §12 row), `CONTEXT.md` (Verification Ledger, Verify Scope), README and the guide page that carries
the Verifier (EN + VI).

### 3. Build #10: the Runtime runs the verification commands (1–2 days)

1. **The command list.** `.harness/knowledge/verify-commands.json`: name, command, `proof_kind: command`, the
   criteria it proves, a time limit, and how to count tests (JUnit XML glob). The engine writes it at Bootstrap
   from the commands it already verifies for `PROJECT.md`.
2. **No new authority** (invariant 3). The Runtime runs a listed command only if it matches an allow rule of the
   capability set already compiled for this run; anything else is refused and left to the Verifier, and the
   refusal is in the evidence. In Collaborative mode the list is shown with the DoD for approval.
3. **Before every Verifier invocation** the Runtime runs the list against HEAD and writes
   `.harness/run/evidence/verify-commands.json`: SHA, exit code, duration, test counts, output tail.
   **Same HEAD, same command, green → not run again** (fix list row 5): the earlier result is reused.
4. **Into the ledger.** A `command` criterion is PASS or FAIL by exit code at that SHA. The Verifier cannot write
   PASS over a failing command; `-Final` checks it.
5. **Guards learned elsewhere:** a test task that ran zero tests is a FAIL (the other team's ADR-043); a command
   over its limit is stopped with `bin/foreman-stop-gradle.ps1` (ADR-063) and recorded as `UNKNOWN (timeout)`,
   which makes the scope FULL.
6. The Verifier keeps what needs judgement: reading code and documents, Journeys on a device, the person's
   sign-offs. **ADR-066**, revising ADR-005 and `ENGINE.md` §11.

### 4. Prove it (1 day of work + quota)

1. Pester for every new branch of the scope script, the command runner, the reuse rule and the `-Final` gate,
   including a failing command the fake engine reports as PASS (must still end `FAILED`, not `DONE`).
2. The Run 9 replay again, now with #10's results in the ledger.
3. **A Foreman-Proving-Ground run** (required before calling it done): a PRD with a document criterion and a
   planted defect the first Verifier pass must find, so there are at least two Verifier passes. Measured from
   `TELEMETRY.tsv` and the raw stream: tokens and five-hour points of pass 2 against pass 1, commands re-run,
   criteria carried, and whether any criterion ended PASS that a fresh FULL pass fails.
4. Optional, on the owner's go: the Kanso A/B of `3364eb9` (`PRD-40.md`, two clones from `325f0f2`), which is the
   only test on the run that earned #8.

### 5. Land it

Foreman merge chain: docs and guide up to date, `loop(engine): …` commits, PR, `gh pr merge --merge`, `main`
pulled, branch deleted. The 2026-10-21 proposal and the §12 rows marked built.

## Measures of success

- From the second Verifier pass on: at least half fewer tokens than the first, and no full suite re-run on a HEAD
  already proved green.
- Zero criteria PASS at the end that a fresh FULL pass fails; every `-Final` refusal correct.

## Decisions for the owner before step 1

1. **Where to prove it.** Recommended: the Proving Ground run only; add the Kanso A/B later if the numbers are
   close. Kanso's `KdocCoverageTest` fails every new class under ADR-064, so a Kanso arm also needs
   `comments_allowed` for that clone or the test removed.
2. **Model for the proving run.** Recommended: the normal tiers (Opus Verifier), since that is what costs quota
   today; the October plan used Sonnet only.
3. **Order.** Recommended: #8 merged first, then #10 on its own branch, so a problem in one does not hold the other.

## Risks

- A `deps` list the Verifier writes too thin hides a change; everything uncertain falls to FULL, and an uncited
  sentence is always re-read.
- The risk profile exists for Android only; any other stack is verified FULL every pass.
- #10 makes the dumb Runtime run the consumer's build: hung Gradle, a wrong JDK, a missing SDK. The watchdog and
  ADR-063's wrapper are what it builds on; an environment failure must read as `UNKNOWN`, never as FAIL of the code.
