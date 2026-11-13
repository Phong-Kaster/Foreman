# Matt Pocock's skills are Foreman's default skills, installed into every consumer repository at project level on every launch

Until 2026-11-13 Foreman installed exactly one third-party skill into a consumer repository, Google's
`android-cli`, and only in an Android one (ADR-047). Every other skill the engine could load was
Foreman's own: `foreman` and the knowledge packs (`library-docs`, `compose-visual-testing`,
`device-verification`).

The operator had been using Matt Pocock's skills (<https://github.com/mattpocock/skills>) by hand, as
the Claude Code plugin `mattpocock-skills@claude-plugins-official`, installed at user scope. Checking it
on 2026-11-13 found two things. The plugin was at version 1.3.1 with 11 skills, while the repository
listed 38 (`npx -y skills@latest add mattpocock/skills --list`): 27 in its "Mattpocock Skills" group,
11 in "General". And a user-scope install can never reach Foreman's engine, which is launched with
`--setting-sources project,local` (`run.ps1`, ADR-038); ADR-047 found the same for `android init`.

**Decided by the human, 2026-11-13:** Matt Pocock's skills are Foreman's default skills. Every skill in
the repository is installed, all 38 on that date, not a curated subset. They are installed in both
places the operator works: on the operator's machine at user level, and by `/foreman` into every
consumer repository at project level, where the engine finds them. Their update is checked once per
session: on the machine by a `SessionStart` hook, in a consumer repository on every `/foreman` launch.

The machine-level half is the operator's own setup (`~/.claude/settings.json`, outside this
repository) and is recorded here only because it is the same decision. The plugin was uninstalled the
same day and replaced by `npx -y skills@latest add mattpocock/skills -g --skill '*' --agent claude-code
-y`, which the hook re-runs.

## The mechanism

`dependencies.json` gains a third group, `skills`, beside `foreman` (tools on the machine) and
`consumer` (libraries in the consumer's build). An entry names the package, its source, why Foreman
installs it, and its `install` command. A skill package is neither of the existing two: it runs on no
machine as a tool and goes into no build, but it is still third-party code Foreman puts into someone
else's repository, which ADR-036 says the manifest must declare.

`SKILL.md` gains step 0d, after the tool check of step 0c because it needs `npx`, and skipped for the
`mode` commands like 0b and 0c:

1. If `skills-lock.json` or the directory of a skill from that package already has local changes, do
   not install, and say so.
2. Run the entry's `install` command,
   `npx -y skills@latest add mattpocock/skills --skill '*' --agent claude-code -y`.
3. Decide from git whether anything changed, and commit exactly `skills-lock.json` and `.claude/skills`,
   `chore(foreman): install Foreman's default skills`.

Each step answers a measurement taken in a scratch git repository on 2026-11-13:

- The first install took 5.7 s and wrote 38 directories under `.claude/skills/` and a
  `skills-lock.json` whose 38 entries all say `"source": "mattpocock/skills"`. With
  `--agent claude-code` nothing went into `.agents/skills/`.
- Re-running the same command on that repository once committed left `git status` empty. That makes
  one command serve as install, update and "add the skills published since the last launch", and lets
  step 3 decide from git, as step 0b already does for Foreman's own skills.
- Appending a line to `.claude/skills/tdd/SKILL.md` and re-running the command removed the line without
  a word. Hence step 1: the updater does not protect local edits, so the launcher must.

A failed or timed-out install is one line of output and the launch continues. This is a human decision
about the launcher, not a Ratchet line: nothing is added to `ENGINE.md` or `POLICIES.md`, and no run
failed for want of these skills.

## Considered Options

- **Keep the user-level plugin and let the engine read the user layer** — rejected for the same reason
  ADR-047 rejected it: the user layer is what ADR-038 removed, along with the operator's personal
  plugins and hooks.
- **Ship a copy of the skills in Foreman's distributable** — rejected: the package is published on its
  own schedule (its HEAD moved between the plugin's 1.3.1 and 2026-11-13 by 27 skills), and a vendored
  copy is stale from the next release. It would also make the distributable-parity check
  (`.claude/distributable-parity.md`) carry another author's files.
- **Install a curated subset**, the 27 skills of the "Mattpocock Skills" group, or the 11 the plugin
  had — rejected by the human. This was the closest call: several of the "General" skills target
  TypeScript (`migrate-to-shoehorn`, `setup-ts-deep-modules`, `scaffold-exercises`) or prose
  (`writing-beats`, `writing-fragments`, `writing-shape`) and have no use in an Android repository.
- **Update with `npx skills update <names> -p -y`, as step 0b does** — not chosen: it updates only the
  skills already listed, so a skill the package adds later would never arrive. `add` with
  `--skill '*'` covers both, and the test above shows it is a no-op when nothing is new.
- **Install from `run.ps1` at each Iteration** — rejected, as in ADR-047: a network call inside a run,
  repeated every Iteration, for something a launch does once.
- **Only in some stacks, like `android-cli`** — rejected by the human: the skills are general
  engineering practice, not tied to a stack.

## Consequences

Every consumer repository gets the newest Matt Pocock skills at every `/foreman` launch, at about six
seconds when nothing is new, and the engine and its subagents can load them. The first launch in a
repository that tracks `.claude/skills/` commits 38 skill directories and `skills-lock.json` on the
current branch; on a run in progress that commit counts once against the iteration budget (ADR-024).
A repository that ignores `.claude/skills/` commits only the lock file, and a fresh clone of it has no
skills until its next launch, which reinstalls them.

The skill listing the engine reads grows by 38 descriptions. ADR-038 cut the engine's skills from 92 to
22 to keep that listing small; this decision takes it back to about 60, on purpose.

- **Open:** nobody has reviewed which of the 38 the engine should never invoke. Some act on the
  repository or the session rather than advise: `git-guardrails-claude-code` writes Claude Code hooks,
  `setup-pre-commit` installs Husky, `chief-of-staff` and `claude-handoff` start other agents. Each is
  invoked by its description, so an Iteration could reach one. Run evidence, not anticipation, should
  decide whether one is excluded (the Ratchet).
- **Open:** the package is not pinned. A release that breaks or renames a skill reaches the next launch
  with nothing to roll back to, the same trade ADR-047 accepted for Android CLI.
- **Open:** Claude Code ships a bundled `code-review` skill, and the package has a skill of the same
  name. Which one the engine loads has not been tested.
