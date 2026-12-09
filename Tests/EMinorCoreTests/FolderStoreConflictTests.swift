import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCore

struct FolderStoreConflictTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let otherIDText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a99"
    // 2024-06-04T12:00:00Z
    private static let middle = Date(timeIntervalSince1970: 1_717_502_400)
    private static let middleText = "2024-06-04T12:00:00Z"
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)
    private static let nowText = "2026-11-22T14:20:45Z"
    // The fixed clock in the store's time zone, one hour ahead of UTC
    private static let conflictName = "acme (conflict 2026-11-22 15-20).md"
    private static let diskText = "---\nid: \(idText)\ncreated: \(middleText)\n---\n# Acme\n\nother writer\n"

    private static func originalText(id: String = idText) -> String {
        "---\nid: \(id)\ncreated: \(middleText)\n---\n# Acme\n\noriginal\n"
    }

    // MARK: Conflicts

    @Test func anotherWritersVersionIsKeptAsAConflictNote() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "# Acme\n\nedited\n"
            try writeNoteFile("acme.md", Self.diskText, in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            let conflictPath = try NotePath(Self.conflictName)
            #expect(result.conflictNote == conflictPath)
            let saved = try #require(result.saved)
            let original = try String(contentsOf: file, encoding: .utf8)
            expectSameBytes(
                original,
                "---\nid: \(Self.idText)\ncreated: \(Self.middleText)\nupdated: \(Self.nowText)\n---\n# Acme\n\nedited\n"
            )
            #expect(saved.document.metadata.id == NoteID(Self.idText))
            let copy = NoteDocument(text: try readNoteFile(Self.conflictName, in: root))
            let copyID = try #require(copy.metadata.id)
            #expect(copyID != NoteID(Self.idText))
            #expect(copy.metadata.created == Self.middle)
            #expect(copy.isConflictNote)
            #expect(copy.body == "# Acme\n\nother writer\n")
            expectSameBytes(
                copy.serialized(),
                "---\nid: \(copyID)\ncreated: \(Self.middleText)\nconflict-of: \(Self.idText)\n---\n# Acme\n\nother writer\n"
            )
            let summary = try #require(await store.summary(at: conflictPath))
            #expect(summary.isConflictNote)
            #expect(await store.path(for: copyID) == conflictPath)
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("acme.md")))
        }
    }

    @Test func theConflictNoteOfAPinnedNoteIsNotPinned() async throws {
        try await withTemporaryRoot { root in
            let pinnedText = "---\nid: \(Self.idText)\ncreated: \(Self.middleText)\npinned: true\n---\n# Acme\n\n"
            try writeNoteFile("acme.md", pinnedText + "original\n", in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "# Acme\n\nedited\n"
            try writeNoteFile("acme.md", pinnedText + "other writer\n", in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            #expect(result.conflictNote == (try NotePath(Self.conflictName)))
            let copy = NoteDocument(text: try readNoteFile(Self.conflictName, in: root))
            #expect(!copy.metadata.isPinned)
            #expect(!copy.serialized().contains("pinned"))
            #expect(try readNoteFile("acme.md", in: root).contains("pinned: true"))
            let summary = try #require(await store.summary(at: try NotePath(Self.conflictName)))
            #expect(summary.isConflictNote)
        }
    }

    @Test func aFileThatHoldsTheLoadedContentIsSavedWithoutACopy() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "# Acme\n\nedited\n"

            let result = try await store.saveKeepingConflict(note)

            #expect(result.conflictNote == nil)
            #expect(result.saved != nil)
            #expect(try readNoteFile("acme.md", in: root).contains("edited"))
            #expect(try entries(in: file.deletingLastPathComponent()) == ["acme.md"])
        }
    }

    @Test func aNoteWithoutAnIDGetsOneAndTheCopyNamesIt() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", "Plain\n", in: root, modified: Self.middle)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "Plain, edited\n"
            try writeNoteFile("acme.md", "Plain, other\n", in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            let savedID = try #require(result.saved?.document.metadata.id)
            let onDisk = NoteDocument(text: try readNoteFile("acme.md", in: root))
            #expect(onDisk.metadata.id == savedID)
            let copy = NoteDocument(text: try readNoteFile(Self.conflictName, in: root))
            #expect(copy.isConflictNote)
            #expect(copy.metadata.id != savedID)
            #expect(try readNoteFile(Self.conflictName, in: root).contains("conflict-of: \(savedID)\n"))
            #expect(copy.metadata.created == Self.middle)
            #expect(copy.body == "Plain, other\n")
        }
    }

    @Test func aNoteWhoseIDAnotherFileOwnsGetsANewIDAndTheCopyNamesIt() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("owner.md", Self.originalText(), in: root, modified: Self.late)
            try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("acme.md")))
            var note = try await store.load(try NotePath("owner.md"))
            note.document.body = "# Acme\n\nedited\n"
            try writeNoteFile("owner.md", Self.diskText, in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            let savedID = try #require(result.saved?.document.metadata.id)
            #expect(savedID != NoteID(Self.idText))
            let conflictFile = "owner (conflict 2026-11-22 15-20).md"
            #expect(try readNoteFile(conflictFile, in: root).contains("conflict-of: \(savedID)\n"))
            #expect(await store.path(for: savedID) == (try NotePath("owner.md")))
        }
    }

    @Test func twoConflictsInTheSameMinuteGetANumber() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var first = try await store.load(try NotePath("acme.md"))
            first.document.body = "# Acme\n\nfirst\n"
            try writeNoteFile("acme.md", Self.diskText, in: root, modified: Self.late)
            let firstResult = try await store.saveKeepingConflict(first)

            var second = try await store.load(try NotePath("acme.md"))
            second.document.body = "# Acme\n\nsecond\n"
            try writeNoteFile("acme.md", Self.originalText() + "third writer\n", in: root, modified: Self.late)
            let secondResult = try await store.saveKeepingConflict(second)

            #expect(firstResult.conflictNote == (try NotePath(Self.conflictName)))
            #expect(secondResult.conflictNote == (try NotePath("acme (conflict 2026-11-22 15-20 2).md")))
            #expect(try readNoteFile("acme (conflict 2026-11-22 15-20 2).md", in: root).contains("third writer"))
        }
    }

    @Test func aConflictOfAConflictNoteReplacesItsConflictOf() async throws {
        try await withTemporaryRoot { root in
            let conflictText =
                "---\nid: \(Self.idText)\ncreated: \(Self.middleText)\nconflict-of: \(Self.otherIDText)\n---\nbody\n"
            try writeNoteFile("acme.md", conflictText, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "edited\n"
            try writeNoteFile("acme.md", conflictText + "more\n", in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            #expect(result.saved != nil)
            let copyText = try readNoteFile(Self.conflictName, in: root)
            #expect(copyText.contains("conflict-of: \(Self.idText)\n"))
            #expect(!copyText.contains(Self.otherIDText))
            #expect(copyText.components(separatedBy: "conflict-of").count == 2)
        }
    }

    @Test func aLongStemIsShortenedSoTheNameFitsTheLimit() async throws {
        try await withTemporaryRoot { root in
            let stem = String(repeating: "a", count: 250)
            try writeNoteFile("\(stem).md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("\(stem).md"))
            note.document.body = "edited\n"
            try writeNoteFile("\(stem).md", Self.diskText, in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            let name = try #require(result.conflictNote?.filename)
            #expect(name.utf8.count <= 255)
            #expect(name.hasSuffix(" (conflict 2026-11-22 15-20).md"))
            #expect(name.hasPrefix("aaaa"))
            #expect(noteFileExists(name, in: root))
        }
    }

    // MARK: Edge cases

    @Test func invalidEditorFrontmatterNamesTheDiskVersionsID() async throws {
        try await withTemporaryRoot { root in
            let invalid = "---\nid: [broken\n---\n# Acme\n\noriginal\n"
            try writeNoteFile("acme.md", invalid, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "# Acme\n\nedited\n"
            try writeNoteFile("acme.md", Self.diskText, in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            #expect(result.saved != nil)
            #expect(try readNoteFile(Self.conflictName, in: root).contains("conflict-of: \(Self.idText)\n"))
            expectSameBytes(
                try readNoteFile("acme.md", in: root),
                "---\nid: [broken\n---\n# Acme\n\nedited\n"
            )
        }
    }

    @Test func invalidEditorFrontmatterWithoutADiskIDLeavesConflictOfEmpty() async throws {
        try await withTemporaryRoot { root in
            let invalid = "---\nid: [broken\n---\nbody\n"
            try writeNoteFile("acme.md", invalid, in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "edited\n"
            try writeNoteFile("acme.md", "plain disk text\n", in: root, modified: Self.late)

            _ = try await store.saveKeepingConflict(note)

            let copyText = try readNoteFile(Self.conflictName, in: root)
            #expect(copyText.contains("\nconflict-of:\n"))
            #expect(copyText.hasSuffix("plain disk text\n"))
        }
    }

    @Test func aDiskVersionWithInvalidFrontmatterIsCopiedByteForByte() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "edited\n"
            let broken = "---\nid: [broken\n---\ndisk\n"
            try writeNoteFile("acme.md", broken, in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            #expect(result.saved != nil)
            expectSameBytes(try readNoteFile(Self.conflictName, in: root), broken)
        }
    }

    @Test func aDiskVersionThatIsNotUTF8IsCopiedByteForByte() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "edited\n"
            let bytes = Data([0x61, 0xFF, 0xFE, 0x0A])
            try writeNoteFile("acme.md", bytes, in: root, modified: Self.late)

            let result = try await store.saveKeepingConflict(note)

            #expect(result.saved != nil)
            let copy = try Data(contentsOf: root.appending(path: Self.conflictName))
            #expect(copy == bytes)
        }
    }

    @Test func aDeletedFileIsNotFoundAndNothingIsWritten() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "edited\n"
            try FileManager.default.removeItem(at: file)

            await #expect(throws: StoreError.notFound(try NotePath("acme.md"))) {
                try await store.saveKeepingConflict(note)
            }
            #expect(try entries(in: root).isEmpty)
        }
    }

    @Test func aSecondChangeDuringTheSaveKeepsTheCopyAndBothVersions() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let file = try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            var note = try await store.load(try NotePath("acme.md"))
            note.document.body = "# Acme\n\nedited\n"
            try writeNoteFile("acme.md", Self.diskText, in: root, modified: Self.late)
            let noteWrites = Mutex(0)
            let thirdText = Self.diskText + "third writer\n"
            fileAccess.setHook { access in
                guard access == .writing(file.path) else {
                    return
                }
                let count = noteWrites.withLock { count in
                    count += 1
                    return count
                }
                if count == 2 {
                    try? Data(thirdText.utf8).write(to: file)
                }
            }

            let result = try await store.saveKeepingConflict(note)

            #expect(result.saved == nil)
            #expect(result.conflictNote == (try NotePath(Self.conflictName)))
            expectSameBytes(try readNoteFile("acme.md", in: root), thirdText)
            #expect(try readNoteFile(Self.conflictName, in: root).contains("other writer"))
        }
    }

    @Test func theFirstReadIsACoordinatedWrite() async throws {
        try await withTemporaryRoot { root in
            let fileAccess = RecordingFileAccess()
            let file = try writeNoteFile("acme.md", Self.originalText(), in: root, modified: Self.late)
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            let note = try await store.load(try NotePath("acme.md"))
            let before = fileAccess.accesses.count

            _ = try await store.saveKeepingConflict(note)

            #expect(fileAccess.accesses.dropFirst(before).first == .writing(file.path))
        }
    }
}
