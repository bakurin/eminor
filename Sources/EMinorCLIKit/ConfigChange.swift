import EMinorCore
import Foundation

// The flow `config set` and `config unset` share: change one key in the file, then report what the file holds
enum ConfigChange {
    // `--dir` and `EMINOR_DIR` are not consulted: the result describes the file, not this invocation
    static func apply(
        _ key: SettingKey,
        in context: CLIContext,
        output: Output,
        change: (inout ConfigFile) throws(SettingValueError) -> Void
    ) throws(CLIError) {
        let file: ConfigFile
        do {
            file = try ConfigStore(homeDirectory: context.homeDirectory).update { document in
                try change(&document)
            }
        } catch {
            throw CLIError(thrown: error)
        }
        Settings.report(UserSettings(file: file, homeDirectory: context.homeDirectory).warnings, to: output)
        if output.isJSON {
            let report = SettingReport(stored: key, in: file, homeDirectory: context.homeDirectory)
            output.writeJSON(.object(report.jsonObject))
        }
    }
}
