import Foundation
import Testing

@testable import EMinorCore

struct VisualTableSourceOffsetTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let body: String
        let row: Int
        let column: Int

        init(_ body: String, row: Int = 1, column: Int = 0) {
            self.body = body
            self.row = row
            self.column = column
        }

        var testDescription: String { "\(body.debugDescription) \(row),\(column)" }
    }

    private static func table(_ cell: String) -> String {
        "| h |\n|---|\n| \(cell) |\n"
    }

    static let cases: [Case] = [
        Case(table("plain text")),
        Case(table("**bold** and *it* ~~gone~~")),
        Case(table("`code` here")),
        Case(table("`` a ` b ``")),
        Case(table("[link text](http://example.com/x) after")),
        Case(table("![alt text](image.png) after")),
        Case(table("<https://example.com> x")),
        Case(table("1 \\| x \\* y")),
        Case(table("&amp; and &#35; and &copy;")),
        Case(table("\u{1F600} e\u{301} \u{1F600}\u{1F600}")),
        Case(table("**\u{1F600}** [e\u{301}](u) z")),
        Case(table("a<br>b")),
        Case(table("- item")),
        Case(table("+ item")),
        Case(table("1. step")),
        Case(table("# of items")),
        Case(table("> quoted")),
        Case(table("- [ ] task")),
        Case(table("---")),
        Case(table("[a]: b")),
        Case("| h | g |\n|---|---|\n| 1 | **two** [x](y) |\n", row: 1, column: 1),
        Case("a | b\n--|--\n**c** | d\n", row: 1, column: 0),
        Case("para\n| **h** | g |\n|---|---|\n| 1 | 2 |\n", row: 0, column: 0),
    ]

    private func characters(_ text: String) -> [UInt16] {
        Array(text.utf16)
    }

    @Test(arguments: cases)
    func everyDisplayedCharacterMapsToItsSourceCharacter(_ example: Case) throws {
        let table = try #require(MarkdownStyler().style(example.body).visual.tables.first)
        let displayed = characters(table.content.rows[example.row][example.column].text)
        let source = characters(example.body)
        var previous = -1
        let cellSource = (example.body as NSString).substring(
            with: table.cells[example.row][example.column].sourceRange
        )
        let isLiteral = !["\\", "&", "<br>"].contains { cellSource.contains($0) }
        for (index, unit) in displayed.enumerated() {
            let offset = try #require(
                table.sourceOffset(
                    forDisplayed: index,
                    inCell: (example.row, example.column),
                    body: example.body
                )
            )
            let cell = table.cells[example.row][example.column].sourceRange
            #expect(NSLocationInRange(offset, cell))
            #expect(offset >= previous)
            previous = offset
            if isLiteral, !UTF16.isTrailSurrogate(unit) {
                #expect(unit == source[offset])
            }
        }
    }

    @Test func literalEntityShapedTextMapsOneToOne() throws {
        let body = "| h |\n|---|\n| AT&T; &foo; z |\n"
        let table = try #require(MarkdownStyler().style(body).visual.tables.first)
        let displayed = table.content.rows[1][0].text
        let source = Array(body.utf16)
        for (index, unit) in displayed.utf16.enumerated() {
            let offset = try #require(table.sourceOffset(forDisplayed: index, inCell: (1, 0), body: body))
            #expect(unit == source[offset])
        }
    }

    @Test func formattedCellMapsToTheText() throws {
        let body = "| h |\n|---|\n| **ab**[cd](u) |\n"
        let table = try #require(MarkdownStyler().style(body).visual.tables.first)
        let expected = [("a", 16), ("b", 17), ("c", 21), ("d", 22)]
        let text = (body as NSString)
        for (index, character) in "abcd".enumerated() {
            let offset = try #require(table.sourceOffset(forDisplayed: index, inCell: (1, 0), body: body))
            #expect(text.substring(with: NSRange(location: offset, length: 1)) == String(character))
            #expect(offset == expected[index].1)
        }
    }

    @Test func escapedPipeMapsToThePipe() throws {
        let body = "| h |\n|---|\n| a \\| b |\n"
        let table = try #require(MarkdownStyler().style(body).visual.tables.first)
        let offsets = try (0..<5).map { index in
            try #require(table.sourceOffset(forDisplayed: index, inCell: (1, 0), body: body))
        }
        let text = body as NSString
        #expect(text.substring(with: NSRange(location: offsets[2], length: 1)) == "|")
        #expect(offsets[3] - offsets[2] == 1)
    }

    @Test func endOfTextMapsToTheEndOfTheCell() throws {
        let body = "| h |\n|---|\n| **ab** |\n"
        let table = try #require(MarkdownStyler().style(body).visual.tables.first)
        let cell = table.cells[1][0].sourceRange
        #expect(table.sourceOffset(forDisplayed: 2, inCell: (1, 0), body: body) == NSMaxRange(cell))
        #expect(table.sourceOffset(forDisplayed: 99, inCell: (1, 0), body: body) == NSMaxRange(cell))
    }

    @Test func emptyCellMapsToItsPosition() throws {
        let body = "| h |\n|---|\n|  |\n"
        let table = try #require(MarkdownStyler().style(body).visual.tables.first)
        let cell = table.cells[1][0].sourceRange
        #expect(table.sourceOffset(forDisplayed: 0, inCell: (1, 0), body: body) == cell.location)
    }

    @Test func missingCellOrForeignBodyGivesNil() throws {
        let body = "| h |\n|---|\n| 1 |\n"
        let table = try #require(MarkdownStyler().style(body).visual.tables.first)
        #expect(table.sourceOffset(forDisplayed: 0, inCell: (5, 0), body: body) == nil)
        #expect(table.sourceOffset(forDisplayed: 0, inCell: (1, 3), body: body) == nil)
        #expect(table.sourceOffset(forDisplayed: 0, inCell: (1, 0), body: "") == nil)
    }
}
