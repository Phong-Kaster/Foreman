# A run ends by proposing what it taught as a pull request of its own

[ADR-050](./ADR-050-dreaming-lives-in-foreman-knowledge-and-curates-knowledge-out-of-band.md) had a
repository Dreaming Pass commit straight to the consumer's default branch and push, and run only when the
human typed `/dream`. Running it automatically was deferred "until the manual passes are trusted". Four
Foreman-Proving-Ground runs on 2026-11-13 to 2026-11-16 (Calculator, Tip, the Home race, the music
player) showed both halves failing.

**A pass that is not typed does not happen, and an undreamed run repeats itself.** Lessons that reached
the store before the next run were not repeated: the Home buttons laid out 2×2 from the Tip run on, and
the race fixed at its root on the first attempt, 3 of 3 tasks. Lessons the next run did not have were
repeated. Every pass of the period ran because someone remembered it, and the music run, 1 first attempt
in 5, ended with its sessions not yet dreamed.

**A pass can be wrong, and nobody reviewed what it pushed.** On the same days a pass reported "recall
not delivered" when the Briefs had carried the lessons and the Workers ignored them (fixed in
Foreman-Knowledge #9), `/dream org` overwrote an owner's rule's `author: human` (#11), and a pass wrote a
lesson with only error triggers that no Brief would ever recall (#13). Each was caught because a person
happened to read the commit. Pushed to the default branch, each would have briefed the next run before
anyone looked.

## Decision

**When a run ends with `DONE` or `DONE_PARTIAL`, the Runtime starts `claude -p /dream`.** The pass proposes
what the run taught as a **pull request of its own**, separate from the run's code. The owner reviews the
code and the knowledge as two requests, can refuse one lesson without blocking the code or the other way
round, and the next `/foreman` is briefed with what was merged.

- **Where it writes.** A pass no longer touches the checkout it starts from, nor the default branch.
  `dream.py prepare` checks out a worktree of its own under `~/.foreman/dream/<repository>/<stamp>/tree`, based on the open
  Dreaming pull request when there is one, else on `origin/<default>`. `dream.py land` commits only
  `.harness/knowledge/` there, pushes a `dream/<date>` branch and opens the pull request with `gh`, or
  adds the new pass to the open one as a comment, so two requests never both rewrite `PROJECT.md`. The
  pass can therefore start from a Loop Branch with a dirty tree, which is where a run ends. The checks
  ADR-050 ran before a pass (on the default branch, clean, not behind) guarded a commit to the default
  branch that no longer happens.
- **What the reviewer reads.** The request is written for someone who did not follow the run, in the
  owner's `language` (`~/.foreman/config.json`, English by default; the entries stay in English because
  every Brief is): what the pass read, the first-attempt rate, then one card per change with the
  orchestrator's plain-language reason, the rule as the Worker will read it, when a Worker is reminded of
  it, whether a script checks it, the evidence and, for an edit, the difference. An edit or retirement of
  an entry a person wrote (`author: human`) comes first, under its own heading, with its difference.
  Why tasks needed another attempt, confidence counts and suggestions for Foreman follow, then how to
  review: merge, delete a file to refuse one change, or close to refuse all.
- **What is not proposed twice.** The sessions a pass read are recorded per machine in
  `.git/dream/proposed.json`, so a closed request is the owner's no, as `/dream org` already treats one,
  and a pass's own session (`/dream`) is never digested by the next.
- **Where the code it cites lives.** At the end of a run the code is on the Loop Branch, not merged. The
  orchestrator checks a citation at the plan's `code_ref` (the Loop Branch head), and a Solution still
  needs merged commits, so a run's own Solution waits for a later pass.
- **Why the work folder is outside the repository.** The first headless pass put it under `.git/dream/`,
  as the passes run by hand had. Claude Code refuses every agent write under `.git/` whatever the allowed
  tools say, so neither the analyst's findings nor the orchestrator's decisions could be saved and the pass
  ended without landing (Foreman-Proving-Ground, 2026-11-16). By hand it had worked only under
  `--permission-mode bypassPermissions`.
- **How the Runtime runs it.** After the engine's last status, before the Runtime exits, with every
  setting source (the dream skill is installed for the user, not the repository), `--allowedTools`
  limited to reading, writing, `Agent`, and `python`, `git` and `gh` in Bash, at most
  `-MaxDreamMinutes` (45). It never changes the run's exit code: a pass that fails, times out or is not
  installed prints one line and the run ends as the engine reported. `-NoDream` turns it off.

**Decided by the human, 2026-11-16:** "các thay đổi của dreaming được tạo vào 1 pull request riêng biệt
để tớ duyệt trước, tách riêng khỏi code của consumer repository"; at the end of the run, not at the next
launch; and the request must read easily, with explanations a reader can follow.

## Considered Options

- **Commit on the default branch and push, as ADR-050 did, but automatically** — rejected: it removes the
  one person who caught all three wrong passes above, and makes a bad pass brief the next run before
  anyone reads it.
- **Commit on the Loop Branch, so the lessons ride with the run's pull request** — the closest call. The
  run's code and its lessons would be reviewed together and nothing would need a second request. Rejected
  because the owner wants to judge knowledge apart from code: refusing one wrong lesson would mean editing
  the code's pull request, and a run that is never merged would take its lessons with it.
- **Dream at the next `/foreman` launch, on the freshly pulled default branch** — rejected: the run
  launched would start without the lessons of the run before it, every time, because they would still be
  in an unmerged request. Dreaming at the end gives the owner both requests at once.
- **Run the pass inside the engine, as a last Iteration** — rejected: the engine is on the Loop Branch and
  must never write anywhere else (ADR-003), and the sessions it would read are not finished while it runs.
- **`--permission-mode bypassPermissions`, as the passes run by hand used** — rejected for an unattended
  start: the tool list a pass needs is short and known.

## Consequences

- ADR-050's "how a repository pass lands" is replaced by this; its organisation pass is unchanged, and
  already worked this way.
- **The owner reviews two pull requests per run** where there was one, and must merge the Dreaming one for
  the next run to benefit. A request left open keeps collecting passes, so it is never more than one.
- **A run takes a few minutes longer to end**: the measured passes digested 7 and 14 sessions (78 MB of
  transcripts) into 21 and 43 KB, one analyst batch each. Not yet measured in tokens.
- `run.ps1` gains `-NoDream`, `-DreamSkill`, `-DreamModel`, `-MaxDreamMinutes`; the Pester suite covers
  the start after `DONE`, a failing pass keeping exit 0, no pass on `ESCALATE`, and a missing skill.
- **Not solved:** a pass started from a machine without `gh`, or without push rights, pushes nothing and
  says so; the lessons wait for a pass run by hand.
- **Not solved:** the `proposed.json` record is per machine. A pass run from a second clone re-reads
  sessions the first clone already proposed, only if that clone has the transcripts, which it normally
  does not.
- **Open:** whether merged Dreaming requests raise the first-attempt rate across runs. The next
  Proving Ground run is the first one briefed from a request opened this way.

**What would change this.** An owner who merges every Dreaming request unread for several runs, which
would mean the review costs more than it catches and ADR-050's direct commit could return; a pass whose
request is wrong in a way the page hid, which would point to the page, not the decision; or a consumer
whose default branch accepts no pull requests from `dream/` branches.
