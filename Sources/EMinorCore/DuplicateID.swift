/// An `id` carried by more than one note: the note that owns it and the others.
public struct DuplicateID: Sendable, Equatable {
    /// The `id` the notes share.
    public let id: NoteID
    /// The note the `id` belongs to. It may also be listed as unreadable.
    public let owner: NotePath
    /// The other notes carrying the `id`, sorted. Each gets a new `id` on its next save or from
    /// ``FolderStore/assignID(_:)``.
    public let duplicates: [NotePath]
}
