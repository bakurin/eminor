# Code Highlighting and Code Colour Palette

## Overview

- Give all code (inline code, indented and fenced code blocks) its own text colour, and highlight keywords, strings, numbers and comments in fenced code blocks whose info string names a known language
- Spec: `docs/spec/app.md` (span-kind table, "Code highlighting"), decision D52 in `docs/decisions.md`
- Fits the existing styling pipeline: `MarkdownStyler` emits extra span kinds for code content, `StyleRuns` flattens them with `codeBlock`, and `EditorTheme` maps each kind to a colour. No new dependency, no new setting, nothing on the main actor beyond attribute lookup
- Fixes on the way: a fenced block that its block quote or list item closes is styled one line too far (the next paragraph or list item gets the code background); a closing fence indented four or more spaces is dimmed as a fence although it is content; a language-tagged fence after a tab or deep list indentation is not dimmed. Fences without an info string in those positions keep the old behaviour (backlog)

## Context (from discovery)

- Files/components involved:
  - `Sources/EMinorCore/SpanKinds.swift`: `UInt32` option set, bits 0–16 used
  - `Sources/EMinorCore/MarkdownStyler+Blocks.swift`: `visitCodeBlock` calls `addCodeBlockSpans(range:)`, which finds the opening fence (`openingFence(at:line:)`) and a closing fence on the range's last line (`trailingRun`); the whole opening line is `.syntax`. `indentedCodeColumns` is shared with list-item styling
  - `Sources/EMinorCore/MarkdownStyler.swift`: `SpanCollector` collects `ByteSpan`s in UTF-8 offsets over `bytes`
  - `App/EditorTheme.swift`: `color(for:)` decides the foreground colour; code gets `.textColor` today and `quaternarySystemFill` as background
  - Tests: `MarkdownStylerBlockTests.swift` (table-driven `Case(body, [Piece(kinds, text)])`, also `runsNeverContainALineTerminator`), `MarkdownStylerRobustnessTests.swift` (fragment invariants with CRLF variants, 1 MiB mixed body with checkbox/link count expectations), `MarkdownParserCharacterizationTests.swift` (pins swift-markdown behaviour)
- swift-markdown facts this plan relies on (verified by the plan review with a scratch build, pinned by Task 1's characterization tests):
  - `CodeBlock.range` of a fenced block closed by its container extends onto the next line, outside the container (`"> ```py\n> x\nafter"` → `1:3 - 3:6`; `"- ```py\n  x\n- if b"` → `1:3 - 3:7`)
  - `CodeBlock.code` holds the content lines with container prefixes and the fence's indentation removed, each ending in `\n` (CRLF normalised, a `\n` appended to an unclosed last line), `""` for an empty block
  - `CodeBlock.language` is the info string (`"js {.x}"`, `"js{1,3}"`) for a fenced block with one, `nil` for indented blocks and fences without one; it is set for fences after a tab or deep list indentation that `openingFence` misses
- Dependencies: none new. `EMinorCore` stays Foundation + `swift-markdown`, Linux-safe

## Development Approach

- **Testing approach**: TDD. Each task writes the failing tests first, then the code
- Before Task 1, commit the uncommitted docs in two `docs:` commits: first D51 (font) and the switcher magnifying-glass line (`settings.md`, their hunks in `app.md` and `decisions.md`); then D52 with the code-highlighting spec text, `docs/backlog/fence-detection-in-containers.md` and this plan. `app.md` and `decisions.md` mix both, so stage the first commit's hunks with a hand-made patch through `git apply --cached` (interactive `git add -p` is not available)
- Complete each task fully before moving to the next; one focused commit per task (Conventional Commits). A pure move of code is its own `refactor:` commit; the overflow fix is its own `fix:` commit
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
- **CRITICAL: all tests must pass before starting the next task**: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- **CRITICAL: update this plan file when scope changes during implementation**; behaviour that differs from `docs/spec/app.md` updates the spec in the same commit

## Testing Strategy

- **Unit tests** (`swift test`): parser characterization, `CodeLanguage` lookup, `CodeHighlighter` tokenizing, `MarkdownStyler` integration (content lines, containers, offsets), robustness invariants
- **No UI e2e tests** in this project: colours are verified through `docs/app-checklist.md`, run manually
- Highlighter tests build their input from an array of line strings joined by the test, with the line ranges computed while joining, so no test splits text into lines
- Styler tests use the existing `Piece` pattern; include non-ASCII text before and inside code, CRLF bodies, and containers

## Progress Tracking

- Mark completed items with `[x]` immediately when done
- Add newly discovered tasks with ➕ prefix
- Document issues/blockers with ⚠️ prefix
- Keep the plan in sync with the actual work

## Solution Overview

- **Content lines come from the parser, not from the range.** A block is fenced when `openingFence` finds a fence, or when `CodeBlock.language != nil`. In the second case without the first (a fence after a tab or deep list indentation, which `openingFence` misses), the fence character and length are read from the run at `offset(of: range.lowerBound)`, where the parser puts the fence; the opening line is then styled like any fence: `codeBlock` from the range start, `.syntax` from there to the line end. For a fenced block, `count` = the number of lines in `CodeBlock.code` (read with `LineIterator`). Content lines run from `first + 1` up to and including `min(first + count, lastLine(of: range))`, written as a guarded or half-open range because it is empty for an empty block (`"```"`, `"```\n```"`); the closing-fence candidate is line `first + count + 1`, only when it is ≤ `lastLine(of: range)`. The clamp changes nothing for real fenced blocks and stops a byte-level false positive (`openingFence` reads the original bytes, so a NUL or lone CR in the indentation can make it report a fence the parser saw as indented code) from painting lines outside the node. This fixes the container overflow and the 4+-space closing fence for both `.codeBlock` and highlighting, except for a fence without an info string that `openingFence` misses (still range-based; recorded in the backlog item). Indented code blocks stay range-based: their ranges only ever reach trailing blank lines
- **Where each content line's code starts comes from the parser too.** For content line `i`, the code is `CodeBlock.code`'s line `i` without its terminator and with leading spaces/tabs trimmed; its source range is `(lineEnd − trimmedLength) ..< lineEnd`, where `lineEnd` is the source line's end before its terminator. Container prefixes (`>`, list indentation) and the fence's indentation therefore never get highlight kinds, whatever their shape; leading whitespace has no visible colour. If `trimmedLength` exceeds the line, the line is skipped (defensive; cannot happen for parser output)
- **Highlighting is gated on the parser's language.** `CodeBlock.language`'s first word (up to a space, tab or `{`) is looked up in `CodeLanguage`; no byte-level info-string parsing. `openingFence` stays for dimming the fence and for deciding fencedness when `language` is nil; its tab/container gap for fences without an info string is in `docs/backlog/fence-detection-in-containers.md`
- **`CodeLanguage`** (EMinorCore, `internal`, `Sendable`): aliases, line comment markers, optional block comment, string rules, keyword set, case-insensitivity. A static table holds the ten v1 languages, built from shared family constants
- **`CodeHighlighter`** (EMinorCore, `internal`, `Sendable`): given the note bytes, the content line ranges of one block and a `CodeLanguage`, returns `[CodeHighlighter.Token]` (`range: Range<Int>`, `kind: SpanKinds`). Byte scanning; every delimiter is ASCII and UTF-8 continuation bytes never match ASCII. State (block comment, multi-line string) carries across lines, including empty ones, and ends with the block. **Every token lies inside one passed line range**: a construct spanning lines yields one token per non-empty line
- **`MarkdownStyler+CodeBlocks.swift`**: code-block handling moves here (`Type+Area` convention); `visitCodeBlock` passes the `CodeBlock` node
- **`EditorTheme`** (App): the code colour and four highlight colours, with a fixed precedence
- Only the new `SpanKinds` members are `public` and carry `///` docs

## Technical Details

### Span kinds

- `codeKeyword = 1 << 17`, `codeString = 1 << 18`, `codeNumber = 1 << 19`, `codeComment = 1 << 20`. Always emitted on bytes that also carry `codeBlock`

### Info word

- `CodeBlock.language` up to the first space, tab or `{`, as UTF-8 bytes, ASCII-lowercased for lookup. Any byte ≥ 0x80 means no match, so a non-ASCII lookalike never matches. `nil` or an unknown word: `codeBlock` only

### Tokenizing rules

- Word byte: ASCII letter, digit, `_`, `$`, or any byte ≥ 0x80
- Keyword: a maximal run of word bytes found in the language's keyword set, stored as `Set<ArraySlice<UInt8>>` and probed with `bytes[range]` (no allocation). For SQL the run is ASCII-lowercased into a reused buffer first; runs longer than SQL's longest keyword skip the lookup
- Number: starts at a digit not preceded by a word byte; continues over word bytes and over `.` followed by a digit. So `.5` and `a.5` colour `5`, `1.2.3` is one number, `1..5` is `1` and `5`, `0.5.toFixed` colours `0.5`, `1e-5` colours `1e` and `5`, `$1` is not a number
- Line comment: the marker to the line end. `#` counts only at the content start or after a space/tab
- Block comment: open to close marker, possibly across lines; unterminated runs to the end of the block
- String rules per language: delimiter (one or three bytes), escape style (`backslash`; `doubledQuote` for SQL and YAML `'…'`; `none` for shell `'…'` and Go raw strings), whether it may span lines, and whether it needs a non-word byte before it (YAML `'`). A single-line string without a closing delimiter ends at its line end
- An escape never moves past the line end: a backslash as the last byte of a line ends the token there; a multi-line string continues on the next line, a single-line string ends
- Triple delimiters are tried before single ones at each position: `"""` opens a multi-line string where the language has one, otherwise `""` is an empty string followed by a new string; SQL `''''` is one string holding a quote
- String prefixes (Python `f`, `rb`, …) are ordinary words: the prefix stays plain, the string from its quote is coloured
- Precedence at a position: comment and string openers are checked before numbers and words

### Languages (v1)

| Language | Aliases | Line | Block | Strings |
|---|---|---|---|---|
| Swift | `swift` | `//` | `/* */` | `"""` multi-line (backslash), `"` (backslash) |
| Go | `go`, `golang` | `//` | `/* */` | `` ` `` multi-line (none), `"`, `'` (backslash) |
| JavaScript | `javascript`, `js`, `jsx` | `//` | `/* */` | `` ` `` multi-line (backslash), `"`, `'` (backslash) |
| TypeScript | `typescript`, `ts`, `tsx` | `//` | `/* */` | as JavaScript |
| PHP | `php` | `//`, `#` | `/* */` | `"`, `'` (backslash) |
| Python | `python`, `py` | `#` | none | `"""`, `'''` multi-line, `"`, `'` (backslash) |
| Shell | `sh`, `shell`, `bash`, `zsh`, `fish` | `#` | none | `"` (backslash), `'` (none) |
| YAML | `yaml`, `yml` | `#` | none | `"` (backslash), `'` (doubled, no backslash; not after a word byte) |
| JSON | `json` | none | none | `"` (backslash) |
| SQL | `sql` | `--` | `/* */` | `'` (doubled, no backslash) |

- Keyword lists: reserved words from each language's reference, literals (`true`, `false`, `null`, `nil`, `None`, `True`, `False`, `self`, …) and common contextual keywords (Swift `async`, `await`, `some`, `any`; TypeScript `type`, `interface`, `readonly`). JSON and YAML: `true`, `false`, `null`. SQL: a common ANSI set, case-insensitive

### Palette (App)

| Kinds | Colour |
|---|---|
| `syntax` | `tertiaryLabelColor` (unchanged, wins over everything) |
| `codeComment` | `secondaryLabelColor` |
| `codeKeyword` | `systemPink` |
| `codeString` | `systemRed` |
| `codeNumber` | `systemBlue` |
| `link` | `linkColor` (unchanged) |
| `listMarker`, `taskMarker`, `thematicBreak` | `secondaryLabelColor` (unchanged) |
| `inlineCode`, `codeBlock` | `systemIndigo` |
| `blockquote` | `secondaryLabelColor` (unchanged) |
| none | `textColor` |

- Order in `color(for:)` follows the table top to bottom, as the spec states. Markers sit above code because a list item whose content is code (`"-     code"`, `"-\t```py"`) gives its marker `codeBlock` too, and the marker must stay secondary; code bytes never carry `listMarker`, so code inside a list still gets the code colour. Fonts and background do not change

## What Goes Where

- **Implementation Steps**: code, tests, spec/docs in this repository
- **Post-Completion**: running the manual app checklist on a real Mac in light and dark mode

## Implementation Steps

### Task 1: Pin swift-markdown's code block facts

**Files:**
- Modify: `Tests/EMinorCoreTests/MarkdownParserCharacterizationTests.swift`

- [x] pin `CodeBlock.range` for a fence in a block quote and in a list item (lower bound at the fence) and for a block closed by its container (`"> ```py\n> x\nafter"`, `"- ```py\n  x\n- if b"`, `"- ```py\n  x\n\n  y\n\nafter"`): the upper bound reaches the next line
- [x] pin `CodeBlock.code`: line count and prefix-stripped text in a quote and a list item; CRLF normalised to `\n`; `\n` appended to an unclosed last line; unclosed fence followed by blank lines; `""` for an empty block; a 4+-space "closing fence" is content
- [x] pin `CodeBlock.language`: `"js {.x}"`, `"js{1,3}"`, `nil` for indented code and a fence without info, set for `"-\t```py"` and `">\t```py"`
- [x] pin the tail mapping: for `">\t```py\n>\tx\n>\t\ty"` (code `" x\n \ty\n"`), `"  ```py\n\tx\n a\n  ```"` (code `"  x\na\n"`) and `"- a\n\n\t```py\n\tx\n\t```"` (code `" x\n"`), each code line without leading blanks is a suffix of its source line; and the range's last line is ≤ `first + count + 1`
- [x] run tests; must pass before Task 2

### Task 2: Move code-block styling into its own file

**Files:**
- Create: `Sources/EMinorCore/MarkdownStyler+CodeBlocks.swift`
- Modify: `Sources/EMinorCore/MarkdownStyler+Blocks.swift`
- Create: `Tests/EMinorCoreTests/MarkdownStylerCodeBlockTests.swift`
- Modify: `Tests/EMinorCoreTests/MarkdownStylerBlockTests.swift`

- [x] move `visitCodeBlock`, `addCodeBlockSpans`, `openingFence` and code-block-only constants (`minFenceLength`) into `MarkdownStyler+CodeBlocks.swift`; `indentedCodeColumns` and `trailingRun` stay shared and become `internal` where needed; `visitCodeBlock` passes the `CodeBlock` node; no behaviour change
- [x] move the existing code-block cases from `MarkdownStylerBlockTests` into `MarkdownStylerCodeBlockTests` (tests mirror the source file), unchanged
- [x] run tests; commit as `refactor:`; must pass before Task 3

### Task 3: End fenced code blocks at their last content line

**Files:**
- Modify: `Sources/EMinorCore/MarkdownStyler+CodeBlocks.swift`
- Modify: `Tests/EMinorCoreTests/MarkdownStylerCodeBlockTests.swift`
- Modify: `docs/backlog/fence-detection-in-containers.md`

- [x] write failing tests: `"> ```py\n> x\nafter"`, `">\t```py\n> x\nafter"`, `"- ```py\n  x\n- if b"` and `"- ```py\n  x\n\n  y\n\nafter"` give the line after the block no `codeBlock`; `"```\nx\n    ```"` styles the last line as code content, not `.syntax`; `"-\t```py\n\tx\n\t```\nafter"` with complete expected pieces (fence lines from the range start as `[codeBlock, syntax]`, `x` as code, the closing fence kept, `after` plain); existing fence cases unchanged, including CRLF and the empty blocks `"```"` and `"```\n```"`
- [x] add regression guards for the clamp (they pass today and must keep passing): `"\0   ```\nx"` and `"\r   ```\nx"` give `x` no `codeBlock`
- [x] treat a block as fenced as described in Solution Overview (fence from `openingFence`, else from the run at the range's lower bound when `language != nil`); compute `count` from `CodeBlock.code` with `LineIterator`; `.codeBlock` covers the opening line through `min(first + count, lastLine(of: range))` (guarded range), plus the closing fence line `first + count + 1` when it is ≤ `lastLine(of: range)` and passes the fence check; indented code stays range-based
- [x] update the backlog item: `where:` → `MarkdownStyler+CodeBlocks.swift`; the remaining gap is fences without an info string after a tab or deep list indentation (not dimmed, still range-based, so `">\t```\n> x\nafter"` and `"- a\n\n\t```\n\tx\n- b"` paint the next line); a NUL or lone CR in the indentation misleads `openingFence`; an indented code block right after a quoted fence (`"> ```py\n> x\n    ```"`) is taken as its closing fence
- [x] run tests; commit as `fix:`; must pass before Task 4

### Task 4: Add highlight span kinds and the language table

**Files:**
- Modify: `Sources/EMinorCore/SpanKinds.swift`
- Create: `Sources/EMinorCore/CodeLanguage.swift`
- Create: `Tests/EMinorCoreTests/CodeLanguageTests.swift`

- [x] write failing tests: every alias resolves to its language; lookup is ASCII case-insensitive (`Go`, `GOLANG`, `Py`); unknown (`rust`), empty and non-ASCII lookalike words return `nil`; no alias belongs to two languages
- [x] add `codeKeyword`, `codeString`, `codeNumber`, `codeComment` to `SpanKinds` with `///` docs
- [x] create internal `CodeLanguage` with the fields from Technical Details, the ten-language table built from shared family constants, and `static func named(_ word: ArraySlice<UInt8>) -> CodeLanguage?`
- [x] write tests that each language's keyword set contains spot-check reserved words, literals and listed contextual keywords, and that SQL is the only case-insensitive language
- [x] run tests; must pass before Task 5

### Task 5: Highlight keywords and numbers

**Files:**
- Create: `Sources/EMinorCore/CodeHighlighter.swift`
- Create: `Tests/EMinorCoreTests/CodeHighlighterTests.swift`

- [x] add the test helper that joins line strings into bytes and line ranges, and returns tokens as `(kind, text)` pairs
- [x] write failing parameterized tests (one row per language) for keywords: whole-word matches only (`func` in Swift yes, `funcs` no, `función` no, PHP `$function` no); SQL `SELECT`/`select` both match; Swift `Func`/`FUNC` and Python `none` do not
- [x] write failing tests for every number case listed in Technical Details (`42`, `3.14`, `0x1F`, `1_000`, `x1`, `.5`, `a.5`, `1.`, `1.2.3`, `1..5`, `0.5.toFixed`, `1e-5`, `$1`)
- [x] create internal `CodeHighlighter` returning `[CodeHighlighter.Token]`; implement word scanning and allocation-free keyword lookup
- [x] run tests; must pass before Task 6

### Task 6: Highlight strings and comments

**Files:**
- Modify: `Sources/EMinorCore/CodeHighlighter.swift`
- Modify: `Tests/EMinorCoreTests/CodeHighlighterTests.swift`

- [x] write failing tests per language row: each delimiter with an escaped delimiter inside (`"a\"b"`); shell `'a\'` ends at the second quote; SQL and YAML `'it''s'` is one string; SQL and YAML `'a\'` end at the second quote (no backslash escapes); Go raw `` `a\` `` ends at the backtick; YAML `It's fine` stays plain while `key: 'v'` is a string; Python `f"x"` and `rb'x'` colour only from the quote; `""` followed by `"` in JS (empty string, then an unterminated one) vs `"""` in Swift/Python; SQL `''''`
- [x] write failing tests for comments: line comments to line end; `#` only at content start or after whitespace (`$#`, `a#b` stay code); PHP `#` and `//`; SQL `--`; keywords and quotes inside comments are not tokenized separately
- [x] write failing tests for line-spanning state: block comments and multi-line strings (`"""`, `'''`, backticks) continue over lines, yield exactly one token per non-empty line, carry over an empty line range without emitting a token, and end at the block's last line; an unterminated single-line string ends at its line end and the next line is tokenized normally
- [x] write failing tests for a backslash at line end: `"a\` ends at the line end; `"""a\` then `b"""` continues; a JS backtick string ending in `\` continues; no token reaches past its line range
- [x] implement string rules, line and block comments, and cross-line state
- [x] write a robustness test: a 1 MiB block of unmatched quotes, comment openers and trailing backslashes returns tokens that each lie inside one line range (no timing assertion)
- [x] run tests; must pass before Task 7

### Task 7: Highlight fenced code blocks in the styler

**Files:**
- Modify: `Sources/EMinorCore/MarkdownStyler+CodeBlocks.swift`
- Modify: `Tests/EMinorCoreTests/MarkdownStylerCodeBlockTests.swift`
- Modify: `Tests/EMinorCoreTests/MarkdownStylerBlockTests.swift`
- Modify: `Tests/EMinorCoreTests/MarkdownStylerRobustnessTests.swift`

- [x] write failing top-level tests with the `Piece` pattern: ```` ```go ```` with a keyword, string and comment; `~~~py`; ```` ```js {.x} ````, ```` ```js{1,3} ```` and ```` ```js\tx ````; a NUL and a lone CR inside a highlighted line (```` "```py\na\u{0} = 'b'\n```" ````, ```` "```py\nx\r'y'\n```" ````) keep token offsets right; unknown and missing language give only `codeBlock`; indented code and inline code are never highlighted; the fence line stays `.syntax`; a fence indented 1–3 spaces keeps deeper indentation in the code; `>` at the start of a top-level content line is code (```` "```sh\n>x\n```" ````); a block comment stops at the closing fence; an unclosed fence highlights to the block's end; CRLF bodies; non-ASCII text before and inside the block
- [x] write failing container tests: in `> ```py` a multi-line `"""` string and a block comment leave every `> ` prefix uncoloured with one highlighted run per line; `"> ```py\n> '''\n>\n> x\n> '''\n> ```"` carries the string over the blank `>` line; a list-item block with a truly empty line inside a multi-line string; a nested quote (`> > ```sh`); a deeper quote prefix on a content line (`>  x` after `>```py`, `   > x`) leaves `>` uncoloured; `"-\t```py"` is highlighted; `"> ```py\n> x\nif y"` and `"- ```py\n  x\n- if b"` leave the last line uncoloured
- [x] map each content line to its source range from `CodeBlock.code` as in Solution Overview, read the info word from `CodeBlock.language`, and append the highlighter's tokens as `ByteSpan`s
- [x] robustness: add fragments (`"""`, `/*`, `'`, `` ` ``, `#`, `--`, a trailing `\`) and one balanced block (```` "```py\nx = '''a\nb''' # c\n```" ````) to the fragment list and the mixed 1 MiB body, keeping its checkbox/link expectations; add an invariant that highlight kinds only appear on runs that also carry `codeBlock`; add a CRLF language-tagged multi-line case to `runsNeverContainALineTerminator` in `MarkdownStylerBlockTests.swift`
- [x] confirm the remaining `MarkdownStylerBlockTests` pass unchanged
- [x] run tests; must pass before Task 8

### Task 8: Code colour and highlight palette in the editor theme

**Files:**
- Modify: `App/EditorTheme.swift`
- Modify: `docs/app-checklist.md`

- [x] reorder `color(for:)` to the precedence in Technical Details and add the code colour and the four highlight colours
- [x] update the existing row "each span kind looks as in the app.md table" for the new kinds, and add rows: each language shows keyword/string/number/comment colours in light and dark mode; unknown language and inline code show only the code colour; fences stay dimmed; code in a block quote keeps the code colour and its `>` stays dimmed; the marker of a list item whose content is code stays secondary; a link around inline code (`` [`x`](a.md) ``) keeps the link colour; a highlighted fence inside a list item; the line after a quoted or listed code block has no code background; an unterminated string stops at its line end; highlighted code keeps column alignment (no weight change); typing inside a block restyles without flicker; Increase Contrast keeps colours readable
- [x] run `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build`; must build without warnings
- [x] run `swift build`, `swift test`, format lint; must pass before Task 9

### Task 9: Verify acceptance criteria

- [x] every row of the spec's language table has passing tests for its comments, strings and at least one keyword (a per-language parameterized test closed the one gap found)
- [x] spec edge cases are covered: `#` word boundary, YAML apostrophes, unterminated strings, escapes at line end, multi-line state across blank lines and ending at the fence, non-ASCII identifiers, unknown/missing info strings, `{` ending the info word, container prefixes never coloured, no code background past a container's end
- [x] run full suite: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- [x] app builds with `xcodebuild`

### Task 10: [Final] Update documentation

- [x] `docs/spec/app.md`: add code highlighting to the "Implemented" status line; fix the spec if implementation revealed any deviation
- [x] `docs/architecture.md`: add `CodeHighlighter` and `CodeLanguage` to the `EMinorCore` row and to "Built so far"
- [x] `AGENTS.md`: only if a new convention emerged (none expected; none emerged)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention, informational only*

**Manual verification:**
- run the updated `docs/app-checklist.md` rows with `make install` in light and dark mode, and with Increase Contrast on
- paste a few real snippets from your own notes per language and check nothing looks badly wrong; misreadings go to `docs/backlog/` rather than growing the lexer ad hoc
