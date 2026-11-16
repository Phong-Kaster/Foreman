# Dreaming lives in Foreman-Knowledge and curates Knowledge out of band; only the orchestrator writes, and only merged work becomes a Solution

Foreman's Knowledge has only one writer today: the agent that hit a problem, writing in band while it
does a task, or the human who notices and says "remember this". Nothing merges, promotes or forgets.
A read-only pilot over Kanso's transcripts on 2026-11-11 (`principal-curriculum/grade-subagent-errors.py`)
measured what that costs: 57 agents in 19 sessions were refused the same chained shell command, 32
agents could not read the Constraints file they were handed (`reference/constraints-verbatim.md`,
29 KB, past the 12 KB topic cap), and the same Kotlin `'when' expression must be exhaustive` error
recurred 22 times over three sessions after an editing-tool enum gained a value. Kanso's `PROJECT.md`
is 34 KB, copied whole into every Worker Brief, and holds duplicate Constraints. The human is the
memory: dozens of "(dev rule, date)" lines in the operator's user-level `CLAUDE.md` exist because a
person noticed.

The idea and its goal are the human's, recorded in
[the proposal](../proposals/2026-11-11-principal-curriculum-loop.md): agents get better from the
experience they accumulate, measured as **more work right on the first attempt**; a second process,
**Dreaming**, whose only objective is curating Knowledge, reads the transcripts out of band and
writes a new version of the Knowledge with its evidence (Lamis Mukta, *Learning while you sleep*,
June 2026). On 2026-11-13 the human ruled on how it is built, in one grilling session, with a single
stated criterion: **the simplest design that works — not enterprise scale, easy to change.** The
build plan is [2026-11-11-dreaming-plan.md](../proposals/2026-11-11-dreaming-plan.md), rewritten the
same day to match.

## What was decided

**Decided by the human, 2026-11-13.**

**Who reads Organisation Knowledge.** Foreman runs only. The operator's user-level `CLAUDE.md` keeps
teaching interactive sessions; the rules seeded into Foreman-Knowledge are copied from it, not moved.

**Where Dreaming reads.** Every session — the engine's and the human's interactive ones — in the
consumer repositories that use Foreman, with a repository's worktree transcript folders counted as
that repository (Kanso spans seven: `Kanso`, `Kanso-ab-p9-a`, `Kanso-bench-F1`, …). Never a
repository that does not use Foreman: on 2026-11-13 most transcripts on the machine are interactive
sessions in company repositories (86 in one, 50 in another) and none of them is read. The first pass
over a repository reads the last 7 days; later passes read what is new since the last pass, at most
20 sessions each.

**Where Dreaming lives.** In Foreman-Knowledge (`Phong-Kaster/Foreman-Knowledge`, private), beside the
content it curates: a skill installed with `npx skills add`, giving `/dream` (one repository) and
`/dream org` (proposals to the organisation). The human's reason: installing Foreman-Knowledge should
bring Dreaming with it. Foreman-Knowledge owns the Knowledge Entry schema; Foreman reads entries in
that shape.

**What goes where — by kind, not by origin.** What *runs* or *grants a permission* stays in Foreman:
the loop, and the stack packs' scripts and capability snippets (Roborazzi, device verification,
library-docs). Every *instruction to an agent* that is not tied to one repository's code goes to
Foreman-Knowledge — the human's own rules **and** what was learned about a technology stack, e.g.
"Android 13+ needs `POST_NOTIFICATIONS` at runtime". An instruction true only in one repository stays
in its `.harness/knowledge/`. One Steering File, `DREAMING.md`, in Foreman-Knowledge.

> **Superseded in part by [ADR-054](./ADR-054-a-run-ends-by-proposing-what-it-taught-as-a-pull-request-of-its-own.md), 2026-11-16:** a repository pass no longer commits to the
> default branch. Foreman starts it at the end of every run, and it proposes its changes as a pull request
> of its own, apart from the run's code. The paragraph below is kept as it was decided.

**How a repository pass lands.** `/dream` commits one commit to the consumer's default branch,
touching only `.harness/knowledge/`, with the pass report in its body, **and pushes it**. It refuses
to start when the working tree is dirty, when a Foreman run is active, or when the default branch is
behind its remote. This is not the engine: ADR-003's invariant — the engine never touches the default
branch, never pushes it, never merges — is unchanged for the engine. Dreaming runs only when the human
types `/dream`; running it automatically after a Loop Branch is merged is deferred until the manual
passes are trusted.

**How an organisation pass lands.** `/dream org` reads the Lessons, Solutions **and Episodes** already
in each consumer repository's Knowledge, not the transcripts again, and opens a pull request on
Foreman-Knowledge; the human merges or closes it. It proposes every Lesson or Solution that is not tied
to one repository's code, **even when it was met in one repository only**; how many repositories and
times it was met is shown in the pull request as the strength of the evidence, not used as a gate.
Reading Episodes is what lets it see a pattern too weak to become a Lesson in any single repository.

**Who writes during a pass.** Only the orchestrator. Session subagents read one session's digest and
return a list of findings; the orchestrator merges duplicates across sessions, judges, and writes the
entries one at a time. Versions and rollback are git's: one commit per repository pass, one pull
request per organisation pass, each pull request recording the entry version it was drafted against
and redrafted if that version changed before the merge.

**Models.** Session subagents on Sonnet, the orchestrator on Opus. More than nine tenths of a pass's
tokens are the digests the subagents read; the judgment of what is worth remembering stays with the
stronger model, which reads only the short finding lists. The human accepted somewhat lower lesson
quality for the lower cost, provided it is "not too low".

**The digester.** A Python script, no model, no network, one JSON file per session: read by scripts
and by models, never by a person, so it is shaped for machines.

**The Knowledge Entry.** One file per entry — Episode, Lesson or Solution — each with a mandatory
`when` (error texts, paths, kinds of task). In a consumer repository `PROJECT.md` becomes a generated
file: the Constraints block (Lessons marked as Constraints, still injected verbatim, ADR-016) plus a
one-line index of every entry. Nobody edits it by hand.

**Recall.** A script matches `paths` (the files a task will touch) and `errors` (the build or test
output, verbatim) and puts the matching entries' summaries into the Worker Brief; the engine picks by
kind of task from the index, which needs meaning a script does not have.

**Solutions.** A Solution is learned only from work that passed review and verification **and that the
human merged into the default branch**, and is forgotten when that work is reverted. A wrong attempt on
a Loop Branch the human never merged teaches nothing.

**The Ratchet.** Governs `ENGINE.md` and `POLICIES.md` — the doctrine injected into every invocation —
as before. A Knowledge Entry is earned instead by evidence in the transcripts (a real failure, or
merged work) and kept by its confidence.

**Forgetting.** An entry is retired when a `file:line` it cites no longer exists or contradicts it;
when the commit it came from is reverted; when a new Constraint or Open Issue points at the same code;
or when it has been used at least 5 times and helped less than 30% of them. Never for being unused: an
unused entry costs one index line, and deleting it can lose a true lesson about a rare situation. In a
repository Dreaming retires directly; in Foreman-Knowledge it proposes the retirement.

**Conflicts.** A consumer repository's own `CLAUDE.md` wins over an Organisation Knowledge entry until
the human says to migrate that repository — the operator's standing preference. Dreaming lists every
conflict it sees in its report.

**Missing store.** When Foreman needs Foreman-Knowledge and cannot find it, it asks the human for the
path before any code is written, and remembers the answer.

**The seed.** Three of the operator's rules, copied from the user-level `CLAUDE.md`: the Kotlin/Compose
code style (no trailing lambda; no parameter that only serves a preview or a test), the screen package
layout, and "a new UI for an existing app matches the running app" together with "a banner ad sits at
the very bottom of the screen". The API-client rules were left out.

**Measured by** one number: the share of tasks accepted on their first Worker attempt with no blocking
Reviewer finding, computed before the first pass and printed in every pass report.

## Considered Options

- **Dreaming inside Foreman, as `/foreman dream`** — rejected by the human: installing
  Foreman-Knowledge would not bring Dreaming, and the human wants it to. It would have kept the entry
  format in one repository. This was the closest call; it is the one to revisit if the two
  repositories' idea of an entry drifts apart.
- **Session subagents writing the store concurrently through a compare-and-swap writer** (the human's
  own content-hash design, 2026-11-11) — rejected for the first version: it is the most complex part of
  the plan (a lock, three retries, its own conflict tests) and exists only because several writers
  write at once. With one writer it is unnecessary, and the orchestrator sees every finding before
  writing anything, so duplicates are merged before they exist rather than after. It returns if passes
  ever need parallel writes.
- **Re-reading every repository's transcripts for `/dream org`** — rejected: about 1 million tokens
  per repository (138 Kanso session digests at up to 30 KB) against about 56 thousand for its entries,
  and it pays again for what `/dream` already read. Reading Episodes recovers almost everything it
  would have found.
- **A promotion bar of R repositories** (3 in the plan of 2026-11-11) — rejected: only Kanso and
  Foreman-Proving-Ground use Foreman, so R = 3 would never fire, and a lesson like the notification
  permission is true everywhere from its first occurrence. Whether a lesson is tied to one
  repository's code is the test; the human's review is the gate.
- **Stack lessons in Foreman's `packs/`** — rejected: `/dream org` would open pull requests on two
  repositories, and every stack lesson added to Foreman must be copied twice and pass the parity check
  (`.claude/distributable-parity.md`). The packs that exist hold tooling, not lessons.
- **Organisation Knowledge for every Claude Code session, replacing the user-level `CLAUDE.md`** —
  rejected by the human: Foreman runs only.
- **Reading only engine sessions** — rejected: the human's own corrections, the strongest signal, are
  in interactive sessions.
- **A repository pass on its own branch, merged by the human** — rejected: the next run would not see
  the new Knowledge until a merge, and the loop would not close by itself, which reverses the human's
  ruling of 2026-11-11 that Dreaming writes repository Knowledge directly.
- **Opus for the session subagents** — rejected by the human for cost.
- **Forgetting entries that go unused** — rejected as not yet needed; recall by trigger keeps an unused
  entry nearly free.

## Consequences

- **ADR-019 is overturned in part.** It kept knowledge about a technology stack out of Knowledge
  because nothing could verify it and it goes stale uncorrected. Confidence and the forgetting rules
  are the correction it lacked, so stack lessons now live in Organisation Knowledge. Its rejection of
  auto-promotion stands: promotion is a pull request the human merges. Its deferred `CANDIDATES.md`
  staging file is answered by the pull request.
- **A second process writes the default branch and pushes it.** A bad repository pass reaches the next
  run immediately; it is undone with one `git revert` of one commit whose body says what it changed and
  why.
- **Foreman changes when P5 is built:** the Brief carries matched summaries, `PROJECT.md` is generated,
  `/foreman` resolves and pins Foreman-Knowledge into `.harness/org/`. Those lines enter `ENGINE.md` and
  `POLICIES.md` only when the first manual pass earns them (the Ratchet still governs doctrine).
- `CONTEXT.md` gains Repository Knowledge, Organisation Knowledge, Knowledge Entry, Episode, Lesson,
  Solution, Dreaming, Dreaming Pass and Steering File; "memory" stays a word to avoid.
- **Not solved:** wrong work that review, the verifier and the human all missed, and that was merged,
  becomes a Solution until confidence or a later defect retires it. No layer catches a mistake nobody
  saw.
- **Not solved:** two repositories reading Foreman-Knowledge at different pinned commits can disagree;
  only the run report's recorded SHA tells them apart.
- **Open:** the 5-use / 30% forgetting bar, the 20-session cap and the 7-day first window are guesses
  to be corrected by the first measured passes.
- **Open:** whether Sonnet subagents miss findings Opus would have made is unmeasured; the first pass
  should be compared by hand against the commit history.

**What would change this.** A repository pass that makes later runs worse and is not caught by
confidence or a revert before it costs a run (the direct write); the entry format diverging between the
two repositories (Dreaming's home); measured recall below what the Sonnet/Opus split was expected to
keep (the models).
