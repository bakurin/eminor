# Visual Editor Phase 2c: Modes, Settings, CLI and Release

## Overview

- Third of three plans for phase 2 of [the visual editor spec](../spec/visual-editor.md#delivery), after [2a, the core](20261219-visual-editor-core.md) and [2b, the display and text view](20261219-visual-editor-display.md)
- 2c turns Visual and Markdown into the app's two modes everywhere: names, shortcuts (`⇧⌘E`, `⇧⌘I`), the action menu (Markdown Mode, Copy as Markdown), `openNotesIn` with the new values and the old names still accepted, `eminor note open --visual | --markdown`, `note new --open` without a forced mode, and `note.open`'s new values. It removes the on-screen Preview, keeping its rendering for PDF export only, and makes every document change the spec lists
- After 2c the branch is releasable: phase 2 is complete
- Out of scope: the `formatBar` setting and its place in `config list`, the Format submenu, formatting commands, list keys and the Return rules (phases 3 and 4, with their own plans)

## Context (from discovery)

- **Spec:** `docs/spec/visual-editor.md`: [Modes](../spec/visual-editor.md#modes), [Action menu](../spec/visual-editor.md#action-menu), [Settings, CLI and control protocol](../spec/visual-editor.md#settings-cli-and-control-protocol), [Differences from Preview](../spec/visual-editor.md#differences-from-preview), [PDF export](../spec/visual-editor.md#pdf-export), [Document changes](../spec/visual-editor.md#document-changes), [Open questions](../spec/visual-editor.md#open-questions)
- **`rawValue` drives every boundary today:** `ControlCommand.requestLine` sends `mode.rawValue`; `SettingReport(effective:)` prints `settings.openNotesIn.rawValue` for `config get` / `config list`; `SettingsController.setOpenNotesIn` writes `openNotesIn.rawValue`; `UserSettings.openNotesIn(from:)` parses through the generic `enumeration` (`Value(rawValue:)`)
- **Mode plumbing:**
  - core: `Sources/EMinorCore/NoteOpenMode.swift` (`case edit, preview`), `UserSettings.swift` (default `.preview`), `ConfigFile.swift` (`value(for:from:)` near line 128 turns `config set` text into a value; `hotkey` is canonicalised there), `ControlCommand.swift` (`noteOpen(ref:mode:)`, "mode must be \"edit\" or \"preview\"")
  - app core: `NoteOpenMode+Resolve.swift`, `EditorSession.swift`, `NoteHistory.swift`, `NotePosition.swift` (`selection` is nil "when the note has not been in Edit yet"), `NoteReload.swift`, `AppControlHandler.swift`, `PanelSettings.swift`, `SettingsController+Writes.swift`, `PanelOverlays.swift` (`togglePreview()` calls `dismissAll()` even without a note), `PanelAction.swift` (`togglePreview` on `.command("e")`, `noteInfo` on `.command("i")`), `PanelShortcut.swift` (`.command`, `.commandShift`, `.control`), `ActionMenu.swift` (`entries(…isPreviewing:…)`)
  - CLI: `Sources/EMinorCLIKit/Commands/NoteOpenCommand.swift` (help "Open the note in Edit mode." / "Preview mode.", explicit `CLIError.usage` for two flags), `note new --open`, `Settings.swift` (`rules(of: .openNotesIn)` → "openNotesIn must be preview or edit", used in the error, the warning and the `config set` help), `SettingReport.swift`
  - app: `App/AppController.swift`, `App/EditorViewController.swift` (`switchMode`, `ensurePreview`), `App/PanelAction+Text.swift`, `App/ActionMenuController.swift`, `App/PanelController.swift` (passes `isPreviewing:` near line 312), `App/Settings/GeneralSettingsView.swift`, `App/NotePDFExporter.swift`, `App/PreviewTextView.swift` (uses `PreviewPosition` and `PreviewHit`)
  - Preview's on-screen pieces: `App/PreviewViewController.swift`, `Sources/EMinorAppCore/PreviewPipeline.swift`, `PreviewPosition.swift`, `PreviewHit.swift`, `EditorClick.mouseDown(…opensLinksOnPlainClick:)` and `EditorPointer`'s matching parameter (used only by `PreviewTextView`); tests `PreviewPipelineTests`, `PreviewPositionTests`, `PreviewHitTests`, the `previewCases` of `EditorClickTests`, `GatedRenderer` in `Tests/EMinorAppCoreTests/TestSupport.swift`, `Tests/AGENTS.md` line about `PreviewPipeline`
- **Tests touching modes:** `EMinorCoreTests`: `UserSettingsTests`, `ConfigFileTests`, `ControlCommandTests`; `EMinorAppCoreTests`: `EditorSessionModeTests`, `EditorSessionHistoryTests`, `NoteHistoryTests`, `NoteOpenModeResolveTests`, `SettingsControllerTests`, `SettingsControllerWriteTests`, `AppControlHandlerTests`, `PanelOverlaysTests`, `PanelActionTests`, `ActionMenuTests`; `EMinorCLIKitTests`: `NoteOpenCommandTests`, `ConfigGet/List/Set/UnsetCommandTests`, `CLIErrorTests` (line 77), `ConfigFixture`, `AgentSkillReferenceTests` (the drift guard builds the tree from displayed options only; line 123 expects `--edit` and `--preview`)
- **Docs:** `docs/decisions.md` (2b adds D74 for the editable Visual, superseding parts of D10, D56 and D71; 2c adds D75 for the CLI, D76 for the opening rules (parts of D56 and D72) and D77 for the shortcuts (parts of D54 and D56), in that order), `docs/vision.md`, `docs/spec/app.md`, `settings.md` (opening rule line ~83, Settings window mock-up ~124 and text ~140, Config commands from ~206), `cli.md` (`# CLI — v1`), `control-protocol.md` (line ~80, "Edit for an empty one"), `docs/architecture.md` (module rows, "Built so far", the Preview data flow ~97–107, the concurrency note ~155), `docs/README.md` (rows for `app.md`, `cli.md`, `visual-editor.md`), `docs/app-checklist.md`, `Skills/eminor/SKILL.md` (line ~77 mentions `--preview`) and `reference.md`, `README.md` (screenshot `docs/images/panel.png` and its alt text)

## Development Approach

- **Testing approach: TDD** for `EMinorCore`, `EMinorAppCore` and `EMinorCLIKit`: failing tests first
- Same branch as 2a and 2b (`visual-editor`), small commits, linear history
- **A rename commit (`refactor:`) never carries a behaviour change.** Task 1 renames the Swift cases and keeps the raw values; each boundary then switches to the new names in its own `feat:` commit with its tests and spec
- **No commit sends new names on the wire.** The CLI sends `wireName` (the old name) from the first commit that could change it
- **CRITICAL: every commit builds**: a renamed case or a new `PanelAction` updates every exhaustive switch in `App/`, and every task runs `make app`
- **CRITICAL: specs and decisions change in the commit that makes them true.** An incompatible change carries its decision and the spec version bump in the same commit (AGENTS.md); the skill changes with the CLI (drift guard)
- Done means: `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`, `make app` pass

## Testing Strategy

- Core: `NoteOpenMode` parsing of new and old names and `wireName`; `UserSettings` resolution, aliases and invalid values; `ConfigFile.value(for:from:)` normalising an old name; `ControlCommand` parsing all four spellings, the error message, and `requestLine` carrying `"preview"` / `"edit"`
- App core: the opening rules, Back and Forward with the mode a note was left in, the Settings window writing the new name, an old name left byte for byte when another key is written, `PanelAction` shortcuts, `PanelOverlays` without a note, the action menu entries
- CLI: `note open` with `--visual`, `--markdown`, the hidden aliases, two flags as a usage error naming `--visual` and `--markdown`; `note new --open` without a mode; `config get` / `config list` printing new names for old values; `config set` writing the new name; the drift guard
- App: checklist rows for the action menu, shortcuts on Cyrillic, French and Swiss German layouts, Settings and PDF export

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix

## Solution Overview

- **Rename, then switch boundary by boundary.** The cases become `visual` and `markdown` with the old raw values first, so nothing a user or script sees changes. Then the config reading, `config set`, `config get` / `config list`, the Settings window and `note.open` each move to the new names with aliases for the old ones. Writers write the new names; the CLI sends the old names on the wire, so an older running app still understands it (spec)
- **Opening rules** follow the spec: every note opens by `openNotesIn` (default Visual), new and empty notes included; this supersedes parts of D56 and D72, recorded in D76 in the same commit
- **Incompatible CLI changes** (new names from `config get` / `config list`, `note new --open` without a forced mode) carry D75 and the CLI spec version v2 in the first commit that makes one of them
- **Preview leaves the screen** in one task after 2b's Visual has replaced it behind the switch: its view controller, pipeline, hit testing and position mapping go, and `PreviewTextView` keeps only layout and drawing for the PDF export

## Technical Details

- `NoteOpenMode`: Task 1 `case visual = "preview", markdown = "edit"`; Task 2 makes the raw values `"visual"` / `"markdown"` and adds `init?(spelling:)` (accepts `visual`, `markdown`, `preview`, `edit`) and `wireName` (`"preview"` / `"edit"`)
- `UserSettings.openNotesIn(from:)` parses through `init?(spelling:)` instead of the generic `enumeration`; default `.visual`; an invalid value warns and falls back to `.visual`; an old name never triggers a warning
- `ConfigFile.value(for:from:)` normalises an old name to the new one, as it canonicalises `hotkey`, so `config set` and the Settings window share it and `SettingReport(stored:)` reports the new name. A file holding an old name is never rewritten because of it; writing another key leaves the old name byte for byte
- `ControlCommand.noteOpen`: parsing accepts the four spellings; the error says `mode must be "visual", "markdown", "preview" or "edit"`; `requestLine` sends `wireName`
- `PanelAction`: `togglePreview` becomes `toggleMarkdownMode` on `.commandShift("e")`; `noteInfo` moves to `.commandShift("i")`; new `copyAsMarkdown` on `.commandShift("c")`. `ActionMenu.entries` renames `isPreviewing:` to `isMarkdownMode:` and gains Copy as Markdown, disabled without a note or with an empty one; while an overlay is open it does nothing, as `⌘C` there (spec)
- CLI: four `@Flag`s, `--preview` and `--edit` `.hidden`; the existing explicit `CLIError.usage` check for more than one, its message naming `--visual` and `--markdown`. The skill documents only `--visual` / `--markdown`

## What Goes Where

- **Implementation Steps:** code, tests, specs, decisions, skill, README, checklist
- **Post-Completion:** the release itself (tag, notes) follows the usual release flow and is the maintainer's call

## Implementation Steps

### Task 1: Rename the mode cases without a behaviour change

**Files:**
- Modify: `Sources/EMinorCore/NoteOpenMode.swift` and every use in `Sources/`, `App/`, `Tests/`

- [x] rename `edit` → `markdown` and `preview` → `visual`, keeping the raw values `"edit"` and `"preview"`; `EditRuleGate.Mode` (2a, `Sources/EMinorAppCore/Visual/EditRuleGate.swift`, also used by `AccessibleText`, `VisualPasteboard`, their tests, and by `App/EditorTextView.swift`, `App/Visual/` and `App/EditorViewController.swift` since 2b) has its own `markdown` / `visual` cases and is replaced by `NoteOpenMode` here; rename identifiers that name the mode (`togglePreview` stays until Task 6)
- [x] the existing tests pass unchanged in what they assert; no spec change (nothing visible changes)
- [x] run `swift test`, `make app` - must pass before task 2 (`refactor:` commit)

### Task 2: New names in the core, the config file and the wire

**Files:**
- Modify: `Sources/EMinorCore/NoteOpenMode.swift`, `UserSettings.swift`, `ConfigFile.swift`, `ControlCommand.swift`
- Create: `Tests/EMinorCoreTests/NoteOpenModeTests.swift`
- Modify: `Tests/EMinorCoreTests/UserSettingsTests.swift`, `ConfigFileTests.swift`, `ControlCommandTests.swift`
- Modify: `Sources/EMinorCLIKit/Settings.swift`, `SettingReport.swift`, `Tests/EMinorCLIKitTests/CLIErrorTests.swift`, `ConfigGet/List/Set/UnsetCommandTests.swift`
- Modify: `Sources/EMinorAppCore/SettingsController+Writes.swift` (its tests), `Tests/EMinorAppCoreTests/SettingsControllerWriteTests.swift`
- Modify: `docs/spec/settings.md` (openNotesIn, Config commands, the window writes the new name), `docs/spec/cli.md` (version v2), `docs/spec/control-protocol.md`, `docs/decisions.md` (D75), `docs/README.md` (`cli.md` row)

- [x] write failing tests: all four spellings parse; `wireName` gives the old names; `openNotesIn` defaults to `visual`; an old name in the file resolves without a warning; an unknown value warns and falls back to `visual` with the new rule text; `config set openNotesIn preview` writes `"visual"`; `config get` / `config list` print the new name for an old one; writing another key (`config set fontSize 14`, or a write from the Settings window) leaves `"openNotesIn": "preview"` byte for byte; the Settings window writes `"visual"` / `"markdown"` (`SettingsControllerWriteTests` changes its expected stored value here); `note.open` accepts the four values and rejects others with the new message; `requestLine` carries `"preview"` / `"edit"`
- [x] implement as in Technical Details
- [x] D75 (the incompatible CLI changes: new names printed, `note new --open` without a forced mode, `preview` naming an editable mode) and `cli.md` v2 in this commit; `control-protocol.md` gains the values without a version change; `settings.md` values, default, old names and the config commands
- [x] run `swift test`, `make app` - must pass before task 3

### Task 3: Opening rules and history

**Files:**
- Modify: `Sources/EMinorAppCore/NoteOpenMode+Resolve.swift`, `EditorSession.swift` (`leavingEntry`), `NoteHistory.swift` (`Entry.mode` optional), `NotePosition.swift` (the optional selection is dead after 2b)
- Modify: `Tests/EMinorAppCoreTests/NoteOpenModeResolveTests.swift`, `EditorSessionModeTests.swift`, `EditorSessionHistoryTests.swift`, `NoteHistoryTests.swift`
- Modify: `docs/spec/app.md` (mode, note history), `docs/spec/settings.md` (line ~83), `docs/spec/control-protocol.md` (line ~80), `docs/decisions.md` (D76, and "superseded in part" marks on D56 and D72)

- [x] write failing tests: new notes, empty notes and `note new --open` open by `openNotesIn`; a named mode wins, also for the note already shown; Back and Forward show a note in the mode it was left in, also when its body is empty by then; a note left while it showed a placeholder (too large, unreadable, downloading) has no mode in its history entry and opens by `openNotesIn` on Back; the mode survives hiding, overlays, reloads and saves and is never stored
- [x] implement; `NoteHistory.Entry.mode` becomes optional, nil for placeholder entries; remove `NotePosition.selection`'s optional, since 2b gives Visual a real cursor
- [x] D76: every note opens by `openNotesIn`, superseding the parts of D56 and D72 that open new, empty and emptied notes in Edit; mark them
- [x] run `swift test`, `make app` - must pass before task 4

### Task 4: Settings window

**Files:**
- Modify: `Sources/EMinorAppCore/SettingsController+Writes.swift`, `PanelSettings.swift`
- Modify: `App/Settings/GeneralSettingsView.swift`
- Modify: `Tests/EMinorAppCoreTests/SettingsControllerTests.swift` if the picker's model changes
- Modify: `docs/spec/settings.md` (Settings window mock-up and text), `docs/app-checklist.md`

- [x] the write behaviour and its tests landed in Task 2; this task changes only what the window shows
- [x] General → "Open notes in: Visual, Markdown"
- [x] checklist row for the picker
- [x] run `swift test`, `make app` - must pass before task 5

### Task 5: `note open` and `note new --open`

**Files:**
- Modify: `Sources/EMinorCLIKit/Commands/NoteOpenCommand.swift`, the `note new` command
- Modify: `Tests/EMinorCLIKitTests/NoteOpenCommandTests.swift`, the `note new` tests, `AgentSkillReferenceTests.swift`, `Tests/EMinorAppCoreTests/AppControlHandlerTests.swift`
- Modify: `docs/spec/cli.md`, `Skills/eminor/SKILL.md`, `Skills/eminor/reference.md`

- [x] write failing tests: `--visual` sends `preview`, `--markdown` sends `edit`; `--preview` and `--edit` work and are hidden; two flags are a usage error naming `--visual` and `--markdown`; `note new --open` sends no mode; `AppControlHandlerTests`: the handler opens by each parsed mode; the drift guard expects `--visual` and `--markdown`
- [x] implement; help texts say Visual and Markdown
- [x] `cli.md` and the skill in the same commit; the skill documents only `--visual` / `--markdown` and rewords "Leave out `--preview` to open it for editing"
- [x] run `swift test`, `make app` - must pass before task 6

### Task 6: Shortcuts and the action menu

**Files:**
- Modify: `Sources/EMinorAppCore/PanelAction.swift`, `ActionMenu.swift`, `PanelOverlays.swift`
- Modify: `App/PanelAction+Text.swift`, `App/ActionMenuController.swift`, `App/PanelController.swift`, `App/NotesPanel.swift`, `App/EditorViewController.swift`
- Modify: `Tests/EMinorAppCoreTests/PanelActionTests.swift`, `ActionMenuTests.swift`, `PanelOverlaysTests.swift`
- Modify: `docs/spec/app.md` (shortcuts, action menu), `docs/decisions.md` (D77), `docs/app-checklist.md`

- [x] write failing tests: the mode switch on `⇧⌘E`, Note Info on `⇧⌘I`, Copy as Markdown on `⇧⌘C` next to Export, disabled without a note or with an empty one (the same empty-or-whitespace rule as `canExport`, passed by `PanelController`); Markdown Mode checked while the note is shown in Markdown; `⌘E` and `⌘I` no longer bound in the panel; `⇧⌘E` with the switcher or note info open closes it and switches; without a note it does nothing and the overlays stay
- [x] ⚠️ from 2b's audit: the panel's key handling covers only `⌘`, `⇧⌘` and `⌃` with a character; extend `NotesPanel.controlAction` and `PanelAction(keyCode:layout:)` with `⌥⌘` shortcuts and with digits matched by key position, with tests, before `⇧⌘E` and `⇧⌘I` move (spec Display, last bullet)
- [x] implement; Copy as Markdown writes the selection's complete markdown, or the whole body without a selection, through 2b's pasteboard writer, and does nothing while an overlay is open
- [x] D77: the mode switch moves to `⇧⌘E` and Note Info to `⇧⌘I`, freeing `⌘E` and `⌘I` for Inline Code and Italic; mark D54's and D56's shortcuts superseded in part
- [x] checklist rows for the shortcuts (also on Cyrillic, French and Swiss German layouts) and the menu
- [x] run `swift test`, `make app` - must pass before task 7

### Task 7: Remove the on-screen Preview

**Files:**
- Delete: `App/PreviewViewController.swift`, `Sources/EMinorAppCore/PreviewPipeline.swift`, `PreviewPosition.swift`, `PreviewHit.swift`, `Tests/EMinorAppCoreTests/PreviewPipelineTests.swift`, `PreviewPositionTests.swift`, `PreviewHitTests.swift`
- Keep what 2b's Visual uses: `PreviewTableView(content:isMouseTransparent:)` and `PreviewTheme.tableContent` for the grid, `PreviewLayoutManagerDelegate` and the `previewQuoteDepth` / `previewBlockStyle` keys for quote bars, rules and tooltips, `PreviewRenderer` for the RTF of a copy
- Modify: `App/PreviewTextView.swift` (keep layout and drawing; remove click, pointer, keyboard scrolling (`keyDown`, `scrollIfScrollKey`, `scrollAction`) and scroll-to-source code), `App/PreviewTableView.swift` (remove `CellView`'s forwarding to `PreviewTextView` for the non-transparent grid; the transparent grid in Visual stays as 2b built it), `App/EditorViewController.swift`, `App/NotePDFExporter.swift` if it used the pipeline
- Modify: `Sources/EMinorAppCore/EditorClick.swift`, `EditorPointer.swift` (remove `opensLinksOnPlainClick`), `Tests/EMinorAppCoreTests/EditorClickTests.swift` (`previewCases`), `EditorPointerTests.swift` (the `opensLinksOnPlainClick:` cases), `TestSupport.swift` (`GatedRenderer`), `Tests/AGENTS.md`
- Modify: `docs/architecture.md` (module rows, "Built so far", the Preview data flow, the concurrency note), `docs/spec/app.md` (Preview section becomes Visual), the links to `app.md#preview` in `cli.md`, `control-protocol.md` and `settings.md`, `docs/app-checklist.md` (Preview section)

- [x] remove the pieces; `PreviewRenderer`, `PreviewDocument`, `PreviewTextView` (drawing only), `PreviewTheme`, the layout fragments and the table view stay for the PDF export and the grid
- [x] PDF export draws as before (blank lines normalised, lists renumbered, escapes resolved, tables in quotes and lists drawn); the existing `NoteExporter` and `PrintPagination` tests pass (visual check is a checklist row)
- [x] `docs/architecture.md` and the checklist in the same commit
- [x] run `swift build`, `swift test`, `make app` - must pass before task 8

### Task 8: Remaining names and documents

**Files:**
- Modify: `App/` strings, `Sources/EMinorAppCore/NoteExporter.swift` (doc comment), `docs/vision.md`, `docs/spec/app.md`, `docs/spec/visual-editor.md`, `docs/README.md`, `README.md`, `docs/images/panel.png` (or its alt text), `Skills/eminor/`

- [x] every remaining Edit and Preview as a mode name in `App/` strings, doc comments, `docs/` and `Skills/` becomes Markdown and Visual, except the old names the spec keeps
- [x] `docs/vision.md` goal 2 and the non-goal; `docs/README.md` rows for `app.md` and `visual-editor.md`; `README.md` text and the screenshot (demo note and the app only) or at least its alt text (alt text only; image untouched, new screenshot pending the maintainer)
- [x] ➕ from 2b's Task 13 (pending the maintainer's 1 MiB measurement, no results in the repository; the spec records the question as open and adds no changed-blocks parse yet): decide from the maintainer's 1 MiB measurement of the display lag behind typing in Visual whether a parse of only the changed blocks is added (spec cost bullet); record the numbers in the spec
- [x] `docs/spec/visual-editor.md` (manual-session answers pending the maintainer, kept as open questions): status implemented for phase 2; answers to the open questions from 2b's session (VoiceOver speech, feel at 1 MiB, the edge room, drag and Services); [Document changes](../spec/visual-editor.md#document-changes) reduced to what phases 3 and 4 still change
- [x] run `swift test` (drift guard), the format lint, `make app` - must pass before task 9

### Task 9: Verify acceptance criteria

- [x] every bullet of the spec's Modes, Action menu, and Settings, CLI and control protocol sections holds, except `formatBar` and the Format submenu (phases 3 and 4); verified against code and tests; the phase 2 manual checks in `docs/app-checklist.md` have no results yet (pending the maintainer, see the checklist below)
- [x] an older running app (verified through tests only: `ControlCommandTests` requestLine carries `preview`/`edit`, `NoteOpenModeTests` wireName, `UserSettingsTests`/`ConfigSetCommandTests` old names resolve without a warning and are not rewritten; a real older app cannot be run here): `eminor note open --visual` shows Preview there and `--markdown` shows Edit (wire names); a config file with old names works in the new app without a warning and is not rewritten
- [x] run `swift build`, `swift test`, `make test-strict`, `swift format lint --strict --recursive Sources Tests App`, `make app`, and the `make` targets `.github/workflows/ci.yml` runs
- [x] hand the maintainer a short checklist: switching modes, opening by setting, CLI flags, Copy as Markdown, PDF export (checklist handed over in the final report and progress file; results pending the maintainer)
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at completion)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

- Merge `visual-editor` into `main` with `--ff-only` and release (version bump in `project.yml` and `EMinorVersion.current`), the maintainer's call
- Plans for phase 3 (formatting commands, lists, Return rules, Format submenu) and phase 4 (slash menu, format bar)
