import ArgumentParser
import EMinorCore

struct ConfigUnsetCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "unset",
        abstract: "Remove a setting from the config file, so its default applies."
    )

    @Argument(help: SettingArgument.help)
    var key: String

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let settingKey = try SettingArgument.parse(key)
        try ConfigChange.apply(settingKey, in: context, output: output) { file in
            file.unset(settingKey)
        }
        return .success
    }
}
