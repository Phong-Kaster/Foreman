# Dreaming: the full plan, before anything is built

Written 2026-11-11, **rewritten 2026-11-13** after the human's design rulings, recorded in
[ADR-050](../adr/ADR-050-dreaming-lives-in-foreman-knowledge-and-curates-knowledge-out-of-band.md).
**Status: plan only** — nothing is built until the human says so. The *what* and *why* are in
[the dreaming proposal](./2026-11-11-principal-curriculum-loop.md); this file is the *how* and *in what
order*. Where the proposal and ADR-050 differ, ADR-050 wins.

The guiding criterion, the human's: **the simplest design that works — not enterprise scale, easy to
change.** Scope is Knowledge: what is stored, how a Dreaming Pass curates it, how working agents recall
it, how it is measured. Run mechanics appear only where Knowledge passes through them.

---

## 1. Where we start: measured on 2026-11-11 and 2026-11-13

### Kanso's Knowledge today

| Fact | Measured | What it means for the plan |
|---|---|---|
| `.harness/knowledge/PROJECT.md` | 34 KB, almost all Constraints, copied whole into every Worker Brief | Recall is "everything, every time" |
| `reference/` | 27 files; many named by run (`run7-facts.md` … `run14-facts.md`) | A run-named topic cannot be matched to a task |
| `reference/constraints-verbatim.md` | 29 KB, past the 12 KB topic cap | The file 32 agents could not read in the pilot |
| Duplicates | e.g. two Constraints about `LoadingIndicator` hanging a test | Merging has real work on day one |
| Episodes, Solutions, confidence | none | Start from zero |

### Who uses Foreman (2026-11-13)

Only **Kanso** and **Foreman-Proving-Ground** have `.harness/knowledge/`. Kanso's transcripts are spread
over seven folders under `~/.claude/projects/` (`D--Valve-Personal-Kanso`, `…-Kanso-ab-p9-a`,
`…-Kanso-bench-F1`, …), one per worktree. Most transcripts on the machine belong to company
repositories that do not use Foreman; Dreaming never reads them.

### The transcripts

| Kanso | Count | Median | Largest | Total |
|---|---:|---:|---:|---:|
| Sessions `<folder>/*.jsonl` | 138 | 962 KB | 90 MB | 335 MB |
| Subagent transcripts `<session>/subagents/agent-*.jsonl` | 273 | 414 KB | 2 MB | 135 MB |

Each line is one record (`user`, `assistant`, `attachment`, …); content is blocks of `text`, `thinking`,
`tool_use`, `tool_result` (with `is_error`). Each subagent transcript has a sibling
`agent-*.meta.json` naming its role and task. **No model reads a raw transcript**: a script digests
each session first.

---

## 2. The shape of the system

```text
Foreman (Phong-Kaster/Foreman)            Foreman-Knowledge (Phong-Kaster/Foreman-Knowledge, private)
  the loop, runtime, guards                 skills/dream/        /dream, /dream org, digester, scripts
  packs/ — tooling: scripts,                schema/              the Knowledge Entry schema (owner)
    capability snippets (unchanged)         entries/<area>/      Organisation Knowledge, one file each
  reads entries in Foreman-Knowledge's        areas: code-style, ui, android, kotlin, …
    schema; pins the store per run          DREAMING.md          the Steering File, human-owned
                                            dreaming/<date>.md   report of each organisation pass

consumer repository (Kanso, …)
  .harness/knowledge/
    PROJECT.md        GENERATED: Constraints block + one-line index of every entry
    DOMAIN.md         human-only, unchanged
    lessons/<id>.md   episodes/<id>.md   solutions/<id>.md
    reference/        topics, as today
    dreaming.json     watermark of the last pass
  .harness/org/       Foreman-Knowledge entries at the pinned commit (gitignored, write-denied)
```

**What goes where:** what *runs* or *grants a permission* → Foreman. An *instruction to an agent* not
tied to one repository's code — the human's rules and stack lessons alike → Foreman-Knowledge. An
instruction true only in one repository → its `.harness/knowledge/`.

---

## 3. Components

| | Component | Lives in | Phase |
|---|---|---|---|
| A | Knowledge Entry schema + layout | Foreman-Knowledge `schema/` | P1 |
| B | Foreman-Knowledge seeded, `DREAMING.md` | Foreman-Knowledge | P2 |
| C | Digester (Python, no model, no network) | Foreman-Knowledge `skills/dream/` | P3 |
| D | `/dream`: orchestrator (Opus) + session subagents (Sonnet) | Foreman-Knowledge `skills/dream/` | P4, P6 |
| E | `/dream org` | Foreman-Knowledge `skills/dream/` | P6 |
| F | Recall: matcher script, generated `PROJECT.md`, Brief, `.harness/org/` | Foreman | P5 |
| G | Confidence and forgetting | computed in the pass | P4 |
| H | The one metric | digester output | P3, P7 |

### A. The Knowledge Entry

One entry, one markdown file, frontmatter then a short body (over ~2 KB → split).

```yaml
---
id: kanso-tool-enum-when-exhaustive     # stable, kebab-case, never reused
kind: lesson                            # episode | lesson | solution
tier: repository                        # repository | organisation
constraint: true                        # lesson only: injected verbatim into every Brief (ADR-016)
status: accepted                        # proposed | accepted | retired
summary: Adding an editing-tool enum value breaks every `when` over it
when:                                   # mandatory, at least one
  errors: ["'when' expression must be exhaustive"]
  paths: ["app/src/main/java/**/ui/tool/**"]
  tasks: ["add an editing tool"]
author: dreaming                        # dreaming | engine | human
sources:                                # the transcripts behind it
  - {session: b27e90c4-466f-…, agent: a349459f1a9c64567, uuid: 7c1e…}
commits: ["3f2a91c"]                    # solution: the merged commit(s) it was learned from
evidence: {errors: 22, agents: 13, sessions: 3, repos: 1, first: 2026-10-26, last: 2026-11-06}
confidence: {used: 9, helped: 8, last_confirmed: 2026-11-06}
cites: ["app/src/main/java/com/phongkaster/kanso/navigation/Tool.kt:12"]   # checked for staleness
---
Lesson: "Never X, because Y; instead Z." Episode: task, tried, failed, fixed.
Solution: ordered steps with the files they touch.
```

No version or hash fields: git holds every version (ADR-050).

### B. Foreman-Knowledge's seed (P2)

Copied from the operator's user-level `CLAUDE.md`, which stays as it is, one entry each, reviewed with
the human:

1. Kotlin/Compose code style — no trailing lambda; no parameter that only serves a preview or a test.
2. The screen package layout.
3. A new UI for an existing app matches the running app; a banner ad sits at the very bottom.

### C. The digester

Python, read-only. Input: a repository's transcript folders (worktrees included) and the watermark.
Output: one JSON file per session, ≤ 30 KB, plus an index line per session. Shaped for scripts and
models; no person reads it.

| Field | From |
|---|---|
| repo, session id, date, role, task, model | `meta.json`, first records |
| outcome | the Execution Status, a Worker manifest, the Reviewer's verdict |
| tool errors, clustered (key, count, one sample with its `uuid`) | `tool_result` with `is_error` |
| guard refusals, retries, failed attempts | refusal texts, repeated calls, `STATE.md` changes |
| files read and written | `Read`/`Edit`/`Write` inputs |
| Knowledge read | reads under `.harness/knowledge/**` and `.harness/org/**` — for confidence |
| human turns | `user` records typed by a person — corrections are the strongest signal |
| commits | SHAs a session created — to check whether they reached the default branch |

### D. `/dream` — one repository pass

```text
0  guard     refuse if: working tree dirty, a Foreman run active, default branch behind its remote
1  select    sessions newer than dreaming.json's watermark; first pass: last 7 days; at most 20
2  digest    C, for each selected session
3  analyse   one Sonnet subagent per digest (small ones batched); reads DREAMING.md first;
             returns a finding list, writes nothing
4  judge     Opus orchestrator: merge duplicate findings, drop weak ones, decide add / edit / merge /
             retire; a Solution only from commits on the default branch, not reverted
5  check     every cited file:line at HEAD; confidence from digests (G); conflicts with CLAUDE.md
6  write     the orchestrator writes the entries, one at a time; regenerates PROJECT.md
7  land      one commit touching only .harness/knowledge/, report in its body; push; advance watermark
```

A finding a subagent returns:

```yaml
- change: add | edit | merge | retire
  entry: kanso-tool-enum-when-exhaustive
  kind: lesson
  why: three Workers in one Phase hit the same compile error after adding HSL
  examples: [{session: 01de8a49-…, agent: a349459f…, uuid: 7c1e…}]
  counts: {errors: 11, agents: 5}
```

The report (commit body) lists each change with its examples, counts and reason, the conflicts with
the repository's `CLAUDE.md`, and the first-attempt rate.

### E. `/dream org` — the organisation pass

Reads the Lessons, Solutions and Episodes of every consumer repository that has run `/dream` (no
transcripts). Proposes every Lesson or Solution **not tied to one repository's code**, even from a
single repository, and every retirement of an organisation entry. Opens one pull request on
Foreman-Knowledge with a report in `dreaming/<date>.md`; evidence strength (repositories, occurrences)
is shown, not gated on. Each proposal records the entry version it was drafted against; a stale one is
redrafted, never applied over newer text. The human merges or closes.

### F. Recall (Foreman, P5)

- `PROJECT.md` is generated: Constraints verbatim (ADR-016) + one line per entry (`id — summary — when`).
- A matcher script puts the summaries of entries whose `paths` match the task's Declared File Scope, or
  whose `errors` match the build or test output, into the Worker Brief. The engine picks by `tasks`
  from the index. A body is opened only when it applies.
- `/foreman` resolves Foreman-Knowledge's path (asking the human once, remembered in
  `~/.foreman/config.json`; asking again, before any code, if it is missing), fetches, pins
  `origin/main`'s SHA into `.harness/org/`, and records the SHA in the run report.
- A repository's own `CLAUDE.md` wins over an organisation entry until the human migrates it.

### G. Confidence and forgetting

| | Rule |
|---|---|
| used | +1 per session whose digest shows the entry opened, or its Constraint injected with its trigger met |
| helped | +1 when used and the entry's own error cluster did not recur in that session's task |
| retire | cited `file:line` gone or contradicting; source commit reverted; a new Constraint or Open Issue at the same code; used ≥ 5 and helped < 30% |
| never | retire for being unused |

Repository: retired directly in the pass commit. Organisation: proposed in the pull request.

### H. The one metric

**First-attempt rate**: the share of tasks accepted on their first Worker attempt with no blocking
Reviewer finding. Computed from the digests before the first pass (the baseline), and printed in every
pass report.

---

## 4. Phases

Manual before automatic: every step is done once on Kanso and judged by the human before it is
automated.

| Phase | Deliverable | Done when | Effort |
|---|---|---|---|
| **P0 Decide** | ADR-050 | the human approves it | done 2026-11-13 |
| **P1 Format** | the schema in Foreman-Knowledge; Kanso's `PROJECT.md` converted in a scratch copy | the generated Constraints block is byte-equivalent to today's | 1 day |
| **P2 Seed** | Foreman-Knowledge: `README.md`, the three seed entries, `DREAMING.md` written by the human | the human has reviewed every seed entry | 0.5 day |
| **P3 Digester + baseline** | the digester, with pytest fixtures copied verbatim from real transcript lines; Kanso's first-attempt rate | every pilot cluster appears in the digests; each ≤ 30 KB | 1 day |
| **P4 First pass by hand** | the orchestrator and subagent prompts, run once on Kanso's last 7 days into a scratch copy | the human has judged every change, each checked against the commit history | 1 day |
| **P5 Recall** | Foreman: matcher, generated `PROJECT.md`, Brief, `.harness/org/`, store path resolution; distributable parity | Pester green; earned by P4's evidence | 1 day |
| **P6 Automate** | `/dream` and `/dream org` end to end | a pass runs on Kanso with no hand steps; `/dream org` opens a real pull request | 1 day |
| **P7 Measure** | first-attempt rate after 2-3 runs that read dreamed Knowledge | compared with P3's baseline | ongoing |

**About 5-6 working days before measurement.** P1-P3 can overlap; P4 needs P1 and P3; P5 and P6 need P4.
Removing the compare-and-swap writer (ADR-050) took a day out of the 2026-11-11 estimate.

Kanso's first pass doubles as its migration: renaming run-named topics, splitting
`constraints-verbatim.md` and merging duplicate Constraints are the pass's own work.

Deferred: `/dream` running automatically after a Loop Branch is merged, once manual passes are trusted.

---

## 5. What changes in Foreman (P5)

| File | Change |
|---|---|
| `.harness/loop/POLICIES.md` | Knowledge layout: entries, generated `PROJECT.md`, `.harness/org/` |
| `.harness/loop/ENGINE.md` | Orient reads the index; the Brief carries matched summaries; Constraints stay verbatim |
| `.harness/loop/templates/` | Worker Brief (matched entries) |
| `.harness/loop/bin/` | the matcher; the read guard allows `lessons/`, `episodes/`, `solutions/`, `.harness/org/` |
| `.harness/loop/run.ps1` | deny writes to `.harness/org/` and to the generated `PROJECT.md` |
| `skills/engineering/foreman/SKILL.md` | resolve, fetch and pin Foreman-Knowledge |
| `tests/` | the deny rules, the matcher |

Every `.harness/loop/` change is copied to `skills/engineering/foreman/` in the same commit and checked
with `verify-distributable`; `README.md` and `docs/index.html` move together.

---

## 6. Risks

| Risk | Mitigation |
|---|---|
| A wrong lesson reaches every agent | organisation: the human merges; repository: one revertible commit per pass; Solutions only from merged work; confidence retires what does not help |
| A pass costs too much | Sonnet reads the digests, Opus only the findings; digests ≤ 30 KB; 20 sessions per pass; watermark |
| Knowledge grows anyway | index-only recall, mandatory `when`, forgetting of what is wrong |
| A digest drops the signal that mattered | P3 must reproduce every pilot cluster; `uuid` pointers back to the transcript |
| Transcripts hold private content | read locally; only entries are written; organisation entries reviewed before they leave the machine |
| Dreaming turns into run tuning | a finding about Foreman's own mechanics goes to the Suggestion Box |

---

## 7. Open

All nine open questions of 2026-11-11 were answered on 2026-11-13 (ADR-050). What remains open:

1. The forgetting bar (5 uses, 30%), the 20-session cap and the 7-day first window are guesses for the
   first measured passes to correct.
2. Whether Sonnet subagents miss findings Opus would have made — compare the first pass by hand.
