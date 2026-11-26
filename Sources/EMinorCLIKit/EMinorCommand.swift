import ArgumentParser

// ArgumentParser types only parse; `CLI.run` executes the parsed leaf command with everything it may touch
protocol EMinorCommand: ParsableCommand {
    var isJSONOutput: Bool { get }

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus
}
