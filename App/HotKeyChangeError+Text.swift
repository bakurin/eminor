import EMinorAppCore
import EMinorCore

extension SettingsController {
    // Returns the message to show when the shortcut was not stored
    func storeHotKey(_ shortcut: Shortcut?) async -> String? {
        do {
            try await setHotKey(shortcut)
            return nil
        } catch {
            return error.text
        }
    }
}

extension HotKeyChangeError {
    var text: String {
        switch self {
        case .unavailable:
            String(localized: "That shortcut is taken by another app. Choose another one.")
        case .optionOnly:
            String(localized: "macOS rejects shortcuts with only the Option key. Add Control or Command.")
        case .notEditable:
            ConfigFileMessages.notEditable
        case .notSaved:
            String(localized: "The config file could not be written. The previous shortcut stays active.")
        }
    }
}

extension RecordedKey {
    // Why a key press is not accepted as a shortcut; `nil` when it is not a rejection
    var rejectionText: String? {
        switch self {
        case .needsModifier:
            String(localized: "Hold Control, Option or Command together with the key.")
        case .unsupportedKey:
            String(localized: "That key cannot be used in a shortcut.")
        case .shortcut, .cancel:
            nil
        }
    }
}
