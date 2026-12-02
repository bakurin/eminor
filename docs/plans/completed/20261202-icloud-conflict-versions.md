# iCloud conflict versions

## Overview

- When the same note is edited on two devices, iCloud keeps one version as current and holds the others as unresolved conflict versions (`NSFileVersion`). Today the app never looks at them, so the other device's text stays hidden in iCloud's version store. This plan saves each unresolved version as a sibling conflict note and marks it resolved, as [spec/sync-and-conflicts.md](../spec/sync-and-conflicts.md#icloud-conflict-versions) requires
- The menu bar shows a warning item while conflict notes exist; choosing it opens the switcher listing only conflict notes. The open note gets the existing "Conflict saved as …" banner
- Settles the sync spec's remaining design points first: the open note is not registered as an `NSFilePresenter` (dropped from the spec), and conflict versions are detected from watcher events and full scans
- Out of scope: files not yet downloaded (`startDownloadingUbiquitousItem`, the "Downloading…" placeholder, D30's CLI gap); a later plan

## Context (from discovery)

- `FolderStore+Conflict.swift`: `saveKeepingConflict(_:)` writes the disk version as `<stem> (conflict YYYY-MM-DD HH-MM).md` through the private `writeConflictNote(for:diskBytes:diskDocument:originalID:)` and `conflictCopyData(...)` (new `id`, `conflict-of`, `created` from the disk version or the effective `created`; invalid UTF-8 or invalid frontmatter copied byte for byte, so such a copy has no `conflict-of`), claims the name with `operations.claim`, then `try? refresh`es it into the index
- `FileAccessCoordinating` (`EMinorCore`) is the pattern for platform hooks: a Linux-safe protocol with a pass-through default and synchronous, non-escaping, typed-throws closures, the Apple implementation (`CoordinatedFileAccess`, a new `NSFileCoordinator` per call) in `EMinorCoreApple`, injected through `FolderStore.init`
- `FolderWatcher+Events.swift` drops events whose only flags are xattr, Finder info or owner changes (`noiseFlags`), and `FolderWatcher.receive(_:)` (`FolderWatcher.swift:214-218`) drops a change whose `.notes` set is empty. iCloud may report a newly arrived conflict version only through such metadata changes. D57 records the dropping
- `FolderChange` (`.notes(Set<NotePath>)` / `.everything`) is built from `FolderEvent` (`.file`, `.directory`, `.rescanRequired`) and applied by `FolderStore.apply(_:)`, which falls back to a full scan internally when a refresh fails. `EditorSession.applyWatched` applies each change, bumps `indexRevision` and awaits an enqueued `checkStep()` (a coordinated read of the open note) on every batch (D57)
- `EditorSession` starts scans in `setNotesFolderStep`, `rescanIndex`, `applyWatched(.everything)`, `resolvedPath` and `followMovedNote`; `setNotesFolderStep`, `resolvedPath` (through `openRefStep`) and `followMovedNote` run on the operation chain. Failures reach the app through callbacks (`onWatchFailure`, once per run of failures), logged in `AppController`; `EMinorAppCore` does not log
- Banners: `.saveFailed`, `.conflictSaved(NotePath)`, `.deletedElsewhere` (carries "Save as New Note", tied to `isDeletedElsewhere`), `.leaveRefused`. `display()` clears the banner, so a reload in `checkStep()` wipes a banner set before it
- `NoteSummary.isConflictNote` already drives the switcher's "Conflict" badge, Note Info's "Conflict note" status and `eminor doctor`'s conflict section
- `MenuModel.refresh()` recomputes only `recentNotes` and runs when `indexRevision` changes (`AppController.swift:269-275`); `warnings` are rebuilt by `rebuildWarnings()` from setters. `MenuBarContent` draws warnings as plain `Text` items, not buttons. `App/` has no string catalog, so no plural inflection
- `PanelOverlays` owns overlay exclusivity (`toggleSwitcher()` dismisses the note info first); `SwitcherModel.toggle()` closes an open switcher and rescans when the session is not watching (D44); `SwitcherHint.hints(…createTitle:)` omits "Create" when `createTitle` is `nil`; the empty-list texts live in `App/SwitcherView.swift`
- Test helpers using only public API live in `Sources/EMinorTestSupport`; `Tests/EMinorAppCoreTests/TestSupport.swift` has `makeStore(root:fileAccess:)` and `GatedFileAccess.readCount` (coordinated reads)
- No ubiquity API is used anywhere yet; `Tests/EMinorCoreAppleTests/RecordingFilePresenter.swift` is a test fake only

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
- run tests after each change: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`; the app build when `App/` changes
- maintain backward compatibility

## Testing Strategy

- **unit tests**: Swift Testing, parameterized tables for event mapping and change merging; a hand-written `FakeConflictVersions` in `EMinorTestSupport` (state behind a `Mutex`) shared by `FolderStore` and `EditorSession` tests; it can script versions, unreadable versions, and a resolve that silently does nothing (the version stays listed); `GatedFileAccess.readCount` proves a metadata-only batch reads nothing
- **watcher mapping**: metadata-only flags are covered by the raw-flag mapping table in `FolderWatcherTests`; a real-FSEvents smoke test is not practical (FSEvents merges recent flags of a path into later events)
- **Apple adapter**: `ICloudConflictVersions` cannot create real conflict versions without iCloud; tests cover only the no-conflict and missing-file paths on local temporary files. Real conflicts, including coordination behaviour, are verified by the two-device probe (Task 1) and the manual checklist; the design avoids nested coordination rather than relying on tests to find it
- **app**: no UI e2e tests; `docs/app-checklist.md` gets rows for the menu warning, the conflicts-only switcher and the banner

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- **Detection (option A, B as fallback)**: after each watcher batch, look up the "has unresolved conflicts" resource value of every note the batch touched, including notes whose only change was metadata; after the session's own full scans, look it up for every indexed note. Lookups are metadata, not reads, and run off both the main actor and the store actor. Only notes that report conflicts go to the store. If the Task 1 probe shows FSEvents reports nothing when a conflict version arrives, replace Task 4 with the fallback (look up all notes also each time the panel is shown)
- **`ConflictVersionSource` (`EMinorCore`, Linux-safe, `Sendable` protocol)**:
  - `hasUnresolvedConflicts(at: URL) -> Bool`: `false` for a missing or non-ubiquitous file
  - `resolveConflictVersions(of: NotePath, at: URL, keeping: (ConflictVersion) -> ConflictVersionDecision) throws(StoreError) -> ConflictVersionReport`: synchronous, non-escaping, not `@Sendable`, not `async`, like `FileAccessCoordinating`'s bodies, so it runs on the store actor's executor without suspension and nothing interleaves between writing a copy and resolving it. Throws `.notFound(path)` when the file is gone (explicit existence check; the `NotePath` parameter exists only to build that error). For each unresolved version the adapter reads the contents and calls `keeping`; the decision is `.keep` (written, resolve it), `.resolveWithoutCopy` (equal to the current file or already written in this session), or `.leave` (could not be written; stays unresolved). The report lists versions without local contents yet. An `async` or `@Sendable` closure is ruled out: it would run off the actor and open reentrancy between the write and the resolve
  - the adapter holds no coordination while `keeping` runs: the closure does its own coordinated reads and writes through `operations`, and the adapter sets `isResolved` afterwards in a separate coordinated write on the original. No coordinated access is ever nested, so no `NSFileCoordinator` can deadlock against another on the same thread. iCloud replacing the current file between the comparison and the resolve is ordinary sync and loses no text
  - `NoConflictVersions` is the default (Linux, the CLI). `ICloudConflictVersions` (`EMinorCoreApple`) wraps `ubiquitousItemHasUnresolvedConflictsKey` and `NSFileVersion`
- **`FolderStore.keepConflictVersions(of: [NotePath]) -> ConflictVersionsResult`** (conflict notes written per original path, failures per path, paths with versions not yet local):
  - the closure reads the current file through `operations` and compares; a differing version becomes a conflict note with the same naming and frontmatter rules as `saveKeepingConflict`: `conflict-of` is the current file's frontmatter `id`, `created` falls back to the original's effective `created`, the original's folder and stem name the copy
  - **session memory**: every version written is remembered for the session, keyed by (path, modification date, size), whatever the resolve outcome. `isResolved` is a setter that reports nothing and the unresolved flag may lag, so a remembered version is resolved again without a new copy. A persistent or silent resolve failure therefore costs one copy per launch, not one per batch
  - a version that cannot be written is left unresolved; the remaining versions continue. A path that is not a note, or whose file is gone, is skipped
  - the store also exposes a `@concurrent nonisolated` lookup `pathsWithUnresolvedConflicts(among:)` that uses only immutable state (root URL, the source), so the session can run lookups off both actors
- **Conflict note time**: the label uses the version's modification date (when the other device saved it), falling back to `now()`
- **Two Macs running E Minor on the same folder** may both copy the same version before either resolution syncs, giving identical conflict notes. Accepted: never lose text over deduplication. Recorded in the spec and D59
- **`FolderChange`** gains the metadata-only paths: `.notes(Set<NotePath>, metadataOnly: Set<NotePath> = [])`. `apply(_:)` re-reads only the first set. A metadata-only path that is also in the first set is dropped from `metadataOnly`. The 100-path bound applies to the first set only. The watcher drops a change only when both sets are empty
- **`EditorSession`**:
  - a batch with re-read paths keeps today's behaviour (apply, bump `indexRevision`, `checkStep()`), then looks up both sets and keeps versions for flagged paths
  - a metadata-only batch only looks up and keeps; it bumps `indexRevision` and runs `checkStep()` only when a conflict note was written, so iCloud's constant xattr changes cause no index churn and no reads
  - sweeps (lookup over `store.summaries()`, then `keepConflictVersions` for flagged paths) run after the scans of `setNotesFolder`, `rescanIndex` and a watched `.everything`; not after `resolvedPath`, `followMovedNote` or `apply`'s internal fallback scan. A sweep runs as its own task, is cancelled on folder switch, and its result is dropped when the store has changed. A sweep that wrote notes bumps `indexRevision`, so the menu and an open switcher refresh
  - **banner**: when a kept version belongs to the open note, the banner is set by a step enqueued on the chain after that batch's `checkStep()`, so a reload in the same batch cannot clear it. It becomes `.conflictSaved(<last conflict note written>)` only if there is no banner or it is already `.conflictSaved`; `.deletedElsewhere`, `.saveFailed` and `.leaveRefused` keep theirs (the conflict note still exists and is listed). The open note is matched by its loaded path through the store's path canonicalisation, not by byte-equal spelling
  - **retry**: paths with versions not yet local or not written are kept in a pending set and looked up again on `panelDidShow()` and on the next batch or sweep; the spec names those triggers
  - failures go to a new `onConflictVersionFailure` callback, once per run of failures; `AppController` logs them (`store` category, paths `privacy: .private`)
- **Menu warning**: `AppWarning.conflictNotes(count:)` while the index holds conflict notes (any `isConflictNote`, not only iCloud ones), worded without a plural ("Conflict notes to review: 3"). `MenuModel.refresh()` stores the count (zero without a store) and calls `rebuildWarnings()`. `MenuBarContent` draws this warning as a button: it shows the panel and calls `PanelOverlays.showConflicts()`
- **Conflicts-only switcher**: `PanelOverlays.showConflicts()` dismisses the note info and calls `SwitcherModel.showConflicts()`, which opens the switcher (or switches an open one) with its list restricted to conflict notes, sharing `toggle()`'s rescan path for unwatched folders. The query filters within them; the empty list says "No conflict notes"; `createTitle` is `nil`, so `⌘↵` does nothing and the hint bar omits "Create" with no `SwitcherHint` change; `⌘P` closes the switcher as usual; closing, hiding the panel and `setNotesStore` clear the mode, so the next `⌘P` opens the full list
- **Known gap**: a version copied byte for byte (invalid UTF-8 or frontmatter) has no `conflict-of`, so it is not counted by the warning or listed in the conflicts-only switcher. Accepted and recorded in the spec; `eminor doctor` lists it under its own category

## Technical Details

- `ConflictVersion`: `contents: Data`, `modificationDate: Date?`, `size: Int`. The session-memory check happens in the closure before any comparison; the adapter reads contents only for versions with local contents
- Adapter, per note: check the file exists (else `.notFound`); list `NSFileVersion.unresolvedConflictVersionsOfItem(at:)` (`nil` means none); skip versions without `hasLocalContents` (reported); read each version's `url` (an unreadable one is reported the same way and stays unresolved); call `keeping`; then, in one coordinated write on the original, set `isResolved = true` on the versions decided `.keep` or `.resolveWithoutCopy`. Never call `removeOtherVersionsOfItem` (it would drop versions the app has not copied)
- Resource values are cached per `URL` instance; the adapter uses a fresh `URL` (or `removeCachedResourceValue(forKey:)`) for each lookup
- The shared conflict-note writer extracted from `writeConflictNote` is `internal` (used from `FolderStore+Conflict.swift` and `FolderStore+ConflictVersions.swift`)
- A crash between writing and resolving leaves a duplicate conflict note on the next launch, never a lost version
- `FolderEvent.Kind` gains `.metadata`; `FolderChange.init(events:)` maps it to `metadataOnly` for note paths and ignores it for directories and non-notes. Every single-binding `case .notes(let paths)` pattern is updated (`FolderWatcher.swift`, `FolderStore+Watch.swift`, `FolderChange.merging`, `FolderChangeTests.swift`)
- The Task 1 probe also settles: whether `isResolved` works and persists for a non-entitled app, whether it must be set inside a coordinated write, whether `hasLocalContents` is false for freshly synced versions, and which FSEvents flags (`XattrMod` alone, or with `InodeMetaMod`) an xattr change produces

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): tasks achievable within this codebase - code changes, tests, documentation updates
- **Post-Completion** (no checkboxes): items requiring external action - manual testing, changes in consuming projects, deployment configs, third-party verifications

## Implementation Steps

### Task 1: Probe iCloud conflict versions on real devices

**Files:**
- Create: `.build/probe/icloud-conflict-probe.swift` (gitignored, not committed)

- [x] write a Swift script that, for a folder, prints each `.md` file's `ubiquitousItemHasUnresolvedConflictsKey` and its unresolved `NSFileVersion`s (modification date, saving computer, `hasLocalContents`), and logs FSEvents for the folder with every flag decoded; with `--resolve <file>` it copies each version next to the file and sets `isResolved` inside a coordinated write
- [x] maintainer runs it during the two-device test: both devices offline, edit the same note on each, reconnect, wait for sync, run `--resolve`, check the flag again, and once more after relaunching the probe (skipped by maintainer, not run)
- [x] record in this plan: whether the APIs report the conflict without an iCloud entitlement, which FSEvents flags arrive and when, `hasLocalContents`, and whether resolving works and persists (skipped by maintainer, not run; nothing was measured, only assumptions are recorded)
    - ⚠️ assumptions, untested and verified only by the Post-Completion two-device test:
        - the ubiquity resource values and `NSFileVersion.unresolvedConflictVersionsOfItem(at:)` report conflicts for a non-entitled, locally signed app
        - iCloud reports a conflict version's arrival through FSEvents on the note, possibly only as metadata flags. Task 4 treats `ItemXattrMod`, `ItemInodeMetaMod`, `ItemFinderInfoMod` and `ItemChangeOwner`, alone or combined, without content/create/remove/rename flags, as metadata-only. A local probe run confirmed only that an xattr write produces `ItemXattrMod|ItemIsFile`
        - `hasLocalContents` may be false for freshly synced versions, so the retry path stays
        - `isResolved` set inside a coordinated write on the original works and persists, and the session memory bounds the damage if it does not
- [x] decide A or B: keep Task 4 when FSEvents reports the arrival; otherwise replace it with the fallback (➕ task: look up all notes on panel show) and update Solution Overview (A (assumed, probe skipped))
- [x] ⚠️ if the APIs report nothing, stop: amend the spec (iCloud conflicts appear as duplicate files, which are already listed as notes) and close this plan (not evaluated, probe skipped; the Post-Completion two-device test must check these before relying on the feature)
- [x] ⚠️ if conflicts are reported but resolving does not work or does not persist, stop and decide with the maintainer: either no automatic copying, or a ➕ task that skips a version whose body equals an existing sibling conflict note of the same original (frontmatter other than `id` and `conflict-of` compared too) (not evaluated, probe skipped; the Post-Completion two-device test must check these before relying on the feature)

### Task 2: Update the sync spec, app spec and decisions

**Files:**
- Modify: `docs/spec/sync-and-conflicts.md`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/architecture.md`
- Modify: `docs/README.md`

- [x] sync spec: remove the `NSFilePresenter` bullet; in Watching, metadata-only changes to notes trigger a conflict-version lookup without a re-read; in iCloud conflict versions: when versions are checked, retry triggers (panel shown, next batch or scan), the version-date label, identical versions resolved without a note, the open note's banner and its precedence, one copy per version per launch at most, the two-Macs duplicate trade-off, and the byte-for-byte copy gap
- [x] app spec: the menu bar warning item and the conflicts-only switcher (opening, filtering, empty text, `⌘↵` and hint bar, `⌘P`, what clears the mode)
- [x] `decisions.md`: D58, no `NSFilePresenter` for the open note (watching and the existing checks cover external changes; presenter deadlock risk; rejected: a presenter for `savePresentedItemChanges`); D59, conflict versions detected through ubiquity resource values on watcher events and full scans, copied by the store and resolved by the adapter without nested coordination, one copy per version per session, duplicates across Macs accepted (rejected: `NSMetadataQuery`, needs an iCloud entitlement, D3; presenter `presentedItemDidGain`, open note only; one coordinated write around copy and resolve, nested coordination). D59 supersedes in part D57's dropping of metadata-only events; mark D57
- [x] architecture: `ConflictVersionSource` in the module table and the watch data flow; README status column
- [x] no tests (docs only)

### Task 3: Add `ConflictVersionSource` and keep conflict versions in `FolderStore`

**Files:**
- Create: `Sources/EMinorCore/ConflictVersionSource.swift`
- Create: `Sources/EMinorCore/ConflictVersion.swift`
- Create: `Sources/EMinorCore/ConflictVersionDecision.swift`
- Create: `Sources/EMinorCore/ConflictVersionReport.swift`
- Create: `Sources/EMinorCore/ConflictVersionsResult.swift`
- Create: `Sources/EMinorCore/NoConflictVersions.swift`
- Create: `Sources/EMinorCore/FolderStore+ConflictVersions.swift`
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Sources/EMinorCore/FolderStore+Conflict.swift`
- Create: `Sources/EMinorTestSupport/FakeConflictVersions.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreConflictVersionsTests.swift`

- [x] define the protocol and its value types and `NoConflictVersions`; inject the source through `FolderStore.init` with `NoConflictVersions()` as default
- [x] extract the conflict-note writer from `writeConflictNote` (`internal`) so it takes the original's path, `id` and effective `created`, the version bytes and a label date; existing `FolderStoreConflictTests` stay green
- [x] implement `keepConflictVersions(of:)` (cancellation checked per path) with the session memory, and `pathsWithUnresolvedConflicts(among:)`
- [x] add `FakeConflictVersions` to `EMinorTestSupport`
- [x] tests: a version becomes a conflict note with new `id`, `conflict-of` and the version-date label; label falls back to `now()` without a date; version equal to the current file resolved without a note; two identical versions give one note; a resolve that silently does nothing gives exactly one note across repeated calls; invalid UTF-8 / invalid frontmatter copied byte for byte; a version not yet local is reported and left; a write failure leaves that version and continues with the next; current file gone and non-note path skipped; lookup returns only flagged paths and reads nothing
- [x] run tests - must pass before next task

### Task 4: Report metadata-only changes from the watcher

**Files:**
- Modify: `Sources/EMinorCore/FolderEvent.swift`
- Modify: `Sources/EMinorCore/FolderChange.swift`
- Modify: `Sources/EMinorCore/FolderStore+Watch.swift`
- Modify: `Sources/EMinorCoreApple/FolderWatcher+Events.swift`
- Modify: `Sources/EMinorCoreApple/FolderWatcher.swift`
- Modify: `Tests/EMinorCoreTests/FolderChangeTests.swift`
- Modify: `Tests/EMinorCoreTests/FolderStoreWatchTests.swift`
- Modify: `Tests/EMinorCoreAppleTests/FolderWatcherTests.swift`

- [x] add `FolderEvent.Kind.metadata`; the event mapping turns metadata-only flags on files into it instead of dropping them (directories still dropped), per the flags Task 1 recorded
- [x] `FolderChange.notes(_:metadataOnly:)` with a default empty set: mapping, merging, bound on the first set only, overlap removed; update every `case .notes(let paths)` pattern
- [x] `apply(_:)` re-reads only the first set; `FolderWatcher.receive(_:)` drops a change only when both sets are empty
- [x] tests: event-to-change table with metadata events; merging tables; a metadata-only change re-reads nothing; update the "extended attributes only" and "Finder info and owner only" rows in `FolderWatcherTests`
    - ⚠️ deviation: no real-FSEvents smoke test. FSEvents merges the flags of a path's recent events (still more than 3 s later) into the next event, so an xattr change soon after a write arrives with the write's flags and is re-read as before; it is metadata-only only for a note untouched for several seconds. Waiting that long in a test is slow and flaky, so the mapping table covers the raw flags instead
- [x] run tests - must pass before next task

### Task 5: Implement `ICloudConflictVersions`

**Files:**
- Create: `Sources/EMinorCoreApple/ICloudConflictVersions.swift`
- Create: `Tests/EMinorCoreAppleTests/ICloudConflictVersionsTests.swift`

- [x] implement the adapter as in Technical Details, adjusted to what Task 1 recorded
- [x] tests: a local temporary file reports no conflicts and `resolveConflictVersions` calls the closure zero times; a missing file looks up as `false` and resolving it throws `.notFound`
- [x] run tests - must pass before next task

### Task 6: Keep conflict versions from watcher batches in `EditorSession`

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Modify: `App/AppController.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionConflictVersionTests.swift`

- [x] `makeStore` takes a conflict version source (default `NoConflictVersions()`); `AppController` passes `ICloudConflictVersions` to every `FolderStore` it creates and logs `onConflictVersionFailure`
- [x] watcher batches: lookup for both sets, keep for flagged paths; metadata-only batches bump `indexRevision` and run `checkStep()` only when a note was written
- [x] banner step enqueued after the batch's `checkStep()`, with precedence; `onConflictVersionFailure` once per run of failures
- [x] tests: banner for the open note; banner survives a reload of the open note in the same batch; a dirty open note keeps its text; no banner change while `.saveFailed` or `.leaveRefused` is shown (`.deletedElsewhere` is not tested: a deleted note has no file to hold versions, so the guard is unreachable through the fake); other notes indexed without banner; metadata-only batch without conflicts leaves `indexRevision` unchanged and reads nothing; failure reported once and retried by the next batch
- [x] run tests - must pass before next task

### Task 7: Sweeps and retries in `EditorSession`

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Modify: `Tests/EMinorAppCoreTests/EditorSessionConflictVersionTests.swift`

- [x] sweep after `setNotesFolder`, `rescanIndex` and watched `.everything` scans, as its own task, cancelled on folder switch, result dropped for a stale store, `indexRevision` bumped when notes were written
- [x] pending set for versions not yet local or not written, looked up again on `panelDidShow()` and on the next batch or sweep
- [x] tests: sweep after folder set, `rescanIndex` and `.everything` bumps `indexRevision` when it writes; no sweep after `followMovedNote` (`apply`'s fallback scan is not tested: it cannot be provoked through the fakes); folder switch mid-sweep changes nothing for the new folder; a version not yet local is retried on panel show without a new event; a silently unresolvable version gives one note across a batch and a sweep
- [x] run tests - must pass before next task

### Task 8: Menu warning for conflict notes

**Files:**
- Modify: `Sources/EMinorAppCore/AppWarning.swift`
- Modify: `Sources/EMinorAppCore/MenuModel.swift`
- Modify: `App/MenuBarContent.swift`
- Modify: `App/AppWarning+Text.swift`
- Modify: `App/AppController.swift`
- Modify: `Tests/EMinorAppCoreTests/MenuModelTests.swift`

- [x] `AppWarning.conflictNotes(count:)`: `MenuModel.refresh()` stores the count (zero without a store) and rebuilds warnings; the menu draws it as a button that shows the panel and calls `PanelOverlays.showConflicts()` (`AppController.showConflicts()` shows the panel and calls it)
- [x] tests: warning appears and disappears with the count; no warning without a store; it orders after the existing warnings
- [x] run tests and the app build - must pass before next task

### Task 9: Conflicts-only switcher

**Files:**
- Modify: `Sources/EMinorAppCore/SwitcherModel.swift`
- Modify: `Sources/EMinorAppCore/PanelOverlays.swift`
- Modify: `App/SwitcherView.swift`
- Modify: `App/MenuBarContent.swift`
- Modify: `Tests/EMinorAppCoreTests/SwitcherModelTests.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelOverlaysTests.swift`
- Modify: `docs/app-checklist.md`

- [x] `PanelOverlays.showConflicts()` dismisses the note info first; `SwitcherModel.showConflicts()` opens or switches the switcher into the mode, sharing `toggle()`'s rescan path
- [x] mode behaviour: list restricted to conflict notes, query filters within, "No conflict notes" in `SwitcherView`, `createTitle` `nil` and `createFromQuery()` guarded, `⌘P` closes, closing / panel hide / `setNotesStore` clear the mode; the menu button calls `showConflicts()`
- [x] tests: overlay exclusivity; filtering; empty state; `⌘↵` ignored and no Create hint; on an unwatched folder `showConflicts()` rescans; reset on close, hide and store change; next `⌘P` shows the full list
- [x] checklist rows for the warning, the mode and the open-note banner
- [x] run tests and the app build - must pass before next task

### Task 10: Verify acceptance criteria

- [x] verify all requirements from Overview are implemented
- [x] verify edge cases are handled (version equal to current, version not yet local, silent resolve failure, open note dirty while a version arrives, folder switch mid-sweep, metadata bursts)
- [x] run full test suite: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- [x] build the app: `make project`, `xcodebuild -scheme EMinor -configuration Debug build`

### Task 11: [Final] Update documentation

- [x] update README.md if needed
- [x] update AGENTS.md and `Tests/AGENTS.md` (`FakeConflictVersions` in `EMinorTestSupport`)
- [x] move this plan to `docs/plans/completed/` (moved by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:

- Run the probe (`.build/probe/icloud-conflict-probe.swift`) during the two-device test to confirm the Task 1 assumptions, including the stop conditions
- Repeat the two-device test against the installed app: a conflict note appears next to the original with the other device's text, the menu shows the warning, the conflicts-only switcher lists it, and the version is no longer reported as unresolved after a relaunch
- With the note open and unedited, and again with unsaved edits, while the conflict arrives: banner shown, no text lost
- Run through the new `docs/app-checklist.md` rows
