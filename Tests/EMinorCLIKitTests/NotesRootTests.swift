import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NotesRootTests {
    struct Fixture {
        var harness: CLITestHarness
        let standardOutput = TextSink()
        let standardError = TextSink()

        var root: URL
        var home: URL { harness.homeDirectory }
        var currentDirectory: URL { harness.currentDirectory }
        var configURL: URL { ConfigStore(homeDirectory: home).fileURL }

        init(root: URL) {
            self.root = root
            harness = CLITestHarness(root: root)
            harness.currentDirectory = root.appending(path: "work/current", directoryHint: .isDirectory)
        }

        func writeConfig(_ text: String) throws {
            try FileManager.default.createDirectory(
                at: configURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(text.utf8).write(to: configURL)
        }

        func resolve(_ arguments: String..., isJSON: Bool = false) throws -> NotesRoot {
            try resolve(arguments: arguments, isJSON: isJSON)
        }

        func resolve(arguments: [String], isJSON: Bool = false) throws -> NotesRoot {
            let context = harness.makeContext(standardOutput: standardOutput, standardError: standardError)
            return try NotesRoot.resolve(
                GlobalOptions.parse(arguments),
                context: context,
                output: Output(context: context, isJSON: isJSON)
            )
        }
    }

    enum Override: CaseIterable {
        case flag
        case environment

        func apply(_ path: String, to fixture: inout Fixture) -> [String] {
            switch self {
            case .flag:
                return ["--dir", path]
            case .environment:
                fixture.harness.environment[NotesRoot.environmentVariable] = path
                return []
            }
        }
    }

    struct PathForm: Sendable, CustomTestStringConvertible {
        enum Base: Sendable {
            case home
            case currentDirectory
            case parentDirectory
            case none
        }

        var path: String
        var base: Base
        var suffix: String

        var testDescription: String { path }

        func expected(in fixture: Fixture) -> String {
            let basePath =
                switch base {
                case .home: fixture.home.path(percentEncoded: false)
                case .currentDirectory: fixture.currentDirectory.path(percentEncoded: false)
                case .parentDirectory:
                    fixture.currentDirectory.deletingLastPathComponent().path(percentEncoded: false)
                case .none: ""
                }
            return basePath + suffix
        }
    }

    // MARK: Resolution order

    @Test func dirFlagBeatsEnvironmentAndConfig() async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment"]
            try fixture.writeConfig(#"{"notesDir": "/from/config"}"#)

            let notesRoot = try fixture.resolve("--dir", "/from/flag")

            #expect(notesRoot.url.path(percentEncoded: false) == "/from/flag/")
            #expect(notesRoot.source == .flag)
        }
    }

    @Test func environmentBeatsConfig() async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment"]
            try fixture.writeConfig(#"{"notesDir": "/from/config"}"#)

            let notesRoot = try fixture.resolve()

            #expect(notesRoot.url.path(percentEncoded: false) == "/from/environment/")
            #expect(notesRoot.source == .environment)
        }
    }

    @Test func configIsUsedWithoutOverrides() async throws {
        try await withTemporaryRoot { root in
            let fixture = Fixture(root: root)
            try fixture.writeConfig(#"{"notesDir": "~/Notes"}"#)

            let notesRoot = try fixture.resolve()

            #expect(notesRoot.url == fixture.home.appending(path: "Notes", directoryHint: .isDirectory))
            #expect(notesRoot.source == .file)
            expectSameBytes(fixture.standardError.text, "")
        }
    }

    @Test func emptyEnvironmentVariableCountsAsUnset() async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": ""]
            try fixture.writeConfig(#"{"notesDir": "/from/config"}"#)

            let notesRoot = try fixture.resolve()

            #expect(notesRoot.url.path(percentEncoded: false) == "/from/config/")
            #expect(notesRoot.source == .file)
        }
    }

    @Test(arguments: [false, true])
    func noRootAnywhereFailsWithAHint(hasConfigFile: Bool) async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": ""]
            if hasConfigFile {
                try fixture.writeConfig(#"{"fontSize": 16}"#)
            }

            let error = #expect(throws: CLIError.self) { try fixture.resolve() }

            #expect(error?.code == .noNotesRoot)
            #expect(error?.exitCode == 1)
            let message = error?.message ?? ""
            #expect(message.contains("--dir"))
            #expect(message.contains("EMINOR_DIR"))
            #expect(message.contains("eminor config set notesDir"))
        }
    }

    // MARK: Path forms

    @Test(
        arguments: Override.allCases,
        [
            PathForm(path: "~", base: .home, suffix: ""),
            PathForm(path: "~/", base: .home, suffix: ""),
            PathForm(path: "~/Notes", base: .home, suffix: "Notes/"),
            PathForm(path: "~/Notes/work/", base: .home, suffix: "Notes/work/"),
            PathForm(path: "/Users/someone/Notes", base: .none, suffix: "/Users/someone/Notes/"),
            PathForm(path: ".", base: .currentDirectory, suffix: ""),
            PathForm(path: "notes", base: .currentDirectory, suffix: "notes/"),
            PathForm(path: "./notes/work", base: .currentDirectory, suffix: "notes/work/"),
            PathForm(path: "../notes", base: .parentDirectory, suffix: "notes/"),
        ]
    )
    func overridesAcceptHomeAbsoluteAndRelativePaths(override: Override, form: PathForm) async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            let arguments = override.apply(form.path, to: &fixture)

            let notesRoot = try fixture.resolve(arguments: arguments)

            expectSameBytes(notesRoot.url.path(percentEncoded: false), form.expected(in: fixture))
        }
    }

    @Test func emptyDirFlagIsInvalid() async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            fixture.harness.environment = ["EMINOR_DIR": "/from/environment"]

            let error = #expect(throws: CLIError.self) { try fixture.resolve("--dir", "") }

            #expect(error?.code == .invalidArgument)
            #expect(error?.message.contains("--dir") == true)
        }
    }

    @Test(arguments: Override.allCases, ["~user/x", "~user", "~~/x"])
    func otherUsersHomeIsInvalid(override: Override, path: String) async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            let arguments = override.apply(path, to: &fixture)
            let context = fixture.harness.makeContext(
                standardOutput: fixture.standardOutput,
                standardError: fixture.standardError
            )

            let error = #expect(throws: CLIError.self) {
                try NotesRoot.resolve(
                    GlobalOptions.parse(arguments),
                    context: context,
                    output: Output(context: context, isJSON: false)
                )
            }

            #expect(error?.code == .invalidArgument)
            #expect(error?.message.contains("'\(path)'") == true)
            #expect(error?.message.contains(override == .flag ? "--dir" : "EMINOR_DIR") == true)
        }
    }

    // MARK: Config file

    @Test(arguments: Override.allCases)
    func overridesDoNotReadTheConfigFile(override: Override) async throws {
        try await withTemporaryRoot { root in
            var fixture = Fixture(root: root)
            try fixture.writeConfig("not json")
            let arguments = override.apply("/notes", to: &fixture)
            let context = fixture.harness.makeContext(
                standardOutput: fixture.standardOutput,
                standardError: fixture.standardError
            )

            let notesRoot = try NotesRoot.resolve(
                GlobalOptions.parse(arguments),
                context: context,
                output: Output(context: context, isJSON: false)
            )

            #expect(notesRoot.url.path(percentEncoded: false) == "/notes/")
            expectSameBytes(fixture.standardError.text, "")
        }
    }

    @Test(arguments: ["not json", "[]", #"{"notesDir": "/notes""#])
    func invalidConfigFileFailsWithoutOverrides(content: String) async throws {
        try await withTemporaryRoot { root in
            let fixture = Fixture(root: root)
            try fixture.writeConfig(content)

            let error = #expect(throws: CLIError.self) { try fixture.resolve() }

            #expect(error?.code == .configInvalid)
            #expect(error?.exitCode == 1)
        }
    }

    @Test func unreadableConfigFileFailsWithoutOverrides() async throws {
        try await withTemporaryRoot { root in
            let fixture = Fixture(root: root)
            try FileManager.default.createDirectory(at: fixture.configURL, withIntermediateDirectories: true)

            let error = #expect(throws: CLIError.self) { try fixture.resolve() }

            #expect(error?.code == .ioError)
        }
    }

    @Test(
        arguments: [
            (
                #"{"notesDir": "/notes", "fontSize": 99}"#,
                "warning: the config file has an invalid fontSize, so its default is used; "
                    + "fontSize must be a whole number from 10 to 32\n"
            ),
            (
                #"{"version": "1", "notesDir": "/notes"}"#,
                "warning: the config file's version is not a valid version number, so it is read as version 1; "
                    + "set \"version\" to 1\n"
            ),
            (
                #"{"version": 2, "notesDir": "/notes"}"#,
                "warning: the config file was written by a newer version of E Minor, so settings cannot be "
                    + "changed; update E Minor to change them\n"
            ),
        ],
        [false, true]
    )
    func configWarningsGoToStandardErrorAndResolutionSucceeds(
        config: (content: String, warning: String),
        isJSON: Bool
    ) async throws {
        try await withTemporaryRoot { root in
            let fixture = Fixture(root: root)
            try fixture.writeConfig(config.content)

            let notesRoot = try fixture.resolve(isJSON: isJSON)

            #expect(notesRoot.url.path(percentEncoded: false) == "/notes/")
            #expect(notesRoot.source == .file)
            expectSameBytes(fixture.standardError.text, config.warning)
            expectSameBytes(fixture.standardOutput.text, "")
        }
    }

    @Test func everyWarningIsReportedInOrder() async throws {
        try await withTemporaryRoot { root in
            let fixture = Fixture(root: root)
            try fixture.writeConfig(#"{"version": "x", "notesDir": "/notes", "hotkey": "n", "appearance": 1}"#)

            _ = try fixture.resolve()

            expectSameBytes(
                fixture.standardError.text,
                "warning: the config file's version is not a valid version number, so it is read as version 1; "
                    + "set \"version\" to 1\n"
                    + "warning: the config file has an invalid hotkey, so its default is used; "
                    + CLIError.rules(of: .hotkey) + "\n"
                    + "warning: the config file has an invalid appearance, so its default is used; "
                    + CLIError.rules(of: .appearance) + "\n"
            )
        }
    }

    // MARK: Relative paths

    @Test func pathsUnderARootReachedThroughALinkAreRelativeToTheResolvedRoot() async throws {
        try await withTemporaryRoot { root in
            let real = root.appending(path: "real", directoryHint: .isDirectory)
            let link = root.appending(path: "link", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
            let notesRoot = NotesRoot(url: link, source: .flag)

            let trashed = real.appending(path: ".trash/work/Café.md", directoryHint: .notDirectory)

            // On Apple platforms a file URL holds its name decomposed; the relative path keeps the URL's spelling
            expectSameBytes(notesRoot.relativePath(of: trashed), ".trash/work/" + trashed.lastPathComponent)
            expectSameBytes(notesRoot.relativePath(of: real.appending(path: "a.md")), "a.md")
        }
    }

    @Test func pathsOutsideTheRootStayAbsolute() {
        let notesRoot = NotesRoot(url: URL(filePath: "/nonexistent/notes", directoryHint: .isDirectory), source: .flag)

        expectSameBytes(
            notesRoot.relativePath(of: URL(filePath: "/nonexistent/notes-old/a.md")),
            "/nonexistent/notes-old/a.md"
        )
        expectSameBytes(notesRoot.relativePath(of: URL(filePath: "/nonexistent/a.md")), "/nonexistent/a.md")
    }

    // MARK: Store

    @Test func makeStoreDoesNotScanAndOpenStoreDoes() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/a.md", "# A\n", in: root, modified: StoreFixtures.modified)
            let fixture = Fixture(root: root)
            let context = fixture.harness.makeContext(
                standardOutput: fixture.standardOutput,
                standardError: fixture.standardError
            )
            let notesRoot = NotesRoot(url: root, source: .flag)

            let unscanned = notesRoot.makeStore(context: context)
            let scanned = try await notesRoot.openStore(context: context)

            #expect(await unscanned.summaries().isEmpty)
            #expect(await scanned.summaries().map(\.path.description) == ["work/a.md"])
        }
    }

    @Test func openingAMissingRootIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let fixture = Fixture(root: root)
            let context = fixture.harness.makeContext(
                standardOutput: fixture.standardOutput,
                standardError: fixture.standardError
            )
            let notesRoot = NotesRoot(url: root.appending(path: "missing", directoryHint: .isDirectory), source: .flag)

            let error = await #expect(throws: CLIError.self) {
                _ = try await notesRoot.openStore(context: context)
            }

            #expect(error?.code == .ioError)
        }
    }
}
