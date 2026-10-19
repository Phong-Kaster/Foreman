# Explicit Model-Routing Policy — Opus for Planning and Verification, Sonnet for Execution

> **Context**: Foreman previously assigned `$iterTier` in `run.ps1` based solely on `Test-DoneCandidate`. As a result, top-level Bootstrap / Initial Planning ran at the `fast` tier (Sonnet) while subagents ran at `capable` (Opus), and replanning iterations after failures ran on `fast`.

## Decision

Redesign Foreman's top-level and subagent model-routing policy to explicitly assign **Opus** (`capable` tier) to high-value reasoning, initial planning, replanning, difficult diagnosis, and independent verification, while **Sonnet** (`fast` tier) handles routine task execution and implementation.

1. **Routing Policy Matrix**:
   - **Initial Planning / Bootstrap** (`.harness/run/` missing or `Stage: bootstrap`): Top-level iteration runs at `capable` (Opus) for PRD analysis, task decomposition, risk assessment, and verification planning.
   - **Replanning / Escalations** (`Stage: replan` / `escalated` / `needs_replan`): Top-level iteration runs at `capable` (Opus) to diagnose ambiguous failures or contract changes and restructure the plan.
   - **Routine Execution** (`Stage: executing`): Top-level iteration runs at `fast` (Sonnet) to orchestrate bounded execution.
   - **Routine Implementation**: Workers execute bounded tasks at `fast` (Sonnet). If a Worker encounters an invalid plan, broken contract, or unresolvable failure, it reports `NEEDS_REPLAN` or `BLOCKED` in its manifest, escalating the next iteration to `capable` (Opus) for replanning.
   - **Final Verification**: Independent Verifier runs at `capable` (Opus), evaluating each criterion against fresh evidence and assigning `PASS`, `FAIL`, or `UNKNOWN`.

2. **Runtime Enforcement (`run.ps1`)**:
   - Added `Test-PlanningOrReplanning` in `run.ps1` to detect Bootstrap/Initial Planning (`.harness/run/` missing or `Stage: bootstrap`) and Replanning (`Stage: replan` / `escalated` / `needs_replan`), setting `$iterTier = "capable"` before launching Claude Code.

3. **Context & Evidence Artifact Optimization**:
   - Workers report concise execution summaries (exit codes, test status, criteria touched) while complete diagnostic logs are preserved as accessible artifacts under `.harness/run/evidence/`.

## Considered Options

- **Keep top-level Bootstrap at Fast (Sonnet)** — rejected: Initial planning dictates the entire task decomposition, risk assessment, and verification criteria. Running planning below Capable resulted in misclassified tasks or poor decompositions that required subsequent replanning cycles.
- **Downgrade Verifier to Fast (Sonnet) to save tokens** — rejected outright: The Verifier is the sole independent gate before completion. Downgrading the verifier introduces confirmation bias and risks shipping undetected defects.
- **Allow Workers to self-promote to Opus** — rejected: Worker task tiers must be assigned at arm's length at planning time (ADR-013). Unresolvable worker failures trigger `NEEDS_REPLAN` / `BLOCKED`, escalating the orchestrator to Opus for root-cause diagnosis.

## Consequences

- **Observed Benefits**: Eliminates wasted token cycles from Sonnet mis-planning initial PRDs; ensures complex replanning and final verification run at top reasoning capability while routine execution stays on fast, cost-efficient Sonnet.
- **Enforcement & Parity**: Implemented across `.harness/loop/` and `skills/engineering/foreman/` with 100% parity.
- **Automated Verification**: Covered by 9 dedicated unit tests in `tests/run.Tests.ps1`.
