import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCore

struct FolderStoreMoveTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // 2023-11-14T22:13:20Z
    private static let early = Date(timeIntervalSince1970: 1_700_000_000)
    // 2024-06-04T12:00:00Z
    private static let middleText = "2024-06-04T12:00:00Z"
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)
    private static let noteText = "---\nid: \(idText)\ncreated: \(middleText)\ntags: [work]\n---\n# Acme\n\nbody\r\n"

    // MARK: Move

    @Test(arguments: [
        ("acme.md", "renamed.md", "renamed.md"),
        ("acme.md", "archive/2026/acme.md", "archive/2026/acme.md"),
        ("work/acme.md", "acme.md", "acme.md"),
        ("work/acme.md", "work/Acme.md", "work/Acme.md"),
        ("work/acme.md", "Work/ACME.MD", "work/ACME.MD"),
        ("Work/Acme.md", "Work/renamed.md", "work/renamed.md"),
    ])
    func moveKeepsTheFileAndItsID(source: String, target: String, expected: String) async throws {
        try await withTemporaryRoot { root in
            let sourceFile = try writeNoteFile(source.lowercased(), Self.noteText, in: root, modified: Self.early)
            let identity = try fileIdentity(sourceFile)
            let store = makeStore(root: root)
            try await store.scan()

            let moved = try await store.move(try NotePath(source), to: try NotePath(target))

            let expectedPath = try NotePath(expected)
            #expect(moved == expectedPath)
            let destination = root.appending(path: expected, directoryHint: .notDirectory)
            #expect(try entries(in: destination.deletingLastPathComponent()).contains(expectedPath.filename))
            #expect(try Data(contentsOf: destination) == Data(Self.noteText.utf8))
            #expect(try fileIdentity(destination) == identity)
            #expect(
                try FileManager.default.attributesOfItem(atPath: destination.path)[.modificationDate] as? Date
                    == Self.early
            )
            #expect(await store.summaries().map(\.path) == [expectedPath])
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == expectedPath)
            #expect(await store.summary(at: expectedPath)?.title == "Acme")
        }
    }

    @Test func moveUpdatesAFallbackTitle() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("old name.md", "", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let moved = try await store.move(try NotePath("old name.md"), to: try NotePath("new name.md"))

            #expect(await store.summary(at: moved)?.title == "new name")
        }
    }

    @Test func moveGoesThroughOneCoordinatedMove() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)

            _ = try await store.move(try NotePath("acme.md"), to: try NotePath("archive/acme.md"))

            let source = root.appending(component: "acme.md").path
            let destination = root.appending(path: "archive/acme.md").path
            #expect(fileAccess.accesses == [.moving(source, destination), .reading(destination)])
        }
    }

    // A copy that a fresh scan would prefer stays a duplicate: the owner takes its id along
    @Test func aMovedOwnerKeepsItsIDAgainstAPreferredCopy() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            let earlierCopy = Self.noteText.replacingOccurrences(of: Self.middleText, with: "2020-01-01T00:00:00Z")
            try writeNoteFile("acme copy.md", earlierCopy, in: root)
            try await store.refresh(try NotePath("acme copy.md"))

            let moved = try await store.move(try NotePath("acme.md"), to: try NotePath("archive/acme.md"))

            #expect(await store.path(for: try #require(NoteID(Self.idText))) == moved)
            #expect(await store.summary(at: try NotePath("acme copy.md"))?.isDuplicateID == true)
        }
    }

    @Test func moveOntoItselfChangesNothing() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)

            let moved = try await store.move(try NotePath("acme.md"), to: try NotePath("acme.md"))

            #expect(moved == (try NotePath("acme.md")))
            #expect(try Data(contentsOf: file) == Data(Self.noteText.utf8))
            #expect(fileAccess.accesses.isEmpty)
        }
    }

    // MARK: Move failures

    @Test(arguments: ["missing.md", "work/acme.md", "acme.md/acme.md"])
    func moveOfAMissingNoteIsNotFound(source: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let sourcePath = try NotePath(source)

            await #expect(throws: StoreError.notFound(sourcePath)) {
                try await store.move(sourcePath, to: try NotePath("archive/renamed.md"))
            }
            #expect(try entries(in: root) == ["acme.md"])
        }
    }

    @Test func moveOfAFolderNamedLikeANoteIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try FileManager.default.createDirectory(
                at: root.appending(component: "folder.md"),
                withIntermediateDirectories: true
            )
            let store = makeStore(root: root)
            let source = try NotePath("folder.md")

            await #expect(throws: StoreError.notFound(source)) {
                try await store.move(source, to: try NotePath("renamed.md"))
            }
            #expect(try entries(in: root) == ["folder.md"])
        }
    }

    @Test(arguments: ["other.md", "Other.md", "OTHER.MD", "archive/Acme.md", "Archive/ACME.md", "caf\u{E9}.md"])
    func moveOntoAnExistingNameIsNameTaken(target: String) async throws {
        try await withTemporaryRoot { root in
            let files = [
                ("acme.md", "acme\n"), ("other.md", "other\n"), ("archive/acme.md", "archived\n"),
                ("cafe\u{301}.md", "cafe\n"),
            ]
            for (path, text) in files {
                try writeNoteFile(path, text, in: root)
            }
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            let summaries = await store.summaries()
            let scanAccesses = fileAccess.accesses.count
            let targetPath = try NotePath(target)

            await #expect(throws: StoreError.nameTaken(targetPath)) {
                try await store.move(try NotePath("acme.md"), to: targetPath)
            }

            for (path, text) in files {
                #expect(try Data(contentsOf: root.appending(path: path)) == Data(text.utf8))
            }
            #expect(fileAccess.accesses.count == scanAccesses)
            #expect(await store.summaries() == summaries)
        }
    }

    @Test(arguments: [("acme.md", "link/acme.md", "link"), ("link/note.md", "renamed.md", "link")])
    func moveThroughASymlinkedFolderIsInvalidPath(source: String, target: String, reported: String) async throws {
        try await withTemporaryRoot { outside in
            try await withTemporaryRoot { root in
                try writeNoteFile("acme.md", Self.noteText, in: root)
                try writeNoteFile("note.md", "outside\n", in: outside)
                try FileManager.default.createSymbolicLink(
                    at: root.appending(component: "link"),
                    withDestinationURL: outside
                )
                let store = makeStore(root: root)

                await #expect(throws: StoreError.invalidPath(reported)) {
                    try await store.move(try NotePath(source), to: try NotePath(target))
                }
                #expect(try entries(in: root) == ["acme.md", "link"])
                #expect(try entries(in: outside) == ["note.md"])
            }
        }
    }

    @Test func moveFailsWhenAFileIsInTheWayOfTheTargetFolder() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            try Data("text".utf8).write(to: root.appending(component: "archive"))
            let store = makeStore(root: root)

            let error = await #expect(throws: StoreError.self) {
                try await store.move(try NotePath("acme.md"), to: try NotePath("archive/acme.md"))
            }
            #expect(error?.code == "io_error")
            #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data(Self.noteText.utf8))
        }
    }

    // MARK: Trash

    @Test(arguments: [
        ("acme.md", ".trash/acme.md"),
        ("work/clients/acme.md", ".trash/work/clients/acme.md"),
        ("Work/Acme.md", ".trash/work/acme.md"),
    ])
    func trashMovesTheNoteIntoTheTrashKeepingItsPath(source: String, expected: String) async throws {
        try await withTemporaryRoot { root in
            let sourceFile = try writeNoteFile(source.lowercased(), Self.noteText, in: root)
            let identity = try fileIdentity(sourceFile)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            let scanAccesses = fileAccess.accesses.count

            let trashed = try await store.trash(try NotePath(source))

            let destination = root.appending(path: expected, directoryHint: .notDirectory)
            #expect(trashed.path == destination.path)
            #expect(try Data(contentsOf: destination) == Data(Self.noteText.utf8))
            #expect(try fileIdentity(destination) == identity)
            #expect(!FileManager.default.fileExists(atPath: sourceFile.path))
            #expect(Array(fileAccess.accesses.dropFirst(scanAccesses)) == [.moving(sourceFile.path, destination.path)])
            #expect(await store.summaries().isEmpty)
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == nil)
        }
    }

    @Test func trashingTheSameNameTwiceSuffixesTheSecond() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try writeNoteFile("acme.md", "first\n", in: root)
            _ = try await store.trash(try NotePath("acme.md"))
            try writeNoteFile("acme.md", "second\n", in: root)

            let trashed = try await store.trash(try NotePath("acme.md"))

            #expect(trashed.path == root.appending(path: ".trash/acme-2.md").path)
            let trash = root.appending(component: ".trash")
            #expect(try Data(contentsOf: trash.appending(component: "acme.md")) == Data("first\n".utf8))
            #expect(try Data(contentsOf: trash.appending(component: "acme-2.md")) == Data("second\n".utf8))
        }
    }

    @Test(arguments: [
        ("acme.md", ["Acme.md"], "acme-2.md"),
        ("acme.md", ["ACME.MD", "acme-2.md"], "acme-3.md"),
        ("Acme.MD", ["Acme.MD"], "Acme-2.MD"),
        ("caf\u{E9}.md", ["CAFE\u{301}.md"], "caf\u{E9}-2.md"),
    ])
    func trashSkipsANameThatClashesInTheTrash(source: String, existing: [String], expected: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(source, "note\n", in: root)
            for name in existing {
                try writeNoteFile(".trash/\(name)", "old \(name)\n", in: root)
            }
            let store = makeStore(root: root)

            let trashed = try await store.trash(try NotePath(source))

            let trash = root.appending(component: ".trash")
            let names = try entries(in: trash)
            #expect(names.count == existing.count + 1)
            let trashedName = trashed.lastPathComponent
            expectSameBytes(
                trashedName.precomposedStringWithCanonicalMapping,
                expected.precomposedStringWithCanonicalMapping
            )
            #expect(names.contains(trashedName))
            #expect(try Data(contentsOf: trashed) == Data("note\n".utf8))
            for name in existing {
                #expect(try Data(contentsOf: trash.appending(component: name)) == Data("old \(name)\n".utf8))
            }
        }
    }

    // Another writer can take the name between choosing it and moving onto it
    @Test func trashMovesOnWhenTheNameIsTakenDuringTheMove() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "note\n", in: root)
            try FileManager.default.createDirectory(
                at: root.appending(component: ".trash"),
                withIntermediateDirectories: true
            )
            let racing = root.appending(path: ".trash/acme.md")
            let fileAccess = RecordingFileAccess()
            fileAccess.setHook { access in
                if case .moving(_, racing.path) = access {
                    FileManager.default.createFile(atPath: racing.path, contents: Data("racing\n".utf8))
                }
            }
            let store = makeStore(root: root, fileAccess: fileAccess)

            let trashed = try await store.trash(try NotePath("acme.md"))

            #expect(trashed.path == root.appending(path: ".trash/acme-2.md").path)
            #expect(try Data(contentsOf: trashed) == Data("note\n".utf8))
            #expect(try Data(contentsOf: racing) == Data("racing\n".utf8))
        }
    }

    @Test(arguments: [(999, true), (1000, false)])
    func trashTriesAThousandCandidates(takenCount: Int, succeeds: Bool) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let trash = root.appending(component: ".trash")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            let taken = Slug.candidates(for: "acme").prefix(takenCount).map { "\($0).md" }
            for name in taken {
                FileManager.default.createFile(atPath: trash.appending(component: name).path, contents: Data())
            }
            let store = makeStore(root: root)
            try await store.scan()

            if succeeds {
                let trashed = try await store.trash(try NotePath("acme.md"))
                #expect(trashed.path == trash.appending(component: "acme-1000.md").path)
            } else {
                let error = await #expect(throws: StoreError.self) {
                    try await store.trash(try NotePath("acme.md"))
                }
                #expect(error?.code == "io_error")
                #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data(Self.noteText.utf8))
                #expect(try entries(in: trash) == taken.sorted())
                #expect(await store.summaries().map(\.path) == [try NotePath("acme.md")])
            }
        }
    }

    @Test func trashingTheOwnerHandsItsIDToARemainingCopy() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()

            _ = try await store.trash(try NotePath("acme.md"))

            let id = try #require(NoteID(Self.idText))
            #expect(await store.path(for: id) == (try NotePath("acme copy.md")))
            let copy = try #require(await store.summary(at: try NotePath("acme copy.md")))
            #expect(copy.id == id)
            #expect(!copy.isDuplicateID)
        }
    }

    @Test func trashedNotesAreNotScanned() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            try writeNoteFile("work/other.md", "other\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            _ = try await store.trash(try NotePath("acme.md"))
            _ = try await store.trash(try NotePath("work/other.md"))
            try await store.scan()

            #expect(await store.summaries().isEmpty)
            let freshStore = makeStore(root: root)
            try await freshStore.scan()
            #expect(await freshStore.summaries().isEmpty)
        }
    }

    @Test(arguments: ["missing.md", "work/acme.md", "acme.md/acme.md"])
    func trashOfAMissingNoteIsNotFound(source: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            let sourcePath = try NotePath(source)

            await #expect(throws: StoreError.notFound(sourcePath)) {
                try await store.trash(sourcePath)
            }
            #expect(try entries(in: root) == ["acme.md"])
        }
    }

    @Test func trashOfASymlinkedNoteIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("target.md", Self.noteText, in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link.md"),
                withDestinationURL: root.appending(component: "target.md")
            )
            let store = makeStore(root: root)
            let link = try NotePath("link.md")

            await #expect(throws: StoreError.notFound(link)) {
                try await store.trash(link)
            }
            #expect(try entries(in: root) == ["link.md", "target.md"])
        }
    }

    @Test func trashThroughASymlinkedFolderIsInvalidPath() async throws {
        try await withTemporaryRoot { outside in
            try await withTemporaryRoot { root in
                try writeNoteFile("note.md", "outside\n", in: outside)
                try FileManager.default.createSymbolicLink(
                    at: root.appending(component: "link"),
                    withDestinationURL: outside
                )
                let store = makeStore(root: root)

                await #expect(throws: StoreError.invalidPath("link")) {
                    try await store.trash(try NotePath("link/note.md"))
                }
                #expect(try entries(in: root) == ["link"])
                #expect(try entries(in: outside) == ["note.md"])
            }
        }
    }

    // MARK: Races with another writer

    // The listing check passes, so only the move itself can notice the name taken in the meantime
    @Test func moveIsNameTakenWhenTheTargetAppearsDuringTheMove() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "note\n", in: root)
            let racing = root.appending(component: "renamed.md")
            let fileAccess = RecordingFileAccess()
            fileAccess.setHook { access in
                if case .moving = access {
                    FileManager.default.createFile(atPath: racing.path, contents: Data("racing\n".utf8))
                }
            }
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            let target = try NotePath("renamed.md")

            await #expect(throws: StoreError.nameTaken(target)) {
                try await store.move(try NotePath("acme.md"), to: target)
            }

            #expect(try Data(contentsOf: root.appending(component: "acme.md")) == Data("note\n".utf8))
            #expect(try Data(contentsOf: racing) == Data("racing\n".utf8))
            #expect(await store.summaries().map(\.path) == [try NotePath("acme.md")])
        }
    }

    @Test(arguments: [true, false])
    func aNoteDeletedDuringTheMoveIsNotFound(isTrash: Bool) async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "note\n", in: root)
            let fileAccess = RecordingFileAccess()
            fileAccess.setHook { access in
                if case .moving = access {
                    // A failure leaves the file in place, so the move succeeds and the expectation fails
                    try? FileManager.default.removeItem(at: file)
                }
            }
            let store = makeStore(root: root, fileAccess: fileAccess)
            let source = try NotePath("acme.md")

            await #expect(throws: StoreError.notFound(source)) {
                if isTrash {
                    _ = try await store.trash(source)
                } else {
                    _ = try await store.move(source, to: try NotePath("archive/renamed.md"))
                }
            }
        }
    }

    // MARK: Stale index spellings

    // The index still names the old spelling when the note is moved before the watcher refreshes it; the copy would
    // win a re-election, so only handing the entry over keeps the id with the moved note
    @Test func moveAfterAnExternalCaseOnlyRenameCarriesTheIndexEntry() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("copy.md", Self.noteText, in: root, modified: Self.early)
            try await store.refresh(try NotePath("copy.md"))
            try renameFile("acme.md", to: "Acme.md", in: root)

            let moved = try await store.move(try NotePath("acme.md"), to: try NotePath("archive/acme.md"))

            let id = try #require(NoteID(Self.idText))
            #expect(moved == (try NotePath("archive/acme.md")))
            #expect(await store.summaries().map(\.path) == [try NotePath("archive/acme.md"), try NotePath("copy.md")])
            #expect(await store.path(for: id) == moved)
        }
    }

    @Test func trashAfterAnExternalCaseOnlyRenameRemovesTheIndexEntry() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try renameFile("acme.md", to: "Acme.md", in: root)

            _ = try await store.trash(try NotePath("acme.md"))

            #expect(await store.summaries().isEmpty)
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == nil)
        }
    }

    // A link in the trash would carry the note out of the root
    @Test(arguments: [".trash", ".trash/work"])
    func trashIntoASymlinkedTrashFolderIsInvalidPath(link: String) async throws {
        try await withTemporaryRoot { outside in
            try await withTemporaryRoot { root in
                try writeNoteFile("work/acme.md", Self.noteText, in: root)
                try FileManager.default.createDirectory(
                    at: root.appending(path: link).deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.createSymbolicLink(
                    at: root.appending(path: link),
                    withDestinationURL: outside
                )
                let store = makeStore(root: root)
                try await store.scan()

                await #expect(throws: StoreError.invalidPath(".trash/work")) {
                    try await store.trash(try NotePath("work/acme.md"))
                }

                #expect(try Data(contentsOf: root.appending(path: "work/acme.md")) == Data(Self.noteText.utf8))
                #expect(try entries(in: outside).isEmpty)
                #expect(await store.summaries().map(\.path) == [try NotePath("work/acme.md")])
            }
        }
    }

    // MARK: Saving after a trash

    // Ownership is decided when saving, not when loading
    @Test func aCopyLoadedWhileTheOwnerExistedKeepsTheIDOnceTheOwnerIsTrashed() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let copyFile = try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var copy = try await store.load(try NotePath("acme copy.md"))

            _ = try await store.trash(try NotePath("acme.md"))
            copy.document.body = "copy, edited\n"
            let saved = try await store.save(copy)

            let id = try #require(NoteID(Self.idText))
            #expect(saved.document.metadata.id == id)
            let written = NoteDocument(text: try String(contentsOf: copyFile, encoding: .utf8))
            #expect(written.metadata.id == id)
            #expect(await store.path(for: id) == (try NotePath("acme copy.md")))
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
