# An organisation entry may name the kinds of app it holds in, and reaches only repositories that declared one

On 2026-11-19 Foreman's Organisation Knowledge was compared with the team's Harness Registry
([docs/proposals/2026-11-19-lessons-from-harness-registry.md](../proposals/2026-11-19-lessons-from-harness-registry.md)).
Asking `knowledge.py recall` for a notification task (`…/notification/ReminderNotification.kt` and
`…/ui/home/HomeScreen.kt`) returned `imaging/copy-a-bitmap-never-rebuild-it-through-getpixels` and
`build/media3-unstable-api-opt-in-for-lint`. Neither has anything to do with notifications: both trigger on
`**/*.kt`, because what makes them true — the code edits bitmaps, the app plays media with Media3 — is not a
property of a file name. The same holds the other way round for `ui/ad-badge-on-rewarded-locked-content`,
the owner's rule ADR-R015 learned in seven apps with rewarded ads: its globs (`**/*Reward*.kt`,
`**/*Locked*.kt`, `**/*Paywall*.kt`) also match in Kanso, a photo editor with no ads at all. Recall caps a
Brief at eight entries, so every unrelated one pushes out one that applies, and a Worker that opens it reads
a rule it cannot follow.

The Registry solves this with a level between one app and everything: each project names its `category`
(`ai-image-video`, `english-learning`) and also reads a tier every line shares (`shared/ads/`). Foreman had
only the two ends, Repository Knowledge and Organisation Knowledge.

## Decision

An organisation entry may carry a **`scope`**: a non-empty list of kebab-case names for the kinds of app it
holds in (`["ads"]`, `["imaging"]`, `["media3"]`). An entry without one reaches every repository, as before.
An entry with one reaches only a repository that declared at least one of those names. Repository entries
never carry a scope; they already reach one repository.

A repository declares its scopes in the owner's `~/.foreman/config.json`:

```json
"scopes": {
  "D:/Astronex/Photo-Edit-Toolbox": ["imaging"],
  "D:/Astronex/HCM155": ["ads"]
}
```

keyed by the repository's root (a worktree uses its main checkout's). `/foreman` step 0a writes the names to
`.harness/org/SCOPES` beside the pinned entries, and Foreman-Knowledge's `knowledge.py recall` and `check`
read that file themselves (`--scopes` overrides it). Nothing in `ENGINE.md`, the Brief template or the
guards changes: the engine still runs `recall … --org .harness/org/entries --paths …`, and the port hides
the filter, which is what ADR-051 built the port for. The runtime names the scopes in its first lines
(`Knowledge: Foreman-Knowledge @ <sha> (.harness/org/), scopes: imaging`), so a run that recalled no ad
lesson in an ads app shows why before anyone reads a Brief.

**Decided by the owner, 2026-11-30:** a repository that declared nothing gets **only unscoped entries**.
The first scopes, also the owner's call the same day: `ads` on the two ad rules (`ui/ad-badge-on-rewarded-
locked-content`, `ui/banner-ad-at-bottom`), `imaging` on the three `imaging/` entries and
`testing/image-warp-test-needs-two-axis-image`, `media3` on the three Media3 entries; declared for
Photo-Edit-Toolbox and Kanso (`imaging`), Foreman-Proving-Ground (`imaging`, `media3`, since its runs build a
different feature each time and the music player used Media3), and the company apps with ads (`ads`).
Code style, testing, documentation and architecture lessons stay unscoped: they hold in every app.

**What would change this assessment.** A repository that should have recalled a scoped entry and did not,
because nobody declared its scope: that is the cost of the owner's choice, and if it recurs, the default
should flip to "undeclared gets everything" with an explicit `[]` for repositories that want nothing. Also a
scoped entry that recalls in no repository at all for a long time, which would mean the scope name drifted
from the config.

**Measured 2026-11-30**, with `knowledge.py recall` over Foreman-Knowledge's 72 entries, `.harness/org/`
materialized the way step 0a does it. For the notification task above, `main` before this change filled the
eight slots with four unrelated entries (one `imaging/`, three Media3). With the scopes and an empty `SCOPES`
(a repository like Kanso), none of the four came back; their slots went to `new-input-joins-every-cache-key`,
`new-public-member-updates-its-docs`, `no-hardcoded-user-facing-text` and `no-heavy-work-in-composition`.
For `…/reward/RewardGate.kt`, the ad-badge rule is absent in that repository and first of eight in one
whose `SCOPES` says `ads`.

## Considered Options

- **Narrower globs instead of a new field** — rejected: what makes a Media3 lesson apply is that the app
  uses Media3, and no glob names that. `**/*Player*.kt` would miss the `Service` and the `ViewModel` where
  the lesson's mistakes were actually made.
- **The engine passes `--scopes` on the recall command line** (the proposal's first wording) — rejected:
  `ENGINE.md` is injected doctrine, the Brief guard checks the recall heading, and every place that runs
  `check` (the compile wrapper, the hand-in guard) would need the same flag. A file the port reads beside
  the entries changes none of them, and the engine cannot write `.harness/org/`, so it cannot widen its own
  scopes either.
- **Scopes in the consumer repository** (a tracked `.harness/knowledge/SCOPES`) — nearly chosen: it would
  travel with the repository to another machine. Rejected for now because `.harness/knowledge/` is written by
  Dreaming and, until a repository is converted, by the engine; declaring what knowledge a repository gets
  is the owner's decision, and the owner already keeps `knowledge_path` and `language` in
  `~/.foreman/config.json`. This is the option to revisit if a second person runs Foreman on the same
  repositories.
- **Undeclared gets everything** — the owner chose the stricter default (above). It would have kept the ad
  rule in Kanso until somebody wrote `"Kanso": []`, which is the failure that started this.
- **Folders per scope** (`entries/ads/…`) — rejected: an entry has one folder but may hold in several kinds
  of app, and the existing areas (`ui`, `testing`, `build`) already say what an entry is about.

## Consequences

- A scope lives in the entry, so it survives Dreaming: `/dream org` is shown each entry's scope in its
  index, and an edit that names no scope keeps the one the entry has (`entry.keep_owner`), the way an
  owner-written entry stays `author: human`.
- Checks follow recall: a learned rule with a `check` and a scope runs only in repositories of that scope.
- The scope vocabulary is free text kept consistent by hand. `entry.py` checks the shape (kebab-case, a
  non-empty list), not that a name is one anybody declared.
- **Not solved:** scopes are per machine. A run started on another machine, or by a `/foreman` older than
  this change, finds no `SCOPES` file and gets only unscoped entries. The runtime's first lines say
  `scopes: none`, which is the only signal.
- **Not solved:** Dreaming does not yet know which repository declared which scope (`config.json` keys
  repositories by their root, Dreaming by their knowledge store), so `/dream org` cannot propose a scope
  from where a lesson was learned; it can only reuse the names the index shows.
- **Open:** whether the Registry's other proposals (declarative regex checks, a sweep before a check may
  block, negative DoD criteria from a scope's checklist) build on this; proposal 5 needs it.
