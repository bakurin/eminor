# Show in Finder in the Action Menu

## Overview

- Add a "Show in Finder" item to the panel's action menu (`⌘K` / "…" button) that selects a note's file in a Finder
  window
- Today a note can be revealed only from Note Info's "Show in Finder" button and the editor's too-large and unreadable
  placeholders; the action menu is
  where every panel action should be discoverable (D49)
- Reuses the existing reveal path (`AppController.revealNote(_:)`, `NSWorkspace.activateFileViewerSelecting`); the new
  logic is which note the item acts on and when it is enabled

## Context (from discovery)

- Files/components involved:
  - `Sources/EMinorAppCore/PanelAction.swift`: the panel's actions and their shortcuts
  - `Sources/EMinorAppCore/ActionMenu.swift`: ordered menu entries and enablement
  - `Sources/EMinorAppCore/PanelOverlays.swift`: `canTrash` / `moveToTrash()` already resolve "switcher selection
    while the switcher is open, editor note otherwise"
  - `Sources/EMinorAppCore/EditorSession.swift`: `shownNotePath` is `nil` for a new note without a file, a note deleted
    elsewhere and no open note, and also while the editor shows a placeholder (`.tooLarge`, `.unreadable`,
    `.downloading`), whose `Content` case carries the path instead
  - `App/PanelAction+Text.swift`, `App/PanelController.swift` (`perform(_:)`, `actionMenuEntries()`),
    `App/AppController.swift` (`revealNote(_:)`, wired to `editor.revealNote` through `panel.onRevealNote`)
- Related patterns: Move to Trash for target resolution, Export for an item without a shortcut
- Dependencies: none new

## Development Approach

- **testing approach**: TDD (tests first)
- complete each task fully before moving to the next
- make small, focused changes
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run tests after each change
- maintain backward compatibility

## Testing Strategy

- **unit tests**: Swift Testing in `Tests/EMinorAppCoreTests/`, parameterized with `@Test(arguments:)` where
  table-driven; file system through `withTemporaryRoot`, fakes hand-written
- **UI**: no automated UI tests in this project; `App/` changes are covered by rows in `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- New `PanelAction.showInFinder` without a shortcut, shown directly after Note Info and before Preview, never checked
- Target: the switcher's selected note while the switcher is open (as Move to Trash), otherwise the note in the editor,
  including the note the editor shows as a placeholder (too large, unreadable, not downloaded). A placeholder keeps
  its path until the note reads cleanly, so after a delete or rename elsewhere the reveal may find no file, as the
  placeholders' own "Show in Finder" buttons already do
- Enabled only when there is a folder and the target has a file on disk. A new note that autosave has not written yet
  keeps the item disabled; no save-first behaviour, because a reveal must never write
- Disabled while the switcher's tag field is open, as Move to Trash is: `⌘K` is blocked there, but a click on the "…"
  button still opens the menu, and the panel hiding would discard the uncommitted tags
- Choosing the item does not dismiss the switcher. With `hideOnDeactivate` off the switcher stays open; with it on,
  Finder becoming active hides the panel, which closes the switcher, as Note Info's button already does

## Technical Details

- `PanelOverlays`:

  ```swift
  /// The note Show in Finder acts on: the switcher's selection while the switcher is open and its tag field is
  /// closed, otherwise the note in the editor while it has a file, or the note the editor's placeholder shows
  public var revealablePath: NotePath? {
      if switcher.isPresented {
          return switcher.tagField == nil ? switcher.selectedPath : nil
      }
      switch session.content {
      case .tooLarge(let path), .unreadable(let path), .downloading(let path):
          return path
      case .note:
          return session.shownNotePath
      case .loading, .noFolder:
          return nil
      }
  }
  ```

  The exhaustive `switch` makes a future `Content` case decide whether it can be revealed

- `ActionMenu.entries(...)` gains `canShowInFinder: Bool`; entry `item(.showInFinder, isEnabled: hasFolder &&
  canShowInFinder)` after `.noteInfo`
- `PanelController.perform(_:)`: `case .showInFinder: if let path = overlays.revealablePath { editor.revealNote?(path) }`
- `PanelController.actionMenuEntries()` passes `canShowInFinder: overlays.revealablePath != nil`
- Menu order after the change: New Note, Open Note…, Note Info, Show in Finder, Preview, —, Export ▸, —, Move to Trash,
  —, Settings…, Hide Panel

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): core model, app wiring, spec and checklist updates
- **Post-Completion** (no checkboxes): manual run of the new checklist rows in the built app

## Implementation Steps

### Task 1: Add the Show in Finder action and its menu entry

**Files:**

- Modify: `Sources/EMinorAppCore/PanelAction.swift`
- Modify: `Sources/EMinorAppCore/ActionMenu.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`
- Modify: `Tests/EMinorAppCoreTests/ActionMenuTests.swift`

- [x] write tests in `PanelActionTests`: `.showInFinder` has no shortcut (extend `exportActionsHaveNoShortcut`'s
  arguments and rename it, e.g. `actionsWithoutShortcut`); update the `nil` branch of `shortcutMapsBackToItsAction`,
  which lists only the export actions, to accept `.showInFinder` (share one list with the no-shortcut test)
- [x] write tests in `ActionMenuTests`: update `defaultEntriesHaveFixedOrderAndSeparators` for the item after Note
  Info; enabled only when `hasFolder && canShowInFinder` (parameterized over both flags); never checked, whatever the
  switcher, note info and preview state
- [x] add `case showInFinder` to `PanelAction` with `shortcut` `nil`, and update the type's `///` comment that names
  the export actions as the only ones without a shortcut
- [x] add `canShowInFinder: Bool` to `ActionMenu.entries(...)`, insert the entry after Note Info and update the
  `///` doc comment
- [x] update every existing `ActionMenu.entries(...)` call in the tests
- [x] run `swift test --filter "ActionMenuTests|PanelActionTests"` - must pass before next task

### Task 2: Resolve the note Show in Finder acts on

**Files:**

- Modify: `Sources/EMinorAppCore/PanelOverlays.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelOverlaysTests.swift`

- [x] write a test for `revealablePath` with the switcher closed: a saved editor note → its path, and a new note
  without a file → `nil` (one delegation test; `EditorSessionExportTests` already covers `shownNotePath`'s cases)
- [x] add a private `overlays(for session: EditorSession) -> PanelOverlays` helper in `PanelOverlaysTests` that wraps
  a hand-built session (as `PanelOverlaysTests` already does near its end), because `makeOverlays` always opens
  `acme.md` with a default `SessionFixture`, which takes no `maximumNoteSize`
- [x] write tests for the editor's placeholders with the switcher closed → the placeholder's path: too large (an
  `EditorSession(..., maximumNoteSize: 100)` with `setNotesFolder(makeStore(root:))`, as in
  `EditorSessionPanelTitleTests`), unreadable (as in `EditorSessionPanelTitleTests`) and downloading
  (`SessionFixture(root:contentAvailability:)` with a `FakeContentAvailability` set to not local for the note)
- [x] write a test: no folder → `nil` (the `.loading` / `.noFolder` branch; existing no-folder pattern in
  `PanelOverlaysTests`)
- [x] write tests with the switcher open: the selected row's path, including when the editor's note is new and has no
  file; no results (`setQuery("zzzzzz")`) → `nil`; tag field open (`beginTagEdit()`) → `nil`
- [x] add `public var revealablePath: NotePath?` to `PanelOverlays` with its `///` contract
- [x] run `swift test --filter PanelOverlaysTests` - must pass before next task

### Task 3: Wire the menu item in the app

**Files:**

- Modify: `App/PanelAction+Text.swift`
- Modify: `App/PanelController.swift`

- [x] add the title `String(localized: "Show in Finder")` for `.showInFinder`
- [x] handle `.showInFinder` in `PanelController.perform(_:)` through `overlays.revealablePath` and
  `editor.revealNote`
- [x] pass `canShowInFinder: overlays.revealablePath != nil` in `actionMenuEntries()`
- [x] check that no other exhaustive switch over `PanelAction` needs the case (the compiler flags them)
- [x] `App/` has no unit tests; its behaviour is covered by the checklist rows in Task 4
- [x] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build` succeed

### Task 4: Update the spec and the manual checklist

**Files:**

- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] `docs/spec/app.md` "Action menu": add the Show in Finder row (no shortcut) after Note Info in the items table
- [x] add a bullet: Show in Finder selects the note's file in a Finder window, acting on the switcher's selected note
  while the switcher is open and on the note in the editor otherwise, including the note the editor shows as too
  large, unreadable or downloading; it never reads or changes the note
- [x] add Show in Finder to the existing bullet of items disabled while the panel shows the "Choose Notes Folder…"
  message
- [x] add a disabled-items bullet: Show in Finder while there is no note in the editor or the editor's note has no file
  (new and not yet saved, or deleted elsewhere); with the switcher open, no selected row or the tag field open
- [x] `docs/app-checklist.md` "Action menu": add Show in Finder (no shortcut) to the row listing the items and their
  shortcuts
- [x] add rows: disabled without a notes folder; revealing the editor's note; revealing the switcher's selected row; disabled for a new unsaved note,
  enabled once autosave has written it; disabled with the switcher's tag field open (menu opened by a click on "…");
  a note that is not downloaded is revealed both from the editor's downloading placeholder and from the switcher; a
  too-large note is revealed from its placeholder
- [x] no `docs/decisions.md` entry and no spec version bump: the change is backwards-compatible

### Task 5: Verify acceptance criteria

- [x] verify all requirements from Overview are implemented
- [x] verify edge cases: no folder, no note, new note, deleted elsewhere, placeholders, empty switcher, tag field
  open
- [x] run `swift build` and `swift test`
- [x] run `make test-strict`
- [x] run `swift format lint --strict --recursive Sources Tests App`
- [x] app builds via `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build`

### Task 6: [Final] Update documentation

- [x] update `README.md` feature list if needed (it mentions the action menu only in general terms)
- [x] update `AGENTS.md` if new patterns were discovered
- [x] move this plan to docs/plans/completed/ (done by the orchestrator after the reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**

- run the new "Action menu" rows of `docs/app-checklist.md` in the built app, with `hideOnDeactivate` on and off
- check the item with VoiceOver: it reads "Show in Finder" and its disabled state
