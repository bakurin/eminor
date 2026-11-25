import ArgumentParser
import EMinorCore

struct ConfigListCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "Print every setting's value and where it comes from.",
        discussion: "Sources are default, file, env (EMINOR_DIR) and flag (--dir); only notesDir can come from the "
            + "last two."
    )

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let notesRoot = try NotesRoot.override(global, context: context)
        let settings = try Settings.load(in: context, output: output)
        let reports = SettingKey.allCases.map { key in
            if key == .notesDirectory, let notesRoot {
                return SettingReport(notesRoot: notesRoot)
            }
            return SettingReport(effective: key, in: settings)
        }
        if output.isJSON {
            output.writeJSON(
                .object(Dictionary(uniqueKeysWithValues: reports.map { ($0.key.rawValue, .object($0.entryObject)) }))
            )
        } else {
            for report in reports {
                output.writeLine("\(report.key.rawValue)  \(report.text)  (\(report.source.rawValue))")
            }
        }
        return .success
    }
}
