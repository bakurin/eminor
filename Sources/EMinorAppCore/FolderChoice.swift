#if os(macOS)
    import EMinorCore

    /// The outcome of ``SettingsController/chooseNotesFolder(_:)``.
    public enum FolderChoice: Sendable, Equatable {
        /// The folder is open and stored in the config file.
        case switched
        /// The config file is invalid, unreadable or has a newer format version, so nothing changed.
        case notEditable
        /// The open note could not be saved, so the previous folder stays open and nothing was stored.
        case refused
        /// The folder cannot be used, so the previous folder stays open and nothing was stored.
        case unusable
        /// The folder is open but the config file could not be written, so the next launch opens the previous one.
        ///
        /// The associated value is the reason the write failed.
        case switchedButNotSaved(ConfigError)
    }
#endif
