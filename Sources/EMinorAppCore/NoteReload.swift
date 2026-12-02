#if os(macOS)
    import EMinorCore

    /// The text the editor view must show, delivered synchronously whenever the view must replace its text
    public struct NoteReload: Equatable, Sendable {
        public enum Selection: Equatable, Sendable {
            /// A new version of the note already shown: the view keeps the cursor
            case keep
            /// Another note: the cursor goes to the start
            case start
            /// A note just created from a title: the cursor goes to the end, on the line below the heading
            case end
        }

        public let text: String
        public let revision: Int
        public let selection: Selection
        /// The mode the note is shown in
        public let mode: NoteOpenMode

        public init(text: String, revision: Int, selection: Selection, mode: NoteOpenMode) {
            self.text = text
            self.revision = revision
            self.selection = selection
            self.mode = mode
        }
    }
#endif
