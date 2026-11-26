#if canImport(Darwin)
    import Dispatch
    import EMinorCore
    import Foundation
    import Synchronization

    /// Serves the control protocol on a Unix socket and passes each validated command to a handler.
    public final class ControlServer: Sendable {
        private struct State {
            var isRunning = false
            var listener: (any DispatchSourceRead)?
            var socketIdentity: SocketIdentity?
            var connections: [ObjectIdentifier: ControlConnection] = [:]
        }

        private struct SocketIdentity: Equatable {
            let device: dev_t
            let inode: ino_t
        }

        private let socketURL: URL
        private let handler: any ControlHandling
        private let idleTimeout: Duration
        private let startupCheckTimeout: Duration
        private let allowedUID: uid_t
        private let queue = DispatchQueue(label: "app.eminor.control.server")
        private let openDescriptors = DispatchGroup()
        private let state = Mutex(State())

        private static let acceptRetryDelay = DispatchTimeInterval.milliseconds(100)

        /// - Parameters:
        ///   - socketURL: where to listen.
        ///   - handler: executes the commands.
        ///   - idleTimeout: how long a client may send nothing before it is disconnected.
        ///   - startupCheckTimeout: how long `start()` waits for an existing socket to answer a `ping`.
        ///   - allowedUID: the only user whose connections are served.
        public init(
            socketURL: URL,
            handler: any ControlHandling,
            idleTimeout: Duration = .seconds(5),
            startupCheckTimeout: Duration = .seconds(1),
            allowedUID: uid_t = getuid()
        ) {
            self.socketURL = socketURL
            self.handler = handler
            self.idleTimeout = idleTimeout
            self.startupCheckTimeout = startupCheckTimeout
            self.allowedUID = allowedUID
        }

        /// Creates the socket and starts accepting connections.
        ///
        /// A file already at the socket path is checked first: a stale socket is replaced, while a regular file, a
        /// live socket or one that does not answer makes startup fail.
        public func start() async throws(ControlServerError) {
            // Claimed before the first suspension so that a concurrent `start()` cannot also pass the check
            let isClaimed = state.withLock { state in
                guard !state.isRunning else {
                    return false
                }
                state.isRunning = true
                return true
            }
            guard isClaimed else {
                throw .alreadyStarted
            }
            do {
                try await listen()
            } catch {
                state.withLock { $0.isRunning = false }
                throw error
            }
        }

        /// Disconnects every client without a reply, stops listening and removes the socket file.
        public func stop() async {
            let (listener, connections, socketIdentity) = state.withLock { state in
                defer {
                    state.isRunning = false
                    state.listener = nil
                    state.socketIdentity = nil
                    state.connections = [:]
                }
                return (state.listener, Array(state.connections.values), state.socketIdentity)
            }
            listener?.cancel()
            for connection in connections {
                connection.close()
            }
            await withCheckedContinuation { continuation in
                openDescriptors.notify(queue: queue) { continuation.resume() }
            }
            // A socket file that another server created at the same path is not ours to remove
            if let socketIdentity, socketIdentity == identity(of: socketURL) {
                unlink(socketURL.path(percentEncoded: false))
            }
        }

        private func listen() async throws(ControlServerError) {
            do {
                try FileManager.default.createDirectory(
                    at: socketURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700]
                )
            } catch {
                throw .directoryNotCreated
            }
            try await clearExistingSocket()
            let socket: UnixSocket
            do {
                socket = try UnixSocket.listen(at: socketURL)
            } catch {
                switch error {
                case .pathTooLong: throw .pathTooLong
                case .connectFailed, .listenFailed, .failed, .closed: throw .listenFailed
                }
            }
            let source = DispatchSource.makeReadSource(fileDescriptor: socket.descriptor, queue: queue)
            source.setEventHandler { [weak self, weak source] in
                if let source {
                    self?.acceptPending(on: socket, source: source)
                }
            }
            source.setCancelHandler { [openDescriptors] in
                socket.close()
                openDescriptors.leave()
            }
            openDescriptors.enter()
            state.withLock {
                $0.listener = source
                $0.socketIdentity = identity(of: socketURL)
            }
            source.activate()
        }

        private func clearExistingSocket() async throws(ControlServerError) {
            let path = socketURL.path(percentEncoded: false)
            var info = stat()
            guard lstat(path, &info) == 0 else {
                return
            }
            guard info.st_mode & S_IFMT == S_IFSOCK else {
                throw .pathOccupied
            }
            let client = ControlClient(socketURL: socketURL, replyTimeout: startupCheckTimeout)
            do {
                _ = try await client.send(.ping)
            } catch .unreachable {
                // Nothing accepts connections, so the file is left over from a process that did not clean up
                unlink(path)
                return
            } catch {
                throw .socketInUse
            }
            throw .anotherInstanceRunning
        }

        private func acceptPending(on listener: UnixSocket, source: any DispatchSourceRead) {
            while true {
                let accepted: UnixSocket?
                do {
                    accepted = try listener.accept()
                } catch {
                    // A persistent failure such as running out of descriptors keeps the source ready; pausing it
                    // stops the busy loop on the queue that also serves every connection. The pending resume also
                    // lets a cancellation that arrives meanwhile complete
                    source.suspend()
                    queue.asyncAfter(deadline: .now() + Self.acceptRetryDelay) { source.resume() }
                    return
                }
                guard let accepted else {
                    return
                }
                register(accepted)
            }
        }

        private func register(_ socket: UnixSocket) {
            openDescriptors.enter()
            let connection = ControlConnection(
                socket: socket,
                queue: queue,
                handler: handler,
                idleTimeout: idleTimeout,
                allowedUID: allowedUID,
                onClosed: { [weak self, openDescriptors] connection in
                    self?.forget(connection)
                    openDescriptors.leave()
                }
            )
            let isRunning = state.withLock { state in
                guard state.isRunning else {
                    return false
                }
                state.connections[ObjectIdentifier(connection)] = connection
                return true
            }
            if isRunning {
                connection.begin()
            } else {
                socket.close()
                openDescriptors.leave()
            }
        }

        private func forget(_ connection: ControlConnection) {
            _ = state.withLock { $0.connections.removeValue(forKey: ObjectIdentifier(connection)) }
        }

        private func identity(of url: URL) -> SocketIdentity? {
            var info = stat()
            guard lstat(url.path(percentEncoded: false), &info) == 0 else {
                return nil
            }
            return SocketIdentity(device: info.st_dev, inode: info.st_ino)
        }
    }
#endif
