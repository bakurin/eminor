# EMinorCore: settings and config file

## Overview

- Implements the data side of `docs/spec/settings.md` in `EMinorCore`: reading, validating, editing and writing `~/.config/eminor/config.json`
- The app (Settings window, live reload) and the CLI (`eminor config …`, `notesDir` for data commands) both build on it, so the rules live in one place: per-key validation with warnings, unknown keys and untouched invalid values preserved, an invalid file never overwritten, atomic writes
- Runs in parallel with the `folder-store` branch (`.claude/worktrees/folder-store`). That plan excludes settings and config loading; this plan adds only new source files, so the two branches meet only in docs (`docs/decisions.md`, `README.md`)
- Settings open questions resolved during planning:
  1. No `newNoteFolder` setting: new notes go to the root; `eminor note new --folder` covers scripted placement
  2. Moving notes when `notesDir` changes: not in v1 (moved to "Later" in `docs/vision.md`)
  3. Panel transparency: not in v1 (moved to "Later")
  4. New setting `editorFont`: `"monospaced"` | `"proportional"`, default `"monospaced"`
- Out of scope:
  - `EMinorCLIKit`, the `eminor` executable, swift-argument-parser and the `eminor config` commands: CLI slice. Flag and environment overrides (`--dir`, `EMINOR_DIR`) are CLI-only (D18) and are layered on top of this slice's default/file sources there
  - Settings window, watching `config.json`, applying settings, mapping a shortcut to a key code and registering it, `SMAppService`, UI state in `UserDefaults`: app slice
  - Formatting values for `config get` / `config list` output: CLI slice
  - Warnings for unknown keys (they are preserved for forward compatibility, not reported)

## Context (from discovery)

- Spec: `docs/spec/settings.md` (Storage, Format, Settings, Shortcut format, Invalid configuration, CLI). Decisions D17 (one JSON file, Settings window edits it) and D18 (env and flags are CLI-only) in `docs/decisions.md`
- Architecture lists "config loading" as part of `EMinorCore` (`docs/architecture.md`)
- Existing core patterns: value types, `Sendable`, typed throws with small `Error` enums (`TagError`, `NoteEditError`), `///` docs on public API, Swift Testing with parameterized tests (`Tests/EMinorCoreTests/`)
- No package dependencies needed: Foundation's `JSONDecoder` / `JSONEncoder` work the same on Darwin and Linux (both use swift-foundation)
- Format stays JSON (D17). `UserDefaults` plists were rejected in D17 (invisible to the CLI and Linux, cached by `cfprefsd`); TOML would need a parser dependency and its comments would not survive `config set` anyway
- Parallel branch `folder-store` modifies `Tests/EMinorCoreTests/TestSupport.swift` and adds `NotePath`, `StoreError`, `FileOperations`, `FileAccessCoordinating`, `FolderScanner`, `FileDates`, `NoteSummary`, `NoteIndex`, `LoadedNote`, `FolderStore`. This plan avoids those names and does not touch `TestSupport.swift`

## Development Approach

- **testing approach**: TDD: write the tests for each task from the spec first, watch them fail, then implement
- complete each task fully before moving to the next
- make small, focused changes
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
  - tests are not optional - they are a required part of the checklist
  - write unit tests for new functions/methods
  - write unit tests for modified functions/methods
  - add new test cases for new code paths
  - update existing test cases if behavior changes
  - tests cover both success and error scenarios
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run tests after each change: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests`
- a behaviour change to `docs/spec/` is made in the same change as the code (AGENTS.md)

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as parameterized tests (`@Test(arguments:)`); `@testable import EMinorCore`
- Spec examples (shortcut strings, the example config file, the invalid-configuration table) are used as test cases
- Serialised JSON is asserted with `expectSameBytes`, since key order, indentation, slash escaping and the trailing newline are part of the contract
- File system tests run in a fresh temporary directory that also serves as the injected home directory; never the real `~/.config`. The temporary-directory helper is `private` to `ConfigStoreTests.swift` so it cannot clash with helpers the `folder-store` branch adds to `TestSupport.swift`
- No e2e tests: there is no UI in this slice

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

- **Raw document is the source of truth.** `ConfigFile` holds the parsed top-level object as `[String: JSONValue]`. Nothing typed is stored in it
- **Typed view is derived.** `UserSettings(file:homeDirectory:)` computes every setting from the raw values: valid value → used, source `file`; missing or `null` → default, source `default`; invalid → default, source `default`, plus a `SettingsWarning` naming the key. It never mutates the file
- **Edits touch one key.** `ConfigFile.set(_:to:)` parses a string with the same rules the typed view uses (so the CLI and the app validate identically) and replaces only that key's raw value; `unset(_:)` removes it. Unknown keys and other keys' invalid values stay as they are, which gives "writes keep the invalid value untouched" by construction
- **One place refuses writes.** `ConfigFile` edits are pure in-memory operations; `ConfigStore.update` is the only gate that refuses an invalid file or a newer `version`
- **Serialisation is canonical.** Pretty-printed, sorted keys, `/` not escaped, trailing newline, `"version": 1` added when missing
- **I/O is a thin layer.** `ConfigStore` knows the path (from an injected home directory), loads, and performs read-modify-write updates that refuse to write over an invalid file or a newer format version

## Technical Details

### Module layout (all new files)

```
Sources/EMinorCore/
  JSONValue.swift          Codable/Sendable/Equatable JSON tree: null, bool, integer(Int64), double(Double), string, array, object
  Shortcut.swift           Shortcut, Shortcut.Modifier, Shortcut.Key: parsing and canonical form
  SettingKey.swift         SettingKey (CaseIterable, raw value = JSON key)
  Appearance.swift         Appearance
  EditorFont.swift         EditorFont
  ConfigFile.swift         raw document: parse, version, serialise, set, unset
  ConfigError.swift        ConfigError (file-level), with a stable `code`
  SettingValueError.swift  SettingValueError (per-value), with a stable `code`
  UserSettings.swift       typed view, `~` expansion
  SettingSource.swift      SettingSource
  SettingsWarning.swift    SettingsWarning
  ConfigStore.swift        path, load, update (read-modify-write), directory creation, atomic write
Tests/EMinorCoreTests/
  JSONValueTests.swift  ShortcutTests.swift  SettingKeyTests.swift  AppearanceTests.swift  EditorFontTests.swift
  ConfigFileTests.swift  ConfigErrorTests.swift  SettingValueErrorTests.swift  UserSettingsTests.swift
  ConfigStoreTests.swift
```

`UserSettings` rather than `Settings`: the app imports SwiftUI, whose `Settings` scene would make the name ambiguous.

### Public surface (sketch)

```swift
public enum JSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), integer(Int64), double(Double), string(String)
    case array([JSONValue]), object([String: JSONValue])
}

public struct Shortcut: Hashable, Sendable, CustomStringConvertible {
    public enum Modifier: CaseIterable, Sendable { case control, option, shift, command }   // canonical order
    public enum Key: Hashable, Sendable { case letter(Character), digit(Character), function(Int), space, `return`, tab, escape, up, down, left, right }
    public let modifiers: Set<Modifier>
    public let key: Key
    public init?(parsing text: String)              // nil for any invalid input: no frontend needs the reason
    public var description: String                  // "ctrl+opt+n"
}

public enum SettingKey: String, CaseIterable, Sendable { case notesDirectory = "notesDir", hotkey, appearance, fontSize, hideOnDeactivate, editorFont }
public enum Appearance: String, CaseIterable, Sendable { case system, light, dark }
public enum EditorFont: String, CaseIterable, Sendable { case monospaced, proportional }

public struct ConfigFile: Equatable, Sendable {
    public static let supportedVersion = 1
    public private(set) var values: [String: JSONValue]
    public init()                                   // empty document
    public init(parsing data: Data) throws(ConfigError)
    var isReadOnly: Bool                            // internal, for ConfigStore: `version` is a number > supportedVersion
    public mutating func set(_ key: SettingKey, to text: String) throws(SettingValueError)
    public mutating func unset(_ key: SettingKey)
    public func serialized() -> Data                // JSONEncoder failure → preconditionFailure: NaN/infinity cannot enter `values`
}

public struct UserSettings: Equatable, Sendable {
    public init(file: ConfigFile, homeDirectory: URL)
    public let notesDirectory: URL?                 // nil: not configured
    public let hotkey: Shortcut?                    // nil: disabled
    public let appearance: Appearance
    public let fontSize: Int
    public let hidesOnDeactivate: Bool
    public let editorFont: EditorFont
    public let warnings: [SettingsWarning]          // version warning first, then keys in SettingKey.allCases order
    public let isReadOnly: Bool                     // the only public read-only flag; frontends disable editing on it
    public func source(of key: SettingKey) -> SettingSource   // .default or .file
}

public enum SettingSource: Sendable { case `default`, file }   // CLI adds environment and flag on its side
public enum SettingsWarning: Equatable, Sendable { case invalidValue(SettingKey), invalidVersion, newerVersion }

public enum ConfigError: Error, Equatable, Sendable {
    case invalidJSON, notAnObject, newerVersion, readFailed(URL), writeFailed(URL)
    public var code: String                         // invalidJSON, notAnObject, newerVersion → config_invalid; readFailed, writeFailed → io_error
}
public enum SettingValueError: Error, Equatable, Sendable {
    case invalidValue(SettingKey)                   // frontends describe the rule for the key; the core holds no English text
    public var code: String                         // invalid_argument
}

public struct ConfigStore: Sendable {
    public init(homeDirectory: URL)                 // file: <home>/.config/eminor/config.json
    public let fileURL: URL
    public func load() throws(ConfigError) -> ConfigFile?                    // nil: file missing
    /// Throws `ConfigError` for the file, or the error thrown by `change` (a `SettingValueError` from `set`), unchanged
    @discardableResult public func update(_ change: (inout ConfigFile) throws -> Void) throws -> ConfigFile
}
```

`update` uses untyped `throws` because it can fail with either error type; tests pin that both reach the caller unchanged. The closure is untyped too: Swift does not infer typed throws for closure literals, so a `throws(SettingValueError)` parameter would force every caller to annotate the closure (found in task 7). The exact shapes may change during TDD; error cases and codes may not shrink without updating this plan.

### Value rules

| Key | Valid raw value | `set` text accepted |
|---|---|---|
| `notesDir` | string that is `~`, starts with `~/`, or is an absolute path | same; stored as typed, `~` not expanded in the file |
| `hotkey` | `""` (disabled) or a valid shortcut string | same; stored in canonical form |
| `appearance` | `"system"`, `"light"`, `"dark"` | same, case-sensitive |
| `fontSize` | JSON number with an exact integral value in 10–32 | ASCII digits only (no sign), value 10–32: `014` is 14, `+14` is invalid |
| `hideOnDeactivate` | `true` / `false` | `true` / `false` |
| `editorFont` | `"monospaced"`, `"proportional"` | same, case-sensitive |
| `version` | number; `1` (or `1.0`) supported, above 1 newer, anything else invalid | not settable (not a `SettingKey`) |

- `null` for any setting means the default, without a warning
- `~` expansion: `~` → home, `~/x` → `home.appending(path: "x", directoryHint: .isDirectory)`; `~user` is not supported (invalid). Absolute paths become `URL(filePath:directoryHint: .isDirectory)`. No URL construction may touch the disk (`URL(fileURLWithPath:)` does, and its URLs do not compare equal to directory-hinted ones). Relative paths are invalid because the app has no meaningful working directory
- `version`: missing or `null` → 1, and a write stores `1`; an invalid `version` stays as written; any number > 1 (integral or not: `2`, `2.5`, `1e20`) → warning `newerVersion`, `isReadOnly`, settings still applied where understood; anything else (`"1"`, `0`, `0.5`, `true`) → warning `invalidVersion`, treated as 1

### Shortcut rules (spec plus clarifications)

- Parts separated by `+`, no surrounding whitespace; input case-insensitive for ASCII only (Unicode lowercasing would turn the Kelvin sign `K` into `k`); at least one of ctrl/opt/cmd; exactly one key, last; aliases `control`, `option`, `alt`, `command`
- A repeated modifier (`ctrl+ctrl+n`, `opt+alt+n`) is invalid
- Keys: `a`–`z`, `0`–`9`, `f1`–`f20`, `space`, `return`, `tab`, `escape`, `up`, `down`, `left`, `right`
- Canonical form: lowercase, modifiers `ctrl+opt+shift+cmd`, then the key
- Any violation makes `init?(parsing:)` return `nil`; `ConfigFile.set` reports it as `invalidValue(.hotkey)`, and the app's recorder builds shortcuts from key events, so no caller needs the reason

### Parsing and writing the file

- Empty or whitespace-only file → empty document (`touch config.json` must not lock the Settings window). Otherwise decode one `JSONValue`: any decode error → `invalidJSON` (do not classify by `DecodingError` case: a top-level `1e400` is a `typeMismatch`); a non-object value → `notAnObject`
- `JSONValue` decoding order: null, bool, Int64, Double, string, array, object, so `true` stays a bool and `14` stays an integer. Integers outside Int64 decode as Double and can lose precision in unknown keys; this is recorded in the spec, not worked around
- Known limits of Foundation's JSON, recorded in the spec rather than solved with a custom parser:
  - a number outside the Double range (`1e400`) anywhere in the file makes it `invalidJSON`
  - duplicate keys and keys that are canonically equivalent (NFC vs NFD spelling) collapse into one; the first wins and the others are dropped on the next write
  - `JSONEncoder` writes an integral double (`14.0`) as `14`, so it reads back as an integer; an underflowing number (`-1e-400`) reads as `0`
  - a UTF-8 byte order mark (and UTF-16 input) is accepted and not written back
  - a trailing comma after the last item of an object or array is accepted and not written back (found in task 4)
- Serialisation: `JSONEncoder` with `.prettyPrinted`, `.sortedKeys`, `.withoutEscapingSlashes`, plus a trailing `\n`; `"version": 1` inserted when missing. The exact whitespace (`"key" : value`, empty containers) is the writer's choice; the spec says so instead of promising a layout. String escapes from the input (`é`, `\/`) are rewritten in canonical form

### `ConfigStore` I/O

- `load()`: missing file → `nil`; unreadable → `readFailed`; then `ConfigFile(parsing:)`
- `update(_:)`: load (missing → empty document) → refuse with `ConfigError.invalidJSON` / `.notAnObject` as-is, or `newerVersion` when read-only → apply the change → refuse with `newerVersion` if the change produced a newer `version` → if the serialised document is byte for byte the one loaded, stop without writing (document equality would treat NFC and NFD spellings as equal and drop a value typed in the other form) → write. Returns the resulting document. Nothing is created on disk before the change succeeds, and a change that changes nothing never creates or reformats the file (a hand-formatted, dotfiles-managed file stays as it is; the spec creates the file "on the first change")
- Directory: create `<home>/.config` with default permissions if missing, then `<home>/.config/eminor` with mode `0700` if missing. An existing directory's mode is never changed (creating both with intermediate directories at once would make `~/.config` 0700 too). A "file exists" failure from a concurrent creator counts as success
- Write: if `config.json` is a symbolic link (dotfiles managers such as stow, often with a relative target like `../../dotfiles/…`), write to its resolved target so the link survives; then `Data.write(to:options: .atomic)`. A dangling link (target missing, e.g. dotfiles not cloned yet) is refused with `writeFailed` instead of being replaced by a regular file; `load()` treats it as a missing file. Detecting a dangling link needs an `lstat`-style check (the link exists) plus one that follows it (its target does not): `resolvingSymlinksInPath()` returns the link's own path for it. A link with an existing target is written to `resolvingSymlinksInPath()`, which follows a chain of absolute or relative links; a loop or an over-long chain already fails `load()` with `readFailed`. The temporary file lives next to the target, which is fine: the config directory is not inside a notes root
- No locking between processes: a read-modify-write lost update between the app and the CLI changing settings in the same instant is accepted

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): Swift code, tests and spec/doc updates in this repository
- **Post-Completion** (no checkboxes): Linux build check, follow-ups for the CLI and app slices

## Implementation Steps

### Task 1: Update the settings spec with the resolved questions and clarifications

**Files:**
- Modify: `docs/spec/settings.md`
- Modify: `docs/decisions.md`
- Modify: `docs/vision.md`

- [x] `settings.md` Format example and Settings table: add `editorFont` (`"monospaced"` | `"proportional"`, default `"monospaced"`, Appearance → Font, applied immediately); add a Font row to the Appearance tab sketch
- [x] `settings.md`: add the value rules from Technical Details (`null` = default; `notesDir` must be `~`, `~/…` or absolute, `~user` is invalid; `appearance` and `editorFont` are case-sensitive; `fontSize` integral number, `config set` digits only; `config set hotkey` stores the canonical form; empty file = empty object; `version` added on write when missing, any number above 1 is newer, other invalid values treated as 1 and kept as written; a symlinked `config.json` is written through to its target, a dangling one is refused; a change that changes nothing does not write; concurrent changes from the app and the CLI can lose one of them)
- [x] `settings.md` Invalid configuration: `config set` / `config unset` refuse to write when the file is invalid or has a newer version, failing with `config_invalid`
- [x] `settings.md` Format: say exact whitespace is the writer's choice and values are rewritten in canonical JSON form; record the Foundation JSON limits from Technical Details (precision beyond Int64, `1e400` → invalid, underflow → 0, duplicate and canonically equivalent keys collapse, BOM dropped)
- [x] `settings.md` Shortcut format: input is case-insensitive for ASCII only, parts have no surrounding whitespace, a repeated modifier is invalid
- [x] `settings.md`: remove the Open questions section (all four resolved); `vision.md` "Later": add moving notes on a `notesDir` change and panel transparency; point the configuration link in `docs/architecture.md` at `spec/settings.md`
- [x] `decisions.md`: append D26 "Settings v1 scope" (no new-note folder, no transparency, no note moving, `editorFont` added) with rationale. D25 is taken on the `folder-store` branch
- [x] no tests in this task (docs only); `swift build` and `swift test` still pass

### Task 2: Add JSONValue

**Files:**
- Create: `Sources/EMinorCore/JSONValue.swift`
- Create: `Tests/EMinorCoreTests/JSONValueTests.swift`

- [x] write tests: each case decodes from its JSON literal (`null`, `true`, `14`, `14.5`, `"x"`, arrays, nested objects); `true` is a bool not an integer; `14` is an integer; an integer beyond Int64 decodes as Double; `1e400` fails to decode
- [x] write tests: encode → decode round trip for every case, including nested and empty containers (doubles non-integral); `.double(14.0)` encodes as `14` and reads back as `.integer(14)`
- [x] implement `JSONValue` with `Codable` via a single-value container in the decoding order above
- [x] run tests - must pass before task 3

### Task 3: Add Shortcut parsing and canonical form

**Files:**
- Create: `Sources/EMinorCore/Shortcut.swift`
- Create: `Tests/EMinorCoreTests/ShortcutTests.swift`

- [x] write parameterized tests for valid input → canonical form: spec examples (`ctrl+opt+n`, `cmd+shift+space`), aliases (`control+option+n`, `alt+command+k`), uppercase input, reordered modifiers, every named key, `f1` and `f20`, digits
- [x] write parameterized tests for invalid input → `nil`: `""`, `n`, `shift+n` (no required modifier), `ctrl+` and `ctrl+opt` (missing key), `ctrl+n+opt` (key not last), `ctrl+a+b` (two keys), `ctrl++n` (empty part), `ctrl+ctrl+n`, `opt+alt+n`, `ctrl+f21`, `ctrl+f0`, `ctrl+é`, `ctrl + n`, `ctrl+\u{212A}` (Kelvin sign)
- [x] implement `Shortcut`, `Shortcut.Modifier`, `Shortcut.Key`, `init?(parsing:)` and `description`
- [x] run tests - must pass before task 4

### Task 4: Add ConfigFile parsing and serialisation

**Files:**
- Create: `Sources/EMinorCore/SettingKey.swift`
- Create: `Sources/EMinorCore/ConfigError.swift`
- Create: `Sources/EMinorCore/ConfigFile.swift`
- Create: `Tests/EMinorCoreTests/ConfigFileTests.swift`
- Create: `Tests/EMinorCoreTests/ConfigErrorTests.swift`
- Create: `Tests/EMinorCoreTests/SettingKeyTests.swift` (test files mirror source files)

- [x] write tests for parsing: the spec example file; empty and whitespace-only data → empty document; invalid JSON → `invalidJSON`; `[]`, `"x"`, `1` → `notAnObject`
- [x] write tests for `isReadOnly`: missing, `null`, `1`, `"1"`, `0`, `0.5`, `true` → false; `2`, `2.5`, `1e20` → true
- [x] write a test that `SettingKey` raw values are exactly the spec's keys (`notesDir`, `hotkey`, `appearance`, `fontSize`, `hideOnDeactivate`, `editorFont`), and that `Appearance` / `EditorFont` raw values match the spec spellings
- [x] write tests for serialisation with `expectSameBytes`: sorted keys, pretty printing as produced by `JSONEncoder`, `/` and `~` not escaped, trailing newline, `version` added when missing or `null`, kept when present (including an invalid `"1"`); unknown keys (scalars, arrays, nested objects) survive parse → serialise → parse; duplicate keys keep the first value
- [x] write tests for parsing failures: a top-level `1e400` → `invalidJSON` (not `notAnObject`); an unknown key holding `1e400` → `invalidJSON`
- [x] write parameterized tests for `ConfigError.code`: `invalidJSON`, `notAnObject`, `newerVersion` → `config_invalid`; `readFailed`, `writeFailed` → `io_error`
- [x] implement `SettingKey`, `Appearance`, `EditorFont`, `ConfigError`, and `ConfigFile` parsing, `version`, `isReadOnly`, `serialized()`
- [x] run tests - must pass before task 5

### Task 5: Add the UserSettings typed view

**Files:**
- Create: `Sources/EMinorCore/UserSettings.swift`
- Create: `Tests/EMinorCoreTests/UserSettingsTests.swift`

- [x] write tests: empty document → all defaults (`notesDirectory` nil, hotkey `ctrl+opt+n`, `system`, 14, false, `monospaced`), every source `.default`, no warnings
- [x] write tests: the spec example file → expected values, sources `.file`; `hotkey: ""` → `nil` with source `.file`; `null` → default without a warning
- [x] write parameterized tests for invalid values per key (wrong type, out of range `9`/`33`, `14.5`, unknown enum spelling `"Dark"`, relative `notesDir`, `~user/x`, empty `notesDir`, invalid shortcut) → default value, source `.default`, warning `invalidValue(key)`, other keys unaffected
- [x] write tests for `~` expansion against an injected home (`~`, `~/Notes`, absolute path unchanged), comparing with URLs built the same way (`directoryHint: .isDirectory`), never via `URL(fileURLWithPath:)` and for version warnings (`invalidVersion`, `newerVersion` with `isReadOnly`)
- [x] write a test for warning order: a version warning plus several invalid keys → version first, then keys in `SettingKey.allCases` order
- [x] implement `UserSettings`, `SettingSource`, `SettingsWarning`
- [x] run tests - must pass before task 6

### Task 6: Add ConfigFile edits

**Files:**
- Modify: `Sources/EMinorCore/ConfigFile.swift`
- Modify: `Sources/EMinorCore/ConfigError.swift`
- Modify: `Tests/EMinorCoreTests/ConfigFileTests.swift`
- Modify: `Tests/EMinorCoreTests/ConfigErrorTests.swift`
- Modify: `Sources/EMinorCore/UserSettings.swift` (➕ `isValid(_:for:)`, the shared per-key check)

- [x] write parameterized tests for `set(_:to:)` success per key: stored raw value and resulting `UserSettings` value (hotkey stored canonical, `fontSize` stored as integer, booleans as bools, `notesDir` stored unexpanded)
- [x] write parameterized tests for `set(_:to:)` failures → `SettingValueError.invalidValue(key)`, document unchanged; include `fontSize` `+14`, `""` and `99999999999999999999` (invalid, no trap); `fontSize` `014` and `hotkey` `""` are success cases (stored as `14` and `""`)
- [x] write tests: setting one key keeps another key's invalid value and unknown keys in the serialised output, identical to serialising the document before the edit apart from the changed key; `unset` removes the key and the view falls back to the default; `unset` of a missing key is a no-op
- [x] write a test that `SettingValueError` maps to `invalid_argument`
- [x] implement `set(_:to:)`, `unset(_:)` and `SettingValueError`, sharing the per-key validation with `UserSettings` so the two cannot diverge
- [x] run tests - must pass before task 7

### Task 7: Add ConfigStore load and update

**Files:**
- Create: `Sources/EMinorCore/ConfigStore.swift`
- Create: `Tests/EMinorCoreTests/ConfigStoreTests.swift`

- [x] write tests (temporary home): `fileURL` is `<home>/.config/eminor/config.json`; `load()` of a missing file → `nil`; of a valid file → document; of invalid JSON → `invalidJSON`; of a directory at the file path → `readFailed`
- [x] write tests for `update`: missing file and directories → created, `eminor` directory mode `0700`, an existing `~/.config` and an existing `eminor` directory keep their modes; written bytes equal `serialized()`; a second update keeps the first's values
- [x] write tests for no-op updates: `unset` of a missing key with no config file creates neither file nor directories; setting a value equal to the current one leaves a hand-formatted (non-canonical) file byte-for-byte unchanged
- [x] write tests that `update` refuses and leaves the file byte-for-byte unchanged when it holds invalid JSON, a non-object, or a newer `version` (`ConfigError` reaches the caller unchanged); when the change closure throws (`SettingValueError` reaches the caller unchanged); and fails with `readFailed` when the file cannot be read (a directory at the file path, not `chmod 000`, which root ignores on Linux)
- [x] write a test that a throwing change closure with no config file creates no directories
- [x] write tests: a symlinked `config.json`, with an absolute and with a relative target, is written through to its target and stays a symlink (assert file contents and link destinations, not resolved paths, which drop `/private` on Darwin); a dangling symlink → `load()` returns `nil`, `update` fails with `writeFailed` and the link is left as is; no temporary files are left in the config directory after an update
- [x] implement `ConfigStore`
- [x] run tests - must pass before task 8

### Task 8: Verify acceptance criteria

- [x] verify every rule in `docs/spec/settings.md` sections Storage, Format, Settings, Shortcut format and Invalid configuration (CLI and file columns) has a test or is explicitly out of scope above (➕ added tests for the untested JSON reader limits: canonically equivalent keys collapse to the first, `-1e-400` reads as `0`, UTF-16 input accepted and written as UTF-8, BOM not written back)
- [x] verify unknown keys and untouched invalid values survive every write path (➕ added a `ConfigStore` test for `set` and `unset` keeping unknown keys, another key's invalid value and an invalid `version` byte for byte)
- [x] verify no Darwin-only API is used in the new files (Linux-safe core) and no `Date()` / `FileManager.default.homeDirectoryForCurrentUser` is called inside `EMinorCore`
- [x] run `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests`

### Task 9: [Final] Update documentation

- [x] update `README.md` Status: the core also reads and writes the settings file
- [x] update `AGENTS.md` only if a new convention emerged during implementation (added: `EMinorCore` takes the home directory as a parameter and reads no environment)
- [x] move this plan to docs/plans/completed/ (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- build and run the tests on Linux when a Linux toolchain or container is available (none is set up). Behaviour to confirm there, all verified on Darwin:
  - `JSONEncoder.OutputFormatting.withoutEscapingSlashes` and the pretty-printing layout
  - `.sortedKeys` uses plain ordinal order (`B` < `a10` < `a9`)
  - POSIX permissions on directory creation
  - `Data.write(.atomic)` keeps an existing file's mode (`0600` stays `0600`), also for a symbolic link's target
  - `URL.resolvingSymlinksInPath()` follows a chain of relative links across directories, with spaces and `%` in names
  - a `0500` config directory makes the write fail with `writeFailed` for a non-root user

**Follow-ups for later slices**:
- CLI slice: `eminor config path|list|get|set|unset`, layering `--dir` / `EMINOR_DIR` over `UserSettings`' default/file sources, printing warnings on stderr. Use `ConfigError.code` / `SettingValueError.code`: `invalid_argument` for an invalid `config set` value, `config_invalid` for an invalid file, `io_error` for read and write failures, all exit 1
- CLI slice: `--dir` / `EMINOR_DIR` need the same `~` expansion and path rules as `notesDir`; make `UserSettings.NotesDirectoryPath` (its classifying initialiser and `directory(homeDirectory:)`) public instead of copying the rules
- App slice: Settings window bound to `ConfigStore.update`, watching `config.json`, the Font picker for `editorFont`, the shortcut recorder producing canonical strings
- App slice: make `UserSettings.fontSizeRange` public for the font size stepper, and add a public `Shortcut` initialiser from modifiers and a key for the recorder, so the app does not restate the rules
- App slice: `ConfigStore.update` is a synchronous read-modify-write, so two overlapping updates in one process can lose one. Route every update through one actor, off the main actor
- After the rebase: `ConfigStore` takes `folder-store`'s file-operations dependency through its initialiser instead of using `FileManager.default` directly
- Rebase onto `main` after `folder-store` merges; expect trivial conflicts in `docs/decisions.md` (append order) and `README.md`. After the rebase, replace the private temporary-directory helper in `ConfigStoreTests.swift` with the shared `withTemporaryRoot`, and the missing-file check in `ConfigStore` with `FileOperations.isMissingFile`, both from `folder-store`
- After the rebase: move the strict UTF-8 test helper `utf8String(_:)` (duplicated in `ConfigFileTests.swift` and `ConfigStoreTests.swift`) into `TestSupport.swift` next to `expectSameBytes`, use it for the serialised output in `JSONValueTests.swift`, and share the `specExample` fixture and `home` URL duplicated in `ConfigFileTests.swift` and `UserSettingsTests.swift`. Deferred because `folder-store` also edits `TestSupport.swift`
