# Bare URL and Email Links

## Overview

- Bare `http://…`, `https://…` and `www.…` URLs and bare email addresses in a note become links in the editor and the preview: styled in the link colour and opened with `⌘`-click
- `swift-markdown` 0.9.0 creates `Link` nodes only for `[text](url)` and `<url>` (pinned in `MarkdownParserCharacterizationTests`) and has no option to enable cmark-gfm's autolink extension, so the app needs its own detection
- Detection follows the GFM extended autolink rules (www, URL and email autolinks, reference: `.build/checkouts/swift-cmark/extensions/autolink.c`), with the differences listed under Technical Details
- Detected links feed the existing span and `LinkSpan` collection; the `⌘`-click path (`EditorClick`, `PreviewHit`, `LinkTarget`, `EditorSession.openLink`) stays as it is, because the destinations use the `http`, `https` and `mailto` schemes it already allows
- Closes `docs/backlog/bare-url-links.md`

## Context (from discovery)

- Editor styling: `MarkdownStyler.SpanCollector` (`Sources/EMinorCore/Markdown/MarkdownStyler.swift`, `+Inlines.swift`, `+Blocks.swift`) walks the parsed document over the note's UTF-8 `bytes`, records `ByteSpan`s and `ByteLink`s, and converts them to UTF-16 at the end; `styling()` drops overlapping links. `visitLink` adds `.link` spans and a `ByteLink`; tables, HTML blocks and inline HTML are not styled
- Preview: `PreviewRenderer.Collector` (`PreviewRenderer+Collector.swift`, `+Inlines.swift`, `+Tables.swift`) builds display `text` with a running UTF-16 `length`; `visitText` appends each `Text` node's string (after dropping `literalToSkip` bytes of a quoted task item); `document()` sorts `LinkSpan`s but does not drop overlaps. Table cells use an inner collector, so `visitText` covers them
- cmark consolidates adjacent `Text` siblings when parsing finishes (`swift-cmark/src/blocks.c`, `cmark_consolidate_text_nodes`), so only real inline nodes (emphasis, strong, strikethrough, inline code, links, images, inline HTML, inline attributes, breaks) split text. One `Text` node can contain escapes and entities: its string is decoded, its range covers the raw source
- `Text` source ranges are shifted on lazy block quote lines and list continuation lines with uneven indentation, and padded with the trailing blanks of a two-space hard break. After a backslash hard break the range keeps the line of the break and counts columns from that line's start, so it still covers the right bytes (Task 1)
- `LinkSpan` (`LinkSpan.swift`): UTF-16 range plus destination. `LinkTarget.resolve` (`Sources/EMinorAppCore/LinkTarget.swift`) opens `http`, `https` and `mailto` (D41)
- Helpers to reuse: `TextOffsets` for UTF-8/UTF-16 conversion, `CharacterClass` for non-ASCII letter and number checks
- Docs that mention bare URLs: `docs/spec/app.md` (~204 editor links, ~214 unreliable positions, ~280 preview table, ~288 plain-text list), `docs/decisions.md` D41, `docs/architecture.md:25`, `README.md:20`, `docs/app-checklist.md`

## Development Approach

- **testing approach**: TDD. The scanner's table-driven tests come first, built from the GFM spec examples and cmark-gfm's behaviour, then the code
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
- run after each change: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- maintain backward compatibility

## Testing Strategy

- **unit tests**: Swift Testing, parameterized `@Test(arguments:)` tables; byte-sensitive strings through `expectSameBytes`
- characterization: pin the parser behaviour the design depends on (text consolidation, shifted and padded `Text` ranges)
- scanner tests: GFM spec examples plus cmark-gfm edge cases (boundaries, trailing trim, entities, domains, emails)
- styler and preview tests: hits arrive as `.link` runs and `LinkSpan`s at the right UTF-16 ranges and never inside code, links, images or inline HTML (nor tables in the editor)
- robustness: bare-link fragments join the seeded fragment list shared by `MarkdownStylerRobustnessTests` and `PreviewRendererRobustnessTests`, whose link invariants (ordered, non-overlapping, covered by `.link` runs) then apply
- no e2e tests in this project; the app is verified by `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- A new `BareLinkScanner` in `EMinorCore` (Linux-safe, works on bytes) returns the bare links in a byte buffer, each as a byte range plus a destination
- Both collectors call it from `visitText`, one `Text` node at a time. A `linkDepth` counter, raised by `visitLink` and `visitImage` around `descendInto`, turns scanning off inside link text and image alt text at any depth (`[*www.x.y*](u)`). Every inline container, inline attributes and preview table cells included, is covered without per-container hooks
- **Editor:** a `Text` node is scanned only when its source bytes equal its string's UTF-8, allowing extra trailing spaces and tabs in the source (two-space hard break). This skips text with escapes or entities and text whose range the parser shifted, so a link is never painted on the wrong characters. Hits add `.link` spans (no `syntax` part) and a `ByteLink`
- **Preview:** the scanner runs on the string `visitText` actually appended (so `literalToSkip` needs no special case); hits add a `.link` span and a `LinkSpan` with the display range, converted through `TextOffsets`
- Rejected: `NSDataDetector` in `EMinorAppCore` (macOS only, locale-dependent matches that differ from GitHub, and detection split between the preview and the editor); scanning whole block source with excluded ranges (container prefixes and shifted positions make boundaries unreliable); an escape- and entity-aware aligner for the editor (complexity for rare text, can follow if missed)

## Technical Details

- `BareLinkScanner` (internal):
  - `struct BareLink { let range: Range<Int>; let destination: String }`
  - `static func links(in bytes: ArraySlice<UInt8>) -> [BareLink]`, ranges in the slice's indices. The editor passes a slice of `bytes`; the preview passes `Array(appended.utf8)[...]`
- **URL autolinks**: `http://` or `https://` (ASCII case-insensitive) not preceded by an ASCII letter (`xhttp://a.b` is not a link; `"https://…"`, `=https://…`, `(https://…` are), followed by a valid domain; a domain without a period is accepted (`http://localhost:3000`). Destination: the matched text
- **www autolinks**: `www.` at the start of the text node or after whitespace or `*`, `_`, `~`, `(`, followed by a valid domain; the period of `www.` counts, so `www.example` links. Destination: `http://` + the matched text, as on GitHub
- **valid domain**: segments of letters, digits, `_` and `-` separated by `.`; no `_` in the last two segments. Non-ASCII bytes are decoded into `Character`s and accepted when `CharacterClass` classifies them as a letter or number, so a decomposed `é` stays one domain character
- **path**: everything after the domain up to whitespace or `<`
- **trailing trim**, repeated until stable: one of `? ! . , : * _ ~ ' "`; a `)` while the link has more `)` than `(`; a `;`, together with a preceding `&` + ASCII letters run when there is one (`&hl;`)
- **email autolinks** (ASCII only): from `@`, the local part extends left over ASCII letters, digits and `. + - _` and stops at any other byte (no boundary rule, so `x/foo@bar.baz` links `foo@bar.baz`); at least one byte before `@`. The domain is ASCII letters, digits, `-` and `_`; a `.` counts only when followed by a letter or digit; at least one counted `.`; the last character is a letter (`a@b.c1` is not a link) or a `.`, which is trimmed. Destination: `mailto:` + the matched text. When `mailto:` directly precedes the local part, it is part of the match and the destination is the matched text as written
- An email is not also matched as a www link (`foo@www.example.com`), and an `@` inside a URL path stays part of the URL
- Whitespace: ASCII space, tab, LF, CR, form feed and vertical tab
- **Differences from GitHub**, accepted and recorded in the spec:
  - GitHub detects autolinks before emphasis; here emphasis splits the text first, so `https://github.com/o/r/blob/main/pkg/__init__.py` links only up to `pkg/` because `__init__` is strong
  - the start of a `Text` node counts as a www boundary, so `` `code`www.x.y `` and `[a](b)www.x.y` link here and not on GitHub
  - no `ftp://`; emoji and symbols are not domain characters; the underscore rule applies at any number of periods; autolinks are found inside an unclosed `[`
  - the editor leaves text with backslash escapes or entities, and text on lines with unreliable source positions, unlinked; the preview links it
- Cost: linear in the text for ordinary input, inside the existing styling and preview passes on their own threads. A single huge run of domain characters that fails the underscore rule at every candidate start (`_www._www._www.…`) is quadratic; accepted, only crafted input triggers it

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): characterization tests, scanner, styler and preview integration, tests, spec, decision log, architecture, README, checklist, backlog item
- **Post-Completion** (no checkboxes): manual checks in the running app

## Implementation Steps

### Task 1: Pin the parser behaviour the design depends on

**Files:**

- Modify: `Tests/EMinorCoreTests/Markdown/MarkdownParserCharacterizationTests.swift`

- [x] pin that `a_b c`, `a\_b`, `x &amp; y` and `see https://example.com/a_b_c and foo*bar` each parse to one `Text` node in their paragraph
- [x] pin the `Text` ranges that do not match their source: lazy quote line (`> a\nb https://x.y/p`), uneven list continuation (`- a\n    b https://x.y/a_b`), backslash hard break (`a\\\nhttps://x.y`), and the trailing blanks included by a two-space hard break (`text  \nmore`)
- [x] pin that `^[https://x.y/a](rel: 1)` parses as `InlineAttributes` containing `Text`
- [x] run tests - must pass before next task

### Task 2: Scan bare www and http(s) URLs

**Files:**

- Create: `Sources/EMinorCore/Markdown/BareLinkScanner.swift`
- Create: `Tests/EMinorCoreTests/Markdown/BareLinkScannerTests.swift`

- [x] write parameterized tests from the GFM www and URL examples (input, matched text, destination): `www.commonmark.org/help?…`, `www.example`, `http://commonmark.org`, `https://localhost:3000`, `HTTPS://x.y`
- [x] write boundary tests: `a www.x.y` vs `awww.x.y`, `(www.x.y)`, `*www.x.y*`, `"https://x.y"`, `=https://x.y`, `xhttp://a.b` (no link), a link not at offset zero of the slice
- [x] write trim and domain tests: trailing punctuation, balanced and unbalanced `)`, `https://x.y;`, `https://x.y/&hl;`, `_` in the last two segments, `<` ending the path, non-ASCII and decomposed non-ASCII domains, non-matches (`www.`, `http://`, `http://.com`)
- [x] implement `BareLinkScanner` with the URL and www rules
- [x] run tests - must pass before next task

### Task 3: Scan bare email addresses

**Files:**

- Modify: `Sources/EMinorCore/Markdown/BareLinkScanner.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/BareLinkScannerTests.swift`

- [x] write parameterized tests from the GFM email examples: `foo@bar.baz`, `hello@mail+xyz.example` (no link), `hello+xyz@mail.example`, `a.b-c_d@a.b`, `a.b-c_d@a.b.` (trailing `.` trimmed), `a.b-c_d@a.b-` and `a.b-c_d@a.b_` (no link)
- [x] write tests: `x/foo@bar.baz`, `a@b.c1` (no link), `foo@www.example.com` (one email, no www link), `mailto:foo@bar.baz` (destination as written), `https://x.y/a@b.c` (one URL), an email next to a URL
- [x] implement email detection
- [x] run tests - must pass before next task

### Task 4: Style bare links in the editor

**Files:**

- Create: `Sources/EMinorCore/Markdown/MarkdownStyler+BareLinks.swift`
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyler.swift`
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyler+Inlines.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/MarkdownStylerInlineTests.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/MarkdownStylerRobustnessTests.swift`

- [x] write tests: a bare URL, `www.` link and email in a paragraph, heading, list item, block quote, emphasis and inline attributes produce `.link` runs and `LinkSpan`s at the expected UTF-16 ranges and destinations, including a URL after non-ASCII text, one containing `_`, and one before a two-space hard break
- [x] write tests: nothing is linked inside inline code, a code block, `[text](url)` text, `[*www.x.y*](u)`, `![**https://a.b**](i)`, inline HTML tags (`<a href="https://a.b">`; text between inline tags is ordinary text and is linked), an HTML block or a table; `<https://a.b>https://c.d` gives exactly two links; text with `\_` or `&amp;`, and the lazy quote, uneven list and backslash-break lines from Task 1, stay unlinked
- [x] add `linkDepth` to `SpanCollector`, raised by `visitLink` and `visitImage` around `descendInto`
- [x] add `visitText`: when `linkDepth == 0` and the source bytes match the string (trailing blanks allowed), scan and add `.link` spans and `ByteLink`s
- [x] add bare URL, `www.` and email fragments (with `_`, `)`, trailing punctuation, `&amp;`) to the robustness fragment list
- [x] run tests - must pass before next task

### Task 5: Render bare links in the preview

**Files:**

- Create: `Sources/EMinorCore/Markdown/PreviewRenderer+BareLinks.swift`
- Modify: `Sources/EMinorCore/Markdown/PreviewRenderer+Collector.swift`
- Modify: `Sources/EMinorCore/Markdown/PreviewRenderer+Inlines.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/PreviewRendererInlineTests.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/PreviewRendererTableTests.swift`
- Modify: `Tests/EMinorAppCoreTests/LinkTargetTests.swift`

- [x] write tests: bare URLs, `www.` links and emails in paragraphs, headings, quotes, list items, a quoted task item (`literalToSkip`) and table cells get a `.link` run and a `LinkSpan` at the display range
- [x] write tests: nothing is linked inside inline code, code blocks, links (including `[*www.x.y*](u)`), images or inline HTML; `https://x.y/?a=1&amp;b=2` yields the decoded destination
- [x] add `linkDepth` to the collector and scan the string `visitText` appends, converting byte ranges to UTF-16 with `TextOffsets`
- [x] write a `LinkTarget` test: a non-ASCII bare URL destination and a `mailto:` email destination resolve to `.external`
- [x] run tests - must pass before next task

### Task 6: Update the docs

**Files:**

- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/architecture.md`
- Modify: `README.md`
- Modify: `docs/app-checklist.md`
- Delete: `docs/backlog/bare-url-links.md`

- [x] `docs/spec/app.md`: replace the "bare URLs are not styled" bullet with the detection rules and destinations; add the differences from GitHub; say in the unreliable-positions bullet that bare links follow it, and that text with escapes or entities is not scanned in the editor; add a preview table row for bare links and remove bare URLs from the plain-text bullet
- [x] `docs/decisions.md`: add D66 (GFM-style bare link scanner in `EMinorCore`, scanned per `Text` node, editor scans only text whose source matches, `www.` opens as `http://`; rejected `NSDataDetector`, whole-block scanning and an escape-aware aligner) and mark D41's bare URL bullet superseded by D66
- [x] `docs/architecture.md`: add `BareLinkScanner` to the `Markdown/` list and remove the "bare URLs are not styled" note and its backlog link
- [x] `README.md`: remove "Bare URLs are not clickable yet"
- [x] `docs/app-checklist.md`: rows for `⌘`-clicking a bare URL, a `www.` link and an email in the editor and the preview
- [x] `git rm docs/backlog/bare-url-links.md` in the commit that lands the feature
- [x] run `swift format lint --strict --recursive Sources Tests App`

### Task 7: Verify acceptance criteria

- [x] verify all requirements from Overview are implemented
- [x] verify edge cases are handled (code, links, HTML, tables, entities, shifted ranges, trailing punctuation)
- [x] run full test suite: `swift build && swift test && make test-strict`
- [x] build the app: `make app`

### Task 8: [Final] Update documentation

- [x] update AGENTS.md if new patterns were discovered
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**

- in the running app, a note with a bare URL, a `www.` link, an email, a quoted URL, a URL in inline code and a URL at a sentence end (`see https://example.com.`): all but the code one are link-coloured and open with `⌘`-click (browser or mail app), and the sentence-end one excludes the period
- the same note in the preview, including a table cell with a URL
