import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct PreviewRendererBlockTests {
    typealias Piece = MarkdownStylerBlockTests.Piece

    struct TextCase: Sendable, CustomTestStringConvertible {
        let body: String
        let expected: String

        init(_ body: String, _ expected: String) {
            self.body = body
            self.expected = expected
        }

        var testDescription: String {
            body.debugDescription
        }
    }

    private func render(_ body: String) -> PreviewDocument {
        PreviewRenderer().render(body)
    }

    private func substrings(_ document: PreviewDocument) -> [String] {
        let text = document.text as NSString
        return document.blocks.map { text.substring(with: $0.displayRange) }
    }

    @Test(arguments: [
        TextCase("- a\n- b", "• a\n• b"),
        TextCase("* a\n+ b", "• a\n• b"),
        TextCase("- a\n  - b\n    - c\n      - d\n        - e", "• a\n◦ b\n▪ c\n• d\n◦ e"),
        TextCase("1. a\n1. b\n1. c", "1. a\n2. b\n3. c"),
        TextCase("3. a\n4. b", "3. a\n4. b"),
        TextCase("0. a\n0. b", "0. a\n1. b"),
        TextCase("1) a\n2) b", "1) a\n2) b"),
        TextCase("10. a\n11. b", "10. a\n11. b"),
        TextCase("1. a\n   - b", "1. a\n◦ b"),
        TextCase("- a\n\n  more\n- b", "• a\nmore\n• b"),
        TextCase("-", "• "),
        TextCase("- - a", "• ◦ a"),
        TextCase("- a\n  b", "• a\u{2028}b"),
    ])
    func listText(_ example: TextCase) {
        let text = render(example.body).text.replacingOccurrences(of: "\u{FFFC}", with: "")
        expectSameBytes(text, example.expected)
    }

    @Test(arguments: [
        TextCase("> a\n> b", "a\u{2028}b"),
        TextCase("> a\n>\n> b", "a\nb"),
        TextCase("> > a", "a"),
        TextCase("> # h\n> text", "h\ntext"),
        TextCase("---", ""),
        TextCase("a\n\n***\n\nb", "a\n\nb"),
        TextCase("<div>\n  x\n</div>", "<div>\u{2028}  x\u{2028}</div>"),
        TextCase("> <b>\n> x", "<b>\u{2028}x"),
        TextCase("```\ncode\n```", "code"),
        TextCase("```swift\nlet a = 1\nlet b = 2\n```", "let a = 1\u{2028}let b = 2"),
        TextCase("```\n```", ""),
        TextCase("```\na\n\nb\n```", "a\u{2028}\u{2028}b"),
        TextCase("    indented\n    more", "indented\u{2028}more"),
        TextCase("- ```\n  x\n  ```", "• x"),
        TextCase("> ```\n> x\n> ```", "x"),
    ])
    func blockText(_ example: TextCase) {
        expectSameBytes(render(example.body).text, example.expected)
    }

    @Test func taskItemsShowCheckboxSymbols() {
        let document = render("- [ ] open\n- [x] done\n- [X] also")
        expectSameBytes(document.text, "\u{FFFC} open\n\u{FFFC} done\n\u{FFFC} also")
        #expect(document.checkboxes.map(\.displayOffset) == [0, 7, 14])
        #expect(document.checkboxes.map(\.source.isChecked) == [false, true, true])
    }

    @Test func checkboxSourceRangesToggleTheRightMarker() throws {
        let body = "- [ ] one\n1. [x] two\n\n- a\n  - [ ] three"
        let document = render(body)
        #expect(document.checkboxes.count == 3)
        let source = body as NSString
        #expect(
            document.checkboxes.map { source.substring(with: $0.source.range) } == ["[ ]", "[x]", "[ ]"]
        )
        let edit = try #require(document.checkboxes[2].source.toggle(in: body))
        let toggled = source.replacingCharacters(in: edit.range, with: edit.replacement)
        expectSameBytes(toggled, "- [ ] one\n1. [x] two\n\n- a\n  - [x] three")
    }

    @Test func checkboxSourceRangesUseUTF16Offsets() throws {
        let body = "😀 é\n\n- [ ] 😀"
        let document = render(body)
        let checkbox = try #require(document.checkboxes.first)
        #expect((body as NSString).substring(with: checkbox.source.range) == "[ ]")
    }

    @Test(arguments: [
        ("> - [ ] a", "\u{FFFC} a", false), ("> - [x] a", "\u{FFFC} a", true), ("> > 1. [X]   a", "\u{FFFC} a", true),
    ])
    func aTaskItemInsideABlockQuoteIsACheckbox(body: String, display: String, isChecked: Bool) throws {
        let document = render(body)
        expectSameBytes(document.text, display)
        let checkbox = try #require(document.checkboxes.first)
        #expect(checkbox.source.isChecked == isChecked)
        #expect((body as NSString).substring(with: checkbox.source.range).count == 3)
        #expect(checkbox.source.toggle(in: body) != nil)
    }

    @Test(arguments: ["> - [ ]", "> - [ ]x", "> - [] a", "> - [y] a"])
    func aQuotedMarkerWithoutTextAfterItStaysText(body: String) {
        #expect(render(body).checkboxes.isEmpty)
    }

    @Test func textThatLooksLikeACheckboxIsNotOne() {
        let document = render("- a [ ] b\n- [] c\n- [y] d")
        #expect(document.checkboxes.isEmpty)
    }

    @Test func containerDepthsAndMarkerWidths() {
        let document = render("> a\n>\n> > b\n\n- c\n  - d\n\n  e\n\n- > f")
        #expect(substrings(document) == ["a", "b", "• c", "◦ d", "e", "• f"])
        #expect(document.blocks.map(\.quoteDepth) == [1, 2, 0, 0, 0, 1])
        #expect(document.blocks.map(\.listDepth) == [0, 0, 1, 2, 1, 1])
        #expect(document.blocks.map(\.markerWidth) == [0, 0, 2, 2, 0, 2])
    }

    struct GapCase: Sendable, CustomTestStringConvertible {
        let body: String
        let separated: [Bool]

        init(_ body: String, _ separated: [Bool]) {
            self.body = body
            self.separated = separated
        }

        var testDescription: String {
            body.debugDescription
        }
    }

    @Test(arguments: [
        GapCase("# h\n\n- [x] a\n- [ ] b\n- c\n\nd", [true, false, false, true, true]),
        GapCase("- a\n\n- b\n- c", [true, true, true]),
        GapCase("- a\n\n  b\n- c", [true, true, true]),
        GapCase("- a\n  b\n- c", [false, true]),
        GapCase("1. a\n2. b\n\n3. c", [true, true, true]),
        GapCase("> - a\n> - b\n>\n> c", [false, true, true]),
        GapCase("> - a\n>\n> - b", [true, true]),
        GapCase("- a\n  - b\n  - c\n- d", [false, false, false, true]),
        GapCase("- a\n  - b\n\n  - c\n- d", [false, true, false, true]),
        GapCase("- a\n  ```\n  x\n  ```\n- b", [false, false, true]),
        GapCase("- a\n- b\n\n* c\n* d", [false, true, false, true]),
        GapCase("-\n- a", [false, true]),
        GapCase("-\n\n- a", [true, true]),
        GapCase("- a\r\n- b\r\n\r\n- c", [true, true, true]),
        GapCase("- a\n  > b\n- c", [false, false, true]),
    ])
    func blocksOfATightListHaveNoGapBetweenThem(gapCase: GapCase) {
        let document = render(gapCase.body)
        #expect(document.blocks.map(\.isSeparatedFromNext) == gapCase.separated)
    }

    @Test func nestedMarkersAddUp() {
        let document = render("- - a")
        #expect(document.blocks.map(\.markerWidth) == [4])
        #expect(document.blocks.map(\.listDepth) == [2])
    }

    @Test func blockKinds() {
        let document = render("# h\n\n---\n\n```\nc\n```\n\n<p>x</p>\n\ntext")
        #expect(
            document.blocks.map(\.kind) == [.heading(level: 1), .thematicBreak, .codeBlock, .paragraph, .paragraph]
        )
    }

    @Test func listMarkersAndQuotesCarryKinds() {
        let document = render("> - a")
        let text = document.text as NSString
        let pieces = document.runs.filter { !$0.kinds.isEmpty }.map { Piece($0.kinds, text.substring(with: $0.range)) }
        #expect(pieces == [Piece([.blockquote, .listMarker], "• "), Piece(.blockquote, "a")])
    }

    @Test func codeBlocksAreTintedAndHighlighted() {
        let document = render("```swift\nlet a = 1 // x\n```\n\nafter")
        let text = document.text as NSString
        let pieces = document.runs.filter { !$0.kinds.isEmpty }.map { Piece($0.kinds, text.substring(with: $0.range)) }
        #expect(
            pieces == [
                Piece([.codeBlock, .codeKeyword], "let"),
                Piece(.codeBlock, " a = "),
                Piece([.codeBlock, .codeNumber], "1"),
                Piece(.codeBlock, " "),
                Piece([.codeBlock, .codeComment], "// x"),
            ]
        )
    }

    @Test func codeHighlightingUsesUTF16OffsetsAfterWideText() {
        let document = render("```swift\n// 😀 é\nlet a = 1\n```")
        let text = document.text as NSString
        let keywords = document.runs.filter { $0.kinds.contains(.codeKeyword) }
        #expect(keywords.map { text.substring(with: $0.range) } == ["let"])
    }

    @Test func unfencedCodeHasNoHighlighting() {
        let document = render("    let a = 1")
        #expect(document.runs.allSatisfy { $0.kinds == .codeBlock })
    }

    @Test func sourceRangesOfLeafBlocks() {
        let body = "# h\n\n- a\n- b\n\n> q\n\n```\nc\n```\n\n---\n\ntext"
        let document = render(body)
        let source = body as NSString
        #expect(
            document.blocks.map { source.substring(with: $0.sourceRange) }
                == ["# h", "a", "b", "q", "```\nc\n```", "---", "text"]
        )
    }

    @Test func blocksAreOrderedAndDoNotOverlap() {
        let document = render("- a\n  > b\n  ```\n  c\n  ```\n- [ ] d\n\n---\n\n1. e")
        var end = 0
        for block in document.blocks {
            #expect(block.displayRange.location >= end)
            end = NSMaxRange(block.displayRange)
        }
        #expect(end <= (document.text as NSString).length)
    }

    @Test func crlfBodies() {
        let document = render("- [ ] a\r\n- b\r\n\r\n```\r\nx\r\ny\r\n```")
        expectSameBytes(document.text, "\u{FFFC} a\n• b\nx\u{2028}y")
    }
}
