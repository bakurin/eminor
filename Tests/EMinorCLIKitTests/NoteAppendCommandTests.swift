import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteAppendCommandTests {
    @Test func appendAddsTheTextArgumentAndSetsUpdated() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["append"] + NoteEditFixtures.directory(root) + ["inbox", "two"],
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.inboxText(updated: NoteEditFixtures.nowText, body: "# Inbox\n\n- one\ntwo")
            )
        }
    }

    @Test func appendReadsTheTextFromStandardInput() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["append", "4a77", "--stdin"] + NoteEditFixtures.directory(root),
                input: "- two\n- three\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.inboxText(
                    updated: NoteEditFixtures.nowText,
                    body: "# Inbox\n\n- one\n- two\n- three\n"
                )
            )
        }
    }

    @Test func appendTakesTextStartingWithADashAfterTheTerminator() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["append"] + NoteEditFixtures.directory(root) + ["inbox", "--", "- item"],
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.inboxText(updated: NoteEditFixtures.nowText, body: "# Inbox\n\n- one\n- item")
            )
        }
    }

    @Test(arguments: [
        // A line break is inserted only when the body does not already end with one
        ("# Inbox\n", "two", "# Inbox\ntwo"),
        ("# Inbox", "two", "# Inbox\ntwo"),
        ("", "two", "two"),
        ("# Inbox\n\n", "two\n", "# Inbox\n\ntwo\n"),
    ])
    func appendInsertsALineBreakOnlyWhenNeeded(body: String, text: String, expectedBody: String) async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(body: body, in: root)

            let result = await NoteEditFixtures.run(
                ["append"] + NoteEditFixtures.directory(root) + ["inbox", text],
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(
                try readNoteFile("inbox.md", in: root),
                NoteEditFixtures.inboxText(updated: NoteEditFixtures.nowText, body: expectedBody)
            )
        }
    }

    @Test func appendWritesTheFilesLineEndings() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "crlf.md",
                "---\r\nid: \(NoteEditFixtures.inboxID)\r\n---\r\n\r\n# CRLF",
                in: root,
                modified: StoreFixtures.modified
            )

            let result = await NoteEditFixtures.run(
                ["append", "crlf", "--stdin"] + NoteEditFixtures.directory(root),
                input: "a\nb\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(
                try readNoteFile("crlf.md", in: root),
                "---\r\nid: \(NoteEditFixtures.inboxID)\r\ncreated: 2000-01-01T00:00:00Z\r\nupdated: \(NoteEditFixtures.nowText)\r\n---\r\n\r\n"
                    + "# CRLF\r\na\r\nb\r\n"
            )
        }
    }

    @Test func appendToANoteWithInvalidFrontmatterKeepsTheBlockAndChangesTheBody() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("broken.md", NoteEditFixtures.brokenText, in: root, modified: StoreFixtures.modified)

            let result = await NoteEditFixtures.run(
                ["append", "broken", "two"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            expectSameBytes(try readNoteFile("broken.md", in: root), "---\ntags: [unclosed\n---\n# Broken\ntwo")
        }
    }

    @Test(arguments: [[] as [String], ["--stdin"]])
    func appendWithEmptyTextWritesNothing(stdinArguments: [String]) async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)
            let textArguments = stdinArguments.isEmpty ? [""] : []

            let result = await NoteEditFixtures.run(
                ["append"] + NoteEditFixtures.directory(root) + ["inbox"] + textArguments + stdinArguments,
                input: "",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test(arguments: [["inbox", "two", "--stdin"], ["inbox"]])
    func appendNeedsExactlyOneOfTextAndStandardInput(arguments: [String]) async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["append"] + arguments + NoteEditFixtures.directory(root),
                input: "x",
                root: root
            )

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: give the text either as an argument or with --stdin, not both or neither\n"
            )
            try NoteEditFixtures.expectUnchanged(
                "inbox.md",
                text: NoteEditFixtures.inboxText(body: "# Inbox\n\n- one"),
                in: root
            )

            let jsonResult = await NoteEditFixtures.run(
                ["append"] + arguments + NoteEditFixtures.directory(root) + ["--json"],
                input: "x",
                root: root
            )

            #expect(jsonResult.exitCode == 1)
            let code = try jsonResult.errorObject()["code"] as? String
            #expect(code == "invalid_argument")
        }
    }

    @Test func appendWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)

            let result = await NoteEditFixtures.run(
                ["append", "inbox", "two", "--json"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["id"] as? String == NoteEditFixtures.inboxID)
            #expect(object["path"] as? String == "inbox.md")
            #expect(object["title"] as? String == "Inbox")
            #expect(object["created"] as? String == "2026-11-22T14:03:11Z")
            #expect(object["updated"] as? String == NoteEditFixtures.nowText)
        }
    }

    @Test func appendToAMissingNoteIsNotFound() async throws {
        try await withTemporaryRoot { root in
            let result = await NoteEditFixtures.run(
                ["append", "beef", "two"] + NoteEditFixtures.directory(root),
                root: root
            )

            #expect(result.exitCode == 2)
            #expect(result.standardError.hasPrefix("error: no note matches 'beef'"))
        }
    }

    @Test(arguments: [false, true])
    func appendToANoteChangedByAnotherWriterIsAConflict(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            try NoteEditFixtures.writeInbox(in: root)
            let otherText = NoteEditFixtures.inboxText(body: "# Inbox\n\n- one\n- from another app")
            var harness = CLITestHarness(root: root)
            harness.fileAccess = ConcurrentWriterFileAccess(text: otherText)

            let result = await harness.run(
                arguments: ["note", "append", "inbox", "two"] + (isJSON ? ["--json"] : [])
                    + NoteEditFixtures.directory(root)
            )

            #expect(result.exitCode == 1)
            let message =
                "inbox.md changed on disk while the command was running and was not written; "
                + "run the command again"
            if isJSON {
                expectSameBytes(result.standardError, "")
                let error = try result.errorObject()
                #expect(error["code"] as? String == "conflict")
                #expect(error["message"] as? String == message)
            } else {
                expectSameBytes(result.standardOutput, "")
                expectSameBytes(result.standardError, "error: \(message)\n")
            }
            expectSameBytes(try readNoteFile("inbox.md", in: root), otherText)
        }
    }
}
