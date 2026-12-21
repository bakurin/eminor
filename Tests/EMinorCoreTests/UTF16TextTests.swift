import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct UTF16TextTests {
    struct LineCase: Sendable {
        let text: String
        let offset: Int
        let start: Int
        let end: Int
        let range: NSRange
    }

    static let lineCases: [LineCase] = [
        LineCase(text: "", offset: 0, start: 0, end: 0, range: NSRange(location: 0, length: 0)),
        LineCase(text: "ab\ncd", offset: 1, start: 0, end: 2, range: NSRange(location: 0, length: 3)),
        LineCase(text: "ab\ncd", offset: 3, start: 3, end: 5, range: NSRange(location: 3, length: 2)),
        LineCase(text: "ab\ncd", offset: 5, start: 3, end: 5, range: NSRange(location: 3, length: 2)),
        LineCase(text: "ab\ncd", offset: 2, start: 0, end: 2, range: NSRange(location: 0, length: 3)),
        LineCase(text: "ab\n", offset: 3, start: 3, end: 3, range: NSRange(location: 3, length: 0)),
        LineCase(text: "a\r\nb", offset: 1, start: 0, end: 2, range: NSRange(location: 0, length: 3)),
        LineCase(text: "a\rb\nc", offset: 2, start: 0, end: 3, range: NSRange(location: 0, length: 4)),
        LineCase(text: "😀x\ny", offset: 2, start: 0, end: 3, range: NSRange(location: 0, length: 4)),
        LineCase(text: "ab", offset: 99, start: 0, end: 2, range: NSRange(location: 0, length: 2)),
        LineCase(text: "ab", offset: -4, start: 0, end: 2, range: NSRange(location: 0, length: 2)),
    ]

    @Test(arguments: lineCases)
    func findsLineBoundaries(_ testCase: LineCase) {
        let text = testCase.text as NSString
        #expect(UTF16Text.lineStart(of: testCase.offset, in: text) == testCase.start)
        #expect(UTF16Text.lineEnd(of: testCase.offset, in: text) == testCase.end)
        #expect(UTF16Text.lineRange(containing: testCase.offset, in: text) == testCase.range)
    }

    @Test(arguments: [
        ("ab\n", NSRange(location: 0, length: 3), true),
        ("ab", NSRange(location: 0, length: 2), false),
        ("", NSRange(location: 0, length: 0), false),
    ])
    func reportsTheLineBreak(_ text: String, _ line: NSRange, _ expected: Bool) {
        #expect(UTF16Text.endsWithLineBreak(line, in: text as NSString) == expected)
    }

    @Test(arguments: [
        ("ab\n", NSRange(location: 0, length: 3), 2),
        ("ab\r\n", NSRange(location: 0, length: 4), 2),
        ("ab", NSRange(location: 0, length: 2), 2),
        ("\n", NSRange(location: 0, length: 1), 0),
    ])
    func findsTheContentEnd(_ text: String, _ line: NSRange, _ expected: Int) {
        #expect(UTF16Text.contentEnd(of: line, in: text as NSString) == expected)
    }

    @Test(arguments: [
        ("héllo", NSRange(location: 1, length: 3), "éll"),
        ("😀a", NSRange(location: 0, length: 2), "😀"),
        ("😀a", NSRange(location: 2, length: 1), "a"),
        ("ab", NSRange(location: 1, length: 50), "b"),
        ("ab", NSRange(location: -3, length: 2), ""),
        ("ab", NSRange(location: 9, length: 2), ""),
        ("e\u{301}x", NSRange(location: 0, length: 2), "e\u{301}"),
    ])
    func slicesByUTF16Offsets(_ text: String, _ range: NSRange, _ expected: String) {
        expectSameBytes(UTF16Text.substring(of: text, in: range), expected)
    }

    @Test func replacesAHalfOfASurrogatePair() {
        expectSameBytes(UTF16Text.substring(of: "😀", in: NSRange(location: 1, length: 1)), "\u{FFFD}")
    }
}
