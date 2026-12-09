# Note Pinning

## Overview

- A note can be pinned. When the query has no text words, the switcher lists pinned notes first, so a few reference notes (a todo list, an inbox) stay one `⌘P` away however long ago they were edited
- The pinned state is a new known frontmatter key, `pinned: true`. It lives in the file, so it syncs with iCloud, survives moves and renames, and the CLI and other tools can read and set it
- Pinning works from:
  - the panel: `⇧⌘P` and the action menu
  - the menu bar: pinned notes are listed above the recent ones
  - the CLI: `eminor note pin` / `unpin` and `note list --pinned`
- Additive to file format v1 and CLI v1. The control protocol does not change
- Rejected:
  - pin IDs in `config.json`: per machine, no sync, stale IDs
  - a reserved tag `pinned`: clashes with users' own tags and clutters the tag list
  - lenient reading of foreign `pinned:` values: makes the key half reserved
  - a namespaced `eminor-pinned` key: inconsistent with `id`/`tags` and invisible to other tools
  - pinning a note before it has a file: autosave creates the file a moment later
  - a new banner for pin failures: a beep and the unchanged pin icon are enough, as for Move to Trash in the switcher
  - section headers in the switcher, manual ordering, a pinned-only switcher filter, a title-bar indicator, `note new --pinned`, a marker in the CLI list line
  - pinned-first order in `eminor note list`, because scripts rely on its recency order

## Context (from discovery)

- **Frontmatter:** `Sources/EMinorCore/Frontmatter.swift`
  - key constants, and `knownKeyOrder = [idKey, createdKey, updatedKey, tagsKey]`
  - `setTags(_:)` removes the entry when the tags are empty and changes nothing when they are equal
  - known keys are parsed in a `switch` near line 296; `Frontmatter.scalar` → `FrontmatterValue.scalar` unquotes values
  - `FrontmatterError.Reason` names each invalid case, and the parser tests compare reasons exactly
- **`NoteMetadata`:** public `let` fields with a memberwise init, built in `NoteSummary.swift:64,79` and in `Tests/EMinorCoreTests/NoteMetadataTests.swift`
- **`NoteDocument`:**
  - `setTags(_:)` returns early when there is no frontmatter and no tags (line 176)
  - `markedAsConflictCopy(newID:conflictOf:created:)` (line 218) keeps every key; `FolderStore+Conflict.swift:119` uses it
- **`NoteSummary`:** the index row
  - a note that is not downloaded keeps its last indexed `id` through `lastID` (`FolderStore.swift`, `readSummary(at:lastID:)`, `NoteSummary(notDownloadedPath:…)` near line 604)
- **`SwitcherRanking.rank(_:)`:** sorts by score, then newest `updated`, then path. With no text words every score is 0
- **CLI:**
  - `NoteTagCommand` is the model for a metadata edit (`NoteEdit.apply` with an `inout NoteDocument` closure)
  - `FilterOptions` is shared by `note list` and `search`
  - `NoteJSON` builds the note object; `NoteNewCommandTests.swift:313` and `SearchCommandTests.swift:518` assert its exact key set
  - `AgentSkillReferenceTests` is the drift guard
- **App core:**
  - `PanelShortcut` has `.command(Character)` and `.control(Character)` only
  - `PanelAction` and `ActionMenu.entries(hasFolder:hasNote:canTrash:canExport:…)`, which takes booleans
  - `PanelOverlays` routes "switcher selection or editor note": `canTrash` and `moveToTrash() async -> Bool`, where `false` means the caller beeps
  - `EditorSession.setTags(_:of:)` (line 285) runs through `setTagsStep` (`saveUntilClean()`, then a second write), `setTagsOfOtherNote`, `applyTags` and `tagEditError(for:)`, and throws `TagEditError` (`notFound`, `conflict`, `unreadable`, `frontmatterInvalid`, `couldNotSave`, `notDownloaded`)
  - `SwitcherModel` already keeps the selection by path in `apply` (lines 292–313); `trashSelected()` returns `false` on failure
  - `SwitcherHint.hints(isEditingTags:hasResults:createTitle:)`
  - `MenuModel` (`recentNoteCount = 5`, `isNewer`)
  - `NoteInfoModel.Content.note(NoteSummary, …)` already carries the summary
- **App:**
  - `App/NotesPanel.swift:56–94`: `performKeyEquivalent` maps `⌘`+key through `PanelAction(commandKey:)` only when Shift is not held
  - `App/PanelController.swift`: `perform(_:)` (line 226, exhaustive) and `actionMenuEntries()` (283–293)
  - `App/PanelAction+Text.swift` and `App/ActionMenuController.swift:114–123` switch exhaustively; so does `App/SwitcherHint+Text.swift`, three times
  - `App/SwitcherRow.swift`, `App/SwitcherHintBar.swift`, `App/MenuBarContent.swift`, `App/NoteInfoView.swift`, `App/TagEditError+Text.swift`
- **Docs:**
  - `docs/spec/file-format.md`: Known keys, Writing frontmatter, Conflict notes
  - `docs/spec/cli.md`
  - `docs/spec/app.md`: Keyboard shortcuts, Action menu (with its disabled list), Menu bar, Switcher, Note Info, Mode (line ~296), Preview interaction (line ~339)
  - `docs/spec/sync-and-conflicts.md`: lines ~33 and ~95
  - `docs/decisions.md` (the next entry is D73), `docs/architecture.md` (the `EMinorAppCore` row lists `TagEditError`)
  - `docs/app-checklist.md`, `Skills/eminor/reference.md`, `Skills/eminor/SKILL.md`, `README.md`

## Development Approach

- **Testing approach: TDD.** For `EMinorCore`, `EMinorAppCore` and `EMinorCLIKit`, write the failing tests first, then the code
- Work on branch `worktree-note-pin`, rebased onto `main` and merged with `--ff-only`
- Each task is one or more small commits (`feat:`, `refactor:`, `test:`, `docs:`). Never mix a refactor with a behaviour change
- **CRITICAL: every commit builds.** A task that adds a case to `PanelAction`, `PanelShortcut` or `SwitcherHint` also updates every exhaustive switch in `App/` and runs `make app`
- **CRITICAL: every task that changes `EMinorCore`, `EMinorAppCore` or `EMinorCLIKit` includes new or updated tests.** `App/` changes add rows to `docs/app-checklist.md` in the same task
- **CRITICAL: a task that changes behaviour described in `docs/spec/` updates the spec in the same task**
- **CRITICAL: all tests pass before the next task starts. Update this plan when scope changes**
- A task is done when `swift build`, `swift test`, `make test-strict` and `swift format lint --strict --recursive Sources Tests App` all pass, plus `make app` when `App/` or an enum used in `App/` changed
- Tests use Swift Testing, with parameterized tests, hand-written fakes and `expectSameBytes` for bytes. The generic testify/moq/synctest planning rules do not apply to this Swift repository
- New `public` API in `EMinorCore` and `EMinorAppCore` gets `///` contract comments

## Testing Strategy

- **Unit tests:**
  - `EMinorCoreTests`: frontmatter parser and writer, `NoteMetadata`, `NoteDocument`, `NoteSummary`, conflict copies, `SwitcherRanking`
  - `EMinorCLIKitTests`: pin and unpin commands, `note list --pinned`, `NoteJSON` and the key-set tests, the skill drift guard
  - `EMinorAppCoreTests`: `EditorSession`, `PanelAction`, `ActionMenu`, `PanelOverlays`, `SwitcherModel`, `SwitcherHint`, `MenuModel`, `NoteInfoModel`
- **UI (key handling, icons, VoiceOver, menus):** manual rows in `docs/app-checklist.md`
- The project has no e2e UI test suite

## Progress Tracking

- Mark completed items with `[x]` immediately when done
- Add newly discovered tasks with a ➕ prefix and blockers with a ⚠️ prefix
- Update the plan if implementation deviates from the original scope

## Solution Overview

- **Format:** `pinned` is the fifth known key, validated as strictly as the others.
  - Unpinning removes the entry.
  - A pin or unpin that changes nothing writes nothing. Unpinning a note without frontmatter writes nothing either.
  - A change sets `updated`.
  - Conflict copies are written without `pinned`.
- **Index:** `NoteSummary.isPinned` gives the switcher, the menu and the CLI the state without re-reading files. A note whose content iCloud removed keeps its last indexed `isPinned`, the same way it keeps its `id`. A fresh scan, such as the CLI's, cannot know it and reports `false`
- **Order:** `SwitcherRanking` puts pinned notes first only when the query has no text words, which covers both an empty query and a tags-only one. Ranked results are unchanged, and `eminor note list` keeps its recency order
- **Editing:**
  - The CLI edits through `NoteEdit.apply`, like `note tag`.
  - In the app, a `refactor:` step first turns the tag-edit path of `EditorSession` into a generic metadata edit that takes a `(inout NoteDocument) throws(NoteEditError) -> Void` change, and renames `TagEditError` to `NoteMetadataEditError`.
  - `setTags(_:of:)` and the new `setPinned(_:of:)` are both thin wrappers over that edit.
  - For the open note, the edit saves unsaved text first and then writes the metadata, so the file ends up with both.
- **Panel:** `PanelAction.togglePin` (`⇧⌘P`) goes through `PanelOverlays`, which routes it like Move to Trash: the switcher's selected row while the switcher is open, otherwise the note in the editor.
  - Pin is disabled without a file, without a target, with invalid frontmatter, and for a note that is not downloaded or unreadable.
  - A disabled `⇧⌘P` or a failed write beeps. The pin icon not changing is the visible signal.
  - With the switcher's tag field open, `⇧⌘P` does nothing and does not beep, like `⌃X`. The menu item is disabled then.

## Technical Details

- **Frontmatter:**
  - `pinnedKey = "pinned"`; `knownKeyOrder` becomes `[id, created, updated, tags, pinned]`
  - Reading:
    - pinned: an unquoted `true`, `True` or `TRUE`
    - not pinned: `false`, `False`, `FALSE` and the empty forms (nothing, `""`, `''`, `~`, `null`)
    - invalid: any other value, including a quoted `"true"` and any other mix of letter cases (`tRuE`). These have one new `FrontmatterError.Reason` case, `invalidBoolean`, with no payload, because `invalidValue(key:line:reason:)` already carries the key. Block lists and broken quoting are `.malformedValue`, as for other scalars
    - trailing comments are ignored
  - The quoted/unquoted check reads the raw value, because `FrontmatterValue.scalar` unquotes
  - `setPinned(_:)`: `true` writes `pinned: true`; `false` removes the entry. Nothing changes when the state already matches, so `pinned: True` stays as written
- **Types:**
  - `NoteMetadata.isPinned: Bool`; `NoteMetadata.empty` has `false`
  - `NoteDocument.setPinned(_:) throws(NoteEditError)` returns early when there is no frontmatter and `isPinned` is `false`, and throws `frontmatterInvalid` like `setTags`
  - `markedAsConflictCopy` removes any `pinned` entry, whatever its value: `false` and empty entries too
  - `NoteSummary.isPinned` is `false` for unreadable notes and notes with invalid frontmatter. A note that is not downloaded keeps its last indexed value. The `lastID` closure of `readSummary` becomes one lookup that returns the last indexed `(id, isPinned)` from a single index entry. That way `scan`, `refresh` (including `renamedEntryID`) and `move` keep both values together
- **CLI:**
  - `eminor note pin <ref>` and `eminor note unpin <ref>` print nothing; with `--json` they print the note object. They are registered in `Sources/EMinorCLIKit/NoteCommand.swift` (`subcommands`). Errors: `not_found`, `ambiguous`, `frontmatter_invalid`, `conflict`, `io_error`
  - `NoteListCommand` gets its own `@Flag var pinned` and filters `matches.filter(\.isPinned)` before `--limit`. No `NoteFilter` change, and `search` gets no flag
  - The note object gains `"pinned": Bool`
- **App core:**
  - `NoteMetadataEditError` is `TagEditError` renamed, with the same cases
  - `EditorSession`: `setPinned(_:of:)`, `isCurrentPinned`, `canPinCurrent`
  - `PanelShortcut.commandShift(Character)`; `PanelAction.togglePin` with shortcut `.commandShift("p")` and `init?(commandShiftKey:)`
  - `ActionMenu.entries(…, canTogglePin:, isPinned:)`. `ActionMenu.Item` carries the pinned state so the App can title it Pin Note or Unpin Note
  - `PanelOverlays`: `canTogglePin`, `isTargetPinned`, `togglePin() async -> Bool`
  - `SwitcherModel`: `canPinSelected`, `togglePinSelected() async -> Bool`
  - `SwitcherHint.togglePin(isPinned:)` after `editTags`; `hints(…)` gains the selected row's pin state. The hint shows whenever the list has results, like the Trash hint, even on a row that cannot be pinned (`⇧⌘P` beeps there)
  - The switcher list scrolls to the selection when the selected row moves, not only when the selected path changes, so a row pinned from far down stays visible
  - `MenuModel.pinnedNotes`: at most `pinnedNoteCount = 10`, newest first. `recentNotes` holds the five newest that are not pinned

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests, specs and docs in this repository
- **Post-Completion** (no checkboxes): manual checklist runs and checks on a real iCloud folder

## Implementation Steps

### Task 1: Read and write `pinned` in frontmatter

**Files:**
- Modify: `Sources/EMinorCore/Frontmatter.swift`, `Sources/EMinorCore/FrontmatterError.swift`, `Sources/EMinorCore/NoteMetadata.swift`, `Sources/EMinorCore/NoteDocument.swift`, `Sources/EMinorCore/NoteSummary.swift` (memberwise init call sites only)
- Modify: `Tests/EMinorCoreTests/FrontmatterParserTests.swift`, `Tests/EMinorCoreTests/FrontmatterWriterTests.swift`, `Tests/EMinorCoreTests/NoteDocumentTests.swift`, `Tests/EMinorCoreTests/NoteMetadataTests.swift`
- Modify: `docs/spec/file-format.md`, `docs/vision.md` (the MVP frontmatter keys line)

- [x] write failing parser tests, parameterized:
  - `true`, `True`, `TRUE` and `true # note` read as pinned
  - `false`, `False`, `FALSE`, the empty forms and a missing key read as not pinned
  - `tRuE`, `yes`, `1`, `2024-01-01` and `"true"` are `invalidBoolean`
  - a block list and broken quoting are `.malformedValue`
  - `Pinned:` stays an unknown key
- [x] write failing writer tests with `expectSameBytes`:
  - pinning inserts after `tags`, else after the last known key present, else at the top
  - pinning a file without frontmatter creates the block in key order
  - pinning a note with `pinned: false` rewrites that line in place
  - unpinning removes the entry and keeps comments and unknown keys byte for byte
  - no-op pin and unpin change nothing: `pinned: True` stays as written, and so do `pinned: false` and an empty `pinned:`
  - CRLF line style is kept
- [x] write failing `NoteDocument` tests:
  - `setPinned` updates `metadata.isPinned`
  - unpinning a note without frontmatter leaves the text identical
  - invalid frontmatter throws `frontmatterInvalid` and leaves the text unchanged
- [x] implement the key, the parsing, `invalidBoolean`, `knownKeyOrder`, `Frontmatter.setPinned`, `NoteMetadata.isPinned`, and `NoteDocument.setPinned(_:)`, and fix the `NoteMetadata` call sites
- [x] update `file-format.md`:
  - the Known keys row
  - the accepted spellings
  - the insertion order
  - removal on unpin
  - the `updated` row: "including tag-only and pin changes"
- [x] add `pinned` to the keys listed in `vision.md`
- [x] run tests; they must pass before Task 2

### Task 2: Write conflict copies without `pinned`

**Files:**
- Modify: `Sources/EMinorCore/NoteDocument.swift` (`markedAsConflictCopy`)
- Modify: `Tests/EMinorCoreTests/NoteDocumentTests.swift`, `Tests/EMinorCoreTests/FolderStoreConflictTests.swift`
- Modify: `docs/spec/file-format.md` (Conflict notes), `docs/spec/sync-and-conflicts.md` (around line 95)

- [x] write failing tests:
  - the copy of a note with `pinned: true`, `pinned: false` or an empty `pinned:` has no `pinned` entry, and the original keeps its entry
- [x] add a regression test, which passes before the change: a copy of a note without `pinned` is byte-identical to today's output
- [x] implement unconditional removal of the entry, not `setPinned(false)`, which would be a no-op on `false`
- [x] update both specs
- [x] run tests; they must pass before Task 3

### Task 3: Carry `isPinned` in the index

**Files:**
- Modify: `Sources/EMinorCore/NoteSummary.swift`, `Sources/EMinorCore/FolderStore.swift` (`readSummary(at:lastID:)` and its callers in `scan`, `refresh` with `renamedEntryID`, and `move`)
- Modify: the `FolderStore` scan, refresh and move tests, and the tests for notes that are not downloaded, in `Tests/EMinorCoreTests/`
- Modify: `docs/spec/sync-and-conflicts.md` (around line 33)

- [x] write failing tests:
  - a summary of a pinned note has `isPinned`
  - unreadable notes and invalid frontmatter give `false`
  - after a refresh, `isPinned` follows the file
  - a pinned note whose content is removed after indexing stays pinned in the same store: on the same path, after a rename picked up by refresh (`renamedEntryID`), and after `move`
  - a fresh scan of a note that is not downloaded gives `false`
- [x] implement `NoteSummary.isPinned` through every initialiser. `assigningOwnership` copies `self` and needs no change
- [x] replace the `lastID` closure with one lookup that returns the last indexed `(id, isPinned)` from one entry
- [x] update `sync-and-conflicts.md`: a note that is not downloaded keeps the pinned state it was last indexed with in the same process
- [x] run tests; they must pass before Task 4

### Task 4: List pinned notes first in the switcher

**Files:**
- Modify: `Sources/EMinorCore/SwitcherRanking.swift`, `Tests/EMinorCoreTests/SwitcherRankingTests.swift`, `Tests/EMinorAppCoreTests/SwitcherModelTests.swift`
- Modify: `docs/spec/app.md` (Switcher sort, conflicts-only switcher)

- [x] write failing tests:
  - with no text words (an empty query or tags only), pinned notes come first, each group sorted newest `updated` then path
  - with text words, the order is by score exactly as before
- [x] write a failing `SwitcherModelTests` test: the conflicts-only switcher (filtered in `rankedResults()`) lists pinned conflict notes first
- [x] implement the pinned tie-break before `updated` when `words` is empty, and update the doc comment of `rank(_:)`
- [x] update `app.md`
- [x] run tests; they must pass before Task 5

### Task 5: Add `pinned` to the CLI note object and `note list --pinned`

**Files:**
- Modify: `Sources/EMinorCLIKit/NoteJSON.swift`, `Sources/EMinorCLIKit/Commands/NoteListCommand.swift`
- Modify: `Tests/EMinorCLIKitTests/NoteJSONTests.swift`, `NoteListCommandTests.swift`, `NotDownloadedNotesTests.swift`, `NoteNewCommandTests.swift` (key set, line ~314), `SearchCommandTests.swift` (key set, line ~519)
- Modify: `docs/spec/cli.md`, `Skills/eminor/reference.md`, `Skills/eminor/SKILL.md` (the `note list` lines ~27 and ~32)

- [x] write failing tests:
  - the note object has `"pinned"`, and `false` for a note that is not downloaded
  - `note list --pinned` lists only pinned notes by recency, combines with `--folder`, `--tag` and `--limit`, and prints nothing (text) or `[]` (JSON) when empty
  - `search --pinned` is rejected
- [x] add a regression test, which passes before the change: plain `note list` with fixtures that have `pinned: true` and fixed dates is ordered by recency
- [x] implement the field and the flag on `NoteListCommand`
- [x] update `cli.md` (synopsis, bullet, Note object), `reference.md`, and `SKILL.md` where `note list` appears
- [x] run tests including the drift guard; they must pass before Task 6

### Task 6: Add `eminor note pin` and `eminor note unpin`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/NotePinCommand.swift`, `Sources/EMinorCLIKit/Commands/NoteUnpinCommand.swift`
- Modify: `Sources/EMinorCLIKit/NoteCommand.swift` (`subcommands`)
- Create: `Tests/EMinorCLIKitTests/NotePinCommandTests.swift`, `Tests/EMinorCLIKitTests/NoteUnpinCommandTests.swift`
- Modify: `docs/spec/cli.md`, `Skills/eminor/reference.md`, `Skills/eminor/SKILL.md`

- [x] write failing tests for both commands:
  - pin writes `pinned: true` and sets `updated`; unpin removes the entry
  - the text output is empty, and `--json` prints the note object
  - a no-op does not write (mtime unchanged), including unpin on a note without frontmatter
  - invalid frontmatter gives `frontmatter_invalid` with no write; an unknown ref gives `not_found`; an ambiguous ref gives `ambiguous`
  - a note that is not downloaded is waited for
- [x] implement both commands on `NoteEdit.apply`, modelled on `NoteTagCommand`
- [x] update `cli.md` (two sections after `note tag` with `not_found`, `ambiguous`, `frontmatter_invalid`, `conflict` and `io_error`, plus the output table), `reference.md`, and one line in `SKILL.md`
- [x] run tests including the drift guard; they must pass before Task 7

### Task 7: Generalize the session's tag edit into a metadata edit (refactor)

**Files:**
- Rename: `Sources/EMinorAppCore/TagEditError.swift` → `NoteMetadataEditError.swift` (with generic case docs: "a note's metadata could not be changed"), and `App/TagEditError+Text.swift` → `App/NoteMetadataEditError+Text.swift`
- Modify: `Sources/EMinorAppCore/EditorSession.swift`, `Sources/EMinorAppCore/TagField.swift` (`failure`)
- Modify: `Tests/EMinorAppCoreTests/EditorSessionDownloadTests.swift`, `Tests/EMinorAppCoreTests/SwitcherModelTests.swift`, and the other tests that name `TagEditError`
- Modify: `docs/architecture.md` (the `EMinorAppCore` row)

- [x] rename the type and its uses, including its doc comments, with no behaviour change
- [x] turn `setTagsStep`, `setTagsOfOtherNote`, `applyTags` and `tagEditError(for:)` into a private metadata edit that takes a `(inout NoteDocument) throws(NoteEditError) -> Void` change; `setTags(_:of:)` becomes a wrapper
- [x] the existing tag-edit tests pass unchanged, apart from the type name
- [x] `make app` builds; commit as `refactor:`

### Task 8: Pin a note through the editor session

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionPinTests.swift`

- [x] write failing tests:
  - pinning the open note with unsaved text leaves the file with both
  - pinning another note writes only that file, and the index follows
  - a note that is not downloaded gives `.notDownloaded`, with no write
  - invalid frontmatter gives `.frontmatterInvalid`, a missing file `.notFound`, and a failed write `.couldNotSave`
  - `isCurrentPinned` follows the open note
  - `canPinCurrent` is `false` without a note, for a note without a file, for invalid frontmatter, and for a note that is not downloaded
- [x] implement `setPinned(_:of:)` as a wrapper over the metadata edit, plus `isCurrentPinned` and `canPinCurrent`
- [x] run tests; they must pass before Task 9

### Task 9: Pin the switcher's selected row

**Files:**
- Modify: `Sources/EMinorAppCore/SwitcherModel.swift` (or a new `SwitcherModel+Pin.swift`), `Tests/EMinorAppCoreTests/SwitcherModelTests.swift`

- [x] write failing tests for `canPinSelected` and `togglePinSelected()`:
  - the selected row is pinned and stays selected; with an empty query it moves to the top
  - with a query, the row keeps its position
  - unpinning moves it to the top of the unpinned group, since `updated` changed
  - with the tag field open, nothing changes and `true` is returned
  - rows that are not downloaded, unreadable or have invalid frontmatter return `false` with no write, as does a failed write
- [x] implement both through `EditorSession.setPinned(_:of:)`
- [x] run tests; they must pass before Task 10

### Task 10: Route Pin between the switcher and the editor

**Files:**
- Modify: `Sources/EMinorAppCore/PanelOverlays.swift`, `Tests/EMinorAppCoreTests/PanelOverlaysTests.swift`

- [x] write failing tests:
  - `canTogglePin` and `isTargetPinned` follow the switcher's selection while the switcher is open, and the editor note otherwise
  - `canTogglePin` is `false` with the tag field open
  - `togglePin()` pins the right target, returns `true` with the tag field open, and returns `false` when the target cannot be pinned or the write fails
- [x] implement them, modelled on `canTrash` / `moveToTrash()`
- [x] run tests; they must pass before Task 11

### Task 11: Add the Pin action, `⇧⌘P` and the menu item

**Files:**
- Modify: `Sources/EMinorAppCore/PanelShortcut.swift`, `PanelAction.swift`, `ActionMenu.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`, `ActionMenuTests.swift`
- Modify: `App/NotesPanel.swift` (match `⇧⌘` + lowercased key through `init?(commandShiftKey:)`), `App/PanelController.swift` (`perform`, `actionMenuEntries`, beep on `false`), `App/PanelAction+Text.swift` (Pin Note / Unpin Note), `App/ActionMenuController.swift` (`.commandShift` key equivalent and title)
- Modify: `docs/spec/app.md` (Keyboard shortcuts; Action menu items and disabled list; the switcher's tag-field bullet, where `⇧⌘P` does nothing; Preview interaction list), `docs/app-checklist.md`

- [x] write failing tests:
  - `togglePin` has `⇧⌘P`, which maps back to it; shortcuts stay unique; `⌘P` still opens the switcher
  - the menu puts Pin right before Move to Trash and carries the pinned state; it is disabled when `canTogglePin` is `false`
- [x] implement the core parts
- [x] update every exhaustive switch in `App/` and wire the key, the menu item and the beep
- [x] update `app.md` and add checklist rows:
  - `⇧⌘P` in the editor, in the switcher and in Preview
  - the menu title switches between Pin and Unpin
  - the item is disabled for a new note without a file and for a note that is not downloaded
  - beeps, and no beep with the tag field open
- [x] `make app` builds; run tests; they must pass before Task 12

### Task 12: Show the pin in switcher rows and the hint bar

**Files:**
- Modify: `Sources/EMinorAppCore/SwitcherHint.swift`, `Sources/EMinorAppCore/SwitcherModel.swift` (the `hints` call site, line ~30)
- Modify: `Tests/EMinorAppCoreTests/SwitcherHintTests.swift`, `Tests/EMinorAppCoreTests/SwitcherModelTests.swift` (the `hints` expectation, line ~39)
- Modify: `App/SwitcherHint+Text.swift`, `App/SwitcherHintBar.swift`, `App/SwitcherRow.swift`, `App/SwitcherView.swift` (scrolling, lines ~69–72)
- Modify: `docs/spec/app.md` (Switcher rows, hint bar order), `docs/app-checklist.md`

- [x] write failing hint tests:
  - "Pin" or "Unpin" follows the selected row and sits after Tags
  - it shows whenever the list has results, also on a row that cannot be pinned, and is hidden when the list is empty or the tag field is open
  - update the existing `hints(…)` calls for the new parameter
- [x] write a failing `SwitcherModelTests` test: `model.hints` holds Pin or Unpin to match the selected row's `isPinned`
- [x] implement `SwitcherHint.togglePin(isPinned:)` and pass the pin state at the call site
- [x] App:
  - `pin.fill` instead of the document icon on pinned rows
  - VoiceOver adds "Pinned" to the row label
  - the hint label, keys and accessibility text
  - the list scrolls to the selection when the selected row's index changes
- [x] update `app.md` and add checklist rows:
  - the icon in the list and in query results
  - VoiceOver
  - the hint bar at narrow width
  - a row pinned or unpinned from far down the list stays visible after it moves
  - pinning from the CLI shows up in an open switcher
- [x] `make app` builds; run tests; they must pass before Task 13

### Task 13: Show pinned notes in the menu bar and Note Info

**Files:**
- Modify: `Sources/EMinorAppCore/MenuModel.swift`, `Tests/EMinorAppCoreTests/MenuModelTests.swift`, `Tests/EMinorAppCoreTests/NoteInfoModelTests.swift`
- Modify: `App/MenuBarContent.swift`, `App/NoteInfoView.swift`
- Modify: `docs/spec/app.md` (Menu bar, Note Info, and the Mode list naming the pinned section as a way to open a note), `docs/app-checklist.md`

- [x] write failing tests:
  - `pinnedNotes` holds at most 10, newest first
  - `recentNotes` holds the five newest that are not pinned
  - with nothing pinned, the content is the same as today
- [x] add a regression test, which passes after Task 3: Note Info's `Content.note` summary reports the open note's pinned state, refreshed after a pin
- [x] implement `MenuModel`. The App draws the pinned section and a separator, and a "Pinned" Yes/No row in Note Info read from `summary.isPinned`
- [x] update `app.md` and add checklist rows: the menu-bar section with its cap and separator, the Note Info row
- [x] `make app` builds; run tests; they must pass before Task 14

### Task 14: Record the decision

**Files:**
- Modify: `docs/decisions.md`

- [x] add D73 "Pinned notes are a frontmatter key":
  - **Decision:** the key and its strict spellings, the order effects, conflict copies without the pin, the last known pin for notes that are not downloaded, Pin disabled without a file
  - **Why:** the state travels with the file and is visible to the CLI and agents
  - **Trade-off:** claiming the name `pinned` makes foreign non-boolean values invalid frontmatter; a fresh scan does not know the pin of a note that is not downloaded
  - **Rejected:** the alternatives listed in Overview
- [x] run `swift test`

### Task 15: Verify acceptance criteria

- [x] verify every Overview point is implemented
- [x] verify edge cases:
  - foreign `pinned:` values
  - notes that are not downloaded, and notes evicted, renamed or moved
  - conflict copies
  - a new note without a file
  - `⇧⌘P` with the tag field open
  - unpin without frontmatter
- [x] run the full suite: `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`, `make app`
- [x] review each staged diff for personal data before committing (AGENTS.md)

### Task 16: [Final] Update documentation

- [x] add pinning to the README feature list, with the CLI commands
- [x] update `AGENTS.md` only if a new pattern came up (none expected)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems; informational only*

**Manual verification:**
- run the new `docs/app-checklist.md` rows on a release build
- on an iCloud folder:
  - pin on one Mac and check that the other Mac's switcher shows it after sync
  - let "Optimize Mac Storage" evict a pinned note and check that it stays at the top
- open a pinned note in Obsidian and iA Writer and check that `pinned: true` does no harm there
