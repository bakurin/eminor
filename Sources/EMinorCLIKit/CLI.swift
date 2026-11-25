import ArgumentParser

public enum CLI {
    /// Parses `arguments`, runs the command they name and reports the outcome on the context's output streams.
    ///
    /// `arguments` excludes the executable path. Returns the process exit code: 0 for success, including help and
    /// `--version`, 1 for a usage error.
    public static func run(arguments: [String], context: CLIContext) async -> Int32 {
        do {
            var command = try RootCommand.parseAsRoot(arguments)
            if let leaf = command as? any EMinorCommand {
                try await leaf.execute(in: context)
            } else {
                // Groups and ArgumentParser's own `help` subcommand report their help by throwing a clean exit
                try command.run()
            }
            return 0
        } catch {
            return report(error, context: context)
        }
    }

    private static func report(_ error: any Error, context: CLIContext) -> Int32 {
        let message = RootCommand.fullMessage(for: error, columns: context.terminalColumns)
        guard RootCommand.exitCode(for: error).isSuccess else {
            context.writeStandardError(message + "\n")
            return 1
        }
        if !message.isEmpty {
            context.writeStandardOutput(message + "\n")
        }
        return 0
    }
}
