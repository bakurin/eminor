import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct ListKeysIndentScaleTests {
    private static let pairs = 10_000

    private static func apply(_ result: EditResult, to body: String) -> String {
        let text = NSMutableString(string: body)
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return text as String
    }

    private static func lines(_ head: String, _ item: String, _ nested: String) -> String {
        head + String(repeating: item + nested, count: pairs)
    }

    @Test
    func tabOverALargeSelectionNestsEveryTopItemUnderTheOneAbove() throws {
        let body = Self.lines("- head\n", "- item\n", "  - nested\n")
        let expected = Self.lines("- head\n", "  - item\n", "    - nested\n")
        let selection = NSRange(location: 7, length: body.utf16.count - 7)
        let result = try #require(ListKeys.indent(selection: selection, body: body))
        #expect(Self.apply(result, to: body) == expected)
        #expect(FormattingEditContractTests.isValid(result, bodyLength: body.utf16.count))
    }

    @Test
    func shiftTabOverALargeSelectionMovesEveryTopItemOutOfTheParent() throws {
        let body = Self.lines("- head\n", "  - item\n", "    - nested\n")
        let expected = Self.lines("- head\n", "- item\n", "  - nested\n")
        let selection = NSRange(location: 7, length: body.utf16.count - 7)
        let result = try #require(ListKeys.outdent(selection: selection, body: body))
        #expect(Self.apply(result, to: body) == expected)
        #expect(FormattingEditContractTests.isValid(result, bodyLength: body.utf16.count))
    }

    @Test
    func tabOverAFullySelectedAlternatingListHasNothingToNestUnder() throws {
        let body = Self.lines("", "- item\n", "  - nested\n")
        let selection = NSRange(location: 0, length: body.utf16.count)
        let indented = try #require(ListKeys.indent(selection: selection, body: body))
        let outdented = try #require(ListKeys.outdent(selection: selection, body: body))
        #expect(indented.edits.isEmpty)
        #expect(outdented.edits.isEmpty)
    }
}
