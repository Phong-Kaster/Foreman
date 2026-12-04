# The runtime copy never enters the consumer's history: excluded at launch, and a run that commits it stops

Two Photo-Edit-Toolbox phases committed Foreman's runtime copy into the consumer's history. P7 did it in
`8f6e0f0` and P6 in `019e638`, 41 files each: `ENGINE.md`, `POLICIES.md`, `run.ps1`, the agents, the templates
and the packs that `/foreman` writes into `.harness/loop/` on every launch. In that repository the copy named the
app the toolbox code was first copied from, which the repository forbids in any committed file, so both branches
had to be rewritten before they could merge into `feature/v0.4.0` (finding 96 in
[the run findings](../proposals/2026-11-17-photo-edit-toolbox-run-findings.md); item 1 of
[the to-fix list](../proposals/2026-12-02-foreman-fixes-by-severity.md)).

The cause was mechanical. `/foreman` step 0a adds `/.harness/org/` to `.git/info/exclude`, but nothing excluded
`/.harness/loop/`, so the copy showed as untracked, and an Iteration's checkpoint stages with `git add -A`. The
supervisor added the line by hand to both toolbox clones afterwards. Nothing protected any other consumer.

## What was decided

`run.ps1` asks git on every launch how many files of `.harness/loop/` HEAD tracks. When it tracks none, as
every `/foreman` install leaves a repository, it adds `/.harness/loop/` and `/.harness/org/` to
`.git/info/exclude` (the `Add-GitExclude` that already keeps `FOREMAN.html` out). A checkpoint's `git add -A`
then leaves both out.

After every Iteration, beside the baseline and checklist guards, `Assert-DistributableUntracked` checks again.
If HEAD now tracks `.harness/loop/` though it tracked nothing at launch (a forced add, or an exclude removed by
hand), the run stops `FAILED` (exit 4). The reason names the commit and the repair: `git rm -r --cached
.harness/loop`, commit, then rewrite or squash the commit that added it. It stops rather than warns, because
every later commit built on top makes that rewrite larger.

A repository that tracks `.harness/loop/` on purpose is left alone. The Proving Ground commits the Foreman under
test on its trial branch (`f38b808`, `36c42a9`), and an exclude line does nothing to a tracked file anyway.

### The exclude goes where git reads it, also in a worktree

Planning this ADR's Proving Ground trial in a worktree showed that `Add-GitExclude` wrote to
`git rev-parse --absolute-git-dir`, which in a worktree is `.git/worktrees/<name>/`. Git never reads an
`info/exclude` there, only the common `.git/info/exclude`; a probe file excluded that way still showed as `??`.
So in any worktree the exclude did nothing, and the older `/FOREMAN.html` exclude never worked there either.
`Add-GitExclude` now writes `git rev-parse --path-format=absolute --git-path info/exclude`, the form
`/foreman` step 0a already used. A Pester case runs the runtime inside a worktree and fails on the old code.

## Considered Options

- **Only the SKILL.md instruction, as step 0a does for `.harness/org/`** — rejected: a manual install or a
  launch of `run.ps1` without `/foreman` (every supervised toolbox relaunch) skips the skill, and the leak
  happened on exactly such relaunches. A rule enforced by a script is a rule (ADR-002).
- **A deny rule on `git add` of `.harness/loop`** — rejected: the engine stages with `git add -A`, which no
  permission pattern can tell apart from a legitimate checkpoint.
- **Let the runtime untrack the copy itself and commit the fix** — rejected: the runtime never commits
  (ADR-003 keeps history the engine's and the person's), and rewriting the offending commit needs a person's
  judgement about the branch.
- **Warn and continue** — rejected: nothing reads a warning in an Autonomous run until its end, by which time
  every later commit has to be rewritten too. This was the closest call.

## Consequences

- **Proven on the Proving Ground, 2026-12-03** (worktree on `test/runtime-copy-060` from `main` `7f5ec63`, never
  merged; the trial's first commit `ec96639` untracked `.harness/loop/`, as a `/foreman` install leaves it, and a
  fresh copy showed as `?? .harness/loop/`). Within seconds of launch `/.harness/loop/` was in the common
  `.git/info/exclude` and the copy no longer showed as untracked. The bootstrap checkpoint `7f518a6`, the build
  `5f5b2cf` and the Verifier's `a7b27ee` tracked none of its files; the distributable guard never had to stop the
  run, which ended `DONE_PARTIAL` on the Proving Ground's three stale screenshot references.
- Every launch may append two lines to `.git/info/exclude`; they are never removed, and they stay harmless if
  the repository later decides to track the copy (an exclude does not affect tracked files).
- The guard's test is HEAD's tree, not the index: a copy staged but not committed is not caught until a commit
  holds it.
- Pester covers all three cases (prevented, stopped, left alone), with a `FORCEADD:` directive in the fake
  engine for the forced add.
- **Not solved:** a branch that already carries the copy from before this change (the Proving Ground's older
  `loop/*` branches, for one) is not cleaned; only new commits are watched.
- **Open:** `.harness/org/` is excluded but not guarded after each Iteration. Nothing has committed it yet.
