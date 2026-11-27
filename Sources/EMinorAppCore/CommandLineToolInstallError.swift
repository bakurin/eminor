#if os(macOS)
    public enum CommandLineToolInstallError: Error, Equatable, Sendable {
        case helperMissing
        /// A directory or another item that is never replaced sits at the link path.
        case blocked
        /// The path holds this occupant and the caller has not confirmed replacing it.
        case needsConfirmation(CommandLineToolOccupant)
        case writeFailed
    }
#endif
