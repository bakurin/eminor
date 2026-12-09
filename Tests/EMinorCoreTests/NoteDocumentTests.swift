import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct NoteDocumentTests {
    private static let idText = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // 2026-11-22T14:20:45.750Z
    private static let now = Date(timeIntervalSince1970: 1_795_357_245.75)
    private static let nowText = "2026-11-22T14:20:45Z"
    // 2024-03-01T08:00:00.400Z
    private static let effectiveCreated = Date(timeIntervalSince1970: 1_709_280_000.4)
    private static let effectiveCreatedText = "2024-03-01T08:00:00Z"

    static let invalidFixtures: [String] = [
        "---\nid: nope\n---\n\nbody\n",
        "---\nid: nope\n---",
        "---\nid: nope\n---\n\n\nbody\n",
        "---\ntags: [a, b\n  c]\n---\nbody",
    ]

    static let fixtures: [String] =
        FrontmatterParserTests.validFixtures.map(\.text) + invalidFixtures + [
            "",
            "plain",
            "a\nb\n",
            "a\r\nb\r\n",
            "a\r\nb\nc\r\n",
            "a\rb\r\nc",
            "\u{FEFF}no frontmatter\n",
            "\u{FEFF}---\nid: \(idText)\n---\n\nbody\n",
            "\u{FEFF}---\r\nid: \(idText)\r\n---\r\n\r\nbody\r\n",
            "---\nid: \(idText)\n",
            "--- \nid: \(idText)\n---\n",
            "---\nSome text\n---\n",
            "---\n# only a comment\n---\n",
            "---\n---\n",
            "---\n---\n\nbody",
            "---\ntitle: a\n---\nbody",
            "---\ntitle: a\n---\n\nbody",
            "---\ntitle: a\n---\n\n\nbody\n",
            "---\ntitle: a\n---\n \t\n\nbody\n",
            "---\ntitle: a\n---\n  ",
            "---\nid: \(idText)\n---",
            "---\r\nid: \(idText)\r\n---",
            "---\ntitle: a\n---\n\ncafe\u{301} na\u{EF}ve\n",
            "---\r\ntitle: a\n---\r\n\nmixed\r\nlines\n",
        ]

    @Test(arguments: fixtures)
    func unmodifiedDocumentSerialisesToItsOriginalBytes(text: String) {
        expectSameBytes(NoteDocument(text: text).serialized(), text)
    }

    @Test(arguments: fixtures)
    func onlyTheInvalidFixturesHaveInvalidFrontmatter(text: String) {
        let isInvalid = if case .invalid = NoteDocument(text: text).frontmatterState { true } else { false }
        #expect(isInvalid == Self.invalidFixtures.contains { $0.utf8.elementsEqual(text.utf8) })
    }

    @Test(arguments: [
        ("", NoteDocument.FrontmatterState.absent),
        ("plain", .absent),
        ("---\nid: \(idText)\n", .absent),
        ("--- \nid: \(idText)\n---\n", .absent),
        ("---\nSome text\n---\n", .absent),
        ("---\n\n# Slide 1\n\n---\n\n# Slide 2\n", .absent),
        ("---\n---\n", .valid),
        ("\u{FEFF}---\nid: \(idText)\n---\n", .valid),
        ("---\nid: \(idText)\n---", .valid),
        ("---\nid: nope\n---\n", .invalid(.invalidValue(key: "id", line: 2, reason: .invalidID))),
    ])
    func detectsTheFrontmatterState(text: String, state: NoteDocument.FrontmatterState) {
        #expect(NoteDocument(text: text).frontmatterState == state)
    }

    @Test func validFrontmatterProvidesMetadata() throws {
        let doc = NoteDocument(
            text: "---\nid: \(Self.idText)\ncreated: 2024-03-01T08:00:00Z\ntags: [Work, meeting, work]\n---\n"
        )
        #expect(doc.metadata.id == NoteID(Self.idText))
        #expect(doc.metadata.created == Date(timeIntervalSince1970: 1_709_280_000))
        #expect(doc.metadata.updated == nil)
        #expect(doc.metadata.tags.map(\.name) == ["Work", "meeting"])
    }

    @Test(arguments: ["plain", "---\nid: nope\ntags: [a]\n---\n"])
    func metadataIsEmptyWithoutValidFrontmatter(text: String) {
        let metadata = NoteDocument(text: text).metadata
        #expect(metadata.id == nil)
        #expect(metadata.created == nil)
        #expect(metadata.updated == nil)
        #expect(metadata.tags.isEmpty)
    }

    // MARK: - Body

    @Test(arguments: [
        ("", ""),
        ("plain", "plain"),
        ("\u{FEFF}body\n", "body\n"),
        ("---\ntitle: a\n---\n\nbody", "body"),
        ("---\ntitle: a\n---\nbody", "body"),
        ("---\ntitle: a\n---\n\n\nbody", "\nbody"),
        ("---\ntitle: a\n---\n \t\nbody", "body"),
        ("---\ntitle: a\n---\n", ""),
        ("---\r\ntitle: a\r\n---\r\n\r\na\r\nb\r\n", "a\nb\n"),
        ("a\r\nb\nc\r\n", "a\nb\nc\n"),
        ("a\rb\r\nc", "a\rb\nc"),
        ("---\nid: nope\n---\n\nbody\r\n", "body\n"),
        ("---\nSome text\n---\n", "---\nSome text\n---\n"),
        ("---\n\n# Slide 1\n\n---\n\n# Slide 2\n", "---\n\n# Slide 1\n\n---\n\n# Slide 2\n"),
    ])
    func bodyExcludesTheBlockAndShowsLineBreaksAsLF(text: String, body: String) {
        expectSameBytes(NoteDocument(text: text).body, body)
    }

    @Test(arguments: [
        "a\r\nb\r\n",
        "a\r\nb\nc\r\n",
        "a\rb\r\nc\r",
        "a\r\r\nb",
        "---\r\ntitle: a\r\n---\r\n\r\nx\r\ny\n",
        "\u{FEFF}cafe\u{301}\r\n",
    ])
    func assigningTheCurrentBodyLeavesTheBytesUnchanged(text: String) {
        var doc = NoteDocument(text: text)
        doc.body = doc.body
        expectSameBytes(doc.serialized(), text)
    }

    @Test func assigningTheBodyWithCRLFOverItsLFFormIsNotAChange() {
        let text = "x\r\ny\nz\r\n"
        var doc = NoteDocument(text: text)
        doc.body = "x\r\ny\r\nz\r\n"
        expectSameBytes(doc.serialized(), text)
    }

    @Test func loneCRBeforeALineBreakJoinsTheBreakWhenTheBodyIsAssigned() {
        var doc = NoteDocument(text: "x\r\r\ny")
        expectSameBytes(doc.body, "x\r\ny")
        doc.body += "z"
        expectSameBytes(doc.serialized(), "x\r\nyz")
    }

    @Test func assigningNFDTextOverNFCIsAChange() {
        var doc = NoteDocument(text: "---\ntitle: a\n---\n\ncaf\u{E9}\n")
        doc.body = "cafe\u{301}\n"
        expectSameBytes(doc.body, "cafe\u{301}\n")
        expectSameBytes(doc.serialized(), "---\ntitle: a\n---\n\ncafe\u{301}\n")
    }

    @Test(arguments: [
        ("---\r\ntitle: a\r\n---\r\n\r\nold\r\n", "x\ny\r\nz\n", "---\r\ntitle: a\r\n---\r\n\r\nx\r\ny\r\nz\r\n"),
        ("---\ntitle: a\r\n---\r\n\r\nold\r\n", "x\r\ny\n", "---\ntitle: a\r\n---\r\n\r\nx\ny\n"),
        ("old", "x\r\ny", "x\ny"),
        ("old\r\n", "x\ny\rz", "x\r\ny\rz"),
        ("\u{FEFF}old\r\n", "new\n", "\u{FEFF}new\r\n"),
        ("---\nid: nope\n---\n\nold\n", "new\n", "---\nid: nope\n---\n\nnew\n"),
    ])
    func assignedBodyIsWrittenInTheFileStyle(text: String, body: String, expected: String) {
        var doc = NoteDocument(text: text)
        doc.body = body
        expectSameBytes(doc.serialized(), expected)
        expectSameBytes(doc.body, NoteDocument(text: expected).body)
    }

    @Test(arguments: [
        ("# Meeting notes\n\n- agenda", "Meeting notes"),
        ("\n   \n#\n###\n## Real title ##\n", "Real title ##"),
        ("  ##  Spaced  \nnext", "Spaced"),
        ("\t#\t\nPlain line\nsecond", "Plain line"),
        ("#hashtag", "hashtag"),
        ("---\ntitle: From frontmatter\n---\n\n# From body\n", "From body"),
        ("---\r\ntitle: a\r\n---\r\n\r\n# CRLF title\r\n", "CRLF title"),
        ("", "fallback"),
        ("#\n \t\n###   \n", "fallback"),
        ("---\ntitle: a\n---\n", "fallback"),
        ("\u{A0}#\u{A0}Non-breaking\u{A0}\n", "Non-breaking"),
        ("---\nid: nope\n---\n\n# After an invalid block\n", "After an invalid block"),
    ])
    func titleIsTheFirstLineWithTextAfterHashes(text: String, title: String) {
        expectSameBytes(NoteDocument(text: text).title(fallback: "fallback"), title)
    }

    @Test(arguments: [
        ("# Title", "Title"),
        ("# Title #", "Title #"),
        ("#\n###\n# After bare hashes", "After bare hashes"),
        ("\n \t\n   \nText", "Text"),
        ("\r\n# CRLF title\r\nnext", "CRLF title"),
        ("   # Indented", "Indented"),
        ("Plain first line\n# Later", "Plain first line"),
    ])
    func titleOfBodyIsTheFirstLineWithText(body: String, title: String) {
        expectSameBytes(NoteDocument.title(ofBody: body) ?? "", title)
    }

    @Test(arguments: ["", " \n\t\n", "#\n###\n  ##  \n"])
    func titleOfBodyIsNilWithoutTextLine(body: String) {
        #expect(NoteDocument.title(ofBody: body) == nil)
    }

    // MARK: - Delimiter at end of file

    @Test(arguments: [
        ("---\nid: \(idText)\n---", "x", "---\nid: \(idText)\n---\nx"),
        ("---\r\nid: \(idText)\r\n---", "x\n", "---\r\nid: \(idText)\r\n---\r\nx\r\n"),
        ("---\nid: \(idText)\n---", "", "---\nid: \(idText)\n---"),
        ("---\nid: nope\n---", "x", "---\nid: nope\n---\nx"),
        ("---\nid: \(idText)\n---\n \t", "hello", "---\nid: \(idText)\n---\n \t\nhello"),
        ("---\r\nid: \(idText)\r\n---\r\n ", "x", "---\r\nid: \(idText)\r\n---\r\n \r\nx"),
        ("---\nid: nope\n---\n\t", "x", "---\nid: nope\n---\n\t\nx"),
    ])
    func bodyAfterADelimiterAtEndOfFileStartsOnANewLine(text: String, body: String, expected: String) {
        var doc = NoteDocument(text: text)
        doc.body = body
        expectSameBytes(doc.serialized(), expected)
        let reparsed = NoteDocument(text: doc.serialized())
        expectSameBytes(reparsed.body, body)
        #expect(reparsed.frontmatterState == doc.frontmatterState)
        #expect(reparsed.metadata == doc.metadata)
    }

    @Test(arguments: [
        "---\nid: \(idText)\n---",
        "---\nid: \(idText)\n---\nold",
        "---\nid: nope\n---\nold",
        "---\nid: \(idText)\n---\n ",
        "---\nid: \(idText)\n---\n\t",
        "---\nid: nope\n---\n\nold",
        "---\nid: nope\n---\n ",
    ])
    func bodyStartingWithABlankLineSurvivesAReparse(text: String) {
        var doc = NoteDocument(text: text)
        doc.body = "\nafter a blank line\n"
        let reparsed = NoteDocument(text: doc.serialized())
        expectSameBytes(reparsed.body, "\nafter a blank line\n")
        #expect(reparsed.metadata == doc.metadata)
    }

    @Test(arguments: [
        ("Hello", "---\nid: \(idText)\n---\nrest"),
        ("Hello", "---\n---\nrest"),
        ("Hello", "---\nid: nope\n---\n\nrest\n"),
        ("a\r\nb", "---\nid: \(idText)\n---\nrest\n"),
        ("Hello", "\u{FEFF}starts with a byte-order mark"),
        ("\u{FEFF}Hello", "\u{FEFF}starts with a byte-order mark"),
        ("\u{FEFF}Hello", "---\nid: \(idText)\n---\nrest"),
    ])
    func assignedBodyOfANoteWithoutFrontmatterReadsBackUnchanged(text: String, body: String) {
        var doc = NoteDocument(text: text)
        doc.body = body
        let reparsed = NoteDocument(text: doc.serialized())
        expectSameBytes(reparsed.body, doc.body)
        #expect(reparsed.metadata == .empty)
        expectSameBytes(reparsed.serialized(), doc.serialized())
    }

    @Test(arguments: [
        ("Hello", "---\n---\nrest", "---\n---\n\n---\n---\nrest"),
        ("a\r\nb", "---\n---\n", "---\r\n---\r\n\r\n---\r\n---\r\n"),
        ("Hello", "\u{FEFF}x", "---\n---\n\n\u{FEFF}x"),
        ("\u{FEFF}Hello", "\u{FEFF}x", "\u{FEFF}\u{FEFF}x"),
        ("Hello", "---\n# comment\n---\n", "---\n# comment\n---\n"),
    ])
    func emptyBlockIsWrittenOnlyWhenTheBodyWouldNotReadBackAsBody(text: String, body: String, expected: String) {
        var doc = NoteDocument(text: text)
        doc.body = body
        expectSameBytes(doc.serialized(), expected)
    }

    // MARK: - prepareForSave

    @Test(arguments: [
        ("Hello\n", "", LineEnding.lf, "Hello\n"),
        ("", "", .lf, ""),
        ("\u{FEFF}Hello", "\u{FEFF}", .lf, "Hello"),
        ("Hello\r\nWorld\n", "", .crlf, "Hello\r\nWorld\n"),
        ("\nstarts blank", "", .lf, "\nstarts blank"),
        ("---\nSome text\n---\n", "", .lf, "---\nSome text\n---\n"),
    ])
    func noteWithoutFrontmatterGetsANewBlock(text: String, bom: String, ending: LineEnding, body: String) throws {
        var doc = NoteDocument(text: text)
        var random = SeededGenerator(seed: 1)
        try doc.prepareForSave(now: Self.now, created: nil, random: &random)

        var expectedRandom = SeededGenerator(seed: 1)
        let newID = NoteID.makeV7(at: Date(timeIntervalSince1970: 1_795_357_245), using: &expectedRandom)
        let lines = ["---", "id: \(newID)", "created: \(Self.nowText)", "updated: \(Self.nowText)", "---", ""]
        let expected = bom + lines.map { $0 + ending.text }.joined() + body
        expectSameBytes(doc.serialized(), expected)
        #expect(doc.frontmatterState == .valid)
        #expect(doc.metadata.id == newID)
        expectSameBytes(NoteDocument(text: doc.serialized()).body, doc.body)
    }

    @Test func existingIDAndCreatedAreKept() throws {
        var doc = NoteDocument(text: "---\nid: \(Self.idText)\ncreated: 2024-01-01 # imported\n---\n\nbody")
        var random = SeededGenerator(seed: 1)
        try doc.prepareForSave(now: Self.now, created: Self.effectiveCreated, random: &random)
        expectSameBytes(
            doc.serialized(),
            "---\nid: \(Self.idText)\ncreated: 2024-01-01 # imported\nupdated: \(Self.nowText)\n---\n\nbody"
        )
    }

    @Test func missingCreatedIsTakenFromTheArgument() throws {
        var doc = NoteDocument(text: "---\nid: \(Self.idText)\nupdated: 2024-01-01\n---\n")
        var random = SeededGenerator(seed: 1)
        try doc.prepareForSave(now: Self.now, created: Self.effectiveCreated, random: &random)
        expectSameBytes(
            doc.serialized(),
            "---\nid: \(Self.idText)\ncreated: \(Self.effectiveCreatedText)\nupdated: \(Self.nowText)\n---\n"
        )
        #expect(doc.metadata.created == Date(timeIntervalSince1970: 1_709_280_000))
    }

    @Test func missingCreatedFallsBackToNow() throws {
        var doc = NoteDocument(text: "---\nid: \(Self.idText)\ncreated: ~\n---\n")
        var random = SeededGenerator(seed: 1)
        try doc.prepareForSave(now: Self.now, created: nil, random: &random)
        expectSameBytes(
            doc.serialized(),
            "---\nid: \(Self.idText)\ncreated: \(Self.nowText)\nupdated: \(Self.nowText)\n---\n"
        )
    }

    @Test func subSecondNowIsTruncatedAndSharedByUpdatedAndTheNewID() throws {
        var doc = NoteDocument(text: "body")
        var random = SeededGenerator(seed: 7)
        try doc.prepareForSave(now: Self.now, created: nil, random: &random)
        let newID = try #require(doc.metadata.id)
        let timestamp = withUnsafeBytes(of: newID.uuid.uuid) { Array($0) }.prefix(6)
            .reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        #expect(timestamp == 1_795_357_245_000)
        #expect(doc.metadata.updated == Date(timeIntervalSince1970: 1_795_357_245))
        #expect(doc.metadata.created == doc.metadata.updated)
    }

    @Test func bodyThatLooksLikeFrontmatterStaysBodyAfterASave() throws {
        let body = "---\nid: \(Self.idText)\n---\nrest"
        var doc = NoteDocument(text: "Hello")
        doc.body = body
        var random = SeededGenerator(seed: 5)
        try doc.prepareForSave(now: Self.now, created: nil, random: &random)
        let reparsed = NoteDocument(text: doc.serialized())
        expectSameBytes(reparsed.body, body)
        #expect(reparsed.metadata.id == doc.metadata.id)
        #expect(reparsed.metadata.id != NoteID(Self.idText))
    }

    @Test func invalidFrontmatterCannotBePreparedAndStaysUnchanged() {
        let text = "---\nid: nope\n---\n\nbody\n"
        var doc = NoteDocument(text: text)
        var random = SeededGenerator(seed: 1)
        #expect(throws: NoteEditError.frontmatterInvalid) {
            try doc.prepareForSave(now: Self.now, created: nil, random: &random)
        }
        expectSameBytes(doc.serialized(), text)
    }

    // MARK: - assignNewID

    @Test(arguments: [
        ("---\nid: \(idText) # copied\ncreated: 2024-01-01\nx-custom:  kept\n---\n\nbody", "\n"),
        ("---\r\ntitle: Acme\r\nid: \(idText)\r\n---\r\nbody\r\n", "\r\n"),
    ])
    func assignNewIDRewritesOnlyTheIDLine(text: String, ending: String) throws {
        let newID = try #require(NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a78"))
        var doc = NoteDocument(text: text)
        try doc.assignNewID(newID)
        let expected = text.replacingOccurrences(of: "id: \(Self.idText) # copied", with: "id: \(newID)")
            .replacingOccurrences(of: "id: \(Self.idText)", with: "id: \(newID)")
        expectSameBytes(doc.serialized(), expected)
        #expect(doc.metadata.id == newID)
        expectSameBytes(doc.body, NoteDocument(text: text).body)
        #expect(doc.serialized().contains("id: \(newID)\(ending)"))
    }

    @Test func prepareForSaveAfterAssignNewIDKeepsTheNewIDAndCreated() throws {
        let newID = try #require(NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a78"))
        var doc = NoteDocument(text: "---\nid: \(Self.idText)\ncreated: 2024-01-01T00:00:00Z\n---\nbody")
        try doc.assignNewID(newID)
        var random = SeededGenerator(seed: 1)
        try doc.prepareForSave(now: Self.now, created: Self.effectiveCreated, random: &random)
        expectSameBytes(
            doc.serialized(),
            "---\nid: \(newID)\ncreated: 2024-01-01T00:00:00Z\nupdated: \(Self.nowText)\n---\nbody"
        )
    }

    @Test func assignNewIDRejectsInvalidFrontmatter() throws {
        let text = "---\nid: nope\n---\n\nbody\n"
        let newID = try #require(NoteID(Self.idText))
        var doc = NoteDocument(text: text)
        #expect(throws: NoteEditError.frontmatterInvalid) {
            try doc.assignNewID(newID)
        }
        expectSameBytes(doc.serialized(), text)
    }

    // MARK: - setTags

    @Test func setTagsRemovesDuplicatesKeepingTheFirstSpelling() throws {
        var doc = NoteDocument(text: "---\nid: \(Self.idText)\n---\n\nbody")
        try doc.setTags(Self.tags(["Work", "meeting", "work", "MEETING"]))
        #expect(doc.metadata.tags.map(\.name) == ["Work", "meeting"])
        expectSameBytes(doc.serialized(), "---\nid: \(Self.idText)\ntags: [Work, meeting]\n---\n\nbody")
    }

    @Test func setTagsAndPrepareForSaveGiveTheSameBlockInEitherOrder() throws {
        let text = "Hello\r\n"
        var tagsFirst = NoteDocument(text: text)
        var tagsFirstRandom = SeededGenerator(seed: 3)
        try tagsFirst.setTags(Self.tags(["a", "b"]))
        try tagsFirst.prepareForSave(now: Self.now, created: nil, random: &tagsFirstRandom)

        var saveFirst = NoteDocument(text: text)
        var saveFirstRandom = SeededGenerator(seed: 3)
        try saveFirst.prepareForSave(now: Self.now, created: nil, random: &saveFirstRandom)
        try saveFirst.setTags(Self.tags(["a", "b"]))

        let newID = try #require(saveFirst.metadata.id)
        let expected =
            "---\r\nid: \(newID)\r\ncreated: \(Self.nowText)\r\nupdated: \(Self.nowText)\r\ntags: [a, b]\r\n"
            + "---\r\n\r\nHello\r\n"
        expectSameBytes(saveFirst.serialized(), expected)
        expectSameBytes(tagsFirst.serialized(), expected)
    }

    @Test func settingNoTagsOnANoteWithoutFrontmatterIsNotAChange() throws {
        var doc = NoteDocument(text: "Hello\n")
        try doc.setTags([])
        expectSameBytes(doc.serialized(), "Hello\n")
        #expect(doc.frontmatterState == .absent)
    }

    @Test func setTagsOnANoteWithoutFrontmatterAddsABlockAfterTheByteOrderMark() throws {
        var doc = NoteDocument(text: "\u{FEFF}Hello")
        try doc.setTags(Self.tags(["work"]))
        expectSameBytes(doc.serialized(), "\u{FEFF}---\ntags: [work]\n---\n\nHello")
    }

    @Test func invalidFrontmatterRejectsTagEditsAndStaysUnchanged() throws {
        let text = "---\nid: nope\ntags: [a]\n---\n\nbody\n"
        var doc = NoteDocument(text: text)
        let tags = try Self.tags(["b"])
        #expect(throws: NoteEditError.frontmatterInvalid) {
            try doc.setTags(tags)
        }
        expectSameBytes(doc.serialized(), text)
    }

    // MARK: - setPinned

    @Test func setPinnedUpdatesTheMetadata() throws {
        var doc = NoteDocument(text: "---\ntags: [a]\n---\n\nHello\n")
        try doc.setPinned(true)
        #expect(doc.metadata.isPinned)
        expectSameBytes(doc.serialized(), "---\ntags: [a]\npinned: true\n---\n\nHello\n")
        try doc.setPinned(false)
        #expect(!doc.metadata.isPinned)
        expectSameBytes(doc.serialized(), "---\ntags: [a]\n---\n\nHello\n")
    }

    @Test func pinningANoteWithoutFrontmatterAddsABlock() throws {
        var doc = NoteDocument(text: "Hello\n")
        try doc.setPinned(true)
        expectSameBytes(doc.serialized(), "---\npinned: true\n---\n\nHello\n")
    }

    @Test func unpinningANoteWithoutFrontmatterLeavesTheTextIdentical() throws {
        var doc = NoteDocument(text: "Hello\n")
        try doc.setPinned(false)
        expectSameBytes(doc.serialized(), "Hello\n")
        #expect(doc.frontmatterState == .absent)
    }

    @Test(arguments: [true, false])
    func invalidFrontmatterRejectsPinEditsAndStaysUnchanged(pinned: Bool) {
        let text = "---\nid: nope\n---\n\nbody\n"
        var doc = NoteDocument(text: text)
        #expect(throws: NoteEditError.frontmatterInvalid) {
            try doc.setPinned(pinned)
        }
        expectSameBytes(doc.serialized(), text)
    }

    @Test func invalidPinnedValueMakesTheFrontmatterInvalid() {
        let doc = NoteDocument(text: "---\npinned: yes\n---\n\nbody\n")
        #expect(doc.frontmatterState == .invalid(.invalidValue(key: "pinned", line: 2, reason: .invalidBoolean)))
        #expect(!doc.metadata.isPinned)
    }

    // MARK: - markedAsConflictCopy

    @Test(arguments: ["pinned: true\n", "pinned: false\n", "pinned:\n", "pinned: True # keep\n"])
    func aConflictCopyHasNoPinnedEntryAndTheOriginalKeepsIt(entry: String) throws {
        let text = "---\nid: \(Self.idText)\n\(entry)---\n\nbody\n"
        let original = NoteDocument(text: text)
        let newID = try #require(NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a99"))

        let copy = try original.markedAsConflictCopy(newID: newID, conflictOf: original.metadata.id, created: Self.now)

        #expect(!copy.metadata.isPinned)
        expectSameBytes(
            copy.serialized(),
            "---\nid: \(newID)\ncreated: \(Self.nowText)\nconflict-of: \(Self.idText)\n---\n\nbody\n"
        )
        expectSameBytes(original.serialized(), text)
    }

    @Test func aConflictCopyOfANoteWithoutPinnedIsUnchanged() throws {
        let original = NoteDocument(text: "---\nid: \(Self.idText)\ntags: [a]\n---\n\nbody\n")
        let newID = try #require(NoteID("0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a99"))

        let copy = try original.markedAsConflictCopy(newID: newID, conflictOf: original.metadata.id, created: Self.now)

        expectSameBytes(
            copy.serialized(),
            "---\nid: \(newID)\ncreated: \(Self.nowText)\ntags: [a]\nconflict-of: \(Self.idText)\n---\n\nbody\n"
        )
    }

    // MARK: - Stability

    @Test(arguments: fixtures)
    func savedDocumentReadsBackTheSameBodyAndMetadata(text: String) throws {
        var doc = NoteDocument(text: text)
        var random = SeededGenerator(seed: 11)
        let tags = try Self.tags(["work", "Meeting"])
        if case .invalid = doc.frontmatterState {
            #expect(throws: NoteEditError.frontmatterInvalid) { try doc.setTags(tags) }
            #expect(throws: NoteEditError.frontmatterInvalid) {
                try doc.prepareForSave(now: Self.now, created: nil, random: &random)
            }
            expectSameBytes(doc.serialized(), text)
            return
        }
        try doc.setTags(tags)
        try doc.prepareForSave(now: Self.now, created: Self.effectiveCreated, random: &random)

        let reparsed = NoteDocument(text: doc.serialized())
        #expect(reparsed.frontmatterState == .valid)
        expectSameBytes(reparsed.body, doc.body)
        expectSameBytes(reparsed.body, NoteDocument(text: text).body)
        #expect(reparsed.metadata == doc.metadata)
        #expect(reparsed.metadata.tags.map(\.name) == ["work", "Meeting"])
        expectSameBytes(reparsed.serialized(), doc.serialized())
    }

    @Test(arguments: fixtures)
    func editedDocumentReadsBackTheSameBodyAndMetadata(text: String) throws {
        var doc = NoteDocument(text: text)
        let state = doc.frontmatterState
        doc.body = "\nedited " + doc.body
        if case .invalid = state {
            expectSameBytes(NoteDocument(text: doc.serialized()).body, doc.body)
            return
        }
        var random = SeededGenerator(seed: 13)
        try doc.setTags([])
        try doc.prepareForSave(now: Self.now, created: Self.effectiveCreated, random: &random)

        let reparsed = NoteDocument(text: doc.serialized())
        #expect(reparsed.frontmatterState == .valid)
        expectSameBytes(reparsed.body, doc.body)
        #expect(reparsed.metadata == doc.metadata)
        #expect(reparsed.metadata.tags.isEmpty)
        expectSameBytes(reparsed.serialized(), doc.serialized())
    }

    // MARK: - appendToBody

    @Test(arguments: [
        ("---\nid: \(idText)\n---\n\nfirst\n", "second", "---\nid: \(idText)\n---\n\nfirst\nsecond"),
        ("---\nid: \(idText)\n---\n\nfirst", "second", "---\nid: \(idText)\n---\n\nfirst\nsecond"),
        ("---\nid: \(idText)\n---\n", "second", "---\nid: \(idText)\n---\nsecond"),
        ("---\nid: \(idText)\n---\n\n", "second", "---\nid: \(idText)\n---\n\nsecond"),
        ("", "second", "second"),
        ("first", "second\n", "first\nsecond\n"),
        ("first\n", "second\nthird\n", "first\nsecond\nthird\n"),
        (
            "---\r\nid: \(idText)\r\n---\r\n\r\nfirst\r\n", "second\n",
            "---\r\nid: \(idText)\r\n---\r\n\r\nfirst\r\nsecond\r\n"
        ),
        ("first\r\nline", "second", "first\r\nline\r\nsecond"),
        ("a\r\nb\nc\r\r\nd", "e\nf", "a\r\nb\nc\r\r\nd\r\ne\r\nf"),
        ("a\nb\r\nc\r\r\n", "d\r\n", "a\nb\r\nc\r\r\nd\n"),
    ])
    func appendToBodyAddsALineBreakOnlyWhenTheBodyNeedsOne(text: String, appended: String, expected: String) {
        var doc = NoteDocument(text: text)
        doc.appendToBody(appended)
        expectSameBytes(doc.serialized(), expected)
    }

    @Test(arguments: ["", "first", "first\n", "---\nid: \(idText)\n---\n\nfirst", "a\r\nb\nc\r\n"])
    func appendingEmptyTextLeavesTheBytesUnchanged(text: String) {
        var doc = NoteDocument(text: text)
        doc.appendToBody("")
        expectSameBytes(doc.serialized(), text)
    }

    // MARK: - updateTags

    @Test(arguments: [
        ("---\ntags: [work]\n---\n\nbody", ["meeting"], [String](), "---\ntags: [work, meeting]\n---\n\nbody"),
        ("---\ntags: [work]\n---\n\nbody", [], ["work"], "---\n---\n\nbody"),
        ("---\ntags: [work, work/clients]\n---\n\nbody", [], ["work"], "---\ntags: [work/clients]\n---\n\nbody"),
        ("---\ntags: [a, b]\n---\n\nbody", ["c", "a"], ["B"], "---\ntags: [a, c]\n---\n\nbody"),
        ("body\n", ["work"], [], "---\ntags: [work]\n---\n\nbody\n"),
        ("---\ntags: [a]\n---\n\nbody", ["c", "C"], [], "---\ntags: [a, c]\n---\n\nbody"),
    ])
    func updateTagsRemovesThenAddsMissingTags(
        text: String,
        adding: [String],
        removing: [String],
        expected: String
    ) throws {
        var doc = NoteDocument(text: text)
        try doc.updateTags(adding: Self.tags(adding), removing: Self.tags(removing))
        expectSameBytes(doc.serialized(), expected)
    }

    @Test(arguments: [
        ("---\ntags: [Work]\n---\n\nbody", ["work"], [String]()),
        ("---\ntags: [work]\n---\n\nbody", [], ["absent"]),
        ("---\ntags: [work/clients]\n---\n\nbody", [], ["work"]),
        ("body\n", [], ["work"]),
        ("body\n", [], []),
    ])
    func updateTagsThatChangesNothingLeavesTheBytesUnchanged(
        text: String,
        adding: [String],
        removing: [String]
    ) throws {
        var doc = NoteDocument(text: text)
        try doc.updateTags(adding: Self.tags(adding), removing: Self.tags(removing))
        expectSameBytes(doc.serialized(), text)
    }

    @Test func updateTagsRejectsInvalidFrontmatterAndStaysUnchanged() throws {
        let text = "---\nid: nope\ntags: [a]\n---\n\nbody\n"
        var doc = NoteDocument(text: text)
        let adding = try Self.tags(["b"])
        #expect(throws: NoteEditError.frontmatterInvalid) {
            try doc.updateTags(adding: adding, removing: [])
        }
        expectSameBytes(doc.serialized(), text)
    }

    // MARK: - isConflictNote

    @Test(arguments: [
        ("---\nid: \(idText)\nconflict-of: \(idText)\n---\n\nbody", true),
        ("---\nconflict-of:\n---\n\nbody", true),
        ("---\nid: \(idText)\n---\n\nbody", false),
        ("---\nConflict-of: \(idText)\n---\n\nbody", false),
        ("---\nid: nope\nconflict-of: \(idText)\n---\n\nbody", false),
        ("conflict-of: \(idText)\n", false),
    ])
    func recognisesConflictNotesByTheirKey(text: String, isConflict: Bool) {
        #expect(NoteDocument(text: text).isConflictNote == isConflict)
    }

    private static func tags(_ names: [String]) throws -> [EMinorCore.Tag] {
        try names.map { try EMinorCore.Tag($0) }
    }
}
