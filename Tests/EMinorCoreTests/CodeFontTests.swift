import EMinorTestSupport
import Testing

@testable import EMinorCore

struct CodeFontTests {
    @Test(arguments: [
        ("monospaced", CodeFont.monospaced),
        ("JetBrains Mono", CodeFont.family("JetBrains Mono")),
        ("Monospaced", CodeFont.family("Monospaced")),
        ("Proportional", CodeFont.family("Proportional")),
        (" proportional", CodeFont.family(" proportional")),
        (" Menlo ", CodeFont.family(" Menlo ")),
    ])
    func rawValueRoundTrips(text: String, font: CodeFont) {
        #expect(CodeFont(rawValue: text) == font)
        expectSameBytes(font.rawValue, text)
    }

    @Test func nonASCIIFamilyNameKeepsItsBytes() {
        let name = "Ame\u{0301}lie \u{65E5}\u{672C}"
        let font = CodeFont(rawValue: name)
        #expect(font == .family(name))
        expectSameBytes(font?.rawValue ?? "", name)
    }

    @Test(arguments: ["", "proportional"])
    func rejectedValues(text: String) {
        #expect(CodeFont(rawValue: text) == nil)
    }
}
