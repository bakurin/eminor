# File format — v1

Status: **Draft**. Any tool that follows this spec can read and write E Minor notes safely.

## Notes root

- A notes root is a directory chosen by the user. Our tools create folders inside it but never the root itself: when the root is missing or not a directory (an unmounted volume, a mistyped path), scanning and creating notes fail with `io_error`
- Every regular file under the root whose name ends in `.md` (extension compared case-insensitively) is a note, at any depth
- A folder that cannot be listed fails the scan with `io_error`, so notes are never silently left out; a folder removed during the scan counts as empty
- Skipped while scanning:
  - directories whose name starts with `.` (`.git`, `.obsidian`, `.trash`, …)
  - files whose name starts with `.`
  - symbolic links (not followed, to avoid cycles and leaving the root)
  - files that are not `.md`
- A note's **folder** is its parent directory relative to the root (`""` for the root itself, `work/clients` for nested). Folders have no metadata of their own
- Our tools address a note by its path relative to the root, with `/` separators (`work/clients/acme.md`). A path that is absolute, does not end in `.md` (compared case-insensitively), contains a NUL, or has an empty, `.` or `..` component or any component starting with `.` is rejected with `invalid_argument`. Dot folders such as `.trash` are therefore never reached through a note path
- A path names the file or folder whose name on disk matches it byte for byte, otherwise the only one whose name differs from it just in case or Unicode normalisation, so `Work/Acme.md` finds `work/acme.md`. Results always carry the name as spelled on disk

## Note file

A note is UTF-8 text. An optional frontmatter block is followed by the body.

A `.md` file that is not valid UTF-8, or whose content cannot be read (no read permission, a sync provider error), is still listed, with the filename without extension as its title and all metadata missing, but our tools never write it, and reading it as a note fails with `io_error`. One such file never stops the other notes from being listed. A note whose content cannot be read keeps the ID it was listed with until it can be read again, because the failure may be temporary; it is not taken as the note losing its ID, so a copy cannot take the ID meanwhile. This holds also when another app renames the note and the change to that note is picked up on its own, as long as the file system reports the same file under the new name (same volume and file number). A note that cannot be read when it is first listed has no known ID yet, and a renamed note that cannot be read when the whole folder is listed again is not recognised under its new name; in both cases a copy of it that can be read takes the ID for the rest of the session. A note whose content is held only by a sync provider (not downloaded) is listed the same way without being read, so listing never waits for a download, and it keeps the ID it was listed with under the same rules (see [sync-and-conflicts.md](sync-and-conflicts.md#files-not-yet-downloaded)).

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
| `updated` | timestamp | same as `created` | our tools, on every save, including tag-only and pin changes |
| `tags` | list of strings | see [Tags](#tags) | our tools, on tag edits |
| `pinned` | boolean | `true` when the note is pinned; the entry is absent otherwise | our tools, on pin and unpin |

Readers are lenient so that notes written by other tools (Obsidian in particular) keep working. Lenient forms are kept exactly as written until the value is changed:

- **Timestamps:** a date with an optional time. The date and time are separated by `T`, `t` or a space; the time has minutes, optional seconds and optional fractional seconds; the offset is `Z`, `z`, `±HH:MM` or absent. All combinations are accepted (`2024-01-01T14:03`, `2024-01-01 14:03:11.5+02:00`, `2024-01-01`). Values without an offset and date-only values are read as UTC, date-only as midnight. Seconds go up to `59`; a leap second (`:60`) is invalid
- **Pinned:** `true`, `True` and `TRUE` mean pinned. `false`, `False`, `FALSE` and the empty forms (see above) mean not pinned. Any other value makes the frontmatter invalid, including a quoted `"true"`, any other mix of letter cases (`tRuE`), `yes`, `1` and a list
- **Tags:** a scalar is accepted as a list separated by commas and/or spaces (`tags: work, meeting` or `tags: work meeting`)

Our tools save only when something actually changed; reading a note never writes it (see [decisions.md](../decisions.md#d7-never-rewrite-a-file-only-because-it-was-read)). A save sets `updated` because the file's modification time changes anyway. When `created` is missing, the save writes the note's effective `created` (see [Effective values](#effective-values)), not the save time, so the first edit of an imported note keeps its original creation date.

### Writing frontmatter

Frontmatter is edited in place, so saving a note changes only what actually changed.

- Every entry keeps its original bytes and position unless its value changes. Setting a key to the value it already has is not a change (for `tags`: the same names, same spelling, same order, compared with the tags as read; setting no tags on an empty `tags` entry keeps it). A timestamp being set is truncated to whole seconds and limited to the years 0000 to 9999 first, so a stored value with fractional seconds is rewritten even for the same moment
- A changed known key has only its own lines rewritten: scalars as `key: value`, `tags` as a flow list `[a, b]`. Setting `tags` to empty removes the entry. Pinning writes `pinned: true`; unpinning removes the entry. A pin state that already matches is not a change, so `pinned: True` and `pinned: false` stay as written, and unpinning a note without frontmatter writes nothing. Comments inside a rewritten entry (for example in a block list of tags) are not kept
- A known key that is present but empty is filled in at its current position
- A missing known key is inserted right after the last present known key that precedes it in the order `id`, `created`, `updated`, `tags`, `pinned` (by that order, not by position in the file: with `created` above `id`, a new `updated` goes after `created`); if none precedes it, at the top of the block
- Timestamps written in one save all come from the same moment, truncated to whole seconds
- A file without frontmatter gets a new block containing the known keys in that order, followed by one blank separator line before the body
- When the block's last line (the closing `---`, or the separator line after it) ends the file without a line break and a non-empty body is written, a line break is added after it, so the block never merges with the body
- When the block has no separator line and the body written starts with a blank line, a separator line is added, so the body's own blank line is not read back as the separator
- Both line breaks above are added after an invalid block too; the block's own lines stay unchanged
- When a note without frontmatter is written with a body that would be read back as a frontmatter block (valid or invalid), or that starts with a BOM the file does not have, an empty block (`---`, `---`, a blank separator line) is written before the body, so the body is not taken as frontmatter or a BOM
- A note that was not modified serialises to exactly the bytes it was read from, and reading what was written gives back the same body and metadata

### Effective values

- **Effective `updated`** = the later of frontmatter `updated` and the file's modification time. Edits from other apps do not touch our frontmatter but do change the mtime
- **Effective `created`** = frontmatter `created`, else the file's creation (birth) time if the platform records one and it is not later than the mtime, else its mtime. A copied file keeps the original's mtime but gets a new birth time, so a birth time after the mtime tells when the file was copied, not when the note was written

## Identity

- A note's identity is its frontmatter `id`
- A note without `id` is identified by its path until our tools save it; the save adds `id` (and `created` when missing). Reading never adds an `id` (see [decisions.md](../decisions.md#d7-never-rewrite-a-file-only-because-it-was-read))
- **Duplicate IDs** (a file copied in Finder): one file owns the ID; other files with that ID are treated as notes without an `id` and receive a new one on their next save
  - **Preferred owner:** the earliest effective `created`; ties (a Finder copy keeps the frontmatter and the mtime) go to the earliest birth time, a file without a birth time sorting after one with a birth time; remaining ties go to the lower path, compared by its UTF-8 bytes
  - **Fresh scan:** each ID goes to its preferred owner among the files carrying it
  - **During a session:** an owner keeps its ID while it is indexed and still carries that ID, even when a file seen later would be preferred; a newly seen file with an owned ID is a duplicate. The exception is a rename by another app whose old path has not been seen yet: a note saved or seen under a new path that is the same file as the owner (same volume and file number), while the owner's old path no longer names that file, takes over the owner's entry and keeps the ID. A copy is another file, so it never takes the ID this way, whether it is already listed or not and in whatever order the new paths are seen. A rename that the file system reports as another file (the note was also rewritten through a new file, or the platform reports no file numbers) is settled by re-election once the old path is gone; such a note saved before then receives a new ID
  - **Re-election:** when the owner leaves the index (deleted, trashed, no longer found) or its ID changes, the ID passes at once to the preferred owner among the remaining files carrying it. A renamed note therefore keeps its ID once its old path is gone, unless another file carries the same ID and the old path is gone before the new one is seen; then that file takes the ID
  - Birth times are per device: a file downloaded from iCloud gets a new one, so two devices can pick different owners for the same duplicates. Where no birth time is recorded (often on Linux), or where another editor has saved the original by writing a new file and renaming it over the old one (which resets its birth time), the tie falls to the path, and a copy whose name sorts first (`acme copy.md` before `acme.md`) keeps the ID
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

**Collisions:** if `<slug>.md` already exists in the target folder, try `<slug>-2.md`, `<slug>-3.md`, and so on. Existence is checked case-insensitively and after NFC normalisation, so names that would clash on APFS or iCloud also clash on Linux. Claiming a name must be atomic so that concurrent writers cannot claim the same name: our tools create an empty placeholder exclusively (`O_CREAT | O_EXCL`), then replace it with the content (see [Writing files](#writing-files)) only while it is still empty. If the name exists, or another writer has written into the placeholder in the meantime, the next suffix is tried and the other file is left alone. Hard links are not used, because their behaviour in sync providers such as iCloud Drive is unverified and they fail across volumes. After 1000 taken candidates the creation fails.

**Explicit renames and moves** never add suffixes: moving onto an existing name fails with `name_taken`. Existence is checked as for collisions, so a name that differs from another file's name only in case or normalisation is taken. The one exception is the note's own name: renaming a note to a spelling that differs only in case or normalisation (`acme.md` → `Acme.md`) is allowed. The file itself is renamed, never copied, so its content, dates and identity for sync providers are unchanged. Where the file system reports such a rename as an existing name, the rename goes through a temporary `.eminor-<random>.tmp` name in the same folder; an interrupted rename leaves the note under that hidden name, and no text is lost. A missing target folder is created.

## Writing files

- Content is written to a temporary file on the same volume but outside the notes root (`FileManager`'s `.itemReplacementDirectory`), then atomically renamed over the target. Partially written content never appears under a note's name. Where the platform can only offer a replacement directory inside the root (Linux, when the system temporary directory is on another volume), the temporary file is written next to the target instead
- Temporary files are named `.eminor-<random>.tmp`: dot-prefixed and not `.md`, so scanners skip them. They are removed after the write, also when it fails
- A new file appears first as an empty placeholder (see [Collisions](#filenames)), so an empty note can be visible for a moment. A create interrupted between the two steps (a crash, a forced quit) leaves an empty note behind; no text is ever lost
- Our tools never follow a symbolic link inside the root: an operation on a path whose folder is reached through a symbolic link fails with `invalid_argument`, and a note file that is a symbolic link is treated as missing (`not_found`)
- Before replacing a file, the writer compares its current content on disk with the content it last read or wrote. Reading, comparing and replacing happen inside one coordinated write where the platform has file coordination. If the contents differ, or the file is gone, the write is not performed and the caller handles a conflict (see [sync-and-conflicts.md](sync-and-conflicts.md))
- The file's mtime is left to the file system

## Trash

- Deleting a note moves it to `<root>/.trash/<folder>/<filename>`, keeping its relative path
- If that name already exists in the trash, the suffix rules from [Filenames](#filenames) apply, checked case-insensitively and after NFC normalisation; the original extension spelling is kept (`Acme.MD` → `Acme-2.MD`)
- Nothing is purged automatically

## Conflict notes

When another version of a note must be kept (see [sync-and-conflicts.md](sync-and-conflicts.md)), it is saved next to the original as `<stem> (conflict YYYY-MM-DD HH-MM).md`, where the stem is the original's filename stem with a **new** `id`, the original `created`, and an extra unknown key `conflict-of: <original id>`.

Details:

- The name uses the stem of the original's filename (not a fresh slug), shortened at a character boundary so the whole name fits 255 UTF-8 bytes. When the name is taken, ` 2`, ` 3`, … go inside the parentheses: `<stem> (conflict YYYY-MM-DD HH-MM 2).md`
- `conflict-of` replaces a `conflict-of` already present, so a conflict of a conflict note names its direct original. It is empty when the original has no `id`
- A conflict note has no `pinned` entry, whatever its value in the original (`false` and empty entries included), so a copy never competes with the original for the top of the switcher. The original keeps its own
- A disk version that is not UTF-8 or has invalid frontmatter is copied byte for byte, without the added keys

A note is a conflict note when its frontmatter is valid and has a key named exactly `conflict-of`. The value is not interpreted, so a conflict note whose original was deleted or renamed is still one.

## Versioning

- This is format version 1. Files carry no version marker; absence means v1
- Additive changes (new optional known keys) keep version 1
- An incompatible change would introduce a `format: 2` key, and v1 readers must treat such files as read-only
