#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct NoteOpenModeResolveTests {
        struct Case: Sendable {
            let setting: NoteOpenMode
            let isNew: Bool
            let body: String
            let requested: NoteOpenMode?
            let current: NoteOpenMode?
            let expected: NoteOpenMode
        }

        static let cases: [Case] = [
            Case(setting: .preview, isNew: false, body: "text", requested: nil, current: nil, expected: .preview),
            Case(setting: .edit, isNew: false, body: "text", requested: nil, current: nil, expected: .edit),
            Case(setting: .preview, isNew: true, body: "text", requested: nil, current: nil, expected: .edit),
            Case(setting: .preview, isNew: false, body: "", requested: nil, current: nil, expected: .edit),
            Case(setting: .preview, isNew: false, body: " \n\t ", requested: nil, current: nil, expected: .edit),
            Case(setting: .preview, isNew: false, body: "text", requested: .edit, current: nil, expected: .edit),
            Case(setting: .edit, isNew: false, body: "text", requested: .preview, current: nil, expected: .preview),
            Case(setting: .edit, isNew: true, body: "", requested: .preview, current: nil, expected: .preview),
            Case(setting: .preview, isNew: false, body: "text", requested: nil, current: .edit, expected: .edit),
            Case(setting: .edit, isNew: false, body: "text", requested: nil, current: .preview, expected: .preview),
            Case(setting: .preview, isNew: false, body: "", requested: nil, current: .preview, expected: .preview),
            Case(
                setting: .preview,
                isNew: false,
                body: "text",
                requested: .preview,
                current: .edit,
                expected: .preview
            ),
        ]

        @Test(arguments: cases)
        func resolvesTheModeByTheOpeningRules(_ testCase: Case) {
            let mode = NoteOpenMode.resolve(
                setting: testCase.setting,
                isNew: testCase.isNew,
                body: testCase.body,
                requested: testCase.requested,
                current: testCase.current
            )
            #expect(mode == testCase.expected)
        }
    }
#endif
