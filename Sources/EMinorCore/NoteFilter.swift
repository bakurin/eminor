/// Which notes a listing or a search covers: a folder with its subfolders, and tags every note must have.
public struct NoteFilter: Sendable {
    /// The folder relative to the notes root, `""` for the whole folder. Subfolders are included.
    public let folder: String
    /// Tags a note must all have; a note's nested tag counts for its parent (``Tag/includes(_:)``).
    public let tags: [Tag]

    /// A filter for `folder` and its subfolders; no tags means any tags.
    public init(folder: String = "", tags: [Tag] = []) {
        self.folder = folder
        self.tags = tags
    }

    // `folderComponents` is `folder` as spelled on disk, so components compare byte for byte
    func matches(_ summary: NoteSummary, folderComponents: [String]) -> Bool {
        let noteFolder = summary.path.folderComponents
        guard noteFolder.count >= folderComponents.count,
            zip(noteFolder, folderComponents).allSatisfy({ $0.utf8.elementsEqual($1.utf8) })
        else {
            return false
        }
        return tags.allSatisfy { filterTag in summary.tags.contains { filterTag.includes($0) } }
    }
}
