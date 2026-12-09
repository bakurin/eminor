import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NotePinCommandTests {
    @Test func pinWritesTheKeyAndSetsUpdated() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(["pin", "inbox"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.pinnedInboxText(updated: NoteEditFixtures.nowText)
            )
        }
    }

    @Test func pinWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["pin", "inbox", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["pinned"] as? Bool == true)
            #expect(object["updated"] as? String == NoteEditFixtures.nowText)
        }
    }

    @Test func pinOnAPinnedNoteWritesNothing() async throws {
        try await withTemporaryRoot { root in
            let text = NoteEditFixtures.pinnedInboxText()
            try writeNoteFile("inbox.md", text, in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(["pin", "inbox"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 0)
            try NoteEditFixtures.expectUnchanged("inbox.md", text: text, in: root)
        }
    }

    @Test func pinOnInvalidFrontmatterFailsAndLeavesTheFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("broken.md", NoteEditFixtures.brokenText, in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(["pin", "broken"] + NoteEditFixtures.directory(root), root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: broken.md has invalid frontmatter, so its metadata cannot be changed; fix the frontmatter "
                    + "in an editor (see 'eminor doctor')\n"
            )
            try NoteEditFixtures.expectUnchanged("broken.md", text: NoteEditFixtures.brokenText, in: root)

            let jsonResult = await NoteEditFixtures.run(
                ["pin", "broken", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(jsonResult.exitCode == 1)
            #expect(try jsonResult.errorObject()["code"] as? String == "frontmatter_invalid")
        }
    }

    @Test func pinWithAnUnknownRefIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["pin", "beef", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 2)
            #expect(try result.errorObject()["code"] as? String == "not_found")
        }
    }

    @Test func pinWithAnAmbiguousRefFailsAndWritesNothing() async throws {
        try await withTemporaryRoot { root in
            for (name, id) in [
                ("a", "0193a2b4-7c1e-7d3a-9f00-3b5e2222aaaa"), ("b", "0193a2b4-7c1e-7d3a-9f00-3b5e1111aaaa"),
            ] {
                try writeNoteFile(
                    "\(name).md",
                    "---\nid: \(id)\n---\n# \(name)\n",
                    in: root,
                    modified: StoreFixtures.modified
                )
            }

            let result = await NoteEditFixtures.run(
                ["pin", "aaaa", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 2)
            #expect(try result.errorObject()["code"] as? String == "ambiguous")
            try NoteEditFixtures.expectUnchanged(
                "a.md",
                text: "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2222aaaa\n---\n# a\n",
                in: root
            )
        }
    }

    @Test func pinOnANoteWithoutFrontmatterAddsTheBlock() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("plain.md", "# Plain\n", in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(
                ["pin", "plain.md", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["pinned"] as? Bool == true)
            #expect(try readNoteFile("plain.md", in: root).contains("pinned: true\n"))
        }
    }
}
