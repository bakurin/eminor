import ArgumentParser
import EMinorCore

struct ConfigGetCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "get",
        abstract: "Print a setting's value.",
        discussion: "An unset notesDir and a disabled hotkey print an empty line."
    )

    @Argument(help: SettingArgument.help)
    var key: String

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let settingKey = try SettingArgument.parse(key)
        let report: SettingReport
        if settingKey == .notesDirectory, let notesRoot = try NotesRoot.override(global, context: context) {
            report = SettingReport(notesRoot: notesRoot)
        } else {
            report = SettingReport(effective: settingKey, in: try Settings.load(in: context, output: output))
        }
        if output.isJSON {
            output.writeJSON(.object(report.jsonObject))
        } else {
            output.writeLine(report.text)
        }
        return .success
    }
}
