#if canImport(Darwin)
    import Darwin
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Synchronization
    import Testing

    @testable import EMinorCoreApple

    struct ControlConnectionTests {
        @Test func beginAfterCloseTouchesNothingAndReleasesTheDescriptorOnce() async throws {
            try await withShortTemporaryDirectory { directory in
                let url = directory.appending(component: "c.sock")
                let listener = try UnixSocket.listen(at: url)
                defer { listener.close() }
                let client = try UnixSocket.connect(to: url)
                defer { client.close() }
                guard let accepted = try listener.accept() else {
                    Issue.record("the connection was not accepted")
                    return
                }
                let closures = Mutex(0)
                let connection = ControlConnection(
                    socket: accepted,
                    queue: DispatchQueue(label: "test"),
                    handler: RecordingControlHandler(),
                    idleTimeout: .seconds(5),
                    allowedUID: getuid(),
                    onClosed: { _ in closures.withLock { $0 += 1 } }
                )

                // `ControlServer.stop()` can close a connection before the accept loop begins it
                connection.close()
                connection.begin()

                #expect(closures.withLock { $0 } == 1)

                // The peer sees end-of-stream only once the server side descriptor is released
                var byte: UInt8 = 0
                let count = try withUnsafeMutableBytes(of: &byte) { try client.read(into: $0) }
                #expect(count == 0)
            }
        }
    }
#endif
