# Mac app — v1

Status: **Draft**. Behaviour of `EMinor.app`. Implemented: skeleton, editor styling, code highlighting, Preview, switcher with its hint bar, Note Info, Settings window, About panel, live config reload, command-line tool installation, agent skill installation, panel window options (scroll bars, always on top, inactive opacity), the panel toolbar with the switcher's search item, the note title in the panel's title bar, the Share button and Export (Markdown and PDF) through the action menu, notes that are not downloaded (verification on a real iCloud folder pending) and note history (Back and Forward).

## App type

- Menu-bar app: `LSUIElement = YES`, no Dock icon, not in the ⌘⇥ app switcher
- App icon: a ruled cream page with a red margin line and a red sharp (♯) in its top-left corner, the markdown heading mark and the key signature of E minor. The menu-bar item shows the same sharp after a short margin line, as a template image that follows the menu bar's appearance; VoiceOver reads it as "E Minor". Both are rendered by `Design/render-icons.swift` (`make icons`) into `App/Assets.xcassets`
- Single instance (see [control-protocol.md](control-protocol.md#server-lifecycle))
- Settings and the Settings window are specified in [settings.md](settings.md)

## First launch

1. No `notesDir` in the config → a folder picker opens, preselecting `iCloud Drive/Notes`, or `~/Notes` when iCloud Drive is not set up (created if missing)
2. The app switches to the chosen folder, then writes the choice to `~/.config/eminor/config.json`; "Choose Notes Folder…" in the panel and Settings → General take the same path. When the open note cannot be saved or the folder cannot be read the switch is refused, nothing is written and the panel shows why. When the config file is read-only (newer `version`) or unusable, choosing a folder is unavailable
3. The panel opens with a new empty note

## Panel

- An `NSPanel` that:
  - floats above normal windows (`.floating` level) when `alwaysOnTop` is on; with it off it is a normal window that other apps' windows can cover, and showing it still brings it to the front
  - appears on every Space and over full-screen apps: its collection behaviour includes `fullScreenAuxiliary`, which allows it into a full-screen space at any window level. With `alwaysOnTop` off, other windows in that space can still cover it. Verified from documented AppKit behaviour only; manual verification is pending
  - accepts typing without activating the app, so the app you were in stays frontmost
  - stays visible when you click into another app
- Default size 480 × 600 pt, resizable, minimum 320 × 240. Position and size are remembered across launches (UI state, not a setting)
- Appearance follows the `appearance` setting
- Whenever the panel is not the key window, including while the Settings or About window is key, its opacity is `inactiveOpacity` percent. The panel is fully opaque when it is key, and always when macOS "Reduce transparency" is on. The change animates briefly, and instantly when "Reduce motion" is on. Showing the panel makes it opaque at once, without a fade
- A sheet attached to the panel (the save sheet and its "Replace?" sheet, the export error alert) takes the keyboard without activating the app, so the app you were in stays frontmost. The panel stays visible and fully opaque while a sheet is attached, whatever `inactiveOpacity` is. Hiding the panel (hotkey, `eminor panel hide`, `⌘W`) ends an attached sheet as cancelled, a nested one first
- With `hideScrollBars` on (the default), scroll bars are never shown in the editor or the switcher list. With it off they follow System Settings → Appearance → "Show scroll bars"; the app never forces them to show. Scrolling by trackpad, wheel and keyboard works in both states
- With `hideOnDeactivate` on, the panel hides when it loses focus to another app. Moving focus to the app's own windows and sheets (the folder picker, Settings, About) does not hide it
- The title bar shows the title of the note in the editor, as the native window title, read by VoiceOver as the window title and capped at 200 characters. With the panel's toolbar AppKit places it at the leading edge, after the close button; while the switcher is open the title is hidden so the search field takes its place; truncation clear of the toolbar's items and dimming when the panel is not key follow AppKit's window title. It is the first line with text, without its leading `#` (the rule in [file-format.md](file-format.md#title)), taken from the editor's text so it updates on every edit before the note is saved. A note without such a line shows its filename without `.md`, and a new note without a file shows "New Note". It is empty while the notes folder is unreachable or loading. The title has no markers for unsaved changes or conflicts and no click action; dragging it moves the panel
- The panel has a compact toolbar (`unifiedCompact`, D70) that keeps one height; the editor, Preview, banners, the switcher and Note Info sit below it. Its trailing items are AppKit's own, in this order: the Share button, the actions button and, at the trailing edge, the switcher's search item, which AppKit draws in its own shape as in Finder; the actions button is kept out of the overflow menu. Dragging the bar moves the panel
- The title bar's close button, `⌘W` and `Esc` all hide the panel and save the open note
- If the notes folder is unreachable, the panel shows a message with a "Choose Notes Folder…" button instead of the editor
- Choosing a folder that cannot be read in the picker keeps the previous folder open and leaves `config.json` unchanged
- A folder notice is shown under the session banner when a `notesDir` change from outside is pending (the open note cannot be saved yet) or the folder cannot be scanned; see [settings.md](settings.md#live-reload)

## Global hotkey

- Default `⌃⌥N`, configured with the `hotkey` setting (format in [settings.md](settings.md#shortcut-format))
- Toggle behaviour:
  - panel hidden → show and focus
  - panel visible, not focused → focus
  - panel visible and focused → hide
- Letters and digits map to the key that types them in the current ASCII-capable keyboard layout, falling back to the ANSI position. The registration is redone when the input source changes (D37)
- A shortcut whose only modifiers are Option or Option+Shift is not registered (macOS refuses it) and the menu shows a specific warning
- If the shortcut cannot be registered (taken by another app), the menu shows a warning item and the panel stays reachable from the menu

## Keyboard shortcuts inside the panel

| Shortcut | Action |
|---|---|
| `⌘P` | Open the switcher |
| `⌘N` | New note |
| `⇧⌘P` | Pin or unpin the current note; in the switcher, the selected note |
| `⌃X` | Move the current note to trash; in the switcher, the selected note |
| `⌘I` | Show or hide the open note's info (does nothing without a note in the editor) |
| `⌘E` | Switch the open note between Edit and Preview (does nothing without a note in the editor) |
| `⌘[` | Back: show the previous note of the [note history](#note-history) |
| `⌘]` | Forward: show the next note of the note history, as `⌘[` does |
| `Esc` | Cancel the tag field if open, otherwise close the switcher or the note info if open, otherwise hide the panel |
| `⌘T` | Edit the selected note's tags (in the switcher) |
| `⌘↵` | Create a note from the query (in the switcher) |
| `⌘W` | Hide the panel |
| `⌘,` | Open Settings |
| `⌘K` | Open the action menu |
| `⌘Z` / `⇧⌘Z` | Undo / redo (per note, lost when switching notes and on reload) |
| `⌘X` / `⌘C` / `⌘V` / `⌘A` | Cut / copy / paste / select all |

On a keyboard layout where `[` and `]` need a modifier (German, Swiss, French), `⌘` with the keys at the US bracket positions acts as `⌘[` and `⌘]`; a layout that types the brackets plainly is matched by character only.

- The panel handles these shortcuts itself, because a menu-bar app is not active while the panel takes typing
- `⌃X` is taken before any view sees it, so it works from anywhere in the panel. With the switcher open it trashes the switcher's selected note ([Switcher](#switcher)); otherwise it trashes the note in the editor and shows a new empty note. The editor and the switcher's fields keep every other key of the macOS text system: `⌘⌫` deletes to the start of the line, and `⌃A`, `⌃E`, `⌃K`, `⌃N`, `⌃P` move and edit as in any Mac text view (D55, D61)
- `⇧⌘P` is taken the same way and works from Edit, Preview and the switcher. It acts on the switcher's selected note while the switcher is open, otherwise on the note in the editor. It beeps when there is nothing to pin (no note, no file yet, invalid frontmatter, a note that is not downloaded or unreadable) or the write fails; the pin icon staying as it was is the visible signal. With the switcher's tag field open it does nothing and does not beep
- In the switcher's fields `⌘Z` edits the field, never the note
- A click into the toolbar's search field while the switcher's tag field is open changes nothing

## Share and Export

- The toolbar's Share button sits right before the "…" button, so the two share one glass shape. It is AppKit's sharing picker item with the system share symbol and the accessibility label "Share", and opens the system share picker (Messages, Mail, AirDrop, Notes…) below the button
- It shares one plain-text item: the note's body as Markdown, without the frontmatter, read from the editor's current text when the picker opens, so unsaved edits are included. Sharing never saves or changes the note; a new note without a file is shared the same way
- It is disabled without a notes folder, without a shown note, and while the note's text is empty or whitespace only
- The picker keeps the panel visible and key; cancelling it keeps the panel and its focus. Choosing a service that brings another app forward hides the panel like any app switch does under `hideOnDeactivate`. It has no action-menu item and no shortcut

Export saves a copy of the note through the action menu's Export ▸ Markdown… and PDF… ([Action menu](#action-menu)).

- Markdown… saves the note's body as Markdown, without the frontmatter, as UTF-8, from the editor's current text at the moment the item is chosen, so unsaved edits are included and a reload while the sheet is open does not change what is saved. It never saves or changes the note
- The standard save sheet opens attached to the panel. The suggested name is the note's file name with the `.md` extension; a note without a file gets the slug of its title line, or of the creation time when there is no usable title
- The sheet starts in the folder it remembers from the last export. When that folder is inside the notes folder, it starts in Documents instead, or in the home folder when Documents is inside the notes folder too
- An export never goes into the notes folder or a folder below it: the sheet refuses such a destination with "Choose a folder outside the notes folder." and stays open. The write refuses it again, so exports never overwrite a note or appear as a note created behind the store's back. Choosing an existing file outside the notes folder asks to replace it, as any save sheet does
- PDF… saves the Preview rendering of the same text as a paginated PDF, with the same sheet, suggested name (extension `.pdf`), starting folder and refusal of the notes folder. It looks like Preview with the current font and size settings, always dark text on white whatever the Mac's appearance; the print margins of the system's default paper are the page margins. Pages break between blocks and between table rows; a block taller than a page (a long code block) breaks between its lines, and a table taller than a page keeps its rows whole. A table's header row is not repeated on the next page. Exporting does not disturb the live Preview
- A write that fails shows an alert sheet on the panel with the reason: no permission, not enough space, or a generic failure, each saying what to do. The note is untouched. Cancelling the sheet does nothing
- Hiding the panel ends an open sheet as cancelled. A write already confirmed finishes; if it fails while the panel is hidden, no alert is shown

## Action menu

A pop-up menu of the panel's actions, so they can be found without knowing the shortcuts (D49).

- Opened by `⌘K` or by clicking the "…" button, a toolbar item next to the search item at the trailing end of the panel's title bar. The button uses the `ellipsis` symbol in the toolbar's own style, follows the appearance, and has the accessibility label "Actions". A click opens the menu below the button; `⌘K` opens it below the toolbar at the panel's trailing edge, since AppKit gives no position for a toolbar item
- Items, in order:

  | Item | Shortcut shown |
  |---|---|
  | New Note | `⌘N` |
  | Open Note… | `⌘P` |
  | Note Info | `⌘I` |
  | Show in Finder | none |
  | Preview | `⌘E` |
  | — | |
  | Back | `⌘[` |
  | Forward | `⌘]` |
  | — | |
  | Export ▸ Markdown…, PDF… | none |
  | — | |
  | Pin Note / Unpin Note | `⇧⌘P` |
  | Move to Trash | `⌃X` |
  | — | |
  | Settings… | `⌘,` |
  | Hide Panel | `⌘W` |

- Choosing an item that has a shortcut does exactly what its shortcut does, with the same rules (`⌃X`'s "a new note with text gets its file first" included). Pressing an item's shortcut while the menu is open chooses that item and closes the menu
- Move to Trash acts on the switcher's selected note while the switcher is open, as `⌃X` does, and on the note in the editor otherwise. Pin Note acts on the same note as `⇧⌘P`; its title reads Unpin Note while that note is pinned
- Show in Finder selects the note's file in a Finder window. It acts on the switcher's selected note while the switcher is open and on the note in the editor otherwise, including the note the editor shows as too large, unreadable or downloading; it never reads or changes the note
- While the switcher is open, Open Note… has a check mark and choosing it closes the switcher, as `⌘P` does. Likewise Note Info while the note info is open, and Preview while the note is shown in Preview
- Disabled items:
  - New Note, Open Note…, Note Info, Show in Finder, Preview and Move to Trash while the panel shows the "Choose Notes Folder…" message instead of the editor
  - Note Info and Preview while there is no note in the editor
  - Show in Finder while there is no note in the editor or the editor's note has no file (new and not yet saved, or deleted elsewhere); with the switcher open, no selected row or the tag field open
  - Back and Forward while the panel shows the "Choose Notes Folder…" message, and while the note history has no note in their direction; the switcher and the note info being open do not disable them
  - Export ▸ Markdown… and PDF… without a note in the editor and while the note's text is empty or only whitespace; the Export item itself is disabled with them
  - Pin Note while there is nothing to pin, as `⇧⌘P` beeps: no note in the editor, a new note without a file, a note with invalid frontmatter, not downloaded or unreadable; with the switcher open, no selected row or the tag field open
  - Move to Trash while there is nothing to move to the trash: no note in the editor, or a note without a file whose text is empty or only whitespace; with the switcher open, no selected row or the tag field open
- Export acts on the note in the editor, unsaved edits included, even while the switcher is open; the items have no shortcut and no check mark
- `⌘K` does nothing while the switcher's tag field is open, like the other switcher keys; in the switcher's query field it opens the menu
- `Esc` or a click outside closes the menu without choosing anything; the panel stays visible and the focus returns to where it was. `Esc` never reaches the panel while the menu is open, so it does not also hide the panel
- The panel hiding (the global hotkey, `eminor panel hide`) closes the menu first
- The menu is part of the app, so opening it does not count as losing focus for `hideOnDeactivate`

## Menu bar

- Show Notes (with the hotkey shown)
- New Note
- The pinned notes, newest first and at most ten, then a separator; the section is absent while no note is pinned
- Five most recently updated notes that are not pinned, from the index
- Open Notes Folder in Finder
- Settings… (`⌘,`)
- Tools ▸ Install Command-Line Tool… (links the bundled `eminor` at `~/.local/bin`, `cli.md` "Installation")
- Tools ▸ Install Agent Skill… (copies the bundled agent skill into the user skills folders of the agents present, [Agent skill](#agent-skill))
- A warning item for each problem: shortcut unavailable or Option-only, `config.json` invalid or partly invalid, control server failed to start, and "Conflict notes to review: N" while the index holds any conflict note ([sync-and-conflicts.md](sync-and-conflicts.md#conflict-notes)). Choosing the conflicts warning shows the panel and opens the [conflicts-only switcher](#conflicts-only-switcher)
- Help ▸ About E Minor ([About](#about))
- Help ▸ Documentation (opens the repository in the default browser)
- Quit

## About

- "Help ▸ About E Minor" opens the standard macOS About panel with only the app icon, "E Minor", "Version X.Y.Z" (the release version, without a build number) and, as its footer, "© <year> <author> · MIT License". No credits and no license texts (they ship in the bundle, `Contents/Resources/LICENSE` and `Contents/Resources/Licenses/`). The footer comes from `NSHumanReadableCopyright` in `project.yml`; its year is updated by hand
- Choosing About again while the panel is open brings the same panel forward
- Like the Settings window, it opens above the panel in both `alwaysOnTop` modes and follows a change of the setting while it is open. Opening it does not hide the panel, including with `hideOnDeactivate` on. Closing it gives focus back to the panel when the panel is visible, without bringing other windows forward

## Switcher

- An overlay inside the panel, not a separate window. `⌘P` opens it; `⌘P` while it is open closes it. Each opening starts with an empty query
- The search field is the panel toolbar's search item (D70). While the switcher is closed the item is a round magnifier button, disabled without a notes folder, with the tooltip "Search Notes ⌘P"; clicking it opens the switcher like `⌘P`, except that it never closes an open one. While the switcher is open the item is the query field, labelled "Search notes", and the window title is hidden. The magnifier and the field are two toolbar items, only one of them shown: the field replaces the magnifier when the switcher opens and gives the keyboard back when it closes. While the query is empty, focus moving elsewhere, such as the tag field or the list, may fold the field to AppKit's own magnifier with the switcher still open; focus returning to it (the tag field closing, a click on it) expands it again. Each change of the field's text, including the clear button, ranks the list at once. The result list fills the panel below the toolbar, sorted by effective `updated` (then by path) when the query is empty; while the query has no text words (empty, or only `#tags`), pinned notes are listed first, each group sorted the same way
- Matching (D43): each text word must match the note's title or its folder path as a subsequence (`mtng` finds `Meeting`). Case and accents are ignored, as in `eminor search`. Results are ranked by a score that rewards consecutive characters, characters at word starts and title matches over folder matches; ties go to the newest effective `updated`, then to the path. Pinning does not change the order of ranked results
- Query words starting with `#` filter by tag (all must match); a tag also matches its nested tags, as in `cli.md` (D29)
- Each row starts with a document icon and shows the title, folder, tags and relative update time. A conflict note shows a "Conflict" badge (`sync-and-conflicts.md`). The list is inset by 8 pt and the selected row is a rounded rectangle in the system selection colour, with the system's selected-text colour on it; while the panel is not key the selection is drawn in the unemphasised selection colour and the text keeps its normal colours. The icon is hidden from VoiceOver
- Opening the switcher shows the last list at once. While the folder is watched, the list follows the index, which the watcher keeps current, and opening never rescans (D57). A folder that is not watched is rescanned in the background on each opening, so notes written by the CLI or other apps appear when the scan finishes (D44)
- `↑`/`↓` move, `↵` opens the selected note and closes the switcher. A single click on a row opens it. A row whose file is gone beeps, the folder is rescanned and the switcher stays open
- `⌃X` moves the selected note to the trash (`.trash/`, as `eminor note rm`) without asking, since the trash keeps it. The switcher stays open and the row that takes its place is selected, or the row above when it was the last. When the selected note is the one in the editor, its text is saved first and the editor shows a new empty note behind the switcher. A row whose file is gone beeps, the folder is rescanned and the row disappears. Without a selected row `⌃X` beeps (D61)
- When the selected note leaves the list for any other reason (deleted elsewhere, renamed), the row that takes its place is selected
- `⌘↵` creates a note from the query: the body is `# <title>` and a line break, where the title is the query's text words as typed, joined with single spaces; the query's `#tag` words become its tags. The file is created in the notes root and saved at once, then opened with the cursor on the line below the heading. A query without text words has no title and `⌘↵` beeps
- A hint bar at the bottom of the switcher lists the keys that apply, in this order: "Open ↵", "Tags ⌘T", "Pin ⇧⌘P" ("Unpin" when the selected row is pinned) and "Trash ⌃X" when the list has results, "Close esc", then "Create “<title>” ⌘↵" when the query has text words. Each hint is its label in the secondary colour followed by its keys, each key drawn as a small rounded key cap. The bar is always shown. When the panel is too narrow, the create hint's title is truncated first, keeping its keys, and then the bar is cut at the end. VoiceOver reads it as one label, with the keys spelled out as words after each action ("Open, Return")
- A pinned row shows a filled pin icon instead of the document icon, in the list and in query results, and VoiceOver adds "Pinned" to its label. When the selected row moves, for example after a pin, the list scrolls to keep it visible
- An empty list shows "No notes" for an empty query and "No matching notes" otherwise
- `⌘T` turns the selected row's tags into an inline text field holding the tags separated by spaces (a leading `#` is optional)
  - An empty field shows the placeholder "Tags, separated by spaces"
  - While the field is open the hint bar lists "Save ↵" and "Cancel esc" instead
  - `↵` saves, `Esc` cancels a field that has not been committed. Any invalid word is named under the field and nothing is saved
  - A failed save of the open note's tags leaves them unchanged
  - A note that is not downloaded keeps its tags and the field says it is still downloading
  - While the field is open, `↑`/`↓`, `↵` (open), `⌘↵`, `⇧⌘P` and `⌃X` do nothing
- The switcher closes when another note is shown (switcher open, `⌘N`, menu, `eminor note open`), on `⌘N` and when the panel hides. A reload of the same note and the empty note shown after `⌃X` trashed the open note keep it open

### Conflicts-only switcher

A mode of the switcher that lists only conflict notes.

- Opened from the menu bar's conflict warning; it opens the switcher, or switches an open one into the mode, and closes the note info first. It does not appear in the panel's shortcuts
- The list holds only conflict notes, sorted as usual (pinned ones first while the query has no text words). The query filters within them
- An empty list shows "No conflict notes"
- `⌘↵` does nothing and the hint bar has no "Create" entry, since a note created from the query would not be a conflict note
- `⌘P` closes the switcher as usual. Closing it, hiding the panel and changing the notes folder end the mode, so the next `⌘P` shows the full list
- A folder that is not watched is rescanned in the background when the mode opens, as for the normal switcher

## Note info

A read-only overview of the open note's metadata (D54).

- An overlay inside the panel, over the editor, like the switcher. `⌘I` or the action menu's Note Info opens it; `⌘I` while it is open closes it. Only one overlay is open at a time: opening the note info closes the switcher, which collapses the toolbar's search field back to the magnifier, and `⌘P` closes the note info before opening the switcher
- It shows the note's title as its heading, then these rows:

  | Row | Content |
  |---|---|
  | Folder | the folder path relative to the notes root, or "Notes folder" for the root |
  | File | the filename, with a "Show in Finder" button |
  | Created | effective `created`, as a medium date and short time in the current locale and time zone |
  | Updated | effective `updated`, same format, followed by the relative time ("2 hours ago") |
  | Tags | the tags as written, each with a leading `#`, or "None" |
  | Pinned | "Yes" or "No" |
  | ID | the 8-character short ID, as the CLI prints it (`cli.md` "JSON output"), or "None" when the note has no `id` of its own |

- Effective dates follow [file-format.md](file-format.md): the frontmatter value, or the file's dates when it is missing
- Status lines above the rows:
  - "Conflict note" for a conflict note (`sync-and-conflicts.md`)
  - "Invalid frontmatter" when the note's frontmatter is invalid
  - "Unsaved changes" while an edit is waiting for autosave and the last save did not fail
  - the save-failure text while the last save, or the last attempt to leave the note, failed
  - "Conflict saved as <file>" after a save kept the other version in a conflict note
- A note without a file yet shows only the status "Not saved yet", no rows. A note whose file was deleted elsewhere shows only "Deleted elsewhere; the text is kept in the editor", no rows
- The rows come from the note's file as it is now: opening the info and every refresh reads its metadata again. When the file cannot be read or is not valid UTF-8, the info shows the title from the editor and "Details unavailable"
- Values are selectable, so they can be copied; the info never edits the note
- The rows update when the note is saved or reloaded while the info is open
- `Esc` and `⌘I` close it and return the focus to the editor. It also closes when another note is shown (Move to Trash included), on `⌘N` and when the panel hides
- The editor never has the keyboard focus while the info is open, so typing does not change the note. `⌘T` and `⌘↵` do nothing

## Editor

- The panel shows the open note in Edit mode, described here, or in [Preview](#preview). Elsewhere in this spec "the note in the editor" includes a note shown in Preview
- `NSTextView` with TextKit 2. Shows the body only; frontmatter is hidden and restored on save
- Styling comes from `EMinorCore.MarkdownStyler`, which turns the body into style spans. The app maps each span kind to attributes through a theme

| Span kind | Look |
|---|---|
| `heading1`–`heading6` | larger, bold, sizes decreasing by level |
| `strong`, `emphasis`, `strikethrough` | bold, italic, struck through |
| `inlineCode`, `codeBlock` | code colour (indigo), tinted background |
| `codeKeyword` | pink |
| `codeString` | red |
| `codeNumber` | blue |
| `codeComment` | secondary colour |
| `blockquote` | secondary colour, indented |
| `listMarker`, `taskMarker` | secondary colour |
| `link` | link colour; `⌘`-click opens it |
| `thematicBreak` | secondary colour |
| `syntax` | the markdown markers (`#`, `**`, `` ` ``, `>`) dimmed |

- Colours are system colours, so they follow light and dark appearance and Increase Contrast. There is one built-in palette; editor colours are not configurable (D52)
- Inside code, `syntax` (the fences) wins over a highlight kind, and a highlight kind wins over the code colour. A link around inline code keeps the link colour; code inside a block quote or list keeps the code colour rather than the secondary colour

- A single plain click on a task checkbox (`- [ ]` / `- [x]`) toggles it as an undoable edit (its own undo step). Modified clicks and double clicks do not start a toggle gesture beyond the first click; a drag selects as usual
- The pointer is a hand over a checkbox when a plain click would toggle it, and over a link while `⌘` alone is held; otherwise it is the I-beam. Pressing or releasing `⌘` updates it without moving the mouse. It stays the I-beam while the text is being composed (marked text) or the styling does not match the text yet
- `⌘`-click on a link opens it (D41):
  - a destination with an `http:`, `https:` or `mailto:` scheme (case-insensitive) opens in its default app; a destination with any other scheme (`file:`, `smb:`, `ssh:`, `tel:`, `javascript:`, …) is ignored
  - a relative path ending in `.md` that resolves inside the notes folder opens that note in the panel, saving the current note first; a leading `/` is relative to the notes root. A missing note beeps
  - anything else (in-note `#anchors`, other files, paths escaping the root) does nothing
  - images are styled like links but are not clickable
  - bare links are detected in text outside code, links, images and tables (the preview does link them in table cells), by the GFM extended autolink rules, and are styled in the link colour like other links; text between inline HTML tags is ordinary text, the tags themselves are not linked:
    - `http://` and `https://` (case-insensitive) not directly after an ASCII letter, followed by a domain; a domain without a period (`http://localhost:3000`) is accepted. The destination is the text as written
    - `www.` (lowercase only) at the start of the text or after whitespace, `*`, `_`, `~` or `(`, followed by a domain. The destination is `http://` plus the text
    - an email address (ASCII only), with the destination `mailto:` plus the address; a `mailto:` written directly before it is part of the link and the destination is the text as written
    - a domain is made of letters, digits, `_` and `-` separated by periods, with no `_` in its last two segments; non-ASCII letters and digits are accepted. The path runs up to whitespace or `<`
    - trailing `? ! . , : * _ ~ ' " ;` are not part of the link, nor is a `)` that has no matching `(` in the link; a trailing named entity (`&` plus letters plus `;`, as in `&hl;`) is dropped whole
    - differences from GitHub: emphasis splits the text first, so `https://example.com/pkg/__init__.py` links only up to `pkg/`; the start of a text run counts as a `www.` boundary, so `` `code`www.example.com `` links; there is no `ftp://`; emoji and symbols are not domain characters; the underscore rule applies at any number of periods; links are also found inside an unclosed `[`; a trailing `]` is not trimmed, so `[https://x.y]` links `https://x.y]`; a `.` or `_` followed by a combining mark is one character and does not act as a separator in a domain
- Only attributes change while restyling, never the text, so selection and undo are unaffected
- Each restyle parses the whole body, off the main actor, for the newest text only (one parse in flight); a note that is loaded or reloaded is styled synchronously, so it never shows unstyled. Incremental restyling only if measurements show a need (D40)
- Tables, HTML blocks and inline HTML, backslash escapes, footnotes, wiki links and link reference definitions are left unstyled
- Inline markup is left unstyled where the parser's source positions are unreliable: after a backslash hard break, and in a list item's continuation line whose indentation differs from the item's content column. Bare links follow the same rule, and text that contains a backslash escape or an entity reference is not scanned for them in the editor (the preview links it). Parsing and span collection run on a thread with a 256 MiB stack, so deeply nested input (brackets, emphasis delimiters, up to 20,000 quote or list levels) is styled normally. A body with a line that opens more than 20,000 quote or list containers is shown unstyled without parsing, as is a body when that thread cannot be created (D40)
- A note that is not downloaded shows a "Downloading…" placeholder and opens by itself once its content arrives (see [sync-and-conflicts.md](sync-and-conflicts.md#files-not-yet-downloaded)). `note.open` on such a note succeeds and shows the placeholder
- Notes larger than 1 MiB are not opened in the editor: the panel shows a message with "Show in Finder". `note.open` on such a note still succeeds and shows that message. The CLI is unaffected (D36)
- Fonts (D51): base size from the `fontSize` setting. The font comes from the `editorFont` setting:
  - `"monospaced"` or a family name: all text, code included, in that font
  - `"proportional"`: text in the system proportional font, code in the system monospaced font
  - a family that is not installed, matched by exact, case-sensitive name (`"menlo"` is not `"Menlo"`): the system monospaced font, without a warning. The setting is not rewritten, so installing the font again restores it. A font installed while the app runs is used from the next launch or the next font setting change
  - bold and italic use the family's own faces; a family without a requested face shows the closest one it has (bold italic, then bold, then italic, then regular)
- Lines have 0.2 × `fontSize` of extra space below each line, in the editor and in Preview alike

## Code highlighting

- Fenced code blocks are highlighted when the first word of the info string (up to a space, tab or `{`, so ` ```js {.x} ` is `js`) names a known language, matched case-insensitively for ASCII (` ```Go ` works). Indented code blocks, fenced blocks with no or an unknown language, and inline code are shown in the code colour only (D52)
- Highlighting is colour only; fonts and weights do not change, so columns stay aligned
- Languages and the info strings that select them:

  | Language | Info strings | Comments | Strings |
  |---|---|---|---|
  | Swift | `swift` | `//`, `/* */` | `"…"`; multi-line `"""…"""` |
  | Go | `go`, `golang` | `//`, `/* */` | `"…"`, `'…'`; multi-line `` `…` `` (no escapes) |
  | JavaScript | `javascript`, `js`, `jsx` | `//`, `/* */` | `"…"`, `'…'`; multi-line `` `…` `` |
  | TypeScript | `typescript`, `ts`, `tsx` | `//`, `/* */` | `"…"`, `'…'`; multi-line `` `…` `` |
  | PHP | `php` | `//`, `#`, `/* */` | `"…"`, `'…'` |
  | Python | `python`, `py` | `#` | `"…"`, `'…'`; multi-line `"""…"""`, `'''…'''` |
  | Shell | `sh`, `shell`, `bash`, `zsh`, `fish` | `#` | `"…"`, `'…'` (no escapes inside `'…'`; `'` after a word character is an apostrophe) |
  | YAML | `yaml`, `yml` | `#` | `"…"`, `'…'` (`''` escapes a quote, no backslash escapes; `'` after a word character is an apostrophe, so `It's fine` stays plain) |
  | JSON | `json` | none | `"…"` |
  | SQL | `sql` | `--`, `/* */` | `'…'` (`''` escapes a quote, no backslash escapes) |

- Keywords are the language's reserved words, literals (`true`, `false`, `null`, `nil`, `None`, …) and common contextual keywords (Swift `async`, `await`, `some`; TypeScript `type`, `interface`). They match whole words only: a word is ASCII letters, digits, `_` and `$`, plus any non-ASCII character, so `función` does not contain `func` and PHP's `$function` is not a keyword. Matching is case-sensitive, except in SQL
- A number starts with a digit that does not follow a word character (`x1` is not a number) and runs to the end of the word, so `0x1F`, `1_000` and `3.14` are one number. A digit after `.` starts a number (`.5`, and the `5` in `a.5`)
- The `>` markers and indentation that a block quote or list item puts before a code line are never coloured as code
- Backslash escapes a character in strings, except where the table says otherwise
- In shell and YAML, `#` starts a comment only at the start of a line or after whitespace, so `$#` and `a#b` are not comments; in PHP and Python `#` starts a comment anywhere outside a string
- A single-line string without a closing quote ends at the end of its line, so a stray quote never colours the rest of the block. Block comments and multi-line strings continue on the following lines and end at the closing fence at the latest
- Highlighting is approximate: it does not parse the language, so string interpolation, heredocs, regular expression literals and raw strings may be coloured incompletely
- Highlighting is part of the styling pass and runs with it, off the main actor; its cost is linear in the size of the code

## Preview

A read-only view of the open note with the markdown rendered: markers hidden; lists, quotes, code blocks, rules and tables drawn (D56).

### Mode

- `⌘E` or the action menu's Preview switches the open note between Edit and Preview. While the switcher or the note info is open, `⌘E` closes it and switches
- The mode a note opens in:
  - always Edit: a new note (`⌘N`, the switcher's `⌘↵`, the empty note shown after Move to Trash), a note whose body is empty or only whitespace, and `eminor note new --open`
  - otherwise the `openNotesIn` setting (default Preview, [settings.md](settings.md#settings)): a note opened from the switcher, the menu bar's pinned and recent notes, a note link, `eminor note open`, or reopened at launch or after a folder change
  - `eminor note open --edit | --preview` names the mode, also for the note already shown (control protocol `mode`)
  - a note returned to through Back or Forward opens in the mode it was left in, not by these rules ([Note history](#note-history))
- The mode stays while the note stays shown: hiding and showing the panel (hotkey, `eminor panel show`), opening and closing the switcher, the note info or the action menu, a reload after an external change (also one that ends in a conflict copy), a deletion of the file elsewhere, saving, and opening the note that is already shown without a mode keep it. Showing another note applies the rules above again. The mode is never stored; changing `openNotesIn` applies from the next note opened
- Switching keeps the reading position: the block at the top of the view stays at the top. Switching to Edit restores the cursor and selection the note had in Edit; for a note that opened in Preview, the cursor goes to the start of the block at the top of the view
- Keyboard focus follows the mode: when the note shown, replaced or reloaded in the other mode had focus, the view of the new mode takes it
- Preview shows the text in the editor, saved or not. Switching neither saves nor changes the note; autosave runs as usual
- Banners, the folder notice and the note info behave the same in both modes

### Rendering

- Body only; frontmatter is hidden as in the editor
- The editor's font (`editorFont`, `fontSize`), appearance and colours, so the two modes differ only in markup. A change to these settings while in Preview redraws it in place
- Blocks are separated by one fixed gap, the height of a blank line in the editor, whatever number of blank lines the source has, except inside a tight list (CommonMark: no blank line between its items or between the blocks of one item), whose items and their blocks follow each other without a gap, as in the editor
- Nothing is read from disk or the network while rendering

| Element | Shown as |
|---|---|
| Headings | bold, sizes as in the editor, without `#` or the setext underline |
| Paragraphs | the text, with every line break kept as typed |
| Hard line breaks | a line break, without the trailing spaces or `\` |
| Emphasis, strong, strikethrough | italic, bold, struck through, without markers |
| Inline code | code colour on a tinted background, without backticks |
| Code blocks | without fences, on a tinted background across the full width, highlighted as in [Code highlighting](#code-highlighting); long lines wrap |
| Block quotes | indented, secondary colour, one vertical bar on the leading side per level instead of `>` |
| Bulleted lists | `•`, `◦`, `▪` by nesting level, repeating from the fourth; wrapped lines align with the item's text |
| Numbered lists | numbers counted up from the list's first number (`1.` `1.` `1.` shows 1, 2, 3), with the `.` or `)` delimiter as written |
| Task items | an empty or a checked checkbox in place of the list marker and `[ ]` / `[x]` |
| Links and autolinks | the link text (an autolink's address without `<>`) in the link colour; the destination as a tooltip |
| Bare links | `http://`, `https://` and `www.` addresses and email addresses as in the [editor](#editor), in the link colour, with the destination as a tooltip, also in table cells; not inside code, links, images or inline HTML tags |
| Reference links | resolved through their link reference definitions, which are not shown |
| Images | an image symbol and the alt text, in the secondary colour; nothing is loaded |
| Thematic breaks | a thin line across the full width |
| Tables | a grid: header row bold with a line below it, each column aligned as in the delimiter row, inline markup rendered in cells. Columns fit their content; when the table is wider than the panel, cell text wraps |
| HTML blocks and inline HTML | the source text as written, never interpreted |
| Backslash escapes, entity references | the character they stand for (`\*` is `*`, `&amp;` is `&`) |

- Footnotes and wiki links are plain text, as in the editor
- A body that the editor shows unstyled because of its nesting depth (see [Editor](#editor)) is shown as plain source text, as is a body when rendering cannot run

### Interaction

- Text is selectable; `⌘A` selects all. `⌘C` copies the selection as plain text as shown: no markers, bullets and numbers as drawn, a checkbox as `☐` or `☑`, an image as its alt text, a table row as its cells separated by tabs
- `↑`/`↓`, `Page Up`/`Page Down`, `Space`/`⇧Space` and `Home`/`End` scroll. Typing, paste and cut change nothing
- The other panel shortcuts (`⌘P`, `⇧⌘P`, `⌘I`, `⌘N`, `⌘[`, `⌘]`, `⌃X`, `⌘K`, `⌘,`, `⌘W`) and `Esc` work as in Edit, also while a table cell has the keyboard focus after a click; the scroll keys scroll the preview from a cell too
- A plain click on a link, or a `⌘`-click, opens it by the editor's link rules (D41). The pointer is a hand over a link and over a checkbox, by the same modifier rule as the click: a plain click or a `⌘`-click on a link, and a plain click on a checkbox, show the hand; any other modifier combination shows the I-beam, and so does `⌘` over a checkbox. Pressing or releasing a modifier updates it without moving the mouse
- Links inside table cells open like any other link, by a plain click or a `⌘`-click, with the pointer a hand over them. Cell text is selectable within the cell, and a selection that spans the table copies the whole table as tab-separated rows
- A single plain click on a checkbox toggles it: the note's `[ ]` or `[x]` changes as an undoable edit (its own undo step), saved by autosave, and the preview updates in place at the same position. When the note's text no longer has a checkbox at that place (it changed after the preview was drawn), nothing changes and the app beeps
- `⌘Z` / `⇧⌘Z` undo and redo the note's edits in both modes, checkbox toggles included
- After a reload in Preview the block that was at the top stays at the top, or the nearest block before it when it is gone
- VoiceOver reads the rendered text; each checkbox is announced as checked or unchecked, and table cells are reachable as a grid
- A note is rendered before it is shown in Preview, so its source never flashes. Rendering parses the whole body off the main actor, like styling

## Note history

Back and Forward move over the notes shown in the panel, as in a browser (D72).

- What records a visit: leaving a note for another one through the switcher, the menu bar's recent notes, a note link, the conflict banner's Open Conflict Note, `eminor note open`, `⌘N`, a note created from a title, or reopening the folder's last note. A new visit clears Forward
- What does not: reopening the note already shown, a reload after an external change, switching between Edit and Preview, a folder change, a refused leave (the note stays open), a note that is empty and was created in this session (it is discarded), and a note without a file or whose file was deleted elsewhere. Text saved from a deleted note into a new file on leaving is not in the history
- An entry is identified by the note's `id`, or by its path when the file has no `id` of its own or carries one copied from another file; an unreadable, too-large or not-downloaded note is recorded by path, without position
- The history lives in memory: empty at launch, at most 100 entries in each direction (the oldest are dropped), cleared when the notes folder changes to another folder. Choosing the same folder again, or a folder that cannot be used, keeps it
- Going back or forward shows the note in the mode it was left in, whatever `openNotesIn` says, at the position it was left in: the source offset at the top of the view and, when the note had been in Edit, the selection. A note that had not been in Edit puts the cursor at the start of the top block when it switches to Edit. A note whose body is empty or whitespace by then opens in Edit
- A note renamed or moved elsewhere is found by its `id`. A note that is gone, trashed or whose file cannot be found is skipped and dropped from the history, and the next entry is tried; the entry of the note already shown is dropped. When no entry can be opened, the panel beeps. A note that cannot be read opens as its placeholder, as from the switcher
- Moving a note to Trash from the panel removes its entries; a note trashed by the CLI or another device is skipped when reached. Revisiting the note on top of a stack replaces that entry with the newer mode and position. Leaving a note that cannot be saved is refused as for any other switch, and the history stays as it was
- An open switcher or note info closes only once a note is shown. When nothing opens (no entry left that can be opened, or the open note cannot be saved), they stay open

## Notes lifecycle in the editor

- `⌘N` creates a note in memory only. Its file is created once the body has a line break after a non-empty first line, or when the note is left, the panel hides or the app quits, so the fixed filename (D6) comes from a finished first line. While a file is being created it can briefly appear empty (see [file-format.md](file-format.md#writing-files))
- Only a note created in the current session is removed when it is still empty on leaving. An existing note that the user emptied is saved empty and kept
- After Move to Trash (`⌃X`) the note is in the trash and a new empty note is shown. A new note that has text but no file yet gets its file first, so its text can be recovered from the trash; one without text only is replaced. A note whose file was deleted elsewhere has its text written as a new note that is then trashed, so the text is still recoverable; when that write fails the note stays open
- Unsaved text is never dropped. Leaving a note with unsaved edits that was deleted elsewhere writes its text as a new note in the same folder. When even that fails, leaving (switching, new, open) is refused and the note stays open with a banner; quitting asks "Quit without saving" or "Cancel"
- The last open note is reopened at launch

## Saving

- Autosave 500 ms after the last keystroke, and immediately on panel hide, note switch, and quit
- Saves go through `FolderStore`; conflicts follow [sync-and-conflicts.md](sync-and-conflicts.md)
- A failed save shows a non-blocking banner in the panel and is retried on the next edit; the text stays in the editor

## Agent skill

`EMinor.app/Contents/Resources/Skills/eminor/` holds an agent skill (`SKILL.md` and `reference.md`, the `SKILL.md` format shared by Claude Code and Codex) that teaches a coding agent to manage notes through the `eminor` CLI and its `--json` output instead of editing the `.md` files directly (D60). The menu item "Tools ▸ Install Agent Skill…" copies it.

- **Targets:** Claude Code when `~/.claude` exists: `~/.claude/skills/eminor`. Codex when its home exists (an absolute `CODEX_HOME` from the app's environment, else `~/.codex`): `~/.agents/skills/eminor`, the user skills folder Codex scans. A `CODEX_HOME` that is empty, relative or starts with `~` counts as unset. With neither agent present, Claude Code is the only target, so the action is never a no-op
- **Marker and overwrite rule:** the installed `SKILL.md` ends with the line `<!-- eminor-skill <version> -->`, added by the installer. A destination folder whose `SKILL.md` ends with such a line is ours and is replaced. Any other occupant (a folder without the marker, a file, a link, an unreadable folder) is skipped and left untouched; the app never asks and never replaces it
- **Atomic replacement:** the skill is copied into a staging directory outside `skills/` and moved into place with one `rename`, so an agent never sees a half-written skill and a failure keeps the old copy. A destination that appears or changes between inspection and the move is detected and left alone
- **Alert:** one alert lists the agents the skill was installed for with their paths, and the agents that were skipped with the reason. It always says to restart running agent sessions, to reinstall after updating E Minor, and that the skill uses the `eminor` command (install it with "Tools ▸ Install Command-Line Tool…"). When the skill is not bundled in the build, the alert reports a failure
- **Refreshing:** the copy is not updated by the app; reinstall after updating E Minor
- **Uninstall:** remove the skill folder, for example `rm -r ~/.claude/skills/eminor`
