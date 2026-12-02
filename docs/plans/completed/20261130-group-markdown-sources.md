# Group markdown sources in EMinorCore

## Overview

- Move the markdown styling and code highlighting files of `EMinorCore` into a `Sources/EMinorCore/Markdown/` subfolder, and their tests into `Tests/EMinorCoreTests/Markdown/`
- Lift the styler's parse preparation (parse bytes, nesting limit, large-stack thread) into a shared internal helper, so the preview renderer can use the same path without touching the styler's internals
- Makes the boundary between the note model (file format, store, index, search, config, protocol) and markdown understanding visible in the tree. No API, module or behaviour changes
- Prepares the preview mode (`20261130-preview-mode.md`), whose renderer is added in the same folder
- Moving styling out of the core into `EMinorAppCore` was considered and rejected (D56): `EMinorAppCore` is macOS-only, so a future iOS frontend could not reuse it, and the core already knows nothing about drawing

## Context (from discovery)

- `swift-markdown` is imported only by the styling files (`MarkdownStyler*.swift`) and `MarkdownParserCharacterizationTests`
- Files that make up styling and highlighting, all in `Sources/EMinorCore/`:
  - `MarkdownStyler.swift`, `MarkdownStyler+Blocks.swift`, `MarkdownStyler+CodeBlocks.swift`, `MarkdownStyler+Depth.swift`, `MarkdownStyler+Inlines.swift`, `MarkdownStyler+LargeStack.swift`
  - `MarkdownStyling.swift`, `StyleRun.swift`, `StyleRuns.swift`, `SpanKinds.swift`, `LinkSpan.swift`, `TaskCheckbox.swift`, `TextEdit.swift`
  - `CodeHighlighter.swift`, `CodeLanguage.swift`
- Stay at the top level, because the note model uses them too: `Line.swift` (`LineIterator`: frontmatter, titles, search), `CharacterClass.swift` (tags, slugs, setting values), `TextOffsets.swift` (the one offset helper AGENTS.md requires everywhere)
- Tests in `Tests/EMinorCoreTests/`: `MarkdownStylerBlockTests.swift`, `MarkdownStylerCodeBlockTests.swift`, `MarkdownStylerInlineTests.swift`, `MarkdownStylerRobustnessTests.swift`, `MarkdownStylingTests.swift`, `MarkdownParserCharacterizationTests.swift`, `StyleRunsTests.swift`, `TaskCheckboxTests.swift`, `CodeHighlighterTests.swift`, `CodeLanguageTests.swift`
- Parse preparation inside the styler today: `MarkdownStyler.style(_:)` makes the text contiguous, builds `parseBytes` (`private static func parseBytes`, replacing NUL and lone CR so columns keep indexing the original bytes), skips parsing when `exceedsContainerDepth` (`MarkdownStyler+Depth.swift`, `maxContainerDepth = 20_000`), and parses inside `LargeStack.run` (`MarkdownStyler+LargeStack.swift`, nested in `MarkdownStyler`)
- SwiftPM picks up sources in subfolders of a target; `project.yml` consumes the package products, so the Xcode project needs no change
- Paths that name moved files: `docs/backlog/bare-url-links.md:3` (`MarkdownStyler+Inlines.swift`), `docs/backlog/fence-detection-in-containers.md:3` (`MarkdownStyler+CodeBlocks.swift`), `docs/architecture.md` (module table)

## Development Approach

- **testing approach**: Regular. Task 1 is a pure file move, guarded by the existing tests; Task 2 is a behaviour-preserving extraction with its own tests
- two `refactor:` commits, one per task; `git mv` keeps file history
- the spec and D56 are committed before this plan starts (`docs: specify preview mode`), so these commits hold only code and their own doc lines

## Testing Strategy

- **unit tests**: the existing `EMinorCoreTests` and `EMinorAppCoreTests` pass without edits after Task 1; Task 2 adds tests for the extracted helper
- **app**: `xcodegen generate` and `xcodebuild -scheme EMinor build` still build

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix

## Solution Overview

- One subfolder per target (`Sources/EMinorCore/Markdown/`, `Tests/EMinorCoreTests/Markdown/`), so tests keep mirroring sources
- The folder is a grouping only; types keep their names, modules and access levels
- A shared internal `MarkdownDocumentParser` owns "turn a body into a `swift-markdown` `Document` safely": parse bytes, the nesting limit and the large-stack thread. The styler calls it; the preview renderer will too

## Technical Details

- `Sources/EMinorCore/Markdown/MarkdownDocumentParser.swift`: `enum MarkdownDocumentParser` (internal) with
  - `struct Source: Sendable` holding `bytes: [UInt8]` (the original bytes), `offsets: TextOffsets` and `utf16Length: Int`, all built from one contiguous copy of the text
  - `static func source(of text: String) -> Source`: the single copy, so callers that also need the offsets for their own fallback build nothing twice
  - `static func withDocument<Output: Sendable>(_ source: Source, _ work: @escaping @Sendable (Document) -> Output) -> Output?`: prepares the parse bytes, returns `nil` when a line exceeds the container depth or the thread cannot be created, and otherwise parses with `[.disableSmartOpts]` on the large stack and hands the document to `work`
- The large-stack runner and the depth check stay nested types of the parser, in `Markdown/MarkdownDocumentParser+LargeStack.swift` (`LargeStack.run<Output: Sendable>`, renamed from `Result` so it no longer shadows `Swift.Result`) and `Markdown/MarkdownDocumentParser+Depth.swift` (`maxContainerDepth`, `exceedsContainerDepth(_:)`)
- `MarkdownStyler.style(_:)` keeps its contract: `withDocument` returning `nil` gives the unstyled result

## Implementation Steps

### Task 1: Move the markdown sources and tests

**Files:**
- Move: the 15 source files listed in Context → `Sources/EMinorCore/Markdown/`
- Move: the 10 test files listed in Context → `Tests/EMinorCoreTests/Markdown/`
- Modify: `docs/backlog/bare-url-links.md`, `docs/backlog/fence-detection-in-containers.md`

- [x] `git mv` the source files into `Sources/EMinorCore/Markdown/`
- [x] `git mv` the test files into `Tests/EMinorCoreTests/Markdown/`
- [x] update the `where:` paths in the two backlog files
- [x] `git diff --stat -M -- Sources Tests` shows renames only (100% similarity)
- [x] `swift build`, `swift test` and `swift format lint --strict --recursive Sources Tests App` pass without code changes
- [x] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build` succeed

### Task 2: Extract the shared markdown parse path

**Files:**
- Create: `Sources/EMinorCore/Markdown/MarkdownDocumentParser.swift`
- Move (`git mv`, then edit): `MarkdownStyler+LargeStack.swift` → `MarkdownDocumentParser+LargeStack.swift`, `MarkdownStyler+Depth.swift` → `MarkdownDocumentParser+Depth.swift`
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyler.swift`
- Create: `Tests/EMinorCoreTests/Markdown/MarkdownDocumentParserTests.swift`, `MarkdownDocumentParserDepthTests.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/MarkdownStylerRobustnessTests.swift` (references to `MarkdownStyler.maxContainerDepth` at :197, :244, :252, :257 and `MarkdownStyler.exceedsContainerDepth` at :263)

- [x] move `parseBytes` into `MarkdownDocumentParser`, and the depth check and `LargeStack` into its extensions, with their comments; rename the generic parameter to `Output`
- [x] `MarkdownStyler.style(_:)` builds one `Source` and calls `withDocument`; its collector reads `bytes` and `offsets` from the source; the public contract and doc comment are unchanged
- [x] update the robustness tests' references to `MarkdownDocumentParser.maxContainerDepth` / `exceedsContainerDepth`; move `manyShallowLinesDoNotHitTheDepthCap` into `MarkdownDocumentParserDepthTests` and add direct cases: a leading BOM, exactly `maxContainerDepth` markers, one more. The end-to-end styler cases stay where they are
- [x] tests for the parser: NUL and lone CR are replaced with spaces and keep byte length, CRLF is kept, a body over the depth limit returns `nil`, a normal body passes the original bytes and offsets to `work`
- [x] all other styler tests pass unchanged; `swift build`, `swift test` and the format lint pass

### Task 3: Verify acceptance criteria

- [x] `import Markdown` appears only under `Sources/EMinorCore/Markdown/` and in `MarkdownParserCharacterizationTests`
- [x] no public API changed (`git diff` shows no `public` line added or removed outside moves)

### Task 4: [Final] Update documentation

- [x] `docs/architecture.md`: styling and highlighting live in `EMinorCore/Markdown/`, parsed through `MarkdownDocumentParser`
- [x] `AGENTS.md` "Files and structure": markdown understanding in `EMinorCore` lives in `Markdown/`, and its tests mirror it
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

- none; no behaviour changes, so no checklist rows
