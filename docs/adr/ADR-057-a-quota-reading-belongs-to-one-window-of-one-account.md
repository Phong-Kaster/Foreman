# A quota reading belongs to one window of one account

The Photo-Edit-Toolbox roadmap (nine Autonomous runs, `D:\Astronex\Photo-Edit-Toolbox`, 2026-11-17 to
2026-11-26) stopped on the quota ceiling four times while the account it was drawing on had room. Each time
a person had to notice, kill the idle runtime by PID and relaunch it (findings 13, 14, 49 and 67 in
[the run findings](../proposals/2026-11-17-photo-edit-toolbox-run-findings.md)):

- **P1, 2026-11-18 11:24.** "five_hour at 99%", a wait of 1 h 36 min. The last `rate_limit_event` of the same
  session read `seven_day 0.85, five_hour 0`, and a `claude -p` probe confirmed five_hour at 0%.
- **P1, the same day.** After the owner's `/login`, readings alternated between two accounts (seven_day 84%
  against 93%, five_hour 100% resetting 19:00 against 58% resetting 16:40). A wait computed on one account's
  window kept the run idle while the other had room.
- **P3, 2026-11-19 19:21.** "five_hour 95%", taken from the previous account's last event, and a 39-minute
  wait; every later event read five_hour 7–13%.
- **PAD, 2026-11-25 12:56.** "five_hour at 99%" and a wait to 14:20; the last event read five_hour 0.20,
  seven_day 0.90, typed seven_day. The runtime was killed while idle at 13:54.

Reading `run.ps1` showed why. [ADR-027](./ADR-027-a-run-chooses-collaborative-or-autonomous-mode-at-launch.md)
made `Register-RateLimit` keep the **peak** of each window rather than its last value, because a window once
went from 40% to 100% inside one Iteration. That peak was kept for the whole run and cleared only after a
quota wait. A five-hour window that reset while the run went on, or the readings of an account the owner had
left with `/login`, stayed in `PeakUtilization` and tripped the next check between Iterations. The CLI's
five-hour warning was sticky the same way.

The raw stream of those runs (`%TEMP%\loop-run-Photo-Edit-Toolbox.raw.jsonl`, 1404 `rate_limit_event`s, read
on 2026-11-27) shows what a window looks like from outside. It has 29 distinct five-hour `resetsAt` values,
each a round time (on the hour, or at :20 or :30) that never moves inside its window. The seven-day
`resetsAt` values name at least four different accounts, used in turn. A window nobody has used in its period
is sometimes left out of `unifiedWindows` altogether.

## What was decided

**A peak belongs to the window it was measured in.** A window is named by its `resetsAt`. A reading with the
same `resetsAt` competes with the stored peak as before, so ADR-027's 40% → 100% case still trips. A reading
with a different `resetsAt` means the period reset or another account is signed in: it replaces the stored
one, and the log says so (`quota: the five_hour window changed (it reset, or another account is signed in):
was 99% until 14:20, now 20% until 16:00`). When one window shows a new period, a stored window the same event
leaves out is dropped. A window whose `resetsAt` has passed is ignored at the check, because its period is
over.

**The five-hour warning lapses with its window.** The warning records the `resetsAt` of the five-hour window it
came with, and counts only while that window is current.

**The signed-in account is part of a reading's identity.** `run.ps1` reads `oauthAccount.accountUuid` from
`~/.claude.json` (`-AccountFile` overrides the path) at the start of every Iteration. If it differs at the
check after the Iteration, that Iteration's readings were the old account's and are dropped. During a quota
wait the same value is read every 15 seconds, and a change ends the wait: the wait was for the old account's
window. The value is only compared, never written to the log, because it identifies a person's account. Windows
PowerShell's `ConvertFrom-Json` refuses a file whose keys differ only in case, and this file keys projects by
path, so a pattern match finds the field when parsing fails.
Reading it costs no tokens. A probe call to `claude` would cost tokens on every check.

**The log names the reading behind a stop.** The ceiling line now carries the period the peak belongs to, the
last reading and its time, and whether a warning rather than the arithmetic tripped it: `=== Quota ceiling:
five_hour at 95% (peak of the period ending 2026-11-25 14:20; last reading 40% at 12:50:04) ===`. A stale
reading is visible in the log line itself, instead of only in the raw stream.

## Considered Options

- **Use only the latest event, no peak** — rejected. ADR-027 earned the peak on a real run, where the reading
  available between Iterations had been taken before the Iteration spent 60 points. The latest event inside
  one window can be lower than the peak only when it was measured earlier in the Iteration's stream, which is
  exactly the case the peak exists for.
- **Expire a peak only when its `resetsAt` has passed** — rejected as the whole fix, kept as one part. It
  handles a five-hour window that reset while the run went on, but none of the four incidents: in each of them
  the stale peak's `resetsAt` was still in the future, because it belonged to another account.
- **Probe with `claude -p` before every long wait** — the closest call. It reads the truth directly, whatever
  the cause. Rejected for now because it costs a model call on every check and needs a prompt the CLI answers
  without side effects. It is the next step if a stale trip still happens with this change.
- **Watch `~/.claude/.credentials.json` for a `/login`** — rejected. A file holding the token can be rewritten
  without the account changing, a token refresh for one, and telling the two apart would mean reading the
  secret itself. `accountUuid` changes only when the account does, and it is not a secret.

## Consequences

- The risk this accepts is the opposite failure: dropping a reading that was still true, so the run keeps
  going toward 100%. That needs a `resetsAt` change that is neither a reset nor an account switch, which the
  1404 recorded events never showed. If it happens, the CLI's own `rejected` still stops the Iteration, and
  the runtime waits without counting a crash (ADR-012). The cost is one Iteration's lost work, plus the owner
  locked out until the reset, which is what the 90% ceiling is there to prevent.
- A `/login` mid-Iteration drops that Iteration's readings at the next check, even though the events came from
  the old account's process. The next Iteration runs on the new account and reads its window afresh. If the
  new account is also over the ceiling, that one Iteration is spent before the check trips again.
- The quota wait now polls every 15 seconds instead of sleeping in five-minute chunks. The heartbeat in the
  log stays at one line every five minutes.
- Tested with field-shaped events. `fake-claude.ps1` gains `RLE:`, which replays a chain of events with fixed
  `resetsAt` offsets, and `ACCOUNT:`, which stands in for a `/login`. Ten tests cover the PAD sequence, the
  peak inside one window, a warning lapsing and holding, a past window, a window left out after a switch, an
  account change during an Iteration and during a wait, and a settings file Windows PowerShell cannot parse.
  Run against the previous `run.ps1`, eight of the first nine fail.
- **Not solved:** none of the four incidents can be replayed on a real run without waiting for a window to
  reset or switching accounts by hand. The Proving Ground run (`loop/file-size-text`, 2026-11-27, Autonomous,
  3 iterations, DONE) showed only that the normal path still works: 15 `rate_limit_event`s registered, the
  check between Iterations read the account from the real `~/.claude.json` and let the run go on within
  4 seconds, and no `quota:` line appeared because no window reset and no account changed.
  Whether a stale trip is gone has to be read from the next long Photo-Edit-Toolbox run's log.
- **Not solved:** that `/login` rewrites `oauthAccount.accountUuid` in `~/.claude.json` is inferred from the
  file's structure, not observed. The next account switch during a run is the check: the log should say
  `the signed-in account changed`.
- **Seen live on later toolbox runs:** P9 handled two `/login` switches during a wait and one during an Iteration
  (item 105 of the findings file); ODM waited once on a current five-hour reading (93%, until the reset at 13:10)
  and resumed by itself (item 113). No relaunch for quota since this change.
- **Not solved:** the PAD case would now stop on the seven-day window if that reading was at or above 90%
  (the event read 0.90 when rounded). That stop would be correct for the ceiling as set. It also shows that the
  seven-day window, which resets in days, is the next limit a long roadmap meets.
