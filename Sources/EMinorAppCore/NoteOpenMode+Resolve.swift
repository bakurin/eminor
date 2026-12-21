#if os(macOS)
    import EMinorCore

    extension NoteOpenMode {
        /// The mode a note is shown in.
        ///
        /// A requested mode wins. Otherwise a note that is already shown keeps its mode, and a new note or one whose
        /// body is empty or only whitespace opens in Edit. Every other note opens in `setting`.
        ///
        /// - Parameters:
        ///   - current: the shown note's mode when the note being shown is the one already shown, otherwise `nil`.
        static func resolve(
            setting: NoteOpenMode,
            isNew: Bool,
            body: String,
            requested: NoteOpenMode?,
            current: NoteOpenMode?
        ) -> NoteOpenMode {
            if let requested {
                return requested
            }
            if let current {
                return current
            }
            if isNew || body.allSatisfy(\.isWhitespace) {
                return .markdown
            }
            return setting
        }
    }
#endif
