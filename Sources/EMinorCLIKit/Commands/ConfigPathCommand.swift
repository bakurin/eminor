import ArgumentParser
import EMinorCore

struct ConfigPathCommand: EMinorCommand {
    static let configuration = CommandConfiguration(
        commandName: "path",
        abstract: "Print the path of the config file.",
        discussion: "The file may not exist yet; it is created by the first 'eminor config set'."
    )

    @OptionGroup var global: GlobalOptions

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let path = ConfigStore(homeDirectory: context.homeDirectory).fileURL.path(percentEncoded: false)
        if output.isJSON {
            output.writeJSON(.object(["path": .string(path)]))
        } else {
            output.writeLine(path)
        }
        return .success
    }
}
