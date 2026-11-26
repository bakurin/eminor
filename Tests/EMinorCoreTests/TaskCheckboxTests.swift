import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct TaskCheckboxTests {
    struct ToggleCase: Sendable, CustomTestStringConvertible {
        let body: String
        let expectedBody: String

        var testDescription: String {
            body.debugDescription
        }
    }

    private func apply(_ edit: TextEdit, to body: String) -> String {
        (body as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    @Test(
        arguments: [
            ToggleCase(body: "- [ ] a", expectedBody: "- [x] a"),
            ToggleCase(body: "- [x] a", expectedBody: "- [ ] a"),
            ToggleCase(body: "- [X] a", expectedBody: "- [ ] a"),
            ToggleCase(
                body: "intro\r\n\r\n- [ ] a\r\n- [x] b\r\n",
                expectedBody: "intro\r\n\r\n- [x] a\r\n- [x] b\r\n"
            ),
            ToggleCase(body: "héllo 😀 e\u{301}\n\n- [ ] a", expectedBody: "héllo 😀 e\u{301}\n\n- [x] a"),
        ])
    func togglesFirstCheckbox(_ testCase: ToggleCase) throws {
        let checkbox = try #require(MarkdownStyler().style(testCase.body).checkboxes.first)
        let edit = try #require(checkbox.toggle(in: testCase.body))
        expectSameBytes(apply(edit, to: testCase.body), testCase.expectedBody)
    }

    @Test func toggledBodyReportsNewState() throws {
        let body = "- [ ] a\n- [x] b"
        let styler = MarkdownStyler()
        let checkbox = try #require(styler.style(body).checkboxes.first)
        let toggled = apply(try #require(checkbox.toggle(in: body)), to: body)
        #expect(styler.style(toggled).checkboxes.map(\.isChecked) == [true, true])
    }

    @Test func staleStylingYieldsNoEdit() {
        let checkbox = TaskCheckbox(range: NSRange(location: 2, length: 3), isChecked: false)
        #expect(checkbox.toggle(in: "- [y] a") == nil)
        #expect(checkbox.toggle(in: "- a b c") == nil)
        #expect(checkbox.toggle(in: "- [") == nil)
        #expect(checkbox.toggle(in: "") == nil)
        #expect(checkbox.toggle(in: "[ ] a") == nil)
    }

    @Test func staleRangesOfTheWrongShapeYieldNoEdit() {
        #expect(TaskCheckbox(range: NSRange(location: -1, length: 3), isChecked: false).toggle(in: "- [ ] a") == nil)
        #expect(TaskCheckbox(range: NSRange(location: 2, length: 2), isChecked: false).toggle(in: "- [x]] a") == nil)
        #expect(TaskCheckbox(range: NSRange(location: 2, length: 4), isChecked: false).toggle(in: "- [x]] a") == nil)
        #expect(TaskCheckbox(range: NSRange(location: 2, length: 3), isChecked: false).toggle(in: "- [x]] a") != nil)
        #expect(TaskCheckbox(range: NSRange(location: 6, length: 3), isChecked: false).toggle(in: "- [ ] a") == nil)
    }

    @Test func upperCaseCheckboxTogglesThroughABridgedString() throws {
        let body = String(NSMutableString(string: "\u{1F600} é\n- [X] a"))
        let checkbox = try #require(MarkdownStyler().style(body).checkboxes.first)
        let edit = try #require(checkbox.toggle(in: body))
        #expect(edit.replacement == " ")
        #expect((body as NSString).substring(with: edit.range) == "X")
    }

    @Test func rangeSplittingScalarYieldsNoEdit() {
        let checkbox = TaskCheckbox(range: NSRange(location: 1, length: 3), isChecked: false)
        #expect(checkbox.toggle(in: "😀[ ] a") == nil)
    }
}
