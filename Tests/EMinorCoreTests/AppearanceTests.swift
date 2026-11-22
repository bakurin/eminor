import Testing

@testable import EMinorCore

struct AppearanceTests {
    @Test func rawValuesAreTheSpecSpellings() {
        #expect(Appearance.allCases.map(\.rawValue) == ["system", "light", "dark"])
    }
}
