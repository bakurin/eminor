#if os(macOS)
    /// Whether the config file can be edited by the app.
    public enum ConfigAccess: Equatable, Sendable {
        case editable
        /// The file has a newer format version: its values apply, but the app never writes it.
        case readOnly
        /// The file cannot be used; the last valid settings stay in effect.
        case unusable(ConfigProblem)
    }

    /// Why the config file cannot be used.
    public enum ConfigProblem: Equatable, Sendable {
        /// Not valid JSON, or not a JSON object.
        case invalid
        /// The file or its path cannot be read.
        case unreadable
    }
#endif
