#if canImport(Darwin)
    import Darwin
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorCoreApple

    struct ControlServerLifecycleTests {
        private static func ping(_ url: URL) async -> ControlResponse? {
            try? await ControlClient(socketURL: url).send(.ping)
        }

        // A live server answers at once; the default deadline is too tight when a busy pool delays the reply
        private static func secondServer(at url: URL) -> ControlServer {
            ControlServer(socketURL: url, handler: RecordingControlHandler(), startupCheckTimeout: .seconds(30))
        }

        private static func startFailure(of server: ControlServer) async -> ControlServerError? {
            do {
                try await server.start()
                return nil
            } catch {
                return error
            }
        }

        private static func mode(of url: URL) throws -> mode_t {
            var info = stat()
            #expect(lstat(url.path(percentEncoded: false), &info) == 0)
            return info.st_mode & 0o7777
        }

        @Test func startCreatesTheDirectoryWithOwnerOnlyAccessAndTheSocket() async throws {
            try await withShortTemporaryDirectory { directory in
                let socketDirectory = directory.appending(component: "d")
                let url = socketDirectory.appending(component: "c.sock")
                let server = ControlServer(socketURL: url, handler: RecordingControlHandler())
                try await server.start()

                #expect(try Self.mode(of: socketDirectory) == 0o700)
                #expect(await Self.ping(url) != nil)
                await server.stop()
            }
        }

        @Test func existingDirectoryKeepsItsPermissions() async throws {
            try await withShortTemporaryDirectory { directory in
                let socketDirectory = directory.appending(component: "d")
                try FileManager.default.createDirectory(
                    at: socketDirectory,
                    withIntermediateDirectories: false,
                    attributes: [.posixPermissions: 0o755]
                )
                let server = ControlServer(
                    socketURL: socketDirectory.appending(component: "c.sock"),
                    handler: RecordingControlHandler()
                )
                try await server.start()

                #expect(try Self.mode(of: socketDirectory) == 0o755)
                await server.stop()
            }
        }

        @Test func staleSocketIsReplaced() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                UnixSocketTestHelpers.leaveStaleSocket(at: url)
                let server = ControlServer(socketURL: url, handler: RecordingControlHandler())
                try await server.start()

                #expect(await Self.ping(url) != nil)
                await server.stop()
            }
        }

        @Test func concurrentStartsOnOneServerStartItOnce() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                // A stale socket makes `start()` suspend while it checks the path
                UnixSocketTestHelpers.leaveStaleSocket(at: url)
                let server = ControlServer(socketURL: url, handler: RecordingControlHandler())

                async let first = Self.startFailure(of: server)
                async let second = Self.startFailure(of: server)
                let failures = await [first, second].compactMap { $0 }

                #expect(failures == [.alreadyStarted])
                #expect(await Self.ping(url) != nil)
                await server.stop()
            }
        }

        @Test func secondServerFailsAndLeavesTheFirstWorking() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let first = ControlServer(socketURL: url, handler: RecordingControlHandler())
                try await first.start()
                let second = Self.secondServer(at: url)

                await #expect(throws: ControlServerError.anotherInstanceRunning) {
                    try await second.start()
                }
                #expect(await Self.ping(url) != nil)
                await second.stop()
                #expect(await Self.ping(url) != nil)
                await first.stop()
            }
        }

        @Test func serverAnsweringPingWithAnErrorStillCountsAsRunning() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let failing = RecordingControlHandler { _ in .failure(ControlError(code: .internal, message: "broken"))
                }
                let first = ControlServer(socketURL: url, handler: failing)
                try await first.start()
                let second = Self.secondServer(at: url)

                await #expect(throws: ControlServerError.anotherInstanceRunning) {
                    try await second.start()
                }
                await first.stop()
            }
        }

        @Test func newServerCanStartAfterStop() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let first = ControlServer(socketURL: url, handler: RecordingControlHandler())
                try await first.start()
                await first.stop()
                let second = ControlServer(socketURL: url, handler: RecordingControlHandler())
                try await second.start()

                #expect(await Self.ping(url) != nil)
                await second.stop()
            }
        }

        @Test func regularFileAtThePathIsLeftUntouched() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let content = Data("keep me".utf8)
                try content.write(to: url)
                let server = ControlServer(socketURL: url, handler: RecordingControlHandler())

                await #expect(throws: ControlServerError.pathOccupied) {
                    try await server.start()
                }
                #expect(try Data(contentsOf: url) == content)
            }
        }

        @Test func socketThatAcceptsButNeverAnswersIsInUse() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let listener = try UnixSocket.listen(at: url)
                defer { listener.close() }
                let server = ControlServer(
                    socketURL: url,
                    handler: RecordingControlHandler(),
                    startupCheckTimeout: .milliseconds(100)
                )

                await #expect(throws: ControlServerError.socketInUse) {
                    try await server.start()
                }
                #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
            }
        }

        @Test func stopLeavesASocketThatReplacedItsFile() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let server = ControlServer(socketURL: url, handler: RecordingControlHandler())
                try await server.start()
                unlink(url.path(percentEncoded: false))
                let replacement = try UnixSocket.listen(at: url)
                defer { replacement.close() }

                await server.stop()

                #expect(FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
            }
        }
    }
#endif
