import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct PreviewDocumentTests {
    private func plain(_ body: String, range: NSRange? = nil) -> String {
        let document = PreviewRenderer().render(body)
        return document.plainText(in: range ?? NSRange(location: 0, length: document.text.utf16.count))
    }

    @Test(arguments: [

        ("a  \nb", "a\nb"),
        ("# Title\n\ntext", "Title\ntext"),
        ("- [ ] open\n- [x] done", "☐ open\n☑ done"),
        ("- one\n- two", "• one\n• two"),
        ("```\nx\ny\n```", "x\ny"),
        ("see ![a cat](c.png) here", "see a cat here"),
    ])
    func copiesWhatIsShown(_ body: String, _ expected: String) {
        expectSameBytes(plain(body), expected)
    }

    @Test func imageSymbolsAreRecordedAndALiteralObjectCharacterIsKept() {
        let document = PreviewRenderer().render("a\u{FFFC}b ![x](i.png)")
        #expect(document.imageOffsets == [4])
        expectSameBytes(plain("a\u{FFFC}b ![x](i.png)"), "a\u{FFFC}b x")
    }

    @Test func softBreakCopiesAsLineBreak() {
        expectSameBytes(plain("a\nb"), "a\nb")
    }

    @Test func tableCopiesAsTabSeparatedRows() {
        expectSameBytes(plain("x\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\ny"), "x\na\tb\n1\t2\ny")
    }

    @Test func rangeCoveringOnlyPartOfTextCopiesThatPart() {
        let body = "- [ ] open\n- [x] done"
        let document = PreviewRenderer().render(body)
        #expect(document.text == "\u{FFFC} open\n\u{FFFC} done")
        expectSameBytes(document.plainText(in: NSRange(location: 2, length: 4)), "open")
        expectSameBytes(document.plainText(in: NSRange(location: 0, length: 1)), "☐")
        expectSameBytes(document.plainText(in: NSRange(location: 6, length: 3)), "\n☑ ")
    }

    @Test func rangeSpanningCheckboxesTableAndBreaks() {
        let body = "- [x] a\n  b\n\n| h |\n|---|\n| c |"
        expectSameBytes(plain(body), "☑ a\nb\nh\nc")
    }

    @Test(arguments: [
        NSRange(location: -5, length: 3), NSRange(location: 100, length: 4), NSRange(location: 2, length: 0),
        NSRange(location: 0, length: 0),
    ])
    func outOfBoundsRangesAreClamped(_ range: NSRange) {
        #expect(plain("abc", range: range) == "")
    }

    @Test func rangeEndingPastTheTextIsClamped() {
        expectSameBytes(plain("abc", range: NSRange(location: 1, length: 50)), "bc")
    }

    @Test func tableSymbolOutsideTheRangeCopiesNothingOfTheTable() {
        let document = PreviewRenderer().render("t\n\n| a |\n|---|\n| 1 |")
        expectSameBytes(document.plainText(in: NSRange(location: 0, length: 1)), "t")
    }
}
