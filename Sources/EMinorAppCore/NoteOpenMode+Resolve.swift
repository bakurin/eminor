#if os(macOS)
    import EMinorCore

    extension NoteOpenMode {
        /// The mode a note is shown in.
        ///
        /// A requested mode wins. Otherwise a note that is already shown keeps its mode. Every other note opens in
        /// `setting`, new and empty notes included.
        ///
        /// - Parameters:
        ///   - current: the shown note's mode when the note being shown is the one already shown, otherwise `nil`.
        static func resolve(
            setting: NoteOpenMode,
            requested: NoteOpenMode?,
            current: NoteOpenMode?
        ) -> NoteOpenMode {
            if let requested {
                return requested
            }
            if let current {
                return current
            }
            return setting
        }
    }
#endif
