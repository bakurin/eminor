# File format — v1

Status: **Draft**. Any tool that follows this spec can read and write E Minor notes safely.

## Notes root

- A notes root is a directory chosen by the user
- Every regular file under the root whose name ends in `.md` (extension compared case-insensitively) is a note, at any depth
- Skipped while scanning:
  - directories whose name starts with `.` (`.git`, `.obsidian`, `.trash`, …)
  - files whose name starts with `.`
  - symbolic links (not followed, to avoid cycles and leaving the root)
  - files that are not `.md`
- A note's **folder** is its parent directory relative to the root (`""` for the root itself, `work/clients` for nested). Folders have no metadata of their own

## Note file

A note is UTF-8 text without a byte-order mark. An optional frontmatter block is followed by the body.

```markdown
---
id: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77
created: 2026-11-22T14:03:11Z
updated: 2026-11-22T14:20:45Z
tags: [work, meeting]
---

# Meeting notes

- agenda
```

- Readers accept LF and CRLF line endings. Writers produce LF
- A file without frontmatter is a valid note whose metadata is all missing

## Frontmatter

- Present only when the file starts with a line that is exactly `---`. It ends at the next line that is exactly `---`. If no closing line exists, the file has no frontmatter and the whole content is the body
- Content between the delimiters is a restricted YAML subset:

| Form | Example |
|---|---|
| Scalar | `key: value` |
| Quoted scalar | `key: "value: with colon"` or `key: 'value'` |
| Flow list | `key: [a, b, "c d"]` |
| Block list | `key:` followed by lines `  - a` |
| Empty | `key:` with no list items following |

- Keys are top-level only and match `[A-Za-z0-9_-]+`
- Comments (`# …`) and blank lines inside frontmatter are kept verbatim
- **Known keys** are listed below. Every other key is **unknown** and is preserved byte for byte: its raw text runs from its key line through all following lines that are indented or start with `- `, up to the next top-level key
- If a known key's value does not match its expected form, the frontmatter is **invalid**. An invalid frontmatter block is never rewritten: the note can still be listed, read and opened, but operations that change metadata fail with `frontmatter_invalid`. The body can still be edited; the frontmatter block is then written back unchanged

### Known keys

| Key | Type | Format | Written by |
|---|---|---|---|
| `id` | UUIDv7 | lowercase canonical `xxxxxxxx-xxxx-7xxx-yxxx-xxxxxxxxxxxx` | our tools, once, never changed |
| `created` | timestamp | RFC 3339 in UTC with `Z`, second precision | our tools, once |
| `updated` | timestamp | same as `created` | our tools, on every save |
| `tags` | list of strings | see [Tags](#tags) | our tools, on tag edits |

Readers also accept timestamps with fractional seconds or a numeric offset and normalise them to UTC.

### Writing frontmatter

- Known keys are written first in the order `id`, `created`, `updated`, `tags`, followed by unknown keys in their original order
- `tags` is written as a flow list; omitted when empty
- Exactly one blank line separates the closing `---` from the body
- A key with a missing value is omitted rather than written empty

### Effective values

- **Effective `updated`** = the later of frontmatter `updated` and the file's modification time. Edits from other apps do not touch our frontmatter but do change the mtime
- **Effective `created`** = frontmatter `created`, else the file's creation time if the platform has one, else its mtime

## Identity

- A note's identity is its frontmatter `id`
- A note without `id` is identified by its path until our tools save it; the save adds `id` (and `created` when missing). Reading never adds an `id` (see [decisions.md](../decisions.md#d7-never-rewrite-a-file-only-because-it-was-read))
- **Duplicate IDs** (a file copied in Finder): the index keeps the ID with the file it saw first in the current session; on a fresh scan, the file with the earliest effective `created`, ties broken by path order. Other files with that ID are treated as notes without an `id` and receive a new one on their next save
- **Short ID** = the last 8 hex characters of the UUID. The leading characters encode the creation time and are shared by notes created close together

## Title

- The first non-empty line of the body, with leading `#` characters and surrounding whitespace removed
- Falls back to the filename without extension when the body is empty

## Tags

- Strings matching `[\p{L}\p{N}_/-]+` (letters, digits, `_`, `/`, `-`). A leading `#` is accepted on input and removed
- `/` expresses hierarchy (`work/clients`), compatible with Obsidian
- Compared case-insensitively; written as first entered; no duplicates within a note

## Filenames

A new note's filename is derived from its title when the file is first created, and never changes automatically afterwards.

**Slug rules**, applied in order:

1. Normalise to Unicode NFC and lowercase
2. Replace every character that is not a Unicode letter or digit with `-`
3. Merge runs of `-` and trim `-` from both ends
4. Truncate to at most 80 bytes of UTF-8 without splitting a character, then trim a trailing `-`
5. If empty, use the creation time: `YYYY-MM-DD-HHMMSS`
6. If the result is a reserved name (`con`, `prn`, `aux`, `nul`, `com1`–`com9`, `lpt1`–`lpt9`), append `-note`

**Collisions:** if `<slug>.md` already exists in the target folder, try `<slug>-2.md`, `<slug>-3.md`, and so on. Existence is checked case-insensitively and after NFC normalisation, so names that would clash on APFS or iCloud also clash on Linux. Creation must be atomic (`O_CREAT | O_EXCL`, or writing a temporary file and `link()`-ing it to the final name) so that concurrent writers cannot claim the same name.

**Explicit renames and moves** never add suffixes: moving onto an existing name fails with `name_taken`.

## Writing files

- Content is written to a temporary file on the same volume but outside the notes root (on Apple platforms `FileManager`'s `.itemReplacementDirectory`), then atomically renamed over the target. Partially written files never appear inside the root
- Before replacing a file, the writer compares its current content on disk with the content it last read. If they differ, the write is not performed and the caller handles a conflict (see [sync-and-conflicts.md](sync-and-conflicts.md))
- The file's mtime is left to the file system

## Trash

- Deleting a note moves it to `<root>/.trash/<folder>/<filename>`, keeping its relative path
- If that name already exists in the trash, the suffix rules from [Filenames](#filenames) apply
- Nothing is purged automatically

## Conflict notes

When another version of a note must be kept (see [sync-and-conflicts.md](sync-and-conflicts.md)), it is saved next to the original as `<slug> (conflict YYYY-MM-DD HH-MM).md` with a **new** `id`, the original `created`, and an extra unknown key `conflict-of: <original id>`.

## Versioning

- This is format version 1. Files carry no version marker; absence means v1
- Additive changes (new optional known keys) keep version 1
- An incompatible change would introduce a `format: 2` key, and v1 readers must treat such files as read-only

## Open questions

1. Should writers preserve CRLF in files that already use it, instead of normalising to LF?
2. Should tags be normalised to lowercase on write, rather than kept as first entered?
3. Should `updated` be written when only tags change, or only on body edits?
4. Maximum note size the app should open in the editor (proposal: refuse above 5 MB, CLI unaffected)
