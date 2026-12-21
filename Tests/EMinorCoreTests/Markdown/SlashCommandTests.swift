import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct SlashCommandTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let command: SlashCommand
        let input: String
        let output: String?

        init(_ command: SlashCommand, _ input: String, _ output: String?) {
            self.command = command
            self.input = input
            self.output = output
        }

        var testDescription: String { "\(command) \(input.debugDescription)" }
    }

    static func result(_ command: SlashCommand, _ marked: String) -> (body: String, result: EditResult)? {
        let (body, trigger) = FormattingBlockTests.parse(marked)
        guard case .edit(let result) = command.apply(trigger: trigger, body: body) else {
            return nil
        }
        return (body, result)
    }

    static func run(_ command: SlashCommand, _ marked: String) -> String? {
        guard let (body, result) = Self.result(command, marked) else {
            return nil
        }
        let text = NSMutableString(string: body)
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return FormattingBlockTests.render(text as String, result.selection)
    }

    // MARK: Removal

    static let removalBodies = ["«/x»", "a\n«/x»\nb", "a\n«/x»", "«/x»\r\nb", "a\r\n«/x»"]

    @Test(arguments: SlashCommand.allCases, removalBodies)
    func resultsHonourTheEditContractAndLeaveNoTrigger(_ command: SlashCommand, _ marked: String) throws {
        let (body, result) = try #require(Self.result(command, marked))
        #expect(FormattingEditContractTests.isValid(result, bodyLength: body.utf16.count))
        let text = try #require(Self.run(command, marked))
        #expect(!text.contains("/x"))
        #expect(result.selection.length == 0)
    }

    @Test(arguments: SlashCommand.allCases, [NSRange(location: 99, length: 1), NSRange(location: 2, length: 0)])
    func aRangeOutsideTheBodyOrEmptyIsUnavailable(_ command: SlashCommand, _ range: NSRange) {
        #expect(command.apply(trigger: range, body: "a\n/x\nb") == .unavailable)
    }

    @Test(arguments: SlashCommand.allCases)
    func aRangeSpanningLinesIsUnavailable(_ command: SlashCommand) {
        #expect(command.apply(trigger: NSRange(location: 2, length: 4), body: "a\n/x\nb") == .unavailable)
        #expect(command.apply(trigger: NSRange(location: 2, length: 4), body: "a\r\n/x\r\nb") == .unavailable)
    }

    @Test
    func aCommandEditAtTheTriggerMergesWithTheRemoval() throws {
        let (body, result) = try #require(Self.result(.link, "foo «/link»"))
        #expect(result.edits == [TextEdit(range: NSRange(location: 4, length: 5), replacement: "[]()")])
        #expect(FormattingEditContractTests.isValid(result, bodyLength: body.utf16.count))
        #expect(result.selection == NSRange(location: 5, length: 0))
    }

    @Test
    func aCommandEditEndingAtTheTriggerMergesWithTheRemoval() throws {
        let (_, result) = try #require(Self.result(.numberedList, "- «/numbered»"))
        #expect(result.edits.count == 1)
        #expect(result.edits.first?.range == NSRange(location: 0, length: 11))
    }

    @Test
    func aCommandEditStartingAtTheTriggerMergesWithTheRemoval() throws {
        let (body, result) = try #require(Self.result(.heading1, "foo «/h1»\n---"))
        #expect(FormattingEditContractTests.isValid(result, bodyLength: body.utf16.count))
        expectSameBytes(try #require(Self.run(.heading1, "foo «/h1»\n---")), "# foo ‸")
    }

    @Test
    func aTriggerThatDoesNotOpenIsUnavailable() {
        #expect(Self.run(.heading1, "```\n«/h1»\n```") == nil)
        #expect(Self.run(.codeBlock, "`a «/code»`") == nil)
        #expect(Self.run(.table, "| a |\n| - |\n| «/table» |") == nil)
        #expect(Self.run(.link, "a«/link»") == nil)
    }

    // MARK: Headings, lists, Quote and Link

    static let formatCases: [Case] = [
        Case(.heading1, "«/h1»", "# ‸"),
        Case(.heading1, "text «/h1»", "# text ‸"),
        Case(.heading2, "«/h2»\nb", "## ‸\nb"),
        Case(.heading3, "a\n«/h3»", "a\n### ‸"),
        Case(.heading1, "> «/h1»", "> # ‸"),
        Case(.heading1, "- «/h1»", "# ‸"),
        Case(.bulletedList, "«/bullet»", "- ‸"),
        Case(.numberedList, "«/numbered»", "1. ‸"),
        Case(.numberedList, "1. a\n«/numbered»", "1. a\n2. ‸"),
        Case(.taskList, "«/task»", "- [ ] ‸"),
        Case(.quote, "«/quote»", "> ‸"),
        Case(.quote, "a «/quote»", "> a ‸"),
        Case(.link, "«/link»", "[‸]()"),
        Case(.link, "😀 «/link»", "😀 [‸]()"),
        // A slash item never removes a format
        Case(.heading1, "# foo «/h1»", "# foo ‸"),
        Case(.bulletedList, "- a «/bullet»", "- a ‸"),
        Case(.numberedList, "1. a «/numbered»", "1. a ‸"),
        Case(.taskList, "- [ ] a «/task»", "- [ ] a ‸"),
        Case(.quote, "> a «/quote»", "> a ‸"),
        Case(.heading2, "# foo «/h2»", "## foo ‸"),
        Case(.numberedList, "- a «/numbered»", "1. a ‸"),
        Case(.bulletedList, "- [ ] a «/bullet»", "- a ‸"),
        Case(.taskList, "- a «/task»", "- [ ] a ‸"),
        Case(.bulletedList, "1. a «/bullet»", "- a ‸"),
    ]

    @Test(arguments: formatCases)
    func formattingItems(_ testCase: Case) {
        expectSameBytes(Self.run(testCase.command, testCase.input) ?? "nil", testCase.output ?? "nil")
    }
}
