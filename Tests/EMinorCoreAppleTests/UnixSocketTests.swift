#if canImport(Darwin)
    import Darwin
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCoreApple

    struct UnixSocketTests {
        // Waits for the descriptor under poll, so the tests never sleep
        private static func waitUntilReadable(_ socket: UnixSocket) {
            var descriptor = pollfd(fd: socket.descriptor, events: Int16(POLLIN), revents: 0)
            _ = poll(&descriptor, 1, 5_000)
        }

        private static func send(_ text: String, through socket: UnixSocket) throws {
            let bytes = Array(text.utf8)
            let written = try bytes.withUnsafeBytes { try socket.write($0) }
            #expect(written == bytes.count)
        }

        private static func receive(from socket: UnixSocket) throws -> String {
            waitUntilReadable(socket)
            var buffer = [UInt8](repeating: 0, count: 256)
            let count = try buffer.withUnsafeMutableBytes { try socket.read(into: $0) }
            return String(decoding: buffer.prefix(count ?? 0), as: UTF8.self)
        }

        private static func acceptConnection(on listener: UnixSocket) throws -> UnixSocket {
            waitUntilReadable(listener)
            return try #require(try listener.accept())
        }

        @Test func linesTravelInBothDirections() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "a.sock")
                let listener = try UnixSocket.listen(at: url)
                defer { listener.close() }
                let client = try UnixSocket.connect(to: url)
                defer { client.close() }
                let server = try Self.acceptConnection(on: listener)
                defer { server.close() }

                try Self.send("request\n", through: client)
                #expect(try Self.receive(from: server) == "request\n")
                try Self.send("reply\n", through: server)
                #expect(try Self.receive(from: client) == "reply\n")
            }
        }

        @Test func acceptReturnsNilWhenNobodyIsWaiting() async throws {
            try await withShortTemporaryDirectory { directory in
                let listener = try UnixSocket.listen(at: directory.appending(component: "a.sock"))
                defer { listener.close() }

                #expect(try listener.accept() == nil)
            }
        }

        @Test func readingReturnsNilWithoutDataAndZeroAfterThePeerShutsDownWriting() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "a.sock")
                let listener = try UnixSocket.listen(at: url)
                defer { listener.close() }
                let client = try UnixSocket.connect(to: url)
                defer { client.close() }
                let server = try Self.acceptConnection(on: listener)
                defer { server.close() }
                var buffer = [UInt8](repeating: 0, count: 16)

                #expect(try buffer.withUnsafeMutableBytes { try server.read(into: $0) } == nil)
                try client.shutdownWriting()
                Self.waitUntilReadable(server)
                #expect(try buffer.withUnsafeMutableBytes { try server.read(into: $0) } == 0)
            }
        }

        @Test func socketFileModeIsOwnerOnly() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "a.sock")
                let listener = try UnixSocket.listen(at: url)
                defer { listener.close() }

                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                #expect(attributes[.posixPermissions] as? Int == 0o600)
            }
        }

        @Test func peerUIDIsTheCurrentUser() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "a.sock")
                let listener = try UnixSocket.listen(at: url)
                defer { listener.close() }
                let client = try UnixSocket.connect(to: url)
                defer { client.close() }
                let server = try Self.acceptConnection(on: listener)
                defer { server.close() }

                #expect(try server.peerUID() == getuid())
                #expect(try client.peerUID() == getuid())
            }
        }

        @Test func writingToAClosedPeerReportsClosedWithoutKillingTheProcess() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "a.sock")
                let listener = try UnixSocket.listen(at: url)
                defer { listener.close() }
                let client = try UnixSocket.connect(to: url)
                defer { client.close() }
                let server = try Self.acceptConnection(on: listener)
                server.close()

                var failure: (any Error)?
                let bytes = Array("data\n".utf8)
                for _ in 0..<10 where failure == nil {
                    do {
                        _ = try bytes.withUnsafeBytes { try client.write($0) }
                    } catch {
                        failure = error
                    }
                }
                #expect(failure as? UnixSocketError == .closed)
            }
        }

        @Test func pathOfExactlyTheMaximumLengthIsAccepted() async throws {
            try await withShortTemporaryDirectory { directory in
                let prefix = directory.path(percentEncoded: false) + "/"
                let name = String(repeating: "s", count: UnixSocket.maximumPathLength - prefix.utf8.count)
                let url = URL(fileURLWithPath: prefix + name)

                let listener = try UnixSocket.listen(at: url)
                listener.close()
            }
        }

        @Test func pathOneByteOverTheMaximumIsRejected() async throws {
            try await withShortTemporaryDirectory { directory in
                let prefix = directory.path(percentEncoded: false) + "/"
                let name = String(repeating: "s", count: UnixSocket.maximumPathLength + 1 - prefix.utf8.count)
                let url = URL(fileURLWithPath: prefix + name)

                #expect(throws: UnixSocketError.pathTooLong) { try UnixSocket.listen(at: url) }
                #expect(throws: UnixSocketError.pathTooLong) { try UnixSocket.connect(to: url) }
                #expect(!FileManager.default.fileExists(atPath: url.path))
            }
        }

        @Test func connectingToAMissingPathFailsWithNoEntry() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "missing.sock")

                #expect(throws: UnixSocketError.connectFailed(ENOENT)) { try UnixSocket.connect(to: url) }
            }
        }

        @Test func connectingToARegularFileFailsWithNotASocket() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = try writeNoteFile("plain", "text", in: directory)

                #expect(throws: UnixSocketError.connectFailed(ENOTSOCK)) { try UnixSocket.connect(to: url) }
            }
        }

        @Test func connectingToAStaleSocketFileIsRefused() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "a.sock")
                try UnixSocket.listen(at: url).close()

                #expect(throws: UnixSocketError.connectFailed(ECONNREFUSED)) { try UnixSocket.connect(to: url) }
            }
        }

        @Test func listeningOnAnOccupiedPathFails() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = try writeNoteFile("plain", "text", in: directory)

                #expect(throws: UnixSocketError.listenFailed(EADDRINUSE)) { try UnixSocket.listen(at: url) }
            }
        }
    }
#endif
