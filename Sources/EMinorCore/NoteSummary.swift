import Foundation

/// A note as the folder index lists it: metadata, title and effective dates, without its text.
public struct NoteSummary: Sendable, Equatable {
    public let path: NotePath
    /// The note's identity: `nil` without an `id`, with invalid frontmatter, or when another file owns the `id`.
    public private(set) var id: NoteID?
    /// The frontmatter has an `id` that another file owns. The note gets a new `id` on its next save.
    public private(set) var isDuplicateID: Bool
    /// The note's title, or the filename without its extension when the body has no text or cannot be read.
    public let title: String
    public let tags: [Tag]
    /// The note's frontmatter has `pinned: true`. A note that is not downloaded keeps the value it was last indexed
    /// with in the same ``FolderStore``; unreadable notes and notes with invalid frontmatter are not pinned.
    public let isPinned: Bool
    /// The effective `created`: frontmatter `created`, else the file's birth time when it is not later than the
    /// modification time, else the modification time.
    public let created: Date
    /// The effective `updated`: the later of frontmatter `updated` and the file's modification time.
    public let updated: Date
    public let isFrontmatterInvalid: Bool
    /// `false` when the file cannot be read or is not valid UTF-8. The title is then the filename and there is no
    /// metadata, except that a file that cannot be read can keep the `id` it was last indexed with, as
    /// ``FolderStore/scan()`` and ``FolderStore/refresh(_:)`` describe.
    public let isReadable: Bool
    /// `false` when the file's content is not on the device, as with a note iCloud keeps only online. The note is
    /// listed by filename, is not readable, and keeps the `id` it was last indexed with, like an unreadable one.
    public let isDownloaded: Bool
    /// The file has zero bytes. A note with frontmatter and an empty body is not empty.
    public let isEmptyFile: Bool
    /// The note's frontmatter is valid and has a `conflict-of` key, whatever its value.
    public let isConflictNote: Bool

    // The id in the file, whether or not this file owns it
    let frontmatterID: NoteID?
    let attributes: FileAttributes

    init(path: NotePath, data: Data, attributes: FileAttributes) {
        guard let text = String(validating: data, as: UTF8.self) else {
            self.init(unreadablePath: path, attributes: attributes, id: nil)
            return
        }
        self.init(path: path, document: NoteDocument(text: text), attributes: attributes, isEmptyFile: data.isEmpty)
    }

    // `isEmptyFile` comes from the bytes the document was read from or written as
    init(path: NotePath, document: NoteDocument, attributes: FileAttributes, isEmptyFile: Bool) {
        let metadata = document.metadata
        let isFrontmatterInvalid = if case .invalid = document.frontmatterState { true } else { false }
        self.init(
            path: path,
            metadata: metadata,
            title: document.title(fallback: path.filenameStem),
            isFrontmatterInvalid: isFrontmatterInvalid,
            isReadable: true,
            isDownloaded: true,
            isEmptyFile: isEmptyFile,
            isConflictNote: document.isConflictNote,
            attributes: attributes
        )
    }

    // A note whose content is not valid UTF-8 or cannot be read at all, with the id it is known to carry, if any
    init(unreadablePath path: NotePath, attributes: FileAttributes, id: NoteID?) {
        self.init(
            path: path,
            metadata: NoteMetadata(id: id, created: nil, updated: nil, tags: [], isPinned: false),
            title: path.filenameStem,
            isFrontmatterInvalid: false,
            isReadable: false,
            isDownloaded: true,
            isEmptyFile: false,
            isConflictNote: false,
            attributes: attributes
        )
    }

    // A note whose content is not on the device, with the id and pin it is known to carry, if any
    init(notDownloadedPath path: NotePath, attributes: FileAttributes, id: NoteID?, isPinned: Bool) {
        self.init(
            path: path,
            metadata: NoteMetadata(id: id, created: nil, updated: nil, tags: [], isPinned: isPinned),
            title: path.filenameStem,
            isFrontmatterInvalid: false,
            isReadable: false,
            isDownloaded: false,
            isEmptyFile: false,
            isConflictNote: false,
            attributes: attributes
        )
    }

    private init(
        path: NotePath,
        metadata: NoteMetadata,
        title: String,
        isFrontmatterInvalid: Bool,
        isReadable: Bool,
        isDownloaded: Bool,
        isEmptyFile: Bool,
        isConflictNote: Bool,
        attributes: FileAttributes
    ) {
        self.path = path
        self.id = metadata.id
        self.isDuplicateID = false
        self.title = title
        self.tags = metadata.tags
        self.isPinned = metadata.isPinned
        self.created = attributes.effectiveCreated(frontmatter: metadata.created)
        self.updated = attributes.effectiveUpdated(frontmatter: metadata.updated)
        self.isFrontmatterInvalid = isFrontmatterInvalid
        self.isReadable = isReadable
        self.isDownloaded = isDownloaded
        self.isEmptyFile = isEmptyFile
        self.isConflictNote = isConflictNote
        self.frontmatterID = metadata.id
        self.attributes = attributes
    }

    func assigningOwnership(_ isOwner: Bool) -> NoteSummary {
        var summary = self
        summary.id = isOwner ? frontmatterID : nil
        summary.isDuplicateID = !isOwner && frontmatterID != nil
        return summary
    }
}
