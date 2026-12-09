import Foundation
import Testing

@testable import EMinorCore

struct NoteMetadataTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"

    @Test func tagsCompareCaseInsensitively() throws {
        let id = NoteID(Self.idText)
        let date = Date(timeIntervalSince1970: 1_795_356_191)
        let lower = NoteMetadata(
            id: id,
            created: date,
            updated: date,
            tags: [try EMinorCore.Tag("work")],
            isPinned: false
        )
        let upper = NoteMetadata(
            id: id,
            created: date,
            updated: date,
            tags: [try EMinorCore.Tag("Work")],
            isPinned: false
        )
        #expect(lower == upper)
    }

    @Test func differentValuesAreNotEqual() throws {
        let date = Date(timeIntervalSince1970: 1_795_356_191)
        let base = NoteMetadata(id: nil, created: date, updated: nil, tags: [], isPinned: false)
        #expect(base != NoteMetadata(id: nil, created: nil, updated: nil, tags: [], isPinned: false))
        #expect(base != NoteMetadata(id: nil, created: date, updated: date, tags: [], isPinned: false))
        #expect(
            base != NoteMetadata(id: nil, created: date, updated: nil, tags: [try EMinorCore.Tag("a")], isPinned: false)
        )
        #expect(base != NoteMetadata(id: NoteID(Self.idText), created: date, updated: nil, tags: [], isPinned: false))
        #expect(NoteMetadata.empty == NoteMetadata(id: nil, created: nil, updated: nil, tags: [], isPinned: false))
    }

    @Test func pinnedStateMatters() {
        #expect(NoteMetadata(id: nil, created: nil, updated: nil, tags: [], isPinned: true) != NoteMetadata.empty)
        #expect(!NoteMetadata.empty.isPinned)
    }

    @Test func tagOrderMatters() throws {
        let tags = try ["a", "b"].map { try EMinorCore.Tag($0) }
        let forward = NoteMetadata(id: nil, created: nil, updated: nil, tags: tags, isPinned: false)
        let reversed = NoteMetadata(id: nil, created: nil, updated: nil, tags: tags.reversed(), isPinned: false)
        #expect(forward != reversed)
    }
}
