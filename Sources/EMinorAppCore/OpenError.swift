#if os(macOS)
    import EMinorCore

    /// Why a note could not be opened by ref.
    public enum OpenError: Error, Equatable, Sendable {
        /// The ref matched nothing, matched several notes, was invalid, or the note could not be read.
        case store(StoreError)
        case noFolder
        case leave(LeaveError)
    }
#endif
