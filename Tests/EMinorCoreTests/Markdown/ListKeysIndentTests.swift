import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct ListKeysIndentTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let input: String
        // `nil` means the key keeps its ordinary behaviour; the input itself means a result with no edits
        let output: String?

        var testDescription: String { name }
    }

    private static func make(_ name: String, _ input: String, _ output: String?) -> Case {
        Case(name: name, input: input, output: output)
    }

    static func indent(_ marked: String) -> EditResult? {
        let (body, selection) = FormattingBlockTests.parse(marked)
        return ListKeys.indent(selection: selection, body: body)
    }

    static func outdent(_ marked: String) -> EditResult? {
        let (body, selection) = FormattingBlockTests.parse(marked)
        return ListKeys.outdent(selection: selection, body: body)
    }

    static func rendered(_ result: EditResult?, _ marked: String) -> String? {
        guard let result else {
            return nil
        }
        return ListKeysReturnTests.apply(result, to: FormattingBlockTests.parse(marked).body)
    }

    static let indentCases: [Case] = [
        make("a tab-indented sibling nests by a whole level", "- a\n\t- b\n\t- c‸", "- a\n\t- b\n      - c‸"),
        make("a bullet nests under the one above", "- a\n- b‸", "- a\n  - b‸"),
        make("not under a nested item in between", "- a\n  - b\n- c‸", "- a\n  - b\n  - c‸"),
        make("the children move along", "- a\n- b‸\n  - c", "- a\n  - b‸\n    - c"),
        make("a continuation line moves along", "- a\n- b‸\n  more", "- a\n  - b‸\n    more"),
        make("the caret on a continuation line", "- a\n- b\n  mo‸re", "- a\n  - b\n    mo‸re"),
        make("a blank line gets no trailing spaces", "- a\n- b‸\n\n  more", "- a\n  - b‸\n\n    more"),
        make("a wide number", "10. a\n11. b‸", "10. a\n    1. b‸"),
        make("a task nests at the marker's content", "- [ ] a\n- [ ] b‸", "- [ ] a\n  - [ ] b‸"),
        make("a moved item keeps its own marker", "- a\n* b‸", "- a\n* b‸"),
        make("an item of another marker keeps it", "1. a\n   - b\n   * c‸", "1. a\n   - b\n   * c‸"),
        make("in a quote", "> - a\n> - b‸", "> - a\n>   - b‸"),
        make("in a nested quote", "> > - a\n> > - b‸", "> > - a\n> >   - b‸"),
        make("the first item has nothing to nest under", "- a‸\n- b", "- a‸\n- b"),
        make("the first item of a nested list", "- a\n  - b‸", "- a\n  - b‸"),
        make("the caret before the text", "- a\n‸- b", "- a\n  ‸- b"),
        make("CRLF", "- a\r\n- b‸", "- a\r\n  - b‸"),
        make("emoji", "- 😀\n- b😀‸", "- 😀\n  - b😀‸"),
        make("a selection moves every item", "- a\n- «b\n- c»", "- a\n  - «b\n  - c»"),
        make("a selection with the first item moves nothing", "- «a\n- b»", "- «a\n- b»"),
        make("a selection stops at the next line start", "- a\n- «b\n»- c", "- a\n  - «b\n»- c"),
        make("a numbered item joins the list below", "1. a\n   1. b\n2. c‸\n3. d", "1. a\n   1. b\n   2. c‸\n2. d"),
        make("a numbered item starting a list is numbered from 1", "1. a\n2. b‸\n3. c", "1. a\n   1. b‸\n2. c"),
        make("equal numbers stay equal", "1. a\n1. b‸\n1. c", "1. a\n   1. b‸\n1. c"),
        make("equal numbers in the list it joins", "1. a\n   1. b\n1. c‸", "1. a\n   1. b\n   1. c‸"),
        make(
            "selected numbers stay consecutive",
            "1. a\n   1. b\n2. «c\n3. d»\n4. e",
            "1. a\n   1. b\n   2. «c\n   3. d»\n2. e"
        ),
        make("a task with a number", "1. [ ] a\n2. [ ] b‸", "1. [ ] a\n   1. [ ] b‸"),
        make("a bullet under a number", "1. a\n- b‸", "1. a\n- b‸"),
        make("outside lists", "plain‸", nil),
        make("a quote line", "> a‸", nil),
        make("a blank line", "- a\n‸\n- b", nil),
        make("a heading", "# a‸", nil),
        make("a fenced block", "```\n- a\n- b‸\n```", nil),
        make("a fence inside an item", "- x\n- ```\n  code‸\n  ```", nil),
        make("indented code", "text\n\n    - a\n    - b‸", nil),
        make("a table row", "| a | b |\n| - | - |\n| c‸ | d |", nil),
    ]

    @Test(arguments: indentCases)
    func indent(_ testCase: Case) {
        expectSameBytes(Self.rendered(Self.indent(testCase.input), testCase.input), testCase.output)
    }

    static let outdentCases: [Case] = [
        make("a tab-indented child moves out", "- a\n\t- b‸", "- a\n- b‸"),
        make("a tab-indented grandchild moves out one level", "- a\n\t- b\n\t\t- c‸", "- a\n\t- b\n    - c‸"),
        make("a nested bullet moves out", "- a\n  - b‸", "- a\n- b‸"),
        make("the children move along", "- a\n  - b‸\n    - c", "- a\n- b‸\n  - c"),
        make("a deeper item moves one level", "- a\n  - b\n    - c‸", "- a\n  - b\n  - c‸"),
        make("a continuation line moves along", "- a\n  - b‸\n    more", "- a\n- b‸\n  more"),
        make("a wide number", "10. a\n    1. b‸", "10. a\n11. b‸"),
        make("a task", "- [ ] a\n  - [ ] b‸", "- [ ] a\n- [ ] b‸"),
        make("in a quote", "> - a\n>   - b‸", "> - a\n> - b‸"),
        make("in a nested quote", "> > - a\n> >   - b‸", "> > - a\n> > - b‸"),
        make("two levels at once", "- a\n    - b‸", "- a\n- b‸"),
        make("the top level has nowhere to go", "- a‸", "- a‸"),
        make("a top level item in a quote", "> - a‸", "> - a‸"),
        make("CRLF", "- a\r\n  - b‸", "- a\r\n- b‸"),
        make("a selection moves every item", "- a\n  - «b\n  - c»", "- a\n- «b\n- c»"),
        make("a selection of a top level item and its child moves nothing", "- «a\n  - b»", "- «a\n  - b»"),
        make("a number joins the parent's list", "1. a\n   1. b‸\n2. c", "1. a\n2. b‸\n3. c"),
        make("the nested siblings after it stay", "1. a\n   1. b‸\n   2. x\n2. c", "1. a\n2. b‸\n   2. x\n3. c"),
        make("equal numbers stay equal", "1. a\n   1. b‸\n1. c", "1. a\n1. b‸\n1. c"),
        make("selected numbers stay consecutive", "1. a\n   1. «b\n   2. c»\n2. d", "1. a\n2. «b\n3. c»\n4. d"),
        make("a bullet out of a number keeps its marker", "1. a\n   - b‸\n2. c", "1. a\n- b‸\n2. c"),
        make("a number out of a bullet keeps its number", "- a\n  1. b‸\n- c", "- a\n1. b‸\n- c"),
        make("outside lists", "plain‸", nil),
        make("a quote line", "> a‸", nil),
        make("a fenced block", "```\n- a\n  - b‸\n```", nil),
        make("indented code", "text\n\n    - a\n      - b‸", nil),
    ]

    @Test(arguments: outdentCases)
    func outdent(_ testCase: Case) {
        expectSameBytes(Self.rendered(Self.outdent(testCase.input), testCase.input), testCase.output)
    }

    @Test(arguments: ["- a‸\n- b", "- «a\n- b»", "- a\n  - b‸"])
    func indentWithNothingToNestUnderHasNoEdits(_ marked: String) {
        #expect(Self.indent(marked)?.edits.isEmpty == true)
    }

    @Test(arguments: ["- a‸", "> - a‸", "- a\n- «b\n- c»"])
    func outdentAtTheTopLevelHasNoEdits(_ marked: String) {
        #expect(Self.outdent(marked)?.edits.isEmpty == true)
    }

    @Test
    func theEditsAreAscending() {
        let (body, selection) = FormattingBlockTests.parse("1. a\n   1. b\n2. «c\n3. d»\n4. e\n5. f")
        let edits = ListKeys.indent(selection: selection, body: body)?.edits ?? []
        #expect(!edits.isEmpty)
        var previousEnd = 0
        for edit in edits {
            #expect(edit.range.location >= previousEnd)
            previousEnd = NSMaxRange(edit.range)
        }
    }

    @Test
    func anOutOfRangeSelectionIsIgnored() {
        #expect(ListKeys.indent(selection: NSRange(location: 9, length: 0), body: "- a") == nil)
        #expect(ListKeys.outdent(selection: NSRange(location: 1, length: 9), body: "- a") == nil)
    }

    @Test
    func indentingThenOutdentingRestoresTheNote() {
        let marked = "1. a\n2. b‸\n   more\n3. c"
        let (body, selection) = FormattingBlockTests.parse(marked)
        guard let indented = ListKeys.indent(selection: selection, body: body) else {
            Issue.record("no result")
            return
        }
        let text = NSMutableString(string: body)
        for edit in indented.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        let outdented = ListKeys.outdent(selection: indented.selection, body: text as String)
        let again = NSMutableString(string: text as String)
        for edit in outdented?.edits.reversed() ?? [] {
            again.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        #expect(again as String == body)
    }

    @Test
    func aSelectionThroughTheTrailingNewlineLeavesTheEmptyLastLineAlone() throws {
        let body = "- a\n- b\n"
        let selection = NSRange(location: 4, length: 4)
        let result = try #require(ListKeys.indent(selection: selection, body: body))
        #expect(result.edits.map(\.range) == [NSRange(location: 4, length: 0)])
    }
}
