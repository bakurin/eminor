#if os(macOS)
    /// Why a change made in the Settings window was not stored.
    public enum SettingsChangeError: Error, Equatable, Sendable {
        /// The config file is invalid, unreadable or has a newer format version, so the app does not write it.
        case notEditable
        /// The value is outside what the setting accepts.
        case invalidValue
        /// The config file could not be written; nothing changed.
        case notSaved
    }
#endif
