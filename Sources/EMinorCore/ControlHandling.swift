/// The app's side of the control protocol: executes a validated command.
public protocol ControlHandling: Sendable {
    /// Executes `command` and returns its result.
    ///
    /// - Throws: A `ControlError` the server sends to the client unchanged. Map every failure to one; the server
    ///   does not catch other errors.
    func handle(_ command: ControlCommand) async throws(ControlError) -> ControlResult
}
