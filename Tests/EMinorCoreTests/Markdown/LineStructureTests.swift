import Foundation
import Testing

@testable import EMinorCore

struct LineStructureTests {
    struct MarkerCase: Sendable, CustomTestStringConvertible {
        let line: String
        let marker: [Int]?

        var testDescription: String { "\(line.debugDescription) -> \(marker.map(String.init(describing:)) ?? "nil")" }
    }

    // start, text start, indentation columns
    static let markerCases: [MarkerCase] = [
        MarkerCase(line: "- a", marker: [0, 2, 0]),
        MarkerCase(line: "* a", marker: [0, 2, 0]),
        MarkerCase(line: "+ a", marker: [0, 2, 0]),
        MarkerCase(line: "-", marker: [0, 1, 0]),
        MarkerCase(line: "- ", marker: [0, 2, 0]),
        MarkerCase(line: "-a", marker: nil),
        MarkerCase(line: "  - a", marker: [2, 4, 2]),
        MarkerCase(line: "\t- a", marker: [1, 3, 4]),
        MarkerCase(line: "1. a", marker: [0, 3, 0]),
        MarkerCase(line: "12) a", marker: [0, 4, 0]),
        MarkerCase(line: "123456789. a", marker: [0, 11, 0]),
        MarkerCase(line: "1234567890. a", marker: nil),
        MarkerCase(line: "1.a", marker: nil),
        MarkerCase(line: "1 a", marker: nil),
        MarkerCase(line: "- [ ] a", marker: [0, 6, 0]),
        MarkerCase(line: "- [x] a", marker: [0, 6, 0]),
        MarkerCase(line: "- [X] a", marker: [0, 6, 0]),
        MarkerCase(line: "- [y] a", marker: [0, 2, 0]),
        MarkerCase(line: "- [ ]a", marker: [0, 2, 0]),
        MarkerCase(line: "1. [ ] a", marker: [0, 7, 0]),
        MarkerCase(line: "- a [ ] b", marker: [0, 2, 0]),
        MarkerCase(line: "> - a", marker: [2, 4, 1]),
        MarkerCase(line: ">> 1. a", marker: [3, 6, 1]),
        MarkerCase(line: "> > - a", marker: [4, 6, 1]),
        MarkerCase(line: "---", marker: nil),
        MarkerCase(line: "- - -", marker: nil),
        MarkerCase(line: "***", marker: nil),
        MarkerCase(line: "* * *  ", marker: nil),
        MarkerCase(line: "- -", marker: [0, 2, 0]),
        MarkerCase(line: "-    a", marker: [0, 5, 0]),
        MarkerCase(line: "-     a", marker: [0, 2, 0]),
        MarkerCase(line: "-\ta", marker: [0, 2, 0]),
        MarkerCase(line: "text", marker: nil),
        MarkerCase(line: "", marker: nil),
    ]

    @Test(arguments: markerCases)
    func readsTheItemMarkerOfALine(_ testCase: MarkerCase) {
        let marker = LineStructure.itemMarker(in: Array(testCase.line.utf8))
        let actual = marker.map { [$0.start, $0.textStart, $0.indentColumns] }
        #expect(actual == testCase.marker)
    }

    struct ContextCase: Sendable, CustomTestStringConvertible {
        let name: String
        let body: String
        let isInsideFence: Bool
        let isInList: Bool

        var testDescription: String { name }
    }

    // The context is read before the last line of the body, which is the line asked about
    static let contextCases: [ContextCase] = [
        ContextCase(name: "plain text", body: "a\nb", isInsideFence: false, isInList: false),
        ContextCase(name: "after an open backtick fence", body: "```\ncode\nx", isInsideFence: true, isInList: false),
        ContextCase(name: "after a closed fence", body: "```\ncode\n```\nx", isInsideFence: false, isInList: false),
        ContextCase(name: "tilde fence", body: "~~~\ncode\nx", isInsideFence: true, isInList: false),
        ContextCase(
            name: "a tilde line does not close a backtick fence",
            body: "```\n~~~\nx",
            isInsideFence: true,
            isInList: false
        ),
        ContextCase(name: "a shorter fence does not close", body: "````\n```\nx", isInsideFence: true, isInList: false),
        ContextCase(name: "a longer fence closes", body: "```\n`````\nx", isInsideFence: false, isInList: false),
        ContextCase(
            name: "a fence with an info string does not close",
            body: "```\n```swift\nx",
            isInsideFence: true,
            isInList: false
        ),
        ContextCase(
            name: "a backtick opener cannot hold backticks in its info",
            body: "```a`b\nx",
            isInsideFence: false,
            isInList: false
        ),
        ContextCase(name: "fence in a quote", body: "> ```\n> code\nx", isInsideFence: true, isInList: false),
        ContextCase(name: "after a list item", body: "- a\nx", isInsideFence: false, isInList: true),
        ContextCase(
            name: "an unindented line after a blank ends the list",
            body: "- a\n\nb\nx",
            isInsideFence: false,
            isInList: false
        ),
        ContextCase(
            name: "an unindented continuation stays in the list",
            body: "- a\nb\nx",
            isInsideFence: false,
            isInList: true
        ),
        ContextCase(name: "a heading ends the list", body: "- a\n# h\nx", isInsideFence: false, isInList: false),
        ContextCase(name: "a thematic break ends the list", body: "- a\n---\nx", isInsideFence: false, isInList: false),
        ContextCase(name: "fence inside an item", body: "- a\n  ```\n  code\nx", isInsideFence: true, isInList: true),
        ContextCase(
            name: "deeply indented fence inside an item",
            body: "- a\n      ```\nx",
            isInsideFence: true,
            isInList: true
        ),
        ContextCase(
            name: "deeply indented fence outside a list is code",
            body: "      ```\nx",
            isInsideFence: false,
            isInList: false
        ),
        ContextCase(
            name: "fence closed inside an item",
            body: "- a\n  ```\n  code\n  ```\nx",
            isInsideFence: false,
            isInList: true
        ),
    ]

    // The state before the last line, which is always a plain `x`, read from the line above it
    private static func context(of body: String) -> (isInsideFence: Bool, isInList: Bool)? {
        let document = LineStructure.scan(body, through: body.utf16.count)
        guard document.lines.count >= 2 else {
            return nil
        }
        let above = document.lines[document.lines.count - 2]
        return (above.role == .fenceOpen || above.role == .fenceContent, above.isInList)
    }

    @Test(arguments: contextCases)
    func readsTheContextBeforeALine(_ testCase: ContextCase) throws {
        let context = try #require(Self.context(of: testCase.body))
        #expect(context.isInsideFence == testCase.isInsideFence)
        #expect(context.isInList == testCase.isInList)
    }

    @Test
    func aCRLFBodyReadsLikeAnLFBody() throws {
        let context = try #require(Self.context(of: "- a\r\n  ```\r\n  code\r\nx"))
        #expect(context.isInsideFence)
        #expect(context.isInList)
    }
}
