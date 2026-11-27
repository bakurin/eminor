import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct ConfigStoreTests {
    private static let handFormatted = """
        {"fontSize":12,
            "futureFlag": true,   "version": 1}
        """

    // Root ignores permission bits, so a read-only directory blocks nobody
    private static let isRoot = getuid() == 0

    // MARK: - Path

    @Test func fileIsInConfigDirectoryUnderHome() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let store = ConfigStore(homeDirectory: home)
        #expect(store.fileURL.path(percentEncoded: false) == "/Users/someone/.config/eminor/config.json")
    }

    // MARK: - Load

    @Test func loadOfMissingFileIsNil() throws {
        try withTemporaryHome { home in
            let file = try ConfigStore(homeDirectory: home).load()
            #expect(file == nil)
        }
    }

    @Test func loadParsesFile() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig("{\"fontSize\": 12, \"futureFlag\": true}", to: store)
            let file = try #require(try store.load())
            #expect(file.values == ["fontSize": .integer(12), "futureFlag": .bool(true)])
        }
    }

    @Test func loadOfInvalidJSONFails() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig("{", to: store)
            #expect(throws: ConfigError.invalidJSON) {
                try store.load()
            }
        }
    }

    @Test func loadOfDirectoryAtFilePathFailsToRead() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
            #expect(throws: ConfigError.readFailed(store.fileURL)) {
                try store.load()
            }
        }
    }

    @Test func loadFailsToReadWhenDotConfigIsAFile() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try Data("x".utf8).write(to: dotConfigDirectory(of: store))
            #expect(throws: ConfigError.readFailed(store.fileURL)) {
                try store.load()
            }
        }
    }

    @Test func loadOfSymbolicLinkLoopFailsToRead() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try makeSymbolicLinkLoop(for: store)
            #expect(throws: ConfigError.readFailed(store.fileURL)) {
                try store.load()
            }
        }
    }

    // MARK: - Update

    @Test func updateCreatesMissingDirectoriesAndFile() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            let result = try store.update { file in
                try file.set(.fontSize, to: "20")
            }
            #expect(result.values == ["fontSize": .integer(20)])
            expectSameBytes(try readConfig(of: store), try utf8String(result.serialized()))
            #expect(try mode(of: configDirectory(of: store)) == 0o700)

            let reference = home.appending(path: "reference", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: reference, withIntermediateDirectories: false)
            #expect(try mode(of: dotConfigDirectory(of: store)) == mode(of: reference))
        }
    }

    @Test func updateKeepsModesOfExistingDirectories() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(
                at: dotConfigDirectory(of: store),
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o751]
            )
            try FileManager.default.createDirectory(
                at: configDirectory(of: store),
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o755]
            )
            try store.update { file in
                try file.set(.fontSize, to: "20")
            }
            #expect(try mode(of: dotConfigDirectory(of: store)) == 0o751)
            #expect(try mode(of: configDirectory(of: store)) == 0o755)
        }
    }

    @Test func updateCreatesOnlyTheMissingConfigDirectory() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(
                at: dotConfigDirectory(of: store),
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o751]
            )
            try store.update { file in
                try file.set(.fontSize, to: "20")
            }
            #expect(try mode(of: dotConfigDirectory(of: store)) == 0o751)
            #expect(try mode(of: configDirectory(of: store)) == 0o700)
        }
    }

    @Test func updateKeepsModeOfExistingFile() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig(Self.handFormatted, to: store)
            try setMode(0o600, of: store.fileURL)
            try store.update { file in
                try file.set(.fontSize, to: "20")
            }
            #expect(try mode(of: store.fileURL) == 0o600)
        }
    }

    @Test func updateKeepsPreviousValuesAndUnknownKeys() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig("{\"appearance\": \"Dark\", \"futureFlag\": [1, {\"a\": null}]}", to: store)
            try store.update { file in
                try file.set(.fontSize, to: "20")
            }
            let result = try store.update { file in
                try file.set(.hotkey, to: "CMD+SHIFT+SPACE")
            }
            let expected = """
                {
                  "appearance" : "Dark",
                  "fontSize" : 20,
                  "futureFlag" : [
                    1,
                    {
                      "a" : null
                    }
                  ],
                  "hotkey" : "shift+cmd+space",
                  "version" : 1
                }

                """
            expectSameBytes(try readConfig(of: store), expected)
            #expect(try store.load() == result)
        }
    }

    enum Change: CaseIterable, Sendable {
        case set
        case unset
    }

    @Test(arguments: Change.allCases)
    func everyWriteKeepsUnknownKeysAndUntouchedInvalidValues(change: Change) throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig(
                "{\"appearance\": \"Dark\", \"fontSize\": 12, \"futureFlag\": [1, {\"a\": null}], \"version\": \"1\"}",
                to: store
            )
            try store.update { file in
                switch change {
                case .set:
                    try file.set(.fontSize, to: "20")
                case .unset:
                    file.unset(.fontSize)
                }
            }
            let fontSizeLine = change == .set ? "  \"fontSize\" : 20,\n" : ""
            let expected =
                "{\n  \"appearance\" : \"Dark\",\n" + fontSizeLine
                + "  \"futureFlag\" : [\n    1,\n    {\n      \"a\" : null\n    }\n  ],\n  \"version\" : \"1\"\n}\n"
            expectSameBytes(try readConfig(of: store), expected)
        }
    }

    @Test func updateWithoutChangeCreatesNothing() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            let result = try store.update { file in
                file.unset(.fontSize)
            }
            #expect(result == ConfigFile())
            let homeEntries = try entries(of: home)
            #expect(homeEntries.isEmpty)
        }
    }

    @Test func updateWithoutChangeLeavesHandFormattedFileAsIs() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig(Self.handFormatted, to: store)
            try store.update { file in
                try file.set(.fontSize, to: "12")
                file.unset(.appearance)
            }
            expectSameBytes(try readConfig(of: store), Self.handFormatted)
        }
    }

    @Test func updateStoresCanonicallyEquivalentValueAsTyped() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig("{\"notesDir\": \"/Users/x/Caf\u{00E9}\", \"version\": 1}", to: store)
            try store.update { file in
                try file.set(.notesDirectory, to: "/Users/x/Cafe\u{0301}")
            }
            expectSameBytes(
                try readConfig(of: store),
                "{\n  \"notesDir\" : \"/Users/x/Cafe\u{0301}\",\n  \"version\" : 1\n}\n"
            )
        }
    }

    @Test func updateRefusesChangeThatMakesDocumentNewer() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig(Self.handFormatted, to: store)
            #expect(throws: ConfigError.newerVersion) {
                try store.update { file in
                    file = try ConfigFile(parsing: Data("{\"version\": 2}".utf8))
                }
            }
            expectSameBytes(try readConfig(of: store), Self.handFormatted)
        }
    }

    @Test(arguments: [
        ("{\"fontSize\": ", ConfigError.invalidJSON),
        ("[{\"fontSize\": 12}]", .notAnObject),
        ("{\"version\": 2, \"fontSize\": 12}", .newerVersion),
        ("{\"version\": 1.5}", .newerVersion),
    ])
    func updateRefusesInvalidFile(text: String, expected: ConfigError) throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig(text, to: store)
            var isChangeApplied = false
            #expect(throws: expected) {
                try store.update { file in
                    isChangeApplied = true
                    try file.set(.fontSize, to: "20")
                }
            }
            #expect(!isChangeApplied)
            expectSameBytes(try readConfig(of: store), text)
        }
    }

    @Test func updatePassesChangeErrorThroughAndLeavesFileAsIs() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig(Self.handFormatted, to: store)
            #expect(throws: SettingValueError.invalidValue(.fontSize)) {
                try store.update { file in
                    file.unset(.hotkey)
                    try file.set(.fontSize, to: "+14")
                }
            }
            expectSameBytes(try readConfig(of: store), Self.handFormatted)
        }
    }

    @Test func throwingChangeWithoutFileCreatesNoDirectories() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            #expect(throws: SettingValueError.invalidValue(.appearance)) {
                try store.update { file in
                    try file.set(.appearance, to: "Dark")
                }
            }
            let homeEntries = try entries(of: home)
            #expect(homeEntries.isEmpty)
        }
    }

    @Test func updateOfUnreadableFileFails() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
            var isChangeApplied = false
            #expect(throws: ConfigError.readFailed(store.fileURL)) {
                try store.update { file in
                    isChangeApplied = true
                    try file.set(.fontSize, to: "20")
                }
            }
            #expect(!isChangeApplied)
        }
    }

    @Test func updateFailsToReadWhenDotConfigIsAFile() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try Data("x".utf8).write(to: dotConfigDirectory(of: store))
            #expect(throws: ConfigError.readFailed(store.fileURL)) {
                try store.update { file in
                    try file.set(.fontSize, to: "20")
                }
            }
            expectSameBytes(try utf8String(Data(contentsOf: dotConfigDirectory(of: store))), "x")
        }
    }

    @Test(.disabled(if: isRoot, "root can write into a read-only directory"))
    func updateFailsToWriteIntoReadOnlyDirectory() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(at: configDirectory(of: store), withIntermediateDirectories: true)
            try setMode(0o500, of: configDirectory(of: store))
            defer {
                // Without write permission the temporary home could not be removed
                try? setMode(0o700, of: configDirectory(of: store))
            }
            #expect(throws: ConfigError.writeFailed(store.fileURL)) {
                try store.update { file in
                    try file.set(.fontSize, to: "20")
                }
            }
            #expect(try entries(of: configDirectory(of: store)).isEmpty)
        }
    }

    @Test func updateLeavesNoTemporaryFiles() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try store.update { file in
                try file.set(.fontSize, to: "20")
            }
            try store.update { file in
                try file.set(.fontSize, to: "21")
            }
            #expect(try entries(of: configDirectory(of: store)) == ["config.json"])
        }
    }

    // MARK: - Symbolic links

    @Test(arguments: [true, false])
    func updateWritesThroughSymbolicLink(isRelative: Bool) throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            let dotfiles = home.appending(path: "dot files %20", directoryHint: .isDirectory)
            let target = dotfiles.appending(path: "eminor.json", directoryHint: .notDirectory)
            try FileManager.default.createDirectory(at: dotfiles, withIntermediateDirectories: false)
            try Data(Self.handFormatted.utf8).write(to: target)
            try setMode(0o600, of: target)
            try FileManager.default.createDirectory(at: configDirectory(of: store), withIntermediateDirectories: true)
            let destination = isRelative ? "../../dot files %20/eminor.json" : target.path(percentEncoded: false)
            try FileManager.default.createSymbolicLink(
                atPath: store.fileURL.path(percentEncoded: false),
                withDestinationPath: destination
            )

            let result = try store.update { file in
                try file.set(.fontSize, to: "20")
            }

            #expect(try linkDestination(of: store.fileURL) == destination)
            expectSameBytes(try utf8String(Data(contentsOf: target)), try utf8String(result.serialized()))
            #expect(try mode(of: target) == 0o600)
            #expect(try store.load() == result)
            #expect(try entries(of: configDirectory(of: store)) == ["config.json"])
            #expect(try entries(of: dotfiles) == ["eminor.json"])
        }
    }

    @Test func updateWritesThroughChainOfSymbolicLinksInDifferentDirectories() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            let storeDirectory = home.appending(path: "store", directoryHint: .isDirectory)
            let dotfiles = home.appending(path: "dot files", directoryHint: .isDirectory)
            for directory in [storeDirectory, dotfiles, configDirectory(of: store)] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let target = storeDirectory.appending(path: "target.json", directoryHint: .notDirectory)
            try Data(Self.handFormatted.utf8).write(to: target)
            let middle = dotfiles.appending(path: "link.json", directoryHint: .notDirectory)
            try FileManager.default.createSymbolicLink(
                atPath: middle.path(percentEncoded: false),
                withDestinationPath: "../store/target.json"
            )
            try FileManager.default.createSymbolicLink(
                atPath: store.fileURL.path(percentEncoded: false),
                withDestinationPath: "../../dot files/link.json"
            )

            let result = try store.update { file in
                try file.set(.fontSize, to: "20")
            }

            #expect(try linkDestination(of: store.fileURL) == "../../dot files/link.json")
            #expect(try linkDestination(of: middle) == "../store/target.json")
            expectSameBytes(try utf8String(Data(contentsOf: target)), try utf8String(result.serialized()))
            #expect(try entries(of: storeDirectory) == ["target.json"])
            #expect(try entries(of: dotfiles) == ["link.json"])
        }
    }

    @Test func danglingSymbolicLinkLoadsAsMissingAndIsNotReplaced() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(at: configDirectory(of: store), withIntermediateDirectories: true)
            let destination = "../../dotfiles/eminor.json"
            try FileManager.default.createSymbolicLink(
                atPath: store.fileURL.path(percentEncoded: false),
                withDestinationPath: destination
            )

            #expect(try store.load() == nil)
            #expect(throws: ConfigError.writeFailed(store.fileURL)) {
                try store.update { file in
                    try file.set(.fontSize, to: "20")
                }
            }
            #expect(try linkDestination(of: store.fileURL) == destination)
            #expect(try entries(of: configDirectory(of: store)) == ["config.json"])
            #expect(
                !FileManager.default.fileExists(atPath: home.appending(path: "dotfiles").path(percentEncoded: false))
            )
        }
    }

    @Test func updateOfSymbolicLinkLoopFailsToRead() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try makeSymbolicLinkLoop(for: store)
            #expect(throws: ConfigError.readFailed(store.fileURL)) {
                try store.update { file in
                    try file.set(.fontSize, to: "20")
                }
            }
            #expect(try linkDestination(of: store.fileURL) == "loop.json")
        }
    }

    @Test func updateWritesThroughSymbolicLinkToConfigDirectory() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            let linkedDirectory = try makeLinkedConfigDirectory(for: store, in: home)
            let target = linkedDirectory.appending(path: "config.json", directoryHint: .notDirectory)
            try Data(Self.handFormatted.utf8).write(to: target)

            let result = try store.update { file in
                try file.set(.fontSize, to: "20")
            }

            #expect(try linkDestination(of: configDirectoryLink(of: store)) == "../dotfiles/eminor")
            expectSameBytes(try utf8String(Data(contentsOf: target)), try utf8String(result.serialized()))
            #expect(try entries(of: linkedDirectory) == ["config.json"])
        }
    }

    @Test func updateCreatesFileInLinkedConfigDirectory() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            let linkedDirectory = try makeLinkedConfigDirectory(for: store, in: home)

            let result = try store.update { file in
                try file.set(.fontSize, to: "20")
            }

            #expect(try linkDestination(of: configDirectoryLink(of: store)) == "../dotfiles/eminor")
            let target = linkedDirectory.appending(path: "config.json", directoryHint: .notDirectory)
            expectSameBytes(try utf8String(Data(contentsOf: target)), try utf8String(result.serialized()))
        }
    }

    @Test func danglingSymbolicLinkToConfigDirectoryIsNotReplaced() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(
                at: dotConfigDirectory(of: store),
                withIntermediateDirectories: false
            )
            try FileManager.default.createSymbolicLink(
                atPath: configDirectoryLink(of: store).path(percentEncoded: false),
                withDestinationPath: "../dotfiles/eminor"
            )

            #expect(try store.load() == nil)
            #expect(throws: ConfigError.writeFailed(configDirectory(of: store))) {
                try store.update { file in
                    try file.set(.fontSize, to: "20")
                }
            }
            #expect(try linkDestination(of: configDirectoryLink(of: store)) == "../dotfiles/eminor")
            #expect(try entries(of: home) == [".config"])
        }
    }

    // MARK: - createIfMissing

    @Test func createIfMissingWritesVersionOnlyDocument() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            #expect(try store.createIfMissing())
            expectSameBytes(try readConfig(of: store), try utf8String(ConfigFile().serialized()))
            expectSameBytes(try readConfig(of: store), try utf8String(store.update { _ in }.serialized()))
            #expect(try mode(of: configDirectory(of: store)) == 0o700)
            #expect(try !store.createIfMissing())
        }
    }

    @Test(arguments: [
        #"{"fontSize": 20}"#,
        "not json",
        #"{"version": 99}"#,
    ])
    func createIfMissingLeavesExistingFileAlone(text: String) throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try writeConfig(text, to: store)
            #expect(try !store.createIfMissing())
            expectSameBytes(try readConfig(of: store), text)
        }
    }

    @Test func createIfMissingThrowsForDanglingSymbolicLink() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(at: configDirectory(of: store), withIntermediateDirectories: true)
            let destination = "../../dotfiles/eminor.json"
            try FileManager.default.createSymbolicLink(
                atPath: store.fileURL.path(percentEncoded: false),
                withDestinationPath: destination
            )
            #expect(throws: ConfigError.writeFailed(store.fileURL)) {
                try store.createIfMissing()
            }
            #expect(try linkDestination(of: store.fileURL) == destination)
            #expect(try entries(of: configDirectory(of: store)) == ["config.json"])
        }
    }

    @Test func createIfMissingLeavesLinkToExistingFileAlone() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(at: configDirectory(of: store), withIntermediateDirectories: true)
            let target = home.appending(path: "elsewhere.json")
            try Data(#"{"fontSize": 20}"#.utf8).write(to: target)
            try FileManager.default.createSymbolicLink(
                atPath: store.fileURL.path(percentEncoded: false),
                withDestinationPath: target.path(percentEncoded: false)
            )
            #expect(try !store.createIfMissing())
            expectSameBytes(try utf8String(Data(contentsOf: target)), #"{"fontSize": 20}"#)
            #expect(try linkDestination(of: store.fileURL) == target.path(percentEncoded: false))
        }
    }

    @Test func createIfMissingLeavesDirectoryAtFilePathAlone() throws {
        try withTemporaryHome { home in
            let store = ConfigStore(homeDirectory: home)
            try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
            #expect(try !store.createIfMissing())
            var isDirectory: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: store.fileURL.path, isDirectory: &isDirectory))
            #expect(isDirectory.boolValue)
            #expect(try FileManager.default.contentsOfDirectory(atPath: store.fileURL.path).isEmpty)
        }
    }

    // MARK: - Helpers

    private func withTemporaryHome(_ body: (URL) throws -> Void) throws {
        let home = FileManager.default.temporaryDirectory.appending(
            path: "ConfigStoreTests-\(UUID().uuidString)",
            directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        defer {
            // Leftovers in the temporary directory do not affect other tests, which each use a fresh home
            try? FileManager.default.removeItem(at: home)
        }
        try body(home)
    }

    private func configDirectory(of store: ConfigStore) -> URL {
        store.fileURL.deletingLastPathComponent()
    }

    private func dotConfigDirectory(of store: ConfigStore) -> URL {
        configDirectory(of: store).deletingLastPathComponent()
    }

    // Without a trailing slash, so link calls act on the link itself rather than on the directory it names
    private func configDirectoryLink(of store: ConfigStore) -> URL {
        dotConfigDirectory(of: store).appending(path: "eminor", directoryHint: .notDirectory)
    }

    private func writeConfig(_ text: String, to store: ConfigStore) throws {
        try FileManager.default.createDirectory(at: configDirectory(of: store), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: store.fileURL)
    }

    private func readConfig(of store: ConfigStore) throws -> String {
        try utf8String(try Data(contentsOf: store.fileURL))
    }

    // Lenient decoding would turn invalid bytes into U+FFFD before the comparison sees them
    private func utf8String(_ data: Data) throws -> String {
        try #require(String(validating: data, as: UTF8.self))
    }

    private func mode(of url: URL) throws -> Int? {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return (attributes[.posixPermissions] as? NSNumber)?.intValue
    }

    private func setMode(_ mode: Int, of url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path(percentEncoded: false))
    }

    private func linkDestination(of url: URL) throws -> String {
        try FileManager.default.destinationOfSymbolicLink(atPath: url.path(percentEncoded: false))
    }

    private func entries(of directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).sorted()
    }

    private func makeSymbolicLinkLoop(for store: ConfigStore) throws {
        let directory = configDirectory(of: store)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: directory.appending(path: "loop.json").path(percentEncoded: false),
            withDestinationPath: "config.json"
        )
        try FileManager.default.createSymbolicLink(
            atPath: store.fileURL.path(percentEncoded: false),
            withDestinationPath: "loop.json"
        )
    }

    // `~/.config/eminor` as a link to `~/dotfiles/eminor`, as dotfiles managers create it
    private func makeLinkedConfigDirectory(for store: ConfigStore, in home: URL) throws -> URL {
        let linkedDirectory = home.appending(path: "dotfiles/eminor", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: linkedDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dotConfigDirectory(of: store), withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(
            atPath: configDirectoryLink(of: store).path(percentEncoded: false),
            withDestinationPath: "../dotfiles/eminor"
        )
        return linkedDirectory
    }
}
