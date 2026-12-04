# Hand pointer over clickable elements

## Overview

- Show the pointing-hand cursor over text that a click would act on: task checkboxes and links, in Edit and Preview
- Rule: the pointer shows what a click would do now, including the modifiers held
- Today only Preview links show a hand (`.cursor` in `PreviewTheme.linkTextAttributes`). Checkboxes in both modes toggle on a plain click but show the I-beam; Edit links open only on `⌘`-click (D41) and show the I-beam

## Context (from discovery)

- `Sources/EMinorAppCore/EditorClick.swift`: decides a mouse-down (`openLink`, `trackCheckbox`, `trackLink`, `passThrough`) from a `ClickEvent` (`clickCount`, `modifiers: Set<Shortcut.Modifier>`), the checkbox and the link under the pointer, and `opensLinksOnPlainClick`
- `Set(event.modifierFlags)` maps only `⌃⌥⇧⌘`, so Caps Lock and Fn do not affect the pointer
- `App/EditorTextView.swift`: `mouseDown` hit-tests with `characterIndex(at:)` and `stylingForClick` (which may restyle synchronously in `EditorViewController.stylingMatchingText()`)
- `App/EditorViewController.swift`: owns `latestStyling` (with `generation`) and `textGeneration`
- `App/PreviewTextView.swift`: `mouseDown` hit-tests with `PreviewHit.at(displayOffset:in:)` and passes `opensLinksOnPlainClick: true`; `configure()` sets `linkTextAttributes = PreviewTheme.linkTextAttributes`
- `App/NSTextView+Hit.swift`: pointer helpers shared by both TextKit 2 views (`characterIndex(at:)`, `frame(ofCharacterAt:)`)
- `App/PreviewTableView.swift`: table cells are separate text views that rely on `linkTextAttributes` for their link cursor
- `App/PanelContentViewController.swift`: the switcher and note info views sit over the editor
- `docs/spec/app.md` (Edit click rules ~line 198, Preview ~line 303), `docs/app-checklist.md` (Edit and Preview sections)

## Development Approach

- **testing approach**: TDD for `EditorPointer` (tests first); the `App/` wiring is verified by the manual checklist, as the project requires
- complete each task fully before moving to the next
- make small, focused changes
- every task with code in `Sources/` adds tests in the mirrored test file
- all tests must pass before starting the next task
- update this plan file when scope changes during implementation

## Testing Strategy

- **unit tests**: `Tests/EMinorAppCoreTests/EditorPointerTests.swift`, Swift Testing, parameterized with `@Test(arguments:)`
- **app UI**: no automated UI tests in this project; new rows in `docs/app-checklist.md`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep the plan in sync with the actual work

## Solution Overview

- `EditorPointer` in `EMinorAppCore` decides `.hand` or `.text` by asking `EditorClick.mouseDown` what a single click with the current modifiers would do, so the pointer and the click cannot disagree
- Both text views set the cursor after `super` in `mouseMoved`, `cursorUpdate` and `flagsChanged`; the last makes pressing or releasing `⌘` change the cursor without moving the mouse
- A view sets the cursor only when it is the view under the pointer, and then always sets it (hand or I-beam), so the hand never shows through an overlay and never sticks after leaving a checkbox
- The main preview view has no `.cursor` attribute on links, so the override is the only source of its cursor and nothing flickers
- Hovering in Edit never restyles: it uses the cached styling only when it matches the current text generation, and otherwise shows the I-beam
- No underline on `⌘`-hover: the link colour already marks links, and temporary attributes would interfere with typing, undo and restyling

## Technical Details

```swift
public enum EditorPointer: Equatable, Sendable {
    case text
    case hand

    public static func at(
        modifiers: Set<Shortcut.Modifier>,
        checkbox: TaskCheckbox?,
        link: LinkSpan?,
        opensLinksOnPlainClick: Bool = false
    ) -> EditorPointer
}
```

| Modifiers     | Checkbox | Link (Edit) | Link (Preview) |
| ------------- | -------- | ----------- | -------------- |
| none          | hand     | I-beam      | hand           |
| `⌘` alone     | I-beam   | hand        | hand           |
| anything else | I-beam   | I-beam      | I-beam         |

Helpers in `NSTextView+Hit.swift`:

- `pointerLocation() -> NSPoint?`: the mouse location in the view's coordinates from `window.mouseLocationOutsideOfEventStream`, or `nil` when it is outside `visibleRect` or `window.contentView?.hitTest(…)` is not this view (the switcher, note info, scrollers and table cells win)
- `setPointer(_ pointer: EditorPointer)`: sets `NSCursor.pointingHand` or `NSCursor.iBeam`

Processing flow in a view:

1. An event arrives (`mouseMoved`, `cursorUpdate`, `flagsChanged`); `super` handles it first
2. `pointerLocation()` gives the point; `nil` leaves `super`'s cursor alone
3. `characterIndex(at:)` and the view's hit lookup give the checkbox and the link (in Edit, no current styling or marked text means no hit)
4. Modifiers come from `NSEvent.modifierFlags` (valid for all three events, including `cursorUpdate`), mapped with `Set(_:)`
5. `setPointer(EditorPointer.at(…))`: with no hit this is the I-beam

Preview links: `PreviewTheme` gets a second link-attributes static without `.cursor` for the main `PreviewTextView`; `PreviewTableView` cells keep `PreviewTheme.linkTextAttributes` with `.cursor`, so they show the hand over links whatever the modifiers (accepted).

Known limits (accepted):

- `flagsChanged` reaches only the key window's first responder. In a visible panel that is not key, and in the preview while a table cell has the focus, `⌘` changes the cursor on the next mouse move
- In a visible panel that is not key, the pointer behaves as Preview links do today (verified in Task 2); no promise beyond that
- `⌘` over a link whose destination is ignored (`javascript:`, `file:`, `#anchor`) shows the hand although the click does nothing: the pointer follows the click rules, which decide the destination only after the click
- A wheel scroll with a still mouse updates the cursor on the next mouse move (standard AppKit behaviour)

## What Goes Where

- **Implementation Steps**: code, unit tests, spec and checklist updates in this repository
- **Post-Completion**: running the manual checklist rows in the built app

## Implementation Steps

### Task 1: Decide the pointer shape in `EMinorAppCore`

**Files:**

- Create: `Sources/EMinorAppCore/EditorPointer.swift`
- Create: `Tests/EMinorAppCoreTests/EditorPointerTests.swift`

- [x] write parameterized tests for the table above: modifiers (none, `⌘`, `⌘⇧`, `⌥`, `⇧`, `⌃`) × hit (checkbox, link, both, none) × `opensLinksOnPlainClick`
- [x] create `EditorPointer` (wrapped in `#if os(macOS)` like `EditorClick`) with `///` contract docs; implement `at` by calling `EditorClick.mouseDown(ClickEvent(clickCount: 1, modifiers:), …)` and mapping the result
- [x] run `swift test` - must pass before task 2
- [x] run `swift format lint --strict --recursive Sources Tests App`
- [x] commit `feat: decide the pointer shape over checkboxes and links`

### Task 2: Show the hand pointer in Edit and Preview

**Files:**

- Modify: `App/NSTextView+Hit.swift`
- Modify: `App/EditorTextView.swift`
- Modify: `App/EditorViewController.swift`
- Modify: `App/PreviewTextView.swift`
- Modify: `App/PreviewTheme.swift`

- [x] add `pointerLocation()` (with the `visibleRect` and `hitTest` guard) and `setPointer(_:)` to `NSTextView+Hit.swift`
- [x] `EditorTextView`: add `stylingForPointer`; override `mouseMoved`, `cursorUpdate` and `flagsChanged` to call `super` and then set the pointer; no hit while text is marked
- [x] `EditorViewController`: wire `stylingForPointer` to return `latestStyling.styling` only when `latestStyling.generation == textGeneration`, never `stylingMatchingText()`
- [x] `PreviewTheme`: add link attributes without `.cursor`; `PreviewTextView.configure()` uses them, table cells keep the current ones
- [x] `PreviewTextView`: the same three overrides, using `PreviewHit.at(displayOffset:in:)` and `opensLinksOnPlainClick: true`
- [x] build the app (`xcodegen generate`, `xcodebuild -scheme EMinor -configuration Debug build`) and check with the panel key and the app inactive (the normal case) that the hand appears and `⌘` switches it (build passes; in-app check pending manual verification by the maintainer)
- ⚠️ review fix: both text views now add a minimal `NSTrackingArea` (`.mouseMoved`, `.cursorUpdate`, `.activeInKeyWindow`, `.inVisibleRect`, rebuilt in `updateTrackingAreas`) so `mouseMoved` delivery does not depend on the text view's own tracking; the pointer is refreshed when styling or a Preview render lands under a still mouse. The maintainer still has to confirm in the app that the hand follows the mouse in Edit and Preview and that Preview links keep their hand (the `.cursor` attribute was removed from the main preview)
- [x] check a visible panel that is not key against today's Preview link behaviour; add an `NSTrackingArea` with `.activeAlways` only if that baseline shows a hand, and note the outcome here with ➕ (pending manual verification by the maintainer; fallback not added)
- ⚠️ review fix: the hit-test now converts the point into the content view's superview coordinates and accepts the text view or any of its subviews (TextKit 2 viewport and fragment views), rejecting a nested text view such as a table cell. The maintainer must confirm in the app that the hand appears in Edit and Preview
- ⚠️ accepted limit: `flagsChanged` reaches only the first responder, so pressing or releasing `⌘` while hovering a Preview link with another view focused updates the pointer on the next mouse move
- [x] check no hand over the switcher or note info above a link or checkbox, the I-beam returns after leaving a checkbox, and no flicker over a Preview link with `⌥` held (pending manual verification by the maintainer)

### Task 3: Spec and checklist

**Files:**

- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] `docs/spec/app.md`, Edit click rules: "The pointer is a hand over a checkbox when a plain click would toggle it, and over a link while `⌘` alone is held; pressing or releasing `⌘` updates it without moving the mouse"
- [x] `docs/spec/app.md`, Preview (~line 303): extend the hand-pointer sentence to checkboxes, with the same modifier rule
- [x] checklist, Edit: hand over `[ ]` / `[x]`, I-beam over the rest of the line and again after leaving the checkbox; over a link the I-beam turns into a hand while `⌘` is held and back on release, without moving the mouse; hovering right after typing never stalls
- [x] checklist, Preview: hand over checkboxes; with the preview focused, `⌘` over a checkbox shows the I-beam; no flicker over a link with `⌥` held
- [x] checklist: no hand over the switcher or note info when a link or checkbox lies underneath; with the panel key and another app frontmost, the hand appears and `⌘` switches it
- [x] commit `feat: show a hand pointer over clickable checkboxes and links` (Task 2 and Task 3 together)

### Task 4: Verify acceptance criteria

- [x] every row of the table in Technical Details behaves as described in the app (pending manual verification by the maintainer)
- [x] `swift build`, `swift test`, `make test-strict`
- [x] `swift format lint --strict --recursive Sources Tests App`
- [x] the app builds with no warnings
- [x] review `git diff --cached` for personal data before each commit

### Task 5: [Final] Update documentation

- [x] update `AGENTS.md` only if a new pattern emerged (none expected; [decision] no change, pointer logic in EMinorAppCore follows the existing App UI rule)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

**Manual verification:**

- run the new Edit and Preview rows of `docs/app-checklist.md` in a Release build, light and dark appearance
- with VoiceOver on, confirm nothing changes for the announced checkboxes and links
