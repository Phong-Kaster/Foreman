# Learned checks that can be added without code, that block only what they have earned, and that reach the code a run touches

Written 2026-12-11. **Status: proposed, nothing built.** The owner asked whether Foreman, through
Foreman-Knowledge, already works the way the team's Harness Registry does when it checks an app against the
bugs of its app line: at four moments of a session (① sweep the whole repository at session start, ② put the
relevant patterns into the prompt before code is written, ③ block new lines that repeat a known bug at verify,
④ turn every fixed bug into a pattern). Then the owner asked for the parts worth taking, written as a proposal.
Nothing is changed in `ENGINE.md`, `POLICIES.md`, `run.ps1`, `SKILL.md` or Foreman-Knowledge.

This follows [2026-11-19-lessons-from-harness-registry.md](./2026-11-19-lessons-from-harness-registry.md). Its
proposal 1 (scope) became [ADR-058](../adr/ADR-058-an-organisation-entry-may-name-the-kinds-of-app-it-holds-in.md).
Its proposals 2, 3 and 5 are taken up again here with three weeks of new evidence (the Photo-Edit-Toolbox
roadmap, P0 to P9), and one new gap is added: the learned checks stop at the lines a diff added.

**What would start it:** the owner picks a proposal. The recommended order is 1 → 2 → 3 → 4; proposal 5 waits
until a repository Foreman runs on has a bug board (see "Decided by the owner" at the end). Each one is proven
on Foreman-Proving-Ground before it is called done.

## Where Foreman stands, moment by moment

Measured on Foreman `main` `4a72979` and Foreman-Knowledge `61ade73`.

| Registry moment | Foreman today | Verdict |
|---|---|---|
| App line (`category`) plus a shared tier (`shared/ads`, `shared/app-size`) | An organisation entry's `scope`, declared per repository in `~/.foreman/config.json` (ADR-058). 22 of 114 organisation entries are scoped. No scope exists yet for `ai-image-video` or `english-learning`. | Equivalent |
| ① Session start: `hreg check --sweep` over the whole repository, cached by HEAD, ADS hits become P0 backlog items | `knowledge.py check` reads only the lines added since HEAD (`knowledge.py:135`). Nothing looks at code a run does not change. | **Missing** |
| ② Before code: the patterns of the areas the feature touches go into the prompt | The Brief guard runs `recall` for every Worker over its Declared File Scope, its Topics and its last failure, and writes the Recalled knowledge section itself (ADR-051, ADR-052, ADR-062). | Present |
| ③ Verify: the line checks run on added lines, `block` fails the feature, waivers need a reason | The checks run inside the Worker's compile step (`foreman-compile.ps1:75`) and at hand-in (`foreman-handin-guard.ps1`, ADR-055), which is earlier than the Registry's gate. But there are 4 checks, all Python functions, no severity, no waiver, and after 3 refusals the Worker hands in anyway. No later step runs them again. | Present, but weak |
| ④ After a fix: `hreg bugs --unpromoted` reminds, `hreg bugs --new` writes the pattern | Dreaming runs by itself at the end of every run and proposes what the run taught as a pull request (ADR-054). It reads session transcripts only: not a bug board, not a bugs log. | Present, different source |

## Measured 2026-12-11

**The two sets of checks.** The Registry has 60 line rules in four `checks.json` files (AIV 30, ENG 15, ADS 13,
SIZE 2): 46 on added lines, 3 on added files, 11 on the repository as a whole (`repo-require`, e.g. "the app uses
FCM but the manifest declares no default notification icon"); **49 `warn`, 11 `block`**; 14 switched on only
when the repository uses the library concerned (`when_repo`). `registry/tests/check-samples.json` holds 56
positive/negative samples that `hreg selftest` runs. Adding a rule is one JSON object. Foreman-Knowledge has
**4 checks** (`trailing_lambda`, `kdoc_author`, `hardcoded_ui_string`, `string_in_every_locale`), each a function
in `checks.py` and a pull request; Dreaming cannot propose one.

**Rules a Worker had and broke anyway.** The 24 Dreaming reports of the Photo-Edit-Toolbox store
(`.harness/knowledge-store/.harness/knowledge/dreaming/`) mark a retry cause `ignored` **49 times**: the lesson
was in the Worker's Brief and the Worker broke it. The most frequent:

| Lesson ignored | Times |
|---|---|
| `kdoc-and-by-name-lambdas-reach-test-tables-and-companions` | 6 |
| `test-only-helpers-stay-in-test-sources` | 5 |
| `new-public-member-reaches-every-doc-list` | 4 |
| `every-fun-class-sample-tests-included` | 4 |
| `region-row-that-draws-nothing-stays-out-of-the-render` | 3 |

The 2026-11-19 proposal measured the cost of the opposite failure, `not_delivered` (34 times), and ADR-062
answered it. `ignored` is what is left once delivery works, and a prompt cannot fix it: the rule was already in
the prompt. A rule enforced by a script is a rule (ADR-002).

**Ten of the 49 were rules that already have a check.** `kdoc-and-by-name-lambdas-reach-test-tables-and-companions`
(6), `compose-lambda-names-and-test-imports` (2), `kotlin-no-trailing-lambda` (1) and
`kdoc-author-on-every-declaration` (1) are all about `@author` KDoc or by-name lambdas, which `kdoc_author` and
`trailing_lambda` check. Each still reached a Reviewer. The reports say how: "Reviewer cuối chặn KDoc lớp
PhotoRenderer viết lại mà mất @author", and "addText, reflowed, publishSession bị sửa thân mà thiếu KDoc @author".
In both, the Worker changed lines *inside* or *above* a declaration whose own line it did not touch, and
`check` keeps a violation only when the line it is reported on was added (`knowledge.py:156`). **To be
reproduced before anything is built on it**; it is the likeliest reading, not a proven one.

**Not measured:** how often a Worker used up its 3 hand-in refusals and reported with violations left. A quick
count over the toolbox transcripts gave a number too noisy to quote. Proposal 3 starts by measuring it.

## The proposals, ranked

### 1. A check can be declared in an entry, with samples, so Dreaming can write one

- **Registry:** a rule is a JSON object: `path`, `match`, `not_match`, `kind` (`added-line`, `added-file`,
  `repo-require`), `message`, `severity`, optional `when_repo`; its samples live in `check-samples.json`.
- **Evidence:** 4 checks against 60; 49 `ignored` retries, several of them about a line a regex can see. Two
  candidates from the toolbox, to be confirmed against its code: `sample-controls-use-theme-roles-and-48dp-targets`
  (a Reviewer blocked `Color.White` in sample code, the rule in the Brief) and the organisation entry
  `copy-a-bitmap-never-rebuild-it-through-getpixels` (a `getPixels` copy, ignored in the same task).
- **Change:** an entry may carry a `check` object instead of a function name:
  `{"kind": "added-line", "path": "…", "match": "…", "not_match": "…", "message": "…", "positive": […], "negative": […]}`.
  `entry.py validate` refuses an entry whose regex does not compile, or whose samples it does not catch and pass
  the way they say. Dreaming may draft such a check like any other field; the owner sees it in the pull request.
  The Python functions stay for what one line cannot express (the multi-line trailing-lambda parse, the
  cross-file locale check). The kinds `added-file` and `repo-require` arrive with proposal 4.
- **Cost:** about one day, in Foreman-Knowledge (`entry.py`, `checks.py`, `knowledge.py`, tests). Nothing in
  Foreman changes: the port hides it (ADR-051).

### 2. A severity, a sweep before a check may block, and a waiver only a person writes

- **Registry:** 49 of 60 rules are `warn`. A new rule is first swept over every team repository and becomes
  `block` only if it flags no correct code (`registry/categories/README.md`, lines 36-37 and 45). An app waives a
  rule in `harness.config.json → .verify.category_check.allow`, with a reason, never by a comment in code.
- **Evidence:** today every Foreman check blocks: it fails the compile step and refuses the hand-in up to three
  times. A false alarm therefore costs a Worker up to three attempts, which is why `checks.py` says its checks
  "err toward silence". With proposal 1 letting Dreaming add checks, that cost would grow with every check.
- **Change:** `severity` on every check, `warn` by default. A `warn` hit is printed by the compile step, marked
  "may be a false alarm: change the line only if it is really wrong", and does not fail the step; the hand-in
  guard ignores it; the Reviewer is given the list of `warn` hits and says which were real. A `block` hit fails
  the step and the hand-in, as today. `/dream` and `/dream org` run a new or changed check with `--sweep` over
  every dreamed repository and put its hits in the pull request, and count the `warn` hits Reviewers confirmed;
  a check is raised to `block` in a later pull request once it has confirmed hits and no hit on correct code,
  and the owner's merge is the approval. A waiver lives in `.harness/waivers.json` in the consumer repository
  (entry id, file glob, reason), committed with the code, written only by a person and denied to the engine,
  like `.git/foreman-mode`: the engine must not be able to make a check disappear (ADR-037). A waiver has no
  date of expiry; a Dreaming pass that finds a waiver matching no hit any more proposes removing it.
- **Cost:** about half a day after proposal 1.

### 3. Close the two ways a checked rule still reaches the Reviewer

- **Registry:** a `block` hit at verify means the feature is not passing.
- **Evidence:** 10 of the 49 `ignored` retries were rules with a check (above).
- **Change, in two parts:**
  - *Reach.* A check may report on the declaration that owns a changed line, not only on the changed line itself:
    edit the body or the KDoc of `fun publishSession`, and `kdoc_author` judges `publishSession`'s KDoc.
    Reproduce the PhotoRenderer and `publishSession` cases on the toolbox branch first; build only if they fail
    today.
  - *A gate after the Worker.* Measure first how often a Worker reports after its third refusal. Then, where the
    number is not negligible: the Verifier runs `knowledge.py check --base <merge-base>` over the whole Loop
    Branch, and the run cannot reach `DONE` while a `block` hit remains that no waiver covers; it reaches
    `DONE_PARTIAL` and names the hits. This is the Registry's ③, moved to the one place that sees every Worker's
    lines together.
- **Cost:** about one day, mostly the reproduction and the measurement. Touches `foreman-compile.ps1`,
  `foreman-handin-guard.ps1`, the Verifier's agent file and Foreman-Knowledge's `check`; `ENGINE.md` only if the
  Verifier's step must name the command, and then with the run that earned it (the Ratchet).

### 4. A sweep at launch that reports old debt and turns the debt a PRD touches into DoD criteria

- **Registry:** ① runs every rule over the whole repository at session start, cached by HEAD (about 1.9 seconds
  when cached), and turns an `ADS-*` hit into a P0 backlog item.
- **Evidence:** proposal 3's reach fix covers the declaration a Worker edits, not the rest of a file it opens or a
  file it never opens. Nothing in Foreman today can say "this repository already breaks rule X in 12 places".
  The toolbox lesson `change-under-core-without-raising-libraryversion` (ignored once) is a rule about the
  repository, not a line: something changed under `core/` and `libraryVersion` did not. The Registry has 11
  rules of that kind; Foreman has none.
- **Change:** `/foreman` runs `knowledge.py check --sweep` once per launch, cached by HEAD in `.harness/run/`, and
  `FOREMAN.html` lists the hits. When the engine drafts the DoD, a hit in a file the PRD changes becomes a negative
  criterion with a `Proof:` line ([ADR-028](../adr/ADR-028-the-definition-of-done-names-what-the-prd-makes-unnecessary.md) — a DoD that only
  asserts presence cannot catch what should be gone). A hit anywhere else is only reported: the engine does not
  add work the PRD did not ask for, which is where this departs from the Registry's automatic P0 items. The
  `added-file` and `repo-require` kinds from proposal 1 run here and at the Verifier.
- **Cost:** half a day to a day, after proposals 1 and 2 (a sweep of `warn` checks that block nothing is what
  makes a launch-time sweep cheap to show).

### 5. Learn from the bugs testers find, with short ids (needs the owner)

- **Registry:** ④ starts from `docs/bugs-log.md` and fix commits; patterns carry short ids (`ADS-13`) that commits
  and the bug board cite.
- **Evidence:** unchanged since 2026-11-19. Dreaming reads sessions only, so a defect found on a device after
  hand-off never reaches it. ADS-37 (the "Ad" badge) recurred in seven apps, each time found by QC.
- **Change:** a second Dreaming source, the issues with Status `Fix` on a repository's bug board and their fix
  commits; plus a short id per entry so `Refs:` lines can count `confidence.helped` from the git log.
- **Cost:** about a day. **Allowed by the owner, 2026-12-11, and parked:** Foreman runs only on the owner's own
  projects, none of which has a bug board, so there is nothing to read yet.

## What not to take

- **Inferring areas from keywords in the feature text** (`areas.json`, 31 areas): Foreman recalls by files,
  errors and Topics (ADR-062), which the 2026-12-07 measurement showed is what reaches a Worker.
- **Injecting whole pattern text** (up to 42 KB for one task, 2026-11-19): ADR-062 gives a Topic's rule verbatim
  and keeps the incident log out.
- **Automatic work outside the PRD** (the Registry's P0 backlog items): a run builds what its PRD asked for;
  proposal 4 reports old debt and uses only the part the PRD touches.
- **A `--unpromoted` reminder:** Dreaming already runs at the end of every run without anyone remembering it
  (ADR-054).
- **Copying the Registry's ~200 patterns into Foreman-Knowledge:** two stores of the same company rules would
  drift, and company apps are built with the team's harness, not Foreman. Revisit if Foreman starts running on
  them; then reading the Registry through an adapter beats a copy.

## Decided by the owner, 2026-12-11

- **Bug boards.** Dreaming may read a repository's bug board. Foreman runs only on the owner's own projects,
  not on company work, so this is unlikely to happen; proposal 5 stays parked until a repository Foreman runs on
  has one. **What would change it:** Foreman running on a project with a bug board.
- **Waivers.** In `.harness/waivers.json`, written only by a person, denied to the engine; no date of expiry,
  Dreaming proposes removing a waiver that matches nothing. **What would change it:** a waiver that outlives its
  reason because its glob still matches a hit nobody looks at again.
- **`warn` hits.** Shown to the Worker, marked as a possible false alarm and never blocking, and to the Reviewer,
  whose confirmations are the evidence for raising a check to `block`. **What would change it:** Workers
  changing correct code to silence `warn` hits.
