# EMinorCore: FolderStore (disk side of the note format)

## Overview

- Second slice of `EMinorCore`: the parts of `docs/spec/file-format.md` that touch the disk, built on the in-memory note format from `docs/plans/completed/20261122-core-note-format.md`
- Adds `FolderStore`, an actor that scans a notes root, keeps an in-memory index, and loads, saves, creates, moves and trashes notes with the spec's safety rules: atomic writes with temporary files outside the notes tree, a content comparison before every replace inside one coordinated write, exclusive claiming of new names, and no rewrite of a file that was only read
- The CLI data commands and the app both sit on this store, so cross-process safety (CLI and app writing the same folder) is part of this slice and tested with two store instances on one root
- **Starts after** `core-note-format` is merged into `main`; branch from `main` then. Uses `NoteDocument`, `NoteMetadata`, `NoteID`, `Tag`, `Slug`, the internal frontmatter `id` setter and the test support (`expectSameBytes`, seeded generator) from that slice
- In scope (spec sections): Notes root, Effective values, Identity → Duplicate IDs, Filenames → Collisions and Explicit renames and moves, Writing files, Trash
- Spec change decided during planning: duplicate-ID ties (equal effective `created`, as with every Finder copy) are broken by file birth time, then path, so the original keeps its ID
- Out of scope:
  - conflict notes (`(conflict …).md`, `conflict-of`): sync-and-conflicts slice, together with the app's conflict policy
  - ref resolution, list filtering and search: CLI slice
  - folder watching (FSEvents), `NSFilePresenter`, iCloud download state, `NSFileCoordinator`: `EMinorCoreApple` slice. This slice defines only the `FileAccessCoordinating` seam and its pass-through default
  - Versioning (`format: 2` read-only): no v2 exists; handled by the slice that introduces it
  - a `NoteStore` protocol: added when a second store implementation exists; tests use real temporary directories
  - settings and config loading

## Context (from discovery)

- `core-note-format` is in progress in a separate worktree. Its plan's Technical Details list the public surface used here; `Frontmatter` already has an `id` setter, and `Slug.candidates` / `Slug.collisionKey` exist
- Specs: `docs/spec/file-format.md`, `docs/spec/sync-and-conflicts.md` (CLI and app writing at the same time, platforms without file coordination), `docs/spec/cli.md` (error codes, `note mv` / `note rm` / `note new` behaviour). Decisions D1, D4, D6, D7, D14, D15 in `docs/decisions.md`
- Architecture: `FolderStore` is an `actor`; every note-file read, write and move goes through `FileAccessCoordinating`; the clock is injected (`docs/architecture.md`)
- Conventions: `AGENTS.md` (Foundation-only core that builds on Linux, no `Date()` in the core, `URL` for file paths, errors as enums mapped to stable codes, `try?` only with a comment, cancellation checks in long-running work, file system tests in temporary directories)
- Handover notes from plan 1: decode bytes with `String(validating: data, as: UTF8.self)` (keeps the BOM, `nil` on invalid UTF-8); the store owns the clock and the effective `created` and passes both to `prepareForSave`

## Development Approach

- **testing approach**: TDD — write the tests for each task from the spec first, watch them fail, then implement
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
- a behaviour change to `docs/spec/` is made in the same task as the code (AGENTS.md)

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as `@Test(arguments:)`; `@testable import EMinorCore`
- **Temporary directories:** every file system test runs in its own directory under `FileManager.default.temporaryDirectory`, created, symlink-resolved and removed by one helper (`withTemporaryRoot { root in … }`) in `TestSupport.swift`. Never the real notes folder or config
- **Fakes, no mocks:** a fixed or stepping clock (`@Sendable () -> Date`), a fixed time zone provider, the seeded generator from plan 1, and a recording `FileAccessCoordinating` fake that logs every coordinated read, write and move and can run a hook inside a coordinated block (to simulate another writer). Its mutable state is guarded by `Mutex` from `Synchronization`, so it needs no `@unchecked Sendable`
- **Byte-exact assertions** keep using `expectSameBytes`; file content assertions compare `Data`
- **Cross-process behaviour** is simulated with two `FolderStore` instances on the same root (the CLI and the app). Concurrent creation uses a `TaskGroup`; tests never sleep
- Modification times are set explicitly with `FileManager.setAttributes([.modificationDate: …])` so effective-date tests do not depend on the wall clock
- **File system independence:** collision tests assert the store's own case- and normalisation-insensitive check, so they pass on case-sensitive file systems. Tests that depend on APFS behaviour (case-only rename, a path spelled differently from the disk name) detect the volume's case sensitivity at runtime and are skipped where it does not apply
- No e2e tests: there is no UI in this slice

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- **One actor owns the folder.** `FolderStore` serialises all file operations and index changes for one root. File I/O is synchronous `FileManager` work inside the actor, which is off the main actor by construction
- **Pure parts stay pure.** Path validation, effective dates, summary building and the duplicate-ID rules are value types and functions tested without the disk; only the scanner, the file operations and the store touch the file system
- **File primitives from Foundation only (Linux-safe):**
  - *replace* = write a temporary file, then `replaceItemAt(_:withItemAt:)`. The temporary file lives in a directory from `FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: <target>, create: true)`, which is removed in a `defer`. If that directory is inside the notes root (swift-corelibs-foundation falls back to the target's parent when the temporary directory is on another volume), the temporary file goes into the target folder instead. Temporary files are always named `.eminor-<random>.tmp`, so every scanner skips them
  - *claim a new name* = inside one `coordinateWriting` on the candidate: create an empty placeholder with `Data().write(to: candidate, options: .withoutOverwriting)` (`O_CREAT | O_EXCL`), re-read it, and replace it with the content only while it is still empty. An existing name, or a placeholder someone else wrote into, moves on to the next suffix candidate. Hard links are not used: their behaviour in File Provider domains such as iCloud Drive is unverified, and they fail across volumes. Trade-off: an empty note can be visible briefly, and an interrupted create (crash, SIGKILL) leaves an empty note behind; no text is ever lost
  - *move without replacing* = collision check, then `moveItem(at:to:)` inside `coordinateMoving`. `moveItem` refuses an existing destination, and a rename keeps the file's identity for iCloud and file presenters. The window between check and rename is accepted; on Apple platforms coordinated moves close it between cooperating processes
- **Case- and normalisation-insensitive collisions everywhere.** Before claiming or moving onto a name, the target folder's entries are compared by `Slug.collisionKey` (NFC + lowercase), so names that would clash on APFS or iCloud also clash on Linux
- **Compare and replace in one coordinated write.** A `LoadedNote` carries the exact bytes last read or written. `save` reads the file, compares and replaces inside one `coordinateWriting` block (`NSFileCoordinator`'s write accessor allows reading). Different bytes mean `conflict`, a missing file means `notFound`, and nothing is written in either case. Without file coordination a small window remains, as the sync spec accepts
- **The store enforces D7.** `save` first checks whether the document serialises to the loaded bytes; if so it returns the note unchanged without touching the disk, so an unedited note never reports a conflict
- **Paths have one spelling: the disk's.** `NotePath` equality, hashing and ordering all use UTF-8 bytes. Every incoming path is canonicalised component by component against directory listings, so `Work/Acme.md` on APFS resolves to `work/acme.md` and never creates a second index entry. "A file exists" always means a byte-identical directory entry, never `fileExists`, which is case-insensitive on APFS
- **Symlinks never lead out of the root.** The root is resolved once at init; the scanner skips symlinks; explicit operations reject any path whose folder components or note file are symbolic links
- **Index rules.** One comparator decides id ownership: earliest effective `created`, then earliest birth time, then path. The first scan of a store applies it to every id. Afterwards an owner keeps its id while it is indexed and still carries that id; when it leaves the index or loses the id, the id is re-elected at once among the indexed files that carry it, with the same comparator. Whether a save must assign a new id is decided at save time from the index

## Technical Details

### Module layout (added to `Sources/EMinorCore/`)

```
NotePath.swift                 validated root-relative path: folder + filename, byte-wise identity
StoreError.swift               store errors and their stable spec codes
FileAccessCoordinating.swift   protocol + PassThroughFileAccess
FileOperations.swift           internal: read, atomic replace, claim new name, move without replacing,
                               folder collision keys, symlink checks, temporary file placement
FolderScanner.swift            internal: walk the root with the skip rules
FileAttributes.swift           internal: mtime / birth time, file identity, effective created / updated
FileIdentity.swift             internal: volume + file number, to tell a rename from a copy
NoteSummary.swift              index entry built from file bytes + dates
NoteIndex.swift                internal: path ↔ id maps, duplicate-ID rules, spelling canonicalisation
LoadedNote.swift               document + bytes last read or written
FolderStore.swift              the actor
NoteDocument.swift             (modify) internal assignNewID for duplicate IDs
```

### Public surface (shape, not final signatures)

```swift
public struct NotePath: Hashable, Sendable, Comparable, CustomStringConvertible {
    public init(_ relativePath: String) throws(StoreError)   // "work/clients/acme.md"; ".md" compared case-insensitively
    public init(folder: String, filename: String) throws(StoreError)
    public var folder: String { get }                        // "" for the root, "work/clients" when nested
    public var filename: String { get }
    public var description: String { get }                   // folder/filename, "/" separators
    // ==, hash and < all on the UTF-8 bytes of description: NFC and NFD spellings are different paths
}

public enum StoreError: Error, Equatable, Sendable {
    case invalidPath(String)              // invalid_argument
    case notFound(NotePath)               // not_found
    case nameTaken(NotePath)              // name_taken
    case conflict(NotePath)               // conflict
    case invalidEncoding(NotePath)        // io_error
    case io(URL, reason: String)          // io_error; reason names the failed operation, never note content
    public var code: String { get }       // stable codes from docs/spec/cli.md
}

public protocol FileAccessCoordinating: Sendable {
    func coordinateReading<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T
    func coordinateWriting<T>(at url: URL, _ body: (URL) throws(StoreError) -> T) throws(StoreError) -> T
    func coordinateMoving<T>(from source: URL, to target: URL,
                             _ body: (URL, URL) throws(StoreError) -> T) throws(StoreError) -> T
}
public struct PassThroughFileAccess: FileAccessCoordinating { public init() }

public struct NoteSummary: Sendable, Equatable {
    public let path: NotePath
    public let id: NoteID?             // nil without id, with invalid frontmatter, or when another file owns the id
    public let isDuplicateID: Bool     // has an id in its frontmatter that another file owns
    public let title: String           // title(fallback: filename without extension)
    public let tags: [Tag]
    public let created: Date           // effective
    public let updated: Date           // effective
    public let isFrontmatterInvalid: Bool
    public let isReadable: Bool        // false for invalid UTF-8 or content that cannot be read; title is then the filename
}

public struct LoadedNote: Sendable {
    public let path: NotePath
    public var document: NoteDocument
    // internal: loadedBytes (Data), effectiveCreated (Date)
}

public actor FolderStore {
    public init(root: URL,
                fileAccess: some FileAccessCoordinating = PassThroughFileAccess(),
                now: @escaping @Sendable () -> Date,
                timeZone: @escaping @Sendable () -> TimeZone,
                random: some RandomNumberGenerator & Sendable)
    public func scan() async throws                          // StoreError or CancellationError
    public func summaries() -> [NoteSummary]                 // sorted by path
    public func summary(at path: NotePath) -> NoteSummary?
    public func path(for id: NoteID) -> NotePath?
    public func refresh(_ path: NotePath) throws(StoreError) // re-read one file, or drop it when gone
    public func load(_ path: NotePath) throws(StoreError) -> LoadedNote
    public func save(_ note: LoadedNote) throws(StoreError) -> LoadedNote
    public func create(body: String, folder: String, tags: [Tag]) throws(StoreError) -> LoadedNote
    public func move(_ path: NotePath, to target: NotePath) throws(StoreError) -> NotePath
    public func trash(_ path: NotePath) throws(StoreError) -> URL
}
```

- The production composition (`now: { Date() }`, `timeZone: { .current }`, `SystemRandomNumberGenerator()`) lives in the CLI and the app, never in `EMinorCore`
- Coordinator implementations map their own failures to `StoreError.io`, so store methods need no catch-and-map at each call site
- Tag edits on a note with invalid frontmatter fail in `NoteDocument` with `NoteEditError.frontmatterInvalid` before reaching the store; the store has no such case. Inside the store, `NoteEditError` can only come from a document whose frontmatter was already checked to be valid or absent, so it is a programmer error (`preconditionFailure` with a message), never mapped to a `StoreError`
- `move` returns the new `NotePath` only. Re-targeting an open `LoadedNote` after a move or an external rename is left to the app slice (see Notes for later slices)

### Rules worth calling out

- **Path validation (`NotePath`):** relative only; components separated by `/`; no empty, `.` or `..` components; no component starting with `.` (dot directories are never notes, and `.trash` is not reachable through the API); no NUL; the filename ends in `.md` (case-insensitive). Invalid input → `invalidPath`. Resolution appends components to the resolved root. Splitting and the dot-prefix check work on UTF-8 bytes, so `/` or `.` followed by a combining mark is still a separator or a dot prefix; the `.md` check compares the last three bytes ASCII case-insensitively
- **Canonical spelling:** every path argument (`load`, `refresh`, `move` source and target, `create` folder, the trash folder) is resolved one component at a time against the parent's directory listing: a byte-identical entry wins, otherwise a unique entry with the same collision key; several key matches without an exact one (possible on Linux) → no match. A missing component is kept as given (it will be created). When `refresh` finds that an indexed note's spelling changed on disk (external case-only or NFC/NFD rename), the index entry is re-keyed to the new spelling
- **Symlinks:** the root is resolved with `resolvingSymlinksInPath()` once at init (this also unifies `/var` and `/private/var` in tests). Relative paths are built by accumulating components during the walk, never by stripping a prefix. Explicit operations check every existing folder component and the note file with `attributesOfItem` type: a symlinked folder → `invalidPath`, a symlinked note file → `notFound`
- **Scanning:** recursive walk from the root; skip names starting with `.` (and do not descend into such directories), skip symbolic links (never followed), keep regular files whose extension is `md` case-insensitively. `Task.checkCancellation()` once per directory. A missing root or a root that is not a directory → `io`. The scanner returns the paths sorted; a folder that disappears during the walk has no notes, any other listing or attribute failure (an unreadable subfolder) → `io`, so notes are never silently left out; the scanner uses the static `FileOperations` listing, entry type and missing-file helpers and expects the root already resolved by the store
- **Reading:** bytes through `coordinateReading`, decoded with `String(validating:as: UTF8.self)`. Invalid UTF-8 → the summary is `isReadable == false` with the filename as title and no metadata; `load` throws `invalidEncoding`. A file whose content cannot be read (permissions, a coordinator or sync provider error) gets the same summary in `scan`, `refresh` and after `move`, so one such file never fails the scan, except that it keeps the `frontmatterID` of the entry it replaces (in `refresh`, when the path has no entry, that of the indexed entry read from the same file under a path that no longer names it, as after a rename), so a transient failure never re-elects its id to a copy; `load` throws `io`. Such files are never written
- **Effective values:** `updated` = max(frontmatter `updated`, mtime); `created` = frontmatter `created`, else the birth time from `attributesOfItem[.creationDate]` when present and not later than the mtime (a copy keeps the mtime but gets a new birth time, and Linux may report no birth time), else the mtime
- **Duplicate IDs:**
  - ownership comparator: earliest effective `created`; ties → earliest birth time (files without one sort after files with one); ties → lower `NotePath`
  - first scan of a store: every id goes to the comparator's winner among the files carrying it
  - afterwards (later scans, `refresh`, `create`, `save`, `move`, `trash`): an owner keeps its id while it is indexed and its frontmatter still carries that id; a newly seen file with an owned id becomes a non-owner
  - when an owner leaves the index (deleted, trashed, dropped by `refresh` or a scan) or its id changes, the id is re-elected immediately among the remaining indexed files that carry it, with the comparator. An external rename therefore keeps the id once the old path is dropped, whatever order the refreshes arrive in, unless a copy carries the same id: dropping the old path before the new one is seen hands the id to the copy, so a watcher refreshes added paths before removed ones
  - `save` asks the index whether the note's id is owned by another path; only then is a new v7 id assigned. An indexed path that stands for the note being saved, moved, trashed or refreshed hands its entry and id ownership over to the note's disk path (`NoteIndex.move`), so a rename by another app that the index has not seen yet neither costs the note its id nor leaves a stale entry listed. Such a path is another spelling of the note's name with nothing at it any more (case- or normalisation-only rename), or, for `save` and `refresh`, the owner of the note's id when the owner's entry was read from the same file: `FileAttributes` records `.systemNumber` and `.systemFileNumber` from `attributesOfItem` as a `FileIdentity`, the note's file has the same identity, and the owner's path no longer names a file with it (a hard link keeps both paths). A copy, or a file without a known identity, never takes the id this way: it is upserted as a duplicate, the stale owner entry stays until its own path is refreshed, and then the comparator re-elects among the carriers
- **`save(_:)`:**
  1. serialise; if the bytes equal `loadedBytes`, return the note unchanged (no disk access)
  2. prepare the new bytes before touching the disk: frontmatter valid or absent → assign a new id if the index says the id is owned elsewhere, then `prepareForSave(now:created: effectiveCreated, random:)`, then serialise; frontmatter invalid → the serialisation from step 1 as is (body-only edit, block unchanged)
  3. inside one `coordinateWriting` block: read the file; missing → `notFound`, bytes differ from `loadedBytes` → `conflict`; otherwise atomic replace with the prepared bytes
  4. update the index and return a `LoadedNote` with the written bytes
- **`create(body:folder:tags:)`:** the input is always body, never parsed as frontmatter (`cli.md`: stdin is the body), so piping an existing note never copies its `id`. Canonicalise and validate the folder; create it (and parents) when missing, after the symlink check; read the clock once and use that instant for `created`, `updated`, the v7 timestamp and the slug fallback; start from an empty `NoteDocument`, `setTags`, `prepareForSave(now: instant, created: nil, …)`, then assign `body` (CRLF input is written with LF); slug from `Slug.make(title: document.title(fallback: ""), createdAt: instant, timeZone: timeZone())`; walk `Slug.candidates`, skip names whose collision key exists in the folder, and claim the first free one (see the claim primitive). The walk is bounded (1000 candidates → `io`). On failure the placeholder is removed only while it is still empty
- **`move(_:to:)`:** source must exist (`notFound`); target folder canonicalised and created when missing. Decision order:
  1. the target's collision key matches the source's own directory entry (same folder, same key) → case- or normalisation-only rename: `moveItem`, and if the volume reports the name as existing, two steps through a `.eminor-<random>.tmp` name in the same folder
  2. the target's collision key matches another entry in the target folder → `nameTaken`
  3. otherwise `moveItem` inside `coordinateMoving`; an existing destination reported by `moveItem` → `nameTaken`

  No suffixes. The index entry moves with the file and keeps its id ownership. A crash between the two steps of a case-only rename leaves the note under a hidden temporary name (a `doctor` item, see Notes for later slices)
- **`trash(_:)`:** target folder `<root>/.trash/<folder>`, canonicalised and created when missing; the name is chosen like `create`'s: suffix candidates of the filename without extension, keeping the original extension spelling (`Acme.MD` → `Acme-2.MD`), skipping names whose collision key exists in the trash folder; `moveItem` reporting an existing destination moves on to the next candidate; returns the trash URL; the entry leaves the index and its id is re-elected. Nothing is purged
- **Temporary files and directories** are removed on success and on failure. A replacement directory is removed only when it is empty and is neither the target's folder nor one of its ancestors, so a directory another writer shares is never emptied. Removal failures are ignored with a comment: the names are dot-prefixed and not `.md`, so they are never taken for notes. A placeholder is removed after a failed claim only while its size is still zero, which also works when its content cannot be read back
- **Privacy:** error reasons name the failed operation and the file URL, never note content or titles. `EMinorCore` does not log
- **Concurrency:** `FolderStore` is a plain actor; no `@unchecked Sendable`, no `nonisolated(unsafe)`, no `Task.detached`. The generator is stored as `any RandomNumberGenerator & Sendable` inside a small private concrete wrapper conforming to `RandomNumberGenerator`, because Swift does not open the existential when it is passed `inout` to `prepareForSave` or `NoteID.makeV7`

## What Goes Where

- **Implementation Steps**: Swift code, tests and spec/doc updates in this repository
- **Post-Completion**: Linux build and test run, and checks against a real iCloud Drive folder

## Implementation Steps

### Task 1: NotePath and StoreError

**Files:**
- Create: `Sources/EMinorCore/NotePath.swift`
- Create: `Sources/EMinorCore/StoreError.swift`
- Create: `Tests/EMinorCoreTests/NotePathTests.swift`
- Create: `Tests/EMinorCoreTests/StoreErrorTests.swift`

- [x] write parameterized tests for valid paths: root note, nested folder, `.MD` extension, non-ASCII and NFD names kept byte for byte, `folder` and `filename` split, `description` round trip
- [x] write parameterized tests for invalid paths: absolute, empty, `..`, `.`, empty component, `.trash/x.md`, `.hidden.md`, no `.md` extension, NUL
- [x] write tests for byte-wise identity: NFC and NFD `café.md` are not equal, hash differently and order consistently with `==`
- [x] write a parameterized test mapping every `StoreError` case to its spec code
- [x] implement `NotePath` and `StoreError`
- [x] run tests - must pass before task 2

### Task 2: FileAccessCoordinating and file operations

**Files:**
- Create: `Sources/EMinorCore/FileAccessCoordinating.swift`
- Create: `Sources/EMinorCore/FileOperations.swift`
- Create: `Tests/EMinorCoreTests/FileOperationsTests.swift`
- Modify: `Tests/EMinorCoreTests/TestSupport.swift`
- Modify: `docs/spec/file-format.md`

- [x] add `withTemporaryRoot` and the recording `FileAccessCoordinating` fake (with `Mutex` and an in-block hook) to `TestSupport.swift`
- [x] write tests for atomic replace: content replaced; no temporary file left in the root; no replacement directory left behind; temporary files are dot-prefixed and not `.md`; the placement falls back to the target folder when the replacement directory is inside the root (forced through an internal parameter)
- [x] write tests for claiming a name: first free candidate claimed inside one `coordinateWriting`; existing exact name and existing case/NFC variant (`Acme.md`, NFD `café.md`) skipped; a candidate created between listing and claiming (via the hook) makes the claim move on; text written into the placeholder by another writer before the replace (via the internal `afterCreatingPlaceholder` parameter of `claim`: the fake's hook runs before the block body, so it cannot reach between creating and filling the placeholder) survives and the note lands on the next candidate; failed content write removes the still-empty placeholder; bounded walk ends with `io`
- [x] write tests for component canonicalisation against listings: exact entry wins; unique case/NFC variant resolves to the disk spelling; two key matches without an exact one (case-sensitive volumes only) → no match; missing component kept as given
- [x] write tests for move without replacing: bytes and file identity (`fileResourceIdentifierKey` or inode) kept; existing target → `nameTaken` and both files untouched; case-only rename of the same file succeeds (APFS only); with both `acme.md` and `Acme.md` present (case-sensitive volumes only), moving one onto the other → `nameTaken`
- ⚠️ Discovered: on Apple platforms Foundation decomposes every name it creates (`Data.write`, `createDirectory`, `moveItem`, even `URL.path`) to NFD; only raw POSIX calls keep NFC. So `claim` and `move` return the filename as spelled on disk (looked up in the folder listing), and later tasks build `NotePath`s from those return values, never from the requested spelling. An NFC↔NFD-only rename cannot be performed through Foundation on Apple platforms and is not tested; test fixtures with exact NFC/NFD names are created with POSIX `open`/`mkdir`
- [x] write tests for symlink checks: symlinked folder component → `invalidPath`; symlinked note file → `notFound`
- [x] implement `FileAccessCoordinating`, `PassThroughFileAccess` and `FileOperations`
- [x] update `docs/spec/file-format.md` "Writing files" and "Filenames": new files are claimed with an exclusive empty placeholder that is filled only while still empty; amend "Partially written files never appear inside the root" (an empty placeholder can appear briefly, and an interrupted create can leave an empty note); temporary file naming and the Linux fallback placement; symbolic links inside the root are never followed by our tools
- [x] run tests - must pass before task 3

### Task 3: FolderScanner

**Files:**
- Create: `Sources/EMinorCore/FolderScanner.swift`
- Create: `Tests/EMinorCoreTests/FolderScannerTests.swift`

- [x] write tests for the skip rules: nested `.md` files found; `.MD` found; `.git/`, `.obsidian/`, `.trash/` not descended; `.hidden.md` and `.eminor-x.tmp` skipped; `notes.txt` skipped; symlinked file and symlinked directory (including a cycle back to the root) skipped
- [x] write tests that relative paths are correct when the root is given through a symlink (`/var` vs `/private/var`)
- [x] write tests for errors: missing root and root that is a file → `io`
- [x] write a test that a cancelled task stops the scan with `CancellationError`
- [x] implement `FolderScanner` returning `[NotePath]`
- [x] run tests - must pass before task 4

### Task 4: Effective dates and NoteSummary

**Files:**
- Create: `Sources/EMinorCore/FileAttributes.swift`
- Create: `Sources/EMinorCore/NoteSummary.swift`
- Create: `Tests/EMinorCoreTests/FileAttributesTests.swift`
- Create: `Tests/EMinorCoreTests/NoteSummaryTests.swift`

- [x] write parameterized tests for effective `updated` (frontmatter later than mtime, earlier, missing) and effective `created` (frontmatter present; missing with birth time; missing with birth time later than mtime → mtime; missing without birth time → mtime)
- [x] write tests for reading dates from a real file with an explicitly set mtime
- [x] write tests for `NoteSummary` from bytes: metadata and title; title fallback to the filename without extension; BOM file; invalid frontmatter (no id, `isFrontmatterInvalid`); invalid UTF-8 (`isReadable == false`, filename title)
- [x] implement `FileAttributes` and `NoteSummary`
- [x] run tests - must pass before task 5
- ⚠️ `NoteSummary` keeps two internal fields for the index: `frontmatterID` (the id in the file, also for non-owners) and `attributes` (`FileAttributes`, raw birth time for the duplicate-ID comparator), plus `assigningOwnership(_:)`, which hides the id and sets `isDuplicateID` for non-owners. `id` and `isDuplicateID` are `public private(set) var`. Summaries are built with internal `init(path:data:attributes:)` or `init(path:document:attributes:)`. The "effective `created` ignores a birth time later than the mtime" spec line was updated in this task (AGENTS.md: spec changes ship with the code), so Task 11 only checks it

### Task 5: NoteIndex and duplicate-ID rules

**Files:**
- Create: `Sources/EMinorCore/NoteIndex.swift`
- Create: `Tests/EMinorCoreTests/NoteIndexTests.swift`
- Modify: `docs/spec/file-format.md`
- Modify: `docs/decisions.md`

- [x] write tests for the first-scan rule: earliest effective `created` owns the id; equal `created` → earliest birth time wins; no birth time sorts after a birth time; all equal → lower `NotePath` wins; non-owners have `id == nil` and `isDuplicateID == true`
- [x] write tests for the session rules: a later scan keeps an indexed owner even when a copy would win a fresh scan; upserting a copy leaves the owner unchanged; moving the owner keeps ownership
- [x] write tests for re-election: owner removed while two copies exist → the comparator's winner among the copies owns the id at once and `path(for:)` returns it; owner's id changed externally → re-elected among the files still carrying it; external rename refreshed in either order (new path first, or old path dropped first) keeps the id with the renamed file
- [x] write tests for lookups: `path(for:)`, `summary(at:)`, `summaries()` sorted by path; re-keying an entry whose spelling changed
- [x] implement `NoteIndex`
- [x] update `docs/spec/file-format.md` "Duplicate IDs" with the comparator (effective `created`, birth time, path), the session rule and immediate re-election, and add a decision to `docs/decisions.md` (Finder copies tie on `created`; path order let the copy win). Record the caveat that birth times are per device under iCloud (a download sets them), so two devices can pick different owners
- [x] run tests - must pass before task 6
- ⚠️ `NoteIndex` (internal value type) API: `replaceAll(with:)` for a scan, `upsert(_:)`, `remove(_:)`, `move(from:to:)` (takes the summary at the new path; also re-keys a changed spelling, ownership travels with the file), lookups `summaries()`, `summary(at:)`, `path(for:)`, and `spellings(of:)`, which returns the indexed paths sharing the path's collision key so `refresh` can find an entry whose on-disk spelling changed. The first scan is the session rule applied to an index without owners, so there is no separate first-scan flag. The spec line and decision D25 are in `docs/spec/file-format.md` and `docs/decisions.md`

### Task 6: FolderStore scan, refresh and load

**Files:**
- Create: `Sources/EMinorCore/LoadedNote.swift`
- Create: `Sources/EMinorCore/FolderStore.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreScanTests.swift`

- [x] write tests for `scan`: summaries for a mixed tree; duplicate copies resolved by the first-scan rule; a second scan after external changes updates the index and keeps session owners
- [x] write tests for `refresh`: new file added, changed file updated, deleted file dropped, duplicate copy added mid-session does not take the id, externally renamed note keeps its id, external case-only rename re-keys the entry to the new spelling (APFS only)
- [x] write tests for `load`: document and bytes match the file; missing file → `notFound`; invalid UTF-8 → `invalidEncoding`; the read goes through `coordinateReading`; a differently cased path, folder included (`Work/Acme.md` for `work/acme.md`), loads the on-disk note and does not add an index entry (APFS only)
- [x] write the D7 test: `scan`, `refresh` and `load` of every fixture leave bytes and mtimes unchanged
- [x] implement `LoadedNote`, `FolderStore.init` (root resolution), `scan`, `summaries`, `summary(at:)`, `path(for:)`, `refresh`, `load`
- [x] run tests - must pass before task 7
- ⚠️ `refresh` and `load` canonicalise the path, reject a symlinked folder with `invalidPath`, and treat anything but a regular file (symbolic link, folder named `x.md`) as missing: `load` → `notFound`, `refresh` drops the entry. `refresh` drops every indexed spelling of the same collision key that no longer exists byte for byte, and re-keys one of them with `NoteIndex.move` when the disk spelling is not yet indexed. `load` never changes the index. Canonicalisation resolves a unique case variant on any volume, so the case-only rename and differently cased `load` tests run on case-sensitive volumes too. Re-election cannot tell a rename from a deletion: when a copy carries the same id and the old path is refreshed before the new one, the copy takes the id, so the folder-watching slice should refresh added paths before removed ones. `FileOperations.entryType(_:)` (lstat type) was added; `makeStore` and `writeNoteFile` test helpers live in `TestSupport.swift`

### Task 7: FolderStore save

**Files:**
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Sources/EMinorCore/NoteDocument.swift`
- Modify: `Tests/EMinorCoreTests/NoteDocumentTests.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreSaveTests.swift`

- [x] write tests for an internal `NoteDocument.assignNewID(_:)`: only the `id` line is rewritten in place; a following `prepareForSave` keeps the new id and `created`; invalid frontmatter throws `.frontmatterInvalid`. Implement it on top of the frontmatter `id` setter
- [x] write tests for a normal save: body change written, `updated` from the injected clock, missing `id` and `created` added with the effective `created` (birth time / mtime, not `now`), index updated
- [x] write tests for no-op saves: unchanged document → no disk access at all (recording fake), bytes and mtime unchanged; unchanged document while the disk changed → returns without `conflict`
- [x] write tests for conflicts: file changed on disk → `conflict` and disk content untouched; file deleted → `notFound`; two stores on one root (load in A, save in B, save in A) → A gets `conflict`; the save performs exactly one `coordinateWriting`, and the read, comparison and replace all run inside it (a hook changing the file before the block starts is detected)
- [x] write tests for duplicate ids: saving the non-owner copy assigns a new v7 id; saving the owner keeps its id; a copy loaded while the owner existed, saved after the owner was trashed, keeps its id
- [x] write tests for invalid frontmatter: body edit saved with the block byte-identical
- [x] implement `save`
- [x] run tests - must pass before task 8
- ⚠️ Before the coordinated write, `save` canonicalises the note's path and requires the disk spelling to be byte-identical and a regular file; a note renamed by another app (even only in case) or replaced by a symbolic link → `notFound`, a symlinked folder → `invalidPath`. The store never writes under a name the note was not loaded from; re-targeting stays with the app slice. The index entry is updated from the written document with dates read after the write (uncoordinated); if those cannot be read the entry is dropped until the next refresh instead of failing a save that already happened. The "saved after the owner was trashed" test removes the owner externally and refreshes it, since `trash` arrives in task 9

### Task 8: FolderStore create

**Files:**
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Sources/EMinorCore/FileOperations.swift`
- Modify: `Sources/EMinorCore/NotePath.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreCreateTests.swift`
- Modify: `Tests/EMinorCoreTests/FileOperationsTests.swift`
- Modify: `Tests/EMinorCoreTests/NotePathTests.swift`

- [x] write tests for naming: slug from the title; empty title → local-time slug with the injected time zone; existing `acme.md` → `acme-2.md`; existing `ACME.md` → `acme-2.md` on any file system
- [x] write tests for content: frontmatter with v7 `id`, `created` = `updated` = the single clock reading (stepping clock proves one read), tags; LF line endings, also for CRLF input; result loadable and indexed
- [x] write tests that the input is always body: text starting with `---` and `id: …` (a piped existing note) stays in the body and the note gets a fresh id; nothing throws for such input
- [x] write tests for folders: nested folder created when missing; `create(folder: "Work")` with `work/` present indexes `work/…` (APFS only); invalid folder (`..`, `.trash`) → `invalidPath`; symlinked folder → `invalidPath` and nothing written outside the root
- [x] write a concurrency test: two stores on one root create notes with the same title in a `TaskGroup` (many iterations) and always end with distinct files, no empty placeholders and no lost content
- [x] implement `create`
- [x] run tests - must pass before task 9
- ⚠️ `create(body:folder:tags:)` defaults `folder` to `""` and `tags` to `[]`. The folder is validated by the internal `NotePath.validatedFolderComponents(_:)` (the folder rules of a path), canonicalised, symlink-checked and created through the new `FileOperations.createFolder(_:)` (task 9 reuses it for move and trash targets), then canonicalised again because Apple platforms store created names as NFD. The returned path uses the disk spelling from `claim`. Dates for the index entry are read after the write; if that fails the note stays out of the index until the next refresh. `create(folder: "Work")` resolving to `work/` runs on every volume, since canonicalisation resolves a unique case variant anywhere

### Task 9: FolderStore move and trash

**Files:**
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Sources/EMinorCore/FileOperations.swift`
- Modify: `Sources/EMinorCore/NotePath.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreMoveTests.swift`
- Modify: `Tests/EMinorCoreTests/NotePathTests.swift`
- Modify: `Tests/EMinorCoreTests/TestSupport.swift`
- Modify: `Tests/EMinorCoreTests/FileOperationsTests.swift`

- [x] write tests for `move`: rename in place, move to another folder (created when missing), bytes and file identity unchanged, index follows and keeps id ownership, case-only rename succeeds (APFS only), the move goes through `coordinateMoving`
- [x] write tests for `move` failures: missing source → `notFound`; existing target or its case/NFC variant → `nameTaken` with both files untouched; invalid target → `invalidPath`
- [x] write tests for `trash`: note moved to `.trash/<folder>/<filename>` keeping bytes; second trash of the same name → `acme-2.md`; a case variant already in the trash → suffixed on any file system; `Acme.MD` → `Acme-2.MD`; entry removed from the index and a remaining copy takes over its id; trashed files are not found by `scan`; missing note → `notFound`
- [x] ➕ write a save test for a copy loaded while the owner existed, saved after the owner was moved to the trash with `trash`, keeping its id (task 7 covers it with an external delete and `refresh`)
- [x] implement `move` and `trash`
- [x] run tests - must pass before task 10
- ⚠️ `move` and `trash` resolve the source like `load` (canonical spelling, symlinked folder → `invalidPath`, anything but a regular file → `notFound` with the requested path) before touching the target, so a failed lookup creates no folder. `move` canonicalises and creates only the target's folder; the target filename is kept as requested, so a case-only rename is not resolved away. `nameTaken` carries the target as requested. Moving a note onto its own path is a no-op without a coordinated move. After the move the summary is re-read at the new path (one coordinated read, needed for a fallback title) and `NoteIndex.move` carries ownership; if that read fails the entry leaves the index until the next refresh. `trash` uses the new `FileOperations.moveUnderFreeName(_:into:candidates:)` (collision-key skip, one `coordinateMoving` per candidate, an existing destination reported by `moveItem` tries the next one, bounded at 1000 → `io`), because `NotePath` cannot name paths under `.trash`; the internal `NotePath.filenameStem` / `filenameExtension` split the filename on its last three bytes. The case-only rename tests run on every volume (on a case-sensitive one it is a plain rename). `fileIdentity(_:)` lives in `TestSupport.swift`

### Task 10: Verify acceptance criteria

**Files:**
- ➕ Create: `Tests/EMinorCoreTests/FolderStoreCoordinationTests.swift` (scan → load → save → create → move → trash → refresh run with the recording fake)
- ➕ Modify: `Tests/EMinorCoreTests/NoteIndexTests.swift` (path tie broken by UTF-8 bytes, where `String` ordering disagrees)
- ➕ Modify: `Tests/EMinorCoreTests/FileOperationsTests.swift` (a failed replace removes the temporary file placed next to the target)
- ➕ Modify: `Tests/EMinorCoreTests/FolderStoreCreateTests.swift`, `Tests/EMinorCoreTests/FolderStoreMoveTests.swift` (create and trash try exactly 1000 candidates)

- [x] verify every in-scope rule of `docs/spec/file-format.md` (Notes root, Effective values, Duplicate IDs, Collisions, Explicit renames and moves, Writing files, Trash) is covered by a test
- [x] verify with the recording fake over a scan → load → save → create → move → trash run that every note-file content read, content write and move is coordinated. Directory listings, attribute reads, directory creation and temporary files are not coordinated
- [x] verify `EMinorCore` still imports only Foundation and extend the Foundation API list for the Linux check (`url(for: .itemReplacementDirectory…)`, `replaceItemAt`, `Data.WritingOptions.withoutOverwriting`, `moveItem`, `attributesOfItem` incl. `.creationDate`, `contentsOfDirectory`, `resolvingSymlinksInPath`)
- [x] run full test suite: `swift test`
- [x] run `swift format lint --strict --recursive Sources Tests`
- [x] confirm `swift build` passes with warnings treated as errors
- ⚠️ Spec rules without a test before this task, now covered: the path tie compared by UTF-8 bytes (`cafe\u{301}.md` owns over `caff.md`, which `String` ordering would pick); temporary files removed when the write fails (Darwin only: the failure is forced with an immutable target, a BSD file flag); the 1000-candidate bound at its exact value for `create` and `trash` (999 taken → `-1000`, 1000 taken → `io_error`, nothing written or moved). "The file's mtime is left to the file system" is verified by inspection: no source file sets file attributes. Audit of the call graph: `Data(contentsOf:)` runs only in `read` (coordinated) and inside `claim`'s and `save`'s coordinated writes; `replaceItemAt`, the placeholder write and the placeholder removal only inside coordinated writes; `moveItem` on notes only inside coordinated moves (including the two steps of a respelling). Uncoordinated: listings, `attributesOfItem`, `createDirectory`, the temporary file and the replacement directory. Closure parameters that shadowed an outer `url` in `read` and `save` were renamed in a separate refactor commit

**Foundation APIs used by `EMinorCore`**, in addition to the list in `docs/plans/completed/20261122-core-note-format.md` (every source file still imports only `Foundation`):
- `FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor:create: true)` (`FileOperations` replacement directory; swift-corelibs-foundation may return a directory inside the root, handled by the fallback)
- `FileManager.replaceItemAt(_:withItemAt:)` (atomic replace)
- `Data.write(to:options: .withoutOverwriting)` (temporary file and exclusive placeholder) and `Data(contentsOf:)` (note reads)
- `FileManager.moveItem(at:to:)` (moves, trash, two-step respelling; relies on it refusing an existing destination), `FileManager.removeItem(at:)` (temporary files, replacement directory, empty placeholder)
- `FileManager.attributesOfItem(atPath:)` with `.type` (`FileAttributeType.typeRegular`, `.typeDirectory`, `.typeSymbolicLink`; relies on it not following links), `.size` (read as `NSNumber`), `.modificationDate` and `.creationDate` (may be absent on Linux), `.systemNumber` and `.systemFileNumber` (read as `NSNumber`; swift-foundation sets both from `st_dev` and `st_ino` on Linux, and a missing one only makes the identity unknown, which falls back to re-election)
- `FileManager.contentsOfDirectory(atPath:)`, `FileManager.createDirectory(at:withIntermediateDirectories:)`
- `URL`: `resolvingSymlinksInPath()`, `standardizedFileURL`, `pathComponents`, `appending(component:directoryHint:)`, `deletingLastPathComponent()`, `lastPathComponent`, `path`
- Errors: `CocoaError` codes `.fileReadNoSuchFile`, `.fileNoSuchFile`, `.fileWriteFileExists`, the POSIX error under `NSUnderlyingErrorKey` (`NSPOSIXErrorDomain`), and `POSIXError` codes `.ENOENT`, `.ENOTDIR`, `.EEXIST`, to tell a missing or existing file from other failures. A path through a regular file (`ENOTDIR`, wrapped in a generic Cocoa error on Darwin) counts as missing
- `UUID()` / `uuidString` (temporary file names only)
- Standard library, not Foundation: `String(validating:as: UTF8.self)`, `Task.checkCancellation()`, `lexicographicallyPrecedes` on UTF-8 views, `RandomNumberGenerator`. Tests also use `Synchronization.Mutex`, POSIX `open`, `mkdir` and `rename` for fixtures with exact names, and `FileManager.createSymbolicLink`

### Task 11: [Final] Update documentation

- [x] update `docs/spec/file-format.md`: notes that are not valid UTF-8 (listed with the filename as title, never written, reading fails with `io_error`); paths with dot components are rejected by our tools; a case-only rename of the same note is allowed; effective `created` ignores a birth time later than the mtime
- [x] update `docs/architecture.md`: drop the `NoteStore` protocol until a second store exists; describe the file primitives (replace, placeholder claim, rename-based move) and the single coordinated block for compare and replace
- [x] update `README.md` status
- [x] update `AGENTS.md` with patterns established here (`withTemporaryRoot`, recording coordinator fake with `Mutex`, two stores on one root for cross-process tests, file-system-dependent tests detect case sensitivity)
- [x] move this plan to `docs/plans/completed/` (handled by orchestrator)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- Linux: `swift build && swift test` in a Swift 6 container once a container runtime is installed. Watch in particular `itemReplacementDirectory` (falls back inside the root when `/tmp` is another volume), `replaceItemAt`, `.withoutOverwriting`, `moveItem` refusing an existing destination, `.creationDate`, and `.systemNumber`/`.systemFileNumber` read as `NSNumber` (`FileIdentityTests`) in swift-corelibs-foundation, using the Foundation API lists of this plan (Task 10) and of `core-note-format`. The failed-replace test is Darwin only, so the temporary-file cleanup after a failed replace is unchecked on Linux
- iCloud Drive: create, save, move and trash notes in a real iCloud Drive folder and confirm on a second device that each note syncs as one file, that a move arrives as a rename, and that no placeholder or temporary file is left behind
- Finder Duplicate: confirm that the copy gets a later birth time than the original (the duplicate-ID tie-break relies on it). If Finder preserves the creation date, revisit the decision

**Notes for later slices:**
- `EMinorCoreApple`:
  - an `NSFileCoordinator`-backed `FileAccessCoordinating`. Coordinator calls block a cooperative thread; a file presenter callback that hops to the main actor while the main actor awaits the store would deadlock, so presenter callbacks must not wait on the store synchronously
  - a non-blocking availability query for files iCloud has not downloaded yet, so a scan does not download the whole folder (summaries can reuse the filename-as-title form used for unreadable files). Until then `scan` reads every note in full, which materialises dataless files, so the rule "Scanning never blocks waiting for the network" in `docs/spec/sync-and-conflicts.md` is not met by this slice
  - an original that cannot be read during a store's first scan is indexed without an id (there is no earlier entry to carry it from), so a readable copy takes the id and keeps it for the session under the owner rule; an edit of the original that session gives it a new id. Rare in this slice (a real read failure at launch), likely once files that are not downloaded are listed without their content. Remedy: `NoteIndex` remembers paths indexed unreadable without an id and re-elects once with the comparator when such a path later shows the id (recorded in D25 and the spec's Note file paragraph)
  - a later `scan` has the same gap for a renamed owner that cannot be read at its new path: only `refresh` falls back to the indexed entry read from the same file, `scan` looks up the id by path alone, so the new path is listed without an id, `replaceAll` drops the old path and re-elects the id to a readable copy, which keeps it for the session. Carrying the id alone is not enough: ownership must follow the file through `replaceAll` (pairs of old owner path and new path found by identity, with the owner carried over before settling), because otherwise the comparator usually still elects the copy (the unreadable summary has no frontmatter `created`, so its effective created is the precise birth time, later than the copy's truncated frontmatter `created`). Test: scan owner and copy, rename the owner, make the new path unreadable, `scan()`, restore, refresh the new path, expect `path(for:)` to give the renamed original (recorded in D25 and the spec's Note file paragraph)
- Sync and conflicts: conflict notes need a way to add the unknown `conflict-of` key to a `NoteDocument`, and reuse `create`'s claiming logic with the `(conflict YYYY-MM-DD HH-MM)` name
- CLI `doctor`: list zero-byte notes (left by an interrupted create) and hidden `.eminor-*.tmp` files inside the root (left by an interrupted case-only rename)
- Linux CLI: `move` and `trash` rely on `moveItem` refusing an existing destination. If swift-corelibs-foundation checks for the destination and then calls `rename(2)`, a file created in between is replaced, and Linux has no file coordination to close the window. Before the Linux CLI ships, confirm the corelibs behaviour and, if needed, rename with `renameat2(RENAME_NOREPLACE)` behind `FileOperations`' rename seam
- Known minor behaviours, accepted for this slice: `move` creates a missing target folder before the rename and leaves it (empty) behind when the rename then fails; `trash` of a filename close to the file system's name length limit fails with `io_error` when the trash already holds that name, because the suffix makes the name too long. Neither loses text
- App: re-targeting an open `LoadedNote` after `move` or an external rename ("follow it silently"), for example a store method returning a `LoadedNote` at the new path with the same loaded bytes
- App: "Restore" for a note deleted elsewhere writes it back at the same path, which needs an exclusive create-at-path operation (placeholder claim on a fixed name, `nameTaken` when it exists)
- CLI: ref resolution (full UUID, existing path, suffix via `NoteID.matches(suffix:)`, `ambiguous`) over `summaries()`, and mapping `StoreError.code` to exit codes. Every CLI run is a first scan, so it applies the fresh-scan duplicate-ID rule
