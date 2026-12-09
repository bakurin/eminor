# Note History: Back and Forward in the Panel

## Overview

- Browser-style Back (`⌘[`) and Forward (`⌘]`) over the notes shown in the panel, so following a note link, opening a note from the switcher or the CLI, or creating a note can be undone in one keystroke, landing where you were
- The history lives in memory only: empty at launch, cleared when the notes folder changes to another folder, capped at 100 entries per direction (the oldest dropped)
- An entry is the note's identity (frontmatter `id`, or its path when the file has no `id` of its own), the mode it was shown in (Edit / Preview) and its position (the source offset at the top of the view and, once the note was in Edit, the selection)
- Going back or forward restores the recorded mode and position; `openNotesIn` does not apply. A note renamed or moved elsewhere is found by its `id`; an entry whose note is gone is skipped and dropped; the app beeps when nothing valid is left
- Reachable by the shortcuts and two new action-menu items, Back and Forward, in their own group after Preview. On layouts where `[` / `]` need `⌥`, the keys at the US bracket positions work, by the rule the hotkey already uses (D37)
- App only: no CLI, control-protocol or agent-skill change
- Rejected: prev/next in the switcher's list order (editing a note reorders the list under you), a last-note toggle (no forward), folder order, persisting the history (stale entries, a new file to keep compatible), toolbar chevrons (title space in a small panel), swipe and mouse-button gestures (swipes clash with horizontal scrolling in Preview), a navigator beside the session that each caller reports to (easy to miss a route, races the session's serial chain), observing `shownNoteRevision` (fires after the view replaced the text, so the leaving position is lost)

## Context (from discovery)

- Every switch to another note that the user asks for runs through the private `EditorSession.switchNote(to:in:selection:mode:)` (`Sources/EMinorAppCore/EditorSession.swift` ~998) on the session's serial chain: `settleCurrentNote()` saves and returns an empty created-in-session note as discardable, then `display(_:selection:mode:)` swaps the text synchronously and `discard` removes the empty note
- Callers of `switchNote`: `openStep` (switcher, menu-bar recents, the conflict banner's "Open Conflict Note", `openExisting`, links through `openLinkedNoteStep`, refs through `openRefStep` for `eminor note open`), `newNoteStep`, `createNoteStep`, `openLastOrNewStep` (public `openLastOrNew()` has no production caller). `openStep` returns early for the note already shown
- `display` is also called directly by routes that are not visits: `setNotesFolderStep` (~523, after its own `settleCurrentNote()`), trash (`trashCurrentStep` ~927, `trashDeletedNote` ~980, the whitespace branch of `saveAsNewNoteStep`), `followMovedNote` / `displayClean` (same note, new path), `openDownloadedNote` and `restoreReadablePlaceholder` (same path), reloads and conflicts
- `writeDeletedNoteAsNew` (~1049) writes a deleted note's text to a new file that the session never shows
- `OpenNote.loaded?.document.metadata.id` gives the frontmatter `id`; a Finder duplicate carries its original's `id` but the index treats it as a note without one (`docs/spec/file-format.md` ~115), and after a trash the `id` can pass to a duplicate (~119). `FolderStore.path(for: NoteID)` and `FolderStore.summary(at:)` resolve from the index; `loadTarget(_:in:)` loads a target and reports `StoreError` (`.notFound`, `.tooLarge`, `.invalidEncoding`, `.notDownloaded`, …)
- `NoteOpenMode.resolve` gives a requested mode precedence over the empty-body rule
- `NoteReload.Selection` is `.keep / .start / .end` (`Sources/EMinorAppCore/NoteReload.swift`); `onReload` / `onModeChange` are synchronous `@ObservationIgnored` callbacks set by the view
- `App/EditorViewController.swift`: `apply(_:)` (~241, the only exhaustive `switch` over `Selection`, ~246) applies a reload and never scrolls the editor; line ~264 sets `placesCursorAtTopBlock` for any selection other than `.keep`; `currentTopSourceOffset()` gives the top offset in either mode; `switchMode` (~331) shows the views, lays out and then scrolls; `render()` runs later through `Observations` (~122), so the placeholder is still visible during `apply`; `scroll(toCharacterOffset:)` (`App/NSTextView+Hit.swift` ~119) needs layout; `PreviewViewController.show` lays out and then scrolls to `topSourceOffset`
- `PanelOverlays` (`Sources/EMinorAppCore/PanelOverlays.swift`) holds overlay-aware actions such as `togglePreview()` (`dismissAll()`, then the session), tested in `PanelOverlaysTests`
- Shortcuts: `PanelAction` (`Sources/EMinorAppCore/PanelAction.swift`) with `PanelShortcut.command(Character)`, `init?(commandKey:)`; exhaustive switches in `App/PanelController.swift` `perform` (~226) and `App/PanelAction+Text.swift` (~5); `ActionMenu.entries(...)` called at `App/PanelController.swift` ~280. `App/NotesPanel.swift` `performKeyEquivalent` (~55) accepts only `⌘` / `⌘⇧`, checks `t`, Return, `k` and then `PanelAction(commandKey:)` by `charactersIgnoringModifiers`
- Layout-aware keys for the hotkey (D37): `KeyboardLayout.keyCode(typing:)` (`Sources/EMinorAppCore/KeyboardLayout.swift`) scans key codes for one that types the character without modifiers, `nil` when none does (German, Swiss and French for `[`); `KeyCodes.usPositions` (`Sources/EMinorAppCore/KeyCodes.swift`) is the ANSI fallback table of the hotkey
- `setNotesFolderStep(_:folderKey:changes:)` runs also when the same folder is chosen again; it returns `.unusable` (~553) and `.refused` without switching
- Tests: `Tests/EMinorAppCoreTests/EditorSession*Tests.swift` (one file per area), `PanelOverlaysTests.swift`, `ActionMenuTests.swift`, `PanelActionTests.swift`, `HotKeyBindingTests.swift` (fake `KeyboardLayout`), `TestSupport.swift` (`makeStore`, `makeReadOnly`)
- Docs: `docs/spec/app.md` (status line 3, shortcut table ~50, Action menu ~89, Preview opening rules ~293–299, reload position ~344), `docs/decisions.md` (next is D72), `docs/architecture.md` (`EMinorAppCore` type lists ~22, ~25), `docs/app-checklist.md`, `README.md` (Features)

## Development Approach

- **testing approach**: TDD for `EMinorAppCore`: write the failing tests first, then the code
- work on the branch `worktree-navigation`, rebased onto `main` and merged with `--ff-only` when complete
- complete each task fully before moving to the next; small, focused commits (`feat:`, `test:`, `docs:`), no refactoring mixed with behaviour changes
- **every commit builds the app**: a task that changes a public `EMinorAppCore` type also changes its `App/` call sites, and runs `make app`
- **CRITICAL: every task that changes `EMinorAppCore` includes new/updated tests**; `App/` changes are covered by `docs/app-checklist.md` rows, since `App/` has no unit tests
- **CRITICAL: a task that changes behaviour described in `docs/spec/app.md` updates the spec in the same task**, and a task that adds `EMinorAppCore` types updates `docs/architecture.md` (AGENTS.md)
- **CRITICAL: all tests pass before starting the next task**
- **CRITICAL: update this plan file when scope changes during implementation**
- New `EMinorAppCore` files are wrapped in `#if os(macOS)`; their `public` API has `///` contract comments
- Done for each task: `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`; plus `make app` when `App/` or a public `EMinorAppCore` type changed
- Swift Testing with parameterized tests and hand-written fakes (project convention; the generic testify/moq/synctest planning rules do not apply to this Swift repository)

## Testing Strategy

- **unit tests**: `NoteHistoryTests` (pure struct), `EditorSessionHistoryTests` (session against temporary folders through `withTemporaryRoot` / `makeStore`), `PanelOverlaysTests`, `PanelActionTests`, `ActionMenuTests`, key matching with a fake `KeyboardLayout`
- **e2e tests**: none in this project; the panel is verified with `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- `NoteHistory`, a pure value type in `EMinorAppCore`, owns two stacks and their rules (duplicates, cap, forward cleared by a new visit, removal, clearing). `EditorSession` stores one (`@ObservationIgnored`, in the class body) and feeds it from `switchNote`, the one place every user-requested switch goes through, so every route is recorded without touching callers and back / forward can never interleave with a save or another open. The history steps stay in `EditorSession.swift`, next to the `private` members they need (`note`, `OpenNote`, `Target`, `switchNote`, `loadTarget`, `display`), so no access level widens
- `switchNote` takes a `recording` argument: `.visit` (default) or a history move (`.back`, `.forward`). It builds the leaving entry after the leave succeeded (a new note may have just received its file and `id`) and only when the note is not being discarded, asking the view for the position through a synchronous `currentPosition` callback; the view still shows the leaving note then, because every `display` runs on the same serial chain
- `goBack()` / `goForward()` take entries until one loads, open it with `NoteReload.Selection.restore(position)` in the entry's mode, and put the entry back when the leave is refused. `setNotesFolderStep` clears the history when the folder key changes
- `PanelOverlays.goBack()` / `goForward()` close an open overlay first, as `togglePreview()` does; the panel only beeps on `.nothingToOpen`
- The view captures and restores positions; what to record and where to go stays in `EMinorAppCore`

## Technical Details

- `NotePosition: Equatable, Sendable { topOffset: Int; selection: Range<Int>? }` in UTF-16 offsets as the view uses them. `selection == nil` means the note has not been in Edit yet, so switching to Edit after a restore puts the cursor at the top block, as for a note opened in Preview
- `NoteHistory.Entry { key: Key; mode: NoteOpenMode; position: NotePosition? }`, `Key = .id(NoteID) | .path(NotePath)`. The position is `nil` for placeholders (unreadable, too large, not downloaded), which have no text
- `NoteHistory` operations (names may change during TDD):
  - `record(_ entry, onto: .back | .forward, clearingForward: Bool)`: skips the entry when it equals the top's key; drops the oldest beyond 100
  - `takeBack() -> Entry?`, `takeForward() -> Entry?`, `putBack(_:)` / `putForward(_:)` (restore after a refused leave)
  - `remove(_ key)` from both stacks, `clear()`, `availability: HistoryAvailability`
- `HistoryAvailability: Equatable, Sendable { canGoBack: Bool; canGoForward: Bool }`, its own file; `EditorSession.historyAvailability` is observable and `ActionMenu.entries` takes it as one parameter
- Leaving entry:
  - a note with a file whose frontmatter `id` maps to its own path in the index (`store.path(for: id) == loaded.path`) → `.id`; any other file (no `id`, or a duplicate's copied `id`) → `.path`
  - placeholder content `.unreadable / .tooLarge / .downloading(path)` → `.path` with `nil` position
  - a note without a file (new, not yet created) or deleted elsewhere → nothing recorded. Text that `writeDeletedNoteAsNew` saves to a new file on leaving is not in the history; the spec says so
- Recording per route: `.visit` (back gets the leaving note, forward cleared) for `openStep`, `newNoteStep`, `createNoteStep`, `openLastOrNewStep`; `.back` (leaving note goes to forward) and `.forward` (leaving note goes to back, forward kept) for history moves. `setNotesFolderStep` does not call `switchNote`; it clears the history after a successful switch to another folder key and keeps it on `.refused`, `.unusable` and a re-pick of the same folder
- The shown note's path for comparisons is `note.loaded.path` or, while a placeholder is shown, the placeholder's path from `content`
- Resolution of a taken entry, repeated until one opens:
  1. `.id(id)` → `store.path(for: id)`; `.path(p)` → `p` when `store.summary(at: p) != nil`. Unresolved → drop
  2. the shown note's path → drop
  3. `loadTarget` directly (not `openStep`): `.notFound` (the index lags a deletion) → drop; `.tooLarge`, `.invalidEncoding`, `.notDownloaded` and other read failures → the same placeholder the switcher shows (D69: a not-downloaded note opens by itself once it arrives)
  4. `switchNote(to: target, selection: .restore(position), mode: entry.mode when the loaded body has text, else nil, recording: .back | .forward)`; a refused leave puts the entry back and returns `.refused`
- Outcome: `public enum HistoryMove { case opened, nothingToOpen, refused }`; `.refused` already shows the `leaveRefused` banner
- Trash: `trashCurrentStep` and `trashStep` remove the trashed note's keys (`.path` and, read before trashing through `store.summary(at:)?.id`, `.id`) after a successful trash, because the `id` can pass to a duplicate afterwards and `.id` would then open the copy
- `PanelOverlays.goBack()` / `goForward() async -> HistoryMove`: when the matching stack is empty, return `.nothingToOpen` and leave the overlays as they are; otherwise `dismissAll()`, then the session
- Shortcuts: `.back = .command("[")`, `.forward = .command("]")`. Matching extends the D37 rule to the panel: the character first, as today; as the last check in `performKeyEquivalent`, with `⌘` alone, a key code matches an action whose character the current layout cannot type without modifiers (`layout.keyCode(typing: c) == nil`) when it is that character's ANSI position. The ANSI positions of `[` and `]` (`kVK_ANSI_LeftBracket`, `kVK_ANSI_RightBracket`) live in a table of their own in `KeyCodes`, not in `usPositions`, so the hotkey's accepted keys stay as they are. The earlier checks already take any key that types another shortcut's character
- Restore in the view (`apply(_:)` with `.restore`): set the selection (clamped) or, when `nil`, place the cursor at the top block; in Preview pass the top offset as `topSourceOffset`; in Edit show the note views (they may still be hidden behind a placeholder), `view.layoutSubtreeIfNeeded()`, then `scroll(toCharacterOffset:)`, as `switchMode` does. `placesCursorAtTopBlock` is set only for `.start`, `.end` and a restore without selection

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests, spec, decisions, architecture and checklist updates in this repository
- **Post-Completion** (no checkboxes): manual checks of the running app, including a German or Swiss keyboard layout

## Implementation Steps

### Task 1: Add `NotePosition`, `HistoryAvailability` and `NoteHistory`

**Files:**

- Create: `Sources/EMinorAppCore/NotePosition.swift`
- Create: `Sources/EMinorAppCore/HistoryAvailability.swift`
- Create: `Sources/EMinorAppCore/NoteHistory.swift`
- Create: `Tests/EMinorAppCoreTests/NoteHistoryTests.swift`
- Modify: `docs/architecture.md`

- [x] write failing tests: a visit pushes onto back and clears forward; history moves push onto the other stack without clearing it; `take` / `put` round-trip; empty stacks return `nil`
- [x] write failing tests: an entry equal to the top's key is not pushed twice; the 101st entry drops the oldest (parameterized over both stacks); `remove` drops every entry of a key from both stacks; `clear` empties both; `availability` follows the stacks
- [x] implement the three value types (`Equatable`, `Sendable`, `///` contracts on the public API)
- [x] add the new types to the `EMinorAppCore` type lists in `docs/architecture.md`
- [x] run tests - must pass before task 2

### Task 2: Record visits in `EditorSession`

**Files:**

- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionHistoryTests.swift`
- Modify: `App/EditorViewController.swift`

- [x] write failing tests: opening another note by path, ref, link, `newNote()` (leaving a note with a file), `createNote(title:tags:)` and the conflict note records the leaving note with its `id` key, mode and the position `currentPosition` returned (parameterized over routes); a file without an `id` is recorded by path; a Finder-style duplicate carrying another note's `id` is recorded by path; a placeholder is recorded by path without position
- [x] write failing tests: a note without an `id` that gets one while being left (a new note whose file is created on leave) is recorded by that `id`; nothing is recorded for reopening the note already shown, a reload after an external change, `toggleMode()`, a refused leave (read-only file, via `makeReadOnly`), an empty new note discarded on leave, a note deleted elsewhere, and a folder switch
- [x] add the stored `history` (`@ObservationIgnored`), the observable `historyAvailability`, `@ObservationIgnored public var currentPosition: (@MainActor () -> NotePosition?)?`, and the `recording` argument of `switchNote`; build the leaving entry after `settleCurrentNote()` succeeds, skipping the discardable note
- [x] `EditorViewController`: set `session.currentPosition` (top offset from `currentTopSourceOffset()`, selection unless `placesCursorAtTopBlock`)
- [x] `make app`; run tests - must pass before task 3

### Task 3: Go back and forward in `EditorSession`

**Files:**

- Modify: `Sources/EMinorAppCore/NoteReload.swift`
- Create: `Sources/EMinorAppCore/HistoryMove.swift`
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Modify: `Tests/EMinorAppCoreTests/EditorSessionHistoryTests.swift`
- Modify: `App/EditorViewController.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/architecture.md`
- Modify: `docs/app-checklist.md`

- [x] write failing tests: `goBack()` shows the previous note through `onReload` with `.restore(position)` and the recorded mode, also when `openNotesIn` differs; an entry recorded in Preview whose body was emptied elsewhere opens in Edit; `goForward()` returns to the note left; a new visit after going back clears forward; `historyAvailability` follows; leaving an unsaved new note with text during `goBack()` puts it on forward by its new `id`
- [x] write failing tests: a note renamed on disk after it was left is found by `id`; a trashed or externally deleted note is skipped and dropped and the next entry opens; a note deleted on disk while still in the index (`.notFound` on load) is dropped, not shown as unreadable; an entry for the note already shown, also while it is a placeholder, is dropped (skipped - the situation cannot be built through the public API; the guard is in `moveStep`); `.nothingToOpen` when no entry opens; a refused leave returns `.refused` and keeps both stacks; a too-large entry opens its placeholder
- [x] write failing tests: trashing the open note or another note (`trashStep`) removes its `id` and path entries; a switch to another folder clears the history; `.refused`, `.unusable` and choosing the same folder again keep it
- [x] add `NoteReload.Selection.restore(NotePosition)` and `HistoryMove`; implement `goBack()` / `goForward()` on the serial chain with the resolution steps from Technical Details and put-back on refusal; remove trashed keys; clear on a folder key change
- [x] `EditorViewController.apply(_:)`: handle `.restore` as described in Technical Details (selection, `placesCursorAtTopBlock` only without selection, Preview `topSourceOffset`, Edit: show the note views, lay out, then scroll)
- [x] spec: add a "Note history" section to `docs/spec/app.md` (what records a visit, what does not, the in-memory lifetime and folder change, restore rules including the empty-body mode rule, skipping gone notes, trash, text saved from a deleted note not being in the history) and reference it from the Preview opening rules (~296); add D72 to `docs/decisions.md` with the decision, why, trade-off and the rejected alternatives from the Overview; add `HistoryMove` to `docs/architecture.md`
- [x] add checklist rows to `docs/app-checklist.md`: link → Back → Forward restores mode, scroll and cursor in Edit and Preview; Back from an unreadable or downloading placeholder to a long note scrolled far down, in Edit; Back over a trashed note
- [x] `make app`; run tests - must pass before task 4

### Task 4: Add Back and Forward panel actions

**Files:**

- Modify: `Sources/EMinorAppCore/PanelAction.swift`
- Modify: `Sources/EMinorAppCore/ActionMenu.swift`
- Modify: `Sources/EMinorAppCore/PanelOverlays.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`
- Modify: `Tests/EMinorAppCoreTests/ActionMenuTests.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelOverlaysTests.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/PanelAction+Text.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] write failing tests: `.back` / `.forward` have `⌘[` / `⌘]`, stay unique and map back through `init?(commandKey:)`; the menu lists Back and Forward as a group after Preview, enabled only with a folder and the matching `HistoryAvailability` flag, also while the switcher or Note Info is open
- [x] write failing tests: `PanelOverlays.goBack()` / `goForward()` close the switcher and Note Info before going; with an empty stack they return `.nothingToOpen` and leave the overlays open
- [x] implement the actions, the menu entries (`ActionMenu.entries` takes `history: HistoryAvailability`) and the `PanelOverlays` methods
- [x] `App/`: "Back" and "Forward" through `String(localized:)` in `PanelAction+Text`; `PanelController.perform` calls `PanelOverlays` and beeps on `.nothingToOpen`; pass `session.historyAvailability` to `ActionMenu.entries`
- [x] spec: add `⌘[` / `⌘]` to the shortcut table and Back / Forward to the action-menu table and its disabled rules in `docs/spec/app.md`; add checklist rows: shortcuts in Edit, Preview and with the switcher or Note Info open, the beep at the end, the menu items' enabled state
- [x] `make app`; run tests - must pass before task 5

### Task 5: Match the bracket keys on layouts without `[` and `]`

**Files:**

- Modify: `Sources/EMinorAppCore/KeyCodes.swift`
- Modify: `Sources/EMinorAppCore/PanelAction.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`
- Modify: `App/NotesPanel.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/app-checklist.md`

- [x] write failing tests with a fake `KeyboardLayout`: on a layout that types `[` / `]` the ANSI bracket key codes match nothing by position; on a layout that cannot type them without modifiers, `⌘` plus `kVK_ANSI_LeftBracket` / `kVK_ANSI_RightBracket` gives `.back` / `.forward`; other key codes give `nil`; the hotkey's `usPositions` is unchanged
- [x] add the bracket table to `KeyCodes` and the key-code lookup to `PanelAction`
- [x] `NotesPanel.performKeyEquivalent`: as the last check, with `⌘` alone and no input method composing, look up the event's key code with the live `KeyboardLayout`
- [x] spec: state the layout fallback next to the shortcut table in `docs/spec/app.md`; mention it in D72 next to D37; add a checklist row for a German layout
- [x] `make app`; run tests - must pass before task 6

### Task 6: Verify acceptance criteria

- [x] verify every requirement in the Overview is implemented and matches `docs/spec/app.md`
- [x] verify edge cases: a placeholder entry, a note without `id`, a duplicate `id`, a note renamed by the CLI while left, a refused leave, the cap
- [x] run the full suite: `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`, `make app`
- [x] review the staged diffs for personal data before each commit (AGENTS.md)

### Task 7: [Final] Update documentation

- [x] add Back / Forward to the Features list in `README.md`
- [x] list note history as implemented in the status line of `docs/spec/app.md`
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**

- run the new `docs/app-checklist.md` rows in the running app, in light and dark appearance
- check `⌘[` / `⌘]` with a German or Swiss input source selected, and check that the action menu's shortcut glyphs read sensibly there
- with VoiceOver, check that the Back and Forward menu items are announced with their state
