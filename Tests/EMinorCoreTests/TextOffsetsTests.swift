import Foundation
import Testing

@testable import EMinorCore

struct TextOffsetsTests {
    @Test(arguments: [
        ("abc\ndef", 1, 1, 0),
        ("abc\ndef", 1, 3, 2),
        ("abc\ndef", 2, 1, 4),
        ("abc\ndef", 2, 3, 6),
        ("abc\r\ndef", 2, 1, 5),
        ("abc\r\ndef", 1, 4, 3),
        ("abc\ndef", 1, 99, 3),
        ("abc\ndef", 2, 99, 7),
        ("abc\ndef", 3, 1, 7),
        ("abc\ndef\n", 9, 9, 8),
        ("abc\ndef", 0, 0, 0),
        ("", 1, 1, 0),
        ("", 5, 5, 0),
        ("caf\u{E9} x\nb", 1, 7, 6),
        ("caf\u{E9} x\nb", 2, 1, 8),
        ("\u{1F44D}\n\u{1F44D}", 2, 5, 9),
        ("\u{65E5}\u{672C}\nx", 2, 1, 7),
    ])
    func utf8OffsetFromLineAndColumn(text: String, line: Int, column: Int, expected: Int) {
        #expect(TextOffsets(text).utf8Offset(line: line, column: column) == expected)
    }

    @Test(arguments: [("", 0), ("a", 1), ("a\n", 1), ("a\n\n", 2), ("a\r\nb", 2), ("a\rb", 1)])
    func lineCountFollowsLineBreaks(text: String, expected: Int) {
        #expect(TextOffsets(text).lineCount == expected)
    }

    @Test(arguments: [
        ("abc", [0, 1, 3], [0, 1, 3]),
        ("caf\u{E9}!", [0, 3, 5, 6], [0, 3, 4, 5]),
        ("cafe\u{301}!", [3, 5, 6], [3, 4, 5]),
        ("a\u{1F44D}b", [0, 1, 5, 6], [0, 1, 3, 4]),
        ("a\u{1F44D}b", [2, 3, 4], [1, 1, 1]),
        ("\u{65E5}\u{672C}", [0, 3, 6], [0, 1, 2]),
        ("\u{65E5}\u{672C}", [1, 2, 4], [0, 0, 1]),
        ("a\r\nb", [0, 1, 2, 3, 4], [0, 1, 2, 3, 4]),
        ("abc", [3, 4, 100], [3, 3, 3]),
        ("", [0, 1], [0, 0]),
        ("abc", [], []),
        ("a\u{1F44D}", [1, 1, 5], [1, 1, 3]),
    ])
    func utf16OffsetsFromSortedUTF8Offsets(text: String, offsets: [Int], expected: [Int]) {
        #expect(TextOffsets(text).utf16Offsets(forSortedUTF8Offsets: offsets) == expected)
    }

    @Test(arguments: [
        ("hello", NSRange(location: 1, length: 3)),
        ("caf\u{E9} bar", NSRange(location: 2, length: 4)),
        ("cafe\u{301} bar", NSRange(location: 3, length: 3)),
        ("a\u{1F44D}b", NSRange(location: 1, length: 2)),
        ("a\u{1F44D}b", NSRange(location: 0, length: 4)),
        ("\u{65E5}\u{672C}\u{8A9E}", NSRange(location: 1, length: 2)),
        ("a\r\nb", NSRange(location: 1, length: 2)),
        ("abc", NSRange(location: 3, length: 0)),
        ("abc", NSRange(location: 0, length: 0)),
        ("", NSRange(location: 0, length: 0)),
    ])
    func rangeRoundTrips(text: String, range: NSRange) {
        let offsets = TextOffsets(text)
        let converted = offsets.range(for: range)
        #expect(converted != nil)
        #expect(converted.flatMap { offsets.nsRange(for: $0) } == range)
    }

    @Test func stringRangeMatchesSubstring() {
        let text = "a\u{1F44D}bc"
        let range = TextOffsets(text).range(for: NSRange(location: 1, length: 3))
        #expect(range.map { String(text[$0]) } == "\u{1F44D}b")
    }

    @Test(arguments: [
        ("a\u{1F44D}b", NSRange(location: 2, length: 1)),
        ("a\u{1F44D}b", NSRange(location: 1, length: 1)),
        ("a\u{1F44D}b", NSRange(location: 0, length: 2)),
        ("abc", NSRange(location: 2, length: 2)),
        ("abc", NSRange(location: 4, length: 0)),
        ("abc", NSRange(location: -1, length: 1)),
        ("abc", NSRange(location: 0, length: -1)),
        ("abc", NSRange(location: NSNotFound, length: 0)),
    ])
    func invalidRangeGivesNil(text: String, range: NSRange) {
        #expect(TextOffsets(text).range(for: range) == nil)
    }

    @Test func rangeFromAnotherStringIsRejected() {
        let other = "a longer string"
        let index = other.index(other.endIndex, offsetBy: -1)
        #expect(TextOffsets("abc").nsRange(for: index..<other.endIndex) == nil)
    }
}
