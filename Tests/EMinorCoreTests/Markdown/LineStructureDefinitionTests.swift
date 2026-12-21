import Foundation
import Testing

@testable import EMinorCore

struct LineStructureDefinitionTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let body: String
        // The label and the covered lines of each definition
        let found: [String]

        var testDescription: String { name }
    }

    static let cases: [Case] = [
        Case(name: "top level", body: "[a]: https://example.com", found: ["a 0...0"]),
        Case(name: "with a title", body: "[a]: u \"t\"\n\nx", found: ["a 0...0"]),
        Case(name: "title in parentheses", body: "[a]: u (t)", found: ["a 0...0"]),
        Case(name: "title on the next line", body: "[a]: u\n  'title'\nx", found: ["a 0...1"]),
        Case(name: "title over several lines", body: "[a]: u \"one\ntwo\nthree\"\nx", found: ["a 0...2"]),
        Case(name: "an unrelated next line is not part of it", body: "[a]: u\nx", found: ["a 0...0"]),
        Case(name: "a title cut by a blank line", body: "[a]: u \"one\n\ntwo\"", found: []),
        Case(name: "text after the title", body: "[a]: u \"t\" x", found: []),
        Case(name: "angle destination", body: "[a]: <a b>", found: ["a 0...0"]),
        Case(name: "no destination", body: "[a]:", found: []),
        Case(name: "no colon", body: "[a] u", found: []),
        Case(name: "an empty label", body: "[ ]: u", found: []),
        Case(name: "several", body: "[a]: u\n[b]: v\n\ntext\n\n[c]: w", found: ["a 0...0", "b 1...1", "c 5...5"]),
        Case(name: "in an item", body: "- [a]: u\n- text", found: ["a 0...0"]),
        Case(name: "in a nested item", body: "- x\n  - [a]: u", found: ["a 1...1"]),
        Case(name: "in a quote", body: "> [a]: u\n> [b]: v", found: ["a 0...0", "b 1...1"]),
        Case(name: "in a quote with a title line", body: "> [a]: u\n> \"t\"\n> x", found: ["a 0...1"]),
        Case(name: "after a heading", body: "# h\n[a]: u", found: ["a 1...1"]),
        Case(name: "text above makes it a continuation", body: "text\n[x]: u", found: []),
        Case(name: "an item's text above makes it a continuation", body: "- text\n  [x]: u", found: []),
        Case(name: "quote text above makes it a continuation", body: "> text\n> [x]: u", found: []),
        Case(name: "a quote below plain text starts its own paragraph", body: "text\n> [x]: u", found: ["x 1...1"]),
        Case(name: "inside a fence", body: "```\n[a]: u\n```", found: []),
        Case(name: "indented code", body: "    [a]: u", found: []),
        Case(name: "after indented code text", body: "    code\n\n[a]: u", found: ["a 2...2"]),
        Case(name: "an escaped bracket in the label", body: "[a\\]b]: u", found: ["a\\]b 0...0"]),
        Case(name: "a bracket in the label", body: "[a[b]: u", found: []),
    ]

    @Test(arguments: cases)
    func findsTheDefinitions(_ testCase: Case) {
        let found = LineStructure.linkReferenceDefinitions(in: testCase.body).map {
            "\($0.label) \($0.lines.lowerBound)...\($0.lines.upperBound)"
        }
        #expect(found == testCase.found)
    }

    @Test
    func aDefinitionLineIsMarkedInTheDocument() {
        let body = "[a]: u \"one\ntwo\"\nx"
        let document = LineStructure.scan(body, through: body.utf16.count)
        #expect(document.lines.map(\.role) == [.definition, .definition, .text])
    }

    @Test
    func partsStartAtTheTextAfterTheContainerPrefix() throws {
        let body = "> [a]: u \"one\n> two\"\nx"
        let definition = try #require(LineStructure.linkReferenceDefinitions(in: body).first)
        let nsBody = body as NSString
        let texts = definition.parts.map { nsBody.substring(with: $0) }
        #expect(texts == ["[a]: u \"one", "two\""])
    }

    @Test
    func partsCountUTF16Offsets() throws {
        let body = "😀\n\n[é]: u"
        let definition = try #require(LineStructure.linkReferenceDefinitions(in: body).first)
        #expect(definition.parts == [NSRange(location: 4, length: 6)])
        #expect(definition.label == "é")
    }

    @Test
    func partsCountUTF8Offsets() throws {
        let body = "😀\n\n> [é]: u \"one\n> two\"\nx"
        let definition = try #require(LineStructure.linkReferenceDefinitions(in: body).first)
        let bytes = Array(body.utf8)
        let texts = definition.utf8Parts.map { String(decoding: bytes[$0], as: UTF8.self) }
        #expect(texts == ["[é]: u \"one", "two\""])
    }

    @Test
    func aCRLFBodyFindsTheSameDefinitions() {
        let found = LineStructure.linkReferenceDefinitions(in: "[a]: u\r\n\"t\"\r\n[b]: v")
        #expect(found.map(\.lines) == [0...1, 2...2])
    }
}

struct LineStructureGuardTests {
    @Test(arguments: [
        "- a", "* a", "+ a", "1. a", "12) a", "> a", ">", "  - a", "\t- a", "  continuation", " ", "\t", "| a | b |",
        "a | b",
        "-", "9", "> | a |", "   text under an item",
    ])
    func returnAndTabScanLinesThatCanBeRules(_ line: String) {
        #expect(LineStructure.mayStartScanForReturnOrTab(Array(line.utf8)))
    }

    @Test(arguments: ["", "text", "# heading", "```", "a - b", "a > b", "é", "x1. a"])
    func returnAndTabSkipOtherLines(_ line: String) {
        #expect(!LineStructure.mayStartScanForReturnOrTab(Array(line.utf8)))
    }

    @Test(arguments: ["```", "~~~", "````", "  ```", "> ```", "> > ~~~", "```swift"])
    func downScansBeforeFenceLines(_ line: String) {
        #expect(LineStructure.mayStartScanForDown(nextLine: Array(line.utf8)))
    }

    @Test(arguments: ["", "text", "``", "~~", "a ```", "- a", "# h", ">"])
    func downSkipsOtherNextLines(_ line: String) {
        #expect(!LineStructure.mayStartScanForDown(nextLine: Array(line.utf8)))
    }
}
