#if os(macOS)
    import EMinorCore

    /// The note a ref resolved to and the editor now shows.
    public struct OpenedNote: Equatable, Sendable {
        /// `nil` when the note has no `id` of its own.
        public let id: NoteID?
        public let path: NotePath
    }
#endif
