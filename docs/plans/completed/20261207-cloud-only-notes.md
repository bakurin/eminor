# Notes kept only in iCloud (files not yet downloaded)

## Overview

- Implement [sync-and-conflicts.md § Files not yet downloaded](../spec/sync-and-conflicts.md#files-not-yet-downloaded) and [D69](../decisions.md#d69-notes-not-downloaded-are-never-read-by-a-scan)
- With "Optimize Mac Storage", iCloud removes a note's content from the Mac. Today every scan reads every note through `NSFileCoordinator`, which downloads a cloud-only file and blocks until it arrives: the app's switcher and every CLI command can wait on the network and download the whole folder (D30)
- After this change the store never reads a note whose content is not on the device unless a caller explicitly waits for it. Such a note is listed by filename and keeps its last `id`. The app asks iCloud to download it once per launch and when it is opened, and opens it by itself once it arrives, showing "Downloading…" meanwhile. The CLI never asks for downloads and waits only for a note a command names

## Context (from discovery)

- `FolderStore.scan()` / `refresh(_:)` → `readSummary(at:lastID:)` (`Sources/EMinorCore/FolderStore.swift:569`) → `FileOperations.read` → `CoordinatedFileAccess.coordinateReading`. A read failure already produces `NoteSummary(unreadablePath:attributes:id:)`, which keeps the last indexed `id`; this is the path to reuse
- Other store reads of note content: `FolderStore+Search.swift:65` `searchedBody(at:)`; `FolderStore+ConflictVersions.swift:42` `keepConflictVersions(of:into:)` (reads through `readCurrent`, then a coordinated write in `markResolved`); `load`, `changedVersion`, and `assignID` (`FolderStore.swift:189`, calls `load`)
- `FolderStore+Watch.swift`: `.notes(paths, metadataOnly:)` re-reads `paths` but not the metadata-only ones
- `FolderStore+ConflictVersions.swift:29` `pathsWithUnresolvedConflicts(among:)` is the pattern for a `@concurrent nonisolated` lookup that returns promptly (D65); `EditorSession+ConflictVersions.swift:9` `startConflictSweep(in:)` is where the session runs it after scans
- `DoctorReport` (`Sources/EMinorCore/DoctorReport.swift`) is built from summaries; `--fix` lives in `Sources/EMinorCLIKit/Commands/DoctorCommand.swift`
- Platform hooks follow the `ConflictVersionSource` pattern: protocol in `EMinorCore`, no-op default, Apple implementation in `EMinorCoreApple`, passed to `FolderStore.init` by `App/AppController.swift:432`. The CLI creates its store in `Sources/EMinorCLIKit/NotesRoot.swift:66` (`makeStore(context:)`, `fileAccess` from `CLIContext`, no conflict versions)
- `EditorSession` (`Sources/EMinorAppCore/EditorSession.swift`): `Content` at `:14` with `.tooLarge` / `.unreadable`; `panelTitle` at `:153`; `waitUntilIdle` at `:409` waits for autosaves whose deadline passed (`AutosaveScheduler.Pending.hasDeadlinePassed`); `applyWatched` at `:566`; tag edit load at `:800`; `checkStep` at `:1153` (re-check, `changedVersion` at `:1169`); `restoreReadablePlaceholder` `:1202`; `restoreReappearedNote` `:1222`; `followMovedNote` `:1236` (also runs for a dirty note); `loadTarget` `:1293` (the only open path); `display` `:1330`
- `App/EditorViewController.swift:475` and `App/TagEditError+Text.swift` switch exhaustively over `Content` and `TagEditError`
- Test helpers: `makeStore` in `Tests/EMinorCoreTests/TestSupport.swift` and `Tests/EMinorAppCoreTests/TestSupport.swift`; `RecordingFileAccess` records reads; `GatedFileAccess` (only in `Tests/EMinorAppCoreTests/TestSupport.swift`, public API only) holds calls until released; `FakeConflictVersions` has its own file in `Sources/EMinorTestSupport/`; CLI tests build `CLIContext` in `Tests/EMinorCLIKitTests/StoreFixtures.swift` and `CLITestHarness.swift`
- `NoteJSON.swift` builds the note object from the scan's summary; `NoteCatCommand.swift:27` uses it after loading; `Skills/eminor/reference.md` documents the note object and the `doctor` keys

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task)
- complete each task fully before moving to the next; small, focused commits (`feat:`, `test:`, `docs:`)
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task, success and failure paths
- **CRITICAL: all tests must pass before starting the next task**: `swift build`, `swift test`, `make test-strict` and `swift format lint --strict --recursive Sources Tests App`; tasks that touch `App/` also build the app
- **CRITICAL: update this plan file when scope changes during implementation**
- Swift Testing with hand-written fakes (project convention; the user-level testify/moq rules do not apply to Swift)
- A dataless file cannot be created in a test (it needs a File Provider), so store and app logic are tested through a fake availability; the Apple implementation is tested only on ordinary files and verified by hand on iCloud (Post-Completion)

## Testing Strategy

- **unit** (`swift test`): core store behaviour with a fake availability; CLI output with a fake availability in `CLIContext`; `EditorSession` state machine with a fake availability, `GatedFileAccess` and `ManualClock`
- **app UI**: rows added to `docs/app-checklist.md`; no automated UI tests in this project
- **manual on iCloud**: see Post-Completion

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep plan in sync with actual work done

## Solution Overview

- New protocol `FileContentAvailability: Sendable` in `EMinorCore`:
  - `isContentLocal(at url: URL) -> Bool`: reads no content and never waits; `true` for a missing file (the read that follows reports it)
  - `requestDownload(at url: URL) -> Bool`: asks the provider to download, returns whether the request was accepted; returns promptly
  - default `LocalFileContent`: always local, request refused (Linux, tests that do not care)
- `FolderStore.init` takes `contentAvailability` (default `LocalFileContent()`)
- Every store read of note content checks availability first:
  - `readSummary` (scan, refresh): not local → `NoteSummary(notDownloadedPath:attributes:id:)`, same `id` rules as an unreadable note
  - `apply(.notes(_, metadataOnly:))`: refreshes a metadata-only path whose indexed summary is not downloaded, since a completed download may arrive as a metadata change
  - `searchedBody`: checks the file live, not the summary
  - `keepConflictVersions(of:into:)`: a note that is not local goes into `pending` before any read or resolution
  - `load` / `changedVersion`: a required `waitingForDownload: Bool` parameter, so the compiler lists every call site; with `false` a not-local file throws the new `StoreError.notDownloaded(path)`. The CLI and `assignID` pass `true`, the app `false`
- Download requests follow the conflict-sweep pattern: `@concurrent nonisolated requestDownloads(among: [NotePath]) async -> [NotePath]` returns the refused paths. The session keeps a requested set per store (reset when the folder switches) and asks for not-downloaded notes not in it after each scan (`startConflictSweep`) and each watched batch; opening a note asks for it regardless of the set
- `nonisolated func fetchContent(of: NotePath) async`: a coordinated read on a `ThreadExecutor` created for that call (D65, D69), bytes discarded. When iCloud refuses the request for a note being opened, the session starts a task that awaits it and then enqueues the re-check, so the note opens when the read completes without holding the store actor
- `EMinorCoreApple.DatalessContentAvailability`: `lstat` + `st_flags & SF_DATALESS`; `FileManager.startDownloadingUbiquitousItem(at:)`, a thrown error → `false`
- App: `EditorSession.Content.downloading(NotePath)`. `checkStep`'s placeholder branch handles it, so one re-check path serves watched batches (also metadata-only ones), panel show and a 2-second tick scheduled through `AutosaveScheduler`

## Technical Details

- `NoteSummary.isDownloaded: Bool` (public); `isReadable` is `false` for a not-downloaded note too, so existing title-only paths keep working; doctor and JSON tell the two apart through `isDownloaded`
- `SF_DATALESS` is `0x40000000` in `<sys/stat.h>`; import it from Darwin, and use a named constant with a comment only if Swift does not import the macro
- `StoreError.notDownloaded` maps to `io_error` in `StoreError`'s code switch and any other exhaustive switch the compiler reports; the CLI never produces it because it always waits
- `DoctorReport.notDownloadedNotes: [NotePath]` comes first; such a note is excluded from every other category (missing IDs, duplicates), so `--fix` never writes it
- Note object: `"downloaded": summary.isDownloaded`, always present. `NoteJSON.describing` refreshes a path whose summary is not downloaded after the command has loaded it, so `note cat --json` reports the real title, tags and `id`
- App call sites of `load` / `changedVersion`, all `waitingForDownload: false`:
  - `loadTarget` (`:1293`), the only open path: `.notDownloaded` → `.downloading(path)` and a download request
  - tag edit (`:800`): `.notDownloaded` → new `TagEditError.notDownloaded`
  - `checkStep` (`:1169`): `.notDownloaded` for the open note → editor kept as is, compared again on the next check
  - `restoreReadablePlaceholder` (`:1202`) and `restoreReappearedNote` (`:1222`): treat it like any failed read, state unchanged until the next check (comment why)
  - `followMovedNote` (`:1236`): returns `false` like any failed load, so a dirty note keeps its text
- Re-check tick: scheduled and cancelled inside `display()`, so every route that shows `.downloading` gets it (open, `lastTarget` at launch or folder switch, `note.open`, links) and leaving it cancels it. The tick enqueues `checkStep`, which opens the note when `store.isContentLocal(of:)` is true and the content is still `.downloading(path)` on the same store, otherwise reschedules. `waitUntilIdle` also waits for a tick whose deadline has passed, as it does for autosaves
- `panelTitle`: `.downloading(path)` shows the filename stem, like the other placeholders
- `note.open` on a not-downloaded note succeeds (`{"id": null or the last id, "path"}`) and shows the placeholder
- Known limit: saving an open note whose content was removed while it was open still waits for the download inside the coordinated write; iCloud does not evict files in use, so this is accepted

## What Goes Where

- **Implementation Steps** (`[ ]`): code, tests, docs in this repository
- **Post-Completion**: verification on a real iCloud Drive folder

## Implementation Steps

### Task 1: Content availability check in the store's scan, refresh and watch

**Files:**
- Create: `Sources/EMinorCore/FileContentAvailability.swift`
- Create: `Sources/EMinorCore/LocalFileContent.swift`
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Sources/EMinorCore/FolderStore+Watch.swift`
- Modify: `Sources/EMinorCore/NoteSummary.swift`
- Create: `Sources/EMinorTestSupport/FakeContentAvailability.swift` (`Sendable` through `Mutex`: non-local URLs, recorded requests, refusal switch)
- Modify: `Tests/EMinorCoreTests/TestSupport.swift`, `Tests/EMinorAppCoreTests/TestSupport.swift` (`makeStore` takes `contentAvailability`)
- Create: `Tests/EMinorCoreTests/FolderStoreNotDownloadedTests.swift`

- [x] add the `FileContentAvailability` protocol (with `///` contract docs) and `LocalFileContent`
- [x] add `contentAvailability` to `FolderStore.init`; check it in `readSummary` before `operations.read`
- [x] add `NoteSummary.isDownloaded` and `init(notDownloadedPath:attributes:id:)`
- [x] `apply`: refresh metadata-only paths whose indexed summary is not downloaded
- [x] add `FakeContentAvailability`
- [x] test: scan lists a not-downloaded note by filename with attribute dates and never reads it (`RecordingFileAccess`)
- [x] test: a note indexed with an `id`, then not downloaded, keeps the `id` on scan and on refresh; a readable copy stays a duplicate
- [x] test: a note not downloaded when first listed has no `id`, and a readable copy takes the `id` (documented trade-off)
- [x] test: once the fake reports it local, `refresh` fills in title, tags and dates; so does a metadata-only change for it
- [x] run tests - must pass before task 2

### Task 2: Loading a note that is not downloaded

**Files:**
- Modify: `Sources/EMinorCore/StoreError.swift`
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: every caller of `load` / `changedVersion` (CLI commands and `assignID` pass `true`; app call sites pass `true` until Task 7)
- Modify: `Tests/EMinorCoreTests/FolderStoreNotDownloadedTests.swift` and existing tests that call `load`

- [x] add `StoreError.notDownloaded(NotePath)`, code `io_error`
- [x] add the required `waitingForDownload: Bool` parameter to `load(_:maximumSize:)` and `changedVersion(of:maximumSize:)`; with `false`, throw `.notDownloaded` before reading
- [x] test: `load(waitingForDownload: false)` and `changedVersion(waitingForDownload: false)` throw `.notDownloaded` and read nothing
- [x] test: `load(waitingForDownload: true)` reads the file (the CLI's wait); `assignID` on a not-downloaded note reads it and assigns the id
- [x] test: the error maps to `io_error`
- [x] run tests - must pass before task 3

### Task 3: Search, doctor and conflict versions skip notes that are not downloaded

**Files:**
- Modify: `Sources/EMinorCore/FolderStore+Search.swift`
- Modify: `Sources/EMinorCore/DoctorReport.swift`
- Modify: `Sources/EMinorCore/FolderStore+ConflictVersions.swift`
- Modify: `Tests/EMinorCoreTests/FolderStoreSearchTests.swift`, `Tests/EMinorCoreTests/FolderStoreDoctorTests.swift`, `Tests/EMinorCoreTests/FolderStoreConflictVersionsTests.swift`

- [x] `searchedBody` checks `contentAvailability` for the path and returns `.unreadable` without reading when not local
- [x] `DoctorReport.notDownloadedNotes`, first category; excluded from missing IDs, duplicates and the others; counts against `isClean`
- [x] `keepConflictVersions(of:into:)`: a note that is not local goes into `pending` before `resolveConflictVersions`
- [x] test: search matches a not-downloaded note by filename title only and never reads it; a note evicted after the scan is not read either; a note downloaded after the scan is searched
- [x] test: doctor lists it only under `notDownloadedNotes`
- [x] test: a conflict version of a not-downloaded note stays pending, is not resolved, and is copied once the note is local (`FakeConflictVersions` + `FakeContentAvailability`)
- [x] run tests - must pass before task 4

### Task 4: Download requests and content fetch

**Files:**
- Create: `Sources/EMinorCore/FolderStore+Download.swift`
- Move: `GatedFileAccess` from `Tests/EMinorAppCoreTests/TestSupport.swift` to `Sources/EMinorTestSupport/GatedFileAccess.swift` (update `Tests/AGENTS.md`)
- Modify: `Tests/EMinorCoreTests/FolderStoreNotDownloadedTests.swift`

- [x] `@concurrent nonisolated requestDownloads(among:) async -> [NotePath]`: requests each path, returns the refused ones, checks for cancellation between paths
- [x] `isContentLocal(of: NotePath) -> Bool`
- [x] `nonisolated fetchContent(of:) async`: coordinated read on a `ThreadExecutor` created for the call, bytes discarded; a failure is ignored with a comment (the editor's re-check reports the outcome)
- [x] test: `requestDownloads` records a request per path and returns the refused ones
- [x] test: the store answers `load` of another note while `fetchContent` is held by `GatedFileAccess`; `fetchContent` returns once released
- [x] run tests, including `make test-strict` - must pass before task 5

### Task 5: Dataless check and iCloud download request on Apple platforms

**Files:**
- Create: `Sources/EMinorCoreApple/DatalessContentAvailability.swift`
- Create: `Tests/EMinorCoreAppleTests/DatalessContentAvailabilityTests.swift`

- [x] `isContentLocal`: `lstat`, `false` only when `st_flags` has `SF_DATALESS`; `true` when `lstat` fails
- [x] `requestDownload`: `FileManager.startDownloadingUbiquitousItem(at:)`, `false` when it throws
- [x] test: an ordinary file and a missing file are local
- [x] test: a download request for a file outside iCloud is refused
- [x] run tests - must pass before task 6

### Task 6: CLI output for notes that are not downloaded

**Files:**
- Modify: `Sources/EMinorCLIKit/CLIContext.swift` (`contentAvailability` with default `LocalFileContent()` in `init`; `live()` uses `DatalessContentAvailability` on Darwin)
- Modify: `Sources/EMinorCLIKit/NotesRoot.swift` (`makeStore(context:)` passes it)
- Modify: `Sources/EMinorCLIKit/NoteJSON.swift`
- Modify: `Sources/EMinorCLIKit/Commands/DoctorCommand.swift`
- Modify: `Tests/EMinorCLIKitTests/StoreFixtures.swift` or `CLITestHarness.swift` where a test needs the fake, and the note list, cat, search and doctor tests
- Modify: `Skills/eminor/reference.md`, `Skills/eminor/SKILL.md`

- [x] pass the availability into the CLI's store
- [x] note object gets `"downloaded"`; `describing` refreshes a path whose summary is not downloaded before describing it
- [x] doctor: `Notes not downloaded (not checked):` section and `notDownloadedNotes` key; `--fix` never touches such a note
- [x] skill reference: `downloaded` field, `notDownloadedNotes` key; SKILL.md: a note with `"downloaded": false` is addressed by path and reading it waits for its download
- [x] test: `note list --json` shows `"downloaded": false`, filename title, `id: null`; text output unchanged
- [x] test: `note cat <path>` of a not-downloaded note prints it, and `--json` reports the real title, tags, `id` and `"downloaded": true`; an ID-suffix ref to it is `not_found`
- [x] test: `doctor` text and JSON, and `doctor --fix` leaves the file untouched
- [x] run tests (including the skill drift guard) - must pass before task 7

### Task 7: Editor session opens notes that are downloading

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Modify: `Sources/EMinorAppCore/EditorSession+ConflictVersions.swift` (download requests after scans)
- Modify: `Sources/EMinorAppCore/TagEditError.swift`
- Modify: `Sources/EMinorAppCore/AppControlHandler.swift` (if `note.open` needs it)
- Modify: `App/EditorViewController.swift`, `App/TagEditError+Text.swift` (the new cases, so the app keeps building)
- Create: `Tests/EMinorAppCoreTests/EditorSessionDownloadTests.swift`

- [x] `Content.downloading(NotePath)`; `panelTitle` handles it
- [x] all app call sites pass `waitingForDownload: false` and handle `.notDownloaded` as listed in Technical Details
- [x] requested set per store; requests after each scan and watched batch; open requests regardless and starts the awaited `fetchContent` task when refused
- [x] tick scheduled and cancelled in `display()`; `checkStep` handles `.downloading`; metadata-only batches run the check while `.downloading` is shown; `waitUntilIdle` waits for a due tick
- [x] `TagEditError.notDownloaded`
- [x] App: "Downloading…" placeholder (`String(localized:)`, read by VoiceOver) and the tag edit message "The note is still downloading. Try again once it has arrived."
- [x] test: open → `.downloading`, request recorded; fake turns local + clock advances 2 s → `.note`
- [x] test: a watched change, a metadata-only change and a panel show trigger the check without the clock
- [x] test: a refused request starts the fetch; the note opens when the gated read is released, without the clock
- [x] test: a scan requests each not-downloaded note once; a second scan and a re-eviction ask nothing new; a folder switch resets the set
- [x] test: switching away or switching the folder cancels the tick; leaving writes nothing; `note.open` and the last note at launch show the placeholder
- [x] test: tag edit of a not-downloaded note fails with `.notDownloaded` and writes nothing
- [x] test: the open note becoming not local keeps the editor text and is compared again once local; a dirty note that is moved and evicted keeps its text
- [x] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build` succeed
- [x] run tests, including `make test-strict` - must pass before task 8

### Task 8: Wire the availability into the app

**Files:**
- Modify: `App/AppController.swift` (pass `DatalessContentAvailability()` to the store)
- Modify: `docs/app-checklist.md`

- [x] wire the availability into the app's store
- [x] checklist rows: open a cloud-only note → placeholder → opens by itself; switcher shows filename then fills in; "Remove Download" while the app runs is not undone; Esc/switching away from the placeholder; tag edit of a cloud-only note; `eminor note open` on a cloud-only note
- [x] app builds
- [x] run tests - must pass before task 9

### Task 9: Verify acceptance criteria

- [x] every bullet of sync-and-conflicts.md (Watching, Files not yet downloaded), cli.md (refs, data commands, search, doctor, note object) and app.md (placeholder, tag field) is implemented
- [x] `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`
- [x] app builds; checklist rows added

### Task 10: [Final] Update documentation

- [x] `docs/spec/app.md` status line and `docs/README.md` status column: implemented, iCloud verification pending
- [x] `docs/architecture.md`: `FileContentAvailability` next to `ConflictVersionSource`, and the per-call fetch thread
- [x] `Tests/AGENTS.md` lists `FakeContentAvailability` and `GatedFileAccess` in `EMinorTestSupport`
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at completion)

## Post-Completion

*Manual verification on a real iCloud Drive folder with "Optimize Mac Storage", or after Finder's "Remove Download" on a few notes*

- `stat -f %Sf <note>` shows `dataless` for an evicted note, and the app lists it by filename
- the app's download request is honoured without iCloud entitlements; the switcher fills in the title when it arrives
- whether the folder watcher reports the completed download, and as a content or a metadata change (the 2 s re-check covers the editor if neither; note the result in D69)
- opening an evicted note shows "Downloading…" and then the note
- `eminor note list` and `eminor search` on a folder with evicted notes return at once; `eminor note cat <path>` of one waits and prints it
- run the `docs/app-checklist.md` rows added in Task 8
