#if os(macOS)
    /// What `CommandLineToolInstaller` finds at the link path without following it.
    enum CommandLineToolState: Equatable, Sendable {
        /// The bundle holds no executable helper, so there is nothing to link.
        case helperMissing
        case notInstalled
        /// A link to this bundle's helper.
        case installed
        /// A link into another app bundle's helper, dangling or not; replaced without asking.
        case replaceable
        /// Something the user must confirm replacing.
        case occupied(CommandLineToolOccupant)
        /// A directory or another kind of item; never replaced.
        case blocked
    }
#endif
