import EMinorCore
import Foundation

// The spec's note object
struct NoteJSON: Equatable {
    // `nil` unless the note owns its id
    let id: NoteID?
    let path: NotePath
    let title: String
    let tags: [Tag]
    let created: Date
    let updated: Date
    let isDownloaded: Bool
    let isPinned: Bool

    init(summary: NoteSummary) {
        id = summary.id
        path = summary.path
        title = summary.title
        tags = summary.tags
        created = summary.created
        updated = summary.updated
        isDownloaded = summary.isDownloaded
        isPinned = summary.isPinned
    }

    // The index's view of the note at `path`, which alone knows its effective dates and whether it owns its id. The
    // command's work is done by now, so the error says so rather than inviting a retry
    static func describing(_ path: NotePath, in store: FolderStore) async throws(CLIError) -> NoteJSON {
        let indexed = await store.summary(at: path)
        if indexed?.isDownloaded != true {
            // A note found on disk after the scan is indexed now; when that fails, the summary stays missing. A note
            // the scan skipped as not downloaded is read again, since a command that named it waited for its content
            try? await store.refresh(path)
        }
        guard let summary = await store.summary(at: path) else {
            throw CLIError(
                code: .ioError,
                message: "the command finished, but \(path) could not be read again to describe it; "
                    + "run 'eminor note cat \(path) --json' to see it"
            )
        }
        return NoteJSON(summary: summary)
    }

    var object: [String: JSONValue] {
        [
            "id": id.map { .string($0.description) } ?? .null,
            "shortId": id.map { .string($0.shortID) } ?? .null,
            "path": .string(path.description),
            "folder": .string(path.folder),
            "title": .string(title),
            "tags": .array(tags.map { .string($0.name) }),
            "created": .string(Timestamp.format(created)),
            "updated": .string(Timestamp.format(updated)),
            "downloaded": .bool(isDownloaded),
            "pinned": .bool(isPinned),
        ]
    }

    var jsonValue: JSONValue {
        .object(object)
    }
}
