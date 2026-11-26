/// An error reported by the app over the control protocol.
public struct ControlError: Error, Equatable, Sendable {
    /// The stable error code of the protocol.
    public enum Code: Equatable, Sendable {
        case badRequest
        case unsupportedVersion
        case unknownCommand
        case invalidArgument
        case notFound
        case ambiguous
        case `internal`
        /// A code this implementation does not know, kept so a client can read replies from newer servers.
        case unknown(String)

        /// The code as written on the wire.
        public var rawValue: String {
            switch self {
            case .badRequest: "bad_request"
            case .unsupportedVersion: "unsupported_version"
            case .unknownCommand: "unknown_command"
            case .invalidArgument: "invalid_argument"
            case .notFound: "not_found"
            case .ambiguous: "ambiguous"
            case .internal: "internal"
            case .unknown(let value): value
            }
        }

        /// Reads a code from the wire; a string that is not a known code becomes `unknown`.
        public init(rawValue: String) {
            switch rawValue {
            case "bad_request": self = .badRequest
            case "unsupported_version": self = .unsupportedVersion
            case "unknown_command": self = .unknownCommand
            case "invalid_argument": self = .invalidArgument
            case "not_found": self = .notFound
            case "ambiguous": self = .ambiguous
            case "internal": self = .internal
            default: self = .unknown(rawValue)
            }
        }
    }

    public let code: Code
    public let message: String

    public init(code: Code, message: String) {
        self.code = code
        self.message = message
    }
}
