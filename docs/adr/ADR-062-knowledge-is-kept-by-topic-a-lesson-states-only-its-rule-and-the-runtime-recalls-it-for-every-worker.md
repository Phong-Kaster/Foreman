# Knowledge is kept by topic, a lesson states only its rule, and the Runtime recalls it for every Worker

**Status:** accepted by the owner on 2026-12-07; built the same day on Foreman-Knowledge `feat/topic-knowledge` and Foreman `docs/runtime-supplies-recall`, not merged; the Photo-Edit-Toolbox store regrouped into 18 topics on its own branch `regroup/2026-12-07`
(`5c50c95`), awaiting the owner's review. The build order, files and tests are in
[the plan](../proposals/2026-12-07-topic-knowledge-plan.md). Revises
[ADR-051](./ADR-051-foreman-reaches-knowledge-only-through-foreman-knowledges-three-command-port.md) (recall
gains `--topics`, the port keeps three commands),
[ADR-052](./ADR-052-a-worker-is-dispatched-only-with-a-complete-brief-and-its-compile-step-runs-the-learned-checks.md)
and [ADR-056](./ADR-056-a-guard-supplies-what-a-script-can-and-points-at-the-tool-for-the-rest.md) (the Brief guard
now supplies the Recalled knowledge section too). Supersedes the proposal
[`2026-12-04-runtime-supplies-recall.md`](../proposals/2026-12-04-runtime-supplies-recall.md), which is folded in
here as decision 5.

The dreams of the Photo-Edit-Toolbox roadmap kept reporting the same retry cause: a lesson that matched the task
was in the store, and the Worker never saw it (`not_delivered`, 34 times across 21 dream reports; P5 had it on
6 of 15 retried tasks, P6 on 5 of 9). The 2026-12-04 proposal traced most of it to the engine. Replaying the 889
distinct `loop-worker` dispatches from P0 to the ODM run, 65% of Briefs had no recall over their own Declared File
Scope, and 147 of the 231 that had one dropped entries from it, 975 in all.

Checking that proposal with the owner turned up a second loss, further down the line. Recall prints an index, not
the lessons themselves: one line per entry with its path and a one-sentence summary, and ENGINE.md tells the Worker
to open an entry "only when it applies". Counting the same transcripts on 2026-12-07
(`tests/replay/recall-delivery/opened.py`), 712 Worker Briefs carried a Recalled knowledge section listing 2219
entry paths, and the Workers opened **6 of them (0.3%)**. All subagents together, Reviewers and dream analysts
included, read a lesson, episode or solution file 60 times. In practice the summary line is the whole delivery,
and the body is read by nobody.

The bodies explain why nobody opens them. The toolbox store held 100 lessons, 15,798 words of body, 158 on
average and 526 at most. Most of that text is an incident log, not a rule. The rule in
`test-evidence-keeps-verdict-line-and-test-count` takes five lines, and the other 511 words read "P4 again, five
times: …", "P5, four more: …", "P6 T-009, …". The log grows by design: the dream orchestrator prompt says both
"Keep bodies short" and, when findings are merged, "add their counts and keep every example". So every repeat of
a failure added a paragraph to the entry that should have prevented it. The same history is already stored twice
elsewhere, in the entry's frontmatter (`sources`, `evidence`, `confidence`) and in the dream reports
(`dreaming/<date>.md`; that one lesson is named in 12 of the toolbox's 21).

The store is also flat: 100 lessons side by side in `lessons/`, each matched only by file glob or error text.
`when.tasks` exists on 85 of them, but `match.py` never reads it. A rule about a kind of work, such as asking for
the notification permission, which has one case for Android 13 and later and another for older versions, has no
place to live as one thing with its cases, and no way to reach a task before the task touches the matching file.

## What was decided

**1. Knowledge is kept by topic.** A topic is `topics/<topic-id>.md`: a rule of at most 80 words that holds for
every case, then its list of cases. Each case is `topics/<topic-id>/<case-id>.md` with a `when` of its own. The
topic's `when` is the union of its cases'. A case is what a lesson is today, with a `topic` field. The 100 toolbox
lessons regroup into about eleven topics (docs that follow a public API change; test evidence and DoD proofs;
preview matches Done; warp and reshape; sample UI; region and skin paint; sample tests; Kotlin style; robustness;
repository rules). Constraints stay where they are and still reach every Brief verbatim
([ADR-016](./ADR-016-constraints-are-never-filtered.md)). Episodes and Solutions keep their
folders.

**2. A lesson states only its lesson.** A case body is at most 600 words (and 4 KB) in three parts: **Rule** ("Never X,
because Y; instead Z"), **Looks like** (one line showing what the failure looks like) and **How** (the steps or
the command). The body holds no incident log, no task id and no phase name. A repeat of a failure adds to
`evidence` and `sources` and goes in the dream report; the body changes only when the rule itself gets sharper.

**Decided by the owner, 2026-12-07:** 600 words, not the 150 first built. At 150, R1's regroup of the toolbox store
cut detail as well as history (the longest case came out at 146; a 526-word lesson lost its list of the places a new
public member is forgotten), and a case with a code sample and its steps, such as asking for the notification
permission on Android 13 and above, does not fit. The limit costs a Brief nothing, because a Brief prints a case's
path, not its body (decision 3); the task-id check, not the word count, is what keeps an incident log out. **What
would change this:** cases that grow toward 600 by telling the story of a failure, or Workers opening long cases and
missing the rule in them; then the answer is to split the case, not to raise the limit again.
`episodes/` keeps its job: one failure worth looking up next time, not the history of a lesson. Forgetting is
unaffected. The four reasons a dream may retire an entry (a citation gone, its commit reverted, a new Constraint
or Open Issue at the same code, used at least 5 times while helping less than 30%) all read frontmatter or the
sessions, never the body.

**3. Recall delivers rules, not titles.** For each matched topic, `knowledge.py recall` prints the topic's path,
its rule verbatim, and the path of each case that matched, as lines of their own. Unmatched cases are not printed:
the topic file lists them. A topic takes one of the eight slots, and at most four slots go to topics. The topic
line and the matched cases start at column 0, so the digest's existing `RECALLED` pattern counts them as used.
That keeps `used` honest for the retire rule.

**Decided by the owner, 2026-12-07:** the section carries the rules and the paths, no summaries. As first built it
also printed each topic's and each matched case's summary and listed the unmatched cases indented. Replayed over
the Declared File Scope of 597 recorded toolbox Briefs, with the store regrouped into 18 topics (R1), that made the
section 1150 words a Brief against the 295 of the eight summary lines: 3.9 times, where this ADR had expected about
the same. A topic took one slot but brought every matched case, 7.9 a Brief. Without the summaries and the list
the section is 469 words, 1.59 times (median 1.61, max 1.93), still carrying 3.7 rules a Brief; the extra 60% is
the rules themselves. **What would change this:** Workers opening the topic file for its cases often (an
`opened.py` count well above the 0.3% of listed entries opened before), which would say the paths are not
enough; or a Brief section long enough to crowd the Worker's own context.
Stores with flat `lessons/` keep working unchanged, because every consumer gets Foreman-Knowledge `main` the moment
it merges.

**Decided by the owner, 2026-12-07: a topic may link to up to three topics.** The owner asked how a topic with
many special cases (notification permission) reaches the rules next to it: one permission sheet per session, a
notification opening a cold start. Recall already brings a neighbour topic when the task touches one of its
files, and nothing named it otherwise. A topic now carries `related`, at most three topic ids a reader of it must
also follow: one way, topic to topic, never on a case. Recall prints the ids on an indented `Related:` line under
the rule, names and never their rules, so the Brief grows by a few words and the digest does not count a related
topic as used. `PROJECT.md` adds them to the topic's line for the plan. `apply` and `add` refuse a pass that leaves
a live topic linking to a missing or retired one, so a merge repoints its links in the same pass
(Foreman-Knowledge `3b93cb7`). Three is a guess, not a measurement. Applied to the toolbox store (35 links on 18
topics, store `a05f86e`), the 597-Brief replay went from 1.59 to 1.63 times the old section (max 1.97), and the
owner raised R1's budget from 1.6 to 1.65 to keep the links. **What would change this:** a run whose
Worker broke a related topic's rule after its Brief showed the id. That earns printing the related rules (the
option rejected below), from the same field.

**4. The plan names a task's topics.** The task file gains `Topics:`, written at planning time from the topic list
in `PROJECT.md`'s Knowledge index (about eleven names per repository, few enough to choose from rather than to
guess). Recall takes `--topics` and matches those topics whole. This is how the notification-permission rule
reaches a task before it touches a notification file. It replaces the engine's hand-picked index entries by
`when.tasks` for every store that has topics.

**5. The Runtime recalls for every Worker.** On each `loop-worker` dispatch, `bin/foreman-brief-guard.ps1` reads
the Brief's Declared File Scope (readable in 837 of 889 recorded Briefs), its `Topics:` and its `Previous attempt
failed with:` text. It runs recall itself and writes the output verbatim into `## Recalled knowledge` through
`updatedInput`, as ADR-056 already does for Constraints and Proofs. Each slice, fix-round Worker and retry gets the
recall for its own files, topics and error. The three open questions of the 2026-12-04 proposal take its
recommended answers. Lines the engine wrote for entries the port did not print are kept under a sub-heading while
flat stores remain. No per-dispatch log is written (the transcript already records the delivered section). A
Brief with no readable scope passes as it does today.

**6. The dream writes this shape and keeps it.** The orchestrator prompt drops "keep every example". A new finding
becomes a new case or sharpens an existing topic's rule. `entry.py` refuses a topic rule over 80 words, a case
body over 600 words, and a body naming a task id (`T-\d+`). When the orchestrator judges a retire candidate, it is shown
the entry's `evidence` counts, so that "the rule is wrong" can be told apart from "the rule is right and keeps
being broken". The second answer means adding a `check`, as the existing "ignored twice" rule already says.

**Decided by the human, 2026-12-07:** the owner approved the direction in conversation, after challenging it
three times. Is the store shaped for a Worker at all? ("passing everything verbatim into a Worker's context is
not sensible"). Does dropping the incident log lose anything? Does it disturb forgetting? The owner did not choose
among the open questions (`Topics:` from the plan or free-text matching; one document or two; whether the
retire-versus-ignored tension below goes in). The recommended answer to each is recorded here as the default.
**What would change this:** after the first toolbox phase run on topics, the dream's `ignored` count per
delivered rule. If Workers break rules that reached their Brief verbatim as often as they broke summaries,
delivery was not the bottleneck, and the next lever is a script check per rule, not more knowledge.

## Considered Options

- **Keep the flat store and make each summary line self-sufficient.** This was the closest call: no migration, and
  the summary is already what Workers act on. Rejected because it leaves no place for cases (a rule with an
  Android 13+ case and an older case becomes two unrelated lessons, or one long one), and because matching stays
  by file, so a rule about a kind of work still cannot reach the task that needs it.
- **Paste whole entries into the Brief.** Rejected, as the owner put it. 8 entries at 158 words on average is about
  1,300 words per Brief, mostly incident log, and the 34 KB `PROJECT.md` that reached every Brief whole on Kanso
  is why ADR-051 moved to recall in the first place.
- **Make the Worker open the entries, with a guard that checks it.** Rejected. It spends a tool call and the
  Worker's context on every listed entry, and a Worker's only command is its compile check
  ([ADR-044](./ADR-044-a-worker-compiles-its-own-work-and-runs-nothing-else.md)). A rule that has to be opened to be read is
  delivered too late.
- **Move the incident log to `episodes/` instead of dropping it.** Rejected after checking where the history
  already is: frontmatter for the machine (no dream script reads a body) and the dream reports for people. A
  third copy in episodes would grow 70 files into hundreds and recreate the same problem one folder over.
- **Match tasks to topics by free text** (the task's title against each topic's `when.tasks`). Rejected for the
  first version. `when.tasks` strings are written by the dream ("add a region tool", "DoD 33"), and the 2026-12-04
  replay showed the engine already struggles to pick entries by kind of work. A list of about eleven names, read
  once at planning time, is a choice. Matching free text is a guess.
- **Recall prints the rules of a topic's related topics too.** Rejected for now (owner, 2026-12-07). Up to 80
  words a related topic in every Brief its topic reaches, for a gap no run has shown: a neighbour whose files the
  task touches is recalled already. The `related` field keeps this one step away.
- **A free-text "See also" line in the topic's body.** Rejected. Nothing reads it, so a merged or renamed topic
  leaves the line pointing nowhere and no check says so.
- **Stronger wording in ENGINE.md for pasting recall whole.** Rejected in the 2026-12-04 proposal. §6.5 already
  says "the whole output", and 65% of Briefs had no recall over their own files. An instruction skipped under
  load is a wish ([ADR-002](./ADR-002-stateless-iteration-dumb-runtime.md)).

## Consequences

- A Worker's Brief carries the rules that apply to its files and its kind of work, in about the same space the
  titles took. Opening a case is for the "How", not for learning that the rule exists.
- `used` and `helped` start measuring the rule itself. Today a Brief "uses" an entry by carrying its title, and
  nobody reads the rule, so the retire rule has been judging summaries.
- Every store that already exists has to regroup once. The toolbox's 100 lessons regroup in one pass that keeps
  each lesson's id and frontmatter, so its `sources`, `evidence`, `confidence` and git history move with it. The
  pass lands as a pull request in the store for the owner to review. Before any body is cut, the pull request lists
  the dream reports that hold each entry's history. An entry whose incidents appear in no report keeps them as an
  episode. Other repositories (Kanso, the Proving Ground, Calendar-Note) keep their flat stores until a dream
  regroups them.
- The port's output format changes for every consumer at once, because they all run Foreman-Knowledge `main`.
  Flat stores print exactly as today, and a test pins it.
- The ENGINE.md recall bullet gets shorter: the engine writes `Topics:` at planning and no longer runs recall per
  Worker. The failure that earns the change is the 65% / 0.3% pair above.
- **Open:** "used at least 5 times, helped under 30%" is also exactly what a rule that is right but ignored looks
  like. `test-evidence-keeps-verdict-line-and-test-count`, broken again in P4, P5, P6 and PAD, would be a retire
  candidate, when what it needs is a check. Showing the orchestrator the `evidence` counts (decision 6) leaves the
  call to judgement. Making the rule itself tell the two apart is not decided.
- **Open:** organisation entries in Foreman-Knowledge are already grouped by `area`, which is close to a topic, but
  they stay flat entries for now. Whether an area becomes a topic, with a rule over its entries, is not decided.
- **Not solved:** a case's `when.paths` can still be pinned to the file where it was learned (cause 1 of the
  2026-12-04 analysis). Topics soften this, because a topic's `when` is the union of its cases', and `Topics:`
  matches without any path. A dream that writes too narrow a glob still writes it.
- **Not solved:** whether a delivered rule helps. That is still `helped`, which counts the absence of the entry's
  own error text. That is a weak signal for a rule about evidence files or doc lists, which fail in review rather
  than with an error.
