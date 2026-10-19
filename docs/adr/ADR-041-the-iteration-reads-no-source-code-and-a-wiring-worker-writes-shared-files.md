# The Iteration reads no source code, and a Wiring Worker writes the shared files

On 2026-10-16, Kanso Run 9's Iteration 7 ran Phase 5 (T-005 and T-006) in 55 minutes for $14.52. Its six
contexts, the orchestrator and five subagents, made 261 calls and re-read 31.7M cached tokens. Ranking
every item that entered those contexts by its size times the calls that re-sent it, from the raw stream:

| What entered a context | Share of re-sent tokens |
|---|---|
| Whole-file `Read` | 34% |
| `cat` / `sed` file dumps in Bash | 24% |
| Ranged `Read` | 13% |
| Grep, Glob, `ls`, `find` | 9% |
| Edits, Writes and Worker Briefs | 12% |
| Build and test output | 0.4% |
| Sleep polls (the B-1 waits) | 0.4% |

About 81% was reading. And the reads that cost most were the orchestrator's own. Its context lives the whole
Iteration: it made 97 calls and grew from 13K to 230K tokens. In its first ten calls it dumped
`navigation/Saved.kt`, `SavedViewModel.kt`, `SavedUiState.kt`, `SavedPhoto.kt` and `AppModule.kt` with
`cat`, to pre-wire navigation, DI and the manifest itself (`c15905c`). Each of those dumps was re-sent about
ninety times: one 5K-token read at call 5 cost about 480K tokens. The same read in a Worker, whose context
lives 20 to 54 calls, would have cost two to six times less.

The orchestrator was doing that because the doctrine told it to. ADR-008 put shared files (navigation
tables, route registries, manifests, dependency files) in no Worker's scope and had "the Iteration" wire
them itself, which makes the longest-lived context the one that reads source code. `ENGINE.md` §6.7 also
had it fix a failure that names no Worker's file "yourself".

## The decision

**The Iteration reads no source code.** It reads `.harness/` files, `git status`, `git diff --stat`, and the
failure lines of build and test output, found with Grep. Anything that needs the repository's source
(reading it, editing it, diagnosing a failure in it) goes to a Worker, and only the Worker's manifest
returns to the Iteration's context.

**A Wiring Worker writes the shared files.** It is an ordinary Worker (`loop-worker`, the same tools and
limits) whose Declared File Scope is the Phase's shared files, sliced at six like any scope (ADR-039), and
whose task is the wiring the Phase needs, including what the task Workers' manifests asked for. It is
dispatched **alone**: before the task Workers when they need the wiring to exist (as Iteration 7's rename
did), after them otherwise, never concurrently with them. That keeps ADR-008's guarantee intact: no two
Workers ever write the same file at the same time. Its scope is verified like any other Worker's.

**A failure that names no Worker's file is still the Iteration's to attribute, not to edit.** It dispatches
a Worker with the error lines and the files they name as its scope. It counts against no task's attempts,
and three such dispatches that do not fix it abandon the Phase, as before.

## Considered Options

- **Keep the Iteration as the wirer, and only tell it to read narrowly** (Grep, then a range). Rejected:
  it lowers the size of each read, but every read still rides the longest-lived context in the run. The
  multiplier, not the read, is the problem. This was the closest call: it is one sentence instead of a role,
  and it would have recovered part of the 24% of file dumps.
- **Pass file contents from one agent to another**, so one reader serves several Workers. Rejected:
  whoever receives the content carries it in its own context and re-sends it on every call. It moves the
  cost; it does not remove it. A short written digest of interfaces does help, and `RESUME.md`'s facts
  lines already are one, but a Worker that edits a file still has to read the exact lines it changes.
- **Read diffs instead of files.** Kept where it fits: the Reviewer already reviews the combined diff. It is
  no general answer. The Phase 5 diff was 4,091 lines against `main`, because a renamed file is all deleted
  and all added, and the Edit tool needs the current text, not a diff of it.
- **A dedicated `loop-wirer` agent definition.** Rejected for now: the Worker definition already holds
  exactly the right tools and limits, and the difference is only the scope. A second definition is a
  second copy to keep in step.

## Consequences

- One more subagent per Phase that has shared files, dispatched alone, so a few minutes of wall-clock.
  Its context is short-lived, so its reads cost a fraction of what the same reads cost in the Iteration.
- Every place that said "the Iteration wires those itself" now names the Wiring Worker: `ENGINE.md`
  §6.4, §6.6 and §6.7, `POLICIES.md` Phase Grouping, `loop-worker.md`, `loop-analyst.md`, and the Plan,
  Task and Worker Brief templates.
- The Iteration still opens a screenshot test's `_compare.png` before anything is changed (§6.7). An image
  costs at most about 1,600 tokens, and it is how a failure gets attributed to a Worker at all.
- **Measured once, 2026-10-16.** The rule was installed in Kanso on the Loop Branch (`11bd90f`) and run
  for exactly one Iteration (Run 9, Iteration 10, Phase 6 = T-007 to T-009, `99ad635`). The orchestrator
  made 36 turns against Iteration 7's 107, peaked at 96K context against 230K, and read 1.9M cached tokens
  against 15.4M. It read no source file; its only repository reads were the previous Iteration's debris
  during Recover, one docs grep and six screenshots. The Iteration cost $6.69 for three tasks ($2.23 a
  task) against $14.52 for two ($7.26), in 25 minutes against 55, and committed with the build green and
  no blocking review finding.
- **Not proven by that measurement:** the size of the total saving. Phase 6 was documentation, an ADR and
  screenshot baselines; Phase 5 was Kotlin. Part of the per-task drop is lighter work. The orchestrator's
  numbers are the rule's direct effect; a code-heavy Phase is the fair test of the total.
- **Not followed in that measurement:** the Wiring Worker. The Phase's shared files (the ADR and the
  feature docs) went to an ordinary Worker, not one dispatched alone for them.
- **Open:** nothing enforces it. The Iteration can still `cat` a source file; the read guard (ADR-040)
  limits what subagents read under `.harness/`, not what the orchestrator reads elsewhere. If a run
  shows the orchestrator reading source anyway, that is the failure that earns a hook.
- **Open:** whole-file reads inside Workers were 34% on their own. `loop-worker.md` already says to read
  narrowly (ADR-039), and Iteration 7's Workers still read `ToolScreen.kt` (15K tokens) and
  `ToolViewModel.kt` (9K) whole, the latter by two different Workers. That is the next lever, and this ADR
  does not pull it.
