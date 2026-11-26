import EMinorCore
import Foundation

#if os(macOS) || os(iOS)
    import EMinorCoreApple
#endif

// Sends one command to the running app and returns the protocol's `result` object
enum AppConnection {
    #if os(macOS) || os(iOS)
        private static let maximumStartupPings = 30

        static func send(
            _ command: ControlCommand,
            socket: ControlSocket,
            context: CLIContext
        ) async throws(CLIError) -> JSONValue {
            let timeouts = context.controlTimeouts
            let first = await attempt(command, at: socket.url, timeout: timeouts.reply)
            guard case .failure(.unreachable) = first else {
                return try outcome(of: first, socket: socket)
            }
            guard socket.isDefault else {
                throw .unreachableOverride(socketURL: socket.url)
            }
            // An app that is not running shows no panel, so there is nothing to hide
            if command == .panelHide {
                return .object(["visible": .bool(false)])
            }
            try await startApp(socket: socket, context: context)
            // The request is sent again only because the first attempt never reached the app
            return try outcome(of: await attempt(command, at: socket.url, timeout: timeouts.reply), socket: socket)
        }

        private static func attempt(
            _ command: ControlCommand,
            at url: URL,
            timeout: Duration
        ) async -> Result<ControlResponse, ControlClientError> {
            do {
                return .success(try await ControlClient(socketURL: url, replyTimeout: timeout).send(command))
            } catch {
                return .failure(error)
            }
        }

        private static func outcome(
            of attempt: Result<ControlResponse, ControlClientError>,
            socket: ControlSocket
        ) throws(CLIError) -> JSONValue {
            switch attempt {
            case .success(.success(let value)):
                return value
            case .success(.failure(let error)):
                throw CLIError(error)
            case .failure(let error):
                throw CLIError(error, socketURL: socket.url)
            }
        }

        private static func startApp(socket: ControlSocket, context: CLIContext) async throws(CLIError) {
            do {
                try await context.launchApp()
            } catch {
                throw .launchFailed(socketURL: socket.url)
            }
            var lastFailure = ControlClientError.unreachable
            for _ in 0..<maximumStartupPings {
                await context.pauseBeforeRetry()
                switch await attempt(.ping, at: socket.url, timeout: context.controlTimeouts.ping) {
                case .success:
                    return
                case .failure(let failure) where failure.isTransientWhileStarting:
                    // A freshly launched app can hold a connection in its backlog before it serves it; a ping is
                    // idempotent, so asking again is safe
                    lastFailure = failure
                case .failure:
                    throw .appDidNotAnswer()
                }
            }
            throw lastFailure == .unreachable ? .appUnreachable(socketURL: socket.url) : .appDidNotAnswer()
        }
    #else
        static func send(
            _: ControlCommand,
            socket: ControlSocket,
            context _: CLIContext
        ) async throws(CLIError) -> JSONValue {
            throw .appUnreachable(socketURL: socket.url)
        }
    #endif
}

#if os(macOS) || os(iOS)
    extension ControlClientError {
        fileprivate var isTransientWhileStarting: Bool {
            switch self {
            case .unreachable, .timedOut, .connectionClosed: true
            case .connectFailed, .invalidReply, .pathTooLong: false
            }
        }
    }
#endif
