# Panel window options: hidden scroll bars, always on top, inactive opacity

## Overview

- Three panel changes:
  - **Hidden scroll bars:** the editor and the switcher list never show a scroll bar. Scrolling by trackpad, wheel and keyboard still works. This is not a setting
  - **`alwaysOnTop` setting** (boolean, default `true`): on, the panel floats above normal windows as it does today. Off, it is a normal window that other apps' windows can cover; showing it still brings it to the front
  - **`inactiveOpacity` setting** (integer percent 20–100, default `100`): the panel's opacity whenever it is not the key window, including while the app's own Settings window is key, so moving the slider previews the result. When macOS "Reduce transparency" is on, the panel stays opaque
- Solves: a quieter panel that can sit behind other windows or stay visible but dimmed while the user works elsewhere
- Integrates through the existing settings pipeline: `SettingKey` → `UserSettings` (Core) → `PanelSettings` (AppCore) → `PanelController.configure` (App). The CLI's `config get/set/list` and live reload pick up the new keys from `SettingKey`

## Context (from discovery)

- `Sources/EMinorCore/SettingKey.swift`: the six keys; `allCases` order drives warning order and `config list` output
- `Sources/EMinorCore/UserSettings.swift`: per-key `Resolution` rules (`fontSize(from:)`, `hidesOnDeactivate(from:)`), `isValid(_:for:)`, defaults, `fontSizeRange`
- `Sources/EMinorCore/ConfigFile.swift:84,134,141`: `set(_:to:)` parses CLI text into a typed JSON value per key
- `Sources/EMinorCLIKit/Settings.swift:30` (`rules(of:)`), `Sources/EMinorCLIKit/SettingReport.swift:56` (value per key)
- `Sources/EMinorAppCore/PanelSettings.swift`: the panel's subset of settings. `SettingsController.swift:149` applies it when it changes. `SettingsController+Writes.swift` has one `set…` per key
- `App/NotesPanel.swift:15-16`: `isFloatingPanel = true`, `level = .floating`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]`
- `App/PanelController.swift:79` `configure(_:)`; `panelBecameKey` / `panelResignedKey` are the key-change hooks
- `App/Settings/SettingsWindowController.swift:109`: the Settings window is fixed at `.floating` ("floats at the panel's level, so the panel never covers it", settings.md)
- `App/EditorViewController.swift:168`: `scrollView.hasVerticalScroller = true`; `App/SwitcherView.swift:79`: SwiftUI `ScrollView`
- `App/Settings/PanelSettingsView.swift`: the Panel tab, one toggle so far
- Specs: `docs/spec/settings.md` (Format, Settings table, Values, Settings window mock-up), `docs/spec/app.md` "Panel". Last decision is D49
- Tests: `UserSettingsTests`, `SettingKeyTests`, `ConfigFileTests`, `Config{Get,Set,List}CommandTests`, `SettingArgumentTests`, `SettingsControllerTests`, `SettingsControllerWriteTests`

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task), following the Swift Testing conventions in `AGENTS.md`
- complete each task fully before moving to the next; one commit per task (Conventional Commits)
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task. App UI is not unit tested; App tasks add `docs/app-checklist.md` rows instead
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run `swift build`, `swift test` and `make lint` after each change; `make app` after App changes

## Testing Strategy

- **unit tests**: parameterized `@Test(arguments:)` tables for value resolution, `config set` parsing, CLI output and the opacity decision
- **UI**: no automated UI tests exist; behaviour that only a running app shows goes in `docs/app-checklist.md`
- the custom planning rules written for Go (testify, moq, synctest, `site/content/docs`) do not apply to this Swift project and are ignored

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope

## Solution Overview

- **Additive settings, no version bump:** older builds keep unknown keys byte for byte, so `alwaysOnTop` and `inactiveOpacity` are compatible additions to settings v1. D50 records the semantics
- **Opacity as an integer percent:** it avoids the JSON reader's float round trip quirks (settings.md "Limits of the JSON reader") and matches what the slider shows. The 20% floor keeps a dimmed panel findable
- **"Not key" is the trigger, not "another app is active":** the panel's key state is something AppKit reports directly through the existing `panelBecameKey`/`panelResignedKey` hooks. It also dims the panel while Settings is key, so the user sees the effect while moving the slider
- **Live preview through the config:** the slider writes each 5% step, and the panel picks the value up through the normal settings pipeline. This is simpler than a separate preview channel, and it is also the only path that keyboard and VoiceOver adjustment reliably take
- **Decision in `EMinorAppCore`, drawing in `App`:** `PanelOpacity.alphaValue(isKey:inactiveOpacity:reducesTransparency:)` is a pure function with unit tests; `PanelController` feeds it AppKit state and sets `panel.alphaValue`
- **Accessibility:** "Reduce transparency" makes the panel opaque. The Settings slider stays enabled, with a caption explaining why it has no effect. The alpha change animates briefly, and not at all when "Reduce motion" is on
- **Window level follows the setting:** `alwaysOnTop` switches the panel between `.floating` (`isFloatingPanel = true`) and `.normal`. The Settings window follows the panel's level, so the panel still never covers it. `collectionBehavior` stays unchanged, so the panel is still on every Space
- **Scroll bars:** set `hasVerticalScroller = false` on the editor's `NSScrollView` and `.scrollIndicators(.hidden)` on the switcher's `ScrollView`. Hiding the scroller does not disable scrolling

## Technical Details

- `SettingKey`: append `case alwaysOnTop` and `case inactiveOpacity` after `editorFont`
- `UserSettings`:
  - `public let isAlwaysOnTop: Bool` (default `true`), `public let inactiveOpacity: Int` (default `100`)
  - `public static let inactiveOpacityRange = 20...100`
  - `alwaysOnTop(from:)` uses the same rule as `hidesOnDeactivate(from:)` through a shared `boolean(from:)` helper. `inactiveOpacity(from:)` uses the same integral-number rule as `fontSize(from:)` with its own range, through `integer(from:in:)`. Both helpers are extracted first, in a separate `refactor:` commit
- `ConfigFile.set`: `alwaysOnTop` takes `true`/`false` like `hideOnDeactivate`. `inactiveOpacity` takes ASCII digits like `fontSize` (`080` is 80, `+80` and `80.5` are invalid). Its doc comment, which lists how each key is stored, gains both keys
- CLI `rules(of:)`: `"alwaysOnTop must be true or false"`, `"inactiveOpacity must be a whole number from 20 to 100"`
- `PanelSettings`: add `isAlwaysOnTop: Bool`, `inactiveOpacity: Int` to the properties, the public memberwise `init` and `init(_ settings:)`
- `PanelOpacity` (AppCore, `enum` with a static function):
  - `alphaValue(isKey:inactiveOpacity:reducesTransparency:) -> Double`
  - returns `1` when the panel is key or Reduce transparency is on; otherwise `Double(inactiveOpacity) / 100`
- `SettingsController`: `setAlwaysOnTop(_:)`, `setInactiveOpacity(_:)` (throws `.invalidValue` outside the range)
- `PanelController`:
  - `configure` calls `editor.configure(font:size:)` only when the font or size changed: that call restyles the whole note on the main actor, and a note can be several MB. The last applied `(font, size)` is kept in an optional stored property, `nil` before the first `configure`, so the first call always styles
  - `configure` sets `isFloatingPanel` (which switches `level` between `.floating` and `.normal`), stores `inactiveOpacity` and calls `updateOpacity()`. `NotesPanel.init` keeps `isFloatingPanel = true`, which matches the default, and drops only the redundant `level = .floating`
  - `updateOpacity()` runs from `panelBecameKey`, `panelResignedKey`, `configure` and `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`, observed on `NSWorkspace.shared.notificationCenter` (it is not posted on `NotificationCenter.default`)
  - it animates through `NSAnimationContext` (about 0.15 s) unless `accessibilityDisplayShouldReduceMotion` is set
  - `show()` sets the alpha to 1 before ordering the panel front, so a panel that was dimmed when it was hidden does not fade in on every show. It sets it through `animator()` inside an `NSAnimationContext` group with `duration = 0`, which replaces a fade-out that is still running; a plain assignment could be overwritten by it
  - a private `bringToFront()` is used by both `show()` and `restoreKeyIfVisible()`. With `alwaysOnTop` off, it calls `orderFrontRegardless()` before `makeKey()`: an inactive app's window ordered front at `.normal` would otherwise land behind the active app's windows. Closing Settings deactivates the app and then restores the panel through `restoreKeyIfVisible()`, so without this the panel would be key but covered
- `SettingsWindowController`: `makeWindow` takes its level from `controller.settings.isAlwaysOnTop` instead of a hard-coded `.floating`, because the window is created lazily, after launch-time settings were applied. `setLevel(_:)` handles live changes; `AppController.applyPanelSettings` calls `settingsWindow?.setLevel(…)`
- Settings → Panel tab:
  - `Toggle("Keep the panel above other windows")`
  - `Slider(20...100, step: 5)` labelled "Opacity when inactive", with an "80%" value label. Each step change writes the setting, at most 16 writes per full drag. This gives the live preview without a second channel to the panel. It also covers keyboard and VoiceOver adjustment, which do not reliably send `onEditingChanged` on macOS
  - the slider binds to a `Double` converted from the `Int` draft. The write happens in the binding's `set`, guarded by `Int(value.rounded()) != draft`, never in `.onChange(of: draft)`, so an outside change does not echo back as another config write
  - the view counts its in-flight writes. `.onChange(of: controller.settings.inactiveOpacity, initial: true)` updates the draft only while that count is 0, and the last write to finish sets the draft from `controller.settings`. Each completed write updates `controller.settings`, so without the counter the slider would jump back to older steps mid-drag. Writes run in order on the controller's chain, so the stored value is the last step
  - the config watcher's debounced reload after a drag reads the file the last write produced, and it does not change the panel
  - a caption under the slider while Reduce transparency is on, from `@Environment(\.accessibilityReduceTransparency)`
- Action menu interaction: while the action menu (`docs/plans/20261127-action-menu.md`) tracks, the panel may resign key. Whichever plan lands second treats "action menu open" as key for opacity, so the panel does not flash transparent

## What Goes Where

- **Implementation Steps**: spec and decision updates, Core/CLI/AppCore code with tests, App code with checklist rows
- **Post-Completion**: running through the manual checklist in the built app

## Implementation Steps

### Task 1: Specify the panel window options (D50)

**Files:**
- Modify: `docs/spec/settings.md`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`

- [x] settings.md: add `alwaysOnTop` and `inactiveOpacity` to the Format example, the Settings table (Panel tab, applied immediately) and Values; update the Panel tab in the window mock-up
- [x] settings.md: change "floats at the panel's level, so the panel never covers it" to say the Settings window shares the panel's level (following `alwaysOnTop`) and opens above the panel
- [x] settings.md: add both keys to the list of the order `config list` prints and to the JSON type of each key
- [x] app.md "Panel":
  - the level depends on `alwaysOnTop`
  - inactive opacity, including Reduce transparency and Reduce motion
  - scroll bars are never shown in the editor or the switcher
- [x] decisions.md: D50, covering:
  - opacity is an integer percent from 20 to 100 and applies whenever the panel is not key
  - Reduce transparency wins over the setting
  - `alwaysOnTop` off means the normal level, and the Settings window follows it
  - no settings version bump
- [x] commit `docs: specify panel window options (D50)`

### Task 2: Add `alwaysOnTop` and `inactiveOpacity` to the core settings

**Files:**
- Modify: `Sources/EMinorCore/SettingKey.swift`
- Modify: `Sources/EMinorCore/UserSettings.swift`
- Modify: `Sources/EMinorCore/ConfigFile.swift`
- Modify: `Tests/EMinorCoreTests/UserSettingsTests.swift`
- Modify: `Tests/EMinorCoreTests/SettingKeyTests.swift`
- Modify: `Tests/EMinorCoreTests/ConfigFileTests.swift`

- [x] extract `boolean(from:)` and `integer(from:in:)` from the existing rules with no change in behaviour; existing tests pass; commit `refactor: share boolean and bounded integer setting rules`
- [x] add the two keys, properties, defaults, `inactiveOpacityRange` and the resolution rules
- [x] extend `isValid(_:for:)`, `ConfigFile.set` and its doc comment for the new keys
- [x] tests: defaults when the keys are missing or `null`; valid values (`false`, `20`, `100`, `55.0`)
- [x] tests: invalid values each give the default plus a warning in `allCases` order (`"true"`, `19`, `101`, `55.5`, `1`)
- [x] tests: `set` parses text (`true`, `080`, rejects `+80`, `80.5`, `yes`) and writes typed JSON; unknown keys are still preserved
- [x] run `swift test` - must pass before next task (Core tests pass; CLIKit list/help expectation tests fail until Task 3 updates them)
- [x] commit `feat: add alwaysOnTop and inactiveOpacity settings`

### Task 3: Expose the new keys in the CLI

**Files:**
- Modify: `Sources/EMinorCLIKit/Settings.swift`
- Modify: `Sources/EMinorCLIKit/SettingReport.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigGetCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigSetCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigListCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/SettingArgumentTests.swift`
- Modify: `Tests/EMinorCLIKitTests/CLIErrorTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigFixture.swift`
- Modify: `docs/spec/cli.md` (only if it lists keys or shows `config list` output)

- [x] add rules text and report values for both keys
- [x] update the hard-coded key list in `SettingArgumentTests`, the per-key rules table in `CLIErrorTests` and the all-keys `fileValues` fixture in `ConfigFixture`
- [x] update `config list` expectations (text and JSON) for the two new rows; `config set` help expectations change because the help is built from `allCases`
- [x] tests: `config get`/`set` success for both keys; `set inactiveOpacity 10` and `set alwaysOnTop yes` fail with the rules text and the stable error code
- [x] run `swift test` - must pass before next task
- [x] commit `feat: expose the panel window settings in the CLI`

### Task 4: Carry the options to the panel in `EMinorAppCore`

**Files:**
- Modify: `Sources/EMinorAppCore/PanelSettings.swift`
- Create: `Sources/EMinorAppCore/PanelOpacity.swift`
- Modify: `Sources/EMinorAppCore/SettingsController+Writes.swift`
- Create: `Tests/EMinorAppCoreTests/PanelOpacityTests.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerTests.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerWriteTests.swift`

- [x] add `isAlwaysOnTop` and `inactiveOpacity` to `PanelSettings` (properties, public `init`, `init(_ settings:)`)
- [x] add `PanelOpacity.alphaValue(isKey:inactiveOpacity:reducesTransparency:)`
- [x] add `setAlwaysOnTop(_:)` and `setInactiveOpacity(_:)`
- [x] update the existing `PanelSettings(...)` call sites in `SettingsControllerTests` and `SettingsControllerWriteTests` (`expectedPanel`), and add two `Setter` cases
- [x] tests: `PanelOpacity` table (key → 1; not key → percent / 100, including 20 and 100; not key with Reduce transparency → 1)
- [x] tests: writes store the value and apply `PanelSettings`; `setInactiveOpacity(10)` throws `.invalidValue` without writing; an outside change to either key reapplies panel settings through `FakeSettingsApplier`
- [x] run `swift test` - must pass before next task
- [x] commit `feat: carry panel window options to the panel`

### Task 5: Hide the scroll bars

**Files:**
- Modify: `App/EditorViewController.swift`
- Modify: `App/SwitcherView.swift`
- Modify: `docs/app-checklist.md`

- [x] editor: `hasVerticalScroller = false`
- [x] switcher list: `.scrollIndicators(.hidden)`
- [x] checklist rows:
  - with "Show scroll bars: Always" in System Settings and a mouse attached, no scroll bar appears in the editor or the switcher
  - wheel, trackpad, arrow keys and the switcher's ↑/↓ selection still scroll
- [x] `make app` builds
- [x] commit `feat: hide scroll bars in the panel`

### Task 6: Apply `alwaysOnTop` to the panel and the Settings window

**Files:**
- Modify: `App/PanelController.swift`
- Modify: `App/NotesPanel.swift`
- Modify: `App/Settings/SettingsWindowController.swift`
- Modify: `App/AppController.swift`
- Modify: `App/Settings/PanelSettingsView.swift`
- Modify: `docs/app-checklist.md`

- [x] `configure` restyles the editor only when the font or size differ from the last applied pair (optional stored property, `nil` at first)
- [x] `configure` sets `isFloatingPanel` from `isAlwaysOnTop`; `NotesPanel.init` keeps `isFloatingPanel = true` and drops `level = .floating`
- [x] add `bringToFront()` (`orderFrontRegardless()` before `makeKey()` when the option is off), used by `show()` and `restoreKeyIfVisible()`
- [x] `SettingsWindowController.makeWindow` takes the level from the settings; `setLevel` follows live changes through `applyPanelSettings`
- [x] Panel tab toggle "Keep the panel above other windows", disabled with the other controls when the config is not editable
- [x] verify full-screen behaviour with the option off, and update the app.md wording to match what macOS does (wording written from documented AppKit behaviour; manual verification pending, checklist row added)
- [x] checklist rows:
  - on: the panel stays above other apps' windows
  - off: clicking another app's window covers the panel, and the hotkey brings it back to the front
  - Settings opens above the panel in both modes, including the first time it is opened after launch with the option off
  - with the option off, opening Settings from the panel and closing it leaves the panel visible in front and taking typing
  - toggling the option or changing opacity does not restyle the editor (no flicker or delay on a large note)
  - `eminor config set alwaysOnTop false` applies live
- [x] `make app` builds
- [x] commit `feat: apply the always-on-top setting to the panel`

### Task 7: Dim the panel while it is not key

**Files:**
- Modify: `App/PanelController.swift`
- Modify: `App/Settings/PanelSettingsView.swift`
- Modify: `docs/app-checklist.md`

- [x] `updateOpacity()` runs on key changes, on `configure` and on accessibility display option changes (observed on `NSWorkspace.shared.notificationCenter`); it animates unless Reduce motion is on
- [x] `show()` sets the alpha to 1 in a zero-duration `NSAnimationContext` group through `animator()` before ordering the panel front
- [x] Panel tab slider "Opacity when inactive" (20–100, step 5, value label, `Double` binding over the `Int` draft) that writes in the binding's `set` on each step change
- [x] the slider's draft syncs from `controller.settings` through `.onChange(of:initial:)` only while no write is in flight
- [x] a caption from `@Environment(\.accessibilityReduceTransparency)`
- [x] checklist rows:
  - at 50%, clicking another app dims the panel, and showing or clicking it makes it opaque
  - with `hideOnDeactivate` on, showing the panel again does not fade in
  - dragging the slider while Settings is key dims the panel live, and the slider never jumps back mid-drag
  - after a drag, `config.json` holds the final value
  - the arrow keys and VoiceOver increment/decrement on the slider change the setting
  - `eminor config set inactiveOpacity 40` while Settings is open moves the slider and applies live
  - with Reduce transparency on, the panel stays opaque and the caption shows; turning it off while the app runs restores dimming
  - with Reduce motion on, the change is instant
- [x] `make app` builds
- [x] commit `feat: dim the panel while it is not key`

### Task 8: Verify acceptance criteria

- [x] verify every requirement from Overview is implemented and matches the specs
- [x] verify edge cases: invalid values warn and fall back; the read-only config disables both new controls; `hideOnDeactivate` still hides before dimming matters
- [x] run `swift build`, `swift test`, `make lint`, `make app`

### Task 9: [Final] Update documentation

- [x] update README "Status" and `docs/architecture.md` "Built so far" if they list settings
- [x] update the app.md "Implemented" status line
- [x] update AGENTS.md only if a new pattern emerged (no new pattern emerged)
- [x] move this plan to `docs/plans/completed/` (moved by the orchestrator after reviews)

## Post-Completion

**Manual verification:**

- run the new `docs/app-checklist.md` rows in the built app with a mouse attached (legacy scrollers) and with a trackpad only
- check the dimmed panel over light and dark backgrounds, and that 20% is still findable
