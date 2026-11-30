# Editor font family

## Overview

- Implement D51: `editorFont` accepts `"monospaced"`, `"proportional"` or any other non-empty string naming a font family (`"JetBrains Mono"`)
- A family applies to all editor text, code included; under `"proportional"` code stays in the system monospaced font
- Settings → Appearance → Font lists "System Monospaced", "System Proportional", then the installed fixed-pitch families sorted by name ignoring case. A configured family that is not installed is listed as "<family> (not installed)" and stays selected
- A family that is not installed draws in the system monospaced font, without a warning; the setting is never rewritten
- Bold and italic use the family's faces; a family without such a face shows the closest face it has (bold+italic → bold → italic → regular)
- No settings version bump: older builds read a family name as an invalid value, use the default with a warning and keep the value when writing

## Context (from discovery)

- Spec and decision are already committed (27fe4fe): `docs/spec/settings.md` (Settings table, Values, Settings window section), `docs/spec/app.md` (Editor → Fonts), `docs/decisions.md` D51
- Core: `Sources/EMinorCore/EditorFont.swift` is a two-case `String` enum; `UserSettings.editorFont(from:)` parses it through `enumeration(from:)`; `ConfigFile.value(for:from:)` already stores `editorFont` text as a JSON string, and validity comes from `UserSettings.isValid(_:for:)`
- CLI: `Sources/EMinorCLIKit/Settings.swift:35` `rules(of:)` says "editorFont must be monospaced or proportional"; `SettingReport.swift:61` reports `settings.editorFont.rawValue`
- App core: `Sources/EMinorAppCore/SettingsController+Writes.swift:14` `setEditorFont(_:)` writes `editorFont.rawValue`; `PanelSettings` carries `EditorFont`. Off-actor work is marked `@concurrent` (`StylingPipeline.swift:69`, `CommandLineToolInstallation.swift:27`), every file is wrapped in `#if os(macOS)`, and AppKit is already imported there (`ModifierFlagsMapping.swift`). Async work exposes `waitUntilIdle()` for tests (`StylingPipeline`, `SettingsController`, `EditorSession`)
- App: `App/EditorTheme.swift` (`textFont(editorFont:size:)`; `font(for:)` always uses the system monospaced font for code and builds bold/italic through `withSymbolicTraits`), `App/PanelController.swift:112` restyles only when `EditorStyle` (font, size) changes, `App/Settings/AppearanceSettingsView.swift` (`Picker` over `EditorFont.allCases`, already a pop-up inside the grouped `Form`; titles "Monospaced"/"Proportional"), `App/Settings/SettingsWindowController.swift` (window is created once and reused; `windowDidBecomeKey` already refreshes `LoginItemModel`)
- Unchanged by the new enum: `PanelController.EditorStyle` (equality), `SettingsController+Writes.swift:14`, `SettingReport.swift:61`, `UserSettings.swift:290`, `ConfigFile.swift:128`
- Tests that treat family names as invalid or rely on `CaseIterable` and must change in Task 2: `Tests/EMinorCoreTests/EditorFontTests.swift:7` (`allCases`), `Tests/EMinorCoreTests/UserSettingsTests.swift:193-194` and `:325` (warning order uses `"serif"`), `Tests/EMinorCoreTests/ConfigFileTests.swift:418-419`, `Tests/EMinorCLIKitTests/ConfigSetCommandTests.swift:81` (`"serif"` as an invalid value). `Tests/EMinorCLIKitTests/CLIErrorTests.swift:73` changes with the message in Task 3
- Font facts on macOS (checked with probes): `NSFontManager.font(withFamily:…)` and `NSFontDescriptor` match family names case-insensitively (`"menlo"` gives Menlo); Courier is not in the Core Text available-fonts collection but `font(withFamily: "Courier")` still draws it; Menlo (4 faces) and Monaco (1 face) are fully monospaced, Helvetica has no monospaced face; `convert(_:toHaveTrait:)` returns the input font when the family lacks the face
- Existing test fakes `GatedStyler` and `GatedFileAccess` (`Tests/EMinorAppCoreTests/TestSupport.swift:53`, `:128`) block one semaphore and cannot order two held calls; per-target fakes are listed in `Tests/AGENTS.md`
- Checklist: `docs/app-checklist.md:57` (live apply) and `:98` (proportional font keeps code monospaced)
- Architecture: `docs/architecture.md:22` (module table), `:25` ("Built so far"), `:157` (Settings window and `SettingsController`)

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task)
- complete each task fully before moving to the next
- make small, focused changes; one commit per task
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- before each commit: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`; tasks that touch `App/` (or change a type `App/` uses) also run `make project` and `xcodebuild -scheme EMinor -configuration Debug build`

## Testing Strategy

- **unit tests**: Swift Testing in `EMinorCoreTests`, `EMinorCLIKitTests`, `EMinorAppCoreTests`
- **installed fonts**: font resolution and the fixed-pitch list are tested against fonts every macOS install has (Menlo and Monaco are fixed-pitch, Helvetica is not), so the tests need no fixtures
- **refresh ordering**: the menu model's loader is injected. A continuation-based fake (`ControlledFontFamilyLoader`, state guarded by `Mutex`) suspends each call until the test resumes that call with a result, so out-of-order completion is tested without blocking threads or sleeping; `waitUntilIdle()` awaits every load the model started
- **app UI**: no e2e suite; `App/` is verified through new rows in `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope

## Solution Overview

- `EditorFont` gains `case family(String)` and keeps a manual `RawRepresentable` conformance, so the config parsing (`enumeration(from:)`), `setEditorFont` and `SettingReport` keep working unchanged. `CaseIterable` goes: the Settings list is no longer the type's cases
- Whether a family is installed is an app question (installed fonts differ per Mac and the core is Linux-safe). One helper in `EMinorAppCore`, `EditorFontFaces`, answers it and builds the faces; the editor and the Settings pop-up both use it, so "(not installed)" in Settings always means the editor falls back, and it is unit tested
- Family names match exactly and case-sensitively, the same rule the reserved words follow. AppKit matches case-insensitively, so `EditorFontFaces` accepts a font only when its `familyName` equals the setting. Canonicalising case would break the pop-up's selection, which must equal the stored value
- The list of fixed-pitch families comes from Core Text, which is thread-safe, so it loads off the main actor. Whether the configured family is installed is checked on the main actor with `EditorFontFaces`, which is cheap and immediate, so nothing flashes "(not installed)" while the list loads
- What the pop-up lists is app logic, so it lives in `EMinorAppCore` as a pure function, unit tested; `App/` only maps each entry to a localized title
- An installed family that is not fixed-pitch (set through the CLI, `"Helvetica"`) is listed under its own name so the pop-up has a selection; it is not offered otherwise. This closes a gap in the spec (Task 1)
- A font installed while the app runs reaches the editor at the next launch or the next font setting change; restyling on font-registration notifications is not worth it now

## Technical Details

- `EditorFont` (`EMinorCore`):
  - `public enum EditorFont: Hashable, Sendable, RawRepresentable { case monospaced, proportional, family(String) }`
  - `init?(rawValue:)`: `"monospaced"` and `"proportional"` exactly, `""` → `nil`, anything else → `.family(rawValue)` stored as written
  - `rawValue`: the reserved word or the family name
  - `///` doc comment states the contract: `.family` is not checked against installed fonts, and its name is never empty or a reserved word (values built through `init(rawValue:)` keep this; code that builds `.family` directly must too, or the value does not round-trip)
- `EditorFontFaces` (`EMinorAppCore`, `#if os(macOS)`, `@MainActor enum`, imports AppKit):
  - `static func font(family: String, size: CGFloat) -> NSFont?`: `NSFontManager.shared.font(withFamily:traits: [], weight: 5, size:)`, accepted only when `familyName == family`; `nil` otherwise
  - `static func isInstalled(_ family: String) -> Bool`: `font(family:size:) != nil`
  - `static func font(_ base: NSFont, adding traits: NSFontTraitMask) -> NSFont`: tries the requested traits, then bold alone, then italic alone (each only when requested), through `convert(_:toHaveTrait:)`; accepts the first result that keeps the family and has those traits (`NSFontManager.traits(of:)`); otherwise `base`
- `FixedPitchFontFamilies` (`EMinorAppCore`, `#if os(macOS)`, `enum`):
  - `@concurrent static func load() async -> [String]`: `CTFontCollectionCreateFromAvailableFonts` → matching descriptors; each descriptor's `kCTFontFamilyNameAttribute`, and the `kCTFontSymbolicTrait` entry inside its `kCTFontTraitsAttribute` dictionary. A family is fixed-pitch when every face has `.traitMonoSpace`: this keeps out proportional families that ship a single monospaced face, at the cost of dropping a monospaced family with one mis-flagged face. Returns unique names in no particular order
- `EditorFontMenu` (`EMinorAppCore`, `#if os(macOS)`):
  - `enum EditorFontMenuItem: Hashable, Sendable { case systemMonospaced, systemProportional, family(String), missingFamily(String) }` with a computed `font: EditorFont`
  - `static func items(current: EditorFont, isCurrentInstalled: Bool, fixedPitchFamilies: [String]) -> [EditorFontMenuItem]`: the two system entries, then `fixedPitchFamilies` plus the current family when it is not in that list, sorted with `compare(_:options: .caseInsensitive)`, ties broken by plain comparison so the order is stable. The current family is `.missingFamily` when `isCurrentInstalled` is `false`, `.family` otherwise; `isCurrentInstalled` is ignored for the system entries
- `EditorFontMenuModel` (`EMinorAppCore`, `#if os(macOS)`, `@Observable @MainActor final class`):
  - `private(set) var fixedPitchFamilies: [String]`, empty until the first load finishes
  - `refresh()` cancels the load in flight and starts a new one; only the latest load publishes its result
  - `waitUntilIdle()` awaits every load started, cancelled ones included
  - takes the loader as an injected `@Sendable () async -> [String]`; `App/` passes `FixedPitchFontFamilies.load`
- `EditorTheme` (`App/`):
  - `textFont(editorFont:size:)`: `.monospaced` → `.monospacedSystemFont`, `.proportional` → `.systemFont`, `.family(name)` → `EditorFontFaces.font(family:size:) ?? .monospacedSystemFont`
  - code spans use the system monospaced font only under `.proportional`; otherwise they use the text font
  - bold/italic: `EditorFontFaces.font(_:adding:)` when the text font came from a family; the system fonts keep the current `withSymbolicTraits` path, so their behaviour does not change
- Settings pop-up (`App/`): `Picker` over `EditorFontMenu.items(current:isCurrentInstalled:fixedPitchFamilies:)` tagged by `item.font`, titles from the item ("System Monospaced", "System Proportional", the family name, "<family> (not installed)"); `isCurrentInstalled` comes from `EditorFontFaces.isInstalled`. `SettingsWindowController` owns one `EditorFontMenuModel` and calls `refresh()` in `windowDidBecomeKey`, so a newly installed font appears each time the window is brought forward. No picker style change: the grouped `Form` already draws a pop-up
- CLI: `rules(of: .editorFont)` → `"editorFont must be monospaced, proportional or a font family name"`

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): spec clarification, code, tests, checklist rows, docs
- **Post-Completion** (no checkboxes): running the manual checklist rows on a Mac with a third-party monospaced font installed

## Implementation Steps

### Task 1: Clarify the font spec

**Files:**
- Modify: `docs/spec/settings.md`
- Modify: `docs/spec/app.md`

- [x] `settings.md` Values: family names match installed families exactly and case-sensitively; `"menlo"` is "not installed under this exact name" even though Menlo is
- [x] `settings.md` Settings window: an installed family that is not fixed-pitch, when it is the configured value, is listed under its own name and selected; it is not offered otherwise
- [x] `app.md` Fonts: "not installed" uses the same exact match; a font installed while the app runs is used from the next launch or the next font setting change; bold/italic fall back to the closest face the family has
- [x] commit `docs: clarify editor font family matching and listing`

### Task 2: Accept font family names in the core

**Files:**
- Modify: `Sources/EMinorCore/EditorFont.swift`
- Modify: `Tests/EMinorCoreTests/EditorFontTests.swift`
- Modify: `Tests/EMinorCoreTests/UserSettingsTests.swift`
- Modify: `Tests/EMinorCoreTests/ConfigFileTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigSetCommandTests.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerWriteTests.swift`
- Modify: `App/Settings/AppearanceSettingsView.swift`
- Modify: `App/EditorTheme.swift`

- [x] add `case family(String)` with the manual `RawRepresentable` conformance and contract doc comment; drop `CaseIterable`
- [x] fix compile fallout in `App/` with the smallest change that keeps behaviour (`AppearanceSettingsView` lists the two system entries until Task 8; `EditorTheme` treats `.family` as monospaced until Task 7)
- [x] `EditorFontTests`: replace `rawValuesAreTheSpecSpellings` with parameterized round trips (`"monospaced"`, `"proportional"`, `"JetBrains Mono"`, `"Monospaced"` → family, `" Menlo "` kept as written, non-ASCII name byte-exact with `expectSameBytes`); `""` → `nil`
- [x] `UserSettingsTests`: `"serif"` and `"Monospaced"` move to the valid cases as `.family`; `""` stays invalid; the warning-order test uses `""` for `editorFont`
- [x] `ConfigFileTests`: `set(.editorFont, to: "JetBrains Mono")` stores the string as written; `"Monospaced"` and `"serif"` leave the invalid list, `""` stays
- [x] `ConfigSetCommandTests.swift:81`: the invalid `editorFont` row uses `""` (message unchanged until Task 3)
- [x] `SettingsControllerWriteTests`: `setEditorFont(.family("JetBrains Mono"))` writes `"JetBrains Mono"` and applies it to `PanelSettings`
- [x] run tests, lint, `make project` and the app build - must pass before task 3

### Task 3: Explain font family names in the CLI

**Files:**
- Modify: `Sources/EMinorCLIKit/Settings.swift`
- Modify: `Tests/EMinorCLIKitTests/CLIErrorTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigSetCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigGetCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigListCommandTests.swift`

- [x] update `rules(of: .editorFont)`
- [x] update the expected message in `CLIErrorTests.swift:73` and `ConfigSetCommandTests.swift:81`
- [x] `config set editorFont "JetBrains Mono"` writes the family
- [x] `config get editorFont` and `config list` (text and `--json`) report a family name with source `file`
- [x] run tests and lint - must pass before task 4

### Task 4: Resolve family fonts and faces

**Files:**
- Create: `Sources/EMinorAppCore/EditorFontFaces.swift`
- Create: `Tests/EMinorAppCoreTests/EditorFontFacesTests.swift`

- [x] add `EditorFontFaces` as described in Technical Details, inside `#if os(macOS)`
- [x] tests: `"Menlo"` resolves to Menlo at the requested size; `"menlo"`, `"MENLO"` and `"No Such Font"` resolve to `nil` and are not installed; Menlo with bold+italic gives a bold italic Menlo face; Menlo with bold gives a bold Menlo face; Monaco (one face) with bold and with bold+italic returns the regular Monaco face
- [x] run tests and lint - must pass before task 5

### Task 5: List the fixed-pitch font families

**Files:**
- Create: `Sources/EMinorAppCore/FixedPitchFontFamilies.swift`
- Create: `Tests/EMinorAppCoreTests/FixedPitchFontFamiliesTests.swift`

- [x] add `FixedPitchFontFamilies` with the `@concurrent` Core Text `load()`, inside `#if os(macOS)`
- [x] tests: `load()` contains Menlo and Monaco, not Helvetica, and has no duplicates
- [x] run tests and lint - must pass before task 6

### Task 6: Decide the Font pop-up entries

**Files:**
- Create: `Sources/EMinorAppCore/EditorFontMenu.swift`
- Create: `Sources/EMinorAppCore/EditorFontMenuModel.swift`
- Create: `Tests/EMinorAppCoreTests/EditorFontMenuTests.swift`
- Create: `Tests/EMinorAppCoreTests/EditorFontMenuModelTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift`

- [x] add `EditorFontMenuItem`, `EditorFontMenu.items(current:isCurrentInstalled:fixedPitchFamilies:)` and `EditorFontMenuModel` with `refresh()` and `waitUntilIdle()`, inside `#if os(macOS)`
- [x] parameterized tests for `items`: system entries first; families sorted ignoring case (`"anonymous Pro"` before `"Menlo"`); current fixed-pitch family listed once; current family not installed added as `.missingFamily` in sorted position; current installed proportional family added as `.family`; family names differing only in case are distinct; with an empty family list the current family is still listed; every item's `font` round-trips through `rawValue`
- [x] add `ControlledFontFamilyLoader` to the test target's `TestSupport.swift`: each call suspends on a continuation stored under a `Mutex`; the test awaits `waitUntilCalled(times:)` and finishes a call with `resume(call:with:)`
- [x] model tests: the family list is empty before the first load; after `refresh()` and `waitUntilIdle()` it holds the loader's result; with two refreshes in flight, resuming the second then the first leaves the second's result
- [x] run tests and lint - must pass before task 7

### Task 7: Draw the editor in the configured family

**Files:**
- Modify: `App/EditorTheme.swift`
- Modify: `docs/app-checklist.md`

- [x] resolve `.family` through `EditorFontFaces.font(family:size:)` with the monospaced fallback
- [x] code spans use the text font except under `.proportional`
- [x] bold/italic for a family through `EditorFontFaces.font(_:adding:)`; system fonts keep their current path
- [x] checklist rows: a family draws prose and code; bold, italic and bold italic in a family with all four faces; a family with bold but no bold italic shows bold for `***text***`; a family without italic shows regular for `*text*`; a missing family falls back to the system monospaced font with no warning and the file unchanged; `editorFont "menlo"` draws the system monospaced font; after installing a missing family, the next launch draws it; `"proportional"` keeps code monospaced (existing row); headings, bold and italic still render for both system fonts
- [x] run tests, lint, `make project` and the app build - must pass before task 8

### Task 8: Offer installed fixed-pitch families in Settings

**Files:**
- Modify: `App/Settings/AppearanceSettingsView.swift`
- Modify: `App/Settings/SettingsWindowController.swift`
- Modify: `docs/app-checklist.md`

- [x] `SettingsWindowController` owns an `EditorFontMenuModel` built with `FixedPitchFontFamilies.load`, passes it to `AppearanceSettingsView` and calls `refresh()` in `windowDidBecomeKey`
- [x] the Font `Picker` lists `EditorFontMenu.items` with localized titles, `isCurrentInstalled` from `EditorFontFaces.isInstalled`; selecting writes through `setEditorFont`
- [x] remove the `EditorFont.title` extension that listed the old cases
- [x] checklist rows: the pop-up shows "System Monospaced" and "System Proportional", then fixed-pitch families only, sorted ignoring case; a font installed while the window is closed appears on reopen; a missing family shows "(not installed)" and stays selected; `"menlo"` shows "(not installed)"; an installed family never shows "(not installed)", not even right after launch; a CLI-set proportional family shows under its name; picking an entry applies immediately; `eminor config set editorFont "<family>"` applies without a restart (extend row 57); VoiceOver reads the pop-up label
- [x] run tests, lint, `make project` and the app build - must pass before task 9

### Task 9: Verify acceptance criteria

- [x] every Overview bullet is implemented
- [x] edge cases: `""` invalid; reserved words case-sensitive; family names case-sensitive in both the editor and Settings; missing family never rewrites the file; older-build compatibility unchanged (no version bump)
- [x] full suite: `swift build && swift test && swift format lint --strict --recursive Sources Tests App`
- [x] `make project && xcodebuild -scheme EMinor -configuration Debug build`

### Task 10: [Final] Update documentation

- [x] `docs/architecture.md`: add `EditorFontFaces`, `FixedPitchFontFamilies`, `EditorFontMenu` and `EditorFontMenuModel` to the module table (`:22`) and "Built so far" (`:25`), and describe the font list refresh next to the Settings window description (`:157`)
- [x] `Tests/AGENTS.md`: list `ControlledFontFamilyLoader` with the `EMinorAppCoreTests` fakes, and note that `EditorFontFacesTests` and `FixedPitchFontFamiliesTests` use the Mac's installed system fonts
- [x] update `AGENTS.md` only if a new convention came up
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**
- run the new `docs/app-checklist.md` rows with at least one third-party monospaced font installed (e.g. JetBrains Mono), then uninstall it to check the fallback and the "(not installed)" entry
- check the pop-up's load time on a Mac with many fonts installed; the family list loads off the main actor, so the window should open without a stall
