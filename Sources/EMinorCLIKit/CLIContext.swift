import EMinorCore
import Foundation

#if os(macOS) || os(iOS)
    import EMinorCoreApple
#endif

// Everything a CLI invocation reads from or writes to the outside world, so commands can run in process with test
// doubles
public struct CLIContext: Sendable {
    public var homeDirectory: URL
    public var currentDirectory: URL
    public var environment: [String: String]
    public var readStandardInput: @Sendable () throws -> Data
    public var writeStandardOutput: @Sendable (String) -> Void
    public var writeStandardError: @Sendable (String) -> Void
    public var now: @Sendable () -> Date
    public var timeZone: TimeZone
    public var makeRandom: @Sendable () -> any RandomNumberGenerator & Sendable
    public var fileAccess: any FileAccessCoordinating
    public var contentAvailability: any FileContentAvailability
    // Width for help and usage text; `nil` lets ArgumentParser use the terminal's
    public var terminalColumns: Int?
    // Starts the installed app when the control socket has no listener
    public var launchApp: @Sendable () async throws -> Void
    // Spaces out the pings that wait for a freshly launched app to start serving
    public var pauseBeforeRetry: @Sendable () async -> Void
    // Injectable so tests of unresponsive-app paths do not wait for the real deadlines
    public var controlTimeouts: ControlTimeouts

    public init(
        homeDirectory: URL,
        currentDirectory: URL,
        environment: [String: String],
        readStandardInput: @escaping @Sendable () throws -> Data,
        writeStandardOutput: @escaping @Sendable (String) -> Void,
        writeStandardError: @escaping @Sendable (String) -> Void,
        now: @escaping @Sendable () -> Date,
        timeZone: TimeZone,
        makeRandom: @escaping @Sendable () -> any RandomNumberGenerator & Sendable,
        fileAccess: any FileAccessCoordinating,
        contentAvailability: any FileContentAvailability,
        terminalColumns: Int?,
        launchApp: @escaping @Sendable () async throws -> Void,
        pauseBeforeRetry: @escaping @Sendable () async -> Void,
        controlTimeouts: ControlTimeouts
    ) {
        self.homeDirectory = homeDirectory
        self.currentDirectory = currentDirectory
        self.environment = environment
        self.readStandardInput = readStandardInput
        self.writeStandardOutput = writeStandardOutput
        self.writeStandardError = writeStandardError
        self.now = now
        self.timeZone = timeZone
        self.makeRandom = makeRandom
        self.fileAccess = fileAccess
        self.contentAvailability = contentAvailability
        self.terminalColumns = terminalColumns
        self.launchApp = launchApp
        self.pauseBeforeRetry = pauseBeforeRetry
        self.controlTimeouts = controlTimeouts
    }

    // The context of the running process: its environment, working directory, standard streams, the system clock
    // and time zone
    public static func live() -> CLIContext {
        let fileManager = FileManager.default
        #if os(macOS) || os(iOS)
            let fileAccess: any FileAccessCoordinating = CoordinatedFileAccess()
            let contentAvailability: any FileContentAvailability = DatalessContentAvailability()
        #else
            let fileAccess: any FileAccessCoordinating = PassThroughFileAccess()
            let contentAvailability: any FileContentAvailability = LocalFileContent()
        #endif
        return CLIContext(
            homeDirectory: fileManager.homeDirectoryForCurrentUser,
            currentDirectory: URL(filePath: fileManager.currentDirectoryPath, directoryHint: .isDirectory),
            environment: ProcessInfo.processInfo.environment,
            readStandardInput: { try FileHandle.standardInput.readToEnd() ?? Data() },
            writeStandardOutput: { text in
                // A write that fails, such as to a closed descriptor, has nowhere to be reported. A closed pipe ends
                // the process with SIGPIPE first, as it does for other command-line tools
                try? FileHandle.standardOutput.write(contentsOf: Data(text.utf8))
            },
            writeStandardError: { text in
                // Same as for standard output: a failed diagnostic has nowhere else to go
                try? FileHandle.standardError.write(contentsOf: Data(text.utf8))
            },
            now: { Date.now },
            timeZone: TimeZone.current,
            makeRandom: { SystemRandomNumberGenerator() },
            fileAccess: fileAccess,
            contentAvailability: contentAvailability,
            terminalColumns: nil,
            launchApp: {
                try await AppLauncher.launch(AppLauncher.launchTarget(executableURL: Bundle.main.executableURL))
            },
            pauseBeforeRetry: {
                // A cancelled pause only shortens the wait; the caller's next request reports the outcome
                try? await Task.sleep(for: .milliseconds(100))
            },
            controlTimeouts: ControlTimeouts(reply: .seconds(10), ping: .seconds(1))
        )
    }
}
