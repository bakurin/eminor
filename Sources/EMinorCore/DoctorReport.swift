import Foundation

/// The problems ``FolderStore/diagnose()`` finds in a notes folder.
///
/// Each note appears in at most one list, the first that applies in the order the lists are declared. Every list is
/// sorted by path.
public struct DoctorReport: Sendable, Equatable {
    /// Notes whose content is not on this device. They are not read, so no other list covers them.
    public let notDownloadedNotes: [NotePath]
    /// Notes whose content cannot be read or is not valid UTF-8.
    public let unreadableNotes: [NotePath]
    /// Notes whose file has zero bytes, as left by an interrupted create.
    public let emptyNotes: [NotePath]
    /// Notes whose frontmatter cannot be parsed.
    public let invalidFrontmatter: [NotePath]
    /// Notes whose frontmatter has a `conflict-of` key.
    public let conflictNotes: [NotePath]
    /// Groups by `id`, sorted by owner.
    public let duplicateIDs: [DuplicateID]
    /// Notes without an `id`.
    public let missingIDs: [NotePath]
    /// Leftover temporary files of interrupted writes, outside dot folders. One may also be a write in progress by
    /// another process; one left by an interrupted rename holds a note's text.
    public let temporaryFiles: [URL]

    /// No list has an entry, `temporaryFiles` included.
    public var isClean: Bool {
        notDownloadedNotes.isEmpty && unreadableNotes.isEmpty && emptyNotes.isEmpty && invalidFrontmatter.isEmpty
            && conflictNotes.isEmpty
            && duplicateIDs.isEmpty && missingIDs.isEmpty && temporaryFiles.isEmpty
    }

    // Expects the summaries of one index, so every duplicated id has its owner among them
    init(summaries: [NoteSummary], temporaryFiles: [URL]) {
        var notDownloaded: [NotePath] = []
        var unreadable: [NotePath] = []
        var empty: [NotePath] = []
        var invalid: [NotePath] = []
        var conflicts: [NotePath] = []
        var duplicatesByID: [NoteID: [NotePath]] = [:]
        var missing: [NotePath] = []
        var owners: [NoteID: NotePath] = [:]
        for summary in summaries {
            if let id = summary.id {
                owners[id] = summary.path
            }
            if !summary.isDownloaded {
                notDownloaded.append(summary.path)
            } else if !summary.isReadable {
                unreadable.append(summary.path)
            } else if summary.isEmptyFile {
                empty.append(summary.path)
            } else if summary.isFrontmatterInvalid {
                invalid.append(summary.path)
            } else if summary.isConflictNote {
                conflicts.append(summary.path)
            } else if summary.isDuplicateID, let id = summary.frontmatterID {
                duplicatesByID[id, default: []].append(summary.path)
            } else if summary.frontmatterID == nil {
                missing.append(summary.path)
            }
        }
        notDownloadedNotes = notDownloaded.sorted()
        unreadableNotes = unreadable.sorted()
        emptyNotes = empty.sorted()
        invalidFrontmatter = invalid.sorted()
        conflictNotes = conflicts.sorted()
        duplicateIDs = duplicatesByID.map { id, duplicates in
            guard let owner = owners[id] else {
                preconditionFailure("An index gives every id its notes carry an owner among them")
            }
            return DuplicateID(id: id, owner: owner, duplicates: duplicates.sorted())
        }
        .sorted { $0.owner < $1.owner }
        missingIDs = missing.sorted()
        self.temporaryFiles = temporaryFiles.sorted { $0.path < $1.path }
    }
}
