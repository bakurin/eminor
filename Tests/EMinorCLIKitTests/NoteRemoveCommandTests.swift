import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteRemoveCommandTests {
    private static let firstID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d1111"
    private static let secondID = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d2222"

    private static func removeNotes(_ arguments: [String], root: URL) async -> CLIRunResult {
        await CLITestHarness(root: root).run(
            arguments: ["note", "rm"] + arguments + ["--dir", root.path(percentEncoded: false)]
        )
    }

    private static func noteText(id: String, title: String) -> String {
        "---\nid: \(id)\n---\n\n# \(title)\n"
    }

    // `a.md` at the root and `work/b.md`
    private static func writeNotes(in root: URL) throws {
        try writeNoteFile("a.md", noteText(id: firstID, title: "A"), in: root, modified: StoreFixtures.modified)
        try writeNoteFile("work/b.md", noteText(id: secondID, title: "B"), in: root, modified: StoreFixtures.modified)
    }

    // MARK: Text

    @Test func oneRefPrintsItsTrashPath() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)

            let result = await Self.removeNotes(["2222"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, ".trash/work/b.md\n")
            expectSameBytes(result.standardError, "")
            #expect(!noteFileExists("work/b.md", in: root))
            expectSameBytes(
                try readNoteFile(".trash/work/b.md", in: root),
                Self.noteText(id: Self.secondID, title: "B")
            )
            #expect(noteFileExists("a.md", in: root))
        }
    }

    @Test func severalRefsAreTrashedInTheOrderGiven() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)

            let result = await Self.removeNotes(["work/b", "a.md"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, ".trash/work/b.md\n.trash/a.md\n")
            #expect(!noteFileExists("a.md", in: root))
            #expect(!noteFileExists("work/b.md", in: root))
            #expect(noteFileExists(".trash/a.md", in: root))
        }
    }

    @Test func takenTrashNameGetsASuffix() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)
            try writeNoteFile(".trash/a.md", "# Old A\n", in: root, modified: StoreFixtures.modified)

            let result = await Self.removeNotes(["a"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, ".trash/a-2.md\n")
            expectSameBytes(try readNoteFile(".trash/a.md", in: root), "# Old A\n")
            expectSameBytes(try readNoteFile(".trash/a-2.md", in: root), Self.noteText(id: Self.firstID, title: "A"))
        }
    }

    @Test func refsForTheSameNoteTrashItOnce() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)

            let result = await Self.removeNotes(["a", Self.firstID, "1111"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, ".trash/a.md\n")
            expectSameBytes(result.standardError, "")
            #expect(!noteFileExists(".trash/a-2.md", in: root))
        }
    }

    @Test func trashPathsAreRelativeToARootReachedThroughASymbolicLink() async throws {
        try await withTemporaryRoot { root in
            let notes = root.appending(component: "notes", directoryHint: .isDirectory)
            try Self.writeNotes(in: notes)
            let link = root.appending(component: "link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: notes)

            let result = await CLITestHarness(root: root).run("note", "rm", "a", "--dir", "link")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, ".trash/a.md\n")
            #expect(noteFileExists(".trash/a.md", in: notes))
        }
    }

    // MARK: Failures before trashing

    @Test func noRefsIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.removeNotes([], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "error: give at least one note to remove\n")
        }
    }

    @Test func noRefsInJSONIsTheInvalidArgumentError() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.removeNotes(["--json"], root: root)

            #expect(result.exitCode == 1)
            let error = try result.errorObject()
            #expect(error["code"] as? String == "invalid_argument")
            #expect(error["trashed"] == nil)
        }
    }

    @Test func anUnresolvableRefTrashesNothing() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)

            let result = await Self.removeNotes(["a", "missing", "work/b"], root: root)

            #expect(result.exitCode == 2)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasPrefix("error: no note matches 'missing'"))
            #expect(noteFileExists("a.md", in: root))
            #expect(noteFileExists("work/b.md", in: root))
            #expect(!noteFileExists(".trash", in: root))
        }
    }

    @Test func anUnresolvableRefInJSONListsNothingTrashed() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)

            let result = await Self.removeNotes(["a", "missing", "--json"], root: root)

            #expect(result.exitCode == 2)
            let error = try result.errorObject()
            #expect(error["code"] as? String == "not_found")
            #expect(error["trashed"] == nil)
            #expect(noteFileExists("a.md", in: root))
        }
    }

    // MARK: JSON

    @Test func jsonIsAnArrayOfPathsAndTrashPaths() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)

            let result = await Self.removeNotes(["work/b", "a", "--json"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let array = try #require(try result.decodedStandardOutput() as? [[String: String]])
            #expect(
                array == [
                    ["path": "work/b.md", "trashPath": ".trash/work/b.md"],
                    ["path": "a.md", "trashPath": ".trash/a.md"],
                ]
            )
        }
    }

    // MARK: Failure after trashing

    // `a.md` can be trashed; `locked/b.md` cannot, because its folder does not allow removing entries
    @Test(.enabled(if: getuid() != 0), arguments: [false, true])
    func aFailureAfterATrashReportsTheTrashedNotes(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("a.md", Self.noteText(id: Self.firstID, title: "A"), in: root)
            try writeNoteFile("locked/b.md", Self.noteText(id: Self.secondID, title: "B"), in: root)
            let locked = root.appending(component: "locked", directoryHint: .isDirectory)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
            defer {
                // Restored so the temporary root can be removed
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            }

            let result = await Self.removeNotes(["a", "locked/b"] + (isJSON ? ["--json"] : []), root: root)

            #expect(result.exitCode == 1)
            #expect(noteFileExists(".trash/a.md", in: root))
            #expect(noteFileExists("locked/b.md", in: root))
            if isJSON {
                expectSameBytes(result.standardError, "")
                let error = try result.errorObject()
                #expect(error["code"] as? String == "io_error")
                let trashed = try #require(error["trashed"] as? [[String: String]])
                #expect(trashed == [["path": "a.md", "trashPath": ".trash/a.md"]])
            } else {
                expectSameBytes(result.standardOutput, ".trash/a.md\n")
                #expect(result.standardError.hasPrefix("error: could not "))
            }
        }
    }

    @Test(.enabled(if: getuid() != 0))
    func aFailureOnTheFirstNoteReportsAnEmptyTrashedList() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("locked/b.md", Self.noteText(id: Self.secondID, title: "B"), in: root)
            let locked = root.appending(component: "locked", directoryHint: .isDirectory)
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
            defer {
                // Restored so the temporary root can be removed
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            }

            let result = await Self.removeNotes(["locked/b", "--json"], root: root)

            #expect(result.exitCode == 1)
            let error = try result.errorObject()
            #expect(error["code"] as? String == "io_error")
            let trashed = try #require(error["trashed"] as? [Any])
            #expect(trashed.isEmpty)
        }
    }

    @Test(arguments: [false, true])
    func aNoteGoneBeforeItsTurnIsNotFoundAfterTheTrashedNotes(isJSON: Bool) async throws {
        try await withTemporaryRoot { root in
            try Self.writeNotes(in: root)
            let second = root.appending(path: "work/b.md", directoryHint: .notDirectory)
            var harness = CLITestHarness(root: root)
            harness.fileAccess = InterferingFileAccess(afterMove: { _ in
                try? FileManager.default.removeItem(at: second)
            })

            let result = await harness.run(
                arguments: ["note", "rm", "1111", "2222", "--dir", root.path(percentEncoded: false)]
                    + (isJSON ? ["--json"] : [])
            )

            #expect(result.exitCode == 2)
            #expect(noteFileExists(".trash/a.md", in: root))
            if isJSON {
                expectSameBytes(result.standardError, "")
                let error = try result.errorObject()
                #expect(error["code"] as? String == "not_found")
                let trashed = try #require(error["trashed"] as? [[String: String]])
                #expect(trashed == [["path": "a.md", "trashPath": ".trash/a.md"]])
            } else {
                expectSameBytes(result.standardOutput, ".trash/a.md\n")
                #expect(result.standardError.hasPrefix("error: no note at work/b.md"))
            }
        }
    }
}
