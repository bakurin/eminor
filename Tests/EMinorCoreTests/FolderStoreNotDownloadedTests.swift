import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreNotDownloadedTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // 2023-11-14T22:13:20Z
    private static let early = Date(timeIntervalSince1970: 1_700_000_000)
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)
    private static let pinnedText = "---\nid: \(idText)\npinned: true\n---\n# Acme\n"
    private static let noteText = "---\nid: \(idText)\ntags: [work]\n---\n# Acme\n\nbody\n"

    @Test func scanListsANotDownloadedNoteByFilenameWithoutReadingIt() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            try writeNoteFile("other.md", "# Other\n", in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access, contentAvailability: availability)

            try await store.scan()

            let summary = try #require(await store.summary(at: try NotePath("acme.md")))
            #expect(!summary.isDownloaded)
            #expect(!summary.isReadable)
            #expect(summary.title == "acme")
            #expect(summary.id == nil)
            #expect(summary.tags.isEmpty)
            #expect(summary.updated == Self.late)
            let readable = try #require(await store.summary(at: try NotePath("other.md")))
            #expect(readable.isDownloaded)
            let readPaths = access.accesses.compactMap { access -> String? in
                if case .reading(let path) = access { path } else { nil }
            }
            #expect(readPaths == [root.appending(component: "other.md").path])
        }
    }

    @Test(arguments: [false, true])
    func aNoteEvictedAfterIndexingKeepsItsIDAndAReadableCopyStaysADuplicate(throughRefresh: Bool) async throws {
        try await withTemporaryRoot { root in
            let owner = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            let id = try #require(NoteID(Self.idText))
            let ownerPath = try NotePath("acme.md")
            let copyPath = try NotePath("acme copy.md")
            availability.setLocal(false, at: owner)

            if throughRefresh {
                try await store.refresh(ownerPath)
            } else {
                try await store.scan()
            }

            let summary = try #require(await store.summary(at: ownerPath))
            #expect(!summary.isDownloaded)
            #expect(summary.id == id)
            #expect(await store.path(for: id) == ownerPath)
            let copy = try #require(await store.summary(at: copyPath))
            #expect(copy.id == nil)
            #expect(copy.isDuplicateID)
        }
    }

    @Test func aNoteNotDownloadedWhenFirstListedHasNoIDAndAReadableCopyTakesIt() async throws {
        try await withTemporaryRoot { root in
            let original = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: original)
            let store = makeStore(root: root, contentAvailability: availability)

            try await store.scan()

            let id = try #require(NoteID(Self.idText))
            #expect(await store.summary(at: try NotePath("acme.md"))?.id == nil)
            #expect(await store.path(for: id) == (try NotePath("acme copy.md")))
        }
    }

    @Test(arguments: [false, true])
    func onceLocalARefreshOrAMetadataOnlyChangeFillsInTheNote(metadataOnly: Bool) async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            let path = try NotePath("acme.md")
            #expect(await store.summary(at: path)?.isDownloaded == false)

            availability.setLocal(true, at: file)
            if metadataOnly {
                try await store.apply(.notes([], metadataOnly: [path]))
            } else {
                try await store.refresh(path)
            }

            let summary = try #require(await store.summary(at: path))
            #expect(summary.isDownloaded)
            #expect(summary.isReadable)
            #expect(summary.title == "Acme")
            #expect(summary.tags == (try tags("work")))
            #expect(summary.id == NoteID(Self.idText))
            #expect(summary.updated == Self.early)
        }
    }

    @Test func aMetadataOnlyChangeOfADownloadedNoteReadsNothing() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access)
            try await store.scan()
            let readsAfterScan = access.accesses.count

            try await store.apply(.notes([], metadataOnly: [try NotePath("acme.md")]))

            #expect(access.accesses.count == readsAfterScan)
        }
    }

    @Test func loadAndChangedVersionThrowNotDownloadedWithoutReadingWhenNotWaiting() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let availability = FakeContentAvailability()
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access, contentAvailability: availability)
            try await store.scan()
            let path = try NotePath("acme.md")
            let note = try await store.load(path)
            availability.setLocal(false, at: file)
            let readsBefore = access.accesses.count

            await #expect(throws: StoreError.notDownloaded(path)) {
                try await store.load(path, waitingForDownload: false)
            }
            await #expect(throws: StoreError.notDownloaded(path)) {
                try await store.changedVersion(of: note, waitingForDownload: false)
            }

            #expect(access.accesses.count == readsBefore)
        }
    }

    @Test func loadWaitingForDownloadReadsTheFileAndAssignIDReadsIt() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "# Acme\n", in: root)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            let path = try NotePath("acme.md")

            let note = try await store.load(path)
            #expect(note.document.body == "# Acme\n")

            let id = try await store.assignID(path)
            #expect(try await store.load(path).document.metadata.id == id)
        }
    }

    @Test func refreshFollowsThePinInTheFile() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.pinnedText, in: root, modified: Self.early)
            let store = makeStore(root: root)
            try await store.scan()
            let path = try NotePath("acme.md")
            #expect(await store.summary(at: path)?.isPinned == true)

            try Data(Self.noteText.utf8).write(to: file, options: .atomic)
            try await store.refresh(path)

            #expect(await store.summary(at: path)?.isPinned == false)
        }
    }

    @Test(arguments: [false, true])
    func aPinnedNoteEvictedAfterIndexingStaysPinned(throughRefresh: Bool) async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.pinnedText, in: root, modified: Self.early)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            let path = try NotePath("acme.md")
            availability.setLocal(false, at: file)

            if throughRefresh {
                try await store.refresh(path)
            } else {
                try await store.scan()
            }

            let summary = try #require(await store.summary(at: path))
            #expect(!summary.isDownloaded)
            #expect(summary.isPinned)
        }
    }

    @Test(arguments: [false, true])
    func aPinnedNoteWithoutIDEvictedAfterIndexingStaysPinned(renamed: Bool) async throws {
        try await withTemporaryRoot { root in
            var file = try writeNoteFile("acme.md", "---\npinned: true\n---\n# Acme\n", in: root, modified: Self.early)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            var name = "acme.md"
            if renamed {
                name = "acme corp.md"
                let target = root.appending(component: name)
                try FileManager.default.moveItem(at: file, to: target)
                file = target
            }
            availability.setLocal(false, at: file)

            try await store.refresh(try NotePath(name))

            let summary = try #require(await store.summary(at: try NotePath(name)))
            #expect(!summary.isDownloaded)
            #expect(summary.isPinned)
        }
    }

    @Test func aPinnedNoteThatBecomesUnreadableIsNoLongerPinned() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.pinnedText, in: root, modified: Self.early)
            let store = makeStore(root: root)
            try await store.scan()
            try Data([0xFF, 0xFE, 0xFD]).write(to: file)

            try await store.refresh(try NotePath("acme.md"))

            let summary = try #require(await store.summary(at: try NotePath("acme.md")))
            #expect(!summary.isReadable)
            #expect(!summary.isPinned)
        }
    }

    @Test func aPinnedNoteEvictedAndRenamedStaysPinnedAfterRefresh() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.pinnedText, in: root, modified: Self.early)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            let renamed = root.appending(component: "acme corp.md")
            try FileManager.default.moveItem(at: file, to: renamed)
            availability.setLocal(false, at: renamed)

            try await store.refresh(try NotePath("acme corp.md"))

            let summary = try #require(await store.summary(at: try NotePath("acme corp.md")))
            #expect(!summary.isDownloaded)
            #expect(summary.isPinned)
            #expect(summary.id == NoteID(Self.idText))
        }
    }

    @Test func aPinnedNoteEvictedThenMovedStaysPinned() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.pinnedText, in: root, modified: Self.early)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            try await store.scan()
            availability.setLocal(false, at: file)
            availability.setLocal(false, at: root.appending(component: "renamed.md"))

            let moved = try await store.move(try NotePath("acme.md"), to: try NotePath("renamed.md"))

            let summary = try #require(await store.summary(at: moved))
            #expect(!summary.isDownloaded)
            #expect(summary.isPinned)
        }
    }

    @Test func aFreshScanOfANotDownloadedNoteIsNotPinned() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.pinnedText, in: root, modified: Self.early)
            let availability = FakeContentAvailability()
            availability.setLocal(false, at: file)
            let store = makeStore(root: root, contentAvailability: availability)

            try await store.scan()

            #expect(await store.summary(at: try NotePath("acme.md"))?.isPinned == false)
        }
    }

    @Test func notDownloadedMapsToIOError() throws {
        #expect(StoreError.notDownloaded(try NotePath("acme.md")).code == "io_error")
    }
}

extension FolderStoreNotDownloadedTests {
    @Test func requestDownloadsRecordsEachPathAndReturnsTheRefusedOnes() async throws {
        try await withTemporaryRoot { root in
            let first = try writeNoteFile("first.md", "# First\n", in: root)
            let second = try writeNoteFile("second.md", "# Second\n", in: root)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            let paths = [try NotePath("first.md"), try NotePath("second.md")]

            let accepted = await store.requestDownloads(among: paths)
            availability.refusesRequests = true
            let refused = await store.requestDownloads(among: paths)

            #expect(accepted.isEmpty)
            #expect(refused == paths)
            #expect(availability.requests == [first, second, first, second].map(\.path))
        }
    }

    @Test func isContentLocalFollowsTheAvailability() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "# Acme\n", in: root)
            let availability = FakeContentAvailability()
            let store = makeStore(root: root, contentAvailability: availability)
            let path = try NotePath("acme.md")

            #expect(store.isContentLocal(of: path))
            availability.setLocal(false, at: file)
            #expect(!store.isContentLocal(of: path))
        }
    }

    @Test func storeAnswersOtherCallsWhileFetchContentIsHeld() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("slow.md", "# Slow\n", in: root)
            try writeNoteFile("other.md", "# Other\n", in: root)
            let gate = GatedFileAccess()
            let store = makeStore(root: root, fileAccess: gate)
            try await store.scan()
            let slow = try NotePath("slow.md")
            gate.holdNext(.reading)

            let fetch = Task { await store.fetchContent(of: slow) }
            await gate.waitUntilHeld()
            let other = try await store.load(try NotePath("other.md"), maximumSize: nil, waitingForDownload: false)
            #expect(other.path == (try NotePath("other.md")))

            gate.release()
            await fetch.value
        }
    }

    @Test func fetchContentReadsTheNoteThroughFileCoordination() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "# Acme\n", in: root)
            let access = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: access)

            await store.fetchContent(of: try NotePath("acme.md"))

            let reads = access.accesses.filter { if case .reading = $0 { true } else { false } }
            #expect(reads == [.reading(file.path)])
        }
    }

    @Test func fetchContentOfAMissingNoteReturns() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)

            await store.fetchContent(of: try NotePath("missing.md"))
        }
    }
}
