# Switcher Search Icon

## Overview

- The switcher's search field shows a magnifying-glass icon before it, as specified in `docs/spec/app.md` (Switcher)
- Makes the field read as a search field at a glance, like native macOS search fields
- View-only change in `App/`; no behaviour, settings or core changes

## Context (from discovery)

- Files involved: `App/SwitcherView.swift` (`searchField`), `docs/app-checklist.md` (Switcher section)
- The spec already describes the icon (commit 27fe4fe); no spec or decision log change is needed
- The field is a plain-style SwiftUI `TextField` with `.font(.title3)` and 12 pt padding

## Development Approach

- **testing approach**: Regular. There is no logic to unit test: `App/` is verified by the manual checklist, and nothing
  here belongs in `EMinorAppCore`
- Complete each task fully before moving to the next

## Testing Strategy

- **unit tests**: none; the change has no logic
- **manual**: a new row in `docs/app-checklist.md` covers the icon (placement, light and dark colour, click does nothing); a separate
  VoiceOver row covers its accessibility

## Solution Overview

- Wrap the `TextField` in an `HStack` with `Image(systemName: "magnifyingglass")` before it
- The icon takes the field's `.title3` font, so it scales with it, and `.secondary` foreground, so it follows the
  appearance
- The icon is decorative: `accessibilityHidden(true)`, since the field already carries the "Search notes" label
- Padding moves from the `TextField` to the `HStack`, so the row keeps its current height and insets
- A click on the icon or in the padding does not focus the field, unlike `NSSearchField`. Accepted: the switcher focuses
  the field whenever it opens, and a tap gesture would break the rule that a click while the tag field is open changes
  nothing

## Technical Details

```swift
HStack(spacing: 8) {
    Image(systemName: "magnifyingglass")
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    TextField(…)
        .textFieldStyle(.plain)
        .focused($isSearchFocused)
        .accessibilityLabel(String(localized: "Search notes"))
}
.font(.title3)
.padding(12)
```

## What Goes Where

- **Implementation Steps**: the view change and the checklist row
- **Post-Completion**: running the checklist row in the built app

## Implementation Steps

### Task 1: Add the icon to the switcher search field

**Files:**

- Modify: `App/SwitcherView.swift`
- Modify: `docs/app-checklist.md`

- [x] wrap `searchField`'s `TextField` in an `HStack` with the decorative `magnifyingglass` image
- [x] move `.font(.title3)` and `.padding(12)` to the `HStack`
- [x] add a Switcher row to `docs/app-checklist.md`: the search field shows a magnifying-glass icon before the
      placeholder, in light and dark appearance, vertically centred with the text
- [x] add a row: a click on the search icon changes nothing
- [x] add a VoiceOver row: skips the search icon and reads the field as "Search notes"
- [x] `swift format lint --strict --recursive Sources Tests App`, `swift build` and `swift test` pass
- [x] `make project` and `xcodebuild -scheme EMinor -configuration Debug build` succeed

### Task 2: [Final] Update documentation

- [x] no README or AGENTS.md change expected; confirm
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at completion)

## Post-Completion

**Manual verification:**

- run the new checklist rows in the built app
