# eminor CLI: data and config commands

## Overview

- Second half of the CLI data commands slice: the `eminor` executable on top of the `EMinorCore` API from `docs/plans/20261123-cli-core-support.md` (Plan A, see its Public surface). **Starts after Plan A is merged**; if Plan A's public API changed during implementation, update Technical Details here first
- Adds the package targets `EMinorCoreApple` (only the `NSFileCoordinator`-backed file access for now), `EMinorCLIKit` (commands, output, configuration) and `eminor` (thin executable), a non-product `EMinorTestSupport` target, and the approved `swift-argument-parser` dependency
- Commands: `note list/new/cat/append/write/tag/mv/rm`, `search`, `folder list`, `doctor [--fix]`, `config path/list/get/set/unset`, with text and `--json` output, the spec's error codes and exit codes
- After this plan the CLI is usable on a real notes folder without the app, and every access it makes to a note file is coordinated with iCloud and other coordinated writers
- Out of scope:
  - UI commands (`panel *`, `note open`, `note new --open`), the socket client, `--socket`, `EMINOR_SOCKET`, app launching: control-protocol slice. `--open` and `--socket` are not accepted yet
  - installing the binary into the app bundle and the `~/.local/bin` symlink: app slice
  - `EMinorCoreApple` folder watching, `NSFilePresenter`, iCloud download requests and conflict versions: app and sync slices. Known gap until then: reading a note that iCloud has evicted downloads it, so a command can wait on the network (D30)
  - shell completion beyond what ArgumentParser generates by itself (`--generate-completion-script`)

## Context (from discovery)

- Specs: `docs/spec/cli.md` (commands, refs, output, exit and error codes), `docs/spec/settings.md` (CLI section, Invalid configuration table, Values), `docs/spec/sync-and-conflicts.md` (CLI and app writing at the same time, scanning never waits for the network)
- Core API used:
  - Plan A: `FolderStore.resolve`, `summaries(matching:)`, `search(_:filter:)`, `diagnose()`, `assignID(_:)`, `NoteFilter`, `SearchQuery`, `SearchMatch`, `DoctorReport`, `NotePath(withOptionalExtension:)`, `NoteDocument.appendToBody` / `updateTags`, `NoteEditError.code`
  - existing public: `FolderStore` (`init(root:fileAccess:now:timeZone:random:)`, `scan`, `load`, `save`, `create`, `move`, `trash`, `summary(at:)`), `LoadedNote` (`path`, `document`), `NoteDocument.serialized()`, `NoteSummary`, `NotePath` (`folder`, `filename`, `description`), `NoteID.shortID`, `Tag(_:)`, `StoreError.code`, `JSONValue`
  - made public by Task 2 of this plan: `Timestamp.format`, `NotePath.filenameStem`, a body-with-title helper (lines stay inside the core)
  - config: `ConfigStore(homeDirectory:)` (`fileURL`, `load()`, `update(_:)`, which writes nothing when the bytes are unchanged), `ConfigFile.set/unset`, `UserSettings(file:homeDirectory:)` (typed values, `warnings`, `isReadOnly`, `source(of:)`), `SettingKey`, `SettingsWarning`, `ConfigError.code`, `SettingValueError.code`
  - `FileAccessCoordinating` with `PassThroughFileAccess`; `FileOperations.move` and `moveUnderFreeName` are its only `coordinateMoving` callers, and `moveUnderFreeName`'s body returns `false` without moving when the candidate name is taken
- Test support: `Tests/EMinorCoreTests/TestSupport.swift` (155 lines). `expectSameBytes`, `SeededGenerator`, `withTemporaryRoot`, `isTemporaryVolumeCaseSensitive` and `writeNoteFile` use only public API; `RecordingFileAccess`, `fileIdentity`, `makeStore` rely on internals
- Conventions (AGENTS.md): `print` only in the CLI's output layer, results on stdout, diagnostics on stderr; user-facing messages say what happened and what to do, never internal type names; `~` expanded only where configuration is read; lines split only with `LineIterator`; `.treatAllWarnings(as: .error)` on every target; Swift 6 strict concurrency; no `@unchecked Sendable` without a reason

## Development Approach

- **testing approach**: TDD — write the tests for each task from the spec first, watch them fail, then implement
- complete each task fully before moving to the next
- make small, focused changes
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
  - tests are not optional - they are a required part of the checklist
  - write unit tests for new functions/methods
  - write unit tests for modified functions/methods
  - add new test cases for new code paths
  - update existing test cases if behavior changes
  - tests cover both success and error scenarios
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run tests after each change
- Task 1 records the decisions made while planning in the specs; a rule that changes during implementation is updated in the task that changes it (AGENTS.md)
- Task 3 is a refactoring commit on its own, with every existing test passing

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as `@Test(arguments:)`
- **Commands are tested end to end in process:** `CLI.run(arguments:context:)` with a test `CLIContext` (temporary home and notes root from `withTemporaryRoot`, an explicit environment dictionary, stdin data, captured stdout and stderr, time zone `TimeZone(secondsFromGMT:)`, `SeededGenerator`, `PassThroughFileAccess`). Tests assert the exit code, stdout and stderr exactly, and the files on disk
- **Deterministic dates:** the harness clock is fixed in 2100. Effective `updated` is the later of frontmatter `updated` and the file's mtime, so notes the command writes always show the clock's time rather than the wall clock. Fixture notes written by tests set a past mtime explicitly, and fixtures whose `created` is asserted carry a frontmatter `created` (otherwise the effective `created` can come from the wall-clock birth time)
- **Help text** is asserted with `terminalColumns` fixed at 80, so results do not depend on the terminal running the tests
- JSON output is asserted by decoding it (`JSONSerialization`) and comparing values, plus one byte-exact test of the encoder settings
- No test touches the real home directory, config file or notes folder, and none spawns the built binary
- Permission-based fixtures restore permissions before the temporary root is removed and are guarded with `@Test(.enabled(if: getuid() != 0))`
- `EMinorCoreApple` is tested against temporary directories with a real `NSFileCoordinator` (review fix: a `RecordingFilePresenter` is registered in two tests, to observe move announcements and a failed coordination), plus one run of `FolderStore` create, save, move and trash through it; its tests are wrapped in `#if canImport(Darwin)`
- No e2e tests: no UI in this slice
- Commands: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- **Thin parsing, testable execution.** ArgumentParser types only parse. Every leaf command conforms to an internal `EMinorCommand` protocol, `func execute(in context: CLIContext, output: Output) async throws(CLIError)`. `CLI.run(arguments:context:) async -> Int32` parses with `RootCommand.parseAsRoot(arguments)`, runs the leaf command, and turns every error into a message and an exit code. The executable is two lines: build `CLIContext.live()` and `exit(await CLI.run(arguments: Array(CommandLine.arguments.dropFirst()), context:))`. No global state, no singletons, no `print` outside `Output`
- **`CLIContext`** carries everything that touches the outside world: home and current directory, environment variables, a stdin reader, stdout and stderr sinks, clock, time zone, random source and file access. `live()` is the only place that reads `ProcessInfo`, `FileManager` home and current directory, `Date.now`, `TimeZone.current` or the standard file handles
- **One store per invocation.** Note commands resolve the notes root, create a `FolderStore` over it and `scan()` before doing anything else, except `note new`: `create` assigns a fresh `id`, checks names on disk and indexes its own note, so quick capture never reads the whole folder. Every other command needs the index: ref suffixes, list and search, and `save` deciding whether an `id` is a duplicate. Recorded as D30 with its costs
- **Core stays the owner of note rules.** Timestamp formatting, filename stems and the title-heading rule are made public in the core (Task 2) rather than re-implemented in the CLI; line splitting itself stays internal to the core
- **File coordination on Apple platforms.** `CLIContext.live()` uses `CoordinatedFileAccess` from `EMinorCoreApple` under `#if os(macOS) || os(iOS)`, otherwise `PassThroughFileAccess`. `EMinorCLIKit` depends on `EMinorCoreApple` only on those platforms (`.when(platforms:)`), and `EMinorCoreApple`'s sources are wrapped in `#if canImport(Darwin)`, so `swift build` keeps working on Linux for the whole package. `canImport(EMinorCoreApple)` is not used: plain `swift build` builds every target into one modules directory, so on Linux an empty `EMinorCoreApple` module can exist and make it true
- **Errors.** `CLIError` wraps every failure with its spec code, its exit code (2 for `not_found` and `ambiguous`, 1 for everything else) and a user-facing message. Core errors map through their `code` properties; ArgumentParser usage errors become `invalid_argument` with exit 1, not ArgumentParser's default 64
- **Shared test support.** A non-product target `EMinorTestSupport` holds the helpers that need only public API, so `EMinorCoreTests` and `EMinorCLIKitTests` share them instead of copying them

## Technical Details

### Package

```
EMinorCore            (existing)
EMinorCoreApple       → EMinorCore                                     sources in #if canImport(Darwin)
EMinorCLIKit          → EMinorCore, EMinorCoreApple (.when(platforms: [.macOS, .iOS])), ArgumentParser
eminor (executable)   → EMinorCLIKit
EMinorTestSupport     (no dependencies)                                not a product; imports Testing, Foundation
EMinorCoreTests       → EMinorCore, EMinorTestSupport
EMinorCoreAppleTests  → EMinorCoreApple, EMinorCore, EMinorTestSupport tests in #if canImport(Darwin)
EMinorCLIKitTests     → EMinorCLIKit, EMinorCore, EMinorTestSupport
```

- `.package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0")`; `Package.resolved` is committed so builds are reproducible
- every target keeps `.treatAllWarnings(as: .error)`
- `swift run eminor …` runs the CLI during development

### Core additions (Task 2)

- `public enum Timestamp` with only `format(_:)` made `public` (`parse` and `truncated` stay internal), with `///` contract docs
- `NotePath.filenameStem` made `public`
- `public enum NoteBody { public static func withTitle(_ title: String, body: String) -> String }`: returns `body` unchanged when its first non-blank line (via `LineIterator`) is an ATX heading (`#` to `######` at the start of the line, then a space, a tab or the line end; an indented `   # x` does not count); otherwise `# <title>` followed by LF, then, when `body` is not empty, a blank line and `body`. So an empty body gives `# T\n`. The CLI rejects a title containing a line break with `invalid_argument` before calling it
- `FileAccessCoordinating.coordinateMoving` changes contract: the body returns `Bool`, whether it moved the item, and the method returns that value (non-generic). `FileOperations.move` returns `true` after a rename or respelling (it throws otherwise); `moveUnderFreeName` returns `rename`'s result. `PassThroughFileAccess` and `RecordingFileAccess` follow. This lets a coordinator announce only moves that happened

### CLIContext and CLI entry point

```swift
public struct CLIContext: Sendable {
    public var homeDirectory: URL
    public var currentDirectory: URL
    public var environment: [String: String]
    public var readStandardInput: @Sendable () throws -> Data
    public var writeStandardOutput: @Sendable (String) -> Void
    public var writeStandardError: @Sendable (String) -> Void
    public var now: @Sendable () -> Date
    public var timeZone: TimeZone
    public var makeRandom: @Sendable () -> any RandomNumberGenerator & Sendable
    public var fileAccess: any FileAccessCoordinating
    /// Width for help and usage text; `nil` lets ArgumentParser use the terminal's.
    public var terminalColumns: Int?
    public static func live() -> CLIContext
}
public enum CLI {
    /// `arguments` excludes the executable path.
    public static func run(arguments: [String], context: CLIContext) async -> Int32
}
```

- `RootCommand.configuration` is a `static let` with `commandName: "eminor"`, so usage text names the real command
- `parseAsRoot` throws for help, `--version`, `--generate-completion-script` and usage errors. `RootCommand.exitCode(for:)` tells them apart: a clean exit prints `RootCommand.fullMessage(for:columns: context.terminalColumns)` to stdout with exit 0; a usage error prints `error: <RootCommand.message(for:)>` followed by the usage ArgumentParser adds to stderr with exit 1 (review fix: ArgumentParser's own `Error: …` prefix differed from every other error), or, when `--json` is among the raw arguments, the JSON `invalid_argument` error built from `RootCommand.message(for:)` on stdout
- a parsed command that is not an `EMinorCommand` (a group such as `eminor note`, or ArgumentParser's built-in `help` subcommand as in `eminor help note`) is run with its own `run()`; the `CleanExit` it throws goes through the same handling, so groups print their help and `eminor help note` prints the help for `note`, with exit 0
- `--version` prints `EMinorVersion.current` (a constant in `EMinorCLIKit`, `0.1.0` for now); documented as `eminor --version`

### Global options

- `GlobalOptions: ParsableArguments` with `--dir PATH` and `--json`, included with `@OptionGroup` in every leaf command, so they go after the subcommand (`eminor note list --json`). ArgumentParser does not pass options given before the subcommand down to it; `cli.md` records the placement
- **Notes root:** `--dir`, then `EMINOR_DIR`, then `notesDir` from the config (already expanded by `UserSettings`). A flag or environment value may be `~`, `~/…`, absolute or relative; relative paths resolve against the current directory, because a CLI user expects `--dir .` to work (the config keeps rejecting relative paths, since the app has no working directory). `--dir ""` and `~user/…` → `invalid_argument`; `EMINOR_DIR=""` counts as unset. None set → `no_notes_root` with a hint naming `--dir`, `EMINOR_DIR` and `eminor config set notesDir`
- The config file is read only when a value is needed from it: a note command with `--dir` or a non-empty `EMINOR_DIR` never reads it, so a broken config does not block it. When it is read, each `SettingsWarning` is printed to stderr as `warning: …` (invalid value naming the key, invalid version, newer version), also with `--json`
- Paths reported relative to the root (trash paths, temporary files) go through one helper that relativises a URL against `root.resolvingSymlinksInPath()`, the root the store works in, so a root reached through a symbolic link (`/tmp`, `--dir .`, a dotfiles link) still gives relative paths, spelled as on disk

### Output

- `Output` owns stdout and stderr for one invocation and knows whether `--json` is set
- **JSON:** values are built as the core's `JSONValue`, so `null` is always explicit, and encoded with `JSONEncoder` `[.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]` plus a trailing newline, the same style as the config file. Dates are `Timestamp.format` (UTC, `Z`)
- **Note object** (`NoteJSON` from a `NoteSummary`): `id`, `shortId` (both `null` without an owned `id`, so also for a duplicate-ID note), `path`, `folder` (`""` for the root), `title`, `tags` (names as written), `created`, `updated` (effective values). After a write, when the index has no summary for the note (its attributes could not be read right after the write), the object is built from the written document instead: `id`, `tags` and title from it, `created` and `updated` from its frontmatter, which the write has just set
- **Error:** `{"error": {"code": "…", "message": "…"}}` on stdout with `--json`, `error: …` on stderr otherwise. Extra fields inside `error`: `candidates` (note objects) for `ambiguous`, `trashed` (array of `{"path", "trashPath"}`) for a partly done `note rm`. For `ambiguous` the command turns the candidate paths into summaries with `store.summary(at:)` before building the `CLIError`; in text mode they are listed on stderr as list lines
- **Local time** for text output: `yyyy-MM-dd HH:mm` from `Calendar(identifier: .gregorian)` components in the context's time zone, no `DateFormatter`
- **List line:** `<short id>  <updated, local>  <folder/><filename stem>`, notes without an owned `id` show `--------` in the id column. The path is shown rather than the title, because titles can repeat and contain anything; the title is in the JSON
- **Messages** for `SettingValueError.invalidValue(key)` describe that key's rules from `settings.md` Values (for example "fontSize must be a whole number from 10 to 32")

### Commands

| Command | Text output | JSON output |
|---|---|---|
| `note list [--folder F] [--tag T]... [--limit N]` | list lines | array of note objects |
| `note new [--title T] [--folder F] [--tag T]... [--stdin]` | full `id` | note object |
| `note cat <ref> [--raw]` | the body with LF line breaks (as `NoteDocument.body` gives it, no newline added); `--raw`: `document.serialized()`, which is byte for byte the file for a note that was only read | note object + `body` (LF); with `--raw` also `raw` |
| `note append <ref> [TEXT \| --stdin]` | nothing | note object |
| `note write <ref> --stdin` | nothing | note object |
| `note tag <ref> [--add T]... [--remove T]...` | the note's tags after the change, one per line | note object |
| `note mv <ref> (--to PATH \| --folder F)` | new path | note object |
| `note rm <ref>...` | trash path of each note, relative to the root (`.trash/work/a.md`) | array of `{"path", "trashPath"}` |
| `search <words>... [--folder F] [--tag T]... [--limit N]` | list line, then `    <line>` (trimmed) when there is a matching line | array of note objects + `line` (`null` when none) |
| `folder list` | `<count>  <folder>` per folder with notes directly in it, root shown as `.`, sorted by folder | array of `{"folder", "count"}` |
| `doctor [--fix]` | see Doctor below | see Doctor below |
| `config path` | the file path | `{"path"}` |
| `config list` | `<key>  <value>  (<source>)` per setting | object keyed by setting: `{"value", "source"}` |
| `config get <key>` | the value; an empty line for an unset `notesDir` or a disabled `hotkey` | `{"key", "value", "source"}` |
| `config set <key> <value>`, `config unset <key>` | nothing | `{"key", "value", "source"}` as stored in the file after the change (`notesDir` as written, such as `~/Notes`) |

- **Inputs:** `--stdin` reads all of stdin, which must be UTF-8 (`invalid_argument` otherwise). Tags are parsed with `Tag(_:)` (`invalid_argument` naming the tag). `--limit` must be ≥ 1. `note append` needs exactly one of TEXT and `--stdin`; `note mv` exactly one of `--to` and `--folder`; `note rm` at least one ref; `search` takes the query as one or more arguments joined with single spaces (`eminor search meeting notes`), and a blank query is `invalid_argument`. Text that starts with `-` (`eminor note append inbox -- "- buy milk"`) goes after `--`, since ArgumentParser reads it as an option otherwise; the help for `note append` and `search` says so, and says to quote `#tag`, which shells read as a comment
- **`note new`:** the body is stdin (with `--stdin`) or empty, then `NoteBody.withTitle` when `--title` is given (a title with a line break → `invalid_argument`). `--folder` and `--tag` pass to `FolderStore.create`. No scan
- **`note append` / `write` / `tag`:** load, edit the document, `save`. A save that changes nothing writes nothing (D7). `NoteEditError` → `frontmatter_invalid`
- **`note mv`:** `--to` goes through `NotePath(withOptionalExtension:)`; `--folder F` keeps the filename
- **`note rm`:** resolve every ref first (any failure → that error, nothing trashed), drop duplicate paths, then trash in order. Trash paths are the returned URLs relativised against the resolved root. A trash failure stops there: text mode prints the paths already trashed on stdout, then the error; JSON mode prints one error object whose `trashed` field lists them. The exit code is the failing error's (2 for `not_found`, 1 otherwise)
- **`config` values:** `get` and `list` show the effective value in the form `config set` accepts: `notesDir` as an absolute path with `~` expanded and no trailing `/`, `hotkey` in canonical form or empty when disabled, the rest as stored. JSON values keep their JSON types (`fontSize` number, `hideOnDeactivate` boolean, `notesDir` string or `null`). Sources: `default`, `file`, `env`, `flag`; only `notesDir` has the last two, and `config` commands accept `--dir`, so `config get notesDir --dir X` reports `flag`. `set` and `unset` report what the file holds after the change (`file` or `default`), ignoring `--dir` and `EMINOR_DIR`
- **`config set` / `unset`:** through `ConfigStore.update`; the warnings of `UserSettings` built from the resulting document (other invalid keys, invalid version) are printed to stderr like everywhere else; errors map to `invalid_argument` (`SettingValueError`), `config_invalid` (invalid, not an object, newer version) or `io_error` (unreadable file, unwritable directory, dangling symbolic link). An unknown key → `invalid_argument` listing the valid keys

### Doctor

- JSON (stable within the spec version):

```json
{
  "unreadableNotes": ["…"],
  "emptyNotes": ["…"],
  "invalidFrontmatter": ["…"],
  "conflictNotes": ["…"],
  "duplicateIDs": [{"id": "…", "owner": "…", "duplicates": ["…"]}],
  "missingIDs": ["…"],
  "temporaryFiles": ["…"],
  "fixed": [{"path": "…", "id": "…"}],
  "failed": [{"path": "…", "error": {"code": "…", "message": "…"}}]
}
```

  Paths are root-relative strings; `temporaryFiles` are relativised against the resolved root. `fixed` and `failed` appear only with `--fix`; the other keys describe the folder after the fixes
- Text: with `--fix`, `Fixed:` and `Could not fix:` sections first. Then one section per non-empty category, in the JSON order, headed `Notes that cannot be read`, `Empty notes`, `Invalid frontmatter`, `Conflict notes`, `Duplicate IDs`, `Notes without an ID`, `Leftover temporary files (may be a write in progress)`, with the paths indented by two spaces; a duplicate group is `<id>: <owner> (kept), <duplicate>, …`. A clean report prints `No problems found.`
- `--fix` calls `assignID` for `missingIDs` and every `duplicates` path, continues after a failure, then runs `diagnose()` again. Exit 0 when every fix succeeded, whatever the report shows; exit 1 when a fix failed. Without `--fix`, exit 0 whenever the report was produced

### CoordinatedFileAccess (`EMinorCoreApple`)

- `public struct CoordinatedFileAccess: FileAccessCoordinating` with a fresh `NSFileCoordinator(filePresenter: nil)` per call (the coordinator is not `Sendable`; the struct holds no state)
- reading: `coordinate(readingItemAt:options: .withoutChanges)`. A plain coordinated read asks every file presenter to save first; scanning reads every note, so without this every `note list`, `search` or `doctor` would make the app and editors such as TextEdit save all their open notes. Reads see what is on disk
- writing: `coordinate(writingItemAt:options: .forMerging)`, the one point where presenters are asked to save. The store reads, compares and replaces inside one coordinated write, so it must see what other writers hold: an editor with unsaved changes saves them first, the comparison sees different bytes, and the CLI reports `conflict` instead of writing over text that would then come back as a conflict note. Recorded as D31
- moving: `coordinate(writingItemAt: source, options: .forMoving, writingItemAt: target, options: [])`. The store never replaces an existing target, and for a case-only rename the target is the note itself, so `.forReplacing` would tell its presenters it is being deleted. Inside the accessor, with the URLs it received: the body, then `item(at:didMoveTo:)` only when the body returned `true` (no `item(at:willMoveTo:)`, see the review fixes under Task 15)
- the accessor cannot throw, so the body's `Result` is captured and rethrown as the typed `StoreError` after `coordinate` returns. A coordination failure (the `NSError` out-parameter), or an accessor that never ran without an error, → `StoreError.io(url, reason: "coordinate file access")`

### D30 (recorded in Task 1)

- **Decision:** every note command except `note new` scans the whole notes root before it runs
- **Why:** suffix refs, list, search and the duplicate-ID decision in `save` all need the index; a partial index would make `save` hand out wrong IDs. `note new` needs none of it: `create` assigns a fresh `id` and checks names on disk
- **Costs:** every note file is read, through one coordinated read each, on every command. In an iCloud Drive folder with "Optimize Mac Storage", reading an evicted note downloads it, so a command can wait on the network and end up downloading the folder, against "scanning never blocks waiting for the network" in `sync-and-conflicts.md`. Accepted for v1; to revisit with download-state awareness in `EMinorCoreApple` or an index cache if a real folder is slow

### D31 (recorded in Task 1)

- **Decision:** the CLI's coordinated reads use `.withoutChanges`; its coordinated writes use `.forMerging`; moves coordinate the destination with no options
- **Why:** reads happen for every note on every scan and must not make other apps save; the write is the moment the store compares disk content with what it read, so that is when presenters must flush, turning a would-be conflict note into a `conflict` error the user can retry. The store never replaces a move's destination
- **Trade-off:** a read can miss unsaved text in another app; harmless, since nothing is written from a read

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): spec updates, core additions, package targets, CLI code, tests, documentation
- **Post-Completion** (no checkboxes): manual runs against a real iCloud folder, performance check, follow-ups

## Implementation Steps

### Task 1: Record planning decisions in the specs

**Files:**
- Modify: `docs/spec/cli.md`
- Modify: `docs/spec/settings.md`
- Modify: `docs/decisions.md`
- ➕ Modify: `docs/spec/sync-and-conflicts.md` (the D30 known gap next to "Scanning never blocks waiting for the network")

- [x] `cli.md` Global options: options go after the subcommand (`eminor --version` shown at the top level); `--socket` arrives with the UI commands; `--dir` and `EMINOR_DIR` accept relative paths (resolved against the current directory) and `~`, `--dir ""` and `~user` are invalid, an empty `EMINOR_DIR` is unset; usage errors exit 1 with `invalid_argument` (JSON form under `--json`); `eminor help <command>` and a group without a subcommand print help
- [x] `cli.md` Output: the text and JSON shapes from the Commands table and the Doctor section, explicit `null`s (a duplicate-ID note has `id: null`), the `candidates` and `trashed` error fields, list line format (`--------` for notes without an id, path instead of title), local time format, `note cat` body with LF line breaks
- [x] `cli.md` commands: synopses `note mv <ref> (--to PATH | --folder F)` and `note append` with exactly one of TEXT / `--stdin`; `--limit` ≥ 1; `--stdin` must be UTF-8; text starting with `-` goes after `--`; `search` words as several arguments and quoting `#tag`; `note new --title` heading rule and no line breaks in the title; `note rm` duplicate refs, stop at the first failure and its exit code; `doctor` exit codes and the `--fix` re-check; `folder list` counts notes directly in each folder
- [x] `settings.md` CLI section: relative `--dir` / `EMINOR_DIR` while the file keeps rejecting relative paths; the config is read only when a value is needed from it (flag or environment); `config get/list/set/unset` output, the `env` / `flag` sources, and warnings printed by `set` / `unset`
- [x] `decisions.md`: D30 and D31 as in Technical Details
- [x] no code, so no tests in this task; re-read the changed sections against Technical Details for consistency

### Task 2: Core additions for the CLI

**Files:**
- Modify: `Sources/EMinorCore/Timestamp.swift`, `NotePath.swift`, `FileAccessCoordinating.swift`, `FileOperations.swift`
- Create: `Sources/EMinorCore/NoteBody.swift`
- Modify: `Tests/EMinorCoreTests/TestSupport.swift` (`RecordingFileAccess` gains a separate `moveResults: [Bool]`, so existing `.moving(a, b)` assertions stay unchanged)
- Create: `Tests/EMinorCoreTests/NoteBodyTests.swift`
- Modify: `Tests/EMinorCoreTests/FileOperationsTests.swift`

- [x] write tests for `NoteBody.withTitle`: empty body → `# T\n`; body without heading; body starting with `# x`, `###### x`, `#` alone (heading), `#x`, `####### x` and `   # x` (not headings); leading blank lines before a heading; CRLF body
- [x] write tests for the moving contract: `move` reports `true` after a rename and after a respelling (injected `renameItem` reporting an existing destination); a trash candidate taken between listing and moving (the race hook, as in the existing "name taken during the move" test) reports `false` for that candidate and `true` for the one used
- [x] make `Timestamp.format` and `NotePath.filenameStem` public with `///` docs; add `NoteBody`; change `coordinateMoving` as in Technical Details
- [x] run tests - must pass before task 3

### Task 3: Shared test support target

**Files:**
- Modify: `Package.swift`
- Create: `Sources/EMinorTestSupport/TestSupport.swift`
- Modify: `Tests/EMinorCoreTests/TestSupport.swift`
- Modify: `AGENTS.md` (Testing conventions: where the shared helpers live)

- [x] move `expectSameBytes`, `SeededGenerator` (declared `Sendable` explicitly, since it is now public in another module), `withTemporaryRoot`, `isTemporaryVolumeCaseSensitive` and `writeNoteFile` into `EMinorTestSupport`, made `public`; keep `RecordingFileAccess`, `fileIdentity`, `entries`, `fixedStoreNow` and `makeStore` in `EMinorCoreTests`
- [x] add the target (not a product) and the dependency from `EMinorCoreTests`; import it where the moved helpers are used
- [x] confirm `import Testing` in a non-test target builds with the toolchain in use, with both `swift build` (which builds it as a regular target) and `swift test`; if it does not, keep `expectSameBytes` in each test target and record why here (builds with Swift 6.4.2 under both)
- [x] run tests - the existing suite passes unchanged (refactor commit) before task 4

### Task 4: Package targets and the CLI skeleton

**Files:**
- Modify: `Package.swift` (+ `Package.resolved`)
- Create: `Sources/EMinorCoreApple/` (placeholder file until task 5)
- Create: `Sources/EMinorCLIKit/CLI.swift`, `CLIContext.swift`, `RootCommand.swift`, `EMinorVersion.swift`
- Create: `Sources/eminor/main.swift`
- Create: `Tests/EMinorCLIKitTests/CLITestHarness.swift`, `Tests/EMinorCLIKitTests/CLITests.swift`
- ➕ Create: `Sources/EMinorCLIKit/EMinorCommand.swift` and one file per command group (`NoteCommand.swift`, `SearchCommand.swift`, `FolderCommand.swift`, `DoctorCommand.swift`, `ConfigCommand.swift`); `SearchCommand` and `DoctorCommand` become leaves in tasks 12 and 13
- ➕ The `EMinorCoreAppleTests` target is added in task 5 with its first test file (a test target needs sources). `EMinorCommand.execute(in:)` throws untyped errors until task 6 adds `Output` and `CLIError` to its signature

- [x] write tests: `--version` prints the version with exit 0; `--help` prints usage naming `eminor` to stdout with exit 0; `eminor`, `eminor note`, `eminor config` and `eminor help note` print the right help to stdout with exit 0; an unknown subcommand exits 1 with ArgumentParser's message on stderr
- [x] add the dependency and targets as in Technical Details; `CLITestHarness` builds a test `CLIContext` (clock in 2100, `terminalColumns` 80) and returns exit code, stdout and stderr
- [x] implement `CLIContext` (`live()` with `PassThroughFileAccess` until task 5), `CLI.run`, `RootCommand` with the `note`, `search`, `folder`, `doctor` and `config` groups (leaves added in later tasks), the `EMinorCommand` protocol, and `main.swift`
- [x] run `swift run eminor --version` once to check the executable wiring
- [x] run tests - must pass before task 5

### Task 5: CoordinatedFileAccess

**Files:**
- Create: `Sources/EMinorCoreApple/CoordinatedFileAccess.swift`
- Create: `Tests/EMinorCoreAppleTests/CoordinatedFileAccessTests.swift`
- Modify: `Sources/EMinorCLIKit/CLIContext.swift`
- ➕ Modify: `Package.swift` (the `EMinorCoreAppleTests` target; `EMinorCLIKitTests` depends on `EMinorCoreApple` on macOS and iOS)
- ➕ Delete: `Sources/EMinorCoreApple/Placeholder.swift`
- ➕ Create: `Tests/EMinorCLIKitTests/CLIContextTests.swift` (`live()` uses `CoordinatedFileAccess`)

- [x] write tests: each method runs the body once and returns its result; a `StoreError` thrown by the body comes out unchanged; the body receives URLs naming the requested items (compared with `standardizedFileURL`); a move through `coordinateMoving` moves the file; a body that returns `false` leaves both files where they were
- [x] write an integration test: a `FolderStore` over `CoordinatedFileAccess` scans, loads, creates, saves, moves, renames in case only, and trashes a note in a temporary root (trash with an existing first candidate exercises suffix choice; the "body returned `false`" path is covered by the unit test above)
- [x] implement `CoordinatedFileAccess` as in Technical Details, sources and tests wrapped in `#if canImport(Darwin)`
- [x] use it in `CLIContext.live()` under `#if os(macOS) || os(iOS)`
- [x] run tests - must pass before task 6

### Task 6: Errors and the output layer

**Files:**
- Create: `Sources/EMinorCLIKit/CLIError.swift`, `Output.swift`, `NoteJSON.swift`, `LocalTime.swift`
- Modify: `Sources/EMinorCLIKit/CLI.swift`
- Create: `Tests/EMinorCLIKitTests/CLIErrorTests.swift`, `OutputTests.swift`, `NoteJSONTests.swift`, `LocalTimeTests.swift`
- ➕ Create: `Sources/EMinorCLIKit/ListLine.swift`, `TrashedNote.swift` (one type per file), `Tests/EMinorCLIKitTests/ListLineTests.swift`, `StoreFixtures.swift` (summaries come only from a scanned store)
- ➕ Modify: `Sources/EMinorCLIKit/EMinorCommand.swift` (`execute(in:output:) async throws(CLIError)` and `isJSONOutput`, which Task 7 implements from `GlobalOptions`), `Tests/EMinorCLIKitTests/CLITestHarness.swift` (`makeContext`), `docs/spec/cli.md` (`--json` after `--` does not select JSON for a usage error)

- [x] write parameterized tests for `CLIError`: every `StoreError`, `ConfigError`, `SettingValueError`, `NoteEditError` and `TagError` case maps to its spec code (`TagError` → `invalid_argument`); an unexpected untyped error from the `async throws` store calls → `io_error` (`CancellationError` cannot occur, nothing cancels the CLI's task); `not_found` and `ambiguous` exit 2, the rest 1; messages name no Swift types and contain no note content; each `SettingValueError` message states the key's rules
- [x] write tests for `Output`: text to stdout and stderr; JSON byte-exact for one object (sorted keys, unescaped `/`, trailing newline); explicit `null`; the error object in both modes; `candidates` and `trashed` fields
- [x] write tests for `NoteJSON` (with and without `id`, root folder `""`, tags as written, effective dates in UTC), `LocalTime` (two time zones via `TimeZone(secondsFromGMT:)`, midnight, year boundary) and the list line
- [x] write a `CLI.run` test: with `--json` among the arguments, a usage error is the JSON `invalid_argument` error on stdout with exit 1
- [x] implement `CLIError`, `Output`, `NoteJSON`, `LocalTime`, the list-line formatter, and route `CLI.run`'s errors through them
- [x] run tests - must pass before task 7

### Task 7: Notes root and config loading

**Files:**
- Create: `Sources/EMinorCLIKit/GlobalOptions.swift`, `NotesRoot.swift`, `Settings.swift`
- Create: `Tests/EMinorCLIKitTests/NotesRootTests.swift`
- ➕ Create: `Tests/EMinorCLIKitTests/GlobalOptionsTests.swift` (parsing and `isJSONOutput` through a test-only leaf)
- ➕ Modify: `Sources/EMinorCLIKit/EMinorCommand.swift` (requires `global: GlobalOptions`; `isJSONOutput` comes from it), `CLIError.swift` (`rules(of:)` internal, shared with config warnings; ➕ later moved to `Settings.swift`)

- [x] write tests for root resolution (calling `NotesRoot` directly with a test context; no leaf command exists yet): `--dir` beats `EMINOR_DIR` beats config; `~`, `~/x`, absolute and relative (against the context's current directory) for flag and environment; `--dir ""` and `~user/x` → `invalid_argument`; empty `EMINOR_DIR` ignored; none → `no_notes_root` mentioning `--dir`, `EMINOR_DIR` and `eminor config set notesDir`
- [x] write tests for config handling, also directly: with `--dir` or `EMINOR_DIR` an invalid config file is not read; without them an invalid file → `config_invalid`, an unreadable one → `io_error`; warnings written to the stderr sink for an invalid key value, an invalid version and a newer version, and resolution still succeeds
- [x] write tests for the relative-path helper: a URL under a root reached through a symbolic link is relativised against the resolved root
- [x] implement `GlobalOptions`, `NotesRoot` (resolution, the resolved root, the relative-path helper, the `FolderStore` factory with and without a scan) and lazy settings loading
- [x] run tests - must pass before task 8

### Task 8: `note list` and `folder list`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/NoteListCommand.swift`, `FolderListCommand.swift`
- Create: `Tests/EMinorCLIKitTests/NoteListCommandTests.swift`, `FolderListCommandTests.swift`
- ➕ Create: `Sources/EMinorCLIKit/FilterOptions.swift` (`--folder`, `--tag`, `--limit` and their validation, shared with `search` in task 12)
- ➕ Modify: `Sources/EMinorCLIKit/NoteCommand.swift`, `FolderCommand.swift` (subcommands), `Tests/EMinorCLIKitTests/CLITestHarness.swift` (`decodedStandardOutput()`), `docs/spec/cli.md` (`folder list` order: each folder followed by its subfolders)

- [x] write end-to-end tests of Task 7's rules through `note list`: an invalid config file does not block it with `--dir`; a config warning appears on stderr and the list still prints
- [x] write tests for `note list`: order newest first, `--folder` with subfolders, repeated `--tag` with nested tags, `--limit`, `--limit 0` → `invalid_argument`, a note without an id shows `--------`, JSON array, an empty folder prints nothing (`[]` in JSON), missing root → `io_error`
- [x] write tests for `folder list`: counts per folder, root as `.`, nested folders listed separately, JSON
- [x] implement both commands
- [x] run tests - must pass before task 9

### Task 9: `note new` and `note cat`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/NoteNewCommand.swift`, `NoteCatCommand.swift`, `Sources/EMinorCLIKit/StandardInput.swift`
- Create: `Tests/EMinorCLIKitTests/NoteNewCommandTests.swift`, `NoteCatCommandTests.swift`
- ➕ Create: `Sources/EMinorCLIKit/NoteRef.swift` (the `<ref>` help, resolving with ambiguous candidates, loading; reused by tasks 10 and 11), `TagArgument.swift` (tag parsing shared by `--tag` options and `note tag` in task 10)
- ➕ Modify: `Sources/EMinorCLIKit/NoteCommand.swift` (subcommands), `NoteJSON.swift` (`describing(_:in:)`: the index's summary, else the document), `FilterOptions.swift` (tags parsed through `TagArgument`)

- [x] write tests for `note new`: body from stdin; `--title` without stdin gives `# T`; `--title` with a body that starts with a heading leaves it unchanged; a title with a line break → `invalid_argument`; other notes in the folder are not read (an unreadable note elsewhere, root-guarded, does not matter); `--folder` created; `--tag` written; invalid tag → `invalid_argument`; invalid UTF-8 on stdin → `invalid_argument`; prints the full id; JSON note object with the clock's dates
- [x] write tests for `note cat`: body with LF line breaks for a CRLF file, no trailing newline added, `--raw` file bytes including frontmatter and BOM, JSON with `body` and `raw`, ref by suffix and by path, a missing argument → exit 1, `../x` → `invalid_argument` exit 1, not found → exit 2, ambiguous → exit 2 with candidates in both modes, invalid UTF-8 note → `io_error`
- [x] implement both commands and the stdin helper
- [x] run tests - must pass before task 10

### Task 10: `note append`, `note write` and `note tag`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/NoteAppendCommand.swift`, `NoteWriteCommand.swift`, `NoteTagCommand.swift`
- Create: `Tests/EMinorCLIKitTests/NoteEditCommandTests.swift` (➕ split into `NoteAppendCommandTests.swift`, `NoteWriteCommandTests.swift`, `NoteTagCommandTests.swift` and `NoteEditFixtures.swift`, so test files mirror source files)
- ➕ Create: `Sources/EMinorCLIKit/NoteEdit.swift` (load, change and save one note, shared by the three commands)
- ➕ Modify: `docs/spec/cli.md` (`note tag` without options on invalid frontmatter, unchanged tags not written)

- [x] write tests for `append`: TEXT and `--stdin`, text starting with `-` after `--` (`note append r -- "- item"`), both or neither → `invalid_argument`, newline inserted only when needed, `updated` set to the clock, empty text writes nothing (bytes and mtime unchanged)
- [x] write tests for `write`: body replaced, frontmatter kept except `updated`, missing `--stdin` → `invalid_argument`, the same body writes nothing
- [x] write tests for `tag`: no options prints tags; add and remove; result printed; invalid tag → `invalid_argument`; invalid frontmatter → `frontmatter_invalid` exit 1, file unchanged. A write conflict cannot be staged between load and save inside one in-process run; its mapping is covered by Task 6 and the store's own conflict tests
- [x] implement the three commands
- [x] run tests - must pass before task 11

### Task 11: `note mv` and `note rm`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/NoteMoveCommand.swift`, `NoteRemoveCommand.swift`
- Create: `Tests/EMinorCLIKitTests/NoteMoveCommandTests.swift`, `NoteRemoveCommandTests.swift`
- ➕ Modify: `Sources/EMinorCLIKit/NoteCommand.swift` (registers both subcommands)

- [x] write tests for `mv`: `--to` with and without `.md`, `--folder` keeps the filename and creates the folder, both or neither option → `invalid_argument`, taken name → `name_taken` exit 1, prints the new path, JSON note object, `id` kept
- [x] write tests for `rm`: one and several refs, trash paths relative to the root, a taken trash name gives the suffixed path, two refs for the same note trash it once, no refs → `invalid_argument`, an unresolvable ref among valid ones trashes nothing (exit 2), JSON array
- [x] write a test for a failure after a successful trash: two notes, the second in a folder set to `0o555` before running the command (scan and resolve only list and read, the rename out of it fails), permissions restored before cleanup, root-guarded: the first trash path is reported (text, and JSON `trashed` inside `error`), exit code of the error
- [x] implement both commands
- [x] run tests - must pass before task 12

### Task 12: `search`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/SearchCommand.swift` (moved from the help-only `Sources/EMinorCLIKit/SearchCommand.swift`)
- Create: `Tests/EMinorCLIKitTests/SearchCommandTests.swift`
- ➕ Modify: `docs/spec/cli.md` (a title taken from the body shows its line as the matching line)

- [x] write tests: several words as separate arguments, ranking as the core returns it, matching line indented and trimmed, no line for title-only matches, `#tag` words, `--folder`, `--tag`, `--limit` applied after ranking, blank query → `invalid_argument`, JSON with `line`
- [x] implement the command
- [x] run tests - must pass before task 13

### Task 13: `doctor`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/DoctorCommand.swift`
- Create: `Tests/EMinorCLIKitTests/DoctorCommandTests.swift`
- ➕ Create: `Sources/EMinorCLIKit/CommandStatus.swift`, `Tests/EMinorCLIKitTests/CommandStatusTests.swift` (separate refactoring commit: `execute` returns a status, so a failed fix exits 1 after printing the report)
- ➕ Modify: every leaf command, `EMinorCommand.swift`, `CLI.swift`, `GlobalOptionsTests.swift` (the refactoring), `Output.swift` (`errorObject` shared with `failed`), `docs/spec/cli.md` (doctor text layout)

- [x] write tests for the report: clean folder prints `No problems found.`, one fixture per category in text and JSON (keys as in Technical Details), a temporary file shown relative to the root, exit 0 with problems
- [x] write tests for `--fix`: missing and duplicate IDs fixed and listed under `fixed`, the follow-up report no longer lists them, conflict/invalid/empty/unreadable notes untouched (bytes unchanged), a failing fix (the note's folder set to `0o555` before running the command: scanning and diagnosing only read, the replace into it fails; restored before cleanup, root-guarded) is listed under `failed` while the rest is still fixed, exit 1
- [x] implement the command
- [x] run tests - must pass before task 14

### Task 14: `config` commands

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/ConfigCommands.swift` (➕ split into `ConfigPathCommand.swift`, `ConfigListCommand.swift`, `ConfigGetCommand.swift`, `ConfigSetCommand.swift`, `ConfigUnsetCommand.swift`, one command per file like the note commands)
- ➕ Create: `Sources/EMinorCLIKit/SettingArgument.swift`, `SettingReport.swift`, `ConfigChange.swift`
- ➕ Modify: `Sources/EMinorCLIKit/ConfigCommand.swift` (subcommands), `docs/spec/settings.md` (list order, which config commands look at `--dir`)
- Create: `Tests/EMinorCLIKitTests/ConfigCommandsTests.swift` (➕ split into `Config{Path,List,Get,Set,Unset}CommandTests.swift`, `SettingArgumentTests.swift`, `ConfigChangeTests.swift` and `ConfigFixture.swift`, so test files mirror source files)

- [x] write tests for `path`, `list` (defaults, file values, `notesDir` from `EMINOR_DIR` as `env` and from `--dir` as `flag`, no trailing `/`), `get` (each key's text form, unset `notesDir` and disabled `hotkey` print an empty line, unknown key → `invalid_argument` listing keys)
- [x] write tests for `set` / `unset`: valid values stored (canonical hotkey), invalid value → `invalid_argument` with the key's rules and file unchanged, invalid or newer-version file → `config_invalid` and file unchanged, dangling `config.json` symlink → `io_error`, missing file created on `set`, `unset` of a missing key creates nothing, JSON results report the file's value (`notesDir` as written) even with `EMINOR_DIR` set, another key's invalid value prints a warning on `set`
- [x] implement the commands
- [x] run tests - must pass before task 15

### Task 15: Verify acceptance criteria

- [x] verify every command, option and error code in `docs/spec/cli.md` (except UI commands and `--socket`) and the `settings.md` CLI section has a test
- [x] verify `print`, `FileHandle.standard*`, `Date.now`, `TimeZone.current`, `ProcessInfo`, `currentDirectoryPath` and `homeDirectoryForCurrentUser` appear only in `Output` and `CLIContext.live()`
- [x] run full test suite: `swift test`
- [x] run `swift build` and `swift format lint --strict --recursive Sources Tests`
- [x] run `swift run eminor note list --dir <scratch folder>` and a create/cat/rm round trip by hand on a scratch folder
- ⚠️ during the hand run, `note rm` printed a Foundation log line on stderr (`NSFileSandboxingRequestRelatedItemExtension: Failed to issue extension … Operation not permitted`) from the coordinated move; the run was inside the agent's sandboxed shell, which likely causes it. Recheck in a normal terminal (Post-Completion)
- ➕ review fix: the line came from `item(at:willMoveTo:)`, which asks for a sandbox extension for the destination; it reproduced for both `note mv` and `note rm` in a second hand run. `CoordinatedFileAccess` no longer sends it, and `note mv`/`note rm` runs leave stderr empty

### Task 16: [Final] Update documentation

- [x] `docs/architecture.md`: modules that now exist, the CLI data-command flow with `CLIContext`, `CoordinatedFileAccess`, the changed `coordinateMoving` contract
- [x] `docs/README.md` and the repository `README.md`: how to build and run the CLI (`swift run eminor …`)
- [x] `AGENTS.md`: the CLI test harness under Testing conventions
- [x] move this plan to `docs/plans/completed/` (done by orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- Run the CLI against the real iCloud Drive notes folder (read-only commands first): `note list`, `search`, `doctor`
- Measure `note list` and `note cat` on a folder with a few thousand notes, and on one with evicted files ("Optimize Mac Storage"); record whether commands wait on downloads and revisit D30 if they do
- In the same measurement, time the scan's coordination: every note read is its own `NSFileCoordinator` round trip (review finding). If a scan of thousands of notes takes seconds, coordinate one read of the root folder for the whole scan instead, and check that this still never asks presenters to save (D31)
- Edit a note in TextEdit without saving, run `note list` and confirm TextEdit is not asked to save (D31); then run `note append` on it and confirm `.forMerging` makes TextEdit save first so the CLI reports `conflict` rather than writing
- Edit a note in another coordinated app while running `note append` in a loop, and confirm no text is lost
- Run `note rm` and `note mv` in a normal terminal and confirm stderr stays empty (the `NSFileSandboxingRequestRelatedItemExtension` line from `item(at:willMoveTo:)` is gone since that call was dropped)

**Later slices:**
- Control protocol: `--socket`, `EMINOR_SOCKET`, `panel *`, `note open`, `note new --open`, app launching and exit code 3
- App: install the binary into `EMinor.app/Contents/MacOS/eminor` and the "Install Command-Line Tool…" symlink; `NSFilePresenter` and download-state awareness in `EMinorCoreApple`; check that the app's presenter handles the CLI's move announcements (destination coordinated with no options) as expected
