# Foreman

**You say what you want. A robot builds it while you go do something else. You check the result at the end.**

That is the whole idea. The rest of this page explains it slowly — small words first, precise words second.

> Human owns intent. The loop owns execution.
> The agent forgets. The repository doesn't.
> The engine requests. The human decides. The runtime enforces.

📖 **Prefer to read this as a web page?** [**phong-kaster.github.io/Foreman**](https://phong-kaster.github.io/Foreman/) — the same content, bilingual (English / Tiếng Việt), as seven pages with the table of contents on the left, the page's outline on the right and previous / next at the bottom. This README stays the source of truth.

## Contents

- [1. What is it?](#1-what-is-it)
  - [Explain it like I'm five](#explain-it-like-im-five)
  - [Now the grown-up version](#now-the-grown-up-version)
- [2. How to use it](#2-how-to-use-it)
  - [Before you start](#before-you-start)
  - [Install once per repository](#install-once-per-repository)
  - [Then start a run](#then-start-a-run)
  - [Choosing a mode: collaborative or autonomous](#choosing-a-mode-collaborative-or-autonomous)
  - [What happens next](#what-happens-next)
  - [Watching it work](#watching-it-work)
  - [When it stops — and what to do](#when-it-stops--and-what-to-do)
  - [Reviewing and merging](#reviewing-and-merging)
  - [A real run (not a hypothetical)](#a-real-run-not-a-hypothetical)
  - [When *not* to use it](#when-not-to-use-it)
- [3. How this repo applies loop engineering](#3-how-this-repo-applies-loop-engineering)
  - [a) The forgetful builder with a notebook](#a-the-forgetful-builder-with-a-notebook)
  - [b) A timer that knows five words](#b-a-timer-that-knows-five-words)
  - [c) The exam you write, and they can't touch](#c-the-exam-you-write-and-they-cant-touch)
  - [d) Three different minds](#d-three-different-minds)
  - [e) A keyring where every key has a note on it](#e-a-keyring-where-every-key-has-a-note-on-it)
  - [And everything leaves a paper trail](#and-everything-leaves-a-paper-trail)
  - [Word swaps](#word-swaps)
- [4. How Foreman works, in detail](#4-how-foreman-works-in-detail)
  - [4.1 Two processes: a dumb loop, and a fresh mind every cycle](#41-two-processes-a-dumb-loop-and-a-fresh-mind-every-cycle)
  - [4.2 The life of a run](#42-the-life-of-a-run)
  - [4.3 One Iteration, step by step](#43-one-iteration-step-by-step)
  - [4.4 The roles](#44-the-roles)
  - [4.5 Which model, when, and why](#45-which-model-when-and-why)
  - [4.6 What is enforced by code, not by asking](#46-what-is-enforced-by-code-not-by-asking)
  - [4.7 Where the tokens go](#47-where-the-tokens-go)
  - [4.8 The files a run writes](#48-the-files-a-run-writes)
- [What's in this repo](#whats-in-this-repo)
  - [What appears in *your* repo when you use it](#what-appears-in-your-repo-when-you-use-it)
- [What Foreman depends on](#what-foreman-depends-on)
  - [Foreman's own tools](#foremans-own-tools)
  - [Libraries Foreman adds to your repository](#libraries-foreman-adds-to-your-repository)
  - [Skills Foreman installs into your repository](#skills-foreman-installs-into-your-repository)
- [Status](#status)

---

## 1. What is it?

### Explain it like I'm five

Imagine you hire a builder with one very strange problem: **every morning, they forget everything.**

No memory of yesterday. None. Most people would say that builder is useless. This project makes them genuinely good, using three rules.

**Rule 1 — Write everything down.**
Before the builder is allowed to stop, they must write in a notebook that stays on the desk: what I did, what I learned, what's next. Next morning a brand-new builder reads the notebook and carries on. The notebook is the repository. That's why forgetting stops being a problem.

**Rule 2 — *You* decide what "finished" means.**
On day one the builder writes a checklist: *"when this is done, the app will do X, Y and Z — and here is how you can check each one."* **You read that checklist and approve it.** After that the builder may never change it. It's their exam, and nobody gets to rewrite their own exam.

**Rule 3 — The builder is not allowed to say "I'm done."**
When the work looks finished, a *different* builder — one who wrote none of it — walks in, re-tests every item on your checklist from scratch, and only *that* builder may say "done."

And one more, about keys:

**Rule 4 — Keys are borrowed, not owned.**
The builder starts with keys to the safe stuff only (read files, save work locally). If they need a key to something riskier — deleting things, reaching the internet, running your build tools — they must **ask you**, and say why, for what, and for how long. Most keys expire on their own when the job ends. The builder can never cut themselves a new key.

That's Foreman. Rule 1 is why it can run for hours with nobody watching. Rule 2 is why it builds the *right* thing. Rule 3 is why "done" actually means done. Rule 4 is why you can walk away without worrying.

### Now the grown-up version

Foreman is an **agent harness for Claude Code**. It does no reasoning of its own — Claude Code does — and wraps it in what a long, unattended run needs: a loop, permissions the human approved, a review and verification step, and a memory that outlives each session. You hand it a requirement; Claude Code, held by that harness, plans, implements, builds, tests, reviews and verifies until the feature is provably finished, stopping only at genuine decision points. It's two pieces:

| Piece | What it is | Where |
|---|---|---|
| **The skill** (`/foreman`) | Your on-ramp. Installs the runtime, saves your requirement as `PRD.md`, launches the engine in the background, streams its work into your chat, and turns every decision point into a normal question. | `skills/engineering/foreman/` |
| **The engine + runtime** | The actual loop. A deliberately dumb PowerShell script (`run.ps1`) that re-runs Claude Code over and over, reads back **one word** each time (`CONTINUE` / `DONE` / `ESCALATE` / `FAILED`, plus `DONE_PARTIAL` in Autonomous mode), and reacts mechanically. All the thinking lives in `ENGINE.md`, a spec injected as the AI's system prompt — never in the script. | `.harness/loop/` |

```mermaid
flowchart LR
  A["(1) You write the requirement<br/>/foreman + a description → PRD.md"]:::you
  B["(2) The /foreman skill<br/>installs the runtime,<br/>starts the engine"]:::code
  subgraph L["(3) The loop, until done"]
    R["run.ps1<br/>script, no AI"]:::code
    C["claude -p<br/>one fresh process"]:::ai
    R -->|starts| C
    C -->|one status word,<br/>one commit| R
  end
  D["(4) Branch loop/your-feature<br/>code, tests, evidence"]
  E["(5) You review and merge<br/>the engine never merges"]:::you
  A --> B --> L --> D --> E
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*The big picture: from your requirement to a branch you merge.* Colour says who acts: amber is you, grey a script, blue the orchestrating AI, green a Worker, violet a checker.

**In one line:** You touch only the two ends: write the requirement, merge the result. Everything in between runs by itself.

**How to read it.** The numbers match the numbers in the diagram.

1. You type `/foreman` with a plain description. Your exact words are saved as `PRD.md`; nothing rewrites them.
2. The skill installs the runtime into your repository and starts the engine in the background, so your terminal stays free.
3. The loop is two things taking turns: `run.ps1` (a script, no AI) starts `claude -p` (the AI). The AI does one cycle and hands back one status word. It repeats until done. Every cycle ends in a commit, so stopping at any moment is safe.
4. The result is one git branch, `loop/`: the code, the tests, and a final commit listing every criterion with its evidence.
5. Merging is always yours. The engine never merges and never touches your default branch.

Day to day you only touch the skill. It exists precisely so you never have to open `.harness/loop/` yourself.

**What you get at the end:** one local git branch (`loop/<your-feature>`) holding the code, the tests, and a final commit message listing every checklist item with the evidence that proves it. Nothing merged, and nothing pushed unless you granted push for this repository — and then only its own `loop/` branch. Merging is always yours.

---

## 2. How to use it

### Before you start

Four things need to be true, or the first run fails on the doorstep:

| You need | Why |
|---|---|
| **A git repository with at least one commit** | Every save point is a commit, and the run branches from your current commit — a repository with none refuses to start. Start from a clean working tree — the engine treats leftover uncommitted changes as debris from a crash. |
| **Claude Code CLI, logged in** | The loop calls `claude` once per cycle. If `claude` isn't on your `PATH`, nothing happens. |
| **Windows PowerShell** | V1 ships `run.ps1` only. A `run.sh` waits for the first non-Windows user. |
| **Node.js** | Required. `npx` runs the installer, the self-update before every launch, and the engine's library-documentation lookups (Context7). |

### Install once per repository

```
npx skills@latest add Phong-Kaster/Foreman
```

That drops the `foreman` skill into `.claude/skills/foreman/` (and `.agents/skills/foreman/`) and records it in `skills-lock.json` — the same way you'd install any shared Claude Code skill. Nothing else to copy by hand.

**It keeps itself up to date.** Every time you start a run with `/foreman`, it first checks whether a newer Foreman has been released and, if so, updates its own skills (only Foreman's — never your other skills) and commits that update, before the run begins. No network, or the check fails? It carries on with the version you have and tells you. If you have edited the installed skill it skips the update, and on a run already in progress the update commit lands on the run's branch and uses one of its cycles.

**It brings its default skills.** On the same launch it installs, or updates, every one of [Matt Pocock's skills](https://github.com/mattpocock/skills) into your repository at project level, so the engine can use them, and commits them the same way. A skill you have edited is left alone ([ADR-049](./docs/adr/ADR-049-matt-pocock-skills-are-foremans-default-skills-installed-into-every-consumer-repository.md)).

**It reads your organisation's Knowledge, if you keep one.** Before anything else, `/foreman` looks for your clone of Foreman-Knowledge — the repository of rules and stack lessons that hold in every project — asking for its path the first time and remembering it in `~/.foreman/config.json`. It pins the commit on its `main` into `.harness/org/`, which git ignores, and every Brief then gets its Constraints and the entries that match the task's files through Foreman-Knowledge's `knowledge.py` and nothing else; once your repository's Knowledge is kept as entries, `PROJECT.md` is generated from them. No Foreman-Knowledge, or no Python 3? Everything works as before ([ADR-051](./docs/adr/ADR-051-foreman-reaches-knowledge-only-through-foreman-knowledges-three-command-port.md)). With it, two checks keep that Knowledge from being skipped: a hook completes every Worker's Brief before the Worker starts, running the recall itself over the Brief's files, its `Topics:` and the last failure, and adding any Constraint or cited criterion's `Proof:` line it lacks, and the Worker's compile check also runs every learned rule that has a check on the lines it added, so a broken rule is fixed before review ([ADR-052](./docs/adr/ADR-052-a-worker-is-dispatched-only-with-a-complete-brief-and-its-compile-step-runs-the-learned-checks.md)). A repository's lessons can be kept by topic, a short rule with its cases, so a Brief carries the rule itself rather than a title the Worker would have to open ([ADR-062](./docs/adr/ADR-062-knowledge-is-kept-by-topic-a-lesson-states-only-its-rule-and-the-runtime-recalls-it-for-every-worker.md)). An entry that holds only in one kind of app — ads, image editing, Media3 — names a scope, and reaches only the repositories you declared with it under `scopes` in the same `~/.foreman/config.json`; a repository you did not declare gets only the entries with no scope ([ADR-058](./docs/adr/ADR-058-an-organisation-entry-may-name-the-kinds-of-app-it-holds-in.md)).

> **Don't want the installer?** `.harness/loop/` is a self-contained folder. Copy it into any repo's root and run `powershell .harness/loop/run.ps1` from a terminal. Full instructions: [docs/consumer-guide.md](./docs/consumer-guide.md).

### Then start a run

```
/foreman <describe what you want, in plain text>
/foreman <path to a requirements document>
/foreman
```

- **Plain text** — `/foreman add a dark mode toggle to Settings that persists via DataStore`. Your words are saved into `PRD.md` **exactly as you typed them**. Nothing rewritten, nothing summarized.
- **A file path** — `/foreman C:\reqs\dark-mode.md`. That document becomes the requirement instead.
- **Nothing at all** — continues with whatever `PRD.md` is already there. (First run in a fresh repo? It'll ask you for one.)

### Choosing a mode: collaborative or autonomous

A run is in one of two modes ([ADR-027](./docs/adr/ADR-027-a-run-chooses-collaborative-or-autonomous-mode-at-launch.md)):

- **Collaborative** (the default) — important decisions wait for you. It queues them and keeps working on everything they don't block; when nothing else can proceed, it stops and asks them as one batch.
- **Autonomous** — it asks only at the start (approving the checklist), makes every other decision itself, and at the end gives you one HTML report of everything it decided and did.

```
/foreman --auto add a settings screen
/foreman --collab add a settings screen
/foreman mode auto
/foreman mode collab
/foreman mode
```

| Command | What it does |
|---|---|
| `/foreman --auto <requirement>` | Starts a new run in Autonomous mode. The flag is stripped; everything after it is your requirement, as normal. |
| `/foreman --collab <requirement>` | Starts a new run in Collaborative mode. Same as no flag on a new run, but explicit. |
| `/foreman mode auto` | Switches a run **already in progress** to Autonomous. It takes effect at the next cycle; the one running now finishes in the old mode, and the log prints `mode switched: Collaborative -> Autonomous`. |
| `/foreman mode collab` | Switches a run in progress back to Collaborative. Decisions already made stay made; only new questions will stop for you again. |
| `/foreman mode` | Tells you the current mode and whether a run is in progress. |
| `/foreman --auto --hours 12 --iterations 300 <requirement>` | Autonomous, with budgets. An Autonomous run never stops to ask, so these are what end it early: `--hours` is a wall-clock limit, `--iterations` replaces the default 50 cycles. |

Worth knowing:

- **No flag on a new run means Collaborative.** A new run never inherits the previous run's mode. Without a flag, a run already in progress keeps its mode.
- **`mode auto` needs a run in progress.** With nothing to switch, it refuses and tells you to start with `--auto` instead.
- **You can also switch when it stops to ask.** When a Collaborative run stops with questions, one of your choices is "switch to Autonomous and let the engine decide the rest". Approving the checklist is never covered by that choice. You always approve what "done" means yourself, in both modes.
- **What you get at the end of an Autonomous run:** the **This run** tab of `FOREMAN.html` at the repository root, which the skill also summarizes in chat. It lists every decision the engine made alone (each with the `git revert` that undoes it), every destructive action it took (each with a restore command), what's unfinished, and the checks only a person can do. It's written on every ending, including when a budget runs out, and git never sees it.
- **Destructive actions are recoverable, not forbidden.** In Autonomous mode, deleting outside the repo, overwriting a local database file or pushing the Loop Branch (only if you granted push) goes through a wrapper that saves what would be lost — a copy in `.harness/trash/`, or for a push the branch's previous position — and records the restore command in `RECOVERY.md`. Publishing, deploying, merging and sending messages stay forbidden, because nothing can undo them.
- **On a phone or emulator, Foreman drives the device with Android CLI, in both modes.** When a check needs the app running, the final Verifier writes a **Journey** (plain-English steps, saved as `journeys/<criterion>.xml` in your repository) and runs it on the device, on an emulator it starts from an AVD your repository made (never another project's), then hands you the step-by-step report to sign. Every `android` command is allowed except the three that change what the whole machine shares — stopping or removing an emulator, removing or updating SDK packages, updating the CLI itself. Of raw `adb` only `adb devices` and `adb shell input` run; installing, clearing and permission changes go through a wrapper that acts only on your debug build ([ADR-033](./docs/adr/ADR-033-a-device-is-driven-only-on-the-debug-build-foreman-is-writing.md), [ADR-048](./docs/adr/ADR-048-the-engine-uses-android-cli-in-full-but-three-machine-wide-commands-and-the-verifier-drives-devices-with-journeys.md)).
- **The engine can't change its own mode.** The mode lives in `.git/foreman-mode`, outside your working tree, and the engine is denied write access to it. Only you, through `/foreman`, can switch it.

> **Be clear-eyed about Autonomous mode.** It runs with every tool Foreman enables allowed, except what a deny list blocks, and with no MCP servers. That list matches command prefixes: it stops an engine that slips, not one that works around it. It has had only a few real long runs so far, on Kanso from 2026-10-05 ([ADR-037](./docs/adr/ADR-037-the-engine-inherits-nothing-touches-nothing-shared-and-cannot-make-a-check-disappear.md)). For anything you can't afford to have touched, run it inside a VM or container. Details: [consumer guide](./docs/consumer-guide.md) and [ADR-027](./docs/adr/ADR-027-a-run-chooses-collaborative-or-autonomous-mode-at-launch.md).

### What happens next

```mermaid
flowchart TD
  S1["Step 1: It looks around<br/>reads the requirement, surveys the repo, creates a branch"]:::ai
  S2["Step 2: You approve the checklist, the DoD<br/>the only stop that always happens"]:::you
  S3["Step 3: It works in cycles<br/>build, test, review: go do something else"]:::ai
  Q{"Blocked on a decision<br/>only you can make?"}
  S4["Step 4: You answer in chat<br/>Autonomous mode never asks"]:::you
  S5["Step 5: A fresh mind proves it is finished<br/>the Verifier re-checks every criterion"]:::chk
  S6["Step 6: You sign the checks only a person can make"]:::you
  S7["Step 7: You merge, then the Dreaming pull request"]:::you
  S1 --> S2 --> S3 --> Q
  Q -->|yes| S4 --> S3
  Q -->|no, every criterion looks met| S5 --> S6 --> S7
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*A run from your side.* Colour says who acts: amber is you, grey a script, blue the orchestrating AI, green a Worker, violet a checker.

**In one line:** You act only in the amber boxes, and only steps 2 and 7 always need you.

**How to read it.** The numbers match the numbers in the diagram.

1. Read top down, in time order. Step 1 is the AI on its own: it reads the requirement, works out the repo's language and build tool, and creates its own branch.
2. Step 2 matters most. The checklist (Definition of Done) is what "done" means. Once you approve it, the AI may not change it. Five careful minutes here stop it building the wrong thing for three hours.
3. Step 3 repeats many times, each a cycle of at most 90 minutes. You don't need to watch.
4. Step 4 happens only when the AI meets a decision above its authority (an architecture change, an ambiguous requirement, a new permission) and nothing else can proceed. The question arrives in chat, with options to pick from.
5. Step 5 is done by a different AI that wrote none of the code, so "done" is never self-graded.
6. Step 6 exists only when the checklist has an item a machine cannot check, such as whether a screen looks right. The AI prepares the steps; you look and sign.
7. Step 7: you merge the branch. A separate pull request then carries only the lessons this run learned, for the next one.


1. **It looks around.** Reads your requirement, inspects the repo (language, build tool, conventions), creates a branch, and writes down what it worked out.
2. **It asks you the one important question.** *"Here's my checklist of what 'done' means — approve it? And may I have permission to run your build and test commands?"* (In Autonomous mode it asks only for the checklist.) The checklist also lists what it plans to **delete**: screens, permissions and libraries your requirement makes unnecessary, such as a starter template's demo screens ([ADR-028](./docs/adr/ADR-028-the-definition-of-done-names-what-the-prd-makes-unnecessary.md)). This is the **only** stop that always happens. Read the checklist properly. Five minutes here is the highest-value five minutes of the whole run — it's what stops the robot from confidently building the wrong thing for three hours. Everything it asks you lands on one page, `FOREMAN.html`, which opens in your browser: the **Needs you** tab holds the question, the **Definition of Done** tab holds the checklist — every criterion one plain sentence you can read without knowing the code, with how the engine will check it folded underneath ([ADR-035](./docs/adr/ADR-035-a-dod-criterion-is-written-twice-once-for-the-person-and-once-for-the-engine.md)), numbered and grouped by category (behaviour, permissions the app asks for, background work and notifications, appearance, data, build), with the checklists of earlier runs below it, newest first — and two more tabs hold this run's report and the engine's suggestions ([ADR-034](./docs/adr/ADR-034-one-page-for-the-human-rendered-by-the-runtime-and-the-engine-writes-no-html.md)). To change a criterion, edit `.harness/run/DoD.md` itself; the page is rebuilt from it after every cycle. Reopen it any time with `powershell -NoProfile -File .harness/loop/run.ps1 -Page`.
3. **It works, and you watch — or don't.** Every line the engine writes streams into your chat: which files it's touching, which commands it's running, whether tests passed. Go make coffee. It never ties up your terminal.
4. **It interrupts you only for real reasons.** Anything above its pay grade — change the architecture? the requirement is ambiguous? needs a risky key? — is queued while it keeps working on everything else, and reaches you as a normal chat question when nothing else can proceed, with the engine's own suggested options as your choices. You answer in chat; it records your answer and carries on. You never open a file to reply.
5. **It proves it's finished.** A fresh run that wrote none of the code re-proves every item a command can check and drives the ones a person must look at. Once you have signed those, it wipes its scratch notes off the branch tip and reports `DONE`.
6. **You get a summary of every branch** — not just this one. What's mergeable, what's still going, what's stuck waiting on you.
7. **You merge.** Always you. The engine never merges and never touches your default branch. It pushes only its own branch, and only if you allowed that for the repo.

```mermaid
flowchart LR
  E["(1) The engine writes notes<br/>DoD.md, ESCALATION.md, STATE.md<br/>in .harness/run/"]:::ai
  R["(2) The Runtime renders FOREMAN.html<br/>after every cycle<br/>the engine writes no HTML"]:::code
  P["(3) FOREMAN.html, never committed<br/>tabs: Needs you · Definition of Done<br/>This run · Suggestions"]
  Y["(4) You answer in chat<br/>pick an option, say why"]:::you
  D["(5) /foreman writes DECISIONS.md<br/>the engine is denied writing it"]:::code
  E --> R --> P --> Y --> D
  D -.->|the next cycle reads it and carries on| E
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*FOREMAN.html: the one page you open, and where your answer goes.* Colour says who acts: amber is you, grey a script, blue the orchestrating AI, green a Worker, violet a checker. Solid arrows lead to the next step; dashed arrows go back.

**In one line:** You never open a file to reply: read on FOREMAN.html, answer in chat.

**How to read it.** The numbers match the numbers in the diagram.

1. While it works, the engine writes only Markdown files in `.harness/run/`: the checklist (`DoD.md`), its questions for you (`ESCALATION.md`), its progress (`STATE.md`).
2. After every cycle the Runtime (a script) reads those files and rebuilds `FOREMAN.html` at the repository root. The AI writes no HTML, so the page always matches the files.
3. The page has four tabs: **Needs you** (questions waiting), **Definition of Done** (the checklist, each criterion one plain sentence), **This run** (the run's report), **Suggestions** (the engine's proposals). It is never committed.
4. You answer right in chat, picking one of the engine's options and saying why. Your reason is stored with the decision.
5. `/foreman` writes the answer into `DECISIONS.md`. The engine is denied writing that file, so it can never answer for you. The dashed line: the next cycle reads it, applies your answer and carries on.

### Watching it work

The chat is the live view, but everything also lands in a log file on disk. `run.ps1` prints the exact path when it starts — it's `%TEMP%\loop-run-<your-repo-folder-name>.log`. Follow it from any other terminal:

```powershell
Get-Content "$env:TEMP\loop-run-<your-repo-folder-name>.log" -Wait -Tail 20
```

What you'll see — one line per action, each stamped with a stopwatch showing how deep into the current cycle it is:

```
=== Iteration 2 / 50 === 2026-09-09T20:35:30.4821637+07:00 | mode Collaborative
iteration tier: fast -> sonnet
[20:35:41 +00:00:10] engine> Read .harness\run\RESUME.md
[20:36:02 +00:00:31] engine> Bash ./gradlew.bat assembleDebug
[20:39:14 +00:03:43] engine: Build succeeded. Running the test suite next.
[20:44:58 +00:09:27] engine invocation finished (success)
=== Status: CONTINUE === 2026-09-09T20:44:58.9930412+07:00
```

New lines appearing = it's alive. The log opens with `=== Runner started: PID n ===` and its last line is always `=== Runner exit: <how it ended> ===`: a log that stops without that line, while the PID is gone, means the runner was killed from outside, not that it is still waiting ([ADR-059](docs/adr/ADR-059-a-run-does-not-lose-work-or-go-silent-at-the-edge-of-a-bound.md)). The console it was launched from shows the same feed with friendlier headers — `started 20:35:30 | total elapsed 00:04:44` in place of the raw timestamps — and there's a `.raw.jsonl` beside the log holding the unfiltered event stream, for when something is genuinely weird.

**You can kill it at any time.** Close the terminal, stop the skill, reboot — it's safe. Every cycle ends at a commit, so the next run picks up from the last one. If it died *mid*-cycle, the next run notices the dirty working tree and either salvages the work or throws it away — it never builds on top of unverified debris.

**Only one loop per repository.** A second one refuses to start while the first holds the lock. Two engines committing to the same branch would corrupt the run.

### When it stops — and what to do

Seven ways a run ends. Only the first two need anything from you:

| It stopped with | Meaning | What you do |
|---|---|---|
| `ESCALATE` (3) | A decision above its authority: approve the checklist, resolve an ambiguous requirement, grant a permission, or approve an architecture change. | Answer the question. That's it — the skill records your answer and restarts it. |
| `FAILED` (4) | Execution itself is broken: build tool missing, disk full, repo corrupted. Not "the task was hard". A Claude Code executable that vanishes for a moment while it updates itself is waited for first, three times. | Fix the environment, then start it again. It resumes from the last commit. |
| `DONE` (0) | A fresh verifier re-proved every item a command can check, and every item a person must check is signed. | Review and merge (below), then the Dreaming pull request. |
| `DONE_PARTIAL` (7) | Autonomous mode only. Nothing left it can do and everything provable is re-proved, but something blocks "done": a task it gave up on, a check only a person can do, or a decision that changed what the requirement means. | Read the **This run** tab of `FOREMAN.html`. Overturn a decision or tick off a check by answering in chat, then continue. |
| Watchdog (2) | The AI died without reporting, 3 times in a row. In Autonomous mode it doesn't stop; it waits longer and tries again. | Usually a transient CLI or network problem. Start it again. |
| Budget (5) | Hit the 50-cycle ceiling, or the `--hours` limit. | Not a verdict on the work — a deterministic stop. Check `.harness/run/STATE.md` to see where it got to, then continue with a larger budget (`/foreman --iterations <n>`): the cycle count carries across restarts, the `--hours` clock starts again. |
| Quota (6) | Usage reached the quota ceiling (90% of a window by default, `-QuotaStopPercent`) or the hard limit, and it could not wait for the window to reset, or had already waited six times. | Start it again after the reset. It resumes from the last commit. |

Exit 1 means it refused to start: git is not installed, the repository has no commit yet, another loop holds its lock, or a file it needs is missing.

**What makes a good answer when it asks:** you may always **narrow** a request — tighten a vague checklist item, cut the permission down to a single command, say "console output, not a desktop notification". You can't accidentally widen anything; the engine can only ever get less than it asked for. And say *why* — your reason gets recorded in the audit trail alongside the decision, which is what makes the branch readable in three months.

### Reviewing and merging

When it reports `DONE`, the branch tip holds the code, the tests, updated `.harness/knowledge/`, and **no scratch notes** — those were stripped in the final commit, whose message is the completion summary.

```powershell
git branch --list 'loop/*'              # every run this repo has ever done
git log --oneline loop/<prd-slug>       # the execution history, cycle by cycle
git log -1 loop/<prd-slug>              # the completion summary: criteria -> evidence
git diff main...loop/<prd-slug>        # everything it changed, as one review
git merge loop/<prd-slug>               # your call, your hands
```

**A second pull request: what the run taught.** If you use Foreman-Knowledge's `/dream` skill, a run that
ends `DONE` or `DONE_PARTIAL` starts a Dreaming Pass before it exits. It reads the run's sessions and opens
a separate pull request that changes only `.harness/knowledge/`: each new, changed or retired lesson with
why it is proposed, the rule as a Worker will read it, when a Worker is reminded of it, and whether a
script checks it, plus the run's first-attempt rate and why tasks needed another attempt. A change to a rule
you wrote is shown first, with its difference. Merge the run's pull request first, then this one: the next
run is briefed with what you merged. Delete a file on its branch to refuse one lesson; close it to refuse
all. It never changes how the run ended, and `-NoDream` turns it off ([ADR-054](./docs/adr/ADR-054-a-run-ends-by-proposing-what-it-taught-as-a-pull-request-of-its-own.md)).

- **Next feature:** `/foreman <the next requirement>` in the same repo. A new branch and new scratch notes get created, but `.harness/knowledge/` carries over — the build commands and environment quirks it learned the hard way are paid for once, not once per feature.
- **Abandoning a run:** delete `.harness/run/` and delete the branch. Nothing else to clean up. The engine never touched your default branch; the only commit `/foreman` itself may add there is its own skill-update commit.

Full operating manual — every `run.ps1` parameter, the manual (non-skill) path, and the engine's hard limits: [docs/consumer-guide.md](./docs/consumer-guide.md).

### A real run (not a hypothetical)

`/foreman write a hello world notification`, in an empty scratch repo, on an early version (July 2026) — the cleanup permission it asked for is now standing, so that second question no longer comes up:

- **It set up:** confirmed Node was installed, created the branch `loop/hello-world-notification`, wrote its plan and its checklist.
- **It asked two questions.** First: *"approve this checklist — and by 'notification' did you mean printing to the console (my recommendation, no dependencies) or a real desktop pop-up (needs a new permission)? Also, may I run `node`?"* Answered in chat. Later: *"final checks passed. May I have a one-time permission to delete my scratch folder for the cleanup commit?"* Granted — and it expired the moment it was used.
- **It built:** `src/notify.js`, `test/notify.test.js`, updated README. Build and tests green. A separate reviewer sub-agent — given only the diff, the task and the checklist, *never* the reasoning behind the code — raised two minor notes and nothing serious.
- **Result:** one merge-ready branch, 6 commits, two questions asked, zero files opened by hand.

### When *not* to use it

The cost per cycle is roughly fixed; the benefit grows with the size of the job. So:

| Your task | Use |
|---|---|
| A small fix, one file, something you'd finish in one sitting | A normal chat session — the loop's overhead will just feel slow |
| A real feature you'd otherwise babysit prompt-by-prompt for hours | **The loop** — the overhead disappears into the size of the job |
| Anything you want running overnight, or while you do other work | **The loop** — that's exactly what it's for |

Don't judge it by a hello-world. Judge it by whether it got a real feature right while you weren't looking.

---

## 3. How this repo applies loop engineering

**Loop engineering** (a concept from Addy Osmani) is a change in *your* job. Normally you sit beside the AI and poke it: "now do this… no, not like that… okay now run the tests." In loop engineering you stop being the poker. You write down what you want once, and you design the *loop* that drives the AI. You own **intent**; the loop owns **execution**.

This repo builds that idea out of five moving parts. Small words first, real name second.

### a) The forgetful builder with a notebook

*Every cycle is a brand-new AI process with zero memory. It learns everything from files in the repo, and must write everything it learns back into them.*

Here's the clever bit: because *every* cycle starts from scratch, the question "could this survive a crash and resume?" gets **tested every few minutes** instead of merely hoped for. If the notebook were missing something, cycle 2 breaks loudly and immediately — not months later at the worst possible moment.
→ *stateless iterations* ([ADR-002](./docs/adr/ADR-002-stateless-iteration-dumb-runtime.md))

### b) A timer that knows five words

*The script running the loop is deliberately stupid. It doesn't understand code, plans, or progress. It runs the AI once, reads back one word, and reacts:*

```mermaid
flowchart TD
  R["The Runtime reads one word<br/>after every Iteration"]:::code
  R -->|CONTINUE| A["run another cycle"]:::ai
  R -->|DONE| B["stop: proven finished"]:::wk
  R -->|ESCALATE| C["stop: ask you a decision"]:::warn
  R -->|DONE_PARTIAL| D["Autonomous only: stop,<br/>see the This run tab"]:::warn
  R -->|FAILED| E["stop: you repair the environment"]:::bad
  R -->|SILENCE| F["the AI died: wait and retry,<br/>stop after 3 in a row"]
  A -.-> R
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*After every cycle the Runtime reads one word and reacts mechanically.*

**In one line:** The script understands no code; one word tells it whether to go on or stop. That is why "stop and ask you" is real, not an AI's promise.

**How to read it.**

- Read top down: every cycle ends with the AI printing exactly one word. The Runtime reads it and goes into exactly one of the six boxes. Here colour means the outcome: green is success, amber needs you, red is broken.
- The blue `CONTINUE` box is the usual case: run one more cycle, with a brand-new AI process.
- The two amber boxes need you. `ESCALATE` is a question. `DONE_PARTIAL` (Autonomous mode only) means it did all it could but something blocks "done"; read the This run tab of `FOREMAN.html`.
- The red `FAILED` box means the environment is broken (no build tool, disk full), not "the task was hard".
- `SILENCE` is not a word the AI prints: it is the AI dying without printing anything. The Runtime retries by itself and stops only after three in a row.

| Word | Meaning | What the script does |
|---|---|---|
| `CONTINUE` | progress saved, more to do | run it again |
| `DONE` | verified finished | stop — success |
| `DONE_PARTIAL` | Autonomous mode only: nothing left it can do, but something blocks `DONE` | stop — the **This run** tab of `FOREMAN.html` shows what was done and what was left |
| `ESCALATE` | I need a human decision | stop — ask you |
| `FAILED` | something is genuinely broken | stop — ask you to repair it |
| *(silence)* | the AI died mid-sentence | wait and try again; after 3 crashes in a row, stop (Autonomous mode keeps retrying with longer waits) |

Two silences are not crashes: hitting the usage limit waits for the reset or stops (exit 6), and an engine that could not start at all stops as `FAILED`. Only a current reading counts against the limit: a window that has reset, or one measured under an account you have since left with `/login`, never stops the run, and a `/login` during a wait ends the wait ([ADR-057](./docs/adr/ADR-057-a-quota-reading-belongs-to-one-window-of-one-account.md)).

Why keep it stupid? Because a rule enforced by a script **is** a rule, while a rule living only inside a prompt is a *wish*. "Stop and ask before changing the architecture" is enforced here by the process genuinely exiting — not by the AI remembering to behave.
→ *the dumb runtime and the status contract*

### c) The exam you write, and they can't touch

*Your requirement (`PRD.md`) is yours forever — the AI may propose changes but never make them. From it, the AI drafts a checklist of testable criteria, and you approve it. Then that's locked too.*

Notice what you *don't* approve: the plan. How to get there is the machine's business. What "done" means is yours.
→ *PRD + Definition of Done, and tiered mutability* ([ADR-001](./docs/adr/ADR-001-prd-and-dod-source-of-truth.md))

### d) Three different minds

*One AI builds it. A second AI checks it — and is shown only the diff, the tasks, the checklist items they cite, the project's rules and the test evidence, **never** the first one's reasoning. A third AI, which wrote nothing at all, decides whether the whole thing is finished.*

Why hide the reasoning? Because the usual way self-review fails isn't sloppiness — it's a **shared wrong assumption**. The mind that made the mistake is the worst possible mind to catch it. So the checker never gets to read the story that contained the mistake.
→ *fresh-context review + the DONE-candidate rule* ([ADR-005](./docs/adr/ADR-005-fresh-context-review-done-candidate.md))

```mermaid
flowchart LR
  W["(1) Workers build<br/>one task and one Brief each<br/>at most 6 files of their own"]:::wk
  V["(2) The Reviewer checks<br/>gets: the diff, tasks, criteria,<br/>project rules, test evidence<br/>never: the Workers' reasoning"]:::chk
  X["(3) The Verifier decides done<br/>wrote none of the code<br/>re-proves every criterion"]:::chk
  Z(["(4) DONE"]):::wk
  W -->|the diff, never the reasoning| V -->|every Phase reviewed| X -->|only the Verifier may say it| Z
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*Three minds: the checker never reads the builder's reasoning.* Colour says who acts: amber is you, grey a script, blue the orchestrating AI, green a Worker, violet a checker.

**In one line:** The best mind to catch a mistake is one that never heard the story that produced it.

**How to read it.** The numbers match the numbers in the diagram.

1. A Worker is an AI that writes code. Each gets one task and one Brief, a hand-over note naming the files it may change and the criteria it must meet. It may write at most 6 files of its own.
2. The Reviewer is a different AI that starts with a clean context. Green dots are what it gets; the red dot is what it never gets: the Workers' reasoning. Why: the hardest mistake to catch is a wrong assumption the writer and the checker share.
3. The Verifier is a third AI, in the last cycle. It wrote nothing; it re-runs build, tests and lint and proves every criterion on the checklist.
4. Only the Verifier may say `DONE`. The AI that wrote the code never declares itself finished.

### e) A keyring where every key has a note on it

*Every permission carries four things: why, which command, where, and for how long. Most expire by themselves when the job ends. You can always narrow a request — the AI can never widen one.*

The chain only runs one way: **you → the keyring file → the script that compiles it → the AI.** The AI cannot edit the keyring, cannot edit the script, and cannot write its own permissions file. If it could, asking permission would be theater.

Stated honestly: this is a guardrail against **accidents and drift**, not a wall against a genuinely hostile AI. Matching on command text will always be a little leaky. If you need real containment, run the whole thing in a VM.
→ *capability-based permissions and the trust chain* ([ADR-004](./docs/adr/ADR-004-capability-permission-and-trust-chain.md))

```mermaid
flowchart LR
  Y["(1) You<br/>approve or narrow each permission"]:::you
  K["(2) The keyring file<br/>why, which command, where, how long"]
  S["(3) run.ps1 compiles it<br/>into a settings file outside the repo,<br/>plus hooks"]:::code
  A["(4) The AI<br/>can do only what that file allows"]:::ai
  Y --> K --> S --> A
  A -. "no way back: the AI can edit none of these" .-x K
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*The trust chain runs one way only.* Colour says who acts: amber is you, grey a script, blue the orchestrating AI, green a Worker, violet a checker. The crossed dashed arrow is a path that is blocked.

**In one line:** Permission flows from you down to the AI, never back up.

**How to read it.** The numbers match the numbers in the diagram.

1. When the AI needs a new permission (run the build, delete a file, reach the internet), it asks you. You approve it, or narrow it (one command, one folder). You cannot accidentally widen it.
2. Each permission is written into the keyring file with four facts: why, which command, where, for how long. Most expire on their own when the job ends.
3. Before every cycle, `run.ps1` compiles that file into a Claude Code settings file outside the repository, plus hooks that block commands.
4. The AI can do only what the settings file allows. The red dashed line: the AI cannot edit the keyring, the script or the settings file; if it could, asking would be theatre. This guards against accidents, not against a hostile AI; for real isolation, run it in a VM.

### And everything leaves a paper trail

Each cycle is one git commit holding the code *and* the notes together, so the two can never disagree. Every plan change is logged with its reason. Every decision you make is stored with your rationale. `git log` on the branch **is** the story of how the feature got built.

### Word swaps

| I said | The docs say |
|---|---|
| what you want | PRD |
| the checklist | Definition of Done (DoD) |
| the notebook | `.harness/run/` (this run) and `.harness/knowledge/` (worth keeping forever) |
| the house rules only you can change | `.harness/knowledge/DOMAIN.md` — Domain Knowledge |
| "a rule has to be earned by a real mistake" | the Ratchet |
| one cycle | an Iteration |
| a save point | a Stable Checkpoint (one git commit) |
| "I need to ask you something" | an Escalation Request → `ESCALATE` |
| a key with a note on it | a Capability |
| the stupid timer script | the Runtime (`run.ps1`) |
| the AI doing the work | the Execution Engine (`ENGINE.md`) |

Full glossary: [CONTEXT.md](./CONTEXT.md). Full design: [docs/architecture.md](./docs/architecture.md). The reasoning behind each hard-to-undo choice: [docs/adr/](./docs/adr/).

---

## 4. How Foreman works, in detail

Sections 1–3 explain the idea. This section is the technical reference: which process does what, which AI role exists, which model each role runs on, and what is enforced by code rather than by asking nicely. The numbers come from real runs on Kanso, an Android photo editor, measured on 2026-10-20 and 2026-10-21.

### 4.1 Two processes: a dumb loop, and a fresh mind every cycle

```mermaid
sequenceDiagram
  participant R as Runtime: run.ps1, no AI, lives for the whole run
  participant I as Iteration: claude -p, lives for one cycle
  Note over R: compile permissions, install hooks<br/>pick the model: Sonnet or Opus
  R->>I: start one fresh process
  Note over I: read the repo, remembering nothing<br/>plan, dispatch Workers, build, test, review<br/>one commit
  Note over R: Watchdog: silent 20 min or past 90 min, end it
  I-->>R: one status word, then exit
  Note over R: record telemetry<br/>CONTINUE: start again, anything else: stop
```

*Two processes taking turns in one cycle.*

**In one line:** The script lives for the whole run but never thinks; the AI thinks but lives for one cycle. The repository is the memory between them.

**How to read it.**

- Grey boxes are the Runtime (`run.ps1`), blue boxes the Iteration (`claude -p`). Read top down, in time order.
- The arrow pointing right: the Runtime starts a brand-new AI process, with the permissions and model it just chose.
- The AI starts by reading the repository because it remembers nothing from the last cycle. It ends with one commit and prints exactly one word.
- While the AI works, the Watchdog watches: silent for 20 minutes or running past 90, and it is ended.
- The arrow pointing left carries exactly one word back to the Runtime. The dashed line: on `CONTINUE` it goes back to the top with a new process; any other word stops.


Foreman is two programs taking turns.

| | The Runtime | The Iteration |
|---|---|---|
| **What it is** | `run.ps1`, a PowerShell script. No AI in it. | One `claude -p` process: Claude Code run once, non-interactively. |
| **Lives for** | The whole run (hours). | One cycle (minutes). It exits when its turn ends. |
| **Knows** | Nothing about code or plans. It reads the status word, timestamps and quota readings, and two lines of state: whether `STATE.md` records a DONE- or PARTIAL-candidate, and whether `DECISIONS.md` holds your answers. | Only what it reads from the repository at the start of the cycle. It remembers nothing from the last one. |
| **Does** | Chooses the model for the next cycle, compiles the permissions file, installs the hooks, starts the Iteration, watches it, records its cost, reads back the status word, decides whether to start another. | Plans, hands work to helpers, builds and tests, commits, and writes down everything the next cycle needs. |

Before every cycle the Runtime:

1. compiles the permissions from the ledgers into a settings file outside the repository, and adds the hooks of [4.6](#46-what-is-enforced-by-code-not-by-asking);
2. picks the model and effort for the Iteration (see [4.5](#45-which-model-when-and-why));
3. copies the role definitions (`.harness/loop/agents/`) into `.claude/agents/`;
4. starts `claude -p` with `ENGINE.md` appended to the system prompt, less the sections this cycle never runs (a build cycle gets no Bootstrap or Final Verification, a Collaborative run no Run Mode; `-FullEngineSpec` sends it whole), `--model`, `--effort`, a fixed list of tools (`Bash, Read, Edit, Write, Glob, Grep, Agent, TaskStop, Skill`), no MCP servers (`--strict-mcp-config`) and none of your user-level settings (`--setting-sources project,local`).

While it runs, the Runtime's **Watchdog** ends an Iteration that is silent for 20 minutes or runs past 90, and a test worker that runs past 30. When it ends, the Runtime appends one row to `.harness/TELEMETRY.tsv` (time, iteration, status, seconds, tier, model, turns, cached tokens read, cost) and reads the status word.

### 4.2 The life of a run

```mermaid
flowchart LR
  B["(1) Bootstrap<br/>Iteration 1, Opus<br/>reads the PRD, surveys the code,<br/>writes the DoD and the plan"]:::ai
  Y["(2) You approve the DoD<br/>ESCALATE: the stop that always happens"]:::you
  P["(3) Phase 1 … N<br/>one Phase per Iteration<br/>returns CONTINUE"]:::wk
  V["(4) Verifier<br/>a fresh mind, Opus,<br/>re-proves every criterion"]:::chk
  D(["(5) DONE<br/>or DONE_PARTIAL in Autonomous mode"]):::wk
  B --> Y --> P --> V --> D
  V -.->|a gap: filed as a new task| P
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*The life of a run.* Colour says who acts: amber is you, grey a script, blue the orchestrating AI, green a Worker, violet a checker. Solid arrows lead to the next step; dashed arrows go back.

**In one line:** One run is: plan once, build many times, prove once.

**How to read it.** The numbers match the numbers in the diagram.

1. Bootstrap runs once, in the first cycle, on the strong model (Opus): it reads the PRD, surveys the code, writes the checklist and a plan split into Phases.
2. Then it stops for you to approve the checklist. This is the only stop that always happens, in both modes.
3. Each later cycle does one Phase: up to three tasks that share no file, one build and test, one review, then `CONTINUE`.
4. When a cycle writes "every criterion looks met", the next one becomes the Verifier: a fresh AI proves everything again. The dashed line: a gap is filed as a new task and the run goes back to the Phases.
5. With no gap left it ends `DONE`. In Autonomous mode, if something still blocks it (a task given up on, a check only a person can make), it ends `DONE_PARTIAL`.

- **Bootstrap** happens once, when `.harness/run/` does not exist yet. It writes the Definition of Done, the plan (tasks grouped into Phases) and one file per task, then stops for your approval. This is the only stop that always happens.
- **A Phase** is up to three tasks whose file lists do not overlap, so their Workers can run side by side. One Iteration runs one Phase.
- **The Verifier** is an Iteration that starts when the previous one wrote "all criteria look satisfied" (`DONE-candidate`, or `PARTIAL-candidate` in Autonomous mode) into `STATE.md`. It did not write the code, so its first pass proves everything. A later pass proves only what changed since: before it starts, a script compares the changes with the Verification Ledger the last pass wrote and lists the criteria, and the sentences of a document, to prove again ([ADR-065](./docs/adr/ADR-065-the-verifier-proves-only-what-changed-and-a-ledger-gates-done.md)). It does not run the build and the tests itself: the script that runs the loop does, right before it, and no AI can overrule a command that failed ([ADR-066](./docs/adr/ADR-066-the-runtime-runs-the-verification-commands.md)).
- **A Test Kind** is written into a criterion at Bootstrap, so the test fits what the sentence promises ([ADR-069](./docs/adr/ADR-069-each-criterion-names-the-kind-of-test-that-can-fail-it.md)). *True of every input* ("the parts always add up to the bill") gets a property test over a thousand inputs. *Stays as it was* gets a recording of the old output, made in a Phase before the change. *What a user does, start to finish* gets an end-to-end test that looks at the result. A criterion that promises one fact needs none of them.

### 4.3 One Iteration, step by step

```mermaid
flowchart TD
  P["(1) Prepare<br/>recover if the last cycle crashed<br/>read your answers<br/>orient: reads no source code<br/>pick the Phase: up to 3 tasks"]:::ai
  subgraph WK["(2) Build, side by side"]
    w1["Worker A"]:::wk
    w2["Worker B"]:::wk
    w3["Worker C"]:::wk
  end
  SC["Script checks each Worker<br/>wrote only its own files"]:::code
  T["(3) Check<br/>build and test once,<br/>on the combined result"]:::ai
  RV["Reviewer reads the diff<br/>with a clean context"]:::chk
  S["(4) Save<br/>reconcile: tasks, notes, questions<br/>one commit: code and notes<br/>print the status word, exit"]:::ai
  P --> WK --> SC --> T --> RV --> S
  T -.->|a failure: back to the Worker whose file it names| WK
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*One Iteration in four stages.* Colour says who acts: amber is you, grey a script, blue the orchestrating AI, green a Worker, violet a checker. Solid arrows lead to the next step; dashed arrows go back.

**In one line:** Every cycle ends in exactly one commit, so the next one always starts from a clean state.

**How to read it.** The numbers match the numbers in the diagram.

1. **Prepare** (the orchestrator): if the last cycle crashed, keep what works or revert to the last commit; read your answers; orient without reading source code, so its context stays small and cheap; pick up to 3 tasks.
2. **Build**: one Worker per task, A, B and C side by side, because the tasks share no file. Shared files (navigation, manifest) go to a Wiring Worker, alone, before or after. A script checks no Worker wrote outside its own files.
3. **Check**: one build and test on the combined result, then a fresh Reviewer reads the diff. The dashed line: a failure goes back to the Worker that owns the failing file.
4. **Save**: turn what was learned into tasks, notes or questions for you; one commit holds the code and the notes together; print the status word and exit.


| Step | What happens | Who does it |
|---|---|---|
| Recover | If the last cycle crashed, keep its leftovers if they work, otherwise revert to the last commit. | Orchestrator |
| Consume decisions | Read your answers from `.harness/run/DECISIONS.md`, apply them, log them. | Orchestrator |
| Orient | Read `RESUME.md` and the tasks of this Phase. **No source code**: anything that needs the code goes to a helper. | Orchestrator |
| Select the Phase | Pick tasks with no unmet dependency and disjoint files. | Orchestrator |
| Dispatch Workers | One Worker per task, all at once, each with a written **Brief**: the task, the files it may write, the files to copy the shape of, the quoted criteria, every project Constraint, and the Knowledge recalled for its files and topics, which the Runtime writes in. | Workers |
| Check scope | `foreman-check-scope.ps1`: did each Worker write only its own files, and nothing else changed? Shared files (navigation, manifest) are written by one **Wiring Worker**, dispatched alone — before the task Workers or after them, never alongside. | Script, then a Worker |
| Build and test once | Build, all tests, lint and screenshot checks on the combined result. A failure is sent back to the Worker whose file it names. | Orchestrator |
| Review | A **Reviewer** with a clean context reads the diff against the criteria and the Constraints. | Reviewer |
| Reconcile | Turn everything learned into a task, a plan change, a note, or a question for you. | Orchestrator |
| Persist | **One commit** with the code and the notes together: `STATE.md`, `RESUME.md`, `HISTORY.md`, the task files, `.harness/ISSUES.md`. | Orchestrator |
| Report | Write the status word and exit. | Orchestrator |

### 4.4 The roles

Everyone below except the Runtime and you is an AI. "Reads" lists what the Runtime lets it open under `.harness/`; every role may read the project's own code except the Orchestrator, which is told not to.

| Role | What it is | What it does | Reads | May run | Model |
|---|---|---|---|---|---|
| **Runtime** | `run.ps1` | Runs the loop, enforces the rules of 4.6 | — | — | none |
| **Orchestrator** | The Iteration itself | Plans at bootstrap; dispatches, builds, tests, commits, reports | all of `.harness/` but the archive | the commands in the permission ledgers | **Sonnet**; **Opus** at Bootstrap and as Verifier |
| **Analyst** | Read-only helper, bootstrap only | Surveys the code, proposes criteria and tasks, critiques them, maps each task to its files and tier | all of `.harness/` but the archive | nothing | **Opus** |
| **Worker** | Helper, one per task | Writes only the files in its Declared File Scope (at most 6; a bigger task is cut into slices) | `knowledge/reference/` (its Brief names its topics), `DOMAIN.md`, the Knowledge entries its Brief recalls | **one command**: the compile check | **Sonnet** by default; **Opus** if the task is classified Capable, or after it failed once |
| **Wiring Worker** | A Worker for shared files | Writes navigation tables, manifests, dependency files — never alongside other Workers | as a Worker | the compile check | as a Worker |
| **Reviewer** | Read-only helper, once per Phase | Finds defects in the diff; a broken Constraint is blocking | a Worker's set, `run/evidence/`, `POLICIES.md` | nothing | **Opus** |
| **Verifier** | The Orchestrator, in its last cycle | Re-runs build, tests and lint, drives device checks, files gaps as tasks, or ends the run | all of `.harness/` but the archive | as the Orchestrator | **Opus** |
| **You** | — | Approve the DoD, answer decisions, sign the checks only a person can make, merge | — | — | — |

The AI never sees another role's reasoning. A Worker gets the *status* of other tasks, never their content; the Reviewer gets the diff, never the reasoning that produced it. A shared wrong assumption is the mistake self-review cannot catch.

### 4.5 Which model, when, and why

Two tiers, mapped to models in one file, [`.harness/loop/models.json`](./.harness/loop/models.json):

| Tier | Model | Effort | Used for |
|---|---|---|---|
| **Fast** | `sonnet` | medium | Routine orchestration; every Worker unless its task is classified Capable |
| **Capable** | `opus` | medium | Bootstrap (the plan), the Verifier, every Analyst, the Reviewer; Workers whose task needs it |

```mermaid
flowchart LR
  O{"Orchestrator:<br/>which cycle?"}
  O -->|"no .harness/run/ yet: Bootstrap"| Op1["Opus"]:::chk
  O -->|"STATE.md has a DONE- or PARTIAL-candidate: Verifier"| Op1
  O -->|otherwise| Sn1["Sonnet"]:::ai
  W{"Worker:<br/>which task?"}
  W -->|"classified Capable at planning"| Op2["Opus"]:::chk
  W -->|"failed once, 3 attempts at most"| Op2
  W -->|otherwise| Sn2["Sonnet"]:::ai
  AR["Analyst, Reviewer"] -->|"always: judgement is their job"| Op3["Opus"]:::chk
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*Which model runs, and what decides it.*

**In one line:** The expensive model (Opus) is for judgement: planning, reviewing, proving. The cheaper one (Sonnet) carries out a clear plan.

**How to read it.**

- Read each box top down: the first row that is true decides the model, shown on its right. Violet is Opus, blue is Sonnet.
- Orchestrator: one process runs one model, so the Runtime picks it before starting, from files in the repository alone.
- Worker: the model is chosen at planning time, never by the Worker. When a task fails, that task's remaining attempts go to Opus; the next task starts on Sonnet again.
- Why: on Kanso, the same Phase 1 cost $4.43 in 44 minutes with Workers on Opus, and $1.87 in 12 minutes on Sonnet (table below).

**How the Orchestrator's model is chosen.** One model is fixed for a whole `claude -p` process, so the Runtime chooses it before starting: **Capable** when `.harness/run/` does not exist (Bootstrap) or `STATE.md` records a DONE- or PARTIAL-candidate (Verifier), **Fast** otherwise.

**How a Worker's model is chosen.** At planning time, never by the Worker itself, each task is classified. A task is **Capable** only if it makes an architecture decision or adds a dependency or cross-module contract the plan did not fix, has criteria that cannot be listed, or diagnoses a failure no single Worker explains. Everything else is **Fast**. The Orchestrator passes the model explicitly on every dispatch.

**Escalation is per task.** If a Fast Worker's attempt fails, *that task* gets the Capable tier for its remaining attempts (at most three in all). The next task starts on Fast again.

**Fixes of fixes count too.** A task filed to correct an earlier one, from a review or from the Verifier, names it. A task and the rounds of fixes filed on it get three tries in all: the task and two rounds. What a third round would carry goes to `ISSUES.md` for you; if it breaks a criterion, the task is abandoned and the run ends partial, never done. Before each Iteration the Runtime counts the rounds and names any task past the limit ([ADR-068](./docs/adr/ADR-068-a-chain-of-follow-ups-gets-three-tries-like-a-task.md)).

**Why this split.** The plan decides how the work is done; a cheaper model can carry out a precise plan; the expensive model is spent where judgement is the job — planning, reviewing, verifying. On the Kanso run with the old rules, 4 of 5 tasks were classified Capable and Opus cost 76% of the run, almost all of it Workers. With Fast Workers:

| Phase (same requirement, each run's own plan) | Workers on Opus (`main`) | Workers on Sonnet |
|---|---|---|
| Phase 1: Redo + vignette engine | $4.43, 44 min | $1.87, 12 min, no retry |
| Phase 2: Redo button + vignette slider | $3.81, 34 min | $2.09, 24 min, no retry, every Worker compiled clean first time |

Read this as a strong hint, not a proof: one run per side, and each bootstrap split the work its own way (the `main` run's Phase 1 also included the Redo button).

A cheaper Worker needs two things to get it right first time, and both are now in place: the plan names an existing file to copy for every kind of test (**Follow**), and the Worker can **compile** its own work and fix errors before it reports ([ADR-044](./docs/adr/ADR-044-a-worker-compiles-its-own-work-and-runs-nothing-else.md)). Without them, two of three Sonnet Workers failed Phase 2 on a missing import and a px/dp mix-up, and were redone on Opus. With the compile check in place, the same Phase 2 finished with all three tasks in one attempt. Workers of one Phase compile one at a time: three at once failed 9 of 24 compiles of code that was fine ([ADR-067](./docs/adr/ADR-067-the-engine-never-starts-a-second-gradle-run-of-a-repository-while-one-is-going.md)).

### 4.6 What is enforced by code, not by asking

A rule the AI is only *told* is a wish; a rule a script enforces is a rule. These are the scripts.

| Mechanism | Stops | Where |
|---|---|---|
| Compiled permissions | Any command not in a ledger (Collaborative); anything on the Deny List (Autonomous) — merging pull requests, publishing, raw `git push`. In both modes, fixed deny rules also block `adb` in its hidden forms, the three machine-wide `android` commands, `git merge`, rebase and force-push | `run.ps1`, `capabilities/baseline.json` |
| Write-protected files | The AI editing its own rules (`.harness/loop/`), your answers (`DECISIONS.md`), your domain rules (`DOMAIN.md`), Organisation Knowledge (`.harness/org/`), or Knowledge entries and a generated `PROJECT.md` by hand instead of through `knowledge.py` | deny rules in `run.ps1` |
| Tool list | The Iteration seeing tools it only ever used to wait, which also costs ~6k tokens per call | `--tools` in `run.ps1` |
| Read guard | A helper reading parts of `.harness/` its role was not given; **anyone** reading a text file over 24 KB whole (read it in parts; the refusal lists the file's headings or declarations with their line numbers) | `bin/foreman-read-guard.ps1` |
| Foreground hook | A helper started in the background, which the Iteration would then poll for, paying its context each time | `bin/foreman-foreground-agents.ps1`; for a Worker, `bin/foreman-brief-guard.ps1` |
| Subagent shell guard | A helper running anything but the compile check — no git, no tests, nothing chained; the refusal names the tool that does what the command was for (Glob for `ls`, Grep for `grep`, Edit for `sed -i` …) | `bin/foreman-subagent-shell.ps1` |
| Brief guard | With Foreman-Knowledge pinned: a Worker started with no recall, when the guard can read neither the Brief's Declared File Scope nor its Topics and the Brief has no Recalled knowledge section. Otherwise the guard runs the recall itself and writes it in ([ADR-062](./docs/adr/ADR-062-knowledge-is-kept-by-topic-a-lesson-states-only-its-rule-and-the-runtime-recalls-it-for-every-worker.md)), and adds a Constraint or the `Proof:` of a cited criterion the Brief left out, verbatim, instead of refusing ([ADR-056](./docs/adr/ADR-056-a-guard-supplies-what-a-script-can-and-points-at-the-tool-for-the-rest.md)) | `bin/foreman-brief-guard.ps1` |
| Learned checks | With Foreman-Knowledge pinned: a line the Worker added that breaks a learned rule with a check (a trailing lambda, a comment in code the owner did not allow, text a person reads written in Kotlin, a string missing a translation) passing its compile check | `bin/foreman-compile.ps1`, through `knowledge.py check` |
| Done gate | A `DONE` while the Verification Ledger does not show every criterion proved at the final commit, while a task is abandoned, while a build or test command it relies on has not passed in front of the Runtime, or while a test a criterion names was skipped or a recording of the old output came after the change; the run ends `FAILED` instead ([ADR-069](./docs/adr/ADR-069-each-criterion-names-the-kind-of-test-that-can-fail-it.md), [ADR-066](./docs/adr/ADR-066-the-runtime-runs-the-verification-commands.md), [ADR-065](./docs/adr/ADR-065-the-verifier-proves-only-what-changed-and-a-ledger-gates-done.md)) | `bin/foreman-verify-commands.ps1` and `bin/foreman-verify-scope.ps1 -Final`, run by `run.ps1` |
| Clean hand-in | With Foreman-Knowledge pinned: a Worker reporting back while a learned check still fails on a file it wrote; it is sent back to fix the lines, at most three times ([ADR-055](./docs/adr/ADR-055-a-worker-does-not-hand-in-lines-that-break-a-learned-rule.md)) | `bin/foreman-handin-guard.ps1`, a `SubagentStop` hook |
| Scope check | A Worker's change outside its own files going unnoticed | `bin/foreman-check-scope.ps1` |
| Screenshot wrapper | Re-recording an approved screenshot without your listing it under `## Baselines` | `bin/foreman-record-baselines.ps1` |
| Android guard | Any `adb` but `devices` and `shell input`, a second command chained to one, an operator the device's own shell would run; `android update`, `android emulator stop/remove`, `android sdk remove/update` however they are spelled, also behind a wrapper (`timeout`, `env`, `nohup`, `xargs`, ...) | `bin/foreman-android-guard.ps1` |
| Device wrapper | Installing, clearing or changing permissions of any app but the debug build being written | `bin/foreman-device.ps1` |
| Gradle wrapper | A Gradle run the AI stopped keeping the build's files locked, without touching another project's Gradle: it ends only this repository's Gradle JVMs, and a daemon holding a file of this repository that serves no other project, and names any holder it may not end ([ADR-063](./docs/adr/ADR-063-a-gradle-build-the-engine-stopped-is-ended-by-a-wrapper-that-stops-only-what-serves-this-repository.md)) | `bin/foreman-stop-gradle.ps1` |
| Gradle guard | A second Gradle run of this repository while one is going, also when a script starts it, and one command that starts two at once; the refusal names the running process and what to do. A command it cannot read is let through ([ADR-067](./docs/adr/ADR-067-the-engine-never-starts-a-second-gradle-run-of-a-repository-while-one-is-going.md)) | `bin/foreman-gradle-guard.ps1` |
| Push and trash wrappers | Pushing anything but the Loop Branch. Deleting with no way back: the wrapper copies into `.harness/trash/` and records the restore command. The Deny List blocks `Remove-Item` and recursive `rm` on roots; other deletes rely on the engine using the wrapper | `bin/foreman-push.ps1`, `bin/foreman-trash.ps1` |
| Watchdog and budgets | A hung cycle, a runaway run (`-MaxIterations`, `-MaxHours`), a quota window past its ceiling | `run.ps1` |

### 4.7 Where the tokens go

Every time a model calls a tool, everything in its conversation so far is sent again. A file read early is paid for again on every later call, at the cheaper cached rate — but paid. That one fact explains most of Foreman's design: the Orchestrator, whose conversation lives longest, reads no code; Workers write at most six files and read long files in parts; nobody waits by polling.

Measured on the Kanso runs:

| Cost | Before | After |
|---|---|---|
| Fixed context of every Orchestrator call (system prompt + tool definitions) | 38,383 tokens | 32,308 tokens |
| Orchestrator calls spent waiting for helpers | 32 of 127 (25%) | 3 of 73 (4%) |
| Share of a run's cost on Opus | 76% | Bootstrap, Reviewer and Verifier only |

What the numbers do not show yet: a full run end to end on these rules, and whether Opus planning pays for itself on a larger requirement. The Opus bootstrap cost $6.36 against $2.18, mostly because it ran three Analysts instead of one.

### 4.8 The files a run writes

```mermaid
flowchart LR
  Y["(1) Yours<br/>the engine may not write them<br/>─────<br/>PRD.md<br/>.harness/run/DECISIONS.md<br/>.harness/knowledge/DOMAIN.md"]:::you
  R["(2) This run<br/>removed from the branch tip on DONE<br/>─────<br/>.harness/run/: DoD.md, PLAN.md,<br/>TASKS/, STATE.md, RESUME.md,<br/>HISTORY.md, evidence/"]:::ai
  F["(3) Forever<br/>every later run reads them<br/>─────<br/>.harness/knowledge/<br/>.harness/ISSUES.md<br/>.harness/TELEMETRY.tsv"]:::wk
  N["(4) Rebuilt, never committed<br/>every cycle or every launch<br/>─────<br/>FOREMAN.html<br/>.harness/org/"]:::code
  Y ~~~ R ~~~ F ~~~ N
  classDef you fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef code fill:#E9ECF1,stroke:#6B7380,color:#1B1E24
  classDef ai fill:#DCEBFF,stroke:#3D7FD9,color:#0E2A52
  classDef wk fill:#DDF5E7,stroke:#2E9E62,color:#0F3B23
  classDef chk fill:#ECE3FF,stroke:#7E57D9,color:#2A1659
  classDef warn fill:#FDF0D6,stroke:#D98C10,color:#3A2600
  classDef bad fill:#FFE3E0,stroke:#D9534A,color:#4A0F0A
```

*Where the files live, and for how long.*

**In one line:** Foreman's memory lives in the repository; only two things never reach git.

**How to read it.** The numbers match the numbers in the diagram.

1. **Yours**: the AI is denied writing these. `PRD.md` is your requirement, `DECISIONS.md` your answers, `DOMAIN.md` the domain rules only you may change.
2. **This run**: one run's working notebook in `.harness/run/`: checklist, plan, tasks, progress, evidence. On `DONE` the final commit removes them from the branch tip; they stay in git history.
3. **Forever**: what is worth keeping across runs: lessons, known defects, cost figures. Every later run reads them, so each lesson is paid for once.
4. **Rebuilt, never committed**: `FOREMAN.html` is rebuilt after every cycle; `.harness/org/` is your organisation's Foreman-Knowledge, pinned again at every launch.


| File | Written by | Read by | Lives |
|---|---|---|---|
| `PRD.md` | You | Bootstrap | Yours |
| `.harness/run/DoD.md` | Bootstrap; locked after you approve | Verifier; quoted into Briefs | This run |
| `.harness/run/PLAN.md`, `TASKS/T-*.md` | Bootstrap; updated each cycle | Orchestrator | This run |
| `.harness/run/STATE.md`, `RESUME.md` | Every cycle | The next cycle, and the Runtime (to pick the model) | This run |
| `.harness/run/HISTORY.md` | Every cycle | You (audit trail) | This run |
| `.harness/run/AMENDMENTS.md` | When the plan changes | You (audit trail) | This run |
| `.harness/run/ESCALATION.md` | Orchestrator, when it has a question | You, through `FOREMAN.html` | This run |
| `.harness/run/DECISIONS.md` | **You** only (the engine is denied writing it) | Orchestrator | This run |
| `.harness/run/evidence/` | Orchestrator | Reviewer, Verifier | This run |
| `.harness/knowledge/PROJECT.md`, `reference/` | Orchestrator; `PROJECT.md` is generated once the Knowledge is kept as entries | Every later run; Workers read their topics | Forever |
| `.harness/knowledge/lessons/`, `episodes/`, `solutions/`, `topics/` | Dreaming, and the Orchestrator through `knowledge.py add` | Workers, when their Brief recalls one | Forever |
| `.harness/org/` | `/foreman`, from Foreman-Knowledge at the pinned commit | Briefs, through `knowledge.py`; Workers, recalled entries | Replaced every launch, never committed |
| `.harness/ISSUES.md` | Orchestrator | Every later run, you | Forever |
| `.harness/TELEMETRY.tsv` | Runtime | You | Forever |
| `FOREMAN.html` | Runtime | You | Rebuilt every cycle, never committed |

`.harness/run/` is removed from the branch tip by the final commit of a `DONE` run; it stays after `DONE_PARTIAL`, so the report can be read.

---

## What's in this repo

```
Foreman/
├── skills/engineering/foreman/       ← THE SKILL — what the installer installs
│   ├── SKILL.md                      the skill's own instructions
│   ├── ENGINE.md                     the AI's operating contract
│   ├── POLICIES.md                   engineering policy (retries, reviews, evidence, model tiers)
│   ├── models.json                   which model each tier runs (Fast = sonnet, Capable = opus)
│   ├── agents/                       the helper roles: worker, reviewer, analyst
│   ├── bin/                          the wrapper and guard scripts (compile, scope, device, push, ...)
│   ├── capabilities/baseline.json    the starter keyring — safe stuff only
│   ├── dependencies.json             what Foreman installs, for itself and for your repo
│   ├── packs/                        stack knowledge that ships with the runtime (Roborazzi, test kinds)
│   ├── templates/                    blueprints for .harness/run/, .harness/knowledge/ and FOREMAN.html
│   └── scripts/run.ps1               the loop script
│
├── skills/knowledge/                 ← OPT-IN STACK PACKS — platform knowledge, human-curated,
│   ├── android/compose-visual-testing/  never auto-promoted into .harness/loop/ (ADR-019)
│   ├── android/device-verification/   driving a phone or emulator for the Verifier
│   └── general/library-docs/          current library docs via Context7, used when a build fails (ADR-032)
│       (one subfolder per platform; today android/ and general/)
│
├── .harness/loop/                            ← THE SAME THING, standalone — for manual installs
├── tests/                            ← Pester tests for run.ps1, driven by a fake `claude` stub
├── docs/
│   ├── index.html                    the same page as a bilingual site (GitHub Pages)
│   ├── architecture.md               the complete design
│   ├── consumer-guide.md             manual-install operating manual
│   ├── field-trial-*.md              what real runs showed
│   └── adr/                          why each big decision was made
├── CONTEXT.md                        the glossary
└── README.md                         this file
```

### What appears in *your* repo when you use it

```
your-repo/
├── .claude/skills/foreman/   ← the installed skill
├── .claude/skills/<name>/    ← Foreman's default skills (Matt Pocock's), refreshed
│                               on every /foreman
├── .harness/loop/                    ← the runtime, refreshed on every /foreman
├── PRD.md                    ← yours. what you want.
├── FOREMAN.html              ← the one page you read: what needs you, every
│                               checklist, this run, suggestions. Rebuilt by the
│                               runtime after every cycle; never committed.
└── .harness/
    ├── run/                  ← the robot's working notes for this run. Removed from
    │                           the branch tip when the run finishes DONE; kept after
    │                           DONE_PARTIAL so the report can be read.
    ├── knowledge/            ← survives every run:
    │   ├── PROJECT.md        ← what it learned about your repo: Constraints, verified
    │   │                       build/test commands, and an index of reference/.
    │   ├── reference/        ← one file per topic (conventions, environment facts),
    │   │                       read in parts.
    │   ├── DOMAIN.md         ← your domain rules and formulas. Optional. Only YOU
    │   │                       write it. IMPLEMENT it; it beats the code.
    │   ├── lessons/ episodes/ ← Knowledge Entries, once Dreaming has moved your
    │   │   solutions/          Knowledge into them; PROJECT.md is then generated.
    │   └── capabilities.json ← permissions you approved for this repository.
    ├── org/                  ← Foreman-Knowledge at the commit /foreman pinned:
    │                           your organisation's entries and knowledge.py.
    │                           Replaced every launch; never committed.
    ├── ISSUES.md             ← the Issues Report: abandoned tasks, open decisions,
    │                           checks awaiting a person. Rewritten every cycle.
    ├── SUGGESTIONS.md        ← lessons it thinks belong in Foreman itself.
    ├── TELEMETRY.tsv         ← one row per cycle: time, model, cost.
    └── archive/              ← earlier runs' settled issues.
```

---

## What Foreman depends on

Three lists that never mix ([ADR-036](./docs/adr/ADR-036-roborazzi-is-the-default-ui-check-for-android-and-foreman-declares-what-it-installs.md)):

- **Foreman's own tools** run on the machine you launch Foreman from. `/foreman` checks them before every launch, lets `npx` fetch the ones it can, and **asks you before installing anything else** on your machine. In an Android repository (one with `build.gradle.kts`) it also updates Android CLI and installs its `android-cli` skill into the repository, so the engine knows the tool ([ADR-047](./docs/adr/ADR-047-android-cli-is-kept-current-and-its-skill-installed-in-every-android-repository.md)).
- **Libraries for your repository** are added by the engine to *your project's* build at the start of a run. They are test-only, never shipped in your app. The **default** ones are added automatically, with nothing for you to approve, unless your `PRD.md` or `DOMAIN.md` forbids new dependencies. An opt-in one is proposed in the checklist you approve.
- **Skills for your repository** are installed by `/foreman` into every repository, at project level, on every launch, so the engine and its subagents can load them. They are never part of your build. The default set is all of [Matt Pocock's skills](https://github.com/mattpocock/skills); `/foreman` commits what it installed, and never overwrites a skill you edited locally ([ADR-049](./docs/adr/ADR-049-matt-pocock-skills-are-foremans-default-skills-installed-into-every-consumer-repository.md)).

One file holds all three lists: [`.harness/loop/dependencies.json`](./.harness/loop/dependencies.json).

### Foreman's own tools

| Tool | Why Foreman uses it | Needed | Installed by | Source |
|---|---|---|---|---|
| Claude Code CLI | Runs the engine (claude -p, one invocation per iteration) and the /foreman skill itself. | required | you, once - `/foreman` shows the command and asks first | [anthropics/claude-code](https://github.com/anthropics/claude-code) |
| Git | Every Stable Checkpoint is a commit on the Loop Branch, and every earlier Definition of Done is read back from history. | required | you, once - `/foreman` shows the command and asks first | [git/git](https://github.com/git/git) |
| Windows PowerShell 5.1 | Runs the runtime (run.ps1) and the wrappers in .harness/loop/bin/. Built into Windows; the linked repository is its open-source successor. | required | built into Windows | [PowerShell/PowerShell](https://github.com/PowerShell/PowerShell) |
| Node.js (npx) | npx fetches and runs the skills CLI and the Context7 CLI on demand, so neither is installed globally. | required | you, once - `/foreman` shows the command and asks first | [nodejs/node](https://github.com/nodejs/node) |
| skills CLI | Installs Foreman into a repository and updates Foreman's own skills before every launch. | required | fetched by `npx` when needed | [vercel-labs/skills](https://github.com/vercel-labs/skills) |
| Python 3 | Runs Foreman-Knowledge's knowledge.py, the only way Foreman reaches Knowledge: the Constraints for every Brief, the entries a task recalls, filing what a run learned (ADR-051), and the learned checks in a Worker's compile step (ADR-052). Without it, or without Foreman-Knowledge, a run keeps its Knowledge by hand in PROJECT.md as before. | optional | you, once - `/foreman` shows the command and asks first | [python/cpython](https://github.com/python/cpython) |
| Context7 CLI (ctx7) | After a failure that names a library's API, the engine looks up that library's current documentation before retrying (ADR-032). | optional | fetched by `npx` when needed | [upstash/context7](https://github.com/upstash/context7) |
| Android SDK Platform-Tools (adb) | foreman-device.ps1 drives a phone or emulator through it, on the debug build only (ADR-033). Needed only when a criterion must run on a device. | optional | you, once - `/foreman` shows the command and asks first | [android.googlesource.com/platform/packages/modules/adb](https://android.googlesource.com/platform/packages/modules/adb) |
| Android CLI | Google's command-line entry point for agents building Android apps. In an Android repository /foreman updates it on every launch and installs its android-cli skill into the repository, so the engine and its subagents know the tool (ADR-047). | optional; checked only where `build.gradle.kts` exists | you, once - `/foreman` shows the command and asks first; then `/foreman` runs `android update` on every launch | [developer.android.com/tools/agents/android-cli](https://developer.android.com/tools/agents/android-cli) |
| Pester | Tests Foreman's own runtime. Used only when developing Foreman in this repository; a consumer repository never needs it. | optional | built into Windows (Pester 3.4); development only | [pester/Pester](https://github.com/pester/Pester) |

### Libraries Foreman adds to your repository

| Library | Stack | Why | Default | Version | Source |
|---|---|---|---|---|---|
| Roborazzi | android | Foreman's default UI check: captures the app's real screens after taps and navigation, on the JVM with no device, and fails with a reference/diff/new image when a screen changes (ADR-036). | **default** | `1.76.0` | [takahirom/roborazzi](https://github.com/takahirom/roborazzi) |
| Robolectric | android | Runs the app's own Activity, fragments, ViewModels and dependency injection on the JVM, which is what Roborazzi renders. | **default** | `4.17` | [robolectric/robolectric](https://github.com/robolectric/robolectric) |
| AndroidX Test | android | ActivityScenario launches the real Activity, and AndroidJUnit4 runs the test under Robolectric. | **default** | `1.7.0 / 1.3.0` | [android/android-test](https://github.com/android/android-test) |
| Compose UI Test | android | Taps, waits for content and finds nodes in the screen under test (androidx.compose.ui:ui-test-junit4, versioned by the Compose BOM). | **default** | `Compose BOM` | [androidx/androidx](https://github.com/androidx/androidx) |
| Kotest Property | android | Checks a rule on a thousand drawn inputs instead of a few chosen ones, inside the app's own JUnit 4 tests, and shrinks a failing input (ADR-069). Needs Kotlin 2.2; an older app gets a written list of boundary values instead. | **default** | `6.2.7` | [kotest/kotest](https://github.com/kotest/kotest) |
| Compose Preview Screenshot Testing | android | Google's host-side screenshot test of @Preview composables. Opt-in only, for static previews; Roborazzi is the default because it also covers screens after interaction. | opt-in | `AGP 9+` | [android.googlesource.com/platform/tools/base](https://android.googlesource.com/platform/tools/base) |

### Skills Foreman installs into your repository

| Skill package | Why | Which skills | Installed by | Source |
|---|---|---|---|---|
| Matt Pocock's skills | Foreman's default skills: engineering skills such as tdd, diagnosing-bugs, domain-modeling, codebase-design and code-review that the engine and its subagents can load in any consumer repository. Every skill in the repository is installed (decided by the human, 2026-11-13; ADR-049). | all | `/foreman`, on every launch, at project level (`.claude/skills/`) | [mattpocock/skills](https://github.com/mattpocock/skills) |

---

## Status

**V1 works on real projects, validated twice:**

- **A real consumer project** (Android Jetpack Compose, 2026-07-08, manual install). Every contract fired correctly — including the engine refusing to declare its own work finished and deferring to a clean verifier, unprompted.
- **Skill packaging, end to end** (scratch repo, 2026-07-15). Install → run → live streaming → two real questions answered in chat → `DONE` → summary, without opening a single file by hand. Found and fixed one real bug on the way: the skill needed `disable-model-invocation: true`, or a nested engine run in the same repo could trigger the launcher on itself.

**Known rough edges, being worked on:**

- Compound shell commands can be denied even when the base command is approved (e.g. `cd X && node …`). The engine worked around it both times it happened, but it costs a retry — the permission format needs tightening.
- Plan granularity is per Phase, not per task: several tasks share one build, one test run and one review, so splitting work finely no longer pays the overhead once per task. Not yet measured on a very small requirement, where bootstrap plus the Verifier may still cost more than a normal chat session (see When *not* to use it).
- **Fixed:** a log file-lock once killed an entire run. Log writes are now shared-mode and fail-silent, and only one loop may run per repository. Observability must never be able to kill execution.
- Cosmetic: the engine's and the script's cycle counters disagree when a commit that is not an iteration lands on the run's branch (a skill update during a run, or a commit by hand). The script counts every commit since the DoD was written, which is what the iteration budget uses; the engine numbers only its own iterations in HISTORY.md.
- Portability to other AI CLIs (Codex, Gemini) is confined to a single adapter surface inside `run.ps1` — see [ADR-006](./docs/adr/ADR-006-engine-adapter-boundary.md).

This repo stays deliberately small. New structure has to earn its place through real use, not anticipated complexity. Everything deliberately postponed — and what would make us revisit it — is listed in [docs/architecture.md §12](./docs/architecture.md).
