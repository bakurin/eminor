import EMinorCore

// A command that sends one control command to the running app and prints the protocol's result
protocol AppCommand: EMinorCommand {
    var control: ControlOptions { get }

    func controlCommand() throws(CLIError) -> ControlCommand
}

extension AppCommand {
    var isJSONOutput: Bool {
        control.isJSON
    }

    func execute(in context: CLIContext, output: Output) async throws(CLIError) -> CommandStatus {
        let socket = try ControlSocket.resolve(socket: control.socket, context: context)
        let command = try controlCommand()
        let result = try await AppConnection.send(command, socket: socket, context: context)
        if output.isJSON {
            output.writeJSON(result)
        }
        return .success
    }
}
