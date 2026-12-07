# Plan: knowledge by topic, rules in the Brief, recall run by the Runtime

**Status:** plan, 2026-12-07. K1 to K4, F1 to F4 and R1 built the same day (see Progress at the end); the owner's review of R1 and
the verification steps remain. Carries out
[ADR-062](../adr/ADR-062-knowledge-is-kept-by-topic-a-lesson-states-only-its-rule-and-the-runtime-recalls-it-for-every-worker.md),
which holds the reasons. This file holds the build: formats, steps in order, files, tests, and how each step is
checked. It replaces the change list of
[`2026-12-04-runtime-supplies-recall.md`](./2026-12-04-runtime-supplies-recall.md). Its guard design (sections 1
to 4) is step F1 here, unchanged except for reading `Topics:`.

**Effort:** about two days of work, plus one Proving Ground run and the owner's review of the toolbox store's
regroup pull request.

## Baseline (measured before any change)

| Measure | Value | Source |
|---|---|---|
| Worker Briefs with no recall over their own Declared File Scope | 574 of 889 (65%) | 2026-12-04 replay |
| Entries dropped by the engine from a recall it did run | 975, in 147 Briefs | same |
| Listed entries a Worker opened | 6 of 2219 (0.3%), 712 Briefs | `tests/replay/recall-delivery/opened.py` |
| Toolbox lesson bodies | 100 lessons, 15,798 words, 158 avg, 526 max | `.harness/knowledge/lessons/` on 2026-12-07 |
| `not_delivered` per retried task | P5 6/15, P6 5/9 | dream reports |

## The formats

### Topic: `.harness/knowledge/topics/<topic-id>.md`

```markdown
---
{ "id": "notification-permission", "kind": "topic", "tier": "repository", "status": "accepted",
  "summary": "Notifications: check before posting, ask once per session.",
  "author": "dreaming" }
---
**Rule.** Check the permission before posting; ask at most once per session; a denial never blocks the flow.

**Cases**
- Android 13+ (API 33): a runtime permission → `notification-permission/android-13-plus.md`
- Below 13: no runtime prompt, check whether notifications are on → `notification-permission/below-android-13.md`
```

- The rule is at most 80 words (`entry.py` counts the text between `**Rule.**` and `**Cases**`).
- A topic has no `when` of its own. Its trigger is the union of its cases' `when`, computed by `match.py`, so a
  trigger is never written twice and the two copies cannot drift.
- The `id` is kebab-case. That keeps the digest's `RECALLED` pattern (`[a-z0-9][a-z0-9-]*`) matching it. A file
  named `TOPIC.md` would not match.

### Case: `.harness/knowledge/topics/<topic-id>/<case-id>.md`

```markdown
---
{ "id": "test-evidence-keeps-verdict-line-and-test-count", "kind": "lesson", "topic": "test-evidence",
  "when": { "paths": [...], "errors": [...], "tasks": [...] },
  "sources": [...], "evidence": {...}, "confidence": {...}, ... }
---
**Rule.** Never hand in a test evidence file without the command, the BUILD line and the test counts, because the
Reviewer cannot accept it as proof; instead write it after Gradle prints BUILD and read its last lines yourself.

**Looks like.** The file ends at `> Task :core:testDebugUnitTest`, or shows only UP-TO-DATE tasks.

**How.** When a shared step changed, run the full `:core:testDebugUnitTest`; a filtered run keeps its per-class
result lines.
```

- `kind` stays `lesson`, so `confidence.py`, `apply.py` and the retire path treat a case as they treat a lesson
  today. The new field is `topic`, and it must name an existing topic.
- The body is at most 600 words (raised from 150 by the owner, 2026-12-07), in the three parts, with no `T-\d+` task id. Phase names are left to the prompt,
  because a regex cannot tell "P5" from a product name.

### Recall output for a matched topic

```text
- `.harness/knowledge/topics/evidence-shows-the-run.md` — topic (matched: path .harness/run/evidence/p3-test.txt)
  Rule: <the topic's rule, verbatim>
- `.harness/knowledge/topics/evidence-shows-the-run/test-evidence-keeps-verdict-line-and-test-count.md` — case (matched: path …)
```

- Column-0 `- \`` lines are the topic and the cases that matched. The digest counts those as `used`. Unmatched
  cases are not printed; the topic file lists them. A test in Foreman-Knowledge pins it.
- A topic named by `--topics` with no case matched prints its line and its rule.
- No summaries (decided by the owner, 2026-12-07, after R1's replay: with them the section was 3.9 times the old
  one, without them 1.59 times; ADR-062 decision 3).
- Slots: a topic and its matched cases take one slot, out of the existing eight, and topics take at most four
  slots. Episodes, Solutions, organisation entries and flat lessons fill the rest, ranked as today.
- A store with no `topics/` prints byte-for-byte what it prints today.

### Task file: `Topics:`

`TASK.template.md` gains, after **Follow**:

```markdown
- **Topics:** <!-- topic ids from PROJECT.md's Knowledge index whose rule this task must follow, e.g.
     `public-api-docs`, `test-evidence`. Written at planning time; "-" when none fits. -->
```

The engine copies it into the Brief, under the same heading. The guard reads it from there.

## Steps, in order

The port changes first and stays backward compatible. Every consumer pins Foreman-Knowledge `main` at launch, so
a merged port change reaches every repository at once. Foreman's guard comes next, then the dream that writes the
new shape, then the one-off regroup.

### Foreman-Knowledge (`D:\Valve\Foreman-Knowledge`, branch `feat/topic-knowledge` from `main`)

**K1. Schema and validation** (about 2 h)
- `schema/knowledge-entry.md`: kind `topic`, field `topic` on a lesson, the folder layout, the word limits, and the
  three body parts.
- `scripts/entry.py`: `KINDS` gains `topic`; validate the rule ≤ 80 words, a case body ≤ 600 words (first 150), no `T-\d+`, and
  that `topic` names an existing topic file. A topic needs no `when`. Every other kind still needs one.
- `scripts/project.py`: `KIND_DIRS` reads `topics/` (both levels); the Knowledge index lists each topic as
  `id — summary — N cases` before the flat entries.
- `scripts/confidence.py`: `FOLDERS` gains `topics` (recursive), so cases and topics are scored.
- Tests: `test_entry.py` (limits, missing topic, task id), `test_project.py` (index lists topics), and a fixture
  store with two topics.
- **Done when** `pytest skills/dream/tests` is green and the toolbox store, unchanged, still validates and
  regenerates an identical `PROJECT.md`.

**K2. Recall by topic** (about 3 h)
- `scripts/match.py`: a topic matches when any case matches or when `--topics` names it; rank a topic by its best
  case; print the format above; slot and topic caps; `--topics` on the CLI.
- `scripts/knowledge.py`: pass `--topics` through `recall`. The port still has three commands (ADR-051).
- `scripts/knowledge.py add`: a draft with `topic` is written under `topics/<topic>/`.
- Tests: `test_match.py` (topic via case path, via error, via `--topics`, unmatched cases indented, four-topic cap,
  flat store output unchanged byte for byte), `test_digest.py` (the `RECALLED` pattern counts the topic and the
  matched cases, not the indented ones).
- **Done when** green, plus a replay of 50 recorded Briefs' scopes against the toolbox store shows the same output
  as before (no topics yet).

**K3. The dream writes topics** (about 2 h)
- `prompts/orchestrator.md`: replace "add their counts and keep every example" with "add their counts to
  `evidence` and their sessions to `sources`; put the examples in the report; change the body only to sharpen the
  rule". A new finding becomes a case in an existing topic or a new topic. Write the three body parts. When judging
  a retire candidate, read its `evidence` and check whether the sessions show the rule broken while it was in the
  Brief (that means adding a `check`, not retiring).
- `prompts/session-analyst.md`: findings name the topic they belong to, if one fits.
- `dream.py prepare`: include each retire candidate's `evidence` in the material.
- Tests: `test_apply.py` (a case write lands under its topic; a body over the limit is refused with nothing written).
- **Done when** green and a dry dream pass over the toolbox's last P6 session (in a scratch worktree, not landed)
  writes only valid topic-shaped entries.

**K4. Docs** (about 1 h): Foreman-Knowledge `README.md` ("gets the rule's summary in its Brief" becomes "gets the
topic's rule"), and the section on adding an entry.

Merge K1 to K4 as one pull request on the owner's word; it is safe on flat stores by K2's test.

### Foreman (this repository, branch `docs/runtime-supplies-recall` → a `feat/…` branch from `main` for the code)

**F1. The guard recalls** (about 3 h). `bin/foreman-brief-guard.ps1`, as sections 1 to 4 of the 2026-12-04
proposal, plus: read the `Topics:` line (backticked ids, or comma-separated) and pass it as `--topics`.
- Pester cases (in the Brief guard block of `tests/run.Tests.ps1`, fake port): the seven cases listed in the
  2026-12-04 proposal, plus (8) `Topics:` reaches the port as `--topics`, and (9) `Topics: -` passes nothing.

**F2. Doctrine and templates** (about 1 h)
- `ENGINE.md` §6.5: the recalled-knowledge bullet shrinks to "the Runtime fills it from the Declared File Scope,
  `Topics:` and the failing output; copy the task's `Topics:` into the Brief". In the planning section: write
  `Topics:` per task from the Knowledge index. Earned by the 65% / 0.3% pair (ADR-062).
- `templates/TASK.template.md` (`Topics:`), `templates/WORKER-BRIEF.template.md` (the section's comment and a
  `Topics:` line).
- Copy to `skills/engineering/foreman/` in the same commit and run `verify-distributable`
  (`.claude/distributable-parity.md`).

**F3. Docs** (about 1.5 h): `README.md` (Brief guard row, the knowledge section), `docs/how-it-works.html` EN + VI
(same sections; `BOOK` in `docs/assets/guide.js` only if a section is added), `CONTEXT.md` (Topic, Case, Brief
Guard), `docs/architecture.md`, revision notes at the top of ADR-051, ADR-052 and ADR-056 pointing at ADR-062.

**F4. Pester and parity** run green: `Invoke-Pester -Script @{ Path = 'tests/run.Tests.ps1' }` and
`.claude/skills/verify-distributable`.

### Regroup the toolbox store (after K and F are merged)

**R1. One regroup pass** (about 3 h, then the owner's review)
1. In the store (`D:\Astronex\Photo-Edit-Toolbox\.harness\knowledge-store`, local git, no remote) cut
   `regroup/2026-12-xx`.
2. An LLM pass (a `/dream` run with a regroup prompt, landed through `apply.py` so every write is validated)
   proposes the topics and assigns each of the 100 lessons to one. Each lesson becomes a case: `git mv` to
   `topics/<topic>/<id>.md`, same `id`, same frontmatter, body rewritten to the three parts. Two lessons that
   say the same thing merge into one case: `sources` are united, `evidence` and `confidence` are added, and the
   lower id is kept, with the other retired `because: merged into <id>`.
3. Before a body is cut, the pass lists for each entry the `dreaming/<date>.md` reports that name it. An entry
   whose incidents appear in no report keeps them, moved to one episode.
4. Constraints (`constraint: true`) are not touched.
5. The owner reviews the regroup diff, with the per-entry report list in its description, and merges it into the
   store's `main`.
- **Done when** `knowledge.py check` passes, `PROJECT.md` regenerates, every old lesson id is present (as a case or
  as retired-merged), and a replay of the recorded Briefs' scopes through the new recall shows the section at most
  1.65 times the old word count over all Briefs, none above 2 times. (The first budget, the old count ±25%, could
  not hold once the rules themselves were added: 230 words a Brief of rules alone. Revised by the owner,
  2026-12-07, to 1.6; raised to 1.65 the same day, when the topics' `related` links measured 1.63: about 11
  words a Brief for naming each topic's neighbours. A next raise needs a reason of its own, not another
  0.05.)

## How it is verified

1. **Offline replay** (before the Proving Ground): for the 889 recorded dispatches, the new guard's section equals
   the port's output in every Brief with a readable scope (837). The word count per section stays within the
   budget in R1.
2. **Proving Ground run** (owner rule: every new Foreman mechanism is proven there). Cut a `test/topic-knowledge`
   branch from `main`, with Foreman installed by hand, never merged. Seed one topic with two cases in its store.
   Check: every Worker transcript carries the Runtime's section; a task with `Topics:` and no matching file gets
   the topic's rule; no dispatch is refused for recall; the dream after the run writes topic-shaped entries only.
3. **Next toolbox phase**, against the baseline table:
   - `not_delivered` per retried task, expected near zero (P5 6/15, P6 5/9);
   - Briefs whose section carries a topic rule;
   - cases opened per Brief (`opened.py`, extended to count cases), to see whether "How" is read;
   - `ignored` per delivered rule. This is ADR-062's revisit condition: if it does not fall, the next lever is
     checks, not knowledge.

## Defaults taken (the owner approved the direction without choosing these)

| Question | Default | Overturn by |
|---|---|---|
| How a task is matched to topics | `Topics:` written at planning | Saying "match free text"; K2 then reads `when.tasks` against the task title |
| One document or two | ADR-062 plus this plan; the 2026-12-04 proposal marked superseded | |
| Keep the engine's extra recall lines | Yes, under a sub-heading, while flat stores remain | |
| Log each dispatch's recall to a TSV | No, the transcripts carry it | |
| Brief with no readable scope | Passes as today | |
| Retire versus ignored | Left open in ADR-062; K3 shows the orchestrator `evidence` | A rule in `confidence.py` that tells them apart |

## Risks

- **Every consumer at once.** A port bug reaches every repository on its next launch. K2's byte-for-byte test on a
  flat store is the guard; merge K before the toolbox's next phase starts, not during one.
- **A regroup that loses a rule.** Mitigated by R1's checks (every old id present, report list per entry) and the
  owner's review. The store is a local git repository, so the regroup is one revert away.
- **The 80 / 150 word limits were guesses** (150 became 600 after R1, owner, 2026-12-07). If R1 finds more than a few topics whose rule cannot fit, raise the
  limit in `entry.py` once, in the same pull request, and say so.

## Progress

### 2026-12-07: K1 to K4 and F1 to F4 built

**Foreman-Knowledge** `feat/topic-knowledge` (`47dc451`, pushed, no pull request yet):

- `entry.py`: kind `topic`, field `topic`, the 80 / 150 word limits, no `T-\d{3}` task id, `folder_of()`, and
  `store_entries()`, which reads every folder and refuses a misplaced case or an orphan.
- `match.py`: `recall_slots()` and `render()`; `--topics` on both CLIs. A topic and its matched cases take one slot,
  at most 4 topics. Only column-0 lines are counted as used.
- `project.py` (`## Topics`), `confidence.py` (cases scored by folder; a retire candidate carries `evidence`),
  `apply.py` (`topics/`, `topics/<topic>/`, `moved_from`, duplicate-id and orphan checks before any write),
  `knowledge.py add`, `dream.py`, `dream_org.py`.
- Prompts: "keep every example" replaced; topic-shaped writes; tell a wrong rule from a right one that keeps being
  broken. Schema, README and the web guide (`delivery.html`, `confidence.html`, `add-a-rule.html`).
- Tests: `tests/test_topics.py`, 18 cases; 127 of 127 pass. Three deliberate code breaks (topic cap, rule
  indentation, case word limit) each failed the tests that should catch them.
- Backward compatibility on a copy of the toolbox store (flat): 100 of 100 path sets print byte for byte what
  `main` prints, and `PROJECT.md` renders identically.

**Foreman** `docs/runtime-supplies-recall`:

- `bin/foreman-brief-guard.ps1`: runs recall over the Declared File Scope (heading or bold label; backticked or
  bare paths; absolute made relative; placeholders skipped), `Topics:` and `Previous attempt failed with:` (to a
  temporary file, deleted after). Writes the section verbatim, keeps the engine's other entries under "Also named
  by the Iteration", and falls back to the old check when it can read nothing or the port fails.
- Not in the plan, needed by it: the read guard lets a Worker open `.harness/knowledge/topics/**`, and `run.ps1`
  denies the engine `Edit`/`Write` there and treats `topics/` as a store kept as entries, as it does `lessons/`.
- `ENGINE.md` (Topics at planning; the recall bullet; the guard paragraph; the four commands), `POLICIES.md`,
  `TASK.template.md`, `WORKER-BRIEF.template.md`, copied to the skill. `ENGINE.md` grew 793 bytes (60,030 to
  60,823): the Topics line at planning and the guard's new duty, less the recall command the engine no longer runs.
- README, `how-to-use.html`, `how-it-works.html`, `CONTEXT.md` (Topic, Recall, Brief Guard), `architecture.md`,
  revision notes on ADR-051, ADR-052 and ADR-056.
- Pester: the Brief guard block, 16 of 16 (5 new cases); the port block, 11 of 11.
- End to end, real guard and real port (this branch) over a copy of the toolbox store: 40 recorded Worker Briefs
  picked at random, 39 rewritten with the Runtime's section, 0 refused; em dashes survive the round trip. 32 of the
  39 kept engine lines under "Also named by the Iteration": the engine had recalled over a wider scope than the
  Brief's own, as the 2026-12-04 replay found.

### 2026-12-07: R1 regrouped the toolbox store

Store branch `regroup/2026-12-07` (`5c50c95`, `d7e1709`, local, not merged into the store's `main`):

- 87 lessons moved into 18 topics through `apply.py` (`moved_from`); bodies cut to Rule / Looks like / How
  (15,019 to 8,382 words, longest case 146). One merge: `nan-passes-coerce-in-then-throws` (proposed) into
  `public-data-class-nan-reaches-render-through-change`. The four lessons no dream report names keep their old
  bodies in `episodes/regroup-2026-12-07-incidents-no-report-names.md`. The 12 Constraints are untouched.
- `knowledge.py check` exits 0; 100 of 100 old ids present; `PROJECT.md` regenerates with a `## Topics` section.
- Budget replay, 597 Briefs: 3.9 times the old section as first built; 1.59 times after the owner chose rules and
  paths only (Foreman-Knowledge `cb55125`). The commit body lists each case with the dream reports naming it.
- Then the owner raised the case limit to 600 words (Foreman-Knowledge `f1efafa`): `d7e1709` gives back the
  detail the 150-word cut took from the ten cases cut hardest (285 to 392 words each, history still out).
  A Brief prints a case's path, not its body, so the budget replay does not move.

Foreman-Knowledge fixes found on the way (`feat/topic-knowledge`, pushed):

- `9d4796d`: **the toolbox `PROJECT.md` fingerprint** was taken over 14 carriage returns. The dream pass works in
  a fresh `core.autocrlf=true` checkout, `render()` pasted CRLF `repository.md`, git stored LF. Now `render()`
  returns LF, and a file that regenerating would not change is never a hand edit.
- `42984bb`: `apply` and `add` checked for hand edits again after writing, so a store with that old fingerprint
  stopped half-applied (found applying R1 to a copy first). They now check once, before any write.

### 2026-12-07: links between topics (owner's option A)

Foreman-Knowledge `3b93cb7` (`feat/topic-knowledge`, pushed): a topic's `related` names up to three topics, one
way; recall prints them as `  Related: a, b` under the rule; `PROJECT.md` adds ` · related: …`; `apply` and `add`
refuse a link to a missing or retired topic. 136 Foreman-Knowledge tests pass (5 new); the Brief guard's
fixture carries a `Related:` line and the guard writes it verbatim.

Store `a05f86e` (`regroup/2026-12-07`): the 18 topics get 35 links, written through `apply.py`, every topic at
least one and none more than three. Replayed over the 597 Briefs, the section is **1.63 times** the old one
(median 1.64, max 1.97), from 1.59 without links: about 11 words a Brief. That is over R1's "at most 1.6"
criterion by 0.03, with none above 2. **Decided by the owner, 2026-12-07:** the criterion becomes 1.65 and the
links stay. The
toolbox is the only store with topics: the Proving Ground's 16 lessons and Kanso's store are flat, and
organisation entries stay grouped by area (ADR-062, Open), so no other store has anything to link.

### Found while building

- **The toolbox store's `PROJECT.md` fingerprint does not match its content**: understood and fixed, above.
- **Git Bash heredocs on this machine eat backslashes** (`\b`, `\n`, `\u` in Python written through `<<'EOF'`).
  Two regexes and two print calls came out wrong and were caught by tests. Code with backslashes is written with
  the Write tool.

### Still to do

1. The owner reviews the store's `regroup/2026-12-07` and merges it into the store's `main`, only after
   Foreman-Knowledge `feat/topic-knowledge` is merged (`main`'s port does not read `topics/`).
2. K3's dry dream pass over a real session (R1 wrote the entries by hand, not through the prompts).
3. Foreman-Knowledge README's sequence diagram still shows the Orchestrator calling `recall`; change it when
   Foreman's side merges.
4. Pull requests for both branches, then the Proving Ground run (verification step 2).
