import Foundation

// The control socket one invocation talks to: from `--socket`, then `EMINOR_SOCKET`, then the app's own path
struct ControlSocket: Sendable, Equatable {
    static let environmentVariable = "EMINOR_SOCKET"

    let url: URL
    // The app listens on the default path only, so only there is launching it useful
    let isDefault: Bool

    static func resolve(socket: String?, context: CLIContext) throws(CLIError) -> ControlSocket {
        if let path = socket {
            return ControlSocket(url: try url(at: path, givenBy: "--socket", context: context), isDefault: false)
        }
        if let path = context.environment[environmentVariable], !path.isEmpty {
            return ControlSocket(
                url: try url(at: path, givenBy: environmentVariable, context: context),
                isDefault: false
            )
        }
        let url = context.homeDirectory
            .appending(path: "Library/Application Support/EMinor/eminor.sock", directoryHint: .notDirectory)
            .standardizedFileURL
        return ControlSocket(url: url, isDefault: true)
    }

    private static func url(at path: String, givenBy source: String, context: CLIContext) throws(CLIError) -> URL {
        try UserPath.resolve(
            path,
            directoryHint: .notDirectory,
            emptyMessage: "\(source) is empty; pass the path of the app's control socket",
            unsupportedMessage: "\(source) uses '~user', which is not supported; write the path out or use '~/'",
            context: context
        )
    }
}
