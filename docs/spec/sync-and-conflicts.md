# Sync and conflicts — v1

Status: **Draft**. How E Minor behaves when files change underneath it. E Minor does not sync anything itself: iCloud Drive (or git, Dropbox, …) moves the files, and E Minor reacts to what appears on disk.

**Guiding rule: never lose text.** When in doubt, keep both versions.

## Sources of change

| Source | Example |
|---|---|
| iCloud | An edit made on the iPhone is downloaded |
| Another app | The note is edited in Obsidian or a text editor on the Mac |
| The CLI | `eminor note append` while the app is open |
| Another device offline | The same note edited on two devices without a connection |

## Watching

- The app watches the notes root recursively (FSEvents) and updates the index for created, changed, moved and deleted files
- The open note is also registered as an `NSFilePresenter`, so iCloud and other coordinated writers notify the app directly
- The CLI does not watch; it reads the current state on every command
- A notes folder on a network volume (SMB, NFS) is not watched, because FSEvents does not see other machines' writes there. The same holds when the watcher cannot start. For such a folder the switcher rescans the folder each time it opens (D44)
- Events are batched. Changes to files that are not notes (temporary files, dot-prefixed names, `.trash`) are ignored. A folder created, renamed or removed, a burst of more than 100 changed notes, or lost events make the app rescan the folder once; otherwise it re-reads only the changed files, applying created ones before removed ones so a rename keeps its `id`
- The app's own saves also produce events; they find the disk equal to what was saved and change nothing
- When the notes folder itself disappears or becomes unreadable, the index and the open note stay as they are (the note is not reported as deleted); the folder is scanned again when it reappears

## Files not yet downloaded

With "Optimize Mac Storage", iCloud can keep a file in the cloud only.

- The index lists such a note using its filename as the title and asks iCloud to download it (`startDownloadingUbiquitousItem`)
- Title, tags and dates fill in when the download completes
- Opening such a note shows a "Downloading…" placeholder in the editor
- Scanning never blocks waiting for the network
- Known gap until download state is checked: the CLI reads every note on each command, so an evicted note is downloaded and the command waits for it (see [decisions.md](../decisions.md#d30-note-commands-scan-the-whole-folder))

## External change to the open note

Before each save, whenever a change notification arrives, when the panel is shown or becomes key, and when a note is opened, the app compares the file on disk with the content it last loaded or saved.

| Editor state | Disk changed? | Action |
|---|---|---|
| no unsaved edits | yes | Reload silently. Cursor position kept where possible. A file that is too large or not valid UTF-8 shows the matching placeholder; the next check that reads the file cleanly (an external tool may have been midway through writing it) shows the note again |
| unsaved edits | yes | Keep the editor text and save it. Save the disk version as a conflict note (see [file-format.md](file-format.md#conflict-notes)). Show a banner linking to it |
| any | file deleted | Keep the text in the editor and show a banner: "This note was deleted elsewhere. Your text is kept here." with a "Save as New Note" button. A note without unsaved edits whose file reappears at the same path is reloaded and the banner goes away |
| any | file moved or renamed (same `id`) | Follow it silently |

Order of a conflict save: the disk version is written as a conflict note first, then the editor text is saved over the version just copied. If the file changed again in between, the copy stays, the text stays unsaved and is saved on the next edit or when leaving, with another conflict note.

The banner of a note deleted elsewhere stays while the note is shown, until it is saved as a new note or reloaded because its file reappeared. Leaving such a note writes it as a new note only if it has unsaved edits; without unsaved edits it is simply closed. Moving it to the trash (`⌃X`) writes its text as a new note and trashes that file, so the text stays recoverable.

## iCloud conflict versions

When the same file was changed on two devices, iCloud keeps one version as current and reports the others as unresolved conflict versions (`NSFileVersion`).

- Each unresolved version is saved as a conflict note next to the original
- The versions are then marked resolved so iCloud stops reporting them
- The original keeps whatever iCloud chose as current

## CLI and app writing at the same time

Both use the same `FolderStore` rules:

- creating files is atomic, so the same filename cannot be claimed twice
- every content write compares the disk content with the content last read or written; on a mismatch the CLI fails with `conflict` and the user retries, and on a deleted file with `not_found` (exit codes as in [cli.md](cli.md#exit-codes)), while the app applies the table above

## Conflict notes

- Named `<stem> (conflict YYYY-MM-DD HH-MM).md`, with a new `id` and `conflict-of: <original id>` in frontmatter
- Listed by `eminor doctor` and shown with a badge in the switcher
- Resolving is manual: merge what you need and move the conflict note to trash

## Platforms without file coordination

On Linux, or with other sync tools, there is no `NSFileCoordinator` or `NSFileVersion`. The content comparison before writes still prevents silent overwrites; tool-specific conflict files (for example Dropbox's "conflicted copy") simply appear as additional notes.
