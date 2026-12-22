# E Minor

Native macOS menu-bar app for quick markdown notes in a floating panel (Raycast Notes-like), scriptable through the `eminor` CLI. Notes are plain `.md` files in a user-chosen folder (iCloud Drive by default).

## Process

- Work proceeds one spec at a time: review the spec, resolve its open questions, plan it in `docs/plans/`, implement
- Dependencies are limited to `swift-markdown` and `swift-argument-parser`. Adding another package needs maintainer approval
- `Licenses/<package>/` holds the license (and `NOTICE`, when the package has one) of every package pinned in `Package.resolved`, copied verbatim from that package; `project.yml` bundles it with `LICENSE` into the app's resources. A dependency change updates `Licenses/` in the same commit; `ThirdPartyLicenseTests` fails when the folders and the pins disagree
- Do not install tools or system packages; ask the maintainer
- A change to behaviour defined in `docs/spec/` updates the spec in the same change. An incompatible change bumps the spec version and adds an entry to `docs/decisions.md`

## Agent skill

`Skills/eminor/SKILL.md` and `Skills/eminor/reference.md` change together with the CLI spec (`docs/spec/cli.md`); a drift guard test in `EMinorCLIKitTests` fails when the skill and the command tree disagree. Any command or option added to or removed from the CLI also updates `reference.md`, and `SKILL.md` where the command appears. `Skills/` is copied into the app bundle by `project.yml`. Do not add the `<!-- eminor-skill -->` marker to the repository file; the installer appends it.

## Website

`site/` holds the static website for `eminor.app` (`site/README.md`, D82). A change to a feature or to the install steps that the site describes updates `site/public/index.html` and `site/public/index.md` together. The site loads no third-party resources and no analytics, matching the app's no-telemetry promise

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
- A scan, refresh or search never reads a note whose content is not on the device (`FileContentAvailability`, D69). Only a caller that names the note passes `waitingForDownload: true` to `FolderStore.load` / `changedVersion`. `LocalFileContent` is the default in `EMinorCore`; `DatalessContentAvailability` lives in `EMinorCoreApple`

## Constraints and limitations

- **Platforms:** the app targets macOS 26+. `EMinorCore` targets macOS, iOS and Linux; `EMinorCoreApple` macOS and iOS; `EMinorAppCore` macOS only (app logic without views or user-facing strings, D35); the CLI macOS (Linux later)
- **No network:** the app and the CLI make no network requests and collect no telemetry. Sync is the file system's job
- **No sandbox, no App Store APIs:** releases are public, signed ad hoc and not notarized (see `docs/decisions.md` D3, D63). Do not add entitlements, iCloud containers or App Store-only APIs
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
- Markdown understanding in `EMinorCore` (styling, code highlighting, task checkboxes, links) lives in `Sources/EMinorCore/Markdown/`; its tests mirror it in `Tests/EMinorCoreTests/Markdown/`. Parsing goes through `MarkdownDocumentParser`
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
- `UTF16Text` (`EMinorCore`, public) holds the line boundaries and slices addressed by UTF-16 offsets that `EMinorAppCore` needs on the editor's bridged string; app-core code does not scan for line breaks or convert String and UTF-16 itself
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
- Synchronous work that can block or run long without suspending (file coordination, parsing) runs on a `ThreadExecutor`, as the executor of the actor that owns it or as a task's preferred executor, never on the shared cooperative pool (D65). `make test-strict` runs the tests on a one-thread pool and must pass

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
- `///` documentation comments are allowed on the `public` API of `EMinorCore`, because other frontends consume it, and on the `public` API of `EMinorAppCore`, which `App/` consumes. They describe the contract (behaviour, errors, invariants), not the implementation

### App UI

- Logic that decides what the app does (saving, conflicts, leaving a note, menu content, hotkey mapping) goes in `EMinorAppCore` and is unit tested with `swift test`. `App/` is a thin shell that draws views, forwards events and owns every `String(localized:)` string; `EMinorAppCore` returns typed values such as `AppWarning` and `Banner`. `swift build` does not compile `App/`; it needs `xcodegen generate` and `xcodebuild`
- UI code never touches the file system directly; it goes through the store
- Never touch `NSTextView.layoutManager`: it silently switches the view to TextKit 1. Styling writes attributes through `textStorage` only
- Printing Preview content (PDF export) chooses its own page rects through `PrintPagination`; AppKit's pagination drops a table taller than a page and everything after it (D71). Symbol attachments are drawn tinted in print, because template symbols print as solid shapes
- User-facing strings use `String(localized:)`, English only for now
- Respect system settings: light/dark appearance, Reduce Motion, accessibility labels on controls without text

## Build and test

- Requires full Xcode (license accepted) and XcodeGen
- Target macOS 26+, Swift 6 language mode with strict concurrency
- Swift package (`Package.swift`): `swift build`, `swift test`; `swift run eminor …` runs the CLI
- App (`project.yml`): `xcodegen generate`, then `xcodebuild -scheme EMinor -configuration Debug build`. The `.xcodeproj` is generated and never committed
- `make install` builds a Release app, quits the running instance through Apple Events (so it saves) and syncs the bundle into `INSTALL_DIR` (default `/Applications`)
- `make app` also builds the bundled CLI (`EMinorCLITool`, copied and signed into `EMinor.app/Contents/Helpers/eminor`); shared build settings live in the project-level `settings.base` of `project.yml` (D48)
- `make icons` renders the app icon and the menu-bar icon from `Design/render-icons.swift` into `App/Assets.xcassets`; change the script, not the generated images, and commit both (D64)
- `make project` copies `Package.resolved` into the generated Xcode project so `xcodebuild` builds against the same dependency versions (D42)
- Local signing only, no paid developer account
- `.github/workflows/ci.yml` runs the `make` targets on pushes to `main` that change more than `site/`; `release.yml` publishes a GitHub release for each `vX.Y.Z` tag (D62). A version bump changes `MARKETING_VERSION` in `project.yml` and `EMinorVersion.current` together (`EMinorVersionTests` enforces the match), and the release workflow rejects a tag that differs from either
- Every target in `Package.swift` sets `.treatAllWarnings(as: .error)`; any compiler warning fails the build
- Before considering a change done: `swift build`, `swift test` and the format lint pass, and the app builds when app code changed

## Testing conventions

- Swift Testing (`@Test`, `#expect`). Table-driven tests are parameterized tests: `@Test(arguments: [...])`
- Assert string output where bytes or normalisation matter (round trips, serialisation, bodies, slugs, tag names) with `expectSameBytes`; `String ==` treats canonically equivalent strings as equal
- Test files mirror source files: `NotePath.swift` → `NotePathTests.swift`. A large type's tests may be split by area as `<Type><Area>Tests.swift` (`FolderStoreSaveTests.swift`). Test names describe behaviour
- Time-dependent code takes an injected clock/`now` provider; tests never sleep
- Randomness comes from the seeded `SeededGenerator`
- Helpers that need only public API (`expectSameBytes`, `SeededGenerator`, `withTemporaryRoot`, `isTemporaryVolumeCaseSensitive`, `writeNoteFile`, `readNoteFile`, `noteFileExists`, `ManualClock`, `FakeConflictVersions`, `FakeContentAvailability`, `GatedFileAccess`) live in the non-product target `EMinorTestSupport` (`Sources/EMinorTestSupport/TestSupport.swift`), shared by every test target. Helpers that rely on a module's internals (`RecordingFileAccess`, `makeStore`) stay in that module's test target, in its `TestSupport.swift`
- Time zones in tests use `TimeZone(secondsFromGMT:)`, never identifiers (Linux may lack tzdata)
- Core tests use `@testable import EMinorCore`, so they run in debug only; `swift test -c release` is not supported
- Dependencies are faked with hand-written types conforming to protocols; no mocking libraries
- File system tests run against temporary directories, never against the real config or notes folder. Use `withTemporaryRoot { root in … }` from `EMinorTestSupport`: it gives each test its own symlink-resolved directory and removes it afterwards
- Fixtures, fakes and harnesses per test target, and the two exceptions to "tests never sleep", are described in `Tests/AGENTS.md`
- No network access in tests
- Every bug fix comes with a test that fails without the fix
- Cover success and failure paths; spec examples (slugs, frontmatter, refs, protocol messages) are good test cases
- App UI is verified by a manual checklist (`docs/app-checklist.md`); a change to `App/` adds or updates its rows

## Commits

- Small, focused commits. Do not mix refactoring with behaviour changes
- Conventional Commit prefixes: `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:`
- Subject in the imperative mood, at most 72 characters; the body explains why when it is not obvious

### Sensitive and personal data

The repository is public, and a pushed commit cannot be taken back. Before every commit and push, review the staged diff (`git diff --cached`) and the commit messages for:

- secrets: API keys, tokens, passwords, private keys, certificates, signing identities, provisioning profiles, `.env` files
- personal data: email addresses other than the GitHub noreply address, absolute paths with a real user name (`/Users/<name>/…`), machine or host names, names of employers, clients or other people
- note content: real notes, titles or folder names from the maintainer's notes; fixtures and examples are made up
- images: screenshots and recordings show only the demo note and the app, no other windows, menu bar items, notifications or file names

Tests and docs use placeholders (`/Users/someone`, `~/Notes`, `example.com`). Commits use `bakurin@users.noreply.github.com` as author and committer email. When anything above shows up, do not commit or push; remove it and tell the maintainer. A secret that was ever pushed is revoked and rotated, not only deleted from the tree
