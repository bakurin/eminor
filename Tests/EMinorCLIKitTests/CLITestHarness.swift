import EMinorCLIKit
import EMinorCore
import EMinorTestSupport
import Foundation
import Synchronization
import Testing

struct CLIRunResult: Sendable {
    var exitCode: Int32
    var standardOutput: String
    var standardError: String

    // Decoded rather than compared as text, so assertions do not depend on the encoder's layout
    func decodedStandardOutput() throws -> Any {
        try JSONSerialization.jsonObject(with: Data(standardOutput.utf8), options: [.fragmentsAllowed])
    }

    // The `error` object that a command run with `--json` prints when it fails
    func errorObject(sourceLocation: SourceLocation = #_sourceLocation) throws -> [String: Any] {
        let object = try #require(try decodedStandardOutput() as? [String: Any], sourceLocation: sourceLocation)
        return try #require(object["error"] as? [String: Any], sourceLocation: sourceLocation)
    }

    func errorCode(sourceLocation: SourceLocation = #_sourceLocation) throws -> String? {
        try errorObject(sourceLocation: sourceLocation)["code"] as? String
    }
}

// Runs the CLI in process against a temporary root: no real home directory, environment, terminal or clock
struct CLITestHarness {
    // 2100-01-01T00:00:00Z: later than any file's modification time, so dates the CLI writes win over the wall clock
    static let now = Date(timeIntervalSince1970: 4_102_444_800)

    var homeDirectory: URL
    var currentDirectory: URL
    var environment: [String: String] = [:]
    var standardInput = Data()
    var timeZone = TimeZone.gmt
    var fileAccess: any FileAccessCoordinating = PassThroughFileAccess()
    var contentAvailability: any FileContentAvailability = LocalFileContent()
    var controlTimeouts = ControlTimeouts(reply: .seconds(10), ping: .seconds(1))
    // Runs in place of starting the app, so a test can bring a server up
    var launchHook: @Sendable () async throws -> Void = {}
    let launches = LaunchCounter()

    init(root: URL) {
        homeDirectory = root.appending(component: "home", directoryHint: .isDirectory)
        currentDirectory = root
    }

    func run(_ arguments: String...) async -> CLIRunResult {
        await run(arguments: arguments)
    }

    func run(arguments: [String]) async -> CLIRunResult {
        let standardOutput = TextSink()
        let standardError = TextSink()
        let exitCode = await CLI.run(
            arguments: arguments,
            context: makeContext(standardOutput: standardOutput, standardError: standardError)
        )
        return CLIRunResult(
            exitCode: exitCode,
            standardOutput: standardOutput.text,
            standardError: standardError.text
        )
    }

    func makeContext(standardOutput: TextSink, standardError: TextSink) -> CLIContext {
        let input = standardInput
        let counter = launches
        let hook = launchHook
        return CLIContext(
            homeDirectory: homeDirectory,
            currentDirectory: currentDirectory,
            environment: environment,
            readStandardInput: { input },
            writeStandardOutput: { standardOutput.append($0) },
            writeStandardError: { standardError.append($0) },
            now: { Self.now },
            timeZone: timeZone,
            makeRandom: { SeededGenerator(seed: 1) },
            fileAccess: fileAccess,
            contentAvailability: contentAvailability,
            terminalColumns: 80,
            launchApp: {
                counter.increment()
                try await hook()
            },
            pauseBeforeRetry: {},
            controlTimeouts: controlTimeouts
        )
    }
}

final class LaunchCounter: Sendable {
    private let value = Mutex(0)

    var count: Int {
        value.withLock { $0 }
    }

    @discardableResult
    func increment() -> Int {
        value.withLock { value in
            value += 1
            return value
        }
    }
}

final class TextSink: Sendable {
    private let buffer = Mutex("")

    var text: String {
        buffer.withLock { $0 }
    }

    func append(_ text: String) {
        buffer.withLock { $0 += text }
    }
}
