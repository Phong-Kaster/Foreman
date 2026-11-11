# Android CLI is updated on every launch in an Android repository, and its skill is installed into the repository because the engine never sees the user's

Until 2026-11-06 Foreman had never used Android CLI. A search of `.harness/loop/`, `skills/`, `docs/`,
`README.md` and the whole git history found no `android` command and no commit mentioning the tool;
`dependencies.json` listed adb as the only Android tool on the machine, and `baseline.json` granted no
`android` command. Devices were driven by raw adb inside `foreman-device.ps1`: `uiautomator dump` to
read the screen (line 199) and `screencap` to photograph it (line 382).

Google publishes Android CLI (`android`, version 1.1.16717390 on the operator's machine that day) as
the entry point for agents building Android apps: SDK setup, project templates, build, install and run,
emulators, a JSON UI tree, selector-based input, host-side Compose preview rendering, APK and R8
analysis, profiling, Crashlytics signals and the Android Knowledge Base. Its documentation gives two
instructions for agents: run `android update` regularly, and run `android init` to install the
`android-cli` skill.

The second instruction does not reach Foreman's engine, and only a test showed why. `android init`
installs the skill for the **user**: on the operator's machine it sits in `~/.claude/skills/android-cli`
and `android skills list` reports it installed for eight agents. The engine is launched with
`--setting-sources project,local` (`run.ps1`, ADR-038), which drops the user layer on purpose; measured
on 2026-10-08 it cut the skills the engine loaded from 92 to 22. A skill installed by `android init`
therefore reaches the person's own Claude Code session and never an Iteration or its subagents.
`android skills add android-cli --project=<dir> --agent=claude-code`, run in a scratch git repository,
wrote exactly one file, `.claude/skills/android-cli/SKILL.md`, at project level, where the engine's
`Skill` tool finds it.

**Decided by the human, 2026-11-06:** Android CLI is integrated into Foreman. `/foreman` updates it on
every launch and installs its skill into the consumer repository, in every Android consumer repository,
meaning one whose root holds `build.gradle.kts`.

## The mechanism

`dependencies.json` gains an `Android CLI` entry in the `foreman` group, optional, not `auto` (it is
system software, so `/foreman` shows the install command and asks, as for adb), with a new field
`only_when: "build.gradle.kts"`: the entry is checked only in a repository whose root holds that file,
so a web or PowerShell consumer is never offered an Android tool.

`SKILL.md` step 0c, which already runs on every launch and is skipped for the `mode` commands, gains a
paragraph for Android repositories where `android --version` passes:

1. `android update`. Measured: 1.7 s when the tool is already current.
2. `android skills add android-cli --project=. --agent=claude-code`.
3. Whether that changed anything is decided from git, as step 0b decides for Foreman's own skills: a
   change under `.claude/skills/android-cli` is committed alone, `chore(foreman): install the
   android-cli skill`, because an uncommitted file would meet the next Iteration as a dirty tree it
   treats as crash debris (ENGINE.md §6.1). A repository that ignores `.claude/skills/` has nothing
   to commit.

Either command failing, offline or on a timeout, is one line of output and the launch continues, the
same rule step 0b keeps: an update check never blocks a run.

This is a human decision about the launcher, not a Ratchet line. Nothing is added to `ENGINE.md` or
`POLICIES.md`, and no run failed for want of it.

## Considered Options

- **`android init`, as Google's documentation says** — rejected: it installs at user level, which the
  engine is built not to read (ADR-038). It would have looked done and changed nothing for the engine.
- **Let the engine read the user layer again, so `android init` is enough** — rejected: the user layer
  is what ADR-038 removed, along with the operator's personal plugins and a SessionStart hook that
  injected a formatting ruleset into every invocation. Undoing that for one skill trades a known
  failure for a convenience.
- **Ship a copy of the `android-cli` skill inside Foreman's distributable** — rejected: the skill
  documents a tool Google updates on its own schedule, and a vendored copy is stale from the next
  release. Installing it from the CLI on every launch keeps the skill and the binary at the same
  version.
- **Update and install from `run.ps1`, at each Iteration** — rejected: a network call and a change to
  a machine-wide tool inside a run, repeated every Iteration, for something a launch does once.
- **Run in every consumer repository** — rejected by the human: an Android tool has no use in a
  repository that builds no Android app.
- **Also match Groovy `build.gradle`** — not chosen, and the closest call. The human named
  `build.gradle.kts`; a Groovy-DSL Android project is a real case this misses (below).

## Consequences

The engine and its subagents can load the `android-cli` skill in any Android consumer repository,
and the binary it describes is the newest release at every launch. A launch in an Android repository
costs about two seconds more when nothing is new.

Running the latest release means a run can meet a changed `android` between two launches with no pin
to roll back to. That is the trade the human chose by asking for "the latest"; a release that breaks a
run is the evidence that would pin a version.

- **Closed the same day by [ADR-048](./ADR-048-the-engine-uses-android-cli-in-full-but-three-machine-wide-commands-and-the-verifier-drives-devices-with-journeys.md):**
  the engine knew the tool and was not allowed to run it. The human then granted every `android`
  command but three machine-wide groups, and of raw adb `devices` and `shell input`.
- **Open:** a Groovy-DSL Android project (`build.gradle` only), or one whose Gradle root is a
  subdirectory, is not detected.
- **Open:** Android CLI collects usage metrics unless `--no-metrics` is passed. Nothing sets it; an
  `.androidrc` holding `--no-metrics` would be the mechanism if the human wants it off.
- **Not solved:** the Pester suite checks that `SKILL.md` and `dependencies.json` say this; nothing
  runs a real `android` in a test, so a changed command name in a future release would surface only at
  a launch.
