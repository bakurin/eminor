# Visual editor

Status: **Phases 2 to 4 implemented** (Visual mode and the mode switch, formatting commands, list keys, Return rules for quotes and tables, the Format submenu, the slash menu, the format bar and its `formatBar` setting; the read-only Preview is gone). The maintainer's manual session of `docs/app-checklist.md` is pending. Phase 1, a prototype, is done and its result is in [Architecture](#phase-1-result). [app.md](app.md) describes the app as it is.

## Summary

- The panel has two modes, both editable: **Visual** (markers hidden, formatting drawn) and **Markdown** (the source, displayed as Edit is today). Preview is no longer a mode
- Markdown gains the formatting commands, the list keys and the `/` menu too, so `Return`, `Tab` and Backspace in a list behave differently from today's Edit
- The text being edited is always the note's markdown. Visual changes only how it is displayed, so showing, switching modes or moving the cursor never changes a byte of the note
- Markers appear where the cursor is and are hidden everywhere else
- Formatting comes from typed markdown, shortcuts, the action menu, a `/` menu and an optional format bar. All of them write plain markdown

Not in scope: editing table cells in the grid, images, underline, highlight, collapsible headings, dragging list items, a formatted view beside the source.

## Modes

- The modes are named **Visual** and **Markdown** in every menu, setting, message, CLI option, protocol value, document and the agent skill. Edit and Preview remain only as old names that are still accepted (`openNotesIn`, `note.open`, `--edit` and `--preview`) and in the history of `docs/decisions.md` and completed plans
- `⇧⌘E` or the action menu's Markdown Mode switches the shown note. While the switcher or the note info is open, it closes it and switches. It does nothing without a note in the editor
- Every note opens in the mode of the `openNotesIn` setting (default Visual), new and empty notes and `eminor note new --open` included. `eminor note open` can name the mode, also for the note already shown. Back and Forward show a note in the mode it was left in, also when its body is empty by then
- The mode stays while the note stays shown, through hiding the panel, overlays, reloads and saves. It is never stored
- Where this spec leaves a behaviour open, Visual follows Obsidian's Live Preview and Markdown follows Obsidian's Source mode. A decision written in this spec takes precedence, among them removing an emptied marker pair and rich text for other apps
- Both modes edit the same text in the same view. Switching keeps the cursor, the selection, the undo history, the keyboard focus and the block at the top of the view, within the scroll range at the end of the note
- A switch or a note opening never flashes the other mode's look
- A reload after an external change keeps the mode, the block at the top of the view, and the cursor and selection as far as the new text allows, in both modes

## Display in Visual

### Elements

| Element | Formatted | Source appears when the cursor is |
|---|---|---|
| Emphasis, strong, strikethrough, inline code | styled, without markers | in the element or at its edge |
| Links, autolinks, reference links | the link text in the link colour, the destination as a tooltip | in the element or at its edge |
| Images | an image symbol and the alt text; nothing is loaded | in the element or at its edge |
| Headings | bold, sized by level, without `#` | on the heading's line |
| Setext headings | as headings, the underline hidden | on the text or the underline |
| Block quotes | indented, one bar per level instead of `>` | on the line, for that line only |
| Thematic breaks | a thin line across the full width | on the line |
| Bulleted lists | `•`, `◦`, `▪` by nesting level, repeating from the fourth | inside the marker, not merely at the start of the item's text |
| Task items | a checkbox in place of the list marker and `[ ]` / `[x]` | inside the marker, not merely at the start of the item's text |
| Numbered lists | the number as typed, in the secondary colour | nothing is hidden |
| Fenced code blocks | tinted across the width of the text and highlighted, the fence lines hidden | anywhere in the block, fences included |
| Tables | a grid, as in Preview today | anywhere in the table |
| Bare links | in the link colour | nothing is hidden |

- With nested elements, each one containing or touching the cursor shows its markers: inside bold text in a heading, both `#` and `**` appear
- Fonts, colours, spacing and code highlighting are those of [app.md](app.md#editor). Wrapped lines of a list item align with its text
- An element without visible content (an empty code block, `[](…)`, a quote line with nothing after its markers) always shows its source, so nothing in the note is invisible. The bar of a quote has a gap at such a line, and the other lines of a quote keep their bars while one line shows its source
- The checkbox of a task is drawn at the size of the editor's font, centred on the capital height, so it reads as a control rather than a bullet. The text of a task starts after the checkbox and the space that follows `]`, a little further in than the text of a bullet
- GFM decides what is a table. A line directly under a table row is a row of it, tables without leading pipes and indented tables are tables, and the grid replaces the lines from the header row to the last row, never a paragraph line above them
- A text line directly followed by `---` is a level-2 setext heading, as in CommonMark. The Horizontal Rule command puts a blank line before the rule for this reason
- A single `-` under a text line is not an underline, unlike CommonMark: it is an empty list item being typed, such as one made by Return and Tab under an item's text, and the line above stays text (D80). Since an empty item cannot interrupt a paragraph, the `-` shows as text until the item's text is typed. Both modes and the formatting commands follow this rule; PDF export follows CommonMark. `--` and longer runs, and a single `=`, still underline
- Always shown as source: backslash escapes, entity references, HTML, link reference definitions, footnotes, wiki links, indented code (tinted), and a table inside a quote or list
- Blank lines appear as typed. Unlike Preview, gaps between blocks are not normalised, because the cursor needs every line
- Where the styler leaves markup unstyled because source positions are unreliable (D40), Visual shows the source. A body it does not parse because of its nesting depth is shown as source throughout

### When markers appear

- Only a cursor, or a selection that stays inside one element, reveals markers. A selection that leaves the element reveals nothing. A selection made with `⌘A` keeps what is shown, so the text does not move; the next cursor key shows what its position asks for
- Nothing is revealed or hidden while a selection is being made: with the mouse, until the button is released; with `⇧` and the cursor keys, until the selection next changes without `⇧` or the text is edited. While extending with the keyboard, in either direction, a run of hidden characters is crossed in one step together with the visible character after it, so no press leaves the selection as it was
- Opening a note puts the cursor at the start of its visible text (or where history restores it) without revealing anything. The first click in the text, typing, or cursor key enables revealing until another note is shown. A new or empty note reveals from the start
- The start of the visible text is after any hidden markers: after `# ` in a heading, after the checkbox of a task, in the first header cell of a table, on the first code line of a code block. Typing there never lands before a marker. A restored cursor that would be among hidden characters moves after them in the same way. A note that starts with a thematic break shows that line's source from the start
- Losing the keyboard focus does not hide revealed markers, so the text does not move when another app is used
- When the cursor or the mouse opens or closes a table or code block and its height changes, the line with the cursor keeps its place on screen and the rest of the view moves. A block above the visible area leaves the first visible line in place as well. A cursor that goes into a table is kept by the grid row it came from
- A change that comes from an edit never scrolls the view for this. Typing, `Return` and deleting inside a block scroll the caret into view as in any text view
- At the top and bottom of the note the text cannot scroll further, so the line that must stay can jump by up to the height the block gains or loses, about 25 pt for a short block. The view may add room at that edge so that the line stays; the room shows as a blank band until the next scroll
- While the text is being composed (marked text), nothing is revealed or hidden, and the paragraph being composed shows its source. The list keys, the Return rules, the `/` menu and the rules for hidden markers do not act until the composition ends
- A table or code block that holds the composed line shows its source until the composition ends. Text typed against a table can change what the table is, as plain typing does, so its lines then show their source. The composition ends when the marked text is gone, whether or not the input method sends an end
- Styling runs off the main actor and can lag behind typing. Until it catches up, hidden ranges move with the text, and one touched by an edit shows its source. A marker is never hidden based on styling of other text

### Cursor and mouse

- The cursor never rests between hidden characters: reaching the edge of an element reveals its markers first, and the arrow keys then move through them as ordinary text. Each press of `←` or `→` moves one character, and the edge of an element is always a stop
- `↑` / `↓` into a table or code block enters its nearest line of content: the header row or the last row, the first or the last code line. `←` and `→` enter it at the nearest edge. A fence line shows once the block is revealed
- `↑` / `↓` land at the start of an item's text when the column they keep falls on a list marker or on the indentation before it, never on the marker. From the start of an item's text they land at the start of the next item's text, also when it starts further left (a shorter number, a bullet after a task, a less indented item), unless the line they reach is a wrapped line of that item. The column is counted in source characters from the start of the line, so it differs from the column on screen only where markers are hidden, and the kept column is used only in code blocks
- A click lands on the nearer side of the character under the pointer, also next to hidden markers: a click on the right half of the last letter before a closing marker puts the cursor right after the letter, not after the markers
- A plain click on a link puts the cursor in it. `⌘`-click opens it by the rules of D41, also in a table's grid. The pointer is a hand over a link while `⌘` alone is held
- A plain click on a checkbox toggles it without moving the cursor, as an undo step of its own. The pointer is a hand over it
- A plain click in a table's grid shows its source with the cursor at the clicked character of the cell's source. In a cell with formatting or a link, every character of the displayed text maps to its source character

### Editing hidden markers

- Deleting or typing over a selection that holds one hidden marker of a pair keeps the pair around the text that is left: deleting `bo` of a bold `bold` leaves a bold `ld`. When an edit leaves no text between the markers of a pair, the pair goes too, also when the selection held its visible markers: deleting the whole text of a bold word removes both `**`, and `****` never stays
- Only markers hidden at the time of the edit are kept. Other visible markers are ordinary text. A paste is an ordinary replacement: the pair is kept for typing, deleting and cut, not for pasted text that has markers of its own
- Heading, bullet and quote markers are not pairs: a selection that holds one deletes it with the text
- Backspace at the start of an item's text removes the whole bullet, number or checkbox marker, from the start of the marker to the start of the text, in one undo step. The indentation stays. It works in both modes. `⌥⌫` and `⌘⌫` act as in any text view

## Copy and paste

| Command | Other apps receive | A paste into E Minor inserts |
|---|---|---|
| `⌘C` / `⌘X` in Visual | rich text and the rendered text | the markdown |
| `⌘C` / `⌘X` in Markdown | the source | the source |
| `⇧⌘C`, Copy as Markdown, in both modes | the markdown | the markdown |

- Rendered text has no markers, bullets as drawn, numbers as typed, `☐` / `☑` for checkboxes, an image's alt text, and table rows as tab-separated cells. Fence lines are not part of it, and a selection inside a revealed table gives the whole row of every line it touches. It does not depend on which markers are revealed, except that a selection of nothing but markers copies those characters
- `⌘C` and `⌘X` in Visual also put rich text on the pasteboard for other apps, so Notes and Pages keep bold, italic, links and lists. It is built from the same markdown as the private type, and the plain text stays the rendered text. It is drawn in the light appearance and carries no checkbox, image symbol or grid, because RTF cannot hold them: a table arrives in Pages as its plain text only
- `⌘C` and `⌘X` in Visual also put the markdown on the pasteboard under a private type, which only E Minor reads. This keeps formatting when text moves within and between notes
- Markdown copied from part of a formatted element is complete: `ol` of a bold `bold` gives `**ol**`. Block markers (heading, bullet, quote) are not completed
- `⇧⌘C` without a selection copies the whole body. `⌘C` and `⌘X` without a selection do nothing
- Pasting inside code inserts the rendered text instead of the private markdown
- Text from other apps is pasted as plain text, markers and all, whatever formatting it carries. Dragging text inside E Minor follows the same rules as cut and paste. A drag out of the view and Services are not settled ([Open questions](#open-questions))
- Share and Export ▸ Markdown… keep using the markdown

## Formatting commands

All commands work in both modes, change the text as one undo step each, and leave the cursor or selection on the same words.

| Shortcut | Command | Shortcut | Command |
|---|---|---|---|
| `⌘B` | Bold (`**`) | `⌥⌘1`–`⌥⌘3` | Heading 1–3 |
| `⌘I` | Italic (`*`) | `⇧⌘7` | Numbered List |
| `⇧⌘S` | Strikethrough (`~~`) | `⇧⌘8` | Bulleted List (`-`) |
| `⌘E` | Inline Code | `⇧⌘9` | Task List |
| `⌘L` | Link | `⇧⌘B` | Quote |
| `⌘↵` | Check or uncheck the task | `⌥⌘C` | Code Block |

- Moved shortcuts: Note Info from `⌘I` to `⇧⌘I`, the mode switch from `⌘E` to `⇧⌘E`
- Shortcuts with digits match the position of the key, because `⇧7` types different characters on different keyboard layouts. The others match the typed character, like the panel's existing shortcuts
- While the switcher or the note info is open, formatting commands do nothing. `⌘↵` in the switcher still creates a note
- Inside code, only Code Block is available, and Inline Code inside inline code
- An HTML block (a block tag such as `<div>` up to the next blank line, a comment, `<pre>`, `<script>` or `<style>` up to its end tag, a declaration or a processing instruction, or a line holding only one complete tag) is raw text, like code: no command and no key rule acts there, Code Block included, and the line scanner reads no structure in it. An inline tag inside a paragraph does not start one, and a lone tag cannot interrupt a paragraph, as in CommonMark. An HTML block that starts inside a list item's first line is not recognised
- While text is marked (a composition is in progress), formatting commands do nothing
- A command that is unavailable where it is invoked beeps and changes nothing, as Check or uncheck does without a task. Every command and key rule leaves the selection in view, also when it changes only the selection

### Inline commands

- With a selection, the command wraps it, leaving spaces at its ends outside. A selection over several lines is wrapped line by line, skipping blank lines and leaving block markers outside
- When the whole selection already has the format, or the cursor is inside it, the command removes it. Existing `_` and `__` markers are recognised
- Without a selection and outside the format, it inserts an empty pair with the cursor inside. Repeating it removes the empty pair
- Removing unwraps the whole element even when only part of it is selected, and a caret at the edge of an element of the same format removes it. Inside inline code, away from its edges, the other inline commands are unavailable. Repeating the empty-pair toggle works only while the line holds other text
- A wrap whose markers would not form emphasis is unavailable instead of silently leaving literal markers: the text at its edge is punctuation next to a letter or digit outside the selection (`a(foo)b` with `(foo)` selected), or starts or ends with whitespace. Link is unavailable when the label has unbalanced square brackets
- Inline Code uses a longer run of backticks when the text contains backticks. When the text starts or ends with a backtick it also pads the text with one space on both sides inside the backticks, as CommonMark needs, and removing Inline Code strips that padding
- A selection that partly overlaps elements of the command's own format removes their markers inside the span and wraps the union once: with `a **b** c` and `a **b` selected, Bold gives `**a b** c`
- A selection that partly covers an element of another format is extended to cover it whole before wrapping, so the markers nest: with `a *b c* d` and `c* d` selected, Bold gives `a ***b c* d**`
- Link turns a selection into `[selection]()` with the cursor in the parentheses. Without a selection it inserts `[]()` with the cursor in the brackets. Inside a link it selects the destination, and inside a reference link its label (`[label]` or `[text][label]`; the text of `[text][]`). Inside an autolink it selects the URL. A selection of several lines, or one that holds a link, beeps
- An inline command whose selection spans more lines than the local parse allows (`⌘A` then `⌘B` in a large note) beeps, like one that has no text to format

### Block commands

- They act on the cursor's line or on every non-blank line of the selection; a cursor on a blank line gets the marker. "Inside code" means inside a code block: with the cursor in an inline code span the block commands act
- On a line in a quote they apply to what follows the `>` markers, so a heading becomes `> # Title`
- Only Quote is available in a table, where it applies to the whole table. With a selection that also holds other lines, the other commands skip table lines and lines inside code, and beep when nothing is left to change
- Indented code outside a list counts as code like a fenced block, but no command acts on it: every command beeps there, Code Block included, because Code Block only removes fences
- A heading command on a setext heading replaces its underline with `#` markers. A list command or Quote on a setext heading's text removes the underline too, so no thematic break is left behind
- A heading or list command replaces an existing heading or list marker; a heading also replaces an item's indentation. Repeating the command removes the marker. When the selected lines differ, the command applies to all of them
- Numbered List numbers the lines from 1, or continues the numbered list on the line right above (same indentation and quote level, same delimiter)
- Quote removes one `>` level when every non-blank selected line is in a quote, and adds one level otherwise, so a nested quote is typed by hand. Adding includes the blank lines between the selected lines, so the quote stays one block, and removing strips them too
- Code Block wraps the lines in fences, longer than any backtick run inside. Without text it inserts an empty block with the cursor in it. Inside a block it removes the fences
- In a quote the fences carry the same `>` markers. On an item's marker line the opening fence follows the marker and the line's text moves to the next line at the item's text column; the item's following lines are wrapped as they are. A selection across several items or quote levels, a task item, and a selection holding table or code lines beep
- Check or uncheck: with several tasks selected, all become checked unless all already are. Without a task in the selection it beeps. Code and lines that are not tasks are skipped
- Bulleted and Task List leave lines that already have that format alone. Numbered List renumbers every selected line. Removing a heading or list marker also drops the item's indentation. A selection that ends at the start of a line does not include that line
- Quote on a table row also quotes a following line without a pipe, which is part of the table's paragraph. Quote on a selection that holds code between its first and last line beeps, because the code would end up outside the quote and split it. Code Block on a setext heading's text line closes the fence after the underline, so the heading stays whole
- The checked state in the Format submenu: a block format counts as covering the selection when its elements are separated by at most a line break (a blank line between them means not formatted); the innermost task wins; Check Task is never checked, its title changes instead; Markdown Mode shows the same states; nothing is checked while the styling is older than the text near the selection

### Lists

- `Return` in an item starts the next one with the same marker and indentation; a new task is unchecked. In the middle of an item, the rest of its text moves to the new item
- `Return` on an empty item moves it out one level, or removes its marker at the top level (the quote markers of an item in a quote stay). An empty item right under its parent's text counts as an item here, although a markdown parser reads that line as text
- `Return` on an empty nested numbered item moves it out and numbers it after the previous item of the list it joins (the same number in an equal-numbered list, the next number otherwise, and its own number when the delimiter differs); the items after it in the joined list are renumbered, the old nested siblings are not. `Return` on a continuation line of an item finds the item by the line's text column, or else the nearest item above, and acts as on a non-empty item even when the item's own line is empty
- `⇧Tab` does not renumber the items it leaves behind, and a selected top-level item with a child outdents nothing. `Tab` on several items moves an item whose previous sibling is also selected with it by the same amount, instead of nesting it under that sibling. Nesting under a task puts the item at the task's content column without the checkbox (`- [ ]` is column 2). Removing or leaving the first item of a numbered list does not renumber the items after it
- With the caret at or before an item's marker, or inside it, `Return` is an ordinary line break. With a selection, the selection is replaced first; in Visual, when the selection holds a hidden marker of a pair, the pair rules keep the pair and no list rule acts
- `⇧Return` adds a line to the same item: the note's own line ending (LF or CRLF) and the indentation of the item's text, never a Unicode line separator. Outside lists it acts as `Return`
- `Tab` / `⇧Tab` in an item moves it and its children in or out one level. `Tab` nests an item under the item above it at the same level, at that item's text column (for a task, before its checkbox), after the children it already has; it does nothing on an item with no item above it to nest under. `⇧Tab` moves it out to its parent's column and does nothing at the top level. The items below it that were nested next to it stay where they are, so they end up under it. A selection over several items moves them all. A numbered item that starts a new nested list is numbered from 1, because a list starting at another number cannot interrupt a paragraph. Outside lists, Tab types a tab as today
- Numbered items after an inserted, removed, indented or outdented one are renumbered within the same list and the same undo step. A list whose numbers are all equal (`1.` `1.` `1.`) keeps them equal, and a list keeps its first number. Backspace that removes a numbered item's marker renumbers the items after it as well, unless the item was the first of its list. A number never grows past 999999999, the largest a list marker may hold (CommonMark allows nine digits); later items keep that number, and a line that starts with more digits is not an item
- The same holds for every key rule in this and the next section: with a selection, `Return` and `Tab` act on the text with the selection replaced, except in Visual when the selection holds a hidden marker of a pair, where the edit is the ordinary one and the pair rules keep the pair. The key rules do nothing while text is marked, while undoing or redoing, and for the app's own edits
- None of this applies inside code

### Quotes, tables and code

- `Return` at the end of a quote line starts the next line with the same `>` markers. On a line that holds only the markers it removes them and leaves the quote, without leaving a marker line behind
- `Return` on a table row adds an empty row below it with as many cells as the table has, and the cursor in its first cell. On the header row or the delimiter row the row becomes the first body row, after the delimiter row. With the caret at the start of a table's first line, `Return` is an ordinary line break
- `Return` on an empty last row removes the row and leaves the table, with the cursor on the line after it. When the table ends the note, a line break is added for the cursor to land after it
- `Return` in a quote acts only at the end of the line. On a line with only markers it deletes them and leaves an empty line. A table row inside a quote repeats the quote markers
- `Return` in a code block always adds a line, since blank lines are normal in code. `↓` on the last code line leaves the block: the cursor goes to the line after the closing fence, or to the end of the note when the block ends it. Nothing happens when that target is the caret itself (an unclosed block with the caret at the end of the note) and in indented code. A last line that wraps over several rows is walked row by row first: `↓` leaves the block only from its last row
- They act in both modes, never act while composing, and read the structure from the text like the list keys

### Finding the structure

- The list keys and the commands must act at once, while styling can lag behind typing (D40). They read the structure from the text itself: the lines around the cursor for lists, quotes, headings and tables, and a scan of line starts from the top of the note for whether the cursor is in a fenced code block. They never parse the whole note on the main actor and never act on styling older than the text. The Return rules also need to know whether a line is the last of its block and whether the block ends the note
- The key rules read the lines near the caret first and scan from the top of the note only for a line that can carry a rule (a marker, a quote, a pipe, an indented line, or a fence for `↓`); the budgets in Cost are still missed in a 1 MiB note, and D78 records the cached line index as the follow-up
- A known limit: when a command re-indents the lines of its parse slice, a tab after a non-multiple-of-four indentation may expand differently from the whole-note parse
- The pressed and checked states of the format bar and the Format submenu come from the styling, so they can follow typing with the same delay as the styling itself

## Slash menu

- Typing `/` at the start of a line or item, or after whitespace, opens a menu at the cursor. It works in both modes. It never opens inside code, a link or a table, while composing text, or from a paste. `12/17` and `and/or` do not trigger it. A `/` right after a line's quote markers opens it, as at the start of a line
- Items, in order: Heading 1, Heading 2, Heading 3, Bulleted List, Numbered List, Task List, Quote, Code Block, Table, Horizontal Rule, Link. Those with a shortcut show it
- The `/` and what follows are ordinary text while the menu is open, and filter it by the app's fuzzy match. The menu closes when nothing matches (`/usr`), on a space right after the `/`, when the cursor leaves that text, on a click elsewhere, or on `Esc`. Closing leaves the text alone, and `Esc` does not hide the panel
- The filter is what was typed after the `/`: text the caret moves into is not part of it, and the menu closes when the caret leaves the `/` and the filter (`foo /|bar` and a click before the `/` close it). Typing right after the `/` or at the filter's end extends it, a deletion or a replacement inside it (an input method's commit included) changes it, and an edit before the `/` moves the menu along. The menu also closes when a line break enters the filter, an edit inserts before or covers the `/`, undo or redo runs, another note is shown, the mode switches, an overlay opens, the note is reloaded, the panel hides or resigns key, or the `/` scrolls out of view. While the `/` is visible the menu moves with it
- A filter of several words matches an item when every word matches its title, as in the switcher; ties keep the menu's order
- No item is selected when the menu opens. Typing a filter selects the best match, and `↑` / `↓` move the selection. `Return` and `Tab` choose the selected item; without one they close the menu and do what they normally do, so a lone `/` followed by `Return` stays a slash and a new line. A click chooses an item. Deleting the filter back to empty lists every item with none selected. `↑` / `↓` wrap; with nothing selected `↓` selects the first item and `↑` the last
- While the menu is open it receives `↑`, `↓`, `Return`, `Tab` and `Esc` before the editor and the panel do
- `⇧Return` and `⇧Tab` close the menu and act as usual; keypad Enter acts as `Return`, and with `⇧` as `⇧Return`. A `/` committed by an input method does not open the menu
- Choosing removes the `/` and the filter text and runs the command, as one undo step
- Table inserts two columns with a header and one empty row, the caret in the first header cell. Horizontal Rule puts the caret on the line after the rule, which is added when the rule ends the note
- A slash item never removes a format: on a line that already has it (`/h1` on a heading 1, `/bullet` on a bullet, `/numbered` on a numbered item, `/task` on a task, `/quote` on a quoted line) choosing only removes the `/` and the filter. A task is not a bullet, so `/bullet` on a task and `/task` on a bullet change the marker, as another heading level or list kind does
- Code Block, Table and Horizontal Rule start at their container's content column: after a quote's markers, at an item's content column before any checkbox. When only container prefixes (quote markers, a bullet or number marker) precede the `/`, the block replaces the line and any text after the filter moves to the line after the block. After other text the block goes on its own lines after the line, or after the underline when the line is a setext heading's text, and the whitespace around the `/` goes. This differs from `⌥⌘C`, which wraps the line in a fence
- Table and Horizontal Rule are separated by blank lines from paragraph text above and below, so a rule is no setext underline and a table takes no paragraph line as its header. On a bare task item all three beep, as `⌥⌘C` does. On a bare bullet item the rule uses another character than the bullet, so the item stays. A table in a quote or an item shows as source in Visual
- An item that is unavailable where it is chosen (the text changed under the open menu into code, a link or a table, or a Code Block, Table or Horizontal Rule on a bare task item) beeps, closes the menu and leaves the `/` and the filter as typed
- The menu never takes the keyboard focus from the editor or makes the panel inactive. It opens above the cursor when there is no room below. Because the focus stays in the editor, VoiceOver is told the selected item's title whenever the selection changes

## Format bar

- One row at the bottom of the panel, below the text, in both modes: a heading menu, Bold, Italic, Strikethrough, Inline Code, Link, then Bulleted, Numbered and Task List, Quote, Code Block
- Off by default because the panel is small. Turned on by the `formatBar` setting, in Settings ▸ Panel or with Show Format Bar in the action menu's Format submenu
- A button appears pressed when its format applies at the cursor or to the whole selection. The heading menu appears pressed on a heading of any level and checks that level among Heading 1 to 3
- Buttons are disabled from the styling, as the pressed states are read: inside a fenced code block all but Code Block, inside inline code (away from its edges) the inline buttons but Inline Code, inside a table all but Quote. Where the styling cannot tell (indented code, HTML blocks, tables inside quotes and lists) the buttons stay enabled and a click that turns out unavailable beeps, as the shortcut does
- Until the styling catches up with the text near the selection, the bar keeps its last pressed states and enables every button, so Bold and the heading menu do not flicker while typing
- Buttons have tooltips with their shortcut and accessibility labels. A click on one keeps the focus and selection in the editor
- In a narrow panel the trailing buttons move into an overflow menu
- It is hidden while the panel shows a placeholder instead of a note, and covered by the switcher and the note info

## Action menu

- Preview becomes Markdown Mode (`⇧⌘E`), checked while the note is shown in Markdown
- Note Info shows `⇧⌘I`
- A Format submenu holds all formatting commands with their shortcuts, checked where they apply at the cursor, then a separator and Show Format Bar. The commands are disabled without a note in the editor and while an overlay is open. Show Format Bar is enabled whenever the settings can be written, also without a note and while an overlay is open, so the submenu stays enabled then; it is disabled when `config.json` is invalid or newer, as the Settings window's controls are. A write that fails anyway beeps. The commands are in groups separated by lines: inline formats; headings; lists with Check Task (Uncheck Task while every task in the selection is checked); Quote and Code Block
- Copy as Markdown (`⇧⌘C`) sits next to Export, and is disabled without a note or with an empty one. It acts on the note in the editor and, like `⌘C` there, does nothing while an overlay is open

## Settings, CLI and control protocol

| Key | Values | Default | Control |
|---|---|---|---|
| `openNotesIn` | `"visual"` \| `"markdown"` | `"visual"` | General → Open notes in: Visual, Markdown |
| `formatBar` | boolean | `false` | Panel → Show format bar |

- Old names stay valid everywhere: `preview` means `visual`, and `edit` means `markdown`. The file is not rewritten because of an old name. `config set` accepts both and always writes the new one, as the Settings window does, and `config get` and `config list` report the new one whatever the file holds
- An app from before this change reads `"visual"` and `"markdown"` as invalid values: it warns and opens notes in Preview
- `config list` prints `formatBar` after `openNotesIn`
- `eminor note open <ref> [--visual | --markdown]`. `--preview` and `--edit` remain as hidden aliases. More than one is a usage error
- `eminor note new --open` sends no mode, so the note opens by the `openNotesIn` setting instead of always in Edit. An older running app opens an empty note in Edit and one with text by its own setting
- `note.open` accepts `"visual"`, `"markdown"`, `"preview"` and `"edit"` as `mode`. The CLI sends the old names for `--visual` and `--markdown`, so it also works with an app that was started before an update; such an app shows Preview for `--visual`
- Incompatible for scripts: `config get` and `config list` print new names for existing values, `note new --open` no longer forces Edit, and `preview` now names an editable mode. The CLI spec version goes up, with a decision. The config file format and the control protocol only gain values, so their versions stay

## Differences from Preview

Accepted costs of replacing a read-only view with an editable one:

- A stray key changes the note, and autosave saves it. `⌘Z` undoes it
- `Space` types a space instead of scrolling, and the arrow keys move the cursor. `Page Up`, `Page Down`, `Home` and `End` behave as in any Mac text view, as in Edit today
- A link needs `⌘`-click instead of a plain click
- Blank lines and list numbers appear as typed, escapes and entities are not resolved, and tables inside quotes and lists are not drawn as grids
- Table cells are not selectable one by one in the grid; a click shows the source

## PDF export

PDF… keeps the Preview rendering, which stays in the code for this purpose only. It differs from Visual where Preview does today: blank lines are normalised, lists are renumbered, escapes are resolved, and tables inside quotes and lists are drawn.

## Architecture

| Module | Adds |
|---|---|
| `EMinorCore` (`Markdown/`) | a platform-neutral description of what Visual hides, replaces and draws, from the same parse as the styling ([What the core delivers](#what-the-core-delivers)); rendered text and complete markdown for a source range; the formatting, list, Return and marker-editing rules as functions from text and selection to text edits and a new selection |
| `EMinorAppCore` | the reveal rules, the shifting of hidden ranges between an edit and the next styling, the one answer to "is this character hidden or replaced" that the display, copy, accessibility and the editing rules share, the accessible text with its offset map, the slash menu and format bar models, the copy and paste rules, the modes |
| `App` | the TextKit 2 display of the description, the text view's key, mouse, editing, pasteboard and accessibility overrides, the menu and bar views |

### Display

- The text storage holds the source. Markers are hidden and replaced in the display paragraphs that the text content storage's delegate supplies, which have the same length as their source, so offsets need no mapping
- Each hidden character is replaced in the display paragraph by a zero-width space of the same UTF-16 length. A tiny font is not enough: a tab keeps its width and a long link destination keeps some. A symbol (checkbox, image, grid) is a display-only attachment character followed by zero-width spaces for the rest of what it replaces. Wrapped list lines align through a hanging indent equal to the measured width of the displayed prefix
- Lines of a collapsed table or a hidden fence are left out of the layout, and the table's first line draws the grid. The exception is the final line of a table or code block that ends the note with a line break. It stays in the layout as a line of almost no height, because TextKit makes no line for the empty last line behind a left-out last paragraph, and the cursor there would have no rectangle
- A reveal redraws only the paragraphs that change, by an attribute-only edit notification (`edited(.editedAttributes, range:, changeInLength: 0)` inside `performEditingTransaction`) over the first character of each paragraph. A range that reaches the end of the paragraph also redraws the next one, and `invalidateLayout(for:)` does not ask the delegate at all. The notification does not touch undo and does not call `textDidChange`. A table or code block redraws every one of its lines
- TextKit still asks about every paragraph that is laid out below the change, so the cost of a reveal follows the text already laid out. A design that hides left-out lines by zero height instead of the enumeration filter may be cheaper
- A block has an identity from the core that holds neither its length nor its position, which change with every key. Typing, `Return` or deleting inside a revealed block is not a reveal change
- When an edit changes what a table or code block is or holds, every line of the old and the new block is redrawn. This includes an edit outside its lines (text typed against a table, a deleted blank line) and undo and redo, which change the storage without `textDidChange`
- The description of what is hidden is tied to the text it was built from. The layout can ask for a paragraph before the controller has heard of a new text, as when a note is opened or reloaded. The display refreshes a stale description on demand, or uses none while the text is replaced. Comparing the length of the display paragraph is not enough
- The scroll correction for a reveal reads the height that the changed block gained or lost after it was laid out. It never reads the positions of lines below it, which are valid only once laid out, and never reads a layout that an edit has not yet validated. It does not act on reveal changes that come from an edit. A mode switch keeps the first visible line in the same way
- After every attribute-only change near the cursor, the redraw of display paragraphs and the restyle, the editor lays out the paragraphs around the cursor and asks for the insertion point again in the next run loop turn (`updateInsertionPointStateAndRestartTimer(true)`). Without it the cursor stays hidden after `Return` in a quote, a code block or a table, and until the next key after `Return` at the end of a line in a block edited for the first time
- One text view serves both modes. The on-screen use of Preview goes: its view controller, its rendering pipeline, its click handling and the position mapping between the modes. `PreviewRenderer`, `PreviewDocument`, and the text view, theme and layout fragments that draw them stay for the PDF export, and the table view is shared with the grid in Visual
- The panel's key handling covers `⌘`, `⇧⌘`, `⌥⌘` and `⌃` with a character (`NotesPanel.controlAction`, `PanelAction(keyCode:layout:)`). Digits after `⇧⌘` match by key position, and the keypad's Enter counts as `Return` (the numeric-pad and function flags are ignored when matching)

### Text view

- The text view owns the key and mouse rules in one place: `moveRight`, `moveLeft`, `moveForward` and `moveBackward` (one character at a time over hidden and left-out characters), `moveUp` and `moveDown` (the nearest line of a block, the start of an item's text), the two `…AndModifySelection` (crossing a run of hidden characters), `selectAll` (keeps what is shown) and `mouseDown` (the side of the character, the cell's source, the checkbox, the link). TextKit alone skips hidden characters, makes presses of `⇧→` that move nothing, lands clicks beyond a hidden run, and enters a collapsed table from below at its first line
- Every edit goes through `shouldChangeText(in:replacementString:)`, followed by the storage change and `didChangeText`, or declares itself. It is the outermost call, so it is where an edit is refused after making it, or replaced. Typing, the delete keys, cut, paste, drops, `Return`, the checkbox toggle and composition pass through it. The rules for hidden markers, the Return rules and the formatting commands act there. `replaceCharacters(in:with:)`, writes to the text storage and replacing the whole text do not pass through it, so commands never use them, and a reload declares itself. A debug check can compare every change of the storage with what was announced and warn about a bypass; it need not ship
- The rules stand down while the undo manager undoes or redoes, because AppKit may route those through `shouldChangeText`, and while text is marked. Composition is keyed on `hasMarkedText()`, not on whether `unmarkText` was called
- AppKit restores no selection after undo or redo, not even for plain edits. The text view keeps the selection from before and after each edit and sets it when the undo manager has undone or redone. The undo manager does not report its groups, so the text view infers them (an edit of the same kind that continues where the last one ended joins its group, as does an edit inside a rule's own group). It also records the net change of length of each group, and a mismatch at undo or redo clears the record instead of moving the selection by a wrong guess
- `writeSelection(to:types:)` writes the plain text, the private type and the rich text. `readSelection` prefers the private type. A drop reads the private type only when `acceptableDragTypes` and `preferredPasteboardType(from:restrictedToTypesFrom:)` are overridden, and the readable and acceptable lists extend the text view's own, never replace them
- Without an override the text view tells assistive apps the storage: `**`, `- [ ]` and the table's source. In Visual it returns the displayed text without the hidden characters, a symbol by its label (Unchecked task, Checked task, Image), the offsets mapped both ways, and line ranges, the cursor offset and rectangles that agree with it. It posts `valueChanged` when the revealed set changes, because the text under the cursor changes with it. In Markdown it returns the storage. An offset inside a symbol's label maps to the start of the symbol in the storage, and a table is one object character without a label. The grids are its accessibility children and their rows and cells accessibility elements. The whole value is built from the model, never from layout, on the first assistive query only and cached by generation, revealed set and mode; per-range questions are answered per line. Building it for the whole note took 1.35 s at 1 MiB in the prototype, and the cost in the app is a manual check

### Tables

- The grid is the table view of Preview, adapted: its `hitTest` returns `nil`, so the text view handles the mouse. The text view reads the frames of the cells and the link under a point, and a link in a cell takes no pointer of its own
- Built grids are kept and reused when the same table collapses again or scrolls back in. That cuts the time to close a table by 30 to 80 %, for about 0.3 MB per grid. The cache is keyed by the table's identity and content, holds at most 100 grids and drops the least recently used first. It is dropped with the note and on a font, size or theme change, and its grids are redrawn on a light/dark change. Each grid sits in a carrier view per provider, because the layout removes the view of a provider it drops after a new provider has taken the same view

### Cost

- Parsing and styling the whole note takes 0.6 s at 1 MiB, and applying the attributes 40 ms. None of it happens per key on the main actor: the whole note is parsed off the main actor, one parse at a time with keystrokes coalesced (D40), every finished parse is delivered even when newer text waits, hidden ranges and style runs shift with an edit until a parse of the newer text arrives (D40), and the editing rules read the shifted ranges, not a fresh parse. In a 1 MiB note the display can lag typing by up to the time of one parse. A parse of only the changed blocks is added if the manual check of a 1 MiB note shows the lag. The maintainer's measurement of that lag is pending, so no such parse is added yet
- Formatting commands and list keys run on the main actor on the text, not on a parse of the note (D78). The budgets are 5 ms for a key rule and 2 ms for a command, and they are missed in a 1 MiB note until the cached line index of D78 exists. Measured in a 1 MiB note (release, median): Return or Tab in a list item about 8 ms, Return in a quote 18 ms, Return after many code fences 32 ms, a heading or task command 6 to 7 ms. An inline command parses a slice of at most 32 KiB around the selection: 30 ms in a 1 KiB paragraph, 21 ms at the cap. The cost is the scan of line starts from the top of the note, run up to three times by an inline command; a cached line index removes it
- Lookups of elements, blocks and revealed sets are by position and do not grow with the note. The text for assistive apps and a refresh of the model after an edit are where work would grow with the note

### What the core delivers

The prototype faked these from the styling's runs and from the renderer. Phase 2 needs them from the core, from one source, so that the display, copy, accessibility and the editing rules cannot disagree:

- element ranges with marker ranges per line, the pair of markers of each inline element, adjacent elements of one kind kept apart (`**a**__b__`, `[a](u)[b](v)`), images told from links, setext headings, and the rule that an element without visible content shows its source
- for every source character whether it is hidden, replaced or left out
- the marker range of each list item (including the bullet before a checkbox), the offset where its text starts, its nesting level, checkbox and image marker ranges, quote prefix ranges with their level, thematic break lines
- code blocks with their line ranges and whether the fence is closed
- tables: the exact first and last line, never a range that starts at a paragraph above; the source range of each cell and the map from every character of a cell's displayed text to its source; the content per table and not a render of the whole note; an identity per table; which tables an edit changed
- for each block its last line and whether it ends the note
- rendered text for a source range, with the display's replacements, without fence lines, and table cells per row
- a parse and styling that leave the main actor alone, and a per-paragraph answer for the accessible text
- the edit, Return and pair rules as functions

### Phase 1 result

An earlier prototype (TextKit 2, macOS 27.2) showed that hidden `**` markers take practically no width, that `-` displays as `•`, and that a four-row table collapses and expands. The second prototype ran in the real panel with scripted checks and two sessions with the maintainer (plan `docs/plans/completed/20261217-visual-editor-prototype.md`, branch `spike-visual-editor`). It showed:

- **Proven.** The display paragraphs keep the length of their source, and the storage is byte-identical after any sequence of reveals, cursor moves and mode switches. The view stays on TextKit 2. A grid as a display-only attachment is created, placed, resized and removed without a stale or duplicate view over 84 reveal steps and 10 reloads, and a click on it reaches the text view. Checkbox and image symbols replace several characters, a click on a checkbox changes one byte as one undo step, and wrapped list lines start within 0.5 pt of their item's text. Code block tint and quote bars draw without gaps. Composition produces the same storage, marked range, selection and undo steps as Markdown, in 148 scripted runs. A deletion or replacement over hidden markers is one undo step in 161 of 161 edits, and the display after edit, undo and redo equals a fresh display. Copy gives the rendered text and the complete markdown in 31 of 31 selections, and paste gives the expected bytes and caret in 36 of 36
- **Proven with changes.** Everything the prototype needed beyond TextKit's behaviour is a rule above or in [Display](#display), [Text view](#text-view) and [Tables](#tables): the zero-width replacement, the key and mouse overrides, the single place for edits and its guards, the selection after undo, the scroll rules, the final-line exception, the caret refresh, the model tied to its text, the accessible text and the grid cache. A table at the end of a note, `Return` at the end of a quote or in a code block, and the jump on the last table row all showed defects of the prototype's own code, not of TextKit
- **Speed.** In a 1 MiB note a reveal takes 4 to 16 ms on a warm processor and 13 to 18 ms on an idle one, in a note just opened. Once the whole note has been laid out it takes 24 to 29 ms near the top, and closing a table 29 to 35 ms, or 17 to 21 ms with the grid cache. No case reached 50 ms. A key costs 0.64 s in the prototype because it parses the whole note on the main actor
- **Not proven.** What needs a person, a real input method or a screen reader is listed as manual checks under [Delivery](#delivery)

## Delivery

Each phase gets its own plan.

1. **Prototype**, done on 2026-12-19. The maintainer decided to go on to phase 2 with the changes of this spec. Tables are drawn as grids in Visual, so the fallback to source was not needed. The prototype code stays on the branch `spike-visual-editor` (last commit `8c893e9`, not merged) as a reference, and phase 2 does not build on it
2. **Visual mode** with tables, copy and paste, the modes, settings, CLI and protocol. It replaces Preview in one step, so no release lacks rendered tables. Note Info and the mode switch move to their new shortcuts here. It includes what the prototype showed was needed:
   - the core's description ([What the core delivers](#what-the-core-delivers)), with the parse off the main actor
   - the display, the text view's key and mouse rules, the single place for edits with its guards, the scroll rules and the caret refresh ([Architecture](#architecture))
   - the cursor in table cells, `↑` / `↓` landing at the start of an item's text, the rules for hidden markers, rich text for other apps, the accessible text, composition
   - a task's checkbox as wide as the bullet marker it stands in for, and a note that starts with a table showing its first header cell as the start of the visible text
3. **Formatting commands and lists**, with the Return rules for quotes, tables and code, and the Format submenu
4. **Slash menu and format bar**, done on 2026-12-21: the menu and the bar write through the phase 3 commands and two new insertions (Table, Horizontal Rule), the `formatBar` setting and Show Format Bar in the Format submenu. The cost budget was measured and met

Manual checks for phase 2, which no scripted check could make. Each becomes a row in `docs/app-checklist.md` with the phase that builds it:

- The real keyboard: key repeat, `fn` combinations, how the stops feel, `⌥←`, `⌘↑` and Page Up into a table, the column kept by `↑` / `↓` in Markdown, the cursor after `Return` in Markdown in the installed app
- Real input methods: Japanese or Chinese input, dead keys, the emoji picker, where the candidate window opens, `Esc` and arrows while composing, `Return` with an input method, reconversion
- The real pointer and a trackpad: drag and triple click, a drag that starts on a checkbox, the hand pointer and tooltips over links and the grid, the active selection colour across hidden markers, the elastic edge and the blank band of the edge room
- A click into the panel with another app in front keeps that app active
- Real `⌘C`, `⌘X` and `⌘V` into and out of other apps, dragging in, out and onto the grid, and Services: whether a drag or a Service calls `writeSelection(to:types:)`, and whether a Service that replaces the selection is offered. The plain-text drop reads the private type only with the two overrides
- VoiceOver: what is spoken for markers, a checkbox, an image and a table, whether it follows `valueChanged`, and whether it needs accessibility attribute keys in the attributed string. A few visible characters before hidden markers have a zero-width rectangle, which the cursor highlight may show
- Feel of a reveal and of closing a table in a 1 MiB note on an idle processor, with typing, on battery and with other apps busy
- The cursor hidden for about 100 ms after `Return`, and a collapsed grid taller than its source with the cursor leaving the view
- Undo grouping from real events, and undo after a checkbox click with the caret next to it

## Testing

- Core: parameterized tests of hidden ranges per element, nesting and edge cases; rendered text and complete markdown of partial selections; each command's edit, its inverse and its selection; lists, including renumbering. Byte comparisons with `expectSameBytes`, with emoji, combining marks and CRLF text
- Core invariants over every fixture: hidden and replaced ranges stay inside the text and never overlap, and an element never loses all its visible content
- Commands and list keys on text newer than its styling
- Core: where a typed `/` opens the menu, read from the text. App core: reveal rules, the cursor of an opened note, range shifting before styling arrives, the slash menu's trigger prefilter and model, `Return` without a selected item, old names of the modes
- A whole-text replacement never builds a paragraph from the model of the old text. The rules for hidden markers and the Return rules stand down during undo and redo and while text is marked. A composition ends when the marked text is gone without `unmarkText`. After undo of a character typed against a table, the display equals a fresh display of the same text
- CLI: the mode names sent to the app, and `note new --open` without a mode
- `docs/app-checklist.md`: the manual checks of [Delivery](#delivery), among them cursor movement, clicks, selection drawing, scroll position on reveal, composition with an input method, undo, VoiceOver, light and dark, the menu and the bar in the non-activating panel, the shortcuts on a Cyrillic, a French and a Swiss German layout

## Open questions

The prototype answered the three questions it was set:

1. **Does VoiceOver read the displayed text or the source?** The source, unless the text view returns the displayed text. It must ([Text view](#text-view)). Checkboxes and images are labelled in the text, and the table is one object character with the grid as its accessibility child
2. **Is revealing fast enough in a 1 MiB note?** Close to immediate and borderline in the worst case: see [Phase 1 result](#phase-1-result). The cost follows the text already laid out, so phase 2 measures it again with the real parse off the main actor
3. **Can the first visible line stay still when a table above the cursor collapses?** Yes, in every case but the note's ends. A block above the visible area: the first visible line and the cursor's line both stay. A block inside it: the cursor's line stays and the rest of the view moves by the change of height. The same holds in the middle and at the end of a 1 MiB note, whose heights above the view are only estimated, because the correction reads the height the block gained or lost. At the top or bottom of the note the line jumps by up to that height unless the view adds room at the edge

Still open, each settled by a manual check in phase 2; the results of the maintainer's manual session are pending and are not recorded here until they exist:

1. What does VoiceOver speak across hidden markers, symbols and the grid, and does it follow `valueChanged`?
2. Is a reveal in a 1 MiB note, and closing a table, immediate enough to feel right on an idle processor?
3. Is the blank band that the room at the note's edge leaves acceptable, or is the jump of a block opening at the top or bottom of a note the lesser cost?
4. Does a drag out of the view or a Service call `writeSelection(to:types:)`, and what does a drag carry into other apps?
