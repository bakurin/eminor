import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct FolderListCommandTests {
    private static func writeNotes(_ paths: [String], in root: URL) throws {
        for path in paths {
            try writeNoteFile(path, "# Note\n", in: root, modified: StoreFixtures.modified)
        }
    }

    private static func listFolders(_ arguments: [String], root: URL) async -> CLIRunResult {
        await CLITestHarness(root: root).run(
            arguments: ["folder", "list"] + arguments + ["--dir", root.path(percentEncoded: false)]
        )
    }

    @Test func countsNotesDirectlyInEachFolderWithTheRootAsDot() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(
                [
                    "a.md", "b.md",
                    "archive/x.md",
                    "work/c.md",
                    "work/clients/d.md", "work/clients/e.md",
                    "work-old/y.md",
                ],
                in: root
            )

            let result = await Self.listFolders([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                2  .
                1  archive
                1  work
                2  work/clients
                1  work-old

                """
            )
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func unreadableAndDuplicateIDNotesAreCounted() async throws {
        try await withTemporaryRoot { root in
            let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
            try writeNoteFile("work/a.md", "---\nid: \(id)\n---\n# A\n", in: root, modified: StoreFixtures.modified)
            try writeNoteFile("work/copy.md", "---\nid: \(id)\n---\n# A\n", in: root, modified: StoreFixtures.modified)
            try writeNoteFile("work/binary.md", Data([0xFF, 0xFE]), in: root, modified: StoreFixtures.modified)

            let result = await Self.listFolders([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "3  work\n")
        }
    }

    @Test(.enabled(if: isTemporaryVolumeCaseSensitive))
    func foldersDifferingOnlyInCaseAreListedApart() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(["Work/a.md", "work/b.md", "work/c.md"], in: root)

            let result = await Self.listFolders([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "1  Work\n2  work\n")
        }
    }

    @Test func folderWithOnlySubfoldersIsNotListed() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(["projects/eminor/plan.md"], in: root)

            let result = await Self.listFolders([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "1  projects/eminor\n")
        }
    }

    @Test func emptyRootPrintsNothing() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.listFolders([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
        }
    }

    @Test func jsonIsAnArrayOfFoldersAndCountsWithTheRootAsEmpty() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(["a.md", "work/b.md", "work/c.md", "work/clients/d.md"], in: root)

            let result = await Self.listFolders(["--json"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let folders = try #require(try result.decodedStandardOutput() as? [[String: Any]])
            #expect(folders.map { $0["folder"] as? String } == ["", "work", "work/clients"])
            #expect(folders.map { $0["count"] as? Int } == [1, 2, 1])
            #expect(folders.allSatisfy { $0.keys.sorted() == ["count", "folder"] })
        }
    }

    @Test func emptyRootInJSONIsAnEmptyArray() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.listFolders(["--json"], root: root)

            #expect(result.exitCode == 0)
            let folders = try #require(try result.decodedStandardOutput() as? [Any])
            #expect(folders.isEmpty)
        }
    }
}
