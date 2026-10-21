# Foreman feeds a plan to one sequential Executor session, owns state and checkpoints itself, and a fresh Verifier judges the result

> **Status: Proposed, pilot-gated.** Nothing in `ENGINE.md`, `POLICIES.md` or `run.ps1` changes until the
> pilot below passes. ADR-041's subagent design stays the default and is the rollback.

On 2026-10-16, Kanso Run 9's Iteration 7 ran Phase 5 (T-005 and T-006) in 55 minutes for $14.52. Its six
contexts, the orchestrator and five subagents, made 261 calls and re-read 31.7M cached tokens; about 81% of
what was re-sent was reading ([ADR-041](./ADR-041-the-iteration-reads-no-source-code-and-a-wiring-worker-writes-shared-files.md)).
The orchestrator's own context lived the whole Iteration, made 97 calls and grew from 13K to 230K tokens, so a
5K-token read at call 5 was re-sent about ninety times and cost about 480K tokens. ADR-041 fixed the worst of
it by forbidding the orchestrator to read source: Iteration 10 (Phase 6, documentation) made 36 turns, peaked
at 96K context, and cost $2.23 a task.

That fix has a floor. The Iteration is still a long-lived model context whose job is coordination, and every
Worker is still a cold start that reads its files from nothing. The cost of coordination is paid in tokens,
by a model, for work that is mostly bookkeeping: which task is next, what was built, what failed.

## The decision

Foreman stops managing subagents and becomes the foreman: a deterministic runtime that holds state and hands
work, one piece at a time, to Claude Code sessions with a single role each. Four responsibilities:

1. **Planner** (one session, `capable` tier). Reads the PRD, the acceptance criteria, the policies, the
   relevant knowledge and the source it must, and writes `PLAN.md`: tasks in order with their dependencies,
   what each task must read and may change, the acceptance criteria it serves, how it is verified, and the
   assumptions that would force a replan. Locations are **symbols or anchoring snippets, never line numbers**:
   earlier tasks edit the same files, so a line number is stale by the second task. Then the session ends.
2. **Executor** (one session at a time, `fast` tier). Works the plan task by task, sequentially, and after each
   task writes a short manifest: task id, plan version, status (`IMPLEMENTED`, `PARTIAL`, `BLOCKED`,
   `NEEDS_REPLAN`), files and symbols changed, criteria touched, open problems, and which of its own evidence
   goes stale if what it touched changes. `IMPLEMENTED` is not `VERIFIED`: the Executor's report is a claim.
3. **Runtime** (`run.ps1`). Owns every deterministic step: build, test, the Git checkpoint and commit,
   `STATE.md`, usage accounting, retries, stop conditions, and the handoff. It filters build and test output to
   the failure lines with a pointer to the full log. The Executor has no authority over Git or over the
   official task state, and its manifest never overrides what the runtime measured.
4. **Verifier** (a fresh session at the end of each Phase, `capable` tier). Receives the PRD criteria, the DoD,
   the exact base and target commits, the diff, the manifests and the runtime's evidence, and rules `PASS`,
   `FAIL` or `UNKNOWN` per criterion. `UNKNOWN` is not success. It may ask for more evidence, within bounds.

[ADR-042](./ADR-042-opus-for-planning-and-verification-sonnet-for-execution.md) is kept as it stands: Opus
plans, replans and verifies; Sonnet executes.

### The runtime's state machine

Planner writes `PLAN.md`; the runtime picks the next task; the Executor implements it and writes the manifest;
the runtime checkpoints (build, test, commit, usage) and then either continues the session, hands off to a
new one, calls the Planner for the affected part of the plan, or stops. States: `READY`, `EXECUTING`,
`IMPLEMENTED`, `VERIFIED`, `BLOCKED`, `NEEDS_REPLAN`, `UNKNOWN`, `FAILED`, `COMPLETE`. Only the runtime moves
a task between them. `COMPLETE` requires every mandatory criterion `PASS` and the DoD met; `UNKNOWN` and
`BLOCKED` never become `COMPLETE` quietly.

`PLAN.md` is versioned, not a contract. On `NEEDS_REPLAN` or `BLOCKED` the runtime records what triggered it
and calls the Planner for the **remaining, affected** tasks only. Completed tasks keep their state unless
there is evidence the change reached them. Each replan records the trigger, the affected tasks and criteria,
what was kept or changed, and the plan version before and after.

### Context is the cost that moves, so the reset is measured, not guessed

One long Executor session removes the cold starts and adds a different bill: every call re-sends everything
the session has accumulated, so cost grows with the square of the session's length. The runtime therefore
reads `usage` from the stream (`%TEMP%\loop-run-<repo>.raw.jsonl`, which it already parses for quota) and
records, per turn: input, cache-read, cache-creation and output tokens, the context size that turn implies,
and the running total, tagged by run, phase, session, task, role and model. A field that is absent is recorded
as missing, never as zero, and duplicate or unfinished records are handled explicitly. Field names are
confirmed against the installed Claude Code's real output before the code relies on them.

When the Executor's context crosses a configured threshold, the runtime writes `handoff.md` **itself** from
saved state, not from the Executor's own summary (a model near its limit summarises worst): the plan version,
the task in progress and the next one, the tasks done, blocked or awaiting a replan, the last Git checkpoint,
the manifests and evidence ids, decisions already taken that must not be revisited, open assumptions, and the
build, test and usage state. A new Executor reads `PLAN.md`, `handoff.md` and the manifests it names, and
nothing of the conversation.

The starting value of the threshold is **a hypothesis, not a measurement**: ADR-041 saw an orchestrator at 96K
behave well and one at 230K behave badly, and neither number was measured for an Executor. The pilot sets it.

### Checkpoints

The runtime builds after every task by default, and runs the task's tests when time and the environment allow.
Build and test output was 0.4% of re-sent tokens in ADR-041's measurement, and a runtime-run build costs no
tokens at all, so tokens are not a reason to batch tasks. The reasons to move a checkpoint are measured build
time, risk and dependency. A batched checkpoint records which tasks it covers and why; the Phase-end build
before verification is never skipped.

### The Verifier's reach is bounded

A Verifier that may request any file will quietly re-read the repository, losing both the independence and the
saving. The pilot allows at most five additional files per request, about 20K estimated tokens per expansion,
and two expansions per Phase, after which the answer is `UNKNOWN`, a remediation or a replan. These numbers are
**pilot configuration, versioned, and earned by no failure yet**; they are a fence to be tuned from the
pilot's evidence log, not doctrine. Every expansion is logged with the criterion, why existing evidence was
insufficient, what was requested, the estimated and actual tokens, and the result. If the runtime cannot count
a file's tokens before sending it, it fences by file count and bytes and reconciles against the real usage
afterwards; it must not claim a token budget it only approximated by bytes.

## What this replaces, if accepted

The worker-specific machinery has no object left: `ENGINE.md` §6 (Worker Brief, Declared File Scope, the
disjoint-scope rule, the Wiring Worker), the Worker Standards in `POLICIES.md`, the subagent read guard
([ADR-040](./ADR-040-a-subagent-reads-only-what-its-role-was-given-and-knowledge-is-read-in-parts.md)), the
slicing of scopes at six (ADR-039), the shared-files rule (ADR-008) and ADR-041's "the Iteration reads no
source". They are replaced by a Planner prompt, an Executor prompt with Executor Standards, and a Verifier
prompt, each named in `ENGINE.md` and `POLICIES.md`. What stays: `POLICIES.md` as a document, the knowledge
strata, the DoD, the Ratchet, the capability baseline and the Autonomous Deny List. The two rules that must
not live on in both forms are named in the same change that removes them, so the repository never describes
two mechanisms as if both were in force.

## Considered Options

- **Keep ADR-041 and tighten it** (Workers read narrowly, a digest of interfaces, cheaper models for the
  Iteration). Rejected as the destination, kept as the control: it lowers the size of each read but leaves a
  model orchestrating, and ADR-041's own measurement says whole-file reads inside Workers were still 34% of
  re-sent tokens. This was the closest call, and it is why ADR-041 stays the rollback.
- **Reuse Workers with `SendMessage`, three or four related tasks each.** Rejected: a reused Worker carries the
  history of its earlier tasks into every later call. Saving per reuse is about
  `S x 1.0 - H x 0.1 x t` (S the shared file tokens, H the rest of the earlier task's context, t the calls per
  task), which is a gain of a few thousand tokens at best and a loss when tasks run long, and the Worker's
  cache can expire while it waits, turning the next call into a full cache write. It also needs `SendMessage`
  in a tool list that has none, and it conflicts with reverting a failed Worker's scope "so it never builds on
  its own debris". The illustrative numbers behind this were assumptions, not a run's data.
- **One session for the whole flow, planner to verifier.** Rejected: cost grows with the square of the
  session, the run outgrows the context window and needs a reset anyway, and the Verifier would mark its own
  work. The product exists because unverified claims pass review.
- **Forked subagents** (inherit the parent's context). Rejected: they inherit exactly the context ADR-041
  tried to keep small.
- **Let the Executor run its own build, test and Git.** Rejected, not on token cost (build output is cheap)
  but on authority: the official state would rest on the model's say-so, and a runtime-run command is
  repeatable and recorded.

## Consequences

- No parallelism inside a Phase. The human accepted this on 2026-10-20: the project prefers a smaller bill to
  a faster Phase.
- The Executor's context accumulates between resets, so it is not free; a low threshold is cheap but rereads
  more, a high one is the quadratic cost. The right point is a measurement the pilot owes.
- The Planner reads source at the `capable` tier. That cost is real and belongs in the comparison.
- **Pilot and acceptance.** Same PRD, same base commit, same DoD, same environment and tools, same stopping
  conditions, same model versions or the differences stated, and the two architectures run one after the
  other so they do not compete for quota. Use Kanso Run 9 as the control, after reading its artifacts to
  confirm the PRD, base commit, phase, task scope, usage and cost: no commit hash is copied from memory. The
  workload must be Kotlin with dependent tasks and a real build, and **long enough to cross the reset
  threshold at least once**, or the handoff is untested; Iteration 7's two tasks may not be. The comparison
  counts the Planner, replans, remediation rounds and Verifier expansions. The new design is accepted only if
  all hold: the state transitions behave, there is no false `PASS` and no loss of verification quality, total
  tokens are lower under equal conditions, remediation rounds do not rise, a handoff restores state without
  rereading the conversation, usage is complete from `raw.jsonl`, and every expansion is within bounds or
  logged as an exception. The margin that counts as "lower" is written down **before** the run.
- **Rollback.** Total tokens or remediation rounds rise, a false `PASS` appears, evidence becomes untraceable,
  or the runtime reports `COMPLETE` with an unverified mandatory criterion: the design is not accepted and
  ADR-041 continues. If the cause is a measurement or environment error, the run is marked invalid and
  repeated; an invalid measurement is not read as support. One pair of runs is a first signal, not proof.
- **Decided by the human, 2026-10-20:** the direction (Foreman plans and hands tasks one at a time to a
  sequential Executor session, no subagents to manage; policies, knowledge, DoD, Ratchet and the capability
  baseline kept). **What would overturn it:** a valid pilot in which the Executor design costs more tokens or
  more remediation rounds than ADR-041 under equal conditions.
- **Not solved:** the reset threshold has no measured value, and the Executor's quadratic cost is the open
  risk of the whole design.
- **Not solved:** `VERIFIED` is used for two different things, the runtime's build and test passing for a task
  and the independent Verifier's `PASS` for a criterion. They need two names before the state machine is
  coded.
- **Open:** the existing Reviewer (ADR-041 notes it reviews the combined diff) and this Verifier overlap; this
  ADR does not say which survives.
- **Open:** nothing yet checks that `PLAN.md`'s anchoring snippets still match the code when a task starts.
- **Open:** the Verifier limits (5 files, 20K tokens, 2 rounds) are guesses until an evidence log exists.
