import Foundation
import Testing

@testable import EMinorCore

private let strongSyntax: SpanKinds = [.strong, .syntax]
private let emphasisSyntax: SpanKinds = [.emphasis, .syntax]
private let linkSyntax: SpanKinds = [.link, .syntax]

struct MarkdownStylerInlineTests {
    typealias Piece = MarkdownStylerBlockTests.Piece
    typealias Case = MarkdownStylerBlockTests.Case

    private func pieces(_ body: String) -> [Piece] {
        let nsBody = body as NSString
        return MarkdownStyler().style(body).runs
            .filter { !$0.kinds.isEmpty }
            .map { Piece($0.kinds, nsBody.substring(with: $0.range)) }
    }

    private func linkTexts(_ body: String) -> [String] {
        let nsBody = body as NSString
        return MarkdownStyler().style(body).links.map { "\(nsBody.substring(with: $0.range)) -> \($0.destination)" }
    }

    @Test(arguments: [
        Case("**b**", [Piece(strongSyntax, "**"), Piece(.strong, "b"), Piece(strongSyntax, "**")]),
        Case("__b__", [Piece(strongSyntax, "__"), Piece(.strong, "b"), Piece(strongSyntax, "__")]),
        Case("*e*", [Piece(emphasisSyntax, "*"), Piece(.emphasis, "e"), Piece(emphasisSyntax, "*")]),
        Case("_e_", [Piece(emphasisSyntax, "_"), Piece(.emphasis, "e"), Piece(emphasisSyntax, "_")]),
        Case(
            "~~s~~",
            [
                Piece([.strikethrough, .syntax], "~~"), Piece(.strikethrough, "s"),
                Piece([.strikethrough, .syntax], "~~"),
            ]
        ),
        Case(
            "~s~",
            [
                Piece([.strikethrough, .syntax], "~"), Piece(.strikethrough, "s"),
                Piece([.strikethrough, .syntax], "~"),
            ]
        ),
        Case(
            "a `c` b",
            [Piece([.inlineCode, .syntax], "`"), Piece(.inlineCode, "c"), Piece([.inlineCode, .syntax], "`")]
        ),
        Case(
            "``a`b``",
            [Piece([.inlineCode, .syntax], "``"), Piece(.inlineCode, "a`b"), Piece([.inlineCode, .syntax], "``")]
        ),
        Case("plain *unclosed", []),
        Case("`unclosed", []),
    ])
    func emphasisKinds(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test(arguments: [
        Case(
            "***both***",
            [
                Piece([.emphasis, .strong, .syntax], "***"), Piece([.emphasis, .strong], "both"),
                Piece([.emphasis, .strong, .syntax], "***"),
            ]
        ),
        Case(
            "**[l](x)**",
            [
                Piece(strongSyntax, "**"), Piece([.strong, .link, .syntax], "["), Piece([.strong, .link], "l"),
                Piece([.strong, .link, .syntax], "](x)"), Piece(strongSyntax, "**"),
            ]
        ),
        Case(
            "# a `code`",
            [
                Piece([.heading1, .syntax], "# "), Piece(.heading1, "a "),
                Piece([.heading1, .inlineCode, .syntax], "`"),
                Piece([.heading1, .inlineCode], "code"), Piece([.heading1, .inlineCode, .syntax], "`"),
            ]
        ),
        Case(
            "# [t](u)",
            [
                Piece([.heading1, .syntax], "# "), Piece([.heading1, .link, .syntax], "["),
                Piece([.heading1, .link], "t"), Piece([.heading1, .link, .syntax], "](u)"),
            ]
        ),
    ])
    func nesting(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test func multiByteTextAroundInlines() {
        #expect(
            pieces("é😀 **ü** 日本 _x_") == [
                Piece(strongSyntax, "**"), Piece(.strong, "ü"), Piece(strongSyntax, "**"),
                Piece(emphasisSyntax, "_"), Piece(.emphasis, "x"), Piece(emphasisSyntax, "_"),
            ]
        )
        #expect(linkTexts("é😀 [日本](u) ü") == ["[日本](u) -> u"])
    }

    @Test func emphasisSpanningLinesSplitsAtTheLineBreak() {
        #expect(
            pieces("*a\r\nb*") == [
                Piece(emphasisSyntax, "*"), Piece(.emphasis, "a"), Piece(.emphasis, "b"), Piece(emphasisSyntax, "*"),
            ]
        )
    }

    // MARK: Links

    @Test(arguments: [
        Case(
            "[text](https://x.com)",
            [Piece(linkSyntax, "["), Piece(.link, "text"), Piece(linkSyntax, "](https://x.com)")]
        ),
        Case(
            "[text](u \"title\")",
            [Piece(linkSyntax, "["), Piece(.link, "text"), Piece(linkSyntax, "](u \"title\")")]
        ),
        Case(
            "<https://x.com>",
            [Piece(linkSyntax, "<"), Piece(.link, "https://x.com"), Piece(linkSyntax, ">")]
        ),
        Case("[](u)", [Piece(linkSyntax, "[](u)")]),
        Case(
            "[a][ref]\n\n[ref]: https://x.com",
            [Piece(linkSyntax, "["), Piece(.link, "a"), Piece(linkSyntax, "][ref]")]
        ),
        Case("[ref]\n\n[ref]: https://x.com", [Piece(linkSyntax, "["), Piece(.link, "ref"), Piece(linkSyntax, "]")]),
        Case("![alt](img.png)", [Piece(linkSyntax, "!["), Piece(.link, "alt"), Piece(linkSyntax, "](img.png)")]),
        Case("![](img.png)", [Piece(linkSyntax, "![](img.png)")]),
    ])
    func linkKinds(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }

    @Test(arguments: [
        ("[text](https://x.com)", ["[text](https://x.com) -> https://x.com"]),
        ("<https://x.com>", ["<https://x.com> -> https://x.com"]),
        ("<me@x.com>", ["<me@x.com> -> mailto:me@x.com"]),
        ("[a][ref]\n\n[ref]: other.md", ["[a][ref] -> other.md"]),
        ("[![alt](img.png)](note.md)", ["[![alt](img.png)](note.md) -> note.md"]),
        ("![alt](img.png)", []),
        ("[a](x.md) and [b](y.md)", ["[a](x.md) -> x.md", "[b](y.md) -> y.md"]),
    ])
    func linkSpans(body: String, expected: [String]) {
        #expect(linkTexts(body) == expected)
    }

    @Test func imageInsideALinkIsStyledAsLink() {
        let kinds = pieces("[![alt](img.png)](note.md)").map(\.kinds)
        #expect(kinds.allSatisfy { $0.contains(.link) })
        #expect(kinds.filter { !$0.contains(.syntax) } == [.link])
    }

    @Test(arguments: [
        ("see https://x.com now", ["https://x.com -> https://x.com"]),
        ("see www.example.com now", ["www.example.com -> http://www.example.com"]),
        ("mail foo@bar.baz now", ["foo@bar.baz -> mailto:foo@bar.baz"]),
        (
            "é😀 https://x.com/a--b www.x.org",
            ["https://x.com/a--b -> https://x.com/a--b", "www.x.org -> http://www.x.org"]
        ),
        ("see https://example.com.", ["https://example.com -> https://example.com"]),
        ("https://x.y/a_b_c", ["https://x.y/a_b_c -> https://x.y/a_b_c"]),
        ("# https://x.y/h", ["https://x.y/h -> https://x.y/h"]),
        ("- https://x.y/l", ["https://x.y/l -> https://x.y/l"]),
        ("> https://x.y/q", ["https://x.y/q -> https://x.y/q"]),
        ("*see https://x.y/e now*", ["https://x.y/e -> https://x.y/e"]),
        ("**www.x.y**", ["www.x.y -> http://www.x.y"]),
        ("^[https://x.y/a](rel: 1)", ["https://x.y/a -> https://x.y/a"]),
        ("https://x.y/a  \nmore", ["https://x.y/a -> https://x.y/a"]),
        ("https://x.y\r\nz", ["https://x.y -> https://x.y"]),
        ("é😀\nsee https://x.y/é", ["https://x.y/é -> https://x.y/é"]),
        ("https://example.com/pkg/__init__.py", ["https://example.com/pkg/ -> https://example.com/pkg/"]),
        ("`code`www.example.com", ["www.example.com -> http://www.example.com"]),
        ("[a https://x.y", ["https://x.y -> https://x.y"]),
        ("<b>https://a.b</b>", ["https://a.b -> https://a.b"]),
    ])
    func bareLinksAreLinks(_ body: String, _ expected: [String]) {
        #expect(linkTexts(body) == expected)
        let styling = MarkdownStyler().style(body)
        let nsBody = body as NSString
        for link in styling.links {
            let covered = styling.runs.filter { NSIntersectionRange($0.range, link.range).length > 0 }
            #expect(!covered.isEmpty && covered.allSatisfy { $0.kinds.contains(.link) && !$0.kinds.contains(.syntax) })
            #expect(!nsBody.substring(with: link.range).isEmpty)
        }
    }

    @Test func bareLinkRunCoversExactlyTheLink() {
        #expect(pieces("see https://x.y/a_b now") == [Piece(.link, "https://x.y/a_b")])
    }

    @Test(arguments: [
        "`https://a.b`",
        "```\nhttps://a.b\n```",
        "    https://a.b",
        "[text https://a.b](u)",
        "[*www.x.y*](u)",
        "![**https://a.b**](i)",
        "<a href=\"https://a.b\">x</a>",
        "<div>\nhttps://a.b\n</div>",
        "https://x.y/a\\_b",
        "> a\nb https://x.y/p",
        "- a\n    b https://x.y/a_b",
        "a\\\nhttps://x.y",
    ])
    func nothingIsLinked(_ body: String) {
        let styling = MarkdownStyler().style(body)
        let bareLinks = styling.links.filter { link in
            let text = (body as NSString).substring(with: link.range)
            return !text.hasPrefix("[") && !text.hasPrefix("<")
        }
        #expect(bareLinks.isEmpty)
    }

    @Test(arguments: ["x &amp; https://a.b", "https://a.b/\\_c", "a \\* https://a.b"])
    func editorSkipsTextWithEscapesAndEntities(_ body: String) {
        let editorLinks = MarkdownStyler().style(body).links.map(\.destination)
        #expect(editorLinks.isEmpty)
        #expect(!PreviewRenderer().render(body).links.isEmpty)
    }

    // The preview links table cells (PreviewRendererTableTests.cellsLinkBareURLsAndEmails); the editor leaves tables unstyled
    @Test func editorSkipsTableCells() {
        #expect(MarkdownStyler().style("| a |\n|---|\n| https://a.b |").links.isEmpty)
    }

    @Test func angleAutolinkNextToBareURLsKeepsAllLinks() {
        #expect(
            linkTexts("https://a.com <https://b.com> www.c.com") == [
                "https://a.com -> https://a.com", "<https://b.com> -> https://b.com", "www.c.com -> http://www.c.com",
            ]
        )
    }

    // MARK: Shifted and unplaceable ranges

    @Test(arguments: [
        "> a\nb *c*",
        "- a\n    b *c*\n  d",
        "> a\nb **c**",
        "> a\nb [c](d)",
    ])
    func shiftedInlinesProduceNoSpans(_ body: String) {
        let styling = MarkdownStyler().style(body)
        let marked = styling.runs.filter {
            !$0.kinds.isDisjoint(with: [.emphasis, .strong, .link])
        }
        #expect(marked.isEmpty)
        #expect(styling.links.isEmpty)
    }

    // The shifted range of `*c*` starts and ends on the `*` bytes of the previous emphasis by coincidence
    @Test func shiftedRangeWithMatchingDelimiterBytesButOtherTextIsDropped() {
        #expect(
            pieces("> a\n*b* *c*") == [
                Piece([.blockquote, .syntax], ">"), Piece(.blockquote, " a"), Piece(.blockquote, "*b* *c*"),
            ]
        )
    }

    // MARK: Inside blocks

    @Test func inlinesInListItemsAndQuotesAreStyled() {
        #expect(
            pieces("- a **b**") == [
                Piece(.listMarker, "-"), Piece(strongSyntax, "**"), Piece(.strong, "b"), Piece(strongSyntax, "**"),
            ]
        )
        #expect(
            pieces("> a *b*") == [
                Piece([.blockquote, .syntax], ">"), Piece(.blockquote, " a "),
                Piece([.blockquote, .emphasis, .syntax], "*"), Piece([.blockquote, .emphasis], "b"),
                Piece([.blockquote, .emphasis, .syntax], "*"),
            ]
        )
        #expect(linkTexts("> [a](b)") == ["[a](b) -> b"])
        #expect(linkTexts("- [a](b.md)") == ["[a](b.md) -> b.md"])
    }

    @Test(arguments: [
        ("[a\nb](x)", ["[a\nb](x) -> x"]),
        ("[a\r\nb](x)", ["[a\r\nb](x) -> x"]),
        ("[a](<b c.md>)", ["[a](<b c.md>) -> b c.md"]),
        ("[a](b.md \"t (x)\")", ["[a](b.md \"t (x)\") -> b.md"]),
        ("> > [a](b.md)", ["[a](b.md) -> b.md"]),
        ("[a]()", []),
    ])
    func unusualLinkShapes(_ body: String, _ expected: [String]) {
        #expect(linkTexts(body) == expected)
    }

    @Test func linkTextSpanningLinesStaysStyledAndSplitsAtTheLineBreak() {
        #expect(pieces("[a\r\nb](x)") == [Piece(.link, "[a"), Piece(.link, "b](x)")])
    }

    @Test(arguments: [
        Case("**a \\* b**", [Piece(strongSyntax, "**"), Piece(.strong, "a \\* b"), Piece(strongSyntax, "**")]),
        Case("*a &amp; b*", [Piece(emphasisSyntax, "*"), Piece(.emphasis, "a &amp; b"), Piece(emphasisSyntax, "*")]),
        Case(
            "` a `",
            [Piece([.inlineCode, .syntax], "`"), Piece(.inlineCode, " a "), Piece([.inlineCode, .syntax], "`")]
        ),
        Case(
            "`a\nb`",
            [
                Piece([.inlineCode, .syntax], "`"), Piece(.inlineCode, "a"), Piece(.inlineCode, "b"),
                Piece([.inlineCode, .syntax], "`"),
            ]
        ),
        Case(
            "``` a```",
            [Piece([.inlineCode, .syntax], "```"), Piece(.inlineCode, " a"), Piece([.inlineCode, .syntax], "```")]
        ),
        Case(
            "[a]()",
            [Piece(linkSyntax, "["), Piece(.link, "a"), Piece(linkSyntax, "]()")]
        ),
    ])
    func escapesEntitiesAndPaddingInsideInlines(_ example: Case) {
        #expect(pieces(example.body) == example.expected)
    }
}
