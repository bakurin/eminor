import EMinorCore
import EMinorTestSupport
import Foundation
import Synchronization
import Testing

@testable import EMinorCLIKit

struct NoteNewCommandTests {
    private static let nowText = "2100-01-01T00:00:00Z"

    private static func newNote(_ arguments: [String], input: String? = nil, root: URL) async -> CLIRunResult {
        var harness = CLITestHarness(root: root)
        if let input {
            harness.standardInput = Data(input.utf8)
        }
        return await harness.run(arguments: ["note", "new"] + arguments + ["--dir", root.path(percentEncoded: false)])
    }

    // Relative paths of the note files under `root`, sorted
    private static func noteFiles(in root: URL) throws -> [String] {
        let rootLength = root.standardizedFileURL.pathComponents.count
        let enumerator = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        return enumerator.compactMap { $0 as? URL }
            .filter { $0.pathExtension == "md" }
            .map { $0.standardizedFileURL.pathComponents.dropFirst(rootLength).joined(separator: "/") }
            .sorted()
    }

    private static func fileText(_ relativePath: String, in root: URL) throws -> String {
        let data = try Data(contentsOf: root.appending(path: relativePath, directoryHint: .notDirectory))
        return try #require(String(validating: data, as: UTF8.self))
    }

    private static func printedID(_ result: CLIRunResult) throws -> String {
        #expect(result.standardOutput.hasSuffix("\n"))
        let id = String(result.standardOutput.dropLast())
        #expect(NoteID(id) != nil)
        return id
    }

    private static func expectedFile(id: String, tags: String? = nil, body: String) -> String {
        let tagLine = tags.map { "tags: [\($0)]\n" } ?? ""
        return "---\nid: \(id)\ncreated: \(nowText)\nupdated: \(nowText)\n\(tagLine)---\n\n\(body)"
    }

    // MARK: Body and title

    @Test func bodyComesFromStandardInputAndTheFullIDIsPrinted() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(["--stdin"], input: "Buy milk\nand eggs\n", root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let id = try Self.printedID(result)
            let files = try Self.noteFiles(in: root)
            #expect(files == ["buy-milk.md"])
            expectSameBytes(
                try Self.fileText("buy-milk.md", in: root),
                Self.expectedFile(id: id, body: "Buy milk\nand eggs\n")
            )
        }
    }

    @Test func withoutStandardInputTheBodyIsEmptyAndStandardInputIsNotRead() async throws {
        try await withTemporaryRoot { root in
            let readCount = Mutex(0)
            let standardOutput = TextSink()
            var context = CLITestHarness(root: root).makeContext(
                standardOutput: standardOutput,
                standardError: TextSink()
            )
            context.readStandardInput = {
                readCount.withLock { $0 += 1 }
                return Data("ignored\n".utf8)
            }

            let exitCode = await CLI.run(
                arguments: ["note", "new", "--dir", root.path(percentEncoded: false)],
                context: context
            )

            #expect(exitCode == 0)
            #expect(readCount.withLock { $0 } == 0)
            let id = try Self.printedID(
                CLIRunResult(exitCode: exitCode, standardOutput: standardOutput.text, standardError: "")
            )
            // Without a title the filename comes from the clock's local time
            let files = try Self.noteFiles(in: root)
            #expect(files == ["2100-01-01-000000.md"])
            expectSameBytes(try Self.fileText(files[0], in: root), Self.expectedFile(id: id, body: ""))
        }
    }

    @Test func titleWithoutStandardInputIsTheOnlyLine() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(["--title", "Shopping list"], root: root)

            #expect(result.exitCode == 0)
            let id = try Self.printedID(result)
            let files = try Self.noteFiles(in: root)
            #expect(files == ["shopping-list.md"])
            expectSameBytes(
                try Self.fileText("shopping-list.md", in: root),
                Self.expectedFile(id: id, body: "# Shopping list\n")
            )
        }
    }

    @Test func titleGoesBeforeTheBodyWithABlankLine() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(["--title", "Shopping", "--stdin"], input: "milk\n", root: root)

            #expect(result.exitCode == 0)
            let id = try Self.printedID(result)
            expectSameBytes(
                try Self.fileText("shopping.md", in: root),
                Self.expectedFile(id: id, body: "# Shopping\n\nmilk\n")
            )
        }
    }

    @Test func titleLeavesABodyThatStartsWithAHeadingUnchanged() async throws {
        try await withTemporaryRoot { root in
            let body = "\n## Existing\n\ntext\n"

            let result = await Self.newNote(["--title", "Other", "--stdin"], input: body, root: root)

            #expect(result.exitCode == 0)
            let id = try Self.printedID(result)
            let files = try Self.noteFiles(in: root)
            #expect(files == ["existing.md"])
            expectSameBytes(try Self.fileText("existing.md", in: root), Self.expectedFile(id: id, body: body))
        }
    }

    @Test(arguments: ["two\nlines", "two\rlines", "two\r\nlines", "trailing\n"])
    func titleWithALineBreakIsInvalid(title: String) async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(["--title", title], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: --title must be a single line; remove the line breaks from it\n"
            )
            let files = try Self.noteFiles(in: root)
            #expect(files.isEmpty)
        }
    }

    // MARK: Folder and tags

    @Test func missingFolderIsCreated() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(["--title", "Plan", "--folder", "work/projects"], root: root)

            #expect(result.exitCode == 0)
            let files = try Self.noteFiles(in: root)
            #expect(files == ["work/projects/plan.md"])
        }
    }

    @Test func folderWithATrailingSlashIsTheFolder() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(["--title", "Plan", "--folder", "work/"], root: root)

            #expect(result.exitCode == 0)
            let files = try Self.noteFiles(in: root)
            #expect(files == ["work/plan.md"])
        }
    }

    @Test func invalidFolderIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let notes = root.appending(component: "notes", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)

            let result = await Self.newNote(["--folder", "../outside", "--json"], root: notes)

            #expect(result.exitCode == 1)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            let error = try #require(object["error"] as? [String: Any])
            #expect(error["code"] as? String == "invalid_argument")
            let files = try Self.noteFiles(in: root)
            #expect(files.isEmpty)
        }
    }

    @Test func tagsAreWrittenAsGiven() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(
                ["--title", "Plan", "--tag", "work", "--tag", "Projects/eminor"],
                root: root
            )

            #expect(result.exitCode == 0)
            let id = try Self.printedID(result)
            expectSameBytes(
                try Self.fileText("plan.md", in: root),
                Self.expectedFile(id: id, tags: "work, Projects/eminor", body: "# Plan\n")
            )
        }
    }

    @Test func invalidTagIsAnInvalidArgumentAndNothingIsWritten() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(["--title", "Plan", "--tag", "work", "--tag", "a b"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: 'a b' is not a valid tag: ' ' is not allowed; tags use letters, numbers, '_', '/' and '-'\n"
            )
            let files = try Self.noteFiles(in: root)
            #expect(files.isEmpty)
        }
    }

    // MARK: Standard input

    @Test func invalidUTF8OnStandardInputIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            var harness = CLITestHarness(root: root)
            harness.standardInput = Data([0x61, 0xFF, 0x62])

            let result = await harness.run("note", "new", "--stdin", "--dir", root.path(percentEncoded: false))

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: standard input is not valid UTF-8 text; convert it to UTF-8 and try again\n"
            )
            let files = try Self.noteFiles(in: root)
            #expect(files.isEmpty)
        }
    }

    @Test func failingStandardInputIsAnIOError() async throws {
        struct ReadFailure: Error {}
        try await withTemporaryRoot { root in
            let standardOutput = TextSink()
            let standardError = TextSink()
            var context = CLITestHarness(root: root).makeContext(
                standardOutput: standardOutput,
                standardError: standardError
            )
            context.readStandardInput = { throw ReadFailure() }

            let exitCode = await CLI.run(
                arguments: ["note", "new", "--stdin", "--dir", root.path(percentEncoded: false)],
                context: context
            )

            #expect(exitCode == 1)
            expectSameBytes(standardOutput.text, "")
            expectSameBytes(
                standardError.text,
                "error: could not read standard input; check that the input is a readable file or pipe\n"
            )
            let files = try Self.noteFiles(in: root)
            #expect(files.isEmpty)
        }
    }

    // MARK: No scan

    @Test(.enabled(if: getuid() != 0))
    func otherNotesAreNotRead() async throws {
        try await withTemporaryRoot { root in
            let locked = root.appending(component: "locked", directoryHint: .isDirectory)
            try writeNoteFile("locked/secret.md", "# Secret\n", in: root, modified: StoreFixtures.modified)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
            defer {
                // Restored so the temporary root can be removed
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            }
            // A scan cannot list an unreadable folder, so `note list` fails where `note new` must not
            let listResult = await CLITestHarness(root: root).run(
                "note",
                "list",
                "--dir",
                root.path(percentEncoded: false)
            )
            #expect(listResult.exitCode == 1)

            let result = await Self.newNote(["--title", "Quick"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            _ = try Self.printedID(result)
            #expect(FileManager.default.fileExists(atPath: root.appending(component: "quick.md").path))
        }
    }

    // MARK: JSON

    @Test func jsonIsTheNoteObjectWithTheClocksDates() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.newNote(
                ["--title", "Plan", "--folder", "work", "--tag", "Work", "--json"],
                root: root
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            let id = try #require(object["id"] as? String)
            let noteID = try #require(NoteID(id))
            #expect(object["shortId"] as? String == noteID.shortID)
            #expect(object["path"] as? String == "work/plan.md")
            #expect(object["folder"] as? String == "work")
            #expect(object["title"] as? String == "Plan")
            #expect(object["tags"] as? [String] == ["Work"])
            #expect(object["created"] as? String == Self.nowText)
            #expect(object["updated"] as? String == Self.nowText)
            #expect(Set(object.keys) == ["id", "shortId", "path", "folder", "title", "tags", "created", "updated"])
            expectSameBytes(
                try Self.fileText("work/plan.md", in: root),
                Self.expectedFile(id: id, tags: "Work", body: "# Plan\n")
            )
        }
    }
}
