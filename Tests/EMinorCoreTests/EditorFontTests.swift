import EMinorTestSupport
import Testing

@testable import EMinorCore

struct EditorFontTests {
    @Test(arguments: [
        ("monospaced", EditorFont.monospaced),
        ("proportional", EditorFont.proportional),
        ("JetBrains Mono", EditorFont.family("JetBrains Mono")),
        ("Monospaced", EditorFont.family("Monospaced")),
        (" Menlo ", EditorFont.family(" Menlo ")),
        ("Proportional", EditorFont.family("Proportional")),
        ("MONOSPACED", EditorFont.family("MONOSPACED")),
        (" ", EditorFont.family(" ")),
        ("Menlo\n", EditorFont.family("Menlo\n")),
        ("Menlo\t\u{0}", EditorFont.family("Menlo\t\u{0}")),
    ])
    func rawValueRoundTrips(text: String, font: EditorFont) {
        #expect(EditorFont(rawValue: text) == font)
        expectSameBytes(font.rawValue, text)
    }

    @Test func nonASCIIFamilyNameKeepsItsBytes() {
        let name = "Ame\u{0301}lie \u{65E5}\u{672C}"
        let font = EditorFont(rawValue: name)
        #expect(font == .family(name))
        expectSameBytes(font?.rawValue ?? "", name)
    }

    @Test func emptyNameIsRejected() {
        #expect(EditorFont(rawValue: "") == nil)
    }

    // Equality of a RawRepresentable compares raw values, so the case is checked by pattern
    @Test(arguments: ["monospaced", "proportional"])
    func reservedWordBuiltAsFamilyReadsBackAsTheSystemFont(word: String) throws {
        let built = EditorFont.family(word)
        let reread = try #require(EditorFont(rawValue: built.rawValue))
        if case .family = reread {
            Issue.record("expected a system font for \(word)")
        }
    }
}
