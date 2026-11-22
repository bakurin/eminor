# Settings — v1

Status: **Draft**. What can be configured, where it is stored, and how the app and the CLI share it.

## Principles

- **One source of truth.** User settings live in `~/.config/eminor/config.json`, shared by the app and the CLI. The app's Settings window is an editor for this file, not a separate store
- **Scriptable.** Settings can be changed with `eminor config set` or by editing the file; the running app applies changes live
- **Settings vs UI state.** Things the user deliberately chooses are settings (config file). Things the app remembers on its own — panel position and size, last open note — are UI state, kept in the app's `UserDefaults`, never shared and never synced
- **Never lose user input.** An invalid config file is reported, never overwritten

## Storage

| What | Where | Shared with CLI | Synced |
|---|---|---|---|
| User settings | `~/.config/eminor/config.json` | yes | no (can be kept in dotfiles) |
| Launch at login | macOS login items (`SMAppService`) | no | no |
| UI state: panel frame, last open note, first-launch done | app `UserDefaults` (`app.eminor.EMinor`) | no | no |
| Notes | the `notesDir` folder | yes | by iCloud Drive |

- The config path is always `~/.config/eminor/config.json`. `XDG_CONFIG_HOME` is not honoured: apps launched from Finder or at login do not see shell environment variables, so honouring it would make the app and the CLI read different files
- The directory is created with mode `0700` when the file is first written
- Settings are deliberately not stored inside `notesDir`: they are per-Mac (a shortcut or font size that suits one Mac may not suit another), and the notes folder must stay plain notes for other apps and devices

## Format

```json
{
  "version": 1,
  "notesDir": "~/Library/Mobile Documents/com~apple~CloudDocs/Notes",
  "hotkey": "ctrl+opt+n",
  "appearance": "system",
  "fontSize": 14,
  "hideOnDeactivate": false
}
```

- JSON object, UTF-8. Comments are not allowed
- `version` is the settings format version; missing means 1
- Every key is optional; missing keys take their default
- Unknown keys are preserved with their values when the app or the CLI writes the file. Formatting and key order are not preserved: writers produce pretty-printed JSON with sorted keys
- Writes are atomic (temporary file, then rename)

## Settings

| Key | Type | Default | Settings window | Applied |
|---|---|---|---|---|
| `notesDir` | path, `~` expanded | none: first launch asks | General → Notes folder, "Choose…" | immediately: the open note is saved, the new folder is scanned |
| `hotkey` | shortcut string, `""` disables | `"ctrl+opt+n"` | General → Global shortcut (recorder) | immediately |
| `appearance` | `"system"` \| `"light"` \| `"dark"` | `"system"` | Appearance → Theme | immediately, panel only |
| `fontSize` | integer 10–32 | `14` | Appearance → Font size | immediately |
| `hideOnDeactivate` | boolean | `false` | Panel → Hide when switching to another app | immediately |

### Shortcut format

- One or more modifiers joined by `+`, then one key: `ctrl+opt+n`, `cmd+shift+space`
- Modifiers: `ctrl`, `opt`, `cmd`, `shift` (aliases `control`, `option`, `alt`, `command`)
- Keys: `a`–`z`, `0`–`9`, `f1`–`f20`, `space`, `return`, `tab`, `escape`, `up`, `down`, `left`, `right`
- At least one of `ctrl`, `opt`, `cmd` is required, so a shortcut can never swallow plain typing
- Written back in canonical form: lowercase, modifiers in the order `ctrl+opt+shift+cmd`

### Not in the file

- **Launch at login** is shown in Settings → General but stored by macOS (`SMAppService`), which owns that state
- **Fixed in v1, not configurable:** autosave delay, editor colours, the app's socket path

## UI: Settings window

- Standard macOS Settings window (SwiftUI `Settings` scene), opened with `⌘,` from the panel or "Settings…" in the menu bar menu
- Three tabs with an icon toolbar, the native macOS settings layout

```
┌──────────────────────────────────────────────────────┐
│        [⚙ General]   [◐ Appearance]   [▭ Panel]      │
├──────────────────────────────────────────────────────┤
│ General                                              │
│                                                      │
│   Notes folder:  ~/…/iCloud Drive/Notes  [Choose…]   │
│                  [Show in Finder]                    │
│                                                      │
│   Global shortcut:  [ ⌃⌥N ]  [Clear]                 │
│                                                      │
│   [✓] Launch at login                                │
│                                                      │
│   Command-line tool:  installed at ~/.local/bin      │
│                       [Install…]                     │
│                                                      │
│   ──────────────────────────────────────────────     │
│   [Open config file]                                 │
└──────────────────────────────────────────────────────┘

 Appearance                     Panel
   Theme:  (•) System             [ ] Hide when switching
           ( ) Light                  to another app
           ( ) Dark
   Font size:  [ 14 ] [−][+]
```

- When `config.json` is invalid, a yellow banner at the top of every tab explains the problem, with "Open config file", and all controls are disabled
- Values changed from outside (CLI, editor) update in the open window immediately
- The app is activated while the window is open so it can take keyboard focus, and returns to menu-bar-only mode when it closes
- Changes are saved as soon as they are made; there is no Apply button
- "Open config file" button reveals `config.json` in the default editor
- The shortcut recorder accepts only valid shortcuts. If macOS refuses to register a shortcut (another app owns it), the previous shortcut stays active and the recorder shows an error

## Live reload

- The app watches `config.json` and applies changes made by the CLI or an editor without a restart
- Changing `notesDir` saves the open note, rescans, and reopens the last note in the new folder if it exists there, otherwise a new empty note
- Notes are never moved between folders by a settings change

## Invalid configuration

| Problem | App | CLI |
|---|---|---|
| File missing | Defaults; the file is created on the first change | Defaults; commands needing `notesDir` fail with `no_notes_root` |
| Not valid JSON | Keeps the last valid settings (defaults at startup). The menu and the Settings window show a warning. Settings controls are disabled until the file is fixed, so the file is never overwritten | Fails with `config_invalid` (exit 1), unless every needed value comes from flags |
| One key has an invalid value | That key uses its default; other keys apply; a warning names the key. Writes keep the invalid value untouched unless the user changes that setting | Same; a warning on stderr |
| `version` higher than supported | Read-only: settings apply where understood, controls disabled | Warning on stderr |

## CLI

```
eminor config path                 print the config file path
eminor config list                 effective values with their source (default, file, env, flag)
eminor config get <key>
eminor config set <key> <value>    validated with the same rules as the app
eminor config unset <key>          back to the default
```

Environment variables and flags apply to the CLI only, for the current invocation. They are never written to the file and never affect the app:

| Override | Setting |
|---|---|
| `--dir` / `EMINOR_DIR` | `notesDir` |
| `--socket` / `EMINOR_SOCKET` | socket path |

Precedence for the CLI: flag, then environment variable, then config file, then default.

## UI state (not settings)

Stored in the app's `UserDefaults` (`app.eminor.EMinor`):

- panel frame
- last open note id per notes folder
- whether the first-launch flow has completed

Deleting it resets the panel position and nothing else.

## Open questions

1. Default folder for new notes (`newNoteFolder`, for example an `inbox/`), or always the root?
2. When `notesDir` changes, should the app offer to move existing notes to the new folder?
3. Panel transparency setting?
4. Should the editor font family (proportional vs monospaced) be a setting in v1?
