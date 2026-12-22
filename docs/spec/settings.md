# Settings — v2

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
| UI state: panel frame, last open note per notes folder | app `UserDefaults` (`app.eminor.EMinor`) | no | no |
| Notes | the `notesDir` folder | yes | by iCloud Drive |

- The config path is always `~/.config/eminor/config.json`. `XDG_CONFIG_HOME` is not honoured: apps launched from Finder or at login do not see shell environment variables, so honouring it would make the app and the CLI read different files
- Directories are created when the file is first written: `~/.config` with default permissions if missing, then `~/.config/eminor` with mode `0700` if missing. The mode of an existing directory is never changed
- Settings are deliberately not stored inside `notesDir`: they are per-Mac (a shortcut or font size that suits one Mac may not suit another), and the notes folder must stay plain notes for other apps and devices

## Format

```json
{
  "version": 1,
  "notesDir": "~/Library/Mobile Documents/com~apple~CloudDocs/Notes",
  "hotkey": "ctrl+opt+n",
  "appearance": "system",
  "fontSize": 14,
  "textFont": "proportional",
  "codeFont": "monospaced",
  "hideOnDeactivate": false,
  "alwaysOnTop": true,
  "inactiveOpacity": 100,
  "hideScrollBars": true,
  "openNotesIn": "visual",
  "formatBar": false
}
```

- JSON object, UTF-8. Comments are not allowed. An empty or whitespace-only file reads as an empty object
- `version` is the settings format version; missing or `null` means 1, and a write stores `"version": 1` when it is missing or `null`. Any number above 1 (`2`, `2.5`) is a newer version (see [Invalid configuration](#invalid-configuration)). Any other value (`"1"`, `0`, `0.5`, `true`) is invalid: it is treated as 1 with a warning and kept as written
- Every key is optional; a missing key or `null` takes the default, without a warning
- Unknown keys are preserved with their values when the app or the CLI writes the file
- Formatting and key order are not preserved. Writers produce pretty-printed JSON with sorted keys, `/` not escaped, and a trailing newline; the exact whitespace is the writer's choice. Values are rewritten in canonical JSON form: string escapes such as `\u00e9` or `\/` become the plain characters
- Writes are atomic (temporary file, then rename). If `config.json` is a symbolic link (as dotfiles managers create), the write goes to the link's target and the link stays. A dangling link is refused with `io_error` instead of being replaced by a regular file; reading it counts as a missing file
- A change that changes nothing (setting a value it already has, unsetting a missing key) does not write: the file is neither created nor reformatted
- The file is not locked: if the app and the CLI change settings at the same instant, one of the changes can be lost

### Limits of the JSON reader

Recorded rather than worked around:

- Integers outside the 64-bit range are read as floating point and can lose precision, also in unknown keys
- A number outside the floating-point range (`1e400`) anywhere in the file makes the file invalid JSON. A number too small to represent (`-1e-400`) reads as `0`
- A floating-point value with an integral value (`14.0`) is written back as an integer (`14`) when it fits in 64 bits; larger numbers, including integers outside the 64-bit range, are written in exponent form (`99999999999999999999` becomes `1e+20`)
- Duplicate keys, including keys that differ only in Unicode normalisation (NFC and NFD spellings), collapse into one: the first wins and the others are dropped on the next write
- A UTF-8 byte order mark and UTF-16 input are accepted; writes are UTF-8 without a byte order mark. Only a UTF-8 file can be blank: a UTF-16 file with nothing but a byte order mark or whitespace is invalid JSON
- A trailing comma after the last item of an object or array (`[1,]`) is accepted; writes do not keep it

## Settings

| Key | Type | Default | Settings window | Applied |
|---|---|---|---|---|
| `notesDir` | path, `~` expanded | none: first launch asks | General → Notes folder, "Choose…" | immediately: the open note is saved, the new folder is scanned |
| `hotkey` | shortcut string, `""` disables | `"ctrl+opt+n"` | General → Global shortcut (recorder) | immediately |
| `appearance` | `"system"` \| `"light"` \| `"dark"` | `"system"` | Appearance → Theme | immediately, panel only |
| `fontSize` | integer 10–32 | `14` | Appearance → Font size | immediately |
| `textFont` | `"monospaced"` \| `"proportional"` \| font family name | `"proportional"` | Appearance → Text font (pop-up) | immediately |
| `codeFont` | `"monospaced"` \| font family name | `"monospaced"` | Appearance → Code font (pop-up) | immediately |
| `hideOnDeactivate` | boolean | `false` | Panel → Hide when switching to another app (the panel loses focus to another app) | immediately |
| `alwaysOnTop` | boolean | `true` | Panel → Keep the panel above other windows | immediately |
| `inactiveOpacity` | integer percent 20–100 | `100` | Panel → Opacity when inactive (slider, 5% steps) | immediately |
| `hideScrollBars` | boolean | `true` | Panel → Hide scroll bars | immediately |
| `openNotesIn` | `"visual"` \| `"markdown"` | `"visual"` | General → Open notes in (pop-up) | when the next note is opened; the shown note keeps its mode |
| `formatBar` | boolean | `false` | Panel → Show format bar; Format ▸ Show Format Bar in the action menu | immediately |

### Values

- `notesDir`: `~`, a path starting with `~/`, or an absolute path. It is stored as written; `~` is expanded to the home directory when the file is read. `~user/…`, relative paths and `""` are invalid: the app has no meaningful working directory
- `hotkey`: `""` or a valid shortcut (see [Shortcut format](#shortcut-format)). `config set hotkey` stores the canonical form
- `appearance`: exactly the listed spellings, case-sensitive (`"Dark"` is invalid)
- `openNotesIn`: exactly the listed spellings, case-sensitive, and the older names `"preview"` (means `"visual"`) and `"edit"` (means `"markdown"`), which are valid and never warn. The file is not rewritten because of an old name, and writing another key leaves it byte for byte. `config set openNotesIn` accepts all four spellings and always stores the new name, as the Settings window does. It chooses the mode every note opens in, new and empty notes included (see [app.md](app.md#visual-and-markdown-modes), D76)
- `textFont`: the font of all text except code. `"monospaced"` (the system monospaced font), `"proportional"` (the system proportional font), or any other non-empty string, which names a font family (`"JetBrains Mono"`) and is stored as written. The two reserved words match exactly and case-sensitively, so `"Monospaced"` names a family. `""` is invalid
- `codeFont`: the font of code blocks and inline code. `"monospaced"` (the system monospaced font) or any other non-empty string except `"proportional"`, which names a font family and is stored as written. `""` and `"proportional"` are invalid, so code cannot be set to a proportional font; `"Proportional"` names a family
- Font families: a family name matches installed families exactly and case-sensitively: `"menlo"` is not installed under that name even though Menlo is. Neither the app nor the CLI rejects a family that is not installed; the app falls back to the default of that key (`textFont`: the system proportional font, `codeFont`: the system monospaced font), as described in [app.md](app.md#editor) (D81)
- `editorFont` (version 1) is no longer read. In an existing file it is an unknown key: ignored, never warned about and kept byte for byte when another key is written. A file that holds only `editorFont` gives the defaults, and the choice must be made again. The file `version` stays 1; older builds keep reading `editorFont` and keep `textFont` and `codeFont` as unknown keys
- `fontSize`: a JSON number with an integral value in 10–32 (`14.5` is invalid). `config set fontSize` accepts ASCII digits only: `014` is 14, `+14` is invalid
- `hotkey`: macOS 15 and later refuse shortcuts whose only modifiers are Option or Option+Shift; the app shows a warning item for such a shortcut instead of registering it
- `hideOnDeactivate`, `alwaysOnTop`, `hideScrollBars`, `formatBar`: JSON `true` or `false`; `config set` accepts `true` and `false`
- `inactiveOpacity`: a JSON number with an integral value in 20–100 (`55.5` and `19` are invalid). It is an integer percent so the value matches the slider and avoids the JSON reader's floating-point round trip (see [Limits of the JSON reader](#limits-of-the-json-reader)). `config set inactiveOpacity` accepts ASCII digits only: `080` is 80, `+80` is invalid
- A value of another JSON type (`"14"` for `fontSize`) is invalid. Invalid values are handled as described in [Invalid configuration](#invalid-configuration)

### Shortcut format

- One or more modifiers joined by `+`, then exactly one key, last: `ctrl+opt+n`, `cmd+shift+space`
- Parts have no surrounding whitespace: `ctrl + n` is invalid
- Input is case-insensitive for ASCII letters only: `CTRL+OPT+N` is valid, a non-ASCII lookalike such as the Kelvin sign (U+212A) is not
- Modifiers: `ctrl`, `opt`, `cmd`, `shift` (aliases `control`, `option`, `alt`, `command`). Each modifier appears at most once: `ctrl+ctrl+n` and `opt+alt+n` are invalid
- Keys: `a`–`z`, `0`–`9`, `f1`–`f20`, `space`, `return`, `tab`, `escape`, `up`, `down`, `left`, `right`
- At least one of `ctrl`, `opt`, `cmd` is required, so a shortcut can never swallow plain typing
- Written back in canonical form: lowercase, modifiers in the order `ctrl+opt+shift+cmd`

### Not in the file

- **Launch at login** is shown in Settings → General but stored by macOS (`SMAppService`), which owns that state
- **Fixed in v1, not configurable:** autosave delay, editor colours, the app's socket path, the folder for new notes (the root; `eminor note new --folder` places a note elsewhere)

## UI: Settings window

- A native toolbar-tab settings window (an app-owned `NSWindow` hosting one SwiftUI view per tab, D46), opened with `⌘,` from the panel or "Settings…" in the menu bar menu. It shares the panel's window level, which follows `alwaysOnTop`, and opens above the panel, so the panel never covers it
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
│   Open notes in:  [ Visual ▾ ]                       │
│                                                      │
│   ──────────────────────────────────────────────     │
│   [Open config file]                                 │
└──────────────────────────────────────────────────────┘

 Appearance                     Panel
   Theme:  (•) System             [✓] Keep the panel above
           ( ) Light                  other windows
           ( ) Dark                   [ ] Hide the panel when another
   Font size:  [ 14 ] [−][+]              app becomes active
   Text font:  [ System Proportional ▾ ]  [✓] Hide scroll bars
   Code font:  [ System Monospaced ▾ ]
                                      [ ] Show format bar
                                      Opacity when inactive:
                                      20% ───●─── 100%  80%
```

- The "Open notes in" pop-up offers "Visual" and "Markdown"
- "Show format bar" is in step with Format ▸ Show Format Bar in the action menu; it is disabled while the config file cannot be edited
- The Text font pop-up lists "System Proportional" and "System Monospaced", a separator, then every installed font family sorted by name, ignoring case. The Code font pop-up lists "System Monospaced", a separator, then the installed fixed-pitch font families sorted the same way; proportional families other than the system font are not offered for code. Family names are plain text, not drawn in their own font. The lists are read again each time the window opens, so a newly installed font appears without restarting the app (D51, D81)
- A family in `textFont` or `codeFont` that is not installed is listed as "<family> (not installed)" in that pop-up and stays selected; the file is not changed
- An installed family that is not fixed-pitch (set through the CLI, `codeFont` `"Helvetica"`) is listed in the Code font pop-up under its own name and selected when it is the configured value; it is not offered otherwise

- When `config.json` is invalid, unreadable or has a newer `version`, a yellow banner at the top of every tab explains the problem, with "Open config file", and the controls are disabled (launch at login, "Show in Finder" and "Open config file" stay enabled)
- "Open config file" on a missing file creates it with `{"version": 1}` first (a deliberate user action, so writing is allowed), then opens it
- Launch at login: when macOS reports that approval is needed, or registering fails, a caption under the checkbox explains it, with a button that opens Login Items in System Settings
- Installing the command-line tool is not part of this window; it lives in the menu bar menu (Tools ▸ Install Command-Line Tool…, see `cli.md` "Installation")
- Values changed from outside (CLI, editor) update in the open window immediately
- The app is activated while the window is open so it can take keyboard focus. It stays an accessory app throughout: no Dock icon, not in `⌘⇥`. Closing the window returns to the app you came from; a visible panel becomes key again
- Changes are saved as soon as they are made; there is no Apply button
- "Open config file" button reveals `config.json` in the default editor
- The shortcut recorder accepts only valid shortcuts. If macOS refuses to register a shortcut (another app owns it), the previous shortcut stays active and the recorder shows an error
- Recorder rules:
  - Esc alone cancels; every other combination is recorded, `⌘W` and `⌘Q` included
  - A shortcut needs `ctrl`, `opt` or `cmd`
  - The key pressed is the key registered: a key becomes a letter or digit only when registering that shortcut gives the same physical key back, otherwise it is unsupported (this matters on layouts such as French AZERTY)
  - The global hotkey is suspended while recording, so pressing the current shortcut records it instead of toggling the panel
  - Recording ends when the recorder loses focus, the window closes or resigns key, or the app deactivates

## Live reload

- The app watches `config.json` and applies changes made by the CLI or an editor without a restart. Changes are applied 250 ms after the last change to the file, so the transient states of an editor's save (truncated, renamed away, a dangling link) are not acted on
- Only keys whose value in the file changed since the file was last read are applied
- Changing `notesDir` saves the open note, rescans, and reopens the last note in the new folder if it exists there, otherwise a new empty note
- When the open note cannot be saved, the old folder stays open, the panel shows a notice, and the change is retried after the next successful save. `config.json` is never rewritten. Any folder switch clears a pending one
- A folder that cannot be scanned keeps the previous folder open with a notice in the panel and in Settings → General; it is tried again on the next change of `notesDir` or at the next launch
- Removing `notesDir` shows the "Choose Notes Folder…" placeholder; the first-launch picker opens only at launch
- Notes are never moved between folders by a settings change

## Invalid configuration

| Problem | App | CLI |
|---|---|---|
| File missing | Defaults; the file is created on the first change | Defaults; commands needing `notesDir` fail with `no_notes_root` |
| Not valid JSON, or not a JSON object | Keeps the last valid settings (defaults at startup). The menu and the Settings window show a warning. Settings controls are disabled until the file is fixed, so the file is never overwritten | Fails with `config_invalid` (exit 1), unless every needed value comes from flags or environment variables |
| One key has an invalid value | That key uses its default; other keys apply; a warning names the key. Writes keep the invalid value untouched unless the user changes that setting | Same; a warning on stderr |
| `version` higher than supported | Read-only: settings apply where understood, controls disabled | Warning on stderr |
| `version` invalid | Treated as 1; a warning; kept as written | Same; a warning on stderr |
| File exists but cannot be read (a directory at the path, no permission, a symbolic link loop, `~/.config` not a directory) | Same as invalid JSON: last valid settings, a warning, controls disabled | Fails with `io_error` (exit 1), unless every needed value comes from flags or environment variables |

- At launch an unusable file (invalid JSON, not an object, unreadable) means the defaults and no notes folder, so the panel shows "Choose Notes Folder…"
- A newer `version` also makes "Choose Notes Folder…" unavailable, so a folder that could never be saved is not switched to

`config set` and `config unset` never write over a file that is not valid JSON, is not a JSON object, or has a newer `version`: they fail with `config_invalid` and leave the file unchanged. When the file or its directories cannot be written (a directory without write permission, a dangling symbolic link), they fail with `io_error`.

## CLI

```
eminor config path                 print the config file path
eminor config list                 effective values with their source (default, file, env, flag)
eminor config get <key>
eminor config set <key> <value>    validated with the same rules as the app (see Values)
eminor config unset <key>          back to the default
```

`config set` with a value that breaks the rules in [Values](#values) fails with `invalid_argument` (exit 1) and leaves the file unchanged. An unknown key fails with `invalid_argument` listing the valid keys.

| Command | Text output | JSON output |
|---|---|---|
| `config path` | the file path | `{"path"}` |
| `config list` | `<key>  <value>  (<source>)` per setting | an object keyed by setting, each `{"value", "source"}` |
| `config get <key>` | the value | `{"key", "value", "source"}` |
| `config set`, `config unset` | nothing | `{"key", "value", "source"}` |

- `list` prints the settings in the order `notesDir`, `hotkey`, `appearance`, `fontSize`, `hideOnDeactivate`, `textFont`, `codeFont`, `alwaysOnTop`, `inactiveOpacity`, `hideScrollBars`, `openNotesIn`, `formatBar`
- `get` and `list` show the effective value in the form `config set` accepts (`openNotesIn` always as `visual` or `markdown`, whichever spelling the file holds): `notesDir` as an absolute path with `~` expanded and no trailing `/`, `hotkey` in canonical form, the other settings as stored. An unset `notesDir` and a disabled `hotkey` show as an empty value (an empty line for `get`)
- JSON values keep their JSON types: `fontSize` and `inactiveOpacity` are numbers, `hideOnDeactivate`, `alwaysOnTop`, `hideScrollBars` and `formatBar` booleans, `notesDir` a string or `null`, `hotkey` a string (`""` when disabled)
- Sources: `default`, `file`, `env` (`EMINOR_DIR`), `flag` (`--dir`). Only `notesDir` can come from `env` or `flag`. The `config` commands accept `--dir`, so `eminor config get notesDir --dir ~/Work` reports `flag`. Only `list` and `get notesDir` look at `--dir` and `EMINOR_DIR`, so only they reject an invalid one. A key whose value in the file is invalid shows its default, with source `default`
- `set` and `unset` report the value the file holds after the change, with source `file`, or the default with source `default` after an unset; `notesDir` is reported as written (`~/Notes`). `--dir` and `EMINOR_DIR` do not affect what they report
- Warnings about the file (an invalid value, naming the key; an invalid or newer `version`) are printed to stderr as `warning: …`, also with `--json`. `set` and `unset` print the warnings of the file as it is after the change, so an invalid value in another key is still reported
- `config set` and `config unset` fail with `config_invalid` or `io_error` as described in [Invalid configuration](#invalid-configuration)

Environment variables and flags apply to the CLI only, for the current invocation. They are never written to the file and never affect the app:

| Override | Setting |
|---|---|
| `--dir` / `EMINOR_DIR` | `notesDir` |
| `--socket` / `EMINOR_SOCKET` | socket path |

Precedence for the CLI: flag, then environment variable, then config file, then default.

- `--dir` and `EMINOR_DIR` accept a path relative to the current directory as well as the forms allowed for `notesDir`; the file itself keeps rejecting relative paths, because the app has no working directory to resolve them against. `--dir ""` and `~user/…` are invalid; an empty `EMINOR_DIR` counts as unset (see [cli.md](cli.md#configuration))
- The CLI reads the config file only when it needs a value from it. A note command or `config get notesDir` given `--dir` or a non-empty `EMINOR_DIR` does not read it, so an invalid or unreadable file does not stop it; `config path` never reads it

## UI state (not settings)

Stored in the app's `UserDefaults` (`app.eminor.EMinor`):

- panel frame
- last open note per notes folder (its `id`, or its path for a note without one)

Nothing else is kept as UI state: the first-launch flow is decided by whether `notesDir` is set.

Deleting it resets the panel position and nothing else.
