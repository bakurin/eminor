#if os(macOS)
    /// Why a shortcut chosen in the Settings window was not stored.
    public enum HotKeyChangeError: Error, Equatable, Sendable {
        /// The system refused the shortcut, usually because another app holds it.
        case unavailable
        /// The shortcut uses only the Option key, which the system does not accept as a global shortcut.
        case optionOnly
        /// The config file is invalid, unreadable or has a newer format version, so the app does not write it.
        case notEditable
        /// The config file could not be written; the previous shortcut stays active.
        case notSaved
    }
#endif
