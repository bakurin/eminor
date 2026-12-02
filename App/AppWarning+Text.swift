import EMinorAppCore
import EMinorCore
import EMinorCoreApple
import Foundation

extension AppWarning {
    var text: String {
        switch self {
        case .hotkeyUnavailable(let shortcut):
            String(
                localized:
                    "Shortcut \(ShortcutGlyphs.string(for: shortcut)) is taken by another app. Choose another in the config file."
            )
        case .hotkeyOptionOnly(let shortcut):
            String(
                localized:
                    "Shortcut \(ShortcutGlyphs.string(for: shortcut)) needs Control or Command; macOS rejects Option-only shortcuts."
            )
        case .settings(let warning):
            warning.text
        case .configInvalid:
            String(localized: "The config file cannot be read. Fix or remove ~/.config/eminor/config.json.")
        case .controlServer(let error):
            error.text
        case .conflictNotes(let count):
            String(localized: "Conflict notes to review: \(count)")
        }
    }
}

extension SettingsWarning {
    fileprivate var text: String {
        switch self {
        case .invalidValue(let key):
            String(localized: "The setting \(key.rawValue) has an invalid value; the default is used.")
        case .invalidVersion:
            String(localized: "The config file has an invalid version; defaults may apply.")
        case .newerVersion:
            ConfigFileMessages.newerVersionReadOnly
        }
    }
}

extension ControlServerError {
    fileprivate var text: String {
        switch self {
        case .socketInUse, .anotherInstanceRunning:
            String(localized: "The eminor command cannot reach this app: another process uses its socket.")
        case .pathOccupied:
            String(localized: "The eminor command cannot reach this app: a file is in the way of its socket.")
        case .pathTooLong, .directoryNotCreated, .listenFailed, .alreadyStarted:
            String(localized: "The eminor command cannot reach this app: its socket could not be created.")
        }
    }
}
