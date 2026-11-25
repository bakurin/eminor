import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreAssignIDTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // 2023-11-14T22:13:20Z
    private static let early = Date(timeIntervalSince1970: 1_700_000_000)
    private static let earlyText = "2023-11-14T22:13:20Z"
    private static let middleText = "2024-06-04T12:00:00Z"
    // 2025-06-15T15:06:40Z
    private static let late = Date(timeIntervalSince1970: 1_750_000_000)
    private static let nowText = "2026-11-22T14:20:45Z"
    private static let noteText = "---\nid: \(idText)\ncreated: \(middleText)\ntags: [work]\n---\n# Acme\n\nbody\n"

    // MARK: Assigning

    // The effective `created` is the modification time on every platform, as in the save tests
    @Test func aNoteWithoutIDGetsANewIDAndItsEffectiveCreated() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", "Plain note\r\nsecond line\r\n", in: root, modified: Self.early)
            let store = makeStore(root: root, seed: 9)
            try await store.scan()

            let id = try await store.assignID(try NotePath("acme.md"))

            var random = SeededGenerator(seed: 9)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            #expect(id == newID)
            #expect(newID.uuid.uuid.6 >> 4 == 7)
            let written = try String(contentsOf: file, encoding: .utf8)
            let document = NoteDocument(text: written)
            #expect(document.metadata.id == newID)
            #expect(document.metadata.created == Self.early)
            expectSameBytes(
                written,
                "---\r\nid: \(newID)\r\ncreated: \(Self.earlyText)\r\nupdated: \(Self.nowText)\r\n---\r\n\r\n"
                    + "Plain note\r\nsecond line\r\n"
            )
            #expect(await store.path(for: newID) == (try NotePath("acme.md")))
            #expect(await store.summary(at: try NotePath("acme.md"))?.id == newID)
        }
    }

    @Test func aNoteWithFrontmatterButNoIDKeepsItsOtherKeys() async throws {
        try await withTemporaryRoot { root in
            let text = "---\ntags: [x]\ncreated: \(Self.middleText)\nproject: acme\n---\nbody\n"
            let file = try writeNoteFile("acme.md", text, in: root, modified: Self.early)
            let store = makeStore(root: root, seed: 5)
            try await store.scan()

            let id = try await store.assignID(try NotePath("acme.md"))

            var random = SeededGenerator(seed: 5)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            #expect(id == newID)
            expectSameBytes(
                try String(contentsOf: file, encoding: .utf8),
                "---\nid: \(newID)\ntags: [x]\ncreated: \(Self.middleText)\nupdated: \(Self.nowText)\nproject: acme\n---\n"
                    + "body\n"
            )
        }
    }

    @Test func aDuplicateGetsANewIDAndTheOwnerKeepsItsOwn() async throws {
        try await withTemporaryRoot { root in
            let ownerFile = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let copyFile = try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let store = makeStore(root: root, seed: 4)
            try await store.scan()

            let id = try await store.assignID(try NotePath("acme copy.md"))

            var random = SeededGenerator(seed: 4)
            let newID = NoteID.makeV7(at: fixedStoreNow, using: &random)
            #expect(id == newID)
            let expected =
                "---\nid: \(newID)\ncreated: \(Self.middleText)\nupdated: \(Self.nowText)\ntags: [work]\n---\n"
                + "# Acme\n\nbody\n"
            #expect(try Data(contentsOf: copyFile) == Data(expected.utf8))
            #expect(try Data(contentsOf: ownerFile) == Data(Self.noteText.utf8))
            #expect(await store.path(for: newID) == (try NotePath("acme copy.md")))
            #expect(await store.path(for: try #require(NoteID(Self.idText))) == (try NotePath("acme.md")))
            #expect(await store.summary(at: try NotePath("acme copy.md"))?.isDuplicateID == false)
        }
    }

    @Test func anOwnerIsReturnedUnchangedAndNotWritten() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()

            let id = try await store.assignID(try NotePath("acme.md"))

            #expect(id == NoteID(Self.idText))
            #expect(!fileAccess.accesses.contains { if case .writing = $0 { true } else { false } })
            #expect(try Data(contentsOf: file) == Data(Self.noteText.utf8))
            let modified = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
            #expect(modified == Self.early)
        }
    }

    // The index still names the old path, which would make the renamed owner look like a copy of itself
    @Test(arguments: ["acme corp.md", "ACME.md"])
    func anOwnerRenamedBeforeARefreshIsNotWritten(newName: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            guard rename(root.path + "/acme.md", root.path + "/" + newName) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }

            let id = try await store.assignID(try NotePath(newName))

            #expect(id == NoteID(Self.idText))
            #expect(!fileAccess.accesses.contains { if case .writing = $0 { true } else { false } })
            let file = root.appending(component: newName, directoryHint: .notDirectory)
            #expect(try Data(contentsOf: file) == Data(Self.noteText.utf8))
        }
    }

    // Before a scan the index knows no owner, so nothing says another note owns the id
    @Test func anIDTheIndexDoesNotKnowIsReturnedWithoutWriting() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)

            let id = try await store.assignID(try NotePath("acme.md"))

            #expect(id == NoteID(Self.idText))
            #expect(!fileAccess.accesses.contains { if case .writing = $0 { true } else { false } })
            #expect(try Data(contentsOf: file) == Data(Self.noteText.utf8))
        }
    }

    @Test func afterAssigningTheDoctorReportsNoMissingOrDuplicateIDs() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText, in: root, modified: Self.early)
            try writeNoteFile("acme copy.md", Self.noteText, in: root, modified: Self.late)
            try writeNoteFile("plain.md", "Plain note\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            let before = try await store.diagnose()
            #expect(before.missingIDs == [try NotePath("plain.md")])
            #expect(before.duplicateIDs.flatMap(\.duplicates) == [try NotePath("acme copy.md")])

            for path in before.missingIDs + before.duplicateIDs.flatMap(\.duplicates) {
                _ = try await store.assignID(path)
            }
            try await store.scan()
            let after = try await store.diagnose()

            #expect(after.missingIDs.isEmpty)
            #expect(after.duplicateIDs.isEmpty)
            #expect(after.isClean)
        }
    }

    // MARK: Failures

    @Test func invalidFrontmatterIsRejectedAndTheFileIsUntouched() async throws {
        try await withTemporaryRoot { root in
            let text = "---\nid: nope\n---\nbody\n"
            let file = try writeNoteFile("broken.md", text, in: root)
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.frontmatterInvalid(try NotePath("broken.md"))) {
                try await store.assignID(try NotePath("broken.md"))
            }

            #expect(try Data(contentsOf: file) == Data(text.utf8))
        }
    }

    @Test func invalidUTF8IsAnEncodingError() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("binary.md", Data([0xFF, 0xFE, 0x0A]), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.invalidEncoding(try NotePath("binary.md"))) {
                try await store.assignID(try NotePath("binary.md"))
            }

            #expect(try Data(contentsOf: file) == Data([0xFF, 0xFE, 0x0A]))
        }
    }

    @Test func aFolderReplacedByASymbolicLinkIsAnInvalidPath() async throws {
        try await withTemporaryRoot { outside in
            try await withTemporaryRoot { root in
                try writeNoteFile("link/plain.md", "Plain note\n", in: root)
                let outsideFile = try writeNoteFile("plain.md", "Plain note\n", in: outside)
                let store = makeStore(root: root)
                try await store.scan()
                try FileManager.default.removeItem(at: root.appending(component: "link"))
                try FileManager.default.createSymbolicLink(
                    at: root.appending(component: "link"),
                    withDestinationURL: outside
                )

                await #expect(throws: StoreError.invalidPath("link")) {
                    try await store.assignID(try NotePath("link/plain.md"))
                }

                #expect(try Data(contentsOf: outsideFile) == Data("Plain note\n".utf8))
            }
        }
    }

    // The hook runs inside the coordinated write, after the note was loaded
    @Test func aFileChangedAfterLoadingIsAConflictAndNothingIsWritten() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("plain.md", "Plain note\n", in: root)
            let fileAccess = RecordingFileAccess()
            let store = makeStore(root: root, fileAccess: fileAccess)
            try await store.scan()
            fileAccess.setHook { access in
                if case .writing = access {
                    // A failed write leaves the file as loaded, so the assignment succeeds and the expectations fail
                    try? Data("Changed elsewhere\n".utf8).write(to: file)
                }
            }

            let before = await store.summary(at: try NotePath("plain.md"))

            await #expect(throws: StoreError.conflict(try NotePath("plain.md"))) {
                try await store.assignID(try NotePath("plain.md"))
            }

            #expect(try Data(contentsOf: file) == Data("Changed elsewhere\n".utf8))
            #expect(await store.summary(at: try NotePath("plain.md")) == before)
        }
    }

    // The superuser can read any file
    @Test(.enabled(if: getuid() != 0))
    func aNoteThatCannotBeReadIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("plain.md", "Plain note\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try setPermissions(0o000, of: file)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o644, of: file)
            }

            await #expect {
                try await store.assignID(try NotePath("plain.md"))
            } throws: { error in
                guard case .io = error as? StoreError else {
                    return false
                }
                return true
            }
        }
    }

    @Test func aNoteReplacedByASymbolicLinkIsNotFound() async throws {
        try await withTemporaryRoot { outside in
            let target = try writeNoteFile("plain.md", "Plain note\n", in: outside)
            try await withTemporaryRoot { root in
                let note = try writeNoteFile("plain.md", "Plain note\n", in: root)
                let store = makeStore(root: root)
                try await store.scan()
                try FileManager.default.removeItem(at: note)
                try FileManager.default.createSymbolicLink(at: note, withDestinationURL: target)

                await #expect(throws: StoreError.notFound(try NotePath("plain.md"))) {
                    try await store.assignID(try NotePath("plain.md"))
                }

                #expect(try Data(contentsOf: target) == Data("Plain note\n".utf8))
            }
        }
    }

    @Test func aMissingFileIsNotFound() async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.notFound(try NotePath("missing.md"))) {
                try await store.assignID(try NotePath("missing.md"))
            }

            #expect(try entries(in: root).isEmpty)
        }
    }
}
