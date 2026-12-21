# Vision

## Problem

Quick notes need to be one keystroke away, stay visible on top of whatever you are working on, and be written in plain markdown. Raycast Notes does this well, but the notes are locked inside Raycast: no plain files, no access from other apps or devices, no automation from scripts.

## Goals

1. **One keystroke to a note.** A global hotkey shows a floating panel over every app, including full-screen ones, ready for typing
2. **Markdown, styled as you type.** One pane, no preview split: Visual mode hides the markers and draws the elements in the same pane, and Markdown mode shows the source. The file on disk is exactly the markdown you wrote
3. **Plain files you own.** One `.md` file per note in a folder you choose. Any editor, sync service or script can work with them
4. **Available on iPhone/iPad** through iCloud Drive and any markdown app (Files, Obsidian, iA Writer), without a companion iOS app
5. **Automatable.** The `eminor` CLI creates, reads, edits, searches and organises notes, and drives the app's UI
6. **Reusable core.** Note management lives in a Swift package (`EMinorCore`) that other frontends can use; the file format and control protocol are documented so frontends in other languages are possible too

## Non-goals (for now)

- Rich text that hides the markdown source completely
- Our own sync service or real-time collaboration
- Apple Notes as a storage backend (see [decisions.md](decisions.md))
- An iOS companion app
- Attachments and images
- Encryption
- Mac App Store distribution, sandboxing, notarization

## MVP scope

- Menu-bar app without a Dock icon
- Floating, non-activating panel toggled by a global hotkey
- Multiple notes with a quick switcher (fuzzy search, tag filter)
- Live markdown styling in a native editor, autosave
- Notes folder chosen by the user, iCloud Drive suggested
- Frontmatter metadata: `id` (UUIDv7), `created`, `updated`, `tags`, `pinned`
- Nested folders for grouping
- Safe behaviour with iCloud: atomic writes, external change detection, never lose text
- `eminor` CLI: data commands work without the app, UI commands talk to the running app over a Unix socket
- Settings in one config file shared by the app and the CLI, edited through a standard Settings window or `eminor config`
- Specs for the file format and the control protocol

## Later (not committed)

- Git-backed folder: auto-commit and push
- Obsidian conveniences: `[[wiki links]]`, aliases
- Event feed in the control protocol (`eminor events`)
- Linux build of the CLI
- iOS app reusing `EMinorCore`
- Other storage backends behind a store protocol, introduced together with the second backend
- Moving existing notes to the new folder when `notesDir` changes
- Automatic 3-way merge of non-overlapping edits against the last loaded version (v1 keeps both versions as a conflict note)
- Panel transparency setting (done: `inactiveOpacity`, D50)
