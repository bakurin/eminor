# Folder watching

## Overview

- The app watches the notes root with FSEvents and keeps the index current. Notes written by the CLI, other apps or iCloud show up without reopening the switcher, and a change to the open note's file reloads it or keeps the disk version as a conflict note
- First plan of the sync slice ([spec/sync-and-conflicts.md](../spec/sync-and-conflicts.md)). Out of scope, each in a later plan: `NSFilePresenter` for the open note, iCloud download requests and the "Downloading…" placeholder, `NSFileVersion` conflict versions, and the Restore / Discard banner for a note deleted elsewhere (which keeps "Save as new note" until then)
- Replaces the D44 stopgap: opening the switcher no longer rescans the folder while the folder is watched. Folders that cannot be watched (watcher failed, network volume) keep D44
- Settles the spec's open questions: no automatic 3-way merge in v1 (added to vision "Later"); the deleted-elsewhere banner stays until the user picks an option

## Context (from discovery)

- `FolderStore.scan()` reads the whole root; `FolderStore.refresh(_:)` re-reads one path, follows renames by file identity and re-elects `id` owners. Watchers must apply added paths before removed ones (D25 in `docs/decisions.md`, architecture data flow)
- `FolderStore` keeps its root as `root.resolvingSymlinksInPath()`, which turns `/private/var/…` into `/var/…` and keeps the configured case; `withTemporaryRoot` hands out the same form
- `NotePath` equality and hashing compare UTF-8 bytes: NFC/NFD and case variants are different paths
- `FolderScanner` defines what is a note: regular `.md` files with valid names, nothing under dot-prefixed folders, no dot-prefixed files (temporary files, `.trash`, `.git`)
- `ConfigWatcher` (`EMinorCoreApple`) is the pattern for an Apple-only watcher: `Sendable` final class, `Mutex` state, a `DispatchQueue` at the edge, an `AsyncStream`, smoke tests on real files that may wait up to 5 s (`Tests/AGENTS.md`)
- `EditorSession` (`EMinorAppCore`): `rescanIndex()` joins a scan that is already running (the `rescan` property) and bumps `indexRevision`; the private `checkStep()` (run from `panelDidShow()` on the operation chain) compares the open note with disk, reloads a clean note, leaves a dirty one for the next save's conflict handling, follows a moved note by `id` (the private `followMovedNote()` always runs `store.scan()` directly, not through `rescanIndex()`) and marks a deleted one. `open(ref:)` also calls `store.scan()` directly when a ref matches nothing. Neither of those two scans joins the `rescan` task
- `EditorSession.shownNoteDetails()` (Note Info, D54) runs on the chain and calls `store.refresh(_:)` for the open note's path; it never changes `indexRevision`, because `NoteInfoModel` observes it
- `SwitcherModel.toggle()` (reached through `PanelOverlays.toggleSwitcher()`, which dismisses an open note info first) shows the last list, refreshes from the index only when it has no ranking yet, then calls `session.rescanIndex()` (D44) and refreshes again. `openSelected()` also calls `rescanIndex()` and `refresh()` when the chosen file is gone. A closed switcher ignores `indexRevision` changes (`sessionDidChange()` returns while it is not presented), so after a watched stretch its list can be stale
- `MenuModel` (through `AppController.startMenuRefresh()`), `SwitcherModel` and `NoteInfoModel` (both through `PanelContentViewController`'s `Observations`) refresh when `indexRevision` changes; the note info refreshes on `indexRevision`, `shownNoteRevision`, `content` and `banner`
- `AppController.setNotesDirectory(_:)` creates the `FolderStore`, calls `session.setNotesFolder(_:folderKey:)` (which scans), and on `.switched` passes the store to `menuModel.setNotesStore` and `switcherModel.setNotesStore`

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task)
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
- run tests after each change: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- maintain backward compatibility

## Testing Strategy

- **unit tests**: Swift Testing, parameterized tables for the event-to-change mapping, hand-written fakes (an `AsyncStream` continuation stands in for the watcher in `EMinorAppCore` tests; `GatedFileAccess` holds a scan in flight)
- **watcher smoke tests**: `FolderWatcher` against a temporary root with real FSEvents, waiting up to 5 s like the `ConfigWatcher` smoke tests; recorded as an exception in `Tests/AGENTS.md`
- **app**: no UI e2e tests; `docs/app-checklist.md` gets rows for the new behaviour

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- **`FolderChange` (`EMinorCore`, Linux-safe)**: what the index must re-read, either `.notes(Set<NotePath>)` or `.everything`. Built from platform-neutral `FolderEvent` values (root-relative `path`, `kind: .file / .directory / .rescanRequired`). A file event becomes a note path when `NotePath` accepts it and no component is dot-prefixed; anything else is ignored. A directory event outside dot-prefixed folders, or a rescan-required event, becomes `.everything`. More than 100 note paths in one change become `.everything` (a `git checkout` burst is cheaper as one scan than as many refreshes). Changes merge (`.everything` absorbs paths)
- **`FolderStore.apply(_:)` (`EMinorCore`)**: `.everything` runs `scan()`. `.notes` refreshes the paths that exist on disk first, then the ones that are gone, so a rename reported in one batch keeps its `id`. A failed refresh falls back to one full scan. When that scan fails too, it throws; refreshes already applied in the batch stay applied, the rest of the index is unchanged
- **`FolderWatcher` (`EMinorCoreApple`)**: single use, one per notes folder. An FSEvents stream on the root's real path (`realpath(3)`, so `/private/var/…` and the on-disk case match what FSEvents reports), with file-level events and `WatchRoot`, without `NoDefer`, latency 0.3 s, on `FSEventStreamSetDispatchQueue` with its own queue. The callback strips the real-path prefix and maps flags to `FolderEvent`; events whose only flags are xattr, Finder info or owner changes are dropped (iCloud sets these constantly); a path flagged both file and directory, and `MustScanSubDirs`, `UserDropped`, `KernelDropped` and `RootChanged`, map to `.rescanRequired`
  - Delivery: the watcher keeps one pending `FolderChange` in its `Mutex` state and merges new changes into it. `changes()` returns an `AsyncStream<FolderChange>?`: internally a `Void` signal with `bufferingNewest(1)`, and each signal hands the consumer the pending change, taken under the lock. Nothing is dropped and nothing piles up behind a slow consumer
  - `changes()` returns `nil` when the root is on a non-local volume (`volumeIsLocalKey` false: FSEvents does not see other machines' writes on SMB/NFS) or when the FSEvents stream cannot be created or started. Ending the stream stops, invalidates and releases the FSEvents stream
- **`EditorSession` (`EMinorAppCore`)**: `setNotesFolder(_:folderKey:changes: = nil)` takes the new folder's change stream. The watcher is started before the session's initial scan, so a change made during the scan is applied after it. On a successful switch the session consumes the stream and cancels the previous consumer; on `.refused` / `.unusable` it ends the new stream. The consumer captures its `FolderStore` and ignores changes once `self.store` is another store
  - Each change goes through `store.apply(_:)`. A watched `.everything` never joins a scan that is already running: it waits for it and then scans again, so a change made during that scan is not missed. Callers of `rescanIndex()` (the D44 fallback in `SwitcherModel`) may still join a running scan; `open(ref:)` and `followMovedNote()` keep scanning directly
  - After a successful apply: bump `indexRevision` and run `checkStep()` on the operation chain for every batch. One read of the open note per batch is cheap and avoids matching event paths against the open note's spelling (byte-wise `NotePath`)
  - A failed apply (the root is gone or unreadable) keeps the index, logs once and skips `checkStep()`, so the open note is not marked deleted because its folder vanished. FSEvents reports `RootChanged` when the root reappears; that `.everything` scans and recovers
  - `isWatching` is true while a consumer runs for the current store; it turns false when the stream ends on its own, so the switcher falls back to rescanning
- **`followMovedNote()`** looks the note's `id` up in the index first and runs a full scan only when the index has no other path for it. A watched rename usually reaches the index before the open note is checked
- **`SwitcherModel.toggle()`** rescans only when `session.isWatching` is false. When it is true, `toggle()` still refreshes the list from the index (a cheap `store.summaries()` read) if `session.indexRevision` differs from the revision the list was built from, because a closed switcher does not follow `indexRevision`. `PanelOverlays` needs no change: it only forwards to `switcher.toggle()`. `openSelected()`'s rescan on a missing file stays as it is
- **Overlays**: the consumer's `indexRevision` bump also refreshes an open Note Info (it re-reads the open note through `shownNoteDetails()`, which does not bump `indexRevision`, so there is no loop) and an open switcher through their existing observers
- **`AppController`** creates a `FolderWatcher` per folder and passes `changes()` to the session; all ordering lives in the session
- Own saves also produce events; `checkStep()` finds disk equal to what was saved and does nothing, and the refresh re-reads one file. Accepted rather than filtering own writes, which would need a time window

## Technical Details

- `FolderEvent` lives in `EMinorCore` so the mapping is tested on every platform; only the prefix stripping and flag decoding live in the watcher
- The real root path is computed once when the watcher starts. A root renamed while watched is a `RootChanged` event; the session's scan then fails against the configured path and the index is kept (see above), as today when the root disappears
- FSEvents context ownership: the context's `retain` / `release` callbacks retain the watcher's callback box for the lifetime of the FSEvents stream, so the callback never sees a freed object; the box holds the watcher state weakly, so the stream does not keep the watcher alive. Invalidation and release run on the watcher's queue
- Logging: `os.Logger` category `store` in the app; watcher start failure and apply failure logged once per folder, paths with `privacy: .private`

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests, spec and decision updates in this repository
- **Post-Completion** (no checkboxes): manual checklist runs against iCloud Drive, Finder and another editor

## Implementation Steps

### Task 1: Map file system events to index changes

**Files:**
- Create: `Sources/EMinorCore/FolderEvent.swift`
- Create: `Sources/EMinorCore/FolderChange.swift`
- Create: `Tests/EMinorCoreTests/FolderChangeTests.swift`

- [x] add `FolderEvent` (root-relative path string, kind `.file`, `.directory`, `.rescanRequired`)
- [x] add `FolderChange` with `.notes(Set<NotePath>)` / `.everything`, `init(events:)` and `merging(_:)`; more than 100 paths become `.everything`
- [x] ignore non-note names, dot-prefixed components and directory events under dot-prefixed folders
- [x] parameterized tests: note file, nested note, NFD filename kept as spelled, non-`.md` file, `.eminor-<random>.tmp`, `.trash/x.md`, directory created/renamed, dot folder, rescan-required, empty batch, 101 paths
- [x] tests for `merging`: paths union, `.everything` absorbs, union crossing the threshold
- [x] run tests - must pass before task 2

### Task 2: Apply a change to the folder store

**Files:**
- Create: `Sources/EMinorCore/FolderStore+Watch.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreWatchTests.swift`

- [x] add `FolderStore.apply(_:)`: `.everything` scans; `.notes` refreshes existing paths before gone ones; a failed refresh falls back to one full scan
- [x] document the contract with `///` (public `EMinorCore` API), including what stays applied when it throws
- [x] tests: new note indexed, changed note re-read, deleted note dropped, rename reported as both paths in either order keeps the `id`, copy reported with the original does not take the `id`, `.everything` picks up a renamed folder
- [x] tests for failure: refresh error falls back to scan; root removed makes it throw and leaves the index unchanged
- [x] run tests - must pass before task 3

### Task 3: FSEvents watcher for the notes root

**Files:**
- Create: `Sources/EMinorCoreApple/FolderWatcher.swift`
- Create: `Tests/EMinorCoreAppleTests/FolderWatcherTests.swift`
- Modify: `Tests/AGENTS.md`

- [x] add single-use `FolderWatcher(root:)` with `changes() -> AsyncStream<FolderChange>?`: real-path prefix, flag mapping, noise flags dropped, pending change merged under the `Mutex`, `Void` signal stream, stop and release on termination
- [x] return `nil` for a non-local volume or a stream that cannot be created or started
- [x] keep a test-only count of live FSEvents streams, like `ConfigWatcher`'s descriptor count
- [x] smoke tests (up to 5 s each): create, modify, delete and rename a note; create and rename a folder yields `.everything`; a temporary file and `.trash` are not reported; a root given as `/var/…` (unresolved `/private`) reports events; on a case-insensitive volume a root spelled in another case reports events
- [x] tests: changes made while the consumer is not reading arrive merged as one change; ending the stream releases the FSEvents stream; a missing root yields a stream (FSEvents accepts it) and `.everything` once the root is created
- [x] record the smoke tests as the third exception to "tests never sleep" in `Tests/AGENTS.md` (it currently lists two: the control client's reply timeout and the `ConfigWatcher` smoke tests)
- [x] run tests - must pass before task 4

### Task 4: Session consumes folder changes

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionWatchTests.swift`

- [x] extend `setNotesFolder` with `changes: AsyncStream<FolderChange>? = nil`; consume it after a successful switch, end it on `.refused` / `.unusable`, cancel the previous consumer on every switch; the consumer ignores changes once its store is no longer current
- [x] apply each change through `store.apply(_:)`; a watched `.everything` waits for a running scan and scans again; bump `indexRevision`
- [x] run `checkStep()` on the chain after every successful apply; skip it and log once when apply fails
- [x] add `isWatching`, reset when the stream ends on its own
- [x] `followMovedNote()` looks the `id` up in the index before falling back to a full scan
- [x] tests (in `Tests/EMinorAppCoreTests`, using `GatedFileAccess`, `waitUntilIdle` and the session fixtures in `TestSupport.swift`) with a fake stream: a note written behind the store's back appears and bumps `indexRevision`; a clean open note reloads; a dirty open note keeps its text and the next save writes a conflict note; a deleted open note is marked deleted elsewhere; a renamed open note is followed without a full scan; an NFD-spelled change for the open note still reloads it; a change to another note does not reload the editor
- [x] tests for races and lifecycle: a change made during the initial scan is applied after it; `.everything` arriving while a `GatedFileAccess`-held rescan runs is indexed; a refused switch ends the new stream and keeps the old consumer; after a switch a late change for the old store does not bump `indexRevision` or check the new note; `isWatching` is false with a `nil` stream and after the stream finishes
- [x] tests for a vanished root: removing the root keeps the index and the open note (not deleted elsewhere); restoring it and sending `.everything` recovers
- [x] run tests - must pass before task 5

### Task 5: Switcher stops rescanning while watched

**Files:**
- Modify: `Sources/EMinorAppCore/SwitcherModel.swift` (reached through `PanelOverlays.toggleSwitcher()`, which stays unchanged; `PanelOverlaysTests` keep passing)
- Modify: `Tests/EMinorAppCoreTests/SwitcherModelTests.swift`

- [x] `toggle()` calls `session.rescanIndex()` only when `session.isWatching` is false; when watched it calls `refresh()` instead if `session.indexRevision` is not the applied revision (the first opening with no ranking already refreshes)
- [x] tests: opening a watched switcher after a change applied while it was closed lists the new note; opening a watched folder's switcher reads no files (`GatedFileAccess.readCount`); an unwatched folder still rescans; a folder whose stream ended rescans again; a change applied while the switcher is open updates the list
- [x] run tests - must pass before task 6

### Task 6: Start the watcher in the app

**Files:**
- Modify: `App/AppController.swift`
- Modify: `docs/app-checklist.md`

- [x] create a `FolderWatcher` for each notes directory in `setNotesDirectory(_:)` (`App/AppController.swift`, next to the `FolderStore` creation; none when `directory` is `nil`) and pass `changes()` to `session.setNotesFolder`; log when it cannot start
- [x] add checklist rows: a note made with `eminor note new` appears in the open switcher; editing the open note in another editor reloads it; editing it in another editor with unsaved edits in the panel creates a conflict note; renaming its folder in Finder keeps it open; renaming the open note in Finder follows it; renaming the notes folder in Finder and back recovers
- [x] update the row "a note made with `eminor note new` appears once the switcher opens" (Switcher section) so it also covers an open switcher and a watched folder; add a row that Note Info for the open note updates when another editor changes the file
- [x] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build` succeed
- [x] run tests - must pass before task 7

### Task 7: Verify acceptance criteria

- [x] verify all requirements from Overview are implemented
- [x] verify edge cases: folder switch while events arrive, root deleted or renamed, burst of changes from `git checkout`, notes folder on a network volume falls back to D44 (network volume: code path `isOnLocalVolume` in FolderWatcher exists, not automatable)
- [x] run full test suite: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- [x] app builds with `xcodebuild`

### Task 8: [Final] Update documentation

- [x] `docs/spec/sync-and-conflicts.md`: remove "Open questions" (the two questions at the end of the file); rewrite the "Until watching exists" paragraph (below the open-note cases table) so only the deleted-elsewhere stopgap remains; mention the network-volume fallback under "Watching"
- [x] `docs/vision.md`: add automatic 3-way merge of non-overlapping edits to "Later"
- [x] `docs/spec/app.md`: the Switcher section's bullet "Opening the switcher … rescans the folder in the background (D44)" says it no longer rescans while the folder is watched (D57)
- [x] `docs/decisions.md`: add D57 (FSEvents on the root's real path, file-level events without `NoDefer`, folder and dropped events and bursts trigger a full scan, own writes not filtered, every batch checks the open note, network volumes not watched; why FSEvents here when D45 rejected it for the config file); mark D44 superseded by D57 except as the fallback for an unwatched folder
- [x] `docs/architecture.md`: `FolderWatcher` in the module table (the `EMinorCoreApple` row names "folder watching (FSEvents)" generically) and in the switcher data flow (`SwitcherModel.toggle → EditorSession.rescanIndex → …`); drop "until FSEvents exist (D44)" from the paragraph under it
- [x] `docs/README.md`: sync spec status
- [x] move this plan to docs/plans/completed/ (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- run the new `docs/app-checklist.md` rows with the notes folder in iCloud Drive, including an edit made on another device
- a `git checkout` touching many notes in a large folder: the panel stays responsive and the index ends up correct
