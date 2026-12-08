# Changelog

What changed in each release of E Minor. Releases are published on [GitHub](https://github.com/bakurin/eminor/releases).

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
