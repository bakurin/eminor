import Foundation

/// A source for platforms and tools without conflict versions: nothing is ever unresolved.
public struct NoConflictVersions: ConflictVersionSource {
    public init() {}

    public func hasUnresolvedConflicts(at url: URL) -> Bool {
        false
    }

    public func resolveConflictVersions(
        of path: NotePath,
        at url: URL,
        keeping: (ConflictVersion) -> ConflictVersionDecision
    ) throws(StoreError) -> ConflictVersionReport {
        ConflictVersionReport(versionsWithoutLocalContents: 0)
    }
}
