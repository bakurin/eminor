import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct OutputTests {
    private struct Streams {
        let standardOutput = TextSink()
        let standardError = TextSink()

        func output(isJSON: Bool, timeZone: TimeZone = .gmt) -> Output {
            var harness = CLITestHarness(root: URL(filePath: "/nonexistent"))
            harness.timeZone = timeZone
            let context = harness.makeContext(standardOutput: standardOutput, standardError: standardError)
            return Output(context: context, isJSON: isJSON)
        }
    }

    @Test func textGoesToStandardOutputAndWarningsToStandardError() {
        let streams = Streams()
        let output = streams.output(isJSON: false)

        output.write("body")
        output.writeLine("line")
        output.warn("fontSize has an invalid value")

        expectSameBytes(streams.standardOutput.text, "bodyline\n")
        expectSameBytes(streams.standardError.text, "warning: fontSize has an invalid value\n")
    }

    @Test func jsonIsPrettyPrintedWithSortedKeysUnescapedSlashesAndATrailingNewline() {
        let streams = Streams()

        streams.output(isJSON: true).writeJSON(
            .object([
                "path": .string("work/a.md"),
                "id": .null,
                "count": .integer(2),
                "tags": .array([.string("work/clients")]),
            ])
        )

        expectSameBytes(
            streams.standardOutput.text,
            """
            {
              "count" : 2,
              "id" : null,
              "path" : "work/a.md",
              "tags" : [
                "work/clients"
              ]
            }

            """
        )
        expectSameBytes(streams.standardError.text, "")
    }

    @Test func textErrorGoesToStandardError() {
        let streams = Streams()

        streams.output(isJSON: false).report(CLIError(code: .conflict, message: "a.md changed on disk"))

        expectSameBytes(streams.standardOutput.text, "")
        expectSameBytes(streams.standardError.text, "error: a.md changed on disk\n")
    }

    @Test func jsonErrorGoesToStandardOutput() throws {
        let streams = Streams()

        streams.output(isJSON: true).report(CLIError(code: .conflict, message: "a.md changed on disk"))

        #expect(
            try decoded(streams.standardOutput.text)
                == .object([
                    "error": .object([
                        "code": .string("conflict"),
                        "message": .string("a.md changed on disk"),
                    ])
                ])
        )
        expectSameBytes(streams.standardError.text, "")
    }

    @Test func ambiguousErrorListsCandidatesAsListLinesInText() async throws {
        try await withTemporaryRoot { root in
            let candidates = try await Self.candidates(in: root)
            let streams = Streams()
            var error = CLIError(code: .ambiguous, message: "'4a77' matches 2 notes")
            error.candidates = candidates

            streams.output(isJSON: false, timeZone: TimeZone(secondsFromGMT: 3600) ?? .gmt).report(error)

            expectSameBytes(streams.standardOutput.text, "")
            expectSameBytes(
                streams.standardError.text,
                """
                error: '4a77' matches 2 notes
                2c1d4a77  2026-11-22 15:20  inbox
                --------  2000-01-01 01:00  work/meeting-notes

                """
            )
        }
    }

    @Test func ambiguousErrorListsCandidatesAsNoteObjectsInJSON() async throws {
        try await withTemporaryRoot { root in
            let candidates = try await Self.candidates(in: root)
            let streams = Streams()
            var error = CLIError(code: .ambiguous, message: "'4a77' matches 2 notes")
            error.candidates = candidates

            streams.output(isJSON: true).report(error)

            #expect(
                try decoded(streams.standardOutput.text)
                    == .object([
                        "error": .object([
                            "code": .string("ambiguous"),
                            "message": .string("'4a77' matches 2 notes"),
                            "candidates": .array(candidates.map { NoteJSON(summary: $0).jsonValue }),
                        ])
                    ])
            )
            expectSameBytes(streams.standardError.text, "")
        }
    }

    @Test func partlyDoneRemovalListsTrashPathsOnStandardOutputBeforeTheError() throws {
        let streams = Streams()

        streams.output(isJSON: false).report(try Self.removalError())

        expectSameBytes(streams.standardOutput.text, ".trash/a.md\n.trash/work/b-2.md\n")
        expectSameBytes(streams.standardError.text, "error: could not move c.md\n")
    }

    @Test func partlyDoneRemovalListsTrashedNotesInsideTheJSONError() throws {
        let streams = Streams()

        streams.output(isJSON: true).report(try Self.removalError())

        #expect(
            try decoded(streams.standardOutput.text)
                == .object([
                    "error": .object([
                        "code": .string("io_error"),
                        "message": .string("could not move c.md"),
                        "trashed": .array([
                            .object(["path": .string("a.md"), "trashPath": .string(".trash/a.md")]),
                            .object(["path": .string("work/b.md"), "trashPath": .string(".trash/work/b-2.md")]),
                        ]),
                    ])
                ])
        )
        expectSameBytes(streams.standardError.text, "")
    }

    @Test func openFailureListsTheNewNoteInsideTheJSONError() async throws {
        try await withTemporaryRoot { root in
            let summary = try #require(try await Self.candidates(in: root).first)
            let streams = Streams()
            var error = CLIError(code: .notFound, message: "created note but could not open it")
            error.note = NoteJSON(summary: summary)

            streams.output(isJSON: true).report(error)

            #expect(
                try decoded(streams.standardOutput.text)
                    == .object([
                        "error": .object([
                            "code": .string("not_found"),
                            "message": .string("created note but could not open it"),
                            "note": NoteJSON(summary: summary).jsonValue,
                        ])
                    ])
            )
        }
    }

    private static func removalError() throws -> CLIError {
        var error = CLIError(code: .ioError, message: "could not move c.md")
        error.trashed = [
            TrashedNote(path: try NotePath("a.md"), trashPath: ".trash/a.md"),
            TrashedNote(path: try NotePath("work/b.md"), trashPath: ".trash/work/b-2.md"),
        ]
        return error
    }

    private static func candidates(in root: URL) async throws -> [NoteSummary] {
        try writeNoteFile(
            "inbox.md",
            "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\nupdated: 2026-11-22T14:20:45Z\n---\nInbox\n",
            in: root,
            modified: StoreFixtures.modified
        )
        try writeNoteFile("work/meeting-notes.md", "# Meeting notes\n", in: root, modified: StoreFixtures.modified)
        let summaries = try await StoreFixtures.summaries(in: root)
        return [try #require(summaries["inbox.md"]), try #require(summaries["work/meeting-notes.md"])]
    }

    private func decoded(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }
}
