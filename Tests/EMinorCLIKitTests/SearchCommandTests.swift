import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct SearchCommandTests {
    private static func id(_ suffix: String) -> String {
        "0193a2b4-7c1e-7d3a-9f00-3b5e\(suffix)"
    }

    private static func writeNote(
        _ path: String,
        id suffix: String,
        updated: String,
        tags: [String] = [],
        title: String?,
        body: [String] = [],
        in root: URL
    ) throws {
        var lines = ["---", "id: \(id(suffix))", "created: 2026-01-01T00:00:00Z", "updated: \(updated)"]
        if !tags.isEmpty {
            lines.append("tags: [\(tags.joined(separator: ", "))]")
        }
        lines.append("---")
        if let title {
            lines += ["# \(title)", ""]
        }
        lines += body
        try writeNoteFile(path, lines.joined(separator: "\n") + "\n", in: root, modified: StoreFixtures.modified)
    }

    private static func search(_ arguments: [String], root: URL) async -> CLIRunResult {
        await CLITestHarness(root: root).run(
            arguments: ["search"] + arguments + ["--dir", root.path(percentEncoded: false)]
        )
    }

    // MARK: Query

    @Test(arguments: [["meeting", "budget"], ["meeting budget"], ["  meeting ", "", " budget  "]])
    func wordsMayBeSeveralArguments(words: [String]) async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "both.md",
                id: "00000001",
                updated: "2026-11-01T00:00:00Z",
                title: "Weekly",
                body: ["Meeting budget review"],
                in: root
            )
            try Self.writeNote(
                "one.md",
                id: "00000002",
                updated: "2026-11-02T00:00:00Z",
                title: "Weekly",
                body: ["Meeting agenda"],
                in: root
            )

            let result = await Self.search(words, root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "00000001  2026-11-01 00:00  both\n    Meeting budget review\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test(arguments: [[], [""], ["   "], [" ", "\t"], ["\u{301}"], ["\u{301}", "\u{302}"]])
    func queryWithNothingToSearchForIsAnInvalidArgument(words: [String]) async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: "0000000a", updated: "2026-11-01T00:00:00Z", title: "A", in: root)

            let text = await Self.search(words, root: root)
            let json = await Self.search(words + ["--json"], root: root)

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            expectSameBytes(text.standardError, "error: give at least one word or #tag to search for\n")
            #expect(json.exitCode == 1)
            let code = try json.errorCode()
            #expect(code == "invalid_argument")
            expectSameBytes(json.standardError, "")
        }
    }

    @Test func pinnedFlagIsRejected() async throws {
        try await withTemporaryRoot { root in
            let result = await CLITestHarness(root: root).run(
                arguments: ["search", "x", "--pinned", "--dir", root.path(percentEncoded: false)]
            )

            #expect(result.exitCode != 0)
            expectSameBytes(result.standardOutput, "")
        }
    }

    @Test func wordStartingWithADashGoesAfterTheTerminator() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "list.md",
                id: "00000001",
                updated: "2026-11-01T00:00:00Z",
                title: "List",
                body: ["- buy milk"],
                in: root
            )

            let result = await CLITestHarness(root: root).run(
                "search",
                "--dir",
                root.path(percentEncoded: false),
                "--",
                "-",
                "milk"
            )

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "00000001  2026-11-01 00:00  list\n    - buy milk\n")
        }
    }

    @Test func tagWordsFilterByTag() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "tagged.md",
                id: "00000001",
                updated: "2026-11-01T00:00:00Z",
                tags: ["work/clients"],
                title: "Acme",
                body: ["Call about the invoice"],
                in: root
            )
            try Self.writeNote(
                "untagged.md",
                id: "00000002",
                updated: "2026-11-02T00:00:00Z",
                title: "Invoice",
                body: ["Mentions #work in the body"],
                in: root
            )

            let tagOnly = await Self.search(["#work"], root: root)
            let tagAndWord = await Self.search(["#work", "invoice"], root: root)

            #expect(tagOnly.exitCode == 0)
            expectSameBytes(tagOnly.standardOutput, "00000001  2026-11-01 00:00  tagged\n")
            #expect(tagAndWord.exitCode == 0)
            expectSameBytes(
                tagAndWord.standardOutput,
                "00000001  2026-11-01 00:00  tagged\n    Call about the invoice\n"
            )
        }
    }

    // MARK: Ranking and lines

    @Test func titleMatchesComeFirstThenNewest() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "old-title.md",
                id: "00000001",
                updated: "2026-11-01T00:00:00Z",
                title: "Budget plan",
                in: root
            )
            try Self.writeNote(
                "new-body.md",
                id: "00000002",
                updated: "2026-11-03T00:00:00Z",
                title: "Notes",
                body: ["The budget is due"],
                in: root
            )
            try Self.writeNote(
                "newer-title.md",
                id: "00000003",
                updated: "2026-11-02T00:00:00Z",
                title: "Budget review",
                in: root
            )
            try Self.writeNote(
                "older-body.md",
                id: "00000004",
                updated: "2026-10-01T00:00:00Z",
                title: "Misc",
                body: ["budget"],
                in: root
            )

            let result = await Self.search(["budget"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                00000003  2026-11-02 00:00  newer-title
                    # Budget review
                00000001  2026-11-01 00:00  old-title
                    # Budget plan
                00000002  2026-11-03 00:00  new-body
                    The budget is due
                00000004  2026-10-01 00:00  older-body
                    budget

                """
            )
        }
    }

    @Test func matchingLineIsTrimmedAndIndented() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "a.md",
                id: "0000000a",
                updated: "2026-11-01T00:00:00Z",
                title: "A",
                body: ["first line", "  \t- [ ] call Café  \t"],
                in: root
            )

            let result = await Self.search(["cafe"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "0000000a  2026-11-01 00:00  a\n    - [ ] call Café\n")
        }
    }

    @Test func titleLineIsTheMatchingLineWhenTheTitleComesFromTheBody() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "a.md",
                id: "0000000a",
                updated: "2026-11-01T00:00:00Z",
                title: nil,
                body: ["  Groceries", "", "milk"],
                in: root
            )

            let result = await Self.search(["groceries"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "0000000a  2026-11-01 00:00  a\n    Groceries\n")
        }
    }

    @Test func titleOnlyMatchHasNoLine() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "groceries.md",
                id: "00000001",
                updated: "2026-11-02T00:00:00Z",
                title: nil,
                in: root
            )
            try writeNoteFile(
                "groceries-old.md",
                Data([0x23, 0x20, 0xFF, 0x0A]),
                in: root,
                modified: StoreFixtures.modified
            )

            let text = await Self.search(["groceries"], root: root)
            let json = await Self.search(["groceries", "--json"], root: root)

            #expect(text.exitCode == 0)
            expectSameBytes(
                text.standardOutput,
                """
                00000001  2026-11-02 00:00  groceries
                --------  2000-01-01 00:00  groceries-old

                """
            )
            expectSameBytes(text.standardError, "")
            let notes = try #require(try json.decodedStandardOutput() as? [[String: Any]])
            try #require(notes.count == 2)
            #expect(notes[0]["line"] is NSNull)
            #expect(notes[1]["line"] is NSNull)
        }
    }

    @Test func tagOnlyQueryHasNoLine() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "a.md",
                id: "0000000a",
                updated: "2026-11-01T00:00:00Z",
                tags: ["work"],
                title: "Work",
                body: ["#work"],
                in: root
            )

            let result = await Self.search(["#work"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "0000000a  2026-11-01 00:00  a\n")
        }
    }

    @Test func noMatchPrintsNothingOrAnEmptyArray() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: "0000000a", updated: "2026-11-01T00:00:00Z", title: "A", in: root)

            let text = await Self.search(["absent"], root: root)
            let json = await Self.search(["absent", "--json"], root: root)

            #expect(text.exitCode == 0)
            expectSameBytes(text.standardOutput, "")
            expectSameBytes(text.standardError, "")
            #expect(json.exitCode == 0)
            let notes = try #require(try json.decodedStandardOutput() as? [Any])
            #expect(notes.isEmpty)
        }
    }

    // MARK: Filters

    @Test(arguments: ["work", "work/"])
    func folderIncludesItsSubfolders(folder: String) async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("root.md", id: "00000001", updated: "2026-11-01T00:00:00Z", title: "Plan", in: root)
            try Self.writeNote("work/a.md", id: "00000002", updated: "2026-11-02T00:00:00Z", title: "Plan", in: root)
            try Self.writeNote(
                "work/clients/b.md",
                id: "00000003",
                updated: "2026-11-03T00:00:00Z",
                title: "Plan",
                in: root
            )
            try Self.writeNote(
                "workshop/c.md",
                id: "00000004",
                updated: "2026-11-04T00:00:00Z",
                title: "Plan",
                in: root
            )

            let result = await Self.search(["plan", "--folder", folder], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                00000003  2026-11-03 00:00  work/clients/b
                    # Plan
                00000002  2026-11-02 00:00  work/a
                    # Plan

                """
            )
        }
    }

    @Test(arguments: ["../x", "/abs"])
    func invalidFolderIsAnInvalidArgument(folder: String) async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: "0000000a", updated: "2026-11-01T00:00:00Z", title: "Plan", in: root)

            let text = await Self.search(["plan", "--folder", folder], root: root)
            let json = await Self.search(["plan", "--folder", folder, "--json"], root: root)

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            #expect(text.standardError.hasPrefix("error: '\(folder)' is not a valid path in the notes folder"))
            #expect(json.exitCode == 1)
            #expect(try json.errorCode() == "invalid_argument")
        }
    }
    @Test func tagOptionsCombineWithTagWords() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "both.md",
                id: "00000001",
                updated: "2026-11-01T00:00:00Z",
                tags: ["work", "urgent"],
                title: "Plan",
                in: root
            )
            try Self.writeNote(
                "work-only.md",
                id: "00000002",
                updated: "2026-11-02T00:00:00Z",
                tags: ["work"],
                title: "Plan",
                in: root
            )
            try Self.writeNote(
                "urgent-only.md",
                id: "00000003",
                updated: "2026-11-03T00:00:00Z",
                tags: ["urgent"],
                title: "Plan",
                in: root
            )

            let options = await Self.search(["plan", "--tag", "work", "--tag", "urgent"], root: root)
            let mixed = await Self.search(["plan", "#urgent", "--tag", "work"], root: root)

            #expect(options.exitCode == 0)
            expectSameBytes(options.standardOutput, "00000001  2026-11-01 00:00  both\n    # Plan\n")
            #expect(mixed.exitCode == 0)
            expectSameBytes(mixed.standardOutput, "00000001  2026-11-01 00:00  both\n    # Plan\n")
        }
    }

    @Test func invalidTagOptionIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.search(["plan", "--tag", "a b"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: 'a b' is not a valid tag: ' ' is not allowed; tags use letters, numbers, '_', '/' and '-'\n"
            )
        }
    }

    @Test func limitAppliesAfterRanking() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "newest-body.md",
                id: "00000001",
                updated: "2026-11-03T00:00:00Z",
                title: "Notes",
                body: ["budget"],
                in: root
            )
            try Self.writeNote(
                "old-title.md",
                id: "00000002",
                updated: "2026-11-01T00:00:00Z",
                title: "Budget",
                in: root
            )
            try Self.writeNote(
                "newer-title.md",
                id: "00000003",
                updated: "2026-11-02T00:00:00Z",
                title: "Budget",
                in: root
            )

            let result = await Self.search(["budget", "--limit", "2"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                00000003  2026-11-02 00:00  newer-title
                    # Budget
                00000002  2026-11-01 00:00  old-title
                    # Budget

                """
            )
        }
    }

    @Test func limitOfZeroIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.search(["plan", "--limit", "0"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "error: --limit must be a whole number of at least 1, not 0\n")
        }
    }

    @Test func missingRootIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let missing = root.appending(component: "missing", directoryHint: .isDirectory)

            let result = await CLITestHarness(root: root).run(
                "search",
                "plan",
                "--dir",
                missing.path(percentEncoded: false),
                "--json"
            )

            #expect(result.exitCode == 1)
            let code = try result.errorCode()
            #expect(code == "io_error")
        }
    }

    // MARK: JSON

    @Test func jsonIsAnArrayOfNoteObjectsWithTheLineAsWritten() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "work/meeting.md",
                id: "2c1d4a77",
                updated: "2026-11-22T14:20:45Z",
                tags: ["Work"],
                title: "Meeting",
                body: ["  budget review  "],
                in: root
            )
            try Self.writeNote(
                "budget.md",
                id: "00000001",
                updated: "2026-11-01T00:00:00Z",
                title: nil,
                in: root
            )

            let result = await Self.search(["budget", "--json"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let notes = try #require(try result.decodedStandardOutput() as? [[String: Any]])
            try #require(notes.count == 2)
            #expect(notes[0]["path"] as? String == "budget.md")
            #expect(notes[0]["line"] is NSNull)
            #expect(notes[1]["id"] as? String == Self.id("2c1d4a77"))
            #expect(notes[1]["shortId"] as? String == "2c1d4a77")
            #expect(notes[1]["path"] as? String == "work/meeting.md")
            #expect(notes[1]["folder"] as? String == "work")
            #expect(notes[1]["title"] as? String == "Meeting")
            #expect(notes[1]["tags"] as? [String] == ["Work"])
            #expect(notes[1]["created"] as? String == "2026-01-01T00:00:00Z")
            #expect(notes[1]["updated"] as? String == "2026-11-22T14:20:45Z")
            #expect(notes[1]["line"] as? String == "  budget review  ")
            #expect(
                Set(notes[1].keys) == [
                    "id", "shortId", "path", "folder", "title", "tags", "created", "updated", "downloaded", "pinned",
                    "line",
                ]
            )
        }
    }
}
