#if os(macOS)
    /// A failure the switcher keeps showing until the query changes or it closes.
    public enum SwitcherMessage: Equatable, Sendable {
        /// The note for the query could not be created; nothing was written.
        case createFailed
    }
#endif
