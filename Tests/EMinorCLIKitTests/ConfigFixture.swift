import EMinorCore
import Foundation
import Testing

// A temporary home directory for the config command tests
struct ConfigFixture {
    static let fileValues = """
        {
          "notesDir": "~/Notes/",
          "hotkey": "CMD+shift+space",
          "appearance": "dark",
          "fontSize": 20,
          "hideOnDeactivate": true,
          "textFont": "monospaced",
          "codeFont": "Menlo",
          "alwaysOnTop": false,
          "inactiveOpacity": 60,
          "hideScrollBars": false,
          "openNotesIn": "edit",
          "formatBar": true,
          "custom": "kept"
        }
        """

    static let invalidFontSizeWarning =
        "warning: the config file has an invalid fontSize, so its default is used; "
        + "fontSize must be a whole number from 10 to 32\n"

    var harness: CLITestHarness

    var configURL: URL { ConfigStore(homeDirectory: harness.homeDirectory).fileURL }
    // Without the trailing `/`, as the config commands print paths
    var homePath: String { Self.path(of: harness.homeDirectory) }
    var currentPath: String { Self.path(of: harness.currentDirectory) }

    // A real home directory always exists; the config directories inside it are created by the first write
    init(root: URL) throws {
        harness = CLITestHarness(root: root)
        try FileManager.default.createDirectory(at: harness.homeDirectory, withIntermediateDirectories: true)
    }

    func writeConfig(_ text: String) throws {
        try FileManager.default.createDirectory(
            at: configURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: configURL)
    }

    func configBytes() throws -> Data {
        try Data(contentsOf: configURL)
    }

    func configExists() -> Bool {
        FileManager.default.fileExists(atPath: configURL.path(percentEncoded: false))
    }

    func storedValues() throws -> [String: JSONValue] {
        try #require(try ConfigStore(homeDirectory: harness.homeDirectory).load()).values
    }

    func run(_ arguments: String...) async -> CLIRunResult {
        await harness.run(arguments: ["config"] + arguments)
    }

    private static func path(of directory: URL) -> String {
        let directoryPath = directory.path(percentEncoded: false)
        return directoryPath.hasSuffix("/") ? String(directoryPath.dropLast()) : directoryPath
    }
}
