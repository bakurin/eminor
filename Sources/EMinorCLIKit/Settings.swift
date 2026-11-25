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

    static func report(_ warnings: [SettingsWarning], to output: Output) {
        for warning in warnings {
            output.warn(message(for: warning))
        }
    }

    static func message(for warning: SettingsWarning) -> String {
        switch warning {
        case .invalidValue(let key):
            "the config file has an invalid \(key.rawValue), so its default is used; \(CLIError.rules(of: key))"
        case .invalidVersion:
            "the config file's version is not a valid version number, so it is read as version 1; "
                + "set \"version\" to 1"
        case .newerVersion:
            "the config file was written by a newer version of E Minor, so settings cannot be changed; "
                + "update E Minor to change them"
        }
    }
}
