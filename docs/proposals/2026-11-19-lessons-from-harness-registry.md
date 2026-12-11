# What Foreman can learn from the Harness Registry: five proposals, nothing built

> **Updated 2026-12-11:** proposal 1 was built as
> [ADR-058](../adr/ADR-058-an-organisation-entry-may-name-the-kinds-of-app-it-holds-in.md). Proposals 2, 3, 4 and 5
> are taken up again, with new evidence and the owner's rulings, in
> [2026-12-11-learned-checks-after-the-harness-registry.md](./2026-12-11-learned-checks-after-the-harness-registry.md).

Written 2026-11-19. **Status: proposed, nothing built.** The question was the human's: if the goal is to
improve Foreman, what can it learn from the way the team's Harness Registry is designed? This file keeps
the comparison, the measurements and the five proposals so the work can be picked up later without
redoing it. Nothing is changed in `ENGINE.md`, `POLICIES.md`, `run.ps1`, `SKILL.md` or Foreman-Knowledge.

**What would start it:** the human picks a proposal. The recommended first one is **1 (scope)**: it is the
only one with a measured failure behind it today, and proposals 3 and 5 build on it.

## The two systems

**Harness Registry** — the `registry/` folder of `D:\Astronex\Astronex-Loop-And-Harness-Wiki` (the team's
harness, merged in by git subtree, harness ADR-086). Per-app data (`projects/<APP>.json`: Firebase, Drive,
GitHub, bug board, checklist sheet, Discord thread per version, roles), `team.json`, bug patterns per app
line (`categories/ai-image-video/BUGS.md` `AIV-xx`, `categories/english-learning/BUGS.md` `ENG-xx`), a tier
shared by every line (`shared/ads/BUGS.md` `ADS-xx`), 18 company rules (`DECISIONS.md` ADR-R001…R018), and
deterministic line checks (`checks.json`). Tool: `registry/bin/hreg` (`bugs --task`, `check`, `bugs --new`,
`--unpromoted`, `notify`). Harness ADR-085 injects the patterns into the prompt and gates added lines;
ADR-087 reminds (does not block) about lessons not yet promoted.

**Foreman** — Repository Knowledge in `.harness/knowledge/` plus Organisation Knowledge in
Foreman-Knowledge (`entries/<area>/<id>.md`), curated by Dreaming from transcripts (ADR-050), reached only
through `knowledge.py` (`constraints`, `recall`, `add`, `check`; ADR-051, ADR-052), enforced by the Brief
guard and the hand-in guard (ADR-052, ADR-055).

### Measured 2026-11-19

| | Registry | Foreman |
|---|---|---|
| Content | 166 patterns (AIV 94, ENG 33, ADS 39), 18 company rules | 41 organisation entries |
| Line checks | 53 regex rules (AIV 30, ENG 10, ADS 13) | 4 Python functions (`trailing_lambda`, `kdoc_author`, `hardcoded_ui_string`, `string_in_every_locale`) |
| Store size | `BUGS.md` files 230 KB in total (`ai-image-video` alone 140 KB) | 61 KB of entries |
| Recall, task "notification" | `hreg bugs HCM155 --task "notification"`: **12 KB**, 8 patterns, full text | `knowledge.py recall` on `…/notification/ReminderNotification.kt` + `…/ui/home/HomeScreen.kt`: **2.4 KB**, 8 summary lines |
| Recall, task "rewarded ad unlock style" | **42 KB**, 29 patterns | (same shape: summary lines only) |
| Recall, task "paywall subscription" | 3 KB, 3 patterns | |

Of the company rules, only ADR-R015 (the "Ad" badge) and the banner-at-the-bottom rule exist as
Foreman-Knowledge entries. R006 (event tracking), R007 (Compose 1.9.4), R008 (app locale), R016
(notification cold start), R017 (launcher icon) and R018 (permission prompt once per session) do not.

### Verdict of the comparison

Foreman's design is the stronger and the more current one: knowledge distilled from transcripts with
counted evidence, recall by the files and errors of the task with summaries first, retirement when code
changes or an entry does not help, and hooks that refuse a Brief or a hand-in instead of reminding. Per task
it costs roughly 5-15× fewer tokens than the Registry's full-text injection; Dreaming's own out-of-band cost
was not measured. The Registry is stronger in coverage: it reaches the whole team and every session, it
scopes lessons to an app line, and adding a check costs one JSON object rather than a Python function and a
pull request.

## The five proposals, ranked

### 1. A scope tier between repository and organisation

- **Registry:** `categories/<cat>/` and `shared/ads/`; every project declares a `category`, and `hreg bugs`
  reads only its own line plus the shared tier.
- **Evidence Foreman needs it:** the recall above, for `ReminderNotification.kt`, returned
  `imaging/copy-a-bitmap-never-rebuild-it-through-getpixels` and `build/media3-unstable-api-opt-in-for-lint`,
  neither related to notifications, because organisation entries trigger on globs as wide as `**/*.kt`. The
  ADR-R015 entry (`ui/ad-badge-on-rewarded-locked-content`) can likewise be recalled in Kanso, which has no
  ads.
- **Change:** a `scope` field in `schema/knowledge-entry.md` (for example `["ads"]`,
  `["ai-image-video"]`); a repository → scopes map in `~/.foreman/config.json`; `recall` keeps an entry with
  no `scope` or with a scope the repository has. Foreman passes the repository's scopes to `recall`.
- **Cost:** about half a day, mostly in Foreman-Knowledge (`match.py`, `entry.py`, tests).

### 2. Declarative regex checks with samples and a severity

- **Registry:** each rule in `checks.json` has `match` / `not_match` / `path` / `kind` (`added-line`,
  `added-file`), `severity` `block` or `warn`, a per-app waiver (`harness.config.json →
  .verify.category_check`), and `positive` / `negative` samples in `registry/tests/check-samples.json` that
  `hreg selftest` runs.
- **Evidence:** 4 checks against 53; every Foreman check is a function in `checks.py` and a pull request, so
  Dreaming cannot propose one.
- **Change:** an entry may declare a regex check in its frontmatter; `entry.py validate` runs its samples and
  refuses a draft whose samples fail. Python functions stay for checks a line regex cannot express (the
  multi-line trailing-lambda parse, the cross-file locale check).
- **Cost:** about one day.

### 3. Sweep every repository before a check may block

- **Registry:** a new rule is first run with `hreg check --sweep` on every team repository; it becomes `block`
  only if it flags no correct code, otherwise it stays `warn` (`categories/README.md` rule 8).
- **Evidence:** `checks.py` says its checks "err toward silence: a false alarm costs a Worker an attempt",
  but nothing measures false alarms before a check ships.
- **Change:** `/dream org` runs a proposed check over every dreamed repository and reports its hits in the
  pull request; a check enters as `warn` and becomes `block` only at zero false hits.
- **Cost:** about half a day, after proposal 2.

### 4. Learn from the bugs QC finds, not only from transcripts

- **Registry:** lessons come from the bug board and `docs/bugs-log.md` — defects testers found on devices
  after a build shipped.
- **Evidence:** Dreaming reads sessions only, so it never sees a defect found after hand-off. ADS-37 (the
  "Ad" badge) recurred in seven apps (HCM144, HCM140, HCM155, HCM157, HCM136, Lura, Renix), each time found
  by QC.
- **Change:** a second Dreaming source: issues with Status `Fix` on a repository's bug board, with their fix
  commits.
- **Cost:** about one day. **Needs the human:** which repositories may have their board read, and whether
  that reaches company repositories ADR-050 kept out of Dreaming.

### 5. A scope's checklist becomes negative DoD criteria

- **Registry:** each `BUGS.md` opens with a "before delivering a build" checklist (`shared/ads` has 12 items:
  no `CLEAR_TOP`, native ad background differs from the screen's, …).
- **Evidence:** ADR-028 — a DoD of only "X works" criteria cannot catch what should be gone.
- **Change:** when drafting the DoD of a repository with the `ads` scope, the engine turns that scope's
  checklist into criteria, each with a `Proof:` line.
- **Cost:** about half a day, after proposal 1.

### Smaller: stable short ids

Codes like `ADS-37` plus `Refs:` in commit messages would let `confidence.helped` be counted from the git
log instead of inferred from transcripts, and link an entry to the bug board. Lower value than the five
above.

## What not to take

- **Operational data** (Discord threads, roles, git identities, secrets, bug board ids): the engine never
  notifies anyone, so it has no use for them.
- **Inferring areas from keywords in the task description:** weaker than Foreman's `paths` / `errors`
  triggers.
- **Injecting full pattern text:** 42 KB for one task, against 2.4 KB of summaries.
- **A store that never forgets:** Foreman already retires entries.

## Open, for the human

The Registry's rules live in a `CLAUDE.md`, so interactive sessions apply them; Foreman's Organisation
Knowledge reaches Foreman runs only, by the human's decision in ADR-050. Exposing `recall` to interactive
sessions would reverse that decision, so it is not proposed here.

Found while measuring: on Windows, `hreg bugs` crashes with `UnicodeDecodeError: 'charmap' codec can't
decode byte 0x8f` unless `PYTHONUTF8=1` is set — a new developer running it the default way meets it at
once. That is a defect in the team harness, not in Foreman.
