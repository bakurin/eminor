import EMinorCore
import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCLIKit

struct ListLineTests {
    @Test func noteWithAnIDShowsShortIDLocalUpdatedAndPathWithoutExtension() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile(
                "work/meeting-notes.md",
                "---\nid: 0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77\nupdated: 2026-11-22T14:20:45Z\n---\n# Title\n",
                in: root,
                modified: StoreFixtures.modified
            )
            let summary = try #require(try await StoreFixtures.summaries(in: root)["work/meeting-notes.md"])
            let timeZone = try #require(TimeZone(secondsFromGMT: 3600))

            expectSameBytes(
                ListLine.format(summary, timeZone: timeZone),
                "2c1d4a77  2026-11-22 15:20  work/meeting-notes"
            )
        }
    }

    @Test func noteWithoutAnIDInTheRootShowsDashes() async throws {
        try await withTemporaryRoot { root in
            try writeNoteFile("Inbox.MD", "Buy milk\n", in: root, modified: StoreFixtures.modified)
            let summary = try #require(try await StoreFixtures.summaries(in: root)["Inbox.MD"])

            expectSameBytes(ListLine.format(summary, timeZone: .gmt), "--------  2000-01-01 00:00  Inbox")
        }
    }
}
