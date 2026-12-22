# Text and code font settings

## Overview

- Replace the single `editorFont` setting with two: `textFont` for all editor text except code, and `codeFont` for code blocks and inline code
- Since the Visual editor, prose reads better in a proportional font while code must stay monospaced. D51 tied code to the text font (or to the system monospaced font under `"proportional"`), so a proportional reading font and a chosen code font could not be combined
- The Text font pop-up lists every installed family; the Code font pop-up lists fixed-pitch families only
- Supersedes D51 in part with a new decision (D81)

## Context (from discovery)

- Core: `Sources/EMinorCore/EditorFont.swift` (`monospaced` / `proportional` / `family`), `SettingKey.swift`, `UserSettings.swift` (`editorFont(from:)` resolves through `enumeration(from:)`; exhaustive `SettingKey` switches at ~197-221), `ConfigFile.swift` (string-typed keys at ~128)
- CLI: `Sources/EMinorCLIKit/Settings.swift:34` (invalid-value message per key), `SettingReport.swift:60` (value per key). `config list` order and the valid-key list follow `SettingKey.allCases` (`SettingArgument.swift:8`)
- AppCore: `FixedPitchFontFamilies.swift` (one `@concurrent` Core Text scan, `Face` records with family and monospaced flag), `EditorFontMenu.swift` (items: two system entries + fixed-pitch families, configured family always listed, `.missingFamily`), `EditorFontMenuModel.swift` (one loader, `isInstalled`, latest-load-wins `refresh()`), `EditorFontFaces.swift` (kept as is), `PanelSettings.swift`, `SettingsController.swift:149-151` (reapplies panel settings when `PanelSettings` differs), `SettingsController+Writes.swift` (`setEditorFont`)
- App: `EditorTheme.swift` (`init(font:size:)`; code under `.proportional` uses system monospaced; `textFont(editorFont:size:)` falls back to system monospaced; `font(for:)` picks code by `codeKinds`), `EditorViewController.swift:26,210`, `Visual/VisualEditorCoordinator.swift:28` (placeholder `EditorTheme(font: .monospaced, …)`), `PanelController.swift:31-34,162-166` (`EditorStyle(font:size:)`), `Settings/AppearanceSettingsView.swift:7,31,65-66,128`, `Settings/SettingsWindowController.swift:11-14`
- Preview, PDF, grids and list indents need no code change: Preview text and cells go through `editorTheme.attributes(for:)` / `baseAttributes` (`PreviewTheme.swift:57-60,75-78`); Visual grids through `PreviewTheme(editorTheme:).tableContent` (`VisualEditorCoordinator.swift:176`), and the grid cache is cleared when the theme is set (`:28-32`); rich-text copy through `VisualPasteboardWriter.swift:81`; the PDF export takes a `PreviewTheme` (`NotePDFExporter.swift:9`); marker indents and symbol sizes use `baseAttributes`, the text font (`PreviewTheme.swift:46,161-163,220`, `VisualSymbolAttachment.swift:25`)
- Tests: `EditorFontTests`, `ConfigFileTests`, `UserSettingsTests`, `SettingKeyTests`, CLI `ConfigGet/Set/ListCommandTests`, `SettingArgumentTests`, `CLIErrorTests`, `ConfigFixture`, AppCore `FixedPitchFontFamiliesTests`, `EditorFontMenuTests`, `EditorFontMenuModelTests`, `SettingsControllerTests`, `SettingsControllerWriteTests`, `ControlledFontFamilyLoader` (`Tests/EMinorAppCoreTests/TestSupport.swift:337`)
- Docs: `docs/spec/settings.md` (example, keys table, values, Settings mock, pop-up rules, `list` order, the `config` command rules), `docs/spec/app.md` Fonts (D51 bullets), `docs/decisions.md` D51 (and D26, which D51 extends), `docs/README.md:15` (settings "Draft v1"), `docs/architecture.md:22,25,178,184`, `docs/app-checklist.md` (rows 128, 200-208, 366-373, 432), `Tests/AGENTS.md:14` (`EditorFontMenuModel` tests, `refresh()`, `FixedPitchFontFamiliesTests` and their loader)
- `docs/spec/cli.md` (`:27,270`) and `Skills/eminor/reference.md` (`:141-161`) only point to `settings.md` or use `<key>`; `settings.md` owns the `config` command rules, so the incompatible key change bumps `settings.md` only

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task)
- complete each task fully before moving to the next; each task is one focused commit and leaves `swift build`, `swift test` and the app build green
- every task includes new or updated tests for its code changes, success and failure paths
- all checks pass before starting the next task: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`, and when `App/` changed, `xcodegen generate` + `xcodebuild -scheme EMinor -configuration Debug build`
- a behaviour change updates `docs/` in the same commit
- update this plan file when scope changes during implementation

## Testing Strategy

- **unit tests**: Swift Testing, parameterized `@Test(arguments:)` for value tables; `expectSameBytes` where config bytes matter (unknown `editorFont` preserved byte for byte)
- **test values**: font values in fixtures and setter tests differ from the defaults (`textFont: "monospaced"`, `codeFont: "Menlo"`), so a test can tell a value read from the file from the default and a setter call changes the panel settings
- **UI**: no automated UI tests in this project; `App/` changes add or update rows in `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep the plan in sync with the work done

## Solution Overview

- Two keys in `config.json`, file `"version"` stays 1:

  | Key | Values | Default |
  |---|---|---|
  | `textFont` | `"monospaced"` \| `"proportional"` \| family name | `"proportional"` |
  | `codeFont` | `"monospaced"` \| family name | `"monospaced"` |

- `editorFont` is dropped without migration or fallback: in an existing file it is an unknown key, ignored, preserved byte for byte on writes, and never warned about. Older builds keep reading `editorFont` and keep `textFont`/`codeFont` as unknown keys, so nothing goes read-only. Anyone who set `editorFont` loses that choice on upgrade; D81 and the next release's changelog say so
- `CodeFont` is its own enum without a proportional case, so proportional code cannot be represented; `"proportional"` and `""` are invalid for `codeFont` (default with a warning)
- Both fonts share `fontSize`. Code spans (fenced and indented code blocks, inline code) use the code font, their backticks and fences included; everything else, other markdown syntax marks included, uses the text font. This holds in Markdown, Visual, Preview and the PDF export
- A family that is not installed falls back to the key's default without a warning: text → system proportional, code → system monospaced. The setting is never rewritten
- Settings → Appearance gets "Text font" and "Code font" pop-ups backed by one menu model fed by one Core Text scan that returns both family lists

## Technical Details

- `TextFont` (renamed from `EditorFont`): `monospaced`, `proportional`, `family(String)`, same raw values as today
- `UserSettings.defaultTextFont` (`.proportional`) and `UserSettings.defaultCodeFont` (`.monospaced`) sit next to `defaultFontSize`; `resolve(...)` and the App theme placeholders use them
- `CodeFont`: `monospaced`, `family(String)`; `init?(rawValue:)` returns `nil` for `""` and `"proportional"`; the check is exact and case-sensitive, so `"Proportional"` names a family
- `SettingKey`: `editorFont` replaced by `textFont`, `codeFont`, in this order after `hideOnDeactivate`, which gives the `list` order `notesDir, hotkey, appearance, fontSize, hideOnDeactivate, textFont, codeFont, alwaysOnTop, inactiveOpacity, hideScrollBars, openNotesIn, formatBar`
- CLI invalid-value messages: `textFont must be monospaced, proportional or a font family name`, `codeFont must be monospaced or a font family name`
- `config get/set/unset editorFont` fails with `invalid_argument` listing the valid keys (falls out of `SettingKey` having no such case)
- `PanelSettings` and the App's `EditorStyle` hold both `textFont` and `codeFont`, so a change of either one alone reaches the editor
- `EditorTheme(textFont:codeFont:size:)`: two base fonts and two "uses installed family" flags; `font(for:)` picks the code base when the span kinds intersect `codeKinds`, then applies bold/italic through `EditorFontFaces` for an installed family, or through descriptor traits for a system font
- Font families (`EMinorAppCore`): `FixedPitchFontFamilies` becomes `InstalledFontFamilies`, a value with `all` and `fixedPitch` family lists; its `@concurrent load()` makes the one existing Core Text pass and derives both lists from the `Face` records (`all`: distinct non-empty family names)
- Menus (`EMinorAppCore`):
  - `TextFontMenuItem`: `systemProportional`, `systemMonospaced`, `family`, `missingFamily`; `textFont` value. Items: System Proportional, System Monospaced, then all families
  - `CodeFontMenuItem`: `systemMonospaced`, `family`, `missingFamily`; `codeFont` value. Items: System Monospaced, then fixed-pitch families
  - Both keep today's rules: the configured family is always listed (added when absent from the candidate list, marked missing when not installed), sorted case-insensitively with a byte-order tiebreak. The shared sort-and-merge is a private helper in `FontMenu`
  - `FontMenuModel` (renamed from `EditorFontMenuModel`) keeps one loader (`() async -> InstalledFontFamilies`) and one latest-load-wins task, and returns `textItems(current:)` and `codeItems(current:)`
- The separator between the system entries and the families is a `Divider()` in the SwiftUI `Picker` content, a view concern only

## What Goes Where

- **Implementation Steps**: code, tests and docs in this repository
- **Post-Completion**: manual checklist run in the app, the changelog line at release time

## Implementation Steps

### Task 1: Rename `EditorFont` to `TextFont`

Refactor only; the key stays `editorFont` and behaviour is unchanged.

**Files:**
- Rename: `Sources/EMinorCore/EditorFont.swift` → `Sources/EMinorCore/TextFont.swift`
- Rename: `Tests/EMinorCoreTests/EditorFontTests.swift` → `Tests/EMinorCoreTests/TextFontTests.swift`
- Modify: every user of the type in `Sources/`, `App/`, `Tests/`

- [x] rename the type and its file, update doc comments to say "text font"
- [x] update call sites (`UserSettings`, `PanelSettings`, `EditorFontMenu`, `EditorFontMenuModel`, `SettingsController+Writes`, `EditorTheme`, `EditorViewController`, `PanelController`) and test users (`EditorFontMenuTests`, `EditorFontMenuModelTests`, `SettingsControllerTests`, `SettingsControllerWriteTests`)
- [x] rename the test file and its suite; no test behaviour changes
- [x] build, test, lint, build the app; commit as `refactor:`

### Task 2: Add `CodeFont` to the core

**Files:**
- Create: `Sources/EMinorCore/CodeFont.swift`
- Create: `Tests/EMinorCoreTests/CodeFontTests.swift`

- [x] add `CodeFont` (`monospaced`, `family(String)`), `RawRepresentable` with `""` and `"proportional"` rejected, public doc comment stating the contract
- [x] parameterized round-trip tests: `monospaced`, family names (`"JetBrains Mono"`, `"Monospaced"`, `"Proportional"`, `" proportional"`, a name with non-ASCII)
- [x] tests for rejected values: `""`, `"proportional"`
- [x] build, test, lint; commit as `feat:`

### Task 3: Replace the `editorFont` key with `textFont` and `codeFont`

The behaviour change: core settings, CLI, AppCore plumbing, rendering, and their docs in one commit: the exhaustive `SettingKey` switches in core and CLI change with the key, and App changes with them because `settings.editorFont`, `setEditorFont` and `PanelSettings.editorFont` go away. The Settings window keeps its one pop-up, bound to `textFont`, until Task 4.

**Files:**
- Modify: `Sources/EMinorCore/SettingKey.swift`, `UserSettings.swift`, `ConfigFile.swift`
- Modify: `Sources/EMinorCLIKit/Settings.swift`, `SettingReport.swift`
- Modify: `Sources/EMinorAppCore/PanelSettings.swift`, `SettingsController+Writes.swift`
- Modify: `App/EditorTheme.swift`, `App/EditorViewController.swift`, `App/Visual/VisualEditorCoordinator.swift`, `App/PanelController.swift`, `App/Settings/AppearanceSettingsView.swift`
- Modify: `Tests/EMinorCoreTests/ConfigFileTests.swift`, `UserSettingsTests.swift`, `SettingKeyTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigFixture.swift`, `ConfigGetCommandTests.swift`, `ConfigSetCommandTests.swift`, `ConfigListCommandTests.swift`, `SettingArgumentTests.swift`, `CLIErrorTests.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerTests.swift`, `SettingsControllerWriteTests.swift`
- Modify: `docs/spec/settings.md`, `docs/spec/app.md`, `docs/decisions.md`, `docs/README.md`, `docs/architecture.md`, `docs/app-checklist.md`

- [x] `SettingKey`: replace `editorFont` with `textFont`, `codeFont` after `hideOnDeactivate`
- [x] `UserSettings`: `textFont` and `codeFont` through `enumeration(from:)`, defaulting to the new `defaultTextFont` (`.proportional`) and `defaultCodeFont` (`.monospaced`); validity checks for both; `ConfigFile` treats both as string keys
- [x] CLI: invalid-value messages and report values for both keys
- [x] AppCore: `PanelSettings` carries `textFont` and `codeFont`; `SettingsController` gets `setTextFont` and `setCodeFont`, `setEditorFont` removed
- [x] App: `EditorTheme(textFont:codeFont:size:)` with per-key fallback (text → system proportional, code → system monospaced) and bold/italic through `EditorFontFaces` for both; `EditorStyle` holds both fonts; `configure(...)`, `PanelController`, and the placeholders in `EditorViewController.swift:26` and `VisualEditorCoordinator.swift:28` pass `UserSettings.defaultTextFont` and `defaultCodeFont`, so the theme before the first `configure` matches the defaults; the existing pop-up binds to `textFont`
- [x] core tests: defaults with neither key set; valid and invalid values for both keys (`codeFont` `"proportional"`, `""`, a number) give the default with a warning naming the key; a file with only `editorFont` gives the defaults with no warning
- [x] core tests: writing another key keeps an existing `editorFont` byte for byte (`expectSameBytes`)
- [x] core tests for `ConfigFile.set`: rejected `(.textFont, "")`, `(.codeFont, "")`, `(.codeFont, "proportional")` (replacing `(.editorFont, "")`); valid values for both keys, `(.codeFont, "Proportional")` stored as a family
- [x] CLI tests: `get`/`set`/`unset` for `textFont` and `codeFont`; `set codeFont proportional` fails with `invalid_argument`; `get editorFont`, `set editorFont x` and `unset editorFont` fail with `invalid_argument` listing the valid keys; `list` order
- [x] AppCore tests: settings snapshot carries both fonts; `setTextFont` / `setCodeFont` write the raw values; a file change of only `codeFont` calls `applyPanelSettings`, and a change of only `editorFont` does not; `unknownKeysAndInvalidValuesOfOtherKeysSurviveByteForByte` (`SettingsControllerWriteTests.swift:213-223`) uses `"codeFont": "proportional"` as its invalid value instead of `"editorFont": 5`; a new test writes a key to a file that holds only an `editorFont` and keeps it byte for byte
- [x] `settings.md` → v2: example, keys table (values and defaults; the "Settings window" cells of both keys are written in Task 4), values (`textFont`, `codeFont`, fallback rules), `list` order and JSON types, a version note that `editorFont` is no longer read
- [x] `app.md` Fonts section rewritten for two fonts and per-key fallback; code spans use the code font, their backticks and fences included
- [x] `decisions.md`: add D81 (decision; why; consequence: a configured `editorFont` is no longer read, so anyone who set it gets the defaults until they choose again; rejected: a legacy `editorFont` fallback or migration, a settings file version bump that would make older builds read-only, a separate code font size, a nested `fonts` object, drawing family names in their own font); mark D51 (and D26 if it names `editorFont`) superseded in part by D81
- [x] `docs/README.md:15`: settings spec "Draft v2"; `architecture.md:178`: `setTextFont`, `setCodeFont` in place of `setEditorFont`; `architecture.md:184`: the "(not installed)" fallback is per key
- [x] interim key names until Task 4 rewrites them for two pop-ups: `settings.md:146` and `app-checklist.md:369` say `textFont` instead of `editorFont`
- [x] `app-checklist.md`: rewrite rows 128, 200, 201, 205, 206 and 208 for `textFont` / `codeFont` and the per-key fallback; rewrite row 432 for checkbox size in a monospaced and a proportional text font; add rows for a proportional text font with monospaced code in Markdown, Visual, Preview and the PDF export, for a missing code family falling back to system monospaced, for bold, italic and heading code (`**`code`**`, `# `code``) in an installed code family, and for a leftover `editorFont` in `config.json` being ignored and kept after a change in Settings
- [x] build, test, lint, build the app; commit as `feat:`

### Task 4: Font family lists, menus and the two Settings pop-ups

One commit, because the menu types and the model's API are used by `App/Settings` and the app must keep building.

**Files:**
- Rename: `Sources/EMinorAppCore/FixedPitchFontFamilies.swift` → `InstalledFontFamilies.swift`
- Rename: `Sources/EMinorAppCore/EditorFontMenu.swift` → `FontMenu.swift` (plus `TextFontMenuItem.swift` / `CodeFontMenuItem.swift` if the one-type-per-file rule calls for it)
- Rename: `Sources/EMinorAppCore/EditorFontMenuModel.swift` → `FontMenuModel.swift`
- Rename/modify: `Tests/EMinorAppCoreTests/FixedPitchFontFamiliesTests.swift` → `InstalledFontFamiliesTests.swift`, `EditorFontMenuTests.swift` → `FontMenuTests.swift`, `EditorFontMenuModelTests.swift` → `FontMenuModelTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift` (`ControlledFontFamilyLoader` yields `InstalledFontFamilies`)
- Modify: `App/Settings/AppearanceSettingsView.swift`, `App/Settings/SettingsWindowController.swift`
- Modify: `docs/spec/settings.md`, `docs/architecture.md`, `docs/app-checklist.md`, `Tests/AGENTS.md`

- [x] `InstalledFontFamilies`: one Core Text pass returning `all` and `fixedPitch`
- [x] `TextFontMenuItem` / `CodeFontMenuItem` with their setting values; `FontMenu.textItems(...)` and `FontMenu.codeItems(...)` sharing the private sort-and-merge helper
- [x] `FontMenuModel`: one loader, latest load wins; `textItems(current:)`, `codeItems(current:)` mark a configured family that is not installed as missing
- [x] App: "Text font" and "Code font" pickers bound to `textFont` / `codeFont`, with a `Divider()` after the system entries; titles for the item cases (`String(localized:)`); the window controller builds `FontMenuModel(loadFamilies: InstalledFontFamilies.load, …)` and refreshes it each time the window opens
- [x] family tests: `all` contains Helvetica and Menlo with no duplicates; `fixedPitch` keeps today's cases; derivation from `Face` records (empty names ignored, a family with any proportional face is not fixed-pitch but is in `all`)
- [x] menu tests: entry order for both menus; case-insensitive sort; configured family added when absent (a proportional family in the code menu); `.missingFamily` when not installed; system values ignore `isCurrentInstalled`; item-to-value mapping for both item types (as today's `fontOfAnItem` table), `.missingFamily(name)` → `.family(name)` included
- [x] model tests: one refresh publishes both lists; a superseded refresh does not publish; items for missing families in both menus
- [x] `settings.md`: the keys table's "Settings window" cells for both keys, the Settings mock with both pop-ups, and the pop-up rules (Text font lists all families; Code font lists System Monospaced and fixed-pitch families; "(not installed)" entries; a non-fixed-pitch configured code family listed under its name)
- [x] `architecture.md:22,25,184`: the new type names (`InstalledFontFamilies`, `FontMenu`, `FontMenuModel`) and both pop-ups
- [x] `Tests/AGENTS.md:14`: the `FontMenuModel` tests and `refresh()`, `InstalledFontFamiliesTests` in place of `FixedPitchFontFamiliesTests`, and `ControlledFontFamilyLoader` yielding `InstalledFontFamilies`
- [x] `app-checklist.md`: rewrite rows 366-373 for the two pop-ups (contents, order, separator, "(not installed)" in either pop-up, Helvetica normal in Text font and added in Code font, live apply, VoiceOver labels of both)
- [x] build, test, lint, build the app; commit as `feat:`

### Task 5: Verify acceptance criteria

- [x] every requirement from the Overview and Solution Overview is implemented
- [x] `rg -n 'editorFont|EditorFont|FixedPitch' Sources App Tests Skills docs/spec docs/architecture.md docs/app-checklist.md` finds only intended mentions: `EditorFontFaces` (kept), D51/D81 history, the `settings.md` version note, tests asserting the key is ignored or rejected
- [x] `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`
- [x] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build`

### Task 6: [Final] Update documentation

- [x] `AGENTS.md` only if a new pattern came up (checked: no font mentions, no new project-wide rule; unchanged)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

**Manual verification** (`docs/app-checklist.md`):
- default install: prose in SF Pro, code in SF Mono, in Visual, Markdown and Preview
- a proportional family for text with a monospaced family for code; bold and italic in both
- PDF export with mixed fonts
- `textFont` and `codeFont` set to families that are not installed: fallbacks and "(not installed)" entries
- a config file that still holds `editorFont`: ignored, kept after a change in Settings

**Release** (`docs/releasing.md`):
- the next release's CHANGELOG.md section gets, under Added, the separate text and code fonts, and under Changed: "The Font setting (`editorFont`) is replaced by Text font and Code font (`textFont`, `codeFont`); text now defaults to the system proportional font, and a font chosen before is not carried over"
