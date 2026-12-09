import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FrontmatterParserTests {
    struct Expected: Sendable {
        var id: String?
        var created: TimeInterval?
        var updated: TimeInterval?
        var tags: [String] = []
    }

    private static let id = "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77"
    // 2026-11-22T14:03:11Z and 2026-11-22T14:20:45Z
    private static let created: TimeInterval = 1_795_356_191
    private static let updated: TimeInterval = 1_795_357_245

    static let validFixtures: [(text: String, expected: Expected)] = [
        (
            """
            ---
            id: \(id)
            created: 2026-11-22T14:03:11Z
            updated: 2026-11-22T14:20:45Z
            tags: [work, meeting]
            ---

            # Meeting notes
            """,
            Expected(id: id, created: created, updated: updated, tags: ["work", "meeting"])
        ),
        (
            "---\nid: \"\(id.uppercased())\"\ncreated: '2026-11-22T14:03:11Z'\n---\n",
            Expected(id: id, created: created)
        ),
        ("---\ntags: [\"work\", 'meeting', \"#urgent\"]\n---\n", Expected(tags: ["work", "meeting", "urgent"])),
        ("---\ntags: [a, b,]\n---\n", Expected(tags: ["a", "b"])),
        ("---\ntags:\n  - work\n  - \"meeting\"\n---\n", Expected(tags: ["work", "meeting"])),
        ("---\ntags:\n- work\n- meeting\n---\n", Expected(tags: ["work", "meeting"])),
        ("---\ntags:\n-\n- x\n---\n", Expected(tags: ["x"])),
        ("---\ntags:\n- a\n-\n- b\n---\n", Expected(tags: ["a", "b"])),
        ("---\naliases:\n-\n- A\nid: \(id)\n---\n", Expected(id: id)),
        ("---\ntags: work, meeting  personal\n---\n", Expected(tags: ["work", "meeting", "personal"])),
        ("---\ntags: work meeting\n---\n", Expected(tags: ["work", "meeting"])),
        ("---\ntags: \"work, meeting\"\n---\n", Expected(tags: ["work", "meeting"])),
        ("---\ntags: [Work, meeting, work, MEETING]\n---\n", Expected(tags: ["Work", "meeting"])),
        ("---\ntags:\n  - Work\n  - work\n---\n", Expected(tags: ["Work"])),
        (
            "---\nid: \(id) # generated\ncreated: \"2026-11-22T14:03:11Z\" # first save\ntags: [a, b] # two\n---\n",
            Expected(id: id, created: created, tags: ["a", "b"])
        ),
        ("---\ntags: work # meeting\n---\n", Expected(tags: ["work"])),
        (
            "---\n# leading comment\n\nid: \(id)\n   \n# between\ncreated: 2026-11-22 14:03:11\n\t\n---\n",
            Expected(id: id, created: created)
        ),
        (
            "---\nmeta:\n  nested: 1\n  list:\n    - x\naliases:\n  - A\n  - B\nid: \(id)\n---\n",
            Expected(id: id)
        ),
        (
            "---\nDate created: 2024-01-01\nt\u{ED}tulo: Hola\nupdated: 2026-11-22T14:20:45Z\n---\n",
            Expected(updated: updated)
        ),
        ("---\nTags: [not valid!]\nID: nope\n---\n", Expected()),
        ("---\nsource: \"unterminated\ncount: [1, 2\n---\n", Expected()),
        (
            "---\ndescription: |\n  line one\n\n  line two\nid: \(id)\n---\n",
            Expected(id: id)
        ),
        ("---\ntags:\n  - a\n  # not this one\n  - b\n---\n", Expected(tags: ["a", "b"])),
        ("---\ntags:\n# about tags\n  - a\n\n  - b\n---\n", Expected(tags: ["a", "b"])),
        ("---\ntags:\n\t- a\n\t- b\n---\n", Expected(tags: ["a", "b"])),
        ("---\ncaf\u{E9}: 1\ncafe\u{301}: 2\nid: \(id)\n---\n", Expected(id: id)),
        ("---\nid: \(id)\n---", Expected(id: id)),
        ("---\nid:\t\(id)\ntitle:\tx\n---\n", Expected(id: id)),
        ("---\r\nid: \(id)\r\ntags:\r\n  - a\r\n---\r\n\r\nbody", Expected(id: id, tags: ["a"])),
        ("---\n---\n", Expected()),
        ("---\n\n \t\n---\n", Expected()),
    ]

    @Test(arguments: validFixtures)
    func validBlocksReadKnownValues(text: String, expected: Expected) throws {
        let frontmatter = try #require(Self.valid(text))
        #expect(frontmatter.id?.description == expected.id)
        #expect(frontmatter.created?.timeIntervalSince1970 == expected.created)
        #expect(frontmatter.updated?.timeIntervalSince1970 == expected.updated)
        #expect(frontmatter.tags.count == expected.tags.count)
        for (tag, name) in zip(frontmatter.tags, expected.tags) {
            expectSameBytes(tag.name, name)
        }
    }

    @Test(arguments: [
        "id:",
        "id: ",
        "id: \"\"",
        "id: ''",
        "id: ~",
        "id: null",
        "id: # nothing yet",
        "created:",
        "updated: ~",
        "tags:",
        "tags: []",
        "tags: [ ]",
        "tags: \"\"",
        "tags: null",
    ])
    func emptyKnownValuesCountAsMissing(line: String) throws {
        let frontmatter = try #require(Self.valid("---\n\(line)\n---\n"))
        #expect(frontmatter.id == nil)
        #expect(frontmatter.created == nil)
        #expect(frontmatter.updated == nil)
        #expect(frontmatter.tags.isEmpty)
        #expect(frontmatter.entries.count == 1)
    }

    @Test func entriesGroupFieldLinesAndTrivia() throws {
        let text = """
            ---
            # comment
            id: \(Self.id)

            description: |
              one

              two
            # trailing comment
            tags:
              - a
            ---

            """
        let frontmatter = try #require(Self.valid(text))
        let expected: [Frontmatter.Entry] = [
            .trivia(Line("# comment", ending: .lf)),
            .field(name: "id", lines: [Line("id: \(Self.id)", ending: .lf)]),
            .trivia(Line("", ending: .lf)),
            .field(
                name: "description",
                lines: [
                    Line("description: |", ending: .lf),
                    Line("  one", ending: .lf),
                    Line("", ending: .lf),
                    Line("  two", ending: .lf),
                ]
            ),
            .trivia(Line("# trailing comment", ending: .lf)),
            .field(name: "tags", lines: [Line("tags:", ending: .lf), Line("  - a", ending: .lf)]),
        ]
        #expect(frontmatter.entries == expected)
        #expect(frontmatter.opening == Line("---", ending: .lf))
        #expect(frontmatter.closing == Line("---", ending: .lf))
        #expect(frontmatter.separator == nil)
    }

    @Test(arguments: [
        ("Date created", "Date created: 2024-01-01"),
        ("t\u{ED}tulo", "t\u{ED}tulo: Hola"),
        ("Tags", "Tags: [a]"),
        ("key.with.dots", "key.with.dots:"),
        ("url", "url: https://example.com"),
    ])
    func obsidianPropertyNamesAreKeys(name: String, line: String) throws {
        let frontmatter = try #require(Self.valid("---\n\(line)\n---\n"))
        guard case .field(let fieldName, _) = frontmatter.entries.first else {
            Issue.record("expected a field")
            return
        }
        expectSameBytes(fieldName, name)
    }

    @Test(arguments: ["'quoted': x", "\"quoted\": x", "[a]: x", "{a}: x", "-a: x", ": x", "a:b: c"])
    func linesOutsideTheKeyLineRulesAreNotKeys(line: String) {
        guard case .absent = Frontmatter.parse("---\n\(line)\n---\n") else {
            Issue.record("expected no frontmatter when the first line is not a key")
            return
        }
        guard case .invalid(let error, _, _) = Frontmatter.parse("---\nid: \(Self.id)\n\(line)\n---\n") else {
            Issue.record("expected invalid frontmatter after a key")
            return
        }
        #expect(error == .unexpectedLine(line: 3))
    }

    @Test(arguments: [
        ("---\nid: x\n---\n\nbody\n", "body\n"),
        ("---\nid: x\n---\n\n\nbody", "\nbody"),
        ("---\nid: x\n---\n \t\nbody", "body"),
        ("---\nid: x\n---\nbody", "body"),
        ("---\r\nid: x\r\n---\r\n\r\nbody\r\n", "body\r\n"),
        ("---\nid: x\n---", ""),
        ("---\nid: x\n---\n", ""),
        ("---\nid: x\n---\n\n", ""),
    ])
    func bodyStartsAfterAtMostOneSeparator(text: String, body: String) {
        switch Frontmatter.parse(text[...]) {
        case .valid(_, let bodyStart), .invalid(_, let bodyStart, _):
            expectSameBytes(String(text[bodyStart...]), body)
        case .absent:
            Issue.record("expected frontmatter")
        }
    }

    @Test func separatorAndClosingKeepTheirLines() throws {
        let frontmatter = try #require(Self.valid("---\r\ntitle: x\r\n---\r\n  \r\nbody"))
        #expect(frontmatter.opening == Line("---", ending: .crlf))
        #expect(frontmatter.closing == Line("---", ending: .crlf))
        #expect(frontmatter.separator == Line("  ", ending: .crlf))
        let atEOF = try #require(Self.valid("---\ntitle: x\n---"))
        #expect(atEOF.closing == Line("---", ending: nil))
        #expect(atEOF.separator == nil)
    }

    @Test(arguments: [
        "",
        "---",
        "---\n",
        "--- \nid: x\n---\n",
        "---\t\nid: x\n---\n",
        "---\nid: x\n",
        "---\nid: x\n--- \n",
        "---\nSome text\n---\n",
        "---\n\n# comment\nSome text\n---\n",
        "---\n# only a comment\n---\n",
        "---\n# Title\n---\ntext\n",
        "---\n\n# Slide 1\n\n---\n\n# Slide 2\n\nMore\n",
        "---\n  # indented comment\n---\n",
        "---\n- item\nid: x\n---\n",
        "---\n  indented: x\n---\n",
        "---\nid:x\n---\n",
        "# Title\n---\nid: x\n---\n",
        "\n---\nid: x\n---\n",
        "plain body",
    ])
    func nonFrontmatterIsAbsent(text: String) {
        guard case .absent = Frontmatter.parse(text[...]) else {
            Issue.record("expected no frontmatter")
            return
        }
    }

    @Test(arguments: [
        ("---\npinned: true\n---\n", true),
        ("---\npinned: True\n---\n", true),
        ("---\npinned: TRUE\n---\n", true),
        ("---\npinned: true # note\n---\n", true),
        ("---\npinned:   true  \n---\n", true),
        ("---\npinned: false\n---\n", false),
        ("---\npinned: False\n---\n", false),
        ("---\npinned: FALSE\n---\n", false),
        ("---\npinned:\n---\n", false),
        ("---\npinned: \"\"\n---\n", false),
        ("---\npinned: ''\n---\n", false),
        ("---\npinned: ~\n---\n", false),
        ("---\npinned: null\n---\n", false),
        ("---\nid: \(id)\n---\n", false),
        ("---\nPinned: true\n---\n", false),
    ])
    func pinnedReadsAsABoolean(text: String, isPinned: Bool) throws {
        let frontmatter = try #require(Self.valid(text))
        #expect(frontmatter.isPinned == isPinned)
    }

    @Test(arguments: [
        ("---\npinned: tRuE\n---\n", FrontmatterError.Reason.invalidBoolean),
        ("---\npinned: yes\n---\n", .invalidBoolean),
        ("---\npinned: 1\n---\n", .invalidBoolean),
        ("---\npinned: 2024-01-01\n---\n", .invalidBoolean),
        ("---\npinned: \"true\"\n---\n", .invalidBoolean),
        ("---\npinned: 'false'\n---\n", .invalidBoolean),
        ("---\npinned:\n  - true\n---\n", .malformedValue),
        ("---\npinned: true\n  - x\n---\n", .malformedValue),
        ("---\npinned: \"true\n---\n", .malformedValue),
    ])
    func invalidPinnedValuesReportTheReason(text: String, reason: FrontmatterError.Reason) {
        switch Frontmatter.parse(text[...]) {
        case .invalid(let actual, _, _):
            #expect(actual == .invalidValue(key: "pinned", line: 2, reason: reason))
        default:
            Issue.record("expected invalid frontmatter")
        }
    }

    @Test(arguments: [
        ("---\nid: not-a-uuid\n---\n", FrontmatterError.invalidValue(key: "id", line: 2, reason: .invalidID)),
        ("---\nid: \(id)x\n---\n", .invalidValue(key: "id", line: 2, reason: .invalidID)),
        ("---\nid: 42\n---\n", .invalidValue(key: "id", line: 2, reason: .invalidID)),
        ("---\n# c\ncreated: 2024-13-01\n---\n", .invalidValue(key: "created", line: 3, reason: .invalidTimestamp)),
        ("---\nupdated: yesterday\n---\n", .invalidValue(key: "updated", line: 2, reason: .invalidTimestamp)),
        (
            "---\ntags: [ok, \"two words\"]\n---\n",
            .invalidValue(key: "tags", line: 2, reason: .invalidTag(.invalidCharacter(" ")))
        ),
        ("---\ntags:\n  - ok\n  - \"\"\n---\n", .invalidValue(key: "tags", line: 2, reason: .invalidTag(.empty))),
        (
            "---\ntags: work, \u{1F44D}\n---\n",
            .invalidValue(key: "tags", line: 2, reason: .invalidTag(.invalidCharacter("\u{1F44D}")))
        ),
        ("---\nid: \(id)\nid: \(id)\n---\n", .duplicateKey("id", line: 3)),
        ("---\ntitle: a\nother: b\ntitle: b\n---\n", .duplicateKey("title", line: 4)),
        ("---\ncaf\u{E9}: 1\ncaf\u{E9}: 2\n---\n", .duplicateKey("caf\u{E9}", line: 3)),
        ("---\nid: \(id)\nstray\n---\n", .unexpectedLine(line: 3)),
        ("---\nid: \(id)\nkey:value\n---\n", .unexpectedLine(line: 3)),
        ("---\nid: \(id)\n-not-an-item\n---\n", .unexpectedLine(line: 3)),
        ("---\n  # indented comment\nid: \(id)\n---\n", .valueBeforeFirstKey(line: 2)),
        ("---\n\n\t# indented comment\nid: \(id)\n---\n", .valueBeforeFirstKey(line: 3)),
        ("---\ntags: [a,\n  b]\n---\n", .invalidValue(key: "tags", line: 2, reason: .multilineFlowList)),
        ("---\ntags: [a, b\n---\n", .invalidValue(key: "tags", line: 2, reason: .malformedValue)),
        ("---\ntags: a\n  - b\n---\n", .invalidValue(key: "tags", line: 2, reason: .malformedValue)),
        ("---\ntags: [a]\n  - b\n---\n", .invalidValue(key: "tags", line: 2, reason: .malformedValue)),
        ("---\ntags:\n  - ok\n  - \"work\n---\n", .invalidValue(key: "tags", line: 2, reason: .malformedValue)),
        ("---\ntags: [a, #b]\n---\n", .invalidValue(key: "tags", line: 2, reason: .malformedValue)),
        ("---\ntags:\n  nested: x\n---\n", .invalidValue(key: "tags", line: 2, reason: .malformedValue)),
        ("---\nid: \"\(id)\n---\n", .invalidValue(key: "id", line: 2, reason: .malformedValue)),
        ("---\nid:\n  - \(id)\n---\n", .invalidValue(key: "id", line: 2, reason: .malformedValue)),
        ("---\ncreated: 2024-01-01\n  14:03\n---\n", .invalidValue(key: "created", line: 2, reason: .malformedValue)),
        ("---\r\nx: 1\r\nid: bad\r\n---\r\n", .invalidValue(key: "id", line: 3, reason: .invalidID)),
    ])
    func invalidBlocksReportTheError(text: String, error: FrontmatterError) {
        switch Frontmatter.parse(text[...]) {
        case .invalid(let actual, _, _):
            #expect(actual == error)
        case .valid:
            Issue.record("expected invalid frontmatter")
        case .absent:
            Issue.record("expected frontmatter")
        }
    }

    @Test(arguments: [
        ("---\nid: bad\n---\n\nbody\n", "body\n", true),
        ("---\nid: bad\n---\n \t", "", true),
        ("---\nid: bad\n---\nbody\n", "body\n", false),
        ("---\nid: bad\n---", "", false),
    ])
    func invalidBlockStillLocatesTheBodyAndTheSeparator(text: String, body: String, hasSeparator: Bool) {
        guard case .invalid(_, let bodyStart, let separator) = Frontmatter.parse(text[...]) else {
            Issue.record("expected invalid frontmatter")
            return
        }
        expectSameBytes(String(text[bodyStart...]), body)
        #expect(separator == hasSeparator)
    }

    @Test func structuralErrorsWinOverValueErrors() {
        guard case .invalid(let error, _, _) = Frontmatter.parse("---\nid: bad\nstray\n---\n") else {
            Issue.record("expected invalid frontmatter")
            return
        }
        #expect(error == .unexpectedLine(line: 3))
    }

    @Test(arguments: [
        ("conflict-of", true),
        ("Conflict-of", false),
        ("conflict", false),
        ("caf\u{E9}", true),
        ("cafe\u{301}", false),
        ("tags", false),
    ])
    func hasFieldComparesNamesByteForByte(name: String, isPresent: Bool) throws {
        let frontmatter = try #require(Self.valid("---\n# tags: no\nconflict-of: x\ncaf\u{E9}: y\n---\n"))
        #expect(frontmatter.hasField(named: name) == isPresent)
    }

    private static func valid(_ text: String) -> Frontmatter? {
        guard case .valid(let frontmatter, _) = Frontmatter.parse(text[...]) else {
            return nil
        }
        return frontmatter
    }
}
