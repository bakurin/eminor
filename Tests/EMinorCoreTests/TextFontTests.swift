import EMinorTestSupport
import Testing

@testable import EMinorCore

struct TextFontTests {
    @Test(arguments: [
        ("monospaced", TextFont.monospaced),
        ("proportional", TextFont.proportional),
        ("JetBrains Mono", TextFont.family("JetBrains Mono")),
        ("Monospaced", TextFont.family("Monospaced")),
        (" Menlo ", TextFont.family(" Menlo ")),
        ("Proportional", TextFont.family("Proportional")),
        ("MONOSPACED", TextFont.family("MONOSPACED")),
        (" ", TextFont.family(" ")),
        ("Menlo\n", TextFont.family("Menlo\n")),
        ("Menlo\t\u{0}", TextFont.family("Menlo\t\u{0}")),
    ])
    func rawValueRoundTrips(text: String, font: TextFont) {
        #expect(TextFont(rawValue: text) == font)
        expectSameBytes(font.rawValue, text)
    }

    @Test func nonASCIIFamilyNameKeepsItsBytes() {
        let name = "Ame\u{0301}lie \u{65E5}\u{672C}"
        let font = TextFont(rawValue: name)
        #expect(font == .family(name))
        expectSameBytes(font?.rawValue ?? "", name)
    }

    @Test func emptyNameIsRejected() {
        #expect(TextFont(rawValue: "") == nil)
    }

    // Equality of a RawRepresentable compares raw values, so the case is checked by pattern
    @Test(arguments: ["monospaced", "proportional"])
    func reservedWordBuiltAsFamilyReadsBackAsTheSystemFont(word: String) throws {
        let built = TextFont.family(word)
        let reread = try #require(TextFont(rawValue: built.rawValue))
        if case .family = reread {
            Issue.record("expected a system font for \(word)")
        }
    }
}
