# Decision log

Each entry records what was decided, why, and what was rejected. New decisions are appended; superseded ones are marked, not deleted.

## D1. Storage is a folder of plain markdown files

- **Decision:** one `.md` file per note in a user-chosen folder. iCloud Drive is suggested for sync
- **Why:** any app and device can read the notes; git and Obsidian become "just another folder"; no lock-in
- **Rejected:**
  - Apple Notes: no public API (AppleScript only, slow), stores HTML so markdown does not survive a round trip, no reliable change notifications
  - SwiftData/CloudKit: needs our own iOS app to read the notes, data is opaque to other tools

## D2. User-picked folder instead of an app-owned iCloud container

- **Decision:** the user picks any folder, typically `iCloud Drive/Notes`
- **Why:** no paid developer account or iCloud entitlement needed; every iOS app can see the folder; the same mechanism covers Obsidian vaults and git repositories
- **Rejected:** app-owned ubiquity container (`iCloud.app.eminor`): entitlement, paid account, extra setup to surface in the Files app

## D3. Personal distribution, no sandbox

- **Decision:** locally signed app for personal use
- **Why:** no paid account, no sandbox constraints on folders and sockets
- **Consequence:** moving to the App Store later requires sandboxing, security-scoped bookmarks for the notes folder and a different socket location
- **Superseded in part:** "for personal use" by D63; releases are public downloads, still signed ad hoc and not notarized

## D4. Identity is a UUIDv7 in frontmatter

- **Decision:** `id` frontmatter key holds a UUIDv7 (any UUID is accepted on read, see D21); the filename is a human-readable slug
- **Why:** filenames stay readable in Finder and the iOS Files app; notes can be renamed and moved without breaking references; v7 sorts by creation time
- **Rejected:** UUID as filename (unreadable on iOS), filename as identity (renames break references)

## D5. Note refs use the UUID suffix, not prefix

- **Decision:** short IDs are the last 8 hex chars; refs match a unique suffix (≥4 chars)
- **Why:** a UUIDv7 starts with a millisecond timestamp, so notes created within ~50 days share their first 4 hex chars and notes from the same minute share the first 8. The tail is random

## D6. Filenames are fixed at creation

- **Decision:** slug of the title at creation time, never renamed automatically. `eminor note mv` renames explicitly
- **Why:** automatic renames on title edits cause sync churn and break links from other apps

## D7. Never rewrite a file only because it was read

- **Decision:** files without an `id`, or with outdated metadata, are only updated when our tools save them for another reason (or by `eminor doctor --fix`)
- **Why:** silently rewriting files that another device may be editing creates iCloud conflict copies

## D8. Frontmatter hidden in the editor

- **Decision:** the editor shows only the body; tags are edited through the switcher or the CLI; `id` and dates are managed automatically
- **Rejected:** dimmed editable YAML (easy to corrupt `id` and dates), collapsible header (more UI for little gain)

## D9. Restricted YAML subset, no YAML library

- **Decision:** parse flat `key: scalar` and string lists only; preserve everything else verbatim
- **Why:** covers Obsidian-style metadata, avoids a dependency, guarantees byte-exact round trips of keys we do not understand

## D10. Native editor: NSTextView (TextKit 2) plus own styler

- **Decision:** the markdown source stays the text; `MarkdownStyler` (in `EMinorCore`, using `swift-markdown`) produces style spans that the app maps to fonts and colours. Markers are dimmed, not hidden
- **Rejected:**
  - SwiftUI `TextEditor` with `AttributedString`: built for rich text, restyling markdown as you type fights the cursor
  - `WKWebView` with CodeMirror: not native, JS bundle and bridge to maintain
  - Hidden markers (Obsidian live preview): complex cursor behaviour, a project of its own

## D11. Hybrid CLI

- **Decision:** data commands go through `EMinorCore` directly on the folder; UI commands go to the app over a Unix socket
- **Why:** automation works without the app running (and later on Linux); the app must handle external changes anyway because of iCloud, so direct writes add no new problem
- **Rejected:** routing everything through the app (agterm-style): requires the app to be running, CLI useless off macOS

## D12. Control protocol: one JSON request per connection over a Unix socket

- **Decision:** newline-terminated JSON request, one response, close. Modelled after agterm
- **Why:** trivial to implement in any language, easy to debug with `nc -U`, no long-lived connection state

## D13. Global hotkey via Carbon `RegisterEventHotKey`, default `⌃⌥N`

- **Decision:** no dependency; the shortcut is configured in `config.json`
- **Why:** `⌥⌘N` is Finder's "New Smart Folder" and a global hotkey would take it over everywhere
- **Rejected:** `KeyboardShortcuts` package. The Settings window gets its own small shortcut recorder instead (see D17)

## D14. Never lose text

- **Decision:** when an external change collides with unsaved edits, or iCloud reports conflict versions, the other version is saved as a sibling conflict note
- **Why:** a duplicate note is an annoyance; a lost note is a bug

## D15. Delete moves to `.trash/`

- **Decision:** `rm` and `⌘⌫` move the note to `<root>/.trash/`
- **Why:** the CLI makes bulk changes easy; mistakes must be recoverable
- **Superseded in part:** the `⌘⌫` shortcut by D55 (`⌃X`)

## D16. Name: E Minor

- **Decision:** display name "E Minor", CLI `eminor`, bundle ID `app.eminor.EMinor`, domain `eminor.app`
- **Why:** "minor notes" pun; exact-match `.app` domain was available
- **Rejected:** Fermata, Segno, Clefnote, Bagatelle, Perch, Aside, Tack, Floatmark

## D17. Settings live in one JSON file; the Settings window edits it

- **Decision:** `~/.config/eminor/config.json` is the only store for user settings. The app has a standard Settings window (`⌘,`) that reads and writes this file and reloads it live. UI state (panel frame, last note) stays in `UserDefaults`
- **Why:** the CLI, scripts and dotfiles can manage settings; one source of truth; works on Linux
- **Rejected:** `UserDefaults` for settings (invisible to the CLI on Linux, two sources of truth), config file without a Settings window (not what Mac users expect)

## D18. Environment variables and flags apply to the CLI only

- **Decision:** `EMINOR_DIR`, `EMINOR_SOCKET`, `--dir`, `--socket` override settings for one CLI invocation and never affect the app. `XDG_CONFIG_HOME` is not honoured
- **Why:** apps launched from Finder or at login do not receive shell environment variables; honouring them in some launches would make the app and the CLI silently disagree

## D19. Line-ending style is preserved

- **Decision:** unchanged frontmatter lines keep their original line breaks; added or rewritten lines, and a newly written body, use the file's style (taken from its first line break); new files use LF. Only LF and CRLF are line breaks
- **Trade-off:** editing the body of a file with mixed line endings rewrites all body line breaks in the file's style. Mixed files are rare, and tracking unchanged body lines would complicate the editor contract
- **Why:** normalising a CRLF file to LF on its first save changes every line, which is noise in git diffs and other tools
- **Rejected:** always writing LF

## D20. Frontmatter is edited in place

- **Decision:** entries keep their original text and position; only changed known keys are rewritten; missing known keys are inserted in canonical order; an unmodified note round-trips byte for byte
- **Why:** saving a note written by Obsidian or by hand must not reorder keys, reformat lists or move comments
- **Rejected:** regenerating the block with known keys first (simpler writer, noisy diffs)

## D21. Readers accept any UUID version as `id`

- **Decision:** our tools generate UUIDv7, but an `id` holding any valid UUID (any version, either case) is accepted as is
- **Why:** treating a v4 `id` written by another tool as invalid frontmatter would lock the note's metadata for no real benefit

## D22. Lenient reading of other tools' frontmatter

- **Decision:** readers accept Obsidian-style forms: comma- or space-separated scalar `tags`, relaxed timestamps (space or `T`, optional seconds, date only), property names with spaces and non-ASCII letters, trailing comments and YAML empty values (`""`, `~`, `null`, `[]`) on known keys, and duplicate tags. Empty known keys count as missing and are filled in place. Lenient values are kept verbatim until changed
- **Why:** strict parsing would mark many real-world notes invalid and lock their metadata

## D23. Every save sets `updated`

- **Decision:** any save by our tools, including tag-only changes, sets `updated`
- **Why:** the file's modification time changes on every save anyway, and effective `updated` is the later of the two, so skipping the frontmatter field would gain nothing

## D24. Character classes are per grapheme cluster

- **Decision:** tag validation and slug generation classify user-perceived characters (Swift `Character`), not Unicode scalars
- **Why:** scalar-based checks reject combining marks, which breaks decomposed Latin text and scripts such as Devanagari

## D25. Duplicate IDs stay with the original file

- **Decision:** the owner of a duplicated ID is the file with the earliest effective `created`, then the earliest file birth time, then the lowest path. An owner keeps its ID for the rest of the session while it carries it, also while its content cannot be read for a moment, even under a new name after a rename by another app when that name is refreshed or saved (it is recognised by its file); when it leaves the index or loses the ID, the ID is re-elected at once with the same order. A newly seen or saved path takes over the owner's entry and ID only when it is the same file as the owner (same volume and file number, recorded when the owner was indexed) and the owner's old path no longer names that file, as after a rename the index has not seen yet; a copy, or a file whose identity is unknown, never does
- **Why:** a Finder copy keeps the original's frontmatter and modification time, so it always ties on `created`, and path order alone lets `acme copy.md` win over `acme.md` (space sorts before `.`). The copy's birth time is the moment of copying, which is later than the original's. Immediate re-election keeps the ID with a renamed note whatever order the file system reports the old and new paths in, unless a copy carries the same ID: when the old path is dropped before the new one is seen, the copy takes the ID, so watchers apply added paths before removed ones
- **Trade-off:** birth times are per device under iCloud (a download sets them), so two devices can pick different owners until the duplicate is saved and gets a new ID. Where no birth time is available (Linux often reports none) or it no longer tells the original apart (another editor that saves by writing a new file and renaming it over the original resets the original's birth time to after the copy's), the tie falls to path order, and a copy such as `acme copy.md` or `acme-copy.md` keeps the ID over `acme.md`. The copy's ID is still unique once one of the two is saved, and no text is lost. A rename that the file system reports as another file (the note was also rewritten through a new file, a provider that recreates files, a platform without file numbers) falls back to re-election once the old path is gone, and a save of the renamed note before then gives it a new ID. A note that cannot be read when it is first listed has no known ID, and a full scan does not recognise a renamed owner that cannot be read under its new name, so in both cases a readable copy takes the ID for that session (likely with iCloud files not yet downloaded, which keep their `id` only once they were read in the session; see D69)
- **Rejected:** path order as the only tie-break (the copy wins about as often as the original); keeping a removed owner's ID unassigned until the next scan (a renamed note would lose its ID to a copy); handing the ID to any newly seen carrier while the owner's old path is gone (a copy refreshed or saved before the renamed original takes the ID, as after a folder rename); comparing birth times instead of file numbers to recognise a rename (a copy can share them, and a download resets them); preferring a filename without a copy-style suffix (Finder's suffix is localised and other tools use their own, so any list of suffixes is a guess)

## D26. Settings v1 scope

- **Decision:** v1 has no setting for the folder new notes go to (they go to the root), no panel transparency, and does not offer to move notes when `notesDir` changes. It adds `editorFont` (`"monospaced"` or `"proportional"`, default `"monospaced"`)
- **Why:** a new-note folder only matters for scripted placement, which `eminor note new --folder` already covers. Moving notes between folders, possibly between iCloud Drive and a local folder, is a bulk file operation with its own failure modes (partial moves, conflicts, sync in flight) and deserves its own design. Transparency hurts the readability of a panel that floats over other apps. The editor font is a matter of taste that users of markdown editors expect to choose, and it costs one picker
- **Rejected:** `newNoteFolder` (for example `inbox/`), moving notes on a folder change, a transparency setting. Moving notes and transparency are listed under "Later" in [vision.md](vision.md)
- **Superseded in part:** the transparency non-goal by D50 (`inactiveOpacity`)
- **Extended:** `editorFont` also takes a font family name (D51; replaced by `textFont` and `codeFont`, D81)

## D27. New names are claimed with a placeholder; temporary files stay hidden

- **Decision:** a new file is claimed by creating an empty placeholder exclusively (`O_CREAT | O_EXCL`) inside one coordinated write and filling it with an atomic replace only while it is still empty. Content is written to a temporary file in the replacement directory `FileManager` offers, outside the notes root; where that directory would be inside the root (Linux, with the system temporary folder on another volume), the temporary file goes next to the target. A rename that only changes case or normalisation, on a volume that reports it as an existing name, goes through a temporary name in the same folder. Every temporary name is `.eminor-<random>.tmp`
- **Why:** hard links are the usual way to claim a name without an empty file, but their behaviour in File Provider domains such as iCloud Drive is unverified and they fail across volumes. Writing first and renaming into place cannot claim a name, because a rename replaces an existing file. Hidden, non-`.md` temporary names keep scanners, our own and other tools', from taking a leftover for a note
- **Trade-off:** an empty note can be visible for a moment while it is created; a create interrupted between the two steps (a crash, a forced quit) leaves an empty note, and an interrupted case-only rename leaves the note under its hidden temporary name. No text is lost in either case, and `eminor doctor` is the place to report both
- **Rejected:** `link()`-based claiming (unverified in sync providers, fails across volumes); write then rename (replaces another writer's file)

## D28. Search matches every word, folded in the core

- **Decision:** a search query with several words matches notes that contain every word, in any order, each in the title or the body. Text is folded by `EMinorCore` itself: lowercasing, canonical decomposition, removal of the combining diacritical mark blocks, then recomposition. There is no compatibility folding, and letters without a decomposition (`ø`, `đ`, `ß`) stay distinct
- **Why:** all-words matching is what users expect from note search (Raycast Notes, Obsidian) and narrows results as words are added. `String.folding(options:locale:)` is unverified in swift-corelibs-foundation, and the core must behave the same on Linux; canonical decomposition is already used through its sibling `precomposedStringWithCanonicalMapping`. Recomposing keeps Hangul syllables and voiced kana whole, so folding never merges distinct letters of scripts without accents
- **Trade-off:** `o` does not find `ø`, `ss` does not find `ß`, and `fi` does not find the `ﬁ` ligature
- **Rejected:** matching the query as one phrase (word order and spacing would matter); any-word matching (results grow as words are added); `folding(options:locale:)` (unverified on Linux, locale-dependent)

## D29. Tag filters include nested tags

- **Decision:** a tag filter (`--tag work`, `#work` in a search query) matches the tag itself and every tag nested under it (`work/clients`, `work/clients/acme`), compared as tags are (case-insensitive, canonical equivalence, no accent folding). `work` does not match `workshop` or `work-life`
- **Why:** `/` expresses hierarchy, as in Obsidian, where searching a parent tag finds its children; filtering by a parent tag that misses its children would surprise those users
- **Rejected:** exact tag matching only (a parent tag would be useless as a filter); accent folding for tags (tags are identifiers, and `#cafe` and `#café` are different tags)

## D30. Note commands scan the whole folder

- **Decision:** every CLI note command except `eminor note new` scans the whole notes root before it runs
- **Why:** ID-suffix refs, `note list`, `search` and the duplicate-ID decision in a save all need the index; a partial index would make a save hand out wrong IDs. `note new` needs none of it: creating a note assigns a fresh `id` and checks names on disk, so quick capture never reads the folder
- **Cost:** every note file is read, each through one coordinated read, on every command. In an iCloud Drive folder with "Optimize Mac Storage", reading an evicted note downloads it, so a command can wait on the network and end up downloading the folder, against "scanning never blocks waiting for the network" in [sync-and-conflicts.md](spec/sync-and-conflicts.md#files-not-yet-downloaded). Accepted for v1; the download wait is removed by D69, and an index cache remains the option if a real folder proves slow
- **Rejected:** resolving refs and listing from file names without reading the notes (suffix refs and duplicate IDs need the frontmatter of every note)

## D31. Coordination options of the CLI's file access

- **Decision:** on Apple platforms the CLI coordinates reads with `.withoutChanges`, content writes with `.forMerging`, and moves with `.forMoving` on the source and no options on the destination
- **Why:** reads happen for every note on every scan and must not make other apps save their open documents; a plain coordinated read asks every file presenter to save first. The write is the moment the store compares the disk content with what it read, so that is when presenters must flush: an editor's unsaved changes reach the disk first, the comparison sees them, and the CLI reports `conflict` for the user to retry instead of writing over text that would then come back as a conflict note. The store never replaces a move's destination, and for a rename that changes only case the destination is the note itself, so `.forReplacing` would tell its presenters it is being deleted
- **Trade-off:** a read can miss unsaved text in another app; harmless, since nothing is written from a read
- **Rejected:** plain coordinated reads (every `note list` or `search` would make the app and editors save every open note); `.forReplacing` on the move destination

## D32. Control protocol v1 scope

- **Decision:** v1 has `ping`, `panel.show`, `panel.hide`, `panel.toggle` and `note.open`. There is no `note.new` and no event feed. `eminor note new --open` creates the note through the core, then sends `note.open` with its full `id`
- **Why:** creating a note is a file operation the core already does for the CLI and the app alike; a protocol command would duplicate it and make the app the only place that can create notes through a socket. An event feed has no consumer yet and stays under "Later" in [vision.md](vision.md)
- **Rejected:** `note.new` in the protocol; `events.read` or a streaming subscription in v1

## D33. The socket transport lives in `EMinorCoreApple` on POSIX sockets

- **Decision:** `ControlServer` and `ControlClient` are in `EMinorCoreApple`, built on POSIX sockets with Dispatch sources at the edge. The app supplies only a `ControlHandling` implementation. This supersedes the placement in the first architecture draft (client in `EMinorCLIKit`, server in the app)
- **Why:** `NWListener` with a Unix endpoint does not expose the peer's credentials, so the spec's `getpeereid` check would be impossible. A transport in a library target is testable with SwiftPM, and the server's startup check reuses the client
- **Rejected:** Network.framework; a server inside the app target (untestable without the app)

## D34. `app_error` is separate from `app_unreachable`, and only the default path launches the app

- **Decision:** `app_unreachable` (exit 3) means the app could not be reached, did not start, or did not answer in time. `app_error` (exit 1) means the app answered with something the CLI cannot use: a version mismatch, an internal error, a malformed reply. The CLI launches the app only when the socket is on the default path
- **Why:** scripts retry or start the app on exit 3 and report a bug on exit 1; one code would hide the difference. The app always listens on the default path, so launching it for an overridden path would start an app that cannot answer there
- **Rejected:** a single `app_unreachable` for every failure; launching the app for any socket path

## D35. App logic lives in `EMinorAppCore`

- **Decision:** the editor session, the control handler, the menu model, the hotkey mapping, the toggle rule and the notes folder setup are in `EMinorAppCore`, a macOS-only SwiftPM library. The app target is a thin shell that draws views, forwards events and owns every user-facing string
- **Why:** the logic that decides what the app does (saving, conflicts, leaving a note) is the part that must never lose text, and an Xcode app target cannot be unit tested with `swift test`. The library returns typed values (warning kinds, shortcuts) and the app turns them into `String(localized:)` text
- **Rejected:** logic in the app target (untestable without launching the app); user-facing strings in the library (the library would depend on the app's localisation)

## D36. The editor refuses notes over 1 MiB

- **Decision:** the editor does not open a note larger than 1 MiB. The panel shows a message with "Show in Finder"; `note.open` on such a note succeeds. The CLI has no limit. The limit is checked before the bytes are read (`StoreError.tooLarge`)
- **Why:** TextKit with full re-parse and restyle after each edit is built for notes of a few hundred KB; a multi-MB note would freeze typing. Refusing is safer than a slow editor, and the file stays editable from the CLI or another app
- **Rejected:** the earlier proposal of 5 MB (typing latency was not measured at that size); opening large notes read-only (a second editor mode for a rare case)

## D37. Hotkey key codes come from the keyboard layout; Option-only shortcuts are refused

- **Decision:** refines D13. A letter or digit in a shortcut is mapped to the key that types it in the current ASCII-capable layout, falling back to the ANSI position, and the registration is redone when the input source changes. A shortcut whose only modifiers are Option or Option+Shift shows a specific warning, because macOS 15 and later refuse to register it
- **Why:** key codes are physical positions, so on QWERTZ the ANSI `Z` code types `y`, and `ctrl+opt+z` would sit on the wrong key. The refusal is the system's, so the app explains it instead of reporting a generic failure
- **Rejected:** fixed ANSI key codes (wrong key on other layouts)

## D38. SwiftUI `App` with `MenuBarExtra`, AppKit panel and editor, control server first

- **Decision:** `@main` is a SwiftUI `App` with `MenuBarExtra(isInserted:)`; the panel and the editor are AppKit and handle their own key equivalents. The control server starts before anything is shown, and the status item is inserted only after it started
- **Why:** the `MenuBarExtra` needs a SwiftUI `App`; the Settings window is app-owned AppKit hosting SwiftUI (D46), so it does not need it. A menu-bar app is not active while the panel takes typing, so `NSApp.mainMenu` shortcuts do not fire. Starting the server first makes a second instance quit before it shows a menu-bar item, and answers the CLI's launch-and-retry even while a large folder is still being scanned
- **Rejected:** a pure AppKit entry point (the menu bar item would need a hand-written status item); relying on the main menu for panel shortcuts

## D39. A new note's file is created after its first line; only session-created notes are removed when empty

- **Decision:** refines D6 for the editor. A new note exists in memory until its body has a line break after a non-empty first line, or until it is left, the panel hides or the app quits; then the file is created and named after that line. On leaving, a note created in the current session whose text is empty is removed, through a coordinated write that merges (not deletes); an existing note emptied by the user is saved empty and kept
- **Why:** the filename is fixed at creation (D6), so it must come from a finished first line, not from the first keystroke. Removing only unchanged session-created notes can never delete user data, and `discardIfEmpty` removes a file only while its bytes still equal what the session wrote
- **Trade-off:** presenters are told of a merge, not a deletion (`.forDeleting`); acceptable for a note created minutes ago in this app, to be revisited in the sync slice
- **Rejected:** creating the file at the first keystroke (a filename from one letter); removing any empty note (could delete a note the user emptied on purpose)

## D40. Editor styling runs off the main actor, one parse at a time

- **Decision:** each restyle parses the whole body in a non-main-actor function. One parse is in flight; keystrokes during it coalesce into one pending text, and every finished parse is delivered with the generation of its text (amended below). A note that is loaded or reloaded is styled synchronously. Attributes are written only for runs whose stored style key changed
- **Why:** a full parse of a note near the 1 MiB limit (D36) is too slow to run per keystroke on the main actor, and coalescing keeps typing responsive while styling catches up at the next pause. Writing attributes only where they changed avoids re-attributing the whole text on every keystroke
- **Deep nesting:** parsing and span collection run on a thread with a 256 MiB stack (a pthread whose creation is checked; on failure the note is returned unstyled instead of parsing on a small stack). The stack is a fixed ceiling: probing in a debug build, 100k nested quotes survive and 250k kill the process, while 1M brackets, 1M list levels and 20k-long delimiter runs do not overflow. A linear pre-parse pass therefore counts the block containers (quote and list markers) opened at the start of each line, and a body with a line above 20,000 (five times below the measured safe depth) is returned unstyled without parsing. Ordinary notes never come near it. A lexical inline nesting limit was tried and removed: it left ordinary notes (paths, `snake_case`, code, thematic breaks) unstyled and could be bypassed by container and fence edge cases
- **Accepted:** parse time is superlinear on some crafted inputs (20k-long `*` runs take minutes, 100k nested quotes seconds), and the synchronous load and click paths block the main actor for it. Synchronous styling on load keeps notes from flashing unstyled; a size cutoff or cancellable parse is not added because only deliberately crafted input of hundreds of KB triggers it and a cutoff would leave large ordinary notes unstyled. Revisit if measurements on real notes show a freeze
- **Amended (visual editor):** a finished parse is delivered even when newer text already waits, tagged with its generation. The receiver (`VisualModel`) accepts a parse older than its text and moves its hidden ranges and style runs through the edits made since, leaving what an edit touched as the storage has it, so under continuous typing the display lags by at most one parse instead of never updating. A restyle for a font or theme change carries a request token of its own and supersedes the parses in flight, which finish without being delivered. A parse older than the model's base, than the last whole-text replacement or than a synchronous styling is rejected. Synchronous styling on the main actor stays limited to a note that is loaded or reloaded and to explicit user actions (a click, and copy over a range an edit touched); an edit never causes one
- **Rejected:** a synchronous restyle per keystroke (typing lag in large notes); a lexical nesting limit; a parse per keystroke (unbounded queue of stale work); incremental parsing (complexity without measurements showing a need)

## D41. `⌘`-click opens `http`, `https`, `mailto` and relative note links only

- **Decision:** a link whose URL scheme is `http`, `https` or `mailto` (case-insensitive) opens in its default app. A relative path ending in `.md` that resolves inside the notes folder opens that note in the panel through the normal leave and save flow; a leading `/` is relative to the notes root. Everything else, including every other scheme, is ignored, and a missing note beeps
- **Why:** notes link to each other by relative path, so those links must stay inside the app and never lose unsaved text. The link text hides its destination, and with synced or shared notes a click on `smb:`, `vnc:`, `ssh:`, `applescript:`, `x-apple.*:`, `tel:` or `file:` could mount a share, launch another app or open local content, so only an allowlist of schemes opens
- **Bare URLs:** `swift-markdown` does not parse bare `https://…` or `www.…` URLs as links, so they were neither styled nor clickable at first; only `[text](url)` and `<url>` links were
- **Superseded in part:** the bare URL bullet by D66, which detects bare links itself
- **Rejected:** opening relative paths in other apps; a denylist of schemes (`file:` only, then any other scheme)

## D42. The committed `Package.resolved` is the single source of dependency versions

- **Decision:** `swift-markdown` is required `from:` a release, and the committed `Package.resolved` pins exact versions. `make project` copies it into the generated Xcode project so `xcodebuild` builds against the same versions. `make app` passes `-onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution` to `xcodebuild`, which then fails instead of re-resolving when the copied file does not match the package graph (checked: a tampered copy is rejected). Resolved: `swift-markdown` 0.9.0 and `swift-cmark` 0.9.0, both by version, so no revision pin is needed
- **Why:** the app and the CLI must not parse markdown with different library versions, since the styler depends on the parser's source positions
- **Rejected:** exact version requirements in `Package.swift` (hard to update); letting Xcode resolve on its own (versions can drift from the package build)

## D43. The switcher matches subsequences and ranks by score, then `updated`, then path

- **Decision:** each text word of the query must match the note's title or its folder path as a subsequence. A score rewards consecutive characters and characters at word starts, and a title match beats an equal folder match. Ties go to the newest effective `updated`, then to the path. Candidates are folded once per index refresh and ranking runs synchronously on the main actor
- **Why:** subsequence matching finds notes from abbreviations (`mtng`), which is what a quick switcher is for. Ranking over pre-folded candidates is fast enough for thousands of notes, and a synchronous result means `↵` always acts on the results of the query on screen
- **Rejected:** word substrings (no abbreviations); matching body text (`eminor search` covers it); a fuzzy-matching package (dependencies are limited); ranking off the main actor without a measured need, since `↵` could act on stale results

## D44. The switcher rescans the folder when it opens, one scan at a time

- **Superseded in part:** by D57, except as the fallback for a folder that is not watched
- **Decision:** until FSEvents arrive in the sync slice, opening the switcher shows the last list at once and starts a rescan; the list updates when it finishes. At most one rescan runs at a time
- **Why:** without watching, the index would miss notes written by the CLI or other apps
- **Cost:** every note is read once per opening, and opening or saving a note waits while a scan holds the store, as in D30. Fallback if measured slow: re-read only files whose size or modification time changed
- **Rejected:** a list that misses notes written by the CLI or other apps

## D45. The config file is watched with kqueue on a set of paths; reloads are debounced

- **Decision:** `ConfigWatcher` opens kqueue (`DispatchSource` file system) sources on the nearest existing directory of `~/.config/eminor`, `~/.config` and `~`, on the file itself, on a symbolic link's target directory, and on `~/.config` as well when `~/.config/eminor` is itself a link. Every event rebuilds the set and yields to the app, which reloads 250 ms after the last event, timed by an injected clock
- **Why:** watching directories catches atomic replacement (a new inode) and lets the set fall back to the parent when a directory is deleted or renamed; watching the file catches in-place writes; the fallback directories catch the folder being created later. Editors pass through valid but misleading states while saving (an in-place writer truncates first, vim and emacs rename the original away, a dotfiles link dangles during a checkout); an empty or missing file means "no `notesDir`", and acting on it would close and reopen the notes folder
- **Rejected:** FSEvents (coarser, latency, path-based rather than inode-based); polling; reloading on every event (acts on transient states)

## D46. The Settings window is an app-owned floating `NSWindow` with toolbar tabs hosting SwiftUI

- **Decision:** an `NSWindow` owned by the app with an `NSTabViewController` in toolbar style, one SwiftUI view per tab, floating at the panel's level (which follows `alwaysOnTop`, see D50). The app stays an accessory app throughout: no Dock icon, not in `⌘⇥`. Closing the window deactivates the app first when it was active and the window was key, so the app you came from is frontmost again, and a visible panel becomes key after that
- **Why:** a SwiftUI `Settings` scene can only be opened from SwiftUI (`SettingsLink`, `openSettings`); the AppKit panel's `⌘,` has no supported way to reach it, and an accessory app needs explicit activation anyway. The toolbar tab layout is the native settings look. Floating at the panel's level keeps the always-on-top panel from covering the window
- **Rejected:** a SwiftUI `Settings` scene (unreachable from the panel); switching the activation policy to `.regular` while the window is open (Dock icon and `⌘⇥` entry appear)

## D47. A live `notesDir` change that cannot be applied stays pending and is never written back

- **Decision:** when the open note cannot be saved, a `notesDir` change from the file keeps the old folder open, shows a notice in the panel, and is retried after the next successful save of the open note. `config.json` is never rewritten to match the open folder. Any folder switch (a choice in the window, a later `notesDir` change, a successful retry) clears a pending one. Comparison is against the last file read, not against the applied state, so a failed write or a deferred switch does not make the next reload undo or repeat anything
- **Why:** the user's file is the source of truth and must not be rewritten behind their back; closing a folder with unsaved text would lose it (never lose text). Retrying on save needs no timer and no new state in the file
- **Rejected:** writing the old folder back to the file (overrides the user's edit); dropping the change (silently ignores it); retrying on a timer

## D48. The CLI is built by an Xcode tool target into `Contents/Helpers` and linked by the app

- **Decision:** `EMinor.app/Contents/Helpers/eminor` is built by an Xcode command-line tool target `EMinorCLITool` (`PRODUCT_NAME: eminor`, `PRODUCT_MODULE_NAME: EMinorCLITool`) that compiles `Sources/eminor/main.swift` against an `EMinorCLIKit` library product of the package, and is copied into the app with code signing on copy. "Tools ▸ Install Command-Line Tool…" links it at `~/.local/bin/eminor`. A CLI running from inside an app bundle launches that bundle (`open <bundle>`), not `open -b app.eminor.EMinor`. The link is replaced atomically (a temporary link `.eminor-<random>.tmp`, then `rename(2)` over the target). A link into an app bundle's helper is replaced without asking; any other file or link only after the user confirms the occupant that is still there; a directory never
- **Why:** on the default case-insensitive APFS volume `Contents/MacOS/eminor` is the app's own executable `Contents/MacOS/EMinor`, so the helper goes to `Contents/Helpers`. For the same reason neither the target nor its module is named `eminor`: Xcode's intermediates (`<Target>.build/`) and module (`<Module>.swiftmodule`) would collide with the app target's. Launching the containing bundle keeps the linked CLI and the app it starts the same build when several copies exist. A rename over the target never leaves `~/.local/bin/eminor` missing on failure; confirming a named occupant stops a replacement of something that changed after the question
- **Rejected:** a script phase running `swift build` (builds the dependencies a second time outside Xcode's dependency graph and conflicts with user script sandboxing); `Contents/MacOS/eminor` (name collision); a target named `eminor` (intermediates collision); always `open -b` (Launch Services may pick another copy); `FileManager.moveItem` for the replacement (fails on an existing destination)

## D49. Panel actions are a pop-up menu in the panel, not a main menu

- **Decision:** the panel's actions are listed in a native `NSMenu` that pops up from a "…" button in the panel's toolbar (a title bar accessory until D70) and opens with `⌘K`. It holds the panel's existing actions with their shortcuts shown. The app stays an accessory app and the panel stays non-activating. The panel still handles every shortcut itself (D38); the menu's shortcuts are shown for discovery and apply only while the menu is open. Unverified until the "Action menu" section of `docs/app-checklist.md` has been run: the menu taking keys without activating the app, and the panel staying key during tracking, were not spiked. If that fails, revisit this decision
- **Why:** a menu next to the Apple menu exists only for a regular, active app. The app would need a Dock icon and a `⌘⇥` entry while a window is open (rejected in D46), and the panel would have to take focus from the app you were in, which defeats the floating quick-notes panel. A native menu gives shortcut glyphs, type-to-select and VoiceOver without custom UI
- **Rejected:** switching the activation policy to `.regular` while the panel is open (Dock icon, `⌘⇥` entry, focus stolen); an activating panel; a filterable action list overlay like the switcher (custom focus handling and UI for five actions; can replace the menu later if the list grows)

## D50. Panel window options: always on top, inactive opacity, no scroll bars

- **Decision:** two additive settings, `alwaysOnTop` (boolean, default `true`) and `inactiveOpacity` (integer percent 20–100, default `100`), without a settings version bump: older builds keep unknown keys byte for byte. The opacity applies whenever the panel is not the key window, including while Settings is key, so moving the slider previews the result. "Reduce transparency" wins over the setting and keeps the panel opaque. `alwaysOnTop` off puts the panel at the normal window level, and the Settings window follows the panel's level so the panel never covers it. Scroll bars in the editor and the switcher are hidden unconditionally, not a setting
- **Supersedes:** the transparency non-goal in D26. Its readability concern is met by the 20% floor, by dimming only while the panel is not key, and by Reduce transparency forcing the panel opaque
- **Superseded in part:** hidden scroll bars as a non-setting by D53
- **Why:** an integer percent avoids the JSON reader's floating-point round trip and matches the slider; the 20% floor keeps a dimmed panel findable. "Not key" is reported directly by AppKit, unlike "another app is active", and it makes the effect visible from Settings. Hidden scroll bars are a look the app wants everywhere, so there is nothing to configure
- **Rejected:** a fractional opacity (round trip quirks); dimming only while another app is active (no live preview in Settings); a version bump (the keys are compatible additions); a separate preview channel from the slider to the panel (the config pipeline already delivers each step)

## D51. `editorFont` takes a font family name, one font for all editor text

- **Superseded in part:** by D81, which splits `editorFont` into `textFont` and `codeFont`

- **Decision:** `editorFont` accepts `"monospaced"`, `"proportional"` or any other non-empty string, which names a font family. A family applies to all editor text, code included; under `"proportional"` code stays in the system monospaced font. The Settings pop-up offers the two system fonts and the installed fixed-pitch families only. Neither the core nor the CLI checks whether a family is installed; the app falls back to the system monospaced font without a warning and never rewrites the setting. A family counts as installed only when its name matches an installed family exactly, case and whitespace included; the value is stored as written. A configured family that is not fixed-pitch stays listed in the pop-up so the selection is visible. No settings version bump: an older build reads a family name as an invalid value and uses the default with a warning, and keeps the value when writing
- **Extends:** the `editorFont` part of D26
- **Why:** one font keeps prose and code in the same metrics, which is what a monospaced notes editor wants. Listing only fixed-pitch families keeps the list short and code aligned; `"proportional"` stays so existing files keep working. Installed fonts differ per Mac and change over time, and the core must stay Linux-safe, so whether a font exists is decided by the app when it draws. Not rewriting the setting means a font that is missing for a while comes back by itself
- **Rejected:** a separate `codeFont` setting (a second picker for little gain); listing every installed family (hundreds of entries, most breaking code alignment); `NSFontPanel` (also chooses size and style, which clashes with `fontSize`); dropping `"proportional"` (an incompatible change for existing files); a warning for a missing font (the "(not installed)" entry in Settings explains it)

## D52. Code highlighting is a built-in, family-based lexer with one palette

- **Decision:** fenced code blocks whose info string names a known language are highlighted in `EMinorCore` by a byte-level tokenizer. Comment and string rules are shared per family (C-like, hash, JSON, SQL); keyword lists are per language. It adds the span kinds `codeKeyword`, `codeString`, `codeNumber` and `codeComment`, which the app colours from one built-in palette of system colours. Highlighting changes colour only. v1 covers Swift, Go, JavaScript, TypeScript, PHP, Python, shell, YAML, JSON and SQL
- **Why:** dependencies are limited to `swift-markdown` and `swift-argument-parser`, and the core must build on Linux. Strings, comments, numbers and keywords are most of what highlighting gives a reader of notes, and a table per language makes adding one cheap. Every delimiter is ASCII, so scanning bytes is safe in UTF-8. System colours adapt to dark mode and Increase Contrast without a theme. Bold keywords would widen glyphs in some monospaced families and break alignment. The span kinds leave room for selectable themes without changing the core
- **Rejected:** Highlightr (a new dependency, and JavaScriptCore is Apple-only); tree-sitter (a new dependency with C grammars per language); a tokenizer that ignores the language (misreads `#` in C-like code and `//` in shell); a hand-written lexer per language (more code for each language); selectable themes (several palettes to design and maintain, no need yet)

## D53. Scroll bars are a setting, hidden by default

- **Decision:** the boolean setting `hideScrollBars` (default `true`) controls the scroll bars in the editor and the switcher list. On, they are never shown. Off, they follow System Settings → Appearance → "Show scroll bars" (overlay scrollers while scrolling, or legacy scrollers with a mouse attached); the app never forces them to show. Scrolling works in both states. Additive change to settings v1, no version bump: older builds keep the unknown key byte for byte
- **Supersedes:** the "hidden unconditionally, not a setting" part of D50
- **Why:** some users want a position indicator on long notes. Off defers to the system instead of forcing bars, so the user's scroller preference stays in charge
- **Rejected:** a three-way enum with an "always" value (fights the system preference); an editor-only scope (the switcher list would look inconsistent)

## D54. Note info is a read-only overlay in the panel

_Superseded in part by D77: the shortcut is `⇧⌘I`._

- **Decision:** `⌘I` and the action menu's Note Info show the open note's metadata (folder, file, effective created and updated, tags, short ID, status) in an overlay over the editor, built like the switcher. Only one overlay is open at a time. It does not edit the note; tags are still edited in the switcher
- **Why:** the editor hides the frontmatter, so dates, tags and the ID the CLI takes were visible nowhere in the app. An overlay reuses the switcher's key handling in the non-activating panel and closes with `Esc` like it
- **Rejected:** an `NSPopover` from the title bar (keyboard focus in a non-activating panel is unreliable, and it would need its own `Esc` handling); a permanent status strip under the editor (takes space from every note to show data needed rarely); editing tags in the info (a second tag editor; can be added later)

## D55. Move to Trash is `⌃X`; `⌘⌫` edits text

- **Superseded in part:** by D61, which makes `⌃X` and the menu's Move to Trash act on the switcher's selection while the switcher is open
- **Decision:** the panel's Move to Trash shortcut is `⌃X`, taken by the panel before any view sees the key, so it works from the editor, the switcher and the note info alike. The editor no longer overrides `⌘⌫`: it deletes to the start of the line, as in every Mac text view
- **Supersedes:** the `⌘⌫` shortcut in D15 (trashing still moves the note to `.trash/`)
- **Why:** `⌘⌫` is a text-editing key everywhere on macOS, so trashing the whole note on it was surprising and easy to hit while editing. `⌃X` is not bound by the macOS text system and is the delete-item shortcut in Raycast, which the panel is modelled on
- **Rejected:** `⌘X` (Cut); `⇧⌘⌫` (Finder's Empty Trash); no shortcut at all (the menu is two steps for a common action)

## D56. Preview is a read-only mode in the panel, drawn natively; `openNotesIn` picks the opening mode

_Superseded in part by D76: new and empty notes no longer always open in Edit. Superseded in part by D77: the mode switch is `⇧⌘E`._

- **Decision:** the panel shows the open note in Edit or Preview; `⌘E` and the action menu's Preview switch between them. Preview renders the body without markers and draws lists, quotes, code blocks, rules and tables in the editor's font, size and colours, keeping line breaks as typed. It is read-only except for links (a plain click opens them) and task checkboxes (a click toggles them as an undoable edit). The setting `openNotesIn` (`"preview"` or `"edit"`, default `"preview"`) chooses the mode an existing note with text opens in; new notes, notes with an empty body and `eminor note new --open` always open in Edit. `note.open` gains an optional `mode` and the CLI `note open --edit | --preview`, both additive. The mode lasts while the note stays shown and is never stored. Rendering is split like styling (D10): `PreviewRenderer` in `EMinorCore` turns the `swift-markdown` tree into a platform-neutral document of display text, runs, block decorations and source ranges for links, checkboxes and blocks; the app draws it in a non-editable TextKit 2 `NSTextView`, with code backgrounds, quote bars and rules drawn by layout fragments and tables by a text attachment's view provider
- **Why:** long notes, tables and checklists read better without markers, and an existing note is opened to read at least as often as to write; new notes are for capture, so they open ready for typing. A setting lets someone who mostly appends keep Edit. A mode in the same pane keeps the panel small and keeps "no preview split" (vision). Native drawing reuses the editor's fonts, colours, code highlighting and accessibility, works with the panel's existing focus handling, adds no process and cannot make a network request. The renderer sits next to the styler in the core because both turn markdown into neutral structure without knowing how it is drawn, and a future iOS frontend can reuse both; its source ranges make checkbox toggling and keeping the reading position exact. Line breaks are kept as typed because notes are written line by line; hard-wrapped files from other editors look ragged, but no text changes meaning
- **Trade-off:** with the default, adding text to an existing note takes `⌘E` first, and the hotkey after a relaunch shows the last note in Preview
- **Rejected:** `WKWebView` with generated HTML (a second rendering stack and a web content process; raw HTML and remote images need sandboxing and request blocking to keep the no-network rule; keyboard focus in the non-activating panel unproven); hiding markers in the editor while read-only (tables stay pipes, hidden characters break selection and copy); a side-by-side split (halves a small panel); hiding markers while editing (D10); a global mode kept across notes and launches (the hotkey could land in a view that ignores typing); a mode remembered per note (invisible state that goes stale when notes move); `NSTextTable` for tables (switches the view to TextKit 1); a separate preview font (`editorFont: "proportional"` already gives a reading font in both modes); strict CommonMark line joining (turns line-by-line notes into run-on text); moving styling and rendering out of the core into `EMinorAppCore` (macOS-only, so a future iOS frontend could not reuse them; the core already knows nothing about drawing)

## D57. The notes root is watched with FSEvents; changes update the index, and an unwatched folder keeps D44

- **Superseded in part:** by D59, which no longer drops metadata-only events on notes
- **Decision:** `FolderWatcher` (`EMinorCoreApple`) runs one FSEvents stream per notes folder on the root's real path (`realpath`, so `/private/var/…` and the on-disk case match what FSEvents reports), with file-level events and `WatchRoot`, without `NoDefer`, latency 0.3 s. Events become a `FolderChange` (`EMinorCore`, Linux-safe): `.notes` with the paths of note files, or `.everything`. Non-note files and dot-prefixed names are ignored. Directory events count only when created, removed or renamed, and a folder event, `MustScanSubDirs`, dropped events, `RootChanged` or more than 100 note paths in a batch become `.everything`, one full scan. Events that only change extended attributes, Finder info or owner (iCloud sets these constantly) are dropped, and so are the creation events of the root itself when it existed at start. The watcher merges pending changes under a lock and signals a consumer, so a slow consumer loses nothing and nothing piles up. After the stream starts the watcher flushes it, so a change made right after `changes()` returns is not lost. `FolderStore.apply(_:)` checks the root first, then re-reads existing paths before gone ones (D25) and falls back to one scan when a refresh fails. `EditorSession` starts the watcher before its initial scan, applies every change, bumps `indexRevision` and runs the open-note check after every batch. A failed apply (the root is gone) keeps the index and skips the check, so the open note is not marked deleted. A watched switcher no longer rescans when it opens; it re-reads its list from the index when `indexRevision` changed while it was closed. A folder on a network volume, or one whose stream cannot start, is not watched and keeps D44. The open note's disk version is compared after every batch, so events need not be matched against the note's path spelling
- **Supersedes:** D44, except as the fallback for an unwatched folder
- **Why:** notes written by the CLI, other editors and iCloud show up without reopening the switcher, and opening it costs no scan of thousands of notes. FSEvents is the right tool here, unlike for the config file (D45): it watches a whole tree through one stream, which kqueue cannot do without a descriptor per directory, and the latency and path-based reporting that made it a poor fit for one small file do not matter for an index that is re-read per file. Watching the real path makes event paths comparable with the index. Leaving out `NoDefer` and batching keep editors' save bursts in one change. A scan is the safe answer to anything the event stream cannot describe exactly
- **Trade-off:** the app's own saves produce events too; the check finds the disk equal to what was saved and the refresh re-reads one file. Own writes are not filtered, since that would need a time window that can hide a real external change. An event stream on SMB or NFS does not see other machines' writes, so those folders are not watched
- **Rejected:** per-file kqueue or `DispatchSource` watching (a descriptor per directory, no tree view); polling (reads thousands of files, latency); `NoDefer` (more callbacks for the same save); filtering the app's own writes by time; matching event paths against the open note instead of checking it after every batch (the spelling is compared byte-wise, so NFC and NFD variants would be missed); an automatic 3-way merge on conflict (kept in vision "Later")

## D58. The open note is not registered as an `NSFilePresenter`

- **Decision:** the app registers no `NSFilePresenter`. External changes to the open note are found by folder watching (D57) and by the existing checks before a save, on panel show and when a note is opened. The earlier sync spec line that registered the open note as a presenter is removed
- **Why:** the watcher and the checks already cover every external change, so a presenter adds a second path to the same result. A presenter makes other processes' coordinated access wait on the app's main-queue callbacks, which risks deadlocks with the app's own coordinated reads and writes
- **Rejected:** a presenter for `savePresentedItemChanges` (the save pipeline already writes before leaving and compares before each save)

## D59. Conflict versions are found through ubiquity resource values and copied by the store

- **Decision:** after each watcher batch, for every note in it (metadata-only changes included), and after the session's full scans, for every indexed note, the app asks a `ConflictVersionSource` whether the note has unresolved conflict versions; only flagged notes go to the store. `FolderStore` copies each version as a conflict note through its own coordinated reads and writes, and the Apple adapter (`ICloudConflictVersions`, `NSFileVersion`) marks it resolved afterwards in a separate coordinated write, so coordination is never nested. Each version written is remembered for the session, so a version that stays listed is resolved again without a new copy. Two Macs running E Minor may both copy the same version; the duplicate is accepted. Metadata-only events on notes are reported by the watcher (`FolderChange.notes(_:metadataOnly:)`) and cause a lookup, never a re-read. Supersedes in part D57's dropping of these events
- **Why:** iCloud may report a newly arrived version only through metadata changes. Looking up a resource value costs no read, and the session memory bounds the damage when resolving silently fails to persist. Copying before resolving means a crash leaves a duplicate, never a lost version
- **Assumption:** the ubiquity APIs report conflicts for a locally signed app without an iCloud entitlement, and `isResolved` persists; not yet verified on two devices
- **Rejected:** `NSMetadataQuery` (needs an iCloud entitlement, D3); `NSFilePresenter.presentedItemDidGain` (open note only, and D58); one coordinated write around copy and resolve (nested coordination can deadlock); deduplicating across Macs (would risk losing text)

## D60. The agent skill is a bundled folder copied by a menu item

- **Decision:** the app bundles `Skills/eminor/` (`SKILL.md`, `reference.md`) under `Contents/Resources/Skills/eminor`. "Tools ▸ Install Agent Skill…" copies it into `~/.claude/skills/eminor` when `~/.claude` exists and into `~/.agents/skills/eminor` when the Codex home (`CODEX_HOME` if absolute, else `~/.codex`) exists; with neither, into the Claude Code folder. The installer appends the marker `<!-- eminor-skill <version> -->` as the last line of the installed `SKILL.md`, replaces only a folder that carries a marker, skips anything else, and replaces atomically (staging outside `skills/`, `renamex_np` with `RENAME_EXCL` or `RENAME_SWAP`). The skill's `allowed-tools` pre-approves read-only commands only. It steers agents to `--json`, to refer to notes by `id`, to ask before `note rm`, `note write` and `note mv`, and never to edit the notes folder directly
- **Why:** agents that edit the `.md` files directly bypass atomic writes, `updated` stamping, IDs and conflict handling; the CLI already does all of it. A copy survives the app being moved or deleted and needs no running process. The marker in the installed file keeps the repository file free of version bumps, lets the installer tell its own copy from someone else's, and leaves room for an "outdated skill" warning later. Skipping foreign folders means a user's hand-written `eminor` skill is never destroyed and no question is needed. Codex scans `~/.agents/skills` (current Codex documentation); it does not document `$CODEX_HOME/skills`, so the Codex home is used only to detect that Codex is present
- **Trade-off:** the copy goes stale until the user reinstalls after an update, and the alert says so. Whether Codex ignores the Claude Code `allowed-tools` frontmatter key is not documented; the assumption is that unknown keys are ignored
- **Rejected:** a symbolic link into the bundle (breaks when the app moves, and agents may not follow links); a login-shell probe for `CODEX_HOME` (slow and fragile for a menu action; the app's own environment is used); plugin marketplaces (needs a network and hosting, against the no-network rule); an `eminor skill install` CLI command (the CLI would need to find the app bundle, and the menu already exists for the CLI link); replacing a foreign folder after confirmation (risks destroying hand-written work for little gain); putting the marker after the frontmatter (the installer would have to parse and rewrite the frontmatter)

## D61. In the switcher, `⌃X` trashes the selected note

- **Decision:** while the switcher is open, `⌃X` and the action menu's Move to Trash move the switcher's selected note to the trash, not the note in the editor. The switcher stays open and selects the row that takes the trashed note's place. Trashing the note that is in the editor saves it first and shows a new empty note behind the switcher, which does not close it. There is no confirmation. The hint bar shows "Trash ⌃X" whenever the list has results, and every hint is drawn as a label followed by key caps
- **Supersedes:** D55's "works from the editor, the switcher and the note info alike" for the switcher; the note info still trashes the editor's note
- **Why:** with the switcher open, the note the user is looking at is the selected row, and the editor note is hidden behind the overlay; trashing an invisible note was surprising. Keeping the switcher open with the next row selected makes clearing out several notes a sequence of `⌃X` presses, as in Raycast. The trash keeps the file, so a confirmation would only slow that down. The menu item follows the shortcut so the two never act on different notes
- **Rejected:** a confirmation dialog (the trash is the undo); closing the switcher after trashing (deleting several notes would need `⌘P` each time); trashing the editor note from the switcher (acts on a note that is not visible); a separate shortcut for the switcher (one key for one action)

## D62. CI and releases run on GitHub Actions

- **Decision:** two workflows, both on the `xcode-27` runner (macOS 27, Apple silicon) with Xcode 27.2 selected through `DEVELOPER_DIR`, and both using only `actions/checkout` and `actions/cache`. `ci.yml` runs on pushes to `main` (and on demand through `workflow_dispatch`) and runs `make lint`, `make test` and `make app CONFIGURATION=Release` with a read-only token. `release.yml` runs on every pushed `vX.Y.Z` tag, checks that the tag equals both `MARKETING_VERSION` in `project.yml` and `EMinorVersion.current`, runs the same three `make` targets, and publishes a GitHub release with `EMinor-X.Y.Z.zip` and `EMinor-X.Y.Z.zip.sha256`. The tag is the trigger, not the version source: a release is a `chore: release X.Y.Z` commit that bumps both values, followed by the tag. `EMinorVersionTests` keeps the two values equal between releases. The zip holds the Release `EMinor.app` with the bundled CLI (D48), arm64 only, signed ad hoc and not notarized, so D3 still holds. Builds follow D42: `make project` copies the committed `Package.resolved`, so CI builds the dependency versions the maintainer tested. Release notes are the commit subjects since the previous `v*` tag, or `First release`
- **Why:** a private repository counts macOS minutes ten times against the free quota, so CI runs on `main` only. A tag can point at a commit `main` never tested, so the release re-runs lint and tests. The release builds from the tagged source, so the source shows exactly what shipped and a rebuild from the tag is reproducible. `xcode-27` with Xcode 27.2 gives CI the compiler and the `swift format` used locally; a different `swift format` can disagree with local formatting and fail `make lint`. The Release configuration is the one that ships, so Release-only failures show up before tagging. History is fast-forwarded without pull requests, so `--generate-notes` would be empty
- **Trade-off:** the build runs on Apple silicon only, and a zip downloaded through a browser is quarantined, so Gatekeeper blocks it until the user clears the flag (README "Install"). The `xcode-27` image is a public preview; if it proves unreliable, move to `macos-26` once Xcode 27 is available there
- **Rejected:** CI on every push or on pull requests (macOS minutes cost ten times on a private repository); a Linux job for `EMinorCore` (the app and lint need the macOS toolchain, and one job keeps CI equal to `make check`); a CI-injected version (the source would not show what shipped, and `--version` could drift from the bundle); a DMG (needs more tooling for no gain over a zip with one app); a standalone CLI download (the CLI is bundled in the app, D48, and "Install Command-Line Tool…" links it); a universal build (the maintainer's Macs are Apple silicon, and it doubles build time); `--generate-notes` (empty without pull requests); third-party actions (supply-chain surface for steps `make`, `gh` and `brew` already cover); `macos-26` with Xcode 26.6 (a different compiler and `swift format` than local builds)
- **Superseded in part:** by D63: the private-repository cost no longer applies, and CI stays on `main` because pull requests are not accepted; actions are pinned to commit SHAs
- **Superseded in part:** by D65: CI and the release also run `make test-strict` after `make test`

## D63. Public repository, issues only

- **Decision:** the repository is public under the MIT license. Issues are welcome; pull requests are not accepted (`CONTRIBUTING.md`), and vulnerabilities are reported through GitHub's private vulnerability reporting (`SECURITY.md`). Releases stay arm64, signed ad hoc and not notarized (D3, D62), and the README tells users how to clear the quarantine flag. The licenses of every package in `Package.resolved` live in `Licenses/<package>/` and are bundled with `LICENSE` into `EMinor.app/Contents/Resources`; `ThirdPartyLicenseTests` fails when the folders and the pins disagree. Workflows keep their triggers (pushes to `main` and `v*` tags, plus `workflow_dispatch` for rerunning CI without a commit; no `pull_request`) and pin `actions/checkout` and `actions/cache` to commit SHAs with the version in a comment. Commits use the GitHub noreply address
- **Why:** others can read the code, download releases and report problems, while each change keeps the spec, plan, implementation and tests process that outside pull requests would have to follow or bypass. The release zip ships compiled `swift-markdown`, `swift-argument-parser` and `cmark-gfm`, whose licenses require their texts (and `NOTICE`) to travel with the binary; inside the bundle they survive installs that copy only the app. Without a `pull_request` trigger, code from a fork never runs on a runner. `release.yml` holds a token that can write releases, and a version tag of an action can be moved while a commit SHA cannot
- **Trade-off:** good changes from others arrive as issues and are reimplemented, not merged. Pinned actions are updated by hand
- **Rejected:** accepting pull requests (CI on `pull_request`, fork approval and review work for a one-person, spec-first project); disabling issues (no way to hear about bugs); notarization (needs a paid developer account, D3); Dependabot version updates (its pull requests clash with linear, fast-forward history, and two first-party actions and two packages are cheap to update by hand); generating the license files at build time (fights user-script sandboxing, and SwiftPM and `xcodebuild` keep checkouts in different places); adding the licenses to the release zip only (lost when only the app is copied)

## D64. The icons are a ruled page with a sharp, rendered from code

- **Decision:** the app icon is a ruled cream page with a red margin line and a red sharp (♯) in its top-left corner, on the standard macOS grid (an 824-point rounded square on a 1024-point canvas). The menu-bar item replaces the `music.note` symbol with a template image of the same sharp after a short margin line as tall as the sharp. `Design/render-icons.swift` draws both with Core Graphics and writes `AppIcon.appiconset` (PNGs, 16 to 1024 pixels) and `MenuBarIcon.imageset` (a vector PDF) into `App/Assets.xcassets`; `make icons` reruns it and the output is committed
- **Why:** the sharp joins the three meanings of the name in one mark: `#` starts a markdown heading, a sharp is music notation, and one sharp is the key signature of E minor. The page says "notes" first, so the icon does not read as a music app. In the menu bar a music note is indistinguishable from `music.note` and the audio apps that use it, and a bare `#` reads as a hashtag; the margin line ties the glyph to the app icon. Kept no taller than the sharp, it does not look like a separator between menu-bar items. Drawing from code keeps the two icons in sync and lets them be regenerated without a design tool
- **Trade-off:** a lone sharp is also the key signature of G major, and without a staff it is a nod rather than notation; the name settles it. At 16 pixels the sharp is a red mark on paper. The asset-catalog icon gets the system's icon treatment but no Liquid Glass layers or tinted variants
- **Rejected:** an eighth note in either icon (reads as a music app and clashes with `music.note`); "Em" as a wordmark (a text label among symbol icons); a guitar chord box for Em (a cage at menu-bar size); a page outline or folded-corner document around the sharp (messy at 16 points); a tall margin line (splits the menu bar); an Icon Composer `.icon` file (needs a GUI tool and cannot be generated from a script)

## D65. Blocking work runs on dedicated threads

- **Decision:** `ThreadExecutor` (`EMinorCore`) runs jobs in order on one thread of its own, at user-initiated quality of service, and serves as an actor's serial executor and as a task's preferred executor. `FolderStore` runs its actor on one, so coordinated reads, writes and moves never run on the shared cooperative pool. `StylingPipeline` and `PreviewPipeline` each own one and run their `@concurrent` parse under `withTaskExecutorPreference`; `styleNow` / `renderNow` stay synchronous on the main actor. The executor keeps itself alive while jobs wait, and releasing it never waits for its thread, which ends once the queue is empty. `make test-strict` runs the tests with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, and CI runs it after `make test`
- **Why:** the pool has about one thread per core. `NSFileCoordinator` blocks while another process holds the file, and the gated test fakes block while a test holds a call; on a 3-core CI runner held calls took every pool thread and the tests stalled until the job was cancelled. On its own thread a blocked call delays only its store or pipeline. With a one-thread pool, any code that blocks a pool thread hangs on every run instead of now and then on small machines. User-initiated priority keeps note switches and keystroke parses from waiting behind background work, since a thread outside the pool gets no priority boost from the task awaiting it
- **Trade-off:** one thread per store and per pipeline (the app has one store and two pipelines, the CLI one store), plus one short-lived thread for each read that waits for a download a provider would not start on request (D69). The conflict-version lookup stays `nonisolated` on the pool: it does not coordinate and returns promptly. The strict run roughly doubles test time (18 s to about 34 s on an 11-core Mac). The `.serialized` app core suites keep the trait, although their only documented reason is gone; removing it is a separate change
- **Rejected:** async styler and renderer closures (the synchronous `styleNow` / `renderNow` on a note switch need the same closure); an async `FileAccessCoordinating` (the coordinator still blocks some thread); `swift test --no-parallel` in CI (slower, hides the cause, local runs on small Macs still hang); a `DispatchSerialQueue` executor (keeps Dispatch out of `EMinorCore`, and its executor conformance on Linux is not relied on); a time-limited starvation test (a starved pool cannot run the time limit, so it hangs instead of failing)

## D66. Bare links are found by a GFM-style scanner in `EMinorCore`

- **Decision:** `BareLinkScanner` (`EMinorCore`, `Markdown/`) finds `http://`, `https://` and `www.` URLs and email addresses in a byte buffer by the GFM extended autolink rules. The editor styler and the preview renderer call it for one `Text` node at a time, and never inside links and images. Hits feed the existing `.link` spans and `LinkSpan`s, so the `⌘`-click path is unchanged. The editor scans a `Text` node only when its source bytes equal its string, so text with escapes or entities and text with shifted source ranges stays unlinked; the preview scans the string it displays. A `www.` link opens as `http://` plus the text, an email as `mailto:` plus the address
- **Why:** `swift-markdown` 0.9.0 creates `Link` nodes only for `[text](url)` and `<url>` and cannot enable cmark-gfm's autolink extension. The scanner works on bytes with no platform API, so it builds on Linux, is tested with tables and matches GitHub for ordinary text. Scanning per `Text` node needs no knowledge of containers, and skipping text whose range does not match its source means a link is never painted on the wrong characters
- **Accepted:** differences from GitHub, listed in `docs/spec/app.md`: emphasis splits the text before scanning (`pkg/__init__.py` in a URL links up to `pkg/`), a text run start counts as a `www.` boundary, no `ftp://`, and the editor leaves text with escapes or entities unlinked
- **Rejected:** `NSDataDetector` in `EMinorAppCore` (macOS only, locale-dependent matches that differ from GitHub, detection split between the preview and the editor); scanning whole block source with excluded ranges (container prefixes and shifted positions make boundaries unreliable); an escape- and entity-aware aligner for the editor (complexity for rare text, can follow if missed)

## D67. The panel title is the native window title

- **Amended by D70:** with the panel's toolbar AppKit places the title at the leading edge, not centred

- **Decision:** the panel shows the open note's title in its title bar through `NSWindow.title`, with `titleVisibility` left visible and the bar still transparent. `EditorSession.panelTitle` is a computed, typed value (`.empty`, `.newNote`, `.text`) derived from the editor's text, so it follows every keystroke; `App/` maps it to a string and assigns it from an `Observations` loop when it changes. The title rule is `NoteDocument.title(ofBody:)`, shared with saved notes
- **Why:** AppKit centres a window title between the title bar's buttons, truncates it with an ellipsis and reports it to VoiceOver as the window title. A custom label would reimplement each of these. `App/` caps the string at 200 characters so a very long first line is not handed to AppKit whole
- **Trade-off:** the title's font and position are the system's; there is no click action on it
- **Rejected:** a custom `NSTextField` in a title bar accessory (reimplements truncation, dimming and accessibility); showing the folder path or dirty and conflict markers (banners and Note Info already report them)

## D68. The About panel is the standard panel with only the version and a copyright footer

- **Decision:** a Help submenu before Quit in the menu-bar menu holds "About E Minor" and "Documentation". About calls `NSApp.orderFrontStandardAboutPanel(options:)` with the application name and an empty version string, and no credits; `NSHumanReadableCopyright` is "© 2026 Alexandr Bakurin · MIT License", which the panel shows as its footer. Documentation opens the repository in the default browser. The panel's window is found after every showing, as the visible window other than the notes panel whose content shows the copyright line; the held window and its close observer are replaced when a different one is found. It gets the level of the Settings window and the same focus handback to the notes panel (`PanelFocusHandback`)
- **Why:** the standard panel is the platform idiom and draws icon, name and version from the bundle. Users need the version for bug reports, and the footer names the author and the license; the repository is one click away under Help ▸ Documentation. The licenses of the compiled packages are met by the texts bundled in `Contents/Resources` (D63). The window code is only level and focus handback, shared with Settings
- **Trade-off:** the name and version are passed explicitly because the defaults show `EMinor` and the build number. AppKit gives no handle to the panel, so it is looked up after showing it, by what it is rather than by when it appeared. Documentation is the repository page, not a dedicated site. The copyright year is bumped by hand
- **Rejected:** license texts in the credits (a long scrolling panel for text few read; the bundle already carries them); the repository link in the credits (Documentation already opens it, and credits add a second text block); a custom SwiftUI window (more code for a rarely opened screen); About as the first menu item (macOS menu-bar apps put About and help next to Quit)

## D69. Notes not downloaded are never read by a scan

- **Decision:** before a scan or a refresh reads a note, the store asks a `FileContentAvailability` passed in by the caller whether the file's content is on the device. A file that is not downloaded is listed without being read, like a note that cannot be read: filename title, attribute dates, and the `id` it was last listed with. The Apple implementation (`EMinorCoreApple`) checks the file's `SF_DATALESS` flag and asks for downloads with `startDownloadingUbiquitousItem`; the default reports every file as present, as on Linux. Only the app asks for downloads, once per note for each notes folder it sets (so at most once per launch unless the folder is changed) and when a note is opened, through a `nonisolated` store method that returns the refused paths, like the conflict-version lookup; the CLI lists such notes and waits only for a note a command names. When iCloud refuses the request for a note being opened, the app reads it on a thread of its own so the provider downloads it without holding the store
- **Why:** a coordinated read of a cloud-only file downloads it and blocks until it arrives, so a scan of a folder with "Optimize Mac Storage" could wait on the network and download the whole folder (D30). The dataless flag is the kernel's own marker for content held by a sync provider, read with the file's attributes without coordination, without an entitlement and for every File Provider service, not only iCloud. Asking for downloads only from the app keeps a CLI command from starting network work it does not wait for. Asking once per folder fills in titles without undoing a removal made while the app runs
- **Trade-off:** a note whose content is removed between the check and the read still waits for one download. The CLI never knows a not-downloaded note's `id`, so it is reachable only by its path, and duplicate IDs among such notes go unnoticed until they are downloaded. Whether a download request from an app without iCloud entitlements is honoured, and whether the folder watcher reports a completed download, is verified on a real iCloud folder; the editor's 2-second check covers a missing event. A note removed while the app runs is downloaded again at the next launch or when the notes folder is changed. Saving an open note whose content was removed may wait for its download inside the store (the editor keeps its text; the save path has no availability check of its own), and a file evicted between the availability check and the read waits once. Each refused open costs one extra thread for the duration of its read (D65)
- **Rejected:** `ubiquitousItemDownloadingStatusKey` for the check (iCloud only, and the same entitlement uncertainty as D59's conflict versions; kept as a possible addition if the flag proves unreliable); reading with a thread I/O policy that makes reads of dataless files fail instead of downloading (process-level policy, and coordination may download before the read); `NSMetadataQuery` (needs an iCloud container); downloading from the CLI (a command would start downloads of the whole folder)

## D70. The panel has a compact native toolbar

- **Decision:** the panel installs an `NSToolbar` (`PanelToolbar`, style `unifiedCompact`, icon-only, not customisable). The "…" actions button becomes an `NSMenuToolbarItem` (`ellipsis` symbol, no indicator, `visibilityPriority = .high`) owned by `ActionMenuController`, replacing the title bar accessory; the menu is rebuilt each time it opens. `⌘K` pops the same menu below the toolbar at the panel's trailing edge. The window title stays the native title (D67) and sits at the leading edge
- **Order:** a flexible space, the actions button, a fixed space, and the magnifier or the search field at the trailing edge, as Finder lays out its items. Adjacent standard buttons share one glass shape, so the space keeps the actions button and the magnifier apart
- **Search item:** `SwitcherSearchItem` owns two toolbar items and shows one at a time: a standard bordered magnifier button while the switcher is closed, and an `NSSearchToolbarItem` while it is open. `NSSearchToolbarItem` shows its field whenever the toolbar has room, so it cannot stand for the closed state itself. `SwitcherModel.isPresented` switches the items' `isHidden`; closing resigns the field so it never keeps the keyboard, and the window title is hidden while the switcher is open. A single observer in `PanelController` applies, in order, the field text, the expansion, the title and focus; the field's text changes and its action call `SwitcherModel.setQuery` at once. The item refuses focus while the switcher's tag field is open
- **Amended:** the Share button (`NSSharingServicePickerToolbarItem`) sits right before the actions item, so the trailing order is Share, "…", space, magnifier / search field; Share and "…" share one glass shape
- **Why:** the toolbar gives the bar one stable height and native item styling, and is the place for the switcher's search field (planned in the same change). AppKit's own items get the system's shapes, spacing, expand animation and Reduce Motion handling, which custom-view items did not: macOS draws its own glass around a custom view regardless of the view's size, and the only documented way to separate two custom items is the wide standard space
- **Trade-off:** the title is no longer centred. With an empty query AppKit may fold the field back to the magnifier when focus moves to the tag field or the list while the switcher stays open; focusing the field again expands it. `⌘K` cannot anchor the menu to the button, since AppKit gives no position for a toolbar item, so it opens below the toolbar at the trailing edge
- **Rejected:** custom-view items for the search and the "…" button (tried first: the glass shapes could not be sized and the gap between them could not be narrowed); `NSSearchToolbarItem` alone (tried next: it showed the full field while the switcher was closed and pushed "…" into the overflow menu); a prominent magnifier with a clear tint to separate the shapes without the space (same gap: macOS sets the gap between separate glass shapes itself); finding the item's button in the window's view hierarchy to anchor `⌘K` (relies on AppKit's private structure); keeping the title bar accessory (no toolbar height or item styling)

## D71. Share is a toolbar button that sends the body; Export writes the body or a paginated PDF of the Preview, never into the notes folder

- **Decision:** the panel toolbar's Share button (`ShareToolbarItem`, an `NSSharingServicePickerToolbarItem` right before the actions item, D70) hands the system share picker one plain-text item: the editor's current text, the body without frontmatter. The action menu's Export submenu has Markdown… and PDF…, which open a standard save sheet attached to the panel (`NoteExportCoordinator`). Markdown writes `Data(text.utf8)`. PDF lays out the Preview rendering offscreen (`NotePDFExporter`: a `PreviewTextView` with the current preview theme in the light appearance, wrapped in `PaginatedPrintView`), prints it with `NSPrintOperation` in save mode to a temporary file and moves that file to the destination. Both read the editor's text captured when the item is chosen and never save or change the note. The suggested name, the starting folder and the rule that a destination inside the notes folder is refused (by the sheet's `validate` delegate, and again by the write) are `NoteExport` in `EMinorAppCore`; `NoteExporter`, an actor on its own `ThreadExecutor` (D65), renders the `PreviewDocument` and writes or moves the file with an atomic write; `PrintPagination` chooses the page ranges; `NoteExportError` maps failures to the alert's text. Neither action has a shortcut, and Share has no menu item
- **Why:** Share belongs next to "…" as in Finder, and one place for it avoids a second entry that behaves the same. Refusing the notes folder keeps an export from overwriting a note and its frontmatter, or from appearing as a note created behind the store's back, and needs no coordinated claim of a name (D27) in `EMinorCore` for a rare case. The PDF reuses the Preview views, so it matches what the user sees (font settings, code highlighting, quotes, tables) without a second renderer. AppKit's own pagination breaks only between lines, and a table is one line: a table taller than a page made the printed PDF end before it and silently drop it and everything after it. The print view therefore hands AppKit its own page rectangles, which break between layout fragments and between table rows, and cut at the page height only inside a block taller than a page with no break in it. Pagination is decided in `EMinorAppCore` so it is unit tested. The export always draws dark text on white, with the inset zero so the print margins are the page margins, and draws task boxes and the image placeholder from tinted bitmaps because a symbol image loses its alpha in a PDF context and printed as a solid shape
- **Trade-off:** a table's header row is not repeated on the following pages, and a row taller than a page is cut at the page height. The PDF uses the system's default paper size and margins, with no page setup. The Share button's glass shape and spacing next to "…" are AppKit's, two adjacent items without a group. A write confirmed before the panel hides finishes, and a failure then is not shown. The PDF layout, print run and page-break scan run on the main actor, because offscreen AppKit views cannot be printed elsewhere, so a note of many pages briefly blocks the panel; only the parse and the file write are off the main actor. A destination that is a symbolic link is replaced by the file, not written through. The sheet reads the remembered folder after it is presented, as it is unknown before. Whether the sheets and the picker behave on the non-activating panel was checked in a spike and is covered by the checklist rows
- **Rejected:** HTML export and PDF through WebKit (a second renderer whose look drifts from Preview); a Print… item (the PDF would be two clicks deep, and `⌘P` is taken); RTF and plain text (low value); an own "last export folder" setting (`NSSavePanel` already remembers it); allowing new exports in the notes folder (needs a coordinated claim-and-replace primitive in `EMinorCore`); a Share item in the action menu (the toolbar button is the one place); splitting tall tables into page-sized tables for export (needs row-height estimates for wrapped cells); `NSPrintOperation.pdfOperation(with:inside:to:)` into memory (produced one page of the full height); grouping Share and "…" in an `NSToolbarItemGroup` (an undocumented combination with `NSMenuToolbarItem` that could break the menu path and `⌘K`)

## D72. Back and Forward over the notes shown in the panel, kept in memory by the session

_Superseded in part by D76: an emptied body no longer opens in Edit on return._

- **Decision:** `EditorSession` keeps a `NoteHistory` of two stacks, fed from `switchNote`, the one place every switch the user asks for runs through on the session's serial chain. An entry is the note's `id` (its path when the file has no `id` of its own or a copied one), the mode it was left in and its position (the top source offset and, once the note was in Edit, the selection). `goBack()` and `goForward()` run on the same chain, resolve entries until one opens, show it in the recorded mode at the recorded position (`NoteReload.Selection.restore`, `openNotesIn` does not apply, an emptied body opens in Edit) and return a `HistoryMove`; the panel beeps on `.nothingToOpen`. A move records the note it leaves onto the opposite stack, except when the target is the note already shown; a visit to the note on top of a stack replaces that entry. The panel closes its overlays only after a note was shown. The history is empty at launch, capped at 100 entries per direction and cleared when the folder key changes. Trashing a note removes its keys. `⌘[` and `⌘]` and two action-menu items reach it. On layouts that cannot type `[` or `]` without a modifier, the keys at the US bracket positions match, by the rule D37 uses for the hotkey; the hotkey's table is untouched, so its accepted keys do not change
- **Why:** every route that opens a note passes through `switchNote`, so recording there misses none and cannot interleave with a save or another open. The leaving entry is built after the leave succeeded, because a new note may just have received its file and `id`, while its position is read before the save suspends, so it matches the saved text. The `id` finds a note renamed by the CLI or another device. A position makes Back land where the user was, which a link followed from the middle of a long note needs
- **Trade-off:** the history is lost at quit, and text saved from a deleted note into a new file on leaving is not in it. An entry whose note an index that lags a deletion still lists costs one failed load, which drops it
- **Rejected:** previous and next in the switcher's list order (editing a note reorders the list under the user); a last-note toggle (no forward); folder order; persisting the history (stale entries, a new file to keep compatible); toolbar chevrons (title space in a small panel); swipe and mouse-button gestures (swipes clash with horizontal scrolling in Preview); a navigator beside the session that each caller reports to (easy to miss a route, races the session's serial chain); observing `shownNoteRevision` (fires after the view replaced the text, so the leaving position is lost)

## D73. Pinned notes are a frontmatter key

- **Decision:** `pinned: true` is the fifth known frontmatter key, after `tags`. It is read strictly: an unquoted `true`, `True` or `TRUE` pins; `false`, `False`, `FALSE` and the empty forms (nothing, `""`, `''`, `~`, `null`) do not; any other value, including a quoted `"true"` and mixed letter cases, is invalid frontmatter (`FrontmatterError.Reason.invalidBoolean`). Unpinning removes the entry, and a pin or unpin that changes nothing writes nothing, so `pinned: True` stays as written. A change sets `updated`. When the query has no text words (empty or tags only), the switcher lists pinned notes first, then by `updated`; ranked text results are unchanged, and `eminor note list` keeps its recency order (`--pinned` filters before `--limit`). The menu bar lists up to 10 pinned notes above the five newest others. Conflict copies are written without a `pinned` entry, whatever its value, so a conflict does not leave two pinned notes for one. `NoteSummary.isPinned` carries the state in the index; a note whose content was removed by the sync provider keeps its last indexed pin, as it keeps its `id` (D69), and a fresh scan such as the CLI's reports `false` for it. Pin is disabled without a file, without a target, with invalid frontmatter, and for a note that is not downloaded or unreadable; a disabled `⇧⌘P` or a failed write beeps, and the unchanged pin icon is the visible signal. Pinning the open note saves unsaved text first and then writes the metadata. The CLI gets `eminor note pin` / `unpin`, `note list --pinned` and `"pinned"` in the note object; the control protocol does not change
- **Why:** the state travels with the file, so it syncs with iCloud, survives moves and renames, and the CLI, agents and other tools can read and set it. Strict reading keeps the key as predictable as `id` and `tags`. Dropping the pin from conflict copies keeps the pinned list free of duplicates. Keeping the last known pin for a note that is not downloaded stops a pinned note from silently leaving the top of the switcher while its content is evicted
- **Trade-off:** claiming the name `pinned` makes foreign non-boolean values invalid frontmatter, which disables editing metadata of such a note until fixed. A fresh scan does not know the pin of a note that is not downloaded. A pin from the switcher with a text query moves the row only when scores differ, because the write updates `updated`
- **Rejected:** pin IDs in `config.json` (per machine, no sync, stale IDs); a reserved tag `pinned` (clashes with users' own tags and clutters the tag list); lenient reading of foreign `pinned:` values (makes the key half reserved); a namespaced `eminor-pinned` key (inconsistent with `id` and `tags`, invisible to other tools); pinning a note before it has a file (autosave creates it a moment later); a new banner for pin failures (a beep and the unchanged icon are enough, as for Move to Trash); section headers in the switcher, manual ordering, a pinned-only switcher filter, a title-bar indicator, `note new --pinned` and a marker in the CLI list line (more surface for little gain); pinned-first order in `eminor note list` (scripts rely on its recency order)

## D74. The panel's second mode is an editable Visual with hidden markers, not a read-only Preview

- **Decision:** the mode behind `⌘E` shows the note in the editor's own text view with the markdown markers hidden (Visual, [visual-editor.md](spec/visual-editor.md)) instead of a read-only rendering in a second view. The storage holds the source in both modes; in Visual the content storage's delegate supplies display paragraphs of the same length (hidden characters as zero-width spaces, substituted bullets), computed by `VisualModel` in `EMinorAppCore`. The model follows the text storage through its did-process-editing step, so typing, undo, redo, composition and drops all reach it; the follow-up that saves and re-parses runs after processing ends, also for undo and redo, which never call `textDidChange`. Elements the display does not draw yet show their source
- **Why:** one view means one place for the cursor, selection, undo and focus, and a user can edit without leaving the rendered form. The source is never replaced, so the file stays plain markdown and nothing is lost when a rule does not apply. Hooking the storage, not the text view's callbacks, is the only place every change passes, which makes the model correct for undo and redo and gives autosave the undone text
- **Trade-off:** hidden characters stay in the layout as zero-width spaces, so the cursor and the selection must be kept out of them by app-core rules; the display of a note edited since the last parse follows the model's log until the next parse lands
- **Superseded in part:** D10's "markers are dimmed, not hidden" and its rejection of hidden markers (hiding is now a mode, dimming remains in Markdown mode), D56's read-only mode (the second mode is editable; D56's native drawing of tables, quotes and code stays in the PDF export), D71's "the PDF matches what the user sees" (the PDF keeps the Preview rendering, which the editable mode will resemble but not reuse)
- **Rejected:** keeping the read-only view next to the editor (two views to keep in step, no editing in the rendered form); replacing the source with rendered text (loses the file's exact text); hooking `textDidChange` and the text view's overrides only (misses undo and redo)

## D75. The CLI names the modes Visual and Markdown; old names stay accepted and are sent on the wire

- **Decision:** `openNotesIn` is `"visual"` or `"markdown"` (default `"visual"`), and `"preview"` and `"edit"` stay valid spellings of the same two modes everywhere a mode is read: the config file, `config set`, and `note.open`'s `mode`. A writer (`config set`, the Settings window) stores the new name; a file holding an old name is never rewritten because of it. `config get` and `config list` print the new name whatever the file holds. The CLI sends `"preview"` / `"edit"` in `note.open`, so it also reaches an app started before an update. The CLI spec goes to v2 because `config get` and `config list` print different text for existing values, `eminor note new --open` stops forcing Edit and opens by the setting, and `preview` now names an editable mode. The config file format and the control protocol only gain values, so their versions stay
- **Why:** the modes were renamed in the product (D74), and every surface should say the same thing. Accepting the old names keeps existing config files, scripts and agent skills working without a migration. Sending the old names on the wire costs nothing and keeps a CLI newer than a still-running app working
- **Trade-off:** a script that compares `config get openNotesIn` with `preview` or `edit` breaks. An app from before the change reads `"visual"` and `"markdown"` in a config file as invalid values, warns and opens notes in Preview
- **Rejected:** keeping the old names as the canonical output (two names for the editable mode in docs and help); a migration that rewrites old names in the file (rewrites a file only because it was read); sending the new names on the wire (breaks a CLI newer than the running app); a control protocol version bump (values are only added)

## D76. Every note opens by `openNotesIn`

- **Decision:** the mode a note opens in is the requested mode, else the mode of the note already shown, else `openNotesIn`, for every note: new notes (`⌘N`, the switcher's `⌘↵`, `eminor note new --open`), notes with an empty or whitespace body, and the empty note shown after Move to Trash included. Back and Forward show a note in the mode it was left in, also when its body was emptied meanwhile; an entry recorded while a placeholder was shown (too large, unreadable, downloading) has no mode and opens by `openNotesIn`. The mode is still never stored
- **Why:** Visual is editable (D74), so the reason to open empty notes in a separate typing mode is gone, and one rule is easier to predict than a rule with three exceptions. Someone who prefers typing in Markdown keeps it through the setting
- **Trade-off:** someone who wants a blank note ready for plain typing in Markdown has to set `openNotesIn` to Markdown
- **Superseded in part:** D56's "new notes, notes with an empty body and `eminor note new --open` always open in Edit" and D72's "an emptied body opens in Edit"
- **Rejected:** keeping Markdown for new notes (an exception users would have to learn); storing the mode per note (invisible state that goes stale, D56)

## D77. The mode switch is `⇧⌘E` and Note Info is `⇧⌘I`

- **Decision:** the panel's mode switch moves from `⌘E` to `⇧⌘E`, and Note Info from `⌘I` to `⇧⌘I`. Copy as Markdown is `⇧⌘C`. `⌘E` and `⌘I` are no longer panel shortcuts, so the editor can bind them to Inline Code and Italic
- **Why:** Visual is an editor (D74) and formatting shortcuts follow what Mac text editors use: `⌘I` is Italic, and `⌘E` is the code shortcut of the formatting set the spec lists. Rarely used panel actions can take `⇧`
- **Trade-off:** muscle memory for `⌘E` and `⌘I` breaks, and the panel's key handling had to learn `⌥⌘` shortcuts and digits matched by key position, so shortcuts of later phases work on layouts that need Shift for digits
- **Superseded in part:** D54's and D56's `⌘I` and `⌘E`
- **Rejected:** keeping `⌘E` and `⌘I` and giving formatting other keys (formatting then differs from every other Mac editor)

## D78. Formatting commands read the structure from the text, not from the styling

- **Decision:** the formatting commands and the list, quote and table keys (visual-editor.md, Formatting commands) read the structure from the text. `LineStructure` reads the lines around the selection and scans line starts from the top of the note for fences, and the block commands and `ListKeys` / `BlockReturn` act on that. Inline commands parse a slice of at most 32 KiB around the selection (`LocalInlineStructure`), with the lines of the selection re-indented by whitespace only, through the same `MarkdownStyler` and `MarkdownDocumentParser`; a selection that needs a larger slice beeps. Every command returns an `EditResult` (replacement, selection) that the editor applies as one undo step. Digits after `⇧⌘` match by key position, because `⇧7` types different characters on different layouts; other shortcuts keep matching the typed character
- **Why:** styling can lag typing by one parse (D40), and a key rule that read it would act on the wrong structure right after typing. The text is always current, and the local parse keeps the cost independent of the note's size, with the same styler so the display and the commands agree on what an element is
- **Trade-off:** a key rule first looks at the lines near the caret and starts the scan only for a line that can carry a rule (`LineStructure+Guard.swift`); the guards stay until a cached line index replaces them. The line-start scan runs from the top of the note on every command and key rule that passes. In a 1 MiB note Return or Tab in an item takes about 8 ms and an inline command in a short paragraph 30 ms (three scans), over the budgets of 5 ms and 2 ms; the slice at its cap takes 21 ms. A cached line index is the follow-up if the manual check of a 1 MiB note feels slow
- **Rejected:** reading the styling or `VisualModel` (stale after typing); parsing the whole note per command (0.6 s at 1 MiB); a line index kept in step with every edit now (more state for a cost not yet shown to matter)

## D79. The slash menu reads its trigger from the text and is a child window; the format bar reads its states from the styling

- **Decision:** a typed `/` opens the slash menu only after a one-character check on the bridged string (start of a line or whitespace before it); `SlashTrigger` then reads the structure from the text with `LineStructure` and `LocalInlineStructure`, as the formatting commands do (D78), and refuses code, links, tables and HTML. The menu is a borderless child window of the panel that never becomes key or main, so the editor keeps the focus and the app stays inactive; a click on a row chooses it without taking the focus. Choosing an item is one undo step, and an item never removes a format: it is unavailable where it would. The format bar's pressed and disabled states come from the styling, by position (`VisualMarkupIndex`), not from the text: a button is disabled only where the styling says the command cannot apply, stays enabled where the styling cannot tell (indented code, HTML blocks, tables inside quotes and lists; a click there beeps), and while the styling is stale the bar keeps its last states. `formatBar` is a setting (default `false`), shown as Show Format Bar in the Format submenu and in Settings
- **Why:** the check on every typed `/` must cost nothing for a `/` in a word or a path; the core read costs 17 ms in a 1 MiB note and runs only for a `/` that can open the menu. A child window keeps the panel non-activating and lets the menu extend past the panel's edge. Calling `Formatting.apply` for 11 commands on every selection change would cost about 30 ms each in a 1 MiB note, and the styling already answers the pressed states
- **Trade-off:** the bar can show a button enabled whose click beeps, and it can lag the text by one parse (D40). The child window needs its own close triggers (focus loss, undo, reload, mode switch, a click outside), listed in the app spec
- **Rejected:** a subview of the panel (clipped by the panel, takes the focus); disabling buttons by trying every command (about 330 ms per selection change); reading the trigger from the styling (stale after typing, D78)

## D80. A single `-` under text is no setext underline in the editor

- **Decision:** the editor's styling (`MarkdownStyler`, both modes) and `LineStructure` read a line holding only one `-` (after blanks and quote markers, with blanks after it) under paragraph text as paragraph text, not as the underline of a level-2 setext heading. The parser still decides what is a heading: when its document has such a heading, `MarkdownDocumentParser` replaces that `-`, and any lone `-` on the lines right below it with the same prefix, with a byte that is plain text, keeping the length, and parses again. A byte scan skips this for the notes that have no lone `-` line. `PreviewRenderer`, and with it PDF export, follows CommonMark
- **Why:** an empty item cannot interrupt a paragraph in CommonMark, so typing `- ` under a line of text, or Return and Tab in an item (`- a` then `  - `), turned the text above into a heading until the item's text was typed. A single dash is almost never meant as an underline
- **Trade-off:** a note that underlines a heading with one dash shows it as text in the editor and as a heading in PDF export and other Markdown apps. The `-` of the empty item shows as text, not as a bullet, until its text is typed. A note with such a heading is parsed twice per pass, or more for underlines hidden by one another
- **Rejected:** keeping CommonMark (the heading flashes on while typing a list); a Tab rule that writes something else than an empty item (no text with an empty nested item avoids the rule); checking the lines with `LineStructure` before parsing (its reading of containers approximates the parser's, and a wrong guess would turn an empty sibling item into text)

## D81. Separate `textFont` and `codeFont` settings

- **Decision:** `editorFont` is replaced by two settings: `textFont` (`"monospaced"`, `"proportional"` or a family name, default `"proportional"`) for all text except code, and `codeFont` (`"monospaced"` or a family name, default `"monospaced"`) for code blocks and inline code, backticks and fences included. `"proportional"` and `""` are invalid for `codeFont`. Both share `fontSize`. A family that is not installed falls back to the default of its key without a warning and the setting is never rewritten. Settings → Appearance has a "Text font" pop-up that lists every installed family and a "Code font" pop-up that lists the system monospaced font and the fixed-pitch families. The settings spec moves to v2; the file `version` stays 1
- **Why:** since the Visual editor, prose reads better in a proportional font while code must stay monospaced. D51 tied code to the text font, so a proportional reading font and a chosen code font could not be combined
- **Consequence:** `editorFont` is no longer read, so anyone who set it gets the defaults until they choose again. The key stays in the file byte for byte
- **Rejected:** a legacy `editorFont` fallback or migration (two sources for one value); a settings file version bump (older builds would go read-only); a separate code font size (one size keeps lines level); a nested `fonts` object (the config is flat); drawing family names in their own font in the pop-ups

## D82. The website is a hand-written static page on Cloudflare Workers

- **Decision:** `eminor.app` is one hand-written HTML page with a stylesheet in `site/public/`, deployed as a Cloudflare Worker with static assets through Cloudflare's Git integration, with no build step. Images are generated by `make site-images` from the README screenshot and the app icon. Agents get the same content as `index.md`, linked through `<link rel="alternate" type="text/markdown">` and a `Link` header, and an `llms.txt` that points at the agent skill, the CLI reference and the file format on GitHub. `robots.txt` allows every crawler and sets the content signals `search=yes, ai-input=yes, ai-train=no`. The Worker has no `workers.dev` URL and no preview URLs, and `_headers` leaves content types to Cloudflare's defaults except for `index.md` and `llms.txt`, which Cloudflare serves without a charset. The page loads nothing from other origins and has no analytics. `ci.yml` ignores pushes that change only `site/`
- **Why:** a single-product page does not need templates or a dependency tree, and plain files keep the site as auditable as the app. Search engines and AI assistants should find, understand and quote the site, so search and AI answers are allowed; offering the content for model training is a separate choice the maintainer declines. One origin keeps a second copy of the site out of search results and keeps the Cloudflare account's subdomain unpublished. A site that tracks visitors would contradict the app's no-telemetry promise
- **Trade-off:** `index.html`, `index.md` and the README describe the same features and must be kept in step by hand. Headers in `_headers` and the 404 page only take effect on Cloudflare, not in the local preview
- **Rejected:** Hugo or Astro (templates and a toolchain for one page; Hugo stays the choice if the site grows to several Markdown pages); Cloudflare Pages (Workers are Cloudflare's recommended target for new static sites); deploying from GitHub Actions with an API token (a secret in the repository for no benefit over the Git integration); Cloudflare Web Analytics (a third-party script on every page)
