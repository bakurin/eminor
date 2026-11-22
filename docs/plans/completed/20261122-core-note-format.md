# EMinorCore: package skeleton and in-memory note format

## Overview

- First code in the repository: the `EMinorCore` Swift package and an in-memory implementation of `docs/spec/file-format.md`
- Turns note file text into a structured document (frontmatter entries, metadata, body, title) and back, without touching the disk
- Everything later (folder store, CLI, app) builds on these types, so round-trip correctness is the priority: an unmodified note must serialise to exactly the bytes it was read from (mixed line endings, BOM and Unicode normalisation included), and reading what was written must give back the same body and metadata
- Out of scope:
  - spec sections Notes root, Effective values, Duplicate IDs, Filenames collision checks against the disk, Writing files, Trash, Conflict notes, Versioning (`format: 2` handling)
  - file I/O, folder scanning, index, wall clock, `swift-markdown`, `EMinorCoreApple`, CLI, app

## Context (from discovery)

- Repository contains only docs (`AGENTS.md`, `docs/`), `.swift-format` and `.gitignore`; no `Package.swift` yet
- Spec: `docs/spec/file-format.md`. Decisions: D4, D5, D7, D9, D19–D24 in `docs/decisions.md`
- Conventions: `AGENTS.md` (Swift 6 strict concurrency, Foundation-only core that builds on Linux, no `Date.now` in the core, no force unwraps, Swift Testing, hand-written fakes, `swift format` lint)
- Toolchain: Swift 6.4.2, Xcode 27.2. No package dependencies are needed for this slice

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

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as parameterized tests (`@Test(arguments:)`); `@testable import EMinorCore` for internals (tests run in debug; `swift test -c release` is not supported)
- **Byte-exact assertions:** Swift `String ==` treats canonically equivalent strings as equal (`"caf\u{E9}" == "cafe\u{301}"` is `true`). Every assertion on string output where bytes or normalisation matter goes through one helper, `expectSameBytes(_:_:sourceLocation:)`, which compares `Array(a.utf8)` with `Array(b.utf8)` and reports failures at the call site. This covers round trips, serialisation, `body`, slugs, collision keys and `Tag.name`
- Randomness comes from an injected `RandomNumberGenerator` (seeded fake in tests); the current time is passed in as a `Date`
- Time zones in tests use `TimeZone(secondsFromGMT:)`, never identifiers (Linux may lack tzdata)
- Spec examples are used verbatim as test cases
- No e2e tests: there is no UI in this slice

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- **Value types only.** Every type in this slice is a struct or enum with no I/O, so it is easy to test and safe to share across actors later
- **Raw lines are the source of truth (D19, D20).** Text is split once into lines that keep their own terminators (`\n`, `\r\n`, or none for the last line). Frontmatter entries hold their raw lines; the separator line after the closing delimiter is owned by the frontmatter; the body is kept as raw text until it is assigned. Serialising concatenates raw bytes for everything unchanged, so byte-exact round trips hold for any input
- **Edits touch only what changed.** Setters compare with the current value and do nothing on equality; a changed known key rewrites only its own entry; empty known keys are filled in place; missing ones are inserted at their canonical position. New and rewritten lines, and an assigned body, use the file's detected line-ending style
- **Lenient reading (D22).** Obsidian-style property names, scalar tags, relaxed timestamps, YAML empty values, trailing comments and duplicate tags are accepted, and kept verbatim until changed
- **Invalid frontmatter is opaque.** If parsing fails, the block is kept as raw text, metadata reads as empty, and metadata edits throw; body edits still work and the block is written back unchanged

## Technical Details

### Module layout

```
Package.swift                          tools 6.2, macOS 26 / iOS 26, warnings as errors on both targets, no dependencies
Sources/EMinorCore/
  NoteID.swift                         UUID wrapper: v7 generation, parsing, shortID, suffix matching
  Tag.swift                            validated tag, lowercased identity, TagError
  CharacterClass.swift                 letter/number classification shared by Tag and Slug (D24 + emoji exclusions)
  Slug.swift                           filename slug rules, collision candidates and keys
  Line.swift                           Line type, byte-level splitter keeping terminators, LineEnding
  Timestamp.swift                      lenient RFC 3339 reader, canonical writer
  Frontmatter.swift                    entries model, parser, setters, serialiser
  FrontmatterValue.swift               known-key value lexing: comments, quotes, flow items, tag words
  FrontmatterError.swift               detailed parse errors
  NoteMetadata.swift                   read model of the known frontmatter values
  NoteEditError.swift                  metadata edit errors (`frontmatter_invalid`)
  NoteDocument.swift                   document state, body, title, metadata, tag edits, prepareForSave
Tests/EMinorCoreTests/                 one test file per source file, plus TestSupport.swift (expectSameBytes, seeded RNG)
```

### Public surface (shape, not final signatures)

Public types are marked `Sendable` explicitly (Swift does not infer it for public types); errors and state enums are `Equatable` so tests can use `#expect(throws:)` and `==`.

```swift
public struct NoteID: Hashable, Sendable, CustomStringConvertible {
    public init?(_ string: String)                                   // any UUID version, either case
    public static func makeV7(at: Date, using: inout some RandomNumberGenerator) -> NoteID
    public var description: String                                   // lowercase, set explicitly (UUID.description is uppercase)
    public var shortID: String                                       // last 8 hex chars
    public func matches(suffix: String) -> Bool                      // ≥4 hex chars, dashes ignored, case-insensitive
}

public enum TagError: Error, Equatable, Sendable { case empty, invalidCharacter(Character) }

public struct Tag: Hashable, Sendable {                              // equality and hash on name.lowercased()
    public init(_ raw: String) throws(TagError)                      // strips one leading "#"
    public let name: String                                          // as written
}

public enum Slug {
    public static func make(title: String, createdAt: Date, timeZone: TimeZone) -> String
    public static func candidates(for slug: String) -> some Sequence<String>   // lazy: slug, slug-2, slug-3, ...
    public static func collisionKey(_ filename: String) -> String              // NFC + lowercased
}

public struct NoteMetadata: Sendable, Equatable {                    // read model; == compares tags case-insensitively
    public let id: NoteID?, created: Date?, updated: Date?, tags: [Tag]        // tags de-duplicated, first spelling wins
}

public struct NoteDocument: Sendable {
    public enum FrontmatterState: Sendable, Equatable { case absent, valid, invalid(FrontmatterError) }
    public init(text: String)                                        // never throws
    public var frontmatterState: FrontmatterState { get }
    public var metadata: NoteMetadata { get }                        // empty unless valid
    public var body: String { get set }                              // CRLF shown as LF; setter writes the file's line-ending style, no-op when bytes equal the body as given or LF-normalised
    public func title(fallback: String) -> String
    public mutating func setTags(_ tags: [Tag]) throws(NoteEditError)                 // de-duplicates, keeps first spelling
    public mutating func prepareForSave(now: Date, created: Date?,
                                        random: inout some RandomNumberGenerator) throws(NoteEditError)
    public func serialized() -> String
}

public enum NoteEditError: Error, Equatable, Sendable { case frontmatterInvalid }   // maps to `frontmatter_invalid`
public enum FrontmatterError: Error, Equatable, Sendable { ... }                   // detailed: key, line, reason
```

`Frontmatter`, its `Entry` enum (with `private(set)` entries), `Line` and the splitter stay `internal`. A wall clock is not needed yet: the store slice will own the clock and pass `now` in.

### Rules worth calling out

- **Line splitting** is implemented once, over `utf8`, keeping each line's terminator. Only `\n` and `\r\n` end a line; a lone `\r` is content. `split(separator:)` (drops empty lines by default) and `components(separatedBy:)` (Foundation-specific CRLF behaviour) are not used for lines anywhere. `\r\n` is a single `Character` in Swift, another reason to work on bytes
- **Blank** = empty or only spaces and tabs. Whitespace-only lines are blank, never "indented"
- **Line-ending style** = the terminator of the first line; `\n` when the text has no line break. Used for new or rewritten frontmatter lines and for an assigned body
- **BOM** is detected and stored separately; frontmatter detection starts after it; serialisation writes it back first
- **Frontmatter detection:** a first line exactly `---`, a closing line exactly `---` (may lack a terminator at EOF), and the first non-blank, non-comment line inside must be a key line; otherwise the whole text is body. A block without key lines is frontmatter only when all its lines are blank
- **Separator:** at most one blank line directly after the closing delimiter belongs to the frontmatter; `body` starts after it. A new block always gets one separator
- **Delimiter at EOF:** if the closing line has no terminator and a non-empty body is serialised, the file's line ending is emitted first, so `---` never merges with the body
- **Key lines:** non-indented `<name>:` with `<name>` non-empty, without `:`, not starting with `#`, `-`, `'`, `"`, `[`, `{`. Known keys match exactly and case-sensitively. Any repeated name makes the block invalid
- **Entries:** a field is a key line plus following lines that are indented (space or tab) or start with `- `; blank lines belong to the field when such a line follows them. Remaining blank and `#` lines are trivia. An indented or `- ` line before the first key, or a stray non-indented line, makes the block invalid
- **Values** are parsed for known keys only (`id`, `created`, `updated`, `tags`); unknown keys are raw lines, never interpreted. For known keys: a trailing ` #` comment outside quotes is ignored; `""`, `''`, `~`, `null` (and `[]` for tags) are empty; a multi-line `tags` flow list is invalid
- **Empty known keys** count as missing; setters rewrite that entry in place instead of inserting a duplicate
- **Tags input forms:** flow list, block list, or a scalar split on commas and whitespace. Quoted items are unquoted. Duplicates are tolerated on read (first spelling wins in `metadata`; raw bytes untouched)
- **Timestamps** are read with a small hand-written RFC 3339 reader accepting every D22 combination (`T`/`t`/space separator, optional seconds and fractions, `Z`/`z`/offset/none, date only) and written as `yyyy-MM-ddTHH:mm:ssZ` in UTC, truncated to seconds. No `DateFormatter`, whose Linux behaviour differs
- **Setters are no-ops on equal values.** For `tags`: the same names, same spelling, same order. For `body`: equal UTF-8 bytes (not `String ==`)
- **Rewriting a `tags` entry** drops comments that were inside it (spec exception)
- **Canonical insertion:** order `id`, `created`, `updated`, `tags`; a missing key goes right after the last present key that precedes it, otherwise at the top of the block
- **New block** (file without frontmatter): `---`, known keys, `---`, separator, then the body; inserted after the BOM; uses the file's line-ending style
- **`prepareForSave(now:created:random:)`** is called by callers only for real modifications (D7). `now` is truncated to seconds and used for `updated` and the v7 timestamp of a new `id`; when `created` is missing it is set from the `created` argument (the store passes the effective created), falling back to `now`. Throws `.frontmatterInvalid` for invalid frontmatter; the caller can still save via `serialized()`, which leaves the block untouched
- **Title:** first body line that is non-empty after stripping leading `#` and whitespace; otherwise the fallback
- **Characters (D24):** `CharacterClass` classifies Swift `Character`s with `isLetter` / `isNumber`, and rejects any character containing U+FE0F, U+20E3, U+200D or a scalar with `properties.isEmojiPresentation`. NFC via `precomposedStringWithCanonicalMapping`, case via `lowercased()` (not full case folding)

## What Goes Where

- **Implementation Steps**: package, types and tests in this repository, spec touch-ups if implementation reveals gaps
- **Post-Completion**: Linux build check, which needs a container runtime that is not installed yet

## Implementation Steps

### Task 1: Package skeleton and NoteID

**Files:**
- Create: `Package.swift`
- Create: `Sources/EMinorCore/NoteID.swift`
- Create: `Tests/EMinorCoreTests/TestSupport.swift`
- Create: `Tests/EMinorCoreTests/NoteIDTests.swift`

- [x] create `Package.swift`: tools version 6.2, `EMinorCore` library and `EMinorCoreTests` test target, platforms `.macOS(.v26)` and `.iOS(.v26)`, `.treatAllWarnings(as: .error)` in the `swiftSettings` of both targets, no dependencies
- [x] create `TestSupport.swift` with `expectSameBytes(_:_:sourceLocation: SourceLocation = #_sourceLocation)` and a seeded `RandomNumberGenerator`
- [x] write tests for `makeV7`: version nibble 7, RFC variant bits, first 48 bits equal the millisecond timestamp, IDs from one seeded generator differ, lowercase canonical description
- [x] write tests for parsing (v4 and v7, upper and lower case accepted; wrong length, non-hex, missing dashes rejected), `shortID`, and `matches(suffix:)` (≥4 hex chars, dashes ignored, case-insensitive; shorter or non-hex rejected)
- [x] implement `NoteID`; verify `swift build`, `swift test` and `swift format lint --strict --recursive Sources Tests` pass
- [x] run tests - must pass before task 2

### Task 2: Character classes and Tag

**Files:**
- Create: `Sources/EMinorCore/CharacterClass.swift`
- Create: `Sources/EMinorCore/Tag.swift`
- Create: `Tests/EMinorCoreTests/CharacterClassTests.swift`
- Create: `Tests/EMinorCoreTests/TagTests.swift`

- [x] write parameterized tests for `CharacterClass`: letters and numbers in Latin, NFD `é`, Devanagari, `½`; not letters or numbers: space, punctuation, `👍`, keycap `1️⃣`, `a` + ZWJ
- [x] write parameterized tests for valid tags: plain, leading `#` stripped, `/` hierarchy, `_` and `-`, NFD `café`, `हिंदी`; `name` checked with `expectSameBytes`
- [x] write parameterized tests for invalid tags: empty, `#` only, spaces, punctuation, `👍`, `1️⃣`; each throws the matching `TagError`
- [x] write tests for identity: `Work` equals `work` with equal hashes, `name` keeps the original spelling, `İstanbul` does not equal `istanbul`, `Straße` does not equal `STRASSE`
- [x] implement `CharacterClass` and `Tag`
- [x] run tests - must pass before task 3

### Task 3: Slug

**Files:**
- Create: `Sources/EMinorCore/Slug.swift`
- Create: `Tests/EMinorCoreTests/SlugTests.swift`

- [x] write parameterized tests for `Slug.make` with `expectSameBytes`, covering every spec rule: NFD input produces NFC output, lowercase, non-letters to `-` (emoji and `1️⃣` → `-`, combining marks kept), merged and trimmed dashes, 80-byte cut on a character boundary with multi-byte input, trailing `-` after the cut trimmed, timestamp fallback in a fixed-offset time zone, reserved names get `-note`
- [x] write tests for `Slug.candidates` (`x`, `x-2`, `x-3`, … taken lazily with `prefix`) and `collisionKey` (NFC/NFD and case variants produce byte-identical keys)
- [x] implement `Slug` (candidates as a lazy sequence, e.g. built from `(2...).lazy.map`)
- [x] run tests - must pass before task 4

### Task 4: Line splitting, timestamps and frontmatter parser

**Files:**
- Create: `Sources/EMinorCore/Line.swift`
- Create: `Sources/EMinorCore/Timestamp.swift`
- Create: `Sources/EMinorCore/Frontmatter.swift`
- Create: `Sources/EMinorCore/FrontmatterError.swift`
- Create: `Tests/EMinorCoreTests/LineTests.swift`
- Create: `Tests/EMinorCoreTests/TimestampTests.swift`
- Create: `Tests/EMinorCoreTests/FrontmatterParserTests.swift`
- ➕ Create: `Sources/EMinorCore/FrontmatterValue.swift` (comment stripping, unquoting, flow items and tag words for known keys)
- ➕ Create: `Tests/EMinorCoreTests/FrontmatterValueTests.swift`

- [x] write tests for the splitter: LF, CRLF, mixed, empty lines kept, no trailing newline, trailing newline, lone `\r` kept as content; joining the lines reproduces the input bytes; style detection from the first terminator; blank detection (spaces and tabs only)
- [x] write parameterized tests for `Timestamp` reading every combination: `T`/`t`/space × minutes/seconds/fractions × `Z`/`z`/`+02:00`/no offset, plus date only; invalid strings rejected; writer output truncated to seconds with `Z`
- [x] write parameterized tests for valid blocks: scalars, quoted scalars, flow and block lists for `tags`, scalar `tags` with commas and spaces, duplicate tags (first spelling wins), empty known values (nothing, `""`, `''`, `~`, `null`, `[]`), trailing comments on known keys, comments, blank and whitespace-only lines, unknown keys with nested content, Obsidian names (`Date created:`, `título:`), `Tags:` treated as unknown, block scalar with a blank line inside, indented comment inside a `tags` block list, tab indentation, closing `---` at EOF without newline
- [x] write parameterized tests for non-frontmatter: `--- ` with trailing space, unclosed `---`, `---\nSome text\n---` (first line not a key)
- [x] write parameterized tests for invalid blocks: bad UUID, bad timestamp, invalid tag, duplicate known key, duplicate unknown key, stray non-indented line, indented line before the first key, `- item` before the first key, multi-line `tags` flow list; each yields the matching `FrontmatterError` (an indented non-comment line or a `- item` before the first key makes the block not frontmatter under the detection rule, so they are tested as non-frontmatter; `valueBeforeFirstKey` is tested with an indented comment)
- [x] implement `Line`, `Timestamp`, the entry model and the parser (values parsed for known keys only)
- [x] run tests - must pass before task 5

### Task 5: Frontmatter editing and serialisation

**Files:**
- Modify: `Sources/EMinorCore/Frontmatter.swift`
- Create: `Tests/EMinorCoreTests/FrontmatterWriterTests.swift`
- ➕ Modify: `Sources/EMinorCore/Timestamp.swift` and `Tests/EMinorCoreTests/TimestampTests.swift` (`Timestamp.truncated`, shared by the setters and `prepareForSave`)

- [x] write round-trip tests with `expectSameBytes`: every valid fixture from task 4, plus mixed line endings and NFD text in an unknown key's value
- [x] write tests for in-place edits: changing `updated` rewrites only that line; changing `tags` from a block list yields a flow list in the same position and drops comments inside it; clearing tags removes the entry; comments and unknown keys elsewhere untouched; rewritten lines use the file's style in a CRLF block
- [x] write tests for no-op and empty keys: setting the same tags on a block list leaves the bytes unchanged; a case-only tag change is a change; empty `id:`, `id: ""`, `id: ~` and `created:` are filled in place without a duplicate; empty `tags:` and `tags: []` are replaced in place
- [x] write tests for insertion order: missing `id`, `created`, `updated`, `tags` inserted after the last preceding known key or at the top, for several starting layouts
- [x] implement the setters and the serialiser
- [x] run tests - must pass before task 6

### Task 6: NoteDocument

**Files:**
- Create: `Sources/EMinorCore/NoteDocument.swift`
- Create: `Tests/EMinorCoreTests/NoteDocumentTests.swift`
- ➕ Create: `Sources/EMinorCore/NoteMetadata.swift` and `Sources/EMinorCore/NoteEditError.swift` (one primary type per file)
- ➕ Create: `Tests/EMinorCoreTests/NoteMetadataTests.swift`
- ➕ Modify: `Sources/EMinorCore/Frontmatter.swift` (`Frontmatter.makeEmpty(lineEnding:)` for a new block)

- [x] write round-trip tests with `expectSameBytes`: LF, CRLF and mixed files, with and without frontmatter, with BOM, unclosed `---`, empty file, empty block `---\n---\n`, block with and without separator line, invalid frontmatter, NFD body
- [x] write tests for `body` and `title(fallback:)`: separator not part of `body`; CRLF shown as LF; `doc.body = doc.body` leaves serialisation byte-identical for CRLF, mixed and lone-CR files; assigning NFD text over NFC is a change; assigned body serialised in the file's style; title skips blank and `#`-only lines and falls back
- [x] write tests for the delimiter at EOF: `---\nid: …\n---` without trailing newline, set `body = "x"`, reparse, metadata intact and body is `x`
- [x] write tests for `prepareForSave` and `setTags`: no frontmatter gets a new block after the BOM and in CRLF for CRLF files; existing `id` and `created` kept; missing `created` taken from the argument, else from `now`; sub-second `now` truncated and shared by `updated` and the v7 timestamp; `setTags` de-duplicates keeping the first spelling; `setTags` then `prepareForSave` and the reverse order on a note without frontmatter both give the canonical key order and one separator; invalid frontmatter throws `.frontmatterInvalid` and serialises the block unchanged
- [x] write the stability property test over all fixtures: after `prepareForSave` and `setTags`, `NoteDocument(text: doc.serialized())` has byte-identical `body` and equal `metadata`
- [x] implement `NoteDocument`, `NoteMetadata` and `NoteEditError`
- [x] run tests - must pass before task 7

### Task 7: Verify acceptance criteria

**Files:**
- ➕ Modify: `Tests/EMinorCoreTests/FrontmatterParserTests.swift` (key-line rejection cases, tab after the colon)
- ➕ Modify: `Tests/EMinorCoreTests/FrontmatterWriterTests.swift` (case variants of known keys left untouched by setters)

- [x] verify every in-scope rule of `docs/spec/file-format.md` (sections Note file, Frontmatter, Known keys, Writing frontmatter, Identity except Duplicate IDs, Title, Tags, Filenames slug rules and naming helpers) is covered by a test
- [x] verify `EMinorCore` imports only Foundation and list the Foundation APIs used (expected: `UUID`, `Date`, `TimeZone`, `Calendar` if needed, `precomposedStringWithCanonicalMapping`) for the Linux check
- [x] run full test suite: `swift test`
- [x] run `swift format lint --strict --recursive Sources Tests`
- [x] confirm `swift build` passes with warnings treated as errors

**Foundation APIs used by `EMinorCore`** (every source file imports only `Foundation`; everything else is the standard library):
- `UUID`: `init(uuidString:)` (after a hand-written shape check), `init(uuid:)`, `uuid`, `uuidString` (`NoteID`)
- `Date` / `TimeInterval`: `init(timeIntervalSince1970:)`, `timeIntervalSince1970` (`Timestamp`, `Slug`, `NoteID`, `Frontmatter`, `NoteDocument`, `NoteMetadata`)
- `TimeZone`: passed in by the caller and assigned to `Calendar.timeZone` (`Slug`); tests create it only with `TimeZone(secondsFromGMT:)`
- `Calendar(identifier: .gregorian)`, `Calendar.timeZone`, `Calendar.dateComponents(_:from:)` / `DateComponents` (`Slug` timestamp fallback only; `Timestamp` does its own calendar arithmetic)
- `String.precomposedStringWithCanonicalMapping` (`Slug.make`, `Slug.collisionKey`)
- Not used: `DateFormatter`, `ISO8601DateFormatter`, `components(separatedBy:)`, `NSString` bridging, `Date()` / `Date.now`, `Locale`. Case mapping (`lowercased()`), `Character.isLetter` / `isNumber`, `Unicode.Scalar.Properties.isEmojiPresentation`, `replacing(_:with:)` and `RandomNumberGenerator` come from the standard library

### Task 8: [Final] Update documentation

- [x] create `README.md`: what E Minor is, current status, how to build and test the package
- [x] update `docs/spec/file-format.md` if implementation revealed gaps or ambiguities
- [x] update `AGENTS.md` with patterns established here (`expectSameBytes` for string output, the line splitter as the only way to handle lines, `CharacterClass` for letter/number checks, `now` passed in rather than read in the core)
- [x] move this plan to `docs/plans/completed/` (handled by orchestrator)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- Build and test `EMinorCore` on Linux (`swift build && swift test` in a Swift 6 Linux container) once Docker, OrbStack or Apple's `container` tool is installed, using the Foundation API list from task 7
- Try real notes from an Obsidian vault or the iCloud folder once the folder store exists, to confirm round trips on real-world files

**Notes for the folder-store slice:**
- Decode file bytes with `String(validating: data, as: UTF8.self)`: it keeps a BOM and returns `nil` for invalid UTF-8. `String(data:encoding: .utf8)` strips the BOM on Darwin, and `String(decoding:as:)` silently replaces invalid bytes
- The store owns the wall clock and the effective `created`, and passes both to `prepareForSave`
- Call `prepareForSave` before every write of a modified note, so every save sets `updated` and gives a new note its `id`. `serialized()` keeps the body safe without it: on a note without frontmatter, a body that would read back as frontmatter or a byte-order mark is written after an empty block
