import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FormattingTaskTests {
    static let cases: [FormattingBlockTests.Case] = [
        make("checks one task", "- [ ] a‸b", "- [x] a‸b"),
        make("unchecks one task", "- [x] a‸b", "- [ ] a‸b"),
        make("an upper-case X counts as checked", "- [X] a‸b", "- [ ] a‸b"),
        make("several become checked unless all are", "«- [ ] a\n- [x] b\n- [ ] c»", "«- [x] a\n- [x] b\n- [x] c»"),
        make("all checked become unchecked", "«- [x] a\n- [X] b»", "«- [ ] a\n- [ ] b»"),
        make("lines that are not tasks are skipped", "«- [ ] a\n- b\ntext»", "«- [x] a\n- b\ntext»"),
        make("a numbered task", "1. [ ] a‸", "1. [x] a‸"),
        make("in a quote", "> - [ ] a‸", "> - [x] a‸"),
        make("in a nested quote and list", "> > - x\n> >   - [ ] a‸", "> > - x\n> >   - [x] a‸"),
        make("in a nested list", "- [ ] a\n  - [ ] b‸", "- [ ] a\n  - [x] b‸"),
        make("selection ending at a line start leaves that line", "«- [ ] a\n»- [ ] b", "«- [x] a\n»- [ ] b"),
        make("the selection keeps its words", "- [ ] «ab» c", "- [x] «ab» c"),
        make("CRLF and emoji", "- [ ] 😀 a\r\n- [ ] b‸", "- [ ] 😀 a\r\n- [x] b‸"),
        make("no task is unavailable", "pl‸ain", nil),
        make("an item without a checkbox is unavailable", "- it‸em", nil),
        make("a checkbox in the text is not a task", "- a [ ] b‸", nil),
        make("inside a fence is unavailable", "```\n- [ ] a‸\n```", nil),
        make("inside indented code is unavailable", "text\n\n    - [ ] a‸", nil),
    ]

    private static func make(_ name: String, _ input: String, _ output: String?) -> FormattingBlockTests.Case {
        FormattingBlockTests.Case(name: name, command: .toggleTask, input: input, output: output)
    }

    @Test(arguments: cases)
    func toggles(_ testCase: FormattingBlockTests.Case) {
        expectSameBytes(FormattingBlockTests.run(testCase.command, testCase.input), testCase.output)
    }

    @Test
    func repeatingRestoresTheText() {
        let (body, selection) = FormattingBlockTests.parse("«- [ ] a\n- [x] b»")
        guard case .edit(let first) = Formatting.apply(.toggleTask, selection: selection, body: body) else {
            Issue.record("unavailable")
            return
        }
        let once = NSMutableString(string: body)
        for edit in first.edits.reversed() {
            once.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        guard case .edit(let second) = Formatting.apply(.toggleTask, selection: first.selection, body: once as String)
        else {
            Issue.record("unavailable")
            return
        }
        let twice = NSMutableString(string: once)
        for edit in second.edits.reversed() {
            twice.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        expectSameBytes(twice as String, "- [ ] a\n- [ ] b")
    }
}
