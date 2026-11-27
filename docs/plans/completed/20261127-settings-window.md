# Settings window and live config reload

## Overview

- Fourth app slice, plan A of the Settings slice from `docs/spec/settings.md`: the app watches `config.json` and applies changes made by the CLI or an editor without a restart; a native Settings window (General, Appearance, Panel) edits the same file; launch at login; `⌘,` in the panel and "Settings…" in the menu bar menu
- Starts after `docs/plans/completed/20261127-switcher.md`. Plan B (`docs/plans/20261127-cli-in-app-bundle.md`, `eminor` inside the app bundle and the install item) is independent; then `sync-and-conflicts.md`
- Open questions resolved with the maintainer:
  - the command-line tool install lives in the menu bar menu ("Tools" submenu, plan B), not in the Settings window, so the General tab drops the "Command-line tool" row
  - a `notesDir` change from outside while the open note cannot be saved keeps the old folder open, shows a notice in the panel, retries after the next successful save, and never rewrites `config.json`
  - "Open config file" on a missing file creates it with `{"version": 1}` (a deliberate user action, so writing is allowed)
  - launch at login: when macOS reports that approval is needed, or registering fails, a caption under the checkbox explains it with a button that opens Login Items in System Settings
- Decisions made while planning (Claude owns technical decisions, CLAUDE.local.md):
  - the Settings window is an `NSWindow` owned by the app, with an `NSTabViewController` in toolbar style hosting one SwiftUI view per tab, not a SwiftUI `Settings` scene. A `Settings` scene can only be opened from SwiftUI (`SettingsLink`, `openSettings`); the AppKit panel's `⌘,` has no supported way to reach it, and an accessory app needs explicit activation anyway. The toolbar-tab layout is the native settings look. The app stays an accessory app throughout: no Dock icon, not in `⌘⇥` (D46; D38's "Why" is updated)
  - the config file is watched with kqueue (`DispatchSource` file system sources) on the nearest existing directory of `~/.config/eminor`, `~/.config`, `~`, on the file itself, on a symbolic link's target directory, and on `~/.config` as well when `~/.config/eminor` is itself a link; every event rebuilds the watch set and triggers a reload. Watching directories catches atomic replacement (a new inode), watching the file catches in-place writes, watching directories for deletion and renaming lets the set fall back to the parent, and the fallback directories catch the folder being created later (D45)
  - reloads are debounced: one reload 250 ms after the last change event, timed by an injected clock. Editors pass through valid but misleading states while saving (an in-place writer truncates first; vim and emacs rename the original away; a dotfiles link dangles during a checkout); an empty or missing file means "no `notesDir`", and acting on it would close and reopen the notes folder (D45)
  - one apply path: every reload and every write from the Settings window ends in `SettingsController.apply(_:)`, which acts only on the keys whose value in the file changed since the file was last read. The two exceptions run before writing: the hotkey is registered first (the previous one stays active on failure), and a chosen notes folder is switched to first (nothing is written when the switch is refused or the folder cannot be scanned), as first launch already does. After such a write, the key is recorded as already applied, so it is not applied a second time
  - comparing against the last file read, not against the applied state, means a failed write or a deferred folder switch does not make the next reload undo or repeat anything
  - launch is special: the first apply applies every key, the folder switch included (also to "no folder"), so the session always leaves its loading state. An invalid or unreadable file at launch applies the defaults once (default panel settings, the default hotkey, no folder); later, an invalid or unreadable file keeps the last valid settings and applies nothing. When it becomes valid again, the keys that differ from the last valid file are applied
  - a newer-version (read-only) file applies its settings, but every write is refused up front, folder choices included, and the panel's "Choose Notes Folder…" is unavailable, so a folder that could never be saved is not switched to
  - `notesDir` removed from the file while the app runs shows the "Choose Notes Folder…" placeholder; the first-launch picker opens only at launch
  - a `notesDir` from outside that cannot be scanned keeps the previous folder open and shows a notice in the panel and in Settings → General; it is tried again on the next change of `notesDir` or at the next launch
  - the shortcut recorder suspends the global hotkey while it records, so pressing the current shortcut records it instead of toggling the panel. Recording ends when the recorder loses focus, the Settings window closes or resigns key, or the app deactivates. While recording, Esc cancels; every other key combination, `⌘W` and `⌘Q` included, is recorded
  - a recorded key becomes a letter or digit only when registering that shortcut gives the same physical key back (the inverse of D37's binding rule); otherwise it is unsupported, so the key pressed is always the key registered, also on layouts like French AZERTY
  - closing the Settings window: when the app is active and the Settings window was key, the app deactivates first, so the app you came from is frontmost again, and a visible panel is made key after the app has resigned active (the panel is non-activating); otherwise nothing takes focus. The Settings window floats at the panel's level, so the panel never covers it
- Out of scope:
  - `eminor` in the bundle and the install item (plan B)
  - FSEvents on the notes folder, `NSFilePresenter`, iCloud downloads and conflict versions (sync slice)
  - settings beyond the six keys in `settings.md`

## Context (from discovery)

- Specs: `docs/spec/settings.md` (whole spec: UI, Live reload, Invalid configuration, Shortcut format, Not in the file), `docs/spec/app.md` (Panel `hideOnDeactivate`, Keyboard shortcuts `⌘,`, Menu bar "Settings…", First launch), `docs/spec/cli.md` "Installation" (plan B); D37 (layout-aware key codes, Option-only refused), D38 (SwiftUI `App` with `MenuBarExtra`), D35 (logic in `EMinorAppCore`)
- Existing pieces:
  - `ConfigStore` (`EMinorCore`): `fileURL`, `load() throws(ConfigError) -> ConfigFile?` (nil for missing or dangling link), `update(_:)` (read-modify-write, returns the document after the change, no write when bytes are unchanged, refuses invalid and newer files, writes through symbolic links)
  - `ConfigFile`: `set(_:to:)`, `unset(_:)`, `serialized()` (`isReadOnly` is internal); `UserSettings(file:homeDirectory:)`: `notesDirectory`, `hotkey`, `appearance`, `fontSize`, `hidesOnDeactivate`, `editorFont`, `warnings`, `isReadOnly`; `ConfigError` (`invalidJSON`, `notAnObject`, `newerVersion`, `readFailed`, `writeFailed`)
  - `NotesFolderSetup.choose(_:configStore:homeDirectory:)` writes `notesDir` (home-relative when inside the home directory) and returns `Void`
  - `App/AppController.swift`: `applySettings()` reads the config once at launch and calls `menuModel.setSettings`, `panel.setFolderChoiceAvailable`, `panel.configure(hidesOnDeactivate:appearance:editorFont:fontSize:)`, `hotKey?.register`, `setNotesDirectory` (builds the `FolderStore`, calls `session.setNotesFolder`, returns whether it switched; called with `nil` too, which leaves the loading state), then the first-launch picker; `chooseNotesFolder` switches first, then writes with `NotesFolderSetup.choose`
  - `EditorSession.content` starts as `.loading` and only `setNotesFolder` moves it on. `setNotesFolder(_:folderKey:) -> FolderSwitch` (`.switched`, `.refused`, `.unusable`) saves the open note while leaving it; a refusal also sets the `.leaveRefused` banner. `waitUntilIdle()` for tests; successful writes go through `saveStep` and the create path
  - `MenuModel.setSettings(UserSettings?)` (`nil` = config unusable, which also clears the shown hotkey), `setHotKeyProblem`; `AppWarning` cases `.settings`, `.configInvalid`
  - `App/GlobalHotKey.swift`: `register(_:)` reports problems through `onProblem` only; it re-registers on input source changes. `HotKeyBinding` holds the key code tables; `KeyboardLayout.keyCode(typing:)` and `LiveKeyboardLayout`; `Set<Shortcut.Modifier>(NSEvent.ModifierFlags)` in `ModifierFlagsMapping.swift`
  - `StylingPipeline` runs its parse in a `@concurrent` static function: the pattern for work off the main actor
  - `App/NotesPanel.swift` `performKeyEquivalent` handles the panel's `⌘` shortcuts itself because the app has no active main menu while the panel takes typing; `App/PanelController.swift` `panelResignedKey` keeps the panel when the app's own window becomes key and hides it (with `hideOnDeactivate`) when `NSApp.keyWindow == nil`; `App/BannerView.swift`; `App/EditorViewController.swift` renders the session banner; `App/MenuBarContent.swift`; `App/EMinorApp.swift`
  - tests: `makeStore`, `GatedFileAccess`, `makeReadOnly` / `restorePermissions`, `InMemoryUIState`, `FakePanel`, `FakeKeyboardLayout` and `waitUntil(_:)` in `Tests/EMinorAppCoreTests/TestSupport.swift`; `withTemporaryRoot`, `ManualClock` in `EMinorTestSupport`
- Decision log ends at D44; this plan adds D45–D47
- Custom planning rules mention testify, moq, synctest, IDE MCP formatting and `site/content/docs`. These are conventions from other projects and do not apply here; the Swift Testing conventions in AGENTS.md do

## Development Approach

- **testing approach**: Regular (code first, then tests within the same task)
- complete each task fully before moving to the next
- make small, focused changes; the `KeyCodes` extraction in Task 10 is a pure refactor and its own commit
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
- App-target tasks (12–14) contain SwiftUI/AppKit only. Their check is `make app` plus new rows in `docs/app-checklist.md`, run by hand. The decisions they need (what to apply, when to write, when recording ends, recorder mapping, login item states) live in `EMinorCore` / `EMinorCoreApple` / `EMinorAppCore` and are unit tested in earlier tasks
- Task 1 records the planning decisions in the specs. A rule that changes later is updated in the task that changes it (AGENTS.md)

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as `@Test(arguments:)`; config bytes compared with `expectSameBytes`
- **`ConfigStore`** (`EMinorCoreTests`): temporary home directories, as the existing config tests do
- **`ConfigWatcher`** (`EMinorCoreAppleTests`, `#if canImport(Darwin)`): the watch-set computation (which paths, with which events, for a given file system state) is an internal function tested deterministically against temporary layouts. Teardown is checked through an internal count of open descriptors (`@testable`). Three or four real-time smoke tests remain: each records the watcher's internal event count just before its final change, then awaits a count beyond it with a 5 s timeout. This waits on real time, like the control client's reply-timeout test: kqueue delivers on its own schedule and takes no clock. AGENTS.md records the second exception (Task 3)
- **`EMinorAppCore`**: `SettingsController` runs against a temporary home (real `ConfigStore`), a `ManualClock` for the debounce, and a `FakeSettingsApplier` that records every call. The fake answers scripted `FolderSwitch` and hotkey results, or, in forwarding mode, builds a `makeStore` for the folder and calls a real `EditorSession`. Most tests call `reload()` directly; tests of the change stream yield to an `AsyncStream` the test owns, advance the clock and wait with `waitUntil(_:)`. Tests drain with `waitUntilIdle()` and never sleep. A refused leave is caused with `makeReadOnly` (`.serialized`, skipped as superuser)
- **App target**: no unit tests. `make app` must pass, and each app task adds rows to `docs/app-checklist.md`
- Commands: `swift build`, `swift test`, `make lint`, `make app`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

```
App/ (AppKit + SwiftUI)                    EMinorAppCore                          EMinorCore / EMinorCoreApple
───────────────────────                    ─────────────                          ────────────────────────────
AppController ── SettingsApplying ◀─────── SettingsController ──────────────────▶ ConfigStore (load, update,
  panel.configure, GlobalHotKey,             debounce · reload · apply(diff)        createIfMissing)
  setNotesDirectory                          writes · pending folder · recording   UserSettings
                                             ▲            │                        ConfigWatcher (kqueue)
ConfigWatcher.changes() ───────────────────┘            ▼                            └─ AsyncStream<Void>
SettingsWindowController                     MenuModel (warnings, hotkey)
  NSTabViewController (toolbar)              EditorSession.onNoteSaved ── retry
    GeneralSettingsView ─────────────────▶  LoginItemModel ── LoginItemService ◀── SMAppServiceLoginItem (App/)
    AppearanceSettingsView                   ShortcutRecording ◀── ShortcutRecorderView (App/)
    PanelSettingsView
```

- **`EMinorCore`** gets `ConfigStore.createIfMissing()`. **`EMinorCoreApple`** gets `ConfigWatcher`, which turns file system events into an `AsyncStream<Void>` of "the config may have changed"
- **`EMinorAppCore`** gets `SettingsController` (`@MainActor @Observable`): the settings in effect, whether the file can be edited, the warnings, the folder notice, every write the Settings window makes, and the rules for when and what to apply when the file changes. `LoginItemModel` and `ShortcutRecording` hold the launch-at-login and recorder logic
- **`App/`** conforms `AppController` to `SettingsApplying`, starts the watcher, and adds the Settings window, the recorder view, the `SMAppService` wrapper, `⌘,` and "Settings…". The App only draws and forwards events

## Technical Details

### `ConfigStore.createIfMissing()` (`EMinorCore`)

- `public func createIfMissing() throws(ConfigError) -> Bool`: when there is no file at `fileURL` (and no link), creates the directories as `update` does and writes `{"version": 1}` (`ConfigFile` with only the version, serialised as usual, so the bytes match what `update` would write) atomically; returns whether it created the file
- An existing file, valid or not, is left alone (`false`). A dangling symbolic link throws `.writeFailed` (never replaced by a regular file, same as `update`). An unreadable path (a directory at the path) is left alone and returns `false`; opening it then shows whatever the system shows

### `ConfigWatcher` (`EMinorCoreApple`)

- `public final class ConfigWatcher: Sendable`, `init(fileURL: URL, homeDirectory: URL)`; `public func changes() -> AsyncStream<Void>` (buffering newest 1) builds the watch set synchronously before it returns, so a change made right after the call is seen. The stream's termination cancels every source
- Watch set (internal `static func watchSet(fileURL:homeDirectory:) -> [WatchedPath]`, each with a path and an event mask), rebuilt after every event:
  - the nearest existing directory of `~/.config/eminor`, `~/.config`, `~` (`.write` for entries added, removed or renamed; `.delete`, `.rename` so the set falls back to the parent when the directory goes away)
  - `~/.config` as well when `~/.config/eminor` is a symbolic link, so retargeting the link is seen
  - the file itself when it exists, opened through a link if it is one (`.write`, `.extend`, `.attrib`, `.delete`, `.rename`, `.link`)
  - when the file is a symbolic link: the target's directory (`.write`, `.delete`, `.rename`), so atomic replacement of the target is seen
- Descriptors are opened with `O_EVTONLY` and closed in each source's cancel handler; sources run on one private serial `DispatchQueue` (bridging a callback API at the edge, allowed by AGENTS.md); shared state (sources, internal event count, open descriptor count) is guarded by `Mutex`, no `@unchecked Sendable`. A path that cannot be opened is skipped; the parent directory's events cover its later creation
- Each event batch rebuilds the set, then yields once; consumers debounce and re-read the file

### `EditorSession.onNoteSaved` (`EMinorAppCore`)

- `@ObservationIgnored public var onNoteSaved: (@MainActor () -> Void)?`, called synchronously after every successful write of the open note's text (a save, the creation of a new note's file, a deleted note written as new), also when the write is part of leaving the note. Not called for tag writes of other notes or for conflict copies alone

### `SettingsController` (`EMinorAppCore`, `@MainActor @Observable public final class`)

- `init(configStore: ConfigStore, homeDirectory: URL, clock: any Clock<Duration>, applier: some SettingsApplying, menuModel: MenuModel, session: EditorSession)`; sets `session.onNoteSaved`. `AppController` owns the controller and is its applier; the reference cycle lasts the app's lifetime and is intended, so the applier is held strongly
- `SettingsApplying` (`@MainActor public protocol`, own file):
  - `func applyPanelSettings(_ settings: PanelSettings)` (`PanelSettings`: `appearance`, `editorFont`, `fontSize`, `hidesOnDeactivate`; `Equatable` struct, own file)
  - `func registerHotkey(_ shortcut: Shortcut?) -> MenuModel.HotKeyProblem?` (also updates the menu warning, as today)
  - `func switchNotesFolder(to directory: URL?) async -> FolderSwitch`
  - `func setFolderChoiceAvailable(_ isAvailable: Bool)` (the panel's "Choose Notes Folder…"; `true` only while `access == .editable`)
- Observable state:
  - `settings: UserSettings`: the last valid settings, defaults before the first valid read
  - `access: ConfigAccess`: `.editable`, `.readOnly` (newer version), `.unusable(ConfigProblem)` (`.invalid` for `invalidJSON` / `notAnObject`, `.unreadable` for `readFailed`). Typed values only; `App/` owns the strings
  - `folderNotice: FolderNotice?`: `.switchPending(URL?)` (`nil`: closing the folder because `notesDir` was removed), `.unusable(URL)`
  - `isRecordingShortcut: Bool`
- Operations run on a serial chain (`enqueue`, as in `EditorSession`), so reloads and writes never interleave; `waitUntilIdle()` for tests
- Config file I/O (`load`, `update`, `createIfMissing`) runs in `@concurrent` static helpers, as `StylingPipeline.parse` does, so none of it runs on the main actor
- `start(changes: AsyncStream<Void>) async`: one immediate reload, then a task that, for every element, (re)starts a 250 ms debounce on the injected clock; when it elapses without a newer element, one reload is enqueued. The App passes `ConfigWatcher.changes()`
- `reload()`: reads the file, then:
  - missing file → an empty `ConfigFile`
  - read error or invalid document → `access = .unusable(…)`, `menuModel.setSettings(settings, isUsable: false)`, `applier.setFolderChoiceAvailable(false)`. At launch (`lastFileSettings == nil`) the defaults are applied once through `apply` (and recorded as the last file settings) while `access` stays `.unusable`; later, nothing is applied
  - valid document → `apply(UserSettings(file:homeDirectory:))`
- `apply(_ new: UserSettings)`: compares with `lastFileSettings` (`nil` at launch, so every key applies once):
  - any of the four panel values changed → `applyPanelSettings`
  - `hotkey` changed → `registerHotkey` (skipped while recording; recording ends by registering the file's hotkey)
  - `notesDirectory` changed (compared by standardised path), or launch → folder rule below
  - then `settings = new`, `lastFileSettings = new`, `access` from `isReadOnly`, `menuModel.setSettings(new, isUsable: true)`, `applier.setFolderChoiceAvailable(access == .editable)`
- Folder rule (decision 2), with `folderInUse` (the folder the session last switched to, `nil` for none) and `pendingFolder`:
  - not at launch and target equals `folderInUse` → clear `pendingFolder` and `folderNotice`
  - otherwise `switchNotesFolder(to: target)` (target may be `nil`):
    - `.switched` → `folderInUse = target`, clear `pendingFolder` and `folderNotice`
    - `.refused` → `pendingFolder = target`, `folderNotice = .switchPending(target)`
    - `.unusable` → `folderNotice = .unusable(target)`, `pendingFolder` cleared
  - `onNoteSaved` enqueues a retry; the retry reads `pendingFolder` when it runs (not when it was enqueued) and does nothing when there is none, so the save made while leaving the note during a switch does not retry a stale folder. A later refusal keeps it pending
  - every `.switched`, from any path (reload, retry, `chooseNotesFolder`), clears the pending folder and the notice
- Writes: refused up front with `.notEditable` unless `access == .editable`. Each runs `ConfigStore.update`, then `apply` of the returned document; when the file has turned invalid since the last reload, the error sets `access = .unusable(…)` as a reload would and the write reports `.notEditable`
  - `setAppearance(_:)`, `setEditorFont(_:)`, `setFontSize(_:)` (10–32, else `.invalidValue`), `setHidesOnDeactivate(_:)`, all `async throws(SettingsChangeError)`; a failed write reports `.notSaved`, applies nothing and leaves `settings` unchanged
  - `setHotkey(_ shortcut: Shortcut?) async throws(HotkeyChangeError)`: ends recording without re-registering, registers the new shortcut; on a problem re-registers the previous one and throws `.unavailable` / `.optionOnly` with nothing written; on a write failure re-registers the previous one and throws `.notSaved`. After a successful write, `lastFileSettings.hotkey` is set to the new shortcut before `apply`, so `registerHotkey` runs exactly once per `setHotkey`
  - `chooseNotesFolder(_ folder: URL) async -> FolderChoice` (`.switched`, `.notEditable`, `.refused`, `.unusable`, `.switchedButNotSaved`): `.notEditable` without switching unless `access == .editable`; otherwise switches first and writes with `NotesFolderSetup.choose` (changed to return the document) only after `.switched`, then records `folderInUse` and `lastFileSettings.notesDirectory` before `apply`, so the folder is not switched a second time. Used by the Settings window, the panel's "Choose Notes Folder…" and first launch, so there is one write path. After a write failure `lastFileSettings` still holds the old folder, so the next reload does not switch back unless `notesDir` itself changes
  - `beginRecordingShortcut()` registers `nil` and sets `isRecordingShortcut`; `endRecordingShortcut()` registers the file's hotkey again; both are idempotent
  - `prepareConfigFileForOpening() async throws(ConfigError) -> URL`: `createIfMissing()`, then the URL to open
- Errors: `SettingsChangeError` (`notEditable`, `invalidValue`, `notSaved`), `HotkeyChangeError` (`unavailable`, `optionOnly`, `notEditable`, `notSaved`); typed, own files

### `MenuModel.setSettings` change

- `setSettings(_ settings: UserSettings, isUsable: Bool)`: an unusable file shows `.configInvalid` and keeps the last valid hotkey in "Show Notes"; warnings come from the settings only while the file is usable

### `ShortcutRecording` (`EMinorAppCore`, `enum`)

- `static func shortcut(keyCode: UInt16, modifiers: Set<Shortcut.Modifier>, layout: some KeyboardLayout) -> RecordedKey`, with `RecordedKey`: `.shortcut(Shortcut)`, `.cancel` (Esc without modifiers), `.needsModifier` (no `ctrl`, `opt` or `cmd`), `.unsupportedKey`
- Letters and digits: the character the key types in the current ASCII-capable layout (`KeyboardLayout.character(forKeyCode:)`, new; `LiveKeyboardLayout` implements it with the `UCKeyTranslate` code it already has), else the ANSI letter or digit at that position. The candidate is accepted only when `HotKeyBinding` maps it back to the same key code; otherwise `.unsupportedKey`. Function keys, space, return, tab, escape and arrows come from fixed key codes, sharing `HotKeyBinding`'s tables (moved to one internal `KeyCodes` helper)
- An Option-only result is a valid `.shortcut`; registration reports `.optionOnly`, as the spec requires

### `LoginItemModel` (`EMinorAppCore`, `@MainActor @Observable`)

- `LoginItemService` protocol: `var status: LoginItemStatus { get }` (`.enabled`, `.disabled`, `.requiresApproval`, `.notFound`), `func register() throws`, `func unregister() throws`, `func openSystemSettings()`
- `isEnabled: Bool` (status `.enabled` or `.requiresApproval`), `caption: LoginItemCaption?` (`.requiresApproval`, `.failed`; `.notFound` shows no caption and the checkbox off, since registering creates the item), `refresh()`, `setEnabled(_:)`; a throwing call sets `.failed` and re-reads the status. `App/SMAppServiceLoginItem` wraps `SMAppService.mainApp`

### App pieces

- `AppController`: conforms to `SettingsApplying` (existing `panel.configure`, `hotKey.register`, `setNotesDirectory`, `panel.setFolderChoiceAvailable`); `applySettings()` becomes `settingsController.start(changes: ConfigWatcher(...).changes())`, then the first-launch picker when `access == .editable` and the file has no `notesDir`; `chooseNotesFolder` calls `settingsController.chooseNotesFolder`; panel notice wiring
- `GlobalHotKey.register(_:) -> MenuModel.HotKeyProblem?`: returns the problem as well as reporting it
- `SettingsWindowController`: one window, created on first use, centred, at `.floating` level, `toolbarStyle = .preference`, hosting controllers with `sizingOptions = .preferredContentSize`
  - `show()` activates the app and makes the window key
  - closing: when `NSApp.isActive` and the window was key, the app deactivates; when the app has resigned active and the panel is visible, the panel is made key. Otherwise nothing takes focus
  - the window resigning key, closing or the app deactivating ends shortcut recording
  - `Esc` (when not recording) and `⌘W` close it; `⌘C`, `⌘V`, `⌘X`, `⌘A`, `⌘Z`, `⇧⌘Z` are handled in the window's `performKeyEquivalent` when no main-menu Edit menu handles them, as `NotesPanel` does
  - `LoginItemModel.refresh()` whenever the window becomes key
- SwiftUI tabs in `App/Settings/`:
  - `GeneralSettingsView`: notes folder with "Choose…" as a sheet and "Show in Finder", the pending and unusable notices; shortcut recorder and "Clear"; launch at login with caption; "Open config file"
  - `AppearanceSettingsView`: theme, font size stepper and field (the field commits on Return or when it loses focus, an out-of-range value reverts), font
  - `PanelSettingsView`
  - `SettingsBanner` at the top of every tab for `.unusable` / `.readOnly` and the warnings, with an "Open config file" button; controls disabled unless `.editable` (launch at login, "Show in Finder" and "Open config file" stay enabled)
- `ShortcutRecorderView` (`NSView` in an `NSViewRepresentable`): click to record, shows glyphs (`ShortcutGlyphs`), maps `keyDown` / `performKeyEquivalent` through `ShortcutRecording` while recording, ends recording when it resigns first responder, shows the error from `setHotkey` and keeps the previous value
- "Open config file": opens the file with the app registered for JSON, or the default plain-text app when there is none

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests, specs and docs in this repository
- **Post-Completion** (no checkboxes): running the manual checklist on a Mac

## Implementation Steps

### Task 1: Record the planning decisions in the specs

**Files:**
- Modify: `docs/spec/settings.md`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`

- [x] `settings.md` UI: the window is a native toolbar-tab settings window opened with `⌘,` or "Settings…", floating at the panel's level; the app stays an accessory app (no Dock icon, not in `⌘⇥`) while it is open; drop the "Command-line tool" row from the mockup; the banner's "Open config file" creates `{"version": 1}` when the file is missing; launch-at-login caption for approval needed and failures; recorder rules (Esc cancels, every other combination including `⌘W` and `⌘Q` is recorded, needs `ctrl`/`opt`/`cmd`, the key pressed is the key registered, the global hotkey is suspended while recording, recording ends when focus leaves); closing returns to the previous app
- [x] `settings.md` Live reload: changes are applied shortly after the file settles; only keys whose value in the file changed are applied; a `notesDir` change that cannot be applied because the open note cannot be saved stays pending with a panel notice and is retried after the next successful save, the file is never rewritten; an unscannable folder keeps the previous one with a notice; removing `notesDir` shows the "Choose Notes Folder…" placeholder
- [x] `settings.md` Invalid configuration: at launch an unusable file means defaults and no notes folder; a newer `version` also makes "Choose Notes Folder…" unavailable
- [x] `app.md` Panel: the folder notice under the session banner; First launch references the shared choose path and the read-only case
- [x] `decisions.md`: D45 (kqueue on the nearest existing directory, the file, a link's target directory and a linked `eminor` folder's parent; debounced reloads and why), D46 (app-owned floating settings window with toolbar tabs hosting SwiftUI, accessory app throughout, rejected: SwiftUI `Settings` scene), D47 (live `notesDir` change: pending and retried after a save, never written back; any switch clears it); update D38's "Why" to point at D46
- [x] no code, no tests; `make lint` unaffected

### Task 2: `ConfigStore.createIfMissing`

**Files:**
- Modify: `Sources/EMinorCore/ConfigStore.swift`
- Modify: `Tests/EMinorCoreTests/ConfigStoreTests.swift`

- [x] add `createIfMissing()` reusing `update`'s directory creation and atomic write
- [x] tests: missing file creates `{"version": 1}` bytes identical to `ConfigFile()` serialised, with `~/.config/eminor` at `0700`; existing valid, invalid and newer-version files are untouched
- [x] tests: dangling symbolic link throws `.writeFailed`; a link to an existing file is untouched; a directory at the path returns `false`
- [x] run `swift test` - must pass before task 3

### Task 3: `ConfigWatcher`

**Files:**
- Create: `Sources/EMinorCoreApple/ConfigWatcher.swift`
- Create: `Tests/EMinorCoreAppleTests/ConfigWatcherTests.swift`
- Modify: `AGENTS.md`

- [x] implement `watchSet(fileURL:homeDirectory:)`, the sources with cancel-handler teardown, synchronous setup in `changes()`, rebuild after each event, internal event and descriptor counts
- [x] deterministic tests of `watchSet` (parameterized over layouts): only `~` exists; `~/.config` without `eminor`; `eminor` without the file; regular file; file as a link to a file elsewhere; dangling link; `~/.config/eminor` as a link to a directory; unopenable directory skipped
- [x] test: terminating the stream brings the open descriptor count back to zero
- [x] real-time smoke tests (each awaits an event count beyond the one recorded before the final change, 5 s timeout): atomic replace of an existing file; in-place append; `~/.config/eminor` deleted and recreated with the file; a link target replaced atomically
- [x] AGENTS.md: the watcher smoke tests are the second real-time exception
- [x] run `swift test` - must pass before task 4

### Task 4: `EditorSession.onNoteSaved`

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Modify: `Tests/EMinorAppCoreTests/EditorSessionTests.swift`

- [x] call the hook after each successful write of the open note's text
- [x] tests: called once per autosave (`ManualClock`), on the first-line file creation, on `saveNow` and when leaving a dirty note for another folder; not called for a save that writes nothing, a failed save (`makeReadOnly`), or a tag write of another note
- [x] run `swift test` - must pass before task 5

### Task 5: `SettingsController` reload, launch and apply

**Files:**
- Create: `Sources/EMinorAppCore/SettingsController.swift`
- Create: `Sources/EMinorAppCore/SettingsApplying.swift`
- Create: `Sources/EMinorAppCore/PanelSettings.swift`
- Create: `Sources/EMinorAppCore/ConfigAccess.swift`
- Modify: `Sources/EMinorAppCore/MenuModel.swift`
- Create: `Tests/EMinorAppCoreTests/SettingsControllerTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`
- Modify: `Tests/EMinorAppCoreTests/MenuModelTests.swift`

- [x] `SettingsController` with the chain, `@concurrent` file helpers, `start(changes:)` with the debounce, `reload()`, `apply(_:)` for panel values, hotkey and the launch folder switch (the full folder rule in task 6), `access`, `settings`
- [x] `MenuModel.setSettings(_:isUsable:)`
- [x] `FakeSettingsApplier` in `TestSupport.swift`, scripted mode only (forwarding mode in task 6)
- [x] tests (direct `reload()`): launch applies every key once, including `switchNotesFolder(nil)` without `notesDir`; launch with invalid JSON, not an object, or an unreadable path applies the defaults once (default hotkey, `switchNotesFolder(nil)`) with `access == .unusable`; a later invalid reload applies nothing and keeps the last valid settings; back to valid applies only what differs from the last valid file
- [x] tests: a change of one panel value calls `applyPanelSettings` once and nothing else; an unchanged reload calls nothing; a hotkey change registers once; newer version → `.readOnly` with values applied and `setFolderChoiceAvailable(false)`; missing file → defaults
- [x] tests (stream, `ManualClock`, `waitUntil`): elements within 250 ms coalesce into one reload; the file missing, then present again within the debounce applies nothing; truncated, then written within the debounce applies only the final value
- [x] tests: `MenuModel` keeps the hotkey and shows `.configInvalid` when unusable
- [x] run `swift test` - must pass before task 6

### Task 6: `SettingsController` notes folder rule

**Files:**
- Create: `Sources/EMinorAppCore/FolderNotice.swift`
- Modify: `Sources/EMinorAppCore/SettingsController.swift`
- Create: `Tests/EMinorAppCoreTests/SettingsControllerFolderTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`

- [x] implement the folder rule, `folderInUse`, `pendingFolder`, `folderNotice`, the retry from `onNoteSaved` reading `pendingFolder` when it runs
- [x] forwarding mode for `FakeSettingsApplier` (builds a `makeStore` for the folder and calls the session)
- [x] tests with the scripted fake: `.switched` clears the notice; `.refused` sets `.switchPending`; a later `onNoteSaved` retries and clears it; `.unusable` sets `.unusable` and does not retry on save; reverting `notesDir` to the folder in use clears a pending switch; a reload that changes another key leaves a pending switch alone; removal switches to `nil`; a refused removal stays pending as `.switchPending(nil)` and is retried on save
- [x] tests with a real `EditorSession` in forwarding mode (`.serialized`, skipped as superuser): open note in a read-only folder with unsaved text, `notesDir` changed in the file → stays in the old folder with `.switchPending`; restoring permissions and typing → the save succeeds, the folder switches, the notice clears; `config.json` bytes never change; the save made while leaving the note during the switch does not start a second switch; launch without `notesDir` ends at `.noFolder`
- [x] run `swift test` - must pass before task 7

### Task 7: `SettingsController` value writes and opening the config file

**Files:**
- Create: `Sources/EMinorAppCore/SettingsChangeError.swift`
- Modify: `Sources/EMinorAppCore/SettingsController.swift`
- Create: `Tests/EMinorAppCoreTests/SettingsControllerWriteTests.swift`

- [x] the four value setters and `prepareConfigFileForOpening`
- [x] tests: each setter writes the canonical value and applies it once; unknown keys and invalid values of other keys survive byte for byte; setting the current value writes nothing; `setFontSize(9)` and `33` throw `.invalidValue`
- [x] tests: every setter throws `.notEditable` on an invalid, unreadable or newer-version file, which stays unchanged; a file that turned invalid after the last reload throws `.notEditable` and sets `access` to `.unusable`; a read-only `~/.config/eminor` throws `.notSaved`, applies nothing and leaves `settings` unchanged
- [x] tests: `prepareConfigFileForOpening` creates a missing file and returns its URL; an existing file is returned unchanged
- [x] run `swift test` - must pass before task 8

### Task 8: `SettingsController` hotkey writes and recording

**Files:**
- Create: `Sources/EMinorAppCore/HotkeyChangeError.swift`
- Modify: `Sources/EMinorAppCore/SettingsController.swift`
- Create: `Tests/EMinorAppCoreTests/SettingsControllerHotkeyTests.swift`

- [x] `setHotkey`, `beginRecordingShortcut`, `endRecordingShortcut`
- [x] tests: success writes the canonical form and `registerHotkey` is called exactly once, also across the following reload; `nil` writes `""`; a scripted `.unavailable` / `.optionOnly` re-registers the previous shortcut, throws, and writes nothing; a write failure re-registers the previous one and throws `.notSaved`; `.notEditable` on a read-only file
- [x] tests: recording registers `nil`; a file hotkey change during recording is not registered until recording ends, then the file's hotkey is; `setHotkey` during recording ends it; begin and end are idempotent
- [x] run `swift test` - must pass before task 9

### Task 9: `SettingsController` notes folder choice

**Files:**
- Create: `Sources/EMinorAppCore/FolderChoice.swift`
- Modify: `Sources/EMinorAppCore/SettingsController.swift`
- Modify: `Sources/EMinorAppCore/NotesFolderSetup.swift`
- Modify: `Tests/EMinorAppCoreTests/NotesFolderSetupTests.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerFolderTests.swift`

- [x] `NotesFolderSetup.choose` returns the document after the change; `chooseNotesFolder`
- [x] tests: `NotesFolderSetup.choose` returns the written document
- [x] tests: `chooseNotesFolder` writes `~/…` only after `.switched` and the following reload does not switch again; `.refused` and `.unusable` write nothing; `.notEditable` on a read-only or unusable file without calling `switchNotesFolder`; a write failure returns `.switchedButNotSaved`, clears a pending folder, and neither the next reload nor the next save switches back
- [x] run `swift test` - must pass before task 10

### Task 10: `ShortcutRecording`

**Files:**
- Create: `Sources/EMinorAppCore/ShortcutRecording.swift`
- Create: `Sources/EMinorAppCore/KeyCodes.swift`
- Modify: `Sources/EMinorAppCore/HotKeyBinding.swift`
- Modify: `Sources/EMinorAppCore/KeyboardLayout.swift`
- Create: `Tests/EMinorAppCoreTests/ShortcutRecordingTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`

- [x] move the key code tables to `KeyCodes` (refactor, its own commit; `HotKeyBindingTests` unchanged and passing)
- [x] add `KeyboardLayout.character(forKeyCode:)`, implement it in `LiveKeyboardLayout`, extend `FakeKeyboardLayout` with the reverse map and add QWERTZ and French AZERTY fakes (letters moved, digits shifted, `,` on the M key, `m` on the semicolon key)
- [x] implement `ShortcutRecording.shortcut(keyCode:modifiers:layout:)` with the inverse-binding check
- [x] tests (parameterized): QWERTY and QWERTZ map the Z/Y keys to the typed letter; on AZERTY the M key (types `,`) is `.unsupportedKey` and the semicolon key records `m`; a layout without the key falls back to the ANSI letter only when the binding agrees; F1–F20, space, return, tab, arrows; Esc alone cancels, `ctrl+escape` is a shortcut; `shift+a` and plain `a` need a modifier; an unsupported key (`kVK_ANSI_Minus` on QWERTY) is reported; `opt+n` is a valid shortcut
- [x] tests: round trips in both directions on every fake layout: `HotKeyBinding` → `ShortcutRecording` gives back the shortcut, and a recorded key's binding gives back the key code
- [x] run `swift test` - must pass before task 11

### Task 11: `LoginItemModel`

**Files:**
- Create: `Sources/EMinorAppCore/LoginItemModel.swift`
- Create: `Sources/EMinorAppCore/LoginItemService.swift`
- Create: `Tests/EMinorAppCoreTests/LoginItemModelTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`

- [x] implement the model and the service protocol; `FakeLoginItemService` in `TestSupport.swift`
- [x] tests: enable registers and shows no caption; status `.requiresApproval` shows the approval caption with the checkbox on; `.notFound` shows the checkbox off without a caption; a throwing register shows `.failed` and re-reads the status; disable unregisters; `refresh()` picks up a change made in System Settings; `openSystemSettings` is forwarded
- [x] run `swift test` - must pass before task 12

### Task 12: Live reload in the app

**Files:**
- Modify: `App/AppController.swift`
- Modify: `App/GlobalHotKey.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/EditorViewController.swift`
- Create: `App/FolderNotice+Text.swift`
- Modify: `docs/app-checklist.md`

- [x] `AppController` conforms to `SettingsApplying`, creates `SettingsController` and starts it with `ConfigWatcher.changes()`; the first-launch picker and the panel's "Choose Notes Folder…" go through `chooseNotesFolder`
- [x] `GlobalHotKey.register` returns the problem
- [x] the panel shows the folder notice in a second `BannerView` under the session banner
- [x] checklist rows: `eminor config set fontSize 20`, `appearance dark`, `editorFont proportional`, `hideOnDeactivate true` and `hotkey ctrl+opt+m` apply without a restart; editing the file in an editor that writes in place, and saving it from vim, apply once without closing the notes folder; a dotfiles symlink applies; breaking the JSON shows the warning and keeps the settings, fixing it applies; launching with broken JSON shows the "Choose Notes Folder…" placeholder area with defaults; `notesDir` changed to another folder switches; changed while the folder is read-only and the note is dirty shows the notice and switches after the note can be saved; `config unset notesDir` shows the placeholder; deleting `~/.config/eminor` and recreating it with the CLI applies
- [x] `make app`; `swift test` still passes - must pass before task 13

### Task 13: Settings window, `⌘,` and "Settings…"

**Files:**
- Create: `App/Settings/SettingsWindowController.swift`
- Create: `App/Settings/GeneralSettingsView.swift`
- Create: `App/Settings/AppearanceSettingsView.swift`
- Create: `App/Settings/PanelSettingsView.swift`
- Create: `App/Settings/SettingsBanner.swift`
- Create: `App/SettingsChangeError+Text.swift`
- Modify: `App/NotesPanel.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/MenuBarContent.swift`
- Modify: `App/AppController.swift`
- Modify: `docs/app-checklist.md`

- [x] the window controller (floating level, close and activation order, edit shortcuts), the three tabs (without the recorder and launch at login, added in task 14), the banner with "Open config file", disabled controls, "Choose…" as a sheet, "Show in Finder", "Open config file", the folder notices in General
- [x] `⌘,` in `NotesPanel.performKeyEquivalent`; "Settings…" with `⌘,` in the menu after "Open Notes Folder in Finder"
- [x] checklist rows: `⌘,` from the panel and "Settings…" open the window in front of the panel, with toolbar tabs and no Dock icon; with `hideOnDeactivate` on the panel stays visible while Settings is open and after it closes; closing returns to the previous app and the panel is key again if it was visible; closing the window with its close button while another app is active leaves that app's focus alone; each control writes `config.json` at once and applies; the font size field accepts typing "20" and saves on Return; `eminor config set` while the window is open updates it; invalid JSON shows the banner with "Open config file" and disables the controls; a newer `version` shows the read-only banner and "Choose…" is disabled; "Open config file" with no file creates `{"version": 1}` and opens it; choosing an unreadable folder keeps the previous one; Esc and `⌘W` close the window; `⌘C`, `⌘V`, `⌘A`, `⌘Z` work in the font size field; VoiceOver reads every control
- [x] `make app`; `swift test` still passes - must pass before task 14

### Task 14: Shortcut recorder and launch at login

**Files:**
- Create: `App/Settings/ShortcutRecorderView.swift`
- Create: `App/Settings/SMAppServiceLoginItem.swift`
- Create: `App/HotkeyChangeError+Text.swift`
- Create: `App/LoginItemCaption+Text.swift`
- Modify: `App/Settings/GeneralSettingsView.swift`
- Modify: `App/Settings/SettingsWindowController.swift`
- Modify: `docs/app-checklist.md`

- [x] the recorder view with begin/end recording on focus, error display and "Clear"; the window ends recording when it resigns key or closes and when the app deactivates
- [x] the `SMAppService.mainApp` wrapper; the checkbox and caption; `refresh()` when the window becomes key
- [x] checklist rows: recording `⌃⌥M` writes `ctrl+opt+m` and the hotkey works at once; pressing the current hotkey while recording records it instead of toggling the panel; `⌘W` and `⌘Q` while recording are recorded (`⌘W` as a shortcut, the window stays open); switching to another app while recording restores the global hotkey; `opt+n` shows the Option-only error and keeps the previous shortcut; a shortcut held by another app (best effort) shows the error; Esc cancels; Clear disables the hotkey and the menu shows "Show Notes" without glyphs; on a QWERTZ layout the key labelled Z records `z`; on French AZERTY the key labelled M records `m`; launch at login toggles the item in System Settings → Login Items, and the app starts at login; when approval is needed the caption's button opens Login Items, and approving there while the window stays open updates the checkbox when the window is focused again
- [x] `make app`; `swift test` still passes - must pass before task 15

### Task 15: Verify acceptance criteria

- [x] every requirement in Overview is implemented, every resolved question reflected in the specs
- [x] edge cases: dangling config link, `~/.config` missing, invalid value in one key, newer version, write failure after a folder switch, refused removal of `notesDir`, launch with an unusable file
- [x] run the full suite: `swift build`, `swift test`, `make lint`, `make app`
- [x] run the new and touched sections of `docs/app-checklist.md` (pending manual verification on a Mac; not automatable)

### Task 16: [Final] Update documentation

- [x] `docs/architecture.md`: configuration flow (watcher → debounce → `SettingsController` → applier), the Settings window, `onNoteSaved`
- [x] `docs/README.md` and `docs/spec/app.md` status lines: Settings implemented
- [x] repository `README.md`: settings can be changed in the Settings window and apply live
- [x] `AGENTS.md` testing conventions: `FakeSettingsApplier` (scripted and forwarding modes), `FakeLoginItemService`, the layout fakes, `SettingsController.waitUntilIdle` and its debounce driven by `ManualClock`
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- run the Live reload, Settings window, Shortcut recorder and Launch at login rows of `docs/app-checklist.md` on a Mac with the app built from this branch, using a scratch `notesDir`
- launch at login registers the app at the path it runs from; check it from a copy in `/Applications`
