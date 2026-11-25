import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreSaveTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // 2023-11-14T22:13:20Z
    private static let early = Date(timeIntervalSince1970: 1_700_000_000)
    private static let earlyText = "2023-11-14T22:13:20Z"
    // 2024-06-04T12:00:00Z
    private static let middle = Date(timeIntervalSince1970: 1_717_502_400)
    private static let middleText = "2024-06-04T12:00:00Z"
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)
    private static let nowText = "2026-11-22T14:20:45Z"
    private static let noteText = "---\nid: \(idText)\ncreated: \(middleText)\ntags: [work]\n---\n# Acme\n\nbody\n"

    // MARK: Normal save

    @Test func saveWritesTheEditAndSetsUpdatedFromTheClock() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("work/acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("work/acme.md"))

            note.document.body = "# Acme\n\nedited\n"
            let saved = try await store.save(note)

            let expected =
                "---\nid: \(Self.idText)\ncreated: \(Self.middleText)\nupdated: \(Self.nowText)\ntags: [work]\n---\n"
                + "# Acme\n\nedited\n"
            #expect(try Data(contentsOf: file) == Data(expected.utf8))
            #expect(saved.path == (try NotePath("work/acme.md")))
            expectSameBytes(saved.document.serialized(), expected)
            #expect(saved.loadedBytes == Data(expected.utf8))
            let summary = try #require(await store.summary(at: try NotePath("work/acme.md")))
            #expect(summary.id == NoteID(Self.idText))
            #expect(summary.updated >= fixedStoreNow.addingTimeInterval(-1))
            #expect(summary.created == Self.middle)
        }
    }

    // Darwin moves the birth time back to an earlier modification time, and elsewhere a birth time later than the
    // modification time is ignored or missing, so the effective `created` is the modification time on every platform
    @Test func saveAddsAMissingIDAndCreatedWithTheEffectiveCreated() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "Plain note\n", in: root, modified: Self.early)
            let store = makeStore(root: root, seed: 9)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))

            note.document.body = "Plain note, edited\n"
            let saved = try await store.save(note)

            var random = SeededGenerator(seed: 9)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            let expected =
                "---\nid: \(newID)\ncreated: \(Self.earlyText)\nupdated: \(Self.nowText)\n---\n\nPlain note, edited\n"
            #expect(try Data(contentsOf: file) == Data(expected.utf8))
            #expect(saved.document.metadata.id == newID)
            #expect(await store.path(for: newID) == (try NotePath("acme.md")))
            #expect(await store.summary(at: try NotePath("acme.md"))?.title == "Plain note, edited")
        }
    }

    #if canImport(Darwin)
        @Test func saveTakesAMissingCreatedFromTheBirthTime() async throws {
            try await withTemporaryRoot { root in
                let file = try writeNoteFile("acme.md", "---\nid: \(Self.idText)\n---\nbody\n", in: root)
                try FileManager.default.setAttributes(
                    [.creationDate: Self.middle, .modificationDate: Self.late],
                    ofItemAtPath: file.path
                )
                let store = makeStore(root: root)
                var note = try await store.load(try NotePath("acme.md"))

                note.document.body = "edited\n"
                _ = try await store.save(note)

                let expected =
                    "---\nid: \(Self.idText)\ncreated: \(Self.middleText)\nupdated: \(Self.nowText)\n---\nedited\n"
                #expect(try Data(contentsOf: file) == Data(expected.utf8))
            }
        }
    #endif

    @Test func aTagOnlyEditIsSaved() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            var note = try await store.load(try NotePath("acme.md"))

            try note.document.setTags([try EMinorCore.Tag("home")])
            _ = try await store.save(note)

            let expected =
                "---\nid: \(Self.idText)\ncreated: \(Self.middleText)\nupdated: \(Self.nowText)\ntags: [home]\n---\n"
                + "# Acme\n\nbody\n"
            #expect(try Data(contentsOf: file) == Data(expected.utf8))
            #expect(await store.summary(at: try NotePath("acme.md"))?.tags == [try EMinorCore.Tag("home")])
        }
    }

    @Test func aSavedNoteCanBeEditedAndSavedAgain() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "first\n"
            var saved = try await store.save(note)

            saved.document.body = "second\n"
            let savedAgain = try await store.save(saved)

            #expect(NoteDocument(text: try String(contentsOf: file, encoding: .utf8)).body == "second\n")
            #expect(savedAgain.loadedBytes == (try Data(contentsOf: file)))
        }
    }

    // MARK: No-op saves

    @Test func savingAnUnchangedNoteDoesNotTouchTheDisk() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "Plain note\n", in: root, modified: Self.early)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            let note = try await store.load(try NotePath("acme.md"))
            let accessesAfterLoad = fileAccess.accesses

            let saved = try await store.save(note)

            #expect(fileAccess.accesses == accessesAfterLoad)
            #expect(try Data(contentsOf: file) == Data("Plain note\n".utf8))
            let modified = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
            #expect(modified == Self.early)
            #expect(saved.loadedBytes == note.loadedBytes)
            expectSameBytes(saved.document.serialized(), "Plain note\n")
        }
    }

    // An unedited note never reports a conflict, whatever happened on disk
    @Test func savingAnUnchangedNoteWhileTheDiskChangedSucceeds() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let note = try await store.load(try NotePath("acme.md"))
            try writeNoteFile("acme.md", "Changed elsewhere\n", in: root)

            let saved = try await store.save(note)

            #expect(try Data(contentsOf: file) == Data("Changed elsewhere\n".utf8))
            #expect(saved.loadedBytes == Data(Self.noteText.utf8))
        }
    }

    @Test func assigningTheSameBodyIsNotAnEdit() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "a\r\nb\r\n", in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            var note = try await store.load(try NotePath("acme.md"))

            note.document.body = "a\nb\n"
            _ = try await store.save(note)

            #expect(!fileAccess.accesses.contains { if case .writing = $0 { true } else { false } })
        }
    }

    // MARK: Conflicts

    @Test func aFileChangedOnDiskIsAConflictAndKeepsTheDiskContent() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            try writeNoteFile("acme.md", "Changed elsewhere\n", in: root)

            note.document.body = "edited\n"
            await #expect(throws: StoreError.conflict(try NotePath("acme.md"))) {
                try await store.save(note)
            }

            #expect(try Data(contentsOf: file) == Data("Changed elsewhere\n".utf8))
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["acme.md"])
        }
    }

    @Test func aDeletedFileIsNotFound() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            var note = try await store.load(try NotePath("acme.md"))
            try FileManager.default.removeItem(at: file)

            note.document.body = "edited\n"
            await #expect(throws: StoreError.notFound(try NotePath("acme.md"))) {
                try await store.save(note)
            }

            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        }
    }

    // A write through the link would land outside the root
    @Test func aNoteWhoseFolderWasReplacedByASymbolicLinkIsAnInvalidPath() async throws {
        try await withTemporaryRoot { outside in
            try await withTemporaryRoot { root in
                try writeNoteFile("link/acme.md", Self.noteText, in: root)
                let outsideFile = try writeNoteFile("acme.md", Self.noteText, in: outside)
                let store = makeStore(root: root)
                var note = try await store.load(try NotePath("link/acme.md"))
                try FileManager.default.removeItem(at: root.appending(component: "link"))
                try FileManager.default.createSymbolicLink(
                    at: root.appending(component: "link"),
                    withDestinationURL: outside
                )

                note.document.body = "edited\n"
                await #expect(throws: StoreError.invalidPath("link")) {
                    try await store.save(note)
                }

                #expect(try Data(contentsOf: outsideFile) == Data(Self.noteText.utf8))
            }
        }
    }

    @Test func aNoteReplacedByASymbolicLinkIsNotFound() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let target = try writeNoteFile("target.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            var note = try await store.load(try NotePath("acme.md"))
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)

            note.document.body = "edited\n"
            await #expect(throws: StoreError.notFound(try NotePath("acme.md"))) {
                try await store.save(note)
            }

            #expect(try Data(contentsOf: target) == Data(Self.noteText.utf8))
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.path) == target.path)
        }
    }

    @Test func aNoteWhoseFolderWasReplacedByAFileIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            var note = try await store.load(try NotePath("work/acme.md"))
            try FileManager.default.removeItem(at: root.appending(component: "work"))
            let file = try writeNoteFile("work", "Not a folder\n", in: root)

            note.document.body = "edited\n"
            await #expect(throws: StoreError.notFound(try NotePath("work/acme.md"))) {
                try await store.save(note)
            }

            #expect(try Data(contentsOf: file) == Data("Not a folder\n".utf8))
        }
    }

    // A rename by another app leaves the loaded path without a file; the store never writes to the new name
    @Test func aFileRenamedOnlyInCaseIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            var note = try await store.load(try NotePath("acme.md"))
            guard rename(root.path + "/acme.md", root.path + "/Acme.md") == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }

            note.document.body = "edited\n"
            await #expect(throws: StoreError.notFound(try NotePath("acme.md"))) {
                try await store.save(note)
            }

            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["Acme.md"])
            #expect(try Data(contentsOf: root.appending(component: "Acme.md")) == Data(Self.noteText.utf8))
        }
    }

    @Test func aSaveFromAnotherStoreMakesTheFirstStoreConflict() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let app = makeStore(root: root, seed: 1)
            let cli = makeStore(root: root, seed: 2)
            var appNote = try await app.load(try NotePath("acme.md"))
            var cliNote = try await cli.load(try NotePath("acme.md"))

            cliNote.document.body = "from the CLI\n"
            let cliSaved = try await cli.save(cliNote)
            appNote.document.body = "from the app\n"
            await #expect(throws: StoreError.conflict(try NotePath("acme.md"))) {
                try await app.save(appNote)
            }

            #expect(try Data(contentsOf: file) == cliSaved.loadedBytes)
        }
    }

    @Test func theSaveReadsComparesAndReplacesInsideOneCoordinatedWrite() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            var note = try await store.load(try NotePath("acme.md"))
            let accessesAfterLoad = fileAccess.accesses.count

            note.document.body = "edited\n"
            _ = try await store.save(note)

            #expect(Array(fileAccess.accesses.dropFirst(accessesAfterLoad)) == [.writing(file.path)])
        }
    }

    // The hook runs inside the coordinated write before the save's own work, so a change made there is only
    // detected when the comparison runs inside the block
    @Test func aChangeMadeWhenTheCoordinatedWriteStartsIsAConflict() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            var note = try await store.load(try NotePath("acme.md"))
            fileAccess.setHook { access in
                if case .writing = access {
                    // A failed write leaves the file as loaded, so the save succeeds and the expectations fail
                    try? Data("Changed elsewhere\n".utf8).write(to: file)
                }
            }

            note.document.body = "edited\n"
            await #expect(throws: StoreError.conflict(try NotePath("acme.md"))) {
                try await store.save(note)
            }

            #expect(try Data(contentsOf: file) == Data("Changed elsewhere\n".utf8))
        }
    }

    // MARK: Duplicate IDs

    @Test func savingANonOwnerCopyAssignsANewID() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let copyFile = try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root, seed: 4)
            try await store.scan()
            var copy = try await store.load(try NotePath("acme copy.md"))

            copy.document.body = "copy, edited\n"
            let saved = try await store.save(copy)

            var random = SeededGenerator(seed: 4)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            let expected =
                "---\nid: \(newID)\ncreated: \(Self.middleText)\nupdated: \(Self.nowText)\ntags: [work]\n---\n"
                + "copy, edited\n"
            #expect(try Data(contentsOf: copyFile) == Data(expected.utf8))
            #expect(saved.document.metadata.id == newID)
            #expect(newID.uuid.uuid.6 >> 4 == 7)
            #expect(await store.path(for: newID) == (try NotePath("acme copy.md")))
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("acme.md")))
            let copySummary = try #require(await store.summary(at: try NotePath("acme copy.md")))
            #expect(copySummary.id == newID)
            #expect(!copySummary.isDuplicateID)
        }
    }

    @Test func savingTheOwnerKeepsItsID() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var owner = try await store.load(try NotePath("acme.md"))

            owner.document.body = "owner, edited\n"
            let saved = try await store.save(owner)

            #expect(saved.document.metadata.id == NoteID(Self.idText))
            #expect(
                NoteDocument(text: try String(contentsOf: file, encoding: .utf8)).metadata.id == NoteID(Self.idText)
            )
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("acme.md")))
            #expect(await store.summary(at: try NotePath("acme copy.md"))?.isDuplicateID == true)
        }
    }

    // Ownership is decided when saving, not when loading
    @Test func aCopyLoadedWhileTheOwnerExistedKeepsTheIDOnceTheOwnerIsGone() async throws {
        try await withTemporaryRoot { root in
            let ownerFile = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let copyFile = try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var copy = try await store.load(try NotePath("acme copy.md"))

            try FileManager.default.removeItem(at: ownerFile)
            try await store.refresh(try NotePath("acme.md"))
            copy.document.body = "copy, edited\n"
            let saved = try await store.save(copy)

            #expect(saved.document.metadata.id == NoteID(Self.idText))
            let written = NoteDocument(text: try String(contentsOf: copyFile, encoding: .utf8))
            #expect(written.metadata.id == NoteID(Self.idText))
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("acme copy.md")))
        }
    }

    // The index still names the old spelling when the app opens the note before the watcher refreshes it; the copy
    // would win a re-election, so only handing the entry over keeps the id with the renamed note
    @Test func aNoteRenamedOnlyInCaseBeforeARefreshKeepsItsIDWhenSaved() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("copy.md", Self.noteText, in: root, modified: Self.early)
            try await store.refresh(try NotePath("copy.md"))
            guard rename(root.path + "/acme.md", root.path + "/Acme.md") == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            var note = try await store.load(try NotePath("acme.md"))

            note.document.body = "edited\n"
            let saved = try await store.save(note)

            let id = try #require(NoteID(Self.idText))
            #expect(saved.path == (try NotePath("Acme.md")))
            #expect(saved.document.metadata.id == id)
            let written = NoteDocument(
                text: try String(contentsOf: root.appending(component: "Acme.md"), encoding: .utf8)
            )
            #expect(written.metadata.id == id)
            #expect(await store.summaries().map(\.path) == [try NotePath("Acme.md"), try NotePath("copy.md")])
            #expect(await store.path(for: id) == (try NotePath("Acme.md")))
        }
    }

    @Test func aNoteRenamedElsewhereBeforeARefreshKeepsItsIDWhenSaved() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try FileManager.default.createDirectory(
                at: root.appending(component: "clients"),
                withIntermediateDirectories: false
            )
            try FileManager.default.moveItem(
                at: root.appending(component: "acme.md"),
                to: root.appending(path: "clients/acme corp.md")
            )
            var note = try await store.load(try NotePath("clients/acme corp.md"))

            note.document.body = "edited\n"
            let saved = try await store.save(note)

            let id = try #require(NoteID(Self.idText))
            #expect(saved.document.metadata.id == id)
            #expect(await store.summaries().map(\.path) == [try NotePath("clients/acme corp.md")])
            #expect(await store.path(for: id) == (try NotePath("clients/acme corp.md")))
        }
    }

    // A copy the index already lists is never the renamed owner, whatever happened to the owner's path; the
    // arguments are a rename to another name and a case-only rename, which leaves the owner's old path naming a file
    @Test(arguments: ["acme corp.md", "ACME.md"])
    func savingAKnownCopyWhileTheOwnerWasRenamedBeforeARefreshAssignsANewID(ownerName: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root, seed: 4)
            try await store.scan()
            try renameFile("acme.md", to: ownerName, in: root)
            var copy = try await store.load(try NotePath("acme copy.md"))

            copy.document.body = "copy, edited\n"
            let saved = try await store.save(copy)

            let id = try #require(NoteID(Self.idText))
            var random = SeededGenerator(seed: 4)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            #expect(saved.document.metadata.id == newID)
            #expect(await store.path(for: newID) == (try NotePath("acme copy.md")))
            try await store.refresh(try NotePath(ownerName))
            try await store.refresh(try NotePath("acme.md"))
            #expect(await store.path(for: id) == (try NotePath(ownerName)))
            #expect(
                await store.summaries().map(\.path) == [try NotePath(ownerName), try NotePath("acme copy.md")].sorted()
            )
        }
    }

    // The watcher refreshes the new name first, so the app can load and save the note before the old name is seen
    @Test func aRenamedOwnerRefreshedUnderItsNewNameKeepsItsIDWhenSaved() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try renameFile("acme.md", to: "acme corp.md", in: root)
            try await store.refresh(try NotePath("acme corp.md"))
            var note = try await store.load(try NotePath("acme corp.md"))

            note.document.body = "edited\n"
            let saved = try await store.save(note)

            let id = try #require(NoteID(Self.idText))
            #expect(saved.document.metadata.id == id)
            #expect(await store.path(for: id) == (try NotePath("acme corp.md")))
            #expect(await store.summary(at: try NotePath("acme copy.md"))?.isDuplicateID == true)
            #expect(
                await store.summaries().map(\.path) == [try NotePath("acme copy.md"), try NotePath("acme corp.md")]
            )
        }
    }

    // A rename and a copy of the renamed note, both unseen when one of them is saved: only the renamed file is the
    // owner under a new name
    @Test(arguments: [("acme corp copy.md", false), ("acme corp.md", true)])
    func savingBeforeARefreshKeepsTheIDOnlyForTheRenamedOwner(savedName: String, keepsID: Bool) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let store = makeStore(root: root, seed: 4)
            try await store.scan()
            try renameFile("acme.md", to: "acme corp.md", in: root)
            try writeNoteFile("acme corp copy.md", Self.noteText, in: root, modified: Self.early)
            var note = try await store.load(try NotePath(savedName))

            note.document.body = "edited\n"
            let saved = try await store.save(note)

            let id = try #require(NoteID(Self.idText))
            var random = SeededGenerator(seed: 4)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            #expect(saved.document.metadata.id == (keepsID ? id : newID))
            for path in ["acme corp copy.md", "acme corp.md", "acme.md"] {
                try await store.refresh(try NotePath(path))
            }
            #expect(await store.path(for: id) == (try NotePath("acme corp.md")))
            #expect(
                await store.summaries().map(\.path) == [
                    try NotePath("acme corp copy.md"), try NotePath("acme corp.md"),
                ]
            )
        }
    }

    @Test func savingACopyRefreshedFirstAfterAFolderRenameAssignsANewID() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("work/acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root, seed: 4)
            try await store.scan()
            try renameFile("work", to: "clients", in: root)
            try await store.refresh(try NotePath("clients/acme copy.md"))
            var copy = try await store.load(try NotePath("clients/acme copy.md"))

            copy.document.body = "copy, edited\n"
            let saved = try await store.save(copy)

            let id = try #require(NoteID(Self.idText))
            var random = SeededGenerator(seed: 4)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            #expect(saved.document.metadata.id == newID)
            for path in ["clients/acme.md", "work/acme copy.md", "work/acme.md"] {
                try await store.refresh(try NotePath(path))
            }
            #expect(await store.path(for: id) == (try NotePath("clients/acme.md")))
            #expect(await store.path(for: newID) == (try NotePath("clients/acme copy.md")))
            #expect(
                await store.summaries().map(\.path) == [
                    try NotePath("clients/acme copy.md"), try NotePath("clients/acme.md"),
                ]
            )
        }
    }

    // MARK: Invalid frontmatter

    @Test func aBodyEditOfANoteWithInvalidFrontmatterKeepsTheBlock() async throws {
        try await withTemporaryRoot { root in
            let block = "---\nid: nope # hand-edited\ntags: [a\n---\n"
            let file = try writeNoteFile("broken.md", block + "\nbody\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("broken.md"))

            note.document.body = "edited body\n"
            let saved = try await store.save(note)

            #expect(try Data(contentsOf: file) == Data((block + "\nedited body\n").utf8))
            #expect(saved.loadedBytes == Data((block + "\nedited body\n").utf8))
            let summary = try #require(await store.summary(at: try NotePath("broken.md")))
            #expect(summary.isFrontmatterInvalid)
            #expect(summary.title == "edited body")
        }
    }

    // MARK: Helpers

    // Another app renaming the file; a plain rename also changes only the case of a name on case-insensitive volumes
    private func renameFile(_ source: String, to target: String, in root: URL) throws {
        guard rename(root.path + "/" + source, root.path + "/" + target) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
