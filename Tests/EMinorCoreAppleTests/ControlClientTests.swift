#if canImport(Darwin)
    import Darwin
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCoreApple

    // Only the timeout test waits on real time: poll cannot take a clock
    struct ControlClientTests {
        private static func withServer(
            handler: RecordingControlHandler = RecordingControlHandler(),
            _ body: (URL, ControlServer) async throws -> Void
        ) async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let server = ControlServer(socketURL: url, handler: handler)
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

        // Accepts one connection on a Dispatch queue, lets `serve` act on it, then closes it
        private static func withRawListener(
            at url: URL,
            serve: @escaping @Sendable (UnixSocket) -> Void,
            _ body: () async throws -> Void
        ) async throws {
            let listener = try UnixSocket.listen(at: url)
            defer { listener.close() }
            let served = DispatchSemaphore(value: 0)
            DispatchQueue.global().async {
                var descriptor = pollfd(fd: listener.descriptor, events: Int16(POLLIN), revents: 0)
                if poll(&descriptor, 1, 5_000) > 0, let connection = try? listener.accept() {
                    serve(connection)
                    connection.close()
                }
                served.signal()
            }
            try await body()
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async {
                    _ = served.wait(timeout: .now() + 5)
                    continuation.resume()
                }
            }
        }

        private static func failure(of command: ControlCommand, at url: URL, timeout: Duration = .seconds(10)) async
            -> ControlClientError?
        {
            do {
                _ = try await ControlClient(socketURL: url, replyTimeout: timeout).send(command)
                return nil
            } catch {
                return error
            }
        }

        @Test func successResponseComesBackParsed() async throws {
            try await Self.withServer { url, _ in
                let response = try await ControlClient(socketURL: url).send(.ping)

                #expect(response == .success(ControlResult.ping(app: "test").json))
            }
        }

        @Test func errorResponseComesBackParsed() async throws {
            let error = ControlError(code: .notFound, message: "no note matches a1b2")
            let handler = RecordingControlHandler { _ in .failure(error) }
            try await Self.withServer(handler: handler) { url, _ in
                let response = try await ControlClient(socketURL: url).send(.noteOpen(ref: "a1b2"))

                #expect(response == .failure(error))
            }
        }

        @Test func handlerReceivesTheCommandSent() async throws {
            let handler = RecordingControlHandler()
            try await Self.withServer(handler: handler) { url, _ in
                _ = try await ControlClient(socketURL: url).send(.noteOpen(ref: "a1b2"))
                _ = try await ControlClient(socketURL: url).send(.panelToggle)

                #expect(handler.commands == [.noteOpen(ref: "a1b2"), .panelToggle])
            }
        }

        @Test func concurrentSendsEachGetTheirOwnReply() async throws {
            let handler = RecordingControlHandler { command in
                guard case .noteOpen(let ref, _) = command else {
                    return .success(.ping(app: "test"))
                }
                return .failure(ControlError(code: .notFound, message: ref))
            }
            try await Self.withServer(handler: handler) { url, _ in
                let client = ControlClient(socketURL: url)
                let replies = try await withThrowingTaskGroup(of: (Int, ControlResponse).self) { group in
                    for index in 0..<50 {
                        group.addTask {
                            (index, try await client.send(.noteOpen(ref: "ref\(index)")))
                        }
                    }
                    var collected: [Int: ControlResponse] = [:]
                    for try await (index, response) in group {
                        collected[index] = response
                    }
                    return collected
                }

                #expect(replies.count == 50)
                for (index, response) in replies {
                    #expect(response == .failure(ControlError(code: .notFound, message: "ref\(index)")))
                }
            }
        }

        @Test func missingSocketFileIsUnreachable() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "missing.sock")

                #expect(await Self.failure(of: .ping, at: url) == .unreachable)
            }
        }

        @Test func staleSocketFileIsUnreachable() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "stale.sock")
                UnixSocketTestHelpers.leaveStaleSocket(at: url)

                #expect(await Self.failure(of: .ping, at: url) == .unreachable)
            }
        }

        @Test func regularFileFailsToConnect() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "file")
                try Data("x".utf8).write(to: url)

                #expect(await Self.failure(of: .ping, at: url) == .connectFailed(ENOTSOCK))
            }
        }

        @Test func heldHandlerTimesOut() async throws {
            let handler = RecordingControlHandler()
            handler.hold()
            defer { handler.release() }
            try await Self.withServer(handler: handler) { url, _ in
                let error = await Self.failure(of: .ping, at: url, timeout: .milliseconds(100))
                await handler.waitForCommands(count: 1)

                #expect(error == .timedOut)
                #expect(handler.commands == [.ping])
            }
        }

        @Test func connectionClosedWithoutReplyIsReported() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                try await Self.withRawListener(at: url, serve: { _ in }) {
                    #expect(await Self.failure(of: .ping, at: url) == .connectionClosed)
                }
            }
        }

        @Test(arguments: ["not a response\n", "{\"ok\":true}\n", "{\"ok\":true,\"result\":{}}"])
        func replyThatIsNotAResponseIsInvalid(reply: String) async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let bytes = Array(reply.utf8)
                try await Self.withRawListener(
                    at: url,
                    serve: { connection in
                        _ = try? bytes.withUnsafeBytes { try connection.write($0) }
                    }
                ) {
                    let error = await Self.failure(of: .ping, at: url)

                    // A reply cut off before its newline is a closed connection, not a bad reply
                    #expect(error == (reply.hasSuffix("\n") ? .invalidReply : .connectionClosed))
                }
            }
        }

        @Test func replyOverTheMaximumSizeWithoutANewlineIsInvalid() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let reply = [UInt8](repeating: UInt8(ascii: "x"), count: ControlProtocol.maximumRequestSize + 8_192)
                try await Self.withRawListener(
                    at: url,
                    serve: { connection in
                        var offset = 0
                        let deadline = Date.now.addingTimeInterval(5)
                        while offset < reply.count, Date.now < deadline {
                            do {
                                if let written = try reply[offset...].withUnsafeBytes({ try connection.write($0) }) {
                                    offset += written
                                } else {
                                    var descriptor = pollfd(
                                        fd: connection.descriptor,
                                        events: Int16(POLLOUT),
                                        revents: 0
                                    )
                                    _ = poll(&descriptor, 1, 100)
                                }
                            } catch {
                                return
                            }
                        }
                    }
                ) {
                    #expect(await Self.failure(of: .ping, at: url) == .invalidReply)
                }
            }
        }

        @Test func tooLongPathIsReported() async throws {
            let url = URL(fileURLWithPath: "/tmp/" + String(repeating: "a", count: 120) + ".sock")

            #expect(await Self.failure(of: .ping, at: url) == .pathTooLong)
        }
    }

    enum UnixSocketTestHelpers {
        // Binds a socket and closes it, which leaves the file behind with nothing listening
        static func leaveStaleSocket(at url: URL) {
            guard let socket = try? UnixSocket.listen(at: url) else {
                Issue.record("could not create the socket file")
                return
            }
            socket.close()
        }
    }
#endif
