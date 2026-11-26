/// The result of saving a note that may have changed on disk since it was read.
public struct ConflictSave: Sendable {
    /// The note as written, or `nil` when the file changed again while the conflict note was being written and the
    /// edited text was not saved.
    public let saved: LoadedNote?
    /// The conflict note holding the disk version, or `nil` when the file had not changed.
    public let conflictNote: NotePath?
}
