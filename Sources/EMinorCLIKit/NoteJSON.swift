import EMinorCore
import Foundation

// The spec's note object
struct NoteJSON: Equatable {
    // `nil` unless the note owns its id
    var id: NoteID?
    var path: NotePath
    var title: String
    var tags: [Tag]
    var created: Date?
    var updated: Date?

    init(summary: NoteSummary) {
        id = summary.id
        path = summary.path
        title = summary.title
        tags = summary.tags
        created = summary.created
        updated = summary.updated
    }

    // For a note just written whose summary the index could not provide; the write has just set its dates
    init(path: NotePath, document: NoteDocument) {
        let metadata = document.metadata
        id = metadata.id
        self.path = path
        title = document.title(fallback: path.filenameStem)
        tags = metadata.tags
        created = metadata.created
        updated = metadata.updated
    }

    // The index's view of `note`, with effective dates, or the document's own when the index has none
    static func describing(_ note: LoadedNote, in store: FolderStore) async -> NoteJSON {
        if let summary = await store.summary(at: note.path) {
            return NoteJSON(summary: summary)
        }
        return NoteJSON(path: note.path, document: note.document)
    }

    var object: [String: JSONValue] {
        [
            "id": id.map { .string($0.description) } ?? .null,
            "shortId": id.map { .string($0.shortID) } ?? .null,
            "path": .string(path.description),
            "folder": .string(path.folder),
            "title": .string(title),
            "tags": .array(tags.map { .string($0.name) }),
            "created": created.map { .string(Timestamp.format($0)) } ?? .null,
            "updated": updated.map { .string(Timestamp.format($0)) } ?? .null,
        ]
    }

    var jsonValue: JSONValue {
        .object(object)
    }
}
