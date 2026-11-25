import Foundation

extension FolderStore {
    /// The indexed notes in a folder, with its subfolders, that have every tag of `filter`.
    ///
    /// The folder is compared case- and normalisation-insensitively; a folder that does not exist gives no notes.
    /// A filter tag also matches its nested tags (`work` matches `work/clients`). Works on the index, so call
    /// ``scan()`` first.
    ///
    /// - Returns: The matching notes, newest effective `updated` first, then by path.
    /// - Throws: `StoreError.invalidPath` when the folder is not a valid relative folder or a folder in it is a
    ///   symbolic link; `StoreError.io` when a folder cannot be read.
    public func summaries(matching filter: NoteFilter) throws(StoreError) -> [NoteSummary] {
        let folderComponents = try operations.canonicalComponents(NotePath.validatedFolderComponents(filter.folder))
        try operations.checkFolder(folderComponents)
        return summaries()
            .filter { filter.matches($0, folderComponents: folderComponents) }
            .sorted { lhs, rhs in
                lhs.updated != rhs.updated ? lhs.updated > rhs.updated : lhs.path < rhs.path
            }
    }
}
