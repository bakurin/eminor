#if os(macOS)
    import Foundation

    /// Why the notes folder named in the config file is not the one in use.
    public enum FolderNotice: Sendable, Equatable {
        /// The open note cannot be saved yet; the switch is retried after the next successful save. `nil` means the
        /// folder is being closed because `notesDir` was removed.
        case switchPending(URL?)
        /// The folder cannot be scanned; the previous folder stays in use.
        case unusable(URL)
    }
#endif
