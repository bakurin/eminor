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
    // Width for help and usage text; `nil` lets ArgumentParser use the terminal's
    public var terminalColumns: Int?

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
        terminalColumns: Int?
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
        self.terminalColumns = terminalColumns
    }

    // The context of the running process: its environment, working directory, standard streams, the system clock
    // and time zone
    public static func live() -> CLIContext {
        let fileManager = FileManager.default
        #if os(macOS) || os(iOS)
            let fileAccess: any FileAccessCoordinating = CoordinatedFileAccess()
        #else
            let fileAccess: any FileAccessCoordinating = PassThroughFileAccess()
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
            terminalColumns: nil
        )
    }
}
