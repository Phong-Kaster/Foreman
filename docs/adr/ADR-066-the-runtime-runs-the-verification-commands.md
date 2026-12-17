# The Runtime runs the verification commands, and a command's result is not the Verifier's to give

Until now a build, a test suite or a lint run counted as proof because a model said it had run it. The
Verifier typed the command, read the output and wrote `PASS` into the ledger; the `-Final` gate of
[ADR-065](./ADR-065-the-verifier-proves-only-what-changed-and-a-ledger-gates-done.md) then checked that
the ledger said `PASS`. Nothing between the compiler and `DONE` was code. Proposal #10 of 2026-10-21 named
this, after the other team's harness, whose verify step is a script and costs no tokens. The Verifier also
repeated itself: every pass ran the whole command set again, including when the last pass had changed
nothing but `.harness/`.

## The decision

A repository keeps its verification commands in `.harness/knowledge/verify-commands.json`, each with a name,
the command, a time limit and, for tests, the glob of the XML reports. Bootstrap writes it; the Verifier adds
what it finds missing. Before every Verifier invocation the Runtime runs
`bin/foreman-verify-commands.ps1`, which runs the list against HEAD and leaves the results in
`.harness/run/evidence/verify-commands.json`, with one log per command. The Verifier reads them and does not
run those commands again. A criterion a command proves names it in its ledger row (`command`).

- **The exit code decides.** A failed command puts its criteria back in scope, whatever the ledger says, and
  the Runtime's gate refuses a `DONE` whose named commands it did not itself see pass on the code at HEAD.
- **The Runtime trusts its own copy.** The results the gate reads are kept outside the repository, under a name
  made for this run. The file in `evidence/` is a copy for the Verifier, and the engine is denied editing it.
- **The same code is not checked twice.** A green result stands while no file outside Foreman's own folders has
  changed. A red one, a timed-out one, or one produced on uncommitted changes never does.
- **No new authority.** A command runs only if the permission rules compiled for the engine allow each of its
  parts and the device guard accepts it. Parts may be joined only by `&&` and `|`. Substitution, redirection,
  background jobs and second lines are refused, since a rule written for `./gradlew test*` says nothing about
  what they smuggle in; so are `;` and `||`, which turn a failure into an exit code of 0. A pipe fails when any
  part fails ([ADR-022](./ADR-022-a-piped-exit-code-is-not-evidence.md)).
- **Two results that look green are not.** A test command whose reports hold no test case is a `FAIL`. A command that
  outlasts its limit is stopped, with the Gradle processes it started, and recorded `UNKNOWN`, which blocks
  `DONE` as a failure does.

This revises [ADR-005](./ADR-005-fresh-context-review-done-candidate.md). The Verifier still wrote none of the
code and still alone may report `DONE`, but it now judges only what needs judgement: code and documents read
against a criterion, a device driven through a Journey, the sorting of findings.

## What the Proving Ground run found

Run on 2026-12-16 from the same commit and PRD as ADR-065's second run (`test/verify-commands-066`, run branch
`loop/name-initials`), it ended `DONE`:

| Iteration | What the Runtime ran | Verifier | Seconds | Tokens | Cost |
|---|---|---|---|---|---|
| 3 | 3 commands, all `FAIL` | FULL, 7 criteria | 317 | 773,191 | $2.45 |
| 4 | 4 commands, all `PASS` | 5 to prove, 2 carried; ran no Gradle itself | 71 | 324,691 | $0.50 |
| gate | nothing: 2 results still held | | | | |

The three failures were this ADR's own defect. A run started without a window has no valid stdin, and Gradle
stops with "could not get console handle (errno 6)"; no test run from a terminal could show it. Commands now
get an empty stdin. The Verifier met those failures as intended: its own runs passed, and it still left the
five criteria `UNKNOWN` until the Runtime had seen the commands pass.

It also invented a combined `build-lint-tests` command, because a ledger row could name only one, so the same
Gradle tasks ran twice. A row may now name several.

## Considered Options

- **Leave the commands to the Verifier and check its transcript for the exit code** — rejected: the transcript
  shows that a command ran, not that it ran on the code being certified, and parsing it ties the gate to
  the CLI's output format.
- **Keep the list in the ledger instead of in Knowledge** — nearly chosen, since criteria and commands would sit
  in one file. Rejected because the ledger dies with the run: every run's first pass would again have no
  list, and the first pass is often the only one.
- **Refuse `DONE` when a `command` criterion names no command** — rejected for now. Some proofs are not a plain
  command: the Proving Ground's "take the helper away and the tests no longer compile" moves a file first. The
  gate prints these criteria as proved by the Verifier's own run, so a person can see which they are.
- **Run the commands after every build Iteration too** — rejected: the Iteration already compiles and tests what
  it changed, and a second full run there would pay for a certificate nobody reads.

## Consequences

- The Verifier's time limit no longer has to hold a full build and test run; they finish before it starts.
- When the last pass finds nothing and its commands are already green on the same code, the gate costs seconds. When a
  command was only just added to the list, the gate runs it once, in full, before it accepts `DONE`.
- The last Verifier pass cost $0.50 against $1.18 in the run before it, on the same PRD. Two runs of one small feature
  are an indication, not a measured saving.
- A repository with no list behaves as before ADR-066.
- **Not solved:** the engine writes the list, so it can write a weak command. `true` would pass. The list is
  committed and its changes show in the diff, but no script judges whether a command proves what it is named for.
- **Not solved:** a criterion can avoid the gate by naming no command. If a run ends `DONE` on such a criterion
  and the command turns out red, the rejected option above becomes the rule.
- **Corrected 2026-12-17: the Runtime waited for the Gradle daemon, not for the commands.** It read the script's output
  through a pipe, and a daemon started by a listed command inherits that pipe and keeps it open while it idles, three
  hours by default. On the Proving Ground (`loop/followup-limit-b`) lint ended at 15:33:32 and the Runtime stood still
  until the daemon was stopped by hand at 15:39:18; it went on within seconds. It shows only when a command
  starts the daemon: with one already up there is nothing to inherit. The output now goes to a file and the Runtime
  waits for the script's own process. With a fresh daemon left running, the check returned in 10 seconds.
