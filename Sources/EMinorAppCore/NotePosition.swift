#if os(macOS)
    /// Where the user was in a note, in UTF-16 offsets of the note's source as the editor uses them.
    public struct NotePosition: Equatable, Sendable {
        /// The source offset at the top of the visible area.
        public let topOffset: Int
        /// The selection to restore, as source offsets
        public let selection: Range<Int>

        public init(topOffset: Int, selection: Range<Int>) {
            self.topOffset = topOffset
            self.selection = selection
        }
    }
#endif
