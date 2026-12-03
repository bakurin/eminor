import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCore

struct FolderStoreCoordinationTests {
    private static let noteText = "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\ntags: [work]\n---\n# Acme\n\nbody\n"

    // A coordinator can block while another process holds the file; on the shared pool that would take a thread
    // other tasks need
    @Test func coordinatedAccessRunsOnTheStoresOwnThread() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let threadNames = Mutex<[String?]>([])
            fileAccess.setHook { _ in
                let name = Thread.current.name
                threadNames.withLock { $0.append(name) }
            }
            let store = makeStore(root: root, fileAccess: fileAccess)

            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "# Acme\n\nedited\n"
            note = try await store.save(note)
            _ = try await store.move(note.path, to: try NotePath("archive/acme.md"))

            let names = threadNames.withLock { $0 }
            #expect(names.count == 5)
            #expect(Set(names) == ["EMinor.FolderStore"])
        }
    }

    // Each step must record exactly the note files whose content it reads, writes or moves; listings, attribute reads,
    // folder creation and temporary files stay out of the log
    @Test func everyNoteFileReadWriteAndMoveOfAStoreRunIsCoordinated() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root)
            try writeNoteFile("beta.md", "Beta\n", in: root)
            try writeNoteFile("notes.txt", "not a note\n", in: root)
            try writeNoteFile(".hidden.md", "hidden\n", in: root)
            try writeNoteFile(".trash/old.md", "trashed\n", in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            let acme = root.appending(path: "work/acme.md").path
            let beta = root.appending(component: "beta.md").path
            let created = root.appending(path: "projects/gamma.md").path
            let moved = root.appending(path: "archive/gamma.md").path
            let trashed = root.appending(path: ".trash/work/acme.md").path

            try await store.scan()
            try expectAccesses([.reading(beta), .reading(acme)], since: 0, in: fileAccess)

            var note = try await store.load(try NotePath("work/acme.md"))
            try expectAccesses([.reading(acme)], since: 2, in: fileAccess)

            note.document.body = "# Acme\n\nedited\n"
            _ = try await store.save(note)
            try expectAccesses([.writing(acme)], since: 3, in: fileAccess)

            let gamma = try await store.create(body: "# Gamma\n", folder: "projects")
            try expectAccesses([.writing(created)], since: 4, in: fileAccess)

            let target = try await store.move(gamma.path, to: try NotePath("archive/gamma.md"))
            try expectAccesses([.moving(created, moved), .reading(moved)], since: 5, in: fileAccess)

            _ = try await store.trash(try NotePath("work/acme.md"))
            try expectAccesses([.moving(acme, trashed)], since: 7, in: fileAccess)

            try await store.refresh(try NotePath("beta.md"))
            try expectAccesses([.reading(beta)], since: 8, in: fileAccess)

            #expect(target == (try NotePath("archive/gamma.md")))
            #expect(try String(contentsOfFile: trashed, encoding: .utf8).hasSuffix("# Acme\n\nedited\n"))
            #expect(try String(contentsOfFile: moved, encoding: .utf8).hasSuffix("# Gamma\n"))
            #expect(
                try relativeFiles(in: root) == [
                    ".hidden.md", ".trash/old.md", ".trash/work/acme.md", "archive/gamma.md", "beta.md", "notes.txt",
                ]
            )
            #expect(await store.summaries().map(\.path.description) == ["archive/gamma.md", "beta.md"])
        }
    }

    // MARK: Helpers

    private func expectAccesses(
        _ expected: [RecordingFileAccess.Access],
        since start: Int,
        in fileAccess: RecordingFileAccess,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let accesses = fileAccess.accesses
        try #require(accesses.count == start + expected.count, sourceLocation: sourceLocation)
        #expect(Array(accesses.dropFirst(start)) == expected, sourceLocation: sourceLocation)
    }

    // Every regular file below the root, hidden ones included, so a leftover temporary file or placeholder shows up
    private func relativeFiles(in root: URL) throws -> [String] {
        let fileManager = FileManager.default
        return try fileManager.subpathsOfDirectory(atPath: root.path).filter { relativePath in
            let attributes = try fileManager.attributesOfItem(atPath: root.appending(path: relativePath).path)
            return attributes[.type] as? FileAttributeType == .typeRegular
        }.sorted()
    }
}
