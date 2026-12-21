# eminor CLI reference

Condensed from the E Minor CLI spec. Put options after the subcommand: `eminor note list --json`. Options before the subcommand are a usage error.

## Common options

| Option | Meaning | Accepted by |
|---|---|---|
| `--dir PATH` | Notes root; overrides `EMINOR_DIR` and the configured folder | data commands, `config` commands |
| `--json` | JSON output | every command |
| `--socket PATH` | Control socket; overrides `EMINOR_SOCKET` | `panel` commands, `note open`, `note new` (only with `--open`) |
| `--help` | Print help | every command |

- The notes root comes from `--dir`, then `EMINOR_DIR`, then the configured `notesDir`. With none of them set, commands fail with `no_notes_root`
- A text argument that starts with `-` goes after `--`: `eminor note append <ref> -- "- buy milk"`
- `--stdin` reads all of stdin, which must be valid UTF-8
- `--tag T` must be a valid tag: letters, digits, `_`, `-` and `/` for nesting (a leading `#` is accepted)
- `--limit N` is a whole number of at least 1
- `--folder F` is relative to the notes folder, without `..` or a leading `/`. `--folder ""` is the notes folder itself

## Refs

Where a command takes `<ref>`, it accepts a full UUID, a UUID suffix of at least 4 hex characters (`2c1d4a77`), or a path relative to the notes root (`work/meeting-notes`, `.md` optional). Prefer the full `id` from earlier output. A suffix matching several notes fails with `ambiguous`.

## Data commands

### eminor note list

`eminor note list [--folder F] [--tag T]... [--pinned] [--limit N]`

- `--folder` includes subfolders; a missing folder lists nothing
- `--tag` also matches nested tags; repeated, all tags must match
- `--pinned` lists only pinned notes
- Newest `updated` first. JSON: an array of note objects, `[]` when empty

### eminor note new

`eminor note new [--title T] [--folder F] [--tag T]... [--stdin] [--open]`

- The body comes from stdin with `--stdin`, otherwise it is empty
- `--title` puts `# T` before the body unless the body already starts with a heading. A title with a line break is invalid
- The folder is created when missing
- `--open` also opens the note in the app. Then `--socket` is accepted as well
- Text: the new full `id`. JSON: the note object

### eminor note cat

`eminor note cat <ref> [--raw]`

- Prints the body with LF line breaks. JSON: the note object plus `body`
- `--raw` prints the whole file byte for byte, frontmatter included. JSON: also `raw`

### eminor note append

`eminor note append <ref> (TEXT | --stdin)`

- Exactly one of TEXT and `--stdin`
- Appends to the end of the body, adding a newline first when the body does not end with one. Existing text is kept byte for byte
- Text: nothing. JSON: the note object

### eminor note write

`eminor note write <ref> --stdin`

- Replaces the body with stdin; frontmatter is kept and `updated` is set
- Text: nothing. JSON: the note object

### eminor note tag

`eminor note tag <ref> [--add T]... [--remove T]...`

- No options: prints the tags. Otherwise changes them and prints the tags after the change
- Fails with `frontmatter_invalid` on a note whose frontmatter is invalid; the note is not written
- JSON: the note object

### eminor note pin

`eminor note pin <ref>`

- Sets `pinned: true`, so the switcher lists the note first. An already pinned note is not written
- Fails with `frontmatter_invalid` on a note whose frontmatter is invalid; the note is not written
- Text: nothing. JSON: the note object

### eminor note unpin

`eminor note unpin <ref>`

- Removes `pinned`. A note that is not pinned is not written
- Fails with `frontmatter_invalid` on a note whose frontmatter is invalid; the note is not written
- Text: nothing. JSON: the note object

### eminor note mv

`eminor note mv <ref> (--to PATH | --folder F)`

- Exactly one of `--to` and `--folder`
- `--to work/new-name` renames and moves (`.md` optional). `--folder F` moves and keeps the filename
- Fails with `name_taken` when the target exists. The `id` is kept
- Text: the new path. JSON: the note object

### eminor note rm

`eminor note rm <ref>...`

- At least one ref. When one does not resolve, nothing is trashed
- Moves the notes to `.trash/`. Text: the trash paths. JSON: an array of `{"path", "trashPath"}`

### eminor search

`eminor search <word>... [--folder F] [--tag T]... [--limit N]`

- Words are joined with spaces. A note matches when every word is a substring of its title or body, ignoring case and accents. Frontmatter is not searched
- A word starting with `#` that is a valid tag filters by tag instead. Quote it: `eminor search '#work'`
- Title matches first, then newest `updated`. `--limit` applies after ranking
- JSON: an array of note objects, each with `line`, the first body line containing a word, or `null`

### eminor folder list

`eminor folder list`

- Lists every folder that directly contains notes, with the count of notes directly in it
- JSON: an array of `{"folder", "count"}`; the notes root is `""`

### eminor doctor

`eminor doctor [--fix]`

- Reports notes that are not downloaded (not checked), unreadable notes, empty notes, invalid frontmatter, conflict notes, duplicate IDs, notes without an `id` and leftover `.eminor-*.tmp` files
- `--fix` assigns missing and duplicate IDs only. Run it only when the user asks
- Exit code 0 whenever the report was produced; with `--fix`, 1 when a fix failed
- JSON keys: `notDownloadedNotes`, `unreadableNotes`, `emptyNotes`, `invalidFrontmatter`, `conflictNotes`, `duplicateIDs` (`id`, `owner`, `duplicates`), `missingIDs`, `temporaryFiles`, and with `--fix` also `fixed` and `failed`. Paths are relative to the notes root

## Configuration commands

### eminor config path

`eminor config path`

Prints the config file path. JSON: `{"path"}`.

### eminor config list

`eminor config list`

Effective values with their source (`default`, `file`, `env`, `flag`). JSON: an object keyed by setting, each `{"value", "source"}`.

### eminor config get

`eminor config get <key>`

JSON: `{"key", "value", "source"}`.

### eminor config set

`eminor config set <key> <value>`

Changing settings is the user's decision: ask first. An invalid value or unknown key fails with `invalid_argument`.

### eminor config unset

`eminor config unset <key>`

Returns a setting to its default. Ask first.

## UI commands

These talk to the running app and launch it when needed. They do not accept `--dir`.

### eminor panel show

`eminor panel show`

Shows the panel and focuses it. JSON: `{"visible": bool}`.

### eminor panel hide

`eminor panel hide`

Hides the panel; never launches the app. JSON: `{"visible": bool}`.

### eminor panel toggle

`eminor panel toggle`

Same as the global hotkey. JSON: `{"visible": bool}`.

### eminor note open

`eminor note open <ref> [--visual | --markdown]`

- Shows the panel with the note, in the mode the flag names, or in the mode of the app's `openNotesIn` setting without one. `--visual` and `--markdown` together are a usage error
- JSON: `{"id": string or null, "path": string}`

## Output shapes

Note object:

```json
{
  "id": "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77",
  "shortId": "2c1d4a77",
  "path": "work/meeting-notes.md",
  "folder": "work",
  "title": "Meeting notes",
  "tags": ["work", "meeting"],
  "created": "2026-11-22T14:03:11Z",
  "updated": "2026-11-22T14:20:45Z",
  "downloaded": true
}
```

- `id` and `shortId` are `null` for a note without an `id` of its own, including one whose `id` duplicates another note's
- `downloaded` is `false` for a note whose content is held only by a sync provider and was not read: its `title` is the filename, `tags` is empty and `id` is `null`. Reading it with `note cat <path>` waits for its download
- `path` is relative to the notes root; `folder` is `""` for the root
- Dates are UTC ISO 8601 with a `Z` suffix

Errors with `--json` are printed on stdout as `{"error": {"code": "...", "message": "..."}}`. Without it they go to stderr as `error: <message>`. An `ambiguous` error from a data command adds `candidates`, an array of note objects.

## Error and exit codes

| Code | Exit | Meaning |
|---|---|---|
| `invalid_argument` | 1 | Usage error or invalid value |
| `no_notes_root` | 1 | No notes folder is configured |
| `config_invalid` | 1 | The config file is invalid |
| `name_taken` | 1 | The target path exists |
| `frontmatter_invalid` | 1 | The note's frontmatter is invalid |
| `conflict` | 1 | A write conflict |
| `io_error` | 1 | An I/O failure |
| `app_error` | 1 | The app could not handle the request, or app and CLI versions differ |
| `not_found` | 2 | No note matches the ref |
| `ambiguous` | 2 | Several notes match the ref |
| `app_unreachable` | 3 | The app is unreachable, did not start or did not answer in time |
