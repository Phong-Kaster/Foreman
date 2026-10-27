# Three hard proposals, not implemented: verify only what changed, a prompt per Stage, the Runtime runs the checks

Written 2026-10-21, after the Kanso A/B benchmark and PR #20 (`loop(engine): cut the token burn that buys
no quality`). They came out of a comparison with another team's harness, whose verification is pure
code (0 tokens) and whose orchestration is bash. The easy and medium proposals of that comparison
shipped in PR #20; these three did not. `docs/architecture.md` §12 lists them in one line each; this
file holds the detail needed to pick them up later.

Suggested order: **#8, then #9 (measure first), then #10**.

| | #8 Verify only what changed | #9 Prompt per Stage | #10 Runtime runs the checks |
|---|---|---|---|
| Saves | repeated Verifier passes | every Orchestrator call | the Verifier pass |
| Size of saving | large (Run 9: 64 of 79 five-hour points) | moderate, on every call | moderate |
| Effect on quality | up: a code gate on `DONE` | none, if tested | up: deterministic results |
| Effort | half a day (code exists) | half a day to a day | 1-2 days, needs an ADR |

---

## #8. The Verifier re-proves only what changed

### The problem

Every Verifier pass re-proves every criterion from scratch: it re-reads code and docs and re-runs
everything. When it finds a gap it files a task; once that is fixed the next Verifier again proves
**everything**, including criteria the fix never touched.

Evidence: Kanso Run 9 (2026-10-19) ran four Verifier passes, each re-proving all 40 criteria and
re-reading 285-395 KB of source: **64 of the day's 79 five-hour points**. Build and tests cost under 2 KB
of context per pass; the cost was the re-reading. (`docs/field-trial-2026-10-15-kanso-run-9.md`.)

### The mechanism (already written, in the stash of `experiment/verifier-proves-once`)

1. **A ledger**, `.harness/run/verification.json` (template `templates/verification.template.json`).
   Per criterion: `status` (`PASS` / `FAIL` / `UNKNOWN` / `SIGNED`), `proved_at` (the HEAD SHA),
   `proof_hash`, `evidence`, `proof_kind`, and `deps`: the files the proof read, components, profile
   tags, test classes.
2. **`bin/foreman-verify-scope.ps1`** runs before the Verifier pass. It compares the files changed since
   each proof with the ledger and picks a mode:
   - **FULL**: re-prove everything. Build files or dependencies changed, the ledger is incomplete, or
     anything is uncertain.
   - **INCREMENTAL**: re-prove only criteria whose dependencies changed; the rest stay `PASS` at
     their recorded SHA.
   - **EXPANDED**: wider, when a changed file carries a risk tag (navigation, theme, DI, manifest).
   It writes `.harness/run/evidence/verify-scope.md` and `verify-scope.json`.
3. **A risk profile per stack**, `packs/android/verify-profile.json`: a change to `*.gradle.kts` forces
   FULL; `AndroidManifest.xml` re-opens every criterion tagged `manifest`; `.harness/**` has no impact.
4. **A code gate**: `foreman-verify-scope.ps1 -Final` exits 0 only when every criterion is `PASS` or
   `SIGNED` with evidence valid at HEAD, no False or Unusable finding is open, and nothing is `UNKNOWN`.
   The Runtime runs it against the commit before the Cleanup Commit and **refuses a `DONE`** that fails
   it.

Safety rules: an uncertainty is FULL; an unproved criterion is `UNKNOWN`, never `PASS`; the Verifier may
widen the scope it is given, never narrow it; the command set (build, all tests, lint, screenshots) still
runs on every pass, because it is cheap. Only the reading and the proof by eye are narrowed. The stash
also sorts findings into **False** / **Unusable** (gaps) and **Note** (goes to `ISSUES.md`, never fails
the run), so a re-check does not raise the bar the first pass set.

### Risks

- An incomplete `deps` list lets a change slip past a re-check. Mitigation: FULL by default, risk tags.
- The risk profile exists for Android only, and was checked against Kanso only.
- The stash predates PR #20: it touches `run.ps1`, `ENGINE.md` §11, `baseline.json` and the tests, so
  expect conflicts. The foreground hook it also carried has since shipped in PR #20; drop that part.

### How to pick it up and measure it

1. `git stash list`, find "experiment/verifier-proves-once WIP"; apply it on a new branch from `main`;
   resolve conflicts against PR #20; drop the duplicate foreground hook.
2. Pester: the stash carries about 260 lines of tests for the scope script and the `-Final` gate.
3. Measure on a run with at least two Verifier passes: tokens and five-hour points of the second pass
   against the first.

---

## #9. A prompt per Stage

### The problem

`ENGINE.md` (about 53 KB, roughly 13-15k tokens) goes into **every** Iteration whole, as an appended system
prompt, and is re-sent on every Orchestrator call. But §5 Bootstrap is needed only in Iteration 1, §11
Verifier only in the last one, and §14 only in Autonomous mode. An ordinary execution Iteration carries
several thousand tokens of doctrine it never uses, 25-35 times.

### The mechanism

1. Split `ENGINE.md` into a **core** every Stage needs and **Stage sections** (Bootstrap, Execution,
   Verifier, Autonomous).
2. The Runtime already knows the Stage before it launches: it uses it to choose the model (no
   `.harness/run/` = Bootstrap; DONE- or PARTIAL-candidate = Verifier). It concatenates core + that
   Stage's sections into the file it passes to `--append-system-prompt-file`.
3. Keep the prompt byte-identical within a Stage so the cached prefix still hits (the reason
   `--exclude-dynamic-system-prompt-sections` exists).

### Expected saving

About 10-15k tokens per Orchestrator call in execution Iterations. Most of it is cache reads, so the money
saved is moderate, but it is steady and adds up over every Iteration.

**Corrected 2026-10-27, measured:** §5, §11 and §14 are 20,364 of `ENGINE.md`'s 53,582 bytes, about 5,300
tokens, so the saving is about a third of the estimate: about 5,300 tokens per build call in Collaborative
mode and 4,000 in Autonomous mode, where §14 stays. That sits on the 5k bar below. It was built anyway, on
`feature/prompt-per-stage`, for the focus argument as much as the tokens
([ADR-046](../adr/ADR-046-each-stage-gets-only-the-engine-sections-it-runs.md)).

### Risks

- A rule living in §11 that execution also needs gets cut. Mitigation: a Pester test per Stage asserting
  it receives the sections it needs.
- Distributable parity: more files to keep identical between `.harness/loop/` and the skill copy; update
  the parity check.
- A small step away from the dumb Runtime (ADR-002): it now assembles the prompt. Still mechanical, no
  judgement.

### Measure before building

From a raw stream, find how much of the ~32k-token first-call context is the system prompt, and how much of
that is §5, §11 and §14. If those sections are under ~5k tokens together, this is not worth doing.

---

## #10. The Runtime runs the verification commands

### The problem

The Verifier is a model (Opus): it types build, test, lint and screenshot commands, reads their output and
judges. The other harness does this in code, at 0 tokens, with results no model can misread.

### The mechanism

1. Each repository has a machine-readable list of **verified verification commands**. `PROJECT.md` already
   records them at Bootstrap; move them to a form the Runtime can run.
2. **Before the Verifier pass**, the Runtime runs them and writes exit codes and output tails, with the SHA
   they ran on, to `.harness/run/evidence/verify-commands.json`.
3. The Verifier no longer re-runs them. It reads that file and spends its judgement only on criteria that
   need reading: are the docs true, does the UI look right, is there a logic defect the tests miss.
4. A `machine` criterion whose command failed is **FAIL by code**; the model cannot overturn it.

### Benefits

- Fewer Verifier tokens: no calls spent running commands and reading logs.
- "Tests red, Verifier says green" becomes impossible: the result is an exit code.
- Fits #8: #8 decides which criteria need re-proving; #10 supplies the deterministic evidence for the ones
  a command can prove. Do #8 first, and write #10's results into #8's ledger.

### Risks

- The largest design change of the three: the dumb Runtime would run the consumer's build. It must handle
  timeouts, a hung Gradle, and environment problems. It already has a watchdog and a 30-minute test-worker
  limit to build on.
- Criteria that need a device (emulator) stay with the Verifier, through `bin/foreman-device.ps1`.
- Needs an ADR: it changes the Verifier's role as ADR-005 and `ENGINE.md` §11 define it.

---

## Related open items (also in `docs/architecture.md` §12)

- Write-scope jail **before** the write (today `bin/foreman-check-scope.ps1` finds it after).
- A spend cap in USD.
- Selective review (skip test/docs-only Phases, Sonnet for small diffs) and Haiku for mechanical Workers.
- Fast "fix" Workers instead of revert + Capable retry: seen in Kanso A/B arm D, cheaper, but it bends
  `ENGINE.md` §6.7/§8. Decide: doctrine, or forbid.
- Run 9's other findings: `.harness/archive/` not writable, the Orchestrator editing source, criterion-34
  strictness, the notification shade counted as "in use".
