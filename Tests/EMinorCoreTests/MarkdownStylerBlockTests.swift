import Foundation
import Testing

@testable import EMinorCore

struct MarkdownStylerBlockTests {
    struct Piece: Equatable, Sendable, CustomStringConvertible {
        let kinds: SpanKinds
        let text: String

        init(_ kinds: SpanKinds, _ text: String) {
            self.kinds = kinds
            self.text = text
        }

        var description: String {
            "(\(kinds.rawValue), \(text.debugDescription))"
        }
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let body: String
        let expected: [Piece]

        init(_ body: String, _ expected: [Piece]) {
            self.body = body
            self.expected = expected
        }

        var testDescription: String {
            body.debugDescription
        }
    }

    private func pieces(_ body: String) -> [Piece] {
        let nsBody = body as NSString
        return MarkdownStyler().style(body).runs
            .filter { !$0.kinds.isEmpty }
            .map { Piece($0.kinds, nsBody.substring(with: $0.range)) }
    }

    private static let heading1Syntax: SpanKinds = [.heading1, .syntax]
    private static let codeSyntax: SpanKinds = [.codeBlock, .syntax]
    private static let quoteSyntax: SpanKinds = [.blockquote, .syntax]

    // MARK: Headings

    @Test(arguments: [
        Case("# Title", [Piece(heading1Syntax, "# "), Piece(.heading1, "Title")]),
        Case("###### Six", [Piece([.heading6, .syntax], "###### "), Piece(.heading6, "Six")]),
        Case("  ## Indented", [Piece([.heading2, .syntax], "## "), Piece(.heading2, "Indented")]),
        Case(
            "## A ##",
            [Piece([.heading2, .syntax], "## "), Piece(.heading2, "A "), Piece([.heading2, .syntax], "##")]
        ),
        Case(
            "# A ###   ",
            [
                Piece(heading1Syntax, "# "), Piece(.heading1, "A "), Piece(heading1Syntax, "###"),
                Piece(.heading1, "   "),
            ]
        ),
        Case("# A#", [Piece(heading1Syntax, "# "), Piece(.heading1, "A#")]),
        Case("# A \\#", [Piece(heading1Syntax, "# "), Piece(.heading1, "A \\#")]),
        Case("# #", [Piece(heading1Syntax, "# #")]),
        Case("#", [Piece(heading1Syntax, "#")]),
        Case("# Title\nbody", [Piece(heading1Syntax, "# "), Piece(.heading1, "Title")]),
        Case("# Title\r\nbody", [Piece(heading1Syntax, "# "), Piece(.heading1, "Title")]),
        Case("#hashtag", []),
        Case("####### seven", []),
        Case("Title\n===\nbody", [Piece(.heading1, "Title"), Piece(.syntax, "===")]),
        Case("Title\n---", [Piece(.heading2, "Title"), Piece(.syntax, "---")]),
        Case("Two\nlines\n---  \nbody", [Piece(.heading2, "Two"), Piece(.heading2, "lines"), Piece(.syntax, "---  ")]),
        Case("  Title\n  ===", [Piece(.heading1, "Title"), Piece(.syntax, "===")]),
        Case("#tag\n===", [Piece(.heading1, "#tag"), Piece(.syntax, "===")]),
    ])
    func headings(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    // MARK: Code blocks

    @Test(arguments: [
        Case(
            "```swift\ncode\n```\nafter",
            [Piece(codeSyntax, "```swift"), Piece(.codeBlock, "code"), Piece(codeSyntax, "```")]
        ),
        Case("~~~\nx\n~~~", [Piece(codeSyntax, "~~~"), Piece(.codeBlock, "x"), Piece(codeSyntax, "~~~")]),
        Case("````\nx\n````", [Piece(codeSyntax, "````"), Piece(.codeBlock, "x"), Piece(codeSyntax, "````")]),
        Case(
            "```\ncode\nmore",
            [Piece(codeSyntax, "```"), Piece(.codeBlock, "code"), Piece(.codeBlock, "more")]
        ),
        Case("```", [Piece(codeSyntax, "```")]),
        Case(
            "```\na\n\nb\n```",
            [Piece(codeSyntax, "```"), Piece(.codeBlock, "a"), Piece(.codeBlock, "b"), Piece(codeSyntax, "```")]
        ),
        Case(
            "  ```\n  code\n  ```",
            [Piece(codeSyntax, "```"), Piece(.codeBlock, "  code"), Piece(.codeBlock, "  "), Piece(codeSyntax, "```")]
        ),
        Case("para\n\n    code\n    more", [Piece(.codeBlock, "    code"), Piece(.codeBlock, "    more")]),
        Case("\tcode", [Piece(.codeBlock, "\tcode")]),
        Case("    ```\n    x", [Piece(.codeBlock, "    ```"), Piece(.codeBlock, "    x")]),
        Case("```\n``\n```", [Piece(codeSyntax, "```"), Piece(.codeBlock, "``"), Piece(codeSyntax, "```")]),
    ])
    func codeBlocks(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    // MARK: Block quotes

    @Test(arguments: [
        Case(
            "> a\n> b",
            [
                Piece(quoteSyntax, ">"), Piece(.blockquote, " a"), Piece(quoteSyntax, ">"),
                Piece(.blockquote, " b"),
            ]
        ),
        Case(">a", [Piece(quoteSyntax, ">"), Piece(.blockquote, "a")]),
        Case("> a\nlazy", [Piece(quoteSyntax, ">"), Piece(.blockquote, " a"), Piece(.blockquote, "lazy")]),
        Case("> a\n\nplain", [Piece(quoteSyntax, ">"), Piece(.blockquote, " a")]),
        Case(
            "> > x\n> y",
            [
                Piece(quoteSyntax, ">"), Piece(.blockquote, " "), Piece(quoteSyntax, ">"), Piece(.blockquote, " x"),
                Piece(quoteSyntax, ">"), Piece(.blockquote, " y"),
            ]
        ),
        Case(
            "- > x\n  > y",
            [
                Piece([.blockquote, .listMarker], "-"), Piece(.blockquote, " "), Piece(quoteSyntax, ">"),
                Piece(.blockquote, " x"), Piece(.blockquote, "  "), Piece(quoteSyntax, ">"), Piece(.blockquote, " y"),
            ]
        ),
        Case(
            "> - a\n>   b",
            [
                Piece(quoteSyntax, ">"), Piece(.blockquote, " "), Piece([.blockquote, .listMarker], "-"),
                Piece(.blockquote, " a"), Piece(quoteSyntax, ">"), Piece(.blockquote, "   b"),
            ]
        ),
        Case(
            "> - [ ] t",
            [
                Piece(quoteSyntax, ">"), Piece(.blockquote, " "), Piece([.blockquote, .listMarker], "-"),
                Piece(.blockquote, " "), Piece([.blockquote, .taskMarker], "[ ]"), Piece(.blockquote, " t"),
            ]
        ),
    ])
    func blockQuotes(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    // MARK: Lists, tasks and thematic breaks

    @Test(arguments: [
        Case("- a", [Piece(.listMarker, "-")]),
        Case("+ a\n* b", [Piece(.listMarker, "+"), Piece(.listMarker, "*")]),
        Case("1. a\n2) b\n10. c", [Piece(.listMarker, "1."), Piece(.listMarker, "2)"), Piece(.listMarker, "10.")]),
        Case("-", [Piece(.listMarker, "-")]),
        Case("- a\n  - b", [Piece(.listMarker, "-"), Piece(.listMarker, "-")]),
        Case("-a", []),
        Case(
            "- [ ] a\n- [x] b\n- [X] c",
            [
                Piece(.listMarker, "-"), Piece(.taskMarker, "[ ]"), Piece(.listMarker, "-"),
                Piece(.taskMarker, "[x]"), Piece(.listMarker, "-"), Piece(.taskMarker, "[X]"),
            ]
        ),
        Case("- [y] a", [Piece(.listMarker, "-")]),
        Case(
            "***\n\n- - -\n\n___ ",
            [Piece(.thematicBreak, "***"), Piece(.thematicBreak, "- - -"), Piece(.thematicBreak, "___ ")]
        ),
        Case("a\n\n---", [Piece(.thematicBreak, "---")]),
    ])
    func listsAndBreaks(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test func checkboxesReportRangeAndState() {
        let styling = MarkdownStyler().style("- [ ] a\n- [x] b\n- [X] c\n- d")
        #expect(
            styling.checkboxes == [
                TaskCheckbox(range: NSRange(location: 2, length: 3), isChecked: false),
                TaskCheckbox(range: NSRange(location: 10, length: 3), isChecked: true),
                TaskCheckbox(range: NSRange(location: 18, length: 3), isChecked: true),
            ]
        )
    }

    @Test func checkboxInsideAQuoteIsReported() {
        let styling = MarkdownStyler().style("> - [x] a")
        #expect(styling.checkboxes == [TaskCheckbox(range: NSRange(location: 4, length: 3), isChecked: true)])
    }

    @Test(arguments: [
        "- [ ] a", "1. [ ] a", "-\t[ ] a", "-    [ ] a", "- [ ] a\r\n", "- [ ]  \u{1F600}", "> 1) [ ] a", "* [ ] a",
        "- a\n  - [ ] b",
    ])
    func taskItemsGetOneToggleableCheckbox(_ body: String) throws {
        let checkboxes = MarkdownStyler().style(body).checkboxes
        let checkbox = try #require(checkboxes.first)
        #expect(checkboxes.count == 1)
        #expect(checkbox.toggle(in: body) != nil)
    }

    @Test(arguments: [
        "-     [ ] a", "- [ ]x", "- [x]y", "- \\[ ] a", "- [ ]", "- [ ]\n", "- [ ] ", "- [ ] \n", "- [ ] \t \r\n",
        "- [ ]\r\n", "- [-] a", "- [] a", "- [  ] a", "```\n- [ ] x\n```", "    - [ ] x", "[ ] a", "para\n[ ] a",
        "- a\n\n      - [ ] b",
    ])
    func nonTaskItemsGetNoCheckbox(_ body: String) {
        let styling = MarkdownStyler().style(body)
        #expect(styling.checkboxes.isEmpty)
        #expect(!styling.runs.contains { $0.kinds.contains(.taskMarker) })
    }

    // MARK: Skipped constructs

    @Test(arguments: [
        "| a | b |\n|---|---|\n| c | d |",
        "<div>\ntext\n</div>",
        "<!-- note -->",
        "para\n\n| # | - [ ] |\n|---|---|\n| > | ``` |",
    ])
    func unsupportedConstructsStayUnstyled(_ body: String) {
        let styling = MarkdownStyler().style(body)
        #expect(pieces(body).isEmpty)
        #expect(styling.checkboxes.isEmpty)
    }

    @Test func blockAfterATableIsStyled() {
        #expect(pieces("| a |\n|---|\n| b |\n\n# H") == [Piece(Self.heading1Syntax, "# "), Piece(.heading1, "H")])
    }

    // MARK: Whole-body properties

    @Test func emptyAndPlainBodiesHaveNoStyledRuns() {
        #expect(MarkdownStyler().style("").runs.isEmpty)
        #expect(MarkdownStyler().style("plain").runs == [StyleRun(range: NSRange(location: 0, length: 5), kinds: [])])
    }

    @Test(arguments: [
        "# a\n\n> q\n> r\n\n```\nx\n\ny\n```\n\n- [ ] t\n- u\n\nSetext\n===\n\n    code\n\n---\n",
        "> ```\n> code\n> ```\n",
        "- ```\n  x\n  ```\n",
    ])
    func runsNeverContainALineTerminator(_ body: String) {
        for variant in [body, body.replacingOccurrences(of: "\n", with: "\r\n")] {
            for piece in pieces(variant) {
                #expect(!piece.text.contains("\n"))
                #expect(!piece.text.contains("\r"))
            }
        }
    }

    // MARK: Byte mapping

    @Test(arguments: [
        Case(
            "# a\r\n> b\r\n- [x] c\r\n",
            [
                Piece(heading1Syntax, "# "), Piece(.heading1, "a"), Piece(quoteSyntax, ">"), Piece(.blockquote, " b"),
                Piece(.listMarker, "-"), Piece(.taskMarker, "[x]"),
            ]
        ),
        Case("# a\r# b", [Piece(heading1Syntax, "# "), Piece(.heading1, "a\r# b")]),
        Case("- a\r- b", [Piece(.listMarker, "-")]),
        Case("x\u{0}y\n\n# z", [Piece(heading1Syntax, "# "), Piece(.heading1, "z")]),
        Case("# a\u{0}b", [Piece(heading1Syntax, "# "), Piece(.heading1, "a\u{0}b")]),
        Case("- a\n\t- [ ] b", [Piece(.listMarker, "-"), Piece(.listMarker, "-"), Piece(.taskMarker, "[ ]")]),
        Case("\u{FEFF}# x", [Piece(heading1Syntax, "# "), Piece(.heading1, "x")]),
        Case("\u{FEFF}- [ ] x", [Piece(.listMarker, "-"), Piece(.taskMarker, "[ ]")]),
        Case("\u{FEFF}    code", [Piece(.codeBlock, "\u{FEFF}    code")]),
        Case(
            "# \u{65E5}\u{672C} \u{1F600} ##",
            [
                Piece(heading1Syntax, "# "), Piece(.heading1, "\u{65E5}\u{672C} \u{1F600} "),
                Piece(heading1Syntax, "##"),
            ]
        ),
        Case(
            "\u{E9}\u{1F600}\n\n> \u{E9}\n> 1. \u{1F600}\n- [ ] \u{1F600}",
            [
                Piece(quoteSyntax, ">"), Piece(.blockquote, " \u{E9}"), Piece(quoteSyntax, ">"),
                Piece(.blockquote, " "), Piece([.blockquote, .listMarker], "1."), Piece(.blockquote, " \u{1F600}"),
                Piece(.listMarker, "-"), Piece(.taskMarker, "[ ]"),
            ]
        ),
    ])
    func byteMapping(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test func checkboxOffsetsCountUTF16UnitsAfterMultiByteText() {
        let styling = MarkdownStyler().style("\u{1F600}\u{E9}\n\n- [ ] a")
        #expect(styling.checkboxes == [TaskCheckbox(range: NSRange(location: 7, length: 3), isChecked: false)])
    }
}
