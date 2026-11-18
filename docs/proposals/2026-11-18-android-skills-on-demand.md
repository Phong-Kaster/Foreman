# Android skills on demand: designed, compared with keeping Foreman as it is, and parked

Written 2026-11-18. **Status: parked, nothing built.** The goal, the human's: Foreman uses Google's Android
skills (<https://github.com/android/skills>) when a task needs one, and loads only the skill that solves
that task.

**Decided by the human, 2026-11-18:** Foreman stays as it is. This file keeps the design, the measurements
and the comparison so the idea can be picked up without redoing the work. Nothing is added to `SKILL.md`,
`ENGINE.md`, `run.ps1` or the ledgers.

**What would reopen it** (any one of these):

- a Foreman run fails, or a reviewer or Verifier finding is raised, in an area one of these skills covers
  (insets / edge-to-edge, Navigation 3, predictive back, R8 keep rules, ANR, intent or permission security,
  Play Billing upgrade, Play policy, Compose performance, LiteRT / ML Kit, CameraX, Glance, Wear, TV, XR);
- the human asks for the A/B test at the end of this file;
- Google changes how the skills are published (for example the CLI starts refreshing its cache reliably,
  which would simplify the design).

## What was measured

Foreman installs exactly one of Google's 37 Android skills, `android-cli`, into every Android consumer
repository (ADR-047). The engine may already run every `android` command but three machine-wide groups
(`Bash(android *)`, ADR-048), including `android skills add` and `android docs` (the Android Knowledge Base),
but nothing in `ENGINE.md` tells it to use either, and nothing tells a Worker a skill exists for its task.

**Three sources each claim to be "the Android skills", and they differ** (2026-11-18):

| Source | Skills | Freshness signal | Note |
|---|---|---|---|
| GitHub `android/skills`, `main` @ `c729425` (2026-11-15 16:05 UTC) | 37 | commit SHA; every `SKILL.md` carries `metadata.last-updated` (37/37) | built by `.github/workflows/update-skills.yml` from the zip below **plus** branch `github-skills`; that workflow runs by hand only (its `schedule` is commented out) |
| `https://dl.google.com/dac/dac_skills.zip` | 36 | `ETag: "72291fc"`, `Last-Modified: Sun, 15 Nov 2026 13:42:08 GMT` | lacks `play/play-policy-insights`, which comes from `github-skills` |
| Android CLI 1.1.16919734 cache, `~/.android/cli/skills/` | 37 | `dac_skills.etag` = `"0x8DF43324F161D8A"`, written 2026-11-16 10:45 +07 | what `list`, `add` and `update` read |

- **The CLI cache is older than its source, and nothing tried refreshed it.** Its
  `devtools/android-cli/SKILL.md` has no `last-updated` line; the zip's and GitHub's say `2026-11-14` (the only
  one of 36 that differs). `android skills list`, `android skills add r8-analyzer --project=<scratch>` and
  `android skills update r8-analyzer --project=<scratch>` each left `dac_skills.etag` untouched. Whether
  `android update` refreshes it was **not tested**: it changes a machine-wide tool. The cache's ETag format is
  not the one `dl.google.com` returns, so the CLI may fetch from another URL; not established.
- **`android skills find` ranks badly:** `find billing` returns `ios-to-android` first.
- **`add --project=<dir>` copies the whole skill** to `<dir>/.claude/skills/<name>/`, scripts included
  (`r8-analyzer` brings three Python files).
- **All 37 descriptions total about 19,000 characters** (~5,000 tokens). Installed where Claude Code lists
  them, that is paid on every invocation. ADR-038 cut the engine's skills from 92 to 22; ADR-049 raised it to
  ~60; 37 more would pass where ADR-038 started.
- **`testing-setup` contradicts Foreman:** it recommends the Compose Preview Screenshot Testing tool (its
  lines 70–80); ADR-036 made Roborazzi the default UI check.
- **A shallow clone works and is fast, but only with long paths on:** `git clone --depth 1 -c
  core.longpaths=true https://github.com/android/skills` took 2.1 s and left a clean tree. Without
  `core.longpaths` the first clone failed at checkout on Windows: the longest path in the repository is 150
  characters before the clone's own folder. `git ls-remote … refs/heads/main` took 0.9 s.
- **No evidence that Foreman needs it yet.** The Photo Edit Toolbox findings
  (`docs/proposals/2026-11-17-photo-edit-toolbox-run-findings.md`, branch `docs/photo-edit-toolbox-findings`)
  name no failure in any area above. Only that file was searched.

## The design, if it is ever built: v1, the simplest that works

The human's criterion for choosing: the simplest design that works, nothing more complex up front. v1 copies
the mechanism `/foreman` already uses for `.harness/org/` (SKILL.md step 0a: a copy at a commit, a `COMMIT`
file, `info/exclude`, one reported line), so nothing new is invented.

1. **At every launch, in an Android repository** (root holds `build.gradle.kts`, as ADR-047), in step 0c:
   `git clone --depth 1 -c core.longpaths=true https://github.com/android/skills <temp>`. On success, replace
   `.harness/android-skills/` with it wholesale, write the SHA and date to `.harness/android-skills/COMMIT`,
   and print `Android skills @ <sha, 12 characters>`. On failure (offline, timeout), keep the old copy and
   print `Android skills NOT CHECKED, using <sha>`; the launch continues (ADR-047: an update check never
   blocks a run). Make sure `/.harness/android-skills/` is a line of `git rev-parse --git-path info/exclude`.
   **Freshness is answered by always fetching**: every launch reads the latest `main`, so no state can go
   stale. The copy is frozen for the run.
2. **No catalogue file.** The folder names describe the skills (`system/edge-to-edge`,
   `performance/r8-analyzer`); a Glob of `.harness/android-skills/**/SKILL.md` gives 37 paths, and the engine
   opens the frontmatter of the ones whose name fits.
3. **One bullet in `ENGINE.md` §6.5:** when a task's work is covered by a skill in `.harness/android-skills/`,
   the Worker Brief carries that `SKILL.md`'s path, beside the reference topics it already carries; never
   `testing-setup` (ADR-036).

The five questions the earlier draft left open, answered for v1:

| | v1 answer | Why |
|---|---|---|
| Ratchet (the §6.5 line) | a human decision, the ADR saying no run earned it, removed if the Proving Ground shows Workers do not read the skill | waiting for a failure would never produce one: the engine does not know the skills exist |
| Store | all 37 on disk (~1.4 MB) | the clone has them; the model still reads only the named one |
| `testing-setup` | excluded by a clause in the §6.5 bullet | no code |
| Skill scripts | run by nobody | no new permission; a Worker runs only its compile command (ADR-044) |
| `android update` test | not needed | v1 does not use the CLI cache |

Cost: about ten lines in `SKILL.md`, one bullet in `ENGINE.md`, an ADR, README and `docs/index.html`; no
`run.ps1` change, no new permission. About an hour, plus a Proving Ground run.

### Known weaknesses of v1

- **About 1.2 s more per launch** than checking with `ls-remote` first (2.1 s against 0.9 s when nothing is new).
- **Choosing by folder name can miss.** `navigation-event` is predictive back; `adaptive` also covers
  Navigation 3 Scenes; `ios-to-android` also covers billing. A one-line-per-skill catalogue would fix it, and
  should be added only when a run shows a missed or wrong pick.
- **Which skill each Brief used is not recorded**, only the run's `COMMIT`; a run resumed by a later launch
  uses that launch's commit, as `.harness/org/` does.

## Keeping Foreman as it is, against v1

| | Keep as is (chosen 2026-11-18) | v1 |
|---|---|---|
| Android knowledge the engine has | the `android-cli` skill, `android docs` (Android Knowledge Base, allowed by ADR-048), Context7 on a retry (ADR-032), Dreaming's lessons | the same, plus 37 workflow guides Google wrote for the areas where its evaluations show LLMs do poorly |
| Evidence | no run failed in an area these skills cover (one findings file searched) | no run shows the skills help |
| Cost per run | none | ~2 s per launch, one `ENGINE.md` line in every system prompt, tokens when a Worker reads a skill |
| Risk | Workers guess in the hard areas (insets, R8, Navigation 3, ANR) | an unearned `ENGINE.md` line dilutes the earned ones; a skill may advise against the repository's conventions (`testing-setup` already does); a wrong pick by folder name |
| Work | none | ~1 h plus a test run |

Part of the benefit may already be available: the engine can query the official docs through `android docs`,
and `ENGINE.md` simply never points it there.

## Considered Options

- **Install all 37 into `.claude/skills/`**, as ADR-049 does for Matt Pocock's skills — rejected: ~5,000
  tokens in every invocation for skills most tasks never need, XR/Cars/TV/Wear in phone apps, and
  `testing-setup` contradicting ADR-036.
- **Build the catalogue from `android skills list`** (the conversation's first draft) — rejected on the
  human's objection that nothing checked it was the latest, and the measurement behind it: the CLI cache was
  stale and none of `list`, `add`, `update` refreshed it.
- **A checked catalogue**: `ls-remote` against a recorded `SOURCE` SHA, a generated `CATALOGUE.md` of one line
  per skill, each Brief's skill recorded in the Run Report (the second draft) — set aside for v1 as more
  than needed up front. Its catalogue is the first thing to bring back if v1 picks wrong.
- **Run `android update` and trust the CLI** — not chosen: untested, and it changes a machine-wide tool. If a
  test shows it reliably refreshes `~/.android/cli/skills/`, it would let one tool serve binary and skills,
  as ADR-047 wanted.
- **The zip's `ETag` / `Last-Modified` as the freshness check** — rejected as the only check: the zip lacks
  `play-policy-insights`.
- **`android skills find` to choose** — rejected: measured ranking.
- **Vendor the skills into Foreman's distributable** — rejected for ADR-047's reason: stale from Google's next
  release, and the parity check would carry another author's files.

## How to decide, when it is reopened: an A/B in Foreman-Proving-Ground

The precedent is the 2026-10-27 A/B for ADR-046 (`docs/proposals/2026-10-27-prompt-per-stage-quality-ab.md`):
fix the pass conditions before anything runs.

1. One PRD for the Proving Ground with tasks in a covered area (edge-to-edge and Compose performance are the
   likeliest in the owner's apps).
2. Arm A: Foreman's `main`. Arm B: `main` plus v1, on its own branch. Same PRD, same starting `main` (no run
   branch is merged into the Proving Ground's `main`).
3. Compare retries, reviewer and Verifier findings, tokens (ADR-029's cost record), and whether the DoD
   passes.
4. B clearly better: build v1 for real, with an ADR carrying the numbers. No difference: Foreman stays as it is.

## Open

- **Not measured:** whether pointing the engine at `android docs` alone would give most of the benefit at the
  cost of a sentence. It would be a cheaper third arm for the A/B.
- **Not searched:** run reports other than the Photo Edit Toolbox findings, for failures in the covered areas.
