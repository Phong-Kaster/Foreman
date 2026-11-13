# Dreaming: the full plan, before anything is built

Written 2026-11-11. **Status: plan only.** The human ruled that nothing is built until the plan is
complete and agreed. This file is the *how* and *in what order* for
[the dreaming proposal](./2026-11-11-principal-curriculum-loop.md), which holds the *what* and *why*
and every decision taken so far. Nothing here overrides a decision there; where this plan needs a
decision that has not been taken, it says so and lists it under *Open questions*.

Scope is memory: what is stored, how a dreaming pass curates it, how working agents recall it, how it
is measured. Run mechanics appear only where memory has to pass through them (reading transcripts,
handing memory to a run), and are kept to the minimum.

---

## 1. Where we start: measured on 2026-11-11

### Kanso's memory today

| Fact | Measured | What it means for the plan |
|---|---|---|
| `.harness/knowledge/PROJECT.md` | 34 KB, almost all Constraints, copied whole into every Worker Brief | Recall is "everything, every time"; principle 2 (recall by trigger) has the most to gain here |
| `reference/` | 27 files; many named by run (`run6-…`, `run7-facts.md` … `run14-facts.md`, `runs-4-5-history-a/b.md`) | `POLICIES.md` says name a topic by what a task touches; run-named topics cannot be matched to a task |
| `reference/constraints-verbatim.md` | 29 KB, past the 12 KB topic cap | The file 32 agents could not read in the pilot |
| Duplicates | e.g. two Constraints about `LoadingIndicator` hanging a test | Consolidation (principle 4) has real work on day one |
| Episodes, solutions, confidence | none | Principles 1, 3 and 5 start from zero |

### The transcripts dreaming will read (Kanso)

| | Count | Median | Largest | Total |
|---|---:|---:|---:|---:|
| Engine sessions `~/.claude/projects/D--Valve-Personal-Kanso/*.jsonl` | 138 | 962 KB | 90 MB | 335 MB |
| Subagent transcripts `<session>/subagents/agent-*.jsonl` | 273 | 414 KB | 2 MB | 135 MB |

Each line is one record (`user`, `assistant`, `attachment`, `api-request*`); message content is blocks
of `text`, `thinking`, `tool_use`, `tool_result` (with `is_error`). Each subagent transcript has a
sibling `agent-*.meta.json` naming its role and task, e.g.
`{"agentType":"loop-analyst","description":"Decompose Run 9 and map scopes","model":"opus"}`.

**Consequence:** no model reads a raw transcript. "One subagent per session" (the slide) works only on
a **digest** of each session, produced by a script first (component C).

**Not usable:** Anthropic's Dreams API (research preview) works on Claude Managed Agents sessions;
Foreman runs `claude -p` locally, so dreaming is built here, on local transcripts.

---

## 2. Components

| | Component | Kind | Decided by |
|---|---|---|---|
| A | Memory entry format and layout, both tiers | files + schema | this plan, P1 |
| B | `foreman-knowledge` repository | new repo | human (exists, visibility, seed) |
| C | Transcript digester | script, no model | this plan, P3 |
| D | Dreaming pass: orchestrator + session subagents + clone + writer | prompts + script | this plan, P4/P6 |
| E | Steering file `DREAMING.md` | human-owned file | human |
| F | In-band recall and usage feedback | engine doctrine + templates | ADR, P5 |
| G | Confidence, forgetting, promotion | computed in the pass | this plan + thresholds from the human |
| H | Measurement | script over digests | this plan, P3/P7 |
| I | Review and acceptance | git: commit (repository), pull request (organisation) | decided 2026-11-11 |

### A. The memory entry

One entry, one markdown file, frontmatter then body.

```yaml
---
id: kanso-tool-enum-when-exhaustive     # stable, kebab-case, never reused
kind: lesson                            # episode | lesson | solution
tier: repository                        # repository | organisation
constraint: true                        # lesson only: injected verbatim into every Brief (ADR-016)
status: accepted                        # proposed | accepted | retired
summary: Adding an editing-tool enum value breaks every `when` over it
when:                                   # recall triggers (principle 2); at least one
  errors: ["'when' expression must be exhaustive"]
  paths: ["app/src/main/java/**/ui/tool/**"]
  tasks: ["add an editing tool"]
version: 3
content_sha256: 9f2c…                   # of the body below
parent_sha256: 41ab…                    # the version this one replaced; empty for v1
author: dreaming                        # dreaming | engine | human
sources:                                # the transcripts behind it
  - session: b27e90c4-466f-…            # engine session id
    agent: a349459f1a9c64567            # subagent id, when it was a subagent
evidence: {errors: 22, agents: 13, sessions: 3, repos: 1, first: 2026-10-26, last: 2026-11-06}
confidence: {used: 9, helped: 8, last_confirmed: 2026-11-06}
cites: ["app/src/main/java/com/phongkaster/kanso/navigation/Tool.kt:12"]   # checked for staleness
---
Body: the lesson as an instruction ("Never … because …; instead …"), or the episode as a short story
(task, tried, failed, fixed), or the solution as ordered steps with the files they touch.
```

Rules: the body is short (an entry over ~2 KB is split); `summary` is one line and is what every agent
sees; `when` is mandatory, because an entry with no trigger can only be recalled by luck.

### A. Layout

```text
consumer repository                         foreman-knowledge (organisation)
.harness/knowledge/                         README.md
  PROJECT.md      Constraints + index       DREAMING.md        steering, human-owned (E)
  DOMAIN.md       human-only, unchanged     INDEX.md           one line per entry, generated
  reference/      topics, as today          entries/<area>/<id>.md
  episodes/<id>.md       new                  areas: code-style, architecture, database,
  solutions/<id>.md      new                         api-client, ui, testing, android, …
  dreaming.json   watermark + last pass     dreaming/<date>.md report of each accepted pass
```

`PROJECT.md` keeps its job (Constraints verbatim + index) so ADR-016 and every existing reader keep
working; the index gains a line per episode and solution (`id — summary — when`). Episodes live in the
repository they happened in; the organisation store holds lessons and solutions, and cites the
repositories' episodes as the evidence for a promotion (**proposed**, open question Q2).

### B. `foreman-knowledge`

- A git repository; every accepted change is a merge commit of a pull request (step 7, decided).
- A consumer run reads it **read-only at a pinned commit**: `/foreman` copies that commit into the
  consumer at `.harness/org/` (gitignored, write-denied like `DOMAIN.md`) and records the SHA in the
  run report. This is the one place this plan touches run mechanics.
- **Seed (P2):** the organisation rules the human has been teaching by hand, today in the user-level
  `CLAUDE.md`, one entry each, reviewed with the human — e.g. the code-style rules (no trailing lambda,
  no parameter indirection for previews), the screen package layout, banner placement, the backend
  API-client rules (proactive token expiry, local cache, jittered retry), "a backend response that
  breaks the contract is reported, never worked around", the version convention, "a new UI for an
  existing app matches the running app". Product- or release-specific notes (one app's scope, build
  and upload scripts) stay where they are.

### C. The transcript digester

A script (Python or PowerShell, decided in P3), read-only, no model, no network. Input: a repository's
transcript folder and the watermark. Output: one digest per engine session, **≤ 30 KB**, plus one line
per session in an index.

A digest holds, per session and per subagent in it:

| Field | From |
|---|---|
| repo, session id, date, role (`agentType`), task (`description`), model | `meta.json`, first records |
| outcome | the Execution Status written, a Worker manifest, the Reviewer's verdict |
| tool errors, clustered (key, count, one sample with its record `uuid`) | `tool_result` with `is_error` (the pilot's clustering) |
| guard refusals, retries, failed attempts | refusal texts, repeated tool calls, `STATE.md` changes |
| files read and written | `Read`/`Edit`/`Write` inputs |
| **memory read** | `Read`/`Grep` on `.harness/knowledge/**` and `.harness/org/**` — the raw material of recall and confidence |
| human turns | `user` records typed by a person, in collaborative sessions — corrections are the highest-value signal |

Every item keeps a pointer (session file + record `uuid`) so a finding can link the exact place.

### D. One dreaming pass

```text
1  select    sessions newer than dreaming.json's watermark (bound: N sessions per pass)
2  digest    C, for each selected session
3  clone     $MEM -> $MEM_OUT  (repository: a git worktree on branch dream/<date>;
                                organisation: a branch of foreman-knowledge)
4  analyse   orchestrator dispatches one session subagent per digest (small sessions batched)
5  steer     every subagent and the orchestrator read DREAMING.md first (E)
6  write     subagents read $MEM_OUT and write it only through the writer (below)
7  consolidate  the orchestrator: merge duplicate findings across subagents, count prevalence,
             check promotion (G), check staleness of every cited file:line at HEAD, update confidence
8  report    one entry per change: what, kind, tier, examples (links), prevalence, reason, base sha256
9  land      repository: one commit on the consumer (decided: direct), report in its body,
             watermark advanced; organisation: a pull request on foreman-knowledge; the human
             merges or closes (decided)
```

**Roles and rights**

| Role | Model tier | Reads | Writes | Never |
|---|---|---|---|---|
| Orchestrator | Capable | digests, `$MEM_OUT`, `DREAMING.md`, the consumer's code at HEAD (staleness) | `$MEM_OUT` through the writer; the report | code, `DOMAIN.md`, `$MEM`, the organisation store directly |
| Session subagent | Capable (Mukta: keep salience judgment with the stronger model; open Q5) | its digest, `$MEM_OUT`, `DREAMING.md` | `$MEM_OUT` through the writer; its finding list | the same, plus other sessions' digests |

**The writer** (the human's compare-and-swap): `write(id, new_body, frontmatter, expected_sha256)`.
Under a lock it hashes the entry's current body; equal → write version n+1 with `parent_sha256` set;
different → refuse and return the current version, and the subagent re-judges (never re-applies the
same text); give up after 3 refusals and report the conflict. Agents have no other way to write the
store: `Edit`/`Write` on it is denied.

**A session subagent's finding** (what it returns besides its writes):

```yaml
- change: add | edit | merge | retire | promote
  entry: kanso-tool-enum-when-exhaustive
  kind: lesson
  why: three Workers in one Phase hit the same compile error after adding HSL
  examples: [{session: 01de8a49-…, agent: a349459f…, uuid: 7c1e…}]
  counts: {errors: 11, agents: 5}
```

### E. `DREAMING.md` — the human's steering

Human-owned, never written by an agent, read first by every role in a pass. Example shape:

```markdown
## Care about
- Code-style violations of the organisation rules, and how often each recurs.
- Build failures and their fixes.
- Anything a person had to correct by hand.
## Ignore
- Search timeouts (an environment fact, not a lesson).
## How to write
- Lessons as "Never X, because Y; instead Z". Solutions as numbered steps naming the files.
```

### F. Recall in band (principle 2) and usage feedback

- A working agent always sees `summary` + `when` of every entry that applies to it (the index), never
  the bodies by default; it opens a body when a trigger matches (an error text appears, a path in its
  scope matches, its task matches).
- Constraints (`constraint: true`) are still injected verbatim (ADR-016) — but the pass now merges and
  retires them, so the injected block shrinks instead of growing.
- Usage is **read from the transcripts**, not self-reported: the digest records which entries an agent
  opened; "helped" is computed in the pass (G). No new in-band duty beyond what the agent already
  does, keeping in-band writes small (Mukta).

### G. Confidence, forgetting, promotion

| | Rule (numbers are open, Q3/Q4) |
|---|---|
| used | +1 for every session whose digest shows the entry opened, or its Constraint injected and its trigger met |
| helped | +1 when used and the entry's own error cluster did not recur in that session's task |
| confidence | `helped / used`, with `last_confirmed` = last helped |
| forget (retire) | a cited `file:line` no longer exists or contradicts the entry; or unused for K passes; or confidence below a floor after M uses. Repository: retired directly. Organisation: proposed |
| promote | the same lesson in ≥ R repositories (proposed R = 3) → an organisation proposal citing each repository's entries |

### H. Measurement

| Metric | Definition | Source |
|---|---|---|
| **First-attempt rate** (the goal) | share of tasks accepted on the first Worker attempt with no blocking Reviewer finding | digests + `STATE.md` history |
| Repeat-error rate | per cluster, errors per 100 sessions, before and after the entry that targets it shipped | digests |
| Recall rate | sessions where a trigger matched and the entry was opened ÷ sessions where a trigger matched | digests |
| Injected size | bytes of memory every Brief carries | `PROJECT.md` + Brief template |

The baseline is computed from the transcripts that already exist, before any pass (P3).

---

## 3. Phases

Manual before automatic: every step is first done by hand on Kanso and judged by the human, then
automated only once it is trusted — "do the simple thing that works" (Mukta).

| Phase | Deliverable | Done when | Effort |
|---|---|---|---|
| **P0 Decide** | ADR-049 recording the two kinds, write rights, five principles, the pass, the writer; open questions answered or deferred by name | the human approves the ADR | 2 h |
| **P1 Format** | entry schema + layout + templates (`MEMORY-ENTRY.template.md`, `DREAMING.template.md`); Kanso's `PROJECT.md` converted in a scratch copy | the converted Constraints, injected, are byte-equivalent to today's | 1 day |
| **P2 Organisation store** | `foreman-knowledge` created (visibility per Q1), seeded with the organisation rules, `README.md`, `DREAMING.md` written by the human | the human has reviewed every seed entry | 0.5 day |
| **P3 Digester + baseline** | the digester with tests built on real transcript lines copied verbatim (the fixture rule, `CLAUDE.md`); baseline metrics for Kanso | every pilot cluster appears in the digests; each digest ≤ 30 KB; baseline table written | 1 day |
| **P4 First pass by hand** | the orchestrator and subagent prompts, run once on Kanso's recent sessions into a scratch clone; report written | the human has judged every proposed change; each checked against the commit history | 1 day |
| **P5 Recall in band** | `ENGINE.md` / `POLICIES.md` / Brief template / read guard changes for the index, episodes and solutions, `.harness/org/`; distributable parity | Pester green; earned by P4's evidence (Ratchet) | 1 day |
| **P6 Automate the pass** | the writer, the pass driver, a `/foreman dream` entry in `SKILL.md`, Pester for the writer's swap and refusal | a pass runs end to end on Kanso without hand steps | 1-2 days |
| **P7 Measure** | metrics after 2-3 runs that read dreamed memory | first-attempt rate and repeat-error rate compared with P3's baseline, reported | ongoing |

**Total before measurement: about 6-7 working days.** P1-P3 can overlap; P4 needs P1 and P3; P5 and
P6 need P4.

Kanso's first pass doubles as its migration: renaming run-named topics by subject, splitting
`constraints-verbatim.md`, merging the duplicate Constraints are exactly the "organised structure"
half of a pass, so they are not done by hand beforehand.

---

## 4. What changes in Foreman (P5/P6, for the record)

| File | Change |
|---|---|
| `docs/adr/ADR-049-…` | the decision (P0) |
| `.harness/loop/POLICIES.md` | Knowledge Layout: episodes, solutions, entry format, `.harness/org/`; the Ratchet's scope for solutions |
| `.harness/loop/ENGINE.md` | Orient reads the index; Reconcile writes episodes; Constraints stay verbatim |
| `.harness/loop/templates/` | `MEMORY-ENTRY`, `DREAMING`, Worker Brief (index + triggers) |
| `.harness/loop/bin/` | the read guard allows `episodes/`, `solutions/`, `.harness/org/`; the writer |
| `.harness/loop/run.ps1` | deny writes to `.harness/org/` and to the store outside the writer |
| `skills/engineering/foreman/SKILL.md` | pin and copy `foreman-knowledge`; `/foreman dream` |
| `tests/` | the writer, the deny rules, the digester fixture |

Every `.harness/loop/` change is copied to `skills/engineering/foreman/` in the same commit and checked
with `verify-distributable`; `README.md` + `docs/index.html` move together.

---

## 5. Risks

| Risk | Mitigation |
|---|---|
| A wrong lesson reaches every agent | organisation: human merge only; repository: one revertible commit per pass; confidence fades what does not help; rollback by comparison of pinned versions |
| A pass costs too much | digests ≤ 30 KB, N sessions per pass, watermark so nothing is read twice |
| Memory grows anyway | index-only recall, mandatory `when`, forgetting rules, the injected-size metric |
| A digest drops the signal that mattered | P3 must reproduce every pilot cluster; records keep `uuid` pointers back to the full transcript |
| Transcripts hold private content | read locally; only entries are written; organisation entries are reviewed by the human before they leave the machine |
| Dreaming turns into run tuning | scope is memory; a finding about Foreman's own mechanics goes to the Suggestion Box as today |

---

## 6. Open questions (for the human)

Carried from the proposal:

1. **`foreman-knowledge` visibility** — private or public.
2. **Episodes in the organisation store?** Proposed: no; episodes stay in the repository, the
   organisation holds lessons and solutions.
3. **Promotion bar** R (proposed 3 repositories).
4. **Forgetting bars** K (passes unused) and the confidence floor.
5. **Session subagent tier** — Capable (proposed) or Fast for cost.
6. **Pass size** N sessions, and cadence (after each run, daily, or on command).
7. **A consumer's `CLAUDE.md` versus an organisation entry** when they disagree (the human's standing
   preference elsewhere: the repository's file wins until the human says to migrate).
8. **Stack packs** (`packs/android/`, `skills/knowledge/android/`, `skills/knowledge/general/`) — move
   into `foreman-knowledge` or stay with Foreman.
9. **Seed list** — which of the user-level `CLAUDE.md` rules are organisation knowledge (P2 proposes
   the list; the human cuts it).
