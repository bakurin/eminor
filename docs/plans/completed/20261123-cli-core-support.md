# EMinorCore: support for the CLI data commands

## Overview

- First half of the CLI data commands slice (`docs/spec/cli.md`): the logic the `eminor` data commands need that belongs in `EMinorCore`, so the app and other frontends reuse it and it stays Linux-safe and unit-tested
- Adds note ref resolution, list filtering by folder and tags, search, the `doctor` report and its ID fix, and the small `NoteDocument` edits behind `note append` and `note tag`
- Builds on `FolderStore` (`docs/plans/completed/20261122-folder-store.md`); every new disk access goes through the store and its `FileAccessCoordinating`
- Decided during planning:
  - CLI open questions: `note new` never opens `$EDITOR` in v1; shell completion is only the script ArgumentParser generates; `note rm` takes several refs, resolves all of them first and trashes nothing when one does not resolve; refs naming the same note trash it once (Plan B)
  - a search query with several words matches notes that contain every word, in any order, in the title or body
  - a tag filter (`--tag work`, `#work` in a query) also matches nested tags (`work/clients`), as in Obsidian
  - diacritic folding is implemented in the core from canonical decomposition (`decomposedStringWithCanonicalMapping`, the sibling of the `precomposedStringWithCanonicalMapping` the core already uses) and an explicit list of mark blocks, not `folding(options:locale:)`, whose behaviour in swift-corelibs-foundation is unverified (AGENTS.md: keep such APIs out of the core)
  - `doctor` also reports notes that cannot be read, empty notes and leftover `.eminor-*.tmp` files, as D27 promises; `--fix` leaves all three alone
- Out of scope:
  - `EMinorCLIKit`, the `eminor` executable, argument parsing, text and JSON output, exit codes, notes root resolution, `config` commands: Plan B
  - `EMinorCoreApple` and `NSFileCoordinator`: Plan B
  - `note new --title` heading insertion, `folder list` counts, `--limit`: CLI-side, Plan B
  - UI commands (`panel *`, `note open`, `note new --open`): control-protocol slice
  - creating conflict notes: sync-and-conflicts slice. This plan only recognises them

## Context (from discovery)

- Specs: `docs/spec/cli.md` (refs, list, search, doctor, error codes), `docs/spec/file-format.md` (identity, short ID, tags, conflict notes, D27 leftovers), `docs/spec/sync-and-conflicts.md` (conflict notes listed by `doctor`)
- Existing API used here:
  - `FolderStore`: `scan()`, `summaries()`, `summary(at:)`, `path(for:)`, `load(_:)`, `save(_:)`; private `existingNotePath(_:)`, `canonical(_:)`, `preparedForSave(_:replacing:)`, `stalePaths`, `staleSpellings`, `reindex`
  - `FileOperations.canonicalComponents(_:)`, `checkFolder(_:)`, `read(_:)`; `FolderScanner` (skips dot names, never follows links)
  - `NoteID.init?(_:)` (canonical form only), `NoteID.matches(suffix:)` (≥4 hex, dashes ignored, case-insensitive), `shortID`
  - `NoteSummary` (`id` only for owners, `isDuplicateID`, `isFrontmatterInvalid`, `isReadable`, internal `frontmatterID`)
  - `NoteDocument.body` (setter keeps the file's line endings), `setTags(_:)`, `metadata`, `frontmatterState`; `Frontmatter.entries` with `fieldName`
  - `Tag` equality is `name.lowercased()` compared as `String` (canonical equivalence)
  - `StoreError` with `code` mapping to the spec's error codes
- Conventions: AGENTS.md (Foundation-only core, `try?` only with a reason, `URL` for file paths, cancellation checks, `LineIterator` for lines, `CharacterClass` for letter checks, tests in temporary roots with `withTemporaryRoot`, `expectSameBytes` for byte-sensitive output)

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
- Task 1 records the decisions made while planning in the specs (draft specs, no CLI exists yet); any spec rule that changes during implementation is updated in the task that changes it (AGENTS.md)
- refactorings (Task 9's shared scanner walk, Task 10's extracted write path) are the first item of their task and their own commit, with the existing tests passing, before any new behaviour test is added
- APFS-only cases use `.enabled(if: !isTemporaryVolumeCaseSensitive)`; exact NFC/NFD fixtures are created with POSIX `open` / `mkdir` (AGENTS.md)

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as `@Test(arguments:)`; `@testable import EMinorCore`
- File system tests run in `withTemporaryRoot`; the store gets a fixed clock, a fixed time zone and `SeededGenerator`
- Modification times are set with `FileManager.setAttributes([.modificationDate: …])` for ranking and ordering tests
- Coordination is checked with `RecordingFileAccess`: search reads and the ID fix write go through the coordinator
- Folding tests assert bytes with `expectSameBytes`; NFC and NFD inputs are both covered
- No e2e tests: no UI in this slice
- Commands: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- **Value types** for pure logic, tested without a disk: `SearchText` (folding and matching), `SearchQuery` (parsing a query into words and tags), `NoteFilter` (folder and tags), `DoctorReport`, plus `Tag.includes(_:)` and `NoteDocument` helpers
- **`FolderStore` methods** for everything that needs the index or the disk: `resolve(_:)`, `summaries(matching:)`, `search(_:filter:)`, `diagnose()`, `assignID(_:)`. They run inside the actor, read note files through the coordinator, and never write except `assignID`
- **Errors:** `StoreError` gains `unknownRef` (`not_found`, message names the ref as typed), `ambiguousRef` (`ambiguous`) and `frontmatterInvalid` (`frontmatter_invalid`); `NoteEditError` gains a `code` (`frontmatter_invalid`), so every core error that reaches the CLI maps to a spec code
- **Files:** resolution, listing, search and the doctor report live in extensions `FolderStore+Resolve.swift`, `FolderStore+List.swift`, `FolderStore+Search.swift` and `FolderStore+Doctor.swift` (separate responsibilities; `FolderStore.swift` is already 455 lines). The helpers they need become `internal` and stay actor-isolated: `operations`, `existingNotePath`, `isNoteFile` and `scanner`; `canonical` and `index` stay `private`, and the extensions read the index through `summaries()` and `path(for:)`. `assignID` stays in `FolderStore.swift` next to `save`, so `stalePaths`, `staleSpellings`, `preparedForSave` and the id predicate remain `private`
- **Index first:** `resolve` (for ID and suffix refs), `summaries(matching:)`, `search` and `diagnose` work on the index, so callers `scan()` first. The CLI scans once per command

## Technical Details

### Public surface

Everything Plan B's CLI calls is `public`, with `///` docs describing the contract (AGENTS.md); every type that crosses the actor boundary is `Sendable`.

```swift
extension FolderStore {
    public func resolve(_ ref: String) throws(StoreError) -> NotePath
    public func summaries(matching filter: NoteFilter) throws(StoreError) -> [NoteSummary]
    public func search(_ query: SearchQuery, filter: NoteFilter) async throws -> [SearchMatch]
    public func diagnose() async throws -> DoctorReport
    public func assignID(_ path: NotePath) throws(StoreError) -> NoteID
}
public struct NoteFilter: Sendable { public init(folder: String = "", tags: [Tag] = []) }
public struct SearchQuery: Sendable { public init(_ text: String) }
public struct SearchMatch: Sendable, Equatable { summary, isTitleMatch, line }
public struct DoctorReport: Sendable, Equatable { … lists …, isClean }
public struct DuplicateID: Sendable, Equatable { id, owner, duplicates }
extension NotePath { public init(withOptionalExtension ref: String) throws(StoreError) }
extension Tag { public func includes(_ other: Tag) -> Bool }
extension NoteDocument {
    public mutating func appendToBody(_ text: String)
    public mutating func updateTags(adding: [Tag], removing: [Tag]) throws(NoteEditError)
    public var isConflictNote: Bool
}
extension NoteSummary { public let isConflictNote: Bool; public let isEmptyFile: Bool }
extension NoteEditError { public var code: String }
// new StoreError cases: unknownRef(String), ambiguousRef(String, candidates: [NotePath]), frontmatterInvalid(NotePath)
```

Internal only: `SearchText`, `NoteID.isSuffix(_:)`, `Frontmatter.hasField(named:)`, `NoteFilter.matches(_:folderComponents:)`, the scanner's temporary-file listing.

### Ref resolution — `FolderStore.resolve(_ ref: String) throws(StoreError) -> NotePath`

In order:

1. `NoteID(ref)` parses (canonical 36-character form) and the index has an owner: the owner's path
2. Path: `NotePath(withOptionalExtension: ref)` (public initialiser, appends `.md` unless `ref` already ends in `.md` ASCII case-insensitively; Plan B's `note mv --to` reuses it)
   - invalid (`../x`, an empty ref, an absolute path): rethrow `invalidPath`. A ref in UUID or suffix form always makes a valid path, so this never hides a suffix
   - a note file exists (resolved like `load`, case- and normalisation-insensitively): its disk path
   - `invalidPath` from a folder that is a symbolic link, and `io`, are rethrown
3. `NoteID.isSuffix(ref)` (internal static next to `matches(suffix:)`, so the ≥4-hex and dash rules live in one place): candidates = indexed owners whose `id.matches(suffix:)`. One → its path; several → `ambiguousRef(ref, candidates:)` sorted by path
4. Nothing found in steps 1–3 → `unknownRef(ref)`

A full UUID with no owner therefore still finds a file named `<uuid>.md`, a path ref works without a scan, and a note whose `id` is owned by another file (a duplicate) is found only by path.

### List filtering — `NoteFilter` and `FolderStore.summaries(matching:)`

- `NoteFilter` (see Public surface); the store resolves `folder` and calls the internal `matches(_ summary:, folderComponents:)` with the resolved components
- Filter tags (`--tag`, `#tag` in a query) compare as tags do: case-insensitive, canonical equivalence, no diacritic folding, so `#cafe` does not match `café` while the text word `cafe` does
- The folder is validated with `NotePath.validatedFolderComponents` (`invalidPath`), resolved with `canonicalComponents`, and checked with `checkFolder` (a symbolic link → `invalidPath`). A folder that does not exist gives an empty result, not an error
- A summary matches when its folder components start with the filter's (byte-exact, both spelled as on disk) and every filter tag is included by one of its tags
- `Tag.includes(_ other: Tag) -> Bool`: `other` equals `self`, or `other`'s lowercased name `hasPrefix` `self`'s lowercased name + `/` (a `String` comparison, so canonically equivalent spellings match; safe because a tag never has a combining mark right after `/`). `work` includes `work/clients`, `work/clients` does not include `work`, `work` does not include `workshop`
- Result order: effective `updated` newest first, then path ascending (deterministic ties)

### Search

- `SearchText.folded(_ text: some StringProtocol) -> String`: `lowercased()`, canonical decomposition (`decomposedStringWithCanonicalMapping`), drop scalars in the combining diacritical mark blocks (U+0300–036F, U+1AB0–1AFF, U+1DC0–1DFF, U+20D0–20FF, U+FE20–FE2F), then recompose (`precomposedStringWithCanonicalMapping`, as `Slug` already does). Lowercasing first lets marks that lowercasing itself produces (the dot of a lowercased `İ`) be dropped; composing last keeps the result NFC. Recomposing keeps Hangul syllables and voiced kana whole, so `하` does not match `한` and `か` does not match `が`. Marks outside the dropped blocks (Indic vowel signs, for example) are kept. No compatibility folding (`ﬁ` ≠ `fi`), and letters without a decomposition stay distinct (`ø` ≠ `o`, `đ` ≠ `d`, `ß` ≠ `ss`). `İstanbul` folds to `istanbul`
- Matching is a byte substring search on the UTF-8 views, `folded.utf8.firstRange(of: word.utf8)` (from the toolchain's `_StringProcessing`), not `String.firstRange(of:)`, which compares `Character`s; both sides are folded to the same normal form, so NFC and NFD spellings match
- `SearchQuery(_ text: String)`: words split on whitespace. A word starting with `#` that is a valid `Tag` is a tag filter; any other word, including `#` alone or `#a.b`, is a text word. Text words are stored folded and dropped when empty after folding (a word of combining marks only); a query with no words left matches every note that passes the filter
- `FolderStore.search(_ query: SearchQuery, filter: NoteFilter) async throws -> [SearchMatch]` (throws `StoreError` or `CancellationError`):
  - candidates = `summaries(matching:)` with the query's tags added to the filter's
  - without text words: every candidate matches, no file is read
  - otherwise, per candidate: `Task.checkCancellation()`; then the store's no-symlink contract is checked without listing folders (lstat only: `operations.checkFolder(path.folderComponents)` and `isNoteFile(path)`; `existingNotePath` is not used because canonicalising every path lists its folder once per note); then the file is read through the coordinator and decoded as UTF-8. A note matches when each word occurs in its folded title (`summary.title`, the title the result shows) or in its folded body; different words may match in different places
  - a file that is gone since the scan, is no longer a regular file (replaced by a symbolic link), or whose folder became a symbolic link (`invalidPath`) is left out of the results. A note whose read fails with `io` or that is not valid UTF-8 is matched on its title only, caught with an explicit `do`/`catch` and a comment, because one unreadable note must not fail the whole search
  - `SearchMatch { summary: NoteSummary; isTitleMatch: Bool; line: String? }`: `isTitleMatch` when every word occurs in the title (`false` for a query without text words); `line` is the first body line (via `LineIterator`, without its line break, as written) whose folded text contains any word, `nil` when none does
  - order: title matches first, then effective `updated` newest first, then path

### Doctor

- `FolderStore.diagnose() async throws -> DoctorReport` reports the index as last scanned, plus a walk for leftover temporary files
- `DoctorReport` (each list sorted, every note in at most one list, checked in this order):
  - `unreadableNotes: [NotePath]` — `isReadable == false`
  - `emptyNotes: [NotePath]` — the file has zero bytes (an interrupted create, D27); a note with frontmatter and an empty body is not empty
  - `invalidFrontmatter: [NotePath]`
  - `conflictNotes: [NotePath]` — valid frontmatter with a `conflict-of` key
  - `duplicateIDs: [DuplicateID]` — `DuplicateID { id: NoteID; owner: NotePath; duplicates: [NotePath] }`, from summaries with `isDuplicateID`. `owner` is a reference, not a listing: an owner that cannot be read right now also appears in `unreadableNotes`
  - `missingIDs: [NotePath]` — readable, non-empty, valid or absent frontmatter, no `id` in the file
  - `temporaryFiles: [URL]` — regular files named `.eminor-*.tmp` in folders the scanner walks (not in dot folders); the CLI prints them relative to the root. A write in progress from another process can show up here too; the spec says so, the fix never touches them
  - `isClean: Bool` — every list empty, `temporaryFiles` included, since a leftover from an interrupted case-only rename holds a note's text (D27)
- `NoteSummary` gains `isConflictNote` and `isEmptyFile`. `isEmptyFile` is passed through the private initialiser: `data.isEmpty` on the data path, `false` for unreadable files, and for `init(path:document:attributes:)` (which only sees documents the store just wrote, never empty since a save or create always writes frontmatter) a cheap `NoteDocument` check (no frontmatter, no BOM, empty raw body) rather than serialising the whole note on every scan; `NoteDocument` gains `isConflictNote` (valid frontmatter with a field named exactly `conflict-of`, value not interpreted); `Frontmatter` gains an internal `hasField(named:)` (byte-exact names)
- `FolderScanner` gains a listing of temporary files that uses the same walk as `scan()`

### ID fix — `FolderStore.assignID(_ path: NotePath) throws(StoreError) -> NoteID`

- Lives in `FolderStore.swift`. Loads the note (`notFound`, `invalidPath`, `invalidEncoding`, `io` as `load`). Invalid frontmatter → `frontmatterInvalid(path)`
- Computes the note's replaced paths as `save` does, then asks one private predicate shared with `preparedForSave`: would a save assign a new `id` (no `id`, or an `id` owned by another indexed path that is not among the replaced paths)? When not, its existing `id` is returned and nothing is written, so an owner, also one whose old path is still indexed after a rename, is never rewritten just to bump `updated` (D7)
- Otherwise it is written through the same path as `save` minus the "unchanged bytes" shortcut: `preparedForSave` gives it a new `id` (missing `created` is filled from the effective `created`, `updated` set), the replace runs only while the file still holds the loaded bytes (`conflict` otherwise), and the index is updated
- The CLI's `doctor --fix` calls it for `missingIDs` and every `duplicates` path; conflict, empty, unreadable and invalid notes are not in those lists, so they are never touched

### NoteDocument edits

- `appendToBody(_ text: String)`: appends `text` to `body`, with an LF first when the body is non-empty and does not end with a line break. Appending to an empty body adds no line break, and appending empty text is no change at all, so the note is not written (both recorded in `cli.md`). Line endings follow the existing body setter
- `updateTags(adding: [Tag], removing: [Tag]) throws(NoteEditError)`: current tags minus those equal to a removed tag (exact equality, not nested), then added tags not already present, in order; delegates to `setTags`, so an unchanged result is not a change and invalid frontmatter throws `frontmatterInvalid`

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): spec and decision updates, core code, tests, documentation
- **Post-Completion** (no checkboxes): Linux build check, follow-ups for Plan B

## Implementation Steps

### Task 1: Record planning decisions in the specs

**Files:**
- Modify: `docs/spec/cli.md`
- Modify: `docs/spec/file-format.md`
- Modify: `docs/decisions.md`

- [x] `cli.md` "Note refs": resolution order as in Technical Details (a full UUID without an owner falls back to a path); `.md` optional in path refs; path refs resolve case- and normalisation-insensitively; a ref that is not a valid path (`../x`, empty, absolute) fails with `invalid_argument`; a duplicate-ID note is reachable only by path
- [x] `cli.md` list and search: `--tag` includes nested tags; tag filters compare like tags (case only, no accent folding), text words are folded; `--folder` that does not exist lists nothing; ties ordered by path; several query words must all match, in any order, each in the title or the body; a `#word` that is not a valid tag is searched as text; folding rules (case, accents from canonical decomposition, no compatibility folding); first matching line = first body line containing any word; a note whose content cannot be read is matched by its title only
- [x] `cli.md` `note new`: no `$EDITOR`, body from stdin or empty; `note append` to an empty body adds no newline first, and appending empty text changes nothing; `note rm <ref>...` resolves every ref first and trashes nothing when one does not resolve, refs naming the same note trash it once; shell completion via `eminor --generate-completion-script <shell>`; remove the Open questions section
- [x] `cli.md` doctor: add unreadable notes, empty notes and leftover temporary files (possibly a write in progress); `--fix` assigns missing and duplicate IDs only and leaves those, invalid frontmatter and conflict notes alone
- [x] `file-format.md` Conflict notes: a note is a conflict note when its valid frontmatter has a `conflict-of` key; the value is not interpreted
- [x] `decisions.md`: D28 search matching (all words, core folding instead of `folding(options:locale:)`), D29 tag filters include nested tags
- [x] no code, so no tests in this task; re-read the changed sections against Technical Details for consistency

### Task 2: Search text folding

**Files:**
- Create: `Sources/EMinorCore/SearchText.swift`
- Create: `Tests/EMinorCoreTests/SearchTextTests.swift`

- [x] write parameterized tests for `folded`: case (`ÉCOLE` → `ecole`), NFC and NFD `café` → same bytes, `İstanbul` → `istanbul`, Vietnamese stacked marks, Devanagari `हिंदी` unchanged, Hangul `한` and kana `が` unchanged (recomposed), `ø`, `ß`, `ﬁ` unchanged apart from case
- [x] write tests for `contains(word:in:)` on folded text: substring at start, middle, end; no match; `đ` does not match `d`; `하` does not match `한`; `か` does not match `が`
- [x] implement `SearchText` (enum namespace, internal)
- [x] run tests - must pass before task 3

### Task 3: Tag inclusion and NoteFilter

**Files:**
- Modify: `Sources/EMinorCore/Tag.swift`
- Create: `Sources/EMinorCore/NoteFilter.swift`
- Modify: `Tests/EMinorCoreTests/TagTests.swift`
- Create: `Tests/EMinorCoreTests/NoteFilterTests.swift`

- [x] write parameterized tests for `Tag.includes`: equal (any case, NFC/NFD), nested one and two levels, NFC `café` includes NFD `café/x`, parent not included by child, `work` vs `workshop`, `work` vs `work-life`
- [x] write tests for `NoteFilter` matching a summary: root folder matches all, folder prefix on components (`work` matches `work/clients/a.md`, not `workshop/a.md`), all tags required, nested tags
- [x] implement `Tag.includes(_:)` and `NoteFilter` with an internal `matches(_ summary:folderComponents:)` that takes already-resolved folder components
- [x] run tests - must pass before task 4

### Task 4: NoteDocument edit helpers and conflict-note recognition

**Files:**
- Modify: `Sources/EMinorCore/NoteDocument.swift`
- Modify: `Sources/EMinorCore/Frontmatter.swift`
- Modify: `Sources/EMinorCore/NoteEditError.swift`
- Modify: `Tests/EMinorCoreTests/NoteDocumentTests.swift`
- Modify: `Tests/EMinorCoreTests/FrontmatterParserTests.swift`
- Create: `Tests/EMinorCoreTests/NoteEditErrorTests.swift`

- [x] write tests for `appendToBody`: body ending with LF, without LF, empty body, CRLF file keeps CRLF (byte-exact serialisation), text with its own trailing newline, empty text leaves the bytes unchanged
- [x] write tests for `updateTags`: add new, add existing in another case (no change, bytes unchanged), remove present, remove absent, remove parent leaves nested tag, add and remove together, no frontmatter, invalid frontmatter throws and leaves bytes unchanged
- [x] write tests for `isConflictNote`: `conflict-of` present (with and without value), absent, `Conflict-of` (not matched), invalid frontmatter → `false`; `Frontmatter.hasField(named:)` byte-exact
- [x] write a test for `NoteEditError.code` → `frontmatter_invalid`
- [x] implement `appendToBody`, `updateTags(adding:removing:)`, `isConflictNote`, `Frontmatter.hasField(named:)`, `NoteEditError.code`
- [x] run tests - must pass before task 5

### Task 5: NoteSummary flags for doctor

**Files:**
- Modify: `Sources/EMinorCore/NoteSummary.swift`
- Modify: `Tests/EMinorCoreTests/NoteSummaryTests.swift`
- Modify: `Sources/EMinorCore/NoteDocument.swift` (internal `isEmptyText` for the document path)

- [x] write tests: zero-byte file → `isEmptyFile`; a file with only whitespace, and frontmatter with an empty body, are not empty; conflict note → `isConflictNote`; unreadable and invalid-UTF-8 files → both `false`
- [x] add `isEmptyFile` and `isConflictNote` as in Technical Details
- [x] run tests - must pass before task 6

### Task 6: StoreError cases and ref resolution

**Files:**
- Modify: `Sources/EMinorCore/StoreError.swift`
- Modify: `Sources/EMinorCore/NoteID.swift`
- Modify: `Sources/EMinorCore/NotePath.swift`
- Modify: `Sources/EMinorCore/FolderStore.swift` (helpers become `internal`)
- Create: `Sources/EMinorCore/FolderStore+Resolve.swift`
- Modify: `Tests/EMinorCoreTests/StoreErrorTests.swift`
- Modify: `Tests/EMinorCoreTests/NoteIDTests.swift`
- Modify: `Tests/EMinorCoreTests/NotePathTests.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreResolveTests.swift`

- [x] write tests for the new codes: `unknownRef` → `not_found`, `ambiguousRef` → `ambiguous`, `frontmatterInvalid` → `frontmatter_invalid`
- [x] write tests for `NoteID.isSuffix` (agrees with `matches(suffix:)`: ≥4 hex, dashes ignored, any case) and `NotePath(withOptionalExtension:)` (`a`, `a.md`, `a.MD`, `work/a`, invalid input)
- [x] write resolve tests for success: full UUID (lower and upper case), 8-char short ID, 4-char suffix, suffix with dashes, path with `.md`, `.MD` and without, path in another case (APFS only) and NFD spelling, path `4a77` existing beats the suffix `4a77`, full UUID without an owner finds a file named `<uuid>.md` whose own `id` differs, full UUID owned by an unreadable note, path ref before `scan()`
- [x] for "full UUID owned by an unreadable note": scan while readable, `chmod 000`, `refresh`, then resolve; guarded by `@Test(.enabled(if: getuid() != 0))` (a note unreadable on its first listing has no `id`)
- [x] write resolve tests for failure: unknown full UUID, suffix with no match, ambiguous suffix (candidates sorted), 3 hex chars → `unknownRef`, missing path → `unknownRef`, suffix ref before `scan()` → `unknownRef`, duplicate-ID note not found by suffix but found by path, `../x` and empty ref → `invalidPath`, path under a symlinked folder → `invalidPath`
- [x] add the `StoreError` cases and helpers, implement `resolve(_:)` as in Technical Details
- [x] run tests - must pass before task 7

### Task 7: Filtered listing

**Files:**
- Create: `Sources/EMinorCore/FolderStore+List.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreListTests.swift`

- [x] write tests: no filter returns all, newest `updated` first, ties by path; folder filter includes subfolders; folder given in another case resolves (APFS); missing folder → empty; `../x` → `invalidPath`; symlinked folder → `invalidPath`; tag filter with nested tags; folder and tags combined
- [x] implement `summaries(matching:)`
- [x] run tests - must pass before task 8

### Task 8: Search

**Files:**
- Create: `Sources/EMinorCore/SearchQuery.swift`
- Create: `Sources/EMinorCore/SearchMatch.swift`
- Create: `Sources/EMinorCore/FolderStore+Search.swift` (search filters through `summaries(matching:)`)
- Create: `Tests/EMinorCoreTests/SearchQueryTests.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreSearchTests.swift`

- [x] write parameterized tests for `SearchQuery`: words, `#tag` words, `#` alone and `#a.b` as text, extra whitespace, empty query, folding of words, a word of combining marks only is dropped
- [x] write store tests for matching: all words required, any order, title-or-body per word (one word only in a filename-derived title, the other only in the body), accent- and case-insensitive (NFD file vs NFC query), `#cafe` does not match tag `café`, frontmatter text not searched, tag-only query reads no file (`RecordingFileAccess` shows no reads), query tags combined with filter tags
  - ⚠️ a title is taken from the filename only when the body has no text, so that case cannot exist; covered instead by one word in a body-derived title and the other only in a later body line, plus a separate filename-derived title match
- [x] write store tests for results: title matches ranked first, then newest `updated`, then path; `line` is the first body line containing any word, as written; `line` from a CRLF file has no CR; `line` nil for a title-only match; `isTitleMatch` false for a tag-only query; reads go through the coordinator
- [x] write store tests for failure paths: unreadable (`chmod 000` after the scan, `@Test(.enabled(if: getuid() != 0))`) and invalid-UTF-8 notes matched by title only and not failing the search; a note deleted after the scan, a note replaced by a symbolic link after the scan, and a note whose folder was replaced by a symbolic link are not in the results and nothing outside the root is read; cancellation throws `CancellationError` (the test cancels its own `Task` before calling `search`, so there is no race)
- [x] implement `SearchQuery`, `SearchMatch` and `search(_:filter:)`
- [x] run tests - must pass before task 9

### Task 9: Doctor report

**Files:**
- Create: `Sources/EMinorCore/DoctorReport.swift`, `Sources/EMinorCore/DuplicateID.swift`
- Modify: `Sources/EMinorCore/FolderScanner.swift`
- Create: `Sources/EMinorCore/FolderStore+Doctor.swift`
- Modify: `Tests/EMinorCoreTests/FolderScannerTests.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreDoctorTests.swift`

- [x] extract the scanner's walk so `scan()` and the temporary-file listing can share it (refactor commit, existing scanner tests unchanged and passing)
- [x] write scanner tests for temporary files: `.eminor-x.tmp` in the root and a subfolder found; inside `.trash` or `.git` not found; `.eminor-x.md`, `eminor-x.tmp` and a symlink named `.eminor-x.tmp` not found
- [x] write doctor tests: a clean folder is `isClean`; a leftover temporary file alone makes it not clean; one fixture per category (unreadable via `chmod 000`, root-guarded); an unreadable owner is listed as unreadable and still named as its group's `owner`; a note fitting several categories appears only in the first (an empty file is empty, not missing-ID; an invalid conflict note is invalid); duplicate group lists the owner and every duplicate; lists sorted
- [x] implement the temporary-file listing, `DoctorReport`, `DuplicateID` and `diagnose()`
- [x] run tests - must pass before task 10

### Task 10: ID fix

**Files:**
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Create: `Tests/EMinorCoreTests/FolderStoreAssignIDTests.swift`

- [x] extract the write half of `save` and the "would a save assign a new `id`" predicate of `preparedForSave` into helpers used by `save` and `assignID` (refactor commit, existing save tests unchanged and passing)
- [x] write tests: a note without `id` gets a UUIDv7 from the clock and the seeded generator, `created` from its effective `created`, body bytes unchanged; a duplicate gets a new `id` and the owner keeps its own; an owner is returned unchanged and not written (`RecordingFileAccess` shows no write); an owner renamed by another app while its old path is still indexed is not written; afterwards `diagnose()` reports both lists empty
- [x] write failure tests: invalid frontmatter → `frontmatterInvalid`, file untouched; invalid UTF-8 → `invalidEncoding`; folder replaced by a symbolic link → `invalidPath`; file changed on disk after loading (coordinator hook) → `conflict`, nothing written; missing file → `notFound`
- [x] implement `assignID(_:)`
- [x] run tests - must pass before task 11

### Task 11: Verify acceptance criteria

- [x] verify every item in Overview and Technical Details is implemented or listed as out of scope
- [x] verify every rule added to `docs/spec/cli.md` in Task 1 that this plan implements has a test (`note rm`, `note new` and completion belong to Plan B)
- [x] verify every new public symbol matches the Public surface section, has `///` contract docs, and every type crossing the actor is `Sendable`
- [x] check that no Darwin-only API entered `EMinorCore` (`rg` for `NSFileCoordinator`, `NSFileVersion`, `NSMetadataQuery`, `CryptoKit`, `Combine`, `folding(`, `os.Logger`, `Date()`, `Date.now`, `DateFormatter`)
- [x] run full test suite: `swift test`
- [x] run `swift build` and `swift format lint --strict --recursive Sources Tests`

### Task 12: [Final] Update documentation

- [x] `docs/architecture.md`: Folder store section gains ref resolution, filtering, search and doctor; note that search reads every candidate file and has no index yet
- [x] `docs/README.md` and `AGENTS.md`: update if the status or conventions changed (search folding goes through `SearchText`, not Foundation folding)
- [x] move this plan to docs/plans/completed/ (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- Linux build and `swift test` in a Swift 6.2 Linux container, in particular `decomposedStringWithCanonicalMapping` on swift-corelibs-foundation
- Search speed on a real notes folder with a few thousand notes, to decide whether the app's switcher needs a body index

**Plan B (CLI targets) picks up:**
- `EMinorCLIKit` and `eminor` targets with `swift-argument-parser`; minimal `EMinorCoreApple` with an `NSFileCoordinator`-backed `FileAccessCoordinating`
- notes root resolution (`--dir`, `EMINOR_DIR`, `notesDir`), text and JSON output, exit codes, `config` commands
- CLI-side behaviour: `note new --title` heading, `--limit`, `folder list` counts, `note rm` resolving every ref first and trashing each note once, `note mv --to` through `NotePath(withOptionalExtension:)`, `doctor --fix` loop calling `assignID` and reporting per-note failures, mapping `NoteEditError.code`
