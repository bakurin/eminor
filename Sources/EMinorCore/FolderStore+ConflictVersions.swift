import Foundation

extension FolderStore {
    /// Saves the unresolved versions a sync engine kept for the notes at `paths` as conflict notes, and marks them
    /// resolved.
    ///
    /// Each version that differs from the current file becomes a conflict note next to the note, named after the
    /// version's modification date (the current time without one) and written like the copy in
    /// ``saveKeepingConflict(_:)``, with `conflict-of` set to the `id` the current file carries. A version equal to
    /// the current file, equal to a version already saved, or already copied in this session is marked resolved
    /// without a note, so a resolution that does not stick costs one copy per session, not one per call. A version
    /// that cannot be written stays unresolved and the next one is tried. Paths that are not notes or are gone are
    /// skipped. Cancellation stops after the current path; the paths not reached are reported as pending.
    public func keepConflictVersions(of paths: [NotePath]) -> ConflictVersionsResult {
        var result = ConflictVersionsResult()
        for (offset, path) in paths.enumerated() {
            guard !Task.isCancelled else {
                result.pending.formUnion(paths[offset...])
                break
            }
            keepConflictVersions(of: path, into: &result)
        }
        return result
    }

    /// The notes among `paths` that report unresolved versions. Reads no file contents and runs off the store's
    /// actor; a cancelled call returns what it found so far.
    @concurrent
    public nonisolated func pathsWithUnresolvedConflicts(among paths: [NotePath]) async -> [NotePath] {
        var flagged: [NotePath] = []
        for path in paths {
            guard !Task.isCancelled else {
                break
            }
            if conflictVersions.hasUnresolvedConflicts(at: operations.url(for: path)) {
                flagged.append(path)
            }
        }
        return flagged
    }

    private func keepConflictVersions(of path: NotePath, into result: inout ConflictVersionsResult) {
        let diskPath: NotePath
        do throws(StoreError) {
            diskPath = try existingNotePath(path)
        } catch .notFound {
            return
        } catch {
            result.failures[path] = error
            result.pending.insert(path)
            return
        }
        // Resolving reads the current file to compare it with the versions, which would download it
        guard contentAvailability.isContentLocal(at: operations.url(for: diskPath)) else {
            result.pending.insert(path)
            return
        }
        var attempt = VersionAttempt()
        let report: ConflictVersionReport
        do throws(StoreError) {
            report = try conflictVersions.resolveConflictVersions(of: diskPath, at: operations.url(for: diskPath)) {
                version in
                decide(on: version, at: diskPath, attempt: &attempt)
            }
        } catch {
            if case .notFound = error {
            } else {
                attempt.failure = attempt.failure ?? error
            }
            finish(path, attempt: attempt, hasMissingContents: false, into: &result)
            return
        }
        finish(path, attempt: attempt, hasMissingContents: report.versionsWithoutLocalContents > 0, into: &result)
    }

    private func finish(
        _ path: NotePath,
        attempt: VersionAttempt,
        hasMissingContents: Bool,
        into result: inout ConflictVersionsResult
    ) {
        if !attempt.written.isEmpty {
            result.written[path] = attempt.written
        }
        if let failure = attempt.failure {
            result.failures[path] = failure
        }
        if hasMissingContents || attempt.failure != nil {
            result.pending.insert(path)
        }
    }

    private struct VersionAttempt {
        var current: Current?
        var savedContents: [Data] = []
        var written: [NotePath] = []
        var failure: StoreError?
    }

    private struct Current {
        let bytes: Data
        let id: NoteID?
        let effectiveCreated: Date
    }

    private func decide(
        on version: ConflictVersion,
        at path: NotePath,
        attempt: inout VersionAttempt
    ) -> ConflictVersionDecision {
        if keptConflictVersions.contains(version.contents, at: path) {
            return .resolveWithoutCopy
        }
        do throws(StoreError) {
            let current: Current
            if let known = attempt.current {
                current = known
            } else if let read = try readCurrent(at: path) {
                current = read
                attempt.current = read
            } else {
                return .leave
            }
            if version.contents == current.bytes {
                return .resolveWithoutCopy
            }
            if attempt.savedContents.contains(version.contents) {
                keptConflictVersions.insert(version.contents, at: path)
                return .resolveWithoutCopy
            }
            let note = try writeConflictNote(
                beside: path,
                originalID: current.id,
                effectiveCreated: current.effectiveCreated,
                versionBytes: version.contents,
                labelDate: version.modificationDate ?? now()
            )
            keptConflictVersions.insert(version.contents, at: path)
            attempt.savedContents.append(version.contents)
            attempt.written.append(note)
            return .keep
        } catch {
            attempt.failure = attempt.failure ?? error
            return .leave
        }
    }

    private func readCurrent(at path: NotePath) throws(StoreError) -> Current? {
        guard let bytes = try operations.read(path), let attributes = try operations.attributes(of: path) else {
            return nil
        }
        let document = NoteDocument(validating: bytes)
        return Current(
            bytes: bytes,
            id: document?.metadata.id,
            effectiveCreated: attributes.effectiveCreated(frontmatter: document?.metadata.created)
        )
    }
}
