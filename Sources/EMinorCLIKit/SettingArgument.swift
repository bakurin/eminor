import ArgumentParser
import EMinorCore

// The `<key>` argument of the config commands: a setting by its name in the config file
enum SettingArgument {
    static let help = ArgumentHelp("The setting: \(names).", valueName: "key")

    private static let names = SettingKey.allCases.map(\.rawValue).joined(separator: ", ")

    static func parse(_ name: String) throws(CLIError) -> SettingKey {
        guard let key = SettingKey(rawValue: name) else {
            throw CLIError.usage("'\(name)' is not a setting; use one of \(names)")
        }
        return key
    }
}
