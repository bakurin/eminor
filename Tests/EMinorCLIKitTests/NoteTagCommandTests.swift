import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteTagCommandTests {
    @Test func tagWithoutOptionsPrintsTheTagsAndWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(tags: "work, Project/Alpha", in: root)

            let result = await NoteEditFixtures.run(["tag", "inbox"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "work\nProject/Alpha\n")
            expectSameBytes(result.standardError, "")
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(tags: "work, Project/Alpha", body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test func tagWithoutOptionsOnANoteWithoutTagsPrintsNothing() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(["tag", "inbox"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test func tagAddsAndRemovesTagsAndPrintsTheResult() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(tags: "work, old", in: root)

            let result = await NoteEditFixtures.run(
                ["tag", "inbox", "--add", "next", "--remove", "OLD", "--add", "work", "--add", "later"]
                    + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "work\nnext\nlater\n")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.inboxText(
                    updated: NoteEditFixtures.nowText,
                    tags: "work, next, later",
                    body: "# Inbox\n\n- one"
                )
            )
        }
    }

    @Test func tagThatChangesNothingWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(tags: "work", in: root)

            let result = await NoteEditFixtures.run(
                ["tag", "inbox", "--add", "work", "--remove", "absent"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "work\n")
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(tags: "work", body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test func tagWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["tag", "inbox", "--add", "work", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["tags"] as? [String] == ["work"])
            #expect(object["updated"] as? String == NoteEditFixtures.nowText)
        }
    }

    @Test(arguments: ["--add", "--remove"])
    func tagRejectsAnInvalidTag(option: String) async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["tag", "inbox", option, "a b"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: "))
            #expect(result.standardError.contains("'a b'"))
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )

            let jsonResult = await NoteEditFixtures.run(
                ["tag", "inbox", option, "a b", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(jsonResult.exitCode == 1)
            let code = try jsonResult.errorObject()["code"] as? String
            #expect(code == "invalid_argument")
        }
    }

    @Test func tagOnInvalidFrontmatterFailsAndLeavesTheFile() async throws {
        try await withTemporaryRoot { root in
            let text = "---\ntags: [unclosed\n---\n# Broken\n"
            try writeNoteFile("broken.md", text, in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(
                ["tag", "broken", "--add", "work"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: broken.md has invalid frontmatter, so its metadata cannot be changed; fix the frontmatter "
                    + "in an editor (see 'eminor doctor')\n"
            )
            try NoteEditFixtures.expectUnchanged("broken.md", text: text, in: root)

            let jsonResult = await NoteEditFixtures.run(
                ["tag", "broken", "--remove", "work", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(jsonResult.exitCode == 1)
            #expect(try jsonResult.errorObject()["code"] as? String == "frontmatter_invalid")
            try NoteEditFixtures.expectUnchanged("broken.md", text: text, in: root)
        }
    }

    @Test func tagWithoutOptionsOnInvalidFrontmatterPrintsNothing() async throws {
        try await withTemporaryRoot { root in
            let text = "---\ntags: [unclosed\n---\n# Broken\n"
            try writeNoteFile("broken.md", text, in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(["tag", "broken"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            try NoteEditFixtures.expectUnchanged("broken.md", text: text, in: root)
        }
    }
}
