# Visual Editor Phase 4: Slash Menu and Format Bar

## Overview

- Phase 4 of [the visual editor spec](../spec/visual-editor.md#delivery): the [slash menu](../spec/visual-editor.md#slash-menu), the [format bar](../spec/visual-editor.md#format-bar), the `formatBar` setting ([Settings, CLI and control protocol](../spec/visual-editor.md#settings-cli-and-control-protocol)), Show Format Bar in the action menu's Format submenu ([Action menu](../spec/visual-editor.md#action-menu)), and the [Document changes](../spec/visual-editor.md#document-changes)
- Both act in both modes and write plain markdown through the phase 3 commands (`Formatting.apply`) and two new insertions (Table, Horizontal Rule). Choosing a slash item is one undo step
- Out of scope: everything listed under the spec's "Not in scope"; the open questions of phase 2 stay open
- Ships on its own: branch `visual-editor-slash-menu-format-bar` from `main`, merged with `--ff-only` and released when done
- Decided by the maintainer while planning:
  - one plan for both features: the core and app-core rules first, then the app views
  - TDD: failing parameterized tests first, from the spec's examples
  - the format bar's disabled states come from the styling, as its pressed states do; where the styling cannot tell (indented code, HTML blocks, tables inside quotes and lists) buttons stay enabled and a click beeps; while the styling is stale the bar keeps its last pressed states ([gap 8](#spec-gaps-settled-by-this-plan))
  - whether a typed `/` opens the menu is read from the text (`LineStructure`, `LocalInlineStructure`), as the commands do (D78), behind a cheap check on the bridged string
  - the slash menu is a borderless child window of the panel that never becomes key
  - a slash item never removes a format ([gap 12](#spec-gaps-settled-by-this-plan))
  - the findings of two plan reviews and an external review on 2026-12-21 are applied

## Context (from discovery)

- **Spec:** `docs/spec/visual-editor.md` sections Slash menu, Format bar, Action menu, Settings CLI and control protocol, Finding the structure, Testing, Document changes
- **Commands (phase 3):** `FormatCommand` and `Formatting.apply(_:selection:body:) -> Outcome` (`.edit(EditResult)` / `.unavailable`) in `Sources/EMinorCore/Markdown/`; `LineStructure` (prefix, context, code, HTML, tables, definitions, cost guard) and `LocalInlineStructure` (bounded slice parse) read the structure from the text. `LineStructure.ItemMarker.textColumn` counts a task's checkbox (6 for `- [ ] `); an item's content column is the marker plus its spaces (2). `EditResult` holds ascending non-overlapping edits in the coordinates before and the selection in the coordinates after. `FormattingEditContractTests.isValid(_:bodyLength:)` checks a result's contract
- **Editor:** `App/EditorTextView.swift`: `shouldChangeText` is the single place for edits and calls the single closure `willChange?(range, replacement)` for every allowed edit (today `EditorViewController` uses it for `coordinator.announceEdit`); the private `perform(_ result:)` applies a result as one undo step with the selection restored after undo, and scrolls it into view; `perform(_ command: FormatCommand)` lives on the text view and `EditorViewController.perform(_:)` forwards to it. The text view observes `NSUndoManagerWillUndoChange` / `WillRedoChange`. ⇧Return arrives as `insertNewline:` with Shift only on the event (the private `isShiftReturnEvent`). `insertNewline`, `insertTab`, `insertBacktab`, `moveUp`, `moveDown` and `insertText` are overridden
- **Editor controller:** `App/EditorViewController.swift`: `textViewDidChangeSelection` returns early while `coordinator.hasPendingEdit`; `textDidEdit()` runs after every edit. `textView(_:doCommandBy:)` answers `cancelOperation` (hides the panel) before any text view override; `NotesPanel.cancelOperation` is not reached while the editor is first responder
- **Gate and filters:** `Sources/EMinorAppCore/Visual/EditRuleGate.swift` (`decision(for:circumstances:)`, `allowsFormatCommands`), `KeyRuleFilter.swift` (cheap checks on the bridged `NSString` before any core scan)
- **Checked states:** `Sources/EMinorAppCore/Visual/FormatState.swift` (`commands`, `isEveryTaskChecked`, from the shifted `VisualModel` through `markupMatchingText`; today it filters every element per command, which is fine when the menu opens but not per keystroke). `VisualMarkupIndex` (internal) answers `elementIndices(touching:in:)` and `blockIndices(touching:in:)` by position. `VisualMarkup.blocks` holds fenced `code`, `table`, `quote` and `list`; `sourceOnly` holds unlabelled ranges (HTML, indented code, tables in containers, escapes)
- **Action menu:** `Sources/EMinorAppCore/ActionMenu.swift` (`Entry.item / .submenu / .separator`, `Submenu.kind`, the Format submenu after Markdown Mode), drawn by `App/ActionMenuController.swift`; titles in `App/PanelAction+Text.swift` (`FormatCommand.title(isEveryTaskChecked:)` among them); actions in `App/PanelController.swift`, whose `actionMenuClosed` restores key and opacity after the menu and refocuses the editor after `.format`
- **Settings:** a boolean like `hideScrollBars` runs through `SettingKey` (`allCases` is the key list), `UserSettings`, `ConfigFile` (a case in its value conversion switch), `Settings` and `SettingReport` (`EMinorCLIKit`), `SettingsController+Writes` (async throwing `setX`), `PanelSettings` (`SettingsController` calls `applyPanelSettings` only when `PanelSettings` changes), `AppController.applyPanelSettings` → `PanelController.configure(_:)`, `App/Settings/` (Panel tab) and `docs/spec/settings.md`. `AppController` owns `SettingsController` (`access` tells whether the settings can be written); the panel reaches it through closures such as `onOpenSettings`
- **Shortcuts:** `ShortcutGlyphs.string(for: Shortcut)` formats the global hotkey; `Shortcut.init?(modifiers:key:)` is failable and `Shortcut.Key` has no `,`, `[` or `]`; `PanelShortcut` is the panel actions' shortcut type
- **Fuzzy match:** `Sources/EMinorCore/FuzzyMatch.swift` is internal; `SwitcherRanking` (public) folds titles once through `SearchText` and ranks a query
- **Panel:** minimum size 320 × 240 pt (`NotesPanel.minimumSize`), non-activating
- **Tests:** `Tests/EMinorCoreTests/Markdown/`, `Tests/EMinorAppCoreTests/` (`ActionMenuTests`, `PanelActionTests`, `ShortcutGlyphsTests`, `Visual/EditRuleGateTests`, `Visual/FormatStateTests`, `SettingsControllerTests`, `SettingsControllerWriteTests`), `Tests/EMinorCLIKitTests/` (config commands); `Tests/AGENTS.md` lists the formatting suites by name

## Development Approach

- **Testing approach: TDD.** Each task writes its failing parameterized tests first (`@Test(arguments:)`), with the spec's examples as cases, then the code
- Tests use Swift Testing and hand-written fakes, as AGENTS.md requires; the generic planning rules' testify, moq and synctest are Go tools and do not apply here
- Branch `visual-editor-slash-menu-format-bar` from `main`. Linear history, small commits (`refactor:`, `feat:`, `test:`, `docs:`); refactors in their own commits
- **CRITICAL: every commit builds**, the app included: a change to a type `App/` uses runs `make app`, and a new case of an enum `App/` switches over lands with its `App/` cases
- **CRITICAL: every task includes new or updated tests; all tests pass before the next task**
- **CRITICAL: when implementation shows the spec wrong or silent, the spec changes in the same commit** ([Spec gaps](#spec-gaps-settled-by-this-plan))
- Done per task: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`, and `make app` when app code or a type it uses changed; `make test-strict` at the end
- A change to `App/` adds its rows to `docs/app-checklist.md` in the same commit (AGENTS.md)

## Testing Strategy

- Core rules are functions from `(body, range)` to an outcome: each case asserts the resulting text with `expectSameBytes` and the resulting selection, and every slash result passes `FormattingEditContractTests.isValid`. Fixtures include emoji, combining marks, CRLF bodies, quotes, bullet, numbered and task items, and text at the very start and end of the note. Every inserted code block and rule, and every top-level table, is re-parsed with `MarkdownStyler` to prove it is what it claims and that the surrounding blocks are intact. Tables in quotes and items are source-only in `VisualMarkup`, so there the tests check the lines (markers, columns, blank lines) and that the quote or item still holds them. The single undo step is an editor property: core tests check one contract-valid `EditResult`, and a checklist row checks the undo
- The trigger and the slash commands read the structure from text only: tests pass no styling
- App core: the menu model (trigger range fed by edits, filter, ranking, selection, keys, closing), the trigger prefilter, the menu's placement, the gate, the bar's states (stale styling included) and its overflow layout, the action menu entries, `PanelSettings` and the settings write
- CLI: `config get`, `set`, `unset` and `list` for `formatBar`, its position in `list`, invalid values
- The app is checked by `docs/app-checklist.md` rows: the child window's focus and clicks, Esc and ⇧Return, the bar's clicks and menus keeping the focus, overflow, layouts

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update this plan when implementation deviates

## Solution Overview

- **The setting first.** `formatBar` is a boolean like `hideScrollBars`: core parsing and writing, the CLI's `config get / set / unset / list` (after `openNotesIn`), `PanelSettings.showsFormatBar` so a change from any source reaches the panel, the Settings window's Panel tab. The config format and the CLI only gain a key, so no version changes
- **The trigger is read from the text, behind a cheap check.** `SlashTriggerFilter.mayOpen(slashAt:text:)` (app core) checks the bridged `NSString`: the character before the `/` is a line start, a space, a tab or `>`. Only then does the app copy the body and ask `SlashTrigger.opens(slashAt:body:)` (core): never inside code (fenced, indented, HTML block, inline code span), a link, an image, a link reference definition or a table. Code, HTML, definitions and tables come from `LineStructure`; links, images and code spans from `LocalInlineStructure`, which runs only when the line checks pass. The app asks only for a typed `/` (`EditKind.typing`, one character) with no marked text before the insertion, so a paste or an input method's commit never opens it
- **Slash items are core commands.** `SlashCommand` (core) names the eleven items. `command.apply(trigger:body:)` first checks `SlashTrigger.opens` at the trigger, so the place rules are written once. It removes the trigger text (the `/` and the filter) and runs the command on the text that is left, returning one `EditResult` in the coordinates of the original text, so choosing is one undo step. Headings, lists, Quote and Link run `Formatting.apply`, except that an item never removes a format the line already has. Code Block, Table and Horizontal Rule replace the line when only container prefixes precede the trigger, and otherwise go on their own lines after it, at the container's content column, with the blank lines markdown needs
- **The menu is an app-core model fed by edits.** `SlashMenu` (app core) holds the trigger range (the `/` and what was typed after it), extended by insertions at its end or right after the `/`, shrunk by deletions inside it, shifted by edits before it, and closed by an edit at or over the `/` or past the range. `EditorTextView.willChange` feeds it every edit; after each edit (`textDidEdit`) and on every other selection change the caret's position decides whether it stays open. It turns `↑`, `↓`, `Return`, `Tab` and `Esc` into actions. Item titles come from `App/` (`String(localized:)`), so app core holds no user-facing strings (D35). Ranking uses a new public `TitleRanking` in the core, built like `SwitcherRanking`
- **The menu window never takes the focus.** A borderless `NSPanel` subclass that returns `false` from `canBecomeKey` and `canBecomeMain`, added as a child window of the notes panel, placed by a tested app-core function under the `/`'s rectangle (above it when the screen's visible frame has no room below), kept inside the visible frame. The editor keeps first responder; the menu's keys are routed in `textView(_:doCommandBy:)`, which already handles Esc, with ⇧Return told apart by the key event. A click on a row chooses it without activating anything
- **The bar reads the styling, by position.** `FormatBar` (app core) turns `FormatState` into pressed and enabled states. `FormatState` looks elements and blocks up through `VisualMarkupIndex`, so a refresh per keystroke does not grow with the note, and says whether the styling matches the text near the selection. While it does not, the bar keeps its last pressed states and enables every button, so B and H do not flicker while typing; a click that turns out unavailable beeps, as the command does. `FormatBarLayout` (app core) decides how many buttons fit and which go into the overflow menu
- **Show Format Bar is a panel action.** `PanelAction.toggleFormatBar` (no shortcut) calls a closure `AppController` gives the panel, which writes the setting through `SettingsController`, as the Settings window does. The Format submenu ends with a separator and Show Format Bar, checked while the bar is on and enabled while the settings can be written

## Technical Details

- **`formatBar` setting:**
  - `SettingKey.formatBar = "formatBar"`, after `openNotesIn` in `allCases`, so `config list` prints it last; `ConfigFile`'s value conversion switch handles it with the other booleans
  - `UserSettings.showsFormatBar: Bool`, default `false`; JSON `true` / `false`; missing or `null` takes the default without a warning; anything else invalid with the same warning as `hideScrollBars`
  - `config set formatBar true|false` (another value is `invalid_argument`, exit 1), `config unset formatBar`; `get` and `list` print the stored boolean
  - `PanelSettings.showsFormatBar`, so `SettingsController` calls `applyPanelSettings` when only `formatBar` changes; `PanelController.configure(_:)` applies it from Task 8
  - `SettingsController.setShowsFormatBar(_:)` in `SettingsController+Writes.swift`
  - an app started before this change ignores the key as unknown, as for any newer key
- **`SlashTriggerFilter.mayOpen(slashAt offset: Int, text: NSString) -> Bool`** (`Sources/EMinorAppCore/Visual/SlashTriggerFilter.swift`, public): the character at `offset` is `/`, and the one before is none, LF, CR, space, tab or `>`. Nothing else is read, so `12/17` costs nothing
- **`SlashTrigger.opens(slashAt offset: Int, body: String) -> Bool`** (`Sources/EMinorCore/Markdown/SlashTrigger.swift`, public):
  - the character before the `/` is a line start, a space or tab, or the end of the line's quote markers; after an item's marker or checkbox there is always a space
  - not on a line inside a fenced or indented code block or an HTML block, not on a link reference definition line, and not on a table row, a pipe-less line directly under a table included (`LineStructure` context)
  - not inside an inline code span, link, image, reference link or autolink (`LocalInlineStructure.elements(around:)`, asked only after the line checks pass; `nil` from its cap means the menu does not open)
- **`SlashCommand`** (`Sources/EMinorCore/Markdown/SlashCommand.swift`, public, `CaseIterable`, `Hashable`, `Sendable`), in the spec's order: `heading1`, `heading2`, `heading3`, `bulletedList`, `numberedList`, `taskList`, `quote`, `codeBlock`, `table`, `horizontalRule`, `link`. `formatCommand: FormatCommand?` gives the command whose title and shortcut the menu shows (`nil` for Table and Horizontal Rule)
- **`command.apply(trigger: NSRange, body:) -> Formatting.Outcome`** (`SlashCommand.swift`, `SlashCommand+Insertions.swift`):
  - `.unavailable` when `SlashTrigger.opens(slashAt: trigger.location, body:)` is `false` (the text changed under an open menu into code, a link or a table)
  - removes `trigger`, then runs the command on the text that is left with the caret at the trigger's start, and folds the removal and the command's edits into one `EditResult` against the original text: a command edit that starts or ends at the removed position merges with the removal into one replacement; one that spans the position grows by the trigger's length; the others shift past it. The text after the merged edits equals the text after the command, so the command's selection is used as it is
  - headings, lists, Quote and Link: `Formatting.apply` with an empty selection, except that an item whose format the line already has only removes the trigger ([gap 12](#spec-gaps-settled-by-this-plan)): `/h1` on a heading 1, `/bullet` on a bullet, `/numbered` on a numbered item, `/task` on a task, `/quote` on a quoted line. A task is not a bullet: `/bullet` on a task and `/task` on a bullet change the marker, as the commands do, and so do another heading level or list kind. `.unavailable` from the command stays `.unavailable`, and the menu beeps and leaves the trigger text as it is
  - **placement** of Code Block, Table and Horizontal Rule is decided by what precedes the trigger on its line:
    - only container prefixes (quote markers, a bullet or number marker) or nothing: the block replaces the line, and any text after the trigger moves to the line after the block. Code Block there is `Formatting.apply(.codeBlock)` on the emptied line
    - other text: the block goes on its own lines after the line, or after the underline when the line is a setext heading's text, Code Block included
    - on a bare task item (only `- [ ] ` before the trigger) all three are `.unavailable`, as `⌥⌘C` is there
  - **columns:** in a quote the block's lines carry its markers; in an item they start at the item's content column (the marker and its spaces, before any checkbox: column 2 for `- [ ] `), so a fence is no lazy paragraph text and a table or rule after a blank line is no indented code. Any other leading whitespace of the trigger's line is dropped, so `    /hr` does not become indented code
  - text after the trigger moves to the line after the block with its leading whitespace dropped, and the whitespace before the trigger is dropped from the line it leaves: `foo /code bar` gives `foo`, the block, `bar`; `- /code bar` gives the item's block and `bar` below it
  - Code Block on its own lines: an empty fenced block with the caret on its code line
  - Table: a header row with two empty cells, the delimiter row and one empty body row (`|  |  |`, `| --- | --- |`, `|  |  |`), the caret between the two spaces of the first header cell, so typing `a` gives `| a |`
  - Horizontal Rule: `---`, and the caret on the line after it, which is added when the rule ends the note. On a bare bullet item that it replaces, the rule takes a character other than the bullet's (`- ***`, `* ---`), so it stays an item holding a rule and never becomes a thematic break that eats the marker
  - blank lines: a blank line separates a table or rule from paragraph text directly above (also when the trigger's emptied line sits right under a paragraph), so a rule is no setext underline and a table takes no paragraph line as its header. A blank line follows a table or rule when the next line has text, so that line joins neither the table nor a paragraph. A table in a quote or item shows as source in Visual (spec l.52)
- **`TitleRanking`** (`Sources/EMinorCore/TitleRanking.swift`, public, `Sendable`): `init(_ titles: [String])` folds the titles once through `SearchText`; `rank(_ query: String) -> [Int]` returns the indices of the titles that match in score order, ties in the titles' order. Every whitespace-separated word of the query must match (`FuzzyMatch.score`, internal), and the scores add up, as in the switcher
- **`SlashMenu`** (`Sources/EMinorAppCore/SlashMenu.swift`, public, value type):
  - `init(slashAt anchor: Int, items: [Item])`, where `Item` is a `SlashCommand` and its title; opens with the trigger range `anchor..<anchor + 1`, the filter empty, all items listed and none selected
  - `apply(edit range: NSRange, replacementLength: Int) -> Bool`: an edit wholly before the anchor shifts the range; an insertion at `anchor + 1` or at the range's end, or anywhere between, extends it; a deletion or replacement wholly inside the filter shrinks or replaces it; an insertion at `anchor` (before the `/`), an edit that covers the `/`, and an edit that reaches past the range's end close it. Returns `false` when closed
  - `update(selection: NSRange, text: NSString) -> Bool`: closes when the selection is not a caret, or the caret is outside `anchor + 1 ... end`. Otherwise the filter is the text after the `/` within the range. It closes when the filter starts with a space, holds a line break, or nothing matches
  - typing a non-empty filter selects the best match; ties keep the menu's order. Deleting the filter back to empty lists all items with none selected. `↑` / `↓` move the selection and wrap at the ends; with nothing selected, `↓` selects the first item and `↑` the last
  - `handle(_ key: Key) -> Action` with `Key = up | down | returnKey | tab | escape | otherCommand` and `Action = choose(SlashCommand, trigger: NSRange) | close | closeAndPassThrough | handled`: `Return` and `Tab` choose the selected item, or close and pass the key on when none is selected; `Esc` closes without passing on; any other command (`⇧Return`, `⇧Tab`) closes and passes on
  - marked text: while text is marked the editor does not route keys to the menu (the input method gets them) and does not update the model on selection changes; the composition's edits, its commit included, reach the model through `apply(edit:)` like any other edit inside the filter
- **`SlashMenuPlacement.frame(anchorRect: CGRect, menuSize: CGSize, visibleFrame: CGRect, gap: CGFloat) -> CGRect`** (`Sources/EMinorAppCore/SlashMenuPlacement.swift`, public): below the anchor's line when it fits, above it otherwise, then clamped horizontally and vertically into the visible frame; screen coordinates
- **Gate:** `EditRuleGate.allowsSlashMenu(circumstances:) -> Bool`: never while text is marked, while undoing or redoing, or for the app's own edits; the caller asks only for a typed `/`
- **`FormatState`:**
  - `commands`, `isEveryTaskChecked` and the new `availableCommands` read only the elements and blocks touching the selection, through `VisualMarkupIndex.elementIndices(touching:in:)` and `blockIndices(touching:in:)`
  - `isCurrent: Bool`: whether the styling matches the text near the selection (`markupMatchingText` returned a markup)
  - `availableCommands: Set<FormatCommand>` from the styling, where it can tell: with the selection inside one fenced code block only `codeBlock`; inside an inline code span away from its edges the block commands and `inlineCode`; inside one table block only `quote`; a selection that reaches beyond one code block or table, and everything else, all commands. Indented code, HTML blocks and tables inside quotes and lists are not told apart by the styling, so their buttons stay enabled and a click beeps. When not `isCurrent`, all commands
- **`FormatBar`** (`Sources/EMinorAppCore/FormatBar.swift`, public):
  - `Button`: `headingMenu`, `bold`, `italic`, `strikethrough`, `inlineCode`, `link`, `bulletedList`, `numberedList`, `taskList`, `quote`, `codeBlock`, in the spec's order; `commands` gives the button's `FormatCommand`s (Heading 1–3 for the heading menu)
  - `State` (pressed buttons, checked heading level, enabled buttons) from `State(formatState:previous:)`: pressed from `commands`, the heading menu pressed when a heading command is checked; enabled from `availableCommands`, the heading menu when any heading command is available. When the format state is not current, the pressed states and the heading level of `previous` are kept and every button is enabled
- **`FormatBarLayout.visibleCount(buttonWidths: [CGFloat], spacing:, overflowWidth:, available:) -> Int`** (`Sources/EMinorAppCore/FormatBarLayout.swift`, public): all buttons when they fit, otherwise as many leading buttons as fit beside the overflow button; at least zero
- **`ShortcutGlyphs`:** `Shortcut.init?(_ panelShortcut: PanelShortcut)` (an extension in `EMinorAppCore`; `Shortcut.Key` is not widened, because it defines which global hotkeys parse), so the menu rows and the bar's tooltips reuse `string(for:)`; actions whose key `Shortcut` cannot express (`,`, `[`, `]`) give `nil`, and none of them is a format command
- **`ActionMenu`:** `entries(…, showsFormatBar: Bool = false, canChangeSettings: Bool = false)`; the Format submenu ends with `.separator` and `PanelAction.toggleFormatBar`, checked by `showsFormatBar` and enabled by `canChangeSettings`, independent of the note and the overlays, so the submenu stays enabled without a note
- **App:**
  - `EditorTextView` gains an internal `perform(_ command: SlashCommand, trigger:)` that runs `command.apply` and the private `perform(_ result:)`, or beeps on `.unavailable`, and an internal `isShiftReturnEvent` (today private)
  - `SlashMenuWindow` (`App/SlashMenu/SlashMenuWindow.swift`): borderless, non-activating, `canBecomeKey` and `canBecomeMain` `false`, `hidesOnDeactivate` as the panel, a child of the notes panel. `SlashMenuView` (`App/SlashMenu/SlashMenuView.swift`): rows with the title and the shortcut glyphs, the selected row highlighted, scrolled into view, rows `acceptsFirstMouse` so a click chooses at once; accessibility: role list, rows as elements, and an announcement of the selected item's title when it changes
  - titles: `FormatCommand.title()` through `formatCommand` for nine items; Table and Horizontal Rule get their own `String(localized:)` titles in `App/SlashCommand+Text.swift`
  - `SlashMenuController` (`App/SlashMenu/SlashMenuController.swift`): owns the window and the `SlashMenu` model. It opens after `insertText` of a typed `/` when there was no marked text before the insertion, the gate allows, `SlashTriggerFilter.mayOpen` passes and `SlashTrigger.opens` agrees on the native body. `willChange` calls both `coordinator.announceEdit` and the menu's `apply(edit:)`; the menu's `update(selection:text:)` runs from `textDidEdit` after an edit and from `textViewDidChangeSelection` for other selection changes. It places the window with `SlashMenuPlacement` from `firstRect(forCharacterRange:)` of the `/`, again when the view scrolls, resizes or reflows. It closes on the events of [gap 3](#spec-gaps-settled-by-this-plan), undo and redo through the text view's existing undo observers included
  - `EditorViewController.textView(_:doCommandBy:)`: while the menu is open it hands `moveUp:`, `moveDown:`, `insertNewline:` (keypad Enter included), `insertTab:` and `cancelOperation:` to the menu first. `insertNewline:` with ⇧ on the current key event (`isShiftReturnEvent`), `insertLineBreak:` and `insertBacktab:` are `otherCommand`: the menu closes and they run as usual. Esc closes the menu and is consumed, so the panel stays. `NotesPanel` and `EditorTextView` are not changed for Esc
  - `FormatBarView` (`App/FormatBar/FormatBarView.swift`): one row below the scroll view, buttons with SF Symbols, `refusesFirstResponder`, tooltips "Bold ⌘B" from `PanelAction+Text` and `ShortcutGlyphs`, accessibility labels; the heading menu is a pull-down with Heading 1–3 checked from the state; the overflow is a pull-down with the remaining buttons as menu items. Both pull-downs restore key and opacity when they close and refocus the editor, as `actionMenuClosed` does for the action menu (shared, not copied). Buttons act through `EditorViewController.perform(_ command:)`, so the focus and the selection stay in the editor
  - `EditorViewController` shows the bar when `showsFormatBar` is on and a note is in the editor (not the placeholder), and refreshes its `FormatBar.State` from `textDidEdit`, non-edit selection changes, styling deliveries and mode switches. The switcher and the note info cover it
  - `AppController` gives the panel `onToggleFormatBar` and `canChangeSettings` closures, following `onOpenSettings`; `PanelController.perform(.toggleFormatBar)` calls the first, and `actionMenuClosed` refocuses the editor after it too. A write that fails although the settings could be written beeps and is logged in the `settings` category (no note content); the Settings window shows the config file's state the next time it opens
  - Settings ▸ Panel: Show format bar toggle
- **Cost budget at 1 MiB, release build, on the main actor:** a typed `/` after a space in a paragraph at the end of the note: under 30 ms (the native copy, the line-start scan and the bounded slice, as for an inline command); a typed `/` after a letter: nothing measurable (the prefilter reads one character); a keystroke in the filter: under 1 ms; a bar refresh: under 1 ms (index lookups); choosing an item: under 60 ms (the trigger check and the command). Measured in Task 10 with a temporary, uncommitted executable target, as in phase 3

### Spec gaps settled by this plan

Each goes into `docs/spec/visual-editor.md` (or `settings.md`, `app.md`) in the commit of the task that implements it:

1. The filter is what was typed after the `/`: text the caret moves into is not part of it, and the menu closes when the caret leaves the `/` and the filter. When a Code Block, Table or Horizontal Rule is inserted, text after the trigger on its line moves to the line after the block, and the whitespace around the trigger goes
2. A `/` right after a line's quote markers opens the menu, as at the start of a line
3. The menu closes when a line break enters the filter, an edit inserts before or covers the `/`, undo or redo runs, another note is shown, the mode switches, an overlay opens, the note is reloaded, the panel hides or resigns key, a click lands outside the menu, or the `/` scrolls out of view. While the `/` is visible the menu moves with it
4. A filter of several words matches an item when every word matches its title, as in the switcher. Ties keep the menu's order. Deleting the filter back to empty selects nothing. `↑` / `↓` wrap; with nothing selected `↓` selects the first item and `↑` the last
5. Code Block from the menu, after other text on the line, inserts an empty block on its own lines after it (after the underline of a setext heading), unlike `⌥⌘C`, which wraps the line; with only container prefixes before the `/` it replaces the line; on a bare task item it beeps, as `⌥⌘C` does
6. Code Block, Table and Horizontal Rule start at their container's content column: after a quote's markers, at an item's content column before any checkbox, with other leading whitespace dropped. Table and Horizontal Rule are separated by blank lines from paragraph text above and below, and on a bare task item they beep. A table in a quote or item shows as source in Visual. On a bare bullet item the rule uses another character than the bullet, so the item stays. On a setext heading's text line the block goes after the underline
7. An item that is unavailable where it is chosen beeps, closes the menu and leaves the `/` and the filter as typed
8. The bar's buttons are disabled from the styling: inside a fenced code block all but Code Block, inside inline code the inline buttons but Inline Code, inside a table all but Quote. Indented code, HTML blocks and tables inside quotes and lists keep their buttons enabled, and a click there beeps. Until the styling catches up with the text near the selection, the bar keeps its last pressed states and every button is enabled
9. The heading menu holds Heading 1–3, checked by the level at the selection, and its button appears pressed on a heading. The overflow menu holds the buttons that do not fit, in the same order, with their checked states
10. Show Format Bar is enabled whenever the settings can be written, also without a note and while an overlay is open, so the Format submenu stays enabled then; it is disabled when `config.json` is invalid or newer, as the Settings window's controls are. A write that fails anyway beeps
11. VoiceOver hears the selected item's title when the menu's selection changes, because the focus stays in the editor
12. A slash item never removes a format: on a line that already has it, choosing only removes the `/` and the filter. A task is not a bullet, so `/bullet` on a task and `/task` on a bullet change the marker, as another heading level or list kind does
13. While the menu is open, `⇧Return` and `⇧Tab` close it and act as usual; keypad Enter acts as `Return`, and with ⇧ as `⇧Return`. A `/` committed by an input method does not open the menu

## What Goes Where

- **Implementation Steps:** core, CLI and app-core rules with tests, the app views and wiring, `docs/spec/visual-editor.md`, `docs/spec/settings.md`, `docs/spec/app.md`, `docs/app-checklist.md`, `docs/decisions.md`, `docs/architecture.md`, `README.md`, `Tests/AGENTS.md`
- **Post-Completion:** the manual checks of the checklist, the merge and the release

## Implementation Steps

### Task 1: The `formatBar` setting

**Files:**
- Modify: `Sources/EMinorCore/SettingKey.swift`, `Sources/EMinorCore/UserSettings.swift`, `Sources/EMinorCore/ConfigFile.swift`
- Modify: `Sources/EMinorCLIKit/Settings.swift`, `Sources/EMinorCLIKit/SettingReport.swift`
- Modify: `Sources/EMinorAppCore/PanelSettings.swift`, `Sources/EMinorAppCore/SettingsController+Writes.swift`
- Modify: the matching tests in `Tests/EMinorCoreTests/`, `Tests/EMinorCLIKitTests/`, and `Tests/EMinorAppCoreTests/SettingsControllerTests.swift`, `SettingsControllerWriteTests.swift`
- Modify: `docs/spec/settings.md`

- [x] write failing core tests: `formatBar` missing or `null` means `false` without a warning; `true` and `false` read; a string or number is invalid with the boolean warning and the default; writing it preserves the other keys and their values
- [x] write failing CLI tests: `config set formatBar true|false`, another value as `invalid_argument` (exit 1), `config unset formatBar`, `get`, `list` printing it after `openNotesIn`, JSON output as a boolean
- [x] write failing app-core tests: `SettingsController.setShowsFormatBar`; a change of only `formatBar` calls `applyPanelSettings` with `showsFormatBar`
- [x] implement the key through every layer, `PanelSettings.showsFormatBar` included
- [x] update `docs/spec/settings.md`: the example file, the table (Panel → Show format bar, applies immediately), the boolean list, `list` order and JSON types
- [x] run tests, `make app` - must pass before task 2

### Task 2: When a typed `/` opens the menu

**Files:**
- Create: `Sources/EMinorCore/Markdown/SlashTrigger.swift`, `Sources/EMinorAppCore/Visual/SlashTriggerFilter.swift`
- Create: `Tests/EMinorCoreTests/Markdown/SlashTriggerTests.swift`, `Tests/EMinorAppCoreTests/Visual/SlashTriggerFilterTests.swift`

- [x] write failing filter tests: passes at the note's start, after LF, CRLF, space, tab and `>`; rejects after a letter, a digit, `/` and punctuation
- [x] write failing trigger tests that open: at the start of the note, of a line, after a space or a tab, after `> `, `>` and `- `, after `- [x] ` and `1. `, after a quote's item marker ([gap 2](#spec-gaps-settled-by-this-plan)), with emoji and combining marks before the space
- [x] write failing trigger tests that do not open: `12/17`, `and/or`, `http://`, in a fenced block, its fence lines, indented code, an HTML block, a link reference definition line (`[ref]: /path`), a table row with and without leading pipes, a pipe-less line directly under a table, inside an inline code span, a link's text and destination, an image's alt text and destination, a reference link and an autolink, a paragraph over the local parse's cap
- [x] implement `SlashTriggerFilter.mayOpen` and `SlashTrigger.opens`, with the character and line checks before any context scan or slice parse
- [x] update `docs/spec/visual-editor.md` for gap 2, and the Testing section's line that lists slash menu triggers under app core (the trigger is core, the filter and the model app core)
- [x] run tests - must pass before task 3

### Task 3: Table and Horizontal Rule insertions and the slash commands

**Files:**
- Create: `Sources/EMinorCore/Markdown/SlashCommand.swift`, `SlashCommand+Insertions.swift`
- Create: `Tests/EMinorCoreTests/Markdown/SlashCommandTests.swift`

- [x] write failing tests for the removal as one result: every item on a line holding only `/` and a filter, at the start, middle and end of the note; every result passes `FormattingEditContractTests.isValid`; a command edit at the trigger's position (Link's `[]()`) merged with the removal, and one spanning it (a heading marker replaced on a line whose trigger is mid-line); the selection equal to the command's; CRLF bodies; a trigger where `SlashTrigger.opens` is false gives `.unavailable`
- [x] write failing tests for headings, lists, Quote and Link: `/h1` on an empty line gives `# ` with the caret after it; on `text /h1` the line becomes a heading; in a quote and in an item; Link inserts `[]()` with the caret in the brackets; never removing ([gap 12](#spec-gaps-settled-by-this-plan)): `/h1` on a heading 1, `/bullet` on a bullet, `/numbered` on a numbered item, `/task` on a task, `/quote` on a quoted line only remove the trigger, while `/h2` on a heading 1, `/numbered` on a bullet, `/bullet` on a task and `/task` on a bullet change the marker
- [x] write failing tests for Code Block ([gap 5](#spec-gaps-settled-by-this-plan)): on an empty line or a bare bullet the empty block of `⌥⌘C`; `- /code bar` replacing the item's line with `bar` below the block; on a bare task `.unavailable`; on a line with text, `- [x] foo /code` included, a block on its own lines after it at the content column (column 2); on a setext heading's text line after the underline; in a quote with its markers; every result re-parsed with `MarkdownStyler` as a fenced block with the surrounding heading, item or quote intact
- [x] write failing tests for Table and Horizontal Rule ([gap 6](#spec-gaps-settled-by-this-plan)), with tables in quotes and items checked line by line, since the styler shows them as source: on an empty line; on an empty line right under a paragraph; after a line with text; before a line with text; at the end of the note (Horizontal Rule adds the line the caret lands on); on a bare `- ` and `* ` item; on a bare task `.unavailable`; after `- [x] foo` at column 2; on `    /hr` (whitespace dropped); `> /hr bar`; on a setext heading's text line; text and whitespace around the trigger (`foo /code bar`, [gap 1](#spec-gaps-settled-by-this-plan)); in a quote and an item; the caret between the first header cell's spaces and typing `a` giving `| a |`; every top-level result re-parsed with `MarkdownStyler` is a table or a thematic break, never a setext heading, a lost item marker, indented code or a table that took a paragraph line
- [x] implement `SlashCommand`, `formatCommand`, `apply(trigger:body:)` and the insertions
- [x] update `docs/spec/visual-editor.md` for gaps 1 (insertions), 5, 6 and 12
- [x] run tests - must pass before task 4

### Task 4: The menu model and its matching

**Files:**
- Create: `Sources/EMinorCore/TitleRanking.swift`, `Tests/EMinorCoreTests/TitleRankingTests.swift`
- Create: `Sources/EMinorAppCore/SlashMenu.swift`, `Tests/EMinorAppCoreTests/SlashMenuTests.swift`
- Modify: `Sources/EMinorAppCore/Visual/EditRuleGate.swift`, `Tests/EMinorAppCoreTests/Visual/EditRuleGateTests.swift`

- [x] write failing ranking tests: case- and accent-insensitive, every word of a several-word query must match ([gap 4](#spec-gaps-settled-by-this-plan)), `h1` ranks Heading 1 first, ties in title order, `usr` matches nothing
- [x] write failing model tests for the trigger range ([gap 1](#spec-gaps-settled-by-this-plan)): typing at its end extends it; an insertion at `anchor + 1` extends it; an insertion at `anchor` closes; Backspace in the filter shrinks it; a replacement inside the filter (an input method's commit) replaces it; an edit before the anchor shifts it and keeps the menu open; `→` into text after the filter closes (`foo /|bar`); an edit past the range or one that covers the `/` closes; a selection closes; the caret before or at the `/` closes
- [x] write failing model tests for the filter and keys: opens with no item selected and all items listed; a filter selects the best match; deleting back to empty selects nothing; `↑` / `↓` move and wrap, with nothing selected `↓` takes the first and `↑` the last; `Return` and `Tab` choose the selected item with the trigger range, or close and pass through without one, so `/` then `Return` stays a slash and a new line; `Esc` closes; other commands close and pass through ([gap 13](#spec-gaps-settled-by-this-plan)); nothing matches (`/usr`), a space right after the `/` and a line break close ([gap 3](#spec-gaps-settled-by-this-plan))
- [x] write failing gate tests: `allowsSlashMenu` is false while marked, undoing, redoing or for the app's own edits, and true otherwise in both modes
- [x] implement `TitleRanking`, `SlashMenu` and `EditRuleGate.allowsSlashMenu`
- [x] update `docs/spec/visual-editor.md` for gaps 1 (filter), 3, 4 and 13
- [x] run tests - must pass before task 5

### Task 5: Shortcut glyphs and the menu's placement

**Files:**
- Modify: `Sources/EMinorAppCore/ShortcutGlyphs.swift`, `Tests/EMinorAppCoreTests/ShortcutGlyphsTests.swift`
- Create: `Sources/EMinorAppCore/SlashMenuPlacement.swift`, `Tests/EMinorAppCoreTests/SlashMenuPlacementTests.swift`

- [x] write failing glyph tests: every `FormatCommand`'s shortcut maps through `Shortcut.init?(_ panelShortcut:)` to the menu's glyphs (`⌥⌘1`, `⇧⌘7`, `⌘B`, `⌘↩` for `.command("\r")`); a punctuation shortcut (`⌘,`) gives `nil`
- [x] implement the mapping (its own commit)
- [x] write failing placement tests: below the anchor when it fits; above it at the bottom of the visible frame; clamped at the left and right edges; a menu taller than both sides placed where more of it fits and clamped
- [x] implement `SlashMenuPlacement.frame`
- [x] run tests - must pass before task 6

### Task 6: The slash menu in the editor

**Files:**
- Create: `App/SlashMenu/SlashMenuWindow.swift`, `App/SlashMenu/SlashMenuView.swift`, `App/SlashMenu/SlashMenuController.swift`, `App/SlashCommand+Text.swift`
- Modify: `App/EditorTextView.swift`, `App/EditorViewController.swift`, `App/PanelController.swift`
- Modify: `docs/spec/app.md`, `docs/app-checklist.md`, `docs/spec/visual-editor.md`

- [x] add `SlashMenuWindow` and `SlashMenuView`: borderless, non-activating, never key or main, a child of the panel; rows with titles (reused from `FormatCommand.title()`, new for Table and Horizontal Rule) and shortcuts, the selected row, scrolling to it, `acceptsFirstMouse` rows, list accessibility with an announcement of the selected title ([gap 11](#spec-gaps-settled-by-this-plan))
- [x] add `SlashMenuController`: open after a typed `/` with no marked text before it when the gate, `SlashTriggerFilter` and `SlashTrigger` allow; `willChange` feeding both the coordinator and the menu; `update` from `textDidEdit` and non-edit selection changes; placement with `SlashMenuPlacement`, again on scroll, resize and reflow; closing on the events of [gap 3](#spec-gaps-settled-by-this-plan), undo and redo through the text view's existing undo observers included
- [x] route the menu's keys in `EditorViewController.textView(_:doCommandBy:)`, with ⇧Return (`isShiftReturnEvent`, made internal), `insertLineBreak:` and `insertBacktab:` as `otherCommand` ([gap 13](#spec-gaps-settled-by-this-plan)); choose through `EditorTextView.perform(_:trigger:)`, beeping and closing on `.unavailable` ([gap 7](#spec-gaps-settled-by-this-plan))
- [x] update `docs/spec/app.md` (Editor: the slash menu) and add checklist rows: opening in both modes and not in code, links, images, definitions, tables, pastes or an input method's commit of `/`; filtering, `→` into text after the filter closing it, closing on undo; `/` then `Return`; `↑` / `↓` / `Tab` / `Esc`, Esc not hiding the panel, `⇧Return`, `⇧Tab`, keypad Enter and ⇧ keypad Enter; a click on an item with another app in front keeps that app active and the editor's focus; placement above the cursor at the bottom of the screen and near screen edges; following a scroll and a panel resize; one undo step restoring the trigger text; marked text in the filter with an input method; VoiceOver hearing the selected item
- [x] update `docs/spec/visual-editor.md` for gaps 7 and 11
- [x] run `swift test`, `make app` - must pass before task 7

### Task 7: The bar's states and layout

**Files:**
- Modify: `Sources/EMinorAppCore/Visual/FormatState.swift`
- Create: `Sources/EMinorAppCore/FormatBar.swift`, `Sources/EMinorAppCore/FormatBarLayout.swift`
- Modify: `Tests/EMinorAppCoreTests/Visual/FormatStateTests.swift`
- Create: `Tests/EMinorAppCoreTests/FormatBarTests.swift`, `Tests/EMinorAppCoreTests/FormatBarLayoutTests.swift`

- [x] refactor (its own commit): `FormatState` reads only the elements and blocks touching the selection through `VisualMarkupIndex`; the existing `FormatStateTests` stay green unchanged
- [x] write failing `FormatState` tests: `isCurrent` false with styling older than the text near the selection; `availableCommands` ([gap 8](#spec-gaps-settled-by-this-plan)) in a paragraph, inside a fenced block and on its fence lines, inside an inline code span and at its edge, inside a table, a selection from a code block into a paragraph, indented code, an HTML block and a table in a quote (all enabled), a quote and an item, and all commands when not current
- [x] write failing `FormatBar` tests: the button order; pressed states from `FormatState`, the heading menu pressed on any heading level ([gap 9](#spec-gaps-settled-by-this-plan)); enabled states from `availableCommands`; with a format state that is not current the previous pressed states and heading level kept and every button enabled; without a previous state nothing pressed
- [x] write failing `FormatBarLayout.visibleCount` tests: all fit; one short of fitting reserves the overflow button; nothing fits; zero width
- [x] implement `isCurrent`, `availableCommands`, `FormatBar` and `FormatBarLayout`
- [x] update `docs/spec/visual-editor.md` for gaps 8 and 9
- [x] run tests - must pass before task 8

### Task 8: The format bar in the panel

**Files:**
- Create: `App/FormatBar/FormatBarView.swift`
- Modify: `App/EditorViewController.swift`, `App/PanelAction+Text.swift`, `App/PanelController.swift`
- Modify: `docs/spec/app.md`, `docs/app-checklist.md`

- [x] add `FormatBarView`: buttons with symbols, `refusesFirstResponder`, tooltips with titles and shortcuts, accessibility labels, the heading pull-down, the overflow pull-down from `FormatBarLayout`, pressed and enabled states from `FormatBar.State`
- [x] share the action menu's close handling (restore key and opacity, refocus the editor) with the bar's pull-downs
- [x] lay it out below the scroll view in `EditorViewController`; show it while `showsFormatBar` is on and a note is in the editor; hide it with the placeholder; refresh its state from `textDidEdit`, non-edit selection changes, styling deliveries and mode switches, passing the previous state; clicks run `perform(_ command:)` and leave the focus and the selection in the editor
- [x] store and apply `showsFormatBar` in `PanelController.configure(_:)` at once; make sure the switcher and the note info cover the bar
- [x] update `docs/spec/app.md` (Editor: the format bar) and add checklist rows: each button in both modes, pressed states following the cursor and the selection, no flicker of B or H while typing in bold text or a heading in a 1 MiB note, disabled states in code, inline code and tables, a beep in indented code, the heading menu and the overflow menu keeping the panel key and the editor focused, the overflow in a narrow panel, tooltips, VoiceOver labels, focus and selection kept after a click, a click with another app in front, hidden with the placeholder, covered by the overlays, light and dark
- [x] run `swift test`, `make app` - must pass before task 9

### Task 9: Show Format Bar in the action menu and Settings

**Files:**
- Modify: `Sources/EMinorAppCore/PanelAction.swift`, `Sources/EMinorAppCore/ActionMenu.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`, `Tests/EMinorAppCoreTests/ActionMenuTests.swift`
- Modify: `App/ActionMenuController.swift`, `App/PanelAction+Text.swift`, `App/PanelController.swift`, `App/AppController.swift`, the Panel tab in `App/Settings/`
- Modify: `docs/spec/app.md`, `docs/app-checklist.md`, `docs/spec/visual-editor.md`

- [x] write failing tests: `PanelAction.toggleFormatBar` has no shortcut and shares none; the Format submenu ends with a separator and Show Format Bar, checked by `showsFormatBar`, enabled by `canChangeSettings` with or without a note and with an overlay open, and the submenu's `isEnabled` true without a note when the settings can be written ([gap 10](#spec-gaps-settled-by-this-plan))
- [x] implement the action and the entries, in the same commit as its title in `PanelAction+Text` and a `.toggleFormatBar` case in `PanelController.perform`, so the app builds
- [x] draw the item in the action menu; `AppController` gives the panel `onToggleFormatBar` and `canChangeSettings`; `PanelController.perform(.toggleFormatBar)` calls the closure, and `actionMenuClosed` refocuses the editor after it; a failed write beeps and is logged
- [x] add Show format bar to Settings ▸ Panel
- [x] update `docs/spec/app.md`: the action menu (Show Format Bar, and the submenu no longer disabled with its formatting items) and Settings; `docs/spec/visual-editor.md` for gap 10, removing the phase 4 note under Action menu; add checklist rows: the toggle from the menu and from Settings stays in step, the setting applies at once, also when changed with `eminor config set`, the item with an invalid config file, the focus back in the editor after the toggle
- [x] run `swift test`, `make app` - must pass before task 10

### Task 10: Verify acceptance criteria

- [x] verify every bullet of the spec's Slash menu, Format bar, Action menu and Settings sections, and every gap above, against a test or a checklist row (no gap was missing: trigger rules and the filter's range by `SlashTriggerTests`, `SlashTriggerFilter` and `SlashMenuTests`; item behaviour, placement, columns, gap 12 and unavailable items by `SlashCommandTests`; keys, wrapping and selection by `SlashMenuTests`; gate by `EditRuleGateTests`; placement by `SlashMenuPlacementTests`; bar states, overflow and Show Format Bar by `FormatBarTests`, `FormatBarLayoutTests`, `ActionMenuTests`, `PanelActionTests`; the setting by the config and CLI tests; window, focus, VoiceOver, tooltips, scroll and click behaviour by the three phase 4 checklist sections)
- [x] measure the cost budget with a temporary executable target (not committed), and record the figures in this plan
- [x] run `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`, `make app`

Measured figures (release build, 1 MiB bodies of about 50-byte lines, median of 20 runs, main thread, core and app-core functions only; the choose cases include the native copy of the body):

| Case | Budget | Measured |
|---|---|---|
| Typed `/` after a space in a paragraph at the end (prefilter, native copy, `SlashTrigger.opens`) | under 30 ms | 16.7 ms |
| Typed `/` after a letter | nothing measurable | under 0.001 ms |
| A keystroke in the filter (`SlashMenu` apply and update) | under 1 ms | 0.012 ms |
| Bar refresh (`FormatState` and `FormatBar.State`, caret at the end, middle, start) | under 1 ms | 0.001 to 0.004 ms |
| Choosing Heading 1 / Bulleted / Task / Quote | under 60 ms | 30.1 to 30.4 ms |
| Choosing Code Block / Table / Horizontal Rule | under 60 ms | 23.0 to 23.4 ms |
| Choosing Link | under 60 ms | 43.4 ms |

All figures meet their budgets.

### Task 11: [Final] Update documentation

- [x] `docs/spec/visual-editor.md`: status phase 4 implemented; the summary and Delivery updated; Document changes removed or emptied
- [x] `docs/README.md`: the visual editor spec's status line says phases 2 to 4 are implemented
- [x] `docs/decisions.md`: D79, the slash menu reads its trigger from the text behind a one-character check and is a child window that never becomes key; a slash item never removes a format; the bar's states come from the styling, by position, stay enabled where the styling cannot tell, and hold while it is stale
- [x] `docs/architecture.md`: the new core, app-core and app types
- [x] `README.md`: the features line mentions the slash menu and the format bar; `Skills/eminor/` only if it lists config keys
- [x] `Tests/AGENTS.md`: add `SlashTriggerTests`, `SlashCommandTests` and `TitleRankingTests` to the core suites, and `SlashTriggerFilterTests`, `SlashMenuTests`, `SlashMenuPlacementTests`, `FormatBarTests` and `FormatBarLayoutTests` to the app-core side
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at completion)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

- The maintainer's manual pass of the new `docs/app-checklist.md` rows, mainly the child window's focus and clicks in the non-activating panel, Esc and ⇧Return, the bar's pull-downs, the bar in a narrow panel, VoiceOver, and the shortcuts on a Cyrillic, a French and a Swiss German layout
- Merge `visual-editor-slash-menu-format-bar` into `main` with `--ff-only` and release (version bump in `project.yml` and `EMinorVersion.current`), the maintainer's call
- The open questions of phase 2 stay open until the maintainer's manual session
