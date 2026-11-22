import Foundation
import Testing

@testable import EMinorCore

struct NoteIndexTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let otherIDText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a78"
    private static let earlier = Date(timeIntervalSince1970: 1_700_000_000)
    private static let later = Date(timeIntervalSince1970: 1_700_086_400)
    private static let modified = Date(timeIntervalSince1970: 1_750_000_000)

    // MARK: First scan

    @Test func earliestEffectiveCreatedOwnsTheID() throws {
        var index = NoteIndex()

        index.replaceAll(with: [
            try summary("a.md", created: "2024-05-01T00:00:00Z"),
            try summary("b.md", created: "2023-05-01T00:00:00Z"),
        ])

        try expectOwner("b.md", in: index)
        try expectNonOwner("a.md", in: index)
    }

    @Test func equalCreatedFallsBackToTheEarliestBirthTime() throws {
        var index = NoteIndex()

        index.replaceAll(with: [
            try summary("a.md", created: "2024-05-01T00:00:00Z", birth: Self.later),
            try summary("z.md", created: "2024-05-01T00:00:00Z", birth: Self.earlier),
        ])

        try expectOwner("z.md", in: index)
        try expectNonOwner("a.md", in: index)
    }

    @Test func aFileWithoutBirthTimeSortsAfterOneWithABirthTime() throws {
        var index = NoteIndex()

        index.replaceAll(with: [
            try summary("a.md", created: "2024-05-01T00:00:00Z", birth: nil),
            try summary("z.md", created: "2024-05-01T00:00:00Z", birth: Self.later),
        ])

        try expectOwner("z.md", in: index)
        try expectNonOwner("a.md", in: index)
    }

    @Test(arguments: [Self.earlier, nil])
    func allElseEqualTheLowerPathWins(birth: Date?) throws {
        var index = NoteIndex()

        index.replaceAll(with: [
            try summary("work/b.md", created: "2024-05-01T00:00:00Z", birth: birth),
            try summary("b.md", created: "2024-05-01T00:00:00Z", birth: birth),
            try summary("work/a.md", created: "2024-05-01T00:00:00Z", birth: birth),
        ])

        try expectOwner("b.md", in: index)
        try expectNonOwner("work/a.md", in: index)
        try expectNonOwner("work/b.md", in: index)
    }

    // `String` ordering would pick "caff.md": it compares the composed é, which sorts after f, while the decomposed
    // spelling's bytes sort before it
    @Test(arguments: [false, true])
    func aPathTieIsBrokenByUTF8Bytes(isReversed: Bool) throws {
        var index = NoteIndex()
        let summaries = [
            try summary("caff.md", created: "2024-05-01T00:00:00Z"),
            try summary("cafe\u{301}.md", created: "2024-05-01T00:00:00Z"),
        ]

        index.replaceAll(with: isReversed ? summaries.reversed() : summaries)

        try expectOwner("cafe\u{301}.md", in: index)
        try expectNonOwner("caff.md", in: index)
    }

    @Test func aFinderCopyLeavesTheIDWithTheOriginal() throws {
        var index = NoteIndex()

        // The copy keeps the frontmatter and the modification time; only its birth time is later
        index.replaceAll(with: [
            try summary("acme.md", created: "2024-05-01T00:00:00Z", birth: Self.earlier),
            try summary("acme copy.md", created: "2024-05-01T00:00:00Z", birth: Self.modified + 60),
        ])

        try expectOwner("acme.md", in: index)
        try expectNonOwner("acme copy.md", in: index)
    }

    @Test func notesWithoutIDOrWithDistinctIDsAreNotDuplicates() throws {
        var index = NoteIndex()

        index.replaceAll(with: [
            try summary("a.md", id: Self.idText),
            try summary("b.md", id: Self.otherIDText),
            try summary("plain.md", id: nil),
        ])

        try expectOwner("a.md", in: index)
        try expectOwner("b.md", id: Self.otherIDText, in: index)
        let plain = try #require(index.summary(at: try NotePath("plain.md")))
        #expect(plain.id == nil)
        #expect(!plain.isDuplicateID)
    }

    // MARK: Session rules

    @Test func aLaterScanKeepsTheIndexedOwner() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("b.md", created: "2024-05-01T00:00:00Z")])

        index.replaceAll(with: [
            try summary("a.md", created: "2023-05-01T00:00:00Z"),
            try summary("b.md", created: "2024-05-01T00:00:00Z"),
        ])

        try expectOwner("b.md", in: index)
        try expectNonOwner("a.md", in: index)
    }

    @Test func upsertingACopyLeavesTheOwnerUnchanged() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("b.md", created: "2024-05-01T00:00:00Z")])

        index.upsert(try summary("a.md", created: "2023-05-01T00:00:00Z"))

        try expectOwner("b.md", in: index)
        try expectNonOwner("a.md", in: index)
    }

    @Test func upsertingTheOwnerKeepsItsID() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("b.md", created: "2024-05-01T00:00:00Z")])
        index.upsert(try summary("a.md", created: "2023-05-01T00:00:00Z"))

        index.upsert(try summary("b.md", created: "2025-05-01T00:00:00Z"))

        try expectOwner("b.md", in: index)
        try expectNonOwner("a.md", in: index)
    }

    @Test func movingTheOwnerKeepsOwnership() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("b.md", created: "2024-05-01T00:00:00Z")])
        index.upsert(try summary("a.md", created: "2023-05-01T00:00:00Z"))

        index.move(from: try NotePath("b.md"), to: try summary("work/z.md", created: "2024-05-01T00:00:00Z"))

        try expectOwner("work/z.md", in: index)
        try expectNonOwner("a.md", in: index)
        #expect(index.summary(at: try NotePath("b.md")) == nil)
    }

    @Test func movingACopyLeavesTheOwnerUnchanged() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("b.md", created: "2024-05-01T00:00:00Z")])
        index.upsert(try summary("c.md", created: "2023-05-01T00:00:00Z"))

        index.move(from: try NotePath("c.md"), to: try summary("a.md", created: "2023-05-01T00:00:00Z"))

        try expectOwner("b.md", in: index)
        try expectNonOwner("a.md", in: index)
    }

    // MARK: Re-election

    @Test func removingTheOwnerHandsTheIDToTheBestRemainingCopy() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md", created: "2023-05-01T00:00:00Z")])
        index.upsert(try summary("b.md", created: "2025-05-01T00:00:00Z"))
        index.upsert(try summary("c.md", created: "2024-05-01T00:00:00Z"))

        index.remove(try NotePath("a.md"))

        #expect(index.summary(at: try NotePath("a.md")) == nil)
        try expectOwner("c.md", in: index)
        try expectNonOwner("b.md", in: index)
    }

    @Test func removingTheLastCarrierLeavesTheIDUnowned() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md")])

        index.remove(try NotePath("a.md"))

        #expect(index.path(for: try #require(NoteID(Self.idText))) == nil)
        #expect(index.summaries().isEmpty)
    }

    @Test func removingAnUnindexedPathChangesNothing() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md")])

        index.remove(try NotePath("b.md"))

        try expectOwner("a.md", in: index)
        #expect(index.summaries().count == 1)
    }

    @Test func aScanThatDropsTheOwnerReElectsAmongTheRemainingCopies() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md", created: "2023-05-01T00:00:00Z")])
        index.upsert(try summary("b.md", created: "2025-05-01T00:00:00Z"))
        index.upsert(try summary("c.md", created: "2024-05-01T00:00:00Z"))

        index.replaceAll(with: [
            try summary("b.md", created: "2025-05-01T00:00:00Z"),
            try summary("c.md", created: "2024-05-01T00:00:00Z"),
        ])

        try expectOwner("c.md", in: index)
        try expectNonOwner("b.md", in: index)
    }

    @Test func aScanThatDropsEveryCarrierLeavesTheIDUnowned() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md"), try summary("b.md", id: Self.otherIDText)])

        index.replaceAll(with: [try summary("c.md", id: nil)])

        #expect(index.path(for: try #require(NoteID(Self.idText))) == nil)
        #expect(index.path(for: try #require(NoteID(Self.otherIDText))) == nil)
        #expect(index.summaries().map(\.path) == [try NotePath("c.md")])
    }

    @Test func movingOntoAnIndexedPathReElectsTheIDItReplaces() throws {
        var index = NoteIndex()
        index.replaceAll(with: [
            try summary("a.md", created: "2023-05-01T00:00:00Z"),
            try summary("b.md", id: Self.otherIDText, created: "2023-05-01T00:00:00Z"),
            try summary("c.md", id: Self.otherIDText, created: "2024-05-01T00:00:00Z"),
        ])

        index.move(from: try NotePath("a.md"), to: try summary("b.md", created: "2023-05-01T00:00:00Z"))

        try expectOwner("b.md", in: index)
        try expectOwner("c.md", id: Self.otherIDText, in: index)
        #expect(index.summaries().map(\.path) == [try NotePath("b.md"), try NotePath("c.md")])
    }

    @Test func anOwnerWhoseIDChangedExternallyHandsItOver() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md", created: "2023-05-01T00:00:00Z")])
        index.upsert(try summary("b.md", created: "2025-05-01T00:00:00Z"))
        index.upsert(try summary("c.md", created: "2024-05-01T00:00:00Z"))

        index.upsert(try summary("a.md", id: Self.otherIDText, created: "2023-05-01T00:00:00Z"))

        try expectOwner("c.md", in: index)
        try expectNonOwner("b.md", in: index)
        try expectOwner("a.md", id: Self.otherIDText, in: index)
    }

    @Test func anOwnerWhoseFrontmatterBecameInvalidHandsTheIDOver() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md", created: "2023-05-01T00:00:00Z")])
        index.upsert(try summary("b.md", created: "2025-05-01T00:00:00Z"))

        let invalid = Data("---\nid: \(Self.idText)\ntags: [a, b\n---\n\nbody\n".utf8)
        index.upsert(
            NoteSummary(
                path: try NotePath("a.md"),
                data: invalid,
                attributes: FileAttributes(modified: Self.modified, birth: nil, identity: nil)
            )
        )

        try expectOwner("b.md", in: index)
        let owner = try #require(index.summary(at: try NotePath("a.md")))
        #expect(owner.isFrontmatterInvalid)
        #expect(owner.id == nil)
        #expect(!owner.isDuplicateID)
    }

    @Test(arguments: [true, false])
    func anExternalRenameKeepsTheIDInEitherRefreshOrder(isNewPathFirst: Bool) throws {
        var index = NoteIndex()
        index.replaceAll(with: [
            try summary("acme.md", created: "2024-05-01T00:00:00Z"),
            try summary("other.md", id: Self.otherIDText),
        ])
        let renamed = try summary("clients/acme-corp.md", created: "2024-05-01T00:00:00Z")

        if isNewPathFirst {
            index.upsert(renamed)
            index.remove(try NotePath("acme.md"))
        } else {
            index.remove(try NotePath("acme.md"))
            index.upsert(renamed)
        }

        try expectOwner("clients/acme-corp.md", in: index)
        #expect(index.summaries().map(\.path) == [try NotePath("clients/acme-corp.md"), try NotePath("other.md")])
    }

    // MARK: Lookups

    @Test func lookupsOfUnknownPathsAndIDsReturnNil() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("a.md")])

        #expect(index.summary(at: try NotePath("b.md")) == nil)
        #expect(index.path(for: try #require(NoteID(Self.otherIDText))) == nil)
    }

    @Test func summariesAreSortedByPathBytes() throws {
        var index = NoteIndex()

        index.replaceAll(with: [
            try summary("work/x.md", id: nil),
            try summary("a.md", id: Self.otherIDText),
            try summary("B.md", id: nil),
            try summary("a b.md", id: nil),
        ])

        #expect(
            index.summaries().map(\.path.description) == ["B.md", "a b.md", "a.md", "work/x.md"]
        )
    }

    @Test func summariesReportOwnership() throws {
        var index = NoteIndex()

        index.replaceAll(with: [
            try summary("a.md", created: "2023-05-01T00:00:00Z"),
            try summary("b.md", created: "2024-05-01T00:00:00Z"),
        ])

        let summaries = index.summaries()
        #expect(summaries.map(\.id) == [NoteID(Self.idText), nil])
        #expect(summaries.map(\.isDuplicateID) == [false, true])
    }

    @Test func reKeyingAnEntryToANewSpellingKeepsItsOwnershipAndCount() throws {
        var index = NoteIndex()
        index.replaceAll(with: [try summary("acme.md", created: "2024-05-01T00:00:00Z")])
        index.upsert(try summary("acme copy.md", created: "2023-05-01T00:00:00Z"))

        index.move(from: try NotePath("acme.md"), to: try summary("Acme.md", created: "2024-05-01T00:00:00Z"))

        #expect(index.summary(at: try NotePath("acme.md")) == nil)
        try expectOwner("Acme.md", in: index)
        try expectNonOwner("acme copy.md", in: index)
        #expect(index.summaries().count == 2)
    }

    @Test func spellingsFindIndexedPathsWithTheSameCollisionKey() throws {
        var index = NoteIndex()
        index.replaceAll(with: [
            try summary("Work/Café.md", id: nil),
            try summary("work/caf\u{E9}-2.md", id: nil),
            try summary("other.md", id: nil),
        ])

        #expect(index.spellings(of: try NotePath("work/cafe\u{301}.md")) == [try NotePath("Work/Café.md")])
        #expect(index.spellings(of: try NotePath("WORK/CAFÉ.MD")) == [try NotePath("Work/Café.md")])
        #expect(index.spellings(of: try NotePath("missing.md")).isEmpty)

        index.move(from: try NotePath("Work/Café.md"), to: try summary("work/café.md", id: nil))

        #expect(index.spellings(of: try NotePath("WORK/CAFÉ.MD")) == [try NotePath("work/café.md")])
        index.remove(try NotePath("work/café.md"))
        #expect(index.spellings(of: try NotePath("WORK/CAFÉ.MD")).isEmpty)
    }

    // MARK: Helpers

    private func summary(
        _ path: String,
        id: String? = idText,
        created: String? = nil,
        birth: Date? = earlier
    ) throws -> NoteSummary {
        var lines: [String] = []
        if let id {
            lines.append("id: \(id)")
        }
        if let created {
            lines.append("created: \(created)")
        }
        let frontmatter = lines.isEmpty ? "" : "---\n\(lines.joined(separator: "\n"))\n---\n\n"
        return NoteSummary(
            path: try NotePath(path),
            data: Data("\(frontmatter)body\n".utf8),
            attributes: FileAttributes(modified: Self.modified, birth: birth, identity: nil)
        )
    }

    private func expectOwner(
        _ path: String,
        id: String = idText,
        in index: NoteIndex,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let notePath = try NotePath(path)
        let noteID = try #require(NoteID(id), sourceLocation: sourceLocation)
        let owner = try #require(index.summary(at: notePath), sourceLocation: sourceLocation)
        #expect(owner.id == noteID, sourceLocation: sourceLocation)
        #expect(!owner.isDuplicateID, sourceLocation: sourceLocation)
        #expect(index.path(for: noteID) == notePath, sourceLocation: sourceLocation)
    }

    private func expectNonOwner(
        _ path: String,
        in index: NoteIndex,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let copy = try #require(index.summary(at: try NotePath(path)), sourceLocation: sourceLocation)
        #expect(copy.id == nil, sourceLocation: sourceLocation)
        #expect(copy.isDuplicateID, sourceLocation: sourceLocation)
        #expect(copy.frontmatterID != nil, sourceLocation: sourceLocation)
    }
}
