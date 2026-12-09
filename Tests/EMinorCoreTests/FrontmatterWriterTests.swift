import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FrontmatterWriterTests {
    enum Edit: Sendable {
        case id
        case created
        case updated
        case tags([String])
    }

    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    private static let otherIDText = "0193a2b4-0000-7000-8000-00000000beef"
    // 2026-11-22T14:03:11Z and 2026-11-22T14:20:45Z
    private static let createdText = "2026-11-22T14:03:11Z"
    private static let updatedText = "2026-11-22T14:20:45Z"
    private static let created = Date(timeIntervalSince1970: 1_795_356_191)
    private static let updated = Date(timeIntervalSince1970: 1_795_357_245)

    private static let roundTripFixtures: [String] =
        FrontmatterParserTests.validFixtures.map(\.text) + [
            "---\r\ntitle: a\nmeta:\r\n  k: v\n---\r\n\nbody\r\nmore\n",
            "---\ntitle: a\r\n---\n\r\nbody",
            "---\ntitle: cafe\u{301}\nnote: \u{1F44D} caf\u{E9}\n---\n\nbody",
            "---\nid: \(idText)\n---\n \t\nbody",
        ]

    @Test(arguments: roundTripFixtures)
    func unmodifiedBlockSerialisesToItsOriginalBytes(text: String) throws {
        let (frontmatter, bodyStart) = try Self.parse(text)
        expectSameBytes(frontmatter.text, String(text[..<bodyStart]))
        expectSameBytes(frontmatter.text + text[bodyStart...], text)
    }

    @Test func changingUpdatedRewritesOnlyItsLine() throws {
        let text = """
            ---
            # header
            id: \(Self.idText)
            created: 2024-01-01
            updated: 2024-01-02 14:03 # by Obsidian
            meta:
              nested: [x, y]
            ---

            """
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setUpdated(Self.updated)
        let expected = """
            ---
            # header
            id: \(Self.idText)
            created: 2024-01-01
            updated: \(Self.updatedText)
            meta:
              nested: [x, y]
            ---

            """
        try Self.expect(frontmatter, serialisesTo: expected)
        #expect(frontmatter.updated == Self.updated)
    }

    @Test func changingBlockListTagsWritesFlowListInPlaceWithoutInnerComments() throws {
        let text = "---\nid: \(Self.idText)\ntags:\n  - a\n  # about b\n\n  - b\n# after\nmeta: x\n---\n"
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setTags(try Self.tags(["a", "c"]))
        try Self.expect(
            frontmatter,
            serialisesTo: "---\nid: \(Self.idText)\ntags: [a, c]\n# after\nmeta: x\n---\n"
        )
    }

    @Test func changingScalarTagsWritesAFlowListInPlace() throws {
        var (frontmatter, _) = try Self.parse("---\ntitle: a\ntags: a b # two\nother: c\n---\n")
        frontmatter.setTags(try Self.tags(["a", "c"]))
        try Self.expect(frontmatter, serialisesTo: "---\ntitle: a\ntags: [a, c]\nother: c\n---\n")
    }

    @Test func clearingBlockListTagsRemovesAllTheirLines() throws {
        var (frontmatter, _) = try Self.parse("---\ntags:\n  - a\n  # about b\n  - b\ntitle: a\n---\n")
        frontmatter.setTags([])
        try Self.expect(frontmatter, serialisesTo: "---\ntitle: a\n---\n")
    }

    @Test func anotherNormalisationOfTheSameTagIsAChange() throws {
        var (frontmatter, _) = try Self.parse("---\ntags: [caf\u{E9}]\n---\n")
        frontmatter.setTags(try Self.tags(["cafe\u{301}"]))
        try Self.expect(frontmatter, serialisesTo: "---\ntags: [cafe\u{301}]\n---\n")
    }

    @Test func canonicallyEquivalentDuplicatesKeepTheFirstSpelling() throws {
        var (frontmatter, _) = try Self.parse("---\n---\n")
        frontmatter.setTags(try Self.tags(["caf\u{E9}", "cafe\u{301}"]))
        try Self.expect(frontmatter, serialisesTo: "---\ntags: [caf\u{E9}]\n---\n")
    }

    @Test func clearingTagsRemovesTheEntry() throws {
        let text = "---\ntitle: a\ntags: [a, b] # two\n# keep\nother:\n  - x\n---\n"
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setTags([])
        try Self.expect(frontmatter, serialisesTo: "---\ntitle: a\n# keep\nother:\n  - x\n---\n")
        #expect(frontmatter.tags.isEmpty)
    }

    @Test func rewrittenAndInsertedLinesUseTheFileStyle() throws {
        let text = "---\r\nid: \(Self.idText)\r\nupdated: 2024-01-01\ntitle: a\n---\r\n\r\n"
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setUpdated(Self.updated)
        frontmatter.setTags(try Self.tags(["work"]))
        frontmatter.setCreated(Self.created)
        try Self.expect(
            frontmatter,
            serialisesTo:
                "---\r\nid: \(Self.idText)\r\ncreated: \(Self.createdText)\r\nupdated: \(Self.updatedText)\r\n"
                + "tags: [work]\r\ntitle: a\n---\r\n\r\n"
        )
    }

    @Test func lfBlockWritesLFLines() throws {
        var (frontmatter, _) = try Self.parse("---\ntitle: a\r\n---\n")
        frontmatter.setID(try #require(NoteID(Self.idText)))
        try Self.expect(frontmatter, serialisesTo: "---\nid: \(Self.idText)\ntitle: a\r\n---\n")
    }

    @Test func settingTheSameTagsOnABlockListLeavesTheBytesUnchanged() throws {
        let text = "---\ntags:\n  - Work\n  # comment\n  - meeting # second\n---\n"
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setTags(try Self.tags(["Work", "meeting"]))
        expectSameBytes(frontmatter.text, text)
    }

    @Test(arguments: [
        ("---\ntags: [a, A]\n---\n", ["a"]),
        ("---\ntags: [a, A]\n---\n", ["a", "A"]),
        ("---\ntags: a b A\n---\n", ["a", "b", "A"]),
    ])
    func duplicatesReadAndWrittenAsTheSameValueAreNotAChange(text: String, names: [String]) throws {
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setTags(try Self.tags(names))
        expectSameBytes(frontmatter.text, text)
    }

    @Test func settingTagsRemovesDuplicatesKeepingTheFirstSpelling() throws {
        var (frontmatter, _) = try Self.parse("---\ntitle: a\n---\n")
        frontmatter.setTags(try Self.tags(["Work", "b", "work", "B", "c"]))
        try Self.expect(frontmatter, serialisesTo: "---\ntags: [Work, b, c]\ntitle: a\n---\n")
        #expect(frontmatter.tags.map(\.name) == ["Work", "b", "c"])
    }

    @Test(arguments: [
        (["work"], "tags: [work]"),
        (["meeting", "Work"], "tags: [meeting, Work]"),
        (["Work", "meeting", "x"], "tags: [Work, meeting, x]"),
    ])
    func caseOrderAndMembershipChangesAreChanges(names: [String], line: String) throws {
        var (frontmatter, _) = try Self.parse("---\ntags: [Work, meeting]\n---\n")
        frontmatter.setTags(try Self.tags(names))
        try Self.expect(frontmatter, serialisesTo: "---\n\(line)\n---\n")
    }

    @Test func settingTheSameScalarValuesLeavesTheBytesUnchanged() throws {
        let text =
            "---\nid: \"\(Self.idText.uppercased())\" # keep\ncreated: 2026-11-22 14:03:11\n"
            + "updated: '\(Self.updatedText)'\n---\n"
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setID(try #require(NoteID(Self.idText)))
        frontmatter.setCreated(Self.created)
        frontmatter.setUpdated(Self.updated.addingTimeInterval(0.75))
        expectSameBytes(frontmatter.text, text)
    }

    @Test func subSecondTimestampsAreWrittenAndStoredTruncated() throws {
        var (frontmatter, _) = try Self.parse("---\ncreated: 2026-11-22T14:03:11.5Z\n---\n")
        frontmatter.setCreated(Self.created.addingTimeInterval(0.5))
        try Self.expect(frontmatter, serialisesTo: "---\ncreated: \(Self.createdText)\n---\n")
        #expect(frontmatter.created == Self.created)
    }

    @Test func createdOutsideTheReadableYearsIsWrittenClampedAndReadsBack() throws {
        var (frontmatter, _) = try Self.parse("---\n---\n")
        frontmatter.setCreated(Date(timeIntervalSince1970: 1e300))
        try Self.expect(frontmatter, serialisesTo: "---\ncreated: 9999-12-31T23:59:59Z\n---\n")
    }

    @Test(arguments: ["id:", "id: ", "id: \"\"", "id: ''", "id: ~", "id: null", "id: # later"])
    func emptyIDIsFilledInPlace(line: String) throws {
        var (frontmatter, _) = try Self.parse("---\ntitle: a\n\(line)\nother: b\n---\n")
        frontmatter.setID(try #require(NoteID(Self.idText)))
        try Self.expect(frontmatter, serialisesTo: "---\ntitle: a\nid: \(Self.idText)\nother: b\n---\n")
    }

    @Test(arguments: ["created:", "created: ~", "created: ''"])
    func emptyCreatedIsFilledInPlace(line: String) throws {
        var (frontmatter, _) = try Self.parse("---\nother: b\n\(line)\nid: \(Self.idText)\n---\n")
        frontmatter.setCreated(Self.created)
        try Self.expect(
            frontmatter,
            serialisesTo: "---\nother: b\ncreated: \(Self.createdText)\nid: \(Self.idText)\n---\n"
        )
    }

    @Test(arguments: ["updated:", "updated: null", "updated: \"\""])
    func emptyUpdatedIsFilledInPlace(line: String) throws {
        var (frontmatter, _) = try Self.parse("---\n\(line)\nother: b\n---\n")
        frontmatter.setUpdated(Self.updated)
        try Self.expect(frontmatter, serialisesTo: "---\nupdated: \(Self.updatedText)\nother: b\n---\n")
    }

    @Test(arguments: ["tags:", "tags: []", "tags: null", "tags:\n  -"])
    func emptyTagsAreReplacedInPlace(lines: String) throws {
        var (frontmatter, _) = try Self.parse("---\nid: \(Self.idText)\n\(lines)\ntitle: a\n---\n")
        frontmatter.setTags(try Self.tags(["x"]))
        try Self.expect(frontmatter, serialisesTo: "---\nid: \(Self.idText)\ntags: [x]\ntitle: a\n---\n")
    }

    @Test(arguments: ["tags:", "tags: []", "tags: null", "tags: ~", "tags:\n  -"])
    func settingNoTagsOnEmptyTagsIsNotAChange(line: String) throws {
        let text = "---\n\(line)\n---\n"
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setTags([])
        expectSameBytes(frontmatter.text, text)
    }

    @Test func settingNoTagsWithoutATagsEntryIsNotAChange() throws {
        let text = "---\ntitle: a\n---\n"
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setTags([])
        expectSameBytes(frontmatter.text, text)
    }

    static let insertionCases: [(text: String, edits: [Edit], expected: String)] = [
        (
            "---\n---\n",
            [.tags(["t"]), .updated, .created, .id],
            "---\nid: \(idText)\ncreated: \(createdText)\nupdated: \(updatedText)\ntags: [t]\n---\n"
        ),
        (
            "---\n---",
            [.id],
            "---\nid: \(idText)\n---"
        ),
        (
            "---\ntitle: a\n---\n",
            [.id],
            "---\nid: \(idText)\ntitle: a\n---\n"
        ),
        (
            "---\n# comment\n\ntitle: a\n---\n",
            [.created],
            "---\ncreated: \(createdText)\n# comment\n\ntitle: a\n---\n"
        ),
        (
            "---\ntitle: a\nid: \(otherIDText)\nmeta: b\n---\n",
            [.tags(["t"]), .created],
            "---\ntitle: a\nid: \(otherIDText)\ncreated: \(createdText)\ntags: [t]\nmeta: b\n---\n"
        ),
        (
            "---\ntags:\n  - a\ntitle: b\n---\n",
            [.updated, .id],
            "---\nid: \(idText)\nupdated: \(updatedText)\ntags:\n  - a\ntitle: b\n---\n"
        ),
        (
            "---\ncreated: 2024-01-01\nid: \(otherIDText)\n---\n",
            [.updated],
            "---\ncreated: 2024-01-01\nupdated: \(updatedText)\nid: \(otherIDText)\n---\n"
        ),
        (
            "---\ncreated: 2024-01-01\n\n# c\ntitle: a\n---\n",
            [.updated, .tags(["t"])],
            "---\ncreated: 2024-01-01\nupdated: \(updatedText)\ntags: [t]\n\n# c\ntitle: a\n---\n"
        ),
        (
            "---\nid: \(otherIDText)\nmeta:\n  k: v\n\n  w: x\ntitle: a\n---\n",
            [.created],
            "---\nid: \(otherIDText)\ncreated: \(createdText)\nmeta:\n  k: v\n\n  w: x\ntitle: a\n---\n"
        ),
        (
            "---\nupdated: 2024-01-01\ntags: [a]\n---\n",
            [.id, .created],
            "---\nid: \(otherIDText)\ncreated: \(createdText)\nupdated: 2024-01-01\ntags: [a]\n---\n"
        ),
    ]

    @Test(arguments: insertionCases)
    func missingKeysAreInsertedAfterThePrecedingKnownKey(text: String, edits: [Edit], expected: String) throws {
        var (frontmatter, _) = try Self.parse(text)
        let noteID = try #require(NoteID(expected.contains(Self.otherIDText) ? Self.otherIDText : Self.idText))
        for edit in edits {
            switch edit {
            case .id:
                frontmatter.setID(noteID)
            case .created:
                frontmatter.setCreated(Self.created)
            case .updated:
                frontmatter.setUpdated(Self.updated)
            case .tags(let names):
                frontmatter.setTags(try Self.tags(names))
            }
        }
        try Self.expect(frontmatter, serialisesTo: expected)
    }

    @Test(arguments: [
        (
            "---\nid: \(idText)\ntags: [a]\ntitle: x\n---\n",
            "---\nid: \(idText)\ntags: [a]\npinned: true\ntitle: x\n---\n"
        ),
        (
            "---\ntitle: x\nid: \(idText)\nupdated: 2024-01-01\n---\n",
            "---\ntitle: x\nid: \(idText)\nupdated: 2024-01-01\npinned: true\n---\n"
        ),
        ("---\ntitle: x\n---\n", "---\npinned: true\ntitle: x\n---\n"),
        ("---\n---\n", "---\npinned: true\n---\n"),
        ("---\npinned: false\ntitle: x\n---\n", "---\npinned: true\ntitle: x\n---\n"),
        ("---\ntitle: x\npinned:\n---\n", "---\ntitle: x\npinned: true\n---\n"),
        ("---\r\nid: \(idText)\r\ntitle: x\n---\r\n", "---\r\nid: \(idText)\r\npinned: true\r\ntitle: x\n---\r\n"),
    ])
    func pinningWritesTheKeyInOrder(text: String, expected: String) throws {
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setPinned(true)
        try Self.expect(frontmatter, serialisesTo: expected)
        #expect(frontmatter.isPinned)
    }

    @Test func unpinningRemovesTheEntryAndKeepsTheRest() throws {
        let text = "---\n# header\ntags: [a]\npinned: True # keep it\n# after\nmeta:\n  k: v\n---\n\nbody"
        var (frontmatter, bodyStart) = try Self.parse(text)
        frontmatter.setPinned(false)
        try Self.expect(frontmatter, serialisesTo: "---\n# header\ntags: [a]\n# after\nmeta:\n  k: v\n---\n\n")
        #expect(!frontmatter.isPinned)
        #expect(text[bodyStart...] == "body")
    }

    @Test func unpinningKeepsCRLFLineEndingsOfTheRest() throws {
        var (frontmatter, _) = try Self.parse("---\r\ntags: [a]\r\npinned: true\r\n---\r\n")
        frontmatter.setPinned(false)
        try Self.expect(frontmatter, serialisesTo: "---\r\ntags: [a]\r\n---\r\n")
    }

    @Test(arguments: [
        ("---\npinned: True\n---\n", true),
        ("---\npinned: true # x\n---\n", true),
        ("---\npinned: false\n---\n", false),
        ("---\npinned:\n---\n", false),
        ("---\npinned: ~\n---\n", false),
        ("---\ntitle: x\n---\n", false),
    ])
    func settingThePinnedStateThatIsAlreadySetKeepsTheBytes(text: String, pinned: Bool) throws {
        var (frontmatter, _) = try Self.parse(text)
        frontmatter.setPinned(pinned)
        expectSameBytes(frontmatter.text, text)
    }

    @Test func keysDifferingOnlyInCaseFromKnownKeysAreLeftUntouched() throws {
        var (frontmatter, _) = try Self.parse("---\nTags: [x]\nID: nope\n---\n")
        frontmatter.setTags(try Self.tags(["a"]))
        frontmatter.setID(try #require(NoteID(Self.idText)))
        try Self.expect(frontmatter, serialisesTo: "---\nid: \(Self.idText)\ntags: [a]\nTags: [x]\nID: nope\n---\n")
    }

    @Test func changingAnExistingIDRewritesItInPlace() throws {
        var (frontmatter, _) = try Self.parse("---\ntitle: a\nid: \(Self.otherIDText)\n---\n")
        frontmatter.setID(try #require(NoteID(Self.idText)))
        try Self.expect(frontmatter, serialisesTo: "---\ntitle: a\nid: \(Self.idText)\n---\n")
    }

    private static func parse(_ text: String) throws -> (Frontmatter, String.Index) {
        guard case .valid(let frontmatter, let bodyStart) = Frontmatter.parse(text[...]) else {
            throw FixtureError.notValidFrontmatter
        }
        return (frontmatter, bodyStart)
    }

    private static func tags(_ names: [String]) throws -> [EMinorCore.Tag] {
        try names.map { try EMinorCore.Tag($0) }
    }

    // Edited output must read back to the values that were set
    private static func expect(
        _ frontmatter: Frontmatter,
        serialisesTo expected: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        expectSameBytes(frontmatter.text, expected, sourceLocation: sourceLocation)
        let (reparsed, _) = try parse(frontmatter.text)
        #expect(reparsed.id == frontmatter.id, sourceLocation: sourceLocation)
        #expect(reparsed.created == frontmatter.created, sourceLocation: sourceLocation)
        #expect(reparsed.updated == frontmatter.updated, sourceLocation: sourceLocation)
        #expect(reparsed.tags.count == frontmatter.tags.count, sourceLocation: sourceLocation)
        for (read, written) in zip(reparsed.tags, frontmatter.tags) {
            expectSameBytes(read.name, written.name, sourceLocation: sourceLocation)
        }
    }

    private enum FixtureError: Error {
        case notValidFrontmatter
    }
}
