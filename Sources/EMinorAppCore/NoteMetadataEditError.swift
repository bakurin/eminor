#if os(macOS)
    /// Why a note's metadata could not be changed. Nothing was written in any case.
    public enum NoteMetadataEditError: Error, Equatable, Sendable {
        /// The note's file is gone.
        case notFound
        /// The file changed elsewhere while the change was being written; the other version was kept.
        case conflict
        /// The file is not valid UTF-8.
        case unreadable
        /// The note's frontmatter is invalid, so it is never rewritten.
        case frontmatterInvalid
        /// The open note's text or the change could not be written.
        case couldNotSave
        /// The note's content is not on this device yet.
        case notDownloaded
    }
#endif
