import Foundation
import Testing

@testable import EMinorCore

struct SlashTriggerTests {
    // The marked position is the `/` that was typed
    private static func opens(_ marked: String) -> Bool {
        let (body, selection) = FormattingBlockTests.parse(marked)
        return SlashTrigger.opens(slashAt: selection.location, body: body)
    }

    struct TriggerCase: Sendable, CustomTestStringConvertible {
        let name: String
        let marked: String

        var testDescription: String { name }
    }

    static let opening: [TriggerCase] = [
        TriggerCase(name: "the note's start", marked: "‸/"),
        TriggerCase(name: "the note's start with a filter", marked: "‸/h1"),
        TriggerCase(name: "a line's start", marked: "foo\n‸/"),
        TriggerCase(name: "a CRLF line's start", marked: "foo\r\n‸/"),
        TriggerCase(name: "after a space", marked: "foo ‸/"),
        TriggerCase(name: "after a tab", marked: "foo\t‸/"),
        TriggerCase(name: "after a quote marker and a space", marked: "> ‸/"),
        TriggerCase(name: "after a quote marker", marked: ">‸/"),
        TriggerCase(name: "after nested quote markers", marked: "> > ‸/"),
        TriggerCase(name: "after a bullet", marked: "- ‸/"),
        TriggerCase(name: "after a task checkbox", marked: "- [ ] ‸/"),
        TriggerCase(name: "after a number", marked: "1. ‸/"),
        TriggerCase(name: "after a quote's item marker", marked: "> - ‸/"),
        TriggerCase(name: "after an emoji and a space", marked: "😀 ‸/"),
        TriggerCase(name: "after combining marks and a space", marked: "e\u{301} ‸/"),
        TriggerCase(name: "in a list item's paragraph", marked: "- a\n\n  ‸/"),
        TriggerCase(name: "a pipe in a paragraph", marked: "a | b ‸/"),
        TriggerCase(name: "after a closed code span", marked: "`a` ‸/"),
        TriggerCase(name: "after a closed link", marked: "[a](b) ‸/"),
        TriggerCase(name: "after a table", marked: "| a |\n| - |\n| b |\n\n‸/"),
        TriggerCase(name: "after a closed fence", marked: "```\na\n```\n‸/"),
    ]

    @Test(arguments: opening)
    func opens(_ testCase: TriggerCase) {
        #expect(Self.opens(testCase.marked))
    }

    static let closed: [TriggerCase] = [
        TriggerCase(name: "a date", marked: "12‸/17"),
        TriggerCase(name: "and/or", marked: "and‸/or"),
        TriggerCase(name: "a scheme", marked: "http:‸//"),
        TriggerCase(name: "after a punctuation", marked: "a.‸/"),
        TriggerCase(name: "after a slash", marked: "/‸/"),
        TriggerCase(name: "after a greater-than in text", marked: "a>‸/"),
        TriggerCase(name: "in a fenced block", marked: "```\nfoo ‸/\n```"),
        TriggerCase(name: "at the start of a fenced block's line", marked: "```\n‸/\n```"),
        TriggerCase(name: "in an unclosed fence", marked: "```\n‸/"),
        TriggerCase(name: "on the opening fence line", marked: "``` ‸/"),
        TriggerCase(name: "on the closing fence line", marked: "```\na\n``` ‸/"),
        TriggerCase(name: "in a tilde fence", marked: "~~~\n‸/"),
        TriggerCase(name: "in indented code", marked: "    ‸/"),
        TriggerCase(name: "in indented code after text", marked: "    foo ‸/"),
        TriggerCase(name: "in an HTML block", marked: "<div>\nfoo ‸/\n</div>"),
        TriggerCase(name: "on a link reference definition", marked: "[ref]: ‸/path"),
        TriggerCase(name: "on a table row with pipes", marked: "| a | b |\n| - | - |\n| c ‸/"),
        TriggerCase(name: "on a table row without leading pipes", marked: "a | b\n--|--\nc ‸/"),
        TriggerCase(name: "on a table header", marked: "| a ‸/ |\n| - |"),
        TriggerCase(name: "on a pipe-less line under a table", marked: "| a | b |\n| - | - |\n| c | d |\nfoo ‸/"),
        TriggerCase(name: "in an inline code span", marked: "`foo ‸/bar`"),
        TriggerCase(name: "in a double-backtick code span", marked: "``a ‸/b``"),
        TriggerCase(name: "in a link's text", marked: "[foo ‸/bar](url)"),
        TriggerCase(name: "in a link's destination", marked: "[foo]( ‸/bar)"),
        TriggerCase(name: "in an image's alt text", marked: "![foo ‸/bar](url)"),
        TriggerCase(name: "in an image's destination", marked: "![foo]( ‸/bar)"),
        TriggerCase(name: "in a reference link", marked: "[foo ‸/bar][ref]\n\n[ref]: /url"),
        TriggerCase(name: "in an autolink", marked: "<https://example.com/a>‸/"),
        TriggerCase(name: "in a code span in a quote", marked: "> `foo ‸/bar`"),
        TriggerCase(name: "in a code span in an item", marked: "- `foo ‸/bar`"),
    ]

    @Test(arguments: closed)
    func staysClosed(_ testCase: TriggerCase) {
        #expect(!Self.opens(testCase.marked))
    }

    @Test
    func aParagraphOverTheLocalParseCapDoesNotOpen() {
        let filler = String(repeating: "word ", count: LocalInlineStructure.maxSliceBytes / 5 + 10)

        #expect(!Self.opens("\(filler)‸/"))
    }

    @Test
    func aPositionWithoutASlashDoesNotOpen() {
        #expect(!SlashTrigger.opens(slashAt: 1, body: "a b"))
        #expect(!SlashTrigger.opens(slashAt: 5, body: "a /"))
        #expect(!SlashTrigger.opens(slashAt: -1, body: "/"))
    }
}
