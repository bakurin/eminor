/// What the index must re-read after a batch of file system events.
public enum FolderChange: Equatable, Sendable {
    /// Re-read the first set of notes. The second set holds notes whose metadata changed without a reported content
    /// change: they need no re-read, but may carry state that lives outside the file's bytes. It never overlaps the
    /// first set.
    case notes(Set<NotePath>, metadataOnly: Set<NotePath> = [])
    /// Scan the whole folder.
    case everything

    /// The most note paths one change tracks, to re-read or to look up; a bigger batch is cheaper as one scan than as
    /// many refreshes.
    /// The figure is a guess at where per-path refreshes (one coordinated read each) start to cost more than a scan.
    public static let maximumPathCount = 100

    /// Maps events to a change. Events that cannot affect the index (non-note names, anything under or named
    /// with a dot prefix) are ignored, so the result may be an empty `.notes` set.
    public init(events: [FolderEvent]) {
        var paths: Set<NotePath> = []
        var metadataOnly: Set<NotePath> = []
        for event in events {
            switch event.kind {
            case .rescanRequired:
                self = .everything
                return
            case .directory:
                if !Self.hasDotComponent(event.path) {
                    self = .everything
                    return
                }
            case .file:
                // The watcher reports every file in the folder, so a name that is not a note is expected
                if !Self.hasDotComponent(event.path), let path = try? NotePath(event.path) {
                    paths.insert(path)
                }
            case .metadata:
                if !Self.hasDotComponent(event.path), let path = try? NotePath(event.path) {
                    metadataOnly.insert(path)
                }
            }
        }
        self = Self.bounded(paths, metadataOnly: metadataOnly)
    }

    /// The change that covers both `self` and `other`.
    public func merging(_ other: FolderChange) -> FolderChange {
        switch (self, other) {
        case (.notes(let lhs, let lhsMetadata), .notes(let rhs, let rhsMetadata)):
            return Self.bounded(lhs.union(rhs), metadataOnly: lhsMetadata.union(rhsMetadata))
        default:
            return .everything
        }
    }

    private static func bounded(_ paths: Set<NotePath>, metadataOnly: Set<NotePath>) -> FolderChange {
        let metadataOnly = metadataOnly.subtracting(paths)
        // Each metadata-only path costs a lookup too, and a scan runs the lookup for every note anyway
        return paths.count + metadataOnly.count > maximumPathCount
            ? .everything : .notes(paths, metadataOnly: metadataOnly)
    }

    // Byte-wise because `.` followed by a combining mark is a single `Character`
    private static func hasDotComponent(_ path: String) -> Bool {
        path.utf8.split(separator: UInt8(ascii: "/")).contains { $0.first == UInt8(ascii: ".") }
    }
}
