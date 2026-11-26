import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct UserPathTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var path: String
        var expected: String

        var testDescription: String { path }
    }

    private static let emptyMessage = "empty path"

    private static func unsupportedMessage(_ path: String) -> String {
        "unsupported \(path)"
    }

    private func resolve(
        _ path: String,
        directoryHint: URL.DirectoryHint,
        in harness: CLITestHarness
    ) throws -> URL {
        try UserPath.resolve(
            path,
            directoryHint: directoryHint,
            emptyMessage: Self.emptyMessage,
            unsupportedMessage: Self.unsupportedMessage(path),
            context: harness.makeContext(standardOutput: TextSink(), standardError: TextSink())
        )
    }

    @Test(arguments: [
        Case(path: "~", expected: "/home"),
        Case(path: "~/", expected: "/home"),
        Case(path: "~/x", expected: "/home/x"),
        Case(path: "~/x/../y", expected: "/home/y"),
        Case(path: "/abs/x", expected: "/abs/x"),
        Case(path: "rel/x", expected: "/work/rel/x"),
        Case(path: "../x", expected: "/x"),
        Case(path: ".", expected: "/work"),
    ])
    func resolvesAgainstHomeAndCurrentDirectory(_ example: Case) throws {
        var harness = CLITestHarness(root: URL(filePath: "/", directoryHint: .isDirectory))
        harness.homeDirectory = URL(filePath: "/home", directoryHint: .isDirectory)
        harness.currentDirectory = URL(filePath: "/work", directoryHint: .isDirectory)

        let url = try resolve(example.path, directoryHint: .notDirectory, in: harness)

        let path = url.path(percentEncoded: false)
        #expect(
            path.hasSuffix("/") && path.count > 1
                ? String(path.dropLast()) == example.expected : path == example.expected
        )
    }

    @Test func directoryHintDecidesTheTrailingSlash() throws {
        var harness = CLITestHarness(root: URL(filePath: "/", directoryHint: .isDirectory))
        harness.homeDirectory = URL(filePath: "/home", directoryHint: .isDirectory)
        harness.currentDirectory = URL(filePath: "/work", directoryHint: .isDirectory)

        for path in ["~/x", "/abs/x", "rel/x"] {
            let directory = try resolve(path, directoryHint: .isDirectory, in: harness)
            let file = try resolve(path, directoryHint: .notDirectory, in: harness)

            #expect(directory.path(percentEncoded: false).hasSuffix("/x/"))
            #expect(file.path(percentEncoded: false).hasSuffix("/x"))
        }
    }

    @Test func emptyPathIsAUsageErrorWithTheCallersMessage() {
        let harness = CLITestHarness(root: URL(filePath: "/", directoryHint: .isDirectory))

        let error = #expect(throws: CLIError.self) {
            try resolve("", directoryHint: .notDirectory, in: harness)
        }

        #expect(error?.code == .invalidArgument)
        #expect(error?.message == Self.emptyMessage)
    }

    @Test(arguments: ["~user/x", "~user", "~x"])
    func otherUsersHomeIsAUsageErrorWithTheCallersMessage(path: String) {
        let harness = CLITestHarness(root: URL(filePath: "/", directoryHint: .isDirectory))

        let error = #expect(throws: CLIError.self) {
            try resolve(path, directoryHint: .isDirectory, in: harness)
        }

        #expect(error?.code == .invalidArgument)
        #expect(error?.message == Self.unsupportedMessage(path))
    }
}
