import EMinorCore
import Foundation

#if os(macOS) || os(iOS)
    import EMinorCoreApple
#endif

// Every failure a command reports: the spec's stable code, the exit code and a message for the user
struct CLIError: Error, Equatable {
    enum Code: String, CaseIterable, Sendable {
        case invalidArgument = "invalid_argument"
        case noNotesRoot = "no_notes_root"
        case configInvalid = "config_invalid"
        case notFound = "not_found"
        case ambiguous
        case nameTaken = "name_taken"
        case frontmatterInvalid = "frontmatter_invalid"
        case conflict
        case ioError = "io_error"
        case appUnreachable = "app_unreachable"
        case appError = "app_error"
    }

    let code: Code
    let message: String
    // Set for `ambiguous` only: the notes the ref matched, sorted by path
    var candidates: [NoteSummary]?
    // Set when a removal stops after trashing some notes
    var trashed: [TrashedNote]?
    // Set when `note new --open` created the note but could not open it
    var note: NoteJSON?

    var exitCode: Int32 {
        switch code {
        case .notFound, .ambiguous:
            2
        case .appUnreachable:
            3
        default:
            1
        }
    }

    init(code: Code, message: String) {
        self.code = code
        self.message = message
    }

    init(_ error: StoreError) {
        switch error {
        case .invalidPath(let path):
            self.init(
                code: .invalidArgument,
                message: "'\(path)' is not a valid path in the notes folder; use a path relative to the notes folder, "
                    + "without '..' or a leading '/', that does not go through a symbolic link"
            )
        case .notFound(let path):
            self.init(
                code: .notFound,
                message: "no note at \(path); run 'eminor note list' to see the notes"
            )
        case .unknownRef(let ref):
            self.init(
                code: .notFound,
                message: "no note matches '\(ref)'; use an id, an id suffix of at least 4 characters or a path "
                    + "from 'eminor note list'"
            )
        case .ambiguousRef(let ref, let paths):
            self.init(
                code: .ambiguous,
                message: "'\(ref)' matches \(paths.count) notes; use a longer id suffix or the note's path"
            )
        case .frontmatterInvalid(let path):
            self.init(code: .frontmatterInvalid, message: Self.frontmatterInvalidMessage(path))
        case .nameTaken(let path):
            self.init(
                code: .nameTaken,
                message: "a note named \(path) already exists; choose another name"
            )
        case .conflict(let path):
            self.init(
                code: .conflict,
                message: "\(path) changed on disk while the command was running and was not written; "
                    + "run the command again"
            )
        case .invalidEncoding(let path):
            self.init(
                code: .ioError,
                message: "\(path) is not valid UTF-8 text, so it cannot be read or changed; "
                    + "convert it to UTF-8 in another editor"
            )
        case .tooLarge(let path):
            self.init(
                code: .invalidArgument,
                message: "\(path) is too large to open here; edit it in another editor"
            )
        case .notDownloaded(let path):
            self.init(
                code: .ioError,
                message:
                    "\(path) is not downloaded to this Mac yet; "
                    + "open it in Finder to download it, then run the command again"
            )
        case .io(let url, let reason):
            self.init(
                code: .ioError,
                message: "could not \(reason) at \(url.path(percentEncoded: false)); "
                    + "check that it exists and that you have permission to access it"
            )
        }
    }

    init(_ error: ConfigError) {
        switch error {
        case .invalidJSON:
            self.init(
                code: .configInvalid,
                message: "the config file is not valid JSON; fix or remove it (see 'eminor config path')"
            )
        case .notAnObject:
            self.init(
                code: .configInvalid,
                message: "the config file does not hold a JSON object; fix or remove it (see 'eminor config path')"
            )
        case .newerVersion:
            self.init(
                code: .configInvalid,
                message: "the config file was written by a newer version of E Minor and is read-only; "
                    + "update E Minor to change settings"
            )
        case .readFailed(let url):
            self.init(
                code: .ioError,
                message: "could not read the config file at \(url.path(percentEncoded: false)); "
                    + "check that it is a readable file"
            )
        case .writeFailed(let url):
            self.init(
                code: .ioError,
                message: "could not write the config file at \(url.path(percentEncoded: false)); "
                    + "check the permissions of the file and its folders"
            )
        }
    }

    init(_ error: SettingValueError) {
        switch error {
        case .invalidValue(let key):
            self.init(code: .invalidArgument, message: Settings.rules(of: key))
        }
    }

    init(_ error: NoteEditError, path: NotePath) {
        switch error {
        case .frontmatterInvalid:
            self.init(code: .frontmatterInvalid, message: Self.frontmatterInvalidMessage(path))
        }
    }

    init(_ error: TagError, tag: String) {
        let rule = "tags use letters, numbers, '_', '/' and '-'"
        switch error {
        case .empty:
            self.init(code: .invalidArgument, message: "'\(tag)' is not a valid tag: it is empty; \(rule)")
        case .invalidCharacter(let character):
            self.init(
                code: .invalidArgument,
                message: "'\(tag)' is not a valid tag: '\(character)' is not allowed; \(rule)"
            )
        }
    }

    // For the errors of calls that do not declare a type: the core's errors map as above, anything else to
    // `io_error`. Its description is not shown, since it may name internal types
    init(thrown error: any Error) {
        switch error {
        case let storeError as StoreError:
            self.init(storeError)
        case let configError as ConfigError:
            self.init(configError)
        case let settingValueError as SettingValueError:
            self.init(settingValueError)
        default:
            self.init(code: .ioError, message: "the command failed unexpectedly; run it again")
        }
    }

    init(_ error: ControlError) {
        switch error.code {
        case .notFound:
            self.init(code: .notFound, message: error.message)
        case .ambiguous:
            self.init(code: .ambiguous, message: error.message)
        case .invalidArgument:
            self.init(code: .invalidArgument, message: error.message)
        case .unknownCommand, .unsupportedVersion:
            self.init(
                code: .appError,
                message: "E Minor and the eminor command are different versions; update E Minor"
            )
        case .badRequest, .internal, .unknown:
            self.init(code: .appError, message: Self.appCouldNotHandle(error.message))
        }
    }

    // The app started but never answered a ping
    static func appDidNotAnswer() -> CLIError {
        CLIError(code: .appUnreachable, message: "E Minor started but did not answer; try again")
    }

    static func launchFailed(socketURL: URL) -> CLIError {
        CLIError(
            code: .appUnreachable,
            message: "could not start E Minor; check that it is installed, or start it yourself. "
                + "It listens on \(socketURL.path(percentEncoded: false))"
        )
    }

    static func appUnreachable(socketURL: URL) -> CLIError {
        CLIError(
            code: .appUnreachable,
            message: "E Minor is not listening on \(socketURL.path(percentEncoded: false)); "
                + "check that the app is running and that the socket path is the one it uses"
        )
    }

    static func unreachableOverride(socketURL: URL) -> CLIError {
        CLIError(
            code: .appUnreachable,
            message: "nothing is listening on \(socketURL.path(percentEncoded: false)); "
                + "E Minor only listens on its default socket, so remove --socket and EMINOR_SOCKET "
                + "or point them at a socket that is served"
        )
    }

    static func usage(_ message: String) -> CLIError {
        CLIError(code: .invalidArgument, message: message)
    }

    private static func appCouldNotHandle(_ detail: String) -> String {
        "E Minor could not handle the request: \(detail); try again or restart E Minor"
    }

    private static func frontmatterInvalidMessage(_ path: NotePath) -> String {
        "\(path) has invalid frontmatter, so its metadata cannot be changed; fix the frontmatter in an editor "
            + "(see 'eminor doctor')"
    }
}

#if os(macOS) || os(iOS)
    extension CLIError {
        init(_ error: ControlClientError, socketURL: URL) {
            switch error {
            case .unreachable:
                self = .appUnreachable(socketURL: socketURL)
            case .connectFailed:
                self.init(
                    code: .appUnreachable,
                    message: "could not connect to E Minor at \(socketURL.path(percentEncoded: false)); "
                        + "check that the path is a socket served by E Minor and that you may access it"
                )
            case .timedOut:
                self.init(
                    code: .appUnreachable,
                    message: "E Minor did not answer in time; the command may still have taken effect"
                )
            case .connectionClosed, .invalidReply:
                self.init(
                    code: .appError,
                    message: Self.appCouldNotHandle("it gave no usable reply")
                )
            case .pathTooLong:
                self.init(
                    code: .invalidArgument,
                    message: "the socket path is too long; use a shorter --socket path"
                )
            }
        }
    }
#endif
