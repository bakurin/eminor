import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteCatCommandTests {
    private struct Contents: Decodable {
        var raw: String
    }

    private static let meetingID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"

    private static func catNote(_ arguments: [String], root: URL) async -> CLIRunResult {
        await CLITestHarness(root: root).run(
            arguments: ["note", "cat"] + arguments + ["--dir", root.path(percentEncoded: false)]
        )
    }

    private static func errorObject(of result: CLIRunResult) throws -> [String: Any] {
        let object = try #require(try result.decodedStandardOutput() as? [String: Any])
        return try #require(object["error"] as? [String: Any])
    }

    private static func writeMeetingNote(in root: URL) throws {
        try writeNoteFile(
            "work/meeting.md",
            "---\nid: \(meetingID)\ncreated: 2026-11-22T14:03:11Z\nupdated: 2026-11-22T14:20:45Z\n---\n\n# Meeting\n\nnotes\n",
            in: root,
            modified: StoreFixtures.modified
        )
    }

    @Test func aNoteAddedAfterTheScanHasNoIDWhenAnotherNoteOwnsIt() async throws {
        try await withTemporaryRoot { root in
            try Self.writeMeetingNote(in: root)
            let copy = root.appending(path: "copy.md", directoryHint: .notDirectory)
            let copyText = "---\nid: \(Self.meetingID)\n---\n\n# Copy\n"
            var harness = CLITestHarness(root: root)
            harness.fileAccess = InterferingFileAccess(afterFirstRead: {
                try? Data(copyText.utf8).write(to: copy)
            })

            let result = await harness.run("note", "cat", "copy", "--json", "--dir", root.path(percentEncoded: false))

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["path"] as? String == "copy.md")
            #expect(object["id"] is NSNull)
            #expect(object["shortId"] is NSNull)
        }
    }

    // MARK: Text

    @Test func bodyIsPrintedWithLFLineBreaksForACRLFFile() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "crlf.md",
                "---\r\nid: \(Self.meetingID)\r\n---\r\n\r\n# Title\r\n\r\nline\r\n",
                in: root,
                modified: StoreFixtures.modified
            )

            let result = await Self.catNote(["crlf"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "# Title\n\nline\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func noFinalLineBreakIsAdded() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("plain.md", "# Title\n\nno line break", in: root, modified: StoreFixtures.modified)

            let result = await Self.catNote(["plain"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "# Title\n\nno line break")
        }
    }

    @Test func rawPrintsTheFileBytesWithFrontmatterAndByteOrderMark() async throws {
        try await withTemporaryRoot { root in
            let bytes = Data([0xEF, 0xBB, 0xBF]) + Data("---\r\nid: \(Self.meetingID)\r\nx: y\r\n---\r\n# T\r\n".utf8)
            try writeNoteFile("bom.md", bytes, in: root, modified: StoreFixtures.modified)

            let result = await Self.catNote(["bom", "--raw"], root: root)

            #expect(result.exitCode == 0)
            #expect(Data(result.standardOutput.utf8) == bytes)
            expectSameBytes(result.standardError, "")
        }
    }

    // MARK: JSON

    @Test func jsonIsTheNoteObjectWithTheBody() async throws {
        try await withTemporaryRoot { root in
            try Self.writeMeetingNote(in: root)

            let result = await Self.catNote(["4a77", "--json"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["id"] as? String == Self.meetingID)
            #expect(object["shortId"] as? String == "2c1d4a77")
            #expect(object["path"] as? String == "work/meeting.md")
            #expect(object["folder"] as? String == "work")
            #expect(object["title"] as? String == "Meeting")
            #expect(object["tags"] as? [String] == [])
            #expect(object["created"] as? String == "2026-11-22T14:03:11Z")
            #expect(object["updated"] as? String == "2026-11-22T14:20:45Z")
            expectSameBytes(try #require(object["body"] as? String), "# Meeting\n\nnotes\n")
            #expect(object["raw"] == nil)
        }
    }

    @Test func jsonWithRawAlsoHoldsTheWholeFile() async throws {
        try await withTemporaryRoot { root in
            let text = "\u{FEFF}---\r\nid: \(Self.meetingID)\r\n---\r\n# T\r\n\r\nbody"
            try writeNoteFile("bom.md", text, in: root, modified: StoreFixtures.modified)

            let result = await Self.catNote(["bom", "--raw", "--json"], root: root)

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            expectSameBytes(try #require(object["body"] as? String), "# T\n\nbody")
            #expect(object["path"] as? String == "bom.md")
            // JSONSerialization drops a leading byte order mark from strings, so `raw` is decoded with JSONDecoder
            let contents = try JSONDecoder().decode(Contents.self, from: Data(result.standardOutput.utf8))
            expectSameBytes(contents.raw, text)
        }
    }

    // MARK: Refs

    @Test(arguments: [meetingID, "2c1d4a77", "4A77", "work/meeting", "work/meeting.md", "WORK/Meeting"])
    func refFindsTheNote(ref: String) async throws {
        try await withTemporaryRoot { root in
            try Self.writeMeetingNote(in: root)

            let result = await Self.catNote([ref], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "# Meeting\n\nnotes\n")
        }
    }

    @Test func missingRefIsAUsageError() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.catNote([], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: "))
        }
    }

    @Test func refOutsideTheRootIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.catNote(["../x"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: '../x' is not a valid path in the notes folder; use a path relative to the notes folder, "
                    + "without '..' or a leading '/', that does not go through a symbolic link\n"
            )

            let jsonResult = await Self.catNote(["../x", "--json"], root: root)

            #expect(jsonResult.exitCode == 1)
            let code = try Self.errorObject(of: jsonResult)["code"] as? String
            #expect(code == "invalid_argument")
        }
    }

    @Test func unknownRefIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try Self.writeMeetingNote(in: root)

            let result = await Self.catNote(["beef"], root: root)

            #expect(result.exitCode == 2)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: no note matches 'beef'; use an id, an id suffix of at least 4 characters or a path "
                    + "from 'eminor note list'\n"
            )

            let jsonResult = await Self.catNote(["beef", "--json"], root: root)

            #expect(jsonResult.exitCode == 2)
            let code = try Self.errorObject(of: jsonResult)["code"] as? String
            #expect(code == "not_found")
        }
    }

    @Test func ambiguousRefListsTheCandidatesInTextMode() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "b.md",
                "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e1111aaaa\nupdated: 2026-11-22T14:20:00Z\n---\n# B\n",
                in: root,
                modified: StoreFixtures.modified
            )
            try writeNoteFile(
                "a.md",
                "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2222aaaa\nupdated: 2026-11-21T09:02:00Z\n---\n# A\n",
                in: root,
                modified: StoreFixtures.modified
            )

            let result = await Self.catNote(["aaaa"], root: root)

            #expect(result.exitCode == 2)
            expectSameBytes(result.standardOutput, "")
            // Sorted by path, although b is the more recently updated
            expectSameBytes(
                result.standardError,
                """
                error: 'aaaa' matches 2 notes; use a longer id suffix or the note's path
                2222aaaa  2026-11-21 09:02  a
                1111aaaa  2026-11-22 14:20  b

                """
            )
        }
    }

    @Test func ambiguousRefListsTheCandidatesInJSON() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "b.md",
                "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e1111aaaa\n---\n# B\n",
                in: root,
                modified: StoreFixtures.modified
            )
            try writeNoteFile(
                "a.md",
                "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2222aaaa\n---\n# A\n",
                in: root,
                modified: StoreFixtures.modified
            )

            let result = await Self.catNote(["aaaa", "--json"], root: root)

            #expect(result.exitCode == 2)
            expectSameBytes(result.standardError, "")
            let error = try Self.errorObject(of: result)
            #expect(error["code"] as? String == "ambiguous")
            let candidates = try #require(error["candidates"] as? [[String: Any]])
            #expect(candidates.map { $0["path"] as? String } == ["a.md", "b.md"])
            #expect(candidates.map { $0["shortId"] as? String } == ["2222aaaa", "1111aaaa"])
        }
    }

    @Test func noteThatIsNotUTF8IsAnIOError() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("binary.md", Data([0x23, 0x20, 0xFF, 0x0A]), in: root, modified: StoreFixtures.modified)

            let result = await Self.catNote(["binary"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: binary.md is not valid UTF-8 text, so it cannot be read or changed; "
                    + "convert it to UTF-8 in another editor\n"
            )

            let jsonResult = await Self.catNote(["binary", "--json"], root: root)

            #expect(jsonResult.exitCode == 1)
            let code = try Self.errorObject(of: jsonResult)["code"] as? String
            #expect(code == "io_error")
        }
    }
}
