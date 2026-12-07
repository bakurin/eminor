import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreLoadTests {
    private static let noteText = "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\n---\n# Acme\n\nbody\n"

    // MARK: Size limit

    @Test func loadReadsAFileOfExactlyTheMaximumSize() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)

            let note = try await store.load(
                try NotePath("acme.md"),
                maximumSize: Self.noteText.utf8.count,
                waitingForDownload: true
            )

            #expect(note.document.body == "# Acme\n\nbody\n")
        }
    }

    @Test func loadThrowsTooLargeForAFileOneByteOverTheMaximumSize() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let path = try NotePath("acme.md")

            await #expect(throws: StoreError.tooLarge(path)) {
                try await store.load(path, maximumSize: Self.noteText.utf8.count - 1, waitingForDownload: true)
            }
        }
    }

    @Test func loadWithoutMaximumSizeReadsAnyFile() async throws {
        try await withTemporaryRoot { root in
            let body = String(repeating: "line of text\n", count: 100_000)
            try writeNoteFile("big.md", body, in: root)
            let store = makeStore(root: root)

            let note = try await store.load(try NotePath("big.md"), maximumSize: nil, waitingForDownload: true)

            #expect(note.document.body.utf8.count == body.utf8.count)
        }
    }

    @Test func tooLargeFileIsNotReadIntoMemory() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)

            _ = try? await store.load(try NotePath("acme.md"), maximumSize: 4, waitingForDownload: true)

            #expect(fileAccess.accesses == [.reading(root.appending(component: "acme.md").path)])
        }
    }

    // MARK: Changed version

    @Test func changedVersionIsNilWhenTheFileIsUnchanged() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let note = try await store.load(try NotePath("acme.md"))

            #expect(try await store.changedVersion(of: note) == nil)
        }
    }

    @Test func changedVersionReturnsTheNoteAnotherWriterSaved() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let note = try await store.load(try NotePath("acme.md"))
            let otherStore = makeStore(root: root)
            var other = try await otherStore.load(try NotePath("acme.md"))
            other.document.body = "# Acme\n\nedited elsewhere\n"
            _ = try await otherStore.save(other)

            let changed = try #require(try await store.changedVersion(of: note))

            #expect(changed.document.body == "# Acme\n\nedited elsewhere\n")
            #expect(changed.path == note.path)
            #expect(try await store.changedVersion(of: changed) == nil)
        }
    }

    @Test func changedVersionThrowsNotFoundForADeletedFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let path = try NotePath("acme.md")
            let note = try await store.load(path)
            try FileManager.default.removeItem(at: root.appending(component: "acme.md"))

            await #expect(throws: StoreError.notFound(path)) {
                try await store.changedVersion(of: note)
            }
        }
    }

    @Test func changedVersionThrowsTooLargeForAFileThatGrewPastTheLimit() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let path = try NotePath("acme.md")
            let note = try await store.load(path)
            try writeNoteFile("acme.md", Self.noteText + String(repeating: "x", count: 100), in: root)

            await #expect(throws: StoreError.tooLarge(path)) {
                try await store.changedVersion(
                    of: note,
                    maximumSize: Self.noteText.utf8.count + 50,
                    waitingForDownload: true
                )
            }
        }
    }

    @Test func changedVersionReadsInsideACoordinatedRead() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            let note = try await store.load(try NotePath("acme.md"))

            _ = try await store.changedVersion(of: note)

            let file = root.appending(component: "acme.md").path
            #expect(fileAccess.accesses == [.reading(file), .reading(file)])
        }
    }
}
