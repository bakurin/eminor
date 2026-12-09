#if os(macOS)
    import EMinorCore

    /// The switcher's inline tag editor for one row.
    public struct TagField: Equatable, Sendable {
        /// The note whose tags are edited.
        public let path: NotePath
        /// The tags as typed, separated by spaces.
        public internal(set) var text: String
        /// The words of ``text`` that are not valid tags; set by a commit that wrote nothing.
        public internal(set) var invalidNames: [String] = []
        /// Why the last commit wrote nothing, when the text itself was fine.
        public internal(set) var failure: NoteMetadataEditError?

        /// Replaces the text; editing clears the errors of the previous commit.
        mutating func setText(_ newText: String) {
            text = newText
            invalidNames = []
            failure = nil
        }

        mutating func reportInvalid(_ names: [String]) {
            invalidNames = names
            failure = nil
        }
    }
#endif
