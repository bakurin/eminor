import ArgumentParser
import EMinorCore

struct ConfigSetCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Store a setting in the config file.",
        discussion: SettingKey.allCases.map { Settings.rules(of: $0) + "." }.joined(separator: "\n")
    )

    @Argument(help: SettingArgument.help)
    var key: String

    @Argument(help: ArgumentHelp("The new value.", valueName: "value"))
    var value: String

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let settingKey = try SettingArgument.parse(key)
        let text = value
        try ConfigChange.apply(settingKey, in: context, output: output) { file throws(SettingValueError) in
            try file.set(settingKey, to: text)
        }
        return .success
    }
}
