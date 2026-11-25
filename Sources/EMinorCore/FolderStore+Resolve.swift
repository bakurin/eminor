extension FolderStore {
    /// The note a ref names: a full UUID, a path relative to the root with or without `.md`, or a UUID suffix.
    ///
    /// Tried in order: a full UUID (canonical form, either case) that an indexed note owns; a note file at the path,
    /// compared case- and normalisation-insensitively; the indexed notes whose `id` ends with the suffix (at least 4
    /// hex characters, dashes ignored, any case). A note whose `id` another note owns is found only by its path. IDs
    /// and suffixes are looked up in the index, so they resolve only after ``scan()``; paths resolve without it.
    ///
    /// - Returns: The note's path, spelled as on disk.
    /// - Throws: `StoreError.invalidPath` when `ref` is not a valid path or a folder in it is a symbolic link;
    ///   `StoreError.ambiguousRef` when several notes match a suffix; `StoreError.unknownRef` when nothing matches;
    ///   `StoreError.io` when a folder or the file's attributes cannot be read.
    public func resolve(_ ref: String) throws(StoreError) -> NotePath {
        if let id = NoteID(ref), let owner = path(for: id) {
            return owner
        }
        // A ref in UUID or suffix form is always a valid path, so this never hides a suffix
        let candidatePath = try NotePath(withOptionalExtension: ref)
        do throws(StoreError) {
            return try existingNotePath(candidatePath)
        } catch .notFound {
            // A missing file leaves the ref to the suffix lookup
        }
        guard NoteID.isSuffix(ref) else {
            throw .unknownRef(ref)
        }
        let matches = summaries().filter { $0.id?.matches(suffix: ref) == true }.map(\.path)
        guard let first = matches.first else {
            throw .unknownRef(ref)
        }
        guard matches.count == 1 else {
            throw .ambiguousRef(ref, candidates: matches)
        }
        return first
    }
}
