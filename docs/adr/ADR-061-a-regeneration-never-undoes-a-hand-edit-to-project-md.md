# A regeneration never undoes a hand edit to PROJECT.md: the file carries a fingerprint, and an edit stops the next rebuild

On 2026-12-03 the owner moved the Photo-Edit-Toolbox runs from the Galaxy A13 to the Galaxy A14. The supervisor
wrote the ruling into the knowledge store's `PROJECT.md` (`e1bc7eb`), the Constraint every Worker Brief carries
verbatim. P9's second dream pass put the old A13 line back; the supervisor restored it by hand (`fc977c3`), and P6's
first dream pass reverted it again. Only the PRD's own device rule kept the runs on the right phone (finding 101 in
[the run findings](../proposals/2026-11-17-photo-edit-toolbox-run-findings.md); item 15 of
[the to-fix list](../proposals/2026-12-02-foreman-fixes-by-severity.md)).

The cause is by design. Since [ADR-050](./ADR-050-dreaming-lives-in-foreman-knowledge-and-curates-knowledge-out-of-band.md)
`PROJECT.md` is generated from the entries by Foreman-Knowledge's `project.py`, and every dream pass, every
`knowledge.py add` and every conversion rewrites it whole. The Constraint came from
`lessons/use-device-but-galaxy-a13-r58w1120qva.md`, which still said A13, so each rebuild wrote that entry's text
over the person's. The file's header says "Do not edit", but nothing stopped an edit or noticed one, and the rebuild
undid it silently.

## What was decided

`project.py generate` ends `PROJECT.md` with a fingerprint line, the sha256 of everything above it with line
endings normalised to `\n` (git may check the file out with CRLF on Windows). Before any rebuild, `assert_kept`
compares the file with its fingerprint. A file that no longer matches was edited by hand, and the rebuild stops
with `HandEdited`, writing nothing. The message lists every Constraint that now differs from what its entry
generates and names that entry's file, which is where the change belongs. An edit outside the Constraints is
reported against `repository.md` or the reference topics, its sources.

The dream's `apply` and the engine's `knowledge.py add` call it before they write any entry, so a pass or a filed
draft stops cleanly instead of writing entries and then failing to regenerate. `project.py generate <dir>
--discard-hand-edits` is the explicit way to drop an edit. A file with no fingerprint, hand-written before its
conversion or generated before this change, counts as unedited and is stamped on its next rebuild.

## Considered Options

- **Keep the person's line: merge hand edits back into the entries automatically** — rejected: a changed
  Constraint line cannot be mapped back to an entry with certainty once the order or the text moved, and a wrong
  guess would rewrite the wrong rule.
- **Warn and rebuild anyway** — rejected: that is the observed failure with a log line added. A dream pass runs
  headless, and nobody reads its warnings before the next run reads the reverted Constraint.
- **A supervisor command that rewrites a Constraint entry** — deferred, not rejected: it is the convenient way to
  write the change into its source, but the stop alone removes the silent revert, and editing the named entry by
  hand works today. This was the closest call.
- **Deny edits to `PROJECT.md` by permission rule** — rejected: the engine is already denied; the person and the
  supervisor are not governed by the engine's permissions, and they are the ones who edited it.

## Consequences

- Proven on a copy of the toolbox's knowledge store (2026-12-03): after one rebuild stamped the file, a hand edit to
  the device Constraint made `knowledge.py add` print `REFUSED PROJECT.md was edited by hand ... constraint 6 ...
  its source is lessons/use-device-but-galaxy-a13-r58w1120qva.md` and exit 1, with no entry written.
- Foreman-Knowledge's dream tests grow from 102 to 109: a fingerprint on every file, a free rebuild, a stopped
  rebuild naming its entry, the explicit discard, CRLF not counted as an edit, an unstamped file, an edit outside
  the Constraints, and a draft never filed over an edit.
- Every store's `PROJECT.md` gains one line at its end, on its next rebuild.
- **Not solved:** the dream skill reports the stop but cannot resolve it; a person (or the supervisor) must move
  the change into its entry before the next pass lands.
- **Open:** whether the supervisor needs a `knowledge.py constraint` command to edit a Constraint entry safely.
  Wait for the first time editing an entry by hand goes wrong.
