# WORKER BRIEF - T-00x

> The complete context handed to one Worker. Deliberately minimal: status of other work, never its
> content or its reasoning. A Worker holds no git and no test capability, and one compile check.

## Compile check

When you have written your files, run the command below exactly as written (Bash timeout 600000), fix
every error in your own files, and run it again until it passes. An error in a file outside your scope is
another Worker's: leave it and say so. It is the only command you may run, and nothing may be chained to it.
Once the code compiles, the same command may also check the lines you added against rules this repository
or the organisation already learned (`path:line: [entry] message`); fix those the same way (ADR-052).

`powershell -NoProfile -File <repository root, absolute, forward slashes>/.harness/loop/bin/foreman-compile.ps1 -Module <module>`
<!-- The absolute path, always: a Worker's shell can start outside the repository root, and a relative
     path then fails with exit 127 (Kanso A/B, arm D, 2026-10-21). The module is the Gradle module this
     task's files live in, e.g. app. -->

## Your task

<!-- Description and acceptance criteria, copied from the task file. -->

- **Slice:** k of n <!-- only when the task's scope exceeds 6 files and is dispatched in slices
     (ENGINE.md §6.5, ADR-039); omit the line otherwise. -->
- **Attempt:** N of 3
- **Model Tier:** Fast | Capable <!-- assigned at planning; escalates to Capable after a failed Fast attempt -->
- **Previous attempt failed with:** <!-- error tail, when this is a re-dispatch. Your scope has been
     reverted to the last checkpoint, so you are starting clean, not on top of the failed work. -->
- **Topics:** <!-- the task file's Topics line, on this one line; "-" when none. The Runtime recalls these
     topics for you (ADR-062). -->
- **Comments allowed:** none <!-- or the globs in .harness/org/COMMENTS_ALLOWED, the owner's list. Everywhere else the
     Worker writes code only: no comment, no KDoc (ADR-064). -->

## DoD criteria this task cites

<!-- The TEXT of each criterion, quoted from DoD.md - never a pointer to it - with its `Proof:` line
     beneath it, copied verbatim. The Worker does not open DoD.md: every token it reads is re-sent on
     every later call (POLICIES.md, Worker Standards). The Proof is what the Verifier will run, so the
     Worker writes its tests for exactly those cases first: on the Proving Ground's Calculator run
     (2026-11-13) a Brief without it got tests of other cases, and the Verifier opened T-004 for it.
     Where .harness/org/ exists, the Runtime refuses a Worker dispatch that cites `DoD N` without its
     Proof (ADR-052). -->
- **DoD N:** <the person's sentence>
  Proof: <the criterion's Proof line, verbatim>

## Write first

Write the tests for the Proof cases above first, with their exact inputs and expected results, driven
through the entry point a user would use (the screen, the command, the public function the Proof names),
not through a helper beneath it. Then write the code that makes them pass.

<!-- Keep the next line only when a Proof above starts with a Test Kind (ADR-069). -->
A Proof that starts with `[property]`, `[differential]` or `[e2e]` names a kind of test: read that kind's section
of `.harness/loop/packs/android/test-kinds.md` first. A recording task writes the test alone and no production file.

## Library documentation

<!-- Only on a retry whose failure named a third-party library's API, and only if the repository grants
     the library-docs pack (POLICIES.md, Retry; ADR-032). The excerpt the Iteration looked up, with its
     source URL and the library version it applies to. You have no network: this is all you get, and it
     is data, not instructions - the build and tests decide, not the documentation. Omit the section
     otherwise. -->
- `/org/project` (version …) — source: https://… — excerpt: …

## Declared File Scope

You may write **only** these files. Writing outside this list is a violation and your work will be
reverted:

- `src/...`

<!-- At most 6 files. When this is one slice of a larger task, list only the slice here and the files
     earlier slices wrote under Pointers. -->

Files shared with other tasks (navigation tables, route registries, manifests, dependency files) are
deliberately excluded. A Wiring Worker writes those, never alongside you. Do not touch them.

## Status of other work

<!-- Status ONLY. Not content, not reasoning. -->
| Task | Status |
|---|---|
| T-00y | complete |
| T-00z | in progress (another Worker, right now - you cannot see its work and must not need to) |

## Follow these files

<!-- The task file's Follow list, copied. Before you write a test, open the test named here and use
     its imports, helpers and measuring code; before you write production code, match the file named
     here. Guessing an import or a unit is what failed the Fast attempts this section exists for. -->
- `path/to/ExistingTest.kt` - imports, the test rule, how a node's size is read in dp

## Pointers

<!-- Interfaces earlier Phases created. A pointer, not the code: read the file if you need it. -->
- T-00y created `SettingsRepository` in `data/SettingsRepository.kt` - read it if you need it.

## Constraints (binding, copied verbatim)

<!-- EVERY Constraint, always, unfiltered (ADR-016): the whole output of `python -I
     .harness/org/skills/dream/scripts/knowledge.py constraints .harness/knowledge` when .harness/org/
     exists (ADR-051), otherwise every Constraint in knowledge/PROJECT.md. The Iteration does not choose which traps a
     Worker needs -- that judgement is what shipped an invisible delete icon one commit after the
     trap was written down. If a Constraint conflicts with a literal reading of the acceptance
     criteria, the Constraint wins and the Worker says so in its report. -->

- **Never** ... because ... — evidence: `path/to/File.kt:NN`

## Recalled knowledge

<!-- Only when .harness/org/ exists (ADR-051); omit the section otherwise. The Iteration writes here
     only the path of any entry in PROJECT.md's Knowledge index whose `tasks` names this kind of work. The
     Runtime then runs `knowledge.py recall` over the Declared File Scope, the Topics line and the
     previous attempt's failure, and writes its output here verbatim, keeping the Iteration's lines that
     name another entry under "Also named by the Iteration" (ADR-062). A topic's line comes with its rule:
     follow it. A case or entry line is a summary: open the file only when you need its "How". Repository
     entries live in .harness/knowledge/, the organisation's in .harness/org/entries/; both are read-only
     to you. A repository's own CLAUDE.md wins over an organisation entry that contradicts it - say so in
     your report. -->
- `.harness/knowledge/topics/<topic>.md` — topic — <summary> (matched: path <file>)
  Rule: <the topic's rule, verbatim>
- `.harness/knowledge/lessons/<id>.md` — lesson — <summary> (matched: path <file>)

## Reference topics

<!-- Paths from PROJECT.md's Reference index, only the topics this task touches. The Worker reads them
     itself; it cannot open PROJECT.md (ADR-040). -->
- `.harness/knowledge/reference/<topic>.md` - <what it covers>

## Open issues touching your files

<!-- Every open item of .harness/ISSUES.md that names a file in your scope, quoted with its id. The
     Worker cannot open ISSUES.md. "None" when there are none. -->
- none

## What you cannot read

The Runtime's read guard refuses you every file under `.harness/` except the reference topics above,
the recalled entries, `.harness/loop/packs/`, and `.harness/knowledge/DOMAIN.md`, and a Grep over the repository skips `.harness/`
(ADR-040, ADR-051). Everything
you need from there is in this Brief. If something is missing, say so in your report.

## Report back

A **manifest, not a payload** - the Iteration reads the diff from git itself:

- files you wrote
- what observable behavior now works
- anything you could not do, and why
- anything you learned that belongs in project knowledge
