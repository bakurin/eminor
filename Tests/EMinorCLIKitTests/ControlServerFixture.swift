#if os(macOS) || os(iOS)
    import EMinorCore
    import EMinorCoreApple
    import EMinorTestSupport
    import Foundation

    @testable import EMinorCLIKit

    // A real control server with a recording handler on the harness's default socket path
    final class ControlServerFixture: Sendable {
        let handler: RecordingControlHandler
        let socketURL: URL
        private let server: ControlServer

        init(
            harness: CLITestHarness,
            handler: RecordingControlHandler = RecordingControlHandler()
        ) throws {
            let context = harness.makeContext(standardOutput: TextSink(), standardError: TextSink())
            socketURL = try ControlSocket.resolve(socket: nil, context: context).url
            self.handler = handler
            server = ControlServer(socketURL: socketURL, handler: handler)
        }

        // Stops the server on every path out of `body`, so a failing expectation cannot leave it listening
        static func with(
            harness: CLITestHarness,
            handler: RecordingControlHandler = RecordingControlHandler(),
            _ body: (ControlServerFixture) async throws -> Void
        ) async throws {
            let fixture = try ControlServerFixture(harness: harness, handler: handler)
            do {
                try await body(fixture)
            } catch {
                await fixture.stop()
                throw error
            }
            await fixture.stop()
        }

        func start() async throws {
            try await server.start()
        }

        func stop() async {
            handler.release()
            await server.stop()
        }
    }
#endif
