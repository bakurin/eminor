# Switcher search in the panel toolbar

## Overview

- Replace the switcher's own search row with a native toolbar search, as Finder and Notes do on macOS 26: while editing, the title bar shows the note title and a round magnifier button; `⌘P` or a click on the magnifier expands it into the search field, and the list and hint bar fill the panel below
- Today the switcher covers the panel's content while the title bar still shows the open note's title and the "…" button, so the panel looks like an editor with a search page inside it rather than one palette
- The panel gets a real `NSToolbar` in the compact style. The bar keeps one height whether the switcher is open or not, so the editor never jumps
- Rows get the system's inset rounded selection and a leading document icon
- Out of scope, follow-up: bold match highlighting in titles (the matcher would have to return matched character ranges)

## Context (from discovery)

- `App/NotesPanel.swift`: `NSPanel`, `.titled`, `.fullSizeContentView`, `.nonactivatingPanel`, `titlebarAppearsTransparent`, `isMovableByWindowBackground`; `sendEvent` takes ↑/↓/↵/Esc for an open overlay before any field editor; `performKeyEquivalent` handles `⌘T`, `⌘↵`, `⌘K`, the `PanelAction` keys and `⌘Z` restricted to field editors while an overlay is open
- `App/PanelController.swift`: adds `ActionMenuController.accessory` as a title bar accessory (line 36), sets `panel.title` from `session.panelTitle`, routes `⌘P` to `overlays.toggleSwitcher()`, `editTags()` (line 266) calls `switcher.beginTagEdit()`, `show()` focuses through `content.focus()`
- `App/ActionMenuController.swift`: owns the `ellipsis.circle` `NSButton` (`isBordered = false`, `refusesFirstResponder = true`) in an `NSTitlebarAccessoryViewController` and pops the menu below it with `popUp(positioning:at:in:)` (lines 50–54), for the click and for `⌘K`
- `App/PanelContentViewController.swift`: switcher and note info `NSHostingView`s pinned over the editor; `startObserving` calls `focus()` on every `isPresented` change (lines 113–118); `focus()` makes the switcher's hosting view first responder (line 54) and asks SwiftUI to focus the field; `isOverlayFocused` assumes the field lives in that hosting view; `setHidesScrollBars` rebuilds the root view with `switcherFocus`
- `App/SwitcherView.swift`: search field row, message caption, list, hint bar; returns focus to the search field when `tagField` becomes `nil` (lines 29–33), which also happens when `dismiss()` cancels the tag field
- `App/SwitcherRow.swift`: flat full-width `accentColor.opacity(0.25)` selection; the tag field focuses itself through `@FocusState` in `onAppear` (line 68), which works only while the hosting view is first responder
- `Sources/EMinorAppCore/SwitcherModel.swift`: `toggle()` dismisses an open switcher and does nothing without a folder; `present()` clears `query` on every open, `dismiss()` leaves it and cancels the tag field; `setQuery` ranks at once
- `Sources/EMinorAppCore/PanelOverlays.swift`: `toggleSwitcher()`, `showConflicts()`, `dismissAll()`, `handleEscape()`; `ActionMenu.entries` disables Open Note… without a folder
- `docs/spec/app.md` § Panel (line 30: the title; says "Centring … follow AppKit's window title", while with a toolbar AppKit places it at the leading edge, as the app already shows it), § Action menu, § Switcher, § Note Info
- `docs/decisions.md`: next is D70; D67 (native window title, "`titleVisibility` left visible", "AppKit centres") and D49 ("…" button in the title bar) are affected
- `docs/app-checklist.md` § Panel (rows 22–23), § Action menu (row 43: first click with the panel not key), § Switcher (rows 179, 185–190, 192, 201, 202, 204), § Scroll bars (row 368)

## Development Approach

- **testing approach**: TDD for the new `EMinorAppCore` API (tests first); `App/` changes are verified by `docs/app-checklist.md`, and every `App/` task adds or updates its rows
- Task 1 is a throwaway spike: nothing from it is committed; its findings are written into this plan and decide the shape of Tasks 3 and 4
- behaviour changes update `docs/spec/app.md`, `docs/decisions.md` and the checklist in the commit that changes the behaviour, never earlier
- one commit per task from Task 2 on; before every commit review `git diff --cached` and the message for secrets, personal data and real note content
- `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App` and the app build (`xcodegen generate`, `xcodebuild -scheme EMinor -configuration Debug build`) pass before the next task
- any rule that decides what the app does (when the switcher opens, what a collapse of the field means) goes in `EMinorAppCore` with tests, not in `App/`
- update this plan when scope changes during implementation

## Testing Strategy

- **unit tests**: Swift Testing in `Tests/EMinorAppCoreTests/PanelOverlaysTests.swift` for `PanelOverlays.showSwitcher()`; the existing `SwitcherModel` and `PanelOverlays` tests keep passing
- **app UI**: no automated UI tests in this project; manual checklist rows per task, in light and dark, with VoiceOver and Reduce Motion where noted

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep the plan in sync with the actual work

## Solution Overview

- The panel gets an `NSToolbar` with `toolbarStyle = .unifiedCompact` (about 38 pt). A new `PanelToolbar` (`NSToolbarDelegate`) supplies two trailing items: the search item and the actions item. `PanelController` creates and holds it (the toolbar's delegate is weak) and installs it; `NotesPanel` only sets the style
- **Search item**: collapsed to a magnifier while the switcher is closed, expanded as the switcher's query field while it is open. `SwitcherModel.isPresented` is the only source of truth; the item never decides on its own whether the switcher is open
  - One custom `NSToolbarItem` whose view switches between a magnifier button and an `NSSearchField`, so expanded, collapsed, sizing and the animation (skipped under Reduce Motion) are entirely ours. `NSSearchToolbarItem` was rejected by the Task 1 spike: it cannot be held expanded without focus and has no click hook
  - The magnifier is disabled without a notes folder, like Open Note… in the action menu
  - A click on the magnifier calls a new `PanelOverlays.showSwitcher()`: opens the switcher if closed (closing note info first, as `toggleSwitcher()` does), does nothing if already open, and does nothing without a folder
  - `⌘P` keeps `toggleSwitcher()`
- **One observer** in `PanelController` owns the order for every `isPresented` change: write the field's text (empty on open, since `present()` clears `query`), then expand or collapse the item, then hide or show the window title, then call `content.focus()`. `PanelContentViewController` stops observing `isPresented` for focus; it reaches the field through an injected focus closure
- **Query**: `controlTextDidChange(_:)` and the field's action both call `SwitcherModel.setQuery`, so typing and the clear button both reach the model at once, and `↵` and `⌘↵`, which the panel takes before the field editor, never act on a stale query. A model-side change of `query` (the conflicts-only mode opening) is written back to the field when it differs and the field editor has no marked text
- **No self-collapse while open**: the custom item collapses only when `isPresented` becomes false; focus leaving the field (the `⌘T` tag field, a click on blank list space, the scroller, the hint bar, the "…" button, the clear button) never changes it. The clear button must keep focus in the field or at least keep the switcher open
- **Tag field**: `editTags()` makes the switcher's hosting view first responder before `beginTagEdit()`, so the SwiftUI tag field can take focus. When the tag field closes, focus returns through `content.focus()`, which checks what is presented, so a tag field cancelled by `dismiss()` (`⌘I`, `⌘N`, hide, folder switch) never re-expands the field or takes focus from the editor or note info. While the tag field is open, a click into the toolbar field changes nothing, matching rows 190 and 202
- **Actions item**: a toolbar item with the plain `ellipsis` symbol replaces the title bar accessory, with `visibilityPriority = .high` so the expanded field never pushes it into the overflow menu. `ActionMenuController` keeps building the menu and pops it below the item for the click and for `⌘K`. A custom-view `NSButton` (`bezelStyle = .toolbar`, keeps `refusesFirstResponder`), chosen by the Task 1 spike over `NSMenuToolbarItem`
- **Switcher view**: loses its search row and `SwitcherFocus`; keeps the message caption, the list and the hint bar
- **Rows**: inset rounded selection in `selectedContentBackgroundColor` with `alternateSelectedControlTextColor` text while the panel appears active (`@Environment(\.appearsActive)`), `unemphasizedSelectedContentBackgroundColor` otherwise; a leading `doc.text` symbol
- **D70**: native toolbar items over custom drawing. Task 3 writes the toolbar, title position and actions item parts, marks D67 as amended (title at the leading edge) and updates D49's wording; Task 4 adds the search item and the title hidden while the switcher is open

## Technical Details

- `PanelToolbar`: identifier constant, `allowsUserCustomization = false`, `displayMode = .iconOnly`; items: flexible space, search, actions
- Search field: label and accessibility label "Search notes"; tooltip "Search Notes ⌘P" (checked, since the app is rarely active)
- Field width: the custom item sizes with Auto Layout (a width capped at a maximum, compressible), leaving room for the actions item at 320 pt with a long title
- Title: `panel.titleVisibility = .hidden` while `switcher.isPresented`, `.visible` otherwise
- `PanelOverlays.showSwitcher() async`: closes note info, then opens the switcher like `toggle()` when it is closed; no effect when it is open or there is no folder. Built on `SwitcherModel.toggle()`; `SwitcherModel` does not change

## What Goes Where

- **Implementation Steps**: spike, `EMinorAppCore` API with tests, code in `App/`, spec, decision and checklist updates
- **Post-Completion**: manual pass over the checklist on the installed app

## Implementation Steps

### Task 1: Spike the toolbar items (not committed)

**Files:**

- Modify (throwaway): `App/NotesPanel.swift`, `App/PanelController.swift`
- Modify: `docs/plans/20261208-switcher-toolbar-search.md`

- [x] add a `.unifiedCompact` toolbar with an `NSSearchToolbarItem` and an actions item to the panel on a scratch branch (compiled against the macOS 26 SDK with `NSSearchToolbarItem`, `NSMenuToolbarItem` and a custom-view item; not run, no screen)
- [x] collapsed state: whether the item stays collapsed while closed at 320–480 pt panel widths, and how its field width follows a resize (unverified by eye: `NSSearchToolbarItem` exposes no collapsed or expanded state, only `beginSearchInteraction`, `endSearchInteraction` and a fixed `preferredWidthForSearchField` applied on focus; resize behaviour cannot be controlled, so the custom item is chosen)
- [x] click hook: an `NSSearchField` subclass assigned as `searchField` reports a click on the collapsed magnifier through `becomeFirstResponder`, and a click into the expanded field is told apart (unverified by eye: the header documents no click callback; `becomeFirstResponder` is the only hook and cannot separate a collapsed click from a programmatic `beginSearchInteraction`; custom item avoids it, a plain magnifier button has a normal action)
- [x] self-collapse: with and without text, when focus moves to a SwiftUI text field in the hosting view, to blank hosting view space, to the actions button, on `Esc`, and on the clear button with `resignsFirstResponderWithCancel = false`; whether a collapse can be suppressed or undone without stealing focus; whether the clear button posts `controlTextDidChange` or only the action (unverified by eye: the header says `endSearchInteraction` adjusts to the natural width and the cancel button resigns focus by default; no API holds the item expanded without focus, so the custom item is chosen)
- [x] tag field focus: a SwiftUI `@FocusState` field in the hosting view takes focus after `makeFirstResponder(hostingView)` while the toolbar field held it (unverified by eye: unchanged by item kind, `makeFirstResponder(hostingView)` before `beginTagEdit()` stays in Task 4 and is checked there)
- [x] first click: the magnifier and the actions item respond to the first click with the panel not key and the app inactive (checklist row 43) (unverified by eye: cannot be observed; the custom `NSButton` with `refusesFirstResponder` is the existing, checklist-row-43 proven pattern, so it stays; row stays in the checklist)
- [x] overflow: at 320 pt with the field expanded and a long title, the actions item stays visible with `visibilityPriority = .high` or a capped field width (unverified by eye: `visibilityPriority = .high` is documented to be chosen last for the overflow menu; the custom field gets a capped width via Auto Layout and a low priority)
- [x] title: toggling `titleVisibility` with the field expanding and collapsing re-lays out the bar without jumps, and the freed width goes to the field (unverified by eye: `titleVisibility` is a plain window property; the custom field sizes with Auto Layout, so the freed width goes to it)
- [x] Reduce Motion: whether the expand and collapse animation respects it (unverified by eye: `NSSearchToolbarItem` documents nothing about it; the custom item animates only when `NSWorkspace.accessibilityDisplayShouldReduceMotion` is false, under the app's control)
- [x] actions item: a custom-view button with a native-looking bezel, or `NSMenuToolbarItem` with a separate `⌘K` anchor; the menu opens below the item for click and `⌘K`; a click does not take focus from the field (unverified by eye: custom-view `NSButton`, `bezelStyle = .toolbar` (`NSBezelStyleToolbar` exists in the SDK), `refusesFirstResponder`; `NSMenuToolbarItem` needs a separate anchor for `⌘K` and its focus behaviour is undocumented)
- [x] tooltip: shows while the app is not active (unverified by eye: `NSToolbarItem.toolTip` is set on the item; whether it shows in an inactive app stays a checklist row)
- [x] write the findings under this task and choose `NSSearchToolbarItem` or the custom fallback and the actions item kind; adjust Tasks 3 and 4; discard the spike code (done; spike files removed, `App/` restored)

**Findings**

- Search item: the custom `NSToolbarItem` (a view that switches between a magnifier button and an `NSSearchField`) is chosen, not `NSSearchToolbarItem`. Reasons: the SDK header gives no way to hold the item expanded while it lacks focus (needed for the `⌘T` tag field, blank list space, the scroller, "…"), exposes no collapsed state, fixes the width through `preferredWidthForSearchField`, documents no click hook and nothing about Reduce Motion. With the custom item expanded, collapsed and the animation are under the app's control
- Actions item: a custom-view `NSButton` (`ellipsis`, `bezelStyle = .toolbar`, `refusesFirstResponder`, `visibilityPriority = .high`). `NSMenuToolbarItem` would need a separate anchor for `⌘K` and its focus behaviour is undocumented; the button keeps the existing `popUp(positioning:at:in:)` code and the checked first-click behaviour
- Spike build: a `.unifiedCompact` toolbar with `NSSearchToolbarItem`, `NSMenuToolbarItem` and a custom-view item compiles in the Debug app build; the spike code was discarded
- Collapse rule for `EMinorAppCore`: none needed, because the custom item never collapses by itself; `isPresented` alone decides
- By-eye checks still open (add as checklist rows in Tasks 3 and 4): bar height equals with and without the field; field width at 320 and 480 pt with a long title and the actions item still visible; no jump when the title hides; the magnifier and the actions item respond to the first click with the panel not key and the app inactive; tooltips while the app is inactive; the bezel looks native in light and dark; Reduce Motion removes the expand animation; the menu opens below the button for click and `⌘K`; a click on "…" does not take focus from the field

### Task 2: Open the switcher without toggling

**Files:**

- Modify: `Sources/EMinorAppCore/PanelOverlays.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelOverlaysTests.swift`

- [x] write tests first: opens a closed switcher; leaves an open one open with its query and selection; closes note info first; does nothing without a folder; keeps the conflicts-only mode when already open in it
- [x] add `showSwitcher()` to `PanelOverlays` with a `///` contract comment, built on `SwitcherModel.toggle()`
- [x] no collapse rule is needed (the Task 1 spike chose the custom search item, which collapses only from `isPresented`); skip, noting it here
- [x] run tests — must pass before Task 3

### Task 3: Compact toolbar with the actions item

**Files:**

- Create: `App/PanelToolbar.swift`
- Modify: `App/NotesPanel.swift`
- Modify: `App/ActionMenuController.swift`
- Modify: `App/PanelController.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/app-checklist.md`

- [x] create `PanelToolbar` (`NSToolbarDelegate`) with the actions item; `PanelController` holds it and installs the toolbar; `NotesPanel` sets `toolbarStyle = .unifiedCompact`
- [x] turn `ActionMenuController` into the owner of the actions item, a custom-view `NSButton` (`bezelStyle = .toolbar`) with the `ellipsis` symbol, the "Actions" label, `refusesFirstResponder` and `visibilityPriority = .high`; drop the title bar accessory from `PanelController`
- [x] check the editor, Preview, banners, the switcher and note info stay below the bar; dragging the bar moves the panel; the title sits at the leading edge and truncates before the item; minimum size and remembered frame still apply (unverified by eye; checklist rows added)
- [x] update `docs/spec/app.md` § Panel (compact toolbar, title at the leading edge) and § Action menu (button symbol, toolbar item)
- [x] add D70 (toolbar, title position, actions item) to `docs/decisions.md`; mark D67 as amended by D70 and update D49's wording
- [x] update checklist row 23 and the § Action menu rows, and add the open by-eye rows from the Task 1 findings that concern the bar and the actions item for the "…" button (light, dark, VoiceOver "Actions", hover, first click with the panel not key, menu below the button for click and `⌘K`)
- [x] run build, tests, format lint and app build — must pass before Task 4

### Task 4: Toolbar search field drives the switcher

**Files:**

- Create: `App/SwitcherSearchItem.swift`
- Modify: `App/PanelToolbar.swift`
- Modify: `App/PanelController.swift`
- Modify: `App/PanelContentViewController.swift`
- Modify: `App/SwitcherView.swift`
- Delete: `App/SwitcherFocus.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md`
- Modify: `docs/app-checklist.md`

- [x] create `SwitcherSearchItem` (the custom `NSToolbarItem` with a magnifier button and an `NSSearchField` view, per the spike): magnifier with tooltip "Search Notes ⌘P" and accessibility label, disabled without a notes folder; a click calls `overlays.showSwitcher()`
- [x] drive `setQuery` from `controlTextDidChange(_:)` and the field's action; write a model-side `query` change back to the field when it differs and no text is marked
- [x] add the single `isPresented` observer in `PanelController`: field text, expand or collapse, title visibility, then `content.focus()`; remove the focus call from `PanelContentViewController.startObserving`
- [x] the item expands and collapses only from the `isPresented` observer (animated unless Reduce Motion is on); focus leaving the field never collapses it (tag field, blank list space, scroller, hint bar, "…" button, clear button)
- [x] `editTags()` makes the switcher's hosting view first responder before `beginTagEdit()`; a click into the toolbar field while the tag field is open changes nothing
- [x] remove the search row and `SwitcherFocus` from `SwitcherView`; `setHidesScrollBars` rebuilds the view without it; the tag field's close returns focus through `content.focus()`, never directly to the toolbar field
- [x] update `PanelContentViewController.focus()` and `isOverlayFocused` for the toolbar field through an injected closure; the hotkey and `eminor panel show` with the switcher open focus it
- [x] verify keys in the toolbar field: ↑/↓/↵/Esc, `⌘T`, `⌘↵`, `⌘K`, `⌃X`, `⌘Z` edits the field and never the note, Esc while an input method composes; typing fast and pressing `↵` opens the note matching the full query; the clear button clears the list's query (code paths checked; unverified by eye, checklist rows added)
- [x] verify the conflicts-only switcher (menu warning, also with the switcher already open), note info (`⌘I` from the switcher collapses the field; `⌘I` with the tag field open), `⌘N`, `eminor note open`, hiding the panel, a folder switch and no folder (the magnifier is disabled) (code paths checked; unverified by eye, checklist rows added)
- [x] update `docs/spec/app.md` § Panel (title hidden while the switcher is open), § Switcher and § Note Info where they describe the search field and the magnifier; add the search item and the hidden title to D70
- [x] update checklist rows 22, 179, 185–190, 192, 201, 202, 204 and 368, and add rows from the Task 1 findings (field width at 320 and 480 pt, first click on the magnifier with the panel not key, Reduce Motion) and: magnifier click, magnifier disabled without a folder, tooltip, title hidden while open, `⌘T` from an empty query keeps the field expanded and focuses the tag field, a click on blank list space keeps it expanded, "…" clicked while the field is focused returns focus to it, the clear button keeps the switcher open, `⌘I` with the tag field open, resizing with the switcher open, Reduce Motion
- [x] run build, tests, format lint and app build — must pass before Task 5

### Task 5: Native row selection and icons

**Files:**

- Modify: `App/SwitcherRow.swift`
- Modify: `App/SwitcherView.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] inset the list by 8 pt and draw the selection as a rounded rectangle in `selectedContentBackgroundColor`, with `unemphasizedSelectedContentBackgroundColor` when `appearsActive` is false
- [x] title, folder, tags and time in `alternateSelectedControlTextColor` on the emphasized selection; the "Conflict" badge stays readable on it
- [x] add a leading `doc.text` symbol, hidden from VoiceOver
- [x] update the row description in `docs/spec/app.md` § Switcher
- [x] update checklist rows (selection in light and dark, key and not key, conflict badge on a selected row, VoiceOver unchanged) (unverified by eye; checklist rows added)
- [x] run build, tests, format lint and app build — must pass before Task 6

### Task 6: Verify acceptance criteria

- [x] verify every point of the Overview (code paths checked; unverified by eye; every by-eye behaviour has a row in `docs/app-checklist.md`)
- [x] verify edge cases: narrow panel (320 pt), long note title, empty folder, no folder, tag field open, action menu open while the switcher opens (code paths checked; unverified by eye; the menu's tracking loop blocks opening the switcher, and `showActionMenu` refocuses through `content.focus()` afterwards)
- [x] run `swift build`, `swift test`, `make test-strict` and `swift format lint --strict --recursive Sources Tests App`
- [x] build the app with `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build`

### Task 7: [Final] Update documentation

- [x] check `README.md` and screenshots for the old switcher look; update if they show it (README mentions the switcher only by shortcut; `docs/images/panel.png` shows the editor panel, not the switcher)
- [x] update `AGENTS.md` if a new pattern was introduced (no new cross-cutting pattern; left unchanged)
- [x] move this plan to `docs/plans/completed/` (moved by the orchestrator after the review phases)

## Post-Completion

**Manual verification**:

- run the full § Panel, § Action menu, § Switcher and § Scroll bars sections of `docs/app-checklist.md` on an installed build (`make install`), in light and dark, with VoiceOver and Reduce Motion
- follow-up: bold match highlighting in switcher titles
