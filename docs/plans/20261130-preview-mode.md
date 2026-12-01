# Preview mode

**Depends on:** `docs/plans/20261130-group-markdown-sources.md`. That plan must be done first: the renderer's files go into `Sources/EMinorCore/Markdown/` and its tests into `Tests/EMinorCoreTests/Markdown/`, and the renderer parses through the shared `MarkdownDocumentParser` it extracts.

## Overview

- A read-only Preview mode for the open note in the panel, switched with `⌘E` or the action menu's Preview. Markers are hidden; lists, quotes, code blocks, rules and tables are drawn in the editor's font and colours
- Links open with a plain click; task checkboxes toggle with a click as an undoable edit. Everything else is read-only
- New setting `openNotesIn` (`"preview"` | `"edit"`, default `"preview"`): the mode an existing note with text opens in. New notes, notes with an empty body and `eminor note new --open` always open in Edit
- `note.open` gains an optional `mode`; the CLI gets `note open --edit | --preview`
- Spec: `docs/spec/app.md` "Preview", `settings.md` (`openNotesIn`), `control-protocol.md` (`note.open` `mode`), `cli.md`; decision D56. The spec and D56 are committed before the refactor plan starts (`docs: specify preview mode`)

## Context (from discovery)

- Core markdown (after the refactor): `Sources/EMinorCore/Markdown/` with `MarkdownStyler`, `MarkdownDocumentParser` (parse bytes, nesting limit, large stack), `CodeHighlighter`, `CodeLanguage`, `TaskCheckbox` (`toggle(in:)` → `TextEdit`), `LinkSpan`; `TextOffsets` at the top level
- `EMinorAppCore`:
  - `StylingPipeline` (newest-only styling off the main actor, `styleNow` for loads)
  - `EditorClick` / `ClickEvent` (`⌘` alone opens a link at once; a plain single click on a checkbox is tracked to mouse-up, drags select, double clicks do not toggle), `LinkTarget` (D41); `EditorTextView.swift:26` switches exhaustively over `EditorClick`
  - `EditorSession` (`open`, `open(ref:)`, `openExisting`, `openLastOrNew`, `newNote`, `createNote`, `openLink`; `openStep` returns without a reload when the note is already shown) delivering `NoteReload` (`text`, `revision`, `selection: .keep | .start | .end`)
  - `AppControlHandler` (`.noteOpen(ref)` → `session.open(ref:)`), `PanelAction`, `ActionMenu.entries(...)`, `PanelOverlays`
  - settings: `SettingsController.apply` → `SettingsApplying.applyPanelSettings(PanelSettings)`; setters in `SettingsController+Writes.swift`
- `App/`:
  - `EditorViewController` (366 lines; `bannerStack` with banner and folder notice, `focusTarget` returns the text view, `apply(_:)` replaces the text, clears the undo manager and calls `pipeline.styleNow`, `textGeneration` tags styling deliveries, `textView(_:doCommandBy:)` turns `cancelOperation:` into hiding the panel, `configure(font:size:)`, `setHidesScrollBars`)
  - `EditorTheme.attributes(for: SpanKinds)` maps span kinds to fonts and colours
  - `EditorTextView` (private `toggle(_:)` through `shouldChangeText`/`didChangeText`, `editorUndoManager`), `NotesPanel.performUndoRedo` (→ `firstResponder?.undoManager`), `EditorTheme`
  - `PanelController` (`configure(_ settings:)` at :112, `perform(_:)` switch at :167, `ActionMenu.entries` at :200), `PanelAction+Text.swift` (exhaustive switch), `ActionMenuController`, `AppController.applySettings()`, `Settings/GeneralSettingsView.swift`
- Control and CLI: usage errors are thrown as `CLIError` from `execute` (`NoteMoveCommand:34`, `NoteNewCommand:47`), never from ArgumentParser's `validate()`; `ControlCommand.swift` (`noteOpen(ref:)`, `parse`, `requestLine`), matched in `AppControlHandler.swift:35`, `Tests/EMinorCoreAppleTests/ControlClientTests.swift:97`, `Tests/EMinorCLIKitTests/NoteNewCommandTests.swift:354`; `EMinorCLIKit/Commands/NoteOpenCommand.swift`, `Commands/NoteNewCommand.swift`
- Settings plumbing for a new key follows `hideScrollBars` (`docs/plans/completed/20261130-hide-scroll-bars-setting.md`)
- Constraints: never touch `NSTextView.layoutManager` (TextKit 1 fallback), so no `NSTextTable`; the core is Linux-safe (no `NumberFormatter`, plain `String(n)` for list numbers); no logging of note content; every target treats warnings as errors

## Development Approach

- **testing approach**: Regular (code first, then tests in the same task)
- complete each task fully before moving to the next; one commit per task, refactors separate from behaviour changes
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
- **CRITICAL: all tests must pass before starting next task** - no exceptions; every task leaves `swift build`, `swift test`, the format lint and (when `App/` or a public `EMinorAppCore` API changed) the app build green
- **CRITICAL: update this plan file when scope changes during implementation**
- additive changes only: settings v1, protocol v1 and CLI spec v1 keep their versions

## Testing Strategy

- **unit tests**: Swift Testing. Renderer tests are table-driven (`@Test(arguments:)`), assert display text with `expectSameBytes` and runs and blocks as `(kind, substring)` pairs like the styler tests; a seeded robustness test checks the renderer's invariants on random input
- **app UI**: no e2e suite; `App/` is verified by a new "Preview" section in `docs/app-checklist.md` plus updates to existing sections

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope

## Solution Overview

- **Core renders, the app draws** (D10, D56). `PreviewRenderer` turns a body into a `PreviewDocument`: display text plus neutral structure (style runs, leaf blocks, tables, links, checkboxes, a block source map). It parses through `MarkdownDocumentParser`, highlights with `CodeHighlighter`, and reuses the styler's vocabulary (`SpanKinds`, `StyleRun`, `LinkSpan`), so the app themes both modes with `EditorTheme.attributes(for:)`
- **App core decides.** `NoteOpenMode.resolve(...)` picks the mode when a note is shown; `EditorSession` holds the shown note's mode and delivers it with the text in `NoteReload`, so text and mode arrive in the same main-actor turn and the preview is rendered before it is shown; a mode change without new text arrives through a separate `onModeChange`, so the editor's undo history survives `⌘E`. `PreviewPipeline`, `PreviewPosition` and the existing `EditorClick` handle rendering, position mapping and clicks
- **App draws.** A `PreviewViewController` next to the editor hosts a non-editable TextKit 2 `PreviewTextView`; layout fragments draw code backgrounds, quote bars and rules; tables are text attachments whose view provider lays out a grid
- **Edits go through the editor.** A checkbox click in Preview is applied to the hidden editor text view, so the session edit, autosave and the editor's undo manager behave as for a click in Edit
- **Risk first.** Tables in TextKit 2 through `NSTextAttachmentViewProvider` are unproven in this app, so Task 1 spikes them and waits for the maintainer's sign-off

## Technical Details

- `NoteOpenMode`: `public enum NoteOpenMode: String, Sendable { case edit, preview }` in `EMinorCore`
- `ControlCommand`: `case noteOpen(ref: String, mode: NoteOpenMode? = nil)`; `requestLine` writes `mode` only when set
- `PreviewDocument` (core, `public`, `Sendable`, `Equatable`):
  - `text`: display text. Markers removed, bullets and numbers inserted, `U+FFFC` for each table, checkbox and image symbol. Breaks inside a block (soft breaks, hard breaks, code lines) are `U+2028`; blocks are separated by `\n`, so the app's paragraph spacing gives exactly one gap per block
  - `runs: [StyleRun]` over the display text, flattened with `StyleRuns.flatten`, so nested markup (bold italic in a link in a heading) needs no merging in the app. Existing `SpanKinds` cover headings, strong, emphasis, strikethrough, inline code, code block, the code highlight kinds, link and block quote; one new kind, `secondary`, marks image alt text and symbols if `blockquote` does not fit
  - `blocks: [PreviewBlock]`: leaf blocks only, in order, non-overlapping. Each has a display range, a source range (UTF-16), its container path (quote depth, list depth, list marker width) and a `PreviewBlockKind` (paragraph, heading, code block, thematic break, table index). HTML blocks and the unrenderable fallback are paragraphs
  - `tables: [PreviewTable]`: alignments and rows of cells, each cell a display text with its runs and links
  - `links: [LinkSpan]` over the display text (its doc becomes "the link's UTF-16 range in the text it was found in"); `checkboxes: [PreviewCheckbox]` (display offset, `TaskCheckbox` in source)
  - `plainText(in:)`: copy text for a display range. `U+2028` becomes `\n`, checkboxes `☐`/`☑`, tables tab-separated rows
- Unrenderable bodies (`MarkdownDocumentParser` returns `nil`): a document whose text is the source and which has one paragraph block
- Opening rules: `NoteOpenMode.resolve(setting:isNew:body:requested:current:)` → `requested` if given; `current` when the note is already shown; `.edit` when `isNew` or the body is empty or whitespace; else `setting`
- `NoteReload` gains `mode: NoteOpenMode`. A requested mode for the note already shown, or `⌘E`, calls `EditorSession.onModeChange` (synchronous, `@ObservationIgnored`, like `onReload`) and never sends a `NoteReload`, because `apply(_:)` clears the undo history
- `openNotesIn` travels in `PanelSettings`, which `SettingsController` applies before the first folder switch at launch; the app sets `EditorSession.openNotesIn` from it, so the first note already sees it
- Stale previews are detected by the editor view's `textGeneration`, which every edit, toggle, undo and reload bumps; each `PreviewDocument` delivery carries the generation it was rendered from
- Drawn container depth is capped in the app (indent and quote bars), so a body near the parser's 20,000-level limit stays drawable

## What Goes Where

- **Implementation Steps**: code, tests, spec and docs in this repository
- **Post-Completion**: manual checks on a real Mac

## Implementation Steps

### Task 1: Spike tables and block decorations in TextKit 2

**Files:**
- Scratch only, not committed (a throwaway branch)

- [ ] in a non-editable TextKit 2 `NSTextView` inside the panel, insert a text attachment whose `NSTextAttachmentViewProvider` hosts a grid view; it lays out, resizes with the panel and wraps cell text when narrow
- [ ] `NSTextView.textLayoutManager` stays non-nil (no TextKit 1 fallback) with attachments and a custom `NSTextLayoutFragment` drawing a full-width background
- [ ] decide whether links inside table cells are clickable, and add the answer to `docs/spec/app.md` "Preview"
- [ ] hand the maintainer a short build-and-run checklist: resize the panel, select across the table, VoiceOver into cells, light and dark appearance
- [ ] record the outcome and the maintainer's sign-off here; Task 2 starts only after it. If a piece fails, update D56 and this plan first (fallback for tables: a grid drawn by a layout fragment with tab-stopped cells)

### Task 2: `openNotesIn` setting in the core and the CLI

**Files:**
- Create: `Sources/EMinorCore/NoteOpenMode.swift`
- Modify: `Sources/EMinorCore/SettingKey.swift`, `UserSettings.swift`, `ConfigFile.swift`
- Modify: `Sources/EMinorCLIKit/Settings.swift`, `SettingReport.swift`
- Modify: `Tests/EMinorCoreTests/UserSettingsTests.swift` (`specExample`, `nonDefaultMembers`, `expectSameValues`), `ConfigFileTests.swift` (valid, multi-key and invalid `set` tables), `SettingKeyTests.swift`
- Modify: `Tests/EMinorCLIKitTests/ConfigFixture.swift` (all-keys `fileValues`), `CLIErrorTests.swift` (rules table), `SettingArgumentTests.swift` (key list), `ConfigSetCommandTests.swift`, `ConfigGetCommandTests.swift`, `ConfigListCommandTests.swift`

- [ ] add `NoteOpenMode` and `SettingKey.openNotesIn` (last in `allCases`, so `config list` order matches settings.md)
- [ ] `UserSettings.openNotesIn` (default `.preview`), validation of the two exact spellings, `ConfigFile.set` as a string enum like `appearance`
- [ ] CLI rule text and report value
- [ ] tests: default, both values, invalid values (`"Preview"`, `true`) with a warning naming the key, round trip keeping other keys byte for byte, all-keys fixtures
- [ ] tests: `config set/get/list/unset openNotesIn`, an invalid value fails with `invalid_argument`
- [ ] run tests - must pass before next task

### Task 3: `openNotesIn` in the app's settings pipeline

**Files:**
- Modify: `Sources/EMinorAppCore/PanelSettings.swift`, `SettingsController+Writes.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerTests.swift` (`panel(...)` helper, reload table), `SettingsControllerWriteTests.swift` (`Setter` switches)

- [ ] `PanelSettings.openNotesIn` in the properties, the public memberwise `init` and `init(_ settings:)`
- [ ] `SettingsController.setOpenNotesIn(_:)` with a `///` contract, like the other setters
- [ ] tests: applied at launch before the folder switch, applied on live reload, the setter writes and reports failures
- [ ] app builds (`PanelSettings` init gains a parameter)
- [ ] run tests - must pass before next task

### Task 4: `note.open` `mode` in the control protocol

**Files:**
- Modify: `Sources/EMinorCore/ControlCommand.swift`, `Sources/EMinorAppCore/AppControlHandler.swift` (pattern match only)
- Modify: `Tests/EMinorCoreTests/ControlCommandTests.swift`, `Tests/EMinorCoreAppleTests/ControlClientTests.swift`, `Tests/EMinorCLIKitTests/NoteNewCommandTests.swift` (pattern matches)

- [ ] `case noteOpen(ref: String, mode: NoteOpenMode? = nil)`; `parse` decodes `mode` when present; `requestLine` encodes it only when set
- [ ] an unknown `mode` value or a non-string `mode` gives `invalid_argument`; update the `parse` doc comment
- [ ] update every `case .noteOpen(let ref)` match to two bindings (a tuple match is a warning, and warnings are errors)
- [ ] tests: absent, `"edit"`, `"preview"`, invalid string, wrong type, unknown extra fields still ignored; `requestLine` with and without `mode`, keys sorted
- [ ] run tests - must pass before next task

### Task 5: CLI `note open --edit | --preview` and `note new --open` in Edit

**Files:**
- Modify: `Sources/EMinorCLIKit/Commands/NoteOpenCommand.swift`, `Commands/NoteNewCommand.swift`
- Modify: `Tests/EMinorCLIKitTests/NoteOpenCommandTests.swift`, `NoteNewCommandTests.swift`

- [ ] two `@Flag` booleans `--edit` and `--preview`; both given throws `CLIError` usage from the command's control-command construction (make `AppCommand.controlCommand()` `throws(CLIError)` if needed), like the other usage checks, not from `validate()`; sent as `mode`
- [ ] `note new --open` sends `mode: .edit`
- [ ] tests against the control server fixture: the request carries the right `mode` or none; `--edit --preview` fails as a usage error in text and `--json` output; help output
- [ ] run tests - must pass before next task

### Task 6: `PreviewDocument` and inline rendering

**Files:**
- Create: `Sources/EMinorCore/Markdown/PreviewDocument.swift`, `PreviewBlock.swift`, `PreviewBlockKind.swift`, `PreviewCheckbox.swift`, `PreviewTable.swift`
- Modify: `Sources/EMinorCore/Markdown/SpanKinds.swift` (add `secondary` only if needed), `LinkSpan.swift` (doc wording)
- Create: `Sources/EMinorCore/Markdown/PreviewRenderer.swift`, `PreviewRenderer+Inlines.swift`
- Create: `Tests/EMinorCoreTests/Markdown/PreviewRendererInlineTests.swift`

- [ ] renderer entry point through `MarkdownDocumentParser.withDocument`, with the plain fallback when it returns `nil`
- [ ] paragraphs (soft breaks as `U+2028`), headings (ATX and setext), hard breaks, emphasis, strong, strikethrough, inline code, links, autolinks, reference links (definitions dropped), images (symbol placeholder and alt text), inline HTML as text, escapes and entities
- [ ] `///` doc comments on the public API (contract only)
- [ ] tests: each element's display text, runs and link destinations; footnotes, wiki links and bare URLs stay plain text; CRLF bodies; non-ASCII text and emoji (UTF-16 ranges); a body never contains frontmatter, so none is tested
- [ ] run tests - must pass before next task

### Task 7: Block rendering: lists, tasks, quotes, code, rules

**Files:**
- Create: `Sources/EMinorCore/Markdown/PreviewRenderer+Blocks.swift`
- Create: `Tests/EMinorCoreTests/Markdown/PreviewRendererBlockTests.swift`
- Modify: `Tests/EMinorCoreTests/Markdown/MarkdownParserCharacterizationTests.swift`

- [ ] check what `OrderedList` exposes: the start number from `startIndex`; the `.`/`)` delimiter from the source bytes if the API has none
- [ ] bulleted lists (`•` `◦` `▪` by depth, repeating), numbered lists counting up from the start number with `String(n)` and the written delimiter, nested lists, task items with `PreviewCheckbox` carrying the source `TaskCheckbox`
- [ ] block quotes as container depth on leaf blocks, code blocks with `CodeHighlighter` runs, without fences and with `U+2028` between lines, thematic breaks, HTML blocks as paragraphs
- [ ] block source ranges for every leaf block
- [ ] tests: each block kind, nesting combinations (quote in list, list in quote, code in list), checkbox source ranges toggle the right `[ ]` via `TaskCheckbox.toggle(in:)`
- [ ] characterization tests pinning the parser behaviour the renderer relies on: ordered list start numbers, setext headings, dropped reference definitions
- [ ] run tests - must pass before next task

### Task 8: Tables, copy text and robustness

**Files:**
- Create: `Sources/EMinorCore/Markdown/PreviewRenderer+Tables.swift`
- Create: `Tests/EMinorCoreTests/Markdown/PreviewRendererTableTests.swift`, `PreviewRendererRobustnessTests.swift`, `PreviewDocumentTests.swift`

- [ ] tables: alignments, header row, cells with inline runs and links, one `U+FFFC` per table in the display text
- [ ] `PreviewDocument.plainText(in:)` for copying
- [ ] tests: alignments, empty cells, escaped pipes, inline markup in cells; copy text for ranges spanning checkboxes, tables and `U+2028`
- [ ] robustness: seeded random bodies (`SeededGenerator`); invariants: ranges inside the text, leaf blocks ordered and non-overlapping, source ranges inside the body, no crash; bodies at the nesting limit (reuse `ExtremeBody` from `MarkdownStylerRobustnessTests`) render, and one level more gives the paragraph fallback
- [ ] run tests - must pass before next task

### Task 9: Opening rules and the mode in the session

**Files:**
- Create: `Sources/EMinorAppCore/NoteOpenMode+Resolve.swift`
- Modify: `Sources/EMinorAppCore/NoteReload.swift`, `EditorSession.swift`, `AppControlHandler.swift`
- Create: `Tests/EMinorAppCoreTests/NoteOpenModeResolveTests.swift`
- Modify: `Tests/EMinorAppCoreTests/EditorSessionTests.swift`, `EditorSessionCreateTests.swift`, `EditorSessionLifecycleTests.swift`, `EditorSessionLinkTests.swift`, `AppControlHandlerTests.swift`

- [ ] `resolve(setting:isNew:body:requested:current:)` per the spec rules
- [ ] `EditorSession` holds the shown note's mode and `public var openNotesIn: NoteOpenMode`; `NoteReload` carries the resolved mode; `toggleMode()`; `open(ref:mode:)` used by `AppControlHandler`
- [ ] the note already shown: a requested mode or `⌘E` calls `onModeChange` and never sends a `NoteReload`
- [ ] `PanelController.configure` (or `AppController`'s settings hook) sets `session.openNotesIn` from `PanelSettings`
- [ ] tests: every opening rule (switcher, menu, link, CLI, launch, folder change, `⌘N`, `⌘↵` with a heading body, trash placeholder, empty and whitespace-only bodies), both setting values, a requested mode overriding, reload and same-note open keeping the mode; the launch order gives the first note the configured mode
- [ ] tests for `toggleMode()`: flips the mode and fires `onModeChange` without a reload; does nothing while there is no note (no folder, too large, unreadable, loading); neither saves nor marks the note dirty
- [ ] tests: changing `openNotesIn` leaves the shown note's mode alone; a requested mode whose leave is refused changes nothing
- [ ] app builds (`NoteReload` and `EditorSession` public API changed)
- [ ] run tests - must pass before next task

### Task 10: `PreviewPipeline` and position mapping

**Files:**
- Create: `Sources/EMinorAppCore/PreviewPipeline.swift`, `PreviewPosition.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift` (a gated renderer fake, like the gated styler used by `StylingPipelineTests`)
- Create: `Tests/EMinorAppCoreTests/PreviewPipelineTests.swift`, `PreviewPositionTests.swift`

- [ ] `PreviewPipeline`: `renderNow` for showing and newest-only rendering off the main actor (after a checkbox toggle, undo or reload), modelled on `StylingPipeline` (a copy, not a generic pipeline); each delivery carries the text generation it was rendered from
- [ ] `PreviewPosition`: source offset ↔ display offset of the enclosing leaf block, both ways; a vanished block maps to the nearest block before it
- [ ] tests: newest-only delivery, generation tagging, mapping both ways including after edits
- [ ] run tests - must pass before next task

### Task 11: Preview clicks through `EditorClick`

**Files:**
- Modify: `Sources/EMinorAppCore/EditorClick.swift`
- Create: `Sources/EMinorAppCore/PreviewHit.swift`
- Modify: `App/EditorTextView.swift` (the exhaustive `switch` at :26)
- Modify: `Tests/EMinorAppCoreTests/EditorClickTests.swift`
- Create: `Tests/EMinorAppCoreTests/PreviewHitTests.swift`

- [ ] `EditorClick.mouseDown` gains `opensLinksOnPlainClick: Bool` (default `false`) and a case `.trackLink(LinkSpan)`: with the flag, a plain single click on a link is tracked and opens on mouse-up over the same link; a drag selects. `EditorTextView` handles `.trackLink` as `.passThrough` (the editor never sets the flag)
- [ ] `PreviewHit`: display offset → the `TaskCheckbox` or `LinkSpan` at that place in a `PreviewDocument`, fed into `EditorClick` so tracking, drags and double clicks behave as in Edit
- [ ] stale guard: a toggle is refused when the document's generation differs from the editor view's current `textGeneration`, or the source range no longer holds `[ ]`/`[x]`
- [ ] tests: link and checkbox hits, plain click on a link tracked and opened on mouse-up, drag from a link selects, `⌘`-click unchanged, double click does not toggle, stale generation refused; existing editor click tests unchanged
- [ ] app builds
- [ ] run tests - must pass before next task

### Task 12: `⌘E` and the action menu item

**Files:**
- Modify: `Sources/EMinorAppCore/PanelAction.swift`, `ActionMenu.swift`, `PanelOverlays.swift`
- Modify: `App/PanelAction+Text.swift`, `App/PanelController.swift` (`perform(_:)`, `ActionMenu.entries`)
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`, `ActionMenuTests.swift`, `PanelOverlaysTests.swift`

- [ ] `PanelAction.togglePreview` mapped to `⌘E` (`.command("e")`); menu item after Note Info, checked in Preview, disabled without a note or with the folder message
- [ ] `⌘E` with the switcher or note info open closes it first, then calls `session.toggleMode()`
- [ ] the "Preview" title in `PanelAction+Text.swift`; `PanelController` performs the action
- [ ] tests: shortcut mapping, item order, check state, disabled states, overlay closing
- [ ] app builds (the mode changes in the session; the view follows in Task 14)
- [ ] run tests - must pass before next task

### Task 13: Preview view

**Files:**
- Create: `App/PreviewTextView.swift`, `App/PreviewTheme.swift`, `App/PreviewLayoutManagerDelegate.swift`, `App/CodeBlockLayoutFragment.swift`, `App/QuoteLayoutFragment.swift`, `App/ThematicBreakLayoutFragment.swift`, `App/PreviewTableAttachment.swift`, `App/PreviewTableView.swift`
- Modify: `App/EditorTheme.swift` (share fonts and colours)

- [ ] non-editable, selectable TextKit 2 view; attributes from the document's `StyleRun`s through `EditorTheme.attributes(for:)`, with `PreviewTheme` adding only paragraph spacing for the block gap and hanging indents from the container path; drawn depth capped (indent and quote bars)
- [ ] layout fragments: code block background across the width, quote bars per depth, thematic break line; one class per file plus the layout manager delegate
- [ ] table attachment view provider with a grid (bold header, rule, alignments, wrapping), exposed to accessibility with table, row and cell roles; image and checkbox symbols as SF Symbols with accessibility labels
- [ ] `linkTextAttributes` from the theme; link clicks go through the delegate, never `NSWorkspace` directly; tooltips and the hand cursor
- [ ] `writeSelection(to:types:)` writes `plainText(in:)`, so copy, drags out of the view and Services all get it; typing, paste and cut change nothing and cut writes nothing to the pasteboard
- [ ] `↑`/`↓`, `Space`/`⇧Space`, `Page Up`/`Page Down`, `Home`/`End` map to `scrollLine…`/`scrollPage…`/`scrollToBeginningOfDocument`/`scrollToEndOfDocument`; `cancelOperation:` hides the panel, as the editor's delegate does
- [ ] app builds; checklist rows for rendering in a new "Preview" section of `docs/app-checklist.md`

### Task 14: Mode switching in the panel

**Files:**
- Create: `App/PreviewViewController.swift`
- Modify: `App/EditorViewController.swift`, `App/EditorTextView.swift`, `App/NotesPanel.swift`, `App/PanelController.swift`, `App/AppController.swift`, `App/Settings/GeneralSettingsView.swift`

- [ ] `PreviewViewController` (child of the editor controller, under `bannerStack`, so banners and the folder notice are the same in both modes), created on first use; the editor controller swaps on the mode in `NoteReload` and on mode changes
- [ ] only the shown mode is rendered synchronously on load (`renderNow` or `styleNow`); edits in Edit do not queue preview renders; switching to Preview renders synchronously when the latest document's generation is stale, so the source never flashes
- [ ] keep the top block across switches and reloads; restore the editor's cursor and selection, or place it at the top block for a note that opened in Preview
- [ ] checkbox clicks call a toggle exposed by `EditorTextView`, so the session edit, autosave and `editorUndoManager` follow; `PreviewTextView` returns `editorUndoManager` from `undoManager`, and the preview re-renders after undo and redo; a refused toggle beeps
- [ ] `focusTarget` returns the preview in Preview, so focus comes back to it after overlays close; `hideScrollBars` applies to the preview's scroll view
- [ ] `openNotesIn` pop-up in Settings → General; font, size and appearance changes re-theme the preview without re-rendering
- [ ] app builds; checklist rows for mode rules, switching, clicks, undo across `⌘E`, `Esc` hiding the panel, keyboard scrolling while another app is frontmost, copy and drag-out text, VoiceOver, the settings pop-up

### Task 15: Verify acceptance criteria

- [ ] every rule of `docs/spec/app.md` "Preview" is implemented or listed as a deviation in this plan
- [ ] `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`
- [ ] `xcodegen generate` and `xcodebuild -scheme EMinor -configuration Debug build`

### Task 16: [Final] Update documentation

- [ ] `docs/architecture.md`: `PreviewRenderer` in the core module table, `PreviewPipeline` and the preview data flow next to styling, the built-so-far list
- [ ] `docs/spec/app.md` status line and the `docs/README.md` status column: Preview implemented
- [ ] `docs/app-checklist.md`: update "Shortcuts" (`⌘E`), "Action menu" (Preview item), "Control" (`note open --edit/--preview`, `note new --open` in Edit), "Settings window" (Open notes in), "Scroll bars" (preview)
- [ ] `Tests/AGENTS.md`: renderer tests, the robustness invariants and the gated renderer fake
- [ ] `README.md`: mention Preview and `⌘E`
- [ ] move this plan to `docs/plans/completed/`

## Post-Completion

**Manual verification**
- run the "Preview" section and the updated sections of `docs/app-checklist.md` on a real Mac, in light and dark appearance and with Increase Contrast
- a 1 MiB note with tables and deep lists opens in Preview and switches modes without visible lag
- D49's open point still holds with the new menu item (the action menu takes keys without activating the app)
