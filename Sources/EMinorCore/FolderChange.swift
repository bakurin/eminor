/// What the index must re-read after a batch of file system events.
public enum FolderChange: Equatable, Sendable {
    /// Re-read these notes only.
    case notes(Set<NotePath>)
    /// Scan the whole folder.
    case everything

    /// The most note paths one change tracks; a bigger batch is cheaper as one scan than as many refreshes.
    /// The figure is a guess at where per-path refreshes (one coordinated read each) start to cost more than a scan.
    public static let maximumPathCount = 100

    /// Maps events to a change. Events that cannot affect the index (non-note names, anything under or named
    /// with a dot prefix) are ignored, so the result may be an empty `.notes` set.
    public init(events: [FolderEvent]) {
        var paths: Set<NotePath> = []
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
            }
        }
        self = Self.bounded(paths)
    }

    /// The change that covers both `self` and `other`.
    public func merging(_ other: FolderChange) -> FolderChange {
        switch (self, other) {
        case (.notes(let lhs), .notes(let rhs)):
            return Self.bounded(lhs.union(rhs))
        default:
            return .everything
        }
    }

    private static func bounded(_ paths: Set<NotePath>) -> FolderChange {
        paths.count > maximumPathCount ? .everything : .notes(paths)
    }

    // Byte-wise because `.` followed by a combining mark is a single `Character`
    private static func hasDotComponent(_ path: String) -> Bool {
        path.utf8.split(separator: UInt8(ascii: "/")).contains { $0.first == UInt8(ascii: ".") }
    }
}
