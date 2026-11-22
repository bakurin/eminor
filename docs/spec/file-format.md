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

A note is UTF-8 text. An optional frontmatter block is followed by the body.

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

- **Line endings:** only LF and CRLF are line breaks; a lone CR is ordinary content. Readers accept both, also mixed within one file. A file's style is taken from its first line break; files without line breaks and new files use LF. Frontmatter lines a writer leaves unchanged keep their original line breaks; lines it adds or rewrites use the file's style. Writing a new body writes every body line in the file's style. A lone CR directly before a line break cannot be told apart from a CRLF once the body is shown with LF breaks, so writing a new body turns it into part of the line break
- A line is **blank** when it is empty or contains only spaces and tabs
- **Byte-order mark:** writers never add one. Readers tolerate a UTF-8 BOM and keep it when writing the file back
- A file without frontmatter is a valid note whose metadata is all missing

## Frontmatter

- Present only when the file (after an optional BOM) starts with a line that is exactly `---`. It ends at the next line that is exactly `---`; `--- ` with trailing whitespace is not a delimiter. The closing line may be the last line of the file without a line break. If no closing line exists, the file has no frontmatter and the whole content is the body
- If the first line between the delimiters that is neither blank nor a comment is not a key line, the block is not frontmatter and the whole file is body. This protects notes whose body starts with a `---` thematic break. A block without key lines is valid frontmatter with all metadata missing only when every line in it is blank; a block without key lines that holds a comment line is not frontmatter, because a markdown heading between two thematic breaks reads as a comment
- At most one blank line directly after the closing `---` is a separator that belongs to the frontmatter, not to the body
- Content between the delimiters is a restricted YAML subset:

| Form | Example |
|---|---|
| Scalar | `key: value` |
| Quoted scalar | `key: "value: with colon"` or `key: 'value'` |
| Flow list | `key: [a, b, "c d"]` |
| Block list | `key:` followed by lines `  - a` |
| Empty | `key:` with no list items following |

- A **key line** is a non-indented line `<name>:`, optionally followed by whitespace and a value. `<name>` is non-empty, contains no `:`, and does not start with `#`, `-`, `'`, `"`, `[` or `{`. This accepts Obsidian property names with spaces, dots and non-ASCII letters (`Date created:`, `título:`)
- Known keys are matched exactly and case-sensitively (`Tags:` is an unknown key). Any name appearing twice, known or unknown, makes the frontmatter invalid. Names are compared byte for byte, so the NFC and NFD spellings of a name are two different keys
- A **comment line** is a line whose first non-blank character is `#`, indented or not. Comment and blank lines inside frontmatter are kept verbatim
- **Entries.** The block is a sequence of entries:
  - a **field** starts at a key line and includes every following line that is indented (starts with a space or a tab, indented comment lines included), starts with `- ` or is exactly `-` (a list item). Blank and non-indented comment lines are included when an indented or list-item line follows them, so multi-line values with empty lines or comments inside stay in one entry
  - every other blank or comment line is a **trivia** entry
  - an indented comment line before the first key, or a line after the first key that is not a key line, comment, list item, indented or blank, makes the frontmatter invalid. Any other indented or list-item line before the first key fails the key-line rule above, so the file has no frontmatter
- **Known keys** are listed below. Every other key is **unknown**: its value is never interpreted and its lines are preserved byte for byte
- For known keys:
  - a trailing comment (`#` preceded by whitespace, outside quotes) is ignored when reading, also inside a flow list (`[a, #b]` is malformed). Comment lines inside the field are ignored
  - a single-quoted value writes a quote as `''`; a double-quoted value has no escape sequences and cannot contain `"`
  - empty unquoted list items are skipped, so a trailing comma (`[a, b,]`) or an empty `-` item is accepted; an empty quoted item (`""`) is an invalid tag
  - an **empty value** counts as missing: nothing after the colon, `""`, `''`, `~`, `null`, and for `tags` also `[]`
  - flow lists must fit on the key line; a `tags` flow list spanning several lines makes the frontmatter invalid
- If a known key's value does not match its expected form, the frontmatter is **invalid**. An invalid frontmatter block is never rewritten: the note can still be listed, read and opened, but operations that change metadata fail with `frontmatter_invalid`. The body can still be edited; the frontmatter block is then written back unchanged

### Known keys

| Key | Type | Format | Written by |
|---|---|---|---|
| `id` | UUID | canonical `8-4-4-4-12` hex form. Our tools generate lowercase UUIDv7; readers accept any version and either case | our tools, once, never changed |
| `created` | timestamp | RFC 3339 in UTC with `Z`, second precision | our tools, once |
| `updated` | timestamp | same as `created` | our tools, on every save, including tag-only changes |
| `tags` | list of strings | see [Tags](#tags) | our tools, on tag edits |

Readers are lenient so that notes written by other tools (Obsidian in particular) keep working. Lenient forms are kept exactly as written until the value is changed:

- **Timestamps:** a date with an optional time. The date and time are separated by `T`, `t` or a space; the time has minutes, optional seconds and optional fractional seconds; the offset is `Z`, `z`, `±HH:MM` or absent. All combinations are accepted (`2024-01-01T14:03`, `2024-01-01 14:03:11.5+02:00`, `2024-01-01`). Values without an offset and date-only values are read as UTC, date-only as midnight. Seconds go up to `59`; a leap second (`:60`) is invalid
- **Tags:** a scalar is accepted as a list separated by commas and/or spaces (`tags: work, meeting` or `tags: work meeting`)

Our tools save only when something actually changed; reading a note never writes it (see [decisions.md](../decisions.md#d7-never-rewrite-a-file-only-because-it-was-read)). A save sets `updated` because the file's modification time changes anyway. When `created` is missing, the save writes the note's effective `created` (see [Effective values](#effective-values)), not the save time, so the first edit of an imported note keeps its original creation date.

### Writing frontmatter

Frontmatter is edited in place, so saving a note changes only what actually changed.

- Every entry keeps its original bytes and position unless its value changes. Setting a key to the value it already has is not a change (for `tags`: the same names, same spelling, same order, compared with the tags as read; setting no tags on an empty `tags` entry keeps it). A timestamp being set is truncated to whole seconds and limited to the years 0000 to 9999 first, so a stored value with fractional seconds is rewritten even for the same moment
- A changed known key has only its own lines rewritten: scalars as `key: value`, `tags` as a flow list `[a, b]`. Setting `tags` to empty removes the entry. Comments inside a rewritten entry (for example in a block list of tags) are not kept
- A known key that is present but empty is filled in at its current position
- A missing known key is inserted right after the last present known key that precedes it in the order `id`, `created`, `updated`, `tags` (by that order, not by position in the file: with `created` above `id`, a new `updated` goes after `created`); if none precedes it, at the top of the block
- Timestamps written in one save all come from the same moment, truncated to whole seconds
- A file without frontmatter gets a new block containing the known keys in that order, followed by one blank separator line before the body
- When the block's last line (the closing `---`, or the separator line after it) ends the file without a line break and a non-empty body is written, a line break is added after it, so the block never merges with the body
- When the block has no separator line and the body written starts with a blank line, a separator line is added, so the body's own blank line is not read back as the separator
- Both line breaks above are added after an invalid block too; the block's own lines stay unchanged
- When a note without frontmatter is written with a body that would be read back as a frontmatter block (valid or invalid), or that starts with a BOM the file does not have, an empty block (`---`, `---`, a blank separator line) is written before the body, so the body is not taken as frontmatter or a BOM
- A note that was not modified serialises to exactly the bytes it was read from, and reading what was written gives back the same body and metadata

### Effective values

- **Effective `updated`** = the later of frontmatter `updated` and the file's modification time. Edits from other apps do not touch our frontmatter but do change the mtime
- **Effective `created`** = frontmatter `created`, else the file's creation time if the platform has one, else its mtime

## Identity

- A note's identity is its frontmatter `id`
- A note without `id` is identified by its path until our tools save it; the save adds `id` (and `created` when missing). Reading never adds an `id` (see [decisions.md](../decisions.md#d7-never-rewrite-a-file-only-because-it-was-read))
- **Duplicate IDs** (a file copied in Finder): the index keeps the ID with the file it saw first in the current session; on a fresh scan, the file with the earliest effective `created`, ties broken by path order. Other files with that ID are treated as notes without an `id` and receive a new one on their next save
- **Short ID** = the last 8 hex characters of the UUID. The leading characters encode the creation time and are shared by notes created close together

## Title

- The first line of the body that is non-empty after removing leading `#` characters and surrounding whitespace; the title is that remaining text. Whitespace-only lines and lines like `#` or `###` are skipped. A closing `#` sequence (`# Title #`) is kept
- Falls back to the filename without extension when no such line exists

## Tags

- Non-empty strings in which every character is a letter, a number, `_`, `/` or `-`. A leading `#` is accepted on input and removed
- Classification is per user-perceived character (grapheme cluster), not per Unicode scalar: `café` written with a combining accent and scripts such as Devanagari (`हिंदी`) are valid. Spaces and emoji are not. A character containing an emoji presentation selector (U+FE0F), a keycap (U+20E3), a zero-width joiner (U+200D) or an emoji-presentation scalar is never a letter or number, so `1️⃣` is not a number
- `/` expresses hierarchy (`work/clients`), compatible with Obsidian
- Compared after Unicode lowercasing (not full case folding: `Straße` and `STRASSE` differ, and `İstanbul` and `istanbul` differ) and up to canonical equivalence (the NFC and NFD spellings of `café` are the same tag); written as first entered
- Duplicates within a note are tolerated when reading (the first spelling wins) and removed when tags are written

## Filenames

A new note's filename is derived from its title when the file is first created, and never changes automatically afterwards.

**Slug rules**, applied in order:

1. Normalise to Unicode NFC and lowercase
2. Replace every character that is not a letter or a number with `-`, using the same classification as for [tags](#tags): combining marks stay with their letter, emoji (including `1️⃣`) become `-`
3. Merge runs of `-` and trim `-` from both ends
4. Truncate to at most 80 bytes of UTF-8 without splitting a character, then trim a trailing `-`
5. If empty, use the creation time in the user's local time zone: `YYYY-MM-DD-HHMMSS`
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

1. Maximum note size the app should open in the editor (proposal: refuse above 5 MB, CLI unaffected)
