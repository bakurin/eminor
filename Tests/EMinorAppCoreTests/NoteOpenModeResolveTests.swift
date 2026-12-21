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
            Case(setting: .visual, isNew: false, body: "text", requested: nil, current: nil, expected: .visual),
            Case(setting: .markdown, isNew: false, body: "text", requested: nil, current: nil, expected: .markdown),
            Case(setting: .visual, isNew: true, body: "text", requested: nil, current: nil, expected: .markdown),
            Case(setting: .visual, isNew: false, body: "", requested: nil, current: nil, expected: .markdown),
            Case(setting: .visual, isNew: false, body: " \n\t ", requested: nil, current: nil, expected: .markdown),
            Case(setting: .visual, isNew: false, body: "text", requested: .markdown, current: nil, expected: .markdown),
            Case(setting: .markdown, isNew: false, body: "text", requested: .visual, current: nil, expected: .visual),
            Case(setting: .markdown, isNew: true, body: "", requested: .visual, current: nil, expected: .visual),
            Case(setting: .visual, isNew: false, body: "text", requested: nil, current: .markdown, expected: .markdown),
            Case(setting: .markdown, isNew: false, body: "text", requested: nil, current: .visual, expected: .visual),
            Case(setting: .visual, isNew: false, body: "", requested: nil, current: .visual, expected: .visual),
            Case(
                setting: .visual,
                isNew: false,
                body: "text",
                requested: .visual,
                current: .markdown,
                expected: .visual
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
