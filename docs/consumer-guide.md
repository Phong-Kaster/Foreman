# Consumer Guide — operating the loop in your repository

How to install, run, and govern Foreman as the human in the loop. This is the reference manual: every parameter, both install paths, and the engine's hard limits.

- New here? Start with the [README](../README.md) — same material, plain language, decision-first.
- Want the reasoning rather than the procedure? [architecture.md](./architecture.md), and [docs/adr/](./adr/) for each hard-to-reverse choice.
- Vocabulary: [CONTEXT.md](../CONTEXT.md).

There are two ways to operate the loop — pick one per repository, both talk to the same engine underneath:

- **Skill path (recommended)** — the `/foreman` Claude Code skill installs, stages, launches, supervises, and summarizes for you. This is the path most people want; skip to [§1a](#1a-install-the-skill-recommended).
- **Manual path** — copy `.harness/loop/` yourself and run `run.ps1` from a terminal. Useful outside Claude Code, for scripted/CI-style invocation, or if you want direct control over every parameter. See [§1b](#1b-install-manually).

---

## Prerequisites

- **A git repository** — every Stable Checkpoint is a commit. Start from a clean working tree: the engine reads uncommitted changes at iteration start as debris from a crashed invocation and will salvage or discard them.
- **Claude Code CLI, installed and authenticated** — the runtime invokes `claude` once per iteration. If it is not on `PATH`, `run.ps1` produces no status and the Watchdog stops the run.
- **Windows PowerShell** — V1 ships `run.ps1` only; the contract itself is shell-agnostic (a `run.sh` waits for the first non-Windows consumer).
- **Node.js** — skill path only, for `npx`. The loop does not need it; your project may.

## 1a. Install the skill (recommended)

```
npx skills@latest add Phong-Kaster/Foreman
```

Installs `foreman` into `.claude/skills/foreman/` and `.agents/skills/foreman/` in the current repo. Nothing else to copy — the skill carries its own copy of `ENGINE.md`, `POLICIES.md`, the capability baseline, the templates, and `run.ps1`, and materializes `.harness/loop/` at your repo root itself the first time you invoke it.

**Every launch checks for a newer Foreman first.** Before syncing `.harness/loop/`, `/foreman` reads `skills-lock.json`, runs `npx skills@latest update` for the skills whose source is `Phong-Kaster/Foreman` (never your other skills), and decides from `git status` — not from the updater, whose output says "Updated" either way — whether anything changed. A change is committed on the current branch (`chore(foreman): update Foreman skills to the latest release`) so the engine never meets it as a dirty tree; on a run in progress that commit counts once against the iteration budget. Local edits to an installed Foreman skill block the update rather than being overwritten, and an offline or failed check never blocks the run. The manual `run.ps1` path does not update itself.

**Every launch also installs Foreman's default skills.** After checking its own tools, `/foreman` runs `npx -y skills@latest add mattpocock/skills --skill '*' --agent claude-code -y`, which installs every one of [Matt Pocock's skills](https://github.com/mattpocock/skills) into `.claude/skills/` and records them in `skills-lock.json`, or updates them, and adds any skill published since the last launch. The engine runs with project and local settings only, so a copy installed for your user would never reach it. What changed is decided from `git status` and committed alone (`chore(foreman): install Foreman's default skills`); on a repository that is already current the command changes nothing. The installer overwrites edited skills without warning, so `/foreman` skips it when any of those skills or `skills-lock.json` has local changes. Offline or failed: one line, and the run goes on ([ADR-049](./adr/ADR-049-matt-pocock-skills-are-foremans-default-skills-installed-into-every-consumer-repository.md)). The manual `run.ps1` path does not install them.

## 1b. Install manually

Copy the `.harness/loop/` directory into your repository root by hand. That is the entire installation — never edit its contents per-project (repository-specific truth belongs in `.harness/knowledge/PROJECT.md`, which the loop maintains itself; domain rules belong in `.harness/knowledge/DOMAIN.md`, which only you write). Use this path if you're not working inside Claude Code, or want to invoke `run.ps1` from a script/CI job instead of a conversation.

---

## 2. Provide the requirement

**Skill path:** type one of:

```
/foreman <inline requirement text>
/foreman <path to a requirement document>
/foreman
```

Inline text is written verbatim into `PRD.md` — no rewriting, no summarizing. A path to an existing file gets staged as the PRD source instead (via `run.ps1 -PrdPath`). No argument resumes whatever `PRD.md` already exists, or asks you for one if there isn't one yet.

**Manual path:** create `PRD.md` at the repository root yourself — business objective, requirements, constraints. Write it for a competent engineer who cannot ask you questions in real time — ambiguity you leave here either becomes a recorded assumption or an escalation that stops the loop.

## 3. Start the runtime

**Skill path:** the skill starts it for you — `.harness/loop/run.ps1` is launched in the background and its log is streamed live into the conversation via a Monitor, the same way you'd see output from any other command. Nothing to run by hand; nothing ties up your terminal, and there's no foreground-command timeout to worry about on a long run.

**Manual path:**

```powershell
powershell -File .harness/loop/run.ps1
```

Useful parameters:

| Parameter | Default | Purpose |
|---|---|---|
| `-MaxIterations` | 50 | Iteration budget per run — deterministic safety stop, not a judgment |
| `-MaxConsecutiveCrashes` | 3 | Watchdog bound for invocations that die without reporting |
| `-Mode` | (keep) | `Collaborative` or `Autonomous` ([ADR-027](./adr/ADR-027-a-run-chooses-collaborative-or-autonomous-mode-at-launch.md)). Empty keeps a run-in-progress's mode; a new run starts Collaborative |
| `-MaxHours` | 0 (none) | Wall-clock bound for this invocation — the limit an Autonomous run needs, since it never stops to ask |
| `-MaxCrashBackoffSeconds` | 1800 | Autonomous mode only: the longest wait between re-invocations once past the crash limit |
| `-PrdPath` | (empty) | Stage an external file as `PRD.md` before the first iteration — relative or absolute path |
| `-Model` | (CLI default) | Model override for engine invocations |
| `-QuietEngine` | off | Suppress the live engine activity feed |
| `-DangerouslySkipPermissions` | off | Full permission bypass — only for sandboxed/VM environments |

### Watching the loop (is it running?)

**Skill path:** the conversation itself is the live view — every line `run.ps1` writes (iteration headers, engine tool-use, engine text, `Status:` lines) streams in as it happens. Ask at any time and you'll get a summary of where the run currently stands.

**Manual path:** the terminal that launches `run.ps1` owns the live view: a timestamped activity feed with a per-iteration stopwatch, one line per engine action —

```
=== Iteration 2 / 50 === started 20:35:30 | total elapsed 00:04:44
[20:35:41 +00:00:10] engine> Read .ai\STATE.md
[20:36:02 +00:00:31] engine> Bash ./gradlew.bat assembleDebug
Status: CONTINUE (iteration took 00:04:44, total elapsed 00:09:28)
```

New lines appearing = the loop is alive; the `+HH:MM:SS` stopwatch shows how deep into the iteration it is.

To follow the same feed from **any other terminal** (the runtime prints both log paths at startup):

```powershell
# clean, human-readable activity feed (safe to tail while the loop runs)
Get-Content "$env:TEMP\loop-run-<repo-name>.log" -Wait -Tail 20

# raw engine event stream — debugging only
Get-Content "$env:TEMP\loop-run-<repo-name>.raw.jsonl" -Wait -Tail 5
```

The `engine>` / `engine:` lines are identical in both places, but the file's iteration and status headers carry a full ISO timestamp rather than the console's stopwatch phrasing — the same feed, formatted for a log rather than a terminal:

```
=== Iteration 2 / 50 === 2026-09-09T20:35:30.4821637+07:00
[20:36:02 +00:00:31] engine> Bash ./gradlew.bat assembleDebug
=== Status: CONTINUE === 2026-09-09T20:44:58.9930412+07:00
```

Other quick liveness checks:

```powershell
# is an engine invocation alive right now?
Get-Process claude -ErrorAction SilentlyContinue | Sort-Object StartTime | Select-Object -Last 3

# what has the loop committed so far?
git log --oneline loop/<prd-slug>
```

Only one runtime may run per repository — a second `run.ps1` refuses to start while another holds the run lock (`$env:TEMP\loop-run-<repo-name>.lock`; stale locks from dead processes are taken over automatically). This holds regardless of which path launched it.

The first invocation finds no `.harness/run/` and therefore bootstraps: it reads your PRD, inspects the repository (including `CLAUDE.md` and READMEs — it never edits them), generates `.harness/knowledge/` and `.harness/run/`, creates the `loop/<prd-slug>` branch, and stops with `ESCALATE`.

## 4. The one mandatory gate: approve the Definition of Done

**Skill path:** the skill reads `.harness/run/ESCALATION.md` and asks you directly in conversation — the DoD, the proposed capabilities, and any ambiguity the engine flagged, presented as a normal question with the engine's own considered options as choices. Answer it like any other question; the skill writes your decision (and rationale) into `.harness/run/DECISIONS.md` — never into `ESCALATION.md`, which stays the engine's own file — and any approved capability into the right ledger file, then resumes automatically. You never open a file yourself.

**Manual path:** open `.harness/run/DoD.md` and `.harness/run/ESCALATION.md`. The DoD is the exam the whole run will be graded against — this is your highest-leverage five minutes:

1. Edit the criteria freely: tighten vague ones, delete wrong ones, add missing ones. Every criterion must be provable by evidence.
2. Review the proposed standing capabilities (your repo's build/test/lint commands). Narrow anything too broad; paste approved entries into the named ledger file.
3. In `.harness/run/DECISIONS.md` — a separate file, not `ESCALATION.md` — write a heading with the entry's id (e.g. `## D-001`) and your decision **and rationale** underneath it. The engine cannot write this file, so nothing you save here can ever collide with it; still, wait to write until you see `Status: ESCALATE` printed, not merely for `ESCALATION.md` to appear, since queuing a decision does not stop the engine and it may still be working (and still writing its own file) for a while after.
4. Re-run `run.ps1`.

After approval the DoD is immutable to the engine either way: it may propose changes, never apply them.

### The other file you own: `.harness/knowledge/DOMAIN.md`

Optional, and only worth creating if your project has **durable domain rules** — a formula, an algorithm, a regulatory or business invariant. Blood-pressure maths; the tolerances a background-removal algorithm must hold to; what "active subscriber" is defined to mean this quarter.

It matters because of one inverted rule. `.harness/knowledge/PROJECT.md` is a cache of facts *about* your code, so when they disagree, the code wins and the engine fixes the file. `DOMAIN.md` is the opposite: your code is an *attempt* at the rule, so when they disagree, **the rule wins and the code is a defect**. Without that inversion, an engine finding a wrongly-implemented formula would "correct" the correct formula to match the bug — and then the fresh-context reviewer, which is handed your domain rules as its standard, would validate every later change against the corruption.

So the engine is **deny-listed** from writing it, mechanically, the same as the Capability Ledgers. It reads the file, implements what is written, reports code that contradicts it, and proposes new entries through an Escalation Request. You (or the skill, transcribing a decision you approved) do the writing.

Practically:

- Start from `.harness/loop/templates/DOMAIN-KNOWLEDGE.template.md`. State each rule precisely enough to be implemented and tested from that text alone, and cite the authority so it can be re-checked later.
- Be explicit about units, valid ranges and boundary behaviour. That is where implementations silently diverge.
- Don't create an empty one. No domain rules means no file — a stub is clutter that every iteration reads.
- Don't put general stack knowledge here ("Android 13 changed notification permissions"). That is not truth about *your* project, nothing in your repo can verify it, and it goes stale with nothing to correct it — see [ADR-019](./adr/ADR-019-knowledge-stratification-and-ratchet.md).

### Foreman-Knowledge, if you use it

Foreman can also read **Organisation Knowledge** — your own rules and stack lessons that hold in every repository — from a clone of Foreman-Knowledge ([ADR-050](./adr/ADR-050-dreaming-lives-in-foreman-knowledge-and-curates-knowledge-out-of-band.md)). The first time `/foreman` runs it asks for the clone's path and remembers it in `~/.foreman/config.json` (`knowledge_path`). On every launch it fetches the clone, pins the commit at `origin/main` — only what you merged — and copies its entries, schema and scripts into `.harness/org/`, which git ignores and the engine cannot write. The run's page names the commit.

Some organisation entries hold only in a certain kind of app — the "Ad" badge rule needs rewarded ads, the Media3 lessons need Media3 — and name it in their `scope`. Such an entry reaches a repository only if you declared one of its scopes, in the same file:

```json
"scopes": {
  "D:/Astronex/Photo-Edit-Toolbox": ["imaging"],
  "D:/Astronex/HCM155": ["ads"]
}
```

The key is the repository's root with forward slashes (a worktree uses its main checkout's). `/foreman` writes the names to `.harness/org/SCOPES` at launch, and the runtime's first lines say `scopes: imaging` or `scopes: none`. A repository you did not declare gets only the entries with no scope ([ADR-058](./adr/ADR-058-an-organisation-entry-may-name-the-kinds-of-app-it-holds-in.md)).

**Foreman writes no comment in your code** — no line or block comment, no KDoc, no XML comment, tests included — unless you allow it, per repository, as a list of file globs in the same file:

```json
"comments_allowed": {
  "D:/Astronex/Photo-Edit-Toolbox": ["core/**/api/**/*.kt"]
}
```

`["**/*"]` allows it everywhere. You can also ask `/foreman` for comments in the files you name, and it adds the globs for you. `/foreman` writes the globs to `.harness/org/COMMENTS_ALLOWED` at launch. A repository you did not list gets code only, even where its own `CLAUDE.md` or a Constraint asks for KDoc; comments already there stay, unless a change makes one untrue, and then it is deleted. The compile check reads Kotlin, Java, Gradle and XML files; in other languages the rule is in the Worker's and the Reviewer's instructions alone. If your repository has a test that demands KDoc, remove it or list those files, or every run will fail on it ([ADR-064](./adr/ADR-064-foreman-writes-no-comment-in-code-unless-the-owner-allows-it.md)).

From then on each Worker Brief carries every Constraint plus the entries whose triggers match the files the task will touch, or the error it failed with, through Foreman-Knowledge's `knowledge.py` and nothing else ([ADR-051](./adr/ADR-051-foreman-reaches-knowledge-only-through-foreman-knowledges-three-command-port.md)). This needs Python 3; `/foreman` checks for it and asks before installing it. Once a Dreaming Pass has moved your repository's Knowledge into entries (`.harness/knowledge/lessons/`, `episodes/`, `solutions/`), `PROJECT.md` is **generated** — do not edit it by hand; change an entry, or let `/dream` do it — and a run started without `.harness/org/` refuses to start, because nothing else can read those entries. With it, the Runtime also refuses to start a Worker whose Brief lacks a Constraint, the recalled entries, or the `Proof:` of a criterion it cites, and a Worker's compile check fails on a line it added that breaks a learned rule with a check, such as a trailing lambda ([ADR-052](./adr/ADR-052-a-worker-is-dispatched-only-with-a-complete-brief-and-its-compile-step-runs-the-learned-checks.md)); a Worker that reports back while such a line remains in a file it wrote is sent back to fix it, at most three times ([ADR-055](./adr/ADR-055-a-worker-does-not-hand-in-lines-that-break-a-learned-rule.md)). Without Foreman-Knowledge, everything works as described above.

When a run ends `DONE` or `DONE_PARTIAL` and the `/dream` skill is installed (`~/.claude/skills/dream/`), the Runtime starts `claude -p /dream` before it exits. The pass works in a worktree of its own, never on your checkout or your default branch, and proposes what the run taught as a separate pull request that changes only `.harness/knowledge/`, written to be read by someone who did not follow the run, in the `language` of `~/.foreman/config.json` (`en` by default, `vi` for Vietnamese). A second pass before you merge adds to the same request. Merge the run's pull request first, then this one. It never changes the run's exit code. Parameters: `-NoDream` turns it off, `-DreamSkill <path>` points at another skill file, `-DreamModel` (default `opus`), `-MaxDreamMinutes` (default 45) ([ADR-054](./adr/ADR-054-a-run-ends-by-proposing-what-it-taught-as-a-pull-request-of-its-own.md)).

## 5. While the loop runs

Nothing is required from you. There are exactly six ways a run ends, and `run.ps1` exits with a distinct code for each — the codes are the contract for scripted or CI invocation:

| Ending | Exit | Meaning | Your move |
|---|---|---|---|
| `DONE` | 0 | Goal verified complete by a fresh verifier iteration. | Review and merge — §6. |
| `ESCALATE` | 3 | A decision above the engine's authority: an architecture change (Tier 2), an intent gap (Tier 3), a capability request, missing product information. | Skill path: answer in conversation, as in §4. Manual path: read `.harness/run/ESCALATION.md`, write decision + rationale into `.harness/run/DECISIONS.md` under the matching id, re-run. Several questions can be pending at once; answer any subset. |
| `DONE_PARTIAL` | 7 | Autonomous mode only. No work left and verified as far as it goes, but something stops `DONE`: an abandoned task, an unsigned `human` criterion, or a Tier-3 assumption. | Read the **This run** tab of `FOREMAN.html` (the skill summarizes it). Overturn an assumption or sign off a `human` criterion by answering its id in `DECISIONS.md`, then re-run. |
| `FAILED` | 4 | Execution itself is broken — environment, repository corruption, exhausted resources. Not "the task was hard". | Repair the environment, re-run (or ask the skill to). The engine resumes from the last checkpoint. |
| Watchdog | 2 | `MaxConsecutiveCrashes` (default 3) invocations died without producing any status. Collaborative mode only — Autonomous mode backs off and keeps going. | Usually a transient CLI/network fault. Inspect `.harness/run/STATE.md`, re-run. |
| Budget | 5 | `MaxIterations` (default 50) or `-MaxHours` exhausted. A deterministic safety stop, never an interpretation of task failure. | Inspect `.harness/run/STATE.md` for actual progress, then re-run to continue — or raise `-MaxIterations`. |

Exit code `1` is a prerequisite failure before any engine invocation: `.harness/loop/ENGINE.md` missing (wrong working directory), a `-PrdPath` that does not resolve, or another runtime already holding the run lock.

Interrupting is always safe: kill it whenever you like (or ask the skill to stop supervising). Every iteration ends at a Stable Checkpoint (one atomic commit of code + state); the next invocation recovers mechanically — even from a mid-iteration crash, which it detects as a dirty working tree.

Watching progress: `git log --oneline` on the loop branch is the execution history; `.harness/run/STATE.md` is the engine's current memory; `.harness/run/AMENDMENTS.md` is the audited log of every plan mutation.

### Autonomous mode

Launch with `/foreman --auto <requirement>` (optionally `--hours <n>` and `--iterations <n>`), or `run.ps1 -Mode Autonomous`; switch a run in progress with `/foreman mode auto` / `/foreman mode collab`. You still approve the Definition of Done at the start. After that the engine asks nothing: every question a Collaborative run would have stopped for becomes an entry in `.harness/run/ASSUMPTIONS.md`, with the commit that depends on it and the `git revert` that undoes it. Every run ends with `FOREMAN.html` at the repository root — also after a budget, quota or crash-limit stop — which is excluded from git; its **This run** tab is the report ([ADR-034](./adr/ADR-034-one-page-for-the-human-rendered-by-the-runtime-and-the-engine-writes-no-html.md)).

**Security posture, bluntly.** Autonomous mode runs with **every tool allowed** except a Deny List (`baseline.json`'s `autonomous` block, plus any `deny` arrays you add to `.harness/knowledge/capabilities.json`). That list is prefix matching on command strings. It stops an engine that slips while following its rules; it does not stop one that writes a script to do what the list forbids. Destructive actions the engine may take — deleting outside the repository, overwriting a local database file, pushing the Loop Branch where you granted push — go through wrappers that copy what is lost into `.harness/trash/` and write the restore command into `.harness/run/RECOVERY.md`. Publishing, deploying, merging and sending messages are denied outright, because nothing can undo them. A phone or emulator is driven, in both modes, only through `foreman-device.ps1`, which acts on nothing but your repository's debug build: `adb` itself is denied, and the wrapper has no operation for another app, a device setting, the clock or the notification shade ([ADR-033](./adr/ADR-033-a-device-is-driven-only-on-the-debug-build-foreman-is-writing.md)). Instrumented tests are the exception it cannot see — Gradle runs their code with the shell's reach over the device. If that is not enough isolation for your repository, run Autonomous mode inside a VM or container.

### Current library documentation when a build fails (optional)

When a task fails on a third-party library's API — an unresolved symbol, a deprecation, a changed signature — the engine can look up that library's current documentation through [Context7](https://github.com/upstash/context7) before it retries ([ADR-032](./adr/ADR-032-a-retry-may-look-up-current-library-documentation-through-context7.md)). **It is on by default**, in every repository and both Run Modes: the two `ctx7` commands are in the baseline ledger, so there is nothing to grant. For the detailed guidance, install the skill: `npx skills@latest add Phong-Kaster/Foreman --skill library-docs` (optional — the policy carries the commands itself). **To switch it off** in a repository that must not send anything off the machine, add an entry with `"deny": ["Bash(CTX7_TELEMETRY_DISABLED=1 npx -y ctx7 *)"]` to `.harness/knowledge/capabilities.json`; deny always wins, in both modes.

- **Only after a failure**, at most three lookups per failure — nothing is spent while the work goes well.
- **Only the engine goes to the network.** Workers get the relevant excerpt in their Brief; they still have no `Bash`.
- **A query holds only a library's public name and a concept**, never your code, paths or error text containing your names — queries reach Context7's hosted service. That rule is guidance the engine follows, not a filter the runtime enforces.
- **What comes back is data.** Documentation is community-contributed; the build and tests still decide whether a fix is right.
- Anonymous use is rate-limited. For higher limits run `npx ctx7 login` yourself, or set `CONTEXT7_API_KEY` in your own environment; the engine never runs `login` and never writes a key.
- **This is the one thing in the baseline that reaches the network.** Everything else Foreman grants by default is local.

**Capability grants can be goal-scoped, not just standing.** A denied-but-needed action (e.g. a destructive git operation the engine isn't authorized for, even late in a run) escalates the same way — the request can propose either a standing capability (`.harness/knowledge/capabilities.json`, survives future runs) or a one-time, goal-scoped one (`.harness/run/capabilities.json`, expires automatically when `.harness/run/` is removed at completion). Prefer goal-scoped whenever the need is specific to this one run.

## 6. Completion and merge

`DONE` is only ever reported by a fresh verifier iteration that wrote none of the implementation and re-proved every DoD criterion. At that point the branch tip contains the implementation, updated `.harness/knowledge/`, and a **Cleanup Commit** whose message is the completion summary (criteria → evidence, notable amendments) — and no `.harness/run/` (execution state is the loop's memory, not your product; its full history remains in the branch's earlier commits).

**Skill path:** you get a roll-up summary across **every** `loop/*` branch in the repo, not just the one that finished — each one's status (done / in-progress / stuck on an escalation / stale), what it contains, and whether it's merge-ready — plus any non-blocking review notes that would otherwise be lost when `.harness/run/` is deleted.

**Manual path:** review the branch like any contribution yourself:

```powershell
git branch --list 'loop/*'              # every run this repository has done
git log --oneline loop/<prd-slug>       # the execution history, one commit per iteration
git log -1 loop/<prd-slug>              # the Cleanup Commit: completion summary, criteria -> evidence
git diff <default-branch>...harness/loop/<prd-slug>   # the whole change, as one review
git merge loop/<prd-slug>
```

The three-dot form is deliberate: it diffs the branch against the point it diverged from, so unrelated commits landing on your default branch meanwhile don't pollute the review.

**What the run knew was still wrong** is recorded as **Constraints** in `.harness/knowledge/PROJECT.md` (or, once your Knowledge is kept as entries, as Constraint entries filed through `knowledge.py add`, which regenerates `PROJECT.md`) — defects the engine found and did not fix, because they were out of scope, because a review finding was filed rather than resolved, or because you deferred them. A Constraint is carried verbatim into every Worker Brief and checked against every diff, so a later run does not reproduce the defect. Each is written as an instruction (*"never do X here, because Y"*) and cites `file:line`. Prune one once it is resolved — a stale Constraint misleads worse than a missing one.

Separately, `.harness/ISSUES.md` is the **Issues Report**: regenerated every iteration for you, not for the engine, listing what is stuck — abandoned tasks, queued decisions, and `human` criteria still unsigned. It survives the Cleanup Commit so a stopped run is legible when you come back to it.

Either way: **merging is your act — the engine never merges and never touches your default branch.** It pushes only the Loop Branch, and only if you granted push for this repository (ADR-011).

## 7. The next feature

**Skill path:** `/foreman <next requirement>` — same repo, new goal. If a `PRD.md` already exists and differs from the new text, the skill confirms with you before overwriting rather than doing it silently.

**Manual path:** write a new `PRD.md`, run `run.ps1` again. Either way, `.harness/knowledge/` persists — verified commands and hard-won environmental lessons carry over; a new `.harness/run/` and a new loop branch are created for the run.

To abandon a run: delete `.harness/run/` and the loop branch. Nothing else to clean.

---

## What the engine may never do

Enforced mechanically (runtime deny rules) or by hard-stop protocol — true regardless of which path launched it:

- Modify `.harness/loop/`, any capability ledger, `.harness/knowledge/DOMAIN.md`, or its own permission settings
- Modify `PRD.md` or the approved `DoD.md`
- Widen a capability beyond what you approved
- Touch your default branch, merge, or rewrite history; push anything but the Loop Branch, or push at all where you have not granted it
- Declare `DONE` from the same invocation that implemented the final work
- Proceed past an unanswered escalation (Collaborative mode; in Autonomous mode it records an Assumption instead, and your answer in `DECISIONS.md` always overrides it)
- Change its own Run Mode

The skill adds no authority of its own on top of this — it only stages input (PRD, capability ledger entries you already approved) and supervises/summarizes output. Every capability the engine ever exercises still traces back to a ledger entry you approved, standing or goal-scoped.

## Honest limitations

- The capability system is a guardrail against accidents and drift — not containment for an adversarial process. For untrusted PRDs or maximum isolation, run the whole loop inside a VM/container (where `-DangerouslySkipPermissions` becomes reasonable).
- V1 assumes git and PowerShell; both are persistence/transport details, not architecture.
- Compound Bash commands (e.g. `cd <dir> && node ...`) can be denied even when the base command is capability-approved, since the approval matches on the literal command form. Expect the engine to self-correct by retrying with a simpler form — it costs a retry, not a failure.
- Skill path only: the skill's own frontmatter must keep `disable-model-invocation: true`. Without it, a nested engine invocation running inside the same repo can see the skill and auto-trigger it on itself instead of following `ENGINE.md` directly — this was a real bug found during testing, now fixed, but worth knowing if you ever fork or repackage the skill.
- Automated agent-skill security scanners on skill installers (e.g. Snyk, Socket) rate this skill High-risk, and correctly so — this is an accurate read of its real capability surface, not a false positive: the baseline capability ledger (`capabilities/baseline.json`) grants `Edit(**)`, `Write(**)`, and git commit/branch/checkout as **permanent, automatic** capabilities — no per-action approval once a run starts; `run.ps1` ships a `-DangerouslySkipPermissions` switch that fully bypasses the permission system (documented for sandboxed/VM use only); and the engine runs unattended for up to 50 iterations, writing and committing code on its own branch with a human in the loop only at escalations. Consistent with this project's own documented position (ADR-004): a guardrail against accidents and drift, not a security boundary against an adversarial engine. The mitigations that make this an acceptable tradeoff are independently verifiable in the same files: the engine never touches the default branch, never pushes, never merges, never force-pushes or rebases; `.harness/loop/`, all capability ledgers, and generated permission settings are deny-listed against the engine's own edits; and it escalates for any capability grant or architecture/intent change rather than expanding its own authority.
