import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct PreviewRendererInlineTests {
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

    struct RunCase: Sendable, CustomTestStringConvertible {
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
        let document = PreviewRenderer().render(body)
        let text = document.text as NSString
        return document.runs
            .filter { !$0.kinds.isEmpty }
            .map { Piece($0.kinds, text.substring(with: $0.range)) }
    }

    private func linkTexts(_ body: String) -> [String] {
        let document = PreviewRenderer().render(body)
        let text = document.text as NSString
        return document.links.map { "\(text.substring(with: $0.range)) -> \($0.destination)" }
    }

    @Test(arguments: [
        TextCase("", ""),
        TextCase("plain", "plain"),
        TextCase("one\n\ntwo", "one\ntwo"),
        TextCase("one\n\n\n\n\ntwo", "one\ntwo"),
        TextCase("a\nb", "a\u{2028}b"),
        TextCase("a  \nb", "a\u{2028}b"),
        TextCase("a\\\nb", "a\u{2028}b"),
        TextCase("a\r\nb\r\n\r\nc", "a\u{2028}b\nc"),
        TextCase("# Title", "Title"),
        TextCase("## Title ##", "Title"),
        TextCase("Title\n=====", "Title"),
        TextCase("Sub\n---", "Sub"),
        TextCase("# One\ntext", "One\ntext"),
        TextCase("**b** and *e* and ~~s~~", "b and e and s"),
        TextCase("a `code` b", "a code b"),
        TextCase("[text](note.md)", "text"),
        TextCase("<https://example.com>", "https://example.com"),
        TextCase("[ref][id]\n\n[id]: note.md", "ref"),
        TextCase("![alt](img.png)", "\u{FFFC}alt"),
        TextCase("a <b>x</b> c", "a <b>x</b> c"),
        TextCase("\\*not emphasis\\*", "*not emphasis*"),
        TextCase("&amp; &lt; &copy;", "& < ©"),
        TextCase("[^1] and [[wiki]]", "[^1] and [[wiki]]"),
        TextCase("https://bare.example", "https://bare.example"),
        TextCase("**unclosed and *also", "**unclosed and *also"),
        TextCase("héllo 😀 日本語", "héllo 😀 日本語"),
    ])
    func displayText(_ example: TextCase) {
        expectSameBytes(PreviewRenderer().render(example.body).text, example.expected)
    }

    @Test(arguments: [
        RunCase("**b**", [Piece(.strong, "b")]),
        RunCase("*e*", [Piece(.emphasis, "e")]),
        RunCase("~~s~~", [Piece(.strikethrough, "s")]),
        RunCase("a `c` b", [Piece(.inlineCode, "c")]),
        RunCase("# H1", [Piece(.heading1, "H1")]),
        RunCase("###### H6", [Piece(.heading6, "H6")]),
        RunCase("Setext\n===", [Piece(.heading1, "Setext")]),
        RunCase("**a *b* c**", [Piece(.strong, "a "), Piece([.strong, .emphasis], "b"), Piece(.strong, " c")]),
        RunCase("## [**x**](n.md)", [Piece([.heading2, .link, .strong], "x")]),
        RunCase("[a](n.md) b", [Piece(.link, "a")]),
        RunCase("<https://e.com>", [Piece(.link, "https://e.com")]),
        RunCase("![alt](i.png) x", [Piece(.secondary, "\u{FFFC}alt")]),
        RunCase("plain *unclosed", []),
        RunCase("😀 **é** 😀", [Piece(.strong, "é")]),
    ])
    func runs(_ example: RunCase) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test(arguments: [
        ("[text](note.md)", ["text -> note.md"]),
        ("[a](x.md) and [b](https://e.com/p?q=1)", ["a -> x.md", "b -> https://e.com/p?q=1"]),
        ("<https://example.com>", ["https://example.com -> https://example.com"]),
        ("<a@b.c>", ["a@b.c -> mailto:a@b.c"]),
        ("[ref][id]\n\n[id]: note.md", ["ref -> note.md"]),
        ("[short]\n\n[short]: note.md", ["short -> note.md"]),
        ("[**bold** link](n.md)", ["bold link -> n.md"]),
        ("[[wiki]] [^1]", []),
        ("😀 [é](n.md) 😀", ["é -> n.md"]),
    ])
    func links(_ body: String, _ expected: [String]) {
        #expect(linkTexts(body) == expected)
    }

    @Test(arguments: [
        ("see https://example.com/a_b now", ["https://example.com/a_b -> https://example.com/a_b"]),
        ("go to www.example.com.", ["www.example.com -> http://www.example.com"]),
        ("mail me@example.com please", ["me@example.com -> mailto:me@example.com"]),
        ("# Title https://x.y/h", ["https://x.y/h -> https://x.y/h"]),
        ("> quoted https://x.y/q", ["https://x.y/q -> https://x.y/q"]),
        ("- item www.x.y\n- other", ["www.x.y -> http://www.x.y"]),
        ("> - [ ] task https://x.y/t", ["https://x.y/t -> https://x.y/t"]),
        ("- [x] done www.x.y", ["www.x.y -> http://www.x.y"]),
        ("😀 é https://x.y/é", ["https://x.y/é -> https://x.y/é"]),
        ("**bold https://x.y/b** tail", ["https://x.y/b -> https://x.y/b"]),
        ("https://x.y/?a=1&amp;b=2", ["https://x.y/?a=1&b=2 -> https://x.y/?a=1&b=2"]),
        ("https://a.b and https://c.d", ["https://a.b -> https://a.b", "https://c.d -> https://c.d"]),
        ("https://example.com/pkg/__init__.py", ["https://example.com/pkg/ -> https://example.com/pkg/"]),
        ("`code`www.example.com", ["www.example.com -> http://www.example.com"]),
        ("[a https://x.y", ["https://x.y -> https://x.y"]),
        ("<b>https://a.b</b>", ["https://a.b -> https://a.b"]),
    ])
    func bareLinks(_ body: String, _ expected: [String]) {
        #expect(linkTexts(body) == expected)
    }

    @Test func bareLinkHasLinkRun() {
        let document = PreviewRenderer().render("a https://x.y b")
        #expect(document.links == [LinkSpan(range: NSRange(location: 2, length: 11), destination: "https://x.y")])
        #expect(document.runs.contains(StyleRun(range: NSRange(location: 2, length: 11), kinds: .link)))
    }

    @Test(arguments: [
        ("a\nwww.x.y", NSRange(location: 2, length: 7)),
        ("![i](p) https://x.y", NSRange(location: 3, length: 11)),
        ("https://x.y/*a*", NSRange(location: 0, length: 12)),
        ("é😀 https://x.y", NSRange(location: 4, length: 11)),
    ])
    func bareLinkRangesFollowNonTextContent(body: String, expected: NSRange) {
        let document = PreviewRenderer().render(body)
        #expect(document.links.map(\.range) == [expected])
        #expect(document.runs.contains(StyleRun(range: expected, kinds: .link)))
    }

    @Test(arguments: [
        "`https://x.y/c`",
        "```\nhttps://x.y/c\nwww.x.y\n```",
        "    https://x.y/c",
        "[*www.x.y*](u)",
        "[see https://x.y/c](u)",
        "![**https://a.b**](i)",
        "<span title=\"https://a.b\">",
    ])
    func nothingIsLinkedInside(_ body: String) {
        #expect(PreviewRenderer().render(body).links.map(\.destination).filter { $0 != "u" && $0 != "i" } == [])
    }

    @Test func linkDepthIsRestoredAfterALink() {
        #expect(
            linkTexts("[a](u) https://x.y [b](v) www.x.y") == [
                "a -> u", "https://x.y -> https://x.y", "b -> v", "www.x.y -> http://www.x.y",
            ]
        )
    }

    @Test func blocksCoverEachLeafBlockInOrder() {
        let body = "# Head\n\nfirst\nsecond\n\nlast"
        let document = PreviewRenderer().render(body)
        let text = document.text as NSString
        let source = body as NSString
        #expect(document.blocks.map(\.kind) == [.heading(level: 1), .paragraph, .paragraph])
        #expect(
            document.blocks.map { text.substring(with: $0.displayRange) } == ["Head", "first\u{2028}second", "last"]
        )
        #expect(
            document.blocks.map { source.substring(with: $0.sourceRange) } == ["# Head", "first\nsecond", "last"]
        )
    }

    @Test func setextHeadingSourceIncludesTheUnderline() {
        let document = PreviewRenderer().render("Title\n=====\n\nafter")
        #expect(
            (("Title\n=====\n\nafter") as NSString).substring(with: document.blocks[0].sourceRange) == "Title\n====="
        )
    }

    @Test func sourceRangesUseUTF16Offsets() {
        let body = "😀 one\n\né two"
        let document = PreviewRenderer().render(body)
        let source = body as NSString
        #expect(document.blocks.map { source.substring(with: $0.sourceRange) } == ["😀 one", "é two"])
        #expect(document.blocks[1].displayRange == NSRange(location: 7, length: 5))
    }

    @Test func linkRangesAreUTF16InTheDisplayText() {
        let document = PreviewRenderer().render("😀 [é😀](n.md)")
        #expect(document.links == [LinkSpan(range: NSRange(location: 3, length: 3), destination: "n.md")])
    }

    @Test func runsCoverTheWholeDisplayText() {
        let document = PreviewRenderer().render("a **b** c\n\n# d")
        #expect(document.runs.reduce(0) { $0 + $1.range.length } == document.text.utf16.count)
        #expect(document.runs.first?.range.location == 0)
    }

    @Test func aBodyBeyondTheNestingLimitIsOneParagraphOfSource() {
        let body = String(repeating: ">", count: 20_001) + " deep\r\n**x**"
        let document = PreviewRenderer().render(body)
        expectSameBytes(document.text, body)
        let whole = NSRange(location: 0, length: body.utf16.count)
        #expect(document.blocks == [PreviewBlock(kind: .paragraph, displayRange: whole, sourceRange: whole)])
        #expect(document.links.isEmpty)
        #expect(document.runs.allSatisfy { $0.kinds.isEmpty })
    }

    @Test func rendersDeterministically() {
        let body = "# a\n\n[l](n.md) **b**\n\n![i](x.png)"
        #expect(PreviewRenderer().render(body) == PreviewRenderer().render(body))
    }
}
