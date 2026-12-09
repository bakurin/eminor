#if os(macOS)
    /// Where the user was in a note, in UTF-16 offsets of the note's source as the editor uses them.
    public struct NotePosition: Equatable, Sendable {
        /// The source offset at the top of the visible area.
        public let topOffset: Int
        /// The selection, or `nil` when the note has not been in Edit yet.
        public let selection: Range<Int>?

        public init(topOffset: Int, selection: Range<Int>?) {
            self.topOffset = topOffset
            self.selection = selection
        }
    }
#endif
