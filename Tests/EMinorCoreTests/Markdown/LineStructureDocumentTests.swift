import Foundation
import Testing

@testable import EMinorCore

struct LineStructureDocumentTests {
    typealias Role = LineStructure.Role

    struct RolesCase: Sendable, CustomTestStringConvertible {
        let name: String
        let body: String
        let roles: [Role]

        var testDescription: String { name }
    }

    private static func fullDocument(_ body: String) -> LineStructure.Document {
        LineStructure.scan(body, through: body.utf16.count)
    }

    static let roleCases: [RolesCase] = [
        RolesCase(name: "paragraph lines", body: "a\nb\n\nc", roles: [.text, .continuation, .blank, .text]),
        RolesCase(
            name: "setext underline after text",
            body: "Title\n===\n\nx",
            roles: [.text, .setextUnderline(1), .blank, .text]
        ),
        RolesCase(
            name: "dashes after text underline a heading",
            body: "Title\n---",
            roles: [.text, .setextUnderline(2)]
        ),
        RolesCase(
            name: "dashes after a blank line are a thematic break",
            body: "Title\n\n---",
            roles: [.text, .blank, .thematicBreak]
        ),
        RolesCase(name: "a single dash after text continues it", body: "Title\n-", roles: [.text, .continuation]),
        RolesCase(name: "two dashes after text underline", body: "Title\n--", roles: [.text, .setextUnderline(2)]),
        RolesCase(
            name: "a single dash in an item continues its text",
            body: "- Title\n  - ",
            roles: [.text, .continuation]
        ),
        RolesCase(
            name: "an underline in a quote needs the same quote",
            body: "> Title\n> ---\n---",
            roles: [.text, .setextUnderline(2), .thematicBreak]
        ),
        RolesCase(name: "an underline in an item", body: "- Title\n  ---", roles: [.text, .setextUnderline(2)]),
        RolesCase(
            name: "an unindented rule after an item ends the list",
            body: "- Title\n---",
            roles: [.text, .thematicBreak]
        ),
        RolesCase(name: "ATX heading", body: "# a\ntext", roles: [.heading, .text]),
        RolesCase(
            name: "a lazy quote line joins the paragraph",
            body: "> a\nb\n\nc",
            roles: [.text, .continuation, .blank, .text]
        ),
        RolesCase(
            name: "a deeper quote starts its own paragraph",
            body: "> a\n> > b",
            roles: [.text, .text]
        ),
        RolesCase(
            name: "an unindented line ends a fence in an item",
            body: "- ```\n  code\nafter\n- x",
            roles: [.fenceOpen, .fenceContent, .text, .text]
        ),
        RolesCase(
            name: "a block marker after a task checkbox is paragraph text",
            body: "- [ ] # a\n- [ ] ```\nb",
            roles: [.text, .text, .continuation]
        ),
        RolesCase(
            name: "closed fence",
            body: "```\ncode\n```\nx",
            roles: [.fenceOpen, .fenceContent, .fenceClose, .text]
        ),
        RolesCase(name: "fence at the end of the note", body: "```\ncode", roles: [.fenceOpen, .fenceContent]),
        RolesCase(
            name: "nothing is structure inside a fence",
            body: "```\n# a\n- b\n> c\n```",
            roles: [.fenceOpen, .fenceContent, .fenceContent, .fenceContent, .fenceClose]
        ),
        RolesCase(
            name: "a fence in a quote ends with the quote",
            body: "> ```\n> a\nb",
            roles: [.fenceOpen, .fenceContent, .text]
        ),
        RolesCase(
            name: "indented code",
            body: "    a\n    b\n\nx",
            roles: [.indentedCode, .indentedCode, .blank, .text]
        ),
        RolesCase(
            name: "indentation right after paragraph text continues it",
            body: "a\n    b",
            roles: [.text, .continuation]
        ),
        RolesCase(
            name: "indentation in a list is not code",
            body: "- a\n\n    b",
            roles: [.text, .blank, .text]
        ),
        RolesCase(
            name: "indented code after a list ended",
            body: "- a\n\nb\n\n    c",
            roles: [.text, .blank, .text, .blank, .indentedCode]
        ),
        RolesCase(
            name: "a fence in an item",
            body: "- a\n  ```\n  x\n  ```\n- b",
            roles: [.text, .fenceOpen, .fenceContent, .fenceClose, .text]
        ),
        RolesCase(
            name: "a block tag ends at a blank line",
            body: "<div>\n*a*\n- b\n\nc",
            roles: [.htmlBlock, .htmlBlock, .htmlBlock, .blank, .text]
        ),
        RolesCase(
            name: "a comment runs over blank lines to its end",
            body: "<!-- a\n\n- b\n-->\nc",
            roles: [.htmlBlock, .htmlBlock, .htmlBlock, .htmlBlock, .text]
        ),
        RolesCase(name: "a one-line comment", body: "<!-- a -->\nb", roles: [.htmlBlock, .text]),
        RolesCase(
            name: "a pre block runs over blank lines",
            body: "<pre>\na\n\nb\n</pre>\nc",
            roles: [.htmlBlock, .htmlBlock, .htmlBlock, .htmlBlock, .htmlBlock, .text]
        ),
        RolesCase(
            name: "script and style are raw",
            body: "<script>\n\n</script>\n<style>\na\n</style>",
            roles: [.htmlBlock, .htmlBlock, .htmlBlock, .htmlBlock, .htmlBlock, .htmlBlock]
        ),
        RolesCase(
            name: "a block tag interrupts a paragraph",
            body: "a\n<div>\nb",
            roles: [.text, .htmlBlock, .htmlBlock]
        ),
        RolesCase(
            name: "a lone inline tag does not interrupt a paragraph",
            body: "a\n<span>\nb",
            roles: [.text, .continuation, .continuation]
        ),
        RolesCase(
            name: "a lone tag starts a block after a blank line",
            body: "<span>\nb",
            roles: [.htmlBlock, .htmlBlock]
        ),
        RolesCase(
            name: "inline html in a paragraph is text",
            body: "<b>x</b> y\n*z*",
            roles: [.text, .continuation]
        ),
        RolesCase(name: "four spaces make code", body: "    <div>", roles: [.indentedCode]),
        RolesCase(name: "an html block in a quote", body: "> <div>\n> a\nb", roles: [.htmlBlock, .htmlBlock, .text]),
        RolesCase(
            name: "quote markers inside a block opened outside a quote are raw text",
            body: "<div>\n> \n- a\n\nb",
            roles: [.htmlBlock, .htmlBlock, .htmlBlock, .blank, .text]
        ),
        RolesCase(name: "a tag name is not a prefix", body: "<divx>y", roles: [.text]),
        RolesCase(name: "a declaration", body: "<!DOCTYPE html>\na", roles: [.htmlBlock, .text]),
        RolesCase(
            name: "a CDATA section",
            body: "<![CDATA[\n\n]]>\na",
            roles: [.htmlBlock, .htmlBlock, .htmlBlock, .text]
        ),
        RolesCase(
            name: "table",
            body: "| a | b |\n| - | - |\n| 1 | 2 |\n| 3 | 4 |\n\nx",
            roles: [.tableHeader, .tableDelimiter, .tableBody, .tableBody, .blank, .text]
        ),
        RolesCase(
            name: "a table starts below a paragraph line",
            body: "text\n| a | b |\n| - | - |\n| 1 | 2 |",
            roles: [.text, .tableHeader, .tableDelimiter, .tableBody]
        ),
        RolesCase(
            name: "a row of pipes without a delimiter row is text",
            body: "| a | b |\n| 1 | 2 |",
            roles: [.text, .continuation]
        ),
        RolesCase(
            name: "a delimiter row with another cell count is no table",
            body: "| a | b |\n| - |",
            roles: [.text, .continuation]
        ),
        RolesCase(
            name: "a heading ends a table",
            body: "| a |\n| - |\n| 1 |\n# h",
            roles: [.tableHeader, .tableDelimiter, .tableBody, .heading]
        ),
        RolesCase(
            name: "a quoted table",
            body: "> | a |\n> | - |\n> | 1 |\nx",
            roles: [.tableHeader, .tableDelimiter, .tableBody, .text]
        ),
        RolesCase(
            name: "an ordered item not starting at 1 does not interrupt a paragraph",
            body: "text\n2. x\n1. y",
            roles: [.text, .continuation, .text]
        ),
        RolesCase(
            name: "an ordered item at 1 interrupts",
            body: "text\n1. x\n2. y",
            roles: [.text, .text, .text]
        ),
        RolesCase(
            name: "an empty item does not interrupt a paragraph",
            body: "text\n*\nx",
            roles: [.text, .continuation, .continuation]
        ),
        RolesCase(
            name: "a numbered item nested under paragraph text of an item",
            body: "- a\n  2. b",
            roles: [.text, .continuation]
        ),
        RolesCase(
            name: "a bullet interrupts a paragraph",
            body: "text\n- x",
            roles: [.text, .text]
        ),
    ]

    @Test(arguments: roleCases)
    func readsEachLinesRole(_ testCase: RolesCase) {
        let document = Self.fullDocument(testCase.body)
        #expect(document.lines.map(\.role) == testCase.roles)
    }

    @Test
    func anItemThatCannotInterruptIsNotAnItem() {
        let document = Self.fullDocument("text\n2. x\n1. y")
        #expect(document.lines[1].prefix.item == nil)
        #expect(document.lines[2].prefix.item != nil)
    }

    @Test
    func aLineInsideAFenceHasNoBlockStructure() {
        let document = Self.fullDocument("```\n# a\n- b")
        #expect(document.lines[1].prefix.heading == nil)
        #expect(document.lines[2].prefix.item == nil)
    }

    @Test
    func theScanStopsAfterTheAskedLineWhenNothingIsOpen() {
        let body = "a\nb\nc\nd"
        let document = LineStructure.scan(body, through: 2)
        #expect(document.lines.count == 2)
        #expect(document.lineIndex(containing: 2) == 1)
    }

    @Test
    func theScanRunsOnToTheEndOfAnOpenFence() {
        let body = "x\n```\na\nb\n```\ny\nz"
        let document = LineStructure.scan(body, through: 6)
        #expect(document.lines.count == 5)
        #expect(document.lines.last?.role == .fenceClose)
    }

    @Test
    func theScanReadsAnEmptyLineAtTheEndOfTheNote() {
        let body = "a\n"
        let document = LineStructure.scan(body, through: 2)
        #expect(document.lines.count == 2)
        #expect(document.lines[1].role == .blank)
        #expect(document.lineIndex(containing: 2) == 1)
    }

    struct CodeCase: Sendable, CustomTestStringConvertible {
        let name: String
        let body: String
        let line: Int
        let lines: ClosedRange<Int>?
        let isFenced: Bool
        let closing: Int?

        var testDescription: String { name }
    }

    static let codeCases: [CodeCase] = [
        CodeCase(
            name: "inside a fence",
            body: "x\n```\na\nb\n```\ny",
            line: 3,
            lines: 1...4,
            isFenced: true,
            closing: 4
        ),
        CodeCase(
            name: "the opening fence line",
            body: "```\na\n```",
            line: 0,
            lines: 0...2,
            isFenced: true,
            closing: 2
        ),
        CodeCase(
            name: "the closing fence line",
            body: "```\na\n```\nz",
            line: 2,
            lines: 0...2,
            isFenced: true,
            closing: 2
        ),
        CodeCase(name: "an unclosed fence", body: "```\na\nb", line: 1, lines: 0...2, isFenced: true, closing: nil),
        CodeCase(
            name: "a block ending the note",
            body: "t\n```\na\n```",
            line: 2,
            lines: 1...3,
            isFenced: true,
            closing: 3
        ),
        CodeCase(
            name: "two fences",
            body: "```\na\n```\n```\nb\n```",
            line: 4,
            lines: 3...5,
            isFenced: true,
            closing: 5
        ),
        CodeCase(
            name: "indented code",
            body: "t\n\n    a\n\n    b\n\nz",
            line: 2,
            lines: 2...4,
            isFenced: false,
            closing: nil
        ),
        CodeCase(name: "not code", body: "a\nb", line: 0, lines: nil, isFenced: false, closing: nil),
        CodeCase(
            name: "indented text of a list",
            body: "- a\n\n    b",
            line: 2,
            lines: nil,
            isFenced: false,
            closing: nil
        ),
        CodeCase(
            name: "a fence in an item",
            body: "- a\n  ```\n  b\n  ```\n- c",
            line: 2,
            lines: 1...3,
            isFenced: true,
            closing: 3
        ),
    ]

    @Test(arguments: codeCases)
    func findsTheCodeBlockAroundALine(_ testCase: CodeCase) {
        let document = Self.fullDocument(testCase.body)
        let block = document.codeBlock(around: testCase.line)
        #expect(block?.lines == testCase.lines)
        if let block {
            #expect(block.isFenced == testCase.isFenced)
            #expect(block.closingFenceLine == testCase.closing)
        }
    }

    @Test
    func aLineInsideACodeBlockIsCodeWhateverItLooksLike() {
        let document = Self.fullDocument("```\n- a\n```")
        #expect(document.lines.map(\.role.isCode) == [true, true, true])
    }

    struct BoundsCase: Sendable, CustomTestStringConvertible {
        let name: String
        let body: String
        let line: Int
        let bounds: ClosedRange<Int>?

        var testDescription: String { name }
    }

    static let listCases: [BoundsCase] = [
        BoundsCase(name: "items", body: "t\n\n- a\n- b\n- c\n\nz", line: 3, bounds: 2...4),
        BoundsCase(name: "continuation lines", body: "- a\n  more\n- b\n  more\n\nz", line: 0, bounds: 0...3),
        BoundsCase(name: "a lazy continuation", body: "- a\nmore\n- b", line: 1, bounds: 0...2),
        BoundsCase(name: "nested items", body: "- a\n  - b\n    - c\n- d", line: 2, bounds: 0...3),
        BoundsCase(name: "a blank line between items", body: "- a\n\n- b\n\nz", line: 2, bounds: 0...2),
        BoundsCase(name: "an indented paragraph after a blank line", body: "- a\n\n  b\n- c", line: 2, bounds: 0...3),
        BoundsCase(name: "two lists apart", body: "- a\n\nz\n\n- b", line: 4, bounds: 4...4),
        BoundsCase(name: "an ordered list", body: "1. a\n2. b\n\nz", line: 0, bounds: 0...1),
        BoundsCase(name: "items in a quote", body: "> - a\n> - b\n\nz", line: 0, bounds: 0...1),
        BoundsCase(name: "the quote ends the list", body: "- a\n> b", line: 0, bounds: 0...0),
        BoundsCase(name: "a list ending the note", body: "- a\n- b", line: 1, bounds: 0...1),
        BoundsCase(name: "a fence inside an item", body: "- a\n  ```\n  x\n  ```\n- b", line: 2, bounds: 0...4),
        BoundsCase(name: "not a list", body: "a\nb", line: 0, bounds: nil),
    ]

    @Test(arguments: listCases)
    func findsTheBoundsOfAList(_ testCase: BoundsCase) {
        let body = testCase.body
        let offset = Self.offset(ofLine: testCase.line, in: body)
        let document = LineStructure.scan(body, through: offset)
        let index = document.lineIndex(containing: offset)
        #expect(index == testCase.line)
        #expect(index.flatMap { document.listBounds(around: $0) } == testCase.bounds)
    }

    static let tableCases: [BoundsCase] = [
        BoundsCase(name: "body row", body: "| a |\n| - |\n| 1 |\n| 2 |\n\nz", line: 3, bounds: 0...3),
        BoundsCase(name: "header row", body: "| a |\n| - |\n| 1 |", line: 0, bounds: 0...2),
        BoundsCase(name: "delimiter row", body: "| a |\n| - |\n| 1 |", line: 1, bounds: 0...2),
        BoundsCase(name: "never a paragraph line above", body: "text\n| a |\n| - |\n| 1 |", line: 3, bounds: 1...3),
        BoundsCase(name: "the paragraph line above", body: "text\n| a |\n| - |\n| 1 |", line: 0, bounds: nil),
        BoundsCase(name: "a row without pipes", body: "| a |\n| - |\ntext", line: 2, bounds: 0...2),
        BoundsCase(name: "two tables", body: "| a |\n| - |\n\n| b |\n| - |\n| 1 |", line: 5, bounds: 3...5),
        BoundsCase(name: "a table ending the note", body: "| a |\n| - |", line: 1, bounds: 0...1),
    ]

    @Test(arguments: tableCases)
    func findsTheBoundsOfATable(_ testCase: BoundsCase) {
        let body = testCase.body
        let offset = Self.offset(ofLine: testCase.line, in: body)
        let document = LineStructure.scan(body, through: offset)
        let index = document.lineIndex(containing: offset)
        #expect(index.flatMap { document.tableBounds(around: $0) } == testCase.bounds)
    }

    @Test
    func aCRLFBodyReadsLikeAnLFBody() {
        let lf = Self.fullDocument("- a\n  ```\n  x\n  ```\n\n| a |\n| - |\n| 1 |")
        let crlf = Self.fullDocument("- a\r\n  ```\r\n  x\r\n  ```\r\n\r\n| a |\r\n| - |\r\n| 1 |")
        #expect(lf.lines.map(\.role) == crlf.lines.map(\.role))
        #expect(crlf.lines[1].start == 5)
    }

    @Test
    func offsetsAreUTF16() {
        let document = Self.fullDocument("😀 a\n- b")
        #expect(document.lines[1].start == 5)
        #expect(document.lines[0].contentEnd == 4)
    }

    @Test
    func offsetsAlsoCountUTF8() {
        let document = Self.fullDocument("😀 a\r\n- é")
        #expect(document.lines.map(\.utf8Start) == [0, 8])
        #expect(document.lines.map(\.utf8End) == [8, 12])
    }

    @Test
    func stoppingAfterTheBlockReadsTheLineBelowTheParagraph() {
        let document = LineStructure.scan("a\nb\n\nc\nd", through: 0, stopsAfterBlock: true)
        #expect(document.lines.map(\.role) == [.text, .continuation, .blank])
    }

    @Test
    func stoppingAfterTheBlockReadsAFencedBlockToItsEnd() {
        let document = LineStructure.scan("```\nx\n```\ny\nz", through: 1, stopsAfterBlock: true)
        #expect(document.lines.map(\.role) == [.fenceOpen, .fenceContent, .fenceClose])
    }

    private static func offset(ofLine line: Int, in body: String) -> Int {
        var offset = 0
        var lines = LineIterator(body[...])
        for _ in 0..<line {
            guard let current = lines.next() else {
                break
            }
            offset += current.text.utf16.count
        }
        return offset
    }

    @Test
    func theEmptyLineAfterATrailingNewlineStartsAtTheEndOfTheBytes() {
        let body = "- é\n"
        let document = Self.fullDocument(body)
        let last = document.lines[document.lines.count - 1]
        #expect(last.utf8Start == body.utf8.count)
        #expect(last.utf8End == body.utf8.count)
    }
}
