import Foundation
import Testing

@testable import EMinorCore

struct VisualMarkupBlockTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let body: String
        let kind: VisualElement.Kind
        let element: String
        let markers: [String]
        let content: String
        let showsSource: Bool

        init(
            _ body: String,
            _ kind: VisualElement.Kind,
            element: String,
            markers: [String],
            content: String,
            showsSource: Bool = false
        ) {
            self.body = body
            self.kind = kind
            self.element = element
            self.markers = markers
            self.content = content
            self.showsSource = showsSource
        }

        var testDescription: String { body.debugDescription }
    }

    private func text(_ range: NSRange, in body: String) -> String {
        (body as NSString).substring(with: range)
    }

    private func visual(_ body: String) -> VisualMarkup {
        MarkdownStyler().style(body).visual
    }

    private func quoteLines(_ body: String) -> [VisualElement] {
        visual(body).elements.filter {
            if case .quoteLine = $0.kind { return true }
            return false
        }
    }

    private func check(_ testCase: Case) throws {
        let elements = visual(testCase.body).elements
        let element = try #require(elements.first { $0.kind == testCase.kind })
        #expect(text(element.range, in: testCase.body) == testCase.element)
        #expect(element.markerRanges.map { text($0, in: testCase.body) } == testCase.markers)
        #expect(text(element.contentRange, in: testCase.body) == testCase.content)
        #expect(element.showsSource == testCase.showsSource)
    }

    // MARK: Headings

    static let headingCases: [Case] = [
        Case("# a", .heading(level: 1), element: "# a", markers: ["# "], content: "a"),
        Case("### a b", .heading(level: 3), element: "### a b", markers: ["### "], content: "a b"),
        Case("###### a", .heading(level: 6), element: "###### a", markers: ["###### "], content: "a"),
        Case("#   a", .heading(level: 1), element: "#   a", markers: ["#   "], content: "a"),
        Case("# a #", .heading(level: 1), element: "# a #", markers: ["# ", " #"], content: "a"),
        Case("## a ##  ", .heading(level: 2), element: "## a ##  ", markers: ["## ", " ##  "], content: "a"),
        Case("# a#", .heading(level: 1), element: "# a#", markers: ["# "], content: "a#"),
        Case("# ", .heading(level: 1), element: "# ", markers: ["# "], content: "", showsSource: true),
        Case("#", .heading(level: 1), element: "#", markers: ["#"], content: "", showsSource: true),
        Case("# #", .heading(level: 1), element: "# #", markers: ["# ", "#"], content: "", showsSource: true),
        Case("x\n\n# 😀 é\n\ny", .heading(level: 1), element: "# 😀 é", markers: ["# "], content: "😀 é"),
        Case("# a\r\nb", .heading(level: 1), element: "# a", markers: ["# "], content: "a"),
    ]

    @Test(arguments: headingCases)
    func atxHeadingHasItsMarkers(_ testCase: Case) throws {
        try check(testCase)
    }

    static let setextCases: [Case] = [
        Case("a\n===", .setextHeading(level: 1), element: "a\n===", markers: ["==="], content: "a"),
        Case("a\n---", .setextHeading(level: 2), element: "a\n---", markers: ["---"], content: "a"),
        Case("a\nb\n---", .setextHeading(level: 2), element: "a\nb\n---", markers: ["---"], content: "a\nb"),
        Case("a\r\n===\r\n", .setextHeading(level: 1), element: "a\r\n===", markers: ["==="], content: "a"),
    ]

    @Test(arguments: setextCases)
    func setextHeadingHidesItsUnderline(_ testCase: Case) throws {
        try check(testCase)
    }

    @Test(arguments: ["a\n-", "a\n-  ", "- a\n  - ", "a\n-\n-"])
    func aLoneDashUnderTextMakesNoHeading(_ body: String) {
        let kinds = visual(body).elements.map(\.kind)
        #expect(!kinds.contains(.setextHeading(level: 2)))
    }

    @Test func aTextLineFollowedByDashesIsAHeadingNotABreak() {
        let kinds = visual("text\n---\n\n---\n").elements.map(\.kind)
        #expect(kinds == [.setextHeading(level: 2), .thematicBreak])
    }

    // MARK: Thematic breaks

    @Test(arguments: ["---", "***", "___", "- - -", "  ***  "])
    func thematicBreakIsOneElementThatIsDrawn(_ rule: String) throws {
        let body = "a\n\n\(rule)\n\nb"
        let elements = visual(body).elements
        let element = try #require(elements.first)
        #expect(elements.count == 1)
        #expect(element.kind == .thematicBreak)
        #expect(!element.showsSource)
        #expect(element.markerRanges == [element.range])
        #expect(
            text(element.range, in: body).trimmingCharacters(in: .whitespaces)
                == rule.trimmingCharacters(in: .whitespaces)
        )
    }

    @Test func noteThatStartsWithAThematicBreak() throws {
        let element = try #require(visual("---\ntext").elements.first)
        #expect(element.kind == .thematicBreak)
        #expect(element.range == NSRange(location: 0, length: 3))
    }

    // MARK: Quotes

    @Test(arguments: [
        ("> a", [1], ["> "], ["a"]),
        (">a", [1], [">"], ["a"]),
        ("> a\n> b", [1, 1], ["> ", "> "], ["a", "b"]),
        ("> > a", [2], ["> > "], ["a"]),
        ("> a\n> > b\n> c", [1, 2, 1], ["> ", "> > ", "> "], ["a", "b", "c"]),
        (">>> a", [3], [">>> "], ["a"]),
        ("> a\r\n> b\r\n", [1, 1], ["> ", "> "], ["a", "b"]),
        ("> 😀\n> e\u{301}", [1, 1], ["> ", "> "], ["😀", "e\u{301}"]),
    ])
    func quoteLinesHaveTheirPrefixAndLevel(
        _ body: String,
        _ levels: [Int],
        _ markers: [String],
        _ contents: [String]
    ) {
        let elements = quoteLines(body)
        #expect(elements.map(\.kind) == levels.map { .quoteLine(level: $0) })
        #expect(elements.map { $0.markerRanges.map { text($0, in: body) }.joined() } == markers)
        #expect(elements.map { text($0.contentRange, in: body) } == contents)
        #expect(elements.allSatisfy { !$0.showsSource })
    }

    @Test func lazyContinuationLineKeepsTheLevelAboveAndHasNoMarker() {
        let body = "> > a\nb\n> c"
        let elements = quoteLines(body)
        #expect(elements.map(\.kind) == [.quoteLine(level: 2), .quoteLine(level: 2), .quoteLine(level: 1)])
        #expect(elements.map { $0.markerRanges.count } == [1, 0, 1])
        #expect(text(elements[1].range, in: body) == "b")
    }

    @Test(arguments: [">", "> ", "> >", ">\n> a"])
    func quoteLineWithOnlyMarkersShowsItsSource(_ body: String) throws {
        let element = try #require(quoteLines(body).first)
        #expect(element.showsSource)
        #expect(element.contentRange.length == 0)
    }

    @Test func quotedCodeIsNotReadAsNestedQuote() {
        let kinds = quoteLines("> ```\n> > x\n> ```").map(\.kind)
        #expect(kinds == [.quoteLine(level: 1), .quoteLine(level: 1), .quoteLine(level: 1)])
    }

    @Test func quoteInsideAListItemHasItsOwnPrefix() {
        let body = "- > a\n  > b"
        let quotes = quoteLines(body)
        #expect(quotes.map { $0.markerRanges.map { text($0, in: body) } } == [["> "], ["> "]])
    }

    // MARK: List items

    static let itemCases: [Case] = [
        Case("- a", .bulletItem(level: 1), element: "- a", markers: ["-"], content: "a"),
        Case("* a", .bulletItem(level: 1), element: "* a", markers: ["*"], content: "a"),
        Case("+ a", .bulletItem(level: 1), element: "+ a", markers: ["+"], content: "a"),
        Case("-   a", .bulletItem(level: 1), element: "-   a", markers: ["-"], content: "a"),
        Case("- ", .bulletItem(level: 1), element: "- ", markers: ["-"], content: "", showsSource: true),
        Case("-", .bulletItem(level: 1), element: "-", markers: ["-"], content: "", showsSource: true),
        Case("1. a", .numberedItem(level: 1), element: "1. a", markers: [], content: "a"),
        Case("12) a", .numberedItem(level: 1), element: "12) a", markers: [], content: "a"),
        Case("- 😀 e\u{301}", .bulletItem(level: 1), element: "- 😀 e\u{301}", markers: ["-"], content: "😀 e\u{301}"),
        Case("- a\r\n- b\r\n", .bulletItem(level: 1), element: "- a", markers: ["-"], content: "a"),
    ]

    @Test(arguments: itemCases)
    func listItemHasItsMarkerAndContent(_ testCase: Case) throws {
        try check(testCase)
    }

    @Test(arguments: [("- a", 2), ("-   a", 4), ("1. a", 3), ("- [ ] a", 6), ("- [x]   a", 8), ("-\n  a", 1)])
    func textStartIsWhereTheItemTextBegins(_ body: String, _ expected: Int) throws {
        let element = try #require(visual(body).elements.first)
        #expect(element.textStart == expected)
    }

    @Test func nestedItemsCarryTheirLevel() {
        let body = "- a\n  - b\n    * c\n      + d\n        - e"
        let kinds = visual(body).elements.map(\.kind)
        #expect(kinds == (1...5).map { .bulletItem(level: $0) })
    }

    @Test func anIndentedItemAfterALazyContinuationIsNested() {
        let kinds = visual("- a\nlazy\n    - b\n").elements.map(\.kind)
        #expect(kinds == [.bulletItem(level: 1), .bulletItem(level: 2)])
    }

    @Test(arguments: ["- [ ] a", "- [x] a", "- [X] a", "* [ ] a"])
    func taskItemMarkerRunsFromTheBulletThroughTheCheckbox(_ body: String) throws {
        let styling = MarkdownStyler().style(body)
        let element = try #require(styling.visual.elements.first)
        let checkbox = try #require(styling.checkboxes.first)
        #expect(element.kind == .taskItem(level: 1, checkbox: checkbox))
        #expect(element.markerRanges.map { text($0, in: body) } == [String(body.dropLast(2))])
        #expect(text(checkbox.range, in: body) == String(body.dropFirst(2).dropLast(2)))
        #expect(text(element.contentRange, in: body) == "a")
    }

    @Test func numberedTaskKeepsItsNumberVisible() throws {
        let body = "1. [x] a"
        let element = try #require(visual(body).elements.first)
        guard case .taskItem(1, let checkbox) = element.kind else {
            Issue.record("not a task item")
            return
        }
        #expect(checkbox.isChecked)
        #expect(element.markerRanges.map { text($0, in: body) } == ["[x]"])
    }

    @Test func taskWithoutTextIsAnOrdinaryBullet() throws {
        let element = try #require(visual("- [ ]").elements.first)
        #expect(element.kind == .bulletItem(level: 1))
    }

    @Test func itemsInQuotesKeepTheirOwnMarkers() {
        let body = "> - a\n> - [ ] b"
        let items = visual(body).elements.filter {
            if case .quoteLine = $0.kind { return false }
            return true
        }
        #expect(items.map { $0.markerRanges.map { text($0, in: body) } } == [["-"], ["- [ ]"]])
        #expect(items.map(\.textStart) == [4, 14])
    }

    // MARK: Blocks

    @Test func quoteAndListBlocksHaveLineRanges() {
        let body = "> a\n> b\n\n- c\n  d\n- e"
        let blocks = visual(body).blocks
        #expect(blocks.map(\.kind) == [.quote, .list])
        #expect(blocks[0].lineRanges.map { text($0, in: body) } == ["> a\n", "> b\n"])
        #expect(blocks[1].lineRanges.map { text($0, in: body) } == ["- c\n", "  d\n", "- e"])
        #expect(blocks.map(\.isLastInNote) == [false, true])
        #expect(blocks.map(\.id) == [.block(.quote, ordinal: 0), .block(.list, ordinal: 0)])
    }

    @Test(arguments: [("- a\n", true), ("- a\n\n", false), ("- a", true), ("- a\r\n", true)])
    func blockKnowsWhetherItEndsTheNote(_ body: String, _ isLast: Bool) throws {
        let block = try #require(visual(body).blocks.first)
        #expect(block.isLastInNote == isLast)
    }

    @Test func nestedContainersAreOneBlockEach() {
        let body = "> - a\n>   - b\n> > c\n\n- > d"
        let blocks = visual(body).blocks
        #expect(blocks.map(\.kind) == [.quote, .list, .list, .quote])
        #expect(
            blocks.map(\.id) == [
                .block(.quote, ordinal: 0), .block(.list, ordinal: 0), .block(.list, ordinal: 1),
                .block(.quote, ordinal: 1),
            ]
        )
    }

    @Test func separateListsAreSeparateBlocks() {
        let blocks = visual("- a\n\ntext\n\n1. b\n2. c").blocks
        #expect(blocks.map(\.kind) == [.list, .list])
        #expect(blocks.map(\.id) == [.block(.list, ordinal: 0), .block(.list, ordinal: 1)])
        #expect(blocks.map { $0.lineRanges.count } == [1, 2])
    }

    // MARK: Source only

    @Test(arguments: [
        ("[a]: https://example.com\n", "[a]: https://example.com"),
        ("text\n\n[a]: u \"t\"\n", "[a]: u \"t\""),
        ("[a]: u\n\"title\"\n", "[a]: u\n\"title\""),
        ("[^1]: note\n", "[^1]: note"),
        ("<div>\nx\n</div>\n", "<div>\nx\n</div>"),
    ])
    func constructsVisualDoesNotDrawStayAsSource(_ body: String, _ source: String) {
        let ranges = visual(body).sourceOnly
        #expect(ranges.map { text($0, in: body) }.contains(source))
    }

    @Test(arguments: [
        "```\n[a]: u\n```\n",
        "para\n[a]: u\n",
        "- [a]: x is text\n  more\n",
    ])
    func definitionLookalikesInsideOtherBlocksAreNotSourceOnly(_ body: String) {
        let ranges = visual(body).sourceOnly.map { text($0, in: body) }
        #expect(!ranges.contains { $0.hasPrefix("[a]:") })
    }

    @Test func tableRowsLookingLikeDefinitionsAreNotSourceOnly() {
        let body = "[a]: b | c\n--|--\nd | e\n"
        #expect(visual(body).sourceOnly.isEmpty)
    }
}
