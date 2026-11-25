# CLI — v1

Status: **Draft**. The `eminor` command-line tool.

## Principles

- **Data commands** use `EMinorCore` directly on the notes folder and work whether or not the app is running
- **UI commands** talk to the running app over the [control protocol](control-protocol.md) and launch the app when needed
- Every command supports `--json` for machine-readable output
- stdout carries results; stderr carries errors and warnings

## Global options

| Option | Meaning |
|---|---|
| `--dir PATH` | Notes root, overrides config and `EMINOR_DIR` |
| `--socket PATH` | Control socket, overrides `EMINOR_SOCKET` |
| `--json` | JSON output |
| `--version` | Print version and exit |

## Configuration

Settings are defined in [settings.md](settings.md), including the `eminor config` commands.

Notes root resolution order: `--dir`, then `EMINOR_DIR`, then `notesDir` from the config. If none is set, commands fail with exit code 1 and a hint to set one. `~` is expanded.

Socket resolution order: `--socket`, then `EMINOR_SOCKET`, then `~/Library/Application Support/EMinor/eminor.sock`.

Flags and environment variables affect only the current CLI invocation, never the app.

## Note refs

Wherever a command takes `<ref>`, it accepts:

| Form | Example | Matches |
|---|---|---|
| Full UUID | `0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77` | the note with that `id` |
| UUID suffix | `2c1d4a77`, `4a77` | notes whose `id` ends with it (≥4 hex chars, dashes ignored) |
| Path | `work/meeting-notes`, `work/meeting-notes.md` | the file at that path relative to the root (`.md` optional) |

Resolution, in order:

1. A full UUID (canonical 36-character form, either case) that is the `id` of a note: that note
2. A path: `.md` is appended unless the ref already ends in `.md` (any case). A ref that is not a valid path (`../x`, an empty ref, an absolute path) fails with exit 1 `invalid_argument`. When a note file exists at that path, compared case- and normalisation-insensitively like any note name, it wins. A full UUID that is no note's `id` falls back to this step, so a file named `<uuid>.md` is found
3. A UUID suffix (≥4 hex characters, dashes ignored, any case): the notes whose `id` ends with it. Several matches → exit 2 `ambiguous`, candidates sorted by path and printed to stderr
4. No match → exit 2 `not_found`

A note whose `id` is a duplicate of another note's (see [file-format.md](file-format.md#identity)) is reachable only by its path; its `id` and suffixes name the original.

## Data commands

### `eminor note list`

```
eminor note list [--folder F] [--tag T]... [--limit N]
```

- `--folder` includes subfolders; a folder that does not exist lists nothing
- `--tag` also matches nested tags (`--tag work` matches `work/clients`); repeated, all tags must match. Tags compare as in [file-format.md](file-format.md#tags): case-insensitive, no accent folding
- Sorted by effective `updated`, newest first, then by path
- Text output, one note per line: `<short id>  <updated, local time>  <folder/><title>`

### `eminor note new`

```
eminor note new [--title T] [--folder F] [--tag T]... [--stdin] [--open]
```

- Body from stdin when `--stdin` is given, otherwise empty; `$EDITOR` is never opened. `--title` becomes a `# T` first line when the body does not start with a heading
- The folder is created when missing
- Prints the new note's full `id`
- `--open` also opens it in the app (UI command)

### `eminor note cat`

```
eminor note cat <ref> [--raw]
```

Prints the body. `--raw` prints the whole file including frontmatter. `--json` prints the note object with a `body` field.

### `eminor note append`

```
eminor note append <ref> [TEXT | --stdin]
```

Appends text to the end of the body, inserting a newline first when the body is not empty and does not end with one. Appending to an empty body adds no newline first. The existing text is kept byte for byte; the inserted newline and the appended text take the file's line-ending style. Appending empty text changes nothing, and the note is not written.

### `eminor note write`

```
eminor note write <ref> --stdin
```

Replaces the body. Frontmatter is kept; `updated` is set.

### `eminor note tag`

```
eminor note tag <ref> [--add T]... [--remove T]...
```

With no options, prints the note's tags.

### `eminor note mv`

```
eminor note mv <ref> [--to PATH] [--folder F]
```

- `--to work/new-name` renames and/or moves (`.md` optional)
- `--folder F` moves and keeps the filename
- Fails with `name_taken` when the target exists

### `eminor note rm`

```
eminor note rm <ref>...
```

Moves each note to `.trash/` and prints its trash path. Every ref is resolved first; when one does not resolve, nothing is trashed. Refs naming the same note trash it once.

### `eminor search`

```
eminor search <query> [--folder F] [--tag T]... [--limit N]
```

- The query is split into words on whitespace. A note matches when it contains every word, in any order, each as a substring of the title or of the body (different words may match in different places). Frontmatter is not searched
- A word starting with `#` that is a valid tag filters by tag instead, like `--tag` (nested tags included, no accent folding: `#cafe` does not match the tag `café`). Any other word, including `#` alone or `#a.b`, is searched as text. A query of tags only lists every note with those tags
- Text matching is case- and accent-insensitive: both sides are lowercased and lose the combining accents of their canonical decomposition, so `cafe` matches `Café` in NFC or NFD. There is no compatibility folding: `ﬁ` does not match `fi`, and letters without a decomposition stay distinct (`ø` and `o`, `đ` and `d`, `ß` and `ss`)
- A note whose content cannot be read (an I/O error, invalid UTF-8) is matched by its title only and does not fail the search
- Ranking: title matches (every word in the title) first, then effective `updated`, newest first, then path
- Text output like `note list`, followed by the first matching line indented: the first body line, as written, that contains any of the words

### `eminor folder list`

Prints every folder that contains notes, with note counts.

### `eminor doctor`

```
eminor doctor [--fix]
```

Reports, each note under the first category that applies:

- notes that cannot be read (an I/O error or content that is not valid UTF-8)
- empty notes (zero bytes, left by an interrupted create)
- invalid frontmatter
- conflict notes awaiting review (valid frontmatter with a `conflict-of` key)
- duplicate IDs, with the note that keeps the ID and every duplicate
- notes without an `id`
- leftover temporary files (`.eminor-*.tmp`, outside dot folders), from an interrupted write or a write in progress by another process; one left by an interrupted rename holds a note's text

`--fix` assigns missing and duplicate IDs only. It never touches unreadable or empty notes, invalid frontmatter, conflict notes or temporary files.

## UI commands

| Command | Effect |
|---|---|
| `eminor panel show` | Show the panel and focus it |
| `eminor panel hide` | Hide the panel |
| `eminor panel toggle` | Same behaviour as the global hotkey |
| `eminor note open <ref>` | Show the panel with that note |

When the socket is not reachable, the CLI launches the app (`open -b app.eminor.EMinor`) and retries `ping` for up to 3 seconds before failing with exit code 3.

## Output

- Text output is for humans and may change
- JSON output is stable within this spec version. A note object:

```json
{
  "id": "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77",
  "shortId": "2c1d4a77",
  "path": "work/meeting-notes.md",
  "folder": "work",
  "title": "Meeting notes",
  "tags": ["work", "meeting"],
  "created": "2026-11-22T14:03:11Z",
  "updated": "2026-11-22T14:20:45Z"
}
```

- `id` and `shortId` are `null` for notes without an `id`
- Errors with `--json` print `{"error": {"code": "...", "message": "..."}}` to stdout

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | Error (invalid arguments, I/O failure, invalid frontmatter, name taken, no notes root, invalid config) |
| 2 | Ref not found or ambiguous |
| 3 | App unreachable |

## Error codes

`invalid_argument`, `no_notes_root`, `config_invalid`, `not_found`, `ambiguous`, `name_taken`, `frontmatter_invalid`, `conflict`, `io_error`, `app_unreachable`.

## Installation

The binary ships inside `EMinor.app/Contents/MacOS/eminor`. The app's menu item "Install Command-Line Tool…" creates a symlink at `~/.local/bin/eminor`.

Shell completion scripts are generated with `eminor --generate-completion-script <shell>` (`zsh`, `bash` or `fish`).
