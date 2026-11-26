#if canImport(Darwin)
    import Darwin
    import Foundation

    enum UnixSocketError: Error, Equatable {
        case pathTooLong
        case connectFailed(Int32)
        case listenFailed(Int32)
        case closed
        case failed(Int32)
    }

    // A non-blocking, close-on-exec Unix stream socket that never raises SIGPIPE. The owner closes the descriptor
    // exactly once; copies of the value share it
    struct UnixSocket: Sendable {
        // `sun_path` holds 104 bytes on Darwin, and the last one is the terminating NUL
        static let maximumPathLength = 103

        let descriptor: Int32

        static func listen(at url: URL) throws(UnixSocketError) -> UnixSocket {
            let path = url.path(percentEncoded: false)
            let address = try makeAddress(path: path)
            let socket = try makeSocket()
            let bindResult = withSocketAddress(address) { Darwin.bind(socket.descriptor, $0, $1) }
            guard bindResult == 0 else {
                let code = errno
                socket.close()
                throw .listenFailed(code)
            }
            // The mode is tightened right after the file appears; the peer UID check covers the gap before it
            guard chmod(path, 0o600) == 0, Darwin.listen(socket.descriptor, SOMAXCONN) == 0 else {
                let code = errno
                socket.close()
                unlink(path)
                throw .listenFailed(code)
            }
            return socket
        }

        static func connect(to url: URL) throws(UnixSocketError) -> UnixSocket {
            let address = try makeAddress(path: url.path(percentEncoded: false))
            let socket = try makeSocket()
            let result = withSocketAddress(address) { Darwin.connect(socket.descriptor, $0, $1) }
            guard result == 0 else {
                let code = errno
                socket.close()
                throw .connectFailed(code)
            }
            return socket
        }

        // Returns nil when no connection is waiting
        func accept() throws(UnixSocketError) -> UnixSocket? {
            while true {
                let accepted = Darwin.accept(descriptor, nil, nil)
                if accepted >= 0 {
                    let socket = UnixSocket(descriptor: accepted)
                    do {
                        try socket.configure()
                    } catch {
                        socket.close()
                        throw error
                    }
                    return socket
                }
                switch errno {
                case EINTR:
                    continue
                case EAGAIN, ECONNABORTED:
                    return nil
                default:
                    throw .failed(errno)
                }
            }
        }

        func peerUID() throws(UnixSocketError) -> uid_t {
            var uid: uid_t = 0
            var gid: gid_t = 0
            guard getpeereid(descriptor, &uid, &gid) == 0 else {
                throw Self.error(for: errno)
            }
            return uid
        }

        // Returns nil when nothing is available yet and 0 at the end of the stream
        func read(into buffer: UnsafeMutableRawBufferPointer) throws(UnixSocketError) -> Int? {
            while true {
                let count = Darwin.read(descriptor, buffer.baseAddress, buffer.count)
                if count >= 0 {
                    return count
                }
                switch errno {
                case EINTR:
                    continue
                case EAGAIN:
                    return nil
                default:
                    throw Self.error(for: errno)
                }
            }
        }

        // Returns the number of bytes accepted, or nil when the peer's buffer is full
        func write(_ bytes: UnsafeRawBufferPointer) throws(UnixSocketError) -> Int? {
            while true {
                let count = Darwin.write(descriptor, bytes.baseAddress, bytes.count)
                if count >= 0 {
                    return count
                }
                switch errno {
                case EINTR:
                    continue
                case EAGAIN:
                    return nil
                default:
                    throw Self.error(for: errno)
                }
            }
        }

        func shutdownWriting() throws(UnixSocketError) {
            guard shutdown(descriptor, SHUT_WR) == 0 else {
                throw Self.error(for: errno)
            }
        }

        func close() {
            _ = Darwin.close(descriptor)
        }

        private static func error(for code: Int32) -> UnixSocketError {
            switch code {
            case EPIPE, ECONNRESET, ENOTCONN:
                return .closed
            default:
                return .failed(code)
            }
        }

        private static func makeAddress(path: String) throws(UnixSocketError) -> sockaddr_un {
            let bytes = Array(path.utf8)
            guard bytes.count <= maximumPathLength else {
                throw .pathTooLong
            }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &address.sun_path) { destination in
                destination.copyBytes(from: bytes)
            }
            return address
        }

        private static func makeSocket() throws(UnixSocketError) -> UnixSocket {
            let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            guard descriptor >= 0 else {
                throw .failed(errno)
            }
            let socket = UnixSocket(descriptor: descriptor)
            do {
                try socket.configure()
            } catch {
                socket.close()
                throw error
            }
            return socket
        }

        private func configure() throws(UnixSocketError) {
            var enabled: Int32 = 1
            let flags = fcntl(descriptor, F_GETFL)
            guard flags >= 0, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) == 0,
                fcntl(descriptor, F_SETFD, FD_CLOEXEC) == 0,
                setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0
            else {
                throw .failed(errno)
            }
        }

        private static func withSocketAddress<T>(
            _ address: sockaddr_un,
            _ body: (UnsafePointer<sockaddr>, socklen_t) -> T
        ) -> T {
            var copy = address
            return withUnsafePointer(to: &copy) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
        }
    }
#endif
