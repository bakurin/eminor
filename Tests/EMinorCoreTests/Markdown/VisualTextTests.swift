import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct VisualTextTests {
    // The selection is written with `⟦` and `⟧` around it; they are not part of the body
    private func split(_ marked: String) -> (body: String, range: NSRange) {
        guard let open = marked.range(of: "⟦"), let close = marked.range(of: "⟧") else {
            return (marked, NSRange(location: 0, length: marked.utf16.count))
        }
        let before = String(marked[..<open.lowerBound])
        let inside = String(marked[open.upperBound..<close.lowerBound])
        let after = String(marked[close.upperBound...])
        return (before + inside + after, NSRange(location: before.utf16.count, length: inside.utf16.count))
    }

    private func rendered(_ marked: String) -> String {
        let (body, range) = split(marked)
        return VisualText.renderedText(of: range, body: body, markup: MarkdownStyler().style(body).visual)
    }

    private func complete(_ marked: String) -> String {
        let (body, range) = split(marked)
        return VisualText.completeMarkdown(of: range, body: body, markup: MarkdownStyler().style(body).visual)
    }

    @Test(arguments: [
        ("⟦**bold** and *it* and ~~s~~ and `c`⟧", "bold and it and s and c"),
        ("⟦[text](https://example.com) and <https://example.com>⟧", "text and https://example.com"),
        ("⟦# Title⟧", "Title"),
        ("⟦## Title ##⟧", "Title"),
        ("⟦Title\n=====⟧", "Title\n"),
        ("⟦> quoted\n> > deeper⟧", "quoted\ndeeper"),
        ("⟦- a\n  - b\n    - c\n      - d⟧", "• a\n  ◦ b\n    ▪ c\n      • d"),
        ("⟦* a\n+ b⟧", "• a\n• b"),
        ("⟦1. one\n2. two\n   1. nested⟧", "1. one\n2. two\n   1. nested"),
        ("⟦- [ ] open\n- [x] done\n- [X] also⟧", "☐ open\n☑ done\n☑ also"),
        ("⟦see ![an alt](pic.png) here⟧", "see an alt here"),
        ("⟦```swift\nlet a = 1\n```⟧", "let a = 1\n"),
        ("⟦```\nunclosed\ncode⟧", "unclosed\ncode"),
        ("⟦a\n\n---\n\nb⟧", "a\n\n\n\nb"),
        ("⟦**😀 é** and e\u{301}⟧", "😀 é and e\u{301}"),
        ("⟦a\r\n**b**\r\n⟧", "a\r\nb\r\n"),
    ])
    func renderedTextWithoutMarkers(marked: String, expected: String) {
        expectSameBytes(rendered(marked), expected)
    }

    @Test(arguments: [
        ("**⟦bo⟧ld**", "bo"),
        ("**bo⟦ld**⟧", "ld"),
        ("⟦**⟧bold**", "**"),
        ("**bold⟦**⟧", "**"),
        ("⟦# ⟧Title", "# "),
        ("⟦```⟧\ncode\n```", "```"),
        ("- [ ]⟦ ⟧x", " "),
    ])
    func renderedTextOfPartOfAnElement(marked: String, expected: String) {
        expectSameBytes(rendered(marked), expected)
    }

    @Test(arguments: [
        ("⟦-⟧ a", "-"),
        ("⟦- ⟧a", "• "),
        ("⟦- [ ]⟧ a", "- [ ]"),
        ("⟦- [x] ⟧a", "☑ "),
    ])
    func renderedTextOfItemMarkers(marked: String, expected: String) {
        expectSameBytes(rendered(marked), expected)
    }

    private static let table = "| a | b |\n|---|:-:|\n| 1 | **2** |\n| 3 |\n"

    @Test(arguments: [
        ("⟦\(table)⟧", "a\tb\n1\t2\n3\t\n"),
        ("⟦before\n\(table)⟧after", "before\na\tb\n1\t2\n3\t\n"),
        ("| a | b |\n|---|---|\n| 1 |⟦ 2⟧ |\n| 3 | 4 |", "1\t2"),
        ("| a | b |\n|---|---|\n| 1 | 2 |\n| 3 | 4 ⟦|⟧", "3\t4"),
        ("| a | b |\n|---|---|\n| ⟦1 | 2 |\n| 3⟧ | 4 |", "1\t2\n3\t4"),
        ("| a | b |\n⟦|---|---|⟧\n| 1 | 2 |", ""),
        ("x\n⟦x\n| a |\n|---|\n| 1 |⟧", "x\na\n1"),
        ("⟦| a |\r\n|---|\r\n| 1 |\r\n⟧", "a\r\n1\r\n"),
        ("| a | b |\n|---|---|\n| 1 | 2 |⟦\n⟧", "1\t2\n"),
    ])
    func renderedTextOfTables(marked: String, expected: String) {
        expectSameBytes(rendered(marked), expected)
    }

    @Test(arguments: [
        "⟦**bold**⟧ plain",
        "**⟦bold⟧**",
        "- ⟦**a**⟧",
    ])
    func renderedTextIgnoresReveals(marked: String) {
        let (body, range) = split(marked)
        let styling = MarkdownStyler().style(body)
        let plain = VisualText.renderedText(of: range, body: body, markup: styling.visual, display: styling.display)
        let again = VisualText.renderedText(of: range, body: body, markup: styling.visual)
        expectSameBytes(plain, again)
    }

    @Test func aMarkupOlderThanTheBodyDoesNotTrap() {
        let longer = "**bold** text\n\n| a |\n|---|\n| 1 |\n\n```\ncode\n```\n"
        let markup = MarkdownStyler().style(longer).visual
        let body = "**bo"
        let all = NSRange(location: 0, length: body.utf16.count)
        _ = VisualText.renderedText(of: all, body: body, markup: markup)
        _ = VisualText.completeMarkdown(of: all, body: body, markup: markup)
    }

    @Test func renderedTextOfAnEmptyOrOutOfRangeSelection() {
        let body = "**a**"
        let markup = MarkdownStyler().style(body).visual
        expectSameBytes(VisualText.renderedText(of: NSRange(location: 2, length: 0), body: body, markup: markup), "")
        expectSameBytes(
            VisualText.renderedText(of: NSRange(location: 3, length: 50), body: body, markup: markup),
            "**"
        )
        expectSameBytes(VisualText.renderedText(of: NSRange(location: 50, length: 2), body: body, markup: markup), "")
    }

    @Test(arguments: [
        ("**⟦ol⟧d**", "**ol**"),
        ("**b⟦ol⟧d**", "**ol**"),
        ("**⟦bol⟧d**", "**bol**"),
        ("**bo⟦ld⟧**", "**ld**"),
        ("**bo⟦ld*⟧*", "**ld**"),
        ("*⟦*b⟧old**", "**b**"),
        ("**⟦bold⟧**", "**bold**"),
        ("⟦**bold**⟧", "**bold**"),
        ("a **bo⟦ld** and⟧ more", "**ld** and"),
        ("a ⟦**bo⟧ld** more", "**bo**"),
        ("a ⟦b **bo⟧ld** more", "b **bo**"),
        ("[⟦te⟧xt](u)", "[te](u)"),
        ("⟦[te⟧xt](u)", "[te](u)"),
        ("[t⟦ext](u)⟧", "[ext](u)"),
        ("[t⟦ex⟧t](u)", "[ex](u)"),
        ("[text][ref]\n\n[ref]: u", "[text][ref]\n\n[ref]: u"),
        ("[t⟦ex⟧t][ref]\n\n[ref]: u", "[ex][ref]"),
        ("![al⟦t⟧ x](u)", "![t](u)"),
        ("<http://⟦exampl⟧e.com>", "<exampl>"),
        ("~~s⟦tr⟧ike~~", "~~tr~~"),
        ("*e⟦m⟧ph*", "*m*"),
        ("`co⟦d⟧e`", "`d`"),
        ("`` a`b⟦`c⟧ d ``", "`` `c``"),
        ("`` a⟦`⟧b ``", "`` ` ``"),
        ("`` ⟦a`⟧b ``", "``a` ``"),
        ("***a⟦b⟧c***", "***b***"),
        ("**a *b⟦c⟧d* e**", "***c***"),
        ("**a *b⟦c d* e⟧**", "***c d* e**"),
        ("**a *b⟦c* d⟧ e**", "***c* d**"),
        ("**a *b* c⟦d⟧ e**", "**d**"),
        ("*a **⟦b⟧** c*", "***b***"),
        ("# a **b⟦c⟧**", "**c**"),
        ("# ⟦He⟧llo", "He"),
        ("- ⟦it⟧em", "it"),
        ("> ⟦qu⟧ote", "qu"),
        ("- [ ] ⟦ta⟧sk", "ta"),
        ("**😀⟦é⟧👍**", "**é**"),
        ("**😀⟦e\u{301}👍⟧**", "**e\u{301}👍**"),
        ("**⟦a\r\nb⟧**", "**a\r\nb**"),
        ("⟦**⟧b**", "**"),
        ("**b⟦**⟧", "**"),
    ])
    func completeMarkdown(marked: String, expected: String) {
        expectSameBytes(complete(marked), expected)
    }

    @Test func richTextFromCompleteMarkdownKeepsFormatting() {
        let markdown = complete("⟦- **b**old, *it*alic and [li⟧nk](https://example.com)\n- second")
        expectSameBytes(markdown, "- **b**old, *it*alic and [li](https://example.com)")
        let document = PreviewRenderer().render(markdown)
        let kinds = document.runs.reduce(into: SpanKinds()) { $0.formUnion($1.kinds) }
        #expect(kinds.contains(.strong))
        #expect(kinds.contains(.emphasis))
        #expect(document.links.map(\.destination) == ["https://example.com"])
        #expect(document.blocks.allSatisfy { $0.listDepth == 1 })
        #expect(!document.text.contains("**"))
    }

    @Test func richTextOfAPartialBoldWordIsBold() {
        let document = PreviewRenderer().render(complete("**b⟦ol⟧d**"))
        expectSameBytes(document.text, "ol")
        #expect(document.runs.allSatisfy { $0.kinds.contains(.strong) })
    }
}
