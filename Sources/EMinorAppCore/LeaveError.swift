#if os(macOS)
    /// Why the editor stayed on the open note instead of leaving it.
    public enum LeaveError: Error, Equatable, Sendable {
        /// The note's unsaved text could not be written.
        case couldNotSave
    }
#endif
