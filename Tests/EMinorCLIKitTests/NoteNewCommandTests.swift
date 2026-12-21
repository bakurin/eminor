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
                try readNoteFile("buy-milk.md", in: root),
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
            expectSameBytes(try readNoteFile(files[0], in: root), Self.expectedFile(id: id, body: ""))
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
                try readNoteFile("shopping-list.md", in: root),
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
                try readNoteFile("shopping.md", in: root),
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
            expectSameBytes(try readNoteFile("existing.md", in: root), Self.expectedFile(id: id, body: body))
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
            #expect(try result.errorCode() == "invalid_argument")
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
                try readNoteFile("plan.md", in: root),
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
            #expect(noteFileExists("quick.md", in: root))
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
            #expect(
                Set(object.keys) == [
                    "id", "shortId", "path", "folder", "title", "tags", "created", "updated", "downloaded", "pinned",
                ]
            )
            expectSameBytes(
                try readNoteFile("work/plan.md", in: root),
                Self.expectedFile(id: id, tags: "Work", body: "# Plan\n")
            )
        }
    }
}

#if os(macOS) || os(iOS)
    import EMinorCoreApple

    extension NoteNewCommandTests {
        private static func withNotesAndServer(
            respond: @escaping @Sendable (ControlCommand) -> Result<ControlResult, ControlError>,
            _ body: (CLITestHarness, URL, ControlServerFixture) async throws -> Void
        ) async throws {
            try await withShortTemporaryDirectory { root in
                let notes = root.appending(component: "notes", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                let harness = CLITestHarness(root: root)
                let fixture = try ControlServerFixture(
                    harness: harness,
                    handler: RecordingControlHandler(respond: respond)
                )
                try await fixture.start()
                do {
                    try await body(harness, notes, fixture)
                } catch {
                    await fixture.stop()
                    throw error
                }
                await fixture.stop()
            }
        }

        private static func arguments(_ extra: [String], notes: URL) -> [String] {
            ["note", "new"] + extra + ["--dir", notes.path(percentEncoded: false)]
        }

        private static func opened(_ command: ControlCommand) -> Result<ControlResult, ControlError> {
            guard case .noteOpen(let ref, _) = command, let id = NoteID(ref), let path = try? NotePath("untitled.md")
            else {
                return .failure(ControlError(code: .internal, message: "unexpected command"))
            }
            return .success(.noteOpened(id: id, path: path))
        }

        @Test func openCreatesTheNoteAndSendsItsFullID() async throws {
            try await Self.withNotesAndServer(respond: Self.opened) { harness, notes, fixture in
                let result = await harness.run(arguments: Self.arguments(["--stdin", "--open"], notes: notes))

                #expect(result.exitCode == 0)
                expectSameBytes(result.standardError, "")
                let id = try Self.printedID(result)
                #expect(fixture.handler.commands == [.noteOpen(ref: id, mode: .markdown)])
                let files = try Self.noteFiles(in: notes)
                #expect(files.count == 1)
                #expect(harness.launches.count == 0)
            }
        }

        @Test func openOutputEqualsThatWithoutOpen() async throws {
            try await Self.withNotesAndServer(respond: Self.opened) { harness, notes, fixture in
                let withOpen = await harness.run(
                    arguments: Self.arguments(["--title", "Plan", "--open", "--json"], notes: notes)
                )
                let without = await harness.run(arguments: Self.arguments(["--title", "Plan", "--json"], notes: notes))

                #expect(withOpen.exitCode == 0)
                let openedObject = try #require(withOpen.decodedStandardOutput() as? [String: Any])
                let plainObject = try #require(without.decodedStandardOutput() as? [String: Any])
                #expect(Set(openedObject.keys) == Set(plainObject.keys))
                #expect(openedObject["title"] as? String == "Plan")
                #expect(openedObject["path"] as? String == "plan.md")
                #expect(fixture.handler.commands.count == 1)
            }
        }

        @Test func socketWithoutOpenIsAUsageError() async throws {
            try await withShortTemporaryDirectory { root in
                let result = await CLITestHarness(root: root).run(
                    arguments: ["note", "new", "--socket", "/tmp/x.sock", "--dir", root.path(percentEncoded: false)]
                )

                #expect(result.exitCode == 1)
                #expect(result.standardOutput == "")
                #expect(result.standardError == "error: --socket needs --open\n")
                let files = try Self.noteFiles(in: root)
                #expect(files == [])
            }
        }

        @Test func failedOpenPrintsTheIDThenTheErrorAndKeepsTheNote() async throws {
            let message = "no note matches that id in the folder E Minor uses"
            try await Self.withNotesAndServer(
                respond: { _ in .failure(ControlError(code: .notFound, message: message)) }
            ) { harness, notes, _ in
                let text = await harness.run(arguments: Self.arguments(["--open"], notes: notes))
                let json = await harness.run(arguments: Self.arguments(["--open", "--json"], notes: notes))

                #expect(text.exitCode == 2)
                let lines = text.standardOutput.split(separator: "\n").map(String.init)
                #expect(lines.count == 1)
                let id = try #require(lines.first)
                #expect(NoteID(id) != nil)
                #expect(text.standardError == "error: created note \(id) but could not open it: \(message)\n")
                #expect(json.exitCode == 2)
                let error = try json.errorObject()
                #expect(error["code"] as? String == "not_found")
                let note = try #require(error["note"] as? [String: Any])
                #expect(note["id"] as? String != nil)
                #expect(note["path"] as? String != nil)
                let files = try Self.noteFiles(in: notes)
                #expect(files.count == 2)
            }
        }

        @Test func unreachableAppExitsThreeAndKeepsTheNote() async throws {
            try await withShortTemporaryDirectory { root in
                let notes = root.appending(component: "notes", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
                let harness = CLITestHarness(root: root)
                let socket = root.appending(component: "none.sock").path

                let result = await harness.run(
                    arguments: Self.arguments(["--open", "--socket", socket, "--json"], notes: notes)
                )

                #expect(result.exitCode == 3)
                let error = try result.errorObject()
                #expect(error["code"] as? String == "app_unreachable")
                #expect(error["note"] is [String: Any])
                let files = try Self.noteFiles(in: notes)
                #expect(files.count == 1)
                #expect(harness.launches.count == 0)
            }
        }
    }
#endif
