# App walking skeleton: menu-bar app, panel, hotkey and plain-text editor

## Overview

- First slice of `docs/spec/app.md`: a usable `EMinor.app` that edits notes as plain text
  - XcodeGen project, menu-bar app (`LSUIElement`), single instance
  - the floating non-activating panel, the global hotkey and its toggle behaviour
  - the menu bar menu, first launch, the panel's shortcuts (`⌘N`, `⌘⌫`, `Esc`, `⌘W`, and the standard text editing shortcuts)
  - a plain `NSTextView` editor (TextKit 2) with load, autosave and the note lifecycle
  - minimal external-change safety that never loses text
  - the app's `ControlHandling` and starting `ControlServer`, which completes the control-protocol slice
- Starts after `docs/plans/20261125-control-protocol.md` is complete: it uses `ControlHandling`, `ControlServer`, `ControlClient`, `withShortTemporaryDirectory` and the D32–D34 numbering
- Open questions resolved while planning:
  - undo history is lost when switching notes (one undo manager, cleared on switch and on reload)
  - task checkboxes are clickable: decided now, built in the styling plan
  - the editor refuses notes larger than 1 MiB; the CLI is unaffected. `note.open` on such a note succeeds and shows the "too large" placeholder
  - a new note's file is created once its body has a line break after a non-empty first line, or when the note is left, the panel hides or the app quits, so the fixed filename (D6) comes from a finished first line
  - only a note created in this session is removed when left empty; an existing note emptied by the user is saved empty and kept
  - before the sync slice, the app reloads a clean open note when the panel is shown or becomes key and when the note is opened; a save conflict keeps both versions (the disk version becomes a conflict note); a note moved or renamed elsewhere is followed by its `id`
  - unsaved text is never dropped: leaving a note with unsaved edits that was deleted elsewhere writes its text as a new note; when even that fails, leaving (and quitting) is refused until the user decides
  - `panel.toggle` from the CLI goes by visibility (visible → hide, hidden → show); the hotkey keeps the spec's three-case rule
- Later app plans, in order: `MarkdownStyler` and editor styling (adds `swift-markdown`, clickable checkboxes); the switcher (`⌘P`); the Settings window with live config reload, launch at login and `eminor` in the bundle (`⌘,`); then `sync-and-conflicts.md`
- Out of scope here:
  - styling, the switcher, the Settings window, live reload of `config.json`: settings are read at launch only
  - FSEvents, `NSFilePresenter`, Restore/Discard for deleted notes, iCloud conflict versions and downloads: sync slice
  - `eminor` inside the app bundle and the `~/.local/bin` symlink: Settings plan ("Command-line tool: Install…")

## Context (from discovery)

- Specs: `docs/spec/app.md` (whole spec except Switcher, Editor styling and Settings), `docs/spec/settings.md` (Settings keys, Shortcut format, Invalid configuration, UI state), `docs/spec/sync-and-conflicts.md` (External change table, Conflict notes), `docs/spec/file-format.md` (Conflict notes, Writing files), `docs/spec/control-protocol.md`
- Decisions already taken: D6 (filenames fixed at creation), D13 (global hotkey through Carbon `RegisterEventHotKey`, default `⌃⌥N`), D15 (trash), D27 (placeholder claims), D30 (full scans), D31 (coordination options)
- The control-protocol plan's Post-Completion "App slice" says the server starts after the first scan. This plan supersedes that: the server starts at launch and `note.open` queues behind the first scan on the session
- Existing pieces reused:
  - `FolderStore` (actor): `scan`, `load`, `save`, `create(body:folder:tags:)`, `trash`, `resolve`, `summaries(matching:)`; every write compares the disk with `loadedBytes` and throws `.conflict` / `.notFound`; it reads time and the time zone only through its injected `now()` and `timeZone()`. Its save helpers (`index`, `random`, `now`, `timeZone`, `savingAssignsNewID`, `preparedForSave`, `write`, `replacedPaths`) are `private`
  - `FileOperations`: `read`, `claim`, `attributes`; `contents(of:)` is private
  - `LoadedNote`: `path`, `document`; `loadedBytes` and `effectiveCreated` are internal, so `EMinorAppCore` cannot compare bytes itself
  - `NoteDocument`: `body` has a public setter that keeps the file's line ending; `metadata`, `title(fallback:)`, `isConflictNote`, `serialized()`; `Frontmatter.writeField` is private
  - `NoteSummary.title` already falls back to the filename stem
  - `FileAccessCoordinating`: `coordinateReading`, `coordinateWriting`, `coordinateMoving`; no delete
  - `CLIError.init(_: StoreError)` switches over every case without `default`, so a new `StoreError` case needs a CLI message
  - `ConfigStore` (`load`, `update`), `UserSettings` (`notesDirectory`, `hotkey: Shortcut?`, `appearance`, `fontSize`, `hidesOnDeactivate`, `editorFont`, `warnings`, `isReadOnly`)
  - `Shortcut` (`modifiers: Set<Modifier>`, `key: Key` with letters, digits, F1–F20, space, return, tab, escape, arrows)
  - `CoordinatedFileAccess`, `Slug`, `Timestamp`, `NoteID`, `EMinorTestSupport` (`withTemporaryRoot`, `SeededGenerator`, `writeNoteFile`, `readNoteFile`)
- `.gitignore` already ignores `*.xcodeproj/`. `Package.swift` exports only `EMinorCore` and `eminor` as products
- Custom planning rules mention testify, moq and synctest; they are Go conventions and do not apply. AGENTS.md's Swift Testing conventions do

## Development Approach

- **testing approach**: Regular (code first, then tests within the same task)
- complete each task fully before moving to the next
- make small, focused changes
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
  - tests are not optional - they are a required part of the checklist
  - write unit tests for new functions/methods
  - write unit tests for modified functions/methods
  - add new test cases for new code paths
  - update existing test cases if behavior changes
  - tests cover both success and error scenarios
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run tests after each change
- App-target tasks (12–16) contain AppKit and SwiftUI only. Their check is `xcodebuild` plus new rows in the manual checklist `docs/app-checklist.md`, run by hand. Logic they need lives in `EMinorAppCore` and is unit tested in earlier tasks
- Task 1 records the planning decisions in the specs. A rule that changes later is updated in the task that changes it (AGENTS.md)

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as `@Test(arguments:)`
- **Core additions** (`EMinorCoreTests`): against temporary roots with `withTemporaryRoot`; a second `FolderStore` on the same root, or a direct file write, plays the other writer; `RecordingFileAccess` checks coordination and runs hooks inside a coordinated block
- **`EMinorAppCore`** (`EMinorAppCoreTests`, `@testable import`, sources and tests wrapped in `#if os(macOS)`):
  - a real `FolderStore` on a temporary root, so session tests see real files
  - time through `ManualClock` (new in `EMinorTestSupport`; its tests live in `EMinorAppCoreTests`, since the support module has no test target). The session computes each autosave deadline synchronously in `edit` and sleeps until it, so `advance(by:)` never races the task that sleeps
  - the session's internal `waitUntilIdle()` drains the operation chain, and awaits the pending autosave only when its deadline has passed on the clock. So a test can `advance(by: 499ms)`, wait, and see no save, then `advance(by: 1ms)`, wait, and see one
  - `GatedFileAccess` (`EMinorAppCoreTests/TestSupport.swift`): a `FileAccessCoordinating` fake that blocks inside `coordinateWriting` or `coordinateReading` (chosen per test) on a `Mutex`-guarded condition until released, and signals the test asynchronously when a call has entered the gate. Tests that use it are in `.serialized` suites, so blocked store threads never starve the cooperative pool
  - `FakePanel` (`PanelControlling`), `InMemoryUIState` (`UIStateStoring`), `FakeKeyboardLayout`
- **App target**: no unit tests. `xcodebuild -scheme EMinor -configuration Debug build` must pass, and each app task adds its rows to `docs/app-checklist.md`
- No test touches the real config, notes folder, `UserDefaults` or socket path
- Commands: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests` (plus `App` from Task 12 on), and from Task 12 on `xcodegen generate && xcodebuild -scheme EMinor -configuration Debug build`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

```
EMinor.app (Xcode target, AppKit + SwiftUI only, all user-facing strings)
  EMinorApp (@main, MenuBarExtra) ── AppDelegate ── AppController (wiring, lifecycle)
     │                                                │
     ├─ MenuBarContent ◄── MenuModel ─────────────────┤
     ├─ NotesPanel / PanelController ◄── PanelToggle ─┤
     ├─ EditorViewController ◄──► EditorSession ──────┤──► FolderStore (actor)
     ├─ GlobalHotKey (Carbon) ◄── HotKeyBinding ──────┤
     └─ ControlServer ◄── AppControlHandler ──────────┘
                              ▲
                      EMinorAppCore (SwiftPM, macOS, no views, no user-facing strings, unit tested)
```

- **A thin app over a tested module.** `EMinorAppCore` holds every decision the app makes: the editor session state machine, the control handler, the menu model, the hotkey key-code mapping, the toggle rule and the notes folder setup. It returns typed values (warning kinds, note titles, shortcuts); the app target turns them into `String(localized:)` text. The Xcode target only draws views, forwards events and owns AppKit objects
- **SwiftUI app entry, AppKit panel.** `@main struct EMinorApp: App` with a `MenuBarExtra` (menu style), because the Settings plan needs a SwiftUI `Settings` scene in the same `App`. The status item is inserted through `MenuBarExtra(isInserted:)`, bound to a flag `AppController` sets only after the control server has started, so a second instance never shows one. The panel, the editor and the hotkey are AppKit, created by an `NSApplicationDelegateAdaptor`
- **The panel handles its own keys.** A menu-bar app is not active while the panel takes typing, so the panel does not rely on `NSApp.mainMenu`: `NotesPanel.performKeyEquivalent` handles `⌘N`, `⌘W` and the editing shortcuts (`⌘X/⌘C/⌘V/⌘A/⌘Z/⇧⌘Z`, sent to the first responder). `Esc` and `⌘⌫` arrive at the text view as `cancelOperation:` and `deleteToBeginningOfLine:`, so the editor's `textView(_:doCommandBy:)` delegate takes them
- **Global hotkey through Carbon `RegisterEventHotKey` (D13), mapped through the keyboard layout.** Key codes are physical positions, so on QWERTZ `kVK_ANSI_Z` types `y`. `HotKeyBinding` finds the key that types the shortcut's character in the current ASCII-capable layout (`TISCopyCurrentASCIICapableKeyboardLayoutInputSource`, `UCKeyTranslate`, on the main actor), falls back to the ANSI position, and is re-registered when the input source changes. Since macOS 15 the system refuses shortcuts whose only modifiers are Option or Option+Shift; those get a specific warning
- **Control server first.** `applicationDidFinishLaunching` builds the session (state `.loading`), the panel controller (not shown) and the `@MainActor` control handler, then starts `ControlServer` before reading settings, scanning, registering the hotkey or inserting the status item. A second instance therefore quits before it shows anything, and the CLI's launch-and-retry (about 3 s) is answered even while a large folder is still being scanned. `ping` and `panel.*` answer at once; `note.open` runs on the session's chain, so it waits for the first scan, inside the CLI's 10 s reply timeout
- **One session, one note, one operation at a time.** `EditorSession` (`@MainActor`, `@Observable`) owns the open note, the editor text and the save pipeline:
  - every operation (open, open by ref, new, the autosave, save now, trash, panel shown or key, folder change, quit) runs on one serial chain: each awaits the one before it. Operations call internal steps, never another public operation, so the chain cannot wait on itself
  - `edit(_ text:, revision:)` updates the text synchronously. The view passes the `reloadRevision` it last applied; an edit with an older revision is dropped, so a keystroke made against a previous note never reaches the next one
  - leaving a note loads the next one first, then saves the current text until a save returns with no newer edits, then swaps notes and bumps `reloadRevision` without suspending in between. The view applies the new text in the same main-actor turn through a callback, so no keystroke lands between the last save and the swap
  - the view replaces its text only for a new `reloadRevision` (load, reload, switch), never for the user's own edits, so typing keeps the selection and undo
  - a new note lives in memory until its body has a line break after a non-empty first line, or until it is left, the panel hides or the app quits; then `create` claims its file
  - leaving a note created in this session whose text is empty saves it, then removes the file only while the bytes on disk still hold that empty body. An existing note emptied by the user is saved and kept
- **Never lose text, before the sync slice.**
  - when the panel is shown or becomes key, and when a note is opened, the session asks the store whether the file changed; a note without unsaved edits reloads
  - a gone file with an `id` is looked up by `id` after a rescan; when found (a move or rename elsewhere), the session follows it silently. Otherwise it sets `.deletedElsewhere`
  - a save that hits `conflict` writes the disk version as a conflict note first, then saves the editor text over the version it just copied; a banner links to the conflict note
  - in `.deletedElsewhere`, saving in place stops. With unsaved edits, leaving the note (switch, new, open, quit) writes its text as a new note in the same folder, and the banner's "Save as new note" does the same at once. Without unsaved edits, leaving simply closes it: its content is wherever the deleter put it
  - any other failed save shows a banner and retries on the next edit and when leaving
  - when unsaved text cannot be written at all, leaving is refused: the note stays open with `.leaveRefused`, a folder change is not applied, and `trashCurrent` stays on the note. A `note.open` from the CLI then shows the panel and fails with `internal` ("could not save the open note"). Quitting asks "Quit without saving" / "Cancel"
- **The index is refreshed by scans only, until the sync slice adds FSEvents.** A full `scan()` runs when a notes folder is set (launch, first launch, folder change), when a ref resolves to nothing, and when an open note's file is gone. Saves, creates and trashes by the app update the index themselves and bump the session's `indexRevision`, which `MenuModel` follows. Notes created by the CLI appear in the menu's recent list after the next scan; the checklist records this known gap

## Technical Details

### `EMinorCore` additions (public, documented with `///`)

- `FolderStore.load(_ path: NotePath, maximumSize: Int?) throws(StoreError)`: inside the coordinated read, checks the file size before reading the bytes (a new `FileOperations.read(_:maximumSize:)`) and throws `StoreError.tooLarge(NotePath)`. The existing `load(_:)` calls it with `nil`
- `FolderStore.changedVersion(of note: LoadedNote, maximumSize: Int?) throws(StoreError) -> LoadedNote?`: one coordinated read; `nil` when the bytes equal the note's `loadedBytes`, the note as now on disk when they differ, `.notFound` when the file is gone, `.tooLarge` as `load`
- `FolderStore.saveKeepingConflict(_ note: LoadedNote) throws(StoreError) -> ConflictSave`; `ConflictSave` holds `saved: LoadedNote?` and `conflictNote: NotePath?`:
  1. reads the file inside `coordinateWriting` (`.forMerging`, so other apps save their edits first; a new `FileOperations` method): missing → `.notFound`; bytes equal to `loadedBytes` → a plain `save`, `conflictNote` nil
  2. settles the `id` the original will carry with the rules `save` uses (`savingAssignsNewID`): kept, added when missing, or new when another file owns it. Invalid editor frontmatter keeps its block, so the `id` is the disk version's, or none
  3. writes the disk bytes as a conflict note in the same folder, claimed like `create` (D27) and added to the index:
     - name `<stem> (conflict YYYY-MM-DD HH-MM).md`, the stem of the original's filename, local time from the store's `now()` and `timeZone()`; when taken, ` 2`, ` 3`, … inside the parentheses; the stem is shortened at a character boundary so the name stays within 255 UTF-8 bytes
     - content: the disk version with a new `id`, its own `created` (or the original's effective `created`), and `conflict-of` set to the `id` from step 2, replacing any `conflict-of` already there; with no `id` from step 2 the value is empty
     - disk bytes that are not UTF-8 or have invalid frontmatter are copied byte for byte, without the added keys
  4. saves the editor note against the disk bytes read in step 1. When the file changed again in between, `saved` is nil and `conflictNote` is set: the copy stays, the session keeps the text dirty and retries on the next edit or when leaving
- `FolderStore+Conflict.swift` needs the save helpers; they become `internal` (AGENTS.md: helpers shared by a type's extensions are `internal`)
- `NoteDocument` gains an internal `markedAsConflictCopy(newID:conflictOf:created:)` built on `Frontmatter`'s field writing
- `FolderStore.discardIfEmpty(_ note: LoadedNote) throws(StoreError) -> Bool`: inside one `coordinateWriting`, reads the file; removes it only when its bytes equal `loadedBytes` and the body parsed from those bytes is empty after trimming whitespace; drops it from the index; returns whether it removed it. A changed or missing file is left alone and returns `false`. It reuses `coordinateWriting` (`.forMerging`) because the file must be read with other writers' edits flushed before it is removed, so `FileAccessCoordinating` gains no method. Presenters are not told about a deletion (`.forDeleting`); acceptable for a note created minutes ago in this app, and recorded for the sync slice to revisit
- `StoreError.tooLarge(NotePath)` with code `invalid_argument`, and a message in `CLIError.init(_: StoreError)` (unreachable from CLI commands, which never pass a limit)

### `EMinorAppCore` (new SwiftPM library, macOS only, all sources in `#if os(macOS)`)

Depends on `EMinorCore` and `EMinorCoreApple`. No AppKit views and no user-facing strings; `Carbon.HIToolbox` only for key codes, modifier masks, `TIS…` and `UCKeyTranslate`.

- `EditorSession` (`@MainActor @Observable final class`):
  - `init(clock: any Clock<Duration>, uiState: some UIStateStoring, maximumNoteSize: Int = 1_048_576)`. The clock is opened once through a generic helper, so deadlines keep the clock's concrete `Instant` type
  - `setNotesFolder(_ store: FolderStore?, folderKey: String)` leaves the open note, scans, then opens the folder's last note or a new one. `nil` means no usable folder
  - `content`: `.loading` (before the first `setNotesFolder`), `.noFolder`, `.note(text:, isDirty:)`, `.tooLarge(NotePath)`, `.unreadable(NotePath)`
  - `reloadRevision`, `indexRevision`, `onReload: (@MainActor (String, Int) -> Void)?` (the view's synchronous callback), `banner: Banner?` (`.saveFailed`, `.conflictSaved(NotePath)`, `.deletedElsewhere`, `.leaveRefused`)
  - operations, all on the serial chain: `open(_ path:) async throws(LeaveError)`, `open(ref:) async throws(OpenError) -> OpenedNote` (`id: NoteID?`, `path: NotePath`; resolve, rescan on `unknownRef`, resolve again, open; `OpenError` wraps `StoreError`, no folder, or `LeaveError`), `openLastOrNew()`, `newNote()`, `edit(_ text:, revision:)`, `saveNow()`, `trashCurrent()` (saves, trashes, then a new empty note; in `.deletedElsewhere` it discards the text, which is what the user asked for; on a failed save or trash it stays on the note), `panelDidShow()` (also used when the panel becomes key), `saveAsNewNote()`, `prepareToQuit() async -> Bool`
  - `changedVersion` throwing `.tooLarge` for a note with unsaved edits leaves it to the save, which then hits the conflict path
  - autosave: `edit` computes the deadline `now + 500 ms` and replaces the pending save task, which sleeps until it and then enqueues the save
  - the last open note per notes folder goes to `UIStateStoring`, by `id`, or by path for a note without one
  - internal `waitUntilIdle()` for tests (see Testing Strategy)
- `UIStateStoring` protocol: last note per notes folder. The app implements it with `UserDefaults`; tests with `InMemoryUIState`
- `PanelControlling`: `@MainActor protocol PanelControlling: AnyObject` with `show()`, `hide()`, `isVisible`
- `AppControlHandler` (`@MainActor final class`, `ControlHandling`, holding the session and a `PanelControlling`):
  - `ping` → the bundle version passed to its initialiser, at once
  - `panel.show` / `panel.hide` at once; `panel.toggle` by visibility
  - `note.open` → `session.open(ref:)`, then `panel.show()`; result `id` and `path`. A too-large note succeeds and shows the placeholder
  - errors: `unknownRef` → `not_found`, `ambiguousRef` → `ambiguous`, `invalidPath` → `invalid_argument`, no notes folder → `not_found` ("no notes folder is set up"), a refused leave → `internal` with the panel shown, anything else → `internal`; messages name no note content
- `PanelToggle.action(isVisible:isKey:) -> show | focus | hide`, the hotkey's three-case rule
- `MenuModel` (`@MainActor @Observable`): recomputed on `indexRevision` and on warning changes. `recentNotes` (five newest `NoteSummary` values by effective `updated`), `warnings: [AppWarning]` (`.hotkeyUnavailable(Shortcut)`, `.hotkeyOptionOnly(Shortcut)`, `.settings(SettingsWarning)`, `.configInvalid`, `.controlServer(ControlServerError)`), `hotkey: Shortcut?`
- `ShortcutGlyphs.string(for:)`: `⌃⌥⇧⌘` in that order plus the key (`N`, `5`, `F13`, `␣`, `↩`, `⇥`, `⎋`, `↑↓←→`)
- `HotKeyBinding.init(shortcut:layout:) throws(HotKeyBindingError)`: Carbon modifier mask plus key code; `.optionOnly` for Option or Option+Shift without Control or Command. `KeyboardLayout` protocol (`@MainActor`): live (`TISCopyCurrentASCIICapableKeyboardLayoutInputSource` + `UCKeyTranslate` over key codes 0–127) and a fake. Letters and digits search the layout; other keys use fixed `kVK_*` codes
- `NotesFolderSetup`: `suggestedFolder(homeDirectory:)` is `~/Library/Mobile Documents/com~apple~CloudDocs/Notes` when `com~apple~CloudDocs` exists, otherwise `~/Notes`; `prepareSuggestedFolder` creates it when missing; `choose(_ url:, configStore:, homeDirectory:)` writes `notesDir` through `ConfigStore.update`, home-relative as `~/…`, and refuses an invalid or read-only config file without writing

### App target `EMinor` (Xcode via `project.yml`, sources in `App/`)

- `Package.swift` gains the `EMinorCoreApple` and `EMinorAppCore` library products; the app depends on `EMinorCore`, `EMinorCoreApple` and `EMinorAppCore` explicitly
- `project.yml`: target `EMinor`, bundle id `app.eminor.EMinor`, `MACOSX_DEPLOYMENT_TARGET: 26.0`, `SWIFT_VERSION: 6`, `SWIFT_STRICT_CONCURRENCY: complete`, `SWIFT_TREAT_WARNINGS_AS_ERRORS: YES`, default actor isolation `nonisolated` and approachable-concurrency settings off (matching SwiftPM), `LSUIElement = YES`, `CFBundleShortVersionString` from one setting, the local package, ad-hoc local signing (`CODE_SIGN_IDENTITY: "-"`), no entitlements
- `EMinorApp` (`@main`, `MenuBarExtra(isInserted:)`), `AppDelegate`, `AppController`:
  - launch order: session (`.loading`), panel controller (hidden), control handler, `ControlServer` (quit on `anotherInstanceRunning`, warning on `socketInUse`/`pathOccupied`); then insert the status item, read settings with `ConfigStore` + `UserSettings`, register the hotkey, and build the store (`CoordinatedFileAccess`, `Date.now`, `TimeZone.current`, `SystemRandomNumberGenerator`) for `session.setNotesFolder`, which scans
  - quit: `applicationShouldTerminate` returns `.terminateLater`, awaits `session.prepareToQuit()`; on `false` it shows the "Quit without saving" / "Cancel" alert; then stops the server and replies
- `NotesPanel: NSPanel`: `.nonactivatingPanel`, `.floating` level, `[.canJoinAllSpaces, .fullScreenAuxiliary]`, `hidesOnDeactivate = false`, `canBecomeKey` true; 480 × 600 default, 320 × 240 minimum, frame autosave name; `performKeyEquivalent` for `⌘N`, `⌘W` and the editing shortcuts
- `PanelController`: implements `PanelControlling`; with `hidesOnDeactivate`, hides when the panel resigns key to anything but the app's own windows and sheets (`NSWindow.didResignKeyNotification`); calls `session.saveNow()` on hide and `session.panelDidShow()` on show and on `didBecomeKeyNotification`
- `EditorViewController`: `NSTextView(usingTextLayoutManager: true)`, rich text off, smart quotes and dashes off, font from `editorFont` and `fontSize`; passes its `reloadRevision` with every `edit`; applies `onReload` synchronously (text replaced, undo manager cleared, cursor kept where possible); `textView(_:doCommandBy:)` takes `cancelOperation:` (`Esc`) and `deleteToBeginningOfLine:` (`⌘⌫`); banner bar; placeholders for loading, no folder ("Choose Notes Folder…"), too large ("Show in Finder"), unreadable
- `GlobalHotKey`: `RegisterEventHotKey` with an event handler that passes `self` through `Unmanaged` and runs on the main thread under `MainActor.assumeIsolated`; re-registers on `kTISNotifySelectedKeyboardInputSourceChanged`; failures become `MenuModel` warnings
- `MenuBarContent`: Show Notes (hotkey glyphs), New Note, recent notes, Open Notes Folder in Finder, warning items, Quit
- First launch and "Choose Notes Folder…": `NSApp.activate()`, then `NSOpenPanel` at `NotesFolderSetup.suggestedFolder` (prepared by `prepareSuggestedFolder`); after `choose`, `AppController` builds a new store, calls `session.setNotesFolder` and shows the panel with a new empty note. With an invalid config file the picker does not run; the menu shows the warning and the panel shows the no-folder placeholder
- Logging: `os.Logger` subsystem `app.eminor.EMinor`, categories `app`, `editor`, `control`; paths with `privacy: .private`, never titles or content

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): specs, core additions, `EMinorAppCore`, the app target, tests, the manual checklist, docs
- **Post-Completion** (no checkboxes): running the manual checklist on this Mac

## Implementation Steps

### Task 1: Record planning decisions in the specs

**Files:**
- Modify: `docs/spec/app.md`
- Modify: `docs/spec/settings.md`
- Modify: `docs/spec/file-format.md`
- Modify: `docs/spec/sync-and-conflicts.md`
- Modify: `docs/spec/control-protocol.md`
- Modify: `docs/decisions.md`
- Modify: `docs/architecture.md`
- Modify: `AGENTS.md`

- [x] `app.md`:
  - remove Open questions
  - undo is per note and lost on switch and on reload
  - clicking a task checkbox toggles `[ ]`/`[x]` as an undoable edit (built with styling)
  - notes larger than 1 MiB are not opened in the editor: a message with "Show in Finder"; `note.open` still succeeds
  - a new note's file is created once the body has a line break after a non-empty first line, or when it is left, the panel hides or the app quits
  - only a note created in this session is removed when left empty; an emptied existing note is kept
  - `⌘⌫` shows a new empty note after trashing; it replaces the text view's delete-to-line-start
  - the panel handles the standard text editing shortcuts itself
  - leaving or quitting with unsaved text that cannot be saved: the new-note fallback and the refusal
  - the menu's recent notes come from the index
- [x] `control-protocol.md`: `panel.toggle` goes by visibility; the hotkey's focus rule does not apply to it
- [x] `settings.md`: `hideOnDeactivate` hides the panel when it loses focus to another app; `hotkey` with only Option or Option+Shift is refused by macOS 15+ and shows a warning; UI state keeps the panel frame and the last note per folder only
- [x] `file-format.md`: remove Open questions; a conflict note is named after the original's filename stem, shortened to fit 255 bytes; ` 2`, ` 3` inside the parentheses when taken; `conflict-of` replaces an existing one and is empty when the original has no `id`; a disk version that is not UTF-8 or has invalid frontmatter is copied byte for byte without the added keys
- [x] `sync-and-conflicts.md`: the comparison also runs when the panel is shown or becomes key and when a note is opened; the order of a conflict save (conflict note first, then the editor text); until the sync slice, a gone file is looked up by `id` after a rescan, and a note deleted elsewhere offers "Save as new note" instead of Restore/Discard, and is written as a new note on leave only with unsaved edits
- [x] `decisions.md`:
  - D35: app logic in `EMinorAppCore`; the app target is a thin shell and owns all user-facing strings
  - D36: the editor refuses notes over 1 MiB
  - D37: refines D13: key codes come from the current ASCII-capable layout; Option-only shortcuts are refused on macOS 15+
  - D38: SwiftUI `App` with `MenuBarExtra(isInserted:)`, AppKit panel and editor that handle their own keys; the control server starts before anything is shown
  - D39: refines D6 for the editor: a new note's file is created after its first line or on leave; only notes created in the session are removed when empty, under a merging (not deleting) coordinated write
- [x] `architecture.md`: `EMinorAppCore` in the module diagram and table; the app row; the "Editing in the app" data flow with the session; the Concurrency model (the session's serial chain, revision-tagged edits); `discardIfEmpty` reusing `coordinateWriting`
- [x] `AGENTS.md`: `EMinorAppCore` in the Swift modules row of the naming table
- [x] no code; re-read the edited specs against this plan's Technical Details

### Task 2: Size limit and change check in `FolderStore`

**Files:**
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Sources/EMinorCore/FileOperations.swift`
- Modify: `Sources/EMinorCore/StoreError.swift`
- Modify: `Sources/EMinorCLIKit/CLIError.swift`
- Modify: `Tests/EMinorCoreTests/FolderStoreTests.swift`
- Modify: `Tests/EMinorCLIKitTests/CLIErrorTests.swift`

- [x] add `FileOperations.read(_:maximumSize:)`, `load(_:maximumSize:)` and `StoreError.tooLarge` with its code and CLI message
- [x] add `changedVersion(of:maximumSize:)`
- [x] write tests for the size limit: exactly the limit loads; one byte over throws `tooLarge`; `nil` loads anything; the CLI message for `tooLarge`
- [x] write tests for `changedVersion`: unchanged → `nil`; another writer's change → the new version; a deleted file → `notFound`; grown past the limit → `tooLarge`; the read is coordinated
- [x] run tests - must pass before task 3

### Task 3: `FolderStore.saveKeepingConflict`

**Files:**
- Create: `Sources/EMinorCore/ConflictSave.swift`
- Create: `Sources/EMinorCore/FolderStore+Conflict.swift`
- Modify: `Sources/EMinorCore/FolderStore.swift` (save helpers become `internal`)
- Modify: `Sources/EMinorCore/FileOperations.swift` (read inside a coordinated write)
- Modify: `Sources/EMinorCore/NoteDocument.swift`
- Modify: `Sources/EMinorCore/Frontmatter.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreConflictTests.swift`

- [x] add `ConflictSave`, the conflict note name with its 255-byte limit, and `markedAsConflictCopy`
- [x] implement `saveKeepingConflict` in the order from Technical Details, claiming the name like `create` and indexing the copy
- [x] write tests:
  - another writer changed the file: the copy holds the disk version with a new `id`, `conflict-of` and the original `created`; the original holds the editor text; the copy is in the index and `isConflictNote`
  - no change on disk: a plain save, no copy
  - an editor note without `id` gets one, and `conflict-of` names it
  - an editor note whose `id` another file owns gets a new `id`, and `conflict-of` names the new one
  - two conflicts in the same minute get ` 2`
  - a conflict of a conflict note replaces its `conflict-of`
  - a 250-byte stem is shortened so the name fits 255 bytes
- [x] write tests for edge cases:
  - editor frontmatter invalid: `conflict-of` is the disk version's `id`, or empty
  - a disk version with invalid frontmatter or invalid UTF-8 is copied byte for byte
  - the file deleted → `notFound`, nothing written
  - the file changed again between copy and save (a `RecordingFileAccess` hook) → `saved` nil, `conflictNote` set, both versions on disk
  - the first read is a coordinated write
- [x] run tests - must pass before task 4

### Task 4: `FolderStore.discardIfEmpty`

**Files:**
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Sources/EMinorCore/FileOperations.swift`
- Modify: `Tests/EMinorCoreTests/FolderStoreTests.swift`

- [x] add a remove to `FileOperations` that runs inside `coordinateWriting`, and `discardIfEmpty` with the rules from Technical Details
- [x] write tests: a note saved with an empty body is removed and leaves the index; a whitespace-only body counts as empty
- [x] write tests for edge cases:
  - a `LoadedNote` whose in-memory body is empty but whose file still holds text is not removed
  - a file filled by another writer is left and returns `false`
  - a missing file returns `false`
  - the remove is coordinated
- [x] run tests - must pass before task 5

### Task 5: `EMinorAppCore` module, `ManualClock` and the hotkey mapping

**Files:**
- Modify: `Package.swift`
- Create: `Sources/EMinorTestSupport/ManualClock.swift`
- Create: `Sources/EMinorAppCore/HotKeyBinding.swift`
- Create: `Sources/EMinorAppCore/KeyboardLayout.swift`
- Create: `Sources/EMinorAppCore/ShortcutGlyphs.swift`
- Create: `Tests/EMinorAppCoreTests/TestSupport.swift` (`FakeKeyboardLayout`)
- Create: `Tests/EMinorAppCoreTests/ManualClockTests.swift`
- Create: `Tests/EMinorAppCoreTests/HotKeyBindingTests.swift`
- Create: `Tests/EMinorAppCoreTests/ShortcutGlyphsTests.swift`

- [x] add the `EMinorCoreApple` and `EMinorAppCore` library products, the `EMinorAppCore` target and the `EMinorAppCoreTests` target, all with `.treatAllWarnings(as: .error)`; sources wrapped in `#if os(macOS)`
- [x] add `ManualClock`: `Clock` with `Duration`, `Mutex` state; `sleep(until:)` returns at once for a passed deadline; `advance(by:)` resumes the sleepers whose deadline passed, in order
- [x] implement `KeyboardLayout` (`@MainActor` protocol and live implementation), `HotKeyBinding` (typed throws) and `ShortcutGlyphs`
- [x] write tests for `ManualClock`: a sleeper resumes only when advanced past its deadline; a passed deadline returns at once; cancellation ends a sleep
- [x] write tests for `HotKeyBinding`:
  - each modifier maps to its Carbon mask
  - a letter in a fake QWERTZ layout uses that layout's key code
  - a letter missing from the layout falls back to ANSI
  - function keys, space, return, tab, escape and arrows use fixed codes
  - `opt+n` and `opt+shift+n` throw `.optionOnly`; `ctrl+opt+n` does not
- [x] write parameterized tests for `ShortcutGlyphs` over every key kind and the modifier order
- [x] run tests - must pass before task 6

### Task 6: `EditorSession`: open, edit, autosave and the note lifecycle

**Files:**
- Create: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Sources/EMinorAppCore/UIStateStoring.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift` (`InMemoryUIState`, `GatedFileAccess`, `makeSession`)
- Create: `Tests/EMinorAppCoreTests/EditorSessionTests.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionConcurrencyTests.swift` (`.serialized`, uses `GatedFileAccess`)

- [x] implement the state, the serial operation chain with internal steps, `waitUntilIdle`, `setNotesFolder`, `open`, `openLastOrNew`, `newNote`, `edit(_:revision:)`, `saveNow`, `trashCurrent`, `reloadRevision`, `onReload` and `indexRevision`
- [x] autosave 500 ms after the last edit with the deadline computed in `edit`; one save at a time; edits during a save stay dirty; leaving saves until clean, then swaps without suspending
- [x] a new note is created after its first line or on leave, hide or quit; leaving an empty note created in this session saves it and calls `discardIfEmpty`; the last note is remembered per notes folder
- [x] write tests:
  - opening shows the body without frontmatter; saving restores it
  - an edit saves after 500 ms and not before; a second edit restarts the wait
  - `saveNow` saves at once and cancels the pending autosave
  - a new note writes nothing while its first line is typed; a line break after it creates one file named after that line; a leading line break alone creates nothing; `saveNow` creates it without a line break
  - edits never change `reloadRevision`; open and switch do, and call `onReload` once
  - `content` is `.loading` until the first `setNotesFolder`
- [x] write concurrency tests (`.serialized`):
  - edits typed while a save is held are saved by the next save
  - edits typed while the leave-save is held are written to the first note before the second opens
  - an edit with a stale revision never changes the newly opened note
  - `saveNow` during a held save runs after it
- [x] write tests for the lifecycle edges:
  - leaving a new note never typed into writes nothing
  - leaving a note created in this session and then emptied removes its file
  - leaving an existing note emptied by the user keeps the file, empty, with its frontmatter
  - `trashCurrent` moves the file to `.trash` and shows a new empty note; on an unsaved new note it writes nothing
  - `openLastOrNew` reopens the remembered note, and falls back to a new note when it is gone
  - `setNotesFolder` saves the open note, then opens the new folder's last note
- [x] run tests - must pass before task 7

### Task 7: `EditorSession`: external changes, failures and leaving

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionExternalChangeTests.swift`

- [x] `panelDidShow` and `open` call `changedVersion`: a clean note reloads (bumping `reloadRevision`), a dirty one is left for the save; a gone file is looked up by `id` after a rescan and followed, or sets `.deletedElsewhere`
- [x] a save conflict goes through `saveKeepingConflict` and sets `.conflictSaved`, keeping the text dirty when `saved` is nil; `notFound` sets `.deletedElsewhere`; other failures set `.saveFailed` and retry on the next edit
- [x] leaving and `prepareToQuit` apply the never-lose-text rules: a save, the new-note fallback for `.deletedElsewhere` with unsaved edits, `LeaveError.couldNotSave` / `false` when nothing could be written; `saveAsNewNote`; `open(ref:)` with the rescan on `unknownRef`
- [x] write tests:
  - a write by another process to a clean open note reloads it on `panelDidShow`
  - a write to a dirty note followed by a save leaves both versions and the banner naming the conflict note
  - a second change during the conflict save keeps the text dirty, and the next edit saves it with another conflict note
  - a note moved by another store while open is followed to its new path, with no banner
  - a deleted file is detected on `panelDidShow`; the text stays; `saveAsNewNote` writes it to a new file
  - switching away from, `newNote`, `open` and `prepareToQuit` in `.deletedElsewhere` with unsaved edits each write the text as a new note; without unsaved edits they write nothing
  - `open(ref:)` finds a note written after the last scan by suffix and by full `id`
- [x] write tests for failures:
  - a note over 1 MiB opens as `.tooLarge`; a non-UTF-8 note as `.unreadable`
  - a folder made read-only gives `.saveFailed`; the next edit after fixing it saves
  - with the folder read-only, leaving throws `couldNotSave`, the note stays open with `.leaveRefused`, `setNotesFolder` keeps the old folder, and `prepareToQuit` returns `false`
  - (permission tests skipped when run as the superuser)
- [x] run tests - must pass before task 8

### Task 8: `AppControlHandler`

**Files:**
- Create: `Sources/EMinorAppCore/AppControlHandler.swift`
- Create: `Sources/EMinorAppCore/PanelControlling.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift` (`FakePanel`)
- Create: `Tests/EMinorAppCoreTests/AppControlHandlerTests.swift`

- [x] implement the commands and the error mapping from Technical Details
- [x] write tests:
  - `ping` and `panel.*` answer while the first scan is held by `GatedFileAccess` on `coordinateReading` (`.serialized`)
  - `ping` returns the version and protocol 1
  - `panel.show`/`hide` reach `FakePanel`; `panel.toggle` hides a visible panel and shows a hidden one
  - `note.open` by suffix, path and full `id` opens the note in the session and shows the panel
  - a note over 1 MiB opens, and the session shows `.tooLarge`
- [x] write tests for errors: an unknown ref → `not_found` after one rescan; an ambiguous suffix → `ambiguous` without candidates; an invalid path → `invalid_argument`; no notes folder → `not_found`; a refused leave → `internal` with the panel shown
- [x] write one test through a real `ControlServer` and `ControlClient` on a socket in `withShortTemporaryDirectory`, so the handler is checked over the wire
- [x] run tests - must pass before task 9

### Task 9: `MenuModel` and `PanelToggle`

**Files:**
- Create: `Sources/EMinorAppCore/MenuModel.swift`
- Create: `Sources/EMinorAppCore/AppWarning.swift`
- Create: `Sources/EMinorAppCore/PanelToggle.swift`
- Create: `Tests/EMinorAppCoreTests/MenuModelTests.swift`
- Create: `Tests/EMinorAppCoreTests/PanelToggleTests.swift`

- [x] implement `MenuModel`, `AppWarning` and `PanelToggle` from Technical Details
- [x] write tests:
  - the five newest notes by effective `updated`
  - the list follows `indexRevision` after a save, a create and a trash
  - each `PanelToggle` row
- [x] write tests for edge cases: fewer than five notes; no notes folder; settings warnings, an invalid config, an Option-only hotkey and a control server error each become their warning
- [x] run tests - must pass before task 10

### Task 10: `NotesFolderSetup`

**Files:**
- Create: `Sources/EMinorAppCore/NotesFolderSetup.swift`
- Create: `Tests/EMinorAppCoreTests/NotesFolderSetupTests.swift`

- [x] implement `suggestedFolder`, `prepareSuggestedFolder` and `choose`
- [x] write tests: iCloud Drive/Notes when `com~apple~CloudDocs` exists, otherwise `~/Notes`; the folder is created when missing and left alone when present; `choose` writes `notesDir` as `~/…` and keeps the file's other keys
- [x] write tests for errors: `choose` on an invalid or newer-version config file fails without writing; a folder outside the home directory is written as an absolute path
- [x] run tests - must pass before task 11

### Task 11: Manual checklist file

**Files:**
- Create: `docs/app-checklist.md`
- Modify: `docs/README.md`
- Modify: `AGENTS.md`

- [x] create the checklist with a section per area (launch, panel, hotkey, menu, editor, saving, control), filled by tasks 12–16
- [x] link it from `docs/README.md` and from AGENTS.md's "App UI is verified by a manual checklist"
- [x] no code; nothing to test

### Task 12: Xcode project and the menu-bar app

**Files:**
- Create: `project.yml`
- Create: `App/EMinorApp.swift`
- Create: `App/AppDelegate.swift`
- Create: `App/AppController.swift`
- Create: `App/UserDefaultsUIState.swift`
- Create: `App/MenuBarContent.swift`
- Create: `App/AppWarning+Text.swift`
- Modify: `AGENTS.md` (the format lint covers `App`)
- Modify: `docs/app-checklist.md`

- [x] `project.yml` with the build settings from Technical Details; `xcodegen generate` and a Debug build work; the format lint covers `App`
- [x] the app launches without a Dock icon; `AppController` builds the session, reads settings and calls `setNotesFolder`; the status item is inserted through `isInserted`
- [x] menu items: Show Notes, New Note, recent notes, Open Notes Folder in Finder, warnings with their localized text, Quit
- [x] checklist rows: no Dock icon or ⌘⇥ entry; the menu's items; an invalid `config.json` shows a warning item
- [x] build with `xcodebuild` - must pass before task 13

### Task 13: Panel and global hotkey

**Files:**
- Create: `App/NotesPanel.swift`
- Create: `App/PanelController.swift`
- Create: `App/GlobalHotKey.swift`
- Modify: `App/AppController.swift`
- Modify: `docs/app-checklist.md`

- [x] the panel's level, Spaces and full-screen behaviour, non-activating focus, size, minimum and remembered frame
- [x] the hotkey from settings through `HotKeyBinding`, re-registered on input source changes, the toggle rule through `PanelToggle`, warnings for a failed or Option-only registration
- [x] `hideOnDeactivate` on key resignation, `panelDidShow` on show and on becoming key, and `appearance`, applied at launch
- [x] checklist rows:
  - typing in the panel leaves the previous app frontmost
  - the panel over a full-screen app and on another Space
  - the three toggle cases
  - with `hideOnDeactivate`, clicking into the app you came from hides the panel; opening the folder picker does not
  - `opt+n` shows the Option-only warning; best effort: a shortcut another app holds exclusively shows the unavailable warning
  - the hotkey still works after switching to another keyboard layout; on a QWERTZ layout `ctrl+opt+z` is the key labelled Z
  - the frame survives a relaunch
- [x] build with `xcodebuild` - must pass before task 14

### Task 14: Editor view

**Files:**
- Create: `App/EditorViewController.swift`
- Create: `App/BannerView.swift`
- Modify: `App/PanelController.swift`
- Modify: `docs/app-checklist.md`

- [x] the TextKit 2 text view: `edit(_:revision:)` on change; `onReload` applied synchronously (text replaced, undo manager cleared, cursor kept where possible); the font settings
- [x] banners for the session's `Banner` cases (the conflict banner opens the conflict note, "Save as new note" for `.deletedElsewhere`); placeholders for loading, no folder, too large and unreadable
- [x] save on hide
- [x] checklist rows:
  - frontmatter never appears and survives an edit
  - autosave after a pause; typing fast keeps the cursor and undo history
  - `eminor note append` to the open note, then showing the panel, reloads it; the same with the panel left visible, then clicking into it
  - the same with unsaved text gives the conflict banner and both files
  - `eminor note mv` of the open note: the editor follows it without a banner
  - deleting the open note's file in Finder after typing, then showing the panel, gives the deleted banner; switching notes saves the text as a new note
  - `eminor note rm` of a clean open note, then quitting: no note comes back
  - a 2 MB note shows the too-large message
- [x] build with `xcodebuild` - must pass before task 15

### Task 15: Panel shortcuts and the notes folder

**Files:**
- Modify: `App/NotesPanel.swift`
- Modify: `App/EditorViewController.swift`
- Create: `App/NotesFolderPicker.swift`
- Modify: `App/AppController.swift`
- Modify: `docs/app-checklist.md`

- [x] `⌘N`, `⌘W` and the editing shortcuts in `NotesPanel.performKeyEquivalent`; `Esc` and `⌘⌫` in `textView(_:doCommandBy:)`
- [x] first launch: no `notesDir` and a valid config → activate, `NSOpenPanel` at the prepared suggestion, `NotesFolderSetup.choose`, a new store, `session.setNotesFolder`, then the panel with a new empty note; the same picker behind "Choose Notes Folder…" when the folder is unreachable
- [x] the last open note reopens at launch
- [x] checklist rows: each shortcut, including `⌘C/⌘V/⌘X/⌘A/⌘Z/⇧⌘Z` while another app is frontmost, `⌘⌫` not deleting to line start and `Esc` not opening completions; first launch with the config file removed ends with the panel showing an empty note; the picker opens in front; an invalid config shows the warning instead of the picker; an unreachable folder (renamed while the app is closed) shows the button; the last note reopens
- [x] build with `xcodebuild` - must pass before task 16

### Task 16: Control server, single instance and quit

**Files:**
- Modify: `App/AppController.swift`
- Modify: `App/AppDelegate.swift`
- Modify: `App/EMinorApp.swift`
- Modify: `docs/app-checklist.md`

- [x] the launch order from Technical Details: session, panel controller and `AppControlHandler` first, then `ControlServer`, then the status item, settings, hotkey and store; quit on `anotherInstanceRunning`, a warning item on `socketInUse` or `pathOccupied`
- [x] quit through `prepareToQuit`, with the "Quit without saving" / "Cancel" alert when it returns `false`; the server is stopped before replying
- [x] checklist rows (the control-protocol plan's Post-Completion checks):
  - `nc -U` ping, also while a large folder is still scanning
  - `eminor panel toggle` with the app not running launches it and shows the panel within 3 s; run again, it hides the panel
  - `eminor note new --title x --open` shows the note
  - a second copy of the app quits without a menu-bar item, hotkey warning or picker
  - quitting with unsaved text saves it; quitting with the folder read-only shows the alert
- [x] build with `xcodebuild` - must pass before task 17

### Task 17: Verify acceptance criteria

- [x] every requirement of `app.md` outside Switcher, Editor styling and Settings is implemented or listed as out of scope in this plan
- [x] the never-lose-text paths have tests: conflict save, a second conflict during the save, edits during a leave, stale-revision edits, a move followed by `id`, deleted file on show and on leave, discard only of unchanged session-created notes, failed save on leave and on quit
- [x] run the full suite: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- [x] run `swift build -c release` and `xcodebuild -scheme EMinor -configuration Release build` (warnings are errors)
- [x] check that every `@unchecked Sendable`, `nonisolated(unsafe)`, `MainActor.assumeIsolated` or `Task.detached` has a comment saying why it is safe
- [x] run every row of `docs/app-checklist.md` by hand (skipped - manual, left for the maintainer)

### Task 18: [Final] Update documentation

- [x] `docs/architecture.md`: "Built so far" includes `EMinorAppCore` and the app skeleton
- [x] `README.md`: building and running the app (`xcodegen generate`, `xcodebuild`, where the built app lands)
- [x] `docs/README.md`: the app spec's status
- [x] `AGENTS.md` testing conventions: `ManualClock` in the test helper list; `GatedFileAccess`, `.serialized` gated suites and `waitUntilIdle` for session tests
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at the end of the run)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- run `docs/app-checklist.md` on this Mac, with the notes folder in iCloud Drive and in a local folder
- known gap until the sync slice: notes created or changed by the CLI appear in the menu's recent list only after the next scan (relaunch, a folder change, or a ref or open note that misses)

**Next plans:**
- `MarkdownStyler` and editor styling, with clickable task checkboxes; adds the `swift-markdown` dependency
- the switcher (`⌘P`)
- the Settings window, live reload of `config.json`, launch at login, `eminor` in the bundle and "Install…"
- `sync-and-conflicts.md`: FSEvents, `NSFilePresenter`, Restore/Discard, iCloud conflict versions and downloads; revisit `.forDeleting` for `discardIfEmpty`
