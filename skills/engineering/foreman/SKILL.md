---
name: foreman
description: Start or resume the Foreman engine in this repo, from inline requirement text or a path to a requirement document. Supervises the run live, handles ESCALATE gates as normal conversation instead of manual file edits, and reports a roll-up summary of all loop branches when done. Prefix --auto or --collab to choose the Run Mode (with optional --hours N / --iterations N budgets), or pass `mode auto|collab` to switch a run in progress.
disable-model-invocation: true
---

The user's raw input (inline requirement text, OR a path to a requirement document, OR empty,
optionally preceded by a mode flag — OR a `mode` command) is:

$ARGUMENTS

Follow these steps in order. Do not skip steps or add interpretation beyond what's specified.

## 0. Run Mode (ADR-027)

A run is either **Collaborative** (important decisions stop for the user) or **Autonomous** (the
engine decides alone and reports everything at the end). The mode lives in `<git-dir>/foreman-mode`,
where `<git-dir>` is the output of `git rev-parse --absolute-git-dir` — outside the working tree on
purpose, so switching it never leaves a change the engine would revert as crash debris. The engine
is denied write access to it; only the user, through this skill, changes it.

Trim $ARGUMENTS and check, in this order:

- **It is `mode` alone** → report the current mode (the file's first line; missing means
  Collaborative) and whether a run is in progress (`.harness/run/` exists). Stop.
- **It is `mode auto` / `mode autonomous` / `mode collab` / `mode collaborative`** → this is a
  switch, not a launch.
  - If `.harness/run/` does not exist, no run is in progress to switch, and the next launch starts
    Collaborative unless told otherwise. Do not write the file; tell the user to launch with
    `/foreman --auto <requirement>` instead. Stop.
  - Otherwise write `Autonomous` or `Collaborative` as the file's only line. If a run is live (a
    Monitor is attached, or the runtime's lock file `%TEMP%\loop-run-<repo-folder-name>.lock` names
    a live PID), tell the user it takes effect at the **next** iteration — the one in flight
    finishes under the old mode — and that the stream will print `mode switched: ...`. If no run is
    live, tell the user the mode applies when they next run `/foreman`. Stop.
- **It starts with flags** → consume leading tokens, in any order, while they are one of:
  - `--auto` / `--collab` → remember the mode (`Autonomous` / `Collaborative`);
  - `--hours <n>` → remember an hour budget (a positive number) for `-MaxHours`;
  - `--iterations <n>` → remember an iteration budget (a positive whole number) for `-MaxIterations`.

  Stop at the first token that is none of these, and continue to step 0a. The remainder is the input for step 3 —
  requirement text or a path, exactly as if the flags were not there. A budget flag without a valid
  number is an error: stop and tell the user which flag was malformed.
- **Anything else** → no flags. Continue to step 0a. The runtime keeps a run-in-progress's mode, and
  starts a new run Collaborative.

An Autonomous run never stops to ask after the DoD approval, so its budgets are the only thing that
ends it early. When a new run is launched with `--auto` and no `--hours`, tell the user the run is
bounded only by the default 50 iterations, and that `--hours <n>` adds a wall-clock limit.

## 0a. Pin Foreman-Knowledge into .harness/org/ — every launch, before anything else

A run reaches Knowledge only through Foreman-Knowledge (`Phong-Kaster/Foreman-Knowledge`): its
Organisation Knowledge entries, the entry schema, and `knowledge.py`, the port every Brief's Constraints
and recalled entries come from and every new entry is filed through (ADR-050, ADR-051). This step runs
before anything else, so a question about it comes before any code is written. Skip it for the `mode`
commands of step 0, as step 0b does.

1. **Find it.** Read `knowledge_path` from `~/.foreman/config.json`. If the file or the key is missing,
   or `git -C <path> rev-parse --is-inside-work-tree` fails there, ask the user for the path of their
   Foreman-Knowledge clone. Check the answer the same way, and write it back to `~/.foreman/config.json`
   as `knowledge_path` (forward slashes, other keys kept). If the user has none, continue without it
   for this launch and say the run keeps its Knowledge by hand, as before — unless
   `.harness/knowledge/lessons/`, `episodes/` or `solutions/` exists: that repository's Knowledge is kept
   as entries and only the port can read it, so the runtime would refuse to start. Say so and stop.
2. **Python.** Run the `Python 3` entry's `check` from `<SkillDir>/dependencies.json` (`<SkillDir>` as step
   1 finds it). If it fails, show its `install` command and run it only if the user says yes; without
   Python, continue as without Foreman-Knowledge (the same exception applies).
3. **Fetch and pin.** `git -C <path> fetch --quiet origin main`, then `git -C <path> rev-parse origin/main`
   is the commit this run uses. If the fetch fails (offline), use the `origin/main` already fetched and
   say so in one line. Never use the clone's working tree or its current branch: only what the human
   merged into `main` is Organisation Knowledge.
4. **Materialize.** If that commit has no `skills/dream/scripts/knowledge.py`
   (`git -C <path> cat-file -e <sha>:skills/dream/scripts/knowledge.py` fails), it predates the port:
   delete `.harness/org/`, say so, and continue as without it. Otherwise replace `.harness/org/` wholesale
   with that commit's `entries/`, `schema/` and `skills/dream/scripts/`:

   ```bash
   rm -rf .harness/org && mkdir -p .harness/org
   git -C "<path>" archive <sha> entries schema skills/dream/scripts | tar -x -C .harness/org
   echo <sha> > .harness/org/COMMIT
   ```

   Then make sure `/.harness/org/` is a line of the file `git rev-parse --git-path info/exclude` names
   (append it if not), so the copy never enters a commit. The engine is denied writing it.

   Last, write this repository's **scopes** to `.harness/org/SCOPES` (ADR-058). An organisation entry with
   a `scope` (`ads`, `imaging`, `media3`, …) reaches only a repository that declared one of them, and
   `knowledge.py` reads them from this file. Look up the repository's root in the `scopes` object of
   `~/.foreman/config.json` — the root is the parent of `git rev-parse --path-format=absolute
   --git-common-dir` (so a worktree uses its main checkout's entry), forward slashes, compared without
   regard to case — and write its names one per line. No `scopes` key, or no entry for this root: write
   an empty file. Never ask about it and never add an entry yourself: an undeclared repository gets only
   unscoped entries, as the owner decided on 2026-11-30, and declaring is the owner's edit.

   In the same way, write `.harness/org/COMMENTS_ALLOWED` (ADR-064) from the `comments_allowed` object of
   `~/.foreman/config.json`: this root's file globs, one per line, or an empty file when the key or the root is
   missing. Foreman writes no comment in code outside those files. No comment is the default, so never ask about it.
   Add globs to `comments_allowed` only when the person asks for comments in this conversation and names the files
   or the repository; say which globs you added.
5. **Report** the commit and the scopes in one line (`Foreman-Knowledge @ <sha, 12 characters>, scopes:
   ads, imaging` or `scopes: none`). The runtime prints the same at start and shows the commit on the This
   run tab of `FOREMAN.html`, from `.harness/org/COMMIT`, so the report says which Knowledge the run used.
   A run resumed by a later launch uses that launch's commit and scopes.

## 0b. Bring Foreman's skills up to date — every launch

Before anything is synced or launched, make sure this repository runs the newest Foreman. A stale
skill copy silently reverts `.harness/loop/` to an older runtime on every `/foreman` — including
older permission rules — so checking first is cheap insurance. Skip this step for the `mode`
commands of step 0: they switch a run in progress and must not change its runtime.

1. **Find Foreman's skills.** Read `skills-lock.json` and take every skill whose `source` is
   `Phong-Kaster/Foreman` (`foreman` itself, and any pack such as `library-docs` or the
   `android-*` packs). Update only those — never the repository's other skills. No lock file, or no
   Foreman entry: skip to step 0c.
2. **Refuse to mix in local edits.** If `git status --porcelain` already shows changes under those
   skills' directories (`.agents/skills/<name>`, `.claude/skills/<name>`) or `skills-lock.json`,
   do not update: tell the user their installed skill has local changes, and continue with it.
3. **Update:** `npx -y skills@latest update <name> <name> … -p -y`, with a timeout of a few minutes.
   Its output says "Updated" whether or not anything changed, so **ignore the output**.
4. **Decide from git**, not from the updater: `git status --porcelain --` those directories and
   `skills-lock.json`.
   - **Nothing changed** → already the latest. Say so in one line and continue.
   - **Something changed** → commit exactly those paths on the current branch, before step 2
     copies anything: `chore(foreman): update Foreman skills to the latest release`, naming the
     skills in the body. Committing is what keeps the next iteration from finding them as a dirty
     tree it would treat as crash debris (ENGINE.md §6.1). On a new run the commit lands before the
     Loop Branch exists; on a run in progress it lands on the Loop Branch and counts once against
     its iteration budget (ADR-024) — say so. Tell the user which skills changed, and whether
     `ENGINE.md` or `POLICIES.md` did, since a run in progress picks those up at its next iteration.
5. **If this file itself changed**, re-read it now and follow the new version from step 0 — once;
   do not update again on the second pass.
6. **If the update fails** — offline, registry down, a timeout — continue with the installed
   version and tell the user in one line. Never block a run on an update check.

## 0c. Make sure Foreman's own tools are here — every launch

`<SkillDir>/dependencies.json` (find `<SkillDir>` as step 1 describes) lists what Foreman needs, in
two groups that never mix (ADR-036):

- **`foreman`**: tools Foreman itself runs on this machine. Check them here.
- **`consumer`**: libraries the engine adds to this repository's own build at Bootstrap. **Do not
  install those here.** The engine adds them on the Loop Branch at Bootstrap: the `default` ones without
  asking, any other one only once the human approves it in the DoD.

For each `foreman` entry that is not `development_only` — and, when it has `only_when`, only if that
file exists at the repository root — run its `check` command, with a timeout of a minute:

1. **It passes:** nothing to do.
2. **It fails and the entry is `auto`:** npx fetches it on first use. Run the `check` once more, so the
   fetch happens now rather than mid-run. If it still fails, say so in one line and continue.
3. **It fails and the entry is not `auto`:** this is software on the user's machine. Name the tool,
   say what it is for (`why`), and show its `install` command. Run that command only if the user says
   yes. Never install system software unasked.
4. **A `required` tool is still missing:** stop and say which one, because the run cannot work without
   it. An optional one (`required: false`) never blocks: say what will not work without it — device
   checks without adb, documentation lookups without Context7 — and continue.

Report the result in one line when everything passes. Skip this step for the `mode` commands of
step 0, as step 0b does.

**In an Android repository, keep Android CLI current and visible to the engine** (decided by the
human, 2026-11-06; ADR-047). When the repository root has `build.gradle.kts` and `android --version`
passes:

1. **Update it:** `android update`, with a timeout of a few minutes. It takes about two seconds when
   already current.
2. **Install its skill into this repository:** `android skills add android-cli --project=.
   --agent=claude-code`, which writes `.claude/skills/android-cli/SKILL.md`. Not `android init`: that
   installs the skill for the user only, and the engine runs with `--setting-sources project,local`
   (ADR-038), so it never sees a user-level skill.
3. **Decide from git**, as step 0b does: if `git status --porcelain -- .claude/skills/android-cli`
   shows a change, commit exactly that path on the current branch,
   `chore(foreman): install the android-cli skill`, and say so — on a run in progress it counts once
   against its iteration budget (ADR-024). Nothing changed, or the path is ignored: nothing to commit.

If either command fails — offline, a timeout — say so in one line and continue. Never block a run on
Android CLI.

## 0d. Install Foreman's default skills — every launch

`<SkillDir>/dependencies.json` has a third group, **`skills`**: skill packages Foreman installs into
every consumer repository, at project level, so the engine and its subagents can load them (decided by
the human, 2026-11-13; ADR-049). The first is Matt Pocock's skills (`mattpocock/skills`), every skill
in it. A user-level install never reaches the engine, which runs with `--setting-sources
project,local` (ADR-038). Skip this step for the `mode` commands of step 0, as step 0b does.

For each `skills` entry:

1. **Refuse to overwrite local edits.** Its `install` command silently overwrites an edited skill
   (measured 2026-11-13). If `git status --porcelain` shows changes under `skills-lock.json` or the
   directory of any skill whose `source` in `skills-lock.json` is the entry's package
   (`.claude/skills/<name>`), do not install: tell the user which skills have local changes, and
   continue with them.
2. **Install or update:** run its `install` command
   (`npx -y skills@latest add mattpocock/skills --skill '*' --agent claude-code -y`), with a timeout
   of a few minutes. The same command installs a skill the package added since the last launch and
   updates the ones already here; on a repository that is already current it changes nothing.
3. **Decide from git**, as step 0b does: if `git status --porcelain -- skills-lock.json .claude/skills`
   shows a change, commit exactly those paths on the current branch,
   `chore(foreman): install Foreman's default skills`, naming the package in the body, and say so —
   on a run in progress it counts once against its iteration budget (ADR-024). Nothing changed, or
   `.claude/skills/` is ignored and the lock file did not change: nothing to commit.

If the command fails — offline, a timeout — say so in one line and continue with the skills already
installed. Never block a run on a default skill.

## 1. Locate the installed runtime files

Check `.claude/skills/foreman/` and `.agents/skills/foreman/` (identical copies) —
use whichever exists; call it `<SkillDir>` below. It contains `ENGINE.md`, `POLICIES.md`,
`models.json`, `dependencies.json`, `agents/`, `bin/`, `capabilities/baseline.json`, `packs/`,
`templates/`, `scripts/run.ps1`.

## 2. Sync .harness/loop/ at the repo root

Copy `<SkillDir>/ENGINE.md`, `POLICIES.md`, `models.json`, `dependencies.json`, `agents/`, `bin/`, `capabilities/`,
`packs/`, `templates/`, and
`scripts/run.ps1` (as `.harness/loop/run.ps1`) into `.harness/loop/` at the repository root, overwriting existing
copies there.
Never touch `.harness/run/`, `.harness/knowledge/`, or `PRD.md` — those are per-repo runtime state, not part of
the distributable, and must survive across skill updates untouched. `.harness/org/` is step 0a's, not
part of the distributable either.

`.harness/loop/` is never the repository's to commit. `run.ps1` adds `/.harness/loop/` (and `/.harness/org/`) to
`git rev-parse --git-path info/exclude` on every launch when HEAD does not track it, and stops the run `FAILED` if a
checkpoint commits it anyway (ADR-060). Never stage it yourself, and never undo that exclude.

## 3. Resolve the PRD input

Take the input left after step 0 removed any flags, trimmed.

- Resolves to an existing file on disk → this is a **document path**. Note its full resolved
  path — pass it to the runtime as `-PrdPath`. Do not read or alter the file's content.
- Does NOT exist as a file, but looks path-like (contains `\` or `/`, a drive-letter pattern like
  `X:`, or ends in a file extension such as `.md`/`.txt`/`.docx`) → STOP. Tell the user the path
  was not found and ask them to correct it or provide plain requirement text instead.
- Otherwise → this is **inline requirement text**. Write the argument verbatim (no rewriting, no
  summarizing, no expanding) into `PRD.md` at the repo root.
- $ARGUMENTS is empty and `PRD.md` already exists at the repo root → proceed directly with it.
- $ARGUMENTS is empty and no `PRD.md` exists → stop and ask the user for requirement text or a
  document path. Do not start the runtime without a PRD.

If `PRD.md` already exists and its content is identical to new inline text, skip writing. If it
exists and differs, ask the user to confirm before overwriting — never overwrite silently.

## 4. Launch the runtime

Start it **outside this session's process tree**, so it outlives the session. A run lasts hours, and
whatever this session started dies with it: a `run_in_background` command was ended by the tool's
background time limit 30 minutes into Kanso's Run 1, and a process started from the session died when
the app closed, in the middle of Kanso's Run 3 (2026-10-07). On Windows, have WMI create the process,
with no window anyone could close by accident:

```powershell
$si = New-CimInstance -ClassName Win32_ProcessStartup -ClientOnly -Property @{ ShowWindow = [uint16]0 }
Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{
    CommandLine = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File .harness/loop/run.ps1 <arguments>'
    CurrentDirectory = '<the repository root>'
    ProcessStartupInformation = $si }
```

with `<arguments>` as follows:

- Document-path case: `-PrdPath "<resolved path from step 3>"`
- Inline-text / existing-PRD.md case: none

The result's `ProcessId` is the run. Tell the user, so they can stop it: `taskkill /PID <id> /T /F`
ends the run and the engine it started.

If step 0 found a mode flag, append `-Mode Autonomous` or `-Mode Collaborative`. Without a flag,
pass no `-Mode` at all — passing one would overwrite a switch the user made with `/foreman mode`.
Append `-MaxHours <n>` and `-MaxIterations <n>` for the budget flags step 0 found.

Tell the user it started, which mode it is running in (every iteration header in the log ends with
`| mode <Mode>`), and note the log path it prints (`%TEMP%\loop-run-<repo-folder-name>.log`).

## 5. Supervise live

Immediately attach a Monitor to the same log file (`tail -f` on the path from step 4), unfiltered,
with `persistent: true` — a run can take a long time. Every line `run.ps1` writes (iteration
headers, `engine>` tool-use lines, `engine:` text snippets, `Status:` lines) now streams into the
conversation live, the same as any other command's output. The run is not this session's child, so
its exit reaches no one by itself: in the same Monitor, also poll the `ProcessId` from step 4
(`tasklist /FI "PID eq <id>"`) and print a line when it is gone.

You do **not** need to keep your own notes of non-blocking findings any more: the engine
updates `.harness/ISSUES.md` every iteration, carrying every unsigned item over, and that file
survives the Cleanup Commit. Read it rather than reconstructing it.

Two new stream lines are normal and are **not** failures — do not stop the monitor for either:

- `waiting for quota reset — HH:MM:SS remaining` — the run hit the usage ceiling and is sleeping
  until the window resets, then continuing on its own (ADR-012). Tell the user when it resumes.
- `Crash detected (idle timeout)` / `(hard timeout)` — a hung iteration was killed; the Watchdog
  re-invokes and the next iteration recovers from the last checkpoint.
- `Timeout (after-result) killed the engine process tree` — the engine had already reported, but
  something it left running kept its process alive; its status stands and the run goes on.
- `mode switched: <old> -> <new>` — the user switched the run with `/foreman mode ...`; tell them
  it has taken effect.

In an Autonomous run, `Autonomous mode: backing off instead of stopping at the crash limit` is
normal too: nobody is there to restart it, so the Watchdog keeps retrying with a growing wait.

Treat a `Status: ESCALATE`, `Status: DONE`, `Status: DONE_PARTIAL`, or `Status: FAILED` line arriving
in the stream, or the process exiting, as the trigger to stop the monitor and move to the matching
step below. Exit code 6 means the run stopped at the quota ceiling — report that and offer to resume
after the reset. Exit code 5 means a budget (iterations or hours) ran out. The runtime prints
`Foreman page: <path>` on **every** exit, in both modes, including budget, quota and crash-limit
stops; in an Autonomous run, handle it as step 7b does in addition to the matching step.

## 6. On ESCALATE

`.harness/run/ESCALATION.md` is a **queue**, so expect more than one pending entry — the engine parks
questions and keeps working, and only stops when it runs out of executable work (ADR-007). An entry
is pending when its `Status` is `pending` **and** `.harness/run/DECISIONS.md` has no answer under a
`## D-00N` heading for its id yet. A heading with nothing under it but comments is not an answer: the
file is provisioned with an empty `## D-001`. Read every pending entry. Do not look for answers inside `ESCALATION.md`:
its `### Decision` section is a pointer, never filled in (ADR-025).

Open the batch with a heading that names it as a Foreman decision request, not an ordinary
clarifying question — e.g. "Foreman needs a decision (D-001, D-003 pending):", listing every
pending ID. This is the only point at which `ESCALATE` becomes visible to the user; presented as
plain prose it reads identically to Claude pausing to ask something on its own, and the user has no
way to tell an engine-mandated gate from an ordinary question. Keep the same heading, translated
into the conversation's language, on every re-presentation of a still-pending entry.

Tell the user everything waiting on them is on one page, `FOREMAN.html` at the repository root,
which the runtime renders and opens on `ESCALATE`: the **Needs you** tab holds every pending entry and
every check awaiting a person; the **Definition of Done** tab holds the DoD, every criterion numbered
and grouped by category, with earlier runs' DoDs below it, newest first. Edits to the DoD go in
`.harness/run/DoD.md`, which the page is rebuilt from. If the page is missing or closed, run
`powershell -NoProfile -File .harness/loop/run.ps1 -Page`. Summarise the entries in chat as well; when
you summarise a DoD, use each criterion's plain sentence, never its `Proof:` line (ADR-035).

Present them as a batch, most blocking first — an entry's `Blocks tasks` field tells you how much
work each one is holding up. Offer the engine's own proposed options as choices when they are
discrete (e.g. approve / edit / reject a Definition of Done), or ask openly otherwise. Never tell
the user to open the file themselves. Also read `ISSUES.md` and report any tasks the engine
abandoned, with their failure reasons — the user may want to answer a question differently once
they see what failed.

When the run is Collaborative, add one more choice to the batch: **switch to Autonomous and let
the engine decide the rest** with its own recommendations, recorded as assumptions and reported at
the end. The DoD approval entry is never covered by that choice — in both modes the user approves
what "finished" means (ADR-027) — so if it is pending, ask for it on its own either way.

Once answered: append each decision and its rationale to `.harness/run/DECISIONS.md`, under a
heading naming the entry's id (`## D-001`), exactly as that file's own header instructs. **Never
write into `ESCALATION.md`** — the engine reads answers only from `DECISIONS.md` (ENGINE.md §6.2),
so an answer written anywhere else is silently never consumed and the run escalates again on the
same question. `DECISIONS.md` is provisioned by the runtime; if it is somehow missing, create it
from `.harness/loop/templates/DECISIONS.template.md` first. Answering a subset is fine — unanswered
entries stay queued and their tasks stay blocked. If the user chose to switch, answer only the DoD
approval (if pending) and relaunch with `-Mode Autonomous`.

Then return to step 4 (relaunch, re-attach the monitor). Repeat until the run reaches DONE or
FAILED.

## 7. On DONE

Read the Cleanup Commit message for the branch that just finished (`git log -1 <branch>`) — per
the engine's own contract it already contains what was built, DoD evidence, and notable
amendments.

Then build a **roll-up across every `loop/*` branch** in the repository (`git branch --list
'loop/*'`), not just the one that just finished:

- `DONE` branches → use their Cleanup Commit message directly.
- In-progress or stuck-at-escalation branches → commit history since it diverged from the default
  branch, plus that branch's `.harness/run/STATE.md` / `.harness/run/PLAN.md` for current progress and any pending
  decision.
- Stale/abandoned-looking branches → flag as such rather than guessing at intent.

Present a table: branch → status (DONE / in-progress / escalated-awaiting-decision / abandoned) →
what it contains → merge-ready or not. Then surface `ISSUES.md` for the branch that just finished:
abandoned tasks with their failure reasons, unfixed review findings, and recorded assumptions. A
`DONE` run should have none of the first kind — if it does, something is inconsistent and worth
saying so.

Remind the user that merging is always their manual step — neither this skill nor the engine ever
merges. The engine pushes only the Loop Branch, and only when this repository granted push (ADR-011).

**Then the Dreaming pull request (ADR-054).** After `DONE` or `DONE_PARTIAL` the runtime keeps running
for a few minutes: it starts `/dream`, which proposes what the run taught as a pull request of its own.
Wait for the runtime process to exit, then read the last `dreaming:` line of the log from step 4:
`dreaming: pull request <link>`, `dreaming: no pull request (…)`, `dreaming: skipped, no skill …`,
`dreaming: stopped after …` or `dreaming: failed: …`. Give the user the link, and say to merge
the run's own pull request first and this one after, because the next run is briefed only with what is
merged. A pass that opened nothing or failed changes nothing about the run; offer `/dream` by hand.

## 7b. The This run tab (Autonomous runs)

Every run ends with `FOREMAN.html` at the repository root, rendered by the runtime from the engine's
Markdown files (ADR-034); for an Autonomous run its **This run** tab is the report of what the engine
decided and did alone. It is excluded from git, so it never appears in `git status`. Give the user its
path, then summarize it in the conversation from the ledgers it was built from — never ask the user to
open files to find out what happened:

- the outcome and the reason line;
- the Foreman-Knowledge commit the run used (`.harness/org/COMMIT`, or none);
- every assumption in `.harness/run/ASSUMPTIONS.md` (id, the question, what was taken), Tier-3 ones
  first, since each marks DoD criteria that can never make the run `DONE`;
- every entry in `.harness/run/RECOVERY.md` — what was deleted, snapshotted or pushed, and that each
  has a restore command;
- the `human` criteria under "Awaiting a person" in `.harness/ISSUES.md`, as the checklist the user
  can work through now.

Offer two ways forward: overturn any assumption by answering its id (written into
`.harness/run/DECISIONS.md` exactly as step 6 describes, then relaunching), or sign off the
"Awaiting a person" checklist the same way. After a `DONE` the `.harness/run/` ledgers are gone from
the tip; read them from the commit before the Cleanup Commit (`git show <cleanup>^:.harness/run/ASSUMPTIONS.md`).

## 8. On FAILED

Stop. Report `.harness/run/STATE.md`'s last recorded findings for that branch, plus `ISSUES.md` if it
exists. Do not attempt a roll-up.

## 9. A run that ends incomplete

A Collaborative run with abandoned tasks reports `ESCALATE`, never `DONE`, and never runs the
Verifier — an incomplete feature is not verified, by design. An Autonomous run reports `DONE_PARTIAL`
instead (exit 7): it did run the Verifier over the `machine` criteria, but it is just as incomplete,
and step 7b's report is the primary artifact. `.harness/run/` therefore survives on the branch (no Cleanup
Commit ran), so the full failure detail is still there. Report `ISSUES.md` as the primary artifact
and be explicit that the feature is **not** complete: say which DoD criteria are unmet rather than
implying the branch is mergeable.
