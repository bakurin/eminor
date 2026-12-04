# About window

## Overview

- Add "About E Minor" as the first item of the menu-bar menu. It opens the standard macOS About panel: app icon, name, version and copyright, with the repository link and the license texts bundled with the app in the credits area
- The app is `LSUIElement`, so it has no app menu and gets no About item for free
- The bundled `LICENSE` and `Licenses/<package>/` texts are currently reachable only inside the app bundle; the About panel shows them to users, as the licenses of the compiled `swift-markdown`, `swift-cmark` and `swift-argument-parser` expect
- The About panel behaves like the Settings window towards the notes panel: it opens above it in both `alwaysOnTop` modes, and closing it hands focus back to the notes panel
- Out of scope: diagnostics for bug reports, update checks (no network), package versions

## Context (from discovery)

- `App/MenuBarContent.swift`: the SwiftUI menu-bar menu; starts with "Show Notes", ends with "Quit E Minor"
- `App/AppController.swift`: menu actions (`showSettings`, `installCommandLineTool`, …); `showSettings` creates `SettingsWindowController` lazily with `restorePanelFocus: { [panel] in panel.restoreKeyIfVisible() }`; `applyPanelSettings` (line ~457) calls `settingsWindow?.setLevel(.panel(isAlwaysOnTop:))`; reads `CFBundleShortVersionString` from `Bundle.main` (line 58); loggers are `Logger(subsystem: "app.eminor.EMinor", category: …)` statics
- `App/Settings/SettingsWindowController.swift`: sets `window.level = .panel(isAlwaysOnTop:)` (line 122); `windowWillClose` (lines 51-70) and `appResignedActive` (lines 72-79) hand focus back: when the closing window is key and the app is active, it deactivates the app so the previously active app regains focus, then on `didResignActiveNotification` calls `restorePanelFocus`, which makes the nonactivating notes panel key without bringing the app forward
- `App/NSWindow.Level+Panel.swift`: `.panel(isAlwaysOnTop:)` gives `.floating` or `.normal`
- `App/PanelController.swift`: the notes panel is a floating panel while `alwaysOnTop` is on (line 132, default on, D50); `panelResignedKey` hides it for `hideOnDeactivate` only when `NSApp.keyWindow == nil`, so a key About panel keeps it visible
- `project.yml`: `Skills`, `Licenses` (folder reference) and `LICENSE` are resources of the `EMinor` target, so they land at `Contents/Resources/LICENSE` and `Contents/Resources/Licenses/<package>/`. `PRODUCT_NAME` is `EMinor` (so `CFBundleName` is `EMinor`), `CFBundleDisplayName` is `E Minor`, `CURRENT_PROJECT_VERSION` is always `1`, `GENERATE_INFOPLIST_FILE` is on
- `Sources/EMinorAppCore/`: types `App/` uses are `public` (`App/` is a separate Xcode target linking the package product) and files are wrapped in `#if os(macOS)`
- `Licenses/`: `swift-argument-parser/LICENSE.txt`, `swift-cmark/COPYING`, `swift-markdown/LICENSE.txt` and `NOTICE.txt` (about 630 lines in all)
- `Tests/EMinorCLIKitTests/ThirdPartyLicenseTests.swift`: finds the repository root from `#filePath` (three `deletingLastPathComponent()`) and treats names with a leading `.` as hidden; already enforces that `Licenses/` folders match the `Package.resolved` pins
- `Tests/AGENTS.md`: permission tests skip as superuser with `@Test(.enabled(if: getuid() != 0))`
- D35: `EMinorAppCore` returns typed values; `App/` owns every user-facing string (D67 follows it with `PanelTitle`)
- Docs: `docs/spec/app.md` status line (line 3), § Menu bar (line ~100); `docs/architecture.md` module table and "Built so far" (lines ~22-25); `docs/decisions.md` (next is D68); `docs/app-checklist.md` § Menu and § Always on top

## Development Approach

- **testing approach**: TDD for `AboutCredits` (tests first); the `App/` wiring is verified by the manual checklist, as the project requires
- complete each task fully before moving to the next
- make small, focused changes; the focus handback extraction is a refactor in its own commit, before the feature
- every task with code in `Sources/` adds tests in the mirrored test file
- behaviour changes update `docs/spec/app.md` in the same commit
- before every commit, review `git diff --cached` and the message for secrets, personal data and real note content (AGENTS.md § Sensitive and personal data)
- all tests must pass before starting the next task
- update this plan file when scope changes during implementation

## Testing Strategy

- **unit tests**: Swift Testing (`@Test`, `#expect`) against temporary directories from `withTemporaryRoot`; texts compared with `expectSameBytes`
- **real resources**: one test loads the repository's `LICENSE` and `Licenses/` and expects a package entry per non-hidden `Licenses/` folder and no unreadable paths, so a license file the loader cannot handle fails here and not only in the running app. Pins versus folders stays with `ThirdPartyLicenseTests`
- **app UI**: no automated UI tests in this project; new rows in `docs/app-checklist.md`. The focus handback refactor is verified by re-running the existing Settings checklist rows

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope

## Solution Overview

- `NSApp.orderFrontStandardAboutPanel(options:)` is the platform's About panel. It reads the icon, `CFBundleShortVersionString` and `NSHumanReadableCopyright` from Info.plist itself. Its default name is `CFBundleName` (`EMinor`), so we pass `.applicationName` from `CFBundleDisplayName`. We pass `.version: ""` so it shows "Version 0.1.0" without the build number "(1)" (an empty `Version` option leaves the parenthesised build out). We pass `.credits`. The system keeps one panel, so choosing the item again brings it to the front
- The standard panel opens at normal level, so with `alwaysOnTop` on it would open behind the floating notes panel. After showing it, `App/` finds its window and sets `.panel(isAlwaysOnTop:)`, as Settings does, and follows live `alwaysOnTop` changes through `applyPanelSettings`
- Closing it hands focus back to the notes panel through the same logic as Settings, extracted into `PanelFocusHandback`, so `hideOnDeactivate` keeps working after About closes and the spec needs no exception
- `EMinorAppCore` reads and orders the license texts (`AboutCredits`) and returns typed data; `App/` supplies the headings, turns them into an attributed string and shows the panel

## Technical Details

### `PanelFocusHandback` (`App/PanelFocusHandback.swift`)

- `@MainActor final class PanelFocusHandback`, `init(restorePanelFocus: @escaping () -> Void)`, `func windowWillClose(_ window: NSWindow)`
- Moved unchanged from `SettingsWindowController.windowWillClose` / `appResignedActive`: when `window` is key and the app is active, observe `NSApplication.didResignActiveNotification` once, call `NSApp.deactivate()`, and on the notification remove the observer and call `restorePanelFocus`. The comment explaining why activation is handed back first moves with it
- `SettingsWindowController` keeps its `endRecordingShortcut()` call and delegates the rest; its `restorePanelFocus` parameter becomes the handback's

### `AboutCredits` (`Sources/EMinorAppCore/AboutCredits.swift`)

```swift
#if os(macOS)
public struct AboutCredits: Equatable, Sendable {
    public struct PackageLicense: Equatable, Sendable {
        public let name: String
        public let text: String
    }

    public let appLicense: String?
    public let packages: [PackageLicense]
    public let unreadablePaths: [String]

    public static func load(resourcesDirectory: URL) -> AboutCredits
}
#endif
```

- `appLicense`: text of `<resources>/LICENSE`; `nil` when the file is missing or unreadable. The heading for it ("E Minor") is supplied by `App/`, per D35
- `packages`: one entry per non-hidden subdirectory of `<resources>/Licenses/`, ordered by name; `name` is the folder name (data, not a user-facing string). `text` is the folder's non-hidden regular files ordered by name (subdirectories and other non-regular entries are ignored), each ending in a newline (one is added when missing), joined with `"\n"`, so a blank line separates files. A folder with no readable files gets no entry
- Hidden means the name starts with `.`, as in `ThirdPartyLicenseTests`
- Files are decoded strictly as UTF-8 (`String(validating:as: UTF8.self)`); invalid UTF-8 is rejected, not replaced
- `unreadablePaths`: paths relative to the resources directory (`Licenses/swift-cmark/COPYING`, `Licenses/swift-cmark`) of every file that exists but cannot be read or decoded and every directory (`Licenses/` itself or a package folder) that exists but cannot be listed. They are labels for the log, never used for file access, so `String` rather than `URL` (documented on the property). A missing `LICENSE` or `Licenses/` is not reported; it simply yields nothing
- Never throws; ordering uses plain `String` `<` on names (ASCII names), not locale-aware comparison
- `///` contract documentation on the public API
- The read is synchronous: about 35 KB from the app bundle, once per menu choice, on the main actor. The scale rule concerns the notes folder, not bundle resources

### `AboutPanelController` (`App/AboutPanelController.swift`)

- `@MainActor final class AboutPanelController`, created lazily by `AppController` like `SettingsWindowController`, with `init(restorePanelFocus: @escaping () -> Void)` (passed to its `PanelFocusHandback`)
- `func show(isAlwaysOnTop: Bool)`:
  - loads `AboutCredits` from `Bundle.main.resourceURL` (with a nil URL, never in a built app, the credits hold only the link line) and logs each unreadable path with `Logger(subsystem: "app.eminor.EMinor", category: "about")`, the path with `privacy: .private`
  - `NSApp.activate()`, then `NSApp.orderFrontStandardAboutPanel(options:)` with `.applicationName` (from `CFBundleDisplayName`, falling back to "E Minor"), `.version: ""` and `.credits`
  - while it holds no live window: takes the window that appeared in `NSApp.windows` across the call, keeps it `weak`, and observes its `NSWindow.willCloseNotification` to call the handback. Which way of finding the window works (the diff, or `NSApp.keyWindow` right after the call) is confirmed when running the app; the chosen one is noted in this plan
  - sets the window's level to `.panel(isAlwaysOnTop:)`
- `func setLevel(_ level: NSWindow.Level)`: sets the level on the held window, as `SettingsWindowController.setLevel`
- Credits `NSAttributedString`:
  - a centred link line `github.com/bakurin/eminor` with `.link` to `https://github.com/bakurin/eminor` (a `private static let` constant); the credits text view styles links itself
  - a section headed "E Minor" (the product name, not localised) for `appLicense`, then a section per package headed by its `name`: heading in the bold small system font, centred; text in the small system font, left-aligned
  - foreground colour `NSColor.labelColor` (link line excepted) so the text follows light and dark appearance

### `AppController`

- `private var aboutPanel: AboutPanelController?`
- `showAbout()`: creates the controller on first use with `restorePanelFocus: { [panel] in panel.restoreKeyIfVisible() }`, then `show(isAlwaysOnTop:)` with the current panel settings' `isAlwaysOnTop`
- `applyPanelSettings`: also `aboutPanel?.setLevel(.panel(isAlwaysOnTop: settings.isAlwaysOnTop))`

### `project.yml`

- `INFOPLIST_KEY_NSHumanReadableCopyright: "© 2026 Alexandr Bakurin"`, matching `LICENSE`

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests and docs in this repository
- **Post-Completion** (no checkboxes): running the app through the manual checklist

## Implementation Steps

### Task 1: Extract the focus handback from the Settings window

**Files:**

- Create: `App/PanelFocusHandback.swift`
- Modify: `App/Settings/SettingsWindowController.swift`

- [x] move the deactivate-then-restore logic and its observer from `SettingsWindowController` into `PanelFocusHandback`, behaviour unchanged
- [x] `SettingsWindowController.windowWillClose` keeps `endRecordingShortcut()` and calls the handback
- [x] no unit tests: `App/` only, no behaviour change; re-run the Settings rows of `docs/app-checklist.md` about closing Settings and focus returning to the panel (skipped - not automatable, manual checklist)
- [x] run `xcodegen generate`, `xcodebuild -scheme EMinor -configuration Debug build` and the format lint - must pass before task 2
- [x] commit: `refactor: share the panel focus handback with other windows`

### Task 2: Load the About credits from the resources directory

**Files:**

- Create: `Tests/EMinorAppCoreTests/AboutCreditsTests.swift`
- Create: `Sources/EMinorAppCore/AboutCredits.swift`

- [x] write tests first: `LICENSE` becomes `appLicense`; package folders become `packages` in name order; a folder's files are joined in name order (`LICENSE.txt` before `NOTICE.txt`) with a blank line between them; a file without a trailing newline gets one before joining
- [x] write tests for edge cases: missing `LICENSE` gives a nil `appLicense` and the packages; missing `Licenses/` gives no packages; an empty resources directory gives nothing and no unreadable paths; hidden files and folders (`.DS_Store`, `.git`) are ignored; a subdirectory inside a package folder is ignored; an empty package folder gets no entry
- [x] write tests for failures: a non-UTF-8 file is skipped and listed in `unreadablePaths`; with `@Test(.enabled(if: getuid() != 0))`, a file set to 0o000, `LICENSE` set to 0o000, a package folder set to 0o000 and `Licenses/` set to 0o000 are skipped and listed by relative path while the other entries remain. Directories are set back to 0o755 before `withTemporaryRoot` cleans up (`makeReadOnly`'s 0o555 still allows listing, so it does not fit)
- [x] write a test that loads the repository's real `LICENSE` and `Licenses/` (root from `#filePath`, as `ThirdPartyLicenseTests`) and expects a non-nil `appLicense`, one package per non-hidden `Licenses/` folder and no unreadable paths
- [x] implement `AboutCredits.load(resourcesDirectory:)` until the tests pass
- [x] run `swift build`, `swift test`, `make test-strict` and `swift format lint --strict --recursive Sources Tests App` - must pass before task 3
- [x] commit: `feat: load the bundled licenses for the About panel`

### Task 3: Show the About panel from the menu-bar menu

**Files:**

- Create: `App/AboutPanelController.swift`
- Modify: `App/AppController.swift`
- Modify: `App/MenuBarContent.swift`
- Modify: `project.yml`

- [x] create `App/AboutPanelController.swift`: credits from `AboutCredits`, logging of unreadable paths, `orderFrontStandardAboutPanel(options:)` with `.applicationName`, `.version: ""` and `.credits`, window lookup, level, close observer calling `PanelFocusHandback`
- [x] add `AppController.showAbout()` and the `aboutPanel?.setLevel` call in `applyPanelSettings`
- [x] add `Button(String(localized: "About E Minor"))` as the first item of `MenuBarContent`, followed by a `Divider`
- [x] add `INFOPLIST_KEY_NSHumanReadableCopyright` to the `EMinor` target in `project.yml`
- [x] no unit tests: `App/` holds no logic beyond formatting and window wiring; covered by the checklist rows in task 4
- [x] run `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build`, plus the format lint - must pass before task 4
- [x] run the app: confirm the window lookup, that About opens above the notes panel with `alwaysOnTop` on and off, and that closing it returns focus to the notes panel; record the lookup used in this plan (skipped - not automatable, visual confirmation left to the manual checklist). Lookup chosen: the first visible window in `NSApp.windows` that was not present before `orderFrontStandardAboutPanel`, kept as a weak reference while alive; when the diff finds nothing, `NSApp.keyWindow` unless it is the notes panel or the Settings window

### Task 4: Update spec, architecture, decision log and checklist

**Files:**

- Modify: `docs/spec/app.md`
- Modify: `docs/architecture.md`
- Modify: `docs/decisions.md`
- Modify: `docs/app-checklist.md`
- Modify: `docs/README.md` (only if its row lists implemented features)

- [x] `docs/spec/app.md`: add the About panel to the status line; § Menu bar: add "About E Minor" as the first item; add an "About" subsection: standard About panel with icon, "E Minor", "Version X.Y.Z", copyright, repository link, credits order (E Minor's `LICENSE`, then package folders by name, files by name); like the Settings window it opens above the panel in both `alwaysOnTop` modes, follows a live `alwaysOnTop` change, does not hide the panel while open, and closing it gives focus back to the panel when the panel is visible
- [x] `docs/architecture.md`: add `AboutCredits` to the `EMinorAppCore` row and "Built so far", and the About panel to the app row
- [x] `docs/decisions.md`: D68 "The About panel is the standard panel with the bundled licenses as credits" (Why: platform idiom, credits follow `Licenses/` automatically, little window code (level and focus handback only, shared with Settings); Trade-off: small scrolling credits area, no per-package navigation, name and version passed explicitly because the defaults show `EMinor` and the build number, the panel's window is found after showing it because AppKit gives no handle; Rejected: a custom SwiftUI window with a package list and license viewer, revealing `Licenses/` in Finder, showing package versions (`Package.resolved` is not bundled))
- [x] `docs/app-checklist.md` § Menu: update the menu listing row to start with About E Minor; add rows: the panel shows the icon, "E Minor", "Version 0.1.0" (the release's `MARKETING_VERSION`, no build number) and "© 2026 Alexandr Bakurin"; the link opens the repository in the browser; credits show E Minor, swift-argument-parser, swift-cmark and swift-markdown (with its NOTICE) and scroll to the end; choosing About again brings the same panel forward; with `hideOnDeactivate` on and the notes panel visible, opening About leaves the notes panel visible, closing About returns focus to the notes panel, and clicking another app then hides it; credits are readable in light and dark appearance
- [x] `docs/app-checklist.md` § Always on top: add "About opens above the panel in both modes, and toggling the setting while About is open keeps it above"
- [x] commit: `feat: add the About panel to the menu bar` with `App/`, `project.yml`, spec, architecture, D68 and checklist (review `git diff --cached` first)

### Task 5: Verify acceptance criteria

- [x] verify all requirements from Overview are implemented
- [x] verify edge cases are handled (missing, unreadable and hidden files and folders)
- [x] run full test suite: `swift test`, and `make test-strict`
- [x] run `swift format lint --strict --recursive Sources Tests App`
- [x] build the app: `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build`

### Task 6: [Final] Update documentation

- [x] update README.md if needed (one sentence added to the License section)
- [x] update AGENTS.md if new patterns discovered (`///` docs are on the `public` API of `EMinorAppCore`)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**

- run the new `docs/app-checklist.md` § Menu and § Always on top rows against a Debug build and a `make install` Release build (the version line should match `MARKETING_VERSION`)
