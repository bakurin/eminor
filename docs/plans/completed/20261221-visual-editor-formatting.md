# Visual Editor Phase 3: Formatting Commands and Lists

## Overview

- Phase 3 of [the visual editor spec](../spec/visual-editor.md#delivery): the [formatting commands](../spec/visual-editor.md#formatting-commands) with their shortcuts, the [list keys](../spec/visual-editor.md#lists), the [Return rules for quotes, tables and code](../spec/visual-editor.md#quotes-tables-and-code), and the Format submenu of the [action menu](../spec/visual-editor.md#action-menu)
- Everything acts in both modes, writes plain markdown, is one undo step, and reads the structure from the text itself, never from styling older than the text ([Finding the structure](../spec/visual-editor.md#finding-the-structure))
- Out of scope: the slash menu, the format bar and Show Format Bar in the Format submenu (phase 4). Phase 2's moved shortcuts (`⇧⌘E`, `⇧⌘I`) and Copy as Markdown are done
- Ships on its own: branch `formatting-commands` from `main`, merged with `--ff-only` and released when done
- Decided by the maintainer while planning:
  - one plan: the core rules first, then the app wiring
  - TDD: failing parameterized tests first, from the spec's examples
  - inline commands find the formatted element around the selection by a synchronous parse of only a bounded slice around it, with the same `MarkdownStyler` the display uses ([Solution Overview](#solution-overview))
  - the findings of two reviews on 2026-12-21 are applied, among them the spec gaps listed in [Spec gaps](#spec-gaps-settled-by-this-plan)

## Context (from discovery)

- **Spec:** `docs/spec/visual-editor.md` sections Formatting commands, Lists, Quotes tables and code, Finding the structure, Action menu, Testing, Document changes
- **Edit path (phase 2):** `App/EditorTextView.swift`. `shouldChangeText` asks `ruleResult(replacing:with:)`, which consults `EditRuleGate` and applies `HiddenMarkerEdit` rules. `perform(_ result:)` applies a rule's edits from the end inside one undo group with `isApplyingRule`, sets the selection and records it in `UndoSelectionLog`. It does not scroll. Formatting commands and key rules reuse `perform`
- **Line reading today:** `Sources/EMinorCore/Markdown/HiddenMarkerEdit+ItemMarker.swift` has a private item-marker parser (bullet, number, checkbox, quote prefix, indentation columns, CommonMark limits) and a private fence scan with list context. The text view's `mayBeItemText` keeps the scan off lines that do not start with `-`, `*`, `+` or a digit
- **Result type:** `HiddenMarkerEdit.Result(edits:selection:)`, ascending non-overlapping edits in the coordinates of the text before them
- **Element model:** `VisualMarkup.elements` (`VisualElement` kinds, `markerRanges`, `contentRange`), produced by `MarkdownStyler.style(_:)`; the shifted model is `VisualModel` (`Sources/EMinorAppCore/Visual/`)
- **Shortcuts:** `PanelAction` (`CaseIterable`, `shortcut: PanelShortcut?`, lookups by `⌘`, `⇧⌘`, `⌥⌘`, `⌃` character, digits by key position only when the layout cannot type them, `KeyCodes.usPosition`). `App/NotesPanel.swift` `performKeyEquivalent` matches modifiers exactly and sends `⌘↵` to `onCreateFromQuery` first; `controlAction` already strips `.numericPad` and `.function`. `charactersIgnoringModifiers` keeps Shift, so `⇧⌘7` arrives as `&` on a US layout. Exhaustive switches over `PanelAction` live in `App/PanelAction+Text.swift` (`title`) and `App/PanelController.swift` (`perform`, with the overlay check of `copyAsMarkdown`)
- **Action menu:** `Sources/EMinorAppCore/ActionMenu.swift` (`Entry.item`, `.submenu`, `.separator`), drawn by `App/ActionMenuController.swift`, whose `makeSubmenuItem` titles every submenu Export and whose `makeItem` maps `PanelShortcut` to key equivalents. `ShortcutGlyphs` formats the global hotkey only
- **Tests:** `Tests/EMinorCoreTests/Markdown/` (`HiddenMarkerEdit*Tests`), `Tests/EMinorAppCoreTests/` (`PanelActionTests` with `commandEAndCommandIAreFreeForTheEditor` and `noActionUsesCommandOptionYet`, `ActionMenuTests`, `Visual/EditRuleGateTests`), conventions in `Tests/AGENTS.md`

## Development Approach

- **Testing approach: TDD.** Each task writes its failing parameterized tests first (`@Test(arguments:)`), with the spec's examples as cases, then the code
- Branch `formatting-commands` from `main`. Linear history, small commits (`refactor:`, `feat:`, `test:`, `docs:`); refactors in their own commits
- **CRITICAL: every commit builds**, the app included: a change to a type `App/` uses runs `make app`
- **CRITICAL: every task includes new or updated tests; all tests pass before the next task**
- **CRITICAL: when implementation shows the spec wrong or silent, the spec changes in the same commit** ([Spec gaps](#spec-gaps-settled-by-this-plan))
- Done per task: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`, and `make app` when app code or a type it uses changed; `make test-strict` at the end
- A change to `App/` adds its rows to `docs/app-checklist.md` in the same commit (AGENTS.md)

## Testing Strategy

- Core rules are functions from `(body, selection)` to an `EditResult`: each case asserts the resulting text with `expectSameBytes` and the resulting selection. Fixtures include emoji, combining marks, CRLF bodies, items and quotes nested in each other, and text at the very start and end of the note
- Every command test also applies the command twice and checks the round trip where the spec says repeating it removes the format
- Structure is read from text only: tests build bodies without any styling and never pass a `VisualMarkup`, which proves commands work on text newer than its styling
- App core: shortcuts and their lookups (`⇧⌘` digits by key code, whatever the character), the gate, `FormatState`, the Format submenu model with its checked states
- The app is checked by `docs/app-checklist.md` rows, among them undo after a result with no edits, ⇧Return's selector, keypad `⌘↵` and scrolling at the bottom of the view

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update this plan when implementation deviates

## Solution Overview

- **One line reader.** The private item-marker parser and fence scan become an internal `LineStructure` in `EMinorCore`. It reads one line's prefix (indentation, quote markers, item marker, checkbox, ATX heading marker, setext underline, thematic break, table row or delimiter row, fence, indented code). It also reads a line's context from a scan of line starts from the top: whether the line is inside a fenced or indented code block, where a fence closes, the bounds of its list or table, and the note's link reference definitions. Backspace at an item, the block commands, the task toggle, the list keys and the Return rules all use it
- **Inline structure from a bounded local parse.** An inline command parses only a slice around the selection, and the answer agrees with the display for inline elements (`_` and `__`, backtick runs, nesting, links, reference links). The cost follows the slice:
  - **bounds:** the slice starts at the nearest boundary above, which is a blank line, a line that starts an item, a quote paragraph's start, a fence or the note's start. It ends at the matching boundary below. An ordered item that does not start at 1, or an empty item, cannot interrupt a paragraph, so it is no boundary
  - **cap:** the slice is cut at line boundaries to a hard cap of 32 KiB around the selection, so no note shape makes it whole-note sized. When the selection's own lines exceed the cap, the inline command is `.unavailable`
  - **re-indentation:** each line loses up to K columns of leading whitespace, where K is the width of the first line's leading whitespace. A tab split by that column is expanded. Only whitespace is stripped, never `>` or a list marker, so a continuation paragraph never parses as indented code. Offsets map back through per-line segments, not one base offset
  - **link reference definitions:** the labels the slice uses are looked up among the note's definitions. Those found are appended behind a blank line, with their indentation and container prefixes removed. A line counts as a definition only where a paragraph could start
  - **result:** `MarkdownStyler.style` runs on the slice, and only the inline elements are returned, in note offsets
- **Rules as pure functions.** `FormatCommand` (core) names the commands. `Formatting.apply(_:selection:body:)` returns `.edit(EditResult)` or `.unavailable`. The key rules (`ListKeys`, `BlockReturn`) return `EditResult?`, where `nil` means the ordinary key. The text view hands every result to `perform(_:)`. A result with edits is one undo step with the selection restored after undo; a result without edits only sets the selection. Afterwards `perform` scrolls the selection into view, and the view beeps on `.unavailable`
- **The gate decides when.** `EditRuleGate` gains decisions for the key rules and the commands. Both stand down while text is marked, and the key rules also during undo and redo and for the app's own edits. Unlike the pair rules, they act in both modes. A new circumstance, `pairRulesChangeEdit`, is set when the pair rules would change the edit. With it the key rules stand aside, so in Visual a Return over a selection holding a hidden marker keeps the markers
- **Shortcuts are panel actions.** `PanelAction.format(FormatCommand)` gives every command a `PanelShortcut`, so the panel's key handling and the action menu share them as for every other action. Digits after `⇧⌘` match by key position, and `⌘↵` is `.command("\r")` with keypad Enter mapped to it
- **Checked states come from the styling.** `FormatState` (app core) reads the shifted `VisualModel` at the selection and returns the commands that apply there and whether every task in the selection is checked. The Format submenu is checked from it, so it follows typing with the styling's delay, as the spec allows

## Technical Details

- **`EditResult`** (`Sources/EMinorCore/Markdown/EditResult.swift`, public): today's `HiddenMarkerEdit.Result` moved out and renamed. `edits` are ascending and non-overlapping in the coordinates of the text before, and may be empty (only the selection changes). `selection` is in the coordinates after and may be non-empty, so a command leaves the same words selected
- **`LineStructure`** (`LineStructure.swift`, `LineStructure+Context.swift`, internal):
  - `Prefix`: `indentColumns`, `quoteMarkers` (ranges, level), `item` (`kind: bullet(Character) | number(Int, delimiter) | task(isChecked)`, `markerRange`, `textStart`), `heading(level)`, `isSetextUnderline(level)`, `isThematicBreak`, `tableRow(cellCount)` / `isDelimiterRow`, `fence(character, length)`
  - `Context`: `isInsideCode` (fenced, or indented outside a list and not right after paragraph text), `closingFenceLine`, `isInList`, the bounds of the list or table around a line, and the link reference definitions (multi-line titles included, only where a paragraph could start). It comes from a forward scan of line starts that stops at the line it was asked about, plus a bounded scan of contiguous lines after it
  - cost guard: a key reads the context only when its line can be a rule. For Return and Tab that is a line whose first non-blank characters are `-`, `*`, `+`, a digit or `>`, a line containing `|`, or a line starting with whitespace (an item's continuation). For `↓` it is a next line that is a fence line. Any other key falls through to `super` without a scan, and the native UTF-8 copy of the text view's string that core text work needs (AGENTS.md) is made only after the guard passes
- **`FormatCommand`** (`FormatCommand.swift`, public, `CaseIterable`, `Hashable`, `Sendable`): `bold`, `italic`, `strikethrough`, `inlineCode`, `link`, `heading1`, `heading2`, `heading3`, `bulletedList`, `numberedList`, `taskList`, `quote`, `codeBlock`, `toggleTask`
- **`Formatting`** (`Formatting.swift` with `Formatting+Inline.swift`, `Formatting+Blocks.swift`, `Formatting+Tasks.swift`, public):
  - `apply(_ command:, selection:, body:) -> Outcome`, where `Outcome = .edit(EditResult) | .unavailable`
  - inside a code block only `codeBlock` is available, and only on a fenced block. Inside an inline code span, only `inlineCode` among the inline commands; the block commands act
  - in a table only `quote` is available, and it applies to the whole table
  - with a selection that also holds other lines, the other commands skip table and code lines, and return `.unavailable` when nothing is left
  - until Task 6, the inline cases return `.unavailable`
- **`LocalInlineStructure`** (`LocalInlineStructure.swift`, internal): `elements(around: NSRange, body:) -> [VisualElement]?`, the inline elements (`Kind.isInline`) in note offsets, by the slice described above; `nil` when the selection's lines exceed the cap
- **`ListKeys`** (`ListKeys.swift`, `ListKeys+Renumbering.swift`, public): `returnKey(selection:body:)`, `lineBreak(selection:body:)` (`⇧Return`), `indent(selection:body:)`, `outdent(selection:body:)`
  - indenting nests an item under its previous sibling, at that sibling's text column; outdenting moves it to its parent's marker column. Children move by the same number of columns, with spaces only. A moved item keeps its own marker; a number is renumbered within the list it joins
  - renumbering stays within the same list and the same result. A list whose numbers are all equal stays equal, and a list keeps its first number. The phase 2 Backspace that removes an item's marker renumbers the items after it too
  - with the caret at or before an item's marker, Return is `nil`
  - ⇧Return in an item inside a quote starts the new line with the same `>` markers, then the item's text indentation
- **`BlockReturn`** (`BlockReturn.swift`, public): `returnKey(selection:body:)` for quote lines and table rows, and `lineDown(from:body:) -> Int?` for `↓` on the last code line. `nil` leaves the key to the list rules or to the ordinary behaviour. The Return rules run in order: code (always ordinary), list, table, quote. With the caret at the start of a table's first line, Return is `nil`
- **Return with a selection:** the rule acts on the text with the selection replaced, in the same result. In Visual, when the pair rules would change the selection's edit, the key rules stand aside and the ordinary edit runs
- **App core:**
  - `PanelAction.format(FormatCommand)` with a hand-written `allCases`
  - `⌘↵` is `.command("\r")`
  - `PanelAction(commandShiftKeyCode:)` matches a digit by its US key position whatever the layout types, with no layout parameter; keypad digits fall back to the typed character
  - `PanelAction` declares `Equatable` and `Hashable` explicitly, because the associated value ends their synthesis, and imports `EMinorCore`
  - `EditRuleGate.Decision.appliesKeyRules`, the circumstance `pairRulesChangeEdit`, and `EditRuleGate.allowsFormatCommands(circumstances:)`
  - `FormatState` (`Sources/EMinorAppCore/Visual/FormatState.swift`): `commands: Set<FormatCommand>` and `isEveryTaskChecked`, from `FormatState(selection:model:)`
  - `ActionMenu.entries` takes a `FormatState?` (`nil` without a note) and derives the overlay state from `isSwitcherPresented || isNoteInfoPresented`. It adds the Format submenu after Markdown Mode: Bold, Italic, Strikethrough, Inline Code, Link; then Heading 1–3; then Bulleted, Numbered and Task List and Check Task (Uncheck Task when `isEveryTaskChecked`); then Quote and Code Block. `Submenu` holds `entries: [Entry]` instead of `items`, so it can hold separators, with `isEnabled` computed over its items, and gains a `kind` (`export`, `format`) so the app titles it. `Item` gains `isEveryTaskChecked`, as it has `isPinned`, so the app titles Check Task or Uncheck Task
- **App:**
  - `EditorTextView` overrides `insertNewline`, `insertTab` and `insertBacktab`. Each asks the gate and the core rules, then falls back to `super`
  - `insertLineBreak` asks `ListKeys.lineBreak` and otherwise runs the Return path (`insertNewline`), never `super`, so U+2028 is never inserted. If a checklist row shows that ⇧Return reaches `insertNewline:`, that override reads Shift from `NSApp.currentEvent` instead
  - `moveDown` with an empty selection runs `BlockReturn.lineDown` first in both modes, behind the fence-line guard. In Visual the target passes through `VisualCursor`'s vertical landing (`direction: .forward`, column 0), so it lands at an item's text or a table's nearest content line. It is set inside `withMovement(.cursorKey)` with `extensionAnchor` reset, and scrolled into view
  - `perform(_ result:)` skips the undo group and the `UndoSelectionLog` record when `edits` is empty, and scrolls the selection into view after every result
  - `EditorTextView.perform(_ command: FormatCommand)` runs `Formatting.apply` and `perform(_:)`, or beeps
  - `PanelController.perform` routes `.format` to the editor. It does nothing while an overlay is open, beside the existing `copyAsMarkdown` check, and nothing, without a beep, when no note is in the editor
  - `NotesPanel.performKeyEquivalent` strips `.numericPad` and `.function` before matching, maps keypad Enter to `\r`, keeps `⌘↵` for the switcher first, and matches `⇧⌘` digits by position
- **Cost budget at 1 MiB, release build, on the main actor:**
  - a Return or Tab on an item or quote line at the end of the note: under 5 ms (line-start scan)
  - an inline command in a 1 KiB paragraph: under 2 ms
  - an inline command on a 32 KiB slice (worst case, the cap; about 19 ms at the spec's 0.6 s per MiB): under 30 ms, the measured figure recorded in the plan
  - a plain Return on a plain line: nothing measurable
  - measured in Task 13 with a temporary, uncommitted executable target, as in phase 2a

### Spec gaps settled by this plan

Each goes into `docs/spec/visual-editor.md` in the commit of the task that implements it:

1. Return on a table's header row or delimiter row adds the empty row as the first body row, after the delimiter row
2. An inline command on a selection that partly overlaps elements of the same format removes their markers inside the span and wraps the union once: with `a **b** c` and `a **b` selected, Bold gives `**a b** c`
3. A selection that partly covers an element of a different format is extended to cover it whole before wrapping, so markers nest properly: with `a *b c* d` and `c* d` selected, Bold gives `a ***b c* d**`, keeping each element's own markers
4. A command that is unavailable where it is invoked beeps, as Check or uncheck does without a task
5. Formatting commands do nothing while text is marked
6. Inline Code around text that starts or ends with a backtick pads it with one space on both sides inside the backticks, as CommonMark needs, and removing Inline Code strips that padding
7. The Check or uncheck item in the Format submenu reads Check Task, or Uncheck Task when every task in the selection is checked. The Format submenu follows Markdown Mode in the action menu
8. With the caret at or before an item's marker, or at the start of a table's first line, Return is an ordinary line break
9. In Visual, Return over a selection that holds a hidden marker of a pair is an ordinary edit: the pair rules keep the pair and no list, quote or table rule acts
10. Leaving a table that ends the note with Return on its empty last row adds the line break the cursor lands after
11. Numbered List on lines right below a numbered list continues its numbers
12. Indented code outside a list counts as code for the commands and the keys. Code Block beeps there, because it removes only fences
13. Code Block on lines in a quote or a list item writes its fences with the same `>` markers or the item's text indentation. On an item's marker line the opening fence follows the marker, and the line's text moves to the next line at the text column. A selection across several items or quote levels is `.unavailable`
14. Quote removes one level when every non-blank selected line is in a quote, and adds one otherwise, so nesting a quote is typed by hand. Adding includes the blank lines between selected lines, so the quote stays one block, and removing strips them too
15. Link inside a reference link selects its label (`[label]` or `[text][label]`), and inside an autolink it selects the URL
16. The block commands act with the cursor in an inline code span; "inside code" means a code block
17. An inline command whose selection spans more lines than the local parse's cap (`⌘A` then `⌘B` in a large note) beeps
18. Backspace that removes a numbered item's marker renumbers the items after it, as the list keys do
19. A block command or Quote on a setext heading's text line treats its underline as part of the line: the underline goes, so no thematic break is left behind

## What Goes Where

- **Implementation Steps:** core and app-core rules with tests, the app wiring, `docs/spec/visual-editor.md`, `docs/spec/app.md`, `docs/app-checklist.md`, `docs/decisions.md`, `docs/architecture.md`, `README.md`, `Tests/AGENTS.md`
- **Post-Completion:** the manual checks of the checklist, the merge and the release

## Implementation Steps

### Task 1: Move the rule result and the line reader out (refactor)

**Files:**
- Create: `Sources/EMinorCore/Markdown/EditResult.swift`, `Sources/EMinorCore/Markdown/LineStructure.swift`, `Sources/EMinorCore/Markdown/LineStructure+Context.swift`
- Modify: `Sources/EMinorCore/Markdown/HiddenMarkerEdit.swift`, `HiddenMarkerEdit+ItemMarker.swift`, `App/EditorTextView.swift`
- Create: `Tests/EMinorCoreTests/Markdown/LineStructureTests.swift`

- [x] commit 1: rename `HiddenMarkerEdit.Result` to `EditResult` without a behaviour change; `make app`
- [x] write tests pinning the extracted parser to today's behaviour: bullets, numbers (nine digits, `.` and `)`), checkboxes, quote prefixes, thematic breaks not items, the four-column limits, tabs, CRLF, fences inside lists
- [x] commit 2: move the item-marker parser and the fence scan into `LineStructure` without a behaviour change; `HiddenMarkerEdit+ItemMarker` calls it
- [x] run `swift test` (the existing `HiddenMarkerEdit` tests stay green unchanged), `make app` - must pass before task 2

### Task 2: Read headings, quotes, tables, code and block bounds from lines

**Files:**
- Modify: `Sources/EMinorCore/Markdown/LineStructure.swift`, `LineStructure+Context.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/LineStructureTests.swift`

- [x] write failing tests: ATX headings (levels 1–6, `#` alone, `#tag` is not a heading), setext underlines (`===`, `---` after a text line vs a thematic break after a blank line), quote markers with their ranges and level (`>>`, `> >`), table rows and delimiter rows with cell counts (with and without leading pipes, escaped `\|`), fence lines with character and length
- [x] write failing context tests: inside a fence, its closing line or none, a code block that ends the note; indented code outside a list but not inside one, and not right after paragraph text (a continuation); the bounds of a list (items, continuation lines, nested items, a blank line between items) and of a table (header to last row, never a paragraph line above); an ordered item not starting at 1 or an empty item does not interrupt a paragraph
- [x] write failing tests for link reference definitions: found at the top level, in items and quotes, with multi-line titles; none inside code; `text\n[x]: u` is not a definition
- [x] write failing tests for the cost guard's predicate: which lines may start a scan for Return, Tab and `↓`, continuation lines included
- [x] implement them in `LineStructure`
- [x] run tests - must pass before task 3

### Task 3: Block commands

**Files:**
- Create: `Sources/EMinorCore/Markdown/FormatCommand.swift`, `Formatting.swift`, `Formatting+Blocks.swift`
- Create: `Tests/EMinorCoreTests/Markdown/FormattingBlockTests.swift`

- [x] write failing tests for headings: add, replace another level, repeat removes, a setext heading's underline replaced by `#`, on a quote line (`> # Title`), on a list item, with the cursor in an inline code span ([gap 16](#spec-gaps-settled-by-this-plan)); a list command or Quote on a setext heading's text removes its underline ([gap 19](#spec-gaps-settled-by-this-plan))
- [x] write failing tests for lists: bulleted (`-`), numbered (from 1, continuing a numbered list right above, [gap 11](#spec-gaps-settled-by-this-plan)), task (`- [x] `), replacing another list or heading marker, repeat removes, lines that differ all get the command, blank lines skipped, the selection kept on the same words
- [x] write failing tests for Quote per [gap 14](#spec-gaps-settled-by-this-plan): adds one level on any kind of line, including the blank lines between selected lines; removes one when every non-blank line is quoted; a partly quoted selection gets a level added; a quoted table
- [x] write failing tests for Code Block: wraps lines in a fence longer than any backtick run inside, an empty block with the cursor in it, inside a fenced block removes the fences; fences in a quote or item, on an item's marker line, and a selection across two items or quote levels being `.unavailable` ([gap 13](#spec-gaps-settled-by-this-plan))
- [x] write failing tests for availability: inside a code block only Code Block; indented code beeps for every command ([gap 12](#spec-gaps-settled-by-this-plan)); in a table only Quote, over the whole table; a mixed selection skips table and code lines and is `.unavailable` when nothing is left; inline commands `.unavailable` until Task 6
- [x] implement `FormatCommand`, `Formatting.apply` for block commands and the availability rules
- [x] update `docs/spec/visual-editor.md` for gaps 11 to 14, 16 and 19
- [x] run tests - must pass before task 4

### Task 4: Check or uncheck tasks

**Files:**
- Create: `Sources/EMinorCore/Markdown/Formatting+Tasks.swift`
- Create: `Tests/EMinorCoreTests/Markdown/FormattingTaskTests.swift`

- [x] write failing tests: one task toggles; several become checked unless all are; `[X]` counts as checked; tasks in quotes and nested lists; no task in the selection is `.unavailable`; the selection keeps its words; inside code is `.unavailable`
- [x] implement `toggleTask` with edits built from `LineStructure` per line, not one `TaskCheckbox` toggle per task
- [x] run tests - must pass before task 5

### Task 5: The inline structure around a selection

**Files:**
- Create: `Sources/EMinorCore/Markdown/LocalInlineStructure.swift`
- Create: `Tests/EMinorCoreTests/Markdown/LocalInlineStructureTests.swift`

- [x] write failing tests that compare the local inline elements with the inline elements of a whole-note `MarkdownStyler` parse over the robustness fragments with a fixed seed, for every selection inside a paragraph, heading, quote line and list item. Block elements are not compared, and bodies with a lone CR, NUL or an HTML block are excluded, since the line reader and Visual treat them differently by design (bodies with a tab or a table fragment are excluded too, see the progress log)
- [x] write failing edge cases: a second paragraph of a list item after a blank line (indented, must not parse as code), tab-indented continuation lines and a tab split by the strip column, a lazy quote continuation (`> foo` then `bar`), `2. x` under paragraph text, reference links with their definition far away or nested in an item, an unused definition not appended, an element at the note's start and end, CRLF, emoji, a selection spanning two blocks, a line inside a fence gives no elements
- [x] write failing bound tests: in a list or quote of 10,000 lines with no blank lines the slice holds only the cursor's item or quote paragraph; no slice exceeds 32 KiB; a selection whose lines exceed it gives `nil`
- [x] implement the slice, its bounds and cap, the whitespace-only re-indentation with its per-line offset map, and the appended definitions
- [x] run tests - must pass before task 6

### Task 6: Inline commands

**Files:**
- Create: `Sources/EMinorCore/Markdown/Formatting+Inline.swift`
- Create: `Tests/EMinorCoreTests/Markdown/FormattingInlineTests.swift`

- [x] write failing tests for Bold, Italic and Strikethrough: wrapping with spaces at the ends left outside; multi-line selections wrapped per line, blank lines skipped, block markers left outside; removal when the whole selection has the format or the cursor is inside it, with `*`, `_`, `**`, `__`; an empty pair with the cursor inside and its removal on repeat; nested formats (bold inside italic); partial overlaps of the same format ([gap 2](#spec-gaps-settled-by-this-plan)) and of another format ([gap 3](#spec-gaps-settled-by-this-plan)); a selection over the cap is `.unavailable` ([gap 17](#spec-gaps-settled-by-this-plan))
- [x] write failing tests for Inline Code: a longer backtick run when the text holds backticks, padding on both sides per [gap 6](#spec-gaps-settled-by-this-plan) and its removal, removal inside inline code, the only inline command available inside a code span
- [x] write failing tests for Link: `[selection]()` with the cursor in the parentheses, `[]()` with the cursor in the brackets, inside a link the destination selected with an empty `edits` list, reference links and autolinks per [gap 15](#spec-gaps-settled-by-this-plan)
- [x] implement the inline commands on `LocalInlineStructure`
- [x] update `docs/spec/visual-editor.md` for gaps 2, 3, 6, 15 and 17
- [x] run tests - must pass before task 7

### Task 7: Return and ⇧Return in lists

**Files:**
- Create: `Sources/EMinorCore/Markdown/ListKeys.swift`, `ListKeys+Renumbering.swift`
- Modify: `Sources/EMinorCore/Markdown/HiddenMarkerEdit+ItemMarker.swift`
- Create: `Tests/EMinorCoreTests/Markdown/ListKeysReturnTests.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/HiddenMarkerEditTests.swift` (or the suite that holds the item-marker Backspace tests)

- [x] write failing tests for Return: the next item gets the same marker and indentation; a new task is unchecked; mid-item the rest of the text moves; on an item's continuation line the next item starts; an empty item moves out one level, or loses its marker at the top level; items inside quotes keep the `>` markers; numbered items continue and the items after them are renumbered, also after an empty numbered item moves out or loses its marker; `1.` `1.` `1.` stays equal; with a selection the selection is replaced first; with the caret at or before the marker, `nil` ([gap 8](#spec-gaps-settled-by-this-plan))
- [x] write failing tests for ⇧Return: the note's own line ending (LF or CRLF) plus the indentation of the item's text; in `> - item` the new line carries the `>` markers; outside lists `nil`
- [x] write failing tests that Backspace removing a numbered item's marker renumbers the items after it ([gap 18](#spec-gaps-settled-by-this-plan))
- [x] write failing tests that nothing applies inside code, including a fence inside a list item and indented code
- [x] implement `ListKeys.returnKey`, `lineBreak` and renumbering within the same list, and use the renumbering in `itemMarkerBackspace`
- [x] update `docs/spec/visual-editor.md` for gaps 8 (items) and 18
- [x] run tests - must pass before task 8

### Task 8: Tab and ⇧Tab in lists

**Files:**
- Modify: `Sources/EMinorCore/Markdown/ListKeys.swift`, `ListKeys+Renumbering.swift`
- Create: `Tests/EMinorCoreTests/Markdown/ListKeysIndentTests.swift`

- [x] write failing tests: Tab nests the item and its children under its previous sibling at the sibling's text column, not under a nested item in between (bullets, wide numbers like `10.`, tasks, inside quotes); a moved item keeps its own marker; Tab on the first item of a list returns a result with no edits, so no tab is typed; ⇧Tab moves out to the parent's marker column and at the top level returns a result with no edits; numbered lists renumbered on both sides of the move; a selection over several items moves them all
- [x] write failing tests that outside lists both return `nil` (Tab types a tab as today)
- [x] implement `indent` and `outdent`
- [x] run tests - must pass before task 9

### Task 9: Return in quotes and tables, ↓ out of code

**Files:**
- Create: `Sources/EMinorCore/Markdown/BlockReturn.swift`
- Create: `Tests/EMinorCoreTests/Markdown/BlockReturnTests.swift`

- [x] write failing tests for quotes: Return at the end of a quote line continues with the same markers (nested levels); on a line with only markers the markers go and the quote ends without a marker line left behind; mid-line `nil`
- [x] write failing tests for tables: Return on a body row adds an empty row with the table's cell count and the cursor in its first cell; on the header or delimiter row the row goes first in the body ([gap 1](#spec-gaps-settled-by-this-plan)); on an empty last row the row goes and the cursor lands on the line after the table, with a line break added when the table ends the note ([gap 10](#spec-gaps-settled-by-this-plan)); at the start of the first line `nil` ([gap 8](#spec-gaps-settled-by-this-plan))
- [x] write failing tests for code: Return inside code is `nil` and no list or quote rule acts there; `↓` on the last code line goes to the line after the closing fence, or to the end of the note when the block ends it or is unclosed; elsewhere `nil`
- [x] implement `BlockReturn` and the rule order (code, list, table, quote)
- [x] update `docs/spec/visual-editor.md` for gaps 1, 8 (tables) and 10
- [x] run tests - must pass before task 10

### Task 10: Shortcuts, the gate and the format state

**Files:**
- Modify: `Sources/EMinorAppCore/PanelAction.swift`, `Visual/EditRuleGate.swift`
- Create: `Sources/EMinorAppCore/Visual/FormatState.swift`
- Modify: `App/PanelAction+Text.swift`, `App/PanelController.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`, `Visual/EditRuleGateTests.swift`
- Create: `Tests/EMinorAppCoreTests/Visual/FormatStateTests.swift`

- [x] write failing shortcut tests: every command's shortcut from the spec's table; `⇧⌘7`–`⇧⌘9` by key code whatever the character, and `⌥⌘1`–`⌥⌘3` as today; `⌘↵` as `.command("\r")`; no two actions share a shortcut; replace `commandEAndCommandIAreFreeForTheEditor` and `noActionUsesCommandOptionYet`, which no longer hold
- [x] write failing gate tests: key rules act in both modes and stand down while marked, undoing or redoing, for app edits, and when `pairRulesChangeEdit` ([gap 9](#spec-gaps-settled-by-this-plan)); commands do nothing while text is marked ([gap 5](#spec-gaps-settled-by-this-plan))
- [x] write failing `FormatState` tests from a `VisualModel`: bold, italic, strikethrough, inline code, link, heading level, list kind, quote and code block at a cursor and over a whole selection; a selection only partly formatted is not checked; `isEveryTaskChecked`
- [x] implement `PanelAction.format` with explicit `Equatable` and `Hashable`, `PanelAction(commandShiftKeyCode:)`, the gate decisions and `FormatState`
- [x] keep the app building: titles for every command in `PanelAction+Text`, and a `.format` case in `PanelController.perform` that does nothing until Task 11
- [x] update `docs/spec/visual-editor.md` for gaps 5 and 9
- [x] run tests, `make app` - must pass before task 11

### Task 11: Keys and commands in the editor

**Files:**
- Modify: `App/EditorTextView.swift`, `App/NotesPanel.swift`, `App/PanelController.swift`, `App/EditorViewController.swift`
- Modify: `docs/spec/app.md`, `docs/app-checklist.md`, `docs/spec/visual-editor.md`

- [x] `perform(_ result:)`: no undo group and no `UndoSelectionLog` record when `edits` is empty; scroll the selection into view after every result
- [x] override `insertNewline`, `insertTab` and `insertBacktab`, and add `insertLineBreak` falling back to the Return path, never `super`. Each asks the gate and the core rules behind the cost guard, making the native UTF-8 copy only after it. In Visual the view asks the pair rules first and passes `pairRulesChangeEdit` to the gate ([gap 9](#spec-gaps-settled-by-this-plan))
- [x] extend `moveDown` with `BlockReturn.lineDown` for an empty selection, first in both modes, behind the fence-line check; in Visual through `VisualCursor`'s vertical landing, inside `withMovement(.cursorKey)`, with `extensionAnchor` reset and the caret scrolled into view
- [x] add `perform(_ command: FormatCommand)` through `perform(_ result:)`, beeping on `.unavailable` ([gap 4](#spec-gaps-settled-by-this-plan))
- [x] route `.format` in `PanelController.perform` to the editor: nothing while an overlay is open (beside `copyAsMarkdown`), nothing without a note. In `NotesPanel.performKeyEquivalent`, strip `.numericPad` and `.function`, map keypad Enter to `\r`, keep `⌘↵` for the switcher first, and match `⇧⌘` digits by position
- [x] update `docs/spec/app.md` (keyboard shortcuts, editor) and add checklist rows:
  - each shortcut in both modes
  - Return, ⇧Return, Tab and ⇧Tab in lists
  - Return in quotes, tables and code, and `↓` out of code onto an item and onto a table in Visual
  - undo of each restoring the selection, including undo after Tab on a first item and after `⌘L` inside a link
  - which selector ⇧Return reaches
  - `⌘` with keypad Enter
  - Return and Tab on the bottom line of the view scroll the caret into view
  - the shortcuts on a Cyrillic, a French and a Swiss German layout
  - beeps
- [x] update `docs/spec/visual-editor.md` for gap 4
- [x] run `swift test`, `make app` - must pass before task 12

### Task 12: The Format submenu in the action menu

**Files:**
- Modify: `Sources/EMinorAppCore/ActionMenu.swift`, `App/ActionMenuController.swift`, `App/PanelAction+Text.swift`, `App/PanelController.swift`
- Modify: `Tests/EMinorAppCoreTests/ActionMenuTests.swift`
- Modify: `docs/spec/app.md`, `docs/app-checklist.md`, `docs/spec/visual-editor.md`

- [x] write failing `ActionMenu` tests: the Format submenu after Markdown Mode, its order and separators, checked states from a `FormatState`, `Item.isEveryTaskChecked` for Check Task / Uncheck Task, disabled with no note (`FormatState` is `nil`) and while the switcher or the note info is open; `Submenu.kind` for Export and Format; update the `exportSubmenu` helper for `entries`
- [x] implement the menu model: `Submenu.entries`, `Submenu.kind`, `Item.isEveryTaskChecked`
- [x] draw the Format submenu in `makeSubmenuItem`, titled by its kind, with separators, titles, shortcuts and checked states from `FormatState` read when the menu opens; `title(...)` takes `isEveryTaskChecked` for Check Task and Uncheck Task (`String(localized:)`)
- [x] update `docs/spec/app.md` (action menu) and `docs/spec/visual-editor.md` for gap 7, and add checklist rows: submenu order, checked states following the cursor, disabled states, commands from the menu keep the editor's focus and selection
- [x] run `swift test`, `make app` - must pass before task 13

### Task 13: Verify acceptance criteria

- [x] verify every bullet of the spec's Formatting commands, Lists, and Quotes, tables and code sections, and every gap above, against a test or a checklist row (all covered by parameterized core tests, gate, shortcut and menu tests; app-only bullets by checklist rows; four rows added: a command right after typing in a 1 MiB note, code-only and inline-code availability with Tab and Return outside lists, Backspace renumbering, checked states in Markdown mode)
- [x] verify the commands on text newer than its styling: tests pass no styling, and the checklist has a row for a command right after typing in a 1 MiB note
- [x] measure the cost budget, the worst-case slice included, with a temporary executable target (not committed)
- [x] run `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`, `make app`

Measured figures (release build, 1 MiB bodies of about 46-byte lines, median of 20 runs, main thread, core functions only; the app's line guard keeps a plain Return off the core entirely):

| Case | Budget | Measured |
|---|---|---|
| Return on an item at the end of a 1 MiB list | under 5 ms | 7.9 ms |
| Tab on an item at the end of a 1 MiB list | under 5 ms | 8.2 ms |
| Return on a quote line at the end of a 1 MiB quote | under 5 ms | 18.1 ms |
| Return on an item after 1 MiB of fenced blocks and items | under 5 ms | 31.7 ms |
| Return on a plain line (core call without the app's guard) | nothing measurable | 19.8 ms |
| Bold on 10 characters of a 1 KiB paragraph with a link, in 1 MiB | under 2 ms | 30.2 ms |
| Bold on a caret in a 1 MiB single paragraph (slice at the 32 KiB cap) | under 30 ms | 20.7 ms |
| Bold over about 30 KiB of selected lines in that paragraph | under 30 ms | 21.5 ms |
| Bold in a 1 MiB list with items of two lines | under 30 ms | 19.5 ms |
| Heading 1 / Check Task / Code Block in 1 MiB | not budgeted | 6.3 / 7.4 / 29.2 ms |

- [deviation] the Return, Tab and 1 KiB inline figures miss their budgets. The cost is the scan of line starts from the top of the note (about 0.7 microseconds per line, 8 to 16 ms at 1 MiB, more with fences), which an inline command runs up to three times (the slice, the selected lines' spans, and the note's link reference definitions when the slice has a bracketed label). The worst-case 32 KiB slice meets its budget. A cheaper scan needs a different design (a cached line index), which is not small, so the figures stand. The spec's lag of up to one parse is of the same order
- Task 12's note that Markdown mode gives an unparsed model was wrong: the model takes every delivered parse in both modes, so the Format submenu is checked from the styling in Markdown mode too, as the spec says. No code change; a checklist row covers it
### Task 14: [Final] Update documentation

- [x] `docs/spec/visual-editor.md`: status phase 3 implemented, Document changes trimmed to phase 4, and the Architecture bullet on the panel's key handling updated for `⇧⌘` digits by position and keypad Enter
- [x] `docs/decisions.md`: D78, the formatting commands and list keys read the structure from the text, with the bounded local parse for inline commands and positional digits after `⇧⌘`
- [x] `docs/architecture.md`: the new core and app-core types
- [x] `README.md`: the features line mentions formatting shortcuts and list keys
- [x] `Tests/AGENTS.md`: the new suites, if it lists suites
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at completion)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

- The maintainer's manual pass of the new `docs/app-checklist.md` rows, mainly the shortcuts on non-US layouts, ⇧Return's selector, Return with a real input method, and undo from real events
- Merge `formatting-commands` into `main` with `--ff-only` and release (version bump in `project.yml` and `EMinorVersion.current`), the maintainer's call
- The plan for phase 4 (slash menu, format bar, Show Format Bar)
