# App manual checklist

The app's UI is not covered by automated tests; this checklist is run by hand on a Mac before a change that touches `App/` is considered done. Logic lives in `EMinorAppCore` and is unit tested; the rows here cover what only a running app shows.

Each row is a behaviour to observe. Tasks that add app code add their rows to the matching section below.

Use a scratch notes folder and a scratch `EMINOR_DIR` for the CLI so the real notes are never touched.

## Launch

- [ ] the app shows no Dock icon and has no entry in the ⌘⇥ switcher; only the menu-bar item appears
- [ ] Finder, Get Info and Spotlight show the app icon (ruled page, red margin line, red sharp in the top-left), not a generic app icon, at every Finder icon size
- [ ] the menu-bar item shows the margin line and sharp at the weight of the neighbouring system icons, dark in a light menu bar, light in a dark one, and highlighted while the menu is open; VoiceOver reads it as "E Minor"
- [ ] an invalid `config.json` (not JSON) starts the app with a warning item in the menu

## Panel

- [ ] a new note shows "New Note" in the title bar
- [ ] typing a first line with or without a leading `#` updates the title on every keystroke, before saving
- [ ] a note without a title line shows its filename without `.md`
- [ ] with no reachable notes folder (the "Choose Notes Folder…" message), the title is empty
- [ ] the title does not change while Note Info is open; while the switcher is open the title is hidden and the search field sits in the toolbar, with no jump in the bar's height
- [ ] at the 320 pt minimum width a long title is truncated with an ellipsis clear of the close button and the "…" button; the title sits at the leading edge
- [ ] a note whose first line is thousands of characters long still types smoothly and shows a truncated title
- [ ] the title is dimmed when the panel is not key
- [ ] VoiceOver reads the note title as the window title
- [ ] typing in the panel leaves the previous app frontmost
- [ ] the panel shows over a full-screen app and on another Space
- [ ] with `hideOnDeactivate` on, clicking into the app you came from hides the panel; opening the folder picker does not
- [ ] with another app frontmost, a sheet on the panel takes typing and that app stays frontmost
- [ ] with `inactiveOpacity` below 100 the panel does not dim behind its sheet and dims again when the sheet ends and the panel is not key
- [ ] the global hotkey with a sheet open, including the "Replace?" sheet, cancels it and hides the panel; showing the panel again shows no sheet
- [ ] resize the panel to a non-default size and move it, quit, relaunch: width, height and position all match, also when quit with the switcher open; it cannot be resized below 320 x 240

## Shortcuts

- [ ] `⌘N` shows a new empty note; `⌘W` and `Esc` hide the panel; `Esc` does not open completions
- [ ] `⌘C`, `⌘V`, `⌘X`, `⌘A`, `⌘Z` and `⇧⌘Z` work in the editor while another app stays frontmost
- [ ] `⌃X` moves the note to the trash and shows a new empty note, also with the note info open; with the switcher open it trashes the selected row instead; `⌘⌫` deletes to the start of the line and trashes nothing
- [ ] `⌘E` switches between Edit and Preview in the panel, with the switcher or the note info open too, and does nothing without a note in the editor; it works while another app stays frontmost
- [ ] `⌘[` and `⌘]` go back and forward in Edit, in Preview and with the switcher or Note Info open (the overlay closes first); at the end of the history the panel beeps and an open overlay stays
- [ ] With a German or Swiss input source, `⌘` plus the keys at the US `[` and `]` positions go back and forward; with a US source they still do
- [ ] `⌃A`, `⌃E`, `⌃K`, `⌃N` and `⌃P` move and edit in the editor as in TextEdit; `⌘X` cuts

## Action menu

- [ ] with the switcher closed the toolbar shows only the "…" button and the magnifier, never a search field and never the `>>` overflow button; they look like Finder's round buttons, the magnifier at the trailing edge
- [ ] opening a note from the switcher, `Esc` and `⌘P` replace the field with the magnifier and leave the keyboard in the editor, not in the field
- [ ] the "…" toolbar button shows the `ellipsis` symbol without a menu arrow, in light and dark; VoiceOver reads "Actions"; hover shows its highlight
- [ ] Share and "…" sit in one glass capsule like Finder's, with even padding and an even gap between the icons, in light and dark; the magnifier stays a separate shape
- [ ] Share to Messages, Mail, Notes and AirDrop sends the note's body without the frontmatter, including unsaved edits, and saves nothing
- [ ] Share is disabled with no note open and with a whitespace-only note
- [ ] the panel stays visible and undimmed while the share picker is open; cancelling it keeps the panel and its focus
- [ ] choosing a service that opens another app hides the panel with `hideOnDeactivate` on
- [ ] the hotkey with the share picker open hides the panel cleanly
- [ ] VoiceOver reads "Share" for the button
- [ ] the compact toolbar has the same height with the switcher and Note Info open or closed; the editor, Preview, banners, the switcher and Note Info stay below it; dragging the bar moves the panel
- [ ] at 320 pt with a long title the "…" button stays visible and the title truncates before it
- [ ] a click opens the menu below the button with a gap; `⌘K` opens it below the toolbar at the panel's trailing edge
- [ ] the first click opens the menu even when the panel is not key; choosing an action or dismissing the menu leaves the panel key with typing where it was
- [ ] the menu follows the panel when Appearance is forced to Dark on a Light system and the reverse
- [ ] items read New Note `⌘N`, Open Note… `⌘P`, Show in Finder (no shortcut), Move to Trash `⌃X`, Settings… `⌘,`, Hide Panel `⌘W`; Preview `⌘E` sits with the note actions; `⌘,` is shown and matched on a layout where `,` sits elsewhere
- [ ] each item does what its shortcut does; with no folder New Note, Open Note… and Move to Trash are disabled; Move to Trash is also disabled in an empty or whitespace-only new note and in a too-large note
- [ ] Move to Trash stays enabled for an open note whose text was emptied or reduced to whitespace while its file still exists, and is disabled after the file is deleted in Finder while the text is only whitespace
- [ ] Open Note… is checked while the switcher is open and closes it when chosen
- [ ] Preview is checked while the note is shown in Preview and switches the mode when chosen; it is disabled without a note in the editor and with the folder message
- [ ] Back `⌘[` and Forward `⌘]` sit in their own group after Preview, with the shortcuts shown; each is enabled only when the note history has a note in its direction, and disabled with the folder message; they stay enabled while the switcher or Note Info is open
- [ ] Move to Trash from the switcher acts on the selected row like `⌃X` and keeps the switcher open; it is disabled with no row selected and while the tag field is open
- [ ] Show in Finder is disabled with no notes folder
- [ ] Show in Finder selects the editor's note in a Finder window and does not change the note or the panel's state
- [ ] Show in Finder from the switcher acts on the selected row and keeps the switcher open; with `hideOnDeactivate` on, Finder becoming active hides the panel
- [ ] Show in Finder is disabled for a new unsaved note and enabled once autosave has written its file; it is disabled with no row selected in the switcher and while the tag field is open (menu opened by a click on "…")
- [ ] Show in Finder is disabled for an open note whose file was deleted in Finder (the item is not enabled for a note that no longer has a file)
- [ ] a note that is not downloaded is revealed both from the editor's downloading placeholder and from the switcher; a too-large note is revealed from its placeholder
- [ ] Pin Note `⇧⌘P` sits right before Move to Trash; its title reads Unpin Note while the note it acts on is pinned and switches after choosing it
- [ ] Pin Note is disabled with no folder, in a new note without a file, in a note that is not downloaded and with the switcher's tag field open
- [ ] Pin Note from the switcher acts on the selected row like `⇧⌘P` and keeps the switcher open
- [ ] a click on the button with the switcher's tag field open opens the menu
- [ ] `Esc` or a click outside keeps the panel visible and typing continues in the editor or the query field
- [ ] Settings… opens the Settings window in front of the panel
- [ ] the global hotkey and `eminor panel hide` close the open menu and hide the panel, which does not come back
- [ ] with `hideOnDeactivate` on, opening the menu does not hide the panel; the previous app stays frontmost
- [ ] `⌘K` opens the menu in the editor and in the switcher's query field, and does nothing in the tag field
- [ ] `⌘K` opens the menu on AZERTY and Dvorak layouts
- [ ] an item's shortcut pressed while the menu is open chooses it once (no double firing)
- [ ] the Export submenu shows Markdown… and PDF… without shortcuts, in light and dark, and follows a forced appearance
- [ ] Export and both its items are disabled with no folder, with no note in the editor and in a new note with only whitespace; with a note having text they are enabled, also while the switcher is open

## Export

- [ ] Export ▸ Markdown… suggests the note's file name with `.md` for a saved note, and a slug of the title line for a new note
- [ ] after exporting to a folder outside the notes folder, the next sheet starts in that folder; when the last folder was inside the notes folder, it starts in Documents
- [ ] choosing the notes folder or one of its subfolders is refused in the sheet with "Choose a folder outside the notes folder." and the sheet stays open
- [ ] choosing an existing file outside the notes folder asks to replace it and replaces it with the note's body without the frontmatter
- [ ] a read-only destination shows the alert on the panel and leaves the note unchanged
- [ ] cancelling the sheet does nothing
- [ ] hiding the panel (hotkey, Hide Panel) with an export sheet open cancels the sheet; it does not come back with the panel, and switching apps with the sheet open keeps the panel
- [ ] the panel's opacity stays right after a sheet closes
- [ ] Export ▸ PDF… suggests the note's file name with `.pdf`; the PDF matches Preview in font, size and spacing, including after changing the font settings
- [ ] with the Mac in dark mode and Appearance forced to Dark the PDF is dark text on white
- [ ] a code block, a quote and a rule across page breaks: no line is cut, backgrounds and rules are drawn, a code block taller than a page continues on the next page
- [ ] a table taller than a page continues on the next page between rows, and everything after it is present; no document icon is drawn over a table
- [ ] a note with images and tasks: task boxes and the image placeholder are dark like the text, not solid squares
- [ ] page margins equal the system's print margins; also with another default paper size
- [ ] Preview keeps updating and scrolling while and after exporting, and the editor's text is unchanged
- [ ] a read-only destination for the PDF shows the alert on the panel

## Notes folder

- [ ] first launch with the config file removed (scratch home): the folder picker opens in front, preselected on the suggestion; after choosing, the panel shows an empty note
- [ ] cancelling the first-launch picker leaves the panel with the "Choose Notes Folder…" button
- [ ] an invalid `config.json` shows the warning in the menu and no picker or button
- [ ] choosing an unreadable folder in the picker keeps the previous folder open and does not change `config.json`
- [ ] a configured notes folder renamed while the app is closed shows the message with the "Choose Notes Folder…" button; choosing a folder opens it
- [ ] the note that was open when the app quit reopens at launch

## Live reload

- [ ] `eminor config set fontSize 20`, `appearance dark`, `editorFont proportional`, `editorFont "<family>"`, `hideOnDeactivate true` and `hotkey ctrl+opt+m` each apply without a restart
- [ ] editing `config.json` in an editor that writes in place, and saving it from vim, applies once and does not close the notes folder
- [ ] with `~/.config/eminor/config.json` a symbolic link (dotfiles), changes to the target apply
- [ ] breaking the JSON shows the warning in the menu and keeps the current settings; fixing it applies the changes
- [ ] launching with broken JSON shows defaults and the "Choose Notes Folder…" placeholder area
- [ ] changing `notesDir` to another folder switches to it
- [ ] changing `notesDir` while the folder is read-only and the open note is unsaved shows the notice under the banner; the folder switches after the note can be saved and `config.json` is never rewritten
- [ ] `eminor config unset notesDir` shows the "Choose Notes Folder…" placeholder
- [ ] deleting `~/.config/eminor` and recreating it with `eminor config set` applies the new values

## Folder watching

- [ ] a note made with `eminor note new` appears in the open switcher without reopening it
- [ ] editing the open note in another editor reloads it in the panel
- [ ] editing the open note in another editor while the panel has unsaved edits keeps the panel text and creates a conflict note on the next save
- [ ] renaming the open note's folder in Finder keeps the note open
- [ ] renaming the open note in Finder makes the panel follow it
- [ ] renaming the notes folder in Finder and back recovers the index without a restart
- [ ] Note Info for the open note updates when another editor changes the file
- [ ] Note Info shows a Pinned row with Yes or No, and it changes after `⇧⌘P` while Note Info is open

## Notes not downloaded (iCloud, "Optimize Mac Storage")

- [ ] opening a cloud-only note (Finder "Remove Download") shows "Downloading…" in the panel and the note opens by itself once it has arrived; VoiceOver reads the placeholder; the title bar shows the filename
- [ ] the switcher lists a cloud-only note by its filename and fills in its title and tags after the download; opening the switcher never waits for the network
- [ ] "Remove Download" on a note while the app runs is not downloaded again by the app, except when that note is opened
- [ ] `Esc` or switching to another note while "Downloading…" is shown leaves the note untouched and cancels the wait; the note does not open later on its own
- [ ] the tag field on a cloud-only note shows "The note is still downloading. Try again once it has arrived." and changes nothing
- [ ] `eminor note open` on a cloud-only note shows the panel with "Downloading…" and the command succeeds at once

## Hotkey

- [ ] the hotkey toggles the panel in three cases: hidden shows it, visible but not key focuses it, key hides it
- [ ] `opt+n` as the hotkey shows the Option-only warning in the menu
- [ ] best effort: a shortcut another app holds exclusively shows the unavailable warning
- [ ] the hotkey still works after switching to another keyboard layout; on a QWERTZ layout `ctrl+opt+z` is the key labelled Z

## Menu

- [ ] the menu lists Show Notes (with the hotkey glyphs when one is set), New Note, up to five recent notes, Open Notes Folder in Finder (disabled without a folder), warnings, Help (About E Minor, Documentation), Quit
- [ ] Help ▸ Documentation opens the repository in the browser
- [ ] choosing a recent note opens it; Quit quits
- [ ] pinned notes are listed in their own section above the recent notes, newest first, at most ten, with a separator between the sections; a pinned note is not repeated among the recent ones; with nothing pinned the menu has no pinned section
- [ ] pinning or unpinning a note moves it between the sections the next time the menu opens
- [ ] while conflict notes exist, the menu shows "Conflict notes to review: N" as a button; it disappears when none remain; choosing it shows the panel and opens the conflicts-only switcher, also with the note info open

## About

- [ ] choosing Help ▸ About E Minor shows only the app icon, "E Minor", "Version 0.2.0" (the release's `MARKETING_VERSION`, no build number) and the footer "© 2026 Alexandr Bakurin · MIT License"; no credits, no license texts, no scrolling
- [ ] choosing About again while it is open brings the same panel forward
- [ ] with `hideOnDeactivate` on and the notes panel visible, opening About leaves the notes panel visible; closing About returns focus to the notes panel, and clicking another app then hides it
- [ ] the panel is readable in light and dark appearance

## Editor

- [ ] frontmatter never appears in the editor and survives an edit
- [ ] a 2 MB note shows the too-large message with a working "Show in Finder" button
- [ ] a note that is not UTF-8 shows the unreadable message
- [ ] each span kind looks as in the `app.md` table, in light and in dark appearance: headings, strong, emphasis, strikethrough, inline and fenced code, quotes, list and task markers, links, thematic breaks, and the code highlight kinds (keyword, string, number, comment)
- [ ] each language in the spec table shows keyword, string, number and comment colours in light and dark appearance
- [ ] a fence with an unknown language and inline code show only the code colour
- [ ] code fences stay dimmed
- [ ] code in a block quote keeps the code colour and its `>` stays dimmed
- [ ] the marker of a list item whose content is code stays secondary
- [ ] a link around inline code (`[`x`](a.md)`) keeps the link colour
- [ ] a highlighted fence inside a list item is coloured and its indentation is not
- [ ] the line after a quoted or listed code block has no code background
- [ ] an unterminated string stops at its line end
- [ ] highlighted code keeps column alignment (no weight change)
- [ ] typing inside a highlighted block restyles without flicker
- [ ] Increase Contrast keeps the highlight colours readable
- [ ] headings scale down by level and are bold; markers (`#`, `**`, `>`, backticks, link brackets) stay dimmed inside headings and links
- [ ] with the proportional font, code stays monospaced
- [ ] `eminor config set editorFont "<family>"` with an installed monospaced family draws prose and code in it
- [ ] in a family with all four faces, bold, italic and bold italic (`***text***`) use those faces
- [ ] in a family with a bold face but no bold italic, `***text***` shows bold
- [ ] in a family without an italic face, `*text*` shows the regular face
- [ ] a family that is not installed draws in the system monospaced font, shows no warning and leaves `config.json` unchanged
- [ ] `eminor config set editorFont menlo` draws the system monospaced font (family names match exactly)
- [ ] after installing a previously missing family, the next launch draws it
- [ ] after installing a previously missing family, changing the Font setting (even to the same family) draws it without a restart
- [ ] headings, bold and italic still render with both system fonts
- [ ] typing fast keeps the cursor and the undo history; switching notes clears the undo history
- [ ] undo after typing restores the text and its styling; deleting a heading's `#` and typing gives plain text; pressing Return at the end of a heading and typing gives plain text
- [ ] every line of an indented or list-nested quote is indented alike
- [ ] Japanese or Chinese input (marked text) composes normally in a styled note
- [ ] a 1 MiB note opens styled and types without visible lag (a debug build can lag on pathologically dense inline markup; judge in a release build)
- [ ] switching notes never flashes unstyled text; text is readable in dark appearance
- [ ] in a debug build, opening, typing, clicking checkboxes and `⌘`-clicking never trigger the TextKit 1 assertion
- [ ] clicking `[ ]` checks it and the change is autosaved; clicking the right half of `]` toggles; clicking just left of `[` or past the line end does not
- [ ] the pointer is a hand over `[ ]` / `[x]` and the I-beam over the rest of the line, and again after leaving the checkbox; over a link the I-beam turns into a hand while `⌘` is held and back on release, without moving the mouse; hovering right after typing never stalls
- [ ] while composing marked text (Japanese or Chinese input) over a link or checkbox the pointer stays the I-beam
- [ ] after clicking a banner button, a checkbox click or a `⌘`-click on a link returns keyboard focus to the editor
- [ ] with Caps Lock on, a click on a checkbox still toggles
- [ ] typing then toggling, `⌘Z` undoes only the toggle; toggling then typing, `⌘Z` undoes only the typing
- [ ] drag-selecting from a checkbox selects text; a tiny pointer jitter while clicking still toggles
- [ ] double-clicking a checkbox toggles it once and selects the word
- [ ] clicking a checkbox while composing Japanese text commits or cancels the composition and does not toggle
- [ ] a plain click on a link moves the caret
- [ ] a plain click in a 1 MiB note right after typing places the caret without a pause
- [ ] `⌘`-click opens an https link and a `mailto:` link in their default apps
- [ ] a bare `https://` URL, a `www.` link and an email address are link-coloured; `⌘`-click opens them in the browser or the mail app; the period in `see https://example.com.` is not part of the link; a URL in inline code is not a link
- [ ] `⌘`-click on a relative note link opens that note after saving the current edits; on a missing note it beeps
- [ ] `⌘`-click does nothing on a `file:` or `smb:` link, an `#anchor` link or an image
- [ ] pasting a note with a thousand nested `>` or `- ` levels does not crash the app and is styled like any other note
- [ ] pasting a note with 300,000 `> ` in a row does not crash the app; the note stays unstyled
- [ ] a note with a fenced code block of `int *p;` lines, or a list of `~/path` lines, keeps its styling

## Switcher

- [ ] the panel opens at its remembered size with the switcher closed, never collapsed to its title bar
- [ ] `⌘P` opens the switcher over the editor, the toolbar's magnifier expanding into the search field, focused, while another app stays frontmost; a second `⌘P` closes it
- [ ] rows show title, folder (not for the root), tags, relative update time and a "Conflict" badge for a conflict note
- [ ] a note made with `eminor note new` appears once the switcher opens, also while the switcher is already open and in a watched folder
- [ ] `↑`, `↓` and `↵` open notes; a click on a row opens it; a row whose file was deleted beeps and the switcher stays open
- [ ] typing then `↵` at once opens the top result of the typed query
- [ ] `Esc` closes the switcher; a second `Esc` hides the panel
- [ ] the magnifier in the toolbar opens the switcher with a click, also as the first click with the panel not key and the app inactive; its tooltip reads "Search Notes ⌘P", also while the app is inactive; VoiceOver reads "Search notes"
- [ ] the magnifier and the expanded search field show at the toolbar's height, neither clipped nor collapsed, and the bar keeps one height when the field expands and collapses
- [ ] the magnifier is disabled while no notes folder is chosen
- [ ] the search field expands with AppKit's animation, and without one with Reduce Motion; it collapses back to the magnifier when the switcher closes
- [ ] at 320 and 480 pt with a long note title and the switcher open, the search field narrows and the "…" button stays visible; resizing the panel with the switcher open keeps the layout
- [ ] `⌘T` from an empty query focuses the tag field; if the field folds back to the magnifier, closing the tag field (`↵` or `Esc`) expands it again with the keyboard in it; a click on the magnifier while the switcher is open also expands it
- [ ] "…" clicked while the search field is focused opens the menu below the button and returns the keyboard to the field when the menu is dismissed
- [ ] the clear button in the search field clears the list's query and keeps the switcher open
- [ ] with the tag field open, a click into the search field changes nothing; `Esc` closing the tag field returns the keyboard to the search field
- [ ] `⌘I` with the tag field open closes the switcher, collapses the field and opens Note Info, with the keyboard not in the editor
- [ ] typing quickly and pressing `↵` opens the note that matches the full query; `⌘↵` creates from the full query
- [ ] `Esc` while an input method composes in the search field belongs to the input method
- [ ] the conflicts-only switcher opened from the menu warning writes the empty query into an already open search field
- [ ] the hotkey and `eminor panel show` with the switcher open and the panel not key focus the search field, not the editor
- [ ] `⌘Z` in the search field never changes the note; `⌘Z` in the editor still undoes typing
- [ ] with the search field or the tag field focused, `↑`/`↓` move the selection (ignored while the tag field is open), `↵` opens, `Esc` closes the tag field, then the switcher, and only a third `Esc` hides the panel; `↑`/`↓` in the editor with the switcher closed still move the cursor; `Esc` while an input method is composing cancels the composition only
- [ ] the switcher is readable in dark appearance and shows no animation with Reduce Motion
- [ ] the toolbar's search field shows its own magnifying-glass icon before the placeholder, in light and dark appearance, vertically centred with the placeholder and typed text
- [ ] a click on the search icon changes nothing (also with the tag field open)
- [ ] VoiceOver reads each row (title, folder, tags, time) and the conflict badge, and skips the leading document icon
- [ ] the selected row is an inset rounded rectangle in the system selection colour with light text, in light and dark appearance; with the panel not key it turns grey with normal text colours
- [ ] the "Conflict" badge on a selected row stays readable, key and not key
- [ ] VoiceOver skips the search icon and reads the field as "Search notes"
- [ ] a 5,000-note folder (generated with the CLI) filters without visible lag, and typing in the editor there shows no hitch at autosave
- [ ] on that folder, `⌘P`, typing and `↵` at once opens the note without a visible wait for the rescan (if it fails, record it here with ⚠️ and plan the changed-files-only rescan named in D44)
- [ ] `⌘↵` with a query creates a note `# query` with its `#tags` in the root and puts the cursor below the heading; with only tags it beeps and creates nothing
- [ ] `⌃X` in the switcher moves the selected note to `.trash/`, keeps the switcher open and selects the next row (the row above for the last row); repeated `⌃X` trashes notes one after another
- [ ] `⌃X` on the row of the note in the editor saves its unsaved text into the trashed file, shows a new empty note behind the switcher and keeps the switcher open
- [ ] `⌃X` with no results beeps; with the tag field open it does nothing; on a row whose file was deleted in Finder it beeps and the row disappears
- [ ] `⇧⌘P` in the switcher pins the selected row and unpins it again, and keeps the switcher open; with no results, on a row that is not downloaded or has invalid frontmatter it beeps; with the tag field open it does nothing and does not beep
- [ ] `⇧⌘P` in the editor on a new note without a file beeps; after autosave created the file it pins the note
- [ ] `⌘T` turns the selected row's tags into a field; `↵` saves them, invalid words are named under the field and nothing is saved; `Esc` cancels the field, a second `Esc` closes the switcher, a third hides the panel
- [ ] `⌘N` (also with an already empty new note) and `eminor note open` close the switcher; hiding the panel closes it
- [ ] `⌘C`, `⌘V`, `⌘A` and `⌘Z` work in the search field and in the tag field; `⌘⌫` in a field deletes to the field's line start and trashes nothing
- [ ] while the tag field is open, a click on the field or on another row changes nothing and does not beep
- [ ] the keypad `Enter` with `⌘` creates the note like `⌘↵`
- [ ] a failed create shows its message at the top of the list, under the toolbar, even with results listed
- [ ] the hint bar is shown below the list (and below the empty state) whenever the switcher is open
- [ ] hint bar with results and no text words: `Open ↵`, `Tags ⌘T`, `Pin ⇧⌘P`, `Trash ⌃X`, `Close esc`
- [ ] the pin hint reads `Unpin` while the selected row is pinned and `Pin` otherwise, and shows on a row that cannot be pinned too
- [ ] hint bar with results and text words: the same plus `Create “query” ⌘↵` last
- [ ] hint bar without results: `Close esc`, plus the create hint when the query has text words
- [ ] hint bar while the tag field is open: `Save ↵`, `Cancel esc` only
- [ ] every key in the hint bar is a separate rounded key cap after its label (`⌘` and `T` are two caps), readable in light and dark appearance
- [ ] with a long query in a narrow panel the create title is truncated and its `⌘ ↵` caps stay visible
- [ ] at the 320 pt minimum width a long create title is cut with an ellipsis and the fixed keys stay readable
- [ ] VoiceOver reads the hint bar as one element with spelled-out keys ("Open, Return", "Move to Trash, Control X", "Create ..., Command Return")
- [ ] a pinned row shows a filled pin icon instead of the document icon, in the list and in query results
- [ ] VoiceOver reads a pinned row with "Pinned" in its label
- [ ] the hint bar with the pin hint at narrow width keeps the fixed keys readable and cuts the tail first
- [ ] a row pinned or unpinned from far down the list stays visible after it moves
- [ ] pinning a note with the CLI shows it pinned in an open switcher
- [ ] an empty folder or empty query without results shows "No notes"; a query without matches shows "No matching notes"
- [ ] the empty tag field shows the placeholder "Tags, separated by spaces"; VoiceOver still reads it as "Tags"
- [ ] switching the notes folder in the menu while the switcher is open closes it
- [ ] the conflicts-only switcher (menu warning) lists only conflict notes with the "Conflict" badge; typing filters within them; with none it shows "No conflict notes" (or "No matching notes" with a query)
- [ ] in the conflicts-only switcher `⌘↵` does nothing and the hint bar has no Create hint; choosing the menu warning while the full switcher is open switches it with an empty query
- [ ] `⌘P` closes the conflicts-only switcher; `Esc`, hiding the panel and switching the folder close it, and the next `⌘P` shows the full list

Note info:

- [ ] `⌘I` and the action menu's Note Info open the overlay over the editor; `⌘I` again closes it; the menu item is checked while it is open and disabled without a note
- [ ] the overlay shows the title, then Folder ("Notes folder" for the root), File with "Show in Finder", Created, Updated with the relative time, Tags with a leading `#` or "None", and ID or "None"; values are selectable
- [ ] `Esc` closes the overlay without hiding the panel; the next `Esc` hides it
- [ ] `⌘P` from the overlay opens the switcher and closes the overlay; `⌘I` from the switcher closes it and opens the overlay; with the tag field open, the uncommitted tags are discarded
- [ ] typing, `⌘T` and `⌘↵` change nothing while the overlay is open; the editor never takes the keyboard
- [ ] `⌘Z` and `⇧⌘Z` change nothing while the overlay is open; after closing it they undo the editor as before
- [ ] `⌃X` and Move to Trash from the menu close the overlay; `⌘N` and `eminor note open` close it
- [ ] after an edit and before autosave, the overlay shows "Unsaved changes"; once saved the status goes away and Updated shows the new time
- [ ] `eminor note tag` on the open note updates the Tags row while the overlay is open
- [ ] a conflict note shows "Conflict note"; a conflict save shows "Conflict saved as <file>"; invalid frontmatter shows "Invalid frontmatter"
- [ ] with two Macs editing one note offline and then syncing, the conflict note appears once and iCloud stops reporting the conflict (the note is not copied again on later batches or panel shows)
- [ ] with a note open and a conflict version of it arriving from iCloud (another device edits it), the editor shows the "Conflict saved as <file>" banner and a conflict note appears beside it; with unsaved edits in the note, no text is lost
- [ ] a new note without a file shows only "Not saved yet"; a note deleted elsewhere shows only "Deleted elsewhere; the text is kept in the editor"
- [ ] "Show in Finder" selects the file in Finder
- [ ] hiding and showing the panel with the hotkey while the overlay is open leaves no overlay open
- [ ] VoiceOver reads the heading, the status lines and each row; the overlay is readable in dark appearance

## Saving

- [ ] autosave happens after a pause in typing
- [ ] `eminor note append` to the open note, then showing the panel, reloads it; the same with the panel left visible, then clicking into it
- [ ] the same with unsaved text gives the conflict banner and both files; "Open Conflict Note" opens the conflict note
- [ ] `eminor note mv` of the open note: the editor follows it without a banner
- [ ] deleting the open note's file in Finder after typing, then showing the panel, gives the deleted banner; switching notes saves the text as a new note; "Save as New Note" does the same at once
- [ ] `eminor note rm` of a clean open note, then quitting: no note comes back
- [ ] hiding the panel saves unsaved text, including a new note whose first line is not finished
- [ ] the title bar's close button saves unsaved text like `Esc` does
- [ ] `⌃X` on a new note with unfinished text puts it in the trash folder instead of dropping it
- [ ] showing a different note puts the cursor at the start; reloading the same note after an external change keeps it
- [ ] choosing a notes folder while the open note cannot be saved keeps the old folder in the menu and the editor, and the config unchanged
- [ ] two quit requests in a row (`⌘Q` twice) show one alert

## Control
- [ ] `nc -U` ping of the socket answers, also while a large folder is still scanning
- [ ] `eminor panel toggle` with the app not running launches it and shows the panel within 3 s; run again, it hides the panel
- [ ] `eminor note new --title x --open` shows the note in Edit
- [ ] `eminor note open <ref> --preview` and `--edit` show the note in that mode, also for the note already shown; without a flag the note opens per `openNotesIn` and a shown note keeps its mode
- [ ] a second copy of the app quits without a menu-bar item, hotkey warning or picker
- [ ] quitting with unsaved text saves it; quitting with the folder read-only shows the alert with "Cancel" and "Quit without saving", and Cancel keeps the app running

## Settings window

- [ ] `⌘,` from the panel and "Settings…" in the menu open the window in front of the panel, with toolbar tabs (General, Appearance, Panel) and no Dock icon
- [ ] with `hideOnDeactivate` on, the panel stays visible while Settings is open and after it closes
- [ ] closing the window returns to the previous app, and the panel is key again if it was visible
- [ ] closing the window with its close button while another app is active leaves that app's focus alone
- [ ] each control writes `config.json` at once and applies
- [ ] the font size field accepts typing "20" and saves on Return; an out-of-range value reverts
- [ ] `eminor config set` while the window is open updates it
- [ ] General has an "Open notes in" pop-up (Visual, Markdown) that writes `openNotesIn`; VoiceOver reads its label
- [ ] invalid JSON shows the banner with "Open config file" and disables the controls
- [ ] a newer `version` shows the read-only banner and "Choose…" is disabled
- [ ] "Open config file" with no file creates `{"version": 1}` and opens it
- [ ] "Open config file" on every tab shows a red message when the file cannot be created or opened (a directory at the config path, a read-only config folder)
- [ ] choosing an unreadable folder keeps the previous one and shows a message
- [ ] "Choose…" opens the folder picker as a sheet on the window; "Show in Finder" reveals the folder
- [ ] the pending and unusable folder notices show in General
- [ ] `Esc` and `⌘W` close the window
- [ ] `⌘C`, `⌘V`, `⌘A`, `⌘Z` work in the font size field
- [ ] VoiceOver reads every control
- [ ] the Font pop-up shows "System Monospaced" and "System Proportional", then only fixed-pitch families, sorted ignoring case
- [ ] a font installed while the window is closed appears in the Font pop-up after reopening the window
- [ ] a configured family that is not installed shows as "<family> (not installed)" and stays selected
- [ ] `eminor config set editorFont menlo` shows "menlo (not installed)" in the Font pop-up
- [ ] an installed family never shows "(not installed)", not even right after launch
- [ ] a proportional family set through the CLI (`Helvetica`) shows under its name and is selected
- [ ] picking a Font entry applies to the panel immediately
- [ ] VoiceOver reads the Font pop-up label

## Command-line tool

Back up the real `~/.local/bin/eminor` first and restore it afterwards; the app ignores `$HOME`.

- [ ] "Tools ▸ Install Command-Line Tool…" creates `~/.local/bin/eminor` pointing into the running app, and `eminor --version` works in a new terminal
- [ ] installing again says the tool is already installed
- [ ] the copied release binary from the README asks before replacing, and Cancel leaves it untouched
- [ ] a link from a moved or older build is replaced without asking
- [ ] a directory at `~/.local/bin/eminor` shows an error and is left alone
- [ ] the success message shows the `PATH` lines for zsh and fish
- [ ] with a Debug build in `build/` and another copy in `/Applications`, `eminor panel show` through the link starts the build the link points into

## Agent skill

Back up any real `~/.claude/skills/eminor` and `~/.agents/skills/eminor` first and restore them afterwards; the app ignores `$HOME`.

- [ ] with only `~/.claude` present, "Tools ▸ Install Agent Skill…" installs into `~/.claude/skills/eminor` and the alert lists only Claude Code
- [ ] with only `~/.codex` (or an absolute `CODEX_HOME`) present, it installs into `~/.agents/skills/eminor` and the alert lists only Codex
- [ ] with both present, both are installed and listed
- [ ] with neither present, Claude Code is installed
- [ ] installing again replaces the copy and `SKILL.md` ends with the `<!-- eminor-skill <version> -->` marker
- [ ] a foreign `eminor` skill folder (no marker) is left untouched, shown as skipped in a warning alert
- [ ] the alert always says to restart agent sessions, to reinstall after updating E Minor and that the skill needs the command-line tool
- [ ] the built app contains `Contents/Resources/Skills/eminor/SKILL.md` and `reference.md`

## Shortcut recorder and launch at login

- [ ] recording `⌃⌥M` writes `ctrl+opt+m` and the hotkey works at once
- [ ] pressing the current hotkey while recording records it instead of toggling the panel
- [ ] `⌘W` and `⌘Q` while recording are recorded (`⌘W` as a shortcut, the window stays open)
- [ ] switching to another app while recording restores the global hotkey
- [ ] `opt+n` shows the Option-only error and keeps the previous shortcut
- [ ] a shortcut held by another app (best effort) shows the error and keeps the previous shortcut
- [ ] `Esc` cancels recording and keeps the previous shortcut
- [ ] "Clear" disables the hotkey and the menu shows "Show Notes" without glyphs
- [ ] on a QWERTZ layout the key labelled Z records `z`; on French AZERTY the key labelled M records `m`
- [ ] launch at login toggles the item in System Settings → Login Items, and the app starts at login
- [ ] when approval is needed the caption's button opens Login Items, and approving there while the window stays open updates the checkbox when the window is focused again
- [ ] the recorder is reachable and activated with the keyboard (Space or Return) and VoiceOver reads its label and value

## Preview

- [ ] headings, bold, italic, strikethrough, inline code and links show in the editor's font and colours with no markdown markers; light and dark follow the system
- [ ] bulleted and numbered lists keep their bullets and numbers; wrapped lines hang under the item text, also in nested lists
- [ ] paragraphs, headings and other blocks are as far apart as a blank line in Edit, at every font size
- [ ] lines, wrapped lines included, are spaced the same in Edit and Preview, so switching with `⌘E` moves no line; the cursor in Edit is no taller than the text
- [ ] the items of a list typed without blank lines sit on consecutive lines as in Edit; a list with a blank line between items has the block gap between them; the gap stays before and after either list
- [ ] block quotes show a bar per level and indent; a code block's tinted background spans the full width, also inside a quote; a thematic break draws a thin rule
- [ ] a code block's background has the same padding above and below the code, and a quote's bars end at its last line; both keep the usual gap to the blocks around them, also a quote right after a code block. A quote's bars run unbroken across its paragraphs
- [ ] a table shows a bold header, a rule under each row and the column alignments; cells wrap when the panel is narrowed and the table follows a resize
- [ ] task checkboxes and images show as symbols; VoiceOver reads "Checked task", "Unchecked task" and "Image"
- [ ] VoiceOver announces a table with rows and cells
- [ ] a link shows the hand cursor with no modifier and with `⌘` held, and keeps it after the mouse moves within the link
- [ ] checkboxes show the hand cursor; with the preview focused, `⌘` over a checkbox shows the I-beam; a link with `⌥` held does not flicker between hand and I-beam
- [ ] no hand cursor over the switcher or note info when a link or checkbox lies underneath; with the panel key and another app frontmost, the hand appears and `⌘` switches it in Edit
- [ ] links show the hand cursor and the destination as a tooltip, in text and in table cells; a click goes to the link opener, not straight to the browser
- [ ] a bare URL, a `www.` link and an email address in text and in a table cell are link-coloured with the hand cursor and open on click; a URL in inline code is plain text
- [ ] `⌘C` on a selection copies plain text (checkboxes as ☐ and ☑, tables as tab-separated rows); dragging a selection out of the view drops the same text; `⌘X` and `⌘V` change nothing and leave the pasteboard alone
- [ ] typing changes nothing
- [ ] `↑`, `↓`, `Space`, `⇧Space`, `Page Up`, `Page Down`, `Home` and `End` scroll the view while another app stays frontmost
- [ ] `Esc` hides the panel
- [ ] `⌘E` and the action menu's Preview switch between Edit and Preview; the source never flashes; the block at the top of the view stays at the top in both directions
- [ ] a note with text opens in the `openNotesIn` mode; a new note, an empty note and `eminor note new --open` open in Edit; hiding and showing the panel, the switcher and an external reload keep the mode
- [ ] keyboard focus follows the mode: `⌘N` from Preview lets you type at once; following a link from Preview into an empty note, `⌘`-clicking a link to a note with text from Edit, and `eminor note open` while the panel is key leave Space, arrow keys, `Esc` and typing working without a click
- [ ] `⇧⌘P` pins and unpins the open note from Edit and from Preview, also after clicking in a table cell, and typing keeps working without a click
- [ ] after clicking in a table cell (text selection or a link), `⌘E` to Edit, `⌘N` and Move to Trash leave typing working without a click, and `Esc`, `Space` and the arrow keys still hide the panel and scroll the preview
- [ ] switching back to Edit restores the cursor and selection; for a note that opened in Preview, the cursor lands at the start of the top block
- [ ] a plain click on a link opens it on mouse-up; a drag from a link selects text; a double click on a link does not open it; `⌘`-click opens at once
- [ ] a single click on a checkbox toggles it as its own undo step and autosave saves it; a drag from it selects; a double click toggles at most once
- [ ] `⌘Z` and `⇧⌘Z` undo and redo a toggle in Preview and the preview redraws at the same position; undo across `⌘E` follows the note's history
- [ ] a click on a checkbox of a preview that is older than the text beeps and changes nothing
- [ ] banners and the folder notice show above the preview as above the editor; focus returns to the preview after the switcher or note info closes
- [ ] changing font, size or theme in Settings redraws the preview in place; hiding scroll bars applies to the preview
- [ ] Settings → General "Open notes in" pop-up shows Visual and Markdown, writes `openNotesIn` and follows `eminor config set openNotesIn`; VoiceOver reads its label

## Note history

- [ ] follow a link from the middle of a long note, then Back: the note returns in the mode it was left in with the same top line and cursor, in Edit and in Preview; Forward returns to the linked note
- [ ] Back from an unreadable or downloading placeholder to a long note that was scrolled far down opens it in Edit at the same position
- [ ] Back over a note that was moved to the Trash skips it and opens the note before it; with nothing left the panel beeps
- [ ] the history is empty after relaunch and after choosing another notes folder

## Scroll bars

- [ ] on (default), with "Show scroll bars: Always" in System Settings and a mouse attached, no scroll bar appears in the editor or the switcher
- [ ] off, with "Show scroll bars: Always": scroll bars appear in both on content that overflows, and no empty track on a short note
- [ ] off, with "Show scroll bars: When scrolling": scroll bars appear only while scrolling
- [ ] wheel, trackpad, arrow keys and the switcher's ↑/↓ selection scroll in both states
- [ ] toggling while the switcher is open with a query keeps the query, the selection and the search field focus
- [ ] the same holds in Preview, including a table wider than the view
- [ ] `eminor config set hideScrollBars false` applies live, and the Settings toggle follows

## Always on top

- [ ] on: the panel stays above other apps' windows
- [ ] off: clicking another app's window covers the panel, and the hotkey brings it back to the front
- [ ] Settings opens above the panel in both modes, including the first time it is opened after launch with the option off
- [ ] with the option off, opening Settings from the panel and closing it leaves the panel visible in front and taking typing
- [ ] About opens above the panel in both modes, and toggling the setting while About is open keeps it above
- [ ] toggling the option or changing opacity does not restyle the editor (no flicker or delay on a large note)
- [ ] `eminor config set alwaysOnTop false` applies live
- [ ] with the option off, the panel still appears over another app's full-screen space, and a window of that app can cover it

## Inactive opacity

- [ ] at 50%, clicking another app dims the panel, and showing or clicking it makes it opaque
- [ ] with `hideOnDeactivate` on, showing the panel again does not fade in
- [ ] dragging the slider while Settings is key dims the panel live, and the slider never jumps back mid-drag
- [ ] after a drag, `config.json` holds the final value
- [ ] the arrow keys and VoiceOver increment/decrement on the slider change the setting
- [ ] `eminor config set inactiveOpacity 40` while Settings is open moves the slider and applies live
- [ ] with Reduce transparency on, the panel stays opaque and the caption shows; turning it off while the app runs restores dimming
- [ ] with Reduce motion on, the change is instant
