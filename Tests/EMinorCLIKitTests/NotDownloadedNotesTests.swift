import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NotDownloadedNotesTests {
    private static let archiveID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let archiveText =
        "---\nid: \(archiveID)\ntags: [old]\n---\n\n# Archive title\n\nbody\n"

    // A folder with one ordinary note and `archive/2024.md`, which the fake availability reports as not downloaded
    private static func makeFixture(in root: URL) throws -> (
        harness: CLITestHarness, availability: FakeContentAvailability
    ) {
        try writeNoteFile(
            "local.md",
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d1111\n---\n\n# Local\n",
            in: root,
            modified: StoreFixtures.modified
        )
        try writeNoteFile("archive/2024.md", archiveText, in: root, modified: StoreFixtures.modified)
        let availability = FakeContentAvailability()
        availability.setLocal(false, at: root.appending(path: "archive/2024.md", directoryHint: .notDirectory))
        var harness = CLITestHarness(root: root)
        harness.contentAvailability = availability
        return (harness, availability)
    }

    private static func directoryArguments(_ root: URL) -> [String] {
        ["--dir", root.path(percentEncoded: false)]
    }

    @Test func listShowsTheNoteAsNotDownloadedWithItsFilenameAsTitle() async throws {
        try await withTemporaryRoot { root in
            let (harness, availability) = try Self.makeFixture(in: root)

            let json = await harness.run(arguments: ["note", "list", "--json"] + Self.directoryArguments(root))
            let text = await harness.run(arguments: ["note", "list"] + Self.directoryArguments(root))

            #expect(json.exitCode == 0)
            let objects = try #require(try json.decodedStandardOutput() as? [[String: Any]])
            let archive = try #require(objects.first { $0["path"] as? String == "archive/2024.md" })
            #expect(archive["downloaded"] as? Bool == false)
            #expect(archive["pinned"] as? Bool == false)
            #expect(archive["title"] as? String == "2024")
            #expect(archive["id"] is NSNull)
            #expect((archive["tags"] as? [String]) == [])
            let local = try #require(objects.first { $0["path"] as? String == "local.md" })
            #expect(local["downloaded"] as? Bool == true)
            #expect(text.exitCode == 0)
            #expect(text.standardOutput.contains("2024"))
            #expect(!text.standardOutput.contains("downloaded"))
            #expect(availability.requests.isEmpty)
        }
    }

    @Test func catByPathWaitsForTheNoteAndReportsItsRealMetadata() async throws {
        try await withTemporaryRoot { root in
            var (harness, availability) = try Self.makeFixture(in: root)
            harness.fileAccess = DownloadingFileAccess(availability: availability)

            let text = await harness.run(arguments: ["note", "cat", "archive/2024.md"] + Self.directoryArguments(root))
            let json = await harness.run(
                arguments: ["note", "cat", "archive/2024.md", "--json"] + Self.directoryArguments(root)
            )

            #expect(text.exitCode == 0)
            expectSameBytes(text.standardOutput, "# Archive title\n\nbody\n")
            #expect(json.exitCode == 0)
            let object = try #require(try json.decodedStandardOutput() as? [String: Any])
            #expect(object["downloaded"] as? Bool == true)
            #expect(object["title"] as? String == "Archive title")
            #expect(object["tags"] as? [String] == ["old"])
            #expect(object["id"] as? String == Self.archiveID)
            #expect(availability.requests.isEmpty)
        }
    }

    @Test func anIDSuffixRefToANoteThatIsNotDownloadedIsNotFound() async throws {
        try await withTemporaryRoot { root in
            let (harness, _) = try Self.makeFixture(in: root)

            let result = await harness.run(
                arguments: ["note", "cat", "2c1d4a77", "--json"] + Self.directoryArguments(root)
            )

            #expect(result.exitCode == 2)
            #expect(try result.errorCode() == "not_found")
        }
    }

    @Test func doctorListsTheNoteFirstInTextAndJSON() async throws {
        try await withTemporaryRoot { root in
            let (harness, _) = try Self.makeFixture(in: root)
            try writeNoteFile("empty.md", Data(), in: root, modified: StoreFixtures.modified)

            let text = await harness.run(arguments: ["doctor"] + Self.directoryArguments(root))
            let json = await harness.run(arguments: ["doctor", "--json"] + Self.directoryArguments(root))

            #expect(text.exitCode == 0)
            expectSameBytes(
                text.standardOutput,
                "Notes not downloaded (not checked):\n  archive/2024.md\n\nEmpty notes:\n  empty.md\n"
            )
            let object = try #require(try json.decodedStandardOutput() as? [String: Any])
            #expect(object["notDownloadedNotes"] as? [String] == ["archive/2024.md"])
            #expect(object["missingIDs"] as? [String] == [])
        }
    }

    @Test func doctorFixLeavesTheNoteUntouched() async throws {
        try await withTemporaryRoot { root in
            let (harness, _) = try Self.makeFixture(in: root)
            let url = root.appending(path: "archive/2024.md", directoryHint: .notDirectory)
            let before = try Data(contentsOf: url)

            let result = await harness.run(arguments: ["doctor", "--fix", "--json"] + Self.directoryArguments(root))

            #expect(result.exitCode == 0)
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["notDownloadedNotes"] as? [String] == ["archive/2024.md"])
            #expect((object["fixed"] as? [Any])?.isEmpty == true)
            #expect(try Data(contentsOf: url) == before)
        }
    }

    @Test(arguments: [
        ["note", "append", "archive/2024.md", "added"],
        ["note", "tag", "archive/2024.md", "--add", "fresh"],
        ["note", "pin", "archive/2024.md"],
        ["note", "write", "archive/2024.md", "--stdin"],
        ["note", "mv", "archive/2024.md", "--to", "archive/2025"],
        ["note", "rm", "archive/2024.md"],
    ])
    func writingCommandsWaitForTheNoteAndSucceed(command: [String]) async throws {
        try await withTemporaryRoot { root in
            var (harness, availability) = try Self.makeFixture(in: root)
            harness.fileAccess = DownloadingFileAccess(availability: availability)
            harness.standardInput = Data("new body\n".utf8)

            let result = await harness.run(arguments: command + Self.directoryArguments(root))

            #expect(result.exitCode == 0)
            #expect(result.standardError.isEmpty)
            let content = try? readNoteFile("archive/2024.md", in: root)
            switch command[1] {
            case "append":
                #expect(content?.contains("body\nadded") == true)
            case "tag":
                #expect(content?.contains("fresh") == true)
            case "pin":
                #expect(content?.contains("pinned: true") == true)
            case "write":
                #expect(content?.contains("new body") == true)
            case "mv":
                #expect(content == nil)
                #expect(try readNoteFile("archive/2025.md", in: root).contains("Archive title"))
            default:
                #expect(content == nil)
            }
        }
    }

    @Test func searchSkipsTheNoteWithoutReadingItAndReportsNoMatch() async throws {
        try await withTemporaryRoot { root in
            let (harness, availability) = try Self.makeFixture(in: root)

            let result = await harness.run(arguments: ["search", "Archive"] + Self.directoryArguments(root))

            #expect(result.exitCode == 0)
            #expect(!result.standardOutput.contains("2024"))
            #expect(availability.requests.isEmpty)
        }
    }
}
