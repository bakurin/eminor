import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct SlashCommandInsertionTests {
    typealias Case = SlashCommandTests.Case

    // MARK: Code Block

    static let codeCases: [Case] = [
        Case(.codeBlock, "«/code»", "```\n‸\n```"),
        Case(.codeBlock, "a\n«/code»\nb", "a\n```\n‸\n```\nb"),
        Case(.codeBlock, "- «/code»", "- ```\n  ‸\n  ```"),
        Case(.codeBlock, "- «/code» bar", "- ```\n  ‸\n  ```\n  bar"),
        Case(.codeBlock, "- [ ] «/code»", nil),
        Case(.codeBlock, "foo «/code»", "foo\n```\n‸\n```"),
        Case(.codeBlock, "foo «/code» bar", "foo\n```\n‸\n```\nbar"),
        Case(.codeBlock, "foo «/code»\nnext", "foo\n```\n‸\n```\nnext"),
        Case(.codeBlock, "- [ ] foo «/code»", "- [ ] foo\n  ```\n  ‸\n  ```"),
        Case(.codeBlock, "Title «/code»\n---", "Title\n---\n```\n‸\n```"),
        Case(.codeBlock, "> «/code»", "> ```\n> ‸\n> ```"),
        Case(.codeBlock, "> foo «/code»", "> foo\n> ```\n> ‸\n> ```"),
        Case(.codeBlock, "1. «/code»", "1. ```\n   ‸\n   ```"),
        Case(.codeBlock, "foo\r\n«/code»", "foo\r\n```\r\n‸\r\n```"),
    ]

    @Test(arguments: codeCases)
    func codeBlocks(_ testCase: Case) {
        expectSameBytes(SlashCommandTests.run(testCase.command, testCase.input) ?? "nil", testCase.output ?? "nil")
    }

    @Test
    func anEmptyLineAndABareBulletGiveTheBlockOfTheCommand() throws {
        for line in ["", "- ", "> "] {
            let (body, selection) = FormattingBlockTests.parse(line + "‸")
            guard case .edit(let expected) = Formatting.apply(.codeBlock, selection: selection, body: body) else {
                Issue.record("expected an edit")
                return
            }
            let text = NSMutableString(string: body)
            for edit in expected.edits.reversed() {
                text.replaceCharacters(in: edit.range, with: edit.replacement)
            }
            let slashed = try #require(SlashCommandTests.run(.codeBlock, line + "«/code»"))
            expectSameBytes(slashed, FormattingBlockTests.render(text as String, expected.selection))
        }
    }

    // MARK: Table and Horizontal Rule

    static let table = "| ‸ |  |\n| --- | --- |\n|  |  |"

    static let insertionCases: [Case] = [
        Case(.table, "«/table»", table),
        Case(.table, "foo\n«/table»", "foo\n\n" + table),
        Case(.table, "foo «/table»", "foo\n\n" + table),
        Case(.table, "«/table»\nfoo", table + "\n\nfoo"),
        Case(.table, "«/table»\n\nfoo", table + "\n\nfoo"),
        Case(.table, "foo «/table» bar", "foo\n\n" + table + "\n\nbar"),
        Case(.table, "- «/table»", "- | ‸ |  |\n  | --- | --- |\n  |  |  |"),
        Case(.table, "- [ ] «/table»", nil),
        Case(.table, "- [ ] foo «/table»", "- [ ] foo\n\n  | ‸ |  |\n  | --- | --- |\n  |  |  |"),
        Case(.table, "> «/table»", "> | ‸ |  |\n> | --- | --- |\n> |  |  |"),
        Case(.table, "> foo «/table»", "> foo\n>\n> | ‸ |  |\n> | --- | --- |\n> |  |  |"),
        Case(.table, "Title «/table»\n---", "Title\n---\n\n" + table),
        Case(.table, "foo\r\n«/table»", "foo\r\n\r\n| ‸ |  |\r\n| --- | --- |\r\n|  |  |"),
        Case(.horizontalRule, "«/hr»", "---\n‸"),
        Case(.horizontalRule, "foo\n«/hr»", "foo\n\n---\n‸"),
        Case(.horizontalRule, "foo «/hr»", "foo\n\n---\n‸"),
        Case(.horizontalRule, "«/hr»\nfoo", "---\n‸\nfoo"),
        Case(.horizontalRule, "«/hr»\n\nfoo", "---\n‸\nfoo"),
        Case(.horizontalRule, "- «/hr»", "- ***\n  ‸"),
        Case(.horizontalRule, "* «/hr»", "* ---\n  ‸"),
        Case(.horizontalRule, "- [ ] «/hr»", nil),
        Case(.horizontalRule, "- [ ] foo «/hr»", "- [ ] foo\n\n  ---\n  ‸"),
        Case(.horizontalRule, "1. «/hr»", "1. ---\n   ‸"),
        Case(.horizontalRule, "foo\n    «/hr»", "foo\n\n---\n‸"),
        Case(.horizontalRule, "> «/hr» bar", "> ---\n> ‸\n> bar"),
        Case(.horizontalRule, "Title «/hr»\n===", "Title\n===\n\n---\n‸"),
        Case(.horizontalRule, "foo\r\n«/hr»", "foo\r\n\r\n---\r\n‸"),
    ]

    @Test(arguments: insertionCases)
    func insertions(_ testCase: Case) {
        expectSameBytes(SlashCommandTests.run(testCase.command, testCase.input) ?? "nil", testCase.output ?? "nil")
    }

    @Test
    func theCaretInTheTableTypesIntoTheFirstHeaderCell() throws {
        let (body, result) = try #require(SlashCommandTests.result(.table, "«/table»"))
        let text = NSMutableString(string: body)
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        text.insert("a", at: result.selection.location)
        #expect((text as String).hasPrefix("| a |  |\n"))
    }

    // MARK: Re-parsing

    private static func kindsPerLine(_ text: String) -> [SpanKinds] {
        let styled = MarkdownStyler().style(text)
        let nsText = text as NSString
        var kinds: [SpanKinds] = []
        var location = 0
        while location < nsText.length {
            let line = nsText.lineRange(for: NSRange(location: location, length: 0))
            var union: SpanKinds = []
            for run in styled.runs where NSIntersectionRange(run.range, line).length > 0 {
                union.formUnion(run.kinds)
            }
            kinds.append(union)
            location = NSMaxRange(line)
        }
        return kinds
    }

    @Test(arguments: [
        "«/code»", "a\n«/code»", "foo «/code»", "Title «/code»\n---", "- «/code»", "- foo «/code»", "> «/code»",
        "> foo «/code»",
    ])
    func insertedCodeBlocksAreFencedBlocks(_ marked: String) throws {
        let text = try #require(SlashCommandTests.run(.codeBlock, marked)).replacingOccurrences(of: "‸", with: "")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let fenceLines = lines.indices.filter { lines[$0].hasSuffix("```") }
        #expect(fenceLines.count == 2)
        let kinds = Self.kindsPerLine(text + "\n")
        for index in fenceLines {
            #expect(kinds[index].contains(.codeBlock))
        }
    }

    @Test(arguments: [
        "foo\n«/hr»", "foo «/hr»", "«/hr»\nfoo", "> «/hr» bar", "Title «/hr»\n===", "- «/hr»", "- foo «/hr»",
    ])
    func insertedRulesAreThematicBreaks(_ marked: String) throws {
        let text = try #require(SlashCommandTests.run(.horizontalRule, marked)).replacingOccurrences(of: "‸", with: "")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let ruleLine = try #require(
            lines.firstIndex { $0.hasSuffix("---") && !$0.hasPrefix("Title") && $0 != "===" }
                ?? lines.firstIndex { $0.hasSuffix("***") }
        )
        let kinds = Self.kindsPerLine(text + "\n")
        #expect(kinds[ruleLine].contains(.thematicBreak))
        #expect(!kinds[ruleLine].contains(.heading1) && !kinds[ruleLine].contains(.heading2))
    }

    @Test(arguments: ["«/table»", "foo\n«/table»", "foo «/table»", "«/table»\nfoo", "Title «/table»\n---"])
    func insertedTablesAreTables(_ marked: String) throws {
        let text = try #require(SlashCommandTests.run(.table, marked)).replacingOccurrences(of: "‸", with: "")
        let visual = MarkdownStyler().style(text).visual
        #expect(visual.tables.count == 1)
        #expect(!text.contains("foo\n|"))
    }
}
