/// A setting stored in the config file; the raw value is its JSON key.
public enum SettingKey: String, CaseIterable, Sendable {
    case notesDirectory = "notesDir"
    case hotkey
    case appearance
    case fontSize
    case hideOnDeactivate
    case textFont
    case codeFont
    case alwaysOnTop
    case inactiveOpacity
    case hideScrollBars
    case openNotesIn
    case formatBar
}
