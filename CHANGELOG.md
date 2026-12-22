# Changelog

What changed in each release of E Minor. Releases are published on [GitHub](https://github.com/bakurin/eminor/releases).

## 0.3.0

### Added

- Visual mode replaces the read-only Preview: you edit the note with the markdown markers hidden, and a marker shows while the cursor is next to it. Tables are drawn as grids, task checkboxes can be clicked
- Formatting shortcuts (`⌘B`, `⌘I`, `⌘E` for inline code, headings, lists, quote, code block, `⌘↵` for tasks) and list keys: `Return` continues a list, quote or table, `Tab` and `⇧Tab` change the level, and numbered lists are renumbered. The Format submenu in the action menu (`⌘K`) lists them
- Typing `/` at the start of a line or after a space opens the slash menu, which inserts headings, lists, a quote, a link, a code block, a table or a horizontal rule
- A format bar below the text, off by default: Show Format Bar in the Format submenu or Settings ▸ Panel, `formatBar` in the config
- Pinned notes: `⇧⌘P`, the action menu and Note Info pin or unpin a note. Pinned notes show a pin in the switcher and come first when no text is searched, and the menu bar lists up to 10 of them. The CLI gains `eminor note pin`, `eminor note unpin`, `note list --pinned` and `"pinned"` in the note JSON
- Back and Forward (`⌘[` and `⌘]`, and the action menu) move through the notes shown in the panel, each in the mode and at the position it was left
- Copy as Markdown (`⇧⌘C` and the action menu) copies the selection's markdown, or the whole note without frontmatter
- Show in Finder in the action menu
- Separate Text font and Code font pop-ups in Settings ▸ Appearance (`textFont` and `codeFont`). The text font lists every installed family

### Changed

- The two modes are named Visual and Markdown. `openNotesIn` takes `"visual"` (the default) or `"markdown"`, and `eminor note open` takes `--visual` or `--markdown`. The old names `preview` and `edit` are still accepted; `eminor config get` and `config list` print the new names
- The mode switch moves to `⇧⌘E` and Note Info to `⇧⌘I`, freeing `⌘E` and `⌘I` for inline code and italic
- New and empty notes open in the mode `openNotesIn` names; `eminor note new --open` no longer forces Markdown
- `editorFont` is replaced by `textFont` (default `"proportional"`) and `codeFont` (default `"monospaced"`). `editorFont` is no longer read, so a font chosen with it has to be chosen again in Settings

### Fixed

- The cursor stays visible after `Return` in a scrolled note
- A single `-` typed under a line no longer turns that line into a heading

## 0.2.0

### Added

- A Share button in the panel's toolbar hands the open note's markdown, without frontmatter, to Messages, Mail, AirDrop, Notes and the other share services
- Export ▸ Markdown… and Export ▸ PDF… in the action menu (`⌘K`) save a copy of the open note. The PDF is the note's Preview on the system's default paper, with pages breaking between blocks and between table rows. Exports never go into the notes folder
- The panel's title bar shows the title of the open note
- A compact toolbar holds the actions button and the switcher's search: the magnifier expands into the query field
- Bare `http://`, `https://` and `www.` addresses and email addresses are links in the editor and in Preview, also in Preview table cells
- A hand pointer over clickable task checkboxes and links
- Notes that iCloud keeps online only ("Optimize Mac Storage") are listed by filename without downloading the folder; a note you open shows "Downloading…" and opens by itself when it arrives. The CLI marks such notes as not downloaded, and `eminor doctor` lists them
- Help ▸ About E Minor shows the version and license, and Help ▸ Documentation opens the repository

### Changed

- Wider line spacing in Edit and Preview, and Preview separates blocks by one blank line of the editor
- The switcher uses native row selection and shows icons

### Fixed

- The panel keeps its size across relaunches
- The items of a tight list stay together in Preview
- Code block backgrounds and quote bars in Preview no longer run into the spacing around them
- Fenced code blocks without a language inside lists and quotes are recognised
- The menu bar menu's last item reads Quit

## 0.1.0 (2026-12-03)

First release.
