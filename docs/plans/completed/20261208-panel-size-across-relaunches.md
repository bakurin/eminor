# Keep the Panel's Saved Size Across Relaunches

## Overview

- The notes panel reopens after a relaunch at its saved position but at the default 480 x 600 size, and the saved size
  is overwritten. `docs/spec/app.md` already requires position and size to be remembered across launches
- Confirmed with `defaults read app.eminor.EMinor "NSWindow Frame NotesPanel"`: before quitting `31 174 686 993 …`,
  after relaunching `31 567 480 600 …`. The top edge stays put (174 + 993 = 567 + 600), which is why the position looks
  remembered
- Cause: `NotesPanel.init` restores the saved frame through `setFrameAutosaveName`; `PanelController.init` then assigns
  `panel.contentViewController`, AppKit resizes the panel to the content view's 480 x 600 frame, and the frame autosave
  writes that size back

## Context (from discovery)

- `App/NotesPanel.swift`: `init()` calls `center()` then `setFrameAutosaveName("NotesPanel")`
- `App/PanelController.swift`: `private let panel = NotesPanel()`; `init` assigns `panel.contentViewController = content`
- `App/PanelContentViewController.swift`: `loadView` creates the root view at `NotesPanel.defaultSize`
- `docs/app-checklist.md`: row "the panel's frame (position and size) survives a relaunch"
- `docs/spec/app.md:25`: already specifies the behaviour; no spec change
- No new dependencies

## Development Approach

- **testing approach**: Regular. `App/` is not compiled by `swift build` and has no unit tests; per `AGENTS.md`, app UI
  is verified by the manual checklist, whose row is tightened in this change
- Single focused `fix:` commit; no refactoring mixed in

## Testing Strategy

- **unit tests**: none possible; the change is confined to AppKit window setup in `App/`
- **manual**: the tightened checklist row, plus the `defaults read` check before quitting and after relaunching

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix

## Solution Overview

- `NotesPanel` takes its content view controller in its initialiser and attaches it before restoring the saved frame,
  so the order is enforced by the panel type and no caller can attach content after the frame is restored
- AppKit's frame autosave stays the persistence mechanism (it handles missing displays and off-screen frames)
- Rejected: a separate `restoreFrame()` the controller must call after attaching content (keeps the ordering implicit
  in the caller); persisting the size manually in `UserDefaultsUIState` (reimplements frame autosave and leaves the
  ordering bug in place)

## Technical Details

- `NotesPanel.init(content: NSViewController)`; order inside: `super.init` with the default content rect, panel
  configuration, `contentViewController = content`, `center()`, `setFrameAutosaveName`
- The existing "Restores the remembered frame…" comment is reworded to cover the order, e.g. content is attached
  before the frame is restored because attaching resizes the panel to the content's size; no second comment
- Attaching in `NotesPanel.init` loads the content view (and the editor) before `PanelController` sets its callbacks;
  that matches the current order, so the rest of `PanelController.init` stays as it is
- `PanelController`: `private let panel: NotesPanel`, assigned in `init` right after `content` is created; the
  `panel.contentViewController = content` line goes away

## What Goes Where

- **Implementation Steps**: code change, checklist update, build and lint
- **Post-Completion**: manual relaunch check by the maintainer

## Implementation Steps

### Task 1: Attach the panel's content before restoring its frame

**Files:**

- Modify: `App/NotesPanel.swift`
- Modify: `App/PanelController.swift`

- [x] change `NotesPanel.init()` to `init(content: NSViewController)`, setting `contentViewController` before `center()`
      and `setFrameAutosaveName`, rewording the existing comment to give the reason for the order
- [x] in `PanelController`, declare `private let panel: NotesPanel` and create it in `init` after `content`
- [x] remove `panel.contentViewController = content` from `PanelController.init`
- [x] `swift format lint --strict --recursive Sources Tests App` passes
- [x] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build` succeed

### Task 2: Tighten the checklist row

**Files:**

- Modify: `docs/app-checklist.md`

- [x] replace the frame row with: resize the panel to a non-default size and move it, quit, relaunch: width, height and
      position all match; it cannot be resized below 320 x 240
- [x] leave the row "the panel opens at its remembered size with the switcher closed…" as is: it checks that the
      panel does not collapse to its title bar, not persistence

### Task 3: Verify acceptance criteria

- [x] `swift build` and `swift test` pass
- [x] format lint passes
- [x] app Debug build succeeds
- [x] commit the code and checklist as `fix: keep the panel's saved size across relaunches` (the plan has its own
      `docs:` commit before it)

### Task 4: [Final] Update documentation

- [x] confirm `docs/spec/app.md` needs no change
- [x] move this plan to `docs/plans/completed/` in a separate `docs:` commit (done by the orchestrator after reviews)

## Post-Completion

**Manual verification:**

- The size saved before the fix was already overwritten, so resize the panel once after installing the fixed build
- Resize to a clearly non-default size, run `defaults read app.eminor.EMinor "NSWindow Frame NotesPanel"`, quit,
  relaunch, open the panel, run it again: both readings match and the panel shows at the resized size
- Optional, not acceptance for this fix: with the saved display disconnected, the panel still opens on a visible screen
