import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteMoveCommandTests {
    private static let planID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let planText =
        "---\nid: \(planID)\ncreated: 2026-11-22T14:03:11Z\nupdated: 2026-11-22T14:20:45Z\n---\n\n# Plan\n"

    private static func moveNote(_ arguments: [String], root: URL) async -> CLIRunResult {
        await CLITestHarness(root: root).run(
            arguments: ["note", "mv"] + arguments + ["--dir", root.path(percentEncoded: false)]
        )
    }

    private static func writePlan(in root: URL) throws {
        try writeNoteFile("work/plan.md", planText, in: root, modified: StoreFixtures.modified)
    }

    private static func fileText(_ relativePath: String, in root: URL) throws -> String {
        let data = try Data(contentsOf: root.appending(path: relativePath, directoryHint: .notDirectory))
        return try #require(String(validating: data, as: UTF8.self))
    }

    private static func exists(_ relativePath: String, in root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appending(path: relativePath).path(percentEncoded: false))
    }

    private static func errorObject(of result: CLIRunResult) throws -> [String: Any] {
        let object = try #require(try result.decodedStandardOutput() as? [String: Any])
        return try #require(object["error"] as? [String: Any])
    }

    // MARK: --to

    @Test(arguments: ["archive/old-plan", "archive/old-plan.md", "archive/old-plan.MD"])
    func toMovesAndRenamesWithOrWithoutTheExtension(target: String) async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)
            let expectedPath = target.hasSuffix(".MD") ? target : "archive/old-plan.md"

            let result = await Self.moveNote(["4a77", "--to", target], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, expectedPath + "\n")
            expectSameBytes(result.standardError, "")
            #expect(!Self.exists("work/plan.md", in: root))
            expectSameBytes(try Self.fileText(expectedPath, in: root), Self.planText)
        }
    }

    @Test func toRenamesInsideTheSameFolder() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["work/plan", "--to", "work/roadmap"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "work/roadmap.md\n")
            expectSameBytes(try Self.fileText("work/roadmap.md", in: root), Self.planText)
        }
    }

    @Test func invalidTargetPathIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77", "--to", "../outside"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: '../outside' is not a valid path in the notes folder"))
            expectSameBytes(try Self.fileText("work/plan.md", in: root), Self.planText)
        }
    }

    @Test func aNoteThatCannotBeReadAfterTheMoveIsAnIOErrorWithJSON() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)
            var harness = CLITestHarness(root: root)
            harness.fileAccess = InterferingFileAccess(afterMove: { target in
                try? FileManager.default.removeItem(at: target)
            })

            let result = await harness.run(
                "note",
                "mv",
                "4a77",
                "--to",
                "archive/plan",
                "--json",
                "--dir",
                root.path(percentEncoded: false)
            )

            #expect(result.exitCode == 1)
            let error = try Self.errorObject(of: result)
            #expect(error["code"] as? String == "io_error")
            expectSameBytes(
                error["message"] as? String ?? "",
                "the command finished, but archive/plan.md could not be read again to describe it; "
                    + "run 'eminor note cat archive/plan.md --json' to see it"
            )
            #expect(!Self.exists("work/plan.md", in: root))
        }
    }

    // MARK: --folder

    @Test func folderKeepsTheFilenameAndCreatesTheFolder() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77", "--folder", "archive/2026"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "archive/2026/plan.md\n")
            expectSameBytes(result.standardError, "")
            expectSameBytes(try Self.fileText("archive/2026/plan.md", in: root), Self.planText)
            #expect(!Self.exists("work/plan.md", in: root))
        }
    }

    @Test func folderWithATrailingSlashIsTheFolder() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77", "--folder", "archive/"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "archive/plan.md\n")
            expectSameBytes(try Self.fileText("archive/plan.md", in: root), Self.planText)
        }
    }

    @Test func invalidFolderIsAnInvalidArgumentAndNothingMoves() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let text = await Self.moveNote(["4a77", "--folder", "../x"], root: root)
            let json = await Self.moveNote(["4a77", "--folder", "../x", "--json"], root: root)

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            #expect(text.standardError.hasPrefix("error: '../x/plan.md' is not a valid path in the notes folder"))
            #expect(json.exitCode == 1)
            let error = try Self.errorObject(of: json)
            #expect(error["code"] as? String == "invalid_argument")
            expectSameBytes(try Self.fileText("work/plan.md", in: root), Self.planText)
        }
    }

    @Test func invalidTargetPathIsAnInvalidArgumentWithJSON() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77", "--to", "../outside", "--json"], root: root)

            #expect(result.exitCode == 1)
            let error = try Self.errorObject(of: result)
            #expect(error["code"] as? String == "invalid_argument")
            expectSameBytes(try Self.fileText("work/plan.md", in: root), Self.planText)
        }
    }

    @Test func emptyFolderMovesTheNoteToTheRoot() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77", "--folder", ""], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "plan.md\n")
            expectSameBytes(try Self.fileText("plan.md", in: root), Self.planText)
        }
    }

    // MARK: Options

    @Test(arguments: [
        ["--to", "a", "--folder", "b"],
        [],
    ])
    func bothOrNeitherOptionIsAnInvalidArgument(options: [String]) async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77"] + options, root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "error: give either --to or --folder, not both or neither\n")
            expectSameBytes(try Self.fileText("work/plan.md", in: root), Self.planText)
        }
    }

    @Test func bothOptionsInJSONIsTheInvalidArgumentError() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77", "--to", "a", "--folder", "b", "--json"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardError, "")
            let error = try Self.errorObject(of: result)
            #expect(error["code"] as? String == "invalid_argument")
        }
    }

    // MARK: Failures

    @Test func takenNameIsNameTakenAndMovesNothing() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)
            try writeNoteFile("archive/plan.md", "# Old plan\n", in: root, modified: StoreFixtures.modified)

            let result = await Self.moveNote(["4a77", "--folder", "archive"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: a note named archive/plan.md already exists; choose another name\n"
            )
            expectSameBytes(try Self.fileText("work/plan.md", in: root), Self.planText)
            expectSameBytes(try Self.fileText("archive/plan.md", in: root), "# Old plan\n")
        }
    }

    @Test func takenNameInJSONIsTheNameTakenError() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)
            try writeNoteFile("work/roadmap.md", "# Roadmap\n", in: root, modified: StoreFixtures.modified)

            let result = await Self.moveNote(["4a77", "--to", "work/roadmap", "--json"], root: root)

            #expect(result.exitCode == 1)
            let error = try Self.errorObject(of: result)
            #expect(error["code"] as? String == "name_taken")
        }
    }

    @Test func unknownRefIsNotFound() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["missing", "--folder", "archive"], root: root)

            #expect(result.exitCode == 2)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: no note matches 'missing'"))
            #expect(!Self.exists("archive", in: root))
        }
    }

    // MARK: JSON

    @Test func jsonIsTheNoteObjectAtTheNewPathWithTheSameID() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let result = await Self.moveNote(["4a77", "--to", "archive/old-plan", "--json"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let object = try #require(try result.decodedStandardOutput() as? [String: Any])
            #expect(object["id"] as? String == Self.planID)
            #expect(object["shortId"] as? String == "2c1d4a77")
            #expect(object["path"] as? String == "archive/old-plan.md")
            #expect(object["folder"] as? String == "archive")
            #expect(object["title"] as? String == "Plan")
            #expect(object["created"] as? String == "2026-11-22T14:03:11Z")
            #expect(object["updated"] as? String == "2026-11-22T14:20:45Z")
        }
    }

    @Test func movedNoteKeepsItsIDForLaterRefs() async throws {
        try await withTemporaryRoot { root in
            try Self.writePlan(in: root)

            let moved = await Self.moveNote(["4a77", "--folder", "archive"], root: root)
            let cat = await CLITestHarness(root: root).run(
                "note",
                "cat",
                Self.planID,
                "--dir",
                root.path(percentEncoded: false)
            )

            #expect(moved.exitCode == 0)
            #expect(cat.exitCode == 0)
            expectSameBytes(cat.standardOutput, "# Plan\n")
        }
    }
}
