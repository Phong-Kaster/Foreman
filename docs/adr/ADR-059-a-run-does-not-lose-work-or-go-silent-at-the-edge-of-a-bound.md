# A run does not lose work or go silent at the edge of a bound: the engine persists before its deadline, a vanished executable is waited for, and the runner logs its own exit

The Photo-Edit-Toolbox v0.4.0 runs (P5, P6, P7 and P9, `D:\Astronex\Photo-Edit-Toolbox`, 2026-11-30 to
2026-12-03) lost time three ways at the edges of the Runtime's bounds. The owner ranked them first in the to-fix
list ([`2026-12-02-foreman-fixes-by-severity.md`](../proposals/2026-12-02-foreman-fixes-by-severity.md), items 2, 3
and 13; evidence in [the run findings](../proposals/2026-11-17-photo-edit-toolbox-run-findings.md), items 87, 95,
97 and 106):

- **The 90-minute hard cap cut Iterations whose tests had already gone green.** Nine cuts in four phases (P5 ×2,
  P7 ×2, P6 ×4, P9 ×1). One full `:core` + `:sample` run takes about 19 minutes (28 by P9's end); an Iteration with a
  review fix runs it twice, and the Fresh-Context Review comes after it, so a phase needs about 95 minutes. The cut
  landed on uncommitted work, the next Iteration salvaged it and re-ran the suite to verify it. P6 alone lost
  about six hours.
- **A Claude Code self-update stopped a run.** At 2026-12-02 05:12:44 P7's launch failed with `This command cannot
  be run due to the error: The system cannot find the file specified.`; the npm shim carried the timestamp 05:12,
  the CLI was replacing itself at that second, and a launch a minute later worked. `run.ps1` treated it as a launch
  that only a person can repair (exit 4), so the Autonomous run stood still until someone looked.
- **A runner died and its log could not say so.** P9's runner (PID 12968, started through WMI) logged `waiting for
  quota reset` at 10:33 on 2026-12-03 and was gone at 11:03. The log had no exit line and no crash line; it read
  exactly like a run still waiting. The `finally` block that renders `FOREMAN.html` on every exit path had not run
  either, so the process was ended from outside.

## What was decided

### The engine knows the deadline and persists green work before it

`run.ps1` puts the deadline in each Iteration's prompt: `This Iteration started at HH:mm and the Runtime ends it at
HH:mm (local time, N minutes).` The prompt, not the spec, because the spec's cached prefix must stay byte-identical
across Iterations (ADR-046). `ENGINE.md` §6.8 then says: before any step that would outlast the deadline (the review,
a fix round, another full-suite run) check the clock; with fewer than 30 minutes left, persist the tree that is
already green, set Next Phase to that step, and report `CONTINUE`. §6.4 makes such a deferred review the next
Iteration's Phase. Each Iteration still ends at exactly one checkpoint, so the iteration budget, counted from commits
(`Get-PriorIterationCount`), is unchanged.

### A missing executable is waited for, within a named budget

A launch error that says the file cannot be found is retried `-LaunchRetries` times (default 3), waiting
`-LaunchRetrySeconds` × the try (default 60, so 1, 2 and 3 minutes). Each wait is logged as `=== Launch failed,
executable missing: waiting N s for it to come back, try k of n ===`, naming what it waits for (CLAUDE.md: every
path that waits must name what it is waiting for). A wait spends no Iteration, like a quota wait. Any other launch
error (an argument list too long, for one) still fails at once: no wait clears it. When the budget runs out, the
run ends `FAILED (launch)` as before, saying it waited.

### The runner writes when it starts and when it exits

`=== Runner started: PID n ===` follows the log's opening, and the `finally` block writes `=== Runner exit:
<outcome> (PID n) === <time> | <reason>` as the log's last line on every exit path the process lives through.
A log whose last runner line is a start, with that PID gone, was ended from outside; the person reading it no
longer has to guess.

## Considered Options

- **Let the Runtime extend the hard cap while a test run is in flight** — rejected: the Runtime would have to read
  the engine's tool calls to know a suite is running, which it does nowhere else (it relays events, it does not
  interpret them), and an extension that ends right after the suite still cuts the Iteration before its commit.
  This was the closest call; it remains the fallback if the engine ignores the deadline.
- **Always review in the next Iteration** — rejected: every phase would pay an extra Iteration (orientation and
  a fresh context, a few minutes each), while most phases fit in 90 minutes. The deadline rule defers only when it
  must.
- **Two commits per Iteration (one when green, one after the review)** — rejected: the iteration budget counts
  commits; two per Iteration would halve it silently.
- **Raise `MaxIterationMinutes`** — rejected: the cap exists for an engine that emits events forever without
  converging; a larger one only delays the cut, and suites keep growing (2210 tests in P6, 2796 after v0.4.0).
- **Retry every launch error** — rejected: an argument list too long or a CLI that is not installed fails the
  same way on every try, and three retries would only delay the person's repair.
- **A heartbeat file the supervisor polls** — rejected for now: the quota wait already logs every five minutes,
  and the exit line is enough to tell a wait from a death.

## Consequences

- **Proven on the Proving Ground, 2026-12-03** (worktree on `test/iteration-deadline-059` from `main` `7f5ec63`, never
  merged; PRD: a `ReadingTime` helper with JVM tests, Autonomous, real CLI 2.1.335). The bootstrap started with
  `-ClaudeCommand` pointing at a `claude.exe` that did not exist yet: two waits were logged (`waiting 30 s ... try 1
  of 3`, then 60 s), the executable was copied in at 19:53:05 and the third try at 19:53:56 ran the engine, with no
  Iteration spent. The build ran with `-MaxIterationMinutes 25`: Iteration 2 built and tested T-001 green, set Next
  Phase to `review of Phase 1 ... (deferred by ADR-059: under 30 min left)` and committed `0da9860` in 3 min 30 s;
  Iteration 3 was labelled `review of Phase 1` and committed the review in 4 min 30 s (`9ae16b9`); no `Timeout
  (hard)` line in the whole run. Every runner's log opened with `=== Runner started: PID n ===` and closed with
  `=== Runner exit: FAILED / ESCALATE / DONE_PARTIAL (PID n) ===` and its reason. The run ended `DONE_PARTIAL` on
  three screenshot references that fail on `main` as well. Not shown there: a cut avoided on a real 90-minute
  Iteration, which only the next long consumer run can show.
- An Iteration that runs out of time after green tests commits them; the review happens next Iteration on the
  committed diff. A review finding then fixes committed code rather than uncommitted code, which the Loop Branch
  already allows.
- The deadline is local wall-clock time. An engine that reads the clock in another time zone (a Bash `date` with a
  different `TZ`) would misjudge it.
- **Not solved:** the rule is doctrine, not enforcement. An engine that does not check the clock is still cut at 90
  minutes, as before; the measure is the count of `Timeout (hard)` lines per phase in the next runs.
- **Not solved:** a runner killed from outside still cannot say who killed it. P9's cause on 2026-12-03 is unknown.
- **Open:** a Claude Code update that takes longer than the six minutes of waits still ends the run `FAILED
  (launch)`.
