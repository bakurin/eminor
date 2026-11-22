import Testing

@testable import EMinorCore

struct EditorFontTests {
    @Test func rawValuesAreTheSpecSpellings() {
        #expect(EditorFont.allCases.map(\.rawValue) == ["monospaced", "proportional"])
    }
}
