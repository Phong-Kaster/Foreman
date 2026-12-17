# A chain of follow-ups gets three tries in all, like a task, and what a third round would carry goes to the owner

Photo-Edit-Toolbox P5 (`loop/p5`, 2026-11-30 to 2026-12-01) spent five tasks on one switch, Lock head: T-012,
T-025, T-029, T-031 and T-032, 3 h 6 min of Iterations. None of them came near the three-attempt limit: the first
four record one attempt each, the fifth two, because the limit counts attempts per task and every finding on a fix
became a new task with a fresh counter. The run ended 4 h 37 min after its last planned task (findings 89 and 90
in [the run findings](../proposals/2026-11-17-photo-edit-toolbox-run-findings.md), row 5 of
[the to-fix list](../proposals/2026-12-02-foreman-fixes-by-severity.md)).

The five task files, read at the commits that wrote them:

| Task | Filed | By | What it corrects | Severity |
|---|---|---|---|---|
| T-012 | planned | Bootstrap | - | - |
| T-025 | 15:12, `472acfc` | build Iteration, from the Phase 14 review of T-012 | another person's push moves this person's head; no masked test | MAJOR, "no blocking" |
| T-029 | 17:20, `0a9c36c` | **Verifier**, from the Phase 16 review of T-025 that `ISSUES.md` already recorded | a default argument only tests use; an unseen far ear has no test | MAJOR, "no blocking" |
| T-031 | 19:23, `686b2e1` | **Verifier**, from the Phase 21 review of T-029 that `ISSUES.md` already recorded | a wild guess of an unseen point widens the locked area | MAJOR, "not blocking" |
| T-032 | 20:25, `93186b3` | build Iteration, from the Phase 23 review of T-031 | with one seen point, T-031 drops every guess: "regression vs before T-031" | MAJOR, "no blocking" |

Three things in that table shape the decision. No finding was Critical. Twice the build Iteration had done what a
limit would ask, recording the finding for a person, and the Verifier turned it back into a task. And the fifth
task repaired what the fourth had broken. Nothing in the files linked the five mechanically: T-029 depended on
T-025 *and* on T-027, which only shared its changelog, and T-031 depended on T-030, unrelated work on the same
file, and ended with no dependency at all.

## What was decided

**A chain is a task and its follow-ups, and it gets three tries: the task and two rounds.** A task filed from a
review finding or a Verifier gap names the task whose work it corrects in a new field of the task template,
`Follow-up of:`. Its round is its depth in that chain, so three findings of one review are one round, not three.
A third round is never filed. Where its content goes depends on what it is:

| What a third round would have carried | Where it goes | How the run can end |
|---|---|---|
| a Major or Minor review finding | `.harness/ISSUES.md`, "Review findings not fixed" | `DONE` is still possible |
| a Critical review finding | fixed within the task's own three attempts, as before; if they run out, the task is abandoned | `DONE_PARTIAL` or `ESCALATE` |
| a Verifier gap that leaves a criterion unproved | the chain's last task is abandoned, the criterion stays `FAIL` in the ledger | `DONE_PARTIAL` or `ESCALATE`; `-Final` refuses `DONE` |
| a Verifier gap that is False or Unusable, with no criterion behind it | the chain's last task is abandoned, the finding stays `open` in the ledger | the same; `-Final` refuses `DONE` on an open finding whether or not it names a criterion |
| anything less the Verifier finds, or finds recorded in `ISSUES.md` | stays in `ISSUES.md`, and is no gap | `DONE` is still possible |

Abandoning a task the Verifier finds a gap in does not revert it: its work is committed, and an imperfect Lock
head is worth more than none. A defect a *person* marks as failed is neither a review finding nor a Verifier gap,
so it starts a fresh chain: the limit saves the owner's time and never overrules the owner.

**The Runtime counts, because a rule enforced by a script is a rule (ADR-002).** Before each Iteration `run.ps1`
(`Get-FollowUpNotice`) reads `.harness/run/TASKS/`, follows `Follow-up of:` from every unfinished task, and when
one is in round 3 or deeper adds a sentence to the Iteration's prompt and the run log: `Follow-up limit: do not run
T-031 (round 3 of the chain T-012, T-025, T-029, T-031); settle it as ENGINE.md section 8 says.` It goes in the
prompt, not the spec, so the spec's cached prefix stays identical (ADR-046). It edits nothing and stops nothing;
a file it cannot read costs the notice, not the Iteration.

The rule itself is in `ENGINE.md` §8, which every Stage gets. The Verifier's half is in §11, which a build
Iteration does not get. `POLICIES.md` points at §8 from the list of severities that says "file a task".

## What the other runs say about the number

The same files exist for P4, P6, P7, P9 and the on-demand models run. With `Follow-up of:` filled in from each
task's own description, 26 tasks of P4 to P9 are follow-ups and none of the on-demand run's ten is. The parent is
stated in the task for most and judged from the code it names for a few (P9's T-030, for one). Five chains
reach the second round (P5 Neck and Lock head, P7's Posterize swatch, P9's text preview and layer drag) and
one, Lock head, goes past it. Replayed over the 114 commits of P4, P5, P6, P7 and P9 that hold task files, the
Runtime's function speaks at four, all P5.

A limit of one round would have been wrong on this evidence. P9's second rounds were T-028, which made every layer
on the photo sharp again after the first round had blurred it, and T-033, which fixed a CRITICAL: Delete did
nothing on a short text.

## Considered Options

- **Use `Depends on:`, which exists already** - rejected on the data. A dependency says what a task waits for, and
  P9's T-029, T-030 and T-033 each waited for the one before, from T-028 on, though only T-033 corrected it.
  Counted that way they are rounds 3, 4 and 5, and the CRITICAL would not have been fixed. T-031, the task this rule exists for, ended
  with no dependency.
- **Count per feature, as finding 90 proposed** - rejected: nothing in a run names a feature. A task can belong to
  several criteria and a criterion to several tasks, so the engine would have to judge it each time.
- **Count follow-up tasks instead of rounds** - rejected: a review that finds three separate things would spend the
  whole limit at once, and the third would go unfixed for being third.
- **Abandon the task at once on a Critical in the second round, without its own attempts** - rejected: P9's T-033
  met a review CRITICAL on its second attempt and was right on its third. This was the closest call. It would be
  simpler to state, and it would have thrown away a working fix.
- **Let the Runtime move the task itself** - rejected: the Runtime would be writing the engine's state and judging
  whether a finding is Critical (ADR-002).
- **A script in `bin/` that the engine calls when it files a task** - rejected for now: one Grep for the field shows
  every link, and a check the engine must remember to call is doctrine again. The Runtime's own check costs no tool
  call.

## Consequences

- Lock head would have ended with T-029. From the last attempt on T-030 (20:03) the run would have gone straight to
  its last Verifier pass, which took 25 minutes: an end at about 20:29 instead of 21:35. That is 67 minutes of the
  4 h 37 min, 24%, and $3.76 of Iterations. It is not the 3 hours finding 90 names, most of which are the
  task itself and two rounds this rule allows.
- The owner would have received one defect in `ISSUES.md`: when the pose model places an unseen head point far away,
  the locked area grows with it, and Shoulders or Arms sliders do nothing there. DoD 13 ("no body change moves the
  head") still holds in that state, so the criterion stays provable. The regression T-032 repaired would never have
  been made.
- P5 would still have ended `DONE_PARTIAL`: T-030 was abandoned and five criteria awaited a person.
- A run started before this change has no `Follow-up of:` in its tasks and gets no notice.
- `ENGINE.md` grows by 1,422 bytes, of which a build Iteration carries about 860. Nothing was retired to pay for it:
  no line there is superseded by this one.
- **Not solved:** the Runtime counts what the engine writes. A follow-up filed with `-`, or naming the wrong task,
  starts a new chain and is never counted. Of the 26 follow-ups above, 24 said in their own file that a review or the
  Verifier filed them and the other two said so in `AMENDMENTS.md`, so the engine knows; whether it fills in the
  field is what the next run has to show.
- **Not solved:** the severity decides where a finding goes, and the Reviewer gives it. A Critical called Major
  reaches `ISSUES.md`. The Verifier is the second look: it did not write the code, and a finding that is False or
  Unusable refuses `DONE` whatever the Reviewer called it.
- **`-Final` now refuses `DONE` while a task is `abandoned` or `unreachable`.** Before this change it never looked at
  task files: a run that abandoned a task while every criterion was `PASS` passed it (reproduced 2026-12-17: exit
  0), and only the engine's own reading of `ENGINE.md` §8 stood between that task and `DONE`. This rule makes
  abandonment more common, so the gate closes the hole in the same change. A task a person decided to do without is
  marked `removed`, which does not block.
- **Open:** both trials below start from a chain written by hand. The engine wrote the new field into every task it
  planned, all with `-`; it has not yet been seen filing a follow-up and naming the right task.

## Proven on the Proving Ground, 2026-12-17

Two branches were cut from one finished Phase, each with the chain T-001, T-004, T-005 already complete and T-006,
round 3, pending. Both runs named T-006 in the prompt and the log, and both engines settled it in their first
Iteration, in 24 seconds, without dispatching a Worker or changing code.

| Branch | T-006 | Outcome |
|---|---|---|
| `loop/followup-limit-a` | Major, no criterion touched | moved to `ISSUES.md`, task `removed`, `DONE` with 11 of 11 |
| `loop/followup-limit-b` | Critical, DoD 2 broken in the code | task `abandoned`, `DONE_PARTIAL`, the failing input and a likely fix in `ISSUES.md` |
