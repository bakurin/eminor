# E Minor

Native macOS menu-bar app for quick markdown notes in a floating panel (Raycast Notes-like), scriptable through the `eminor` CLI. Notes are plain `.md` files in a user-chosen folder (iCloud Drive by default).

## Process

- Work proceeds one spec at a time: review the spec, resolve its open questions, plan it in `docs/plans/`, implement
- Dependencies are limited to `swift-markdown` and `swift-argument-parser`. Adding another package needs maintainer approval
- Do not install tools or system packages; ask the maintainer
- A change to behaviour defined in `docs/spec/` updates the spec in the same change. An incompatible change bumps the spec version and adds an entry to `docs/decisions.md`

## Design documents

`docs/` is the source of truth; keep it in sync with the code. Start at `docs/README.md`.

- `docs/vision.md`: goals, non-goals, MVP scope
- `docs/architecture.md`: modules, data flow, concurrency
- `docs/decisions.md`: decision log (append new decisions, mark superseded ones)
- `docs/spec/`: file format, settings, CLI, control protocol, app, sync and conflicts

## Naming

| Thing                  | Name                                                                                                                                      |
| ---------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| Display name           | E Minor                                                                                                                                   |
| App bundle / bundle ID | `EMinor.app` / `app.eminor.EMinor`                                                                                                        |
| CLI                    | `eminor`                                                                                                                                  |
| Swift modules          | `EMinorCore`, `EMinorCoreApple`, `EMinorAppCore`, `EMinorCLIKit` (also a library product, linked by the Xcode tool target), `eminor` (executable), `EMinorCLITool` (Xcode command-line tool target that builds `eminor` for `EMinor.app/Contents/Helpers`), `EMinor` (app), `EMinorTestSupport` (test helpers, not a product) |
| Config                 | `~/.config/eminor/config.json`                                                                                                            |
| Socket                 | `~/Library/Application Support/EMinor/eminor.sock`                                                                                        |
| Env overrides          | `EMINOR_DIR`, `EMINOR_SOCKET` (CLI only)                                                                                                  |

## Invariants that must never be broken

- `EMinorCore` depends on Foundation and `swift-markdown` only and must build on Linux. Platform specifics enter through protocols (`FileAccessCoordinating`, clock)
- Never lose text: conflicting versions become sibling conflict notes
- Never rewrite a file only because it was read
- Writes are atomic: partially written content never appears under a note's name. Temporary files go outside the notes root where the platform allows; when they must be inside it, they are named `.eminor-<random>.tmp` so scanners skip them (see `docs/decisions.md` D27)
- Identity is the frontmatter `id` (UUIDv7); refs match its suffix, never its prefix
- Unknown frontmatter keys are preserved byte for byte

## Constraints and limitations

- **Platforms:** the app targets macOS 26+. `EMinorCore` targets macOS, iOS and Linux; `EMinorCoreApple` macOS and iOS; `EMinorAppCore` macOS only (app logic without views or user-facing strings, D35); the CLI macOS (Linux later)
- **No network:** the app and the CLI make no network requests and collect no telemetry. Sync is the file system's job
- **No sandbox, no App Store APIs:** distribution is personal and locally signed (see `docs/decisions.md` D3). Do not add entitlements, iCloud containers or App Store-only APIs
- **No storyboards or XIBs:** UI is built in code. SwiftUI for the switcher and the Settings window; AppKit for the panel and the editor
- **Linux-safe core:** in `EMinorCore`, do not use Darwin-only APIs (`NSFileCoordinator`, `NSFileVersion`, `NSMetadataQuery`, ubiquity resource keys, CryptoKit, `os.Logger`, Combine). When unsure whether an API exists in swift-corelibs-foundation, keep it out of the core. Timestamps go through `Timestamp`, not `DateFormatter` or `ISO8601DateFormatter`; NFC comes from `precomposedStringWithCanonicalMapping`; note bytes are decoded with `String(validating:as: UTF8.self)` (`String(data:encoding:)` strips a BOM on Darwin, `String(decoding:as:)` replaces invalid bytes); case- and accent-insensitive matching folds through `SearchText`, not `folding(options:locale:)`
- **Scale:** design for thousands of notes and notes up to a few MB. No file I/O and no markdown parsing of the whole folder on the main actor
- **Privacy:** never log note content or titles. Paths in logs use `privacy: .private`

## Code style

### Formatting

- `swift format` (bundled with the Swift toolchain) with the repository's `.swift-format`: 4-space indentation, 120-column lines
- `swift format lint --strict --recursive Sources Tests App` must pass. Format with `swift format --in-place --recursive Sources Tests App`

### Files and structure

- One primary type per file, named after the type (`FolderStore.swift`). Protocol conformances in extensions, in the same file or in `Type+Protocol.swift` when large. A large type's separate areas of responsibility may live in extensions in `Type+Area.swift` (`FolderStore+Search.swift`); helpers they share are `internal`, never `public`
- Order inside a type: properties, initialisers, public API, private helpers
- Keep files focused; split a file when it mixes unrelated responsibilities, not when it reaches a line count

### Naming

- Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/): clarity at the point of use, no abbreviations except well-known ones (`URL`, `ID`, `UUID`, `JSON`)
- Acronyms are uniformly cased: `noteID`, `NoteID`, `urlString`, `JSONEncoder`
- Do not shadow imported module names, standard library or Foundation types, or variables from an outer scope
- Boolean properties read as assertions: `isDirty`, `hasFrontmatter`

### Types and access control

- Prefer `struct` and `enum`. Use `actor` for shared mutable state, `final class` when reference semantics or AppKit subclassing require it
- Default to the narrowest access level: `private` helpers, `internal` by default, `public` only for a module's intended API
- No global mutable state and no singletons. Dependencies (store, file access coordinator, clock, random source) are passed through initialisers; value types in `EMinorCore` take `now` and `random: inout some RandomNumberGenerator` as parameters from the caller that owns them

### Safety

- No `!` force unwraps, `try!`, `as!` or implicitly unwrapped optionals outside tests
- `fatalError` and `precondition` only for programmer errors that cannot be triggered by user data, files on disk or external input, with a message
- Index strings through `String.Index`, never by integer offsets. Conversion between `String` ranges and UTF-16 `NSRange` lives in one helper and nowhere else
- Use `URL` for file paths, not `String`. `~` is expanded only where configuration is read
- Never call `Date()` or `Date.now` in `EMinorCore`; use the injected clock, or take `now` as a parameter from the caller that owns the clock
- `EMinorCore` never looks up the home directory or reads environment variables; callers pass `homeDirectory` in, so tests choose where files live and environment overrides stay in the CLI
- Split text into lines only with `LineIterator` (`Line.swift`): it keeps each line's terminator and treats only LF and CRLF as breaks. Do not use `split(separator:)` or `components(separatedBy:)` for lines
- Letter/number checks for tags and slugs go through `CharacterClass`, never `Character.isLetter` / `isNumber` directly
- `TextOffsets` is the one helper that converts between `String` indices, UTF-8 offsets and UTF-16 offsets. `NSTextView.string` is a bridged UTF-16 string, so core text work (styling, checkbox toggling) first makes a native UTF-8 copy of it

### Errors

- Each module defines its error types as enums conforming to `Error`. Errors that reach the CLI or the control protocol map to the stable error codes in the specs (`not_found`, `name_taken`, …)
- Do not swallow errors. `try?` only where failure is an expected outcome, with a comment explaining why
- User-facing messages say what happened and what to do; they never expose stack traces or internal type names

### Concurrency

- Swift 6 language mode with complete strict concurrency checking; the build has no concurrency warnings
- `@MainActor` for UI. File and index work happens in actors off the main actor
- No `@unchecked Sendable`, `nonisolated(unsafe)` or `Task.detached` without a comment explaining why it is safe
- No `DispatchQueue` in new code, except to bridge callback-based system APIs (FSEvents, sockets) into `async` code at the edge
- Long-running work checks for cancellation

### Logging and output

- Apple targets log with `os.Logger`, subsystem `app.eminor.EMinor`, one category per area (`store`, `control`, `editor`, …)
- `EMinorCore` does not log; it returns errors and results
- The CLI writes only through `Output` (`EMinorCLIKit`): results to stdout, warnings and text-mode errors to stderr; never `print` or `FileHandle` directly. Commands take the environment, the working and home directories, stdin, the clock, the time zone, randomness and file access from `CLIContext`; only `CLIContext.live()` reads them from the process. Leaf commands conform to `EMinorCommand` (through `NotesCommand`, which includes `GlobalOptions` as an `@OptionGroup`, or through `ControlOptions`), and report failures by throwing `CLIError`

### Comments

- Code should explain itself; comment only complex or tricky areas
- Comments answer **why**, not what
- Comments must not describe the implementation details of an abstraction being used
- No retrospective comments ("previously", "now uses", "changed from"); comments describe the code as it is
- Put a space after `//` and do not end the comment with a period
- `///` documentation comments are allowed on the `public` API of `EMinorCore`, because other frontends consume it, and on the `internal` API of `EMinorAppCore`, which `App/` consumes. They describe the contract (behaviour, errors, invariants), not the implementation

### App UI

- Logic that decides what the app does (saving, conflicts, leaving a note, menu content, hotkey mapping) goes in `EMinorAppCore` and is unit tested with `swift test`. `App/` is a thin shell that draws views, forwards events and owns every `String(localized:)` string; `EMinorAppCore` returns typed values such as `AppWarning` and `Banner`. `swift build` does not compile `App/`; it needs `xcodegen generate` and `xcodebuild`
- UI code never touches the file system directly; it goes through the store
- Never touch `NSTextView.layoutManager`: it silently switches the view to TextKit 1. Styling writes attributes through `textStorage` only
- User-facing strings use `String(localized:)`, English only for now
- Respect system settings: light/dark appearance, Reduce Motion, accessibility labels on controls without text

## Build and test

- Requires full Xcode (license accepted) and XcodeGen
- Target macOS 26+, Swift 6 language mode with strict concurrency
- Swift package (`Package.swift`): `swift build`, `swift test`; `swift run eminor …` runs the CLI
- App (`project.yml`): `xcodegen generate`, then `xcodebuild -scheme EMinor -configuration Debug build`. The `.xcodeproj` is generated and never committed
- `make install` builds a Release app, quits the running instance through Apple Events (so it saves) and syncs the bundle into `INSTALL_DIR` (default `/Applications`)
- `make app` also builds the bundled CLI (`EMinorCLITool`, copied and signed into `EMinor.app/Contents/Helpers/eminor`); shared build settings live in the project-level `settings.base` of `project.yml` (D48)
- `make project` copies `Package.resolved` into the generated Xcode project so `xcodebuild` builds against the same dependency versions (D42)
- Local signing only, no paid developer account
- Every target in `Package.swift` sets `.treatAllWarnings(as: .error)`; any compiler warning fails the build
- Before considering a change done: `swift build`, `swift test` and the format lint pass, and the app builds when app code changed

## Testing conventions

- Swift Testing (`@Test`, `#expect`). Table-driven tests are parameterized tests: `@Test(arguments: [...])`
- Assert string output where bytes or normalisation matter (round trips, serialisation, bodies, slugs, tag names) with `expectSameBytes`; `String ==` treats canonically equivalent strings as equal
- Test files mirror source files: `NotePath.swift` → `NotePathTests.swift`. A large type's tests may be split by area as `<Type><Area>Tests.swift` (`FolderStoreSaveTests.swift`). Test names describe behaviour
- Time-dependent code takes an injected clock/`now` provider; tests never sleep
- Randomness comes from the seeded `SeededGenerator`
- Helpers that need only public API (`expectSameBytes`, `SeededGenerator`, `withTemporaryRoot`, `isTemporaryVolumeCaseSensitive`, `writeNoteFile`, `readNoteFile`, `noteFileExists`, `ManualClock`) live in the non-product target `EMinorTestSupport` (`Sources/EMinorTestSupport/TestSupport.swift`), shared by every test target. Helpers that rely on a module's internals (`RecordingFileAccess`, `makeStore`) stay in that module's test target, in its `TestSupport.swift`
- Time zones in tests use `TimeZone(secondsFromGMT:)`, never identifiers (Linux may lack tzdata)
- Core tests use `@testable import EMinorCore`, so they run in debug only; `swift test -c release` is not supported
- Dependencies are faked with hand-written types conforming to protocols; no mocking libraries
- File system tests run against temporary directories, never against the real config or notes folder. Use `withTemporaryRoot { root in … }` from `EMinorTestSupport`: it gives each test its own symlink-resolved directory and removes it afterwards
- Styler tests assert `(kind, substring)` pairs, so they read as the source text rather than as offsets. `MarkdownParserCharacterizationTests` pins `swift-markdown`'s behaviour that the styler relies on, so a parser update that changes it fails there first. `MarkdownStylerRobustnessTests` runs the styler on seeded random input and checks its invariants
- `StylingPipeline` tests inject `GatedStyler` (`TestSupport.swift`), a styler fake that holds the next call with `holdNext()` so a test controls when a parse finishes; the suite is `.serialized` for the same reason as `GatedFileAccess`
- `EditorSession` and `AppControlHandler` tests (`EMinorAppCoreTests`) drive autosave with `ManualClock` and never sleep. A store call that must stay in flight is held with `GatedFileAccess` (`TestSupport.swift`; its `readCount` counts coordinated reads, for example to prove that rescans coalesce); a failed write is caused with `makeReadOnly` / `restorePermissions` (`TestSupport.swift`; skipped as superuser); suites that use it are `.serialized` because a blocked call holds a cooperative thread. Tests wait for the session's operation chain with `waitUntilIdle`. `WriteHookFileAccess` runs a hook around a write, `FakePanel` is the `PanelControlling` fake and `InMemoryUIState` the `UIStateStoring` fake
- `SettingsController` tests (`EMinorAppCoreTests`) use `FakeSettingsApplier`, a `SettingsApplying` fake that records every call (`takeCalls()`) and has two modes: scripted (`hotkeyProblems` and `folderResults` queues) and forwarding (`forwardingSession` runs folder switches against a real `EditorSession`). The reload debounce runs on `ManualClock`; tests wait for the controller's operation chain with `SettingsController.waitUntilIdle`. `FakeLoginItemService` is the `LoginItemService` fake and `FakeKeyboardLayout` (QWERTZ and AZERTY fixtures) the `KeyboardLayout` fake for `ShortcutRecording`
- File coordination is checked with `RecordingFileAccess`, a `FileAccessCoordinating` fake that records every coordinated read, write and move and can run a hook inside the block to act as another writer. Fakes shared across threads guard their state with `Mutex` from `Synchronization`, not `@unchecked Sendable`
- Tests that bind a Unix socket run inside `withShortTemporaryDirectory` (`EMinorTestSupport`), which creates the directory under `/tmp`: a socket path is limited to about 100 bytes, which the system temporary folder usually exceeds
- `RecordingControlHandler` (`EMinorTestSupport`) is the `ControlHandling` fake for the control protocol: it records every command, answers from a script and can hold commands until `release()` so a test controls when a slow handler finishes
- The first of two exceptions to "tests never sleep" is the control client's reply-timeout test, which waits on real time because the poll API takes no clock
- The second exception is the `ConfigWatcher` smoke tests (`EMinorCoreAppleTests`): they change real files and wait up to 5 s for the kernel's file events, because the dispatch sources report in real time
- Cross-process behaviour (the CLI and the app on one folder) is tested with two `FolderStore` instances on the same root; concurrent work runs in a `TaskGroup`
- CLI commands are tested end to end in process with `CLITestHarness` (`Tests/EMinorCLIKitTests/CLITestHarness.swift`): it runs `CLI.run(arguments:context:)` with a test `CLIContext` (home and current directory under the temporary root, an explicit `environment`, `standardInput` data, captured stdout and stderr, the clock fixed at 2100-01-01T00:00:00Z, GMT, `SeededGenerator`, `PassThroughFileAccess` or a fake such as `ConcurrentWriterFileAccess`, help width 80). Tests assert the exit code, stdout and stderr exactly, and the files on disk; JSON output is compared after `decodedStandardOutput()`, and JSON errors are read with `errorObject()` and `errorCode()`. Fixture notes get a past modification time (`writeNoteFile(…, modified: StoreFixtures.modified)`) so effective dates do not depend on the wall clock. CLI tests never spawn the built binary or touch the real home directory, config or notes folder. UI commands run against a real `ControlServer` with a `RecordingControlHandler`, started through `ControlServerFixture.with(harness:handler:)` (it always stops the server). The harness's `launchApp` counts launches in `launches` and runs `launchHook`, which starts the fixture; `pauseBeforeRetry` is a no-op unless a test replaces it, and `controlTimeouts` is settable. Unix socket paths are limited to 103 bytes, so socket tests pass a `withShortTemporaryDirectory` root to `CLITestHarness(root:)`
- `EMinorCoreApple` is tested with a real `NSFileCoordinator` against temporary directories, with a `RecordingFilePresenter` registered only to observe what other apps hear; its tests are wrapped in `#if canImport(Darwin)`
- Tests that depend on the file system's case sensitivity check `isTemporaryVolumeCaseSensitive` at runtime (`@Test(.enabled(if: …))`). Collision tests assert the store's own case- and normalisation-insensitive check, so they pass on any volume
- Foundation on Apple platforms stores created file names decomposed (NFD); fixtures that need an exact NFC or NFD name are created with POSIX `open` / `mkdir`
- Tests that rely on Darwin-only file system behaviour (birth time through `.creationDate`, BSD file flags such as `.immutable`) are wrapped in `#if canImport(Darwin)`; tests that rely on permissions being enforced skip themselves when run as the superuser (`@Test(.enabled(if: getuid() != 0))`)
- No network access in tests
- Every bug fix comes with a test that fails without the fix
- Cover success and failure paths; spec examples (slugs, frontmatter, refs, protocol messages) are good test cases
- App UI is verified by a manual checklist (`docs/app-checklist.md`); a change to `App/` adds or updates its rows

## Commits

- Small, focused commits. Do not mix refactoring with behaviour changes
- Conventional Commit prefixes: `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`
- Subject in the imperative mood, at most 72 characters; the body explains why when it is not obvious
