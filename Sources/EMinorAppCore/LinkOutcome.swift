#if os(macOS)
    import Foundation

    /// What the app does after a `⌘`-click on a link.
    public enum LinkOutcome: Equatable, Sendable {
        /// The destination is for the system to open.
        case external(URL)
        /// The linked note is now the open note.
        case opened
        /// The destination is not something the app acts on.
        case ignored
        /// A note link could not be followed: no notes folder, no such note, or the open note could not be saved.
        case unavailable
    }
#endif
