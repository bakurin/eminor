import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct BlockReturnTests {
    typealias Case = ListKeysReturnTests.Case

    private static func make(_ name: String, _ input: String, _ output: String?) -> Case {
        Case(name: name, input: input, output: output)
    }

    private static func returnKey(_ marked: String) -> String? {
        let (body, selection) = FormattingBlockTests.parse(marked)
        return BlockReturn.returnKey(selection: selection, body: body).map {
            ListKeysReturnTests.apply($0, to: body)
        }
    }

    static let quoteCases: [Case] = [
        make("a quote line continues", "> a‸", "> a\n> ‸"),
        make("nested levels", "> > a‸", "> > a\n> > ‸"),
        make("markers without a space", ">a‸", ">a\n>‸"),
        make("spaced nested markers", "> > a‸", "> > a\n> > ‸"),
        make("an empty quote line ends the quote", "> a\n> ‸", "> a\n‸"),
        make("an empty nested level ends the quote", "> > ‸", "‸"),
        make("an empty line with trailing blanks", ">  ‸", "‸"),
        make("the caret before the end of the line", "> a‸b", nil),
        make("at the start of a quote line", "‸> a", nil),
        make("after the markers on an empty line in the middle", "> a\n> ‸\n> b", "> a\n‸\n> b"),
        make("a heading in a quote", "> # a‸", "> # a\n> ‸"),
        make("trailing text after the quote", "> a‸\nb", "> a\n> ‸\nb"),
        make("CRLF", "> a‸\r\nb", "> a\r\n> ‸\r\nb"),
        make("CRLF on an empty line", "> a\r\n> ‸\r\n", "> a\r\n‸\r\n"),
        make("emoji", "> 😀‸", "> 😀\n> ‸"),
        make("a selection is replaced first", "> a«b\nc»", "> a\n> ‸"),
        make("a plain line is the ordinary key", "a‸", nil),
        make("a blank line is the ordinary key", "‸", nil),
        make("a quote in code is the ordinary key", "```\n> a‸\n```", nil),
        make("a quote in indented code", "    > a‸", nil),
        make("an item in a quote is a list rule", "> - a‸", "> - a\n> - ‸"),
    ]

    static let tableCases: [Case] = [
        make("a body row adds a row", "| a | b |\n|---|---|\n| 1 | 2 |‸", "| a | b |\n|---|---|\n| 1 | 2 |\n| ‸ |  |"),
        make(
            "in the middle of a row",
            "| a | b |\n|---|---|\n| 1‸ | 2 |\n| 3 | 4 |",
            "| a | b |\n|---|---|\n| 1 | 2 |\n| ‸ |  |\n| 3 | 4 |"
        ),
        make(
            "the header row adds the first body row",
            "| a | b |‸\n|---|---|\n| 1 | 2 |",
            "| a | b |\n|---|---|\n| ‸ |  |\n| 1 | 2 |"
        ),
        make(
            "the delimiter row adds the first body row",
            "| a | b |\n|---|---|‸\n| 1 | 2 |",
            "| a | b |\n|---|---|\n| ‸ |  |\n| 1 | 2 |"
        ),
        make("a table of three cells", "a | b | c\n-|-|-\n1 | 2 | 3‸", "a | b | c\n-|-|-\n1 | 2 | 3\n| ‸ |  |  |"),
        make("a one-cell table", "| a |\n|---|\n| 1 |‸", "| a |\n|---|\n| 1 |\n| ‸ |"),
        make(
            "an empty last row leaves the table",
            "| a | b |\n|---|---|\n| 1 | 2 |\n|   |   |‸\n# after",
            "| a | b |\n|---|---|\n| 1 | 2 |\n‸# after"
        ),
        make(
            "an empty last row of a table that ends the note",
            "| a | b |\n|---|---|\n| 1 | 2 |\n|  |  |‸",
            "| a | b |\n|---|---|\n| 1 | 2 |\n‸"
        ),
        make(
            "an empty last row followed by a blank line",
            "| a |\n|---|\n| |‸\n\nz",
            "| a |\n|---|\n‸\nz"
        ),
        make(
            "an empty last row at the note's end after a line break",
            "| a |\n|---|\n| |‸\n",
            "| a |\n|---|\n‸"
        ),
        make(
            "an empty row that is not the last adds a row",
            "| a |\n|---|\n| ‸|\n| 1 |",
            "| a |\n|---|\n| |\n| ‸ |\n| 1 |"
        ),
        make("the start of the first line", "‸| a |\n|---|\n| 1 |", nil),
        make("the start of the note's first line", "‸| a | b |\n|---|---|", nil),
        make("CRLF", "| a |\r\n|---|\r\n| 1 |‸\r\nz", "| a |\r\n|---|\r\n| 1 |\r\n| ‸ |\r\nz"),
        make("in a quote", "> | a |\n> |---|\n> | 1 |‸", "> | a |\n> |---|\n> | 1 |\n> | ‸ |"),
        make(
            "a selection is replaced first",
            "| a |\n|---|\n| 1«x |\n| y»z |",
            "| a |\n|---|\n| 1z |\n| ‸ |"
        ),
        make("a pipe in plain text is no table", "a | b‸", nil),
    ]

    static let codeCases: [Case] = [
        make("a fence line", "```swift‸\nlet a\n```", nil),
        make("a code line", "```\nlet a‸\n```", nil),
        make("a code line in a list item", "- a\n  ```\n  let a‸\n  ```", nil),
        make("a table-like line in code", "```\n| a | b |‸\n```", nil),
        make("a quote-like line in code", "```\n> a‸\n```", nil),
        make("an unclosed fence", "```\n> a‸", nil),
    ]

    @Test(arguments: quoteCases + tableCases + codeCases)
    func returnKey(_ testCase: Case) {
        let result = Self.returnKey(testCase.input)
        if let expected = testCase.output {
            expectSameBytes(result ?? "nil", expected)
        } else {
            #expect(result == nil)
        }
    }

    @Test func listRulesComeBeforeTableAndQuoteRules() {
        let marked = "> - a‸"
        let (body, selection) = FormattingBlockTests.parse(marked)
        #expect(
            BlockReturn.returnKey(selection: selection, body: body)
                == ListKeys.returnKey(selection: selection, body: body)
        )
    }

    @Test func editsAreAscendingAndInsideTheBody() throws {
        for testCase in Self.quoteCases + Self.tableCases {
            let (body, selection) = FormattingBlockTests.parse(testCase.input)
            guard let result = BlockReturn.returnKey(selection: selection, body: body) else {
                continue
            }
            var previousEnd = 0
            for edit in result.edits {
                #expect(edit.range.location >= previousEnd, "\(testCase.name)")
                previousEnd = NSMaxRange(edit.range)
            }
            #expect(previousEnd <= (body as NSString).length, "\(testCase.name)")
        }
    }

    struct DownCase: Sendable, CustomTestStringConvertible {
        let name: String
        let input: String
        // The note with the caret where `↓` takes it, or `nil` for the ordinary key
        let output: String?

        var testDescription: String { name }
    }

    private static func down(_ name: String, _ input: String, _ output: String?) -> DownCase {
        DownCase(name: name, input: input, output: output)
    }

    static let downCases: [DownCase] = [
        down("the last code line", "```\na\nb‸\n```\nafter", "```\na\nb\n```\n‸after"),
        down("the last code line with a language", "```swift\nlet a‸\n```\nafter", "```swift\nlet a\n```\n‸after"),
        down("a block that ends the note", "```\na‸\n```", "```\na\n```‸"),
        down("a block that ends the note with a line break", "```\na‸\n```\n", "```\na\n```\n‸"),
        down("an unclosed block goes to the note's end", "```\na\nb‸c", "```\na\nbc‸"),
        down("an unclosed block with the caret at the note's end", "```\na\nb‸", nil),
        down("an empty block", "```‸\n```\nafter", "```\n```\n‸after"),
        down("a tilde fence", "~~~\na‸\n~~~\nafter", "~~~\na\n~~~\n‸after"),
        down("a longer closing fence", "```\na‸\n`````\nafter", "```\na\n`````\n‸after"),
        down("the caret in the middle of the last line", "```\nab‸cd\n```\nafter", "```\nabcd\n```\n‸after"),
        down("a line that is not the last", "```\na‸\nb\n```", nil),
        down("a fenced block in a list item", "- a\n  ```\n  b‸\n  ```\n  c", "- a\n  ```\n  b\n  ```\n‸  c"),
        down("a fenced block in a quote", "> ```\n> b‸\n> ```\n> c", "> ```\n> b\n> ```\n‸> c"),
        down("CRLF", "```\r\na‸\r\n```\r\nafter", "```\r\na\r\n```\r\n‸after"),
        down("emoji", "```\n😀‸\n```\nafter", "```\n😀\n```\n‸after"),
        down("outside code", "a‸\nb", nil),
        down("the closing fence line", "```\na\n```‸\nb", nil),
        down("indented code", "    a‸\nb", nil),
        down("a plain note", "‸", nil),
    ]

    @Test(arguments: downCases)
    func lineDown(_ testCase: DownCase) {
        let (body, selection) = FormattingBlockTests.parse(testCase.input)
        let target = BlockReturn.lineDown(from: selection.location, body: body)
        guard let expected = testCase.output else {
            #expect(target == nil)
            return
        }
        let rendered: String
        if let target {
            rendered = FormattingBlockTests.render(body, NSRange(location: target, length: 0))
        } else {
            rendered = "nil"
        }
        expectSameBytes(rendered, expected)
    }
}
