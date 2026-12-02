import Foundation

extension FolderStore {
    private static let maximumFilenameByteCount = 255

    /// Saves an edited note over a file that another writer may have changed, keeping the disk version.
    ///
    /// The file is read with other apps' pending edits flushed. When it still holds the content the note was read
    /// with, this is ``save(_:)``. Otherwise the disk version is written first as a conflict note next to the
    /// original, named `<stem> (conflict YYYY-MM-DD HH-MM).md` in local time (` 2`, ` 3`, … inside the parentheses
    /// when taken), and then the edited note is saved over the version just copied. The copy gets a new `id`, keeps
    /// its `created` (the note's effective `created` when it has none) and has `conflict-of` set to the `id` the
    /// saved original carries, empty when it has none. A disk version that is not valid UTF-8 or has invalid
    /// frontmatter is copied byte for byte.
    ///
    /// - Returns: The saved note and the conflict note. `saved` is `nil` when the file changed again before the
    ///   edited note could be written; the conflict note stays, and the caller keeps the text and saves again later.
    /// - Throws: `StoreError.notFound` when no note file exists at the note's path any more, with nothing written;
    ///   `StoreError.invalidPath` when a folder in the path is a symbolic link; `StoreError.io` when the file cannot
    ///   be read or written, or no free conflict note name is found.
    public func saveKeepingConflict(_ note: LoadedNote) throws(StoreError) -> ConflictSave {
        guard try existingNotePath(note.path) == note.path,
            let diskBytes = try operations.readFlushingWriters(note.path)
        else {
            throw .notFound(note.path)
        }
        guard diskBytes != note.loadedBytes else {
            return ConflictSave(saved: try save(note), conflictNote: nil)
        }
        let diskDocument = NoteDocument(validating: diskBytes)
        let replacedPaths = try replacedPaths(savingAt: note.path, id: note.document.metadata.id)
        var edited = note
        let originalID = try settledID(of: &edited, diskDocument: diskDocument, replacing: replacedPaths)
        let conflictNote = try writeConflictNote(
            beside: note.path,
            originalID: originalID,
            effectiveCreated: note.effectiveCreated,
            versionBytes: diskBytes,
            labelDate: now()
        )
        let base = LoadedNote(
            path: note.path,
            document: edited.document,
            loadedBytes: diskBytes,
            effectiveCreated: note.effectiveCreated
        )
        do throws(StoreError) {
            let saved = try write(preparedForSave(base, replacing: replacedPaths), of: base, replacing: replacedPaths)
            return ConflictSave(saved: saved, conflictNote: conflictNote)
        } catch .conflict {
            return ConflictSave(saved: nil, conflictNote: conflictNote)
        }
    }

    // The id the saved original will carry; a note that needs a new id gets it now so the conflict note can name it
    // and the save keeps it, while invalid frontmatter is never rewritten so the id is the disk version's, or none
    private func settledID(
        of note: inout LoadedNote,
        diskDocument: NoteDocument?,
        replacing replacedPaths: [NotePath]
    ) throws(StoreError) -> NoteID? {
        if case .invalid = note.document.frontmatterState {
            return diskDocument?.metadata.id
        }
        guard savingAssignsNewID(note.document, at: note.path, replacing: replacedPaths) else {
            return note.document.metadata.id
        }
        let newID = NoteID.makeV7(at: Timestamp.truncated(now()), using: &random)
        do throws(NoteEditError) {
            try note.document.assignNewID(newID)
        } catch {
            preconditionFailure("A note with valid or absent frontmatter has an editable id")
        }
        return newID
    }

    // Writes `versionBytes` as a conflict note next to `original`, named after the version's `labelDate`, and
    // returns its path, indexed when it can be read back
    func writeConflictNote(
        beside original: NotePath,
        originalID: NoteID?,
        effectiveCreated: Date,
        versionBytes: Data,
        labelDate: Date
    ) throws(StoreError) -> NotePath {
        let data = conflictCopyData(
            diskBytes: versionBytes,
            diskDocument: NoteDocument(validating: versionBytes),
            originalID: originalID,
            effectiveCreated: effectiveCreated
        )
        let stem = original.filenameStem
        let label = conflictLabel(at: labelDate)
        let filename = try operations.claim(
            (1...).lazy.map { Self.conflictFilename(stem: stem, label: label, number: $0) },
            in: operations.folderURL(original.folderComponents),
            data: data
        )
        let path = try NotePath(folder: original.folder, filename: filename)
        // The copy is written by now, so a file that cannot be indexed only stays out of the index until the next
        // refresh rather than failing the save
        try? refresh(path)
        return path
    }

    private func conflictCopyData(
        diskBytes: Data,
        diskDocument: NoteDocument?,
        originalID: NoteID?,
        effectiveCreated: Date
    ) -> Data {
        guard let diskDocument else {
            return diskBytes
        }
        if case .invalid = diskDocument.frontmatterState {
            return diskBytes
        }
        do throws(NoteEditError) {
            let copy = try diskDocument.markedAsConflictCopy(
                newID: NoteID.makeV7(at: Timestamp.truncated(now()), using: &random),
                conflictOf: originalID,
                created: diskDocument.metadata.created ?? effectiveCreated
            )
            return Data(copy.serialized().utf8)
        } catch {
            // Unreachable for absent or valid frontmatter; the bytes are the safe copy
            return diskBytes
        }
    }

    private func conflictLabel(at moment: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone()
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: Timestamp.truncated(moment))
        func padded(_ value: Int?, _ width: Int) -> String {
            Timestamp.padded(value ?? 0, width)
        }
        let day = [padded(parts.year, 4), padded(parts.month, 2), padded(parts.day, 2)].joined(separator: "-")
        return "conflict \(day) \(padded(parts.hour, 2))-\(padded(parts.minute, 2))"
    }

    // The stem is shortened at a character boundary so the whole name fits the file system's limit
    private static func conflictFilename(stem: String, label: String, number: Int) -> String {
        let suffix = " (\(label)\(number == 1 ? "" : " \(number)"))"
        let budget = maximumFilenameByteCount - suffix.utf8.count - NotePath.filename(stem: "").utf8.count
        var shortened = ""
        var byteCount = 0
        for character in stem {
            byteCount += character.utf8.count
            guard byteCount <= budget else {
                break
            }
            shortened.append(character)
        }
        return NotePath.filename(stem: shortened + suffix)
    }
}
