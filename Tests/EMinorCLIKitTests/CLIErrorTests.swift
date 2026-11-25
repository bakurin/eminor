import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct CLIErrorTests {
    private struct UnexpectedError: Error, CustomStringConvertible {
        var description: String { "UnexpectedError: secret note text" }
    }

    private static let path = (try? NotePath("work/meeting-notes.md")) ?? placeholderPath()
    private static let url = URL(filePath: "/Users/someone/Notes/work/meeting-notes.md")

    private static let storeErrors: [StoreError] = [
        .invalidPath("../x"),
        .notFound(path),
        .nameTaken(path),
        .conflict(path),
        .invalidEncoding(path),
        .io(url, reason: "read file"),
        .unknownRef("4a77"),
        .ambiguousRef("4a77", candidates: [path]),
        .frontmatterInvalid(path),
    ]

    private static let configErrors: [ConfigError] = [
        .invalidJSON,
        .notAnObject,
        .newerVersion,
        .readFailed(url),
        .writeFailed(url),
    ]

    private static let typeNames = [
        "StoreError", "ConfigError", "SettingValueError", "NoteEditError", "TagError", "CLIError", "NotePath",
        "SettingKey", "EMinor", "Optional(", "file://",
    ]

    @Test(arguments: storeErrors)
    func storeErrorMapsToItsCode(error: StoreError) {
        let cliError = CLIError(error)

        #expect(cliError.code.rawValue == error.code)
        expectUserFacing(cliError.message)
    }

    @Test(arguments: configErrors)
    func configErrorMapsToItsCode(error: ConfigError) {
        let cliError = CLIError(error)

        #expect(cliError.code.rawValue == error.code)
        expectUserFacing(cliError.message)
    }

    @Test(arguments: [
        (SettingKey.notesDirectory, "notesDir must be ~, a path starting with ~/, or an absolute path"),
        (
            .hotkey,
            "hotkey must be empty, to disable it, or a shortcut such as ctrl+opt+n: modifiers (ctrl, opt, shift, "
                + "cmd) joined by '+', including at least one of ctrl, opt and cmd, then one key (a-z, 0-9, f1-f20, "
                + "space, return, tab, escape, up, down, left, right)"
        ),
        (.appearance, "appearance must be system, light or dark"),
        (.fontSize, "fontSize must be a whole number from 10 to 32"),
        (.hideOnDeactivate, "hideOnDeactivate must be true or false"),
        (.editorFont, "editorFont must be monospaced or proportional"),
    ])
    func settingValueErrorStatesTheKeysRules(key: SettingKey, message: String) {
        let error = SettingValueError.invalidValue(key)
        let cliError = CLIError(error)

        #expect(cliError.code.rawValue == error.code)
        #expect(cliError.code == .invalidArgument)
        expectSameBytes(cliError.message, message)
    }

    @Test func settingValueErrorsCoverEveryKey() {
        let messages = SettingKey.allCases.map { CLIError(SettingValueError.invalidValue($0)).message }

        for (key, message) in zip(SettingKey.allCases, messages) {
            #expect(message.hasPrefix("\(key.rawValue) must be "))
        }
    }

    @Test func noteEditErrorNamesThePath() {
        let error = NoteEditError.frontmatterInvalid
        let cliError = CLIError(error, path: Self.path)

        #expect(cliError.code.rawValue == error.code)
        #expect(cliError.message.contains("work/meeting-notes.md"))
        expectUserFacing(cliError.message)
    }

    @Test(arguments: [
        (TagError.empty, "#", "'#' is not a valid tag: it is empty; tags use letters, numbers, '_', '/' and '-'"),
        (
            .invalidCharacter("!"),
            "#urgent!",
            "'#urgent!' is not a valid tag: '!' is not allowed; tags use letters, numbers, '_', '/' and '-'"
        ),
    ])
    func tagErrorIsAnInvalidArgumentNamingTheTag(error: TagError, tag: String, message: String) {
        let cliError = CLIError(error, tag: tag)

        #expect(cliError.code == .invalidArgument)
        expectSameBytes(cliError.message, message)
    }

    @Test func thrownCoreErrorsMapAsTheirTypedForms() {
        let storeError = StoreError.conflict(Self.path)
        let configError = ConfigError.invalidJSON
        let settingError = SettingValueError.invalidValue(.fontSize)
        let usageError = CLIError.usage("bad")

        #expect(CLIError(thrown: storeError) == CLIError(storeError))
        #expect(CLIError(thrown: configError) == CLIError(configError))
        #expect(CLIError(thrown: settingError) == CLIError(settingError))
        #expect(CLIError(thrown: usageError) == usageError)
    }

    @Test func unexpectedErrorIsAnIOErrorThatHidesItsDescription() {
        let cliError = CLIError(thrown: UnexpectedError())

        #expect(cliError.code == .ioError)
        #expect(cliError.exitCode == 1)
        #expect(!cliError.message.contains("secret"))
        expectUserFacing(cliError.message)
    }

    @Test(arguments: CLIError.Code.allCases)
    func refErrorsExitWithTwoAndEverythingElseWithOne(code: CLIError.Code) {
        let expected: Int32 = code == .notFound || code == .ambiguous ? 2 : 1

        #expect(CLIError(code: code, message: "m").exitCode == expected)
    }

    @Test func codesAreTheSpecCodes() {
        #expect(
            CLIError.Code.allCases.map(\.rawValue) == [
                "invalid_argument", "no_notes_root", "config_invalid", "not_found", "ambiguous", "name_taken",
                "frontmatter_invalid", "conflict", "io_error",
            ]
        )
    }

    @Test func ambiguousRefKeepsItsCandidatesAndOtherErrorsHaveNone() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "a", in: root, modified: StoreFixtures.modified)
            let summaries = try await StoreFixtures.summaries(in: root)
            let candidates = Array(summaries.values)

            let ambiguous = CLIError(.ambiguousRef("4a77", candidates: [Self.path, Self.path]), candidates: candidates)
            let notFound = CLIError(.unknownRef("4a77"), candidates: candidates)

            #expect(ambiguous.candidates == candidates)
            expectSameBytes(ambiguous.message, "'4a77' matches 2 notes; use a longer id suffix or the note's path")
            #expect(notFound.candidates == nil)
            #expect(ambiguous.trashed == nil)
        }
    }

    @Test func ioErrorNamesTheOperationAndThePath() {
        let cliError = CLIError(.io(Self.url, reason: "read file"))

        expectSameBytes(
            cliError.message,
            "could not read file at /Users/someone/Notes/work/meeting-notes.md; "
                + "check that it exists and that you have permission to access it"
        )
    }

    private func expectUserFacing(_ message: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!message.isEmpty, sourceLocation: sourceLocation)
        for name in Self.typeNames {
            #expect(!message.contains(name), "message names \(name)", sourceLocation: sourceLocation)
        }
    }

    private static func placeholderPath() -> NotePath {
        preconditionFailure("work/meeting-notes.md is a valid note path")
    }
}
