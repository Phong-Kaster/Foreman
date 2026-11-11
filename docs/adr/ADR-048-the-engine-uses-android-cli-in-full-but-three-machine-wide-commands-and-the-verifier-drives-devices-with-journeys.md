# The engine uses Android CLI in full but for three machine-wide commands, and the Verifier drives devices with Journeys it writes at the gate

ADR-047 installed the `android-cli` skill into every Android consumer repository so that the engine would
know the tool, and in the same breath recorded that the engine was not allowed to run it:
`baseline.json` granted no `android` command, and `run.ps1` denied `adb` in thirteen forms (ADR-033).
The skill tells an agent to read a screen with `android layout`, photograph it with
`android screen capture`, and act on it with `adb shell input tap <x> <y>`. Every one of those would
have been refused.

The device route Foreman did have had already broken on real runs. ADR-036 lists six ways
`foreman-device.ps1` failed to stand a device up (a Xiaomi refusing injected taps, a vivo asking to
confirm every install, a locked screen, adb dropping to `offline`, a phone in use, an emulator shared
with another project's harness), and its `uiautomator dump` cannot read a screen that never goes idle,
such as one with an endless `basicMarquee`. Android CLI ships the alternatives an agent is meant to
use, and Google's own testing format for agents, **Journeys**: an XML list of plain-English actions
that the agent performs on the device and judges from what it sees, then reports per action with
screenshots. There is no `android journey run`; the runner is the agent following the skill.

**Decided by the human, 2026-11-06,** in four rulings:

1. Whatever Android CLI lets an agent do, Foreman lets the engine do — "every command Android CLI
   allows can be used in Foreman" — **except three groups**, chosen when shown that they reach past
   the repository: `android emulator stop|remove`, `android sdk remove|update` and `android update`.
2. Raw adb is opened as far as the skill uses it: `adb devices` and `adb shell input`. Asked to choose
   between that, that plus install and launch, and all of adb, the human first chose the middle
   option, then settled the question with ruling 1, under which install and launch are
   `android install` and `android run`.
3. Journeys drive the `machine-then-human` criteria at the Verifier gate, and are kept in the consumer
   repository (`journeys/<criterion-id>.xml`) as its regression suite.
4. Journeys are written **by the Verifier, at the gate**, not at Bootstrap. The human first chose
   automatic drafting at Bootstrap, then, shown that a Journey written before any screen exists will
   name controls the finished app does not have, moved it to the gate, where the UI is real.

This is a human decision, not a Ratchet line earned by a failed run: no run has yet failed for want of
a Journey. The ENGINE.md text it adds is the instruction the decision needs and no more.

## The mechanism

**A hook, because a glob cannot say it.** Claude Code's deny rules win over its allow rules, and in
Autonomous mode every tool is allowed but the Deny List. `Bash(adb *)` as a deny would stop
`adb shell input` too; dropping it and denying the dangerous forms one by one would always miss one —
adb's `shell` takes anything. So `bin/foreman-android-guard.ps1`, a PreToolUse hook on Bash, splits each
command into its segments (outside quotes and `$( )`), follows `bash -c`, `sh -c`, `cmd /c` and
`powershell -Command` one level down, and:

- lets plain `adb` through only as `adb [-s <serial>] devices [-l]`, as
  `adb [-s <serial>] shell input [<source>] <tap|swipe|text|keyevent|…> <args>`, or as the skill's own
  `adb shell input $(android screen resolve --screenshot <png> --string "<tap #N>")`;
- refuses `$(adb …)` and backquoted adb outright;
- refuses an `android` call, wherever it appears at a segment's start or inside `$( )`, whose command
  is `update`, `emulator stop|remove` or `sdk remove|update`, after skipping global options such as
  `--sdk=…`, `--sdk <path>` and `-v`, and whatever path the binary is called by.

**What the device's own shell runs matters as much as this one.** `adb shell input text "a;reboot"`
reaches the device as `input text a;reboot`, and the device's `sh` runs `reboot`. An argument may
therefore hold `;`, `&`, `|`, `<`, `>`, `(`, `)` or a backquote only inside quotes **and**
backslash-escaped — the skill's `"AT\&T"` — which is the one form that arrives on the device still
escaped. An unquoted backslash is refused, because the host shell removes it.

`run.ps1` drops `Bash(adb *)` and `Bash(adb)` from its immutable deny rules and keeps the other eleven
(adb by `.exe`, by full path, under `platform-tools`, inside `bash -c`, `sh -c`, `cmd`, `powershell`,
`pwsh` and `xargs`), adds five immutable denies for the plain spellings of the three groups, and wires
the hook. `baseline.json` grants `Bash(android *)`, `Bash(adb devices*)`, `Bash(adb -s * devices*)`,
`Bash(adb shell input *)` and `Bash(adb -s * shell input *)`. The device wrapper keeps install, clear,
grant and revoke for the debug build.

**Journeys at the gate.** `ENGINE.md` §11 gains a `## Journeys` section. In an Android repository the
Verifier drives each `machine-then-human` criterion that needs the running app as a Journey written from
the UI it can now see, starting from the state the criterion's `Proof:` names, with at least one
*check* or *verify* action per clause of the criterion's sentence. It is committed on the Loop Branch.
A later gate reuses it, changes it only where the UI changed and says why, and never drops a *check* or
*verify* action. The report goes to `.harness/run/journeys/<criterion-id>.md` and is linked from the
Human Verification Request; a passed Journey is reported as *did not fail when driven from X*, and the
person still signs. The Verifier prefers an emulator it starts itself and addresses it by serial.

`§12` keeps one line from the wrapper's design as an instruction, now that the wrapper no longer
enforces it for screen reads: read a screen only while the app under test holds it. It was earned on
Kanso's Run 4 (2026-10-09), when a dump of the notification shade carried the owner's email senders
and a bank notice.

## Considered Options

- **Keep adb denied and add Android CLI operations to `foreman-device.ps1`** — the option this
  repository's own reasoning favoured, and the closest call. It would have kept every ADR-033 property
  (named package, no raw coordinates, no foreign screen) while still using `android layout` underneath.
  Rejected by the human, who wanted the skill's instructions — `adb shell input`, `android layout` —
  to run as written.
- **All of adb** — rejected by the human when shown that it includes `adb kill-server`, the command
  that on 2026-09-30 dropped every adb connection on the machine while another project's harness was
  driving the same emulator.
- **Every `android` command with no exception** — rejected by the human when shown that
  `android emulator stop` can end another project's emulator, `android sdk remove|update` changes the
  SDK every project builds with, and `android update` swaps the binary mid-run (ADR-037's rule that the
  engine touches nothing other projects share).
- **A deny list of dangerous adb forms instead of a hook** — rejected: in Autonomous mode anything the
  list misses is allowed, and `adb shell` takes arbitrary text.
- **`ANDROID_SERIAL` exported by the runtime, so the skill's serial-less commands hit one device** —
  rejected for now: since ADR-033 no serial is named in advance, and whether Android CLI honours the
  variable was not tested (two devices in use by other projects were attached at the time).
- **Journeys drafted at Bootstrap and shown at the DoD gate** — rejected by the human: before any screen
  exists a Journey can only guess at controls, and a locked wrong Journey would stall the run.

## The first run under it, 2026-11-11

Foreman-Proving-Ground, `loop/about-screen` (Autonomous, an About screen PRD, emulator only), used the
mechanism end to end: `android emulator start`, `android layout --device=emulator-5554 --flat`,
`android screen capture`, `adb -s emulator-5554 shell input tap …`, and `journeys/4.xml` written at
the gate, 11 of 11 actions passing, signed by the human. It also found two faults, both fixed here.

**The guard refused text bash never runs.** The Verifier wrote its Journey report with
`cat > .harness/run/journeys/4.md <<'EOF'`, and the body's markdown put
`` `adb -s emulator-5554 shell input tap 1003 1365` `` between backquotes. The substitution check read
the whole command line, so it saw `` `adb `` and refused: "adb inside a substitution is not run". The
engine worked around it, but a report is exactly what a Verifier writes. The guard now takes heredoc
bodies out before splitting segments, and reads for substitutions only what bash expands: a quoted
heredoc's body (`<<'EOF'`, `<<"EOF"`, `<<\EOF`) and a single-quoted string are skipped, while an
unquoted heredoc's body and a double-quoted string are still read. A heredoc operator counts only
outside quotes, comments and parentheses, because a missed one leaves its body read as commands, which
only refuses more, while a false one would hide the commands after it. Skipping single-quoted text would
have let `eval '$(adb kill-server)'` through, which the old whole-line scan caught, so the guard now
reads `eval`'s arguments as a command line too; that also closes `eval "adb reboot"`, which passed
before. The field command is a fixture verbatim (`tests/fixtures/android-guard-journey-report-2026-11-11.sh`).

**The Verifier booted another project's AVD.** `android emulator list` showed `bug101_play`,
`influx_api28` and `photoedit_test`, all other projects', and the Verifier started HCM136's
`influx_api28`, which "prefer an emulator you start for this run" allowed: it did start it. That
emulator was left running after `DONE`, because the engine may not stop one. `ENGINE.md` now says to
start only an AVD this repository made, recorded in `.harness/knowledge/reference/`, and to make one with
`android emulator create` when none is recorded. Recording is needed because `android emulator create`
(1.1.16717390) takes only a profile, not a name, so the name cannot be derived from the repository.

## Consequences

A Verifier in an Android repository can drive the app the way Google's agent tooling expects, read
the screen as JSON even when it never goes idle, and hand the person a per-step report with
screenshots. The repository keeps a growing set of Journeys any agent can re-run.

The cost is most of what ADR-033 bought. The engine can again tap any coordinate, so an `input tap` can
land on the navigation bar, the notification shade or another app; `android layout` and
`android screen capture` read whatever holds the screen, so the rule against reading another app or the
shade is an instruction, not a mechanism; and `android install` and `android run` can deploy any APK, not
only the debug build. On a person's own phone this is a real exposure. On an emulator Foreman started
itself, almost none of it matters, which is why the Verifier is told to start one from an AVD its own
repository made.

A Journey's verdict is the Verifier's judgement of what it saw, not a command's exit code. That is why
Journeys drive only `machine-then-human` criteria, which a person signs, and never a `machine` one.

- **The screen-reading rule is enforced only by instruction, by the human's choice.** The guard sees
  command text, not what is on the screen. Offered a mechanism — the guard refusing `android layout`,
  `screen capture` and `input` unless `--device` names an emulator — **the human decided on
  2026-11-06 to leave it as it is.** **What would change this:** a run whose logs or Journey report
  hold another app's content, the notification shade, or anything personal from a real device; that is
  the failure the emulator-only rule would have prevented, and it earns the rule.
- **Open:** `android install` and `android run` are not held to the debug build.
- **Measured against the real matcher** (Claude Code 2.1.318, 2026-11-06, `claude -p --settings` in a
  scratch repository with a fake `adb` and `android` first on `PATH`, so no device was touched):
  `adb shell input tap 1 2` ran; `adb shell input $(android screen resolve …)` was **refused** despite
  `Bash(adb shell input *)`, as was `adb version`, which no rule grants; `android screen resolve …` on
  its own ran. `ENGINE.md` §12 therefore tells the engine to resolve first and tap second. Selecting a
  device needs the `adb -s *` rules: without them `adb -s <serial> shell input …` was refused, and so
  was `ANDROID_SERIAL=<serial> adb shell input …` under `Bash(adb shell input *)`.
- **Open:** Claude Code warns, on every invocation, that `Bash(adb -s * shell input *)` and
  `Bash(adb -s * devices*)` put a wildcard before the subcommand and so approve options inserted there
  (`adb -s x shell pm clear y shell input z` matches). The guard closes that gap — it refuses every
  such command — but the warning lands in each Iteration's output, and whether `run.ps1`'s stream
  parser stays quiet about it has not been checked on a real run.
- **Open:** a Journey written at the gate is written by the context that also judges it. The Verifier
  is independent of the code (§11: it wrote none of it), not of its own script; the human's signature,
  with the report in hand, is the check on a Journey looser than its criterion.
- **Not solved:** the guard parses shell with a hand-written splitter. It is a guardrail against
  accidents, not a boundary against an engine set on getting past it (`docs/architecture.md`,
  Documented limitation).
- **Closed the same day:** the guard read only a segment's first word, so `timeout 5 adb reboot`,
  `env adb reboot`, `nohup adb reboot` and `xargs adb reboot` all exited 0 from it (measured
  2026-11-11). It now takes off `env`, `timeout`, `nice`, `stdbuf`, `xargs`, `exec`, `nohup`, `setsid`,
  `time`, `command`, `winpty` and `watch`, with their options, until the program they run is first;
  `env -S` and `watch` hand over a whole command line, which is read as one. `command -v adb` runs
  nothing and passes. **Still open:** a wrapper not on that list (`sudo`, `flock`, `strace`, a script
  of the engine's own) hides the program after it, which is the splitter's limitation below.
- **Open:** an emulator the engine started stays running after the run, because `android emulator stop`
  is refused. With its own AVD that costs memory, not another project's device; the person stops it.
