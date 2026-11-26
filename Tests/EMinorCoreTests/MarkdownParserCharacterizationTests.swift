import Markdown
import Testing

// These tests pin the behaviour of swift-markdown that MarkdownStyler relies on, so a library
// update that changes source positions fails here instead of silently misplacing styles.
struct MarkdownParserCharacterizationTests {
    private let options: ParseOptions = [.disableSmartOpts]

    private func parse(_ source: String, options: ParseOptions? = nil) -> Document {
        Document(parsing: source, options: options ?? self.options)
    }

    private func descendants<Node: Markup>(of type: Node.Type, in markup: Markup) -> [Node] {
        var found: [Node] = []
        for child in markup.children {
            if let node = child as? Node {
                found.append(node)
            }
            found.append(contentsOf: descendants(of: type, in: child))
        }
        return found
    }

    // Source text covered by a range, with columns read as 1-based UTF-8 byte offsets in a
    // text that uses only LF line breaks
    private func covered(_ range: SourceRange?, in source: String) -> String? {
        guard let range else { return nil }
        let bytes = Array(source.utf8)
        var lineStarts = [0]
        for (offset, byte) in bytes.enumerated() where byte == 0x0A {
            lineStarts.append(offset + 1)
        }
        guard range.lowerBound.line <= lineStarts.count, range.upperBound.line <= lineStarts.count else {
            return nil
        }
        let lower = lineStarts[range.lowerBound.line - 1] + range.lowerBound.column - 1
        let upper = lineStarts[range.upperBound.line - 1] + range.upperBound.column - 1
        guard lower <= upper, upper <= bytes.count else { return nil }
        return String(decoding: bytes[lower..<upper], as: UTF8.self)
    }

    private func bounds(_ range: SourceRange?) -> [Int]? {
        range.map { [$0.lowerBound.line, $0.lowerBound.column, $0.upperBound.line, $0.upperBound.column] }
    }

    // MARK: Columns and bounds

    @Test func columnsAreUTF8BytesAfterMultiByteText() {
        let source = "é 😀 **b** x"
        let strong = descendants(of: Strong.self, in: parse(source))
        #expect(strong.count == 1)
        #expect(covered(strong.first?.range, in: source) == "**b**")
        #expect(bounds(strong.first?.range) == [1, 9, 1, 14])
    }

    @Test func upperBoundIsExclusive() {
        let source = "ab"
        let text = descendants(of: Text.self, in: parse(source))
        #expect(bounds(text.first?.range) == [1, 1, 1, 3])
    }

    @Test func combiningMarksCountEveryScalarByte() {
        let source = "e\u{301} *x*"
        let emphasis = descendants(of: Emphasis.self, in: parse(source))
        #expect(covered(emphasis.first?.range, in: source) == "*x*")
    }

    @Test func headingEndsBeforeItsLineBreak() {
        let source = "# Title\nbody"
        let heading = descendants(of: Heading.self, in: parse(source))
        #expect(bounds(heading.first?.range) == [1, 1, 1, 8])
        #expect(covered(heading.first?.range, in: source) == "# Title")
    }

    @Test func paragraphEndsBeforeItsTrailingLineBreak() {
        let source = "text\n"
        let paragraph = descendants(of: Paragraph.self, in: parse(source))
        #expect(bounds(paragraph.first?.range) == [1, 1, 1, 5])
    }

    @Test func fencedCodeBlockEndsAfterClosingFence() {
        let source = "```\ncode\n```\nafter"
        let code = descendants(of: CodeBlock.self, in: parse(source))
        #expect(covered(code.first?.range, in: source) == "```\ncode\n```")
    }

    @Test func unclosedFenceRunsToTheEndOfTheBody() {
        let source = "```\ncode"
        let code = descendants(of: CodeBlock.self, in: parse(source))
        #expect(covered(code.first?.range, in: source) == "```\ncode")
    }

    // MARK: Line breaks and NUL

    @Test func crlfCountsOneLineBreak() {
        let source = "a\r\n**b**"
        let strong = descendants(of: Strong.self, in: parse(source))
        #expect(bounds(strong.first?.range) == [2, 1, 2, 6])
    }

    @Test func loneCRStartsANewLine() {
        let source = "a\r**b**"
        let strong = descendants(of: Strong.self, in: parse(source))
        #expect(bounds(strong.first?.range) == [2, 1, 2, 6])
    }

    @Test func nulIsReplacedByAThreeByteCharacterThatShiftsLaterColumns() {
        let source = "a\u{0}b **x**"
        let document = parse(source)
        let strong = descendants(of: Strong.self, in: document)
        // the source has `**x**` at columns 5-10; the parse sees U+FFFD (3 bytes) instead of NUL
        #expect(bounds(strong.first?.range) == [1, 7, 1, 12])
        #expect(descendants(of: Text.self, in: document).first?.string == "a\u{FFFD}b ")
    }

    // MARK: Constructs

    @Test func taskListItemsExposeTheirCheckbox() {
        let items = descendants(of: ListItem.self, in: parse("- [ ] open\n- [x] done\n- [X] upper\n- plain"))
        #expect(items.map(\.checkbox) == [.unchecked, .checked, .checked, nil])
    }

    @Test func taskListItemParagraphStartsAfterTheCheckbox() {
        let source = "- [ ] open"
        let paragraph = descendants(of: Paragraph.self, in: parse(source))
        #expect(covered(paragraph.first?.range, in: source) == "open")
    }

    @Test func strikethroughCoversItsDelimiters() {
        let source = "a ~~gone~~ b"
        let strikethrough = descendants(of: Strikethrough.self, in: parse(source))
        #expect(covered(strikethrough.first?.range, in: source) == "~~gone~~")
    }

    @Test func imageInsideALinkIsAChildOfTheLink() {
        let source = "[![alt](img.png)](note.md)"
        let document = parse(source)
        let links = descendants(of: Link.self, in: document)
        #expect(links.count == 1)
        #expect(links.first?.destination == "note.md")
        #expect(covered(links.first?.range, in: source) == source)
        let images = descendants(of: Image.self, in: document)
        #expect(images.count == 1)
        #expect(covered(images.first?.range, in: source) == "![alt](img.png)")
    }

    // MARK: Smart options

    @Test(arguments: [
        ("a -- b", "a -- b"),
        ("say \"hi\"", "say \"hi\""),
        ("https://x.com/a--b\"c", "https://x.com/a--b\"c"),
    ])
    func disableSmartOptionsKeepsPlainTextAsTyped(source: String, expected: String) {
        let text = descendants(of: Text.self, in: parse(source)).map(\.string).joined()
        #expect(text == expected)
    }

    @Test(arguments: [
        ("a -- b", "a \u{2013} b"),
        ("say \"hi\"", "say \u{201C}hi\u{201D}"),
        ("https://x.com/a--b\"c", "https://x.com/a\u{2013}b\u{201D}c"),
    ])
    func defaultOptionsRewritePlainText(source: String, expected: String) {
        let text = descendants(of: Text.self, in: parse(source, options: [])).map(\.string).joined()
        #expect(text == expected)
    }

    // MARK: Autolinks

    @Test func angleBracketAutolinkCoversItsBrackets() {
        let source = "é <https://x.com> end"
        let links = descendants(of: Link.self, in: parse(source))
        #expect(links.count == 1)
        #expect(links.first?.destination == "https://x.com")
        #expect(covered(links.first?.range, in: source) == "<https://x.com>")
    }

    @Test func bareURLsAreNotParsedAsLinks() {
        let source = "é see https://x.com and www.example.com end"
        let document = parse(source)
        #expect(descendants(of: Link.self, in: document).isEmpty)
        #expect(descendants(of: Text.self, in: document).map(\.string).joined() == source)
    }

    @Test func bareURLsBetweenAngleAutolinksStayPlainText() {
        let source = "<https://a.com> https://b.com é <https://c.com> www.d.com"
        let links = descendants(of: Link.self, in: parse(source))
        #expect(links.map { covered($0.range, in: source) } == ["<https://a.com>", "<https://c.com>"])
    }

    // MARK: Shifted positions

    @Test func emphasisOnALazyQuoteLineIsShifted() {
        let source = "> a\nb *c*"
        let emphasis = descendants(of: Emphasis.self, in: parse(source))
        #expect(emphasis.count == 1)
        #expect(covered(emphasis.first?.range, in: source) != "*c*")
        #expect(bounds(emphasis.first?.range) == [2, 5, 2, 8])
    }

    @Test func linkOnTheSecondLineOfAQuoteWithoutSpaceIsPlaced() {
        let source = ">a\n>[l](u)"
        let links = descendants(of: Link.self, in: parse(source))
        #expect(covered(links.first?.range, in: source) == "[l](u)")
    }

    @Test func emphasisInAListItemWithUnevenContinuationIsShifted() {
        let source = "- a\n    b *c*\n  d"
        let emphasis = descendants(of: Emphasis.self, in: parse(source))
        #expect(emphasis.count == 1)
        #expect(covered(emphasis.first?.range, in: source) != "*c*")
        #expect(bounds(emphasis.first?.range) == [2, 5, 2, 8])
    }

    @Test func inlinesInTableCellsAreParsedWithTheirOwnRanges() {
        let source = "| a | b |\n|---|---|\n| *c* | [l](u) |"
        let document = parse(source)
        let emphasis = descendants(of: Emphasis.self, in: document)
        let links = descendants(of: Link.self, in: document)
        #expect(covered(emphasis.first?.range, in: source) == "*c*")
        #expect(covered(links.first?.range, in: source) == "[l](u)")
    }

    @Test(arguments: [
        "| 日本 | 😀 |\n|---|---|\n| 😀 *c* | 日 [l](u) |",
        "| a \\| b | c |\n|---|---|\n| *c* | [l](u) |",
        "| a | b |\n|---|---|\n| x | *c* | [l](u) |",
    ])
    func cellPositionsAreByteAccurateAfterMultiByteTextEscapedPipesAndExtraCells(_ source: String) {
        let document = parse(source)
        let emphasis = descendants(of: Emphasis.self, in: document)
        #expect(emphasis.count == 1)
        #expect(covered(emphasis.first?.range, in: source) == "*c*")
    }
}
