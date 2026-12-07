import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct DoctorCommandTests {
    private static let sharedID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d1111"
    private static let conflictID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d2222"
    private static let plainID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d3333"

    // One note per category, each listed only there
    private static let fixtures: [(path: String, data: Data)] = [
        ("binary.md", Data([0xFF, 0xFE, 0x0A])),
        ("empty.md", Data()),
        ("broken.md", Data("---\nid: nope\n---\nbody\n".utf8)),
        ("conflict.md", Data(noteText(id: conflictID, extra: "conflict-of: acme\n").utf8)),
        ("acme.md", Data(noteText(id: sharedID, extra: "created: 2020-01-01T00:00:00Z\n").utf8)),
        ("acme copy.md", Data(noteText(id: sharedID, extra: "created: 2021-01-01T00:00:00Z\n").utf8)),
        ("plain.md", Data("Just text\n".utf8)),
        ("work/.eminor-x.tmp", Data("text".utf8)),
    ]

    private static let fullReport = """
        Notes that cannot be read:
          binary.md

        Empty notes:
          empty.md

        Invalid frontmatter:
          broken.md

        Conflict notes:
          conflict.md

        Duplicate IDs:
          \(sharedID): acme.md (kept), acme copy.md

        Notes without an ID:
          plain.md

        Leftover temporary files (may be a write in progress):
          work/.eminor-x.tmp

        """

    private static func noteText(id: String, extra: String = "") -> String {
        "---\nid: \(id)\n\(extra)---\n\n# Note\n"
    }

    private static func runDoctor(_ arguments: [String], root: URL) async -> CLIRunResult {
        await CLITestHarness(root: root).run(
            arguments: ["doctor"] + arguments + ["--dir", root.path(percentEncoded: false)]
        )
    }

    private static func writeFixtures(in root: URL) throws {
        for fixture in fixtures {
            try writeNoteFile(fixture.path, fixture.data, in: root, modified: StoreFixtures.modified)
        }
    }

    private static func fileData(_ relativePath: String, in root: URL) throws -> Data {
        try Data(contentsOf: root.appending(path: relativePath, directoryHint: .notDirectory))
    }

    private static func body(of relativePath: String, in root: URL) throws -> String {
        let text = try #require(String(validating: try fileData(relativePath, in: root), as: UTF8.self))
        return NoteDocument(text: text).body
    }

    private static func decodedObject(_ result: CLIRunResult) throws -> [String: Any] {
        try #require(try result.decodedStandardOutput() as? [String: Any])
    }

    private static func strings(_ value: Any?) throws -> [String] {
        try #require(value as? [String])
    }

    // The id the note at `path` owns now, read back from the folder
    private static func ownedID(of path: String, in root: URL) async throws -> String {
        let summary = try #require(try await StoreFixtures.summaries(in: root)[path])
        return try #require(summary.id).description
    }

    // MARK: Report

    @Test func aCleanFolderHasNoProblems() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", Self.noteText(id: Self.plainID), in: root, modified: StoreFixtures.modified)

            let result = await Self.runDoctor([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "No problems found.\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func anEmptyFolderHasNoProblems() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.runDoctor([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "No problems found.\n")
        }
    }

    @Test func listsEveryCategoryInOrderAndExitsZero() async throws {
        try await withTemporaryRoot { root in
            try Self.writeFixtures(in: root)

            let result = await Self.runDoctor([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, Self.fullReport)
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func reportingChangesNoFile() async throws {
        try await withTemporaryRoot { root in
            try Self.writeFixtures(in: root)

            let text = await Self.runDoctor([], root: root)
            let json = await Self.runDoctor(["--json"], root: root)

            #expect(text.exitCode == 0)
            expectSameBytes(text.standardOutput, Self.fullReport)
            #expect(json.exitCode == 0)
            #expect(try Self.strings(Self.decodedObject(json)["missingIDs"]) == ["plain.md"])
            for fixture in Self.fixtures {
                #expect(try Self.fileData(fixture.path, in: root) == fixture.data, "\(fixture.path)")
            }
        }
    }

    @Test func aLeftoverTemporaryFileAloneIsAProblem() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(".eminor-a.tmp", "text", in: root)

            let result = await Self.runDoctor([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                "Leftover temporary files (may be a write in progress):\n  .eminor-a.tmp\n"
            )
        }
    }

    @Test func temporaryFilesAreRelativeToARootReachedThroughASymbolicLink() async throws {
        try await withTemporaryRoot { root in
            let notes = root.appending(component: "notes", directoryHint: .isDirectory)
            try writeNoteFile("work/.eminor-x.tmp", "text", in: notes)
            let link = root.appending(component: "link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: notes)

            let text = await CLITestHarness(root: root).run("doctor", "--dir", "link")
            let json = await CLITestHarness(root: root).run("doctor", "--dir", "link", "--json")

            expectSameBytes(
                text.standardOutput,
                "Leftover temporary files (may be a write in progress):\n  work/.eminor-x.tmp\n"
            )
            let object = try Self.decodedObject(json)
            #expect(try Self.strings(object["temporaryFiles"]) == ["work/.eminor-x.tmp"])
        }
    }

    @Test func jsonReportHasEveryCategoryWithoutFixResults() async throws {
        try await withTemporaryRoot { root in
            try Self.writeFixtures(in: root)

            let result = await Self.runDoctor(["--json"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try Self.decodedObject(result)
            #expect(
                Set(object.keys) == [
                    "notDownloadedNotes", "unreadableNotes", "emptyNotes", "invalidFrontmatter", "conflictNotes",
                    "duplicateIDs", "missingIDs", "temporaryFiles",
                ]
            )
            #expect(try Self.strings(object["unreadableNotes"]) == ["binary.md"])
            #expect(try Self.strings(object["emptyNotes"]) == ["empty.md"])
            #expect(try Self.strings(object["invalidFrontmatter"]) == ["broken.md"])
            #expect(try Self.strings(object["conflictNotes"]) == ["conflict.md"])
            #expect(try Self.strings(object["missingIDs"]) == ["plain.md"])
            #expect(try Self.strings(object["temporaryFiles"]) == ["work/.eminor-x.tmp"])
            let groups = try #require(object["duplicateIDs"] as? [[String: Any]])
            #expect(groups.count == 1)
            let group = try #require(groups.first)
            #expect(Set(group.keys) == ["id", "owner", "duplicates"])
            #expect(group["id"] as? String == Self.sharedID)
            #expect(group["owner"] as? String == "acme.md")
            #expect(try Self.strings(group["duplicates"]) == ["acme copy.md"])
        }
    }

    @Test func jsonReportOfACleanFolderHasEmptyLists() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.runDoctor(["--json"], root: root)

            #expect(result.exitCode == 0)
            let object = try Self.decodedObject(result)
            #expect(object.count == 8)
            for (key, value) in object {
                #expect((value as? [Any])?.isEmpty == true, "\(key)")
            }
        }
    }

    @Test func aMissingRootIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let result = await CLITestHarness(root: root).run("doctor", "--dir", "missing")

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: could not "))
        }
    }

    // MARK: --fix

    @Test func fixAssignsMissingAndDuplicateIDsAndReportsTheRest() async throws {
        try await withTemporaryRoot { root in
            try Self.writeFixtures(in: root)

            let result = await Self.runDoctor(["--fix"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let copyID = try await Self.ownedID(of: "acme copy.md", in: root)
            let plainID = try await Self.ownedID(of: "plain.md", in: root)
            #expect(copyID != Self.sharedID)
            expectSameBytes(
                result.standardOutput,
                """
                Fixed:
                  acme copy.md: \(copyID)
                  plain.md: \(plainID)

                Notes that cannot be read:
                  binary.md

                Empty notes:
                  empty.md

                Invalid frontmatter:
                  broken.md

                Conflict notes:
                  conflict.md

                Leftover temporary files (may be a write in progress):
                  work/.eminor-x.tmp

                """
            )
        }
    }

    @Test func fixLeavesEveryOtherNoteUntouched() async throws {
        try await withTemporaryRoot { root in
            try Self.writeFixtures(in: root)

            let result = await Self.runDoctor(["--fix"], root: root)

            #expect(result.exitCode == 0)
            let fixedPaths: Set = ["acme copy.md", "plain.md"]
            for fixture in Self.fixtures {
                let isChanged = try Self.fileData(fixture.path, in: root) != fixture.data
                #expect(isChanged == fixedPaths.contains(fixture.path), "\(fixture.path)")
            }
            let copyID = try await Self.ownedID(of: "acme copy.md", in: root)
            #expect(copyID != Self.sharedID)
            let plainID = try await Self.ownedID(of: "plain.md", in: root)
            #expect(plainID != copyID)
            expectSameBytes(try Self.body(of: "acme copy.md", in: root), "# Note\n")
            expectSameBytes(try Self.body(of: "plain.md", in: root), "Just text\n")
        }
    }

    @Test func aFollowUpReportNoLongerListsTheFixedNotes() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("plain.md", "Just text\n", in: root, modified: StoreFixtures.modified)

            let fixed = await Self.runDoctor(["--fix"], root: root)
            let followUp = await Self.runDoctor([], root: root)

            let id = try await Self.ownedID(of: "plain.md", in: root)
            expectSameBytes(fixed.standardOutput, "Fixed:\n  plain.md: \(id)\n\nNo problems found.\n")
            #expect(followUp.exitCode == 0)
            expectSameBytes(followUp.standardOutput, "No problems found.\n")
        }
    }

    @Test func fixOnACleanFolderFixesNothing() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", Self.noteText(id: Self.plainID), in: root, modified: StoreFixtures.modified)

            let text = await Self.runDoctor(["--fix"], root: root)
            let json = await Self.runDoctor(["--fix", "--json"], root: root)

            #expect(text.exitCode == 0)
            expectSameBytes(text.standardOutput, "No problems found.\n")
            #expect(json.exitCode == 0)
            let object = try Self.decodedObject(json)
            #expect((object["fixed"] as? [Any])?.isEmpty == true)
            #expect((object["failed"] as? [Any])?.isEmpty == true)
        }
    }

    @Test func jsonFixListsFixedNotesAndTheReportAfterTheFixes() async throws {
        try await withTemporaryRoot { root in
            try Self.writeFixtures(in: root)

            let result = await Self.runDoctor(["--fix", "--json"], root: root)

            #expect(result.exitCode == 0)
            let object = try Self.decodedObject(result)
            #expect(object.count == 10)
            let copyID = try await Self.ownedID(of: "acme copy.md", in: root)
            let plainID = try await Self.ownedID(of: "plain.md", in: root)
            let fixed = try #require(object["fixed"] as? [[String: String]])
            #expect(fixed == [["path": "acme copy.md", "id": copyID], ["path": "plain.md", "id": plainID]])
            #expect((object["failed"] as? [Any])?.isEmpty == true)
            #expect((object["duplicateIDs"] as? [Any])?.isEmpty == true)
            #expect(try Self.strings(object["missingIDs"]) == [])
            #expect(try Self.strings(object["unreadableNotes"]) == ["binary.md"])
            #expect(try Self.strings(object["temporaryFiles"]) == ["work/.eminor-x.tmp"])
        }
    }

    // `locked/b.md` can be read but not replaced, because its folder does not allow adding entries
    @Test(.enabled(if: getuid() != 0))
    func aFailedFixIsReportedWhileTheRestIsFixed() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "Just text\n", in: root, modified: StoreFixtures.modified)
            try writeNoteFile("locked/b.md", "Locked text\n", in: root, modified: StoreFixtures.modified)
            let locked = root.appending(component: "locked", directoryHint: .isDirectory)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
            defer {
                // Restored so the temporary root can be removed
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            }

            let text = await Self.runDoctor(["--fix"], root: root)

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardError, "")
            let id = try await Self.ownedID(of: "a.md", in: root)
            #expect(
                text.standardOutput.hasPrefix("Fixed:\n  a.md: \(id)\n\nCould not fix:\n  locked/b.md: could not ")
            )
            #expect(text.standardOutput.hasSuffix("\n\nNotes without an ID:\n  locked/b.md\n"))
            #expect(try Self.fileData("locked/b.md", in: root) == Data("Locked text\n".utf8))
        }
    }

    @Test(.enabled(if: getuid() != 0))
    func aFailedFixInJSONIsListedUnderFailed() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", "Just text\n", in: root, modified: StoreFixtures.modified)
            try writeNoteFile("locked/b.md", "Locked text\n", in: root, modified: StoreFixtures.modified)
            let locked = root.appending(component: "locked", directoryHint: .isDirectory)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
            defer {
                // Restored so the temporary root can be removed
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            }

            let result = await Self.runDoctor(["--fix", "--json"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardError, "")
            let object = try Self.decodedObject(result)
            #expect(object["error"] == nil)
            let id = try await Self.ownedID(of: "a.md", in: root)
            #expect(object["fixed"] as? [[String: String]] == [["path": "a.md", "id": id]])
            let failed = try #require(object["failed"] as? [[String: Any]])
            #expect(failed.count == 1)
            let failure = try #require(failed.first)
            #expect(failure["path"] as? String == "locked/b.md")
            let error = try #require(failure["error"] as? [String: String])
            #expect(Set(error.keys) == ["code", "message"])
            #expect(error["code"] == "io_error")
            #expect(try Self.strings(object["missingIDs"]) == ["locked/b.md"])
        }
    }
}
