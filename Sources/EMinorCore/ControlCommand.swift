import Foundation

/// A command a client sends to the app.
public enum ControlCommand: Equatable, Sendable {
    case ping
    case panelShow
    case panelHide
    case panelToggle
    /// Shows the panel with the note that `ref` resolves to; the app resolves the ref.
    /// `mode` forces Markdown or Visual; without it the app's opening rules decide.
    case noteOpen(ref: String, mode: NoteOpenMode? = nil)

    /// The request line a client sends: one JSON object with sorted keys, followed by `\n`.
    public var requestLine: Data {
        var args: [String: JSONValue] = [:]
        if case .noteOpen(let ref, let mode) = self {
            args["ref"] = .string(ref)
            if let mode {
                args["mode"] = .string(mode.wireName)
            }
        }
        let request = JSONValue.object([
            "v": .integer(Int64(ControlProtocol.version)),
            "cmd": .string(name),
            "args": .object(args),
        ])
        return ControlResponse.encodeLine(request)
    }

    var name: String {
        switch self {
        case .ping: "ping"
        case .panelShow: "panel.show"
        case .panelHide: "panel.hide"
        case .panelToggle: "panel.toggle"
        case .noteOpen: "note.open"
        }
    }

    /// Validates a request in the order the protocol specifies and returns the command it carries.
    ///
    /// Fields the protocol does not define are ignored, at the top level and in `args`.
    ///
    /// - Throws: `ControlError` with `bad_request` for a request that is not UTF-8, not a JSON object, or lacks an
    ///   integer `v` of at least 1 or a string `cmd`; `unsupported_version` when `v` is above
    ///   ``ControlProtocol/version``; `unknown_command` for an unknown `cmd`; `invalid_argument` when `args` is
    ///   not an object, a required argument is missing, empty or of the wrong type, or the optional
    ///   `mode` of `note.open` is not `"visual"`, `"markdown"`, `"preview"` or `"edit"`.
    public static func parse(_ request: Data) throws(ControlError) -> ControlCommand {
        guard String(validating: request, as: UTF8.self) != nil,
            let value = try? JSONDecoder().decode(JSONValue.self, from: request),
            case .object(let fields) = value,
            case .integer(let version)? = fields["v"],
            case .string(let name)? = fields["cmd"]
        else {
            throw ControlError(code: .badRequest, message: "the request is not a JSON object with v and cmd")
        }
        guard version >= 1 else {
            throw ControlError(code: .badRequest, message: "v must be at least 1")
        }
        guard version <= ControlProtocol.version else {
            throw ControlError(
                code: .unsupportedVersion,
                message: "protocol version \(version) is not supported; the highest is \(ControlProtocol.version)"
            )
        }
        // `note.open` is the only command with arguments; the others are complete without them
        let argumentFree: ControlCommand? =
            switch name {
            case "ping": .ping
            case "panel.show": .panelShow
            case "panel.hide": .panelHide
            case "panel.toggle": .panelToggle
            case "note.open": nil
            default: throw ControlError(code: .unknownCommand, message: "unknown command \(name)")
            }
        let args = try arguments(in: fields)
        if let argumentFree {
            return argumentFree
        }
        guard case .string(let ref)? = args["ref"], !ref.isEmpty else {
            throw ControlError(code: .invalidArgument, message: "note.open needs a non-empty string ref")
        }
        var mode: NoteOpenMode?
        if let modeValue = args["mode"] {
            guard case .string(let spelling) = modeValue, let parsed = NoteOpenMode(spelling: spelling) else {
                throw ControlError(
                    code: .invalidArgument,
                    message: "mode must be \"visual\", \"markdown\", \"preview\" or \"edit\""
                )
            }
            mode = parsed
        }
        return .noteOpen(ref: ref, mode: mode)
    }

    private static func arguments(in fields: [String: JSONValue]) throws(ControlError) -> [String: JSONValue] {
        guard let args = fields["args"] else {
            return [:]
        }
        guard case .object(let object) = args else {
            throw ControlError(code: .invalidArgument, message: "args must be an object")
        }
        return object
    }
}
