# Share and Export the Open Note

## Overview

- Two new ways to send the note in the editor out of the app:
  - **Share** is a standard toolbar button next to the actions button "…", in the same glass capsule as in Finder. It hands the note's body (Markdown, without frontmatter) as one plain-text item to the system share picker (Messages, Mail, AirDrop, Notes…). It has no action-menu item and no shortcut
  - **Export ▸ Markdown… / PDF…** in the action menu saves a copy through a standard save sheet: the body as a `.md` file, or the Preview rendering as a paginated PDF
- Both read the editor's current text, unsaved edits included, and never write or save the note; a new note without a file works the same
- An export never goes into the notes folder: the save sheet refuses any destination inside it, in both formats ("Choose a folder outside the notes folder."). This keeps exports from overwriting a note's frontmatter or appearing as notes created behind the store's back, and needs no coordinated claim of a name (D27)
- App only. The CLI already prints a body with `eminor note cat`, and the PDF needs AppKit
- Rejected: HTML export and PDF through WebKit (a second renderer whose look drifts from Preview), a Print… item (PDF two clicks deep, `⌘P` is taken), RTF / plain text (low value), an own "last export folder" setting (`NSSavePanel` already remembers it), new exports allowed in the notes folder (needs a coordinated claim-and-replace primitive in `EMinorCore` for a rare case), a Share item in the action menu (the toolbar button is the one place), splitting tall tables into page-sized tables for export (row-height estimates for wrapped cells)

## Context (from discovery)

- Action menu: `Sources/EMinorAppCore/PanelAction.swift` (cases with a non-optional `shortcut`, doc comment "Each has one shortcut"), `Sources/EMinorAppCore/ActionMenu.swift` (`Entry` is `.item` / `.separator` only), `App/ActionMenuController.swift` (`rebuild()` sets `autoenablesItems = false` and the delegate on the top menu; `makeItem` reads `item.action.shortcut`), `App/PanelAction+Text.swift`
- Toolbar: `App/PanelToolbar.swift` (identifiers `.flexibleSpace, actions, .space, magnifier, search`; adjacent standard buttons share one glass shape, D70)
- `App/PanelController.swift`: `perform(_:)`, `isActionMenuOpen`, `hide()` (cancels the menu, dismisses overlays, `orderOut`), `panelResignedKey()` (keeps the panel for an attached sheet), `updateOpacity()` (treats an open menu as key, not a sheet); an `Observations` loop already follows `session.panelTitle`
- `App/NotesPanel.swift`: a `.nonactivatingPanel` in a menu-bar app that is usually inactive
- `EditorSession.shownNotePath` exists (internal): the open note's path while its file exists. `EditorSession.content` is `.note(text:isDirty:)` while a note is shown. `OpenNote.hasText` is `!text.allSatisfy(\.isWhitespace)`
- The notes root is private in `AppController.notesDirectory`, assigned in two places; `PanelController` does not receive it
- The theme: `EditorViewController.theme` (`EditorTheme`) is private; `PreviewTheme(editorTheme:)` builds the preview theme from it
- Rendering: `PreviewRenderer().render(_:)` (`EMinorCore`, `Sendable`) gives a `PreviewDocument`. `PreviewPipeline.renderNow(_:)` must not be used: it drops the live Preview's queued text. `PreviewTextView.make(theme:)` and `show(_:generation:)`; `configure()` sets `textContainerInset = EditorTheme.contentInset`; custom TextKit 2 fragments `CodeBlockLayoutFragment`, `PreviewBlockLayoutFragment`, `ThematicBreakLayoutFragment`; tables as view attachments `PreviewTableAttachment` / `PreviewTableViewProvider` / `PreviewTableView`; task boxes and the image placeholder are SF Symbol attachments from `PreviewTheme.symbolAttachment`
- Names: `NotePath.filenameStem`, `Slug.make(title:createdAt:timeZone:)`, `Slug.collisionKey(_:)` (NFC + lowercase, as APFS compares names), `NoteDocument.title(ofBody:) -> String?`
- Executors: `FolderStore` runs on its own `ThreadExecutor` through `unownedExecutor` (D65)
- Tests: `Tests/EMinorAppCoreTests/ActionMenuTests.swift`, `PanelActionTests.swift` (`shortcutsAreUnique`, `shortcutMapsBackToItsAction`), `EditorSession*Tests.swift`; `makeReadOnly` / `restorePermissions` in `Tests/EMinorAppCoreTests/TestSupport.swift`
- Docs: `docs/spec/app.md` (Action menu, lines ~71–103; toolbar), `docs/decisions.md` (D70 toolbar; next is D71), `docs/architecture.md` (app row), `docs/app-checklist.md` (Action menu, Preview), `README.md` (Features list)

## Development Approach

- **testing approach**: TDD for the `EMinorAppCore` parts: write the failing tests first, then the code
- work on the branch `share-and-export`, rebased onto `main` and merged with `--ff-only` when complete; between Task 5 and Tasks 8–9 the menu shows Export items that do nothing yet, which is accepted on the branch
- complete each task fully before moving to the next; small, focused commits (`feat:`, `test:`, `docs:`)
- **CRITICAL: every task that changes `EMinorAppCore` includes new/updated tests**; `App/` changes are covered by `docs/app-checklist.md` rows, since `App/` has no unit tests
- **CRITICAL: a task that changes behaviour described in `docs/spec/app.md` updates the spec in the same task** (AGENTS.md)
- **CRITICAL: all tests pass before starting the next task**
- **CRITICAL: update this plan file when scope changes during implementation**
- New `EMinorAppCore` files are wrapped in `#if os(macOS)`; their `public` API has `///` contract comments
- Done for each task: `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`; plus `make app` when `App/` changed
- Swift Testing with parameterized tests and hand-written fakes (project convention; the generic testify/moq planning rules do not apply to this Swift repository)
- PDFs can be checked without new tools: render pages to PNG with a throwaway Swift script using PDFKit in the scratchpad (never in the repository), and check text with `PDFDocument.string`

## Testing Strategy

- **unit tests** (`EMinorAppCoreTests`): `PanelAction`, `ActionMenu`, `EditorSession.shownNotePath`, `NoteExport` (exportable rule, suggested names, notes-folder predicate, starting folder), `NoteExporter` (bytes, replacing, refusal inside the notes folder, error mapping, moving a printed file), `PrintPagination` (page breaks)
- **sheets, toolbar, PDF drawing and share picker**: manual checklist; the PDF additionally by rendering its pages in the scratchpad
- no e2e UI test suite exists in this project

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope

## Solution Overview

- `EMinorAppCore` decides: which menu entries exist and when they are enabled, the suggested file name, whether a destination is inside the notes folder, the starting folder, where PDF pages break, and renders and writes the export off the main actor. `App/` draws the toolbar and menu, shows the share picker, the save sheet and the alert, and lays out and prints the PDF
- **Source text** is captured once when an export is chosen, so a reload while the sheet is open does not change what gets exported
- **Writes** go through `NoteExporter`, an actor on its own `ThreadExecutor`: Markdown as `Data(text.utf8)`; PDF by moving the file AppKit printed into the system temporary folder. Destinations are never inside the notes folder, so a plain atomic write is safe
- **PDF** reuses the Preview views offscreen: `NoteExporter` renders the `PreviewDocument`; on the main actor a new `PreviewTextView` with the current preview theme and the light appearance is laid out at the printable width, wrapped in a print view that chooses its own page rects (`PrintPagination`: breaks between layout fragments and between table rows, a hard cut only inside a block taller than a page with no break in it), and printed with `NSPrintOperation(view:printInfo:)` in save mode to a temporary file. AppKit's own pagination cannot be used: it breaks only between lines, and a table is one line, so a table taller than a page silently truncated the PDF in the spike
- **Notes folder**: the save sheet's delegate refuses a destination inside the notes folder while the sheet is still open; the exporter refuses it again, so no caller can bypass the rule
- **Errors**: a failed write shows an `NSAlert` sheet on the panel with a reason from the typed error: no permission, not enough space, or a generic failure. The note is never touched. A cancelled sheet does nothing
- **Folder**: `NSSavePanel` keeps its own last folder; `NoteExport.startingFolder` replaces it when it is inside the notes folder
- **Focus, dimming and hiding** (verified in the spike): sheets on the nonactivating panel take the keyboard without activating the app, the frontmost app stays frontmost, and the panel is key again when a sheet ends; no focus handback is needed. The share picker keeps the panel visible and key; cancelling it keeps the panel; choosing a service that brings another app forward hides the panel under `hideOnDeactivate`, as any app switch does. The panel stays undimmed while a sheet is open. Hiding the panel (hotkey, `eminor panel hide`, `⌘W`) ends an attached sheet as cancelled. A write already confirmed finishes; its failure alert is skipped while the panel is hidden

## Technical Details

- `PanelAction`: new cases `exportMarkdown`, `exportPDF`; `shortcut` becomes `PanelShortcut?` (`nil` for the new cases). `init?(commandKey:)` / `init?(controlKey:)` keep matching only actions that have a shortcut
- `ActionMenu.Entry`: new case `.submenu(Submenu)` where `Submenu` holds `kind: SubmenuKind` (`.export`), `items: [Item]` and `isEnabled` (any item enabled); the App maps `SubmenuKind` to its title
- `ActionMenu.entries(...)` gains `canExport: Bool`. Order: New Note, Open Note…, Note Info, Preview, —, Export ▸ (Markdown…, PDF…), —, Move to Trash, —, Settings…, Hide Panel. Both Export items are enabled when `hasFolder && hasNote && canExport`, independent of the switcher
- `EditorSession.shownNotePath` becomes `public`, with a contract comment: the open note's path while its file exists, `nil` for a new note and for a note deleted elsewhere
- `NoteExport` (`Sources/EMinorAppCore/NoteExport.swift`, an `enum` namespace):
  - `isExportable(_ text: String) -> Bool`: `!text.allSatisfy(\.isWhitespace)`, the same rule as `OpenNote.hasText`
  - `suggestedFileName(notePath: NotePath?, text: String, fileExtension: String, createdAt: Date, timeZone: TimeZone) -> String`: `notePath.filenameStem` plus the extension; without a path, `Slug.make(title: NoteDocument.title(ofBody: text) ?? "", createdAt:timeZone:)` plus the extension. The App passes `Date.now` and `TimeZone.current`
  - `isInsideNotesFolder(_ url: URL, notesRoot: URL) -> Bool`: resolves symlinks of the deepest existing ancestor of `url` and of `notesRoot`, appends the remaining components, and compares path components as a prefix by `Slug.collisionKey` bytes (APFS ignores case and normalisation; a false match on a case-sensitive volume only refuses a differently spelled folder, the safe direction)
  - `startingFolder(remembered: URL?, notesRoot: URL?, documents: URL, home: URL) -> URL?`: `nil` (leave the panel's own folder) when `remembered` is outside the notes folder; otherwise `documents`, or `home` when `documents` is inside the notes folder too
- `PrintPagination` (`Sources/EMinorAppCore/PrintPagination.swift`, pure): `pageRanges(breaks: [CGFloat], contentHeight: CGFloat, pageHeight: CGFloat) -> [Range<CGFloat>]`. `breaks` are allowed break positions (sorted, deduplicated inside); each page ends at the last break that fits, or at `start + pageHeight` when none fits; the last page ends at `contentHeight`; pages never overlap or leave gaps
- `NoteExporter` (`Sources/EMinorAppCore/NoteExporter.swift`, `public actor` on its own `ThreadExecutor` through `unownedExecutor`, as `FolderStore` does):
  - `render(_ text: String) -> PreviewDocument`: `PreviewRenderer().render(text)` on the exporter's thread
  - `write(_ data: Data, to url: URL, notesRoot: URL?) throws(NoteExportError)`: `.insideNotesFolder` when `notesRoot` is set and `url` is inside it; otherwise `data.write(to:options: .atomic)`, which replaces a file the user confirmed in the sheet
  - `moveFile(at source: URL, to url: URL, notesRoot: URL?) throws(NoteExportError)`: the same refusal, then reads `source`, writes it as `write` does, and removes `source` whether or not the write succeeded
- `NoteExportError: Error, Equatable`: `insideNotesFolder`, `noPermission`, `noSpace`, `failed`; an initialiser maps `CocoaError` `.fileWriteNoPermission` / `.fileWriteVolumeReadOnly` → `noPermission`, `.fileWriteOutOfSpace` → `noSpace`, anything else → `failed`. The App owns the texts
- `App/NotePDFExporter.swift` (`@MainActor`): `printPDF(_ document: PreviewDocument, theme: PreviewTheme, to temporaryURL: URL) -> Bool`
  1. `printInfo` from `NSPrintInfo.shared.copy() as? NSPrintInfo`, `jobDisposition = .save`, `jobSavingURL = temporaryURL`, centring off
  2. `PreviewTextView.make(theme:)` with `appearance = NSAppearance(named: .aqua)`, no background, `textContainerInset = .zero` (the print margins are the page margins), frame width = paper width minus left and right margins
  3. `show(document, generation: 0)`, `ensureLayout` for the document range, `sizeToFit()`
  4. collect breaks: the bottom of every text layout fragment, and inside a table attachment the bottom of every row (`PreviewTableView` exposes its row bottoms in its own coordinates)
  5. wrap the text view in `PaginatedPrintView` (`App/PaginatedPrintView.swift`): `knowsPageRange` returns `1...pages.count`, `rectForPage` returns the page rects from `PrintPagination.pageRanges`
  6. `NSPrintOperation(view:printInfo:)` with panels off, run inside `NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance`; `false` when it fails. The temporary file is in `FileManager.default.temporaryDirectory`, on the local disk, so this I/O on the main actor is short and is the only place AppKit allows printing
- Print fixes found in the spike:
  - `PreviewTableAttachment` returns a transparent image for drawing (`image(forBounds:textContainer:characterIndex:)`), so printing does not draw AppKit's generic document icon over the table
  - symbol attachments (task boxes, the image placeholder) print as solid dark shapes because template symbols are not tinted in a print context; for export they are drawn tinted with the theme's colour (a non-template copy of the symbol), leaving the live Preview unchanged
- `EditorViewController.previewTheme: PreviewTheme` exposes the current preview theme for export
- `AppController.notesDirectory` forwards each change to `PanelController` (one `didSet`, so neither assignment is missed)
- Share toolbar item: `NSSharingServicePickerToolbarItem` with identifier `share`, placed right before the actions item with no space between them, so both share one glass capsule; its delegate returns `[text]` from `items(for:)`. AppKit calls `items(for:)` repeatedly during validation, so it only reads the editor's current text and does nothing else. The item's `isEnabled` follows `hasFolder && hasNote && NoteExport.isExportable(text)` from an `Observations` loop over `session.content`. In the spike the two items sat in one capsule but with a large gap between the icons and almost no padding at the capsule's sides; try one `NSToolbarItemGroup` holding both (or the item sizes) until it matches Finder's even spacing, confirmed by the maintainer
- `updateOpacity()` treats the panel as key while `isActionMenuOpen` or `panel.attachedSheet != nil`, and runs again when a sheet ends

## What Goes Where

- **Implementation Steps**: code, tests, spec and checklist updates in this repository
- **Post-Completion**: the manual checklist run and the PDF inspection across paper sizes

## Implementation Steps

### Task 1: Spike the PDF rendering and the panel's sheets (throwaway, not committed)

**Files:**
- Create (temporary): `App/ExportSpike.swift`
- Modify (temporary): `App/PanelController.swift`, `App/EditorViewController.swift`, `App/ActionMenuController.swift`, `App/PanelToolbar.swift`

- [x] wire a temporary trigger that renders the editor's text with `PreviewRenderer`, builds the PDF data as in Technical Details and writes it to a fixed path in the scratchpad
- [x] export a long made-up note with headings, a multi-page code block, quotes, task lists, a table taller than the space left on a page, a rule, images and links
- [x] inspect the PDF: no line cut by a page break, fragment backgrounds and rules drawn, tables drawn (their views exist offscreen without a window) and their split across pages acceptable, margins not doubled by the content inset, dark text on white with the Mac in dark mode, links clickable (nice to have)
  - text, headings, quotes, task lists, links and code highlighting render as in Preview, dark on white in dark mode; code-block backgrounds and the rule draw and break cleanly between lines across pages
  - ⚠️ `NSPrintOperation.pdfOperation(…to: NSMutableData…)` produced a single 6000-pt page; `NSPrintOperation(view:printInfo:)` in save mode to a file paginates
  - ⚠️ a table taller than a page breaks AppKit's pagination: the PDF ended before the table and silently dropped it and everything after it. A table shorter than a page prints (its views exist offscreen without a window). Fixed by own page breaks (maintainer chose this over splitting tables or WebKit)
  - ⚠️ AppKit's generic document icon is drawn over a printed table; the table attachment needs a transparent image for drawing
  - ⚠️ task boxes and the image placeholder print as solid dark shapes (template symbols are not tinted when printing)
  - ⚠️ the content inset adds to the print margins; the export sets the inset to zero
  - an offscreen window around the view did not help (the scroll view kept the frame at the window height)
- [x] after the print operation, confirm the view still has a `textLayoutManager` (no silent switch to TextKit 1): it does
- [x] with another app frontmost and the panel shown by the hotkey: attach an `NSSavePanel` sheet and an `NSAlert` sheet to the panel and show `NSSharingServicePicker` with a Messages compose; confirm each takes typing, the panel stays visible with `hideOnDeactivate`, and where the focus goes after each closes; try with and without activating the app, with the focus handed back as `PanelFocusHandback` does
  - sheets become key and take typing without activating the app; the frontmost app stays frontmost; the panel is key again when the sheet ends. No activation and no handback are needed
  - the share picker keeps the panel visible, key and undimmed; cancelling it keeps the panel (toolbar item); choosing Messages brings Messages forward and the panel hides under `hideOnDeactivate`, which is expected
  - the maintainer moved Share to a toolbar button next to "…" in one capsule, without an action-menu item; the spike's `NSSharingServicePickerToolbarItem` groups with the actions item, but spacing inside the capsule needs work
- [x] check that `NSSharingServicePicker.close()` is available on macOS 26 and closes an open picker: available since macOS 13; the toolbar item does not expose its picker, and hiding the panel with the hotkey while the picker is open behaved cleanly
- [x] record the findings under this task with ⚠️ for each problem, including the chosen activation and handback for Tasks 7–9
- [x] decision gate: if tables or fragments break badly, or sheets cannot take the keyboard on the panel, stop and decide with the maintainer before Task 2: own page breaks between layout fragments and table rows
- [x] discard the spike by restoring and removing only the spike's own files by path, keeping what was learned in this plan

### Task 2: Add the export rules

**Files:**
- Create: `Sources/EMinorAppCore/NoteExport.swift`
- Create: `Tests/EMinorAppCoreTests/NoteExportTests.swift`

- [x] write tests first for `isExportable`: empty, spaces, newlines and tabs only → `false`; any visible character → `true`
- [x] write tests first for `suggestedFileName`: existing file stem with `.md` and `.pdf`; a stem with dots (`v1.2 plan.md` → `v1.2 plan.pdf`); an upper-case `.MD`; a nested path uses only the file name; a new note uses the slug of its title; no title line and a title without letters or numbers use the timestamp slug in the given time zone (`TimeZone(secondsFromGMT:)`); a reserved-name title; byte checks with `expectSameBytes`
- [x] write tests first for `isInsideNotesFolder` inside `withTemporaryRoot`: the root itself, a nested folder and a file not yet existing in either → `true`; a sibling whose name starts with the root's (`Notes Archive` vs `Notes`) → `false`; a trailing slash; a symlinked root; a case difference and an NFD spelling of the root → `true`
- [x] write tests first for `startingFolder`: no remembered folder and one outside the notes folder → `nil`; inside the notes folder → documents; inside, with documents inside the notes folder too → home; no notes root → `nil`
- [x] implement the four functions with `///` contract comments
- [x] run tests - must pass before Task 3

### Task 3: Make the shown note's path public

**Files:**
- Modify: `Sources/EMinorAppCore/EditorSession.swift`
- Create: `Tests/EMinorAppCoreTests/EditorSessionExportTests.swift`

- [x] write tests first: a loaded note gives its path; after a rename elsewhere that the session followed, the new path; a new note without a file and a note deleted elsewhere give `nil`
- [x] make the existing `shownNotePath` `public`, move it to the public API section and replace its comment with a `///` contract comment
- [x] run tests and `make test-strict` - must pass before Task 4

### Task 4: Render, paginate and write exports off the main actor

**Files:**
- Create: `Sources/EMinorAppCore/NoteExporter.swift`
- Create: `Sources/EMinorAppCore/NoteExportError.swift`
- Create: `Sources/EMinorAppCore/PrintPagination.swift`
- Create: `Tests/EMinorAppCoreTests/NoteExporterTests.swift`
- Create: `Tests/EMinorAppCoreTests/PrintPaginationTests.swift`

- [x] write tests first with `withTemporaryRoot` for `write`: the written bytes equal the given data for CRLF, non-NFC and emoji text (`expectSameBytes`); an existing file outside the notes folder is replaced; any destination inside the notes folder throws `insideNotesFolder` and writes nothing; a `nil` notes root never refuses; a read-only directory throws `noPermission` and leaves no other file (`@Test(.enabled(if: getuid() != 0))`, `makeReadOnly` / `restorePermissions`); a missing directory throws `failed`
- [x] write tests first for `moveFile`: the destination gets the source's bytes and the source is removed; inside the notes folder it throws and the source is still removed; a failed write removes the source
- [x] write tests first for the `NoteExportError` mapping: each mapped `CocoaError` code and an unrelated error
- [x] write a test that `render(_:)` returns what `PreviewRenderer().render` returns
- [x] write tests first for `PrintPagination.pageRanges`: content shorter than a page → one page; breaks every 10 with page 25 → pages end at 20, 40, …; a block taller than a page with no breaks inside → hard cuts at page height; unsorted and duplicate breaks; a break exactly at the page end; zero content → no pages; pages cover `0..<contentHeight` without gaps or overlaps
- [x] implement `NoteExporter` on its own `ThreadExecutor`, `NoteExportError` and `PrintPagination`, with `///` contract comments
- [x] run tests and `make test-strict` - must pass before Task 5

### Task 5: Add the Export actions to the action menu

**Files:**
- Modify: `Sources/EMinorAppCore/PanelAction.swift`
- Modify: `Sources/EMinorAppCore/ActionMenu.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`
- Modify: `Tests/EMinorAppCoreTests/ActionMenuTests.swift`
- Modify: `App/ActionMenuController.swift`
- Modify: `App/PanelAction+Text.swift`
- Modify: `App/PanelController.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] write tests first for `PanelAction`: the new cases have no shortcut; `shortcutsAreUnique` runs over `compactMap(\.shortcut)`; `shortcutMapsBackToItsAction` skips actions without a shortcut; no key maps to a new case
- [x] write tests first for `ActionMenu`: entry order with the Export submenu; Export items disabled without a folder, without a note, and when `canExport` is `false`; the submenu's `isEnabled` follows its items; enabled with the switcher open; existing items unchanged
- [x] add the cases, make `shortcut` optional and update `PanelAction`'s doc comment; add `Entry.submenu`, `Submenu`, `SubmenuKind` and `canExport`, and list the new disabled rules in `entries`' doc comment
- [x] in `ActionMenuController`: an empty key equivalent for an action without a shortcut; the "Export" submenu with `autoenablesItems = false`, no delegate (only the top menu tracks open and close), and the parent item enabled from `Submenu.isEnabled`; titles "Export", "Markdown…", "PDF…" in `PanelAction+Text.swift`
- [x] pass `canExport` from `PanelController` with `NoteExport.isExportable` on the editor's text; add the new cases to `perform(_:)` as no-ops until Tasks 8–9
- [x] `app.md` Action menu: the items table with Export ▸ (no shortcut), "Choosing an item does what its shortcut does" limited to items with a shortcut, the disabled rules, and that Export acts on the editor's note even with the switcher open
- [x] checklist rows: the submenu in light and dark; disabled states, including the Export parent
- [x] run tests, lint and `make app` - must pass before Task 6

### Task 6: Keep the panel visible and undimmed under its sheets

**Files:**
- Modify: `App/PanelController.swift`
- Modify: `App/AppController.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] forward `AppController.notesDirectory` to `PanelController` through a `didSet`; own one `NoteExporter` in `PanelController`
- [x] `updateOpacity()` treats an attached sheet as key, and runs again when a sheet ends
- [x] `hide()` ends an attached sheet (save sheet, its nested "Replace?" sheet, the alert) as cancelled before ordering the panel out
- [x] `app.md`: sheets on the panel take the keyboard without activating the app and keep the panel visible and undimmed; hiding ends them as cancelled
- [x] checklist rows: with another app frontmost a sheet takes typing and that app stays frontmost; with inactive opacity below 100 the panel does not dim behind its sheet; the hotkey with a sheet open (including the "Replace?" sheet) cancels it and hides the panel
- [x] run build, lint and `make app` - must pass before Task 7

### Task 7: Add the Share toolbar button

**Files:**
- Modify: `App/PanelToolbar.swift`
- Modify: `App/PanelController.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/decisions.md` (D70's item order)
- Modify: `docs/app-checklist.md`

- [x] add the `share` identifier and an `NSSharingServicePickerToolbarItem` right before the actions item, with no space between them; update the order comment in `PanelToolbar`
- [x] the item's delegate returns `[text]` from `items(for:)`, reading only the editor's current text; enable the item from an `Observations` loop over `session.content` with `NoteExport.isExportable`
- [x] adjust the grouping (one `NSToolbarItemGroup`, or the items' sizes) aiming at Finder's even padding and gap between Share and "…"; record what was chosen here; the maintainer confirms the look after the run (Post-Completion)
  - ➕ chosen: two adjacent toolbar items (Share, then the actions item) with no size tweaks. Not grouped in an `NSToolbarItemGroup`: the group's subitem support for an `NSMenuToolbarItem` is undocumented and unverifiable without seeing the result, and it could break the actions item's `item.menu` click path or `⌘K`; the spike already showed adjacent items share one capsule. The padding and gap are AppKit's; ⚠️ the maintainer confirms the look and, if uneven, tries the group or item sizes in a follow-up
- [x] `app.md`: the toolbar order and the Share button (body without frontmatter, unsaved edits included, nothing saved; accessibility label; disabled rules; picker behaviour with `hideOnDeactivate`); D70: the new order
- [x] checklist rows: Share and "…" in one capsule like Finder in light and dark; Share to Messages, Mail, Notes and AirDrop sends the body without frontmatter, including unsaved edits; the button is disabled with no note or whitespace only; the panel stays visible and undimmed while the picker is open; cancelling keeps the panel and its focus; choosing a service that opens another app hides the panel under `hideOnDeactivate`; the hotkey with the picker open hides the panel cleanly; VoiceOver reads "Share"
- [x] run build, lint and `make app` - must pass before Task 8

### Task 8: Export Markdown through a save sheet

**Files:**
- Modify: `App/PanelController.swift`
- Create: `App/NoteExportError+Text.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] on `exportMarkdown`, capture the text and `shownNotePath`, open `NSSavePanel` as a sheet with the suggested name and the `.md` type; apply `NoteExport.startingFolder` to the panel's folder
- [x] the save panel's delegate (`panel(_:validate:)`) refuses a destination inside the notes folder with "Choose a folder outside the notes folder." and keeps the sheet open
- [x] on confirm, write `Data(text.utf8)` through `NoteExporter`; on failure show the alert sheet with text per `NoteExportError` case via `String(localized:)`, unless the panel was hidden meanwhile
- [x] `app.md`: a "Share and Export" section's Export part (content, suggested names, starting folder, never into the notes folder, errors, a confirmed write finishing after the panel hides)
- [x] checklist rows: suggested name for a saved and a new note; starting folder after a previous export and never inside the notes folder; choosing the notes folder or a subfolder is refused in the sheet; replace outside the notes folder; read-only destination shows the alert and the note is unchanged; cancel does nothing
- [x] run build, lint and `make app` - must pass before Task 9

### Task 9: Export PDF from the Preview rendering

**Files:**
- Create: `App/NotePDFExporter.swift`
- Create: `App/PaginatedPrintView.swift`
- Modify: `App/EditorViewController.swift`
- Modify: `App/PreviewTableAttachment.swift`
- Modify: `App/PreviewTableView.swift` (row bottoms)
- Modify: `App/PreviewTheme.swift` (tinted symbols for export)
- Modify: `App/PanelController.swift`
- Modify: `docs/spec/app.md`
- Modify: `docs/app-checklist.md`

- [x] expose `previewTheme` from `EditorViewController`; give `PreviewTableAttachment` a transparent drawing image; expose row bottoms from `PreviewTableView`; let `PreviewTheme` produce tinted, non-template symbols for export without changing the live Preview
- [x] implement `PaginatedPrintView` and `NotePDFExporter.printPDF(_:theme:to:)` per Technical Details
- [x] on `exportPDF`, open the save sheet with the `.pdf` type and the same delegate and starting folder; on confirm, render through `NoteExporter.render`, print to a temporary file on the main actor, then `NoteExporter.moveFile` to the destination; a failed print shows the generic alert
- [x] verify with a throwaway trigger and a made-up long note (headings, a multi-page code block, a table of 60 rows, a short table, tasks, a quote, a rule, an image, links) printed into the scratchpad: every page rendered to PNG with a throwaway PDFKit script; the text contains the last line after the tall table; no line or table row is cut where a break exists; no document icon over tables; task boxes and the image placeholder in the theme's colours; page margins equal the print margins; then remove the trigger
  - ➕ verified headlessly: a temporary trigger at app start (removed, never committed) printed a made-up note (headings, 130-line code block, 60-row table, short table, tasks, quote, rule, image, link) into the scratchpad: 8 A4 pages, each rendered to PNG with PDFKit and looked at; `PDFDocument.string` contains the last line, row 60 and code line 130. Code and table rows break between lines/rows, nothing is cut, no document icon, rule and backgrounds drawn, dark text on white, margins equal the print margins (plus the text container's 5 pt line-fragment padding)
  - ⚠️ the first tint attempt (a drawing-handler image with `.sourceIn`, then a palette symbol configuration) still printed solid squares: a symbol image loses its alpha in a PDF context; the export draws it into an alpha bitmap instead
  - ⚠️ a table's header row is not repeated on following pages
  - ⚠️ only the print path was exercised headlessly; the save sheet flow around it is left to the checklist rows
- [x] `app.md`: the PDF part (Preview rendering, current font settings, always light, system default paper, pages break between blocks and table rows)
- [x] checklist rows: the PDF matches Preview in font and spacing; dark text on white with the Mac in dark mode; code blocks, quotes, rules and a table taller than a page across page breaks; a note with images and tasks; Preview keeps updating while and after exporting
- [x] run build, lint and `make app` - must pass before Task 10

### Task 10: Record the decision and the architecture

**Files:**
- Modify: `docs/decisions.md`
- Modify: `docs/architecture.md`
- Modify: `README.md`

- [x] `decisions.md`: D71 "Share is a toolbar button that sends the body; Export writes the body or a paginated PDF of the Preview, never into the notes folder", with why (including AppKit's pagination dropping tall tables) and the rejected HTML/WebKit, Print…, own-folder-setting, exports-into-the-notes-folder, Share menu item and table-splitting options
- [x] `architecture.md`: `NotePDFExporter` and `PaginatedPrintView` in the app row, the Share toolbar item in the toolbar description; `NoteExport`, `NoteExporter` and `PrintPagination` in the `EMinorAppCore` description and the concurrency section (its own `ThreadExecutor`)
- [x] `README.md`: a Features bullet for Share and Export (Markdown, PDF)

### Task 11: Verify acceptance criteria

- [x] verify every point in Overview and Technical Details is implemented
  - checked against `git diff main...HEAD`: Share toolbar item, Export submenu, `NoteExport`, `NoteExporter`, `PrintPagination`, `NoteExportError`, notes-folder refusal in the sheet delegate and in the write, starting folder, captured source text, PDF printing with own page breaks, `shownNotePath` public, `notesDirectory` forwarding, opacity with sheets, sheets ended on hide; the Share spacing experiment with a group was rejected and recorded in D71
  - spec (`docs/spec/app.md`), decisions (D70 amendment, D71), architecture and README agree with the code; no spike files or temporary triggers remain; no `!`, `try!`, `as!` in the new code; new comments follow AGENTS.md
  - ➕ fixed `docs/app-checklist.md`: the new Export section had been inserted in the middle of the toolbar rows of the Action menu section, splitting them; it now follows the Action menu section
- [x] verify the edge cases: whitespace-only note, new note without a file, note deleted elsewhere, switcher open, reload while the save sheet is open, hiding during a write
  - whitespace-only: `canExport` is false, so Share and both Export items are disabled (`ActionMenu`, `ShareToolbarItem.setEnabled`)
  - new note without a file: `shownNotePath` is `nil`, the name is the title slug; text comes from `session.content`
  - note deleted elsewhere: `shownNotePath` is `nil`, the editor text is still exported with a slug name
  - switcher open: `canExport` does not depend on the switcher, the text is the editor's note
  - reload while the sheet is open: the text is captured as a value when the item is chosen
  - hiding during a write: `hide()` ends attached sheets as cancelled; a confirmed write finishes; `showFailure` skips the alert when the window is not visible
- [x] run `make check` and `make test-strict`
- [x] list the new checklist rows for the maintainer to run in the installed app; do not run `make install` (it replaces the maintainer's installed app)
  - Panel: three rows (sheet takes typing with another app frontmost; no dimming behind a sheet; the hotkey cancels a sheet including "Replace?")
  - Action menu section, toolbar rows: Share and "…" in one capsule; Share to Messages, Mail, Notes, AirDrop (body without frontmatter, unsaved edits, nothing saved); Share disabled without a note or with whitespace; panel stays visible and undimmed while the picker is open; a service opening another app hides the panel; the hotkey with the picker open; VoiceOver "Share"
  - Action menu section, menu rows: Export submenu without shortcuts in light and dark and a forced appearance; Export disabled without a folder, a note or with whitespace, enabled with the switcher open
  - Export section (all 14 rows): Markdown names and content, starting folder, refusal inside the notes folder, replacing a file, read-only destination, cancel, PDF name and look, dark mode, page breaks of code blocks, quotes and rules, tall tables, tasks and images, margins and paper size, Preview undisturbed, PDF read-only destination
  - also from Post-Completion: PDFs on A4 and US Letter, the Share capsule spacing against Finder

### Task 12: [Final] Finish

- [x] update `AGENTS.md` only if a new convention was established (added one line under App UI on own print pagination and tinted symbols)
- [x] move this plan to `docs/plans/completed/` (moved by the orchestrator at completion)
- [x] leave the merge to the maintainer: rebase `share-and-export` onto `main` and merge with `--ff-only` once approved (branch is ready for the maintainer to rebase onto main and merge with --ff-only)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- run the Action menu, toolbar and Preview checklist rows on light and dark appearance in the installed app (`make install`)
- inspect PDFs on A4 and US Letter default paper (change the default paper in System Settings ▸ Printers)
- confirm the Share capsule spacing against Finder
