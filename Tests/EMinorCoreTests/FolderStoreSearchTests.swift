import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreSearchTests {
    private static let older = Date(timeIntervalSince1970: 1_700_000_000)
    private static let newer = Date(timeIntervalSince1970: 1_700_100_000)
    private static let newest = Date(timeIntervalSince1970: 1_700_200_000)

    private static func search(
        _ store: FolderStore,
        _ text: String,
        folder: String = "",
        tags: [String] = []
    ) async throws -> [SearchMatch] {
        let filter = NoteFilter(folder: folder, tags: try tags.map { try Tag($0) })
        return try await store.search(SearchQuery(text), filter: filter)
    }

    private static func searchedPaths(
        _ store: FolderStore,
        _ text: String,
        folder: String = "",
        tags: [String] = []
    ) async throws -> [String] {
        try await search(store, text, folder: folder, tags: tags).map(\.summary.path.description)
    }

    // MARK: Matching

    @Test func everyWordMustMatchInAnyOrder() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("both.md", "Invoice for Acme\n", in: root)
            try writeNoteFile("one.md", "Invoice only\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.searchedPaths(store, "acme invoice") == ["both.md"])
            #expect(try await Self.searchedPaths(store, "invoice acme") == ["both.md"])
            #expect(try await Self.searchedPaths(store, "invoice missing").isEmpty)
        }
    }

    @Test func aWordMatchesATitleTakenFromTheFilename() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme-invoice.md", "---\ntags: [x]\n---\n", in: root)
            try writeNoteFile("acme-plans.md", "---\ntags: [x]\n---\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let matches = try await Self.search(store, "invoice acme")

            #expect(matches.map(\.summary.path.description) == ["acme-invoice.md"])
            #expect(matches.map(\.isTitleMatch) == [true])
        }
    }

    @Test func matchingIgnoresCaseAndAccentsAcrossNormalisations() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "Meeting at the CAFE\u{301} on Monday\n", in: root)
            try writeNoteFile("b.md", "Nothing here\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.searchedPaths(store, "caf\u{E9}") == ["a.md"])
            #expect(try await Self.searchedPaths(store, "Cafe") == ["a.md"])
            #expect(try await Self.searchedPaths(store, "MONDAY") == ["a.md"])
        }
    }

    @Test func aQueryTagDoesNotFoldAccentsButATextWordDoes() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "---\ntags: [caf\u{E9}]\n---\nA caf\u{E9} note\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.searchedPaths(store, "cafe") == ["a.md"])
            #expect(try await Self.searchedPaths(store, "#cafe").isEmpty)
            #expect(try await Self.searchedPaths(store, "#Caf\u{E9}") == ["a.md"])
            #expect(try await Self.searchedPaths(store, "#cafe\u{301}") == ["a.md"])
        }
    }

    @Test func frontmatterTextIsNotSearched() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "---\nproject: acme\ntags: [secret]\n---\nBody text\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.searchedPaths(store, "acme").isEmpty)
            #expect(try await Self.searchedPaths(store, "secret").isEmpty)
            #expect(try await Self.searchedPaths(store, "project").isEmpty)
            #expect(try await Self.searchedPaths(store, "body") == ["a.md"])
        }
    }

    @Test func aQueryWithoutTextWordsReadsNoFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "---\ntags: [work]\n---\nA\n", in: root, modified: Self.newer)
            try writeNoteFile("b.md", "---\ntags: [work/clients]\n---\nB\n", in: root, modified: Self.newest)
            try writeNoteFile("c.md", "C\n", in: root, modified: Self.older)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            let scanAccesses = fileAccess.accesses

            let tagged = try await Self.search(store, "#work")
            let everything = try await Self.search(store, "  ")

            #expect(tagged.map(\.summary.path.description) == ["b.md", "a.md"])
            #expect(everything.map(\.summary.path.description) == ["b.md", "a.md", "c.md"])
            #expect((tagged + everything).allSatisfy { !$0.isTitleMatch && $0.line == nil })
            #expect(fileAccess.accesses == scanAccesses)
        }
    }

    @Test func queryTagsCombineWithFilterTagsAndFolder() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/a.md", "---\ntags: [urgent, acme]\n---\nInvoice\n", in: root)
            try writeNoteFile("work/b.md", "---\ntags: [urgent]\n---\nInvoice\n", in: root)
            try writeNoteFile("work/c.md", "---\ntags: [acme]\n---\nInvoice\n", in: root)
            try writeNoteFile("home/d.md", "---\ntags: [urgent, acme]\n---\nInvoice\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let paths = try await Self.searchedPaths(store, "#acme invoice", folder: "work", tags: ["urgent"])

            #expect(paths == ["work/a.md"])
        }
    }

    // MARK: Results

    @Test func titleMatchesComeFirstThenNewestThenPath() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("body-new.md", "# Notes\n\nAbout acme\n", in: root, modified: Self.newest)
            try writeNoteFile("title-old.md", "# Acme plans\n", in: root, modified: Self.older)
            try writeNoteFile("title-b.md", "# Acme b\n", in: root, modified: Self.newer)
            try writeNoteFile("title-a.md", "# Acme a\n", in: root, modified: Self.newer)
            try writeNoteFile("body-old.md", "# Notes\n\nAcme again\n", in: root, modified: Self.older)
            let store = makeStore(root: root)
            try await store.scan()

            let matches = try await Self.search(store, "acme")

            #expect(
                matches.map(\.summary.path.description) == [
                    "title-a.md", "title-b.md", "title-old.md", "body-new.md", "body-old.md",
                ]
            )
            #expect(matches.map(\.isTitleMatch) == [true, true, true, false, false])
            #expect(matches.map(\.line) == ["# Acme a", "# Acme b", "# Acme plans", "About acme", "Acme again"])
        }
    }

    @Test func aTitleMatchNeedsEveryWordInTheTitle() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "# Acme\n\nInvoice\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let match = try #require(try await Self.search(store, "acme invoice").first)

            #expect(!match.isTitleMatch)
        }
    }

    @Test func lineIsTheFirstBodyLineWithAnyWordAsWritten() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "# Notes\n\nNothing\nThe Caf\u{E9} bill\nAcme invoice\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let match = try #require(try await Self.search(store, "acme cafe").first)

            expectSameBytes(match.line ?? "", "The Caf\u{E9} bill")
        }
    }

    @Test func lineFromACRLFFileHasNoCarriageReturn() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "---\r\ntags: [x]\r\n---\r\nFirst\r\nAcme line\r\nLast\r\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let match = try #require(try await Self.search(store, "acme").first)

            expectSameBytes(match.line ?? "", "Acme line")
        }
    }

    @Test func lineIsNilForATitleOnlyMatch() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "---\ntags: [x]\n---\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let match = try #require(try await Self.search(store, "acme").first)

            #expect(match.isTitleMatch)
            #expect(match.line == nil)
        }
    }

    @Test func readsGoThroughTheCoordinator() async throws {
        try await withTemporaryRoot { root in
            let note = try writeNoteFile("work/a.md", "Acme\n", in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            let scanAccessCount = fileAccess.accesses.count

            _ = try await Self.search(store, "acme")

            #expect(Array(fileAccess.accesses.dropFirst(scanAccessCount)) == [.reading(note.path)])
        }
    }

    // MARK: Failure paths

    @Test(.enabled(if: getuid() != 0))
    func anUnreadableNoteIsMatchedOnItsTitleOnly() async throws {
        try await withTemporaryRoot { root in
            let locked = try writeNoteFile("locked.md", "# Plans\n\nInvoice\n", in: root, modified: Self.newer)
            try writeNoteFile("open.md", "# Plans\n\nInvoice\n", in: root, modified: Self.newer)
            let store = makeStore(root: root)
            try await store.scan()
            try setPermissions(0o000, of: locked)
            defer {
                // Restoring the permissions only helps the cleanup; the temporary root is removed either way
                try? setPermissions(0o644, of: locked)
            }

            let matches = try await Self.search(store, "plans")

            #expect(matches.map(\.summary.path.description) == ["locked.md", "open.md"])
            #expect(matches.map(\.isTitleMatch) == [true, true])
            #expect(matches.map(\.line) == [nil, "# Plans"])
            #expect(try await Self.searchedPaths(store, "plans invoice") == ["open.md"])
        }
    }

    // The superuser can read the attributes of any file
    @Test(.enabled(if: getuid() != 0))
    func aNoteWhoseAttributesCannotBeReadIsMatchedOnItsTitleOnly() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", "# Acme\n\nInvoice\n", in: root)
            let folder = root.appending(component: "work")
            let store = makeStore(root: root)
            try await store.scan()
            try setPermissions(0o000, of: folder)
            defer {
                // Restoring the permissions only helps the cleanup; the temporary root is removed either way
                try? setPermissions(0o755, of: folder)
            }

            let match = try #require(try await Self.search(store, "acme").first)

            #expect(match.summary.path == (try NotePath("work/acme.md")))
            #expect(match.isTitleMatch)
            #expect(match.line == nil)
            #expect(try await Self.searchedPaths(store, "acme invoice").isEmpty)
        }
    }

    @Test func anInvalidFilterFolderIsRejected() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "Acme\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.invalidPath("../x")) {
                try await Self.search(store, "acme", folder: "../x")
            }
        }
    }

    @Test func aMissingFilterFolderFindsNothing() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "Acme\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await Self.searchedPaths(store, "acme", folder: "missing").isEmpty)
        }
    }

    @Test func anInvalidUTF8NoteIsMatchedOnItsTitleOnly() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Data("Invoice ".utf8) + Data([0xFF, 0x0A]), in: root, modified: Self.newer)
            try writeNoteFile("other.md", "Acme\n", in: root, modified: Self.newer)
            let store = makeStore(root: root)
            try await store.scan()

            let matches = try await Self.search(store, "acme")

            #expect(matches.map(\.summary.path.description) == ["acme.md", "other.md"])
            #expect(matches.first?.line == nil)
            #expect(try await Self.searchedPaths(store, "invoice").isEmpty)
        }
    }

    @Test func aNoteDeletedAfterTheScanIsLeftOut() async throws {
        try await withTemporaryRoot { root in
            let gone = try writeNoteFile("acme-gone.md", "Acme\n", in: root)
            try writeNoteFile("acme.md", "Acme\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.removeItem(at: gone)

            #expect(try await Self.searchedPaths(store, "acme") == ["acme.md"])
        }
    }

    @Test func aNoteReplacedBySymbolicLinkAfterTheScanIsLeftOut() async throws {
        try await withTemporaryRoot { outside in
            let target = try writeNoteFile("target.md", "Acme secret\n", in: outside)
            try await withTemporaryRoot { root in
                let note = try writeNoteFile("note.md", "Acme\n", in: root)
                try writeNoteFile("acme.md", "Acme\n", in: root)
                let fileAccess = RecordingFileAccess()
                let store = makeStore(root: root, fileAccess: fileAccess)
                try await store.scan()
                let scanAccessCount = fileAccess.accesses.count
                try FileManager.default.removeItem(at: note)
                try FileManager.default.createSymbolicLink(at: note, withDestinationURL: target)

                #expect(try await Self.searchedPaths(store, "acme") == ["acme.md"])
                #expect(try await Self.searchedPaths(store, "secret").isEmpty)
                #expect(!fileAccess.accesses.dropFirst(scanAccessCount).contains(.reading(note.path)))
            }
        }
    }

    @Test func aNoteWhoseFolderBecameASymbolicLinkIsLeftOut() async throws {
        try await withTemporaryRoot { outside in
            try writeNoteFile("note.md", "Acme secret\n", in: outside)
            try await withTemporaryRoot { root in
                let note = try writeNoteFile("work/note.md", "Acme\n", in: root)
                try writeNoteFile("acme.md", "Acme\n", in: root)
                let fileAccess = RecordingFileAccess()
                let store = makeStore(root: root, fileAccess: fileAccess)
                try await store.scan()
                let scanAccessCount = fileAccess.accesses.count
                let folder = root.appending(component: "work")
                try FileManager.default.removeItem(at: folder)
                try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: outside)

                #expect(try await Self.searchedPaths(store, "acme") == ["acme.md"])
                #expect(try await Self.searchedPaths(store, "secret").isEmpty)
                #expect(!fileAccess.accesses.dropFirst(scanAccessCount).contains(.reading(note.path)))
            }
        }
    }

    @Test func aCancelledSearchThrowsCancellationError() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "Acme\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await Self.search(store, "acme")
            }

            await #expect(throws: CancellationError.self) {
                try await task.value
            }
        }
    }

    @Test func aNotDownloadedNoteIsMatchedOnItsFilenameTitleOnlyAndNeverRead() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "# Acme\n\nBody mentions invoice\n", in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access, contentAvailability: availability)
            try await store.scan()

            #expect(try await Self.searchedPaths(store, "acme") == ["acme.md"])
            #expect(try await Self.searchedPaths(store, "invoice").isEmpty)
            #expect(access.accesses.isEmpty)
        }
    }

    @Test func aNoteEvictedAfterTheScanIsNotRead() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "# Acme\n\nBody mentions invoice\n", in: root)
            let availability = FakeContentAvailability()
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access, contentAvailability: availability)
            try await store.scan()
            let readsAfterScan = access.accesses.count
            availability.setLocal(false, at: file)

            #expect(try await Self.searchedPaths(store, "invoice").isEmpty)
            #expect(try await Self.searchedPaths(store, "acme") == ["acme.md"])
            #expect(access.accesses.count == readsAfterScan)
        }
    }

    @Test func aNoteDownloadedAfterTheScanIsSearchedByItsBody() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "# Acme\n\nBody mentions invoice\n", in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            availability.setLocal(true, at: file)

            #expect(try await Self.searchedPaths(store, "invoice") == ["acme.md"])
        }
    }

    @Test func anEmptyQueryListsNotDownloadedAndLocalNotesWithoutReadingAnyOfThem() async throws {
        try await withTemporaryRoot { root in
            let cloud = try writeNoteFile("cloud.md", "# Cloud\n", in: root)
            try writeNoteFile("local.md", "# Local\n", in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: cloud)
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access, contentAvailability: availability)
            try await store.scan()
            let readsAfterScan = access.accesses.count

            #expect(try await Self.searchedPaths(store, "").sorted() == ["cloud.md", "local.md"])
            #expect(access.accesses.count == readsAfterScan)
        }
    }

    @Test func aNotDownloadedNoteIsSkippedAmongUnreadableAndLocalMatches() async throws {
        try await withTemporaryRoot { root in
            let cloud = try writeNoteFile("invoice cloud.md", "# Cloud\n\ninvoice\n", in: root)
            try writeNoteFile("invoice local.md", "# Local\n\ninvoice\n", in: root)
            try writeNoteFile("binary.md", Data([0xFF, 0xFE, 0x0A]), in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: cloud)
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()

            #expect(
                try await Self.searchedPaths(store, "invoice").sorted() == ["invoice cloud.md", "invoice local.md"]
            )
        }
    }
}
