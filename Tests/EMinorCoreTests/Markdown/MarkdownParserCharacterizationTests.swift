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

    // MARK: Text nodes

    @Test(arguments: [
        "a_b c",
        "a\\_b",
        "x &amp; y",
        "see https://example.com/a_b_c and foo*bar",
    ])
    func adjacentTextIsConsolidatedIntoOneNode(_ source: String) throws {
        let paragraph = try #require(parse(source).child(at: 0) as? Paragraph)
        #expect(paragraph.childCount == 1)
        #expect(paragraph.child(at: 0) is Text)
    }

    @Test(arguments: [
        ("a\\_b", "a_b"),
        ("x &amp; y", "x & y"),
    ])
    func textDecodesEscapesAndEntitiesButItsRangeCoversTheSource(source: String, decoded: String) throws {
        let text = try #require(parse(source).child(at: 0)?.child(at: 0) as? Text)
        #expect(text.string == decoded)
        #expect(covered(text.range, in: source) == source)
    }

    private func texts(_ source: String) -> [Text] {
        descendants(of: Text.self, in: parse(source))
    }

    @Test(arguments: [
        "> a\nb https://x.y/p",
        "- a\n    b https://x.y/a_b",
    ])
    func textRangeIsShiftedOnLazyQuoteAndUnevenListLines(_ source: String) throws {
        let text = try #require(texts(source).last)
        #expect(covered(text.range, in: source) != text.string)
    }

    // The text after a backslash break keeps the line of the break and counts its columns from the start of
    // that line, so the bytes it covers are still the right ones when read from the line start
    @Test func backslashHardBreakTextStaysOnTheLineOfTheBreak() throws {
        let source = "a\\\nhttps://x.y"
        let found = texts(source)
        #expect(found.map(\.string) == ["a", "https://x.y"])
        #expect(bounds(found.last?.range) == [1, 4, 1, 15])
        #expect(covered(found.last?.range, in: source) == "https://x.y")
    }

    @Test func twoSpaceHardBreakPadsTheTextRangeWithItsTrailingBlanks() throws {
        let source = "text  \nmore"
        let text = try #require(texts(source).first)
        #expect(text.string == "text")
        #expect(covered(text.range, in: source) == "text  ")
    }

    @Test func inlineAttributesContainTheirText() throws {
        let source = "^[https://x.y/a](rel: 1)"
        let attributes = descendants(of: InlineAttributes.self, in: parse(source))
        #expect(attributes.count == 1)
        let text = try #require(attributes.first?.child(at: 0) as? Text)
        #expect(text.string == "https://x.y/a")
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

    // MARK: Code blocks

    private func codeBlock(_ source: String) -> CodeBlock? {
        descendants(of: CodeBlock.self, in: parse(source)).first
    }

    // Lines of a text that uses only LF line breaks, without terminators
    private func lines(of text: String) -> [String] {
        var result: [String] = []
        var current: [UInt8] = []
        for byte in text.utf8 {
            if byte == 0x0A {
                result.append(String(decoding: current, as: UTF8.self))
                current = []
            } else {
                current.append(byte)
            }
        }
        if !current.isEmpty {
            result.append(String(decoding: current, as: UTF8.self))
        }
        return result
    }

    @Test(arguments: [
        ("> ```py\n> x\nafter", [1, 3, 3, 6]),
        ("- ```py\n  x\n- if b", [1, 3, 3, 7]),
        ("- ```py\n  x\n\n  y\n\nafter", [1, 3, 6, 6]),
        ("> ```py\n> x\n> y\nafter", [1, 3, 4, 6]),
        ("- ```py\n  x\n  y\n- b", [1, 3, 4, 4]),
    ])
    func containerClosedFencedBlockRangeReachesTheNextLine(source: String, expected: [Int]) {
        #expect(bounds(codeBlock(source)?.range) == expected)
    }

    @Test(arguments: [
        ("> ```py\n> x", 1, 3),
        ("- ```py\n  x\n  ```", 1, 3),
        ("  ```py\n\tx\n a\n  ```", 1, 3),
    ])
    func fencedBlockRangeStartsAtTheFence(source: String, line: Int, column: Int) {
        let range = codeBlock(source)?.range
        #expect(range?.lowerBound.line == line)
        #expect(range?.lowerBound.column == column)
    }

    @Test(arguments: [
        ("> ```py\n> x\n> y\nafter", "x\ny\n"),
        ("- ```py\n  x\n  y\n- b", "x\ny\n"),
        ("```\r\nx\r\ny", "x\ny\n"),
        ("```py\nx", "x\n"),
        ("```\nx\n\n\n", "x\n\n\n"),
        ("```\n\n\n", "\n\n"),
        ("```\n```", ""),
        ("```", ""),
        ("```\nx\n    ```", "x\n    ```\n"),
        ("```\nx\n```", "x\n"),
    ])
    func codeHoldsTheContentLinesEachEndingInALineFeed(source: String, expected: String) {
        #expect(codeBlock(source)?.code == expected)
    }

    @Test func fourSpaceClosingFenceIsContentAndTheBlockStaysUnclosed() {
        let source = "```\nx\n    ```"
        #expect(bounds(codeBlock(source)?.range) == [1, 1, 3, 8])
    }

    @Test(arguments: [
        ("```js {.x}\nx\n```", "js {.x}"),
        ("```js{1,3}\nx\n```", "js{1,3}"),
        ("```py\nx", "py"),
        ("-\t```py\n\tx\n\t```", "py"),
        (">\t```py\n>\tx", "py"),
    ])
    func languageIsTheWholeInfoString(source: String, expected: String) {
        #expect(codeBlock(source)?.language == expected)
    }

    @Test(arguments: ["    x", "\tx", "```\nx\n```", "```", "- a\n\n      x"])
    func languageIsNilForIndentedCodeAndFencesWithoutInfo(_ source: String) {
        #expect(codeBlock(source) != nil)
        #expect(codeBlock(source)?.language == nil)
    }

    @Test(arguments: [
        ">\t```\n> x\nafter",
        "-\t```\n\tx\n\t```",
        "- a\n\n\t```\n\tx\n\t```",
        "-    ```\n     x\n     ```",
    ])
    func fenceWithoutInfoInAContainerHoldsOnlyTheLinesAfterIt(_ source: String) throws {
        let block = try #require(codeBlock(source))
        #expect(String(block.code.drop { $0 == " " || $0 == "\t" }) == "x\n")
        #expect(covered(block.range, in: source)?.hasPrefix("```") == true)
    }

    @Test(arguments: [
        ("    ```\n    x", "```\nx\n"),
        ("\t```\n\tx", "```\nx\n"),
        ("- a\n\n      ```\n      x", "```\nx\n"),
        (">     ```\n>     x", "```\nx\n"),
    ])
    func indentedBlockThatLooksLikeAFenceHoldsTheFenceLine(source: String, expected: String) {
        #expect(codeBlock(source)?.language == nil)
        #expect(codeBlock(source)?.code == expected)
    }

    @Test func indentedLineAfterAQuotedFenceIsItsOwnBlock() {
        let blocks = descendants(of: CodeBlock.self, in: parse("> ```py\n> x\n    ```"))
        #expect(blocks.map(\.code) == ["x\n", "```\n"])
        #expect(blocks.last?.range?.lowerBound.line == 3)
    }

    @Test(arguments: [
        ">\t```py\n>\tx\n>\t\ty",
        "  ```py\n\tx\n a\n  ```",
        "- a\n\n\t```py\n\tx\n\t```",
    ])
    func contentLinesWithoutLeadingBlanksAreSuffixesOfTheirSourceLines(_ source: String) throws {
        let block = try #require(codeBlock(source))
        let range = try #require(block.range)
        let sourceLines = lines(of: source)
        let codeLines = lines(of: block.code)
        for (index, codeLine) in codeLines.enumerated() {
            let trimmed = String(codeLine.drop { $0 == " " || $0 == "\t" })
            let sourceLine = sourceLines[range.lowerBound.line + index]
            #expect(sourceLine.hasSuffix(trimmed))
        }
        #expect(range.upperBound.line <= range.lowerBound.line + codeLines.count + 1)
    }
}

// The preview renderer relies on these list and heading behaviours
struct PreviewParserCharacterizationTests {
    private func parse(_ source: String) -> Document {
        Document(parsing: source, options: [.disableSmartOpts])
    }

    @Test(arguments: [("1. a\n2. b", 1), ("7. a\n1. b", 7), ("0. a", 0)])
    func orderedListStartNumber(_ source: String, _ expected: UInt) throws {
        let list = try #require(parse(source).child(at: 0) as? OrderedList)
        #expect(list.startIndex == expected)
    }

    @Test func setextHeadingHasLevelAndNoMarkerText() throws {
        let heading = try #require(parse("Title\n=====").child(at: 0) as? Heading)
        #expect(heading.level == 1)
        #expect(heading.plainText == "Title")
    }

    @Test func referenceDefinitionsAreNotBlocks() {
        let document = parse("[a][id]\n\n[id]: note.md")
        #expect(document.childCount == 1)
    }
}
