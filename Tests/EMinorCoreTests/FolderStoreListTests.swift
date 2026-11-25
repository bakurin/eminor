import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreListTests {
    private static let older = Date(timeIntervalSince1970: 1_700_000_000)
    private static let newer = Date(timeIntervalSince1970: 1_700_100_000)
    private static let newest = Date(timeIntervalSince1970: 1_700_200_000)

    private static func listedPaths(
        _ store: FolderStore,
        folder: String = "",
        tags: [String] = []
    ) async throws -> [String] {
        let filter = NoteFilter(folder: folder, tags: try tags.map { try Tag($0) })
        return try await store.summaries(matching: filter).map(\.path.description)
    }

    @Test func noFilterListsEveryNoteNewestFirstWithTiesByPath() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("b.md", "b\n", in: root, modified: Self.newer)
            try writeNoteFile("a.md", "a\n", in: root, modified: Self.newer)
            try writeNoteFile("work/old.md", "old\n", in: root, modified: Self.older)
            try writeNoteFile("work/new.md", "new\n", in: root, modified: Self.newest)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.listedPaths(store) == ["work/new.md", "a.md", "b.md", "work/old.md"])
        }
    }

    @Test func aFolderFilterIncludesSubfoldersButNotSiblingsWithTheSamePrefix() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/a.md", "a\n", in: root, modified: Self.newest)
            try writeNoteFile("work/clients/b.md", "b\n", in: root, modified: Self.newer)
            try writeNoteFile("workshop/c.md", "c\n", in: root, modified: Self.newer)
            try writeNoteFile("d.md", "d\n", in: root, modified: Self.newer)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.listedPaths(store, folder: "work") == ["work/a.md", "work/clients/b.md"])
            #expect(try await Self.listedPaths(store, folder: "work/clients") == ["work/clients/b.md"])
        }
    }

    @Test(.enabled(if: !isTemporaryVolumeCaseSensitive))
    func aFolderInAnotherCaseResolvesToTheFolderOnDisk() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("Work/a.md", "a\n", in: root)
            try writeNoteFile("b.md", "b\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.listedPaths(store, folder: "work") == ["Work/a.md"])
        }
    }

    @Test func aFolderInAnotherNormalisationResolvesToTheFolderOnDisk() async throws {
        try await withTemporaryRoot { root in
            try createFolder("caf\u{E9}", in: root)
            try createFile("caf\u{E9}/a.md", "a\n", in: root)
            try writeNoteFile("b.md", "b\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let paths = try await Self.listedPaths(store, folder: "cafe\u{301}")

            #expect(paths.count == 1)
            expectSameBytes(paths.first ?? "", "caf\u{E9}/a.md")
        }
    }

    @Test func aMissingFolderListsNothing() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/a.md", "a\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.listedPaths(store, folder: "missing").isEmpty)
            #expect(try await Self.listedPaths(store, folder: "work/missing").isEmpty)
        }
    }

    @Test(arguments: ["../x", "work/../x", "/work", ".hidden"])
    func anInvalidFolderIsRejected(folder: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/a.md", "a\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.invalidPath(folder)) {
                try await store.summaries(matching: NoteFilter(folder: folder))
            }
        }
    }

    @Test func aSymbolicallyLinkedFolderIsRejected() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("real/a.md", "a\n", in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "linked"),
                withDestinationURL: root.appending(component: "real")
            )
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.invalidPath("linked")) {
                try await store.summaries(matching: NoteFilter(folder: "linked"))
            }
        }
    }

    @Test func aTagFilterIncludesNestedTagsAndRequiresEveryTag() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "---\ntags: [work]\n---\na\n", in: root, modified: Self.newest)
            try writeNoteFile("b.md", "---\ntags: [Work/Clients, urgent]\n---\nb\n", in: root, modified: Self.newer)
            try writeNoteFile("c.md", "---\ntags: [workshop]\n---\nc\n", in: root, modified: Self.newer)
            try writeNoteFile("d.md", "d\n", in: root, modified: Self.older)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.listedPaths(store, tags: ["work"]) == ["a.md", "b.md"])
            #expect(try await Self.listedPaths(store, tags: ["work/clients"]) == ["b.md"])
            #expect(try await Self.listedPaths(store, tags: ["work", "urgent"]) == ["b.md"])
        }
    }

    @Test func folderAndTagFiltersCombine() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/a.md", "---\ntags: [urgent]\n---\na\n", in: root, modified: Self.newest)
            try writeNoteFile("work/b.md", "b\n", in: root, modified: Self.newer)
            try writeNoteFile("home/c.md", "---\ntags: [urgent]\n---\nc\n", in: root, modified: Self.newer)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.listedPaths(store, folder: "work", tags: ["urgent"]) == ["work/a.md"])
        }
    }
}
