import EMinorCore
import Foundation

// Commands read the config file only when they need a value from it, so a broken file blocks nothing else
enum Settings {
    // A missing file gives the defaults. The file's warnings go to stderr, also with `--json`
    static func load(in context: CLIContext, output: Output) throws(CLIError) -> UserSettings {
        let file: ConfigFile?
        do {
            file = try ConfigStore(homeDirectory: context.homeDirectory).load()
        } catch {
            throw CLIError(error)
        }
        let settings = UserSettings(file: file ?? ConfigFile(), homeDirectory: context.homeDirectory)
        report(settings.warnings, to: output)
        return settings
    }

    // The rules of `settings.md` Values, for errors, warnings and help about one key
    static func rules(of key: SettingKey) -> String {
        switch key {
        case .notesDirectory:
            "notesDir must be ~, a path starting with ~/, or an absolute path"
        case .hotkey:
            "hotkey must be empty, to disable it, or a shortcut such as ctrl+opt+n: modifiers (ctrl, opt, shift, "
                + "cmd) joined by '+', including at least one of ctrl, opt and cmd, then one key (a-z, 0-9, f1-f20, "
                + "space, return, tab, escape, up, down, left, right)"
        case .appearance:
            "appearance must be system, light or dark"
        case .fontSize:
            "fontSize must be a whole number from 10 to 32"
        case .hideOnDeactivate:
            "hideOnDeactivate must be true or false"
        case .textFont:
            "textFont must be monospaced, proportional or a font family name"
        case .codeFont:
            "codeFont must be monospaced or a font family name"
        case .alwaysOnTop:
            "alwaysOnTop must be true or false"
        case .inactiveOpacity:
            "inactiveOpacity must be a whole number from \(UserSettings.inactiveOpacityRange.lowerBound) to "
                + "\(UserSettings.inactiveOpacityRange.upperBound)"
        case .hideScrollBars:
            "hideScrollBars must be true or false"
        case .openNotesIn:
            "openNotesIn must be visual or markdown"
        case .formatBar:
            "formatBar must be true or false"
        }
    }

    static func report(_ warnings: [SettingsWarning], to output: Output) {
        for warning in warnings {
            output.warn(message(for: warning))
        }
    }

    private static func message(for warning: SettingsWarning) -> String {
        switch warning {
        case .invalidValue(let key):
            "the config file has an invalid \(key.rawValue), so its default is used; \(rules(of: key))"
        case .invalidVersion:
            "the config file's version is not a valid version number, so it is read as version 1; "
                + "set \"version\" to 1"
        case .newerVersion:
            "the config file was written by a newer version of E Minor, so settings cannot be changed; "
                + "update E Minor to change them"
        }
    }
}
