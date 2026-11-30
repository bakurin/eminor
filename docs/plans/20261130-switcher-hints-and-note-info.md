# Switcher hints and note info

## Overview

- A hint bar at the bottom of the switcher lists the keys that work there, so `↵`, `⌘↵`, `⌘T` and `Esc` are discoverable without the action menu. While the `⌘T` tag field is open it lists `↵ Save` and `Esc Cancel`, and an empty tag field shows a placeholder
- Note Info (`⌘I`, and a new action menu item) shows the open note's folder, file, effective dates, tags, short ID and status in a read-only overlay over the editor
- Behaviour is specified in `docs/spec/app.md` ("Switcher", "Note info", "Keyboard shortcuts inside the panel", "Action menu") and `docs/decisions.md` D54. The spec is already updated with every decision below; tasks only touch it if implementation forces a change

## Context (from discovery)

- `App/SwitcherView.swift` shows the create hint twice: a footer (`:23-32`) and the centred empty state (`:63-70`). The hint bar replaces both; the empty state becomes "No notes" / "No matching notes"
- Panel keys: `App/NotesPanel.swift` maps `⌘` + key to `PanelAction(commandKey:)` in `performKeyEquivalent` before the first responder sees it, so `⌘I` reaches the panel even with the editor focused. `⌘⌫` is deliberately not a panel key: the editor handles it (`EditorViewController.swift:142-144`), so it does nothing while focus is elsewhere. `Esc` goes through `handleSwitcherKey` (`PanelController.swift:203-206`), which returns `false` unless the switcher is open; then `NotesPanel.cancelOperation` hides the panel
- `switcher.dismiss()` is called directly at `PanelController.swift:150` (hide), `:271` (create note) and `AppController.swift:96` (new note)
- `SwitcherModel` (`EMinorAppCore`): `@Observable` presentation state, `toggle()`, `dismiss()`, `handleEscape()`, `sessionDidChange()`; guards async refreshes with `appliedRevision`/`presentationGeneration`. `PanelContentViewController` hosts `SwitcherView` in an `NSHostingView` overlay; `focus()` relies on the switcher's search field
- `EditorSession`: dirty state is already public through `content` (`.note(text:isDirty:)`); `banner` is public (`saveFailed`, `conflictSaved(NotePath)`, `deletedElsewhere`, `leaveRefused`). The open note's path is private (`note.loaded`, `@ObservationIgnored`)
- `FolderStore.summary(at:)` gives effective `created`/`updated`, `tags`, `id?.shortID`, `isConflictNote`, `isFrontmatterInvalid`. Saves re-index; reloads (`changedVersion`) do not, so the index can be stale after a reload. `FolderStore.refresh(_:)` re-reads one entry
- Show in Finder already exists: `panel.onRevealNote` → `AppController.revealNote` (`AppController.swift:153-159`)
- Tests: Swift Testing in `Tests/EMinorAppCoreTests`, hand-written fakes, `withTemporaryRoot`; suites using `makeReadOnly` are `.serialized` (`Tests/AGENTS.md`)

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task)
- complete each task fully before moving to the next; small, focused commits (`feat:`, `docs:`, `test:`)
- every task that changes `EMinorAppCore` adds or updates Swift Testing tests (parameterized where table-driven); success and edge cases
- `swift build`, `swift test` and `swift format lint --strict --recursive Sources Tests App` pass before the next task; tasks touching `App/` also build the app (`make project`, `xcodebuild -scheme EMinor -configuration Debug build`)
- update this plan when scope changes during implementation

## Testing Strategy

- **unit tests**: `EMinorAppCore` logic: hint contents, info content and status mapping, index freshness after a reload, ordering of overlapping refreshes, overlay exclusivity and `Esc` order, action menu entries, `⌘I` mapping
- **app UI**: no UI test target; `docs/app-checklist.md` gets rows for the hint bar, the tag placeholder and Note Info

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix

## Solution Overview

- **Hints:** `SwitcherHint.hints(isEditingTags:hasResults:createTitle:)` is a pure function in `EMinorAppCore`; `SwitcherModel` exposes its result. `App/` maps hints to localized text and draws one footer line. Fixed keys come first and the create hint last, so tail truncation cuts the long title, not the keys
- **Note info data:** `EditorSession.shownNoteDetails() async -> ShownNoteDetails` runs as one step on the session's serial chain (after any in-flight save): it refreshes the shown note's index entry through `store.refresh(_:)` and builds one consistent snapshot from the private note state, the summary, `isDirty` and the banner. It does not bump `indexRevision`: `NoteInfoModel` refreshes on `indexRevision` changes, so a bump would loop, and the switcher, never open at the same time, rescans on every open anyway. This fixes staleness after a reload, and `NoteInfoModel` needs no store of its own
- **Note info state:** `NoteInfoModel` (`@Observable`) owns `isPresented` and `content: Content?`. `present()` fetches the first snapshot before setting `isPresented`, so a reopened Info never shows the previous note. While presented it refreshes on `indexRevision`, `shownNoteRevision`, `content` and `banner` changes, with a generation guard against overlapping refreshes; while closed it reads nothing. It closes when another note is shown, like the switcher
- **One overlay at a time:** `PanelOverlays` in `EMinorAppCore` holds both models and is the only lifecycle entry point App uses: `toggleSwitcher()`, `toggleNoteInfo()`, `dismissAll()`, `handleEscape()`. Every direct `switcher.dismiss()` call in App goes through it
- **View and focus:** `NoteInfoView` (SwiftUI) in a second `NSHostingView` over the editor. While Info is open the first responder is its hosting view, falling back to the window itself (`makeFirstResponder(nil)`), never the text view. `focus()`, `PanelController.show()` and the "is an overlay focused" check cover both overlays
- Rejected: one combined overlay model with modes (couples two unrelated features); a snapshot taken when Info opens (the spec requires live updates); handling `⌘⌫` in the panel while Info is open (extra routing for a destructive key; the spec makes it do nothing)

## Technical Details

- `SwitcherHint`: `.open`, `.editTags`, `.close`, `.create(title: String)`, `.save`, `.cancel`
  - editing tags → `[.save, .cancel]`
  - otherwise → `.open` and `.editTags` when there are results, then `.close`, then `.create(title)` when `createTitle` is non-nil
- `EditorSession.ShownNoteDetails`, decided from the private note state, never from the banner (`.leaveRefused` can replace `.deletedElsewhere` while the note is still deleted):

  ```swift
  public enum ShownNoteDetails: Equatable, Sendable {
      case noNote
      case noFile
      case deletedElsewhere
      case unavailable(title: String)    // refresh failed, or the summary is not readable
      case summary(NoteSummary, isDirty: Bool, banner: Banner?)
  }
  ```

- `NoteInfoModel.Content`:

  ```swift
  public enum Content: Equatable, Sendable {
      case notSaved
      case deletedElsewhere
      case unavailable(title: String)
      case note(NoteSummary, statuses: [NoteInfoStatus])
  }
  public enum NoteInfoStatus: Equatable, Sendable {
      case conflictNote
      case frontmatterInvalid
      case unsavedChanges      // dirty and the last save did not fail
      case saveFailed          // banner .saveFailed or .leaveRefused
      case conflictSaved(NotePath)
  }
  ```

  The view derives Folder from `summary.path.folder` ("Notes folder" when empty), File from the filename, ID from `summary.id?.shortID` ("None" when `nil`)
- Mapping: `.noFile` → `.notSaved`; `.deletedElsewhere` → `.deletedElsewhere`; `.unavailable(title)` → `.unavailable(title:)`, which covers a failed refresh and a summary with `isReadable == false` (title from the editor's document, not the filename); `.summary` → `.note` with statuses in the spec's order; `.noNote` closes Info
- `PanelAction.noteInfo` with shortcut `.command("i")`; `ActionMenu.entries` gains `hasNote:` (`if case .note = session.content`, so `tooLarge`, `unreadable` and `loading` disable it and a new note without a file enables it) and `isNoteInfoPresented:`

## What Goes Where

- **Implementation Steps**: code, unit tests, spec and checklist updates in this repository
- **Post-Completion**: running the manual checklist rows in the built app

## Implementation Steps

### Task 1: Decide switcher hints in EMinorAppCore

**Files:**
- Create: `Sources/EMinorAppCore/SwitcherHint.swift`
- Modify: `Sources/EMinorAppCore/SwitcherModel.swift`
- Create: `Tests/EMinorAppCoreTests/SwitcherHintTests.swift`

- [ ] add `SwitcherHint` with a pure `static func hints(isEditingTags:hasResults:createTitle:)` (no user-facing strings)
- [ ] add `SwitcherModel.hints` forwarding its state to it
- [ ] write parameterized tests for the function: no results and no title, results without title, results with title, no results with title, editing tags (with and without title)
- [ ] run `swift build`, `swift test`, format lint - must pass before Task 2

### Task 2: Draw the hint bar, the empty state and the tag placeholder

**Files:**
- Create: `App/SwitcherHintBar.swift`
- Create: `App/SwitcherHint+Text.swift`
- Modify: `App/SwitcherView.swift`
- Modify: `App/SwitcherRow.swift`
- Modify: `docs/app-checklist.md`

- [ ] map each `SwitcherHint` to `String(localized:)` display text and a spelled-out accessibility text ("Return, Open", "Command Return, Create …")
- [ ] replace the footer and the centred create hint in `SwitcherView` with the hint bar: one line, `.caption`, secondary colour, tail truncation, one combined accessibility label, always shown while the switcher is open
- [ ] empty list: "No notes" for an empty query, "No matching notes" otherwise
- [ ] tag field: placeholder "Tags, separated by spaces", accessibility label stays "Tags"
- [ ] checklist: rewrite the row "the create hint stays below the list whenever the query has text words" (`app-checklist.md:156`); add rows for each hint-bar state, truncation at 320 pt, VoiceOver, the empty-list texts, the tag placeholder
- [ ] build the app, format lint - must pass before Task 3

### Task 3: Read the shown note's details from the session

**Files:**
- Create: `Sources/EMinorAppCore/ShownNoteDetails.swift`
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionDetailsTests.swift`

- [ ] add `ShownNoteDetails` and `shownNoteDetails() async -> ShownNoteDetails`, enqueued on the session's serial chain; the snapshot is built inside that one step
- [ ] refresh through `store.refresh(_:)`; a refresh error yields `.unavailable` (handled explicitly, or `try?` with the comment AGENTS.md requires); `isReadable == false` also yields `.unavailable`
- [ ] the contract states that the call never bumps `indexRevision`
- [ ] write tests: summary after open and after save; after an outside change and reload (tags and `updated` are the new ones); `.noFile` for a new note; `.deletedElsewhere` for a deleted note, also after a refused leave; `.unavailable` for invalid UTF-8 written to the open note's file; `indexRevision` unchanged by the call; `isDirty` and banner in the snapshot
- [ ] run `swift build`, `swift test`, format lint - must pass before Task 4

### Task 4: Build note info content in NoteInfoModel

**Files:**
- Create: `Sources/EMinorAppCore/NoteInfoStatus.swift`
- Create: `Sources/EMinorAppCore/NoteInfoModel.swift`
- Create: `Tests/EMinorAppCoreTests/NoteInfoModelTests.swift`

- [ ] add `NoteInfoStatus` and `NoteInfoModel` with `isPresented`, `content: Content?`, `present() async`, `dismiss()`, `refresh() async`, `sessionDidChange() async`
- [ ] `present()` fetches the first snapshot, then sets `isPresented`; `dismiss()` clears `content`
- [ ] `refresh()` maps `shownNoteDetails()` and drops results of an older refresh or of a dismissed presentation (generation guard)
- [ ] `sessionDidChange()` does nothing while closed; otherwise closes on another note shown, refreshes on anything else, stays open on a reload of the same note
- [ ] write tests (`.serialized` suite where `makeReadOnly` is used): every `Content` case and status (conflict note, invalid frontmatter, unsaved changes, save failed, leave refused, unsaved changes hidden while the save failed, conflict saved, deleted elsewhere, not saved, unavailable); reload updates the rows; close on another note; overlapping refreshes keep the newest; a closed model reads no files (`RecordingFileAccess`); reopening never shows the previous note's content
- [ ] run `swift build`, `swift test`, format lint - must pass before Task 5

### Task 5: Add the Note Info action and menu item

**Files:**
- Modify: `Sources/EMinorAppCore/PanelAction.swift`
- Modify: `Sources/EMinorAppCore/ActionMenu.swift`
- Modify: `App/PanelAction+Text.swift`
- Modify: `App/PanelController.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`
- Modify: `Tests/EMinorAppCoreTests/ActionMenuTests.swift`

- [ ] add `PanelAction.noteInfo` with `⌘I`
- [ ] `ActionMenu.entries` gains `hasNote:` and `isNoteInfoPresented:`; Note Info after Open Note…, disabled without a folder or a note, checked while open
- [ ] add the "Note Info" title; add the `perform` case and pass the new menu state (beeps until Task 7 wires it)
- [ ] write tests: shortcut table row for `.noteInfo`, menu order, enabled/disabled/checked states
- [ ] run `swift build`, `swift test`, format lint, build the app - must pass before Task 6

### Task 6: Coordinate overlays in EMinorAppCore

**Files:**
- Create: `Sources/EMinorAppCore/PanelOverlays.swift`
- Create: `Tests/EMinorAppCoreTests/PanelOverlaysTests.swift`

- [ ] add `PanelOverlays` holding `SwitcherModel` and `NoteInfoModel`: `toggleSwitcher() async` closes Info first; `toggleNoteInfo() async` closes the switcher first (discarding an uncommitted tag field, as `⌘P` does) and does nothing without a note; `dismissAll()`; `handleEscape()` (tag field, then switcher, then Info; `false` when nothing was open); `isAnyPresented`
- [ ] write tests: exclusivity both ways, `⌘I` with the tag field open discards it, toggling closes, `Esc` order, `Esc` with nothing open, `toggleNoteInfo` without a note, `dismissAll`
- [ ] run `swift build`, `swift test`, format lint - must pass before Task 7

### Task 7: Show the Note Info overlay in the panel

**Files:**
- Create: `App/NoteInfoView.swift`
- Create: `App/NoteInfoStatus+Text.swift`
- Modify: `App/PanelContentViewController.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/AppController.swift`
- Modify: `docs/app-checklist.md`

- [ ] `NoteInfoView`: title heading; status lines; rows Folder ("Notes folder" for the root), File with "Show in Finder" through the existing `onRevealNote` path, Created and Updated as medium date and short time (Updated also relative), Tags with a leading `#` or "None", ID or "None"; `.notSaved`, `.deletedElsewhere` and `.unavailable` texts; selectable values; follows appearance
- [ ] host it in a second `NSHostingView`; observe `isPresented`; first responder is the Info hosting view (fallback: `makeFirstResponder(nil)`, the window), never the text view; extend `focus()`, `show()` and the focused-overlay check to Info; forward `indexRevision`, `shownNoteRevision`, `content` and `banner` changes to `NoteInfoModel`
- [ ] route through `PanelOverlays` only: `.noteInfo` and `.openNote` actions; `.escape` goes to `overlays.handleEscape()` when any overlay is open, while `.up`, `.down` and `.enter` still need the switcher; replace `switcher.dismiss()` at `PanelController.swift:150`, `:271` and `AppController.swift:96` with `dismissAll()`
- [ ] create `NoteInfoModel` and `PanelOverlays` in `AppController` next to the switcher model
- [ ] checklist rows: `⌘I` and the menu item open/close; `Esc` closes Info without hiding the panel; `⌘P` from Info and `⌘I` from the switcher (with the tag field open, the uncommitted tags are discarded); typing, `⌘T`, `⌘↵` and `⌘⌫` change nothing while Info is open; Move to Trash from the menu closes Info; edit then open Info before autosave shows "Unsaved changes", which turns into the new Updated time; `eminor note tag` on the open note updates the Tags row; conflict, deleted-elsewhere and new notes; Show in Finder; hotkey hide/show with Info open; VoiceOver; dark mode
- [ ] build the app, `swift test`, format lint - must pass before Task 8

### Task 8: Verify acceptance criteria

- [ ] verify every bullet of `docs/spec/app.md` "Note info" and the switcher hint bar maps to a test or a checklist row
- [ ] run `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- [ ] build the app with `xcodebuild -scheme EMinor -configuration Debug build`

### Task 9: [Final] Update documentation

- [ ] `docs/spec/app.md` status line lists the hint bar and Note Info as implemented
- [ ] `docs/architecture.md`: add `SwitcherHint`, `NoteInfoModel`, `PanelOverlays` and `NoteInfoView`
- [ ] update `AGENTS.md` only if a new convention emerged
- [ ] move this plan to `docs/plans/completed/`

## Post-Completion

**Manual verification**
- run the new `docs/app-checklist.md` rows in the built app (`make install`), including the 320 pt minimum width and VoiceOver
