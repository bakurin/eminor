import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct LocalInlineStructureTests {
    typealias Kind = VisualElement.Kind

    // The text of every inline element found around the marked selection, with its kind
    private static func found(_ marked: String) -> [(kind: Kind, text: String)]? {
        let (body, selection) = FormattingBlockTests.parse(marked)
        guard let elements = LocalInlineStructure.elements(around: selection, body: body) else {
            return nil
        }
        let nsBody = body as NSString
        return elements.map { ($0.kind, nsBody.substring(with: $0.range)) }
    }

    private static func texts(_ marked: String) -> [String]? {
        found(marked)?.map(\.text)
    }

    private static func slice(_ marked: String) -> String? {
        let (body, selection) = FormattingBlockTests.parse(marked)
        return LocalInlineStructure.slice(around: selection, body: body)?.text
    }

    struct TextCase: Sendable, CustomTestStringConvertible {
        let name: String
        let marked: String
        let texts: [String]

        var testDescription: String { name }
    }

    static let edgeCases: [TextCase] = [
        TextCase(name: "a plain paragraph", marked: "a ‸**b** *c*", texts: ["**b**", "*c*"]),
        TextCase(
            name: "a second paragraph of an item is not code",
            marked: "- a\n\n  **b** ‸c\n  *d*",
            texts: ["**b**", "*d*"]
        ),
        TextCase(
            name: "a deeper second paragraph",
            marked: "1. a\n\n    **b** ‸c",
            texts: ["**b**"]
        ),
        TextCase(
            name: "a tab continuation line",
            marked: "- a\n\n\tfoo *b‸*",
            texts: ["*b*"]
        ),
        TextCase(
            name: "a tab split by the strip column",
            marked: "  - a\n\tfoo *b‸*",
            texts: ["*b*"]
        ),
        TextCase(
            name: "a numbered item that cannot interrupt a paragraph",
            marked: "para **p**\n2. x *y‸*",
            texts: ["**p**", "*y*"]
        ),
        TextCase(
            name: "a reference link with its definition far away",
            marked: "‸[a][id] text\n\nmiddle\n\nother\n\n[id]: x.md",
            texts: ["[a][id]"]
        ),
        TextCase(
            name: "a definition nested in an item",
            marked: "‸[a][id]\n\n- [id]: https://x.example",
            texts: ["[a][id]"]
        ),
        TextCase(name: "a shortcut reference", marked: "see ‸[id]\n\n[id]: x.md", texts: ["[id]"]),
        TextCase(name: "no definition, no link", marked: "see ‸[id]", texts: []),
        TextCase(name: "an element at the start of the note", marked: "‸**a** b", texts: ["**a**"]),
        TextCase(name: "an element at the end of the note", marked: "b *a‸*", texts: ["*a*"]),
        TextCase(name: "CRLF lines", marked: "a\r\n**b‸**\r\nc *d*", texts: ["**b**", "*d*"]),
        TextCase(name: "emoji before an element", marked: "😀 é **b‸** e\u{301}", texts: ["**b**"]),
        TextCase(name: "a selection over two blocks", marked: "«*a*\n\n**b**»", texts: ["*a*", "**b**"]),
        TextCase(name: "a heading", marked: "# t **b‸**", texts: ["**b**"]),
        TextCase(name: "a setext heading", marked: "t *b‸*\n====", texts: ["*b*"]),
        TextCase(name: "a line inside a fence", marked: "```\n**a‸**\n```", texts: []),
        TextCase(name: "indented code", marked: "text\n\n    **a‸**", texts: []),
        TextCase(name: "a blank line", marked: "*a*\n‸\n*b*", texts: []),
    ]

    @Test(arguments: edgeCases)
    func findsTheElementsAroundTheSelection(_ testCase: TextCase) throws {
        let texts = try #require(Self.texts(testCase.marked))
        #expect(texts == testCase.texts)
    }

    @Test
    func reportsTheKindOfEachElement() throws {
        let kinds = try #require(Self.found("‸**a** *b* ~~c~~ `d` [e](f)"))
        #expect(kinds.map(\.kind) == [.strong, .emphasis, .strikethrough, .inlineCode, .link])
    }

    @Test
    func includesALazyQuoteContinuation() throws {
        let text = try #require(Self.slice("> foo *a*\nbar *b‸*\n\nnext"))
        #expect(text == "> foo *a*\nbar *b*\n")
    }

    @Test
    func doesNotAppendAnUnusedDefinition() throws {
        let text = try #require(Self.slice("‸[a][id]\n\n[id]: x.md\n[zz]: y.md"))
        #expect(text.contains("[id]: x.md"))
        #expect(!text.contains("[zz]"))
    }

    @Test
    func keepsTheSliceToTheCursorsItemInAListWithoutBlankLines() throws {
        let lines = (0..<10_000).map { "- item \($0) *x*" }
        let middle = lines[0..<5_000].joined(separator: "\n").utf16.count + 1 + 3
        let body = lines.joined(separator: "\n")
        let slice = try #require(
            LocalInlineStructure.slice(around: NSRange(location: middle, length: 0), body: body)
        )
        #expect(slice.text == "- item 5000 *x*\n")
    }

    @Test
    func keepsTheSliceToTheCursorsParagraphInAQuoteWithoutBlankLines() throws {
        let lines = (0..<10_000).map { "> para \($0) **x**\n>" }
        let body = lines.joined(separator: "\n")
        let middle = lines[0..<5_000].joined(separator: "\n").utf16.count + 1 + 4
        let slice = try #require(
            LocalInlineStructure.slice(around: NSRange(location: middle, length: 0), body: body)
        )
        #expect(slice.text == "> para 5000 **x**\n")
    }

    @Test
    func neverExceedsTheCapAroundALongParagraph() throws {
        let lines = (0..<10_000).map { "line \($0) *x*" }
        let body = lines.joined(separator: "\n")
        let middle = lines[0..<5_000].joined(separator: "\n").utf16.count + 1 + 2
        let selection = NSRange(location: middle, length: 0)
        let slice = try #require(LocalInlineStructure.slice(around: selection, body: body))
        #expect(slice.text.utf8.count <= LocalInlineStructure.maxSliceBytes)
        #expect(slice.text.contains("line 5000 *x*"))
        let elements = try #require(LocalInlineStructure.elements(around: selection, body: body))
        let nsBody = body as NSString
        #expect(elements.allSatisfy { nsBody.substring(with: $0.range) == "*x*" })
    }

    @Test
    func givesNilWhenTheSelectionsLinesExceedTheCap() {
        let body = String(repeating: "word ", count: 10_000)
        #expect(
            LocalInlineStructure.elements(around: NSRange(location: 0, length: body.utf16.count), body: body) == nil
        )
        let list = (0..<10_000).map { "- item \($0)" }.joined(separator: "\n")
        #expect(
            LocalInlineStructure.elements(around: NSRange(location: 0, length: list.utf16.count), body: list) == nil
        )
    }

    @Test
    func readsNothingFromACaretOutsideTheBody() {
        #expect(LocalInlineStructure.elements(around: NSRange(location: 99, length: 0), body: "a") == [])
    }

    // Bodies with a lone CR or a NUL are left out: the line reader and Visual treat them differently
    // by design
    private static let excludedFragments: Set<String> = ["\r", "\0"]

    private static func randomBody(seed: UInt64) -> String {
        var generator = SeededGenerator(seed: seed)
        let pool = MarkdownStylerRobustnessTests.fragments.filter {
            !excludedFragments.contains($0) && !$0.contains("\t") && !$0.contains("| a | b |")
        }
        let count = Int.random(in: 1...40, using: &generator)
        var body = ""
        for _ in 0..<count {
            body += pool.randomElement(using: &generator) ?? ""
        }
        return body
    }

    private struct Shape: Equatable {
        let kind: Kind
        let range: NSRange
        let markerRanges: [NSRange]
        let contentRange: NSRange
        let showsSource: Bool

        init(_ element: VisualElement) {
            kind = element.kind
            range = element.range
            markerRanges = element.markerRanges
            contentRange = element.contentRange
            showsSource = element.showsSource
        }
    }

    // The whole-note styling drops the inline elements of a multi-line paragraph outside any container whose first
    // line is indented, and of a paragraph right after a link reference definition; the local parse finds them, as
    // CommonMark does
    private static func isInParagraphTheWholeNoteStylingDrops(_ index: Int, in document: LineStructure.Document) -> Bool
    {
        var top = index
        while top > 0, document.lines[top].role.joinsBlockAbove {
            top -= 1
        }
        let line = document.lines[top]
        if top > 0, document.lines[top - 1].role == .definition {
            return true
        }
        return !line.isInList && line.prefix.quoteLevel == 0 && line.prefix.leadingColumns > 0
    }

    @Test(arguments: Array(UInt64(1)...UInt64(300)))
    func agreesWithAWholeNoteParseOnInlineElements(seed: UInt64) throws {
        let body = Self.randomBody(seed: seed)
        let whole = MarkdownStyler().style(body).visual.elements.filter(\.kind.isInline)
        let document = LineStructure.scan(body, through: body.utf16.count)
        let lineRoles: [LineStructure.Role] = [.text, .continuation, .heading]
        for (index, line) in document.lines.enumerated() where lineRoles.contains(line.role) {
            if Self.isInParagraphTheWholeNoteStylingDrops(index, in: document) {
                continue
            }
            let width = line.contentEnd - line.start
            let carets = [line.start, line.start + width / 2, line.contentEnd]
            let selections =
                carets.map { NSRange(location: $0, length: 0) } + [NSRange(location: line.start, length: width)]
            let lineRange = NSRange(location: line.start, length: line.end - line.start)
            let expected = whole.filter { NSIntersectionRange($0.range, lineRange).length > 0 }.map(Shape.init)
            for selection in selections {
                let local = try #require(LocalInlineStructure.elements(around: selection, body: body))
                let actual = local.filter { NSIntersectionRange($0.range, lineRange).length > 0 }.map(Shape.init)
                #expect(actual == expected, "seed \(seed), selection \(selection), body \(body.debugDescription)")
            }
        }
    }
}
