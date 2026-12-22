import Foundation
import Testing

@testable import EMinorCore

struct LineStructurePrefixTests {
    struct Case<Expected: Sendable & Equatable>: Sendable, CustomTestStringConvertible {
        let line: String
        let expected: Expected

        var testDescription: String { "\(line.debugDescription) -> \(expected)" }
    }

    private static func prefix(_ line: String) -> LineStructure.Prefix {
        LineStructure.prefix(of: Array(line.utf8))
    }

    static let headingCases: [Case<Int?>] = [
        Case(line: "# a", expected: 1),
        Case(line: "## a", expected: 2),
        Case(line: "###### a", expected: 6),
        Case(line: "####### a", expected: nil),
        Case(line: "#", expected: 1),
        Case(line: "###", expected: 3),
        Case(line: "#tag", expected: nil),
        Case(line: "#\ta", expected: 1),
        Case(line: "   # a", expected: 1),
        Case(line: "    # a", expected: nil),
        Case(line: "> # a", expected: 1),
        Case(line: "- # a", expected: 1),
        Case(line: "text # a", expected: nil),
    ]

    @Test(arguments: headingCases)
    func readsAnATXHeadingsLevel(_ testCase: Case<Int?>) {
        #expect(Self.prefix(testCase.line).heading?.level == testCase.expected)
    }

    @Test
    func anATXHeadingMarkerRangeCoversTheHashes() {
        #expect(Self.prefix("  ## a").heading?.markerRange == 2..<4)
        #expect(Self.prefix("> - ### a").heading?.markerRange == 4..<7)
    }

    static let setextCases: [Case<Int?>] = [
        Case(line: "===", expected: 1),
        Case(line: "=", expected: 1),
        Case(line: "=== ", expected: 1),
        Case(line: "---", expected: 2),
        Case(line: "-", expected: nil),
        Case(line: "- ", expected: nil),
        Case(line: "--", expected: 2),
        Case(line: "-- -", expected: nil),
        Case(line: "==x", expected: nil),
        Case(line: "text", expected: nil),
        Case(line: "> ===", expected: 1),
        Case(line: "    ===", expected: nil),
    ]

    @Test(arguments: setextCases)
    func readsASetextUnderlineCandidate(_ testCase: Case<Int?>) {
        #expect(Self.prefix(testCase.line).setextLevel == testCase.expected)
    }

    @Test(arguments: [
        Case(line: "---", expected: true),
        Case(line: "***", expected: true),
        Case(line: "___", expected: true),
        Case(line: "- - -", expected: true),
        Case(line: "--", expected: false),
        Case(line: "- a", expected: false),
        Case(line: "> ---", expected: true),
    ])
    func readsAThematicBreak(_ testCase: Case<Bool>) {
        #expect(Self.prefix(testCase.line).isThematicBreak == testCase.expected)
    }

    struct QuoteCase: Sendable, CustomTestStringConvertible {
        let line: String
        let markers: [Range<Int>]
        let contentStart: Int

        var testDescription: String { line.debugDescription }
    }

    static let quoteCases: [QuoteCase] = [
        QuoteCase(line: "> a", markers: [0..<1], contentStart: 2),
        QuoteCase(line: ">a", markers: [0..<1], contentStart: 1),
        QuoteCase(line: ">> a", markers: [0..<1, 1..<2], contentStart: 3),
        QuoteCase(line: "> > a", markers: [0..<1, 2..<3], contentStart: 4),
        QuoteCase(line: "  > a", markers: [2..<3], contentStart: 4),
        QuoteCase(line: ">", markers: [0..<1], contentStart: 1),
        QuoteCase(line: "a > b", markers: [], contentStart: 0),
        QuoteCase(line: "", markers: [], contentStart: 0),
    ]

    @Test(arguments: quoteCases)
    func readsQuoteMarkersWithTheirRanges(_ testCase: QuoteCase) {
        let prefix = Self.prefix(testCase.line)
        #expect(prefix.quoteMarkers == testCase.markers)
        #expect(prefix.quoteLevel == testCase.markers.count)
        #expect(prefix.contentStart == testCase.contentStart)
    }

    struct TableCase: Sendable, CustomTestStringConvertible {
        let line: String
        let row: LineStructure.TableRow?

        var testDescription: String { line.debugDescription }
    }

    static let tableCases: [TableCase] = [
        TableCase(line: "| a | b |", row: .init(cellCount: 2, isDelimiter: false)),
        TableCase(line: "a | b", row: .init(cellCount: 2, isDelimiter: false)),
        TableCase(line: "| a | b", row: .init(cellCount: 2, isDelimiter: false)),
        TableCase(line: "a | b |", row: .init(cellCount: 2, isDelimiter: false)),
        TableCase(line: "| a |", row: .init(cellCount: 1, isDelimiter: false)),
        TableCase(line: "|a|b|c|", row: .init(cellCount: 3, isDelimiter: false)),
        TableCase(line: "| a \\| b |", row: .init(cellCount: 1, isDelimiter: false)),
        TableCase(line: "a \\| b", row: nil),
        TableCase(line: "no pipes", row: nil),
        TableCase(line: "| --- | --- |", row: .init(cellCount: 2, isDelimiter: true)),
        TableCase(line: "|---|:---:|---:|", row: .init(cellCount: 3, isDelimiter: true)),
        TableCase(line: "--- | ---", row: .init(cellCount: 2, isDelimiter: true)),
        TableCase(line: "---|", row: .init(cellCount: 1, isDelimiter: true)),
        TableCase(line: "| - | -- |", row: .init(cellCount: 2, isDelimiter: true)),
        TableCase(line: "| --- | x |", row: .init(cellCount: 2, isDelimiter: false)),
        TableCase(line: "| : | --- |", row: .init(cellCount: 2, isDelimiter: false)),
        TableCase(line: "> | a | b |", row: .init(cellCount: 2, isDelimiter: false)),
        TableCase(line: "- | a | b |", row: .init(cellCount: 2, isDelimiter: false)),
    ]

    @Test(arguments: tableCases)
    func readsTableRowsAndDelimiterRows(_ testCase: TableCase) {
        #expect(Self.prefix(testCase.line).table == testCase.row)
    }

    struct FenceCase: Sendable, CustomTestStringConvertible {
        let line: String
        let character: Character?
        let length: Int
        let hasInfo: Bool

        var testDescription: String { line.debugDescription }
    }

    static let fenceCases: [FenceCase] = [
        FenceCase(line: "```", character: "`", length: 3, hasInfo: false),
        FenceCase(line: "````", character: "`", length: 4, hasInfo: false),
        FenceCase(line: "~~~", character: "~", length: 3, hasInfo: false),
        FenceCase(line: "```swift", character: "`", length: 3, hasInfo: true),
        FenceCase(line: "  ```", character: "`", length: 3, hasInfo: false),
        FenceCase(line: "> ```", character: "`", length: 3, hasInfo: false),
        FenceCase(line: "- ```", character: "`", length: 3, hasInfo: false),
        FenceCase(line: "``", character: nil, length: 0, hasInfo: false),
        FenceCase(line: "```a`b", character: nil, length: 0, hasInfo: false),
        FenceCase(line: "~~~a`b", character: "~", length: 3, hasInfo: true),
        FenceCase(line: "    ```", character: nil, length: 0, hasInfo: false),
        FenceCase(line: "a ```", character: nil, length: 0, hasInfo: false),
    ]

    @Test(arguments: fenceCases)
    func readsAFenceLinesCharacterAndLength(_ testCase: FenceCase) {
        let fence = Self.prefix(testCase.line).fence
        #expect(fence.map { Character(UnicodeScalar($0.character)) } == testCase.character)
        #expect(fence?.length ?? 0 == testCase.length)
        #expect(fence?.hasInfo ?? false == testCase.hasInfo)
    }

    @Test
    func readsTheKindOfAnItemMarker() {
        #expect(Self.prefix("- a").item?.kind == .bullet("-"))
        #expect(Self.prefix("+ a").item?.kind == .bullet("+"))
        #expect(Self.prefix("12) a").item?.kind == .number(12, delimiter: ")"))
        #expect(Self.prefix("- [x] a").item?.isChecked == true)
        #expect(Self.prefix("- [ ] a").item?.isChecked == false)
        #expect(Self.prefix("- a").item?.isChecked == nil)
        #expect(Self.prefix("-").item?.isEmpty == true)
        #expect(Self.prefix("- [ ]").item?.isEmpty == false)
        #expect(Self.prefix("  1. a").item?.textColumn == 5)
        #expect(Self.prefix("-\ta").item?.textColumn == 4)
    }

    @Test
    func aLineIndentedLikeCodeStartsCodeOutsideAList() {
        #expect(Self.prefix("    code").startsIndentedCode)
        #expect(Self.prefix("\tcode").startsIndentedCode)
        #expect(Self.prefix(">     code").startsIndentedCode)
        #expect(!Self.prefix(">    text").startsIndentedCode)
        #expect(!Self.prefix("   text").startsIndentedCode)
        #expect(Self.prefix("    - a").startsIndentedCode)
        #expect(Self.prefix("    - a").item == nil)
        #expect(!LineStructure.prefix(of: Array("    - a".utf8), allowsDeepIndent: true).startsIndentedCode)
    }
}
