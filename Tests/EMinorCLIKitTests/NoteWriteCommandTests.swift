import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteWriteCommandTests {
    @Test func writeToANoteWithInvalidFrontmatterKeepsTheBlockAndReplacesTheBody() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("broken.md", NoteEditFixtures.brokenText, in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(
                ["write", "broken", "--stdin"] + NoteEditFixtures.directory(root),
                input: "# New\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            expectSameBytes(try readNoteFile("broken.md", in: root), "---\ntags: [unclosed\n---\n# New\n")
        }
    }

    @Test func writeReplacesTheBodyAndKeepsTheFrontmatterExceptUpdated() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(tags: "work", in: root)

            let result = await NoteEditFixtures.run(
                ["write", "inbox", "--stdin"] + NoteEditFixtures.directory(root),
                input: "# New\n\nbody\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.inboxText(updated: NoteEditFixtures.nowText, tags: "work", body: "# New\n\nbody\n")
            )
        }
    }

    @Test func writeNeedsStandardInput() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["write", "inbox"] + NoteEditFixtures.directory(root),
                input: "x",
                root: root
            )

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: note write reads the new body from standard input; add --stdin\n"
            )
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test func writingTheSameBodyWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["write", "inbox", "--stdin"] + NoteEditFixtures.directory(root),
                input: "# Inbox\n\n- one",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test func writeWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["write", "inbox", "--stdin", "--json"] + NoteEditFixtures.directory(root),
                input: "# Renamed\n",
                root: root
            )

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["title"] as? String == "Renamed")
            #expect(object["updated"] as? String == NoteEditFixtures.nowText)
        }
    }

    @Test func writeRejectsStandardInputThatIsNotUTF8() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)
            var harness = CLITestHarness(root: root)
            harness.standardInput = Data([0xFF, 0xFE, 0x00])

            let result = await harness.run(
                arguments: ["note", "write", "inbox", "--stdin"] + NoteEditFixtures.directory(root)
            )

            #expect(result.exitCode == 1)
            #expect(result.standardError.hasPrefix("error: standard input is not valid UTF-8 text"))
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }
}
