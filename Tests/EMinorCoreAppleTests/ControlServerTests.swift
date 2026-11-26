#if canImport(Darwin)
    import Darwin
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCoreApple

    // The only tests that wait on real time are the ones that check a timeout: Dispatch timers cannot take a clock
    struct ControlServerTests {
        enum End {
            case endOfStream
            case reset
            case timedOut
        }

        struct Conversation {
            var received = Data()
            var end = End.endOfStream

            var response: ControlResponse? { ControlResponse.parse(received) }
        }

        struct RawClient: Sendable {
            let socket: UnixSocket

            init(connectingTo url: URL) throws {
                socket = try UnixSocket.connect(to: url)
            }

            func close() {
                socket.close()
            }

            // For requests small enough to fit the socket buffer
            func send(_ data: Data) throws {
                let written = try data.withUnsafeBytes { try socket.write($0) }
                #expect(written == data.count)
            }

            func shutdownWriting() throws {
                try socket.shutdownWriting()
            }

            // Blocks in poll, so it runs on a Dispatch queue: a blocked cooperative thread could starve the server's
            // handler tasks
            func converse(send request: Data = Data(), shutdownAfterSending: Bool = false) async -> Conversation {
                await withCheckedContinuation { continuation in
                    DispatchQueue.global().async {
                        continuation.resume(
                            returning: blockingConverse(send: request, shutdownAfterSending: shutdownAfterSending)
                        )
                    }
                }
            }

            // Writes and reads in one loop, so a large request cannot deadlock against a reply
            private func blockingConverse(send request: Data, shutdownAfterSending: Bool) -> Conversation {
                var conversation = Conversation()
                var offset = 0
                var hasShutDown = false
                let deadline = Date.now.addingTimeInterval(5)
                while true {
                    if offset == request.count, shutdownAfterSending, !hasShutDown {
                        // The server may already have answered and closed; the reply is still readable
                        try? socket.shutdownWriting()
                        hasShutDown = true
                    }
                    let remaining = Int32(max(deadline.timeIntervalSinceNow * 1_000, 0))
                    let events = Int16(POLLIN) | (offset < request.count ? Int16(POLLOUT) : 0)
                    var descriptor = pollfd(fd: socket.descriptor, events: events, revents: 0)
                    guard poll(&descriptor, 1, remaining) > 0 else {
                        conversation.end = .timedOut
                        return conversation
                    }
                    if descriptor.revents & Int16(POLLOUT) != 0, offset < request.count {
                        let chunk = request[offset...]
                        do {
                            if let written = try chunk.withUnsafeBytes({ try socket.write($0) }) {
                                offset += written
                            }
                        } catch {
                            offset = request.count
                            hasShutDown = true
                        }
                    }
                    if descriptor.revents & Int16(POLLIN | POLLHUP) != 0 {
                        var buffer = [UInt8](repeating: 0, count: 4_096)
                        do {
                            guard let count = try buffer.withUnsafeMutableBytes({ try socket.read(into: $0) }) else {
                                continue
                            }
                            if count == 0 {
                                return conversation
                            }
                            conversation.received.append(contentsOf: buffer.prefix(count))
                        } catch {
                            conversation.end = .reset
                            return conversation
                        }
                    }
                }
            }
        }

        private static func withServer(
            handler: RecordingControlHandler = RecordingControlHandler(),
            idleTimeout: Duration = .seconds(5),
            allowedUID: uid_t = getuid(),
            _ body: (URL, ControlServer) async throws -> Void
        ) async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let server = ControlServer(
                    socketURL: url,
                    handler: handler,
                    idleTimeout: idleTimeout,
                    allowedUID: allowedUID
                )
                try await server.start()
                do {
                    try await body(url, server)
                } catch {
                    await server.stop()
                    throw error
                }
                await server.stop()
            }
        }

        private static func request(_ text: String) -> Data {
            Data(text.utf8)
        }

        private static func exchange(_ url: URL, _ request: Data) async throws -> Conversation {
            let client = try RawClient(connectingTo: url)
            defer { client.close() }
            return await client.converse(send: request, shutdownAfterSending: true)
        }

        @Test func pingReachesTheHandlerAndGetsItsResult() async throws {
            let handler = RecordingControlHandler()
            try await Self.withServer(handler: handler) { url, _ in
                let conversation = try await Self.exchange(url, ControlCommand.ping.requestLine)

                #expect(conversation.response == .success(ControlResult.ping(app: "test").json))
                #expect(handler.commands == [.ping])
            }
        }

        @Test func noteOpenReachesTheHandlerAndGetsItsResult() async throws {
            let id = try #require(NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"))
            let result = ControlResult.noteOpened(id: id, path: try NotePath("work/a.md"))
            let handler = RecordingControlHandler { _ in .success(result) }
            try await Self.withServer(handler: handler) { url, _ in
                let conversation = try await Self.exchange(url, ControlCommand.noteOpen(ref: "a1b2").requestLine)

                #expect(conversation.response == .success(result.json))
                #expect(handler.commands == [.noteOpen(ref: "a1b2")])
            }
        }

        @Test func handlerErrorsComeBackUnchanged() async throws {
            let error = ControlError(code: .notFound, message: "no note matches a1b2")
            let handler = RecordingControlHandler { _ in .failure(error) }
            try await Self.withServer(handler: handler) { url, _ in
                let conversation = try await Self.exchange(url, ControlCommand.noteOpen(ref: "a1b2").requestLine)

                #expect(conversation.response == .failure(error))
            }
        }

        @Test(arguments: ["{not json\n", "\n", "   \n", "[]\n", "\"ping\"\n"])
        func requestThatIsNotAJSONObjectGetsBadRequest(line: String) async throws {
            let handler = RecordingControlHandler()
            try await Self.withServer(handler: handler) { url, _ in
                let conversation = try await Self.exchange(url, Self.request(line))

                guard case .failure(let error)? = conversation.response else {
                    Issue.record("expected an error reply")
                    return
                }
                #expect(error.code == .badRequest)
                #expect(handler.commands.isEmpty)
            }
        }

        @Test func requestWithoutNewlineIsAnsweredAfterTheClientShutsDownWriting() async throws {
            try await Self.withServer { url, _ in
                let line = ControlCommand.ping.requestLine.dropLast()
                let conversation = try await Self.exchange(url, Data(line))

                #expect(conversation.response == .success(ControlResult.ping(app: "test").json))
            }
        }

        @Test func bytesAfterTheNewlineAreIgnored() async throws {
            let handler = RecordingControlHandler()
            try await Self.withServer(handler: handler) { url, _ in
                let conversation = try await Self.exchange(
                    url,
                    ControlCommand.ping.requestLine + Self.request("garbage\n")
                )

                #expect(conversation.response == .success(ControlResult.ping(app: "test").json))
                #expect(handler.commands == [.ping])
            }
        }

        @Test func requestOfExactlyTheMaximumSizeIsAccepted() async throws {
            let prefix = #"{"args":{"pad":""#
            let suffix = #""},"cmd":"ping","v":1}"#
            let padding = String(
                repeating: "x",
                count: ControlProtocol.maximumRequestSize - prefix.utf8.count - suffix.utf8.count
            )
            let line = Self.request(prefix + padding + suffix + "\n")
            try await Self.withServer { url, _ in
                let conversation = try await Self.exchange(url, line)

                #expect(conversation.response == .success(ControlResult.ping(app: "test").json))
            }
        }

        @Test func requestOneByteOverTheMaximumIsRejected() async throws {
            let line =
                Data(repeating: UInt8(ascii: "x"), count: ControlProtocol.maximumRequestSize + 1) + Self.request("\n")
            let handler = RecordingControlHandler()
            try await Self.withServer(handler: handler) { url, _ in
                let conversation = try await Self.exchange(url, line)

                if conversation.received.isEmpty {
                    #expect(conversation.end == .reset)
                } else {
                    guard case .failure(let error)? = conversation.response else {
                        Issue.record("expected an error reply")
                        return
                    }
                    #expect(error.code == .badRequest)
                }
                #expect(handler.commands.isEmpty)
            }
        }

        @Test func idleClientIsDisconnectedWithoutAReply() async throws {
            try await Self.withServer(idleTimeout: .milliseconds(50)) { url, _ in
                let client = try RawClient(connectingTo: url)
                defer { client.close() }
                let conversation = await client.converse()

                #expect(conversation.received.isEmpty)
                #expect(conversation.end == .endOfStream)
            }
        }

        @Test func slowHandlerStillGetsItsReplyOut() async throws {
            let handler = RecordingControlHandler()
            handler.hold()
            defer { handler.release() }
            // The idle timeout is long enough to survive a loaded scheduler before the request is read, and the
            // wait is twice as long, because only a real delay shows that the timer stops with the request
            try await Self.withServer(handler: handler, idleTimeout: .milliseconds(300)) { url, _ in
                let client = try RawClient(connectingTo: url)
                defer { client.close() }
                try client.send(ControlCommand.ping.requestLine)
                try client.shutdownWriting()
                await handler.waitForCommands(count: 1)
                try await Task.sleep(for: .milliseconds(600))
                handler.release()
                let conversation = await client.converse()

                #expect(conversation.response == .success(ControlResult.ping(app: "test").json))
            }
        }

        @Test func silentClientDoesNotBlockAnotherClient() async throws {
            try await Self.withServer { url, _ in
                let silent = try RawClient(connectingTo: url)
                defer { silent.close() }
                let conversation = try await Self.exchange(url, ControlCommand.ping.requestLine)

                #expect(conversation.response == .success(ControlResult.ping(app: "test").json))
            }
        }

        @Test func peerWithAnotherUIDGetsNoReplyAndTheHandlerSeesNothing() async throws {
            let handler = RecordingControlHandler()
            try await Self.withServer(handler: handler, allowedUID: getuid() &+ 1) { url, _ in
                let conversation = try await Self.exchange(url, ControlCommand.ping.requestLine)

                #expect(conversation.received.isEmpty)
                #expect(handler.commands.isEmpty)
            }
        }

        @Test func clientThatDisconnectsBeforeTheReplyLeavesTheServerServing() async throws {
            let handler = RecordingControlHandler()
            handler.hold()
            try await Self.withServer(handler: handler) { url, _ in
                let leaver = try RawClient(connectingTo: url)
                try leaver.send(ControlCommand.ping.requestLine)
                // The server drops a connection whose peer is gone before it is accepted, so the client leaves only
                // once the handler has the command
                await handler.waitForCommands(count: 1)
                leaver.close()
                handler.release()
                let conversation = try await Self.exchange(url, ControlCommand.ping.requestLine)

                #expect(conversation.response == .success(ControlResult.ping(app: "test").json))
            }
        }

        @Test func stopReturnsWhileAClientSitsIdleAndRemovesTheSocketFile() async throws {
            try await Self.withServer { url, server in
                let idle = try RawClient(connectingTo: url)
                defer { idle.close() }
                try idle.send(Self.request("{"))

                await server.stop()

                #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
                #expect(await idle.converse().received.isEmpty)
            }
        }

        @Test func stopReturnsWhileAHandlerIsHeldAndALaterReleaseWritesNothing() async throws {
            let handler = RecordingControlHandler()
            handler.hold()
            try await Self.withServer(handler: handler) { url, server in
                let client = try RawClient(connectingTo: url)
                defer { client.close() }
                try client.send(ControlCommand.ping.requestLine)
                try client.shutdownWriting()
                await handler.waitForCommands(count: 1)

                await server.stop()
                handler.release()

                let conversation = await client.converse()
                #expect(conversation.received.isEmpty)
                #expect(conversation.end == .endOfStream)
            }
        }

        @Test func startCreatesTheParentDirectoryWithOwnerOnlyAccess() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "sub").appending(component: "c.sock")
                let server = ControlServer(socketURL: url, handler: RecordingControlHandler())
                try await server.start()

                let attributes = try FileManager.default.attributesOfItem(atPath: url.deletingLastPathComponent().path)
                #expect((attributes[.posixPermissions] as? Int) == 0o700)
                await server.stop()
            }
        }

        @Test func startFailsForAPathThatIsTooLong() async throws {
            let url = URL(fileURLWithPath: "/tmp/" + String(repeating: "a", count: 120) + ".sock")
            let server = ControlServer(socketURL: url, handler: RecordingControlHandler())

            await #expect(throws: ControlServerError.pathTooLong) {
                try await server.start()
            }
        }
    }
#endif
