import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct PreviewRendererTableTests {
    private func table(_ body: String) -> PreviewTable? {
        PreviewRenderer().render(body).tables.first
    }

    private func texts(_ table: PreviewTable?) -> [[String]] {
        table?.rows.map { $0.map(\.text) } ?? []
    }

    @Test func tableIsOneSymbolBlock() {
        let document = PreviewRenderer().render("before\n\n| a | b |\n|---|---|\n| c | d |\n\nafter")
        expectSameBytes(document.text, "before\n\u{FFFC}\nafter")
        #expect(document.blocks.map(\.kind) == [.paragraph, .table(index: 0), .paragraph])
        #expect(document.blocks[1].displayRange == NSRange(location: 7, length: 1))
        #expect(document.blocks[1].sourceRange == NSRange(location: 8, length: 29))
        #expect(texts(document.tables.first) == [["a", "b"], ["c", "d"]])
    }

    @Test func eachTableGetsItsOwnIndex() {
        let document = PreviewRenderer().render("| a |\n|---|\n| 1 |\n\ntext\n\n| b |\n|---|\n| 2 |")
        #expect(document.blocks.map(\.kind) == [.table(index: 0), .paragraph, .table(index: 1)])
        #expect(document.text.filter { $0 == "\u{FFFC}" }.count == 2)
        #expect(texts(document.tables[1]) == [["b"], ["2"]])
    }

    @Test(
        arguments: [
            ("| a | b | c | d |\n|---|:--|:-:|--:|\n| 1 | 2 | 3 | 4 |", [.leading, .leading, .center, .trailing]),
            ("| a | b |\n|---|---|\n| 1 | 2 |", [.leading, .leading]),
        ] as [(String, [PreviewColumnAlignment])]
    )
    func columnAlignments(_ body: String, _ expected: [PreviewColumnAlignment]) {
        #expect(table(body)?.alignments == expected)
    }

    @Test func emptyCellsAndShortRows() {
        let rendered = table("| a | b | c |\n|---|---|---|\n|  | x |\n| | | |")
        #expect(texts(rendered) == [["a", "b", "c"], ["", "x", ""], ["", "", ""]])
        #expect(rendered?.rows[1][0].runs == [])
    }

    @Test func escapedPipeIsACharacterOfTheCell() {
        #expect(texts(table("| a \\| b | c |\n|---|---|\n| 1 | 2 |")) == [["a | b", "c"], ["1", "2"]])
    }

    @Test func cellsKeepInlineMarkup() {
        let rendered = table("| *a* | [site](https://example.com) |\n|---|---|\n| `x` | **y** z |")
        #expect(texts(rendered) == [["a", "site"], ["x", "y z"]])
        let header = rendered?.rows[0]
        #expect(header?[0].runs == [StyleRun(range: NSRange(location: 0, length: 1), kinds: .emphasis)])
        #expect(
            header?[1].links == [LinkSpan(range: NSRange(location: 0, length: 4), destination: "https://example.com")]
        )
        #expect(header?[1].runs == [StyleRun(range: NSRange(location: 0, length: 4), kinds: .link)])
        #expect(rendered?.rows[1][0].runs == [StyleRun(range: NSRange(location: 0, length: 1), kinds: .inlineCode)])
        #expect(
            rendered?.rows[1][1].runs == [
                StyleRun(range: NSRange(location: 0, length: 1), kinds: .strong),
                StyleRun(range: NSRange(location: 1, length: 2), kinds: []),
            ]
        )
    }

    @Test func tableWithoutBodyRows() {
        #expect(texts(table("| a | b |\n|---|---|")) == [["a", "b"]])
    }

    @Test func tableInsideAQuoteAndAListItem() {
        let quoted = PreviewRenderer().render("> | a |\n> |---|\n> | 1 |")
        #expect(quoted.blocks.first?.quoteDepth == 1)
        #expect(quoted.text.hasSuffix("\u{FFFC}"))
        let listed = PreviewRenderer().render("- | a |\n  |---|\n  | 1 |")
        expectSameBytes(listed.text, "• \u{FFFC}")
        #expect(listed.blocks.first?.kind == .table(index: 0))
        #expect(listed.blocks.first?.listDepth == 1)
    }

    @Test func imageInACellKeepsOnlyItsAltText() {
        let rendered = table("| ![cat](c.png) |\n|---|\n| 1 |")
        #expect(texts(rendered) == [["cat"], ["1"]])
    }

    @Test func nonASCIIAndCRLFCells() {
        let rendered = table("| 日本 | 😀 |\r\n|---|---|\r\n| é | e\u{301} |\r\n")
        #expect(texts(rendered) == [["日本", "😀"], ["é", "e\u{301}"]])
    }

    @Test func cellLinkRangesUseUTF16() {
        let rendered = table("| 😀 [a](x.md) |\n|---|\n| 1 |")
        #expect(rendered?.rows[0][0].links == [LinkSpan(range: NSRange(location: 3, length: 1), destination: "x.md")])
    }

    @Test func cellsLinkBareURLsAndEmails() {
        let rendered = table("| 😀 https://x.y/a | me@x.y |\n|---|---|\n| www.x.y | `https://x.y` |")
        #expect(
            rendered?.rows[0][0].links
                == [LinkSpan(range: NSRange(location: 3, length: 13), destination: "https://x.y/a")]
        )
        #expect(
            rendered?.rows[0][0].runs.contains(StyleRun(range: NSRange(location: 3, length: 13), kinds: .link)) == true
        )
        #expect(
            rendered?.rows[0][1].links == [
                LinkSpan(range: NSRange(location: 0, length: 6), destination: "mailto:me@x.y")
            ]
        )
        #expect(
            rendered?.rows[1][0].links == [
                LinkSpan(range: NSRange(location: 0, length: 7), destination: "http://www.x.y")
            ]
        )
        #expect(rendered?.rows[1][1].links == [])
    }

    @Test func linesWithoutDelimiterRowStayAParagraph() {
        let document = PreviewRenderer().render("| a | b |\n| c | d |")
        #expect(document.tables.isEmpty)
        #expect(document.blocks.map(\.kind) == [.paragraph])
    }
}
