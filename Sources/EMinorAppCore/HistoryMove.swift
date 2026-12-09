#if os(macOS)
    /// The result of going back or forward in the note history.
    public enum HistoryMove: Equatable, Sendable {
        /// A note was shown.
        case opened
        /// The history holds no note that can still be opened.
        case nothingToOpen
        /// The open note could not be saved, so it stays open; the history is unchanged.
        case refused
    }
#endif
