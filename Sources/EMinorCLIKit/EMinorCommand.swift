import ArgumentParser

// ArgumentParser types only parse; `CLI.run` executes the parsed leaf command with everything it may touch
protocol EMinorCommand: ParsableCommand {
    var global: GlobalOptions { get }

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus
}

extension EMinorCommand {
    var isJSONOutput: Bool {
        global.isJSON
    }
}
