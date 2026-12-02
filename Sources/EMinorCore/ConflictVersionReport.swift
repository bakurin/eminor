/// What a ``ConflictVersionSource`` found while resolving the versions of one file.
public struct ConflictVersionReport: Sendable, Equatable {
    /// How many unresolved versions have no readable local contents yet and were left untouched.
    public let versionsWithoutLocalContents: Int

    public init(versionsWithoutLocalContents: Int) {
        self.versionsWithoutLocalContents = versionsWithoutLocalContents
    }
}
