#if os(macOS)
    import EMinorCore

    extension EditorSession {
        /// What the open note looks like to an overlay that describes it.
        public enum ShownNoteDetails: Equatable, Sendable {
            /// The editor shows a message instead of a note.
            case noNote
            /// A new note whose file does not exist yet.
            case noFile
            /// The file is gone; the text is kept in the editor.
            case deletedElsewhere
            /// The index entry could not be refreshed or the file is not readable; `title` comes from the editor.
            case unavailable(title: String)
            /// The note's index entry with the editor's save state.
            case summary(NoteSummary, isDirty: Bool, banner: Banner?)
        }
    }
#endif
