import EMinorTestSupport
import Testing

@testable import EMinorCore

struct LineTests {
    @Test(arguments: [
        ("a\nb\n", [Line("a", ending: .lf), Line("b", ending: .lf)]),
        ("a\r\nb\r\n", [Line("a", ending: .crlf), Line("b", ending: .crlf)]),
        ("a\r\nb\nc", [Line("a", ending: .crlf), Line("b", ending: .lf), Line("c", ending: nil)]),
        ("\n\n", [Line("", ending: .lf), Line("", ending: .lf)]),
        ("a\n\nb", [Line("a", ending: .lf), Line("", ending: .lf), Line("b", ending: nil)]),
        ("no newline", [Line("no newline", ending: nil)]),
        ("a\rb\n", [Line("a\rb", ending: .lf)]),
        ("a\r", [Line("a\r", ending: nil)]),
        ("\r\r\n", [Line("\r", ending: .crlf)]),
        ("", []),
    ])
    func splitKeepsTerminators(text: String, expected: [Line]) {
        #expect(Array(LineIterator(text[...])) == expected)
    }

    @Test(arguments: [
        "a\nb\n",
        "a\r\nb\nc",
        "\n\r\n\n",
        "lone\rcarriage\r",
        "caf\u{E9}\ncafe\u{301}\r\n",
        "\u{FEFF}---\nid: x\n---\n",
        "\u{1F44D}\n\u{1F44D}",
        "",
    ])
    func joiningLinesReproducesInputBytes(text: String) {
        expectSameBytes(LineIterator(text[...]).map(\.text).joined(), text)
    }

    @Test func splitIsByteExactForCanonicallyEquivalentContent() {
        let lines = Array(LineIterator("cafe\u{301}\n"))
        #expect(lines.count == 1)
        expectSameBytes(lines.first?.content ?? "", "cafe\u{301}")
        #expect(Line("cafe\u{301}", ending: nil) != Line("caf\u{E9}", ending: nil))
    }

    @Test func iteratorReportsPositionAfterEachLine() {
        let text: Substring = "ab\r\ncd\nrest"
        var lines = LineIterator(text)
        _ = lines.next()
        _ = lines.next()
        #expect(text[lines.position...] == "rest")
        _ = lines.next()
        #expect(lines.position == text.endIndex)
        #expect(lines.next() == nil)
    }

    @Test(arguments: [
        ("a\nb\r\n", LineEnding.lf),
        ("a\r\nb\n", .crlf),
        ("\r\n", .crlf),
        ("no break", .lf),
        ("lone\rcr", .lf),
        ("", .lf),
    ])
    func styleComesFromFirstLineBreak(text: String, expected: LineEnding) {
        #expect(LineEnding.style(of: text[...]) == expected)
    }

    @Test(arguments: [
        ("", true),
        ("   ", true),
        ("\t \t", true),
        (" x", false),
        ("x", false),
        ("\u{A0}", false),
        ("\r", false),
    ])
    func blankMeansOnlySpacesAndTabs(content: String, isBlank: Bool) {
        #expect(Line(content, ending: .lf).isBlank == isBlank)
    }

    @Test(arguments: [
        ("  value", true, false),
        ("\tvalue", true, false),
        ("   ", false, false),
        ("value", false, false),
        ("# comment", false, true),
        ("  # comment", true, true),
        ("key: # value", false, false),
    ])
    func indentationAndComments(content: String, isIndented: Bool, isComment: Bool) {
        let line = Line(content, ending: .lf)
        #expect(line.isIndented == isIndented)
        #expect(line.isComment == isComment)
    }
}
