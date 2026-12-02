#if os(macOS)
    import EMinorCore
    import Foundation

    extension EditorSession {
        // Looks at every indexed note, because a scan reads the folder without noticing versions held by iCloud. It runs
        // apart from the batch or scan that triggered it so a large folder never delays them, and a newer sweep
        // replaces an older one
        func startConflictSweep(in sweptStore: FolderStore) {
            conflictSweep?.cancel()
            conflictSweep = Task { [weak self] in
                guard let self, self.store === sweptStore else {
                    return
                }
                let indexed = await sweptStore.summaries().map(\.path)
                guard !Task.isCancelled, self.store === sweptStore else {
                    return
                }
                await self.keepAndShowConflictVersions(
                    among: Set(indexed).union(self.pendingConflictVersionPaths),
                    in: sweptStore
                )
            }
        }

        func keepAndShowConflictVersions(among candidates: Set<NotePath>, in watchedStore: FolderStore) async {
            let written = await keepConflictVersions(among: candidates, in: watchedStore)
            guard store === watchedStore, !written.isEmpty else {
                return
            }
            indexRevision += 1
            await enqueue { await self.checkStep() }.value
            await enqueue { await self.showConflictBanner(for: written, in: watchedStore) }.value
        }

        // The conflict notes written for the notes among `candidates` that report unresolved versions, per original
        func keepConflictVersions(
            among candidates: Set<NotePath>,
            in watchedStore: FolderStore
        ) async -> [NotePath: [NotePath]] {
            guard !candidates.isEmpty else {
                return [:]
            }
            // Cleared before the lookup so that a path another run adds to the retry set meanwhile is kept
            pendingConflictVersionPaths.subtract(candidates)
            let flagged = await watchedStore.pathsWithUnresolvedConflicts(among: candidates.sorted())
            guard store === watchedStore, !Task.isCancelled else {
                if store === watchedStore {
                    pendingConflictVersionPaths.formUnion(candidates)
                }
                return [:]
            }
            guard !flagged.isEmpty else {
                return [:]
            }
            let result = await watchedStore.keepConflictVersions(of: flagged)
            guard store === watchedStore else {
                return [:]
            }
            pendingConflictVersionPaths.formUnion(result.pending)
            if let failure = result.failures.values.first {
                if !hasReportedConflictVersionFailure {
                    hasReportedConflictVersionFailure = true
                    onConflictVersionFailure?(failure)
                }
            } else {
                hasReportedConflictVersionFailure = false
            }
            return result.written
        }

        // Runs after the check of the open note, which can reload it and so clear a banner set earlier. The
        // conditions that already own the banner keep it: the conflict note exists and is listed either way
        func showConflictBanner(for written: [NotePath: [NotePath]], in watchedStore: FolderStore) async {
            guard store === watchedStore, let shownPath = shownNotePath else {
                return
            }
            guard banner == nil || isConflictSavedBanner else {
                return
            }
            for (original, conflictNotes) in written {
                // The written paths are spelled as the event reported them, the shown path as the disk spells it
                let spelledOnDisk = (try? await watchedStore.resolve(original.description)) ?? original
                if spelledOnDisk == shownPath, let last = conflictNotes.last {
                    banner = .conflictSaved(last)
                    return
                }
            }
        }

        private var isConflictSavedBanner: Bool {
            if case .conflictSaved = banner {
                return true
            }
            return false
        }
    }
#endif
