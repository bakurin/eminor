# Architecture

## Modules

```
EMinor.app ──► EMinorAppCore ──► EMinorCoreApple ──► EMinorCore ──► swift-markdown
   │                                    ▲                ▲
   └────────────────────────────────────┘                │
eminor ──► EMinorCLIKit ─────┴────────────────┘
                │
                └──► swift-argument-parser
```

| Module | Responsibility | Depends on | Platforms |
|---|---|---|---|
| `EMinorCore` | note model (`NoteDocument`, `NoteMetadata`), `FolderStore` and its in-memory index, `FolderStore.apply(_:)` with `FolderChange` and `FolderEvent` (folder watching), `ConflictVersionSource` (Linux-safe protocol for iCloud conflict versions, default `NoConflictVersions`) and `FolderStore.keepConflictVersions(of:)`, `FileContentAvailability` (Linux-safe protocol that tells whether a note's content is on the device and requests a download, default `LocalFileContent`; `FolderStore+Download` holds `requestDownloads(among:)`, `isContentLocal(of:)` and `fetchContent(of:)`), search, slugging, UUIDv7, frontmatter parsing/writing, the `Markdown/` folder (`MarkdownStyler`, which parses through `MarkdownDocumentParser`, `PreviewRenderer`, which turns a note body into a `PreviewDocument` (display text, style runs, blocks, tables, links and checkboxes with their source ranges) for the PDF export and the rich text of a copy, and `BareLinkScanner` (bare URLs and email addresses as links, D66), `CodeHighlighter` and `CodeLanguage` for fenced code block highlighting; and the Visual editor's description of a note: `VisualMarkup` with its `VisualElement`, `VisualBlock` and `VisualTable` values, identified by `VisualID`, and `VisualMarkup.changedBlocks(from:to:)` returning `VisualBlockChanges`; `VisualDisplay`, built by `VisualDisplayBuilder` with `MarkdownStyler`, which answers the `CharacterState` of every character (shown, hidden, symbol as `VisualSymbol`) and the runs for a set of revealed identities; `VisualText` for the rendered text and complete Markdown of a range; `HiddenMarkerEdit` with `MarkerPair` and `EditKind` for the rules on editing next to hidden markers; and the editing commands, which read the structure from the text, not from a parse of the note (D78): `LineStructure` (the line reader with a scan of line starts for fences, quotes, items and definitions), `FormatCommand` and `Formatting` (inline, block and task commands, each returning an `EditResult` with the replacement and the new selection), `LocalInlineStructure` (a parse of a slice of at most 32 KiB around the selection with the same styler), `ListKeys` (Return, Tab and renumbering in lists) and `BlockReturn` (Return in quotes and tables, Down out of code); `TableCellRenderer` and `TableCellSourceMapper` for cell content and displayed-to-source offsets, shared with the PDF rendering; `StyleRuns` and `TextEdit` for moving runs through edits) and `TextOffsets` (the one String to UTF-16 helper) and `UTF16Text` (line scans and substrings on UTF-16 text), `FuzzyMatch`, `SwitcherRanking` and `SearchQuery` (title and tags) for the switcher, `ControlProtocol` types (`ControlCommand`, `ControlResult`, `ControlResponse`, `ControlError`, `ControlHandling`), config file (`ConfigFile`, `UserSettings`, `ConfigStore` with `createIfMissing`) | `swift-markdown` | macOS, iOS, Linux |
| `EMinorCoreApple` | `NSFileCoordinator`-backed file access (`CoordinatedFileAccess`), the control socket transport (`ControlServer`, `ControlClient`), config file watching (`ConfigWatcher`), folder watching (`FolderWatcher`, FSEvents), `DatalessContentAvailability` (the `FileContentAvailability` adapter: a `lstat` check of the dataless flag and `startDownloadingUbiquitousItem`), iCloud conflict versions (`ICloudConflictVersions`, the `ConflictVersionSource` adapter) | `EMinorCore` | macOS, iOS |
| `EMinorCLIKit` | ArgumentParser command tree, command execution, output formatting, notes root and config resolution, socket resolution, app launching and the retry flow around `ControlClient` | `EMinorCore`, `EMinorCoreApple` (macOS and iOS only), `swift-argument-parser` | macOS (Linux later) |
| `eminor` | Thin executable calling `EMinorCLIKit` | `EMinorCLIKit` | macOS |
| `EMinorCLITool` | Xcode command-line tool target (not in `Package.swift`) that builds `Sources/eminor/main.swift` into `eminor` for `Contents/Helpers` of the app | `EMinorCLIKit` | macOS |
| `EMinorTestSupport` | Test helpers that need only public API, shared by every test target; not a product | — | macOS, iOS, Linux |
| `EMinorAppCore` | App logic without views or user-facing strings: `EditorSession` (open note, text, save pipeline, never-lose-text rules; records visits in `NoteHistory` and implements `goBack()` / `goForward()`; `EditorSession+Downloads` requests the downloads of notes that are not downloaded and shows an opened one as downloading until it arrives), `AppControlHandler` (the `ControlHandling` implementation), `StylingPipeline`, `VisualModel` (the last parse, the edits made since and the one answer about how each character is shown, with the marker pairs, redraw ranges and shifted style runs derived from them; `VisualModel+Reveal` decides which elements are revealed), `RevealState` (the revealed identities and the events that change them), `EditRuleGate` (which edit rules apply in Visual and in Markdown, and whether the key rules and formatting commands apply to an edit), `FormatState` (the checked states of the Format submenu from the selection and the styling), `AccessibleText` (the displayed text per line for VoiceOver, with a placeholder per symbol and table) and `VisualPasteboard` (copy and paste of a Visual selection), `NoteOpenMode`, `NoteHistory` with `NotePosition`, `HistoryAvailability` and `HistoryMove` (the in-memory back and forward stacks of the notes shown in the panel and the result of a move), `LinkTarget`, `UndoSelectionLog`, `ScrollCorrection`, `AccessibleTextIndex`, `VisualLineLayout` and `VisualCodeLinePosition` (undo selection, scroll anchoring, VoiceOver text mapping, quote and code line layout; `VisualModel+Tables` answers for table grids), `VisualCursor` (where the cursor may rest in Visual and where arrow keys, vertical moves, a restored cursor and clicks put it), `EditorClick` and `ClickEvent` (also the checkbox symbol and grid cell a Visual hit maps to), `EditorPointer` (pointer shape over checkboxes and links, decided through `EditorClick`), `MenuModel`, `ActionMenu`, `PanelAction` (with `.format(FormatCommand)` and the shortcuts of the formatting commands), `PanelShortcut`, `PanelToggle`, `HotKeyBinding`, `NotesFolderSetup`, `SwitcherModel`, `SwitcherHint`, `NoteInfoModel` with `NoteInfoStatus` and `ShownNoteDetails`, `PanelOverlays`, `TagListInput`, `TagField`, `NoteReload`, `SettingsController`, `SettingsApplying`, `PanelSettings`, `PanelOpacity`, `FolderNotice`, `FolderChoice`, `ShortcutRecording`, `LoginItemModel`, `CreateNoteError`, `NoteMetadataEditError`, `SwitcherMessage`, `NoteExport` (the export rules: exportable text, suggested file name, notes-folder refusal, starting folder), `NoteExporter` (an actor on its own `ThreadExecutor` that renders the PDF's document and writes or moves the exported file) with `NoteExportError`, `PrintPagination` (page ranges for the PDF, D71), `EditorFontFaces`, `FixedPitchFontFamilies`, `EditorFontMenu` and `EditorFontMenuModel` (the editor font family, D51), `CommandLineToolInstallation` and `CommandLineToolInstaller` with `CommandLineToolState`, `CommandLineToolOccupant`, `CommandLineToolInstallResult` and `CommandLineToolInstallError`, `AgentSkillInstallation` and `AgentSkillInstaller` with `AgentSkillTarget`, `AgentSkillAgent`, `AgentSkillMarker`, `AgentSkillSkip`, `AgentSkillSkipReason`, `AgentSkillInstallReport` and `AgentSkillInstallError` (installing the bundled agent skill, D60) | `EMinorCore`, `EMinorCoreApple` | macOS |
| `EMinor` (app) | A thin shell: panel, editor view, editor theme (`EditorTheme`) and click handling (`EditorTextView`), Visual in the editor's text view (`App/Visual/`: `VisualEditorCoordinator`, `VisualContentStorageDelegate`, `VisualLayoutManagerDelegate`, `VisualCodeLineFragment`, `VisualSymbolAttachment`, `VisualTableAttachment`, `VisualGridCache`, `VisualScrollKeeper`, `VisualPasteboardWriter`, `VisualAccessibility`; `StorageEditCheck` in debug builds), Preview rendering, kept for the PDF export only (`PreviewTextView`, laid out offscreen, `PreviewTheme`, `PreviewTableView` and `PreviewTableAttachment` for tables, block layout fragments for code, quote and rule drawing, `NSTextView+Hit` shared hit-testing with the editor), the switcher overlay (`SwitcherView`, `SwitcherRow`, `SwitcherHintBar`, hosted by `PanelContentViewController`), the Note Info overlay (`NoteInfoView`, one of the two overlays `PanelOverlays` keeps mutually exclusive), the panel toolbar (`PanelToolbar`, D70) holding the Share button (`ShareToolbarItem`, the system share picker, D71), the switcher's search item (`SwitcherSearchItem`, a magnifier that expands into the query field) and the action menu (a "…" toolbar button and a pop-up menu, opened with `⌘K`), the Settings window (`SettingsWindowController`, SwiftUI tab views, `ShortcutRecorderView`), the Export save sheets (`NoteExportCoordinator`, with `NoteExportError+Text` for the alert text) and the PDF export (`NotePDFExporter` prints the Preview views laid out offscreen, `PaginatedPrintView` gives AppKit the page rectangles from `PrintPagination`, D71), the About panel (`AboutPanelController`, the standard panel with the repository link, D68), menu bar, hotkey registration, all user-facing strings; bundles the `eminor` CLI at `Contents/Helpers/eminor` and the agent skill (`Skills/eminor/`) at `Contents/Resources/Skills/eminor` | `EMinorCore`, `EMinorCoreApple`, `EMinorAppCore` | macOS |

Built so far: `EMinorCore` with `Markdown/` holding `MarkdownStyler` (style runs, task checkboxes and links from a note body, parsed through `MarkdownDocumentParser` with `swift-markdown`), `PreviewRenderer` (the `PreviewDocument` behind the PDF export and copy, D56), `CodeHighlighter` and `CodeLanguage` (keyword, string, number and comment spans in fenced code blocks, D52), the Visual types (`VisualMarkup`, `VisualDisplay`, `VisualText`, `HiddenMarkerEdit`, `TableCellRenderer`; the editing commands `LineStructure`, `Formatting`, `LocalInlineStructure`, `ListKeys`, `BlockReturn`; the display core of the visual editor, shown by the app through `VisualModel`) and `TextOffsets` (the one String / UTF-8 / UTF-16 offset helper), `FolderChange` and `FolderEvent`, `ConflictVersionSource` with `NoConflictVersions`, including the control protocol types (`ControlCommand`, `ControlResult`, `ControlResponse`, `ControlError`, `ControlHandling`); `EMinorCoreApple` with `CoordinatedFileAccess`, `ControlServer`, `ControlClient`, `ConfigWatcher`, `FolderWatcher` and `ICloudConflictVersions`; `EMinorCLIKit` and `eminor` with the data and `config` commands and the UI commands (`panel show|hide|toggle`, `note open`, `note new --open`) that reach the app through `AppConnection`, which launches the app when needed; `EMinorTestSupport` (with `ManualClock`, `FakeConflictVersions`, `FakeContentAvailability` and `GatedFileAccess`); `EMinorAppCore` (`EditorSession`, `AppControlHandler`, `StylingPipeline`, `NoteHistory`, `NotePosition`, `HistoryAvailability`, `HistoryMove`, `LinkTarget`, `EditorClick`, `EditorPointer`, `StylingApplication`, `MenuModel`, `ActionMenu`, `PanelAction`, `PanelShortcut`, `PanelToggle`, `HotKeyBinding`, `NotesFolderSetup`, `SwitcherModel`, `SwitcherHint`, `NoteInfoModel`, `PanelOverlays`, `TagListInput`, `SettingsController`, `SettingsApplying`, `ShortcutRecording`, `LoginItemModel`, `FolderNotice`, `FolderChoice`, `PanelSettings`, `PanelOpacity`, `EditorFontFaces`, `FixedPitchFontFamilies`, `EditorFontMenu`, `EditorFontMenuModel`, `AgentSkillInstallation`, `AgentSkillInstaller`, `AgentSkillTarget`, `AgentSkillMarker`, `NoteExport`, `NoteExporter`, `NoteExportError`, `PrintPagination`, `VisualModel`, `VisualCursor`, `RevealState`, `EditRuleGate`, `FormatState`, `AccessibleText`, `VisualPasteboard`); `EMinorCore` also holds `FuzzyMatch` and `SwitcherRanking` for the switcher; and the app skeleton `EMinor.app` (menu-bar item, floating panel with the global hotkey, editor with markdown styling, checkbox toggling and `⌘`-click links, Visual shown in the editor's text view and a Markdown mode switched with `⇧⌘E` (`App/Visual/`), banners, notes folder picker, control server, quit with save-failure alert, and the switcher overlay in the panel with fuzzy search, open, create and tag editing). The About panel (`AboutPanelController`), the Settings window, live config reload and launch at login are built (`SettingsController`, `ConfigWatcher`, `ShortcutRecording`, `LoginItemModel`, `App/Settings`). The `eminor` CLI is bundled in `EMinor.app` and linked to `~/.local/bin` by "Tools ▸ Install Command-Line Tool…" (`CommandLineToolInstaller`). The agent skill (`Skills/eminor/`) is bundled and copied to `~/.claude/skills/eminor` and `~/.agents/skills/eminor` by "Tools ▸ Install Agent Skill…" (`AgentSkillInstallation`, `AgentSkillInstaller`, D60). Until the app runs, the UI commands fail with `app_unreachable`.

`EMinorCoreApple` wraps its sources in `#if canImport(Darwin)`, and `EMinorCLIKit` depends on it only on macOS and iOS, so `swift build` works on Linux for the whole package.

`EMinorCore` never imports AppKit, UIKit, Combine, CryptoKit, `NSFileCoordinator` or `NSFileVersion`. Platform-specific behaviour enters through protocols:

- `FileAccessCoordinating`: wraps every read, write and move of a note file, running the body once with the URL to use. A move's body returns whether it moved the file and `coordinateMoving` returns that value, so a coordinator announces only moves that happened (a trash candidate taken by another writer is not moved). Default is a pass-through (`PassThroughFileAccess`); the Apple layer wraps it in `NSFileCoordinator` (`CoordinatedFileAccess`, see [File coordination](#file-coordination))
- `ConflictVersionSource`: asks whether a note has unresolved conflict versions and lets the store decide per version (copy, resolve without a copy, or leave) while the adapter lists and resolves them. Default is `NoConflictVersions` (Linux, the CLI); the Apple layer wraps `NSFileVersion` (`ICloudConflictVersions`, D59)
- `FileContentAvailability`: tells whether a note's content can be read without waiting for a download and asks the provider to start one. Default is `LocalFileContent` (everything is local: Linux, tests); the Apple layer checks the dataless flag with `lstat`, which does not materialise the file, and requests downloads with `startDownloadingUbiquitousItem` (`DatalessContentAvailability`, D69). The store checks before it reads a note, lists one that is not downloaded by filename (`NoteSummary.isDownloaded`) and leaves its content to `fetchContent(of:)`, which reads the note through file coordination on a `ThreadExecutor` created for that call, so a long download holds neither the store's actor nor a pool thread. The app requests downloads of the listed notes once per folder and of an opened note at once; the CLI requests none, and `eminor note cat` waits for the note
- `Clock` / `now` provider: owned by the store and the app; the store takes `now`, the local `timeZone` and the random source in its initialiser, and value types in `EMinorCore` (`NoteDocument`, `NoteID`, `Slug`) take them as parameters, so tests control time and randomness

There is no store protocol: `FolderStore` is the only store, and tests run it against temporary directories. A protocol is introduced together with a second store implementation.

## Folder store

`FolderStore` owns one notes root. It scans the root into an in-memory index of `NoteSummary` values (path, owned `id`, title, tags, effective dates) and loads, saves, creates, moves and trashes notes. It resolves the root's symbolic links once, never follows a symbolic link inside the root, and resolves every incoming path against directory listings, so a path spelled differently from the disk (case, Unicode normalisation) names the file on disk and never creates a second index entry. "A file exists" means a byte-identical directory entry, never `fileExists`, which ignores case on APFS.

File primitives, from Foundation only so they build on Linux:

- **Replace:** write a temporary file `.eminor-<random>.tmp` in the replacement directory `FileManager` offers for the target (outside the root), then `replaceItemAt`. When that directory would be inside the root, the temporary file goes next to the target instead
- **Claim a new name:** inside one coordinated write on the candidate, create an empty placeholder exclusively (`O_CREAT | O_EXCL`), check that it is still empty, and replace it with the content. A taken name, or a placeholder another writer has filled, moves on to the next suffix
- **Move without replacing:** check the target folder for a clashing name (case- and normalisation-insensitive), then rename with `moveItem` inside one coordinated move. `moveItem` refuses an existing destination, and a rename keeps the file's identity for sync providers and file presenters. A case- or normalisation-only rename that the volume reports as an existing name goes through a hidden `.eminor-<random>.tmp` name in the same folder (see D27). Trash uses the same rename but walks the suffix candidates instead of failing on a taken name

`save` serialises the note first and returns without touching the disk when the bytes equal the bytes last read or written. Otherwise reading the file, comparing it with those bytes and replacing it all run inside one `coordinateWriting` block: different bytes are a `conflict`, a missing file is `notFound`, and nothing is written in either case.

Duplicate IDs are settled by the index: one comparator (effective `created`, then birth time, then path) picks the owner on the first scan and whenever an owner leaves the index or loses its `id`; otherwise an owner keeps its `id` for the session. A newly seen or saved path takes over the owner's entry only when it is the same file (same volume and file number), as after a rename the index has not seen yet; a copy never does. A save assigns a new `id` only when the index says another file owns the note's `id`.

Queries for the CLI (and later the app) work on the index, so callers `scan()` first:

- **Ref resolution** (`resolve`): a full UUID owned by an indexed note, then a note file at the path (`.md` optional, matched like `load`), then the owners whose `id` ends with the suffix. Several suffix matches are `ambiguousRef`, none is `unknownRef`. A duplicate is reachable only by its path
- **Filtering** (`summaries(matching:)`): a `NoteFilter` of a folder (subfolders included, resolved against the disk, a missing folder gives nothing) and tags (nested tags included, compared as tags, without accent folding). Ordered by effective `updated`, newest first, then path
- **Search** (`search(_:filter:)`): `SearchQuery` splits the text into folded words and `#tag` filters. Every candidate the filter leaves is read through `FileAccessCoordinating` on each search; there is no body index yet. A note matches when every word occurs in its title or body. Folding (`SearchText`) is lowercasing, canonical decomposition, removal of the combining diacritical mark blocks and recomposition to NFC (which keeps `하` ≠ `한` and `か` ≠ `が`), so it behaves the same on Linux. Each note is read and parsed in full; its body is then folded line by line, and folding stops once every word and the first matching line are found. A note gone since the scan is left out; one that cannot be read is matched on its title only. The loop checks for cancellation between notes
- **Doctor** (`diagnose`): a `DoctorReport` built from the index (unreadable, empty, invalid frontmatter, conflict notes, duplicate and missing IDs, each note in the first list that applies), plus a walk of the same folders the scan visits for leftover `.eminor-*.tmp` files. It writes nothing
- **ID fix** (`assignID`): gives a note a new `id` through the same write path as `save`, only when it has none or another file owns it; otherwise it returns the existing `id` without writing. Invalid frontmatter is `frontmatterInvalid`, and a file that changed since it was read is a `conflict`

## CLI

`eminor` is two lines: it builds `CLIContext.live()` and exits with `CLI.run(arguments:context:)`. Everything else lives in `EMinorCLIKit`, so commands run in process in tests.

- **`CLIContext`** carries everything an invocation touches outside itself: home and current directory, environment, a stdin reader, stdout and stderr sinks, clock, time zone, random source, file access and the help width. `live()` is the only place that reads `ProcessInfo`, `Bundle.main`, the `FileManager` directories, `Date.now`, `TimeZone.current` or the standard file handles; it uses `CoordinatedFileAccess` on macOS and iOS and `PassThroughFileAccess` elsewhere
- **Launching the app.** `AppLauncher.launchTarget(executableURL:)` maps the CLI's executable path (links resolved)  to the bundle to launch: a CLI inside `<name>.app/Contents/Helpers/eminor` starts that bundle (`open <bundle>`), any other CLI starts the app by bundle ID (`open -b app.eminor.EMinor`), so a linked CLI and the app it starts are the same build (D48)
- **Parsing and execution are separate.** ArgumentParser types only parse. `CLI.run` parses with `RootCommand.parseAsRoot`, then calls the leaf's `EMinorCommand.execute(in:output:)`, which throws a typed `CLIError` or returns a `CommandStatus` (a command that reports its own failures, such as `doctor --fix`, returns `.failure` after printing its report). Help, `--version` and completion scripts go to stdout with exit 0; usage errors exit 1 as `invalid_argument`
- **Global options** (`--dir`, `--json`) are an option group in every leaf command, so they go after the subcommand
- **Notes root** (`NotesRoot`): `--dir`, then `EMINOR_DIR`, then `notesDir` from the config file. The config file is read only when a value is needed from it, so a broken file never blocks a command that has `--dir` or `EMINOR_DIR`; its warnings go to stderr. Paths reported relative to the root are relativised against the root with symbolic links resolved, the root the store works in
- **One store per invocation.** Every note command creates a `FolderStore` and scans the root before it runs, because refs, list, search and the duplicate-ID decision in `save` need the index; `note new` skips the scan, since `create` assigns a fresh `id` and checks names on disk (D30)
- **Output** is the only writer to the stdout and stderr sinks. Text mode prints results on stdout and `warning: …` / `error: …` on stderr; `--json` prints results and errors as JSON on stdout, built as `JSONValue` (explicit `null`s) with sorted keys
- **Errors** (`CLIError`) carry the spec's error code, a user-facing message and the exit code: 2 for `not_found` and `ambiguous`, 1 for everything else. Core errors map through their `code`; an unexpected error becomes `io_error` without exposing its description

## File coordination

`CoordinatedFileAccess` (`EMinorCoreApple`) implements `FileAccessCoordinating` with a fresh `NSFileCoordinator(filePresenter: nil)` per call (D31):

- **Read:** `.withoutChanges`. A scan reads every note, and a plain coordinated read would make every app with the note open save it on each command
- **Write:** `.forMerging`, the one point where other apps are asked to save. The store compares disk content with what it read inside the coordinated write, so unsaved text in another app turns into a `conflict` error instead of an overwrite
- **Move:** the source `.forMoving`, the destination with no options, since the store never replaces an existing destination and a case-only rename targets the note itself. Presenters hear `item(at:didMoveTo:)` only when the body reports that it moved the file. `item(at:willMoveTo:)` is not sent: it exists to extend sandbox access to the destination, which a process without a sandbox does not need, and it logs a failure on stderr for every move
- A coordination failure is `StoreError.io` with the reason "coordinate file access"; errors thrown by the body come out unchanged

Reading a note that iCloud has evicted downloads it and waits for the network. The store avoids that through `FileContentAvailability` (see the protocol list below): a scan lists a note that is not downloaded by filename and does not read it (D69).

## Data flow

**Editing in the app**

```
keystroke → NSTextView ─┬→ EditorSession.edit(text, revision) → autosave 500 ms → FolderStore.save / saveKeepingConflict
                        │                                                         → FileAccessCoordinating
                        │                                                         → atomic write
                        └→ StylingPipeline.request(text, generation) → MarkdownStyler (off the main actor)
                              → every finished parse, tagged with its generation (D40)
                              → attributes (the app applies a parse for the current text only; the Visual editor
                                feeds VisualModel.accept, which shifts runs through the edits made since)
```

Styling delivery: a finished parse is always delivered with the generation of the text it parsed, even when newer text already waits. `VisualModel` takes a parse older than its text and moves its hidden ranges and style runs through the edits made since (`VisualEditChanges`), so under continuous typing the display lags by at most one parse. A restyle (font or theme change) carries a token of its own and supersedes the parses in flight. A parse older than the model's base, than the last whole-text replacement or than a synchronous styling is rejected. The storage reports each edit to `VisualModel.textDidChange(editedRange:changeInLength:newLength:)`. `App/Visual/VisualEditorCoordinator` owns the `VisualModel` and feeds it from `NSTextStorage.didProcessEditingNotification`; the content storage delegate (`VisualContentStorageDelegate`) turns it into same-length display paragraphs, redraws are attribute-only over `VisualModel.redrawRanges`, and every edit goes through `shouldChangeText` (`EditRuleGate`, `UndoSelectionLog`). See D40 and D74.

`EditorSession` (`@MainActor`) owns the open note, the editor text and the save pipeline. The view replaces its text only for a new `reloadRevision` (load, reload, note switch), never for the user's own edits, so typing keeps the selection and undo. A new note lives in memory until its first line is finished, or until it is left (D39).

**Modes** (`⇧⌘E`)

The mode is `EditorSession` state, never stored; `NoteOpenMode` resolves the mode a note opens in from the `openNotesIn` setting. Visual and Markdown show the same text in the same text view, so a switch redraws the display through the pipeline above and keeps the cursor, selection, undo history and top line. The Preview rendering (`PreviewRenderer` → `PreviewDocument` → `PreviewTextView`) runs only for the PDF export (`NoteExporter`, `NotePDFExporter`) and for the rich text of a copy.

**Switcher search** (`⌘P`)

```
SwitcherView field → SwitcherModel.setQuery → SwitcherRanking.rank (main actor, titles and folders pre-folded) → FuzzyMatch → results
FolderWatcher → FolderChange → EditorSession → FolderStore.apply → indexRevision → SwitcherModel.refresh → new SwitcherRanking
SwitcherModel.toggle (folder not watched) → EditorSession.rescanIndex → FolderStore.scan → indexRevision → SwitcherModel.refresh
↵ / ⌘↵ / ⌘T → EditorSession.openExisting / createNote / setTags (on the operation chain)
```

Ranking is synchronous so `↵` always acts on the results of the query on screen (D43). Opening the switcher shows the last list; while the folder is watched it reads the index only (D57), otherwise it also rescans in the background (D44).

**CLI data command** (`eminor note append`, works without the app)

```
eminor → CLI.run → command.execute → NotesRoot → FolderStore.scan → load → save → CoordinatedFileAccess → atomic write
                                                                                                             │
                                                    app (if running) ◄── FSEvents notification → reload or conflict handling
```

See [CLI](#cli) for each step.

**CLI UI command** (`eminor note open`)

```
eminor → ControlClient → eminor.sock → ControlServer → ControlHandling (app) → panel shows the note
         (on the default path, launches the app and pings until it answers, then sends once more)
```

**External change** (iPhone edit synced by iCloud, another editor)

```
iCloud / other app → file changes → FolderWatcher (FSEvents) → FolderChange → FolderStore.apply (added paths before removed ones) → index updated
                                                → EditorSession.checkStep on every batch
                                                → ConflictVersionSource lookup for the batch's notes (metadata-only ones too) and after full scans
                                                → flagged notes: FolderStore.keepConflictVersions → conflict notes written, versions resolved (D59)
                                                → open note clean: reload
                                                → open note dirty: conflict policy
```

## Concurrency model

- Swift 6 language mode with strict concurrency checking
- `FolderStore` is an `actor`: all file operations and index mutations are serialised per store. File I/O is synchronous `FileManager` work inside the actor, so it never runs on the main actor. The actor runs on its own `ThreadExecutor` thread, so a coordinated read, write or move that waits for another process (iCloud, another editor) blocks that thread and never one of the shared cooperative pool's few threads (D65). The conflict-version lookup is `nonisolated` and stays on the pool: it does not coordinate and returns promptly
- `EditorSession` runs every operation (open, new, autosave, save now, trash, panel shown, folder change, quit) on one serial chain: each awaits the one before it, and operations call internal steps, never another public operation. Every edit carries the `reloadRevision` the view last applied, and an edit with an older revision is dropped, so a keystroke made against a previous note never reaches the next one. Leaving a note saves until no newer edits exist, then swaps notes without suspending in between
- `FolderStore.discardIfEmpty` removes a session-created empty note inside `coordinateWriting`, which already flushes other writers' edits first, so `FileAccessCoordinating` needs no delete method (D39)
- UI lives on the `@MainActor`. The editor calls the store asynchronously and never blocks the main thread on disk or iCloud
- `StylingPipeline` parses in the background on a `ThreadExecutor` thread of their own (the `@concurrent` parse runs under `withTaskExecutorPreference`), so a long parse never holds a thread of the shared pool; `styleNow` runs synchronously on the main actor for a note switch. `make test-strict` runs the tests on a one-thread pool, so any call that blocks a pool thread hangs there instead of only on machines with few cores (D65)
- `NoteExporter` is an `actor` on its own `ThreadExecutor`, like `FolderStore`: rendering a note's `PreviewDocument` and writing or moving the exported file never run on the main actor or the shared pool. Laying out and printing the PDF needs AppKit views and runs on the main actor in `NotePDFExporter` (D71)
- `ControlServer` is event-driven: dispatch sources on non-blocking descriptors, with one owner per descriptor that closes it exactly once. The handler runs in a `Task`, and the app's `ControlHandling` hops to the `@MainActor` for UI commands
- `ControlClient` runs one exchange on its own queue under a single deadline; nothing blocks the main actor

## Cross-process safety

The app and the CLI are separate processes writing the same folder. Safety comes from the file system, not from locking:

- New files are claimed with an exclusive empty placeholder (`O_CREAT | O_EXCL`) that is filled only while still empty, so two processes cannot create the same filename
- Content writes are atomic replaces, so readers never see partial files
- Before overwriting, the store compares the file on disk with what it loaded, inside the same coordinated write as the replace; a mismatch triggers the conflict policy instead of a blind overwrite. Without file coordination a small window between comparison and replace remains
- Moves are renames that refuse an existing destination, so a move never replaces another file

## Configuration

`~/.config/eminor/config.json`, shared by the app and the CLI. See [spec/settings.md](spec/settings.md).

`ConfigFile` (raw document), `UserSettings` (typed view with warnings) and `ConfigStore` (path, load, read-modify-write update) live in `EMinorCore`. The config file is outside the notes folder and is not synced, so it skips `FileAccessCoordinating` and the conflict policy. Writes are atomic but not locked: simultaneous changes from the app and the CLI can lose one.

### Folder watching

`FolderWatcher` (`EMinorCoreApple`) runs an FSEvents stream on the notes root and merges pending changes under a `Mutex`, signalling the consumer through a stream; it flushes after starting so no event is missed (D57). `EditorSession` starts the watcher before the initial scan, and a consumer task applies each change to the index on the operation chain and then re-checks the open note. The stream is set up on the main actor at folder selection: the work is a few bounded calls, and starting it there is what guarantees that a change during the initial scan is not lost. Changes that only touch a note's metadata are reported separately (`metadataOnly`): they re-read nothing and only trigger the conflict-version lookup (D59).

### Live configuration in the app

`ConfigWatcher` (`EMinorCoreApple`) watches the config file with kqueue sources on the file and the nearest existing directories and emits a change event after each filesystem event, rebuilding its watch set every time (D45). `SettingsController` (`EMinorAppCore`, `@MainActor`) debounces the events by 250 ms on an injected clock, reloads the file on a serial operation chain and calls `apply(_:)`, which passes to a `SettingsApplying` implementation (`AppController`) only the keys whose value changed since the file was last read. The first apply after launch applies every key. Writes from the Settings window (`setAppearance`, `setEditorFont`, `setFontSize`, `setHidesOnDeactivate`, `setHotKey`, `chooseNotesFolder`) go through the same chain and the same apply path; the hotkey is registered and the folder switched before the file is written, and the key is then marked as applied so it is not applied twice. A newer-version or unusable file refuses every write (`SettingsChangeError`).

A `notesDir` change from outside is applied through the session. When the open note cannot be saved, the old folder stays open, `folderNotice` becomes `.switchPending` and `EditorSession.onNoteSaved` (called after every successful save of the open note) makes the controller retry the switch. The notice is shown under the panel banner and in Settings → General.

The Settings window is an `NSWindow` with a toolbar-style `NSTabViewController` hosting one SwiftUI view per tab (D46). `ShortcutRecording` turns a key event into a `Shortcut` through a `KeyboardLayout`, so the key pressed is the key registered; `SettingsController.beginRecordingShortcut` suspends the global hotkey while the recorder listens. `LoginItemModel` wraps `LoginItemService` (`SMAppService` in the app) for the launch at login toggle.

The Font pop-up in Settings → Appearance is decided in `EMinorAppCore`. `FixedPitchFontFamilies.load()` lists the installed fixed-pitch families through Core Text off the main actor. `EditorFontMenuModel` holds the list; `SettingsWindowController` calls `refresh()` each time the window becomes key, and only the latest load publishes. `EditorFontMenu.items` turns the list, the configured font and whether it is installed into the entries. `EditorFontFaces` resolves a family by exact name and builds bold and italic faces with fallback, and the editor and the pop-up both use it, so "(not installed)" means the editor falls back to the system monospaced font.

## Build

- `Package.swift` defines `EMinorCore`, `EMinorCoreApple`, `EMinorAppCore`, `EMinorCLIKit`, `eminor`, `EMinorTestSupport` and the test targets `EMinorCoreTests`, `EMinorCoreAppleTests`, `EMinorAppCoreTests` and `EMinorCLIKitTests`. `EMinorCLIKit` is also a library product, which the Xcode tool target links. `swift run eminor …` runs the CLI during development
- `Package.resolved` is committed, so dependency versions are reproducible
- `project.yml` (XcodeGen) defines shared build settings at project level, the app target `EMinor`, which depends on the local package, and the command-line tool target `EMinorCLITool` (product `eminor`, built from `Sources/eminor` against the `EMinorCLIKit` product). The app copies and signs the tool into `Contents/Helpers` (D48). The app also bundles the repository folder `Skills/` (the agent skill, `SKILL.md` and `reference.md`) as a folder resource. The `.xcodeproj` is generated, not committed
- macOS 26+, Swift 6, local signing
