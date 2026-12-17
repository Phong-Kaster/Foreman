# Each criterion names the kind of test that can fail it: a rule over many inputs, the old output, or a user's path

> **Status: Accepted, 2026-12-17.** The owner chose the direction, read this text, and the same day asked for all
> three kinds to be built. A Foreman run on the Proving Ground used them the same day (see "The trial").

Foreman tests the cases its Definition of Done lists. A Worker "writes the Proof's tests first" and "tests exactly
those cases" (`POLICIES.md`, Worker Standards). That rule was earned and stays. Its limit is that a case nobody
listed is tested by nobody, and real runs show three ways that happens.

**A rule was checked at eleven values and broken at a twelfth.** On the Proving Ground (`loop/file-size-text`,
2026-11-27) `formatFileSize` turns bytes into short text. Its tests cover 1,024, 1,536, 1,048,576 and other tidy
numbers, and all pass. At 1,048,575 bytes it prints `1024.0 KB` instead of `1.0 MB`, because it picks the unit
before it rounds. The Reviewer saw it, rated it MINOR, and "the DoD did not list this case, so it shipped unfixed".

**"Nothing changed" was proved by comparing new code with itself.** In Photo-Edit-Toolbox P9 (T-002
and T-005), a criterion said the defaults leave the old picture byte-identical. The proof rendered twice with the
new code, so a change the new code makes to every picture would have passed. A Reviewer caught it, at the price of
more attempts. P6 then recorded seven more proofs that could not fail; one compared a cropped result with an
uncropped one, and one went through an early return that never reached the new step
(`p6-proofs-that-could-not-fail`).

**690 tests passed and the feature did nothing.** In Kanso Run 8 every Artistic style produced the photo's own
style: Warm wash, Mosaic and Ink were pixel-identical. The engine is native and does not load on the host JVM,
and the device criteria that would have run it were skipped
([field trial](../field-trial-2026-10-14-kanso-run-8.md), lesson 4).

Addy Osmani's [*Agentic Verification*](https://addyo.substack.com/p/agentic-verification) (2026-10-14) names one
kind of test for each: property-based, differential, end-to-end. Foreman already has most of the third, a part of
the second (Roborazzi compares a screen with its approved image) and none of the first.

## The decision

**Every `machine` and `machine-then-human` criterion declares a Test Kind, chosen at Bootstrap by what its
sentence promises.** The engine asks these questions in order and takes the first yes:

| The sentence promises… | Test Kind | What the `Proof:` must hold |
|---|---|---|
| that something stays as it was | `differential` | the inputs, where the old output is recorded, and every intended difference with its reason |
| that two paths in the app agree | `differential:paths` | both entry points, and one case where they must differ |
| something a user does in the running app, start to finish | `e2e` | the starting state, the path, and the result seen at the end |
| something true of every input, from a function with no screen | `property` | the rule, the range of inputs, the boundaries, and a few named examples |
| one fact, such as "the manifest declares no location permission" | `example` | as today |

`example` is the default and needs no mark. A criterion takes a second kind only when its sentence makes two
promises, and then it is usually two criteria. No criterion gets all three for safety's sake.

The person approving the Definition of Done still reads one plain sentence (ADR-035). The kind opens the `Proof:`
line, in brackets: `Proof: [property] for any total ...`. It lives in the Definition of Done and not in the ledger,
because the engine cannot edit the first after approval and writes the second.

## What each Stage does

| Stage | Property | Differential | End-to-end |
|---|---|---|---|
| **Bootstrap** (§5) | writes the rule from the PRD, never from code | plans a recording Phase before the change | writes the path and the observable result |
| **Worker** (§6.5) | turns the rule into a test, then writes the code | records the old output, or makes the change; never both | writes the JVM flow test, as today |
| **Build and Test** (§6.7) | runs it; a failing input becomes a named example | runs the comparison | runs the JVM flow |
| **Review** (§6.8) | names one plausible wrong version the test would catch | checks both sides run the real path | checks the end result is asserted, not the tap |
| **Verifier** (§11) | reads the Runtime's result | reads the result and each intended difference | drives the Journey |
| **`DONE` gate** | named test ran and passed | the same, and the recording came first | Journey and its report exist |

A Worker still runs no test ([ADR-044](./ADR-044-a-worker-compiles-its-own-work-and-runs-nothing-else.md)), and
the Runtime still runs the commands ([ADR-066](./ADR-066-the-runtime-runs-the-verification-commands.md)). No new
Stage, role or approval is added.

## Property-based tests

**The rule comes from the PRD.** A rule read off the code repeats the code's mistake. Across 25 applications,
properties written from the specification found a different set of bugs from those written from the code, with
2.4 times fewer tests ([arXiv 2611.15920](https://arxiv.org/abs/2611.15920)). For the formatter the rule is "the
number shown is always below 1024, unless the unit is the largest".

**The boundaries are named, because chance does not find them.** Of the 1,047,552 sizes shown in KB, 51 print
`1024.0 KB`: one in about 20,500. Run against the real formatter on 2026-12-17, 1,000 uniformly random sizes
passed. Sizes drawn around each boundary failed it on the sixth, and the library shrank the input to 1,073,741,823. The
`Proof:` therefore lists the values where behaviour switches, and the test draws a share of its inputs just below,
on and just above each.

**Only plain functions.** Parsing, formatting, arithmetic, dates, sizes, ordering, state reducers. Nothing that
starts Robolectric, draws a screen or touches a device: Photo-Edit-Toolbox's suite already takes about 19 minutes
for 2,210 tests, and Iterations have died at the 90-minute cap on it.

**The seed is fixed and committed.** With a new seed on each run, a red test could appear on code nobody changed,
be attributed to whichever Worker is at hand, and spend one of its three attempts. It would also break ADR-066's
rule that a green result stands while the code is unchanged.

**A failing input is settled one of two ways.** If the code breaks the rule, the code is fixed and the smallest
failing input stays as a named example. If the rule is wrong, it changes only through the Decision Queue, since
the person approved it. Narrowing the inputs until the test passes is weakening a proof, which the organisation
lesson `never-weaken-a-failing-proof` already forbids.

**Library, decided by the owner, 2026-12-17:** Kotest Property becomes a `default` consumer dependency for
Android, test-only, added without asking like Roborazzi
([ADR-036](./ADR-036-roborazzi-is-the-default-ui-check-for-android-and-foreman-declares-what-it-installs.md)).
It shrinks a failing input to a small one. Version 6 needs Kotlin 2.2 and JDK 11. Version 6.2.7 ran inside the
JUnit 4 suites of clones of Kanso (Kotlin 2.4.21) and the Proving Ground (2.2.10), took about a quarter of a second
for 1,000 inputs, and with a fixed seed left no file behind. InFlux (2.1) does not qualify. On an older Kotlin the
engine adds nothing, and the test walks a written list of boundary values in plain JUnit.

## Differential tests

**When the old code is about to change** (a refactor, a rewrite, a speed-up, a new option that must do nothing at
its default), the work takes two Phases:

1. **Record.** A Worker writes the inputs and a test that stores the current output. It touches no production
   file. The Iteration runs it on the unchanged code and commits the recording.
2. **Change.** Another Worker changes the code. The recording is outside its Declared File Scope.

That order is what P9 lacked, and git can prove it: the commit that wrote the recording changes no production
file, and comes before the first commit of the run that touches the code it guards. The test writes the file itself
when there is none, and fails on that run, so recording needs no new command and no new permission.

**When two paths must agree in the same build** (a live preview and the saved result), nothing is recorded. The
test runs both and compares them.

Three rules hold for both:

- **Each side is the production entry point**, never a copy of it written in the test.
- **The comparison is seen to fail once.** One control case changes something that must alter the output, and the
  test asserts that it does. Without it, an early return passes.
- **An intended difference is listed with its reason** in the `Proof:`, where the person approves it. One that is
  not listed is a defect, not a reason to record again.

A screen's appearance stays with Roborazzi and its approval rules. Differential tests are for values, files and
pixels a function returns.

## End-to-end tests

Most of this exists: a JVM flow test on every Iteration (ADR-036) and a Journey on a device at the Verifier gate
([ADR-048](./ADR-048-the-engine-uses-android-cli-in-full-but-three-machine-wide-commands-and-the-verifier-drives-devices-with-journeys.md)).
Four things change:

- **The last check looks at the result.** "Mosaic was tapped" passed in spirit on Run 8; "Mosaic and Ink give
  visibly different pictures" would have failed.
- **At least one input is unlike the usual one.** Body tools failed on a 1333-pixel-wide photo, and every debug
  Journey missed it because the test photos are 2,400 wide (finding 109). The fault was in native code, so no
  property test on the JVM would have found it.
- **A Journey is named for what it does, not for its criterion's number.** It is kept after the run, but numbers
  restart with every Definition of Done. The Proving Ground's `main` already holds `journeys/4.xml`, "open About
  from Home", and the next run's criterion 4 would claim that name.
- **An earlier run's Journey is driven again when its screens change.** Today a Verifier drives only the
  criteria of its own run, so a kept Journey is a regression suite nobody runs. Each Journey records the files it
  walks in `.harness/knowledge/journeys.json`, because the ledger is deleted with the run, and the scope script lists
  the affected ones. One that nothing can drive is recorded as `NOT_DRIVEN` with its reason, which the gate prints
  and lets through: a missing emulator is not a defect.

The last point is the owner's decision and not a Ratchet line: no run is known to have broken an older feature
that a kept Journey would have caught.

## What the gate checks

A rule enforced by a script is a rule (ADR-002), so each ledger row names its tests, recordings and Journey. The
Runtime keeps the outcome of every test case it ran in a file outside the repository, next to the results ADR-066
keeps there. `foreman-verify-scope.ps1 -Final` refuses `DONE` when:

- a `property` or `differential` criterion names no test;
- a named test is missing from the XML reports of the Runtime's own run, or is there as skipped. P4's T-018 was
  closed by putting `@Ignore` on the test it could not pass, and the suite read as green (finding 80);
- a recording was committed together with, or after, the production change it guards, or nothing it guards changed;
- an `e2e` criterion driven on a device has no Journey file or no report, or one was only read and not driven;
- an earlier run's Journey walks a file this run changed and was not driven again.

The script cannot tell whether a rule is worth testing. That stays with the Reviewer and with the person who
approves the sentence.

## Where it lives

`ENGINE.md` §5 holds the table, §6.7 what to do with a red property or a first recording, and §11 the ledger fields
and the Journey rules. `POLICIES.md` holds what is true of every such test. How to write one is in
`packs/android/test-kinds.md`, which a Worker may now read (the read guard lets every subagent into `packs/`), so
`ENGINE.md` grows by 3.3 KB and a build Iteration carries about 0.5 KB of it. The Reviewer's and the analyst's role
files each gain one check.

## The trial

One Proving Ground run covered the three kinds (`loop/tip-shares-that-add-up`, 2026-12-17). The PRD asked, in plain
words, for the Tip screen to list what each person pays so that the lines add up to the total, for the calculator's
inside to be rewritten with no number changing, and for the list to follow what the user does. It named no kind of
test. The size formatter was not reused, because its lesson is in Knowledge and every Brief would have carried the
answer. The supervising session approved the Definition of Done, after deleting one appearance criterion that only
a person can sign, so that the run could reach the gate.

- **Bootstrap chose all three kinds unprompted**: `[property]` for the sum, `[differential]` for the rewrite and
  `[e2e]` for the list. It named the boundaries itself: a total in cents below the number of people, a remainder of
  1 and of people - 1, 1 person and 20.
- **The recording came first.** `418bcc7` holds the test and 822 lines from the old code, and no production file.
  `5c968c9` rewrote the calculator 10 minutes later. The gate accepted the order.
- **The Reviewer caught a check that could not fail.** The property test proved it had reached its boundaries with
  conditions that 1 person or an empty bill always meets. One fix round corrected it, and the recipe now says so.
- **The run ended `DONE`** in four Iterations, about 25 minutes of engine time and $6.92, with no attempt lost.
- **The tests fail on wrong code.** Five wrong versions were tried by hand afterwards and each turned a test red.
  One of them, shares built on the already rounded number, passed all seven named examples of the split; only the
  property test and the end-to-end test caught it.
- **The gate refuses a false claim.** With `@Ignore` on the property test every command still passed, and the ledger
  said `PASS`: the gate named the skipped test and refused. A recording made again in the commit that changed the
  code was refused too.

Reading the run also found two faults in this change, both fixed: `ENGINE.md` and `POLICIES.md` still said a Worker
cannot open `packs/`, so the task file copied the recipe; and a failed test command made the gate add a wrong reason
for each named test.

## Considered Options

- **All three kinds on every criterion** - rejected. Most criteria promise one fact, and the extra tests would
  cost suite time and prove nothing new.
- **A separate agent that hunts for properties in the finished code** - the closest call. In the study above nearly
  60% of the 169 bugs were found by only one of the two approaches, so writing rules from the PRD alone leaves
  bugs behind. But in another study only 56% of what such an agent reported was a valid bug
  ([arXiv 2510.09907](https://arxiv.org/abs/2510.09907)), and each false report would cost a triage and perhaps a
  task. Reopen it when a finished feature shows what its PRD's
  rules missed.
- **Leave it to the learned lessons** - rejected as the whole answer. Foreman-Knowledge already says to test just
  below each boundary and to compare with a stored baseline. Both entries were written after the defect, and they
  reach the Worker, when the criterion has already been written and approved without the rule.
- **Put the rule in `POLICIES.md` and check nothing** - rejected: an engine short of time would mark everything
  `example`, and no script would show it (ADR-002).
- **Run the old and the new code side by side from two worktrees**, as Osmani describes - rejected for apps: two
  Gradle builds, double the time, and no shared process to compare in. A stored recording gives the same answer.
  It is the better tool for replaying a server's live traffic, which no Foreman repository does today.
- **A new random seed on every run** - rejected above. It explores more, and it makes a red result depend on luck.
- **jqwik in place of Kotest** - rejected: it runs on the JUnit 5 platform, and these Android repositories are on
  JUnit 4.

## Consequences

- The person approves rules as well as cases: "the parts always add up to the total" instead of three sums.
- A refactor costs one more Phase. A refactor that nobody promised would change nothing does not.
- Bootstrap has one more choice to make per criterion, and the critique role one more thing to check.
- Suite time grows by about a quarter of a second for each property test of 1,000 inputs on a plain function.
- A recording outlives its change and becomes a regression test. A later PRD that means to change that behaviour
  lists the recording under Removals, where the person approves it.
- A Definition of Done written before this change names no kind, so nothing new is asked of it.
- A misspelt kind (`[propery]`) counts as no kind, and the scope says so. Refusing it would block a run for good,
  since the engine cannot edit an approved Definition of Done.

**What would change this assessment.** Property tests running on two real features with every property test green from its
first run and no defect found by one: the kind would then cost time and catch nothing, and goes back to a lesson.

- **Not solved:** a weak rule passes. "The result is never empty" is a property and proves almost nothing. The
  Reviewer names a wrong version the test would catch, but nobody runs that version.
- **Not solved:** native code still runs only on a device, so a property test cannot reach the engines that failed
  in Kanso Run 8 and in finding 109. Only the Journey can.
- **Not solved:** the minified release build. Findings 69 and 109 were defects only a release install showed, and
  the engine's device wrapper accepts debug builds only.
- **Not solved:** the recipe is for Android. Another stack has the kinds and the gate, and no pack to copy from.
- **Not run yet:** a Journey on a device under these rules, and an earlier Journey driven again. The attached phone
  belongs to other work, so the trial stayed on the JVM. Pester covers those gates; no Verifier has gone through them.
- **Open:** whether the engine picks the kind correctly. An engine that marks a rule as `example` passes the gate,
  so the first trials must read the choice and not only the result.
