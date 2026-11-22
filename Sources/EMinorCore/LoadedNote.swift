import Foundation

/// A note read from disk for editing: its path and document, together with what a save compares the file against.
public struct LoadedNote: Sendable {
    public let path: NotePath
    public var document: NoteDocument

    // The file's exact bytes when it was last read or written; a save writes only while the file still has them
    let loadedBytes: Data
    // Written as `created` when the frontmatter has none, so the first save keeps the note's original date
    let effectiveCreated: Date
}
