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
| Path | `work/meeting-notes`, `work/meeting-notes.md` | the file at that path relative to the root |

Resolution: a full UUID or a path that exists wins. Otherwise suffix matching applies. No match → exit 2 `not_found`. Several matches → exit 2 `ambiguous`, candidates printed to stderr.

## Data commands

### `eminor note list`

```
eminor note list [--folder F] [--tag T]... [--limit N]
```

- `--folder` includes subfolders; `--tag` repeated means all tags must match
- Sorted by effective `updated`, newest first
- Text output, one note per line: `<short id>  <updated, local time>  <folder/><title>`

### `eminor note new`

```
eminor note new [--title T] [--folder F] [--tag T]... [--stdin] [--open]
```

- Body from stdin when `--stdin` is given; `--title` becomes a `# T` first line when the body does not start with a heading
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

Appends text to the end of the body, inserting a newline first when the body does not end with one.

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
eminor note rm <ref>
```

Moves the note to `.trash/`. Prints the trash path.

### `eminor search`

```
eminor search <query> [--folder F] [--tag T]... [--limit N]
```

- Case- and diacritic-insensitive substring match over title and body
- A query word starting with `#` filters by tag instead
- Ranking: title matches first, then effective `updated`, newest first
- Text output like `note list`, followed by the first matching line indented

### `eminor folder list`

Prints every folder that contains notes, with note counts.

### `eminor doctor`

```
eminor doctor [--fix]
```

Reports:

- notes without an `id`
- duplicate IDs
- invalid frontmatter
- conflict notes awaiting review

`--fix` assigns missing and duplicate IDs. It never touches invalid frontmatter or conflict notes.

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

## Open questions

1. Should `note new` without `--stdin` and with a terminal attached open `$EDITOR`?
2. Is shell completion (ArgumentParser can generate it) worth shipping in v1?
3. Should `note rm` accept several refs at once?
