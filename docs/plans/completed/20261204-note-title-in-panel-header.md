# Note title in the panel header

## Overview

- Show the title of the note in the editor in the panel's title bar, so the open note is identifiable without opening the switcher or Note Info
- Title only: no folder path, no dirty or conflict markers (banners and Note Info already report those). The title has no click action; dragging it moves the panel as anywhere else in the title bar
- The title updates live on every edit, before the note is saved
- Uses the native window title: AppKit centres it, truncates it with an ellipsis clear of the close button and the "…" accessory, dims it when the panel is not key, and VoiceOver reads it as the window title

## Context (from discovery)

- `App/NotesPanel.swift`: `NSPanel` with `.titled`, `.fullSizeContentView`, `titleVisibility = .hidden`, `titlebarAppearsTransparent = true`
- `App/PanelController.swift`: owns the panel, adds `ActionMenuController.accessory` (trailing "…" button) as a title bar accessory
- `App/EditorViewController.swift`: lays the editor out below `view.safeAreaLayoutGuide`, so text never runs under the title bar
- `App/PanelContentViewController.swift:112`: the observation convention: `Task { [weak self] in for await … in Observations(…) }`, no stored task, "The tasks end with the app"
- `Sources/EMinorCore/NoteDocument.swift:112`: `title(fallback:)` implements the title rule from `docs/spec/file-format.md` § Title on the document's body
- `Sources/EMinorAppCore/EditorSession.swift`: `@Observable`; `content` (`.loading`, `.noFolder`, `.note(text:isDirty:)`, `.tooLarge(NotePath)`, `.unreadable(NotePath)`) and `@ObservationIgnored private var note: OpenNote?` (line 120; `loaded: LoadedNote?`, `text` is the body, `isDeletedElsewhere`)
  - `content` is `Equatable`, so switching between two notes with the same text (two empty bodies, ⌃X or ⌘N from an empty-body note) does not notify observers of `content`
  - `followMovedNote` (lines 1231–1235) changes `note.loaded` to the new path without touching `content`
- `NotePath.filenameStem` gives the fallback title, as in `NoteSummary`
- Tests: `Tests/EMinorCoreTests/NoteDocumentTests.swift`; `Tests/EMinorAppCoreTests/EditorSession*Tests.swift` with `SessionFixture`, `withTemporaryRoot`, `writeNoteFile`; no observation test helper exists yet
- Docs: `docs/spec/app.md` § Panel, `docs/decisions.md` (next is D67), `docs/app-checklist.md`

## Development Approach

- **testing approach**: TDD for `NoteDocument.title(ofBody:)` and `EditorSession.panelTitle` (tests first); the `App/` wiring is verified by the manual checklist, as the project requires
- complete each task fully before moving to the next
- make small, focused changes; the core extraction is a refactor and goes in its own commit, separate from the feature
- every task with code in `Sources/` adds tests in the mirrored test file
- behaviour changes update `docs/spec/app.md` in the same commit
- before every commit, review `git diff --cached` and the message for secrets, personal data and real note content (AGENTS.md § Sensitive and personal data)
- all tests must pass before starting the next task
- update this plan file when scope changes during implementation

## Testing Strategy

- **unit tests**: Swift Testing (`@Test`, `#expect`), parameterized with `@Test(arguments:)` for the title rule cases; string results that depend on bytes use `expectSameBytes`
- **observation tests**: `panelTitle` is computed, so reading it on demand is always right; tests that a change notifies observers use `withObservationTracking` and fail when the state behind it is not observed
- **app UI**: no automated UI tests in this project; new rows in `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep the plan in sync with the actual work

## Solution Overview

- Core gets a static form of the existing title rule that works on any body text, so the editor's unsaved text and saved notes use exactly the same rule
- `EditorSession` exposes a computed, typed `panelTitle` derived from `content` and `note`. `note` stops being `@ObservationIgnored`: `OpenNote` is not `Equatable`, so every assignment notifies, which covers note switches with equal text and moved notes. It adds no cost, because `edit` already reassigns `content` on every keystroke
- `App/` maps the typed value to a string (owning the localized "New Note") and assigns `panel.title` from an `Observations` loop, only when the string changes; the panel stops hiding its title
- Native window title over a custom title bar label (D67): AppKit already provides centring around accessories, truncation, inactive dimming, dragging and accessibility; a custom label would reimplement all of them

## Technical Details

- `NoteDocument.title(ofBody body: String) -> String?`: the first line, through `LineIterator`, whose content is not empty after trimming whitespace, dropping leading `#` and trimming again; `nil` when there is none. `title(fallback:)` returns `Self.title(ofBody: bodyText) ?? fallback`. The scan stops at the first line with text, so calling it per keystroke stays cheap for multi-MB notes
- `EditorSession.PanelTitle: Equatable, Sendable`:
  - `.empty`: nothing to name (`.loading`, `.noFolder`)
  - `.newNote`: a note without a file and without a title line
  - `.text(String)`: a title or a filename stem
- `EditorSession.panelTitle` mapping; the title text comes from `content`'s `text`, only the path from `note`:

  | State | Result |
  |---|---|
  | `.loading`, `.noFolder` | `.empty` |
  | `.note(text)`, `text` has a title line | `.text(title)` |
  | `.note(text)`, no title line, `note?.loaded` is set (also when deleted elsewhere) | `.text(loaded.path.filenameStem)` |
  | `.note(text)`, no title line, no file (or no `note`, which cannot happen today) | `.newNote` |
  | `.tooLarge(path)`, `.unreadable(path)` | `.text(path.filenameStem)` |

- `App/EditorSession.PanelTitle+Text.swift`: `extension EditorSession.PanelTitle { var text: String }` returning `""`, `String(localized: "New Note")` or the title
- `PanelController`: sets `panel.title` once at init, then `Task { [weak self] in for await title in Observations({ session.panelTitle }) { … } }` assigns `title.text` only when it differs from `panel.title`; no stored task, the loop ends with the app like the ones in `PanelContentViewController`, and it does not capture `panel` strongly

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests and docs in this repository
- **Post-Completion** (no checkboxes): manual checks in the running app

## Implementation Steps

### Task 1: Extract the title rule into `NoteDocument.title(ofBody:)`

**Files:**
- Modify: `Sources/EMinorCore/NoteDocument.swift`
- Modify: `Tests/EMinorCoreTests/NoteDocumentTests.swift`

- [x] write parameterized tests for `NoteDocument.title(ofBody:)` from the spec: `# Title` → `Title`, `# Title #` keeps the closing `#`, bare `#` and `###` lines are skipped, whitespace-only lines are skipped, CRLF line breaks, leading spaces before `#`, a plain first line without `#`
- [x] write tests for the `nil` cases: empty body, only whitespace and only `#` lines
- [x] add `public static func title(ofBody:) -> String?` with a `///` contract comment; make `title(fallback:)` delegate to it
- [x] confirm the existing `title(fallback:)` and `NoteSummary` tests still pass unchanged
- [x] run `swift test --filter NoteDocumentTests` and the format lint - must pass before task 2
- [x] review `git diff --cached`, commit as `refactor: expose the note title rule for any body text`

### Task 2: Add `EditorSession.panelTitle`

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionPanelTitleTests.swift`

- [x] write value tests: before a folder is set and with no folder → `.empty`; a new empty note → `.newNote`; typing `# Plan` into a new note gives `.text("Plan")` at once, before any save
- [x] write value tests: an opened note with a heading → its title; editing the heading updates the title without saving; an opened note whose body has no title line → its filename stem; a new note's file created, then its text cleared → its filename stem
- [x] write value tests: a note deleted elsewhere with no title line keeps its filename stem; `.tooLarge` and `.unreadable` notes → their filename stems; opening another note switches the title
- [x] add a small observation helper to `Tests/EMinorAppCoreTests/TestSupport.swift` that reports whether an action changed `panelTitle`'s tracked state (`withObservationTracking`)
- [x] write observation tests that fail while `note` is `@ObservationIgnored`: switching between two empty-body notes, ⌃X on an empty-body note (→ `.newNote`), ⌘N from an empty-body note, and an empty-body note moved elsewhere and followed by its `id` (→ the new stem)
- [x] add `public enum PanelTitle` and the computed `public var panelTitle` with `///` contract comments, using `NoteDocument.title(ofBody:)`; handle a `nil` `note` without force unwrapping
- [x] remove `@ObservationIgnored` from `note`
- [x] run `swift test --filter EditorSessionPanelTitleTests`, the full `swift test`, `make test-strict` and the format lint - must pass before task 3
- [x] review `git diff --cached`, commit as `feat: name the shown note for the panel title`

### Task 3: Show the title in the panel's title bar

**Files:**
- Modify: `App/NotesPanel.swift`
- Modify: `App/PanelController.swift`
- Create: `App/EditorSession.PanelTitle+Text.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/app-checklist.md`

- [x] remove `titleVisibility = .hidden` from `NotesPanel`, keeping `titlebarAppearsTransparent`
- [x] add `EditorSession.PanelTitle+Text.swift` mapping `EditorSession.PanelTitle` to the displayed string with `String(localized: "New Note")`
- [x] in `PanelController`, set the initial title and start the `Observations({ session.panelTitle })` loop with `[weak self]` and no stored task, assigning `panel.title` only when the text differs
- [x] add the title bar behaviour to `docs/spec/app.md` § Panel and list it in the Status line's implemented features; compatible addition, no spec version bump
- [x] add D67 to `docs/decisions.md`: the native window title over a custom label, and why
- [x] add rows to `docs/app-checklist.md`: title of a new note, live update while typing the first line, filename stem for a note without a title line, empty title with the "Choose Notes Folder…" message, title unchanged while the switcher and Note Info are open, truncation beside the "…" button at the 320 pt minimum width, dimmed when the panel is not key, VoiceOver reads the title
- [x] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build` - must succeed
- [x] review `git diff --cached`, commit as `feat: show the note title in the panel's title bar`

### Task 4: Verify acceptance criteria

- [x] verify every row of the mapping table in Technical Details is covered by a value test
- [x] verify the title rule has one implementation (`title(ofBody:)`) and no copy in `EMinorAppCore`
- [x] run `swift build`, `swift test` and `make test-strict`
- [x] run `swift format lint --strict --recursive Sources Tests App`
- [x] build the app with `xcodebuild` once more after the last change

### Task 5: [Final] Update documentation

- [x] update `README.md` if it describes the panel's title bar or lists panel features (added a feature line)
- [x] update `AGENTS.md` only if a new pattern came up (for example, the observation test helper) (added `panelTitleChanges` to `Tests/AGENTS.md`; root `AGENTS.md` unchanged)
- [x] move this plan to docs/plans/completed/ (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention - no checkboxes, informational only*

**Manual verification:**
- run the `docs/app-checklist.md` rows added in Task 3 in the installed app (`make install`), in light and dark appearance
- check that Mission Control shows the note title for the panel, and that the title does not flicker while typing fast in a large note
