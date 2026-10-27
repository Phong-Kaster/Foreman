# Kanso: the Edit screen gets a fixed photo, a row of tools, and a session that remembers

Today the Edit screen shows every control at once in one 260 dp strip under the photo
(`app/src/main/java/com/phongkaster/kanso/ui/tool/EditPanel.kt`). A slider springs back to the middle the
moment I let go, changes stack on top of each other, and the photo resizes whenever the panel grows.

This run is the first part of turning Edit into an editor I can see: a photo that never moves, a row of
four tools that each open a sheet, one set of settings for the whole session, and Undo. It is decided by me,
2026-10-23. It is a slice of a larger rework: Crop's real cropper, Compare, Done and Result, the Discard
prompt and the Galaxy A13 checks are **not** part of this run.

## What this run delivers

1. **A fixed preview and a row of four tools.** The photo takes 60% of the screen below the top bar and
   **never changes size**, whatever is open. Under it, a horizontal row of four entries, each an icon over
   its name: **Crop**, **Rotate**, **Adjust**, **Filters** (a new enum `EditTool` with `CROP, ROTATE, ADJUST,
   FILTERS` in `data/edit/edit/`). Tapping one opens a bottom sheet that fills the rest of the screen below the
   photo, with no scrim, so the photo stays bright. The open entry is highlighted, and an entry whose settings
   are not neutral carries a small dot. The **Crop** and **Filters** sheets exist but only say they come in a
   later run.
2. **Rotate** has four controls: turn left, turn right, flip across, flip upside down.
3. **Adjust** has Brightness, Contrast, Saturation and Warmth, each from -100 through 0 to +100, with the
   number shown beside its name and 0 at the centre.
4. **Live preview.** Drag Brightness and the photo brightens before the finger lifts; the four colour
   sliders and the turns and flips preview the same way.
5. **The screen remembers what I set.** One set of settings for the whole session: brightness 70 stays 70,
   and is still 70 when I open Adjust again. No slider springs back. The preview is always the original photo
   with all the current settings applied; nothing stacks and nothing is baked in.
6. **Undo is a stack of my actions.** A slider release, a quarter turn and a flip are each one action. Undo
   pops the top one, across sheets, and is disabled when there is nothing to undo.
7. **Undo floats on the photo**, in a small pill at the bottom right of the preview, so it stays reachable
   while a sheet fills the band below.

## How to build it

- The colour sliders are drawn with Compose's `ColorFilter.colorMatrix`, so the GPU does them every frame.
  Turns and flips are geometry.
- **What I see must be what I get.** A test runs the preview's colour matrix and `EditProcessor`'s matrix
  over the same picture and proves they agree.
- **One settings object.** `EditSettings` means "the session's state"; `EditProcessor` renders it against the
  **original** photo, never against a photo it already changed.
- Every standing rule in `CLAUDE.md` holds: a light and a dark preview for every new composable, one class per
  file, a ViewModel and a UiState per screen, a plain-English KDoc on every class and function, no new
  animation library.

## What this run removes, on purpose

Sliders that spring back to the middle; the old all-at-once options strip on Edit. Each is a deliberate
removal, not a regression.

## The written record is part of the work

`README.md` and `docs/features/edit.md` are rewritten in the same change to describe the Edit screen as the
code now is: an "Editing features" table, and a "How each editing feature works" section that traces the
layout, the session settings, the live preview and Undo end to end, with file paths. A claim the code does not
back fails the run.

## Done means

- Unit tests cover each of the seven points above, by their names, and the whole test suite passes.
- The app builds, `./gradlew :app:lintDebug` reports no errors, and the app has no network permission.
- Screenshot tests for the tool row and the Adjust sheet, in light and dark, are recorded and pass.
- No criterion needs a phone or an emulator.
