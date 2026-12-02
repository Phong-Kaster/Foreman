# Foreman's HTML Pages Share One Documentation Style

Every human-facing HTML page Foreman produces follows this. Today that is `FOREMAN.template.html`
(rendered into `FOREMAN.html` by `run.ps1`), `docs/*.html` (the guide on GitHub Pages), every field
report (`foreman-field-report.html` and its successors) and any one-off report written here. A new page
starts from one of the first two and keeps their tokens. These are operator preferences, not Ratchet
lessons: they govern how a page is presented, not what the engine may do.

**Decided by the human, 2026-11-13**, after `SUGGESTIONS.html` was redesigned this way: "from now on use
this design for the HTML Foreman creates", including the documentation page. It replaced the earlier
light/dark paper style (Archivo + Source Serif + JetBrains Mono) and the guide's separate Inter design.
**What would change it:** the owner asking for a light theme, or a page whose reader cannot be assumed
to have Consolas and needs Vietnamese — then pick a web font only after rendering every accented
Vietnamese letter (see Type).

## Look

- **Dark only.** `color-scheme: dark`, no light theme, no theme toggle. Ground `#15171C`, never pure black.
- **Like an official platform doc** (Android Developers, Apple Developer): a sticky top bar, a navigation
  rail on the left, a reading column of at most ~880px, sections as `h2`, entries as cards.
- **Tokens, verbatim** (copy them from `FOREMAN.template.html`, do not re-derive):
  `--bg #15171C`, `--bg-deep #101216`, `--panel #1B1E24`, `--raised #21252C`, `--code #0F1115`,
  `--line #2E333C`, `--text #C9CFD8`, `--strong #F2F4F7`, `--muted #949CA8`, `--accent #7DB5FF`,
  `--ok #7FD6A4`, `--warn #F1C46E`, `--bad #FF948A`, `--violet #C6AAFF`, each accent with a 10–12% tint
  and a ~36% line. Every pair clears WCAG AA (body 11.4:1, muted ≥5.5:1); a new colour is measured
  before it ships, not eyeballed.

## Type

- **One face: Consolas**, the owner's terminal font —
  `Consolas,"Cascadia Mono","SF Mono",Menlo,"DejaVu Sans Mono",ui-monospace,monospace`. Nothing is
  fetched from the network.
- **Not Intel One Mono.** Its Google Fonts build drops or misplaces the marks of every accented
  Vietnamese letter in Chromium ("Cần quyết" → "Can quyet", "Tìm" → "Tım"), measured 2026-11-13.
  VS Code names it in `editor.fontFamily`, but it is not installed on the owner's machine.
- **Headings and body must be told apart at a glance:** h1 34px, h2 23px, card titles ~16.5px, all
  700 in `--strong`; body 15px/1.8 in `--text`; labels 12–13px in `--muted`. Nothing functional
  under 11px. Prose stops near 76ch.

## Structure and behaviour

- **The topbar is sticky and a direct child of `<body>`**, outside the layout and the masthead, so it
  goes on sticking after the masthead scrolls away (a bar nested in the masthead scrolls off with it).
  Opaque `--bg-deep` with a `--line` hairline.
- **Language switching is a dropdown (`<select>`), never a two-button toggle.** Mono 11px, uppercase,
  `--line` border, CSS-drawn chevron, explicit `background`/`color` on `option`. Keep the choice in
  `localStorage`. English is the at-rest default of `FOREMAN.html`; the guide follows the browser.
- **The hidden language is hidden with `!important`**
  (`:root:not([data-ui-lang="vi"]) [data-lang="vi"]{display:none!important}` and its mirror). A bare
  `[data-lang]` rule loses to any component rule that sets `display`, and the page then shows both
  languages at once — `SUGGESTIONS.html`'s `.kid .lbl` did, unnoticed, until 2026-11-13.
- **Navigation rail:** the sections (with counts) and an "On this page" outline of the active
  section's headings and entries, highlighting the one being read. At ≤960px the rail becomes a
  sticky row or grid of the sections and the outline hides; no horizontal page scroll at 375px.
- **The guide is a book, laid out like a platform doc** (decided by the human, 2026-12-02, pointing at
  developer.android.com): one page per part of README; on the left the whole book, each part opening
  and closing when its title is clicked, its first entry "Overview" opening the page; on the right
  "On this page", the page's headings on a line that marks the one being read, from 1240px; a
  breadcrumb over the page title; previous and next at the bottom. Below 960px the left rail slides in
  from the menu button. A diagram comes with its takeaway and numbered reading notes, never alone
  (same day).
- **Callouts** are bordered tinted boxes with a labelled header and a drawn SVG icon ("Note" blue,
  "Important" amber) — not a thick coloured left stripe. **Cards** are `<details>` where there is a
  list to scan. Status chips are pills in the matching accent.
- **No decoration that is not information:** no glow, no gradient text, no entrance animation on
  every paragraph, no emoji or glyph standing in for an icon, no eyebrow label above a title (put
  dates and branches in a dateline under it).

## Check before calling a page done

Render it (`FOREMAN.html` with a real run's data: `run.ps1 -Page` on a clone), at 1366px and
375px, in both languages, and count that no element of the other language is visible. Run
`npx impeccable detect <rendered URL>`; a static-file scan reports false contrast and padding findings
that a rendered scan does not.
