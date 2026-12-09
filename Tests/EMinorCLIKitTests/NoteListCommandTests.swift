import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteListCommandTests {
    private static func id(_ suffix: String) -> String {
        "0193a2b4-7c1e-7d3a-9f00-3b5e\(suffix)"
    }

    private static func writeNote(
        _ path: String,
        id: String? = nil,
        updated: String,
        tags: [String] = [],
        title: String = "Title",
        isPinned: Bool = false,
        in root: URL
    ) throws {
        var frontmatter = ["---"]
        if let id {
            frontmatter.append("id: \(id)")
        }
        frontmatter.append("created: 2026-01-01T00:00:00Z")
        frontmatter.append("updated: \(updated)")
        if !tags.isEmpty {
            frontmatter.append("tags: [\(tags.joined(separator: ", "))]")
        }
        if isPinned {
            frontmatter.append("pinned: true")
        }
        frontmatter.append("---")
        let text = (frontmatter + ["# \(title)", ""]).joined(separator: "\n")
        try writeNoteFile(path, text, in: root, modified: StoreFixtures.modified)
    }

    private static func listNote(_ arguments: [String], root: URL) async -> CLIRunResult {
        await CLITestHarness(root: root).run(
            arguments: ["note", "list"] + arguments + ["--dir", root.path(percentEncoded: false)]
        )
    }

    // MARK: Notes root and config

    @Test func invalidConfigFileDoesNotBlockListingWithDir() async throws {
        try await withTemporaryRoot { root in
            let harness = CLITestHarness(root: root)
            let configURL = ConfigStore(homeDirectory: harness.homeDirectory).fileURL
            try FileManager.default.createDirectory(
                at: configURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data("{".utf8).write(to: configURL)
            let notes = root.appending(component: "notes", directoryHint: .isDirectory)
            try Self.writeNote("a.md", id: Self.id("0000000a"), updated: "2026-11-22T14:20:45Z", in: notes)

            let result = await harness.run("note", "list", "--dir", notes.path(percentEncoded: false))

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "0000000a  2026-11-22 14:20  a\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func configWarningGoesToStandardErrorAndTheListStillPrints() async throws {
        try await withTemporaryRoot { root in
            let harness = CLITestHarness(root: root)
            let notes = root.appending(component: "notes", directoryHint: .isDirectory)
            try Self.writeNote("a.md", id: Self.id("0000000a"), updated: "2026-11-22T14:20:45Z", in: notes)
            let configURL = ConfigStore(homeDirectory: harness.homeDirectory).fileURL
            try FileManager.default.createDirectory(
                at: configURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let config = #"{"notesDir": "\#(notes.path(percentEncoded: false))", "fontSize": 100}"#
            try Data(config.utf8).write(to: configURL)

            let result = await harness.run("note", "list")

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "0000000a  2026-11-22 14:20  a\n")
            expectSameBytes(
                result.standardError,
                "warning: the config file has an invalid fontSize, so its default is used; "
                    + Settings.rules(of: .fontSize) + "\n"
            )
        }
    }

    // MARK: Listing

    @Test func listsNewestFirstThenByPath() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("c.md", id: Self.id("0000000c"), updated: "2026-11-20T10:00:00Z", in: root)
            try Self.writeNote("a.md", id: Self.id("0000000a"), updated: "2026-11-20T10:00:00Z", in: root)
            try Self.writeNote("work/b.md", id: Self.id("0000000b"), updated: "2026-11-22T14:20:45Z", in: root)

            let result = await Self.listNote([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                0000000b  2026-11-22 14:20  work/b
                0000000a  2026-11-20 10:00  a
                0000000c  2026-11-20 10:00  c

                """
            )
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func folderIncludesItsSubfoldersOnly() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("root.md", id: Self.id("00000001"), updated: "2026-11-01T00:00:00Z", in: root)
            try Self.writeNote("work/a.md", id: Self.id("00000002"), updated: "2026-11-02T00:00:00Z", in: root)
            try Self.writeNote(
                "work/clients/b.md",
                id: Self.id("00000003"),
                updated: "2026-11-03T00:00:00Z",
                in: root
            )
            try Self.writeNote("workshop/c.md", id: Self.id("00000004"), updated: "2026-11-04T00:00:00Z", in: root)

            let result = await Self.listNote(["--folder", "work"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                00000003  2026-11-03 00:00  work/clients/b
                00000002  2026-11-02 00:00  work/a

                """
            )
        }
    }

    @Test func folderWithATrailingSlashIsTheFolder() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("root.md", id: Self.id("00000001"), updated: "2026-11-01T00:00:00Z", in: root)
            try Self.writeNote("work/a.md", id: Self.id("00000002"), updated: "2026-11-02T00:00:00Z", in: root)

            let result = await Self.listNote(["--folder", "work/"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "00000002  2026-11-02 00:00  work/a\n")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test(arguments: ["../x", "/abs", "/"])
    func invalidFolderIsAnInvalidArgument(folder: String) async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: Self.id("0000000a"), updated: "2026-11-20T10:00:00Z", in: root)

            let text = await Self.listNote(["--folder", folder], root: root)
            let json = await Self.listNote(["--folder", folder, "--json"], root: root)

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            #expect(text.standardError.hasPrefix("error: '\(folder)' is not a valid path in the notes folder"))
            #expect(json.exitCode == 1)
            #expect(try json.errorCode() == "invalid_argument")
        }
    }

    @Test func folderThatIsASymbolicLinkIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("work/a.md", id: Self.id("00000002"), updated: "2026-11-02T00:00:00Z", in: root)
            try FileManager.default.createSymbolicLink(
                at: root.appending(component: "link"),
                withDestinationURL: root.appending(component: "work")
            )

            let result = await Self.listNote(["--folder", "link"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            #expect(result.standardError.hasSuffix("that does not go through a symbolic link\n"))
        }
    }

    @Test func folderThatDoesNotExistListsNothing() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: Self.id("0000000a"), updated: "2026-11-20T10:00:00Z", in: root)

            let result = await Self.listNote(["--folder", "missing"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(result.standardError, "")
        }
    }

    @Test func repeatedTagsMustAllMatchAndIncludeNestedTags() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "nested.md",
                id: Self.id("00000001"),
                updated: "2026-11-01T00:00:00Z",
                tags: ["work/clients", "urgent"],
                in: root
            )
            try Self.writeNote(
                "case.md",
                id: Self.id("00000002"),
                updated: "2026-11-02T00:00:00Z",
                tags: ["Work", "URGENT"],
                in: root
            )
            try Self.writeNote(
                "one-tag.md",
                id: Self.id("00000003"),
                updated: "2026-11-03T00:00:00Z",
                tags: ["work"],
                in: root
            )
            try Self.writeNote(
                "prefix.md",
                id: Self.id("00000004"),
                updated: "2026-11-04T00:00:00Z",
                tags: ["workshop", "urgent"],
                in: root
            )

            let result = await Self.listNote(["--tag", "work", "--tag", "urgent"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                00000002  2026-11-02 00:00  case
                00000001  2026-11-01 00:00  nested

                """
            )
        }
    }

    @Test func invalidTagIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let result = await Self.listNote(["--tag", "a b"], root: root)

            #expect(result.exitCode == 1)
            expectSameBytes(result.standardOutput, "")
            expectSameBytes(
                result.standardError,
                "error: 'a b' is not a valid tag: ' ' is not allowed; tags use letters, numbers, '_', '/' and '-'\n"
            )
        }
    }

    @Test func limitKeepsTheNewestNotes() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: Self.id("0000000a"), updated: "2026-11-01T00:00:00Z", in: root)
            try Self.writeNote("b.md", id: Self.id("0000000b"), updated: "2026-11-02T00:00:00Z", in: root)
            try Self.writeNote("c.md", id: Self.id("0000000c"), updated: "2026-11-03T00:00:00Z", in: root)

            let result = await Self.listNote(["--limit", "2"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(
                result.standardOutput,
                """
                0000000c  2026-11-03 00:00  c
                0000000b  2026-11-02 00:00  b

                """
            )
        }
    }

    @Test func limitOfZeroIsAnInvalidArgument() async throws {
        try await withTemporaryRoot { root in
            let text = await Self.listNote(["--limit", "0"], root: root)
            let json = await Self.listNote(["--limit", "0", "--json"], root: root)

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            expectSameBytes(text.standardError, "error: --limit must be a whole number of at least 1, not 0\n")
            #expect(json.exitCode == 1)
            let code = try json.errorCode()
            #expect(code == "invalid_argument")
            expectSameBytes(json.standardError, "")
        }
    }

    @Test func noteWithoutAnIDShowsDashes() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("inbox.md", updated: "2026-11-21T09:02:00Z", in: root)

            let result = await Self.listNote([], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardOutput, "--------  2026-11-21 09:02  inbox\n")
        }
    }

    @Test func listLinesUseTheContextTimeZone() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: Self.id("0000000a"), updated: "2026-11-22T23:30:00Z", in: root)
            var harness = CLITestHarness(root: root)
            harness.timeZone = try #require(TimeZone(secondsFromGMT: 3600))

            let result = await harness.run("note", "list", "--dir", root.path(percentEncoded: false))

            expectSameBytes(result.standardOutput, "0000000a  2026-11-23 00:30  a\n")
        }
    }

    @Test func jsonIsAnArrayOfNoteObjects() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "work/meeting-notes.md",
                id: Self.id("2c1d4a77"),
                updated: "2026-11-22T14:20:45Z",
                tags: ["Work", "meeting"],
                title: "Meeting notes",
                in: root
            )
            try Self.writeNote("inbox.md", updated: "2026-11-21T09:02:00Z", title: "Inbox", in: root)

            let result = await Self.listNote(["--json"], root: root)

            #expect(result.exitCode == 0)
            expectSameBytes(result.standardError, "")
            let notes = try #require(try result.decodedStandardOutput() as? [[String: Any]])
            try #require(notes.count == 2)
            #expect(notes[0]["id"] as? String == Self.id("2c1d4a77"))
            #expect(notes[0]["shortId"] as? String == "2c1d4a77")
            #expect(notes[0]["path"] as? String == "work/meeting-notes.md")
            #expect(notes[0]["folder"] as? String == "work")
            #expect(notes[0]["title"] as? String == "Meeting notes")
            #expect(notes[0]["tags"] as? [String] == ["Work", "meeting"])
            #expect(notes[0]["created"] as? String == "2026-01-01T00:00:00Z")
            #expect(notes[0]["updated"] as? String == "2026-11-22T14:20:45Z")
            #expect(notes[1]["id"] is NSNull)
            #expect(notes[1]["shortId"] is NSNull)
            #expect(notes[1]["path"] as? String == "inbox.md")
            #expect(notes[1]["folder"] as? String == "")
        }
    }

    @Test func emptyFolderPrintsNothingOrAnEmptyArray() async throws {
        try await withTemporaryRoot { root in
            let text = await Self.listNote([], root: root)
            let json = await Self.listNote(["--json"], root: root)

            #expect(text.exitCode == 0)
            expectSameBytes(text.standardOutput, "")
            expectSameBytes(text.standardError, "")
            #expect(json.exitCode == 0)
            let notes = try #require(try json.decodedStandardOutput() as? [Any])
            #expect(notes.isEmpty)
        }
    }

    @Test func plainListKeepsRecencyOrderWhateverIsPinned() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "old.md",
                id: Self.id("00000001"),
                updated: "2026-01-01T00:00:00Z",
                isPinned: true,
                in: root
            )
            try Self.writeNote("new.md", id: Self.id("00000002"), updated: "2026-11-01T00:00:00Z", in: root)

            let result = await Self.listNote([], root: root)

            expectSameBytes(
                result.standardOutput,
                "00000002  2026-11-01 00:00  new\n00000001  2026-01-01 00:00  old\n"
            )
        }
    }

    @Test func pinnedListsOnlyPinnedNotesByRecency() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "a.md",
                id: Self.id("00000001"),
                updated: "2026-01-01T00:00:00Z",
                isPinned: true,
                in: root
            )
            try Self.writeNote(
                "b.md",
                id: Self.id("00000002"),
                updated: "2026-11-01T00:00:00Z",
                isPinned: true,
                in: root
            )
            try Self.writeNote("c.md", id: Self.id("00000003"), updated: "2026-12-01T00:00:00Z", in: root)

            let text = await Self.listNote(["--pinned"], root: root)
            let json = await Self.listNote(["--pinned", "--json"], root: root)

            expectSameBytes(
                text.standardOutput,
                "00000002  2026-11-01 00:00  b\n00000001  2026-01-01 00:00  a\n"
            )
            let notes = try #require(try json.decodedStandardOutput() as? [[String: Any]])
            #expect(notes.map { $0["path"] as? String } == ["b.md", "a.md"])
            #expect(notes.allSatisfy { $0["pinned"] as? Bool == true })
        }
    }

    @Test func pinnedCombinesWithFolderTagAndLimit() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote(
                "work/a.md",
                id: Self.id("00000001"),
                updated: "2026-01-01T00:00:00Z",
                tags: ["x"],
                isPinned: true,
                in: root
            )
            try Self.writeNote(
                "work/b.md",
                id: Self.id("00000002"),
                updated: "2026-02-01T00:00:00Z",
                tags: ["x"],
                isPinned: true,
                in: root
            )
            try Self.writeNote(
                "work/c.md",
                id: Self.id("00000003"),
                updated: "2026-03-01T00:00:00Z",
                tags: ["x"],
                in: root
            )
            try Self.writeNote(
                "other/d.md",
                id: Self.id("00000004"),
                updated: "2026-04-01T00:00:00Z",
                tags: ["x"],
                isPinned: true,
                in: root
            )
            try Self.writeNote(
                "work/e.md",
                id: Self.id("00000005"),
                updated: "2026-05-01T00:00:00Z",
                isPinned: true,
                in: root
            )

            let result = await Self.listNote(
                ["--pinned", "--folder", "work", "--tag", "x", "--limit", "1", "--json"],
                root: root
            )

            let notes = try #require(try result.decodedStandardOutput() as? [[String: Any]])
            #expect(notes.map { $0["path"] as? String } == ["work/b.md"])
        }
    }

    @Test func pinnedWithNothingPinnedPrintsNothingOrAnEmptyArray() async throws {
        try await withTemporaryRoot { root in
            try Self.writeNote("a.md", id: Self.id("00000001"), updated: "2026-01-01T00:00:00Z", in: root)

            let text = await Self.listNote(["--pinned"], root: root)
            let json = await Self.listNote(["--pinned", "--json"], root: root)

            expectSameBytes(text.standardOutput, "")
            let notes = try #require(try json.decodedStandardOutput() as? [Any])
            #expect(notes.isEmpty)
        }
    }

    @Test func missingRootIsAnIOError() async throws {
        try await withTemporaryRoot { root in
            let missing = root.appending(component: "missing", directoryHint: .isDirectory)
            let harness = CLITestHarness(root: root)

            let text = await harness.run("note", "list", "--dir", missing.path(percentEncoded: false))
            let json = await harness.run("note", "list", "--dir", missing.path(percentEncoded: false), "--json")

            #expect(text.exitCode == 1)
            expectSameBytes(text.standardOutput, "")
            #expect(text.standardError.hasPrefix("error: "))
            #expect(json.exitCode == 1)
            let code = try json.errorCode()
            #expect(code == "io_error")
        }
    }
}
