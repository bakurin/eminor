import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreDiscardTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"

    @Test(arguments: ["", "\n", "  \n\t\n"])
    func aNoteWithNoTextIsRemovedAndLeavesTheIndex(body: String) async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            let created = try await store.create(body: body, folder: "", tags: [])
            #expect(await store.summary(at: created.path) != nil)

            let hasRemoved = try await store.discardIfEmpty(created)

            #expect(hasRemoved)
            #expect(!noteFileExists(created.path.filename, in: root))
            #expect(await store.summary(at: created.path) == nil)
        }
    }

    @Test func aNoteSavedWithAnEmptyBodyIsRemoved() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            var note = try await store.create(body: "# Acme\n", folder: "", tags: [])
            note.document.body = " \n"
            let saved = try await store.save(note)

            let hasRemoved = try await store.discardIfEmpty(saved)

            #expect(hasRemoved)
            #expect(!noteFileExists(saved.path.filename, in: root))
            #expect(await store.summary(at: saved.path) == nil)
        }
    }

    @Test func aNoteWithTextInMemoryOnlyIsNotRemovedWhileTheFileHoldsText() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            var note = try await store.create(body: "# Acme\n", folder: "", tags: [])
            note.document.body = ""

            let hasRemoved = try await store.discardIfEmpty(note)

            #expect(!hasRemoved)
            #expect(noteFileExists(note.path.filename, in: root))
            #expect(await store.summary(at: note.path) != nil)
        }
    }

    @Test func aFileFilledByAnotherWriterIsLeftAlone() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            let created = try await store.create(body: "", folder: "", tags: [])
            let text = "---\nid: \(Self.idText)\n---\nother writer\n"
            try writeNoteFile(created.path.filename, text, in: root)

            let hasRemoved = try await store.discardIfEmpty(created)

            #expect(!hasRemoved)
            expectSameBytes(try readNoteFile(created.path.filename, in: root), text)
            #expect(await store.summary(at: created.path) != nil)
        }
    }

    @Test func aMissingFileReturnsFalse() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            let created = try await store.create(body: "", folder: "", tags: [])
            try FileManager.default.removeItem(at: root.appending(component: created.path.filename))

            let hasRemoved = try await store.discardIfEmpty(created)

            #expect(!hasRemoved)
        }
    }

    @Test func theRemovalIsACoordinatedWrite() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            let created = try await store.create(body: "", folder: "", tags: [])
            let file = root.appending(component: created.path.filename)
            let before = fileAccess.accesses.count

            _ = try await store.discardIfEmpty(created)

            #expect(fileAccess.accesses.dropFirst(before) == [.writing(file.path)])
        }
    }
}
