#if os(macOS)
    import EMinorCore

    /// A condition shown above the rows of the note info. Display text is the app's concern.
    public enum NoteInfoStatus: Equatable, Sendable {
        case conflictNote
        case frontmatterInvalid
        /// An edit is waiting for autosave and the last save did not fail.
        case unsavedChanges
        /// The last save, or the last attempt to leave the note, failed.
        case saveFailed
        /// A save kept the other version in the named conflict note.
        case conflictSaved(NotePath)
    }
#endif
