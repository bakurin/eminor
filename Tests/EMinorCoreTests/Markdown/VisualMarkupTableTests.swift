import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct VisualMarkupTableTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let body: String
        let lines: [String]
        let isLastInNote: Bool

        init(_ body: String, lines: [String], isLastInNote: Bool = false) {
            self.body = body
            self.lines = lines
            self.isLastInNote = isLastInNote
        }

        var testDescription: String { body.debugDescription }
    }

    private func slice(_ body: String, _ range: NSRange) -> String {
        let text = body as NSString
        return text.substring(with: range)
    }

    private func tables(_ body: String) -> [VisualTable] {
        MarkdownStyler().style(body).visual.tables
    }

    static let cases: [Case] = [
        Case(
            "| a | b |\n|---|---|\n| 1 | 2 |\n",
            lines: ["| a | b |\n", "|---|---|\n", "| 1 | 2 |\n"],
            isLastInNote: true
        ),
        Case(
            "text\n\n| a |\n|---|\n| 1 |\n\nmore",
            lines: ["| a |\n", "|---|\n", "| 1 |\n"]
        ),
        Case(
            "para\n| a | b |\n|---|---|\n| 1 | 2 |\nafter row\n\nx",
            lines: ["| a | b |\n", "|---|---|\n", "| 1 | 2 |\n", "after row\n"]
        ),
        Case(
            "one\ntwo\n| a |\n|---|\n| 1 |",
            lines: ["| a |\n", "|---|\n", "| 1 |"],
            isLastInNote: true
        ),
        Case("a | b\n--|--\n1 | 2\n", lines: ["a | b\n", "--|--\n", "1 | 2\n"], isLastInNote: true),
        Case("  | a |\n  |---|\n  | 1 |\n", lines: ["  | a |\n", "  |---|\n", "  | 1 |\n"], isLastInNote: true),
        Case("| a |\n|---|\n", lines: ["| a |\n", "|---|\n"], isLastInNote: true),
        Case("| a |\n|---|\n| 1 |\n- item\n", lines: ["| a |\n", "|---|\n", "| 1 |\n"]),
        Case("| a |\n|---|\n| 1 |\n# h\n", lines: ["| a |\n", "|---|\n", "| 1 |\n"]),
        Case("| a |\r\n|---|\r\n| 1 |\r\n", lines: ["| a |\r\n", "|---|\r\n", "| 1 |\r\n"], isLastInNote: true),
        Case(
            "| \u{1F600} | e\u{301} |\n|---|---|\n| x | y |\nz",
            lines: ["| \u{1F600} | e\u{301} |\n", "|---|---|\n", "| x | y |\n", "z"],
            isLastInNote: true
        ),
    ]

    @Test(arguments: cases)
    func tableLinesAreExact(_ example: Case) throws {
        let visual = MarkdownStyler().style(example.body).visual
        let block = try #require(visual.blocks.first { $0.kind == .table })
        #expect(block.lineRanges.map { slice(example.body, $0) } == example.lines)
        #expect(block.isLastInNote == example.isLastInNote)
        let table = try #require(visual.tables.first)
        #expect(table.blockID == block.id)
        #expect(slice(example.body, table.firstLine) == example.lines[0])
        #expect(slice(example.body, table.lastLine) == example.lines[example.lines.count - 1])
    }

    @Test(
        arguments: [
            "> | a |\n> |---|\n> | 1 |\n",
            "- | a |\n  |---|\n  | 1 |\n",
            "1. item\n\n   | a |\n   |---|\n   | 1 |\n",
        ]
    )
    func tableInAContainerIsSourceOnly(_ body: String) {
        let visual = MarkdownStyler().style(body).visual
        #expect(visual.tables.isEmpty)
        #expect(!visual.blocks.contains { $0.kind == .table })
        let tableStart = (body as NSString).range(of: "| a |").location
        let covered = visual.sourceOnly.contains { NSLocationInRange(tableStart, $0) }
        #expect(covered)
    }

    @Test func tablesGetOrdinalsInOrder() {
        let found = tables("| a |\n|---|\n| 1 |\n\ntext\n\n| b |\n|---|\n| 2 |\n")
        #expect(found.map(\.blockID) == [.block(.table, ordinal: 0), .block(.table, ordinal: 1)])
    }

    @Test(
        arguments: [
            "| a | b |\n|---|---|\n| 1 | 2 |\n",
            "para\n| a | b |\n|---|---|\n| 1 |\n",
            "| **a** | [l](http://x.y) |\n|:--|--:|\n| `c` | &amp; \\| |\n| only |\n",
            "| a | b |\n|---|---|\n",
            "x | y | z\n-|-|-\n1 | 2\n",
        ]
    )
    func contentEqualsWhatPreviewDrawsForTheTableAlone(_ body: String) throws {
        let table = try #require(tables(body).first)
        let lineRange = NSRange(
            location: table.firstLine.location,
            length: NSMaxRange(table.lastLine) - table.firstLine.location
        )
        let alone = slice(body, lineRange)
        let drawn = try #require(PreviewRenderer().render(alone).tables.first)
        #expect(table.content == drawn)
    }

    struct CellCase: Sendable, CustomTestStringConvertible {
        let body: String
        let cells: [[String]]

        init(_ body: String, _ cells: [[String]]) {
            self.body = body
            self.cells = cells
        }

        var testDescription: String { body.debugDescription }
    }

    static let cellCases: [CellCase] = [
        CellCase("| a | b |\n|---|---|\n| 1 | 2 |\n", [["a", "b"], ["1", "2"]]),
        CellCase("a | b\n--|--\n 1  |  2 \n", [["a", "b"], ["1", "2"]]),
        CellCase("|  a  |\n|-----|\n|  **b**  |", [["a"], ["**b**"]]),
        CellCase("| a | b |\n|---|---|\n| 1 |\n", [["a", "b"], ["1", ""]]),
        CellCase("| a | b |\n|---|---|\n| 1 | 2 | 3 |\n", [["a", "b"], ["1", "2"]]),
        CellCase("| a | b |\n|---|---|\n| 1 \\| x | y |\n", [["a", "b"], ["1 \\| x", "y"]]),
        CellCase("| a | b |\n|---|---|\n|  |  |\n", [["a", "b"], ["", ""]]),
        CellCase("| \u{1F600} | e\u{301} |\r\n|---|---|\r\n| x | y |\r\n", [["\u{1F600}", "e\u{301}"], ["x", "y"]]),
        CellCase("para\n| a | b |\n|---|---|\n| 1 | 2 |\n", [["a", "b"], ["1", "2"]]),
    ]

    @Test(arguments: cellCases)
    func cellSourceRanges(_ example: CellCase) throws {
        let table = try #require(tables(example.body).first)
        let found = table.cells.map { row in row.map { slice(example.body, $0.sourceRange) } }
        expectSameBytes(
            found.map { $0.joined(separator: "\u{1}") }.joined(separator: "\u{2}"),
            example.cells.map { $0.joined(separator: "\u{1}") }.joined(separator: "\u{2}")
        )
        #expect(table.cells.count == table.content.rows.count)
    }

    @Test func lastNoteLineWithoutBreakEndsTheNote() throws {
        let body = "| a |\n|---|\n| 1 |"
        let visual = MarkdownStyler().style(body).visual
        let block = try #require(visual.blocks.first)
        #expect(block.isLastInNote)
    }

    @Test func unparsedBodyHasNoTables() {
        #expect(MarkdownStyler().style("").visual.tables.isEmpty)
        #expect(VisualMarkup.unparsed(utf16Length: 5).tables.isEmpty)
    }
}
