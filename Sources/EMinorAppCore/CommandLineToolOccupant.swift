#if os(macOS)
    /// What already sits at the command-line tool's link path and is not a link into an app bundle.
    public enum CommandLineToolOccupant: Equatable, Sendable {
        /// A regular file, such as a copied release binary.
        case file
        /// A symbolic link elsewhere, with its destination as written.
        case link(String)
    }
#endif
