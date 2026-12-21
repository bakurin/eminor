import Foundation
import Testing

@testable import EMinorCore

struct VisualMarkupCodeTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let body: String
        let lines: [String]
        let isClosed: Bool
        let isLastInNote: Bool
        let showsSource: Bool

        init(_ body: String, lines: [String], isClosed: Bool, isLastInNote: Bool, showsSource: Bool = false) {
            self.body = body
            self.lines = lines
            self.isClosed = isClosed
            self.isLastInNote = isLastInNote
            self.showsSource = showsSource
        }

        var testDescription: String { body.debugDescription }
    }

    private func codeBlocks(_ body: String) -> [VisualBlock] {
        MarkdownStyler().style(body).visual.blocks.filter {
            if case .code = $0.kind { return true }
            return false
        }
    }

    static let cases: [Case] = [
        Case(
            "```swift\nlet a = 1\n```\n",
            lines: ["```swift\n", "let a = 1\n", "```\n"],
            isClosed: true,
            isLastInNote: true
        ),
        Case("```\na\n```", lines: ["```\n", "a\n", "```"], isClosed: true, isLastInNote: true),
        Case(
            "text\n\n```\na\n```\n\nmore\n",
            lines: ["```\n", "a\n", "```\n"],
            isClosed: true,
            isLastInNote: false
        ),
        Case("```\na\nb", lines: ["```\n", "a\n", "b"], isClosed: false, isLastInNote: true),
        Case("```\na\nb\n", lines: ["```\n", "a\n", "b\n"], isClosed: false, isLastInNote: true),
        Case("```\n```\n", lines: ["```\n", "```\n"], isClosed: true, isLastInNote: true, showsSource: true),
        Case("```", lines: ["```"], isClosed: false, isLastInNote: true, showsSource: true),
        Case("~~~\na\n~~~\n", lines: ["~~~\n", "a\n", "~~~\n"], isClosed: true, isLastInNote: true),
        Case(
            "````\n```\nx\n```\n````\n",
            lines: ["````\n", "```\n", "x\n", "```\n", "````\n"],
            isClosed: true,
            isLastInNote: true
        ),
        Case("```\r\na\r\n```\r\n", lines: ["```\r\n", "a\r\n", "```\r\n"], isClosed: true, isLastInNote: true),
        Case(
            "```\n\u{1F600} e\u{301}\n```\nx",
            lines: ["```\n", "\u{1F600} e\u{301}\n", "```\n"],
            isClosed: true,
            isLastInNote: false
        ),
    ]

    @Test(arguments: cases)
    func collectsCodeBlock(_ testCase: Case) throws {
        let blocks = codeBlocks(testCase.body)
        let block = try #require(blocks.first)
        #expect(blocks.count == 1)
        let nsBody = testCase.body as NSString
        #expect(block.lineRanges.map { nsBody.substring(with: $0) } == testCase.lines)
        #expect(block.kind == .code(isClosed: testCase.isClosed))
        #expect(block.isLastInNote == testCase.isLastInNote)
        #expect(block.showsSource == testCase.showsSource)
        #expect(block.id == .block(.code, ordinal: 0))
    }

    @Test
    func numbersCodeBlocksByOrdinal() {
        let blocks = codeBlocks("```\na\n```\n\n```\nb\n```\n")
        #expect(blocks.map(\.id) == [.block(.code, ordinal: 0), .block(.code, ordinal: 1)])
    }

    @Test(arguments: ["    indented\n    code\n", "para\n\n    indented\n"])
    func indentedCodeIsSourceOnly(_ body: String) {
        let visual = MarkdownStyler().style(body).visual
        #expect(visual.blocks.isEmpty)
        let nsBody = body as NSString
        let shown = visual.sourceOnly.map { nsBody.substring(with: $0) }
        #expect(shown.contains { $0.contains("indented") })
    }

    @Test
    func fencedCodeIsNotSourceOnly() {
        let visual = MarkdownStyler().style("```\na\n```\n").visual
        #expect(visual.sourceOnly.isEmpty)
    }

    @Test
    func codeInQuoteKeepsFullLines() throws {
        let body = "> ```\n> a\n> ```\n"
        let block = try #require(codeBlocks(body).first)
        let nsBody = body as NSString
        #expect(block.lineRanges.map { nsBody.substring(with: $0) } == ["> ```\n", "> a\n", "> ```\n"])
        #expect(block.kind == .code(isClosed: true))
    }
}
