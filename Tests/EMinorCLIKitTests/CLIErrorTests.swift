import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

#if os(macOS) || os(iOS)
    import EMinorCoreApple
#endif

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
        .tooLarge(path),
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
        (.textFont, "textFont must be monospaced, proportional or a font family name"),
        (.codeFont, "codeFont must be monospaced or a font family name"),
        (.alwaysOnTop, "alwaysOnTop must be true or false"),
        (.inactiveOpacity, "inactiveOpacity must be a whole number from 20 to 100"),
        (.hideScrollBars, "hideScrollBars must be true or false"),
        (.openNotesIn, "openNotesIn must be visual or markdown"),
        (.formatBar, "formatBar must be true or false"),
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

        #expect(CLIError(thrown: storeError) == CLIError(storeError))
        #expect(CLIError(thrown: configError) == CLIError(configError))
        #expect(CLIError(thrown: settingError) == CLIError(settingError))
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
        let expected: Int32 =
            switch code {
            case .notFound, .ambiguous: 2
            case .appUnreachable: 3
            default: 1
            }

        #expect(CLIError(code: code, message: "m").exitCode == expected)
    }

    @Test func codesAreTheSpecCodes() {
        #expect(
            CLIError.Code.allCases.map(\.rawValue) == [
                "invalid_argument", "no_notes_root", "config_invalid", "not_found", "ambiguous", "name_taken",
                "frontmatter_invalid", "conflict", "io_error", "app_unreachable", "app_error",
            ]
        )
    }

    @Test func ambiguousRefCountsItsMatchesAndAMappedErrorListsNoNotes() {
        let ambiguous = CLIError(.ambiguousRef("4a77", candidates: [Self.path, Self.path]))

        expectSameBytes(ambiguous.message, "'4a77' matches 2 notes; use a longer id suffix or the note's path")
        #expect(ambiguous.candidates == nil)
        #expect(ambiguous.trashed == nil)
    }

    @Test func ioErrorNamesTheOperationAndThePath() {
        let cliError = CLIError(.io(Self.url, reason: "read file"))

        expectSameBytes(
            cliError.message,
            "could not read file at /Users/someone/Notes/work/meeting-notes.md; "
                + "check that it exists and that you have permission to access it"
        )
    }

    private static let socketURL = URL(filePath: "/tmp/eminor-test.sock")
    private static let versionMessage = "E Minor and the eminor command are different versions; update E Minor"

    @Test(arguments: [
        (ControlError.Code.notFound, "no note matches 'x'", CLIError.Code.notFound, Int32(2)),
        (.ambiguous, "'x' matches 2 notes", .ambiguous, 2),
        (.invalidArgument, "ref must not be empty", .invalidArgument, 1),
    ])
    func serverErrorsKeepTheirCodeAndMessage(
        code: ControlError.Code,
        message: String,
        expected: CLIError.Code,
        exitCode: Int32
    ) {
        let cliError = CLIError(ControlError(code: code, message: message))

        #expect(cliError.code == expected)
        #expect(cliError.exitCode == exitCode)
        expectSameBytes(cliError.message, message)
        #expect(cliError.candidates == nil)
    }

    @Test(arguments: [ControlError.Code.unknownCommand, .unsupportedVersion])
    func versionMismatchAsksForAnUpdate(code: ControlError.Code) {
        let cliError = CLIError(ControlError(code: code, message: "unsupported"))

        #expect(cliError.code == .appError)
        #expect(cliError.exitCode == 1)
        expectSameBytes(cliError.message, Self.versionMessage)
    }

    @Test(arguments: [ControlError.Code.badRequest, .internal, .unknown("future_code")])
    func otherServerErrorsAreAppErrorsThatQuoteTheServer(code: ControlError.Code) {
        let cliError = CLIError(ControlError(code: code, message: "the store failed"))

        #expect(cliError.code == .appError)
        #expect(cliError.exitCode == 1)
        expectSameBytes(
            cliError.message,
            "E Minor could not handle the request: the store failed; try again or restart E Minor"
        )
        expectUserFacing(cliError.message)
    }

    @Test func launchAndStartFailuresAreUnreachableWithExitThree() {
        let failures = [
            CLIError.launchFailed(socketURL: Self.socketURL),
            .appDidNotAnswer(),
            .appUnreachable(socketURL: Self.socketURL),
            .unreachableOverride(socketURL: Self.socketURL),
        ]

        for failure in failures {
            #expect(failure.code == .appUnreachable)
            #expect(failure.exitCode == 3)
            expectUserFacing(failure.message)
        }
        expectSameBytes(failures[1].message, "E Minor started but did not answer; try again")
        #expect(failures[0].message.contains("/tmp/eminor-test.sock"))
        #expect(failures[2].message.contains("/tmp/eminor-test.sock"))
        #expect(failures[3].message.contains("/tmp/eminor-test.sock"))
        #expect(failures[3].message.contains("--socket"))
    }

    #if os(macOS) || os(iOS)
        @Test(arguments: [
            (ControlClientError.unreachable, CLIError.Code.appUnreachable, Int32(3)),
            (.connectFailed(ENOTSOCK), .appUnreachable, 3),
            (.timedOut, .appUnreachable, 3),
            (.connectionClosed, .appError, 1),
            (.invalidReply, .appError, 1),
            (.pathTooLong, .invalidArgument, 1),
        ])
        func clientErrorsMapToTheirCodeAndExit(error: ControlClientError, code: CLIError.Code, exitCode: Int32) {
            let cliError = CLIError(error, socketURL: Self.socketURL)

            #expect(cliError.code == code)
            #expect(cliError.exitCode == exitCode)
            expectUserFacing(cliError.message)
        }

        @Test func clientErrorMessagesSayWhatToDo() {
            let unreachable = CLIError(ControlClientError.unreachable, socketURL: Self.socketURL)
            let connectFailed = CLIError(ControlClientError.connectFailed(ENOTSOCK), socketURL: Self.socketURL)

            #expect(unreachable.message.contains("/tmp/eminor-test.sock"))
            #expect(connectFailed.message.contains("/tmp/eminor-test.sock"))
            expectSameBytes(
                CLIError(ControlClientError.timedOut, socketURL: Self.socketURL).message,
                "E Minor did not answer in time; the command may still have taken effect"
            )
            expectSameBytes(
                CLIError(ControlClientError.invalidReply, socketURL: Self.socketURL).message,
                "E Minor could not handle the request: it gave no usable reply; try again or restart E Minor"
            )
            expectSameBytes(
                CLIError(ControlClientError.pathTooLong, socketURL: Self.socketURL).message,
                "the socket path is too long; use a shorter --socket path"
            )
        }
    #endif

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
