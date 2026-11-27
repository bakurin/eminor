# Command-line tool inside the app bundle

## Overview

- Plan B of the Settings slice: `EMinor.app` ships the `eminor` binary, and a menu bar item "Tools ▸ Install Command-Line Tool…" links it into `~/.local/bin`, replacing the README's stop-gap of copying a release build there (`docs/spec/cli.md` "Installation")
- Plan A (settings window) has landed; this plan builds on it. Next slice: `sync-and-conflicts.md`
- Resolved with the maintainer:
  - the install item lives in a "Tools" submenu of the menu bar menu, after "Settings…", not in the Settings window
  - an existing file at `~/.local/bin/eminor` that is not a link into an app bundle's `Contents/Helpers/eminor` (the README's copied binary, a link elsewhere, dangling or not) is replaced only after the user confirms; a link into an app bundle's helper (this app, an older build, a moved or duplicated app, dangling or not) is replaced without asking
  - whether `~/.local/bin` is on `PATH` is not detected and shell profiles are never edited; the success message says how to add it
- Decisions made while planning (Claude owns technical decisions, CLAUDE.local.md):
  - the binary goes to `EMinor.app/Contents/Helpers/eminor`, not `Contents/MacOS/eminor`: the app's executable is `Contents/MacOS/EMinor`, and on the default case-insensitive APFS volume the two names are the same file. `Contents/Helpers` is the standard place for helper tools and is signed as nested code (D48)
  - the binary is built by an Xcode command-line tool target `EMinorCLITool` in `project.yml` (`PRODUCT_NAME: eminor`, `PRODUCT_MODULE_NAME: EMinorCLITool`) that compiles `Sources/eminor/main.swift` against a new `EMinorCLIKit` library product of the package. The app target copies it into `Contents/Helpers` with code signing on copy. The target and module are not named `eminor`, because Xcode keeps a project target's intermediates in `<Target>.build/` and its module in `Build/Products/<Config>/<Module>.swiftmodule`, which would be the same paths as the app target `EMinor`'s on a case-insensitive volume. Xcode cannot embed a SwiftPM executable product, and a script phase running `swift build` would build the dependencies a second time outside Xcode's dependency graph and fight user script sandboxing (rejected in D48)
  - shared build settings (Swift version, strict concurrency, warnings as errors, actor isolation, deployment target, ad-hoc signing) move to project-level `settings.base`, so the two targets cannot drift; app-only keys (Info.plist keys, `MARKETING_VERSION`, bundle ID) stay on `EMinor`. The tool gets `PRODUCT_BUNDLE_IDENTIFIER: app.eminor.EMinor.cli` with `GENERATE_INFOPLIST_FILE: YES` and `CREATE_INFOPLIST_SECTION_IN_BINARY: YES`, so its code signature carries a stable identifier instead of `eminor-<hash>` (a bare tool is signed with its bundle ID only when an Info.plist is embedded in the binary), and `ENABLE_DEBUG_DYLIB: NO`, so a Debug helper does not load a `eminor.debug.dylib` nothing copies
  - a CLI that runs from inside an app bundle (`realpath` of its executable ends in `<bundle>.app/Contents/Helpers/eminor`) launches that bundle (`open <bundle>`) instead of whatever copy Launch Services prefers (`open -b app.eminor.EMinor`), so the linked CLI and the app it starts are the same build. A CLI outside a bundle (`swift run`, `make cli`) keeps `open -b` (D48, `cli.md`)
  - the link at `~/.local/bin/eminor` is inspected without following it (lstat semantics), its destination resolved against the link's directory and compared to the helper after resolving symbolic links on both sides (the app can be reached through a linked folder such as `/tmp`); the bundle-suffix check for a replaceable link uses the standardised path without resolving
  - the link is created atomically: a temporary link `.eminor-<random>.tmp` in the link's directory, then POSIX `rename(2)` over the target (`FileManager.moveItem` fails on an existing destination), so a failure never leaves `~/.local/bin/eminor` missing when something was there
  - confirmation names what was confirmed: `install(confirmedReplacing:)` takes the occupant the user agreed to replace and proceeds only when the path still holds that occupant
  - the install logic is `CommandLineToolInstaller` in `EMinorAppCore`, tested on temporary directories; `install` reports `.linked` or `.alreadyInstalled`, so the App never inspects or branches on states: it calls `install`, asks when told confirmation is needed, and shows the result or the error
  - the item is always "Install Command-Line Tool…"; installing when the link already points at this app reports that it is installed. Uninstalling is `rm ~/.local/bin/eminor`, documented in the README
  - a test pins every `MARKETING_VERSION` in `project.yml` to `EMinorVersion.current`, so the bundled CLI's `--version` and the app's displayed version agree. Runtime compatibility between the CLI and the app is the control protocol's `v` field, not this version
- Out of scope:
  - shell completion installation (`eminor --generate-completion-script` stays manual)
  - detecting `PATH`, editing shell profiles, installing to `/usr/local/bin` (needs admin rights)
  - a Linux CLI package

## Context (from discovery)

- Specs: `docs/spec/cli.md` "Installation" (says `Contents/MacOS/eminor` and a menu item) and the UI-command launch rule (`open -b app.eminor.EMinor`), `docs/spec/app.md` "Menu bar"; D3 (local signing, no sandbox), D42 (`Package.resolved` copied into the generated project by `make project`)
- `Package.swift`: products `EMinorCore`, `EMinorCoreApple`, `EMinorAppCore` (libraries) and `eminor` (executable); `EMinorCLIKit` is a target without a product. `Sources/eminor/main.swift` is three lines calling `CLI.run(arguments:context:)`
- `project.yml`: one `application` target `EMinor` with ad-hoc signing (`CODE_SIGN_IDENTITY: "-"`, `CODE_SIGN_STYLE: Manual`), Swift 6, warnings as errors, `ENABLE_USER_SCRIPT_SANDBOXING: YES`, approachable concurrency off, all under the target's `settings.base`. XcodeGen 2.49 supports dependency `copy: {destination: wrapper, subpath: Contents/Helpers}` with `codeSign: true`; package products are linked statically, so the tool needs nothing else embedded
- Debug builds put `EMinor.debug.dylib` and `__preview.dylib` in `Contents/MacOS` (`ENABLE_DEBUG_DYLIB` defaults on)
- `Sources/EMinorCLIKit/AppLauncher.swift` runs `open -b app.eminor.EMinor`; `CLIContext.launchApp` is set in `CLIContext.live()` (the only place that reads process state), and tests replace it through `CLITestHarness.launchApp`
- `Sources/EMinorCLIKit/EMinorVersion.swift`: `internal` `current = "0.1.0"`, separate from `MARKETING_VERSION: "0.1.0"` in `project.yml`
- `App/MenuBarContent.swift`: the menu; `App/AppController.swift`: menu actions, home from `homeDirectoryForCurrentUser` (ignores `$HOME`)
- README "Using the CLI": `make cli` + `cp .build/release/eminor ~/.local/bin/` as a stop-gap
- Decision log: plan A added D45–D47; this plan adds D48

## Development Approach

- **testing approach**: Regular (code first, then tests within the same task)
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
- the build task (3) and the App task (6) are checked with `make app`, shell checks on the built bundle and rows in `docs/app-checklist.md`

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- **`CommandLineToolInstaller`** (`EMinorAppCoreTests`): `withTemporaryRoot`, with a fake bundle (`EMinor.app/Contents/Helpers/eminor` as an executable file) and a fake home; asserts the link's destination with `destinationOfSymbolicLink`, that no `.eminor-*.tmp` is left behind, and that occupants are untouched until confirmed. Permission failures use `makeReadOnly` and skip as superuser. The branch where the temporary link is created but the rename fails is not reachable from a test (a directory that refuses the rename also refuses the link) and is covered by review
- **containing bundle** (`EMinorCLIKitTests`): the pure function that maps an executable path to the bundle to launch, table-driven
- **version pin** (`EMinorCLIKitTests`): `@testable import EMinorCLIKit`, reads `project.yml` relative to `#filePath` and matches `MARKETING_VERSION` lines with a regex over the whole file (no line splitting, which AGENTS.md reserves for `LineIterator`)
- **App and bundle**: `make app`, `codesign --verify --deep --strict` on the bundle, `codesign -dv` and `otool -L` on the helper, the helper's `--version`, checklist rows
- Commands: `swift build`, `swift test`, `make lint`, `make app`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

```
project.yml                                EMinor.app/Contents/
───────────                                ────────────────────
settings.base (shared)                     MacOS/EMinor          (app)
target EMinorCLITool (tool, → eminor)      Helpers/eminor        (CLI, signed on copy)
  Sources/eminor/main.swift ── EMinorCLIKit
target EMinor (app)                              ▲
  dependency EMinorCLITool, copied to            │ symlink
  Contents/Helpers                         ~/.local/bin/eminor

Menu: Tools ▸ Install Command-Line Tool…
  AppController ─▶ CommandLineToolInstaller (EMinorAppCore)
                    inspect → [confirm occupant] → install (temp link + rename)

eminor panel show (via the link) ─▶ AppLauncher: realpath in *.app/Contents/Helpers → open <that bundle>
```

## Technical Details

### `CommandLineToolInstaller` (`EMinorAppCore`, `struct`)

- `init(helperURL: URL, linkURL: URL)`; the App passes `Bundle.main.bundleURL/Contents/Helpers/eminor` and `<home>/.local/bin/eminor`
- `func inspect() -> CommandLineToolState`, classifying `linkURL` without following it (`attributesOfItem(atPath:)` type, then `destinationOfSymbolicLink` for links):
  - `.helperMissing`: no executable at `helperURL` (a build without the tool target, a damaged bundle)
  - `.notInstalled`: nothing at `linkURL`, not even a dangling link. Any other failure to read the path's attributes (an unsearchable `~/.local/bin`) also counts as `.notInstalled`, so `install` then fails with `.writeFailed` rather than reporting a directory that is not there
  - `.installed`: a link whose destination, made absolute against the link's directory, has the same `standardizedFileURL.path` as `helperURL`
  - `.replaceable`: a link, dangling or not, whose destination path ends in `.app/Contents/Helpers/eminor` but is not `helperURL`
  - `.occupied(CommandLineToolOccupant)`: `.file` (a regular file, such as the copied release binary) or `.link(String)` (a link elsewhere, dangling or not, or to a directory; its destination for the confirmation text). `Equatable`
  - `.blocked`: a directory, or anything else at the path; never replaced
- `func install(confirmedReplacing confirmed: CommandLineToolOccupant?, random: inout some RandomNumberGenerator) throws(CommandLineToolInstallError) -> CommandLineToolInstallResult` (`.linked`, `.alreadyInstalled`):
  - inspects first: `.installed` returns `.alreadyInstalled` without writing; `.blocked` throws `.blocked`; `.helperMissing` throws `.helperMissing`; `.occupied(occupant)` throws `.needsConfirmation(occupant)` unless `occupant == confirmed`. `confirmed` is ignored for `.notInstalled` and `.replaceable`
  - creates `~/.local/bin` with intermediate directories and default permissions when missing (a symbolic link to a directory at `~/.local/bin` is used as is)
  - creates the link at `.eminor-<random>.tmp` in the link's directory with `createSymbolicLink(at:withDestinationURL:)`, then POSIX `rename` over `linkURL` and returns `.linked`; on a failed rename removes the temporary link; both failures throw `.writeFailed`
- `CommandLineToolState`, `CommandLineToolOccupant`, `CommandLineToolInstallResult`, `CommandLineToolInstallError` (`helperMissing`, `blocked`, `needsConfirmation(CommandLineToolOccupant)`, `writeFailed`): typed, own files; `App/` owns the strings

### Launching the containing bundle (`EMinorCLIKit`)

- `AppLauncher.LaunchTarget` (nested enum): `.bundle(URL)`, `.bundleID`
- `AppLauncher.launchTarget(executableURL: URL?) -> LaunchTarget` (pure, internal, outside `#if os(macOS)` so it is tested everywhere): `.bundle(<…>/<name>.app)` when the path ends in `/<name>.app/Contents/Helpers/eminor`; `.bundleID` otherwise and for `nil`
- `AppLauncher.launch(_ target: LaunchTarget)` runs `open <bundle>` or `open -b app.eminor.EMinor`
- `CLIContext.launchApp` keeps its type `@Sendable () async throws -> Void`, so the public `CLIContext` init, `CLITestHarness` and the existing UI-command tests are unchanged. The closure in `CLIContext.live()` resolves the path when it runs, so note commands do no extra work: `Bundle.main.executableURL?.resolvingSymlinksInPath()` → `launchTarget(executableURL:)` → `launch(_:)`. `Bundle.main.executableURL` alone returns the link's path when the CLI runs through `~/.local/bin/eminor`, and `CommandLine.arguments[0]` is only `eminor`, so the symbolic links must be resolved

### Build

- `Package.swift`: `.library(name: "EMinorCLIKit", targets: ["EMinorCLIKit"])`
- `project.yml`:
  - project-level `settings.base`: `SWIFT_VERSION`, `SWIFT_STRICT_CONCURRENCY`, `SWIFT_TREAT_WARNINGS_AS_ERRORS`, `GCC_TREAT_WARNINGS_AS_ERRORS`, `SWIFT_DEFAULT_ACTOR_ISOLATION`, `SWIFT_APPROACHABLE_CONCURRENCY`, `MACOSX_DEPLOYMENT_TARGET`, `CODE_SIGN_STYLE: Manual`, `CODE_SIGN_IDENTITY: "-"`, `ENABLE_USER_SCRIPT_SANDBOXING`
  - target `EMinorCLITool`: `type: tool`, `platform: macOS`, sources `Sources/eminor`, dependency on package product `EMinorCLIKit`, `PRODUCT_NAME: eminor`, `PRODUCT_MODULE_NAME: EMinorCLITool`, `PRODUCT_BUNDLE_IDENTIFIER: app.eminor.EMinor.cli`, `GENERATE_INFOPLIST_FILE: YES`, `CREATE_INFOPLIST_SECTION_IN_BINARY: YES`, `ENABLE_DEBUG_DYLIB: NO`, `SKIP_INSTALL: YES`
  - target `EMinor` keeps its app-only keys and adds:

    ```yaml
    - target: EMinorCLITool
      embed: true
      codeSign: true
      copy:
        destination: wrapper
        subpath: Contents/Helpers
    ```

- `make app` is unchanged; `make cli` stays for building the CLI alone

### Menu

- "Tools" submenu after "Settings…" holding "Install Command-Line Tool…"
- `AppController.installCommandLineTool()`: activates the app and calls `install(confirmedReplacing: nil)`. On `.needsConfirmation(occupant)` it asks ("Replace the existing eminor at ~/.local/bin?" naming a file or the link's destination; "Replace" / "Cancel") and calls `install(confirmedReplacing: occupant)`, repeating if another occupant is reported. It then shows the result: `.linked` (with the line to add `~/.local/bin` to `PATH` for zsh and fish), `.alreadyInstalled`, or the error. It never calls `inspect()`

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, build config, tests, specs and docs in this repository
- **Post-Completion** (no checkboxes): running the checklist on a Mac and removing the old copied binary

## Implementation Steps

### Task 1: Record the decisions in the specs

**Files:**
- Modify: `docs/spec/cli.md`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`

- [x] `cli.md` Installation: the binary is at `EMinor.app/Contents/Helpers/eminor`; "Tools ▸ Install Command-Line Tool…" links it at `~/.local/bin/eminor`; links into an app bundle's helper are replaced, other files only after confirmation, directories never; `PATH` is the user's to set; uninstall by removing the link
- [x] `cli.md` UI commands: a CLI running from inside an app bundle launches that bundle; otherwise `open -b app.eminor.EMinor`
- [x] `app.md` Menu bar: add the Tools submenu after "Settings…"
- [x] `decisions.md` D48: helper location and the case-insensitive collisions (binary, target, module), Xcode tool target with an `EMinorCLIKit` product (rejected: SwiftPM build script phase, `Contents/MacOS/eminor`), launching the containing bundle, atomic link replacement, confirmation rule
- [x] no code, no tests; `make lint` unaffected

### Task 2: Pin the CLI version to the app version

**Files:**
- Create: `Tests/EMinorCLIKitTests/EMinorVersionTests.swift`

- [x] test reads `project.yml` (found relative to `#filePath`), finds every `MARKETING_VERSION` value with a regex over the whole file, requires at least one (`#require` with a message naming the file), and expects each to equal `EMinorVersion.current`
- [x] run `swift test` - must pass before task 3

### Task 3: Build `eminor` into the app bundle

**Files:**
- Modify: `Package.swift`
- Modify: `project.yml`
- Modify: `AGENTS.md`

- [x] add the `EMinorCLIKit` library product
- [x] move the shared settings to project level; add the `EMinorCLITool` target and the app's copy-and-sign dependency
- [x] `make app`; check: `Contents/Helpers/eminor` exists; the names listed by `ls Contents/MacOS` contain no exact `eminor` (`test -e` is true for it on a case-insensitive volume because `EMinor` exists); `codesign --verify --deep --strict` passes on the app; `codesign -dv` on the helper shows the ad-hoc signature and `Identifier=app.eminor.EMinor.cli`; `otool -L` on the helper lists only `/usr/lib` and `/System` libraries; the helper's `--version` prints `0.1.0`
- [x] two clean `make app` builds in a row, then an incremental build after touching `Sources/eminor/main.swift`, all without "multiple commands produce" or missing-file errors
- [x] `swift build` and `swift test` still pass (the package is unchanged apart from the product)
- [x] AGENTS.md: Build and test notes that `make app` also builds the bundled CLI; the "Swift modules" naming row and the module notes add the `EMinorCLIKit` product and the `EMinorCLITool` Xcode target
- [x] must pass before task 4

### Task 4: Launch the containing bundle

**Files:**
- Modify: `Sources/EMinorCLIKit/AppLauncher.swift`
- Modify: `Sources/EMinorCLIKit/CLIContext.swift`
- Create: `Tests/EMinorCLIKitTests/AppLauncherTests.swift`

- [x] add `LaunchTarget`, `launchTarget(executableURL:)` and `launch(_:)`; the `launchApp` closure in `CLIContext.live()` resolves `Bundle.main.executableURL` through symbolic links when it runs; the `launchApp` type is unchanged
- [x] tests (parameterized): `/Applications/EMinor.app/Contents/Helpers/eminor` → that bundle; a path with spaces (`EMinor copy.app`); `.build/release/eminor` and `/usr/local/bin/eminor` → bundle ID; `…/EMinor.app/Contents/MacOS/EMinor` and `…/Helpers/other` → bundle ID; `nil` → bundle ID
- [x] existing UI-command tests in `EMinorCLIKitTests` pass unchanged (they replace `launchApp`)
- [x] run `swift test` - must pass before task 5

### Task 5: `CommandLineToolInstaller`

**Files:**
- Create: `Sources/EMinorAppCore/CommandLineToolInstaller.swift`
- Create: `Sources/EMinorAppCore/CommandLineToolState.swift`
- Create: `Sources/EMinorAppCore/CommandLineToolOccupant.swift`
- Create: `Sources/EMinorAppCore/CommandLineToolInstallResult.swift`
- Create: `Sources/EMinorAppCore/CommandLineToolInstallError.swift`
- Create: `Tests/EMinorAppCoreTests/CommandLineToolInstallerTests.swift`

- [x] implement `inspect()` and `install(confirmedReplacing:random:)`
- [x] tests for `inspect()` (parameterized over fixtures): nothing; absolute link to the helper; relative link to the helper; link to the helper through a path with `..`; link to another app's helper, existing and dangling; link to `EMinor copy.app`'s helper; regular file; link to `/usr/bin/true`; dangling link elsewhere (→ `.occupied(.link)`); link to a directory (→ `.occupied(.link)`); directory (→ `.blocked`); helper missing
- [x] tests for `install`: creates `~/.local/bin` and the link and returns `.linked`; installs through a `~/.local/bin` that is a link to a directory; already installed returns `.alreadyInstalled` and writes nothing; a missing helper throws `.helperMissing` and creates neither `~/.local/bin` nor a link; replaces a replaceable link without confirmation; `confirmedReplacing` is ignored for `.notInstalled` and `.replaceable`
- [x] tests for confirmation: an occupied path without confirmation throws `.needsConfirmation(occupant)` and leaves the file byte for byte; with the matching occupant it is replaced; a confirmation for `.file` when the path now holds a link elsewhere throws `.needsConfirmation(.link(…))`; replacing a link to a directory replaces the link and leaves the directory
- [x] tests for failures: a directory throws `.blocked`; `~/.local` as a regular file throws `.writeFailed`; a read-only `~/.local/bin` holding a replaceable old link throws `.writeFailed` and the old link still points where it did; no `.eminor-*.tmp` remains after success or failure
- [x] run `swift test` - must pass before task 6

### Task 6: Tools menu and install flow in the app

**Files:**
- Modify: `App/MenuBarContent.swift`
- Modify: `App/AppController.swift`
- Create: `App/CommandLineToolInstallError+Text.swift`
- Modify: `docs/app-checklist.md`

- [x] add the Tools submenu and `installCommandLineTool()` with the confirmation and result alerts
- [x] checklist rows (back up the real `~/.local/bin/eminor` first and restore it afterwards; the app ignores `$HOME`): install creates `~/.local/bin/eminor` pointing into the running app, and `eminor --version` works in a new terminal; installing again says it is installed; the copied release binary from the README asks before replacing, and Cancel leaves it; a link from a moved or older build is replaced without asking; a directory at the path shows an error; the success message shows the `PATH` line; with a Debug build in `build/` and another copy in `/Applications`, `eminor panel show` through the link starts the build the link points into
- [x] `make app`; `swift test` still passes - must pass before task 7

### Task 7: Verify acceptance criteria

- [x] every requirement in Overview is implemented and reflected in the specs
- [x] edge cases (covered by CommandLineToolInstallerTests): dangling link into a deleted build, dangling link elsewhere, `~/.local/bin` missing, `~/.local` a file
- [x] run the full suite: `swift build`, `swift test`, `make lint`, `make app`
- [x] run the new rows of `docs/app-checklist.md` (skipped - manual, not automatable)

### Task 8: [Final] Update documentation

- [x] repository `README.md` "Using the CLI": install through "Tools ▸ Install Command-Line Tool…"; `make cli` remains for development; uninstall by removing the link; drop the stop-gap paragraph
- [x] `docs/architecture.md`: Build (the tool target, shared settings, the bundled helper); CLI (launching the containing bundle; `live()` also reads `Bundle.main`); the module table rows for `EMinorAppCore` (installer types) and `EMinor (app)` (bundles the helper); the "Built so far" paragraph; the module diagram if it shows Xcode targets
- [x] `docs/README.md` status line if the app row changes
- [x] move this plan to `docs/plans/completed/` (done by orchestrator)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- run the Tools menu rows of `docs/app-checklist.md` on a Mac, with the real `~/.local/bin/eminor` backed up
- remove the copied binary at `~/.local/bin/eminor` from the README's stop-gap, or let the installer replace it after confirming
