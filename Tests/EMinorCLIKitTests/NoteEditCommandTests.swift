import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteEditCommandTests {
    private static let inboxID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let nowText = "2100-01-01T00:00:00Z"
    private static let brokenText = "---\ntags: [unclosed\n---\n# Broken\n"

    private static func inboxText(updated: String = "2026-11-22T14:20:45Z", tags: String? = nil, body: String) -> String
    {
        let tagLine = tags.map { "tags: [\($0)]\n" } ?? ""
        return "---\nid: \(inboxID)\ncreated: 2026-11-22T14:03:11Z\nupdated: \(updated)\n\(tagLine)x: keep me\n---\n\n"
            + body
    }

    @discardableResult
    private static func writeInbox(tags: String? = nil, body: String = "# Inbox\n\n- one", in root: URL) throws -> URL {
        try writeNoteFile(
            "inbox.md",
            inboxText(tags: tags, body: body),
            in: root,
            modified: StoreFixtures.modified
        )
    }

    private static func run(_ arguments: [String], input: String? = nil, root: URL) async -> CLIRunResult {
        var harness = CLITestHarness(root: root)
        if let input {
            harness.standardInput = Data(input.utf8)
        }
        return await harness.run(arguments: ["note"] + arguments)
    }

    private static func directory(_ root: URL) -> [String] {
        ["--dir", root.path(percentEncoded: false)]
    }

    private static func fileText(_ relativePath: String, in root: URL) throws -> String {
        let data = try Data(contentsOf: root.appending(path: relativePath, directoryHint: .notDirectory))
        return try #require(String(validating: data, as: UTF8.self))
    }

    private static func modificationDate(_ relativePath: String, in root: URL) throws -> Date? {
        let file = root.appending(path: relativePath, directoryHint: .notDirectory)
        return try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.modificationDate]
            as? Date
    }

    // The file is left exactly as the fixture wrote it: same bytes, same modification time
    private static func expectUnchanged(_ relativePath: String, text: String, in root: URL) throws {
        expectSameBytes(try fileText(relativePath, in: root), text)
        #expect(try modificationDate(relativePath, in: root) == StoreFixtures.modified)
    }

    private static func errorObject(of result: CLIRunResult) throws -> [String: Any] {
        let object = try #require(try result.decodedStandardOutput() as? [String: Any])
        return try #require(object["error"] as? [String: Any])
    }

    // MARK: Append

    @Test func appendAddsTheTextArgumentAndSetsUpdated() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["append"] + Self.directory(root) + ["inbox", "two"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try Self.fileText("inbox.md", in: root),
                Self.inboxText(updated: Self.nowText, body: "# Inbox\n\n- one\ntwo")
            )
        }
    }

    @Test func appendReadsTheTextFromStandardInput() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(
                ["append", "4a77", "--stdin"] + Self.directory(root),
                input: "- two\n- three\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                try Self.fileText("inbox.md", in: root),
                Self.inboxText(updated: Self.nowText, body: "# Inbox\n\n- one\n- two\n- three\n")
            )
        }
    }

    @Test func appendTakesTextStartingWithADashAfterTheTerminator() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["append"] + Self.directory(root) + ["inbox", "--", "- item"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                try Self.fileText("inbox.md", in: root),
                Self.inboxText(updated: Self.nowText, body: "# Inbox\n\n- one\n- item")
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
            try Self.writeInbox(body: body, in: root)

            let result = await Self.run(["append"] + Self.directory(root) + ["inbox", text], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                try Self.fileText("inbox.md", in: root),
                Self.inboxText(updated: Self.nowText, body: expectedBody)
            )
        }
    }

    @Test func appendWritesTheFilesLineEndings() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "crlf.md",
                "---\r\nid: \(Self.inboxID)\r\n---\r\n\r\n# CRLF",
                in: root,
                modified: StoreFixtures.modified
            )

            let result = await Self.run(
                ["append", "crlf", "--stdin"] + Self.directory(root),
                input: "a\nb\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(
                try Self.fileText("crlf.md", in: root),
                "---\r\nid: \(Self.inboxID)\r\ncreated: 2000-01-01T00:00:00Z\r\nupdated: \(Self.nowText)\r\n---\r\n\r\n"
                    + "# CRLF\r\na\r\nb\r\n"
            )
        }
    }

    @Test func appendToANoteWithInvalidFrontmatterKeepsTheBlockAndChangesTheBody() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("broken.md", Self.brokenText, in: root, modified: StoreFixtures.modified)

            let result = await Self.run(["append", "broken", "two"] + Self.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            expectSameBytes(try Self.fileText("broken.md", in: root), "---\ntags: [unclosed\n---\n# Broken\ntwo")
        }
    }

    @Test(arguments: [[] as [String], ["--stdin"]])
    func appendWithEmptyTextWritesNothing(stdinArguments: [String]) async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)
            let textArguments = stdinArguments.isEmpty ? [""] : []

            let result = await Self.run(
                ["append"] + Self.directory(root) + ["inbox"] + textArguments + stdinArguments,
                input: "",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(body: "# Inbox\n\n- one"), in: root)
        }
    }

    @Test(arguments: [["inbox", "two", "--stdin"], ["inbox"]])
    func appendNeedsExactlyOneOfTextAndStandardInput(arguments: [String]) async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["append"] + arguments + Self.directory(root), input: "x", root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: give the text either as an argument or with --stdin, not both or neither\n"
            )
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(body: "# Inbox\n\n- one"), in: root)

            let jsonResult = await Self.run(
                ["append"] + arguments + Self.directory(root) + ["--json"],
                input: "x",
                root: root
            )

            #expect(jsonResult.exitCode == 1)
            let code = try Self.errorObject(of: jsonResult)["code"] as? String
            #expect(code == "invalid_argument")
        }
    }

    @Test func appendWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["append", "inbox", "two", "--json"] + Self.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["id"] as? String == Self.inboxID)
            #expect(object["path"] as? String == "inbox.md")
            #expect(object["title"] as? String == "Inbox")
            #expect(object["created"] as? String == "2026-11-22T14:03:11Z")
            #expect(object["updated"] as? String == Self.nowText)
        }
    }

    @Test func appendToAMissingNoteIsNotFound() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.run(["append", "beef", "two"] + Self.directory(root), root: root)

            #expect(result.exitCode == 2)
            #expect(result.standardError.hasPrefix("error: no note matches 'beef'"))
        }
    }

    @Test(arguments: [false, true])
    func appendToANoteChangedByAnotherWriterIsAConflict(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)
            let otherText = Self.inboxText(body: "# Inbox\n\n- one\n- from another app")
            var harness = CLITestHarness(root: root)
            harness.fileAccess = ConcurrentWriterFileAccess(text: otherText)

            let result = await harness.run(
                arguments: ["note", "append", "inbox", "two"] + (isJSON ? ["--json"] : []) + Self.directory(root)
            )

            #expect(result.exitCode == 1)
            let message =
                "inbox.md changed on disk while the command was running and was not written; "
                + "run the command again"
            if isJSON {
                expectSameBytes(result.standardError, "")
                let error = try Self.errorObject(of: result)
                #expect(error["code"] as? String == "conflict")
                #expect(error["message"] as? String == message)
            } else {
                expectSameBytes(result.standardOutput, "")
                expectSameBytes(result.standardError, "error: \(message)\n")
            }
            expectSameBytes(try Self.fileText("inbox.md", in: root), otherText)
        }
    }

    // MARK: Write

    @Test func writeToANoteWithInvalidFrontmatterKeepsTheBlockAndReplacesTheBody() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("broken.md", Self.brokenText, in: root, modified: StoreFixtures.modified)

            let result = await Self.run(
                ["write", "broken", "--stdin"] + Self.directory(root),
                input: "# New\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            expectSameBytes(try Self.fileText("broken.md", in: root), "---\ntags: [unclosed\n---\n# New\n")
        }
    }

    @Test func writeReplacesTheBodyAndKeepsTheFrontmatterExceptUpdated() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(tags: "work", in: root)

            let result = await Self.run(
                ["write", "inbox", "--stdin"] + Self.directory(root),
                input: "# New\n\nbody\n",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try Self.fileText("inbox.md", in: root),
                Self.inboxText(updated: Self.nowText, tags: "work", body: "# New\n\nbody\n")
            )
        }
    }

    @Test func writeNeedsStandardInput() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["write", "inbox"] + Self.directory(root), input: "x", root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: note write reads the new body from standard input; add --stdin\n"
            )
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(body: "# Inbox\n\n- one"), in: root)
        }
    }

    @Test func writingTheSameBodyWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(
                ["write", "inbox", "--stdin"] + Self.directory(root),
                input: "# Inbox\n\n- one",
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(body: "# Inbox\n\n- one"), in: root)
        }
    }

    @Test func writeWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(
                ["write", "inbox", "--stdin", "--json"] + Self.directory(root),
                input: "# Renamed\n",
                root: root
            )

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["title"] as? String == "Renamed")
            #expect(object["updated"] as? String == Self.nowText)
        }
    }

    @Test func writeRejectsStandardInputThatIsNotUTF8() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)
            var harness = CLITestHarness(root: root)
            harness.standardInput = Data([0xFF, 0xFE, 0x00])

            let result = await harness.run(arguments: ["note", "write", "inbox", "--stdin"] + Self.directory(root))

            #expect(result.exitCode == 1)
            #expect(result.standardError.hasPrefix("error: standard input is not valid UTF-8 text"))
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(body: "# Inbox\n\n- one"), in: root)
        }
    }

    // MARK: Tag

    @Test func tagWithoutOptionsPrintsTheTagsAndWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(tags: "work, Project/Alpha", in: root)

            let result = await Self.run(["tag", "inbox"] + Self.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "work\nProject/Alpha\n")
            expectSameBytes(result.standardError, "")
            try Self.expectUnchanged(
                "inbox.md",
                text: Self.inboxText(tags: "work, Project/Alpha", body: "# Inbox\n\n- one"),
                in: root
            )
        }
    }

    @Test func tagWithoutOptionsOnANoteWithoutTagsPrintsNothing() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["tag", "inbox"] + Self.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(body: "# Inbox\n\n- one"), in: root)
        }
    }

    @Test func tagAddsAndRemovesTagsAndPrintsTheResult() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(tags: "work, old", in: root)

            let result = await Self.run(
                ["tag", "inbox", "--add", "next", "--remove", "OLD", "--add", "work", "--add", "later"]
                    + Self.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "work\nnext\nlater\n")
            expectSameBytes(result.standardError, "")
            expectSameBytes(
                try Self.fileText("inbox.md", in: root),
                Self.inboxText(updated: Self.nowText, tags: "work, next, later", body: "# Inbox\n\n- one")
            )
        }
    }

    @Test func tagThatChangesNothingWritesNothing() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(tags: "work", in: root)

            let result = await Self.run(
                ["tag", "inbox", "--add", "work", "--remove", "absent"] + Self.directory(root),
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "work\n")
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(tags: "work", body: "# Inbox\n\n- one"), in: root)
        }
    }

    @Test func tagWithJSONPrintsTheNoteObject() async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["tag", "inbox", "--add", "work", "--json"] + Self.directory(root), root: root)

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["tags"] as? [String] == ["work"])
            #expect(object["updated"] as? String == Self.nowText)
        }
    }

    @Test(arguments: ["--add", "--remove"])
    func tagRejectsAnInvalidTag(option: String) async throws {
        try await withTemporaryRoot { root in
            try Self.writeInbox(in: root)

            let result = await Self.run(["tag", "inbox", option, "a b"] + Self.directory(root), root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: "))
            #expect(result.standardError.contains("'a b'"))
            try Self.expectUnchanged("inbox.md", text: Self.inboxText(body: "# Inbox\n\n- one"), in: root)

            let jsonResult = await Self.run(
                ["tag", "inbox", option, "a b", "--json"] + Self.directory(root),
                root: root
            )

            #expect(jsonResult.exitCode == 1)
            let code = try Self.errorObject(of: jsonResult)["code"] as? String
            #expect(code == "invalid_argument")
        }
    }

    @Test func tagOnInvalidFrontmatterFailsAndLeavesTheFile() async throws {
        try await withTemporaryRoot { root in
            let text = "---\ntags: [unclosed\n---\n# Broken\n"
            try writeNoteFile("broken.md", text, in: root, modified: StoreFixtures.modified)

            let result = await Self.run(["tag", "broken", "--add", "work"] + Self.directory(root), root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: broken.md has invalid frontmatter, so its metadata cannot be changed; fix the frontmatter "
                    + "in an editor (see 'eminor doctor')\n"
            )
            try Self.expectUnchanged("broken.md", text: text, in: root)

            let jsonResult = await Self.run(
                ["tag", "broken", "--remove", "work", "--json"] + Self.directory(root),
                root: root
            )

            #expect(jsonResult.exitCode == 1)
            #expect(try Self.errorObject(of: jsonResult)["code"] as? String == "frontmatter_invalid")
            try Self.expectUnchanged("broken.md", text: text, in: root)
        }
    }

    @Test func tagWithoutOptionsOnInvalidFrontmatterPrintsNothing() async throws {
        try await withTemporaryRoot { root in
            let text = "---\ntags: [unclosed\n---\n# Broken\n"
            try writeNoteFile("broken.md", text, in: root, modified: StoreFixtures.modified)

            let result = await Self.run(["tag", "broken"] + Self.directory(root), root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            try Self.expectUnchanged("broken.md", text: text, in: root)
        }
    }
}
