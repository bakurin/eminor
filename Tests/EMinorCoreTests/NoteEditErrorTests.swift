import Testing

@testable import EMinorCore

struct NoteEditErrorTests {
    @Test func frontmatterInvalidMapsToItsSpecCode() {
        #expect(NoteEditError.frontmatterInvalid.code == "frontmatter_invalid")
    }
}
