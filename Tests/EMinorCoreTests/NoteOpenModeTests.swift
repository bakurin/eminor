import EMinorCore
import Testing

struct NoteOpenModeTests {
    @Test(arguments: [
        ("visual", NoteOpenMode?.some(.visual)),
        ("markdown", .some(.markdown)),
        ("preview", .some(.visual)),
        ("edit", .some(.markdown)),
        ("Visual", nil),
        ("Edit", nil),
        ("", nil),
    ])
    func spellingParsesNewAndOldNames(spelling: String, expected: NoteOpenMode?) {
        #expect(NoteOpenMode(spelling: spelling) == expected)
    }

    @Test(arguments: [(NoteOpenMode.visual, "preview"), (.markdown, "edit")])
    func wireNameIsTheOldName(mode: NoteOpenMode, expected: String) {
        #expect(mode.wireName == expected)
    }

    @Test(arguments: [(NoteOpenMode.visual, "visual"), (.markdown, "markdown")])
    func rawValueIsTheNewName(mode: NoteOpenMode, expected: String) {
        #expect(mode.rawValue == expected)
    }
}
