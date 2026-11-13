# Foreman's memory: agents get better from the experience they accumulate (proposal, not implemented)

Written 2026-11-11. **The goal, set by the human:** an agent working through Foreman gets better over
time because of the experience accumulated in its memory — not because a person reminds it. Dreaming
exists to make that memory more effective, so that **agents get more work right on the first attempt**
(the human, 2026-11-11); that is also how it is measured. This
proposal is about memory: what an agent remembers, how it recalls the right thing at the right
moment, how memory improves and forgets, and who may write it. It is deliberately **not** about how a
run is executed; the Runtime, the guards and Phase mechanics are out of scope here.

The human's picture of it is a school: *a principal reads the exams of many students, notices that
many of them got the same geography question wrong, and adds a geography lesson to the curriculum.*
The students are the agents, the exams their session transcripts, the curriculum their memory. The
same idea was presented by Lamis Mukta (Anthropic, Applied AI) as **dreaming**, in *Learning while you
sleep: Beyond memory to dreaming* (AI Native DevCon, June 2026): session agents are students who
submit work; dreaming is the head teacher who sees the whole class and rewrites the curriculum.
Sources at the end. `docs/architecture.md` §12 lists this in one line.

---

## What Foreman's memory is today

| | Today |
|---|---|
| What is remembered | **Rules only**: Constraints in `.harness/knowledge/PROJECT.md`, Reference in `reference/<topic>.md`, domain truth in `DOMAIN.md` |
| Who writes it | The agent that hit the problem, **in-band**, while doing its task — or the human, who notices and says "remember this" |
| How it is recalled | Constraints are copied whole into every Worker Brief; Reference is opened by topic |
| What is not remembered | What happened (episodes), how a hard thing was solved (solutions), whether a lesson ever helped |
| How it improves | It does not: nothing merges, promotes or forgets; ADR-019 records stale entries as **Not solved** |

The human is the memory. Most lessons in this repository's own `CLAUDE.md`, and dozens of
"(dev rule, date)" entries in the human's user-level `CLAUDE.md`, arrived because a person noticed.

## Evidence: the same experience, lived again and again

Claude Code already keeps every transcript — each engine session under
`~/.claude/projects/<repo>/<session>.jsonl` and each subagent under `<session>/subagents/` (273 for
Kanso on 2026-11-11). `principal-curriculum/grade-subagent-errors.py` (read-only, no model) clusters
the tool errors in them. Top rows for Kanso:

| Errors | Agents | Sessions | Seen | The same experience | Belongs in |
|---:|---:|---:|---|---|---|
| 79 | 57 | 19 | 10-26 → 11-11 | Shell guard refuses a chained command | organisation |
| 51 | 30 | 20 | 10-05 → 11-11 | `Ripgrep search timed out` on a repository-wide search | organisation |
| 56 | 32 | 11 | 10-26 → 11-11 | Constraints file too long to read whole | organisation |
| 22 | ≤ 13 | 3 | 10-26 → 11-06 | Kotlin `'when' expression must be exhaustive` after adding an editing-tool enum value (HSL, STICKERS, CURVES) | Kanso |

Fifty-seven agents had the same experience and not one of them could recall it, because nothing kept
it in a form the next agent would find. That is the gap this proposal closes. **Not checked yet:** each
row against the commit history; the pilot also sees only tool errors, not failed attempts or Reviewer
findings, which are richer.

---

## Two kinds of knowledge, and who may write them

**Decided by the human, 2026-11-11.**

| Kind | Examples | Lives in | An agent may | Made true by |
|---|---|---|---|---|
| **Organisation** | how we write code, how we design a database, screen package layout, API-client rules | a new repository, working name **`foreman-knowledge`** | **never write or edit it**; only propose, with evidence | the human, accepting a proposal |
| **Repository** | build commands, this app's traps, how a feature here is built | the consumer repository: `PROJECT.md`, `reference/` | **edit it freely**, in the repository it works in | the agent, in its checkpoint commit |
| **Repository, domain** | a blood-pressure formula, a BMI formula | the consumer repository: `DOMAIN.md` | **never write it**; propose through an Escalation Request | the human |

`DOMAIN.md` stays human-only (ADR-019's deny rule stands): when the code disagrees with a domain rule
the code is the bug, and an agent allowed to edit the rule could make its own mistake the
specification. Foreman itself (this repository) holds how the loop works, not knowledge about anyone's
code. `foreman-knowledge` is the "separate knowledge pack, human-curated" ADR-019 sketched, given a home.

**What would change this:** organisation knowledge that must differ per team (tiers inside
`foreman-knowledge`); agent-written repository knowledge that measurably misleads later runs (a gate
on it too); a wrong rule in `DOMAIN.md` costing a run before a human corrects it.

---

## Dreaming: a second process, whose only job is the memory

As the human took it from Mukta's talk (2026-11-11): **dreaming is a second-order process that works on
memory** — asynchronous, a batch that runs out of band, with a **single objective: curating memory** —
and it is what lets agents learn effectively over time. The principal of the school picture *is* the
dreaming process.

Two processes then work on memory, each doing what it is placed to do well:

| | In band — the working agent | Out of band — dreaming |
|---|---|---|
| When | during the task | afterwards, asynchronously, in a batch; never blocks a task |
| Objective | finish the task | **only** curate memory |
| Sees | its own session | many sessions, many agents, many repositories, plus the whole memory store |
| Reads memory | by trigger, at the moment it is needed (principle 2) | all of it, to reorganise it |
| Writes memory | small: an episode note, "this entry helped / did not help" | distils episodes into lessons and solutions, merges, writes the `when` triggers, promotes, forgets, recomputes confidence |
| Never | reorganises memory mid-task | does task work, edits code, or writes organisation memory directly (it proposes, as any agent) |

Why split them, in Mukta's words: "You are asking an agent to complete a task but at the same time you
are also asking it to invest in memory curation." An in-band agent splits its attention and cannot see
a pattern that only exists across sessions; dreaming has its own budget and sees the whole class.
Foreman today has only the in-band half.

Dreaming's inputs are the transcripts (the ground truth) and the current memory store; its output is a
**new version** of the memory, every change carrying its evidence — never a silent rewrite of the old
one.

The loop, as the slide *How dreaming works* in Mukta's talk draws it:

```text
transcripts from many agents' daily sessions
        │
        ▼
Dreaming — a periodic batch process
        │
        ▼
updated memory state = new insights + organised structure
        │
        ▼
the agents' memory state ──► the next day's sessions are automatically more intelligent
```

Its output has two parts, and the five principles below split across them:

- **New insights** — knowledge that did not exist before: episodes distilled into lessons and solutions
  (principles 1 and 3).
- **Organised structure** — the existing memory made easier to use: `when` triggers and the index,
  merging, promotion, forgetting, confidence (principles 2, 4 and 5).

**Decided by the human, 2026-11-11: dreaming writes a consumer repository's memory directly** —
`PROJECT.md` and `reference/` — as a new version, one commit per dreaming pass with its evidence in the
body, revertible with `git revert`; that includes retiring entries it judges stale. It does not wait for
approval there, because that is what makes the loop close by itself ("the next day's sessions are
automatically more intelligent"). The two other kinds are unchanged: organisation memory
(`foreman-knowledge`) only through a proposal the human accepts, and `DOMAIN.md` never. **What would
change this:** a dreaming commit in a consumer repository that makes later runs worse and is not
caught by confidence or rollback before it costs a run.

## Inside one dreaming pass

The human's sketch, 2026-11-11, from the slide *Inside a dreaming pass* in Mukta's talk:

```text
 Input memory store ($MEM) ──── (1) clone ────► Output memory store ($MEM_OUT)
                                                   ▲        ▲        ▲
                 Orchestrator                      │ (3) read / write to reorganise
                      │ (2) one subagent per session                 │
 Session 1 transcript ──► Subagent ────────────────┘        │        │
 Session 2 transcript ──► Subagent ─────────────────────────┘        │
 Session 3 transcript ──► Subagent ──────────────────────────────────┘
```

| Step | The human's sketch | In Foreman |
|---|---|---|
| 1 | **The memory store**: many memories, each can be one markdown file | `foreman-knowledge` (organisation) or a consumer's `.harness/knowledge/` (repository); one entry per file |
| 2 | **Take the agents' session transcripts** | `~/.claude/projects/<repo>/<session>.jsonl` and `<session>/subagents/agent-*.jsonl`; only the sessions since the last pass |
| 3 | **What the agents exchanged, and the data from the tools they used** | the turns, tool calls and tool results inside those transcripts, tool errors included |
| 4 | **An orchestrator calls subagents to analyse and draw lessons**, one per session | the store is cloned first ($MEM → $MEM_OUT); each subagent reads its session and reads/writes $MEM_OUT; $MEM is never touched |
| 5 | *(optional)* **The human says what matters and what does not**, so memory is read and written for real use, which tunes later passes | a human-owned steering file in the store (e.g. `DREAMING.md`): "care about code-style violations and build failures; ignore search timeouts" — Mukta: tell dreaming which patterns matter for your organisation and which to ignore |
| 6 | **The orchestrator reviews the subagents' findings and proposes changes**, each with **examples** of where it saw the mistake, **how common** it is, and **why** it must change | the diff $MEM → $MEM_OUT, every change carrying transcript links, counts (errors, agents, sessions, repositories — as the pilot table above) and its reason |
| 7 | **The human decides** which memories enter the shared store and which are dropped | organisation memory: the diff is a pull request on `foreman-knowledge`, merged or closed by the human. Repository memory: committed directly (decision above), revertible |

Two things follow from the picture:

- **The clone is what makes a pass safe.** Nothing a subagent writes reaches an agent until step 7; a
  bad pass is discarded by not accepting it. In git terms $MEM_OUT is a branch and step 6 is its diff,
  which is why a pull request is the natural place for step 7.
- **Step 3 of the slide is where the human's hash idea is needed.** Several subagents write $MEM_OUT
  at once, so two of them can change the same entry. Each write carries the `content_sha256` of the
  version it read; a mismatch means another subagent got there first, and the writer re-reads and
  re-judges (see *Versioning and concurrency*).

## Five principles for memory that makes agents better

**Agreed by the human, 2026-11-11.** Ideas 1 and 2 are the core; 3-5 make memory improve over time.

### 1. Remember experiences, not only rules

Memory has two layers, as a person's does:

- **An episode** — what happened: the task, what was tried, the error, what fixed it. *"Added `HSL` to
  the editing-tool enum → `when must be exhaustive` in three files → fixed by adding the branch to each
  `when`."*
- **A lesson** — what many episodes add up to. *"Adding an editing-tool enum value means updating every
  `when` over it."*

A lesson is loaded ahead of time; an episode is **looked up** when the agent meets something it may
have met before — "what did we do last time this error appeared?". Today Foreman has only lessons, so an
agent meeting an old problem re-discovers the fix. Episodes are distilled from transcripts; the
transcript stays the ground truth an episode can be checked against (Anthropic: "the transcript gave
Claude a ground truth to validate its memory against").

### 2. Recall at the right moment

Experience is worth something only if it comes back **when the situation it is for comes back**. Every
memory entry therefore says **when to use it**:

- when this error text appears;
- when this module or file is touched;
- when this kind of task is being done.

The agent sees a one-line description of every entry and opens the body only when the trigger matches
— progressive disclosure, as skills work. Recall is measured, not assumed: Anthropic found Sonnet 4.6
read its memory less than half the time it should have. A memory the agent does not open at the
moment it needs it is no memory.

### 3. Remember solutions, not only mistakes

Keep **worked solutions** for the kinds of work that recur: *"Adding a new editing tool to Kanso: these
five files, in this order, verified this way."* An agent improves by knowing how to do the thing well,
not only by knowing what to avoid. Anthropic measured that recording *only failures* lowers memory
gains (Opus 5 by 0.234 mean reward, Opus 4.7 by 0.150 on CL-Bench).

### 4. Consolidate: merge, promote, forget

This is dreaming's job (above), out of band, with its own budget:

- **Merge** entries that say the same thing into one.
- **Promote** from repository to organisation: when Kanso, Calendar-Note and HCM157 each hold the same
  lesson, it is probably true for the whole organisation. The principal proposes it for
  `foreman-knowledge`, with the three repositories' entries as evidence; the human accepts or rejects.
- **Forget** what is no longer true (checked against the code it cites and the transcripts) or no
  longer needed. Memory that only grows hurts: Kanso's `PROJECT.md` reached 72 KB (ADR-040), and the
  pilot shows 32 agents unable to read the Constraints file they were handed.

### 5. Every entry carries its confidence

Each entry records **how many times it was used, how many times it helped, and when it was last
confirmed**:

- an entry that keeps helping gains confidence, and the agent follows it;
- a new or rarely confirmed entry is checked before it is relied on;
- an entry unused for long loses confidence and is proposed for forgetting.

Memory then filters itself: good experience stays, wrong or useless experience fades.

---

## The shape of one memory entry

One entry, one file — Anthropic measured shared-table writes keeping 41 of 57 facts and one page per
fact keeping 57 of 57, and one file per entry means two writers of different entries never conflict.

```text
id: kanso-when-exhaustive        kind: episode | lesson | solution
tier: repository | organisation  status: proposed | accepted | retired
when: error "'when' expression must be exhaustive"; files ui/tool/*Tool*.kt; task "add an editing tool"
summary: one line — what the agent sees before deciding to open it

version: 3                       content_sha256: 9f2c…   parent_sha256: 41ab…
author: principal | engine | human                       session: b27e90c4-… (the transcript behind it)
evidence: 22 errors, 13 agents, 3 sessions (2026-10-26 → 11-06)
confidence: used 9, helped 8, last confirmed 2026-11-06
```

---

## Versioning and concurrency

Raised by the human, 2026-11-11: the danger of shared memory is **one agent writing one wrong lesson
that every other agent then reads**. The human's design:

1. **Versions.** Every entry exists as v1, v2, v3 …; an old version is never overwritten.
2. **A content hash.** Each version carries `content_sha256` of its text.
3. **Compare before writing.** A writer holds the hash of the version it read and compares it with the
   current one.
4. **Match → write; mismatch → pull first**, re-draft against the latest, try again.

Payoff: a wrong version can be rolled back to the one before it.

Applied to the two kinds:

- **Organisation (`foreman-knowledge`).** Agents only propose, so the hash guards *proposals*: each
  records the `content_sha256` it was drafted against, and if that version changed before the human
  accepts, the proposal is stale and is re-drafted, never applied over the newer text. Every accepted
  version is a commit.
- **Repository.** Within a run only the Iteration writes knowledge (Workers are already denied,
  `POLICIES.md`), and the consumer's git history is the versioning and the rollback.
- **Reading is pinned.** A run reads `foreman-knowledge` at one recorded commit, so memory cannot shift
  under it, and every run report says which memory version it used.
- **Rollback.** An organisation version is suspect when the runs that read it do worse on the very
  experience it was written for. Because each run records its version, the culprit is found by
  comparison. Rolling back writes a new version with the old text (`git revert`) and marks the bad one
  `retired`, with the evidence.

**What the hash does not solve:** it stops two writers overwriting each other, not a wrong lesson. A
wrong lesson written against the current hash passes. That is held by the other layers: agents cannot
write organisation memory, every entry carries evidence, the human accepts, and confidence (principle
5) lets a lesson that does not help fade.

---

## What it reopens

- **ADR-019** rejected auto-promoting lessons into Foreman (its closest call) and deferred a
  `CANDIDATES.md` staging file until "a lesson is actually lost because nobody was watching". Promotion
  here keeps the human gate, so it does not overturn the first; the human having to tell Foreman what
  to remember is the evidence the second was waiting for. Needs an ADR.
- **The Ratchet** earns a line only by a failure. Right for the doctrine injected into every call;
  principle 3 says repository and organisation memory should also keep solutions. To decide in the ADR.

## Risks

- **A wrong lesson is worse than none.** Mitigated by evidence on every entry, the human gate for
  organisation memory, confidence, and rollback.
- **Memory bloat.** Mitigated by recall-by-trigger (only summaries are always visible) and forgetting.
- **Privacy.** Transcripts hold everything the agents read. They are read locally; only entries are
  written, and nothing leaves the machine.

## Open questions (for the human)

> **Answered 2026-11-13** in [ADR-050](../adr/ADR-050-dreaming-lives-in-foreman-knowledge-and-curates-knowledge-out-of-band.md),
> which also changes three things this proposal assumed: there is no promotion bar (a lesson not tied
> to one repository's code is proposed from its first repository), the compare-and-swap writer is not
> built (only the orchestrator writes), and Organisation Knowledge holds stack lessons too. The list
> below is kept as it was asked.

1. ~~Dreaming and repository memory~~ — **decided 2026-11-11:** dreaming writes a consumer
   repository's memory directly, as a revertible commit (see *Dreaming*).
2. **Promotion bar:** in how many repositories must a lesson appear before it is proposed for the
   organisation? (Proposed: 3.)
3. **Forgetting bar:** how long unused, or how low a confidence, before dreaming retires an entry
   (directly in a repository, by proposal in `foreman-knowledge`)?
4. **Where proposals are reviewed:** pull requests on `foreman-knowledge` follow naturally from the
   clone (step 7 of a dreaming pass); a tab of `FOREMAN.html` is the alternative.
5. **Success measure:** "right on the first attempt" as a number — e.g. the share of tasks accepted on
   their first Worker attempt with no blocking Reviewer finding, compared before and after a pass.
6. **`foreman-knowledge`:** private or public; whether the stack packs now in this repository
   (`packs/android/`, `skills/knowledge/android/`) move into it; how a consumer's own `CLAUDE.md` ranks
   against an organisation rule (the human's standing preference: the repository's file wins until the
   human says to migrate); and how the organisation rules now in the human's user-level `CLAUDE.md`
   (code style, screen layout, API-client rules) are seeded into it.

## Next step and effort

The full build plan — components, phases P0-P7, roles, the writer, the digester, measurement — is
[2026-11-11-dreaming-plan.md](./2026-11-11-dreaming-plan.md). The summary below predates it.

1. An ADR recording the two kinds of knowledge, the write rights and the five principles — 1-2 hours.
2. Seed `foreman-knowledge` with the organisation rules from the human's user-level `CLAUDE.md`, one
   entry per rule in the shape above, reviewed with the human — half a day.
3. One principal pass by hand over Kanso's transcripts: write the episodes, lessons and solutions it
   finds, check each against the commit history, and measure whether a later run recalls them — half a
   day to a day.

## Sources

- Anthropic, *The components of agent memory* (2026-11-06):
  https://www.anthropic.com/research/components-of-agent-memory
- Lamis Mukta, *Learning while you sleep: Beyond memory to dreaming*, AI Native DevCon, June 2026:
  https://www.youtube.com/watch?v=O5DKmCspw5M — summary:
  https://claytonsmith.ca/pages/lamis-mukta-anthropic-context-engineering-dreaming.html
- Claude Managed Agents, Dreams (research preview; works on Managed Agents sessions, not on local
  `claude -p` runs): https://platform.claude.com/docs/en/managed-agents/dreams
