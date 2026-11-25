// How a command that did not throw ended: a command that reports its own failures in its output, such as a fix
// that did not apply, still exits with a failure
enum CommandStatus: Sendable {
    case success
    case failure

    var exitCode: Int32 {
        switch self {
        case .success:
            0
        case .failure:
            1
        }
    }
}
