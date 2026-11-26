# Editor styling: MarkdownStyler, theme, task checkboxes and links

## Overview

- Second app slice from `docs/spec/app.md` ("Editor"): the editor shows the markdown source styled, with the markers dimmed rather than hidden (D10)
  - `MarkdownStyler` in `EMinorCore` (adds `swift-markdown`) turns a note body into style runs, task checkboxes and links
  - the app maps span kinds to fonts and colours through a theme; only attributes change, never the text, so selection and undo are unaffected
  - a single plain click on a task checkbox (`- [ ]` / `- [x]`) toggles it as an undoable edit
  - `⌘`-click on a link opens it: URLs in their default app, relative `.md` links to other notes in the panel
- Starts after `docs/plans/completed/20261126-app-skeleton.md`. Later app plans, in order: the switcher (`⌘P`); the Settings window; then `sync-and-conflicts.md`
- Open questions resolved while planning:
  - scope: the whole editor spec (styling, checkboxes, `⌘`-click links) in one plan, because checkbox and link hit-testing use the same styler output
  - `⌘`-click targets: a link with a scheme (`https:`, `mailto:`, …) opens in its default app, except `file:`, which is ignored. A relative path ending in `.md` that resolves inside the notes folder opens that note in the panel through the normal leave/save flow; a leading `/` is relative to the notes root. Anything else (in-note `#anchors`, other files, paths escaping the root) is ignored: nothing happens. A note link whose target does not exist beeps
  - restyling runs off the main actor while typing, one parse at a time, and only the newest text's result is applied; a note that was just loaded or reloaded is styled synchronously, so it never flashes unstyled
  - attributes are written only where a run's style changes, tracked by a style key stored with the text. This avoids re-attributing a 1 MiB note on every keystroke; each parse is still a full parse of the newest text
  - links use the system link colour (`NSColor.linkColor`), the macOS convention for links in text; the spec row changes from "accent colour"
- Out of scope:
  - tables, HTML blocks and inline HTML, backslash escapes, footnotes, wiki links (`[[…]]`): left unstyled; the styler does not descend into tables or HTML
  - link reference definitions (`[x]: https://…`): `swift-markdown` has no node for them, so they stay unstyled and cannot be clicked (links that use them work)
  - hiding markers (D10), incremental parsing, a pointing-hand cursor over links and checkboxes, in-note anchor navigation
  - live reload of `fontSize` / `editorFont`: settings are still read at launch (Settings plan)

## Context (from discovery)

- Specs: `docs/spec/app.md` "Editor" (span kinds table, `⌘`-click, checkbox toggle, attribute-only restyle, full re-parse, fonts); D10 (NSTextView + own styler, markers dimmed), D35 (logic in `EMinorAppCore`), D36 (1 MiB limit, chosen so a full re-parse per edit is affordable)
- `swift-markdown` is an approved dependency (AGENTS.md) but not yet in `Package.swift`; `EMinorCore` must keep building on Linux, and `swift-markdown` with its `swift-cmark` dependency does. AGENTS.md's "`EMinorCore` is Foundation-only" invariant is updated in Task 4, when the dependency arrives
- `swift-markdown` / cmark-gfm facts the design relies on, pinned by characterization tests at the start of Task 4:
  - `SourceLocation` is 1-based `line` and 1-based `column` counted in UTF-8 bytes; `SourceRange.upperBound` is exclusive; a block ending at a line break can end at column 1 of the next line
  - cmark counts lone CR as a line break and replaces NUL with U+FFFD (3 bytes); `LineIterator` (`Line.swift`) treats only LF and CRLF as breaks. The styler parses a copy in which lone CR and NUL become spaces (same byte length), so cmark's lines and columns match the body's bytes
  - inline source positions on a paragraph's continuation lines are computed from the first line's container offset, so they are shifted inside block quotes (lazy lines, `>` without a space) and list items with uneven indentation. The styler checks that each inline's delimiter bytes are where its range says and drops the inline's spans and link when they are not
  - table cell positions are accurate (characterized), but tables are skipped by design: a cell's markup is not a styled construct in v1
  - some nodes (soft breaks, some nested inlines) have no range. The styler clamps every span to the body and to scalar boundaries and never traps on a bad range
  - GFM extensions (strikethrough, task lists, autolinks) are on by default; `ListItem.checkbox` gives the state but not the marker's position
  - smart punctuation is on by default (`--` → `–`, straight → curly quotes) and rewrites text nodes, including the text bare autolinks are built from; the styler parses with `[.disableSmartOpts]` and never with `.disableSourcePosOpts`
  - bare (`https://…`) and `www.` URLs are not parsed as links by the resolved version (Task 4 pins this); only `<…>` autolinks are. Maintainer decision: bare-URL support is deferred (`docs/backlog/bare-url-links.md`); in this slice such URLs stay plain text, with no `link` style and no `LinkSpan`
- Existing pieces:
  - `App/EditorViewController.swift`: plain TextKit 2 `NSTextView` (`isRichText = false`), `configure(font:size:)`, `apply(text:revision:keepsSelection:)` replaces the text for a new `reloadRevision`, `textDidChange` calls `session.edit`
  - `EditorSession` (`@MainActor`, `EMinorAppCore`): `open(_ path:)` classifies a failed load as `.unreadable` (wrong for a broken link); the private `openStep(_:classifyingFailuresAsUnreadable:)` already supports returning the error instead. It compares the requested path with `loaded.path` byte for byte, while `FolderStore.load` returns the on-disk spelling, so a path differing in case or NFC/NFD form is treated as another note; the private `resolvedPath(of:in:)` canonicalises through `store.resolve` and rescans on an unknown ref. `openStep` returns success when no store is set. `waitUntilIdle()` is the pattern for draining work in tests, and `GatedFileAccess` (`TestSupport.swift`: `Mutex` state, a `DispatchSemaphore` gate, an `AsyncStream` entry signal) the pattern for holding a synchronous call
  - `NotePath(_:)` validates root-relative paths (no `.`/`..`/dot components, `.md` extension)
  - `NoteDocument` already strips a file's BOM, so a body starts with U+FEFF only when the file had two
  - `NSTextView.string` returns a lazily bridged string stored as UTF-16; on such a string every UTF-8 offset and `String.Index` conversion is O(n), so the styler and `toggle(in:)` work on a native UTF-8 copy (`makeContiguousUTF8()`), made once per call
  - `FolderStore.resolve(_:)` checks a path ref on disk directly; `EditorSession.resolvedPath(of:in:)` adds a full rescan on `unknownRef`, which cannot help a path ref
  - `Package.resolved` is committed; the Xcode project is generated and git-ignored, so `xcodebuild` resolves packages into its own resolved file inside the project, whose `originHash` differs from the package's, so a copied file may be re-resolved and overwritten
  - `LineIterator`, `CharacterClass`, `EMinorTestSupport` (`SeededGenerator`, `expectSameBytes`, `withTemporaryRoot`, `ManualClock`), `PanelToggle` (the pattern for a small pure decision in `EMinorAppCore`)
  - no helper yet converts between `String` ranges and UTF-16 `NSRange`; AGENTS.md requires exactly one, and this plan adds it
- Decision log ends at D39; this plan adds D40, D41 and D42
- Custom planning rules mention testify, moq, synctest, IDE MCP formatting and `site/content/docs`; they are Go/other-project conventions and do not apply. AGENTS.md's Swift Testing conventions do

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
- App-target tasks (13–15) contain AppKit only. Their check is `make app` plus new rows in `docs/app-checklist.md`, run by hand. Logic they need lives in `EMinorCore` / `EMinorAppCore` and is unit tested in earlier tasks
- Task 1 records the planning decisions in the specs. A rule that changes later is updated in the task that changes it (AGENTS.md)

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as `@Test(arguments:)`; spec examples from `app.md` as cases
- **Parser characterization tests** (`EMinorCoreTests`, which gets the `Markdown` product): pin the `swift-markdown` facts listed in Context, so a dependency update that changes them fails loudly
- **Styler tests** (`EMinorCoreTests`): assert spans as `(kind, substring)` pairs, which reads better than offsets, plus exact UTF-16 offsets for multi-byte cases (`é`, emoji, CJK, CRLF, tabs, lone CR, NUL, leading BOM). A seeded robustness test (`SeededGenerator`) builds random documents from markdown fragments and checks the invariants for every output
- **`EMinorAppCore`**: `LinkTarget` and `EditorClick` are pure and table-driven; `EditorSession.openLink` runs against a real `FolderStore` on a temporary root; `StylingPipeline` tests inject `GatedStyler` (modelled on `GatedFileAccess`: `Mutex` state, a `DispatchSemaphore` gate only for calls the test has armed with `holdNext()`, `AsyncStream` signals when a held call starts and returns, a record of every text it styled), run in a `.serialized` suite, drain with the pipeline's `waitUntilIdle()` and never sleep
- **App target**: no unit tests. `make app` must pass, and each app task adds rows to `docs/app-checklist.md`, including typing in a 1 MiB note without visible lag
- Commands: `swift build`, `swift test`, `make lint` (`swift format lint --strict --recursive Sources Tests App`), `make app`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

```
EMinor.app
  EditorViewController ──► EditorTextView (NSTextView subclass: mouseDown → EditorClick)
        │   ▲                       │
        │   │ styling (text)        │ openLink(destination)
        ▼   │                       ▼
  StylingPipeline (@MainActor) ── EditorSession.openLink ──► LinkTarget (pure)
        │  one parse in flight + one pending text
        ▼
  MarkdownStyler (EMinorCore, swift-markdown) ──► MarkdownStyling { runs, checkboxes, links }
        ▲
  TextOffsets (the one String ↔ UTF-16 helper)
  EditorTheme (App) : SpanKinds → attributes (each carrying the style key)
```

- **Styler in the core, theme in the app.** `MarkdownStyler.style(_ body:) -> MarkdownStyling` is a pure, `Sendable` value function in `EMinorCore`. It returns:
  - `runs: [StyleRun]`: non-overlapping runs covering the whole body, each with a `SpanKinds` option set (`heading1`…`heading6`, `strong`, `emphasis`, `strikethrough`, `inlineCode`, `codeBlock`, `blockquote`, `listMarker`, `taskMarker`, `link`, `thematicBreak`, `syntax`). Overlapping spans (strong inside a heading, syntax inside a link) are flattened into sets, so the app maps each distinct set to one attribute dictionary and caches it
  - `checkboxes: [TaskCheckbox]` (the `[ ]` range and the checked state) and `links: [LinkSpan]` (range and destination), sorted and non-overlapping, for hit-testing. The `link` kind and `LinkSpan.range` cover the link's whole source range (`[text](url "title")`, `<url>`; bare URLs are not links, see the maintainer decision in Context), with `syntax` layered over the markers. Images are styled like links but are not clickable: they yield no `LinkSpan`, so an image inside a link leaves the outer link as the only target
  - ranges are UTF-16 offsets (`NSRange`), the unit TextKit uses, computed through `TextOffsets` in one linear pass
  - line terminators are never part of a block or inline span (a block ending at a line break stops before it), so the run before a caret at a line start is plain text; `blockquote` spans cover whole lines from the line start (including leading spaces and an enclosing list marker), so every quote line's paragraph gets the same indent
- **Syntax markers come from node and child ranges.** A node's delimiters are the parts of its range outside its children's ranges (`**`, `_`, `~~`, `[`, `](url "title")`, `<`/`>` of autolinks, ATX `#`s, closing `#`s). Before an inline's spans are kept, its delimiter bytes are checked against the source at both ends of its range (`*`, `_`, `~`, `` ` ``, `[`/`!` … `)` or `]`, `<` … `>`); the text the parser claims for the inline must also read the same in the source (a shifted range can end on matching delimiter bytes by coincidence). A mismatch drops that inline's spans and link; its children are checked independently. Markers that `swift-markdown` does not position are found by scanning the source line from a known start: list markers and `[ ]` after them, `>` at each blockquote line start, code fences, setext underlines. `Table`, `HTMLBlock` and `InlineHTML` subtrees are skipped
- **Restyling pipeline (D40).** The view keeps a text generation, bumped on every edit and reload:
  - on reload (`apply(text:)`): style synchronously (`StylingPipeline.styleNow`) and apply in the same main-actor turn
  - on edit: the view reads `textView.string` once and passes the same value to `session.edit` and `StylingPipeline.request(text, generation:)`, which stores the text and its generation as pending. One parse runs at a time, off the main actor; keystrokes during a parse coalesce into one pending text. When a parse finishes, its styling is delivered only if no newer text is pending, and the pending text, if any, is parsed next. Under sustained typing in a large note, parses run back to back and styling lands at the next pause
  - `styleNow` clears the pending text, so a note switch never parses the previous note's text
  - the view tags each request with its generation and applies a delivered styling only if its generation is still current; typed characters inherit their neighbour's attributes until then
  - while the text view has marked text (an input method is composing), styling is not applied; the commit's `textDidChange` triggers a new request
- **Style key protocol.** Every theme attribute dictionary contains a private attribute holding the run's `SpanKinds` raw value, and runs are applied with `setAttributes`, so no trait from an older style lingers. Applying a styling:
  - read the stored runs from the key; text without the key (set through `string`, or typed with attributes the view rebuilt) counts as unknown and always differs
  - `StyleRuns.differences(current:target:)` returns only the runs whose kinds differ, and only those get attributes, inside `textContentStorage.performEditingTransaction` with `textStorage.beginEditing()` / `endEditing()` around the loop, so thousands of runs on load cause one round of attribute fixing and layout invalidation
  - a styling whose runs do not end exactly at the storage's length is skipped (an out-of-range attribute call raises an Objective-C exception and would crash the app)
  - afterwards `typingAttributes` become the theme attributes of the run before the caret (the base at the start of the text), so text typed after deleting a `#` is not a heading until the next styling
  - `apply(text:)` sets `typingAttributes` to the base before replacing the string
  - `configure(font:size:)` no longer sets `textView.font` (on a plain-text view that rewrites `.font` across the storage but leaves the style key); it rebuilds the theme, sets the base `typingAttributes` and restyles with every stored run treated as unknown
- **TextKit 2 only.** The view uses `textLayoutManager` and `textContentStorage`, never `layoutManager` or `textContainer.layoutManager`: touching either switches it to TextKit 1 for good, silently. The editor observes `NSTextView.willSwitchToNSLayoutManagerNotification` and calls `assertionFailure` in debug builds, so a regression shows up at once
- **Clicks.** `NSTextView.mouseDown` runs its own tracking loop until the button is released, so the view never sees `mouseUp` after calling `super`; everything is decided in `mouseDown`. `EditorTextView` asks `EditorClick` (pure, `EMinorAppCore`) in two phases:
  - hit-testing: `characterIndexForInsertion(at:)` gives the nearest caret position `i`; the character under the pointer is `i` or `i - 1`, whichever segment frame (`textLayoutManager.enumerateTextSegments`, converted from container to view coordinates with `textContainerOrigin`) contains the point, or none. So the right half of `]` hits the checkbox, and a click beside it or past the end of a line does not
  - while the view has marked text (an input method is composing), every click goes straight to `super`, which lets the input context commit or cancel the composition first
  - `EditorClick.mouseDown(_ click: ClickEvent, checkbox:link:)` → `.openLink(LinkSpan)` for `⌘` alone on a link (opened at once, no `super`); `.trackCheckbox(TaskCheckbox)` for a single click without modifiers on a checkbox; otherwise `.passThrough` (`super`)
  - tracking a checkbox: the view peeks at the next event with `window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged], until: .distantFuture, inMode: .eventTracking, dequeue: false)`. A drag within 3 pt of the mouse-down point is dequeued and tracking continues, so trackpad jitter does not cancel the toggle; a drag beyond that → `super.mouseDown(with: event)`, which tracks it as a normal selection. A mouse-up → dequeue it, hit-test again, and `EditorClick.mouseUp(tracking:checkbox:)` says whether it is the same checkbox; only then the checkbox toggles
  - a double click toggles once (its first click is a single click) and its second click selects the word; waiting out the double-click interval would make every toggle feel slow
  - `ClickEvent` holds the click count and a `Set<Shortcut.Modifier>`; the app maps only control, option, shift and command from `NSEvent.modifierFlags`, so Caps Lock, Fn and the numeric pad flag never block a toggle
  - when the latest styling is older than the text and the click could act (count 1 without modifiers, or `⌘` alone), the click styles synchronously first and applies that styling to the view with the current generation, through the same routine as a delivered styling (the style-key diff keeps it cheap), because `styleNow` cleared the pending text and the in-flight result will be discarded; other clicks never parse
- **Checkboxes.** `TaskCheckbox.toggle(in:)` (core) checks that the text at the range still reads `[ ]`, `[x]` or `[X]` and returns the replacement edit, or `nil` when the styling is stale. The text view calls `breakUndoCoalescing()` before and after applying it through `shouldChangeText` / `replaceCharacters` / `didChangeText`, so it is its own undo step on both sides (action name "Toggle Checkbox") and reaches the session as a normal edit
- **Links (D41).** `EditorSession.openLink(_ destination:)` resolves with `LinkTarget.resolve(destination:from:)` (pure) into `.external(URL)`, `.note(NotePath)` or `.ignored`. A note target is canonicalised through `store.resolve(path.description)` first (no rescan: a rescan cannot help a path ref), so a link to the open note spelled in another case or normalisation form is recognised as the open note; it is then opened without classifying a missing file as unreadable. `LinkOutcome`: `.external(URL)` for the app to pass to `NSWorkspace`, `.opened`, `.ignored` (nothing happens), or `.unavailable` (no notes folder, a missing note, or a refused leave), on which the app beeps. Leave failures already show the session's banner
- **Theme (App).** Every attribute dictionary, the base included, sets `.font`, `.foregroundColor` (`textColor` for the base) and `.paragraphStyle` plus the style key, because `setAttributes` drops whatever a dictionary leaves out (a base without a colour would draw black text in dark mode). Text font from `editorFont` (system monospaced or proportional) at `fontSize`; code always system monospaced; headings bold at 1.6 / 1.4 / 1.25 / 1.1 / 1.0 / 1.0 × base; `strong` bold, `emphasis` italic (traits combine); `strikethrough` single strikethrough; `inlineCode` / `codeBlock` monospaced with a tinted background (`quaternarySystemFill`); `blockquote` `secondaryLabelColor` with a head indent (the paragraph style depends only on whether `blockquote` is in the set, so `{blockquote, syntax}` on `>` indents like the rest of the line); `listMarker` / `taskMarker` / `thematicBreak` `secondaryLabelColor`; `link` `linkColor`; `syntax` `tertiaryLabelColor`, which wins the colour, so markers inside a link or heading stay dimmed. Semantic colours follow light/dark appearance
- **Dependency versions (D42).** `swift-markdown` is required `from:` a release; the committed `Package.resolved` pins the exact versions for `swift build`, and `make project` copies it into the generated Xcode project, so `xcodebuild` builds against the same versions. Because Xcode may re-resolve a copied file whose `originHash` does not match, `make app` either builds with `-onlyUsePackageVersionsFromResolvedFile` (when that accepts the copy) or compares both files' `.pins` with `jq` after the build and fails on a difference; Task 4 finds out which works and D42 records it

## Technical Details

```swift
// EMinorCore
public struct SpanKinds: OptionSet, Hashable, Sendable { public let rawValue: UInt32 /* heading1…heading6, strong, … syntax */ }
public struct StyleRun: Equatable, Sendable { public let range: NSRange; public let kinds: SpanKinds }
public struct TaskCheckbox: Equatable, Sendable {
    public let range: NSRange          // `[ ]` including brackets
    public let isChecked: Bool
    public func toggle(in text: String) -> TextEdit?   // nil when the text no longer matches
}
public struct LinkSpan: Equatable, Sendable { public let range: NSRange; public let destination: String }
public struct TextEdit: Equatable, Sendable { public let range: NSRange; public let replacement: String }
public struct MarkdownStyling: Equatable, Sendable {
    public let runs: [StyleRun]; public let checkboxes: [TaskCheckbox]; public let links: [LinkSpan]
    public func checkbox(at utf16Offset: Int) -> TaskCheckbox?   // binary search
    public func link(at utf16Offset: Int) -> LinkSpan?
}
public struct MarkdownStyler: Sendable { public init(); public func style(_ body: String) -> MarkdownStyling }
public enum StyleRuns {
    // `current` runs with nil kinds are text without a style key
    public static func differences(current: [(range: NSRange, kinds: SpanKinds?)], target: [StyleRun]) -> [StyleRun]
}
struct TextOffsets   // UTF-8 (line, column) → UTF-8 offset; sorted UTF-8 offsets → UTF-16 offsets; NSRange ↔ Range<String.Index>

// EMinorAppCore
enum LinkTarget: Equatable { case external(URL), note(NotePath), ignored
    static func resolve(destination: String, from notePath: NotePath?) -> LinkTarget }
public enum LinkOutcome: Equatable, Sendable { case external(URL), opened, ignored, unavailable }
extension EditorSession { public func openLink(_ destination: String) async -> LinkOutcome }
public struct ClickEvent: Equatable, Sendable { public let clickCount: Int; public let modifiers: Set<Shortcut.Modifier> }
public enum EditorClick: Equatable, Sendable {
    case openLink(LinkSpan), trackCheckbox(TaskCheckbox), passThrough
    public static func mouseDown(_ click: ClickEvent, checkbox: TaskCheckbox?, link: LinkSpan?) -> EditorClick
    public static func mouseUp(tracking: TaskCheckbox, checkbox: TaskCheckbox?) -> Bool   // true: toggle
}
@MainActor public final class StylingPipeline {
    public init(style: @escaping @Sendable (String) -> MarkdownStyling = MarkdownStyler().style)
    public var onStyled: (@MainActor (MarkdownStyling, Int) -> Void)?   // the generation it was requested with
    public func request(_ text: String, generation: Int)
    public func styleNow(_ text: String) -> MarkdownStyling
    func waitUntilIdle() async
}
```

- `NSRange` in `Sendable` types: if swift-corelibs-foundation does not declare `NSRange` `Sendable` on Linux, the core types switch to UTF-16 `Range<Int>` and the app converts at the edge (the Post-Completion Linux build would show it)
- `MarkdownStyler.style` and `TaskCheckbox.toggle(in:)` start from a native UTF-8 copy (`var text = body; text.makeContiguousUTF8()`); every byte check runs on that copy or on the parse buffer built from it
- `TextOffsets` is the only place that converts between `String` indices, UTF-8 offsets and UTF-16 offsets (AGENTS.md "one helper"). It builds line starts with `LineIterator` and converts sorted offset lists in a single pass over the scalars, so styling stays linear in the body size
- Parse input: the body with each lone CR and each NUL replaced by a space, and a leading BOM by three spaces; every replacement keeps the byte length, so cmark's columns index the original body. Three spaces before a line can turn the next indented line into a different block; this applies only to bodies starting with a second BOM and is accepted
- Invariants checked by the robustness test: runs are sorted, contiguous, cover `[0, utf16Length]`, never split a surrogate pair; every checkbox and link range lies inside the body; links do not overlap; every checkbox's `toggle(in: body)` is non-nil; every link range is covered by runs containing `.link`; the same body always yields the same styling
- `LinkTarget` rules, in order:
  - trim whitespace; empty or starting with `#` → ignored
  - a URL scheme of at least two characters (`ALPHA 1*( ALPHA / DIGIT / "+" / "-" / "." ) ":"`, so `C:/x.md` is not a scheme): `file` → ignored; otherwise `.external` when `URL(string:)` gives a URL whose `scheme` matches
  - else a path: drop `?query` and `#fragment`; split on `/`; percent-decode each component (keep the raw component when decoding fails); a decoded component containing `/` → ignored, so `%2F` never becomes a separator (`NotePath(_:)` would split on it again); resolve against the current note's folder (the root for a new note without a file, and for a leading `/`); drop `.` and empty components, pop for `..` (ignored when it climbs above the root); require a `.md` extension, then `NotePath(_:)`; any failure → ignored
- `StylingPipeline` styles in a `@concurrent` nonisolated function, so the work runs off the main actor without `Task.detached`; `onStyled` passes back the generation the text was requested with, and the view applies the styling only when that is still its current generation

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests, specs, checklist rows in this repository
- **Post-Completion** (no checkboxes): running the manual checklist on a Mac, the Linux build check

## Implementation Steps

### Task 1: Record the planning decisions in the specs

**Files:**
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/architecture.md`

- [x] `app.md` "Editor": a single plain click toggles a checkbox; `⌘`-click link rules (URL schemes except `file:`, relative `.md` links open in the panel, leading `/` is root-relative, a missing note beeps, everything else does nothing); replace "The whole body is re-parsed after each edit" with: each restyle parses the whole body, off the main actor, for the newest text only (one parse in flight), and synchronously when a note is loaded; tables, HTML, escapes and wiki links unstyled; `link` row says "link colour"
- [x] `decisions.md`: D40 (styling off the main actor, one parse at a time with keystrokes during a parse coalescing into one pending text, synchronous on load; attributes written only where a stored style key changes; rejected: synchronous restyle per keystroke, a parse per keystroke, incremental parsing), D41 (link targets; rejected: opening relative paths in other apps, opening `file:` URLs) and D42 (committed `Package.resolved` copied into the generated Xcode project, with the drift guard Task 4 settles on; rejected: exact version requirements in `Package.swift`, letting Xcode resolve on its own)
- [x] `architecture.md`: `MarkdownStyler` / `TextOffsets` in `EMinorCore`, `StylingPipeline` / `LinkTarget` / `EditorClick` / `ClickEvent` in `EMinorAppCore`, and the editing data flow through the pipeline
- [x] no code, so no tests; `make lint` still passes

### Task 2: `TextOffsets`, the one String ↔ UTF-16 helper

**Files:**
- Create: `Sources/EMinorCore/TextOffsets.swift`
- Create: `Tests/EMinorCoreTests/TextOffsetsTests.swift`

- [x] line starts from `LineIterator`; `utf8Offset(line:column:)` (1-based, clamped to the line and the text)
- [x] `utf16Offsets(forSortedUTF8Offsets:)` in one pass over the scalars; an offset inside a multi-byte scalar rounds down to its start
- [x] `NSRange` ↔ `Range<String.Index>` conversions (nil when out of bounds or splitting a scalar)
- [x] tests: ASCII, `é` (NFC and NFD), emoji (surrogate pairs), CJK, CRLF and LF, empty text, offsets past the end, a line past the last line
- [x] tests: round trips `NSRange` → `Range<String.Index>` → `NSRange`; ranges that split a surrogate pair give nil
- [x] run `swift test` — must pass before next task

### Task 3: Style model and run flattening

**Files:**
- Create: `Sources/EMinorCore/SpanKinds.swift`
- Create: `Sources/EMinorCore/StyleRun.swift`
- Create: `Sources/EMinorCore/StyleRuns.swift`
- Create: `Sources/EMinorCore/TaskCheckbox.swift`
- Create: `Sources/EMinorCore/LinkSpan.swift`
- Create: `Sources/EMinorCore/TextEdit.swift`
- Create: `Sources/EMinorCore/MarkdownStyling.swift`
- Create: `Tests/EMinorCoreTests/StyleRunsTests.swift`
- Create: `Tests/EMinorCoreTests/MarkdownStylingTests.swift`

- [x] `SpanKinds` option set with a `heading(level:)` helper; `StyleRun`, `TaskCheckbox` (state and range only; toggling comes in Task 7), `LinkSpan`, `TextEdit`, `MarkdownStyling` (`checkbox(at:)`, `link(at:)` by binary search)
- [x] `StyleRuns.flatten(spans:length:)` (internal): overlapping spans → sorted, contiguous runs covering `[0, length]`, merging neighbours with equal kinds
- [x] `StyleRuns.differences(current:target:)`: target runs (clipped) wherever the current kinds differ or are unknown; adjacent changed runs with equal kinds are merged
- [x] tests for `flatten`: no spans, nested spans, partial overlaps, adjacent equal runs merged, zero-length spans dropped, spans past the end clamped
- [x] tests for `differences`: identical → empty; one changed run in the middle; inserted text shifting later runs; current shorter/longer than target; all unknown (first styling) → every target run; an unknown stretch inside known runs
- [x] tests for `checkbox(at:)` / `link(at:)`: start, inside, end (exclusive), between, empty lists
- [x] run `swift test` — must pass before next task

### Task 4: Add `swift-markdown` and pin the parser's behaviour

**Files:**
- Modify: `Package.swift`
- Modify: `Package.resolved`
- Modify: `Makefile`
- Modify: `AGENTS.md`
- Create: `Tests/EMinorCoreTests/MarkdownParserCharacterizationTests.swift`

- [x] add `.package(url: "https://github.com/swiftlang/swift-markdown", from: "0.6.0")`; `Markdown` product for `EMinorCore` and `EMinorCoreTests`; ask the maintainer to run `swift package resolve` and the first `make app` (both fetch packages) and confirm the resolved versions (done by the executor with maintainer approval: swift-markdown 0.9.0, swift-cmark 0.9.0)
- [x] `AGENTS.md`: the invariant "`EMinorCore` is Foundation-only" becomes "Foundation and `swift-markdown` only" (true from this task on)
- [x] ⚠️ if resolution fails because the release depends on `swift-cmark` by branch ("unstable-version package"), use `.package(url:revision:)` on that release's tag commit and note it in D42 (not needed: resolves by version)
- [x] `make project` runs `mkdir -p EMinor.xcodeproj/project.xcworkspace/xcshareddata/swiftpm` and copies `Package.resolved` there after `xcodegen generate`
- [x] drift guard: try `-onlyUsePackageVersionsFromResolvedFile` (and `-disableAutomaticPackageResolution`) in `make app`; if it rejects the copied file, instead compare `jq '.pins'` of both resolved files after the build and fail the target on a difference. Record the choice in D42 (the flags work and reject a tampered copy; recorded in D42)
- [x] characterization tests: UTF-8 columns after multi-byte text, exclusive upper bound, a block ending at a line break, lone CR and NUL behaviour, `ListItem.checkbox`, strikethrough, image inside a link
- [x] characterization tests for `[.disableSmartOpts]`: `--` and `"` in plain text and inside a bare URL stay as typed (and, without the option, are rewritten)
- [x] characterization tests for autolinks: the source ranges of `<https://…>`, bare `https://…` and `www.…` links, including after multi-byte text on the same line (missing ranges are pinned too, and Task 6 then cannot style them)
- [x] characterization tests for shifted positions: emphasis on a lazy continuation line of a quote, a link on the second line of `>`-without-space quote, a list item with uneven continuation indentation, inlines in a table cell (whatever the current behaviour is; the test documents it)
- [x] `make app` resolves the same versions as `swift build`; run `swift test` — must pass before next task

### Task 5: `MarkdownStyler` block structure

**Files:**
- Create: `Sources/EMinorCore/MarkdownStyler.swift`
- Create: `Sources/EMinorCore/MarkdownStyler+Blocks.swift`
- Create: `Tests/EMinorCoreTests/MarkdownStylerBlockTests.swift`

- [x] `MarkdownStyler.style(_:)`: native UTF-8 copy, byte-length-preserving parse copy, `Document(parsing:options: [.disableSmartOpts])`, a visitor collecting spans that skips `Table`, `HTMLBlock` and `InlineHTML` subtrees, conversion through `TextOffsets`, `StyleRuns.flatten`
- [x] block spans: ATX headings (level kinds, `#` prefix and closing sequence as `syntax`), setext headings (underline line as `syntax`), fenced and indented code blocks (`codeBlock`; fence lines `syntax`), block quotes (`blockquote` over whole lines from the line start; `>` per line `syntax`, lazy lines without `>`), no span includes a line terminator, list markers (`-`, `+`, `*`, `1.`, `1)`) as `listMarker`, task `[ ]` / `[x]` / `[X]` as `taskMarker` plus `TaskCheckbox`, thematic breaks
- [x] tests (table-driven, `(kind, substring)` pairs): each block kind, nested quote in list and list in quote (`- > x`, `  > x` → `blockquote` from the line start), headings with trailing `#`s, a heading followed by a line break (the break is unstyled), unclosed fence to end of body, a checkbox inside a quote, a table and an HTML block left unstyled (swift-markdown reports no checkbox for items inside a quote, so the checkbox is read from the source)
- [x] tests for byte mapping: CRLF body, lone CR, NUL, leading BOM (including the indented-line case, documenting its parse), tabs before markers, multi-byte text before a marker on the same line (deviation: the BOM is passed to the parser unchanged, because its columns already count the BOM bytes and replacing it with spaces would change indentation)
- [x] run `swift test` — must pass before next task

### Task 6: `MarkdownStyler` inline styles and links

**Files:**
- Create: `Sources/EMinorCore/MarkdownStyler+Inlines.swift`
- Create: `Tests/EMinorCoreTests/MarkdownStylerInlineTests.swift`

- [x] `strong`, `emphasis`, `strikethrough`: kind over the range, delimiters outside the children's ranges as `syntax`
- [x] `inlineCode`: kind over the range, leading and trailing backtick runs as `syntax`
- [x] links, autolinks (`<…>` only; bare and `www.` URLs stay plain text by maintainer decision) and images: `link` and `LinkSpan.range` over the whole source range, brackets and `(destination "title")` as `syntax` on top, a `LinkSpan` with the destination (reference links resolve to their definition's destination); images get the `link` kind but no `LinkSpan`
- [x] delimiter check at both ends of the range (start and end bytes per kind); the claimed text must also match the source; a mismatch drops the inline with its link; nodes without a range are skipped; an empty link text makes the whole range `syntax`
- [x] tests: each inline kind, nesting (`***both***`, `**[link](x)**`, `` `code` `` in a heading), emphasis with `_`, multi-byte text inside and around inlines, reference link, a standalone image (styled, no `LinkSpan`), `[![alt](img.png)](note.md)` → one link to `note.md`
- [x] tests: bare `https://…` and `www.…` URLs produce no `link` span and no `LinkSpan` (maintainer decision)
- [x] tests: a shifted range whose start byte matches by coincidence but whose end byte does not is dropped
- [x] tests: inlines inside list items and quotes, links inside headings keep `heading` + `link`, markers keep `syntax`; the shifted-position cases from Task 4 produce no misplaced spans or links
- [x] run `swift test` — must pass before next task

### Task 7: Checkbox toggle edit

**Files:**
- Modify: `Sources/EMinorCore/TaskCheckbox.swift`
- Create: `Tests/EMinorCoreTests/TaskCheckboxTests.swift`

- [x] `TaskCheckbox.toggle(in:)`: on a native UTF-8 copy, through `TextOffsets`, check the text at `range` reads `[ ]`, `[x]` or `[X]`; return a `TextEdit` replacing the inner character (`x` when unchecked, a space when checked), or nil
- [x] tests: toggle on and off, `[X]`, CRLF body, multi-byte text before the checkbox, styling of the toggled body reports the new state
- [x] tests for stale styling: text changed at the range, range past the end, range splitting a scalar → nil
- [x] run `swift test` — must pass before next task

### Task 8: Styler robustness

**Files:**
- Create: `Tests/EMinorCoreTests/MarkdownStylerRobustnessTests.swift`

- [x] seeded generator of documents from fragments (headings, lists, quotes with lazy lines, fences, inlines, links, images in links, tables, HTML, CR/CRLF/NUL, emoji, combining marks, tabs), a few hundred cases per run
- [x] invariant checks from Technical Details on every generated document; on failure the test prints the seed and the document
- [x] tests: empty body, whitespace only, a single `#`, unclosed `**`, deeply nested quotes (50 levels), one 1 MiB line
- [x] fix any invariant failure in the styler (none found, so no styler change and no new regression case)
- [x] run `swift test` — must pass before next task

### Task 9: `LinkTarget`

**Files:**
- Create: `Sources/EMinorAppCore/LinkTarget.swift`
- Create: `Tests/EMinorAppCoreTests/LinkTargetTests.swift`

- [x] implement the rules from Technical Details
- [x] tests (table-driven): `https:` and `mailto:` → external; `file:///…` → ignored; `C:/x.md` → the note path `C:/x.md` (a one-letter prefix is not a scheme); `#heading` → ignored; `other.md`, `./other.md`, `sub/other.md`, `../other.md` from a nested note, `/root.md`, `my%20note.md`, `other.md#section`, `Other.MD`, `other.md` from a new note without a file (resolves against the root)
- [x] tests for ignored paths: `a%2Fb.md` (decoded component contains `/`), `../../outside.md` from the root, `image.png`, `folder/`, `.hidden/x.md`, empty and whitespace destinations
- [x] run `swift test` — must pass before next task

### Task 10: `EditorSession.openLink`

**Files:**
- Create: `Sources/EMinorAppCore/LinkOutcome.swift`
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionLinkTests.swift`

- [x] `openLink(_:)`: resolve with the open note's path; `.external` and `.ignored` returned without touching the session; `.note` runs on the operation chain: no store → `.unavailable`; canonicalise through `store.resolve(path.description)` without a rescan (any `StoreError`: not found, invalid path, I/O → `.unavailable`), then `openStep(_:classifyingFailuresAsUnreadable: false)`; a refused leave → `.unavailable`
- [x] tests: link to an existing note opens it and saves the current edits first; link to the open note itself, spelled exactly as its path, reloads nothing and returns `.opened`
- [x] tests: a dirty open note whose file name was created in NFC with POSIX `open` (Foundation would store it NFD) and a link to it spelled in NFD; and, on a case-insensitive volume (`.enabled(if: !isTemporaryVolumeCaseSensitive)`), a link in another case → `.opened`, the editor text unchanged, no conflict note on disk. The link's spelling must differ from the on-disk name, or the test passes without the canonicalisation
- [x] tests: missing target → `.unavailable` with the current note still open, no `.unreadable` placeholder and no rescan (the index revision is unchanged); ignored destination → `.ignored`; external URL leaves the session untouched; no notes folder → `.unavailable`; leave refused (deleted elsewhere with a failing write) → `.unavailable` and the existing banner
- [x] run `swift test` — must pass before next task

### Task 11: `StylingPipeline`

**Files:**
- Create: `Sources/EMinorAppCore/StylingPipeline.swift`
- Create: `Tests/EMinorAppCoreTests/StylingPipelineTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`

- [x] `StylingPipeline`: `request(_:generation:)` keeps one parse in flight (a `@concurrent` function) and one pending text; a finished parse is delivered only when nothing is pending, then the pending text is parsed; `styleNow(_:)` styles synchronously through the same injected closure and clears the pending text; `onStyled` is `@MainActor`; internal `waitUntilIdle()` awaits the in-flight parse and any pending one
- [x] `GatedStyler` test helper modelled on `GatedFileAccess`: `Mutex` state, `holdNext()` arms a `DispatchSemaphore` gate for the next call only (unarmed calls, such as `styleNow` on the main actor, run straight through), `AsyncStream` signals when a held call starts and when it returns, and a record of the texts it styled
- [x] pipeline tests (`.serialized`): one request delivers its styling and generation; three requests while the first is held → only the first and third texts are styled (record), only the last generation delivered; a request made while the second parse is held replaces the pending text again; `styleNow` matches `MarkdownStyler().style`; `styleNow` while a parse is held and a text is pending → the pending text never appears in the record, and the held parse's late result is delivered with its old generation (the view discards it)
- [x] test: release the pipeline while a parse is held → a `weak` reference to it becomes nil before the gate opens, so the in-flight parse does not keep it alive
- [x] run `swift test` — must pass before next task

### Task 12: `EditorClick` and `ClickEvent`

**Files:**
- Create: `Sources/EMinorAppCore/ClickEvent.swift`
- Create: `Sources/EMinorAppCore/EditorClick.swift`
- Create: `Tests/EMinorAppCoreTests/EditorClickTests.swift`

- [x] `ClickEvent` (click count, `Set<Shortcut.Modifier>`)
- [x] `EditorClick.mouseDown`: `⌘` alone with a link → `.openLink`; no modifiers, click count 1, a checkbox → `.trackCheckbox`; otherwise `.passThrough`. `EditorClick.mouseUp(tracking:checkbox:)`: true only for the same checkbox
- [x] tests (table-driven): plain single click on a checkbox, shift/option/control/`⌘`-click on a checkbox, double click on a checkbox, `⌘`-click on a link, `⌘`-shift-click on a link, `⌘`-click outside a link, plain click on a link, a click on neither; mouse-up on the same checkbox, another checkbox, nothing
- [x] run `swift test` — must pass before next task

### Task 13: `EditorTheme`

**Files:**
- Create: `App/EditorTheme.swift`
- Modify: `docs/app-checklist.md`

- [x] `EditorTheme(font:size:)`: base attributes and `attributes(for: SpanKinds) -> [NSAttributedString.Key: Any]`, cached per kinds value, mapping as in Solution Overview (traits combine, `syntax` wins colour, paragraph style from `blockquote` membership only); every dictionary, the base included, sets `.font`, `.foregroundColor`, `.paragraphStyle` and the style key
- [x] the private style-key attribute name and the base paragraph style live here
- [x] checklist rows (Editor): each span kind's look in light and dark appearance; headings scale; markers dimmed inside links and headings; proportional font keeps code monospaced
- [x] `make app` and `make lint` pass

### Task 14: Restyle the editor

**Files:**
- Modify: `App/EditorViewController.swift`
- Modify: `docs/app-checklist.md`

- [x] text generation bumped in `textDidChange` and `apply(text:)`; `apply` sets base `typingAttributes`, replaces the text, styles with `styleNow` and applies in the same turn; `textDidChange` reads `textView.string` once and passes it to both `session.edit` and `pipeline.request`
- [x] apply a styling per the style key protocol: skip when stale, while the text view has marked text, or when the runs do not end at the storage length; diff through `StyleRuns.differences`; `setAttributes` inside `performEditingTransaction` and `beginEditing` / `endEditing`; reset `typingAttributes` from the run before the caret
- [x] `configure(font:size:)` stops setting `textView.font`: it rebuilds the theme, sets the base `typingAttributes` and restyles with every stored run treated as unknown
- [x] the view uses `textLayoutManager` / `textContentStorage` only, never `layoutManager`; observe `NSTextView.willSwitchToNSLayoutManagerNotification` for the editor and `assertionFailure` in debug builds
- [x] checklist rows: typing keeps the caret, selection and undo; undo restores text and its styling; deleting a heading's `#` and typing gives plain text; pressing Return at the end of a heading and typing gives plain text; every line of an indented or list-nested quote is indented alike; Japanese/Chinese input (marked text) composes normally; a 1 MiB note opens styled and types without visible lag; switching notes never flashes unstyled text; text is readable in dark appearance; in a debug build, opening, typing, clicking checkboxes and `⌘`-clicking never trigger the TextKit 1 assertion
- [x] `make app` and `make lint` pass

### Task 15: Checkbox clicks and `⌘`-click links

**Files:**
- Create: `App/EditorTextView.swift`
- Modify: `App/EditorViewController.swift`
- Modify: `docs/app-checklist.md`

- [x] `EditorTextView: NSTextView` (TextKit 2): hit-test the character under the pointer (candidates `i` and `i - 1` from `characterIndexForInsertion(at:)`, segment frames converted with `textContainerOrigin`); map `NSEvent.modifierFlags` to control/option/shift/command only
- [x] `mouseDown` per Solution Overview: marked text → `super` at once; `.openLink` → open, no `super`; `.trackCheckbox` → peek the next event (`dequeue: false`), a drag within 3 pt → dequeue and keep tracking, a drag beyond → `super.mouseDown(with: event)`, a mouse-up → dequeue, hit-test again, toggle when `EditorClick.mouseUp` says so; `.passThrough` → `super`
- [x] the controller keeps the latest styling and its generation; a stale one is replaced with `styleNow` before hit-testing, only for a click that could act (count 1 without modifiers, or `⌘` alone), and that styling is applied to the view through the normal apply routine with the current generation
- [x] toggle: `breakUndoCoalescing()`, `shouldChangeText` / `replaceCharacters` / `didChangeText` with the undo action name "Toggle Checkbox" (`String(localized:)`), `breakUndoCoalescing()` again
- [x] `⌘`-click: `session.openLink`; `.external` → `NSWorkspace.shared.open`, `.unavailable` → `NSSound.beep()`, `.ignored` and `.opened` → nothing
- [x] checklist rows: clicking `[ ]` checks it, the change is autosaved; clicking the right half of `]` toggles; clicking just left of `[` or past the line end does not; with Caps Lock on, a click still toggles; typing then toggling, `⌘Z` undoes only the toggle; toggling then typing, `⌘Z` undoes only the typing; drag-selecting from a checkbox selects; a tiny pointer jitter while clicking still toggles; double-clicking a checkbox toggles it once and selects the word; clicking a checkbox while composing Japanese text commits or cancels the composition and does not toggle; a plain click on a link moves the caret; `⌘`-click opens an https link, a `mailto:` link, a relative note link (current edits saved first), beeps on a missing note, does nothing on `file:` and `#anchor`, and does not open an image
- [x] `make app` and `make lint` pass

### Task 16: Verify acceptance criteria

- [x] every span kind in the `app.md` table is produced by the styler and drawn by the theme
- [x] edge cases from Tasks 4–8 covered; no `!`, `try!` or `as!` outside tests; no `Date()`, logging or Darwin-only API in `EMinorCore`
- [x] run full test suite: `swift test`
- [x] `make lint` and `make app` pass
- [x] every new public type and function in `EMinorCore` and internal API in `EMinorAppCore` has a test

### Task 17: [Final] Update documentation

- [x] `docs/README.md`: `app.md` status (editor styling implemented; switcher and Settings pending)
- [x] `docs/architecture.md` "Built so far": `MarkdownStyler`, `TextOffsets`, `StylingPipeline`, `LinkTarget`, `EditorClick`, editor styling
- [x] repository `README.md`: mention styled editing, checkboxes and `⌘`-click links if it lists app features
- [x] `AGENTS.md`: `TextOffsets` as the one String ↔ UTF-16 helper; `NSTextView.string` is bridged UTF-16, so core text work makes a native UTF-8 copy first; never touch `NSTextView.layoutManager` (TextKit 1 fallback); the styler testing pattern (`(kind, substring)` pairs, parser characterization tests, seeded robustness test); `GatedStyler`; `make project` copying `Package.resolved`
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at completion)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- run the new `docs/app-checklist.md` Editor rows on a Mac in light and dark appearance, with both `editorFont` values
- type in a 1 MiB note: if typing lags despite D40, measure (Instruments, Time Profiler) whether parsing or attribute application dominates before considering incremental parsing

**External checks**:
- `EMinorCore` with `swift-markdown` should still build on Linux (`swift build --target EMinorCore` in a Linux Swift container) when one is available; no Linux CI exists yet
