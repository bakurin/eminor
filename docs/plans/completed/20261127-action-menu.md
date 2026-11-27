# Panel action menu (⌘K)

## Overview

- Implement the panel's action menu as specified in `docs/spec/app.md` "Action menu" and D49: a native `NSMenu` that pops up below a "…" button at the trailing edge of the panel's title bar, opened by the button or `⌘K`
- Solves discoverability: the panel's actions (New Note, Open Note…, Move to Trash, Settings…, Hide Panel) become findable without knowing their shortcuts, while the app stays an accessory app and the panel stays non-activating
- Integrates with the existing panel dispatch: choosing an item runs the same `PanelController` method its shortcut runs; `NotesPanel.performKeyEquivalent` stays the single place shortcuts are handled while the menu is closed

## Context (from discovery)

- `App/NotesPanel.swift`: `performKeyEquivalent` matches `charactersIgnoringModifiers` (layout-aware, so `⌘K` is the key that types `k` on AZERTY, QWERTZ and Dvorak) against hard-coded keys and calls `onNewNote`, `onToggleSwitcher`, `onClose`, `onOpenSettings`. `sendEvent` routes switcher keys, `cancelOperation` hides
- `App/EditorViewController.swift`: `⌘⌫` arrives as `deleteToBeginningOfLine` in `textView(_:doCommandBy:)` and calls `session.trashCurrent()` directly. This keeps `⌘⌫` in the switcher's fields editing the field
- `App/PanelController.swift`: owns the panel, the switcher, `createNote`, `toggleSwitcher`, `hide` (dismisses the switcher, orders out, saves), `restoreKeyIfVisible()`, `onOpenSettings` (a computed pass-through to `panel.onOpenSettings`, set by `App/AppController.swift:46` after init) and `panelResignedKey` (a deferred `Task` hides when `NSApp.keyWindow == nil`)
- `App/AppController.swift:82-88`: the global hotkey maps `PanelToggle.action(isVisible:isKey:)` to show, focus or hide
- `Sources/EMinorAppCore/EditorSession.swift`: `content` (`.loading`, `.noFolder`, `.note`, `.tooLarge`, `.unreadable`), private `store` and `note: OpenNote?` (nil for placeholders, `display` lines 1015-1019). `trashCurrentStep` (610-639) needs a store and a note. `markDeletedElsewhere` (944-952) keeps `loaded` set, and `trashDeletedNote` (642-657) only replaces a deleted-elsewhere note whose text is whitespace. `maximumNoteSize` is an `init` parameter
- `Sources/EMinorAppCore/PanelToggle.swift`: pure hotkey decision, tested in `PanelToggleTests`
- `Sources/EMinorAppCore/MenuModel.swift`, `ShortcutGlyphs.swift`: the menu-bar model. The action menu does not need `ShortcutGlyphs`: `NSMenuItem` draws the glyphs from `keyEquivalent`
- `SwitcherModel`: `isPresented`, `tagField`, `toggle()`, `dismiss()`; it closes when the shown note changes
- Every `EMinorAppCore` file is wrapped in `#if os(macOS)`; types `App/` uses are `public`
- Tests: Swift Testing, parameterized tables, `EMinorAppCoreTests` with `makeStore`, `ManualClock`, `waitUntilIdle`
- `docs/app-checklist.md` has Panel and Shortcuts sections; README "Status" and `docs/architecture.md` "Built so far" and the module table list what exists

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task), following the project's Swift Testing conventions in `AGENTS.md`
- complete each task fully before moving to the next
- make small, focused changes; one commit per task (Conventional Commits)
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task. App UI is not unit tested; App tasks add `docs/app-checklist.md` rows instead
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run `swift build`, `swift test` and `make lint` after each change; `make app` after App changes

## Testing Strategy

- **unit tests**: `EMinorAppCoreTests`, parameterized `@Test(arguments:)` tables for the menu model, the shortcut mapping, the hotkey decision and the session's trash availability
- **UI**: no automated UI tests exist; behaviour that only a running app shows is covered by new `docs/app-checklist.md` rows
- custom planning rules that target Go (testify, moq, synctest, `site/content/docs`) do not apply to this Swift project and are ignored

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope

## Solution Overview

- **Typed model in `EMinorAppCore`**: `PanelAction` (the five actions, each with its constant `shortcut`, and a lookup from a typed command key back to the action) and `ActionMenu`, which turns the panel state into an ordered list of entries (items and separators). Each item carries its action, whether it is enabled and whether it is checked. App only maps entries to `NSMenuItem`s and owns the titles
- **One source for the keys**: `NotesPanel.performKeyEquivalent` finds New Note, Open Note…, Settings… and Hide Panel through `PanelAction(commandKey:)`, and the menu shows `PanelAction.shortcut`. Both come from one table, so the menu cannot show a key the panel does not handle. `⌘⌫` stays with the editor's `deleteToBeginningOfLine`, so it still edits the switcher's fields
- **One dispatch path**: `PanelController.perform(_ action: PanelAction)` calls the existing methods (`createNote`, `toggleSwitcher`, a new `trashCurrent`, `onOpenSettings`, `hide`). The panel's shortcuts, the editor's `⌘⌫` and the menu all go through it. `PanelController.onOpenSettings` becomes a stored property that `AppController` sets; the panel's callback is wired to `perform(.openSettings)` in `init`, so that assignment cannot bypass the routing
- **Shortcuts while the menu is closed** stay in `NotesPanel.performKeyEquivalent`, which only gains `⌘K`. The pop-up menu is a plain `NSMenu` popped up from a plain `NSButton`: never `NSApp.mainMenu`, a view's `menu` or an `NSPopUpButton`, so its key equivalents only apply during tracking, when AppKit's menu loop owns the keyboard and the panel sees no events. This gives no double firing
- **Same key in the menu and the panel**: every item sets `allowsAutomaticKeyEquivalentLocalization = false`, so AppKit does not remap a key equivalent for the current layout; menu and panel both match the typed character
- **Fresh menu per opening**: the `NSMenu` is built from `ActionMenu.entries(…)` each time it opens (`autoenablesItems = false`), so the enabled state and the check mark reflect the moment of opening
- **Session state for Move to Trash**: `EditorSession.canTrashCurrent` is true exactly when `⌘⌫` would move something to the trash, through a predicate on `OpenNote` that `trashCurrentStep` uses as well
- **Spec refinement revealed by the implementation**: while the editor shows a message instead of a note (loading, note too large, not UTF-8) there is no open note, and a deleted-elsewhere note with only whitespace has nothing to keep. Move to Trash is disabled whenever there is nothing to move to the trash. `docs/spec/app.md` "Disabled items" becomes "Move to Trash while there is nothing to move to the trash: no note in the editor, or a note without a file whose text is empty or only whitespace". Compatible clarification: no spec version bump, no decision entry. It lands with the model (Task 3)
- **After `popUp` returns**: `popUp(positioning:at:in:)` returns only whether an item was chosen. Each item's target/action records the item's `representedObject` `PanelAction` in the menu controller, which returns it after `popUp`. A `defer` clears the menu reference and the "menu open" flag. Then, in this order:
  1. if the panel is no longer visible (hidden during tracking by the hotkey or `eminor panel hide`), nothing more happens
  2. if the panel is visible but not key, `restoreKeyIfVisible()` makes it key again, whether or not an item was chosen, so `Esc` or a click outside returns typing to where it was
  3. the chosen action, if any, runs; Settings… therefore opens in front of a panel that is already key
- **Hotkey while the menu is open**: `PanelToggle.action(isVisible:isKey:isActionMenuOpen:)` returns `.hide` for a visible panel while the menu is open, whatever the key state during tracking. `hide()` cancels tracking before ordering out
- **`hideOnDeactivate`**: `panelResignedKey` checks the menu-open flag both before scheduling its `Task` and inside it, so a resignation during tracking never hides the panel. The title bar button refuses first responder, so the focus stays where it was

## Technical Details

```swift
// EMinorAppCore, each file wrapped in #if os(macOS)
public enum PanelShortcut: Equatable, Sendable {
    case command(Character)   // ⌘ plus the typed character
    case commandDelete        // ⌘⌫
}

public enum PanelAction: CaseIterable, Sendable {
    case newNote, openNote, moveToTrash, openSettings, hidePanel
    public var shortcut: PanelShortcut { get }
    /// The action whose shortcut is ⌘ plus `commandKey`; `nil` for any other key and for ⌘⌫, which the editor handles
    public init?(commandKey: Character)
}

public enum ActionMenu {
    public struct Item: Equatable, Sendable {
        public let action: PanelAction
        public let isEnabled: Bool
        public let isChecked: Bool
    }
    public enum Entry: Equatable, Sendable { case item(Item), separator }

    public static func entries(hasFolder: Bool, canTrashCurrent: Bool, isSwitcherPresented: Bool) -> [Entry]
}

// PanelToggle gains a parameter
public static func action(isVisible: Bool, isKey: Bool, isActionMenuOpen: Bool) -> PanelToggle
```

- Order: New Note `⌘N`, Open Note… `⌘P`, separator, Move to Trash `⌘⌫`, separator, Settings… `⌘,`, Hide Panel `⌘W`
- `!hasFolder` (App passes `session.content != .noFolder`) disables New Note, Open Note… and Move to Trash; `!canTrashCurrent` disables Move to Trash; `isSwitcherPresented` checks Open Note…
- `CaseIterable` drives the round-trip test: every `.command(c)` shortcut maps back through `init?(commandKey:)`
- App mapping: `.command(c)` → `keyEquivalent = String(c)`, `.commandDelete` → `"\u{8}"` (drawn as ⌫ and matched by the Delete key), modifier mask `.command`, `allowsAutomaticKeyEquivalentLocalization = false`; `state = .on` for a checked item; `representedObject` carries the `PanelAction`
- `OpenNote` gains `hasFile` (`loaded != nil && !isDeletedElsewhere`) and `hasText` (text not whitespace-only). `canTrashCurrent`: `guard store != nil, let note else { return false }; return note.hasFile || note.hasText`. `trashCurrentStep` computes its file/text check with the same two properties; its behaviour does not change because its deleted-elsewhere branch runs first
- Button: `NSTitlebarAccessoryViewController` with `layoutAttribute = .trailing`, a borderless `NSButton` with `NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription:)`, falling back to a "…" title when the symbol is missing (no force unwrap), accessibility label `String(localized: "Actions")`, `refusesFirstResponder = true`
- Position: the `at:` point is the menu's top-left in the button's coordinates. `x = button.bounds.maxX - menu.size.width` (trailing edges aligned, `menu.size` read after the items are added), `y = button.isFlipped ? button.bounds.maxY + gap : button.bounds.minY - gap`. `⌘K` and the click use the same point. `menu.appearance` is set from `button.effectiveAppearance` if the checklist shows the menu does not follow the panel's forced appearance
- `⌘K` is ignored while `switcher.tagField != nil`; in the switcher's query field it opens the menu. A click on the button opens the menu even while the tag field is open (the spec restricts only `⌘K`, and the item shortcuts act there too)

## What Goes Where

- **Implementation Steps**: code, unit tests, checklist rows, spec/architecture/README updates in this repository
- **Post-Completion**: running the manual checklist on a Mac

## Implementation Steps

### Task 1: Spike the pop-up menu from the non-activating panel

Throwaway; nothing is committed.

**Files:**
- Modify (temporarily): `App/NotesPanel.swift` or `App/PanelController.swift`

- [x] pop up a hard-coded `NSMenu` with `⌘N` and `⌘⌫` items (localization off) from the panel on `⌘K`, while another app is frontmost (skipped - manual spike, maintainer chose to proceed without it)
- [x] confirm that arrows, `Esc` and the item shortcuts reach the menu without activating the app, with a QWERTY and a non-QWERTY input source (skipped - manual spike, maintainer chose to proceed without it)
- [x] record whether the panel stays key during tracking, whether the global hotkey and a control command reach the main actor during tracking, and whether the menu follows the panel's forced appearance (skipped - manual spike, maintainer chose to proceed without it)
- [x] record the results here; mark ⚠️ and revise D49's approach with the maintainer before going on if the menu cannot take keys without activating the app (skipped - manual spike, maintainer chose to proceed without it)
  - Spike not run; D49's approach is unverified until the Action menu checklist section is run on a Mac.
- [x] revert the spike (`git status` clean) (skipped - manual spike, maintainer chose to proceed without it)

### Task 2: Expose whether the open note can be trashed

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Modify: `Tests/EMinorAppCoreTests/EditorSessionLifecycleTests.swift`
- Modify: `Tests/EMinorAppCoreTests/EditorSessionExternalChangeTests.swift`

- [x] add `OpenNote.hasFile` and `OpenNote.hasText`, use them in `trashCurrentStep`, and add `public var canTrashCurrent: Bool` with a `///` contract comment
- [x] write parameterized tests in `EditorSessionLifecycleTests`: new empty note, whitespace-only new note, new note with text, loaded note, emptied loaded note → expected value; `false` after `trashCurrent()` shows the new empty note
- [x] write tests for placeholders: the initial `.loading` session, `.noFolder`, and a too-large note (`EditorSession(maximumNoteSize:)` with a small limit, as in `EditorSessionTests`) → `false`
- [x] write tests in `EditorSessionExternalChangeTests`: deleted-elsewhere note with text → `true`, with whitespace only → `false`
- [x] existing trash tests pass unchanged
- [x] run `swift build`, `swift test`, `make lint` - must pass before task 3

### Task 3: Add the action menu model and refine the spec

**Files:**
- Create: `Sources/EMinorAppCore/PanelShortcut.swift`
- Create: `Sources/EMinorAppCore/PanelAction.swift`
- Create: `Sources/EMinorAppCore/ActionMenu.swift`
- Create: `Tests/EMinorAppCoreTests/PanelActionTests.swift`
- Create: `Tests/EMinorAppCoreTests/ActionMenuTests.swift`
- Modify: `docs/spec/app.md`

- [x] create public `PanelShortcut` and `PanelAction` (`shortcut`, `init?(commandKey:)`), wrapped in `#if os(macOS)`, with `///` docs
- [x] create public `ActionMenu.entries(hasFolder:canTrashCurrent:isSwitcherPresented:)` with the fixed order and separators
- [x] write parameterized tests in `PanelActionTests`: one row per action for its shortcut (`⌘N`, `⌘P`, `⌘⌫`, `⌘,`, `⌘W`); round trip of every `.command` shortcut through `init?(commandKey:)`; `nil` for other keys (`k`, `t`, `z`)
- [x] write tests in `ActionMenuTests`: the default entry list (order, separators, all enabled, none checked); parameterized `hasFolder` × `canTrashCurrent` for each item's enabled state; the check mark with the switcher open and closed
- [x] update `docs/spec/app.md` "Disabled items" for Move to Trash ("nothing to move to the trash"), in the same commit
- [x] run `swift build`, `swift test`, `make lint` - must pass before task 4

### Task 4: Route panel actions and keys through one path

Refactor only (`refactor:`), no behaviour change.

**Files:**
- Modify: `App/NotesPanel.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/EditorViewController.swift`

- [x] replace `NotesPanel`'s `onNewNote`, `onToggleSwitcher`, `onOpenSettings` and the `⌘W` use of `onClose` with one `onAction: (PanelAction) -> Void`, looked up through `PanelAction(commandKey:)`; `onClose` stays for `Esc` and the close button
- [x] add `PanelController.perform(_ action: PanelAction)` that calls `createNote`, `toggleSwitcher`, a new `trashCurrent`, `onOpenSettings` and `hide`; make `onOpenSettings` a stored property that `AppController` keeps setting
- [x] replace the editor's direct `session.trashCurrent()` with a `requestTrash` callback wired to `perform(.moveToTrash)`
- [x] verify existing checklist rows for `⌘N`, `⌘P`, `⌘⌫`, `⌘,`, `⌘W` still hold (by code reading: each key reaches `PanelController.perform` and the same method as before; `⌘⌫` still comes from `deleteToBeginningOfLine`)
- [x] run `swift build`, `swift test`, `make lint`, `make app` - must pass before task 5

### Task 5: Add the title bar button and the pop-up menu

**Files:**
- Create: `App/ActionMenuController.swift`
- Create: `App/PanelAction+Text.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/AppController.swift`
- Modify: `Sources/EMinorAppCore/PanelToggle.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelToggleTests.swift`
- Modify: `docs/app-checklist.md`

- [x] create `PanelAction+Text.swift` with the item titles (`String(localized:)`)
- [x] create `ActionMenuController`: the title bar accessory and button (symbol with fallback, accessibility label "Actions", refuses first responder); builds an `NSMenu` from `ActionMenu.entries` on each opening, maps shortcuts with localization off, records the chosen item's `PanelAction` through its target/action, pops the menu up at the computed point, returns the chosen action, and can cancel tracking
- [x] `PanelController`: on a click, pass `session.content != .noFolder`, `session.canTrashCurrent` and `switcher.isPresented`; after `popUp` follow Solution Overview "After `popUp` returns"; `hide()` cancels tracking first; `panelResignedKey` checks the menu-open flag before and inside its `Task`; expose `isActionMenuOpen`
- [x] add `isActionMenuOpen` to `PanelToggle.action` and pass it from `AppController.togglePanel`
- [x] write parameterized `PanelToggleTests` rows: menu open with the panel key or not key → `.hide`; hidden panel → `.show`; existing rows keep their results with the menu closed
- [x] add a "Action menu" section to `docs/app-checklist.md`:
  - button look in light and dark, VoiceOver label
  - the first click opens the menu even when the panel is not key; the menu opens below the button inside the panel's trailing edge
  - the menu follows the panel when Appearance is forced to Dark on a Light system and the reverse
  - item order and shortcuts; `⌘,` shown and matched on a layout where `,` sits elsewhere
  - each item does what its shortcut does; disabled states (no folder, empty new note, too-large note); check mark with the switcher open; Open Note… closes the switcher
  - Move to Trash from the switcher acts on the editor note and closes the switcher
  - a click with the tag field open opens the menu
  - `Esc` or a click outside keeps the panel visible and typing continues in the editor or query field
  - Settings… opens the Settings window in front of the panel
  - the global hotkey and `eminor panel hide` close the menu and hide the panel, which does not come back
  - with `hideOnDeactivate` on, opening the menu does not hide the panel; the previous app stays frontmost
- [x] run `swift build`, `swift test`, `make lint`, `make app` - must pass before task 6

### Task 6: Open the menu with ⌘K

**Files:**
- Modify: `App/NotesPanel.swift`
- Modify: `App/PanelController.swift`
- Modify: `docs/app-checklist.md`

- [x] add `⌘K` to `NotesPanel.performKeyEquivalent` (`onShowActionMenu`); `PanelController` ignores it while the tag field is open and otherwise opens the menu exactly like a click
- [x] add checklist rows: `⌘K` opens the menu in the editor and in the switcher's query field, not in the tag field; `⌘K` on AZERTY and Dvorak; an item's shortcut while the menu is open chooses it once (no double firing)
- [x] run `swift build`, `swift test`, `make lint`, `make app` - must pass before task 7

### Task 7: Verify acceptance criteria

- [x] verify every bullet of `docs/spec/app.md` "Action menu" maps to model tests or checklist rows
- [x] verify the menu never reaches `NSApp.mainMenu`, a view's `menu` or an `NSPopUpButton` (no second key equivalent path)
- [x] run the full suite: `swift build`, `swift test`, `make lint`, `make app`

### Task 8: [Final] Update documentation

- [x] `docs/architecture.md`: add `ActionMenu`, `PanelAction`, `PanelShortcut` to the `EMinorAppCore` row and the "Built so far" line; mention the action menu in the `EMinor` (app) row
- [x] `README.md` "Status": mention the action menu (`⌘K` or the "…" button)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- run the new "Action menu" section of `docs/app-checklist.md` and the existing Shortcuts and Panel sections on a Mac, with a QWERTY and a non-QWERTY input source
