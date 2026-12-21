---
name: eminor
description: Manage the user's markdown notes in E Minor through the eminor command-line tool. Use when the user mentions their notes, E Minor, eminor, an inbox note or a scratch note, or asks to add something to a note, find, read, create, tag, move or delete a note, list note folders, or open a note in the E Minor panel. Notes are plain .md files with frontmatter that must go through the CLI, never be edited directly.
allowed-tools: Bash(eminor note list *) Bash(eminor note cat *) Bash(eminor search *) Bash(eminor folder list *) Bash(eminor doctor --json) Bash(eminor doctor) Bash(jq *)
---

# E Minor notes

E Minor keeps notes as `.md` files in one folder. Every change goes through the `eminor` CLI, which writes atomically, keeps the frontmatter `id` and `updated` correct and handles sync conflicts. The full command list is in [reference.md](reference.md); read it when a command here is not enough.

## Rules

- Always pass `--json` to data commands and parse the output with `jq`. Text output may change
- Never create, edit, move or delete `.md` files in the notes folder directly, with shell commands or file-editing tools. Never touch `.trash/` or `.eminor-*.tmp` files
- Refer to a note by its full `id` taken from earlier output, never by a guessed path. A note whose `id` is `null` is reachable only by its `path`
- A note with `"downloaded": false` is not on this Mac yet: its title is the filename and its `id` is `null` in practice, so address it by `path`. Reading it with `note cat` waits for its download
- On an `ambiguous` error, show the user the candidates and ask which one they mean
- Ask the user before `note rm`, `note write` and `note mv`. Run `doctor --fix` only when the user asks for it
- A note whose frontmatter has a `conflict-of` key is a conflict note (it is listed by `doctor` under `conflictNotes`). Report it to the user. Never merge it or delete it
- Do not copy note content anywhere outside this conversation unless the user asks

## Find notes

```sh
eminor search --json meeting notes
eminor search --json '#work' budget
eminor note list --json --folder work --tag meeting --limit 10
eminor folder list --json
```

- `search` matches every word in the title or body, ignoring case and accents. Quote a `#tag` word, because the shell reads an unquoted `#` as a comment
- `note list` is newest first by `updated`; `--folder` includes subfolders and `--tag` also matches nested tags; `--pinned` keeps only pinned notes
- Each result is a note object with `id`, `path`, `title`, `tags`, `created`, `updated` and `pinned`. A search result also has `line`, the first line containing a word

## Read a note

```sh
eminor note cat --json <id>
```

The `body` field holds the text with LF line breaks. Add `--raw` only when the frontmatter itself matters.

## Create a note

Send the body through stdin with a heredoc, so quoting and line breaks stay intact:

```sh
eminor note new --json --title "Trip plan" --folder travel --tag trip --stdin <<'NOTE'
- book flights
- reserve a hotel
NOTE
```

`--title` adds a `# Trip plan` heading unless the body already starts with one. The folder is created when missing. The output is the new note object.

## Change a note

- Prefer `note append`, which keeps the existing text byte for byte (example below). Short text can be an argument. Text that starts with `-` goes after `--`: `eminor note append --json <id> -- "- buy milk"`
- Use `note write --stdin` only for a full rewrite, after reading the note with `note cat` and getting the user's approval. It replaces the whole body
- Tags: `eminor note tag --json <id> --add work --remove old`
- Pin or unpin, so the switcher lists the note first: `eminor note pin --json <id>`, `eminor note unpin --json <id>`
- Move or rename, after the user agrees: `eminor note mv --json <id> --folder archive` or `--to archive/new-name`
- Delete, after the user agrees: `eminor note rm --json <id>`. The note goes to `.trash/` and can be restored by moving the file back by hand, which only the user should do

```sh
eminor note append --json <id> --stdin <<'NOTE'
- buy milk
NOTE
```

## Show a note to the user

```sh
eminor note open <id> --visual
```

This shows the note in the E Minor panel and starts the app when it is not running. Use `--markdown` to show the raw markdown instead; without a flag the app opens the note in the mode the user chose in its settings.

## Problems

- `eminor` not found: try `~/.local/bin/eminor`. If that is missing too, ask the user to choose "Tools > Install Command-Line Tool..." in the E Minor menu bar menu. That fallback path needs the user's approval to run
- Error `no_notes_root`: ask the user to choose a notes folder in E Minor's Settings
- Exit code 3: the app could not be reached. It affects `note open` and `panel` commands only; data commands work without the app
- Permission denied or a sandbox refusal (some agents block writes outside the workspace and access to the control socket): ask the user to approve running the command outside the sandbox. Never fall back to writing note files directly
- Notes look wrong or duplicated: run `eminor doctor --json` and report the result. Do not run `--fix` unless asked
