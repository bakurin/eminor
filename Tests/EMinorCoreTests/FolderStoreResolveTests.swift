import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FolderStoreResolveTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // Shares the last four hex characters with `idText`
    private static let siblingIDText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1e4a77"
    private static let otherIDText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d9999"

    private static func noteText(id: String) -> String {
        "---\nid: \(id)\n---\n# Note\n"
    }

    // MARK: Success

    @Test(arguments: [
        idText,
        idText.uppercased(),
        "2c1d4a77",
        "2C1D4A77",
        "4a77",
        "3b5e-2c1d4a77",
        "9f00-3b5e2c1d4a77",
    ])
    func idAndSuffixRefsFindTheOwner(ref: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText(id: Self.idText), in: root)
            try writeNoteFile("other.md", Self.noteText(id: Self.otherIDText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await store.resolve(ref) == NotePath("work/acme.md"))
        }
    }

    @Test(arguments: ["work/acme", "work/acme.md", "work/acme.MD", "Work/ACME", "WORK/Acme.Md"])
    func pathRefsFindTheFileAsSpelledOnDisk(ref: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText(id: Self.idText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let path = try await store.resolve(ref)

            expectSameBytes(path.description, "work/acme.md")
        }
    }

    @Test func aPathRefInAnotherNormalisationFindsTheFileAsSpelledOnDisk() async throws {
        try await withTemporaryRoot { root in
            try createFile("caf\u{E9}.md", Self.noteText(id: Self.idText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            let path = try await store.resolve("cafe\u{301}")

            expectSameBytes(path.description, "caf\u{E9}.md")
        }
    }

    @Test func anExistingPathBeatsASuffixWithTheSameText() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText(id: Self.idText), in: root)
            try writeNoteFile("4a77.md", "plain note\n", in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await store.resolve("4a77") == NotePath("4a77.md"))
        }
    }

    @Test func aFullUUIDWithoutAnOwnerFindsAFileNamedAfterIt() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("\(Self.idText).md", Self.noteText(id: Self.otherIDText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await store.resolve(Self.idText) == NotePath("\(Self.idText).md"))
        }
    }

    // A note unreadable on its first listing has no id, so the note is scanned while readable
    @Test(.enabled(if: getuid() != 0))
    func aFullUUIDOwnedByAnUnreadableNoteFindsIt() async throws {
        try await withTemporaryRoot { root in
            let file = try writeNoteFile("acme.md", Self.noteText(id: Self.idText), in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try setPermissions(0o000, of: file)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o644, of: file)
            }
            try await store.refresh(try NotePath("acme.md"))

            #expect(try await store.resolve(Self.idText) == NotePath("acme.md"))
        }
    }

    @Test(arguments: [idText, idText.uppercased()])
    func aFullUUIDAnIndexedNoteOwnsBeatsAFileNamedAfterIt(ref: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText(id: Self.idText), in: root)
            try writeNoteFile("\(Self.idText).md", Self.noteText(id: Self.otherIDText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            #expect(try await store.resolve(ref) == NotePath("acme.md"))
        }
    }

    @Test func aPathRefWorksBeforeAScan() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText(id: Self.idText), in: root)
            let store = makeStore(root: root)

            #expect(try await store.resolve("work/acme") == NotePath("work/acme.md"))
        }
    }

    // MARK: Failure

    @Test(arguments: [otherIDText, "9999", "a77", "missing", "work/missing.md"])
    func aRefThatMatchesNothingIsUnknown(ref: String) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("work/acme.md", Self.noteText(id: Self.idText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.unknownRef(ref)) {
                try await store.resolve(ref)
            }
        }
    }

    @Test func anAmbiguousSuffixListsTheCandidatesSortedByPath() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("zeta.md", Self.noteText(id: Self.idText), in: root)
            try writeNoteFile("alpha.md", Self.noteText(id: Self.siblingIDText), in: root)
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.ambiguousRef("4a77", candidates: try paths("alpha.md", "zeta.md"))) {
                try await store.resolve("4a77")
            }
            #expect(try await store.resolve("2c1d4a77") == NotePath("zeta.md"))
        }
    }

    @Test func aSuffixRefBeforeAScanIsUnknown() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("acme.md", Self.noteText(id: Self.idText), in: root)
            let store = makeStore(root: root)

            await #expect(throws: StoreError.unknownRef("4a77")) {
                try await store.resolve("4a77")
            }
        }
    }

    @Test func aDuplicateIDNoteIsFoundOnlyByPath() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("owner.md", Self.noteText(id: Self.idText), in: root)
            let store = makeStore(root: root)
            try await store.scan()
            try writeNoteFile("copy.md", Self.noteText(id: Self.idText), in: root)
            try await store.scan()

            #expect(try await store.resolve("4a77") == NotePath("owner.md"))
            #expect(try await store.resolve(Self.idText) == NotePath("owner.md"))
            #expect(try await store.resolve("copy") == NotePath("copy.md"))
        }
    }

    @Test(arguments: ["../x", "", "/x", "work/"])
    func anInvalidPathRefIsRejected(ref: String) async throws {
        try await withTemporaryRoot { root in
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.invalidPath(ref)) {
                try await store.resolve(ref)
            }
        }
    }

    @Test func aPathUnderASymbolicallyLinkedFolderIsRejected() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("real/acme.md", Self.noteText(id: Self.idText), in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "linked"),
                withDestinationURL: root.appending(component: "real")
            )
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.invalidPath("linked")) {
                try await store.resolve("linked/acme")
            }
        }
    }

    @Test func aPathRefToASymbolicLinkIsUnknown() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("target.md", Self.noteText(id: Self.idText), in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link.md"),
                withDestinationURL: root.appending(component: "target.md")
            )
            let store = makeStore(root: root)
            try await store.scan()

            await #expect(throws: StoreError.unknownRef("link")) {
                try await store.resolve("link")
            }
        }
    }

    // The superuser can list any folder
    @Test(.enabled(if: getuid() != 0))
    func aFolderThatCannotBeListedIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("private/acme.md", Self.noteText(id: Self.idText), in: root)
            let folder = root.appending(component: "private")
            let store = makeStore(root: root)
            try await store.scan()
            try setPermissions(0o000, of: folder)
            defer {
                // Without this the temporary root cannot be removed; a leftover there affects no other test
                try? setPermissions(0o755, of: folder)
            }

            await #expect(throws: StoreError.io(folder, reason: "list folder")) {
                try await store.resolve("private/acme")
            }
        }
    }
}
