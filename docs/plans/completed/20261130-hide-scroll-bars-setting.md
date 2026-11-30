# Hide scroll bars setting

## Overview

- New boolean setting `hideScrollBars` (default `true`) that controls the scroll bars in the editor and the switcher list
  - **on** (default): scroll bars are never shown
  - **off**: scroll bars follow System Settings → Appearance → "Show scroll bars" (overlay scrollers that appear while scrolling, or legacy scrollers with a mouse attached). The app never forces scroll bars to show
- Scrolling by trackpad, wheel and keyboard works in both states
- Exposed like the other panel options: config file, `eminor config get/set/list`, Settings → Panel tab, applied live
- Supersedes the "hidden unconditionally, not a setting" part of D50; the key is an additive change to settings v1, no version bump

## Context (from discovery)

- Scroll bars in the panel today: `App/EditorViewController.swift:167` (`scrollView.hasVerticalScroller = false`) and `App/SwitcherView.swift:103` (`.scrollIndicators(.hidden)`). `.hidden` is only a preference on macOS: with a mouse attached the switcher may still show a scroller, so the current "hidden" switcher is unverified (the checklist row at `docs/app-checklist.md:221` has never been run). Task 5 fixes that with `.never` in its own `fix:` commit, before the setting reaches the app
- Settings plumbing, same path `alwaysOnTop` took (`docs/plans/completed/20261127-panel-window-options.md`):
  - `Sources/EMinorCore/SettingKey.swift`, `UserSettings.swift` (`boolean(from:)` helper, `isValid(_:for:)` switch), `ConfigFile.swift` (`set` boolean group and its doc comment)
  - `Sources/EMinorCLIKit/Settings.swift` (`rules(of:)`), `SettingReport.swift`
  - `Sources/EMinorAppCore/PanelSettings.swift`, `SettingsController+Writes.swift`
  - `App/PanelController.swift` (`configure(_ settings: PanelSettings)`), `App/PanelContentViewController.swift` (hosts `SwitcherView`), `App/Settings/PanelSettingsView.swift`
  - no other code enumerates `SettingKey` (switches at `UserSettings.swift:178`, `Settings.swift:20`, `SettingReport.swift:49`, `ConfigFile.swift:135/142`)
- Docs: `docs/spec/settings.md` (Format example, Settings table, Values, `config list` order at :196, JSON types at :198, window mock-up), `docs/spec/app.md:27`, `docs/decisions.md` (D50; next is D53), `docs/app-checklist.md` "Hidden scroll bars" section. `docs/spec/cli.md` only links to settings.md and needs no change

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task)
- complete each task fully before moving to the next
- make small, focused changes; one commit per task
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- older builds keep the unknown key byte for byte, so the change stays compatible with settings v1

## Testing Strategy

- **unit tests**: Swift Testing in `EMinorCoreTests`, `EMinorCLIKitTests`, `EMinorAppCoreTests`, following the existing `alwaysOnTop` cases
- **app UI**: no e2e suite; `App/` is verified through new rows in `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope

## Solution Overview

- A boolean setting threaded through the existing settings pipeline, mirroring `alwaysOnTop` at every layer
- Names: JSON key `hideScrollBars` (imperative, like `hideOnDeactivate`); Swift property `hidesScrollBars` (assertion, like `hidesOnDeactivate`); setter `setHidesScrollBars(_:)`; Settings label "Hide scroll bars"
- "Off" means "let the system decide", not "always show": `NSScrollView` follows the user's scroller style as long as `scrollerStyle` is never set explicitly, and SwiftUI's `.automatic` indicator visibility does the same. Forcing visible scroll bars would fight the system preference
- The decision in `EMinorAppCore` is a boolean in `PanelSettings`, so no new pure helper; `App/` maps it to AppKit and SwiftUI

## Technical Details

- `SettingKey`: append `case hideScrollBars` after `inactiveOpacity`; `config list` order follows `allCases`
- `UserSettings`:
  - `public let hidesScrollBars: Bool` with a `///` comment, resolved with `default: true` through `static func hidesScrollBars(from:)`, which calls `boolean(from:)`. Like `alwaysOnTop(from:)`, the internal helper has no doc comment
  - `isValid(_:for:)` gains the `.hideScrollBars` case
- `ConfigFile.set`: `.hideScrollBars` joins the `.hideOnDeactivate, .alwaysOnTop` boolean group; the doc comment lists it among the boolean keys
- CLI: `rules(of:)` → `"hideScrollBars must be true or false"`; `SettingReport` → `.bool(settings.hidesScrollBars)`
- `PanelSettings`: add `hidesScrollBars: Bool` to the properties, the public memberwise `init` and `init(_ settings:)`
- `SettingsController`: `setHidesScrollBars(_ hidesScrollBars: Bool)` writes `"true"`/`"false"`
- App:
  - `EditorViewController.setHidesScrollBars(_:)` sets `scrollView.hasVerticalScroller = !hidesScrollBars`. `configureTextView()` keeps `hasVerticalScroller = false`, which matches the default, and sets `autohidesScrollers = true` so legacy scrollers show no empty track on a short note, matching the switcher. `panel.contentViewController` loads the editor view before the first `configure`, so the setter is never overwritten by `loadView`
  - `SwitcherView` takes `hidesScrollBars: Bool` and applies `.scrollIndicators(hidesScrollBars ? .never : .automatic)`. `.never` is required: `.hidden` still shows scrollers on macOS when a mouse is attached
  - `PanelContentViewController.init` builds the `SwitcherView` with `hidesScrollBars: true`; `setHidesScrollBars(_:)` replaces `hostingView.rootView` with a new `SwitcherView` built from the same `switcher` and `switcherFocus`, only when the value changes. The root keeps the same view type, so SwiftUI updates it in place and keeps `@FocusState`; query and selection live in `SwitcherModel`
  - `PanelController.configure` forwards `settings.hidesScrollBars` to both; it is cheap, so it is not gated like the editor restyle
  - Panel tab: toggle "Hide scroll bars" after the "Hide the panel when another app becomes active" toggle and before the opacity slider, disabled with the other controls when the config is not editable

## What Goes Where

- **Implementation Steps**: spec and decision updates, core/CLI/AppCore code and tests, app wiring, checklist rows
- **Post-Completion**: running the checklist rows in the built app with a mouse and with a trackpad only

## Implementation Steps

### Task 1: Update the specs and record the decision

**Files:**
- Modify: `docs/spec/settings.md`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`

- [x] settings.md: add `"hideScrollBars": true` to the Format example, a Settings table row (`boolean`, `true`, Panel → Hide scroll bars, immediately) and the key to the boolean line in Values
- [x] settings.md: append `hideScrollBars` to the `config list` order (:196) and to the booleans in the JSON-types sentence (:198)
- [x] settings.md: in the window mock-up, list the Panel tab controls in the code's order with the code's labels (Keep the panel above other windows, Hide the panel when another app becomes active, Hide scroll bars, opacity slider), fixing the existing mismatch
- [x] app.md: replace "Scroll bars are never shown…" with the setting's behaviour (on: never shown; off: follow the system's "Show scroll bars"; scrolling always works)
- [x] decisions.md: add D53 "Scroll bars are a setting, hidden by default" (decision; why: some users want a position indicator on long notes, and off defers to the system instead of forcing bars; rejected: a three-way enum with "always", which fights the system preference, and an editor-only scope). Add "**Superseded in part:** hidden scroll bars as a non-setting by D53" to D50
- [x] no code, no tests in this task
- [x] commit `docs: specify the hideScrollBars setting`

### Task 2: Add `hideScrollBars` to the core settings

**Files:**
- Modify: `Sources/EMinorCore/SettingKey.swift`
- Modify: `Sources/EMinorCore/UserSettings.swift`
- Modify: `Sources/EMinorCore/ConfigFile.swift`
- Modify: `Tests/EMinorCoreTests/SettingKeyTests.swift`
- Modify: `Tests/EMinorCoreTests/UserSettingsTests.swift`
- Modify: `Tests/EMinorCoreTests/ConfigFileTests.swift`

- [x] add the key, the `hidesScrollBars` property, default `true` and its resolution rule
- [x] add `.hideScrollBars` to `isValid(_:for:)` and to the boolean group in `ConfigFile.set`, and update its doc comment
- [x] update the all-keys fixtures in `UserSettingsTests`: `specExample` (`"hideScrollBars": true`, matching the settings.md Format example), `nonDefaultMembers` (`.bool(false)`), `emptyDocumentUsesDefaults`, `nonDefaultValuesAreRead` and the `expectSameValues` helper
- [x] tests: missing key → `true`; `false` read back; `"false"` (string) and `0` warn and fall back to `true`; `SettingKey` raw value and `allCases` order
- [x] tests: extend the `ConfigFileTests` valid `set` table (:336), the multi-key set test (:359-369) and the invalid `set` table (:417) — `set(.hideScrollBars, to: "false")` stores a JSON boolean and keeps other keys byte for byte; `"no"` throws `.invalidValue` and leaves the document unchanged
- [x] run `swift test` - must pass before next task
- [x] commit `feat: add the hideScrollBars setting`

### Task 3: Expose `hideScrollBars` in the CLI

**Files:**
- Modify: `Sources/EMinorCLIKit/Settings.swift`
- Modify: `Sources/EMinorCLIKit/SettingReport.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigGetCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigSetCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigListCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/SettingArgumentTests.swift`
- Modify: `Tests/EMinorCLIKitTests/CLIErrorTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigFixture.swift`

- [x] add the rules text and the report value
- [x] update the hard-coded key list in `SettingArgumentTests`, the per-key rules table in `CLIErrorTests` and the all-keys `fileValues` fixture in `ConfigFixture`
- [x] update `config list` expectations (text and JSON)
- [x] tests: `config get hideScrollBars` (default and stored `false`); `config set hideScrollBars false` succeeds; `config set hideScrollBars yes` fails with the rules text and the stable error code
- [x] run `swift test` - must pass before next task
- [x] commit `feat: expose the hideScrollBars setting in the CLI`

### Task 4: Carry the setting to the panel in `EMinorAppCore`

**Files:**
- Modify: `Sources/EMinorAppCore/PanelSettings.swift`
- Modify: `Sources/EMinorAppCore/SettingsController+Writes.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerTests.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerWriteTests.swift`

- [x] add `hidesScrollBars` to `PanelSettings` (property, public `init`, `init(_ settings:)`)
- [x] add `setHidesScrollBars(_:)` with a `///` contract comment
- [x] `SettingsControllerTests`: add `hidesScrollBars: Bool = true` to the `panel(...)` helper (:52-70) and update the explicit `PanelSettings(...)` rows of the reload table (:277-346)
- [x] `SettingsControllerWriteTests`: add the new `Setter` case to all four switches (`run`, `key`, `storedValue`, `expectedPanel`, :55-108)
- [x] tests: the write stores the value and applies `PanelSettings` with `hidesScrollBars == false`; a `"hideScrollBars": false` row in the reload table shows an outside change reapplies panel settings through `FakeSettingsApplier`
- [x] run `swift test` - must pass before next task
- [x] commit `feat: carry the hideScrollBars setting to the panel`

### Task 5: Never show the switcher's scroll indicators

**Files:**
- Modify: `App/SwitcherView.swift`

- [x] replace `.scrollIndicators(.hidden)` with `.scrollIndicators(.never)`: `.hidden` still shows scrollers on macOS when a mouse is attached
- [x] no settings code; the existing checklist row (`docs/app-checklist.md:221`) covers it
- [x] `make app` builds
- [x] commit `fix: never show the switcher's scroll indicators`

### Task 6: Apply the setting to the editor, the switcher and the Panel tab

**Files:**
- Modify: `App/EditorViewController.swift`
- Modify: `App/SwitcherView.swift`
- Modify: `App/PanelContentViewController.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/Settings/PanelSettingsView.swift`
- Modify: `docs/app-checklist.md`

- [x] editor: `autohidesScrollers = true` in `configureTextView()`; `setHidesScrollBars(_:)` toggles `hasVerticalScroller`
- [x] switcher: `SwitcherView` takes `hidesScrollBars` and uses `.never` / `.automatic`; `PanelContentViewController` builds it with `true` and `setHidesScrollBars(_:)` rebuilds the root view only when the value changes
- [x] `PanelController.configure` forwards the value to both
- [x] Panel tab toggle "Hide scroll bars" after "Hide the panel when another app becomes active", through `controller.setHidesScrollBars`, disabled when the config is not editable
- [x] checklist: rename the "Hidden scroll bars" section to "Scroll bars" and cover:
  - on (default), with "Show scroll bars: Always" and a mouse attached: no scroll bar in the editor or the switcher
  - off, with "Show scroll bars: Always": scroll bars appear in both on content that overflows, and no empty track on a short note; with "When scrolling": they appear only while scrolling
  - wheel, trackpad, arrow keys and the switcher's ↑/↓ selection scroll in both states
  - toggling while the switcher is open with a query keeps the query, the selection and the search field focus
  - `eminor config set hideScrollBars false` applies live, and the Settings toggle follows
- [x] `make app` builds
- [x] commit `feat: apply the hideScrollBars setting to the panel`

### Task 7: Verify acceptance criteria

- [x] verify every requirement from Overview is implemented and matches the specs
- [x] verify edge cases: an invalid value warns and falls back to hidden; a read-only config disables the toggle; older config files without the key keep scroll bars hidden
- [x] run `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`, `make app`

### Task 8: [Final] Update documentation

- [x] README.md:7 and the app.md "Implemented" line already mention the panel's scroll bars, and `docs/architecture.md` "Built so far" lists no panel settings: change them only if the wording no longer fits a setting (checked, wording already fits)
- [x] update AGENTS.md only if a new pattern emerged (no new pattern)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

**Manual verification:**

- run the "Scroll bars" rows of `docs/app-checklist.md` in the built app with a mouse attached (legacy scrollers) and with a trackpad only
- check that the visible scroller in the editor does not cover the last characters of long lines
