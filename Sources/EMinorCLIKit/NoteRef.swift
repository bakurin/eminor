import ArgumentParser
import EMinorCore

// The `<ref>` argument of the commands that work on one existing note
enum NoteRef {
    static let help = ArgumentHelp(
        "The note: its id, an id suffix of at least 4 characters, or its path relative to the notes folder.",
        valueName: "ref"
    )

    static func resolve(_ ref: String, in store: FolderStore) async throws(CLIError) -> NotePath {
        do throws(StoreError) {
            return try await store.resolve(ref)
        } catch {
            guard case .ambiguousRef(_, let paths) = error else {
                throw CLIError(error)
            }
            var candidates: [NoteSummary] = []
            for path in paths {
                if let summary = await store.summary(at: path) {
                    candidates.append(summary)
                }
            }
            var ambiguous = CLIError(error)
            ambiguous.candidates = candidates
            throw ambiguous
        }
    }

    static func load(_ ref: String, in store: FolderStore) async throws(CLIError) -> LoadedNote {
        let path = try await resolve(ref, in: store)
        do throws(StoreError) {
            return try await store.load(path, waitingForDownload: true)
        } catch {
            throw CLIError(error)
        }
    }
}
