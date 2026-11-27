#if os(macOS)
    import EMinorCore

    /// Why a note could not be created from a title.
    public enum CreateNoteError: Error, Equatable, Sendable {
        /// The note's file could not be created; nothing else changed.
        case store(StoreError)
        /// The open note's text could not be written, so it stays open.
        case leave(LeaveError)
        /// No notes folder is set.
        case noFolder
    }
#endif
