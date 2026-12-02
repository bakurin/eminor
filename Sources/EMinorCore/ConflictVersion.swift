import Foundation

/// One unresolved version of a note that a sync engine kept next to the current file.
public struct ConflictVersion: Sendable {
    /// The version's bytes.
    public let contents: Data
    /// When the device that saved the version last modified it, when known.
    public let modificationDate: Date?

    public init(contents: Data, modificationDate: Date?) {
        self.contents = contents
        self.modificationDate = modificationDate
    }
}
