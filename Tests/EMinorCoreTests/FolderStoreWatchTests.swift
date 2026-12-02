import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreWatchTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let noteText = "---\nid: \(idText)\n---\n# Acme\n\nbody\n"
    // 2023-11-14T22:13:20Z
    private static let early = Date(timeIntervalSince1970: 1_700_000_000)
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)

    @Test func aNewNoteIsIndexed() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("new.md", "# New\n", in: root)

            try await store.apply(.notes([try NotePath("new.md")]))

            #expect(try await store.summaries().map(\.path) == paths("new.md"))
        }
    }

    @Test func aChangedNoteIsReadAgain() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "# Before\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("acme.md", "# After\n", in: root)

            try await store.apply(.notes([try NotePath("acme.md")]))

            #expect(await store.summary(at: try NotePath("acme.md"))?.title == "After")
        }
    }

    @Test func aMetadataOnlyPathIsNotReadAgain() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "# Before\n", in: root)
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access)
            try await store.scan()
            try writeNoteFile("acme.md", "# After\n", in: root)
            let accessesBefore = access.accesses.count

            try await store.apply(.notes([], metadataOnly: [try NotePath("acme.md")]))

            #expect(access.accesses.count == accessesBefore)
            #expect(await store.summary(at: try NotePath("acme.md"))?.title == "Before")
        }
    }

    @Test func aDeletedNoteIsDropped() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "# Acme\n", in: root)
            try writeNoteFile("other.md", "# Other\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.removeItem(at: root.appending(component: "acme.md"))

            try await store.apply(.notes([try NotePath("acme.md")]))

            #expect(try await store.summaries().map(\.path) == paths("other.md"))
        }
    }

    // The set has no order, so each rename is reported with several spellings of the same batch
    @Test(arguments: ["work.md", "acme copy.md"])
    func aRenameReportedAsBothPathsKeepsTheID(extraPath: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.early)
            let store = makeStore(root: root)
            try await store.scan()
            try await expectOwner("acme copy.md", in: store)
            try FileManager.default.moveItem(
                at: root.appending(component: "acme copy.md"),
                to: root.appending(component: "work.md")
            )

            try await store.apply(.notes(try Set(paths("work.md", "acme copy.md", extraPath))))

            try await expectOwner("work.md", in: store)
            let original = try #require(await store.summary(at: try NotePath("acme.md")))
            #expect(original.id == nil)
            #expect(original.isDuplicateID)
        }
    }

    @Test func aCopyReportedWithTheOriginalDoesNotTakeTheID() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.early)

            try await store.apply(.notes(try Set(paths("acme.md", "acme copy.md"))))

            try await expectOwner("acme.md", in: store)
            let copy = try #require(await store.summary(at: try NotePath("acme copy.md")))
            #expect(copy.isDuplicateID)
        }
    }

    @Test func everythingPicksUpARenamedFolder() async throws {
        try await withTemporaryRoot { root in
            try createFolder("work", in: root)
            try writeNoteFile("work/acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.moveItem(
                at: root.appending(component: "work"),
                to: root.appending(component: "clients")
            )

            try await store.apply(.everything)

            try await expectOwner("clients/acme.md", in: store)
            #expect(try await store.summaries().map(\.path) == paths("clients/acme.md"))
        }
    }

    @Test func aFailedRefreshFallsBackToAFullScan() async throws {
        try await withTemporaryRoot { root in
            try createFolder("real", in: root)
            try writeNoteFile("real/acme.md", "# Acme\n", in: root)
            try writeNoteFile("kept.md", "# Kept\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("added.md", "# Added\n", in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link"),
                withDestinationURL: root.appending(component: "real")
            )

            try await store.apply(.notes(try Set(paths("link/acme.md", "added.md"))))

            #expect(try await store.summaries().map(\.path) == paths("added.md", "kept.md", "real/acme.md"))
        }
    }

    @Test func aRemovedRootThrowsAndKeepsTheIndex() async throws {
        try await withTemporaryRoot { root in
            let notesRoot = root.appending(component: "notes")
            try writeNoteFile("notes/acme.md", "# Acme\n", in: root)
            let store = makeStore(root: notesRoot)
            try await store.scan()
            try FileManager.default.removeItem(at: notesRoot)

            await #expect(throws: StoreError.self) {
                try await store.apply(.notes(try Set(paths("acme.md"))))
            }
            await #expect(throws: StoreError.self) {
                try await store.apply(.everything)
            }

            #expect(try await store.summaries().map(\.path) == paths("acme.md"))
        }
    }

    private func expectOwner(
        _ path: String,
        in store: FolderStore,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let notePath = try NotePath(path)
        let noteID = try #require(NoteID(Self.idText), sourceLocation: sourceLocation)
        let owner = try #require(await store.summary(at: notePath), sourceLocation: sourceLocation)
        #expect(owner.id == noteID, sourceLocation: sourceLocation)
        #expect(!owner.isDuplicateID, sourceLocation: sourceLocation)
        #expect(await store.path(for: noteID) == notePath, sourceLocation: sourceLocation)
    }
}
