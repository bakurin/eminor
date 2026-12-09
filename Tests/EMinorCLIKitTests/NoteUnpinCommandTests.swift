import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteUnpinCommandTests {
    @Test func unpinRemovesTheKeyAndSetsUpdated() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "inbox.md",
                NoteEditFixtures.pinnedInboxText(),
                in: root,
                modified: StoreFixtures.modified
            )

            let result = await NoteEditFixtures.run(["unpin", "inbox"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.inboxText(updated: NoteEditFixtures.nowText, body: "# Inbox\n\n- one")
            )
        }
    }

    @Test func unpinWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "inbox.md",
                NoteEditFixtures.pinnedInboxText(),
                in: root,
                modified: StoreFixtures.modified
            )

            let result = await NoteEditFixtures.run(
                ["unpin", "inbox", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["pinned"] as? Bool == false)
            #expect(object["updated"] as? String == NoteEditFixtures.nowText)
        }
    }

    @Test func unpinOnAnUnpinnedNoteWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(["unpin", "inbox"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 0)
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test func unpinOnANoteWithoutFrontmatterWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("plain.md", "# Plain\n", in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(
                ["unpin", "plain.md"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            try NoteEditFixtures.expectUnchanged("plain.md", text: "# Plain\n", in: root)
        }
    }

    @Test func unpinOnInvalidFrontmatterFailsAndLeavesTheFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("broken.md", NoteEditFixtures.brokenText, in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(
                ["unpin", "broken", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 1)
            #expect(try result.errorObject()["code"] as? String == "frontmatter_invalid")
            try NoteEditFixtures.expectUnchanged("broken.md", text: NoteEditFixtures.brokenText, in: root)
        }
    }

    @Test func unpinWithAnUnknownRefIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["unpin", "beef", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 2)
            #expect(try result.errorObject()["code"] as? String == "not_found")
        }
    }
}
