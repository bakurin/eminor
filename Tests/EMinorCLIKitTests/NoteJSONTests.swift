import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct NoteJSONTests {
    private static let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"

    @Test func noteWithAnIDHasEffectiveDatesInUTC() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "work/meeting-notes.md",
                """
                ---
                id: \(Self.id)
                created: 2026-11-22T15:03:11+01:00
                updated: 2026-11-22T14:20:45Z
                tags: [Work, meeting/weekly]
                ---
                # Meeting notes

                """,
                in: root,
                modified: StoreFixtures.modified
            )
            let summary = try #require(try await StoreFixtures.summaries(in: root)["work/meeting-notes.md"])

            #expect(
                NoteJSON(summary: summary).object == [
                    "id": .string(Self.id),
                    "shortId": .string("2c1d4a77"),
                    "path": .string("work/meeting-notes.md"),
                    "folder": .string("work"),
                    "title": .string("Meeting notes"),
                    "tags": .array([.string("Work"), .string("meeting/weekly")]),
                    "created": .string("2026-11-22T14:03:11Z"),
                    "updated": .string("2026-11-22T14:20:45Z"),
                ]
            )
        }
    }

    @Test func noteWithoutAnIDInTheRootHasNullIDsAndAnEmptyFolder() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("inbox.md", "Buy milk\n", in: root, modified: StoreFixtures.modified)
            let summary = try #require(try await StoreFixtures.summaries(in: root)["inbox.md"])

            #expect(
                NoteJSON(summary: summary).object == [
                    "id": .null,
                    "shortId": .null,
                    "path": .string("inbox.md"),
                    "folder": .string(""),
                    "title": .string("Buy milk"),
                    "tags": .array([]),
                    "created": .string("2000-01-01T00:00:00Z"),
                    "updated": .string("2000-01-01T00:00:00Z"),
                ]
            )
        }
    }

    @Test func duplicateIDNoteHasNullIDs() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "a.md",
                "---\nid: \(Self.id)\ncreated: 2026-01-01T00:00:00Z\n---\nA\n",
                in: root,
                modified: StoreFixtures.modified
            )
            try writeNoteFile(
                "b.md",
                "---\nid: \(Self.id)\ncreated: 2026-02-01T00:00:00Z\n---\nB\n",
                in: root,
                modified: StoreFixtures.modified
            )
            let summaries = try await StoreFixtures.summaries(in: root)
            let owner = NoteJSON(summary: try #require(summaries["a.md"])).object
            let duplicate = NoteJSON(summary: try #require(summaries["b.md"])).object

            #expect(owner["id"] == .string(Self.id))
            #expect(duplicate["id"] == .null)
            #expect(duplicate["shortId"] == .null)
        }
    }

    @Test func writtenDocumentGivesItsFrontmatterValues() throws {
        let document = NoteDocument(
            text: """
                ---
                id: \(Self.id)
                created: 2026-11-22T15:03:11+01:00
                updated: 2026-11-22T14:20:45Z
                tags: [Work]
                ---
                Plan

                """
        )

        #expect(
            NoteJSON(path: try NotePath("work/plan.md"), document: document).object == [
                "id": .string(Self.id),
                "shortId": .string("2c1d4a77"),
                "path": .string("work/plan.md"),
                "folder": .string("work"),
                "title": .string("Plan"),
                "tags": .array([.string("Work")]),
                "created": .string("2026-11-22T14:03:11Z"),
                "updated": .string("2026-11-22T14:20:45Z"),
            ]
        )
    }

    @Test func writtenDocumentWithoutFrontmatterHasNullsAndTheFilenameAsTitle() throws {
        #expect(
            NoteJSON(path: try NotePath("empty.md"), document: NoteDocument(text: "")).object == [
                "id": .null,
                "shortId": .null,
                "path": .string("empty.md"),
                "folder": .string(""),
                "title": .string("empty"),
                "tags": .array([]),
                "created": .null,
                "updated": .null,
            ]
        )
    }
}
