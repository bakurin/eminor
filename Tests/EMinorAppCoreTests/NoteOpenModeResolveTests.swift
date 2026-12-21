#if os(macOS)
    import EMinorCore
    import Testing

    @testable import EMinorAppCore

    struct NoteOpenModeResolveTests {
        struct Case: Sendable {
            let setting: NoteOpenMode
            let requested: NoteOpenMode?
            let current: NoteOpenMode?
            let expected: NoteOpenMode
        }

        static let cases: [Case] = [
            Case(setting: .visual, requested: nil, current: nil, expected: .visual),
            Case(setting: .markdown, requested: nil, current: nil, expected: .markdown),
            Case(setting: .visual, requested: .markdown, current: nil, expected: .markdown),
            Case(setting: .markdown, requested: .visual, current: nil, expected: .visual),
            Case(setting: .visual, requested: nil, current: .markdown, expected: .markdown),
            Case(setting: .markdown, requested: nil, current: .visual, expected: .visual),
            Case(setting: .visual, requested: .visual, current: .markdown, expected: .visual),
            Case(setting: .markdown, requested: .markdown, current: .visual, expected: .markdown),
        ]

        @Test(arguments: cases)
        func resolvesTheModeByTheOpeningRules(_ testCase: Case) {
            let mode = NoteOpenMode.resolve(
                setting: testCase.setting,
                requested: testCase.requested,
                current: testCase.current
            )
            #expect(mode == testCase.expected)
        }
    }
#endif
