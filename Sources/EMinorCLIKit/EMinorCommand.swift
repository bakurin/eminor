import ArgumentParser

// ArgumentParser types only parse; `CLI.run` executes the parsed leaf command with everything it may touch
protocol EMinorCommand: ParsableCommand {
    func execute(in context: CLIContext) async throws
}
