import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct FormattingEditContractTests {
    static func isValid(_ result: EditResult, bodyLength: Int) -> Bool {
        var previousEnd = 0
        for edit in result.edits {
            guard edit.range.location >= previousEnd, edit.range.length >= 0, NSMaxRange(edit.range) <= bodyLength
            else {
                return false
            }
            previousEnd = NSMaxRange(edit.range)
        }
        return true
    }

    @Test(arguments: [
        ("**a* b**‸", "*a* b*"), ("**a‸* b**", "*a b**"), ("«**a* b**»", "*a b*"),
        ("**«a»* b**", "*a b*"),
    ])
    func removingItalicFromNestedEmphasisEditsEachMarkerOnce(_ marked: String, _ expected: String) {
        let (body, selection) = FormattingBlockTests.parse(marked)
        guard case .edit(let result) = Formatting.apply(.italic, selection: selection, body: body) else {
            Issue.record("expected an edit")
            return
        }
        #expect(Self.isValid(result, bodyLength: body.utf16.count))
        let ranges = result.edits.map { [$0.range.location, $0.range.length] }
        #expect(ranges.count == Set(ranges).count)
        let text = NSMutableString(string: body)
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        expectSameBytes(text as String, expected)
    }

    private static let alphabet: [String] = [
        "*", "**", "_", "~", "~~", "`", "[", "](", ")", "a", "b", " ", "\n", "\t", "- ", "1. ", "> ", "# ", "- [ ] ",
        "```",
        "    ", "  ", "😀", "<div>", "\r\n", "9999999999",
    ]

    private static func randomBody(_ random: inout SeededGenerator) -> String {
        let count = Int.random(in: 1...24, using: &random)
        return (0..<count).map { _ in alphabet.randomElement(using: &random) ?? "" }.joined()
    }

    private static func randomSelection(in length: Int, _ random: inout SeededGenerator) -> NSRange {
        let location = Int.random(in: 0...length, using: &random)
        let selected = Bool.random(using: &random) ? 0 : Int.random(in: 0...(length - location), using: &random)
        return NSRange(location: location, length: selected)
    }

    @Test
    func everyRuleReturnsAscendingNonOverlappingEdits() {
        var random = SeededGenerator(seed: 20_261_221)
        for _ in 0..<4000 {
            let body = Self.randomBody(&random)
            let length = body.utf16.count
            let selection = Self.randomSelection(in: length, &random)
            var results: [(String, EditResult)] = []
            for command in FormatCommand.allCases {
                if case .edit(let result) = Formatting.apply(command, selection: selection, body: body) {
                    results.append(("\(command)", result))
                }
            }
            let rules: [(String, EditResult?)] = [
                ("listReturn", ListKeys.returnKey(selection: selection, body: body)),
                ("listLineBreak", ListKeys.lineBreak(selection: selection, body: body)),
                ("indent", ListKeys.indent(selection: selection, body: body)),
                ("outdent", ListKeys.outdent(selection: selection, body: body)),
                ("blockReturn", BlockReturn.returnKey(selection: selection, body: body)),
                ("itemBackspace", HiddenMarkerEdit.itemMarkerBackspace(at: selection.location, body: body)),
            ]
            for (name, result) in rules {
                if let result {
                    results.append((name, result))
                }
            }
            for (name, result) in results {
                #expect(Self.isValid(result, bodyLength: length), "\(name) on \(body.debugDescription) \(selection)")
            }
        }
    }
}
