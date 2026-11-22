# Architecture

## Modules

```
EMinor.app ─────────────► EMinorCoreApple ──► EMinorCore ──► swift-markdown
                                 ▲                ▲
eminor ──► EMinorCLIKit ─────────┴────────────────┘
                │
                └──► swift-argument-parser
```

| Module | Responsibility | Depends on | Platforms |
|---|---|---|---|
| `EMinorCore` | note model (`NoteDocument`, `NoteMetadata`), `NoteStore` protocol and `FolderStore`, in-memory index, search, slugging, UUIDv7, frontmatter parsing/writing, `MarkdownStyler`, `ControlProtocol` types, config file (`ConfigFile`, `UserSettings`, `ConfigStore`) | `swift-markdown` | macOS, iOS, Linux |
| `EMinorCoreApple` | Folder watching (FSEvents), `NSFileCoordinator`-backed file access, iCloud download requests, iCloud conflict versions | `EMinorCore` | macOS, iOS |
| `EMinorCLIKit` | ArgumentParser command tree, output formatting, socket client, app launching | `EMinorCore`, `EMinorCoreApple` (macOS only), `swift-argument-parser` | macOS (Linux later) |
| `eminor` | Thin executable calling `EMinorCLIKit` | `EMinorCLIKit` | macOS |
| `EMinor` (app) | Panel, editor, switcher, menu bar, hotkey, `ControlServer` | all of the above except the CLI | macOS |

`EMinorCore` never imports AppKit, UIKit, Combine, CryptoKit, `NSFileCoordinator` or `NSFileVersion`. Platform-specific behaviour enters through protocols:

- `FileAccessCoordinating`: wraps every note read and write. Default is a pass-through; the Apple layer wraps it in `NSFileCoordinator`
- `Clock` / `now` provider: owned by the store and the app; value types in `EMinorCore` (`NoteDocument`, `NoteID`, `Slug`) take `now` and the random source as parameters, so tests control time and randomness

## Data flow

**Editing in the app**

```
keystroke → NSTextView → MarkdownStyler (restyle attributes)
                       → debounce 500 ms → FolderStore.save(note)
                                             → FileAccessCoordinating
                                             → atomic write
```

**CLI data command** (`eminor note append`, works without the app)

```
eminor → EMinorCLIKit → FolderStore → atomic write
                                         │
                 app (if running) ◄── FSEvents notification → reload or conflict handling
```

**CLI UI command** (`eminor note open`)

```
eminor → socket client → eminor.sock → ControlServer (app) → panel shows the note
         (launches the app and retries if the socket is not there)
```

**External change** (iPhone edit synced by iCloud, another editor)

```
iCloud / other app → file changes → FSEvents → FolderStore re-reads → index updated
                                                → open note clean: reload
                                                → open note dirty: conflict policy
```

## Concurrency model

- Swift 6 language mode with strict concurrency checking
- `FolderStore` is an `actor`: all file operations and index mutations are serialised per store
- UI lives on the `@MainActor`. The editor calls the store asynchronously and never blocks the main thread on disk or iCloud
- `ControlServer` accepts connections on a background task and hops to the `@MainActor` for UI commands

## Cross-process safety

The app and the CLI are separate processes writing the same folder. Safety comes from the file system, not from locking:

- New files are claimed atomically (`O_EXCL` / `link()`), so two processes cannot create the same filename
- Content writes are atomic replaces, so readers never see partial files
- Before overwriting, the store compares the file on disk with what it loaded; a mismatch triggers the conflict policy instead of a blind overwrite

## Configuration

`~/.config/eminor/config.json`, shared by the app and the CLI. See [spec/settings.md](spec/settings.md).

`ConfigFile` (raw document), `UserSettings` (typed view with warnings) and `ConfigStore` (path, load, read-modify-write update) live in `EMinorCore`. The config file is outside the notes folder and is not synced, so it skips `FileAccessCoordinating` and the conflict policy. Writes are atomic but not locked: simultaneous changes from the app and the CLI can lose one.

## Build

- `Package.swift` defines `EMinorCore`, `EMinorCoreApple`, `EMinorCLIKit`, `eminor` and their tests
- `project.yml` (XcodeGen) defines the app target, which depends on the local package. The `.xcodeproj` is generated, not committed
- macOS 26+, Swift 6, local signing
