import ArgumentParser

public enum CLI {
    // Parses `arguments`, which exclude the executable path, runs the command they name and reports the outcome on
    // the context's output streams. Returns the process exit code: 0 for success, including help and `--version`, 2
    // when a ref matches no note or several notes, 3 when the app cannot be reached, 1 for every other error
    public static func run(arguments: [String], context: CLIContext) async -> Int32 {
        let command: any ParsableCommand
        do {
            command = try RootCommand.parseAsRoot(arguments)
        } catch {
            return reportParsing(error, arguments: arguments, context: context)
        }
        guard let leaf = command as? any EMinorCommand else {
            var group = command
            do {
                // Groups and ArgumentParser's own `help` subcommand report their help by throwing a clean exit
                try group.run()
                return 0
            } catch {
                return reportParsing(error, arguments: arguments, context: context)
            }
        }
        let output = Output(context: context, isJSON: leaf.isJSONOutput)
        do throws(CLIError) {
            return try await leaf.execute(in: context, output: output).exitCode
        } catch {
            output.report(error)
            return error.exitCode
        }
    }

    private static func reportParsing(_ error: any Error, arguments: [String], context: CLIContext) -> Int32 {
        if RootCommand.exitCode(for: error).isSuccess {
            let message = RootCommand.fullMessage(for: error, columns: context.terminalColumns)
            if !message.isEmpty {
                context.writeStandardOutput(message + "\n")
            }
            return 0
        }
        // Parsing failed, so `--json` can only be looked for among the raw options; text after `--` is not one
        let options = arguments.prefix { $0 != "--" }
        guard options.contains("--json") else {
            context.writeStandardError(textUsageError(error, columns: context.terminalColumns))
            return 1
        }
        let usageError = CLIError.usage(RootCommand.message(for: error))
        Output(context: context, isJSON: true).report(usageError)
        return usageError.exitCode
    }

    // The parser's message under the `error: ` prefix every other error has, then the usage the parser adds to it
    private static func textUsageError(_ error: any Error, columns: Int?) -> String {
        let message = RootCommand.message(for: error)
        let fullMessage = RootCommand.fullMessage(for: error, columns: columns)
        guard !message.isEmpty, let messageRange = fullMessage.range(of: message) else {
            return fullMessage + "\n"
        }
        return "error: \(message)\(fullMessage[messageRange.upperBound...])\n"
    }
}
