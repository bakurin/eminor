/// A platform-neutral report that something under the notes root changed.
public struct FolderEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case file
        case directory
        /// Only metadata of a file changed (extended attributes, Finder info, owner, inode times), not its content.
        case metadata
        /// The platform lost track of what changed, so everything must be re-read.
        case rescanRequired
    }

    /// The path relative to the notes root, using `/` separators. Empty for the root itself.
    public let path: String
    public let kind: Kind

    public init(path: String, kind: Kind) {
        self.path = path
        self.kind = kind
    }
}
