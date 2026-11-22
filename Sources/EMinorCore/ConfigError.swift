import Foundation

/// Why the config file cannot be read or written.
public enum ConfigError: Error, Equatable, Sendable {
    /// The file is not valid JSON. It is never overwritten.
    case invalidJSON
    /// The file is valid JSON but its top-level value is not an object. It is never overwritten.
    case notAnObject
    /// The file has a newer format version than this build understands. It is never overwritten.
    case newerVersion
    /// The file exists but cannot be read.
    case readFailed(URL)
    /// The file or its directory cannot be written.
    case writeFailed(URL)

    /// The stable error code reported by the CLI and the control protocol.
    public var code: String {
        switch self {
        case .invalidJSON, .notAnObject, .newerVersion:
            "config_invalid"
        case .readFailed, .writeFailed:
            "io_error"
        }
    }
}
