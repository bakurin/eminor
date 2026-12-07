import Foundation

extension FolderStore {
    /// Brings the index up to date with a change reported by a folder watcher.
    ///
    /// `.everything` runs ``scan()``. `.notes` re-reads the listed paths with ``refresh(_:)``, and the metadata-only
    /// ones only when their indexed summary is not downloaded, since a completed download may arrive as a metadata
    /// change: paths with a file on disk first, then the ones that are gone, so a rename reported as both
    /// paths keeps the note's `id` whatever the order of the report. When a refresh fails, one full scan replaces the
    /// remaining refreshes.
    ///
    /// - Throws: `StoreError` when the root cannot be read or the fallback scan fails, `CancellationError` when the
    ///   task is cancelled. Refreshes that completed before the failure stay applied; the rest of the index is
    ///   unchanged.
    public func apply(_ change: FolderChange) async throws {
        switch change {
        case .everything:
            try await scan()
        case .notes(let paths, let metadataOnly):
            try operations.checkRoot()
            let pendingDownloads = metadataOnly.filter { index.summary(at: $0)?.isDownloaded == false }
            do throws(StoreError) {
                try refreshPresentFirst(paths.union(pendingDownloads))
            } catch {
                try await scan()
            }
        }
    }

    private func refreshPresentFirst(_ paths: Set<NotePath>) throws(StoreError) {
        var present: [NotePath] = []
        var gone: [NotePath] = []
        for path in paths {
            if try operations.entryType(of: path) == nil {
                gone.append(path)
            } else {
                present.append(path)
            }
        }
        for path in present + gone {
            try refresh(path)
        }
    }
}
