import Foundation
import Testing

@testable import EMinorCLIKit

struct ControlSocketTests {
    private func harness() -> CLITestHarness {
        var harness = CLITestHarness(root: URL(filePath: "/", directoryHint: .isDirectory))
        harness.homeDirectory = URL(filePath: "/home", directoryHint: .isDirectory)
        harness.currentDirectory = URL(filePath: "/work", directoryHint: .isDirectory)
        return harness
    }

    private func resolve(socket: String?, environment: [String: String] = [:]) throws -> ControlSocket {
        var harness = harness()
        harness.environment = environment
        return try ControlSocket.resolve(
            socket: socket,
            context: harness.makeContext(standardOutput: TextSink(), standardError: TextSink())
        )
    }

    @Test func defaultsToTheAppsSocketUnderHome() throws {
        let socket = try resolve(socket: nil)

        #expect(socket.url.path(percentEncoded: false) == "/home/Library/Application Support/EMinor/eminor.sock")
        #expect(socket.isDefault)
    }

    @Test func flagWinsOverEnvironment() throws {
        let socket = try resolve(socket: "/flag.sock", environment: ["EMINOR_SOCKET": "/env.sock"])

        #expect(socket.url.path(percentEncoded: false) == "/flag.sock")
        #expect(!socket.isDefault)
    }

    @Test func environmentWinsOverDefault() throws {
        let socket = try resolve(socket: nil, environment: ["EMINOR_SOCKET": "/env.sock"])

        #expect(socket.url.path(percentEncoded: false) == "/env.sock")
        #expect(!socket.isDefault)
    }

    @Test func emptyEnvironmentCountsAsUnset() throws {
        let socket = try resolve(socket: nil, environment: ["EMINOR_SOCKET": ""])

        #expect(socket.isDefault)
    }

    @Test(arguments: [("~/a.sock", "/home/a.sock"), ("a.sock", "/work/a.sock"), ("../a.sock", "/a.sock")])
    func expandsHomeAndRelativePaths(path: String, expected: String) throws {
        let socket = try resolve(socket: path)

        #expect(socket.url.path(percentEncoded: false) == expected)
    }

    @Test func expandsHomeInEnvironment() throws {
        let socket = try resolve(socket: nil, environment: ["EMINOR_SOCKET": "~/e.sock"])

        #expect(socket.url.path(percentEncoded: false) == "/home/e.sock")
    }

    @Test func emptyFlagIsRejected() {
        let error = #expect(throws: CLIError.self) {
            try resolve(socket: "")
        }

        #expect(error?.code == .invalidArgument)
    }

    @Test func otherUsersHomeIsRejected() {
        let error = #expect(throws: CLIError.self) {
            try resolve(socket: "~bob/a.sock")
        }

        #expect(error?.code == .invalidArgument)
    }
}
