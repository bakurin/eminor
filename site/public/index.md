# E Minor

> Free, open-source menu-bar app for macOS for quick markdown notes in a floating panel. Notes are plain `.md` files in a folder you choose, and the `eminor` command-line tool creates, searches, edits and opens them from a terminal or a coding agent. The app ships with an agent skill for Claude Code and Codex.

- Website: https://eminor.app/
- Source code: https://github.com/bakurin/eminor
- Download: https://github.com/bakurin/eminor/releases/latest
- License: MIT
- Requirements: macOS 26 or later on Apple silicon

## What it does

E Minor lives in the menu bar. The global hotkey `⌃⌥N` shows a panel over whatever is on screen, full-screen apps included. The note is styled as you type. Every note is one `.md` file with YAML frontmatter, so any editor, sync tool or script can work with it.

## Features

- Floating panel with a global hotkey, optionally always on top and fading when inactive
- Visual mode hides the markdown markers and draws headings, tables and task checkboxes in place; Markdown mode shows the source with markers dimmed. `⇧⌘E` switches
- Formatting shortcuts (`⌘B`, `⌘I`, `⌘E`, headings, lists, quote, code block), lists that continue on `Return`, `Tab` and `⇧Tab` to change the level
- Slash menu: type `/` to insert a heading, list, task, quote, code block, table, rule or link
- Syntax highlighting in fenced code blocks, clickable checkboxes, `⌘`-click links
- Switcher (`⌘P`) with fuzzy search, tag editing and note creation; action menu (`⌘K`)
- Pinned notes (`⇧⌘P`) come first in the switcher and the menu bar menu
- Back and Forward through opened notes (`⌘[` and `⌘]`)
- Share to Messages, Mail or AirDrop; Copy as Markdown (`⇧⌘C`); export as Markdown or PDF
- Autosave; changes made by the CLI, other editors or iCloud appear live
- iCloud conflicts are kept as sibling conflict notes, never lost
- Notes that iCloud keeps online only are listed without downloading the whole folder
- No network requests and no telemetry

## Install

1. Download `EMinor-X.Y.Z.zip` and `EMinor-X.Y.Z.zip.sha256` from https://github.com/bakurin/eminor/releases/latest
2. Unzip and move `EMinor.app` to `/Applications`
3. Releases are signed ad hoc and not notarized. A zip downloaded through a browser is quarantined: run `xattr -dr com.apple.quarantine /Applications/EMinor.app`, or open System Settings ▸ Privacy & Security and choose Open Anyway
4. On first launch E Minor offers to create the notes folder: `~/Library/Mobile Documents/com~apple~CloudDocs/Notes`, or `~/Notes` without iCloud Drive

With the GitHub CLI, replacing `X.Y.Z` with the version:

```sh
tmp=$(mktemp -d)
gh release download vX.Y.Z -R bakurin/eminor -p 'EMinor-*' -D "$tmp"
(cd "$tmp" && shasum -a 256 -c EMinor-X.Y.Z.zip.sha256 && ditto -x -k EMinor-X.Y.Z.zip .)
rsync -a --delete "$tmp/EMinor.app/" /Applications/EMinor.app/
rm -rf "$tmp"
open /Applications/EMinor.app
```

Quit E Minor from its menu before updating, so it saves the open note.

## Command-line tool

Choose "Tools ▸ Install Command-Line Tool…" in the menu bar menu. It links `eminor` at `~/.local/bin/eminor`; add `~/.local/bin` to `PATH`.

The CLI finds the notes folder through `--dir PATH`, the `EMINOR_DIR` environment variable, or the settings file (`eminor config set notesDir ~/Notes`). Options go after the subcommand; text that starts with `-` goes last, after `--`.

```sh
echo "Call the bank" | eminor note new --title "Inbox" --tag todo --stdin
eminor note list --tag todo --json
eminor note append inbox -- "- buy milk"
eminor search meeting notes --limit 5
eminor note cat 3f9a --json
eminor note open inbox
eminor doctor
```

A note is named by its full ID, the last 4 or more characters of its ID, or its path relative to the notes folder (`work/plan`). Data commands work without the app; `eminor panel` and `eminor note open` talk to the running app and launch it when needed.

## For coding agents

- Manage notes only through the `eminor` CLI with `--json` output. Do not edit the `.md` files in the notes folder directly: the CLI writes atomically, keeps the frontmatter `id` and `updated` correct and handles sync conflicts
- E Minor ships with an agent skill for Claude Code and Codex. "Tools ▸ Install Agent Skill…" copies it to `~/.claude/skills/eminor` or `~/.agents/skills/eminor`
- Agent skill: https://raw.githubusercontent.com/bakurin/eminor/main/Skills/eminor/SKILL.md
- Full CLI reference: https://raw.githubusercontent.com/bakurin/eminor/main/Skills/eminor/reference.md

## Note files

Each note is a UTF-8 `.md` file. The frontmatter holds `id` (UUIDv7), `created`, `updated`, `tags` and `pinned`; unknown keys are kept unchanged. Folders group notes. The format is specified at https://github.com/bakurin/eminor/blob/main/docs/spec/file-format.md

## Status

E Minor is in early development. Changes per release: https://github.com/bakurin/eminor/blob/main/CHANGELOG.md. Bug reports are welcome as GitHub issues; pull requests are not accepted.
