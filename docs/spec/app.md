# Mac app — v1

Status: **Draft**. Behaviour of `EMinor.app`.

## App type

- Menu-bar app: `LSUIElement = YES`, no Dock icon, not in the ⌘⇥ app switcher
- Single instance (see [control-protocol.md](control-protocol.md#server-lifecycle))
- Settings and the Settings window are specified in [settings.md](settings.md)

## First launch

1. No `notesDir` in the config → a folder picker opens, preselecting `iCloud Drive/Notes` (created if missing)
2. The choice is written to `~/.config/eminor/config.json`
3. The panel opens with a new empty note

## Panel

- An `NSPanel` that:
  - floats above normal windows (`.floating` level)
  - appears on every Space and over full-screen apps
  - accepts typing without activating the app, so the app you were in stays frontmost
  - stays visible when you click into another app
- Default size 480 × 600 pt, resizable, minimum 320 × 240. Position and size are remembered across launches (UI state, not a setting)
- Appearance follows the `appearance` setting
- With `hideOnDeactivate` on, the panel hides when another app becomes active
- If the notes folder is unreachable, the panel shows a message with a "Choose Notes Folder…" button instead of the editor

## Global hotkey

- Default `⌃⌥N`, configured with the `hotkey` setting (format in [settings.md](settings.md#shortcut-format))
- Toggle behaviour:
  - panel hidden → show and focus
  - panel visible, not focused → focus
  - panel visible and focused → hide
- If the shortcut cannot be registered (taken by another app), the menu shows a warning item and the panel stays reachable from the menu

## Keyboard shortcuts inside the panel

| Shortcut | Action |
|---|---|
| `⌘P` | Open the switcher |
| `⌘N` | New note |
| `⌘⌫` | Move the current note to trash |
| `Esc` | Close the switcher if open, otherwise hide the panel |
| `⌘W` | Hide the panel |
| `⌘,` | Open Settings |
| `⌘Z` / `⇧⌘Z` | Undo / redo (per note, lost when switching notes) |

## Menu bar

- Show Notes (with the hotkey shown)
- New Note
- Five most recently updated notes
- Open Notes Folder in Finder
- Settings… (`⌘,`)
- A warning item when the shortcut could not be registered or `config.json` is invalid
- Quit

## Switcher

- An overlay inside the panel, not a separate window
- A search field with a result list below it, sorted by effective `updated` when the query is empty
- Fuzzy match over title and folder path. Query words starting with `#` filter by tag (all must match); a tag also matches its nested tags, as in `cli.md` (D29)
- Each row shows the title, folder, tags and relative update time
- `↑`/`↓` move, `↵` opens, `⌘↵` creates a new note titled with the query (excluding `#tag` words, which become its tags)
- Tags of the selected note can be edited from the switcher (`⌘T`)

## Editor

- `NSTextView` with TextKit 2. Shows the body only; frontmatter is hidden and restored on save
- Styling comes from `EMinorCore.MarkdownStyler`, which turns the body into style spans. The app maps each span kind to attributes through a theme

| Span kind | Look |
|---|---|
| `heading1`–`heading6` | larger, bold, sizes decreasing by level |
| `strong`, `emphasis`, `strikethrough` | bold, italic, struck through |
| `inlineCode`, `codeBlock` | monospaced, tinted background |
| `blockquote` | secondary colour, indented |
| `listMarker`, `taskMarker` | secondary colour |
| `link` | accent colour; `⌘`-click opens it |
| `thematicBreak` | secondary colour |
| `syntax` | the markdown markers (`#`, `**`, `` ` ``, `>`) dimmed |

- Only attributes change while restyling, never the text, so selection and undo are unaffected
- The whole body is re-parsed after each edit; incremental restyling only if measurements show a need
- Fonts: text in the system monospaced or system proportional font from the `editorFont` setting, code always in system monospaced, base size from the `fontSize` setting

## Notes lifecycle in the editor

- `⌘N` creates a note in memory only. The file is created on the first save with non-empty content, so the app never saves an empty note on purpose. While a file is being created it can briefly appear empty (see [file-format.md](file-format.md#writing-files))
- A note that is still empty when you leave it is discarded, and its file removed if it was created
- The last open note is reopened at launch

## Saving

- Autosave 500 ms after the last keystroke, and immediately on panel hide, note switch, and quit
- Saves go through `FolderStore`; conflicts follow [sync-and-conflicts.md](sync-and-conflicts.md)
- A failed save shows a non-blocking banner in the panel and is retried on the next edit; the text stays in the editor

## Open questions

1. Should note switching keep undo history per note for the session?
2. Should task list checkboxes (`- [ ]`) be clickable?
