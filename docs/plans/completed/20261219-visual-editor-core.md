# Visual Editor Phase 2a: Core

## Overview

- First of three plans for phase 2 of [the visual editor spec](../spec/visual-editor.md#delivery): 2a the core and app core (this plan), [2b the display and the text view in the app](20261219-visual-editor-display.md), [2c the modes, settings, CLI, protocol, the removal of Preview from the screen and the document changes](20261219-visual-editor-modes.md)
- 2a builds, in `EMinorCore` and `EMinorAppCore` only, everything the app needs to know about a note to show it in Visual and to edit it there: what each source character is (hidden, substituted, replaced by a symbol, left out of the layout), which elements the cursor reveals, which paragraphs to redraw, where the cursor may rest and move, what copy puts on the pasteboard, what assistive apps read, and the rules for editing hidden markers and for when those rules act
- Out of scope: the Return rules, the list keys other than Backspace at an item's text, and the formatting commands (phase 3); the slash menu and format bar (phase 4). 2a delivers only what they will need from the structure (`lineRanges`, `isLastInNote`)
- Nothing ships to users from this plan. The three plans share one branch and are released together, because Visual replaces Preview in one step and no release may lack rendered tables
- Everything here is pure logic, unit tested with `swift test`. The app keeps working as today after every task
- Decided by the maintainer while planning:
  - the parse stays a whole-note parse off the main actor, one at a time (D40); the spec says so. Hidden ranges shift with each edit until a parse lands; a parse of only the changed blocks comes only if the phase 2 manual check of a 1 MiB note feels slow
  - TDD: tests first, from the spec's examples

## Context (from discovery)

- **Spec:** `docs/spec/visual-editor.md`, mainly [What the core delivers](../spec/visual-editor.md#what-the-core-delivers), [Display in Visual](../spec/visual-editor.md#display-in-visual), [Copy and paste](../spec/visual-editor.md#copy-and-paste), [Architecture](../spec/visual-editor.md#architecture), [Cost](../spec/visual-editor.md#cost) and [Testing](../spec/visual-editor.md#testing). The prototype's findings are in `docs/plans/completed/20261217-visual-editor-prototype.md`; its code is on branch `spike-visual-editor` (`8c893e9`) as a reference only
- **Styling today:**
  - `Sources/EMinorCore/Markdown/MarkdownStyler.swift`: `style(_:) -> MarkdownStyling`, one walk (`SpanCollector`, UTF-8 byte spans converted through `TextOffsets`) over the document from `MarkdownDocumentParser.withDocument` (large-stack thread, depth guard, D40)
  - `MarkdownStyling` (`runs`, `checkboxes: [TaskCheckbox]`, `links: [LinkSpan]`, binary-search lookups), `SpanKinds`, `StyleRuns.differences/flatten`, `TextEdit(range:replacement:)`; `TaskCheckbox.range` covers only `[ ]`
  - `MarkdownStyler+Inlines.swift`, `+Blocks.swift`, `+CodeBlocks.swift`, `+BareLinks.swift`; tables, HTML, escapes and wiki links are left unstyled today
- **Preview rendering:** `PreviewRenderer` (+`Blocks`, `Containers`, `Inlines`, `Tables`, `Collector`, `BareLinks`) builds `PreviewDocument` and `PreviewTable` (`alignments`, `rows` of `Cell(text, runs, links)`, `plainText`). The grid in Visual reuses `PreviewTable` as its content; rich text for other apps is the complete markdown rendered by `PreviewRenderer`
- **App core:** `Sources/EMinorAppCore/StylingPipeline.swift` (one parse in flight on a `ThreadExecutor`; `finish` delivers a parse only when no newer text is pending, so under continuous typing in a large note no parse lands), `StylingApplication`, `EditorClick` (checkbox tracking, `⌘`-click links, `opensLinksOnPlainClick` for Preview), `EditorPointer`, `NotePosition`. Every file is wrapped in `#if os(macOS)`
- **Tests:** `Tests/EMinorCoreTests/Markdown/` (`MarkdownStyler*Tests`, `MarkdownStylerRobustnessTests` with its seeded `fragments`, `PreviewRenderer*Tests`, `PreviewRendererRobustnessTests`), `Tests/EMinorAppCoreTests/` (`StylingPipelineTests`, `EditorClickTests`), helpers in `EMinorTestSupport` (`expectSameBytes`, `SeededGenerator`); conventions in `Tests/AGENTS.md`
- **Rules that bind this plan (AGENTS.md):** `EMinorCore` is Linux-safe; `TextOffsets` is the only String/UTF-8/UTF-16 converter; lines only through `LineIterator`; no force unwraps; `///` docs on public API of `EMinorCore` and `EMinorAppCore`; one primary type per file; test files mirror source files; `EMinorAppCore` returns typed values, never user-facing strings; never mix a refactor with a behaviour change

## Development Approach

- **Testing approach: TDD.** Each task writes its failing parameterized tests first (`@Test(arguments:)`), from the spec's examples, then the code
- Branch `visual-editor`, created from `main` once the docs branch `docs/visual-editor-spec` is merged with `--ff-only` (the maintainer's call). 2b and 2c continue on the same branch. Linear history, small commits (`feat:`, `test:`, `refactor:`, `docs:`)
- **CRITICAL: every commit builds**, the app included: a change to a type `App/` uses (`MarkdownStyling`, `StylingPipeline`, `EditorClick`) runs `make app`
- **CRITICAL: every task includes new or updated tests; all tests pass before the next task**
- **CRITICAL: when implementation shows the spec wrong, the spec changes in the same commit**; a change to a decision's rule (D40's delivery) updates `docs/decisions.md` in that commit
- Done per task: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`, and `make app` when a type the app uses changed; `make test-strict` at the end

## Testing Strategy

- Parameterized core tests per element, nesting and edge case, with the spec's examples as cases; byte comparisons with `expectSameBytes`; fixtures with emoji, combining marks and CRLF line endings
- Invariant tests on seeded random bodies built from `MarkdownStylerRobustnessTests.fragments`, as `PreviewRendererRobustnessTests` does: hidden, substituted, replaced and left-out ranges lie inside the text, are sorted and never overlap; an element never loses all its visible content; a character has one state
- Property tests with `SeededGenerator`: after random edits, the shifted model's answers for untouched ranges equal a fresh parse's; every line whose display state differs between an old and a new markup lies inside the redraw ranges
- App core tests for the reveal, cursor, shifting, redraw, rule gate, accessible text and pasteboard rules with plain values, no AppKit. App-core test files mirror their sources in `Tests/EMinorAppCoreTests/Visual/`; `Tests/AGENTS.md` names the new suites

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update this plan, and 2b/2c's assumptions about the API, when implementation deviates

## Solution Overview

- **One parse, one description.** `MarkdownStyler`'s walk also collects a `VisualMarkup`: the elements with their marker ranges and the multi-line blocks (code, table, quote, list) with their line ranges, identities and table content. `MarkdownStyling` carries it, so the display, copy, accessibility and the editing rules read the same parse
- **The base display is built off the main actor.** With each parse the styling also builds the nothing-revealed `VisualDisplay`; reveals are an overlay keyed by identity, so a reveal never rebuilds the whole display
- **The model shifts, the core rules take local inputs.** `VisualModel` (app core) keeps the last markup and display, and the log of edits made since the text it was built from. Lookups apply the log, so a key costs a log append, not a pass over the note. Core rules (`HiddenMarkerEdit`) take only the already-shifted facts they need near the edit (the marker pairs touching it, with whether each is hidden), which the model hands them. Rendered text and complete markdown for copy use a markup that matches the text: the model's when no logged edit touches the copied range, otherwise a synchronous styling, as a click does today
- **Every finished parse lands.** `StylingPipeline` delivers each finished parse with its generation; `VisualModel` accepts one older than the text and replays the logged edits after it, and its style runs are shifted the same way. Under continuous typing the display lags by at most one parse (spec Cost)
- **Synchronous styling only for** a note loaded or reloaded and explicit user actions (click, copy) on a range a logged edit touched; D40's amendment names copy too. Never because of an edit
- **Installing and rejecting parses.** A whole-text replacement is declared: `install(_:forGeneration:)` stores the styling of the new text for the generation it is about to reach, `beginReplacement()` / `endReplacement()` bracket the replacement, and inside them the storage hook advances the generation without logging, so the installed model is current when the first layout asks (2b styles a note before replacing its text). An undeclared whole-text replacement drops the model. A parse older than the model's base generation or older than the last replacement is rejected, so a slow parse of the previous note or one overtaken by a synchronous styling never lands. Log entries are `(range, changeInLength)`, because undo and redo report no replacement text; only character edits are logged, never attribute changes
- **Formatting moves with the markers.** A landed parse older than the text also gives its style runs shifted through the log (`shiftedRuns(of:)`), with ranges touched by logged edits left as the storage has them, and the app writes the differences; `StylingApplication` gains this shifted path. So hiding `**` and drawing the bold come from the same parse, even under continuous typing
- **App core decides.** `RevealState` (what the cursor reveals), `VisualCursor` (caret placement and moves), `EditRuleGate` (whether the editing rules act, and with which edit kind), `VisualModel.redrawRanges` (which paragraphs to redraw), `AccessibleText`, `VisualPasteboard`. 2b wires them into TextKit 2

## Technical Details

- **`VisualMarkup`** (`Sources/EMinorCore/Markdown/VisualMarkup.swift`), `Equatable`, `Sendable`, all ranges UTF-16 `NSRange` of the body:
  - `elements: [VisualElement]`, sorted by start: `kind` (`emphasis`, `strong`, `strikethrough`, `inlineCode`, `link`, `autolink`, `referenceLink`, `image`, `heading(level)`, `setextHeading(level)`, `quoteLine(level)`, `thematicBreak`, `bulletItem(level)`, `taskItem(level, checkbox: TaskCheckbox)`, `numberedItem(level)`), `range`, `markerRanges` (per line; the pair of an inline element as opening and closing; for an item from the bullet through the checkbox), `contentRange`, `textStart` (items), `showsSource` (no visible content: `[](…)`, `****`, `# `, `- `, a quote line with only markers), `id`
  - `blocks: [VisualBlock]`, only multi-line containers: `kind` (`code(isClosed)`, `table`, `quote`, `list`), `lineRanges`, `isLastInNote`, `id`
  - `tables: [VisualTable]`: `blockID`, `firstLine` / `lastLine` exact per GFM, `content: PreviewTable`, `cells` with `sourceRange` per cell; `VisualTable.sourceOffset(forDisplayed:inCell:body:)` maps a displayed character to its source on demand (only a click needs it)
  - `sourceOnly: [NSRange]`: constructs Visual does not draw (escapes, entities, HTML, link reference definitions, footnotes, wiki links, indented code, tables in quotes or lists, markup the styler leaves unstyled, D40); a body not parsed because of its depth is all source
- **Identity:** `VisualID` for a block is its kind plus its ordinal among blocks of that kind; for an element, its containing block's id (or the top level) plus its ordinal there. It holds neither length nor position, so typing, `Return` or deleting inside a block keeps it. Adding a block of the same kind above shifts the ordinals below; a consumer that caches by identity (the grid cache) also compares content, and revealed identities are re-resolved from the cursor when a markup lands
- **`VisualDisplay`** (`VisualDisplay.swift`): built from a markup with nothing revealed, off the main actor; `state(at:revealed:) -> CharacterState` with cases `.shown`, `.hidden`, `.substituted(Character)` (a bullet drawn as `•`, `◦`, `▪` by level, repeating from the fourth), `.replaced(VisualSymbol)` (`checkbox(TaskCheckbox)`, `image`, `grid(tableID)`; the symbol on the first character, the rest hidden), `.leftOut`, `.collapsedLine` (the final line of a table or code block that ends the note with a line break, laid out at almost no height); `runs(in: NSRange, revealed:)` per paragraph; `visibleTextStart`
- **`MarkdownStyling.visual: VisualMarkup`** and `MarkdownStyling.display: VisualDisplay`, filled in the same off-main-actor styling
- **`VisualText`** (`VisualText.swift`): `renderedText(of: NSRange, body:, markup:) -> String` and `completeMarkdown(of:body:markup:) -> String`; rich text is `PreviewRenderer` over the complete markdown (the spec: "built from the same markdown as the private type")
- **`HiddenMarkerEdit`** (`HiddenMarkerEdit.swift`): `edits(for: TextEdit, kind: EditKind, body:, pairs: [MarkerPair]) -> (edits: [TextEdit], selection: NSRange)?` where `pairs` are every inline marker pair that overlaps or touches the edit, already shifted, each with `isHidden` at the time of the edit, supplied by `VisualModel.markerPairs(near:revealed:)` in `O(log n)`. Keeping a pair around the remaining text uses only hidden pairs; removing a pair left empty uses every pair, so a revealed bold word whose whole text is deleted leaves no `****`. The returned edits are non-overlapping ranges in the coordinates of the text before the edit, applied from the end; `nil` when the ordinary edit applies. `itemMarkerBackspace(at:body:) -> (TextEdit, NSRange)?` reads the item from the current line through `LineIterator` and a line-start fence scan for code, so it works on text newer than its styling and in Markdown without a model
- **App core** (`Sources/EMinorAppCore/Visual/`, each file in `#if os(macOS)`): `VisualModel` (generation, edit log, the one state answer, `install(_:forGeneration:)`, `beginReplacement()` / `endReplacement()`, `markerPairs(near:revealed:)`, `redrawRanges(from:to:)`, `markupMatchingText(for:)`, `shiftedRuns(of:)`), `RevealState`, `VisualCursor`, `EditRuleGate`, `AccessibleText`, `VisualPasteboard`. Typed results only; labels are owned by `App/` in 2b
- **Cost budget:**
  - `MarkdownStyler.style` with the markup and the base display: at most 30 % above today on a 1 MiB body in a release build (today about 0.6 s)
  - on the main actor at 1 MiB: an edit (log append) and a lookup under 0.1 ms; a reveal change (overlay plus redraw ranges) under 1 ms; accepting a landed parse under 5 ms
  - measured at the end of Tasks 8 and 11 and again in Task 15 with a temporary executable target (not committed) linking `EMinorCore` and `EMinorAppCore` in release, on a 1 MiB body generated from the robustness fragments with a fixed seed, plus one table-heavy and one list-heavy body

## What Goes Where

- **Implementation Steps:** core and app core types with tests, the D40 amendment, `docs/architecture.md` rows, `Tests/AGENTS.md`
- **Post-Completion:** nothing manual; the manual checks of the spec belong to 2b and 2c

## Implementation Steps

### Task 1: The `VisualMarkup` skeleton

**Files:**
- Create: `Sources/EMinorCore/Markdown/VisualMarkup.swift`, `VisualElement.swift`, `VisualBlock.swift`, `VisualID.swift`
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyling.swift`, `MarkdownStyler.swift`
- Create: `Tests/EMinorCoreTests/Markdown/VisualMarkupTests.swift`

- [x] write failing tests: an empty body and a plain paragraph give an empty markup; an unparsed (too deep) body is all source; `MarkdownStyling` equality includes the markup
- [x] add the value types and `MarkdownStyling.visual` with a default for existing callers
- [x] run `swift test`, `make app` - must pass before task 2

### Task 2: Inline elements

**Files:**
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyler+Inlines.swift`, `MarkdownStyler+BareLinks.swift`
- Create: `Tests/EMinorCoreTests/Markdown/VisualMarkupInlineTests.swift`

- [x] write failing parameterized tests: emphasis (`*`, `_`), strong (`**`, `__`), strikethrough, inline code with backtick runs, inline, reference and auto links, images told apart from links, each with its marker pair and content range; adjacent elements of one kind kept apart (`**a****b**`, `[a](u)[b](v)`); nesting (bold in a link in a heading); `[](…)` and `****` show their source; bare links hide nothing
- [x] write failing tests for the source-only cases: escapes, entities, inline HTML, wiki links, footnote references, and the cases the styler leaves unstyled (D40)
- [x] collect inline elements in the existing walk, converting byte ranges through `TextOffsets`
- [x] run tests - must pass before task 3

### Task 3: Headings, quotes, thematic breaks and list items

**Files:**
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyler+Blocks.swift`
- Create: `Tests/EMinorCoreTests/Markdown/VisualMarkupBlockTests.swift`

- [x] write failing parameterized tests: ATX headings (`# ` hidden, closing `#`s, `# ` alone shows its source), setext headings (underline hidden; a text line followed by `---` is a heading), quote prefixes per line with level (nested, lazy continuation), a quote line with only markers shows its source, thematic breaks (`---`, `***`, `___`, a note that starts with one)
- [x] write failing tests for list items: bullet marker range and level (`-`, `*`, `+`, nesting to 5 levels), task items (marker from the bullet through `[ ]` / `[x]`, the `TaskCheckbox`), numbered items (nothing hidden), `textStart`, `- ` alone shows its source, items in quotes, CRLF bodies; quote and list blocks with their line ranges
- [x] collect them in the walk; link reference definitions, footnotes and HTML blocks are source-only
- [x] run tests - must pass before task 4

### Task 4: Code blocks

**Files:**
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyler+CodeBlocks.swift`
- Create: `Tests/EMinorCoreTests/Markdown/VisualMarkupCodeTests.swift`

- [x] write failing tests: line ranges, fence lines, closed or not (an unclosed fence runs to the end), `isLastInNote` with and without a final line break, an empty block shows its source, indented code is source-only, fences of `~~~` and longer backtick runs
- [x] collect code blocks in the walk
- [x] run tests - must pass before task 5

### Task 5: Share the table cell rendering (refactor)

**Files:**
- Modify: `Sources/EMinorCore/Markdown/PreviewRenderer+Tables.swift`, `PreviewRenderer+Inlines.swift`, `PreviewRenderer+Collector.swift` as needed
- Create: `Sources/EMinorCore/Markdown/TableCellRenderer.swift`

- [x] extract the rendering of one table into a type the styler can call for a single table, without changing Preview's output
- [x] `PreviewRendererTableTests` and the other renderer tests pass unchanged
- [x] run tests - must pass before task 6 (`refactor:` commit)

### Task 6: Tables in the markup

**Files:**
- Create: `Sources/EMinorCore/Markdown/VisualTable.swift`, `MarkdownStyler+Tables.swift`
- Create: `Tests/EMinorCoreTests/Markdown/VisualMarkupTableTests.swift`

- [x] write failing tests: first and last line exact (a paragraph line directly above is not part of it; a line directly under a row is a row; no leading pipes; indented), a table in a quote or list is source-only, `content` equals what `PreviewRenderer` draws for that table alone, every cell's `sourceRange`, `isLastInNote`
- [x] write failing tests for `sourceOffset(forDisplayed:inCell:body:)` on cells with formatting, links, escaped pipes, emoji and combining marks: every displayed character maps to its source character
- [x] collect tables through `TableCellRenderer`
- [x] run tests - must pass before task 7

### Task 7: Identity and changed blocks

**Files:**
- Modify: `Sources/EMinorCore/Markdown/VisualID.swift`, `VisualMarkup.swift`
- Create: `Tests/EMinorCoreTests/Markdown/VisualMarkupIdentityTests.swift`

- [x] write failing tests: typing, `Return` and deleting inside a block keep its id; an edit elsewhere keeps it; a new table above shifts the ordinals below; element ids inside a block are stable under edits in other blocks
- [x] write failing tests for `changedBlocks(from:to:)`: tables and code blocks whose content or lines changed, including text typed against a table, a deleted blank line that joins a paragraph to a table, a typed or deleted closing fence
- [x] implement
- [x] run tests - must pass before task 8

### Task 8: `VisualDisplay`

**Files:**
- Create: `Sources/EMinorCore/Markdown/VisualDisplay.swift`, `VisualSymbol.swift`, `CharacterState.swift`
- Modify: `Sources/EMinorCore/Markdown/MarkdownStyler.swift`, `MarkdownStyling.swift` (the base display built with the styling)
- Create: `Tests/EMinorCoreTests/Markdown/VisualDisplayTests.swift`, `VisualDisplayInvariantTests.swift`

- [x] write failing tests: for each element kind with nothing revealed, the hidden, substituted, replaced and left-out ranges; with the element revealed, none of its; nested elements revealed independently; bullets substituted by level (`-`, `*`, `+`, levels 1–5, repeating from the fourth); a collapsed table is a grid symbol on its first line with its other lines left out; a collapsed code block leaves out its fence lines; the final line of a table or code block that ends the note is `.collapsedLine`; checkbox and image symbols on their first character with the rest hidden; source-only ranges always shown
- [x] write failing tests for `visibleTextStart`: after `# `, after a task's checkbox, the first code line, the first header cell for a note that starts with a table, the start for a note that starts with a thematic break
- [x] write the invariant tests on seeded random bodies
- [x] implement with binary-search lookups and reveals as an overlay; build the base display with the styling, off the main actor
- [x] create the temporary release timing target (not committed) and measure `style` with markup and display on the 1 MiB bodies (budget +30 %); if over budget, stop and replan before task 9
  - release, 1 MiB, median of 9, fixed seed, runs of the pre-Task-1 build (commit `34f7c85`) and of this tree interleaved, before Task 1 / now: random fragments 0.407 / 0.501 s (+23 %), table-heavy 0.340 / 0.432 s (+27 %), list-heavy 0.482 / 0.578 s (+20 %). The first measurement (table-heavy +46 %, same bodies as the re-created target gave +48 %) came mostly from rendering every table cell with its own collector; the cut came from a cell of plain text taken from its source instead of walking its nodes, one collector for a table, the table offsets converted in one pass without a set and dictionary, and a cheaper `StyleRuns.flatten` and bare link pre-check. What is left is the parser's own cost of the cell nodes
- [x] run `swift test`, `make app` - must pass before task 9

### Task 9: Rendered text and complete markdown

**Files:**
- Create: `Sources/EMinorCore/Markdown/VisualText.swift`
- Create: `Tests/EMinorCoreTests/Markdown/VisualTextTests.swift`

- [x] write failing byte tests (`expectSameBytes`) for rendered text: no markers, bullets as drawn, nested items with their indentation, numbers as typed, `☐` / `☑`, an image's alt text, table rows as tab-separated cells, no fence lines, a selection inside a table gives the whole row of every line it touches, a selection of nothing but markers copies those characters; independent of what is revealed
- [x] write failing tests for complete markdown: `ol` of a bold `bold` gives `**ol**`; `[te` of `[text](u)` gives `[te](u)`; strikethrough and inline code with a longer backtick run; nested pairs completed inside out; block markers not completed; emoji and combining marks at the edges; CRLF kept
- [x] write a failing test that rich text built by `PreviewRenderer` from the complete markdown keeps bold, italic, links and lists
- [x] implement
- [x] run tests - must pass before task 10

### Task 10: Rules for editing hidden markers

**Files:**
- Create: `Sources/EMinorCore/Markdown/HiddenMarkerEdit.swift`, `MarkerPair.swift`, `EditKind.swift`
- Create: `Tests/EMinorCoreTests/Markdown/HiddenMarkerEditTests.swift`

- [x] write failing tests from [Editing hidden markers](../spec/visual-editor.md#editing-hidden-markers): deleting `bo` of a bold `bold` leaves a bold `ld`; typing over a selection with one hidden marker keeps the pair; an edit that leaves no text between a pair removes both markers, also when they were visible (`****` never stays); only pairs hidden at the time are kept around the remaining text; a revealed bold word whose whole text is selected and deleted leaves no `****`; cut behaves as delete; a paste is ordinary; heading, bullet and quote markers delete with the text; each result is one edit list for one undo step with the selection after it
- [x] write failing tests for Backspace at the start of an item's text: removes the bullet, number or checkbox marker from the marker start to the text start, keeps the indentation, nested items, in a quote; `nil` inside code (fence scan) and elsewhere; correct on text typed after the last parse (no markup involved)
- [x] implement as pure functions
- [x] run tests - must pass before task 11

### Task 11: `VisualModel` and the pipeline

**Files:**
- Create: `Sources/EMinorAppCore/Visual/VisualModel.swift`
- Modify: `Sources/EMinorAppCore/StylingPipeline.swift`, `StylingApplication.swift`, `App/EditorViewController.swift` (apply shifted runs)
- Create: `Tests/EMinorAppCoreTests/Visual/VisualModelTests.swift`
- Modify: `Tests/EMinorAppCoreTests/StylingPipelineTests.swift`, `StylingApplicationTests.swift`, `docs/decisions.md` (D40's delivery rule), `docs/spec/visual-editor.md` (Cost, if the wording needs it)

- [x] write failing tests: a model for generation N answers for text N; an edit appends `(range, changeInLength)` to the log and every lookup after it applies the log; a range an edit touches (or touches the edge of) shows its source until a parse covers it; a parse for an older generation is accepted and the later edits are replayed on it; a declared replacement with a model installed for its generation leaves that model current, logs nothing and answers for the new text; an undeclared whole-text replacement drops the model, so no answer comes from the old text's model; a parse older than the base generation or than the last replacement (the previous note's parse after a switch, one overtaken by a synchronous styling) is rejected; `markerPairs(near:revealed:)` returns shifted pairs with `isHidden` from the revealed set; `markupMatchingText(for:)` returns the model's markup when no logged edit touches the range and asks for a synchronous styling otherwise
- [x] write failing tests for `redrawRanges(from:to:)` (as `redrawRanges(from:previousRevealed:revealed:)` on the new model, which takes the old model as `from`): a reveal difference; a parse landing (old shifted model against the new one) including ranges that showed source because an edit touched them; a structural change of a table or code block covers every line of the old and the new block; the seeded property test that every line whose display state changed is covered
- [x] write the failing test the spec names: after undo of a character typed against a table and the next parse, the model and display equal those built fresh from the same text
- [x] write failing tests for `shiftedRuns(of:)` (as `VisualModel.shiftedRuns()`): an element untouched by later edits gets its hidden markers and its style from the same older parse; ranges touched by logged edits keep the storage's runs
- [x] write failing pipeline tests: continuous requests while parses finish still deliver each finished parse with its generation (the existing tests that assert older parses are not delivered change); `StylingApplication` applies shifted runs of an older parse; a restyle for a font or theme change uses its own request token and still supersedes parses in flight
- [x] implement; amend D40 (every finished parse is delivered with its generation and its runs are shifted through the edits since; copy joins load and click as synchronous paths)
  - the model is a value type fed by the storage's edit hook (`textDidChange(editedRange:changeInLength:newLength:)`), with the edits composed into disjoint replacements (`VisualEditChanges`); `StylingApplication.shiftedRuns(of:hasMarkedText:storageLength:)` gives the runs to write. `App/EditorViewController.swift` only takes the pipeline's new third closure argument (the restyle token); owning a `VisualModel`, the storage hook and writing the shifted runs are 2b's wiring, because the model has no consumer before the display exists
- [x] measure with the temporary release target: accepting a parse plus `redrawRanges` at 1 MiB (budget 5 ms), including a table added above many tables; if over budget, stop and replan (for example the block diff computed off the main actor next to the parse)
  - release, 1 MiB, median of 9, accept + `redrawRanges`: random fragments 0.7 ms (one character typed mid-note), 1.3 ms (table added at the top, 1657 ranges), 1.1 ms (parse 3 edits old); table-heavy (18,591 tables) 2.5 ms, 3.6 ms (table added at the top), 2.7 ms (parse 3 edits old); list-heavy (89,244 elements) 0.6 ms, 0.9 ms, 1.2 ms. An edit (log append) 0.0002 ms, a lookup 0.0002 ms, a reveal change 0.08-0.15 ms. The first version took 7.3 ms on the table-heavy body: `changedBlocks` allocated line-length arrays and a dictionary per call; comparing lengths in place and walking tables in block order cut it to 2.3 ms
  - a table added above many tables redraws the first character of every table below it (18,592 ranges on the table-heavy body): a grid symbol carries its table's identity, which is an ordinal, so each symbol's state changes. 2b decides whether the grid cache can skip paragraphs whose table content is equal
- [x] run `swift test`, `make app` - must pass before task 12

### Task 12: `RevealState` and `EditRuleGate`

**Files:**
- Create: `Sources/EMinorAppCore/Visual/RevealState.swift`, `EditRuleGate.swift`
- Create: `Tests/EMinorAppCoreTests/Visual/RevealStateTests.swift`, `EditRuleGateTests.swift`

- [x] write failing tests from [When markers appear](../spec/visual-editor.md#when-markers-appear): a cursor in an element or at its edge reveals it; a selection inside one element reveals it, one leaving it reveals nothing; nested elements all reveal; quotes per line; lists only inside the marker; tables and code blocks anywhere in the block, fences included; `⌘A` keeps what is shown; nothing changes while a mouse or `⇧` selection is being made; an opened note reveals nothing until the first click, typing or cursor key, a new or empty note reveals from the start, a reload of the same note keeps revealing enabled; losing focus changes nothing; while text is marked nothing changes, the paragraph being composed shows its source and the block holding it stays revealed; the composition ends when the marked text is gone
- [x] write failing tests for a markup landing: revealed identities are re-resolved from the cursor; in a frozen state (composition, `⇧` selection, `⌘A`) a landing never reveals a different element
- [x] each change reports its cause (edit, cursor or mouse) and which blocks opened or closed, so the scroll rules apply only to the latter
- [x] write failing tests for `EditRuleGate`: given the mode, the pair rules act in Visual only and the item-marker Backspace in both modes; they act for typing, delete, cut and paste kinds; they stand down while undoing or redoing, while text is marked, and during an edit the app makes itself (a checkbox toggle, a rule's own replacement)
- [x] implement both as value types driven by events
- [x] run tests - must pass before task 13

### Task 13: `VisualCursor`

**Files:**
- Create: `Sources/EMinorAppCore/Visual/VisualCursor.swift`
- Modify: `Sources/EMinorAppCore/EditorClick.swift`, `EditorPointer.swift`
- Create: `Tests/EMinorAppCoreTests/Visual/VisualCursorTests.swift`
- Modify: `Tests/EMinorAppCoreTests/EditorClickTests.swift`, `EditorPointerTests.swift`

- [x] write failing tests from [Cursor and mouse](../spec/visual-editor.md#cursor-and-mouse): `←` / `→` move one character, through hidden and left-out characters, and stop at each element edge, never resting between hidden characters; `←` / `→` enter a table or code block at its nearest edge; extending with `⇧` crosses a run of hidden characters together with the visible character after it, in both directions; the opening and a restored cursor land after hidden characters, and an offset on a left-out line snaps to the block's first line
- [x] write failing tests for vertical moves: `↑` / `↓` into a table or code block land on its nearest content line; a column on a list marker or its indentation lands at the item's text start (Visual)
- [x] write failing tests for clicks: the nearer side of the character, also next to hidden markers; `EditorClick` maps a hit on a checkbox symbol (bullet through `[ ]`) to its toggle and a hit on a grid cell to the cell's source character through `sourceOffset`; `EditorPointer` shows the hand over the whole symbol
- [x] implement; `VisualCursor` holds caret placement and moves, `EditorClick` and `EditorPointer` hold what a click or the pointer does
- [x] run `swift test`, `make app` - must pass before task 14

### Task 14: `AccessibleText` and `VisualPasteboard`

**Files:**
- Create: `Sources/EMinorAppCore/Visual/AccessibleText.swift`, `VisualPasteboard.swift`
- Create: `Tests/EMinorAppCoreTests/Visual/AccessibleTextTests.swift`, `VisualPasteboardTests.swift`

- [x] write failing tests for `AccessibleText`: per line range, the displayed text without hidden characters; substituted bullets as drawn; symbols as typed placeholders (`checkbox(isChecked)`, `image`, `table`); offsets mapped both ways and consistent with line ranges; the cursor offset; a reveal change reported for `valueChanged`; in Markdown the storage unchanged
- [x] write failing tests for `VisualPasteboard` from [Copy and paste](../spec/visual-editor.md#copy-and-paste): `⌘C` / `⌘X` in Visual give rendered text, rich text and the private markdown; in Markdown the source; Copy as Markdown the markdown, the whole body without a selection; `⌘C` / `⌘X` without a selection do nothing; a paste prefers the private type, inside code it inserts the rendered text, text from other apps is plain
- [x] implement; `AccessibleText` per line range, never for the whole note; `VisualPasteboard` as typed decisions, the pasteboard itself in 2b
- [x] run tests - must pass before task 15

### Task 15: Verify acceptance criteria

- [x] every item of [What the core delivers](../spec/visual-editor.md#what-the-core-delivers) that phase 2 needs has a type, a function and tests; the Return, list and command rules are listed as phase 3 (the spec's Delivery section lists them under phase 3; 2a builds only `HiddenMarkerEdit` and the item-marker Backspace, and delivers `lineRanges` / `isLastInNote` for them)

  | Item | Type and function | Tests |
  | --- | --- | --- |
  | elements, marker pairs, adjacent elements, images, setext, source for empty elements | `VisualMarkup.elements`, `VisualElement`, `MarkdownStyler+VisualInlines` / `+VisualBlocks` | `VisualMarkupInlineTests`, `VisualMarkupBlockTests` |
  | every character hidden, replaced or left out | `VisualDisplay.state(at:revealed:)`, `VisualDisplayBuilder` | `VisualDisplayTests`, `VisualDisplayInvariantTests` (seeded) |
  | list item markers, `textStart`, level, checkbox and image markers, quote prefixes, thematic breaks | `VisualElement.markerRanges` / `textStart` / `kind` | `VisualMarkupBlockTests`, `VisualMarkupInlineTests` |
  | code blocks with line ranges and closed fence | `VisualBlock.Kind.code(isClosed:)` | `VisualMarkupCodeTests` |
  | tables: exact lines, cell sources, displayed-to-source map, content, identity, changed tables | `VisualTable`, `sourceOffset(forDisplayed:inCell:body:)`, `VisualBlockChanges.changedBlocks` | `VisualMarkupTableTests`, `VisualTableSourceOffsetTests`, `VisualMarkupIdentityTests` |
  | last line and end-of-note flag | `VisualBlock.lineRanges`, `isLastInNote` | `VisualMarkupBlockTests`, `VisualMarkupCodeTests`, `VisualMarkupTableTests` |
  | rendered text and complete markdown | `VisualText` | `VisualTextTests` |
  | parse and per-paragraph answer off the main actor | `MarkdownStyling.display`, `StylingPipeline`, `AccessibleText.line(containing:)` | `StylingPipelineTests`, `AccessibleTextTests`, `VisualModelTests` |
  | edit and pair rules | `HiddenMarkerEdit`, `EditRuleGate` | `HiddenMarkerEditTests`, `EditRuleGateTests` |

  Return, list and command rules and the Format commands are phase 3; the slash menu and format bar phase 4
- [x] measure the cost budget (Technical Details) with the temporary release target and record the numbers here; anything over budget is a ⚠️ with its cause
  - Release, 1 MiB body, fixed seed, median of 5 (style) or 9 (model operations), baseline `34f7c85` in a temporary worktree, runs interleaved three times, the runs agreed within 1 %
  - `MarkdownStyler.style`, before / now: random (the robustness fragments without unclosed fences) 96.7 / 112.3 ms (+16 %); table-heavy 434 / 540 ms (+24 %); list-heavy 607 / 750 ms (+24 %). All within 30 %. The absolute times are lower than the plan's 0.6 s because a random body of fragments is mostly cheap text
  - on the main actor: an edit 0.0002 ms and a lookup 0.0002 ms (limit 0.1 ms); a reveal change under 0.01 ms in this run (0.08 to 0.15 ms measured in Task 11 with real revealed sets; limit 1 ms); accepting a landed parse with the redraw ranges 0.12 ms random, 0.9 ms table-heavy, 1.3 ms list-heavy (limit 5 ms)
  - nothing over budget; the probe target and the worktree are removed and `Package.swift` is unchanged
- [x] run `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`, `make app`
- [x] re-read plans 2b and 2c and correct their assumptions about the API built here (2b: the "From 2a" list as built, the model wiring deferred from Task 11, redraw ranges as exact ranges expanded to paragraphs, the table renumbering point; 2c: `EditRuleGate.Mode` replaced by `NoteOpenMode`)
- [x] ➕ the safety-rule check: `VisualCursor`, `AccessibleText` and `VisualPasteboard` scanned for LF and sliced strings by UTF-16 themselves; that moved to `UTF16Text` in `EMinorCore` (a `refactor:` commit with tests); the other new files use none of the forbidden calls (`Date()`, force unwraps, `split`, `components`, `DispatchQueue`, `isLetter`)

### Task 16: [Final] Update documentation

- [x] `docs/architecture.md`: the new `EMinorCore` and `EMinorAppCore` types in their module rows and in "Built so far"; the styling data flow with the delivery rule
- [x] `Tests/AGENTS.md`: the new suites and the seeded property tests
- [x] move this plan to `docs/plans/completed/` (moved by the orchestrator after the reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

- None for 2a. The manual checks of the spec are rows of `docs/app-checklist.md` added by 2b and 2c
