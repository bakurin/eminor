import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct ListKeysReturnTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let input: String
        // `nil` means the key keeps its ordinary behaviour
        let output: String?

        var testDescription: String { name }
    }

    private static func make(_ name: String, _ input: String, _ output: String?) -> Case {
        Case(name: name, input: input, output: output)
    }

    static func apply(_ result: EditResult, to body: String) -> String {
        let text = NSMutableString(string: body)
        var previousEnd = 0
        for edit in result.edits {
            #expect(edit.range.location >= previousEnd)
            previousEnd = NSMaxRange(edit.range)
        }
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return FormattingBlockTests.render(text as String, result.selection)
    }

    static func returnKey(_ marked: String) -> String? {
        let (body, selection) = FormattingBlockTests.parse(marked)
        return ListKeys.returnKey(selection: selection, body: body).map { apply($0, to: body) }
    }

    static func lineBreak(_ marked: String) -> String? {
        let (body, selection) = FormattingBlockTests.parse(marked)
        return ListKeys.lineBreak(selection: selection, body: body).map { apply($0, to: body) }
    }

    static let returnCases: [Case] = [
        make("a bullet continues", "- a‸", "- a\n- ‸"),
        make("another bullet character is kept", "* a‸", "* a\n* ‸"),
        make("indentation is kept", "  - a‸", "  - a\n  - ‸"),
        make("a nested item", "- a\n  - b‸", "- a\n  - b\n  - ‸"),
        make("a new task is unchecked", "- [x] done‸", "- [x] done\n- [ ] ‸"),
        make("the text after the caret moves", "- ab‸cd", "- ab\n- ‸cd"),
        make("the caret right after the marker", "- ‸ab", "- \n- ‸ab"),
        make("on a continuation line the next item starts", "- a\n  more‸", "- a\n  more\n- ‸"),
        make("a continuation line of an empty item keeps the marker", "-\n  foo‸", "-\n  foo\n-‸"),
        make("an emoji item", "- 😀 a‸", "- 😀 a\n- ‸"),
        make("the caret after a family sequence", "- 👨‍👩‍👧‸x", "- 👨‍👩‍👧\n- ‸x"),
        make("a combining mark", "1. e\u{301}‸", "1. e\u{301}\n2. ‸"),
        make("CRLF numbered continues", "1. a‸\r\n2. b", "1. a\r\n2. ‸\r\n3. b"),
        make("a lazy continuation line", "- a\nmore‸", "- a\nmore\n- ‸"),
        make("the item above the caret has children", "- a‸\n  - b", "- a\n- ‸\n  - b"),
        make("in a quote the markers are kept", "> - a‸", "> - a\n> - ‸"),
        make("in a nested quote", "> > - a‸", "> > - a\n> > - ‸"),
        make("a number continues", "1. a‸", "1. a\n2. ‸"),
        make("a number with a paren", "3) a‸", "3) a\n4) ‸"),
        make("the numbers after are renumbered", "1. a‸\n2. b\n3. c", "1. a\n2. ‸\n3. b\n4. c"),
        make("a list keeps its first number", "5. a‸\n6. b", "5. a\n6. ‸\n7. b"),
        make("equal numbers stay equal", "1. a‸\n1. b\n1. c", "1. a\n1. ‸\n1. b\n1. c"),
        make(
            "a nested number list is renumbered on its own",
            "1. a\n   1. b‸\n   2. c\n2. d",
            "1. a\n   1. b\n   2. ‸\n   3. c\n2. d"
        ),
        make("a wide number", "9. a‸\n10. b", "9. a\n10. ‸\n11. b"),
        make("a task number", "1. [ ] a‸", "1. [ ] a\n2. [ ] ‸"),
        make("the selection is replaced first", "- a«bc»d", "- a\n- ‸d"),
        make("a selection over several lines", "- a«b\n- c»d", "- a\n- ‸d"),
        make("a selection renumbers what follows", "1. a«b\n2. c»d\n3. e", "1. a\n2. ‸d\n3. e"),
        make("CRLF", "- a‸\r\n- b", "- a\r\n- ‸\r\n- b"),
        make("emoji before the caret", "- 😀‸", "- 😀\n- ‸"),
        make("the caret at the note's end after a line break", "- a\n- b‸\n", "- a\n- b\n- ‸\n"),
        make("an empty bullet at the top level loses its marker", "- a\n- ‸", "- a\n‸"),
        make("an empty bullet with no text before", "- ‸", "‸"),
        make("an empty bare marker", "-‸", "‸"),
        make("an empty task", "- [ ] ‸", "‸"),
        make("an empty item in a quote keeps the quote", "> - ‸", "> ‸"),
        make("an empty nested item moves out", "- a\n  - ‸", "- a\n- ‸"),
        make("an empty deeper item moves out one level", "- a\n  - b\n    - ‸", "- a\n  - b\n  - ‸"),
        make("an empty nested item in a quote", "> - a\n>   - ‸", "> - a\n> - ‸"),
        make("an empty nested number joins the list", "1. a\n   1. ‸\n2. b", "1. a\n2. ‸\n3. b"),
        make("an empty nested number after a nested sibling", "1. a\n   1. b\n   2. ‸", "1. a\n   1. b\n2. ‸"),
        make("an empty nested bullet under a number keeps its marker", "1. a\n   - ‸", "1. a\n- ‸"),
        make("an empty top number renumbers the rest", "1. a\n2. ‸\n3. b\n4. c", "1. a\n‸\n2. b\n3. c"),
        make("an empty top number with equal numbers", "1. a\n1. ‸\n1. b", "1. a\n‸\n1. b"),
        make(
            "a line of twenty digits above is no item",
            "99999999999999999999. a\n- b‸",
            "99999999999999999999. a\n- b\n- ‸"
        ),
        make("a line of twenty digits as the caret line", "99999999999999999999. a‸", nil),
        make("the number stops at nine digits", "999999999. a‸", "999999999. a\n999999999. ‸"),
        make(
            "renumbering stops at nine digits",
            "999999998. a‸\n999999999. b\n3. c",
            "999999998. a\n999999999. ‸\n999999999. b\n999999999. c"
        ),
        make("before the marker", "‸- a", nil),
        make("in the indentation before the marker", " ‸ - a", nil),
        make("inside the marker", "1‸. a", nil),
        make("before a checkbox", "- ‸[ ] a", nil),
        make("outside lists", "plain‸", nil),
        make("a quote line", "> a‸", nil),
        make("a blank line between items", "- a\n‸\n- b", nil),
        make("a heading", "# a‸", nil),
        make("an item inside an html block", "<div>\n- a‸\n</div>", nil),
        make("an item inside a comment after a blank line", "<!--\n\n- a‸\n-->", nil),
        make("a fenced block", "```\n- a‸\n```", nil),
        make("a fence inside an item", "- ```\n  code‸\n  ```", nil),
        make("the line that opens a fence in an item", "- ```‸", nil),
        make("indented code", "text\n\n    - a‸", nil),
        make("a table row", "| a | b |\n| - | - |\n| c‸ | d |", nil),
    ]

    @Test(arguments: returnCases)
    func returnKey(_ testCase: Case) {
        expectSameBytes(Self.returnKey(testCase.input), testCase.output)
    }

    static let lineBreakCases: [Case] = [
        make("a bullet", "- a‸b", "- a\n  ‸b"),
        make("a task", "- [ ] a‸", "- [ ] a\n      ‸"),
        make("a number", "1. a‸", "1. a\n   ‸"),
        make("a wide number", "10. a‸", "10. a\n    ‸"),
        make("a nested item", "- a\n  - b‸", "- a\n  - b\n    ‸"),
        make("in a quote the markers are kept", "> - item‸", "> - item\n>   ‸"),
        make("in a nested quote", "> > 1. item‸", "> > 1. item\n> >    ‸"),
        make("on a continuation line", "- a\n  more‸", "- a\n  more\n  ‸"),
        make("CRLF", "- a‸\r\n- b", "- a\r\n  ‸\r\n- b"),
        make("the note's CRLF when the item is last", "x\r\n- a‸", "x\r\n- a\r\n  ‸"),
        make("an empty item", "- ‸", "- \n  ‸"),
        make("the selection is replaced first", "- a«bc»d", "- a\n  ‸d"),
        make("outside lists", "plain‸", nil),
        make("in a quote outside a list", "> a‸", nil),
        make("before the marker", "‸- a", nil),
        make("inside a fence", "```\n- a‸\n```", nil),
    ]

    @Test(arguments: lineBreakCases)
    func lineBreak(_ testCase: Case) {
        expectSameBytes(Self.lineBreak(testCase.input), testCase.output)
    }

    @Test
    func anOutOfRangeSelectionIsIgnored() {
        #expect(ListKeys.returnKey(selection: NSRange(location: 9, length: 0), body: "- a") == nil)
        #expect(ListKeys.lineBreak(selection: NSRange(location: 1, length: 9), body: "- a") == nil)
    }

    @Test
    func theSelectionResultEditsAreAscending() {
        let (body, selection) = FormattingBlockTests.parse("1. a«b\n2. c»d\n3. e\n4. f")
        guard let result = ListKeys.returnKey(selection: selection, body: body) else {
            Issue.record("expected a result")
            return
        }
        let starts = result.edits.map(\.range.location)
        #expect(starts == starts.sorted())
    }
}
