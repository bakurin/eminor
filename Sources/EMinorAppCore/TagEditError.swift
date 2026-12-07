#if os(macOS)
    /// Why a note's tags could not be changed. Nothing was written in any case.
    public enum TagEditError: Error, Equatable, Sendable {
        /// The note's file is gone.
        case notFound
        /// The file changed elsewhere while its tags were being written; the other version was kept.
        case conflict
        /// The file is not valid UTF-8.
        case unreadable
        /// The note's frontmatter is invalid, so its tags are never rewritten.
        case frontmatterInvalid
        /// The open note's text or the tags could not be written.
        case couldNotSave
        /// The note's content is not on this device yet.
        case notDownloaded
    }
#endif
