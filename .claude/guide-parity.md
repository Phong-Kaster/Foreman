# The Interactive Guide Tracks README.md

## Objective

`README.md` is the file GitHub renders on the repository's home page, and it stays the source of
truth for what Foreman is and how to use it. The guide (`docs/*.html`) is a second, parallel presentation of
the same content — bilingual (English/Vietnamese), in the same dark documentation style as
`FOREMAN.template.html` (`.claude/field-reports.md`; the separate Inter design and its animations
were retired on 2026-11-13), published via GitHub Pages (`/docs` on `main`). It does not replace README, does
not change README's role, and is not linked to from it as an authority — it is a nicer way to read
the same thing.

Since 2026-12-02 the guide is a book of pages, one per part of README, laid out like a platform doc
(the owner pointed at developer.android.com): the book on the left, each part opening and closing on
its title; the page's own outline on the right; previous and next at the bottom.

| Part of README | Page |
|---|---|
| the opening, `1. What is it?` | `docs/index.html` |
| `2. How to use it` | `docs/how-to-use.html` |
| `3. How this repo applies loop engineering` | `docs/loop-engineering.html` |
| `4. How Foreman works, in detail` | `docs/how-it-works.html` |
| `What's in this repo` | `docs/repository.html` |
| `What Foreman depends on` | `docs/dependencies.html` |
| `Status` | `docs/status.html` |

The pages share `docs/assets/guide.css` and `docs/assets/guide.js`. The left-hand book is not written
in any page: `guide.js` draws it from one list, `BOOK`, which names every page and the sections it
lists. The right-hand outline is read from the page's own headings, so it needs no upkeep.

A copy that isn't the source of truth drifts the moment nobody remembers to update it. The rule here
is the same one `distributable-parity.md` states for the runtime's two copies: **the human decided to
keep two presentations of one truth in sync, and nothing except discipline enforces that.**

---

# The rule

**Whenever `README.md` changes, update the guide page that carries that part, in the same commit.**

This is a full re-port, not a patch-and-hope: the guide mirrors README's content 1:1 (Q3 of
the design session that created it — full port, not a curated subset), so a section added, removed,
or reworded in README must be reflected in both the English and Vietnamese copy on the matching
page, in the matching section (`id="..."` anchors matching README's heading structure). A section
added or removed is also added to or removed from `BOOK` in `guide.js`; a new part of README is a new
page, added to `BOOK` in README's order so previous and next stay right.

What does **not** need to track README line-for-line:

- The visual presentation itself (diagrams, card layout, color tokens) — that is the guide's
  own design, independent of README's Markdown formatting.
- Content that exists only in `docs/architecture.md`, `docs/consumer-guide.md`, or the ADRs — the
  guide links out to those the same way README does, and does not inline them.

---

# Why this is not (yet) mechanically enforced

This repository's own doctrine (`.harness/loop/POLICIES.md`, the Ratchet, ADR-019) holds that a rule
enforced by a script is a rule, and a rule living only in a document is a wish — and prefers the
former. This file is deliberately the latter, for now: the guide is a human-facing marketing
page, not doctrine injected into the engine's system prompt, and nothing has yet been lost to drift
that would earn a pre-commit check (a CI diff comparing README's heading list against
the guide's anchor ids, for instance). If a future edit to README is merged without the
matching guide update going stale and unnoticed, that is the failure that earns the mechanical check —
follow `distributable-parity.md`'s own reasoning for the precedent.

---

# Related, not identical: `distributable-parity.md`

`ENGINE.md`, `POLICIES.md`, `baseline.json`, `run.ps1`, `models.json`, and the `templates/`/`agents/`
directories are byte-identical copies verified by `git hash-object` — an exact mechanical parity.
The guide is not a copy of README.md; it is a re-authored, bilingual, differently-designed
presentation of the same content. "In sync" here means *no section of README is unrepresented*, not
*byte-identical* — there is no automated diff to run, only a human read-through.
