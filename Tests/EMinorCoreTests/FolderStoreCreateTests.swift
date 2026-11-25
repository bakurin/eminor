import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCore

struct FolderStoreCreateTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let nowText = "2026-11-22T14:20:45Z"

    // MARK: Naming

    @Test func createNamesTheFileAfterTheTitle() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)

            let note = try await store.create(body: "# Acme Corp: Q3 plan\n\nbody\n", folder: "", tags: [])

            #expect(note.path == (try NotePath("acme-corp-q3-plan.md")))
            #expect(try entries(in: root) == ["acme-corp-q3-plan.md"])
        }
    }

    @Test(arguments: ["", "\n\n", "   \n", "# \n"])
    func createWithoutATitleNamesTheFileAfterTheLocalTime(body: String) async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root, timeZone: { TimeZone(secondsFromGMT: 9 * 3600) ?? .gmt })

            let note = try await store.create(body: body, folder: "", tags: [])

            #expect(note.path == (try NotePath("2026-11-22-232045.md")))
        }
    }

    @Test(arguments: ["acme.md", "ACME.md", "Acme.md"])
    func createSkipsANameThatIsTaken(existing: String) async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile(existing, "existing\n", in: root)
            let store = makeStore(root: root)

            let note = try await store.create(body: "# Acme\n", folder: "", tags: [])

            #expect(note.path == (try NotePath("acme-2.md")))
            #expect(try Data(contentsOf: file) == Data("existing\n".utf8))
            #expect(try entries(in: root) == [existing, "acme-2.md"].sorted())
        }
    }

    @Test func createSkipsEveryTakenSuffix() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "one\n", in: root)
            try writeNoteFile("Acme-2.md", "two\n", in: root)
            let store = makeStore(root: root)

            let note = try await store.create(body: "# Acme\n", folder: "", tags: [])

            #expect(note.path == (try NotePath("acme-3.md")))
        }
    }

    @Test(arguments: [(999, true), (1000, false)])
    func createTriesAThousandCandidates(takenCount: Int, succeeds: Bool) async throws {
        try await withTemporaryRoot { root in
            let taken = Slug.candidates(for: "acme").prefix(takenCount).map { "\($0).md" }
            for name in taken {
                FileManager.default.createFile(atPath: root.appending(component: name).path, contents: Data())
            }
            let store = makeStore(root: root)

            if succeeds {
                let note = try await store.create(body: "# Acme\n")
                #expect(note.path == (try NotePath("acme-1000.md")))
            } else {
                let error = await #expect(throws: StoreError.self) {
                    try await store.create(body: "# Acme\n")
                }
                #expect(error?.code == "io_error")
                #expect(try entries(in: root) == taken.sorted())
            }
        }
    }

    // MARK: Content

    @Test func createWritesFrontmatterAndBody() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root, seed: 5)

            let note = try await store.create(
                body: "# Acme\n\nhello\n",
                folder: "",
                tags: [try Tag("work"), try Tag("Clients"), try Tag("work")]
            )

            var random = SeededGenerator(seed: 5)
            let expectedID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            let expected =
                "---\nid: \(expectedID)\ncreated: \(Self.nowText)\nupdated: \(Self.nowText)\ntags: [work, Clients]\n"
                + "---\n\n# Acme\n\nhello\n"
            #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data(expected.utf8))
            #expect(note.loadedBytes == Data(expected.utf8))
            expectSameBytes(note.document.serialized(), expected)
            #expect(note.document.metadata.id == expectedID)
            #expect(note.effectiveCreated == fixedStoreNow)
        }
    }

    @Test func createReadsTheClockOnce() async throws {
        try await withTemporaryRoot { root in
            let readings = Mutex(0)
            let clock: @Sendable () -> Date = {
                let count = readings.withLock { count in
                    count += 1
                    return count
                }
                return fixedStoreNow.addingTimeInterval(Double(count - 1) * 3_600)
            }
            let store = makeStore(root: root, now: clock, timeZone: { .gmt }, seed: 3)

            let note = try await store.create(body: "", folder: "", tags: [])

            var random = SeededGenerator(seed: 3)
            #expect(readings.withLock { $0 } == 1)
            #expect(note.document.metadata.id == NoteID.makeV7(at: fixedStoreNow, using: &random))
            #expect(note.document.metadata.created == fixedStoreNow)
            #expect(note.document.metadata.updated == fixedStoreNow)
            #expect(note.path == (try NotePath("2026-11-22-142045.md")))
        }
    }

    @Test func createWritesLFLineBreaksForCRLFInput() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)

            let note = try await store.create(body: "# Acme\r\n\r\nfirst\r\nsecond\r\n", folder: "", tags: [])

            let data = try Data(contentsOf: root.appending(component: "acme.md"))
            #expect(!data.contains(UInt8(ascii: "\r")))
            expectSameBytes(note.document.body, "# Acme\n\nfirst\nsecond\n")
        }
    }

    @Test func createdNoteIsIndexedAndLoadable() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try await store.scan()

            let note = try await store.create(body: "# Acme\n\nbody\n", folder: "work", tags: [try Tag("work")])

            let id = try #require(note.document.metadata.id)
            #expect(await store.path(for: id) == note.path)
            let summary = try #require(await store.summary(at: note.path))
            #expect(summary.id == id)
            #expect(summary.title == "Acme")
            #expect(summary.tags == [try Tag("work")])
            #expect(summary.created == fixedStoreNow)
            let loaded = try await store.load(note.path)
            #expect(loaded.loadedBytes == note.loadedBytes)
            expectSameBytes(loaded.document.body, "# Acme\n\nbody\n")
        }
    }

    @Test func createdNoteCanBeEditedAndSaved() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            var note = try await store.create(body: "# Acme\n", folder: "", tags: [])

            note.document.body = "# Acme\n\nmore\n"
            let saved = try await store.save(note)

            #expect(saved.document.metadata.id == note.document.metadata.id)
            #expect(saved.document.metadata.created == fixedStoreNow)
        }
    }

    @Test func createWritesThroughOneCoordinatedWrite() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)

            _ = try await store.create(body: "# Acme\n", folder: "", tags: [])

            #expect(fileAccess.accesses == [.writing(root.appending(component: "acme.md").path)])
        }
    }

    // MARK: Input is body

    @Test(arguments: [
        "---\nid: \(idText)\ncreated: 2024-06-04T12:00:00Z\ntags: [old]\n---\n# Old note\n\nold body\n",
        "---\nunclosed block\n",
        "---\ntitle: [unbalanced\n---\nbody\n",
        "---\n---\n",
        "\u{FEFF}---\nid: \(idText)\n---\nbody\n",
    ])
    func createKeepsInputThatLooksLikeFrontmatterInTheBody(body: String) async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root, seed: 7)
            try await store.scan()

            let note = try await store.create(body: body, folder: "", tags: [])

            var random = SeededGenerator(seed: 7)
            let expectedID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            #expect(note.document.metadata.id == expectedID)
            #expect(note.document.metadata.tags.isEmpty)
            let loaded = try await store.load(note.path)
            #expect(loaded.document.frontmatterState == .valid)
            #expect(loaded.document.metadata.id == expectedID)
            expectSameBytes(loaded.document.body, body)
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == nil)
        }
    }

    // MARK: Folders

    @Test func createMakesAMissingNestedFolder() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)

            let note = try await store.create(body: "# Acme\n", folder: "work/clients/2026", tags: [])

            #expect(note.path == (try NotePath("work/clients/2026/acme.md")))
            let file = root.appending(path: "work/clients/2026/acme.md", directoryHint: .notDirectory)
            #expect(try Data(contentsOf: file) == note.loadedBytes)
        }
    }

    // Some platforms store a new folder's name in another normalisation than the one requested; the note's path must
    // name the folder as stored, or a later scan would list the note under a second path
    @Test(arguments: ["caf\u{E9}", "cafe\u{301}"])
    func createInANewFolderUsesTheFolderNameAsStored(folder: String) async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)

            let note = try await store.create(body: "# Acme\n", folder: folder, tags: [])

            let stored = try entries(in: root)
            try #require(stored.count == 1)
            expectSameBytes(note.path.folder, stored[0])
            let freshStore = makeStore(root: root)
            try await freshStore.scan()
            #expect(await freshStore.summaries().map(\.path) == [note.path])
            #expect(await store.summaries().map(\.path) == [note.path])
        }
    }

    @Test func createUsesTheExistingSpellingOfAFolder() async throws {
        try await withTemporaryRoot { root in
            try FileManager.default.createDirectory(
                at: root.appending(path: "work/clients", directoryHint: .isDirectory),
                withIntermediateDirectories: true
            )
            let store = makeStore(root: root)
            try await store.scan()

            let note = try await store.create(body: "# Acme\n", folder: "Work/CLIENTS", tags: [])

            #expect(note.path == (try NotePath("work/clients/acme.md")))
            #expect(try entries(in: root) == ["work"])
            #expect(try entries(in: root.appending(component: "work")) == ["clients"])
            #expect(await store.summaries().map(\.path) == [try NotePath("work/clients/acme.md")])
        }
    }

    @Test(arguments: ["..", "../outside", ".trash", "work/.git", "/tmp", "work/", "a//b", "."])
    func createRejectsAnInvalidFolder(folder: String) async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)

            await #expect(throws: StoreError.invalidPath(folder)) {
                try await store.create(body: "# Acme\n", folder: folder, tags: [])
            }
            let names = try entries(in: root)
            #expect(names.isEmpty)
        }
    }

    @Test(arguments: [("link", "link"), ("link/sub", "link/sub"), ("Link", "link")])
    func createRejectsASymlinkedFolder(folder: String, reported: String) async throws {
        try await withTemporaryRoot { outside in
            try await withTemporaryRoot { root in
                try FileManager.default.createSymbolicLink(
                    at: root.appending(component: "link"),
                    withDestinationURL: outside
                )
                let store = makeStore(root: root)

                await #expect(throws: StoreError.invalidPath(reported)) {
                    try await store.create(body: "# Acme\n", folder: folder, tags: [])
                }
                #expect(try entries(in: outside).isEmpty)
                #expect(try entries(in: root) == ["link"])
            }
        }
    }

    @Test func createFailsWhenAFileIsInTheWayOfTheFolder() async throws {
        try await withTemporaryRoot { root in
            try Data("text".utf8).write(to: root.appending(component: "work"))
            let store = makeStore(root: root)

            let error = await #expect(throws: StoreError.self) {
                try await store.create(body: "# Acme\n", folder: "work", tags: [])
            }
            #expect(error?.code == "io_error")
            #expect(try Data(contentsOf: root.appending(component: "work")) == Data("text".utf8))
        }
    }

    // An unmounted volume or a mistyped notes folder must not turn into a new folder nobody scans
    @Test(arguments: ["", "work"])
    func createFailsWithoutCreatingAMissingRoot(folder: String) async throws {
        try await withTemporaryRoot { root throws in
            let notesRoot = root.appending(path: "missing/notes")
            let store = makeStore(root: notesRoot)

            await #expect(throws: StoreError.io(notesRoot, reason: "open notes folder")) {
                try await store.create(body: "# Acme\n", folder: folder, tags: [])
            }
            #expect(try entries(in: root).isEmpty)
        }
    }

    @Test func createFailsWhenTheRootIsAFile() async throws {
        try await withTemporaryRoot { root in
            let notesRoot = root.appending(component: "notes")
            try Data("text".utf8).write(to: notesRoot)
            let store = makeStore(root: notesRoot)

            await #expect(throws: StoreError.io(notesRoot, reason: "open notes folder")) {
                try await store.create(body: "# Acme\n", folder: "", tags: [])
            }
            #expect(try Data(contentsOf: notesRoot) == Data("text".utf8))
        }
    }

    // MARK: Concurrency

    // The two stores stand for the CLI and the app writing into one folder at the same time
    @Test func twoStoresCreatingNotesWithTheSameTitleNeverShareAFile() async throws {
        let notesPerStore = 5
        for _ in 0..<20 {
            try await withTemporaryRoot { root in
                let stores = [makeStore(root: root, seed: 1), makeStore(root: root, seed: 2)]
                let created = try await withThrowingTaskGroup(of: (Int, String, LoadedNote).self) { group in
                    for (storeNumber, store) in stores.enumerated() {
                        for number in 0..<notesPerStore {
                            group.addTask {
                                let marker = "marker-\(storeNumber)-\(number)"
                                let note = try await store.create(body: "# Same\n\n\(marker)\n", folder: "", tags: [])
                                return (storeNumber, marker, note)
                            }
                        }
                    }
                    return try await group.reduce(into: []) { $0.append($1) }
                }

                #expect(Set(created.map(\.2.path)).count == created.count)
                for (_, marker, note) in created {
                    let text = try String(contentsOf: root.appending(component: note.path.filename), encoding: .utf8)
                    #expect(text.contains(marker))
                    #expect(note.loadedBytes == Data(text.utf8))
                }
                for (storeNumber, store) in stores.enumerated() {
                    let expectedPaths = created.filter { $0.0 == storeNumber }.map(\.2.path).sorted()
                    #expect(await store.summaries().map(\.path) == expectedPaths)
                }

                let names = try entries(in: root)
                #expect(names.count == stores.count * notesPerStore)
                #expect(names.allSatisfy { $0.hasPrefix("same") && $0.hasSuffix(".md") })
                var markers: [String] = []
                for name in names {
                    let text = try String(contentsOf: root.appending(component: name), encoding: .utf8)
                    #expect(!text.isEmpty)
                    markers += text.split(separator: "\n").filter { $0.hasPrefix("marker-") }.map(String.init)
                }
                let expected = (0..<stores.count).flatMap { storeNumber in
                    (0..<notesPerStore).map { "marker-\(storeNumber)-\($0)" }
                }
                #expect(markers.sorted() == expected.sorted())
            }
        }
    }
}
