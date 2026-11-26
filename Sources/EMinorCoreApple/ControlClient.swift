#if canImport(Darwin)
    import Darwin
    import EMinorCore
    import Foundation

    /// Sends one command to the app over its control socket and returns the reply.
    ///
    /// Each call is one short exchange bounded by a single deadline. A request is never sent twice.
    public struct ControlClient: Sendable {
        private static let maximumReplySize = ControlProtocol.maximumRequestSize

        private static let readChunkSize = 4_096
        private static let retryPause: Int32 = 5

        private let socketURL: URL
        private let replyTimeout: Duration

        /// - Parameters:
        ///   - socketURL: the control socket of the running app.
        ///   - replyTimeout: the deadline for one exchange, from connecting to the end of the reply.
        public init(socketURL: URL, replyTimeout: Duration = .seconds(10)) {
            self.socketURL = socketURL
            self.replyTimeout = replyTimeout
        }

        /// Sends `command` and returns the app's reply.
        ///
        /// - Throws: `ControlClientError` when the app is unreachable, does not reply within the deadline or sends
        ///   something that is not a reply. The command is never retried, so a failure after the request was written
        ///   does not say whether the app executed it.
        public func send(_ command: ControlCommand) async throws(ControlClientError) -> ControlResponse {
            let url = socketURL
            let deadline = ContinuousClock.now + replyTimeout
            let outcome: Result<ControlResponse, ControlClientError> = await withCheckedContinuation { continuation in
                // Polling blocks, which a cooperative thread must not do
                DispatchQueue(label: "app.eminor.control-client").async {
                    continuation.resume(returning: Self.exchange(command, to: url, deadline: deadline))
                }
            }
            return try outcome.get()
        }

        private static func exchange(
            _ command: ControlCommand,
            to url: URL,
            deadline: ContinuousClock.Instant
        ) -> Result<ControlResponse, ControlClientError> {
            let socket: UnixSocket
            do {
                socket = try openConnection(to: url, deadline: deadline)
            } catch {
                return .failure(error)
            }
            defer { socket.close() }
            do {
                try sendRequest(command.requestLine, to: socket, deadline: deadline)
                let line = try readLine(from: socket, deadline: deadline)
                guard let response = ControlResponse.parse(line) else {
                    return .failure(.invalidReply)
                }
                return .success(response)
            } catch {
                return .failure(error)
            }
        }

        private static func openConnection(
            to url: URL,
            deadline: ContinuousClock.Instant
        ) throws(ControlClientError) -> UnixSocket {
            while true {
                do {
                    return try UnixSocket.connect(to: url)
                } catch .pathTooLong {
                    throw .pathTooLong
                } catch .connectFailed(let code) {
                    switch code {
                    case ENOENT, ECONNREFUSED:
                        throw .unreachable
                    case EAGAIN:
                        // A full accept queue clears quickly; waiting stays inside the deadline
                        try pause(milliseconds: Self.retryPause, deadline: deadline)
                    default:
                        throw .connectFailed(code)
                    }
                } catch .failed(let code), .listenFailed(let code) {
                    throw .connectFailed(code)
                } catch {
                    throw .connectionClosed
                }
            }
        }

        // A server that answers early and closes (an oversized request, for one) may reject the rest of the
        // request; the reply is still worth reading
        private static func sendRequest(
            _ request: Data,
            to socket: UnixSocket,
            deadline: ContinuousClock.Instant
        ) throws(ControlClientError) {
            var offset = 0
            while offset < request.count {
                let written: Int?
                do {
                    written = try request[offset...].withUnsafeBytes { try socket.write($0) }
                } catch {
                    return
                }
                if let written {
                    offset += written
                } else {
                    try waitUntilReady(for: POLLOUT, on: socket.descriptor, deadline: deadline)
                }
            }
            try? socket.shutdownWriting()
        }

        private static func readLine(
            from socket: UnixSocket,
            deadline: ContinuousClock.Instant
        ) throws(ControlClientError) -> Data {
            var received = Data()
            var buffer = [UInt8](repeating: 0, count: Self.readChunkSize)
            while true {
                let count: Int?
                do {
                    count = try buffer.withUnsafeMutableBytes { try socket.read(into: $0) }
                } catch {
                    throw .connectionClosed
                }
                guard let count else {
                    try waitUntilReady(for: POLLIN, on: socket.descriptor, deadline: deadline)
                    continue
                }
                guard count > 0 else {
                    throw .connectionClosed
                }
                received.append(contentsOf: buffer.prefix(count))
                if let end = received.firstIndex(of: UInt8(ascii: "\n")) {
                    return received[..<end]
                }
                guard received.count <= maximumReplySize else {
                    throw .invalidReply
                }
            }
        }

        private static func waitUntilReady(
            for events: Int32,
            on descriptor: Int32,
            deadline: ContinuousClock.Instant
        ) throws(ControlClientError) {
            let limit = try millisecondsLeft(until: deadline)
            var polled = pollfd(fd: descriptor, events: Int16(events), revents: 0)
            if poll(&polled, 1, limit) < 0, errno != EINTR {
                throw .connectionClosed
            }
        }

        private static func pause(milliseconds: Int32, deadline: ContinuousClock.Instant) throws(ControlClientError) {
            let limit = try millisecondsLeft(until: deadline)
            usleep(UInt32(min(limit, milliseconds)) * 1_000)
        }

        private static func millisecondsLeft(until deadline: ContinuousClock.Instant) throws(ControlClientError)
            -> Int32
        {
            let remaining = deadline - ContinuousClock.now
            guard remaining > .zero else {
                throw .timedOut
            }
            let components = remaining.components
            let milliseconds = components.seconds * 1_000 + components.attoseconds / 1_000_000_000_000_000
            return Int32(clamping: milliseconds + 1)
        }
    }
#endif
