#if canImport(Darwin)
    import EMinorCore
    import Foundation

    // Unresolved versions iCloud keeps when a note was edited on two devices. Versions are only read while the store
    // decides what to keep; resolution is a separate coordinated write on the original afterwards, so coordinated
    // access is never nested. `removeOtherVersionsOfItem` is never used because it would drop versions that were not
    // copied. A version is marked resolved only after its text is safe
    public struct ICloudConflictVersions: ConflictVersionSource {
        public init() {}

        public func hasUnresolvedConflicts(at url: URL) -> Bool {
            // Resource values are cached per URL instance, so a lookup needs a fresh one
            let freshURL = URL(fileURLWithPath: url.path)
            let values = try? freshURL.resourceValues(forKeys: [.ubiquitousItemHasUnresolvedConflictsKey])
            return values?.ubiquitousItemHasUnresolvedConflicts ?? false
        }

        public func resolveConflictVersions(
            of path: NotePath,
            at url: URL,
            keeping: (ConflictVersion) -> ConflictVersionDecision
        ) throws(StoreError) -> ConflictVersionReport {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw .notFound(path)
            }
            let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
            var versionsWithoutLocalContents = 0
            var resolvable: [NSFileVersion] = []
            for version in versions {
                guard version.hasLocalContents else {
                    versionsWithoutLocalContents += 1
                    continue
                }
                // An unreadable version stays unresolved and is reported so the caller retries it
                guard let contents = try? Data(contentsOf: version.url) else {
                    versionsWithoutLocalContents += 1
                    continue
                }
                let decision = keeping(ConflictVersion(contents: contents, modificationDate: version.modificationDate))
                if decision != .leave {
                    resolvable.append(version)
                }
            }
            if !resolvable.isEmpty {
                try markResolved(resolvable, at: url)
            }
            return ConflictVersionReport(versionsWithoutLocalContents: versionsWithoutLocalContents)
        }

        private func markResolved(_ versions: [NSFileVersion], at url: URL) throws(StoreError) {
            var coordinationError: NSError?
            var didRun = false
            NSFileCoordinator(filePresenter: nil).coordinate(
                writingItemAt: url,
                options: [],
                error: &coordinationError
            ) { _ in
                didRun = true
                for version in versions {
                    version.isResolved = true
                }
            }
            guard didRun else {
                throw .io(url, reason: "mark conflict versions resolved")
            }
        }
    }
#endif
