# CLI — v2

Status: **Draft**. The `eminor` command-line tool.

## Principles

- **Data commands** use `EMinorCore` directly on the notes folder and work whether or not the app is running
- **UI commands** talk to the running app over the [control protocol](control-protocol.md) and launch the app when needed
- Every command supports `--json` for machine-readable output
- stdout carries results; stderr carries warnings, and errors unless `--json` is given

## Global options

| Option | Meaning |
|---|---|
| `--dir PATH` | Notes root, overrides `EMINOR_DIR` and the config |
| `--socket PATH` | Control socket, overrides `EMINOR_SOCKET`; accepted by the UI commands only, and by `note new` only with `--open` |
| `--json` | JSON output |

- Options go after the subcommand: `eminor note list --json`, `eminor search todo --dir ~/Notes`. Options given before the subcommand are a usage error: `eminor --dir ~/Notes note list` fails with `invalid_argument`
- `eminor --version` prints the version and exits
- `eminor help <command>` (`eminor help note list`), `--help` after any command, and a command group without a subcommand (`eminor`, `eminor note`, `eminor config`) print help to stdout and exit 0
- A usage error (an unknown command or option, a missing or invalid argument) exits 1 with `invalid_argument`. With `--json` anywhere among the arguments before a `--` that ends the options, it is printed as the JSON error object on stdout, like any other error

## Configuration

Settings are defined in [settings.md](settings.md), including the `eminor config` commands.

Notes root resolution order: `--dir`, then `EMINOR_DIR`, then `notesDir` from the config. If none is set, commands fail with exit code 1 `no_notes_root` and a hint naming `--dir`, `EMINOR_DIR` and `eminor config set notesDir`.

- `--dir` and `EMINOR_DIR` accept `~`, a path starting with `~/`, an absolute path, or a path relative to the current directory (`--dir .`). Unlike `notesDir` in the config file, which has no working directory to resolve against, relative paths are allowed here
- `--dir ""` and `~user/…` are invalid (`invalid_argument`). An empty `EMINOR_DIR` counts as unset
- The config file is read only when a value is needed from it. A note command run with `--dir` or a non-empty `EMINOR_DIR` does not read it, so an invalid config file does not block it. When the file is read, each warning (an invalid value, naming the key; an invalid or newer `version`) is printed to stderr as `warning: …`, also with `--json` (see [settings.md](settings.md#invalid-configuration))

Socket resolution order: `--socket`, then a non-empty `EMINOR_SOCKET`, then `~/Library/Application Support/EMinor/eminor.sock`. The value goes through the same path rules as `--dir`; `--socket ""` is `invalid_argument`, and so is a path too long for a Unix socket (use a shorter `--socket` path).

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
3. A UUID suffix (≥4 hex characters, dashes ignored, any case): the notes whose `id` ends with it. Several matches → exit 2 `ambiguous`, with the candidates sorted by path (see [Errors](#errors))
4. No match → exit 2 `not_found`

A note whose `id` is a duplicate of another note's (see [file-format.md](file-format.md#identity)) is reachable only by its path; its `id` and suffixes name the original. So is a note that is not downloaded (see [sync-and-conflicts.md](sync-and-conflicts.md#files-not-yet-downloaded)): the CLI does not read it while scanning, so its `id` is unknown to the CLI, which scans afresh on each run.

## Data commands

Data commands read the whole notes folder before they run, except `note new`, which reads no other note (see [decisions.md](../decisions.md#d30-note-commands-scan-the-whole-folder)). Reading the folder skips the content of notes that are not downloaded and never waits for a download; a command that names such a note waits for it (see [sync-and-conflicts.md](sync-and-conflicts.md#files-not-yet-downloaded)).

Inputs shared by several commands:

- `--stdin` reads all of stdin, which must be valid UTF-8 (`invalid_argument` otherwise)
- `--tag T` must be a valid tag (see [file-format.md](file-format.md#tags)); an invalid one fails with `invalid_argument` naming it
- `--limit N` must be a whole number of at least 1
- `--folder F` (`note list`, `note new`, `note mv`, `search`) and `--to PATH` (`note mv`) are relative to the notes folder, without `..` or a leading `/`; `--folder ""` is the notes folder itself, and one trailing `/` after a folder is ignored (`--folder work/`, as shell completion types it). An invalid path, or one that goes through a folder that is a symbolic link, fails with `invalid_argument`. `note list` and `search` compare the folder case- and normalisation-insensitively, like note names
- A text argument that starts with `-` goes after `--`, otherwise it is read as an option: `eminor note append inbox -- "- buy milk"`

### `eminor note list`

```
eminor note list [--folder F] [--tag T]... [--pinned] [--limit N]
```

- `--folder` includes subfolders; a folder that does not exist lists nothing
- `--tag` also matches nested tags (`--tag work` matches `work/clients`); repeated, all tags must match. Tags compare as in [file-format.md](file-format.md#tags): case-insensitive, no accent folding
- `--pinned` lists only pinned notes. It applies before `--limit`, and `search` has no such flag
- Sorted by effective `updated`, newest first, then by path; pinned notes get no priority
- Text output: one [list line](#output) per note; nothing for an empty result. JSON: an array of note objects (`[]` when empty)

### `eminor note new`

```
eminor note new [--title T] [--folder F] [--tag T]... [--stdin] [--open]
```

- Body from stdin when `--stdin` is given, otherwise empty; `$EDITOR` is never opened
- `--title T` puts `# T` before the body unless the body's first non-blank line is already a heading: `#` to `######` at the very start of the line, followed by a space, a tab or the line end (`   # x` indented, `#x` and `####### x` are not headings). The heading line is followed by a blank line and the body, or ends the note when the body is empty (`# T` and a line break). A title containing a line break fails with `invalid_argument`
- The folder is created when missing
- Prints the new note's full `id`. JSON: the note object
- `--open` also opens it in the app (UI command): the note is created, then opened with its full `id` in the mode the app's `openNotesIn` setting names (no mode is sent). With `--open` the command accepts both `--dir` (where the note is written) and `--socket` (where the app is reached). `--socket` without `--open` is a usage error (`--socket needs --open`)
- When the open fails, the note stays on disk and the command exits with the open's exit code. Text: the new `id` on stdout, then `error: created note <id> but could not open it: …` on stderr. JSON: the error object also carries `note`, the new note's note object

### `eminor note cat`

```
eminor note cat <ref> [--raw]
```

- Prints the body with LF line breaks, whatever the file uses, and without adding a final newline
- `--raw` prints the whole file byte for byte, including frontmatter, a byte order mark and the original line breaks
- JSON: the note object with a `body` field (LF line breaks); with `--raw` also a `raw` field holding the whole file

### `eminor note append`

```
eminor note append <ref> (TEXT | --stdin)
```

Exactly one of TEXT and `--stdin` is required (`invalid_argument` otherwise). Appends text to the end of the body, inserting a newline first when the body is not empty and does not end with one. Appending to an empty body adds no newline first. The existing text is kept byte for byte; the inserted newline and the appended text take the file's line-ending style. Appending empty text changes nothing, and the note is not written.

Prints nothing. JSON: the note object.

### `eminor note write`

```
eminor note write <ref> --stdin
```

Replaces the body with stdin; `--stdin` is required. Frontmatter is kept; `updated` is set. A body equal to the current one changes nothing, and the note is not written.

Prints nothing. JSON: the note object.

### `eminor note tag`

```
eminor note tag <ref> [--add T]... [--remove T]...
```

With no options, prints the note's tags. Otherwise adds and removes tags, then prints the tags after the change. Text: one tag per line, as written. JSON: the note object. Adding or removing tags on a note whose frontmatter is invalid fails with `frontmatter_invalid`, and the note is not written; with no options such a note prints no tags. A change that leaves the tags as they were does not write the note.

### `eminor note pin`, `eminor note unpin`

```
eminor note pin <ref>
eminor note unpin <ref>
```

`pin` sets `pinned: true` in the note's frontmatter, so the switcher lists the note first; `unpin` removes the entry. Both set `updated`. Pinning a pinned note, and unpinning a note that is not pinned or has no frontmatter, changes nothing and does not write the note. Fails with `not_found`, `ambiguous`, `frontmatter_invalid` (the note is not written), `conflict` or `io_error`.

Prints nothing. JSON: the note object.

### `eminor note mv`

```
eminor note mv <ref> (--to PATH | --folder F)
```

- Exactly one of `--to` and `--folder` is required (`invalid_argument` otherwise)
- `--to work/new-name` renames and/or moves (`.md` optional)
- `--folder F` moves and keeps the filename; the folder is created when missing
- Fails with `name_taken` when the target exists
- The `id` is kept. Prints the new path relative to the root. JSON: the note object

### `eminor note rm`

```
eminor note rm <ref>...
```

- At least one ref is required (`invalid_argument` otherwise)
- Every ref is resolved first; when one does not resolve, nothing is trashed and the command fails with that ref's error. Refs naming the same note trash it once
- Notes are moved to `.trash/` in the order given, and each trash path is printed relative to the root (`.trash/work/a.md`, or a suffixed name when that one is taken). JSON: an array of `{"path", "trashPath"}`
- A failure stops the command. The notes already trashed stay in `.trash/`: text output prints their trash paths, then the error; JSON prints one error object whose `trashed` field lists them, `[]` when none was trashed yet. A ref that does not resolve fails before trashing, so its error has no `trashed` field. The exit code is the failure's (2 for `not_found`, 1 otherwise)

### `eminor search`

```
eminor search <word>... [--folder F] [--tag T]... [--limit N]
```

- The query is every word argument joined with single spaces, so `eminor search meeting notes` and `eminor search "meeting notes"` are the same. A query with nothing to search for fails with `invalid_argument`: one that is blank, or whose words are only accents and other marks that matching ignores. Quote a `#tag` word (`eminor search '#work'`): shells read an unquoted `#` at the start of a word as a comment
- The query is split into words on whitespace. A note matches when it contains every word, in any order, each as a substring of the title or of the body (different words may match in different places). Frontmatter is not searched
- A word starting with `#` that is a valid tag filters by tag instead, like `--tag` (nested tags included, no accent folding: `#cafe` does not match the tag `café`). Any other word, including `#` alone or `#a.b`, is searched as text. A query of tags only lists every note with those tags
- Text matching is case- and accent-insensitive: both sides are lowercased and lose the combining accents of their canonical decomposition, so `cafe` matches `Café` in NFC or NFD. There is no compatibility folding: `ﬁ` does not match `fi`, and letters without a decomposition stay distinct (`ø` and `o`, `đ` and `d`, `ß` and `ss`)
- A note whose content cannot be read (an I/O error, invalid UTF-8) or is not downloaded is matched by its title only and does not fail the search. Search never downloads it
- Ranking: title matches (every word in the title) first, then effective `updated`, newest first, then path. `--limit` applies after ranking
- The matching line is the first body line, as written, that contains any of the text words. The title comes from the first non-empty body line (see [Title](file-format.md#title)), so a title match usually shows that line; a note matched by tags only, or by a title that comes from its filename (an empty or unreadable body), has none
- Text output: a [list line](#output) per note, followed by the matching line, trimmed of surrounding whitespace and indented by four spaces, when there is one. JSON: an array of note objects, each with a `line` field holding the matching line as written, or `null`

### `eminor folder list`

```
eminor folder list
```

Prints every folder that contains notes directly, with the number of notes directly in it; notes in its subfolders count for those subfolders, which are listed separately. Sorted by folder path, each folder followed by its subfolders (`work`, `work/clients`, `work-old`). Text: `<count>  <folder>` per line, the root shown as `.`. JSON: an array of `{"folder", "count"}`, the root as `""`.

### `eminor doctor`

```
eminor doctor [--fix]
```

Reports, each note under the first category that applies:

- notes that are not downloaded: their content is not checked, so they appear in no other category
- notes that cannot be read (an I/O error or content that is not valid UTF-8)
- empty notes (zero bytes, left by an interrupted create)
- invalid frontmatter
- conflict notes awaiting review (valid frontmatter with a `conflict-of` key)
- duplicate IDs, with the note that keeps the ID and every duplicate
- notes without an `id`
- leftover temporary files (`.eminor-*.tmp`, outside dot folders), from an interrupted write or a write in progress by another process; one left by an interrupted rename holds a note's text

`--fix` assigns missing and duplicate IDs only. It never touches notes that are not downloaded, unreadable or empty notes, invalid frontmatter, conflict notes or temporary files. It assigns an ID to every note without one and to every duplicate, continues after a failure, then checks the folder again; the report describes the folder after the fixes.

Text output: with `--fix`, a `Fixed:` section (`<path>: <new id>` per note) and a `Could not fix:` section (`<path>: <message>` per note) come first. Then one section for each category that has entries, in the order above, headed `Notes not downloaded (not checked):`, `Notes that cannot be read:`, `Empty notes:`, `Invalid frontmatter:`, `Conflict notes:`, `Duplicate IDs:`, `Notes without an ID:`, `Leftover temporary files (may be a write in progress):`, with one path per line indented by two spaces. A duplicate group is one line: `<id>: <owner> (kept), <duplicate>, …`. Sections without entries are left out, and sections are separated by a blank line. A report without problems prints `No problems found.`, after the `--fix` sections when there are any.

JSON output:

```json
{
  "notDownloadedNotes": ["archive/2024.md"],
  "unreadableNotes": ["broken.md"],
  "emptyNotes": [],
  "invalidFrontmatter": [],
  "conflictNotes": [],
  "duplicateIDs": [
    {"id": "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77", "owner": "acme.md", "duplicates": ["acme copy.md"]}
  ],
  "missingIDs": [],
  "temporaryFiles": [".eminor-3f9a.tmp"],
  "fixed": [{"path": "imported.md", "id": "0193a2b5-0a1b-7c2d-8e3f-4a5b6c7d8e9f"}],
  "failed": [{"path": "acme copy.md", "error": {"code": "io_error", "message": "…"}}]
}
```

- Paths are relative to the notes root
- `fixed` and `failed` are present only with `--fix`
- Exit codes: 0 whenever the report was produced, whatever it shows. With `--fix`, 1 when any fix failed, 0 otherwise

## UI commands

| Command | Effect |
|---|---|
| `eminor panel show` | Show the panel and focus it |
| `eminor panel hide` | Hide the panel |
| `eminor panel toggle` | Same behaviour as the global hotkey |
| `eminor note open <ref> [--visual \| --markdown]` | Show the panel with that note, in the mode the flag names; without one the app's rules choose (see [app.md](app.md#visual-and-markdown-modes)) |

`panel *` and `note open` do not accept `--dir`; they accept `--socket` and `--json`. `--visual` and `--markdown` together are a usage error. `--preview` and `--edit` are hidden aliases of the same two modes.

- The CLI connects first and launches second. When the socket is not reachable on the default path, it launches the app, sends a `ping` every 100 ms, up to 30 tries, until the app answers, and then sends the request once. Any reply to the `ping`, including an error reply, counts as an answer; a `ping` that is not reachable yet, times out or loses its connection is tried again. If the app never answers, the CLI fails with exit code 3 without sending the request
- The launch opens the app bundle the CLI runs from when its real path (symbolic links resolved) ends in `<name>.app/Contents/Helpers/eminor`, so a linked CLI and the app it starts are the same build (D48). Any other CLI (`swift run`, `make cli`) runs `open -b app.eminor.EMinor`
- With `--socket` or `EMINOR_SOCKET` set, an unreachable socket fails with exit code 3 at once: the app always listens on the default path, so launching it would not help
- `panel hide` never launches the app: when the app is not running, it succeeds, because no panel is shown
- A request that timed out is not resent, and the error says the command may still have taken effect
- Text output is empty on success. With `--json`, the output is the protocol's `result` object

## Output

- Text output is for humans and may change
- JSON output is stable within this spec version. Each command prints one JSON value (an object or an array) followed by a newline. Absent values are explicit `null`s, never missing keys. Dates are UTC in ISO 8601 with a `Z` suffix

| Command | Text | JSON |
|---|---|---|
| `note list` | list lines | array of note objects |
| `note new` | the full `id` | note object |
| `note cat` | the body (LF line breaks); with `--raw` the file | note object + `body`; with `--raw` also `raw` |
| `note append`, `note write` | nothing | note object |
| `note tag` | the tags, one per line | note object |
| `note pin`, `note unpin` | nothing | note object |
| `note mv` | the new path | note object |
| `note rm` | the trash paths | array of `{"path", "trashPath"}` |
| `search` | list lines, each followed by its matching line | array of note objects + `line` |
| `folder list` | `<count>  <folder>` | array of `{"folder", "count"}` |
| `doctor` | see [doctor](#eminor-doctor) | see [doctor](#eminor-doctor) |
| `config …` | see [settings.md](settings.md#cli) | see [settings.md](settings.md#cli) |
| `panel show`, `panel hide`, `panel toggle` | nothing | `{"visible": bool}` |
| `note open` | nothing | `{"id": string or null, "path": string}` |
| `note new --open` | the full `id`, after the note is opened | note object |

### Note object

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
  "downloaded": true,
  "pinned": false
}
```

- `downloaded` is `false` for a note whose content is held only by a sync provider and was not read: its `title` is the filename and `tags` is empty. Its `id` is `null` unless the same process indexed the note before its content was removed, which the CLI, scanning afresh on each run, never does (see [sync-and-conflicts.md](sync-and-conflicts.md#files-not-yet-downloaded))
- `id` and `shortId` are `null` for a note without an `id` of its own: one without an `id`, and one whose `id` duplicates another note's (see [file-format.md](file-format.md#identity))
- `pinned` is `true` when the note's frontmatter has `pinned: true`; it is `false` for a note that is not downloaded and not indexed as pinned by the same process
- `path` is relative to the notes root; `folder` is `""` for the root
- `tags` are the names as written in the note
- `created` and `updated` are the effective values (see [file-format.md](file-format.md#effective-values))

### List line

```
2c1d4a77  2026-11-22 15:20  work/meeting-notes
--------  2026-11-21 09:02  inbox
```

`<short id>  <updated>  <folder/><filename without .md>`, separated by two spaces. A note without an `id` of its own shows `--------` in the id column. The line shows the path rather than the title, because titles can repeat and contain anything; the title is in the JSON.

Times in text output are local: `yyyy-MM-dd HH:mm` in the current time zone, Gregorian calendar.

### Errors

- Without `--json`: `error: <message>` on stderr. A usage error found while parsing the arguments (an unknown command or option, a missing argument, a value of the wrong type) is followed by the command's usage
- With `--json`: `{"error": {"code": "...", "message": "..."}}` on stdout
- Messages say what happened and what to do; they never contain note content
- `ambiguous` lists the candidates: as list lines on stderr after the message, or as a `candidates` array of note objects inside `error`
- With `--json`, a command that cannot read a note back after its work is done, to print the note object, fails with `io_error`; the message says the work was done and how to see the note
- A `note rm` that fails after trashing some notes lists them: as trash paths on stdout before the message, or as a `trashed` array of `{"path", "trashPath"}` inside `error`
- A `note new --open` that fails to open the note adds a `note` object (the new note) to `error`
- `ambiguous` from a UI command carries no candidates: the app reports only the message
- `candidates` appears only on `ambiguous` errors from data commands, `trashed` only when `note rm` fails while trashing, and `note` only when `note new --open` fails to open. Otherwise the error object holds just `code` and `message`

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | Error (usage error or invalid argument, I/O failure, invalid frontmatter, name taken, write conflict, no notes root, invalid config, a failed `doctor --fix`, the app could not handle a request) |
| 2 | Ref not found or ambiguous |
| 3 | App unreachable, did not start, or did not answer in time |

## Error codes

`invalid_argument`, `no_notes_root`, `config_invalid`, `not_found`, `ambiguous`, `name_taken`, `frontmatter_invalid`, `conflict`, `io_error`, `app_unreachable`, `app_error`.

`app_unreachable` (exit 3) covers a socket that cannot be reached after the retries, a failed launch, an app that started but did not answer, and a timeout. `app_error` (exit 1) covers a reply the CLI cannot use: an app and a CLI of different versions (update E Minor), a malformed reply, or an internal error in the app. `not_found` and `ambiguous` from the app keep their codes and exit 2; `invalid_argument` keeps exit 1.

## Installation

The binary ships inside `EMinor.app/Contents/Helpers/eminor` (D48). The menu item "Tools ▸ Install Command-Line Tool…" links it at `~/.local/bin/eminor`, creating `~/.local/bin` when missing.

- A link that already points at this app's binary (compared after resolving symbolic links, so a copy reached through a linked folder counts) is left alone and reported as installed
- A link into any app bundle's `Contents/Helpers/eminor` (an older build, a moved or duplicated app, dangling or not) is replaced without asking
- Any other file or link at the path (for example a copied release binary) is replaced only after the user confirms; a directory is never replaced
- `~/.local/bin` does not have to be on `PATH`; the app does not detect this and never edits shell profiles. The success message says how to add it
- Uninstall by removing the link: `rm ~/.local/bin/eminor`

`Skills/eminor/reference.md` documents the CLI for coding agents (see [app.md](app.md#agent-skill)). It lists every command and option and changes together with this spec; a test compares it with the command tree.

Shell completion scripts are generated with `eminor --generate-completion-script <shell>` (`zsh`, `bash` or `fish`).
