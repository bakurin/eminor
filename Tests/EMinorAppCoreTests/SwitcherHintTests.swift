#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct SwitcherHintTests {
        @Test(arguments: [
            (isEditingTags: false, hasResults: false, title: nil as String?, expected: [SwitcherHint.close]),
            (false, true, nil, [.open, .editTags, .moveToTrash, .close]),
            (false, true, "Plan", [.open, .editTags, .moveToTrash, .close, .create(title: "Plan")]),
            (false, false, "Plan", [.close, .create(title: "Plan")]),
            (true, true, nil, [.save, .cancel]),
            (true, true, "Plan", [.save, .cancel]),
            (true, false, nil, [.save, .cancel]),
        ])
        func hintsForState(isEditingTags: Bool, hasResults: Bool, title: String?, expected: [SwitcherHint]) {
            let hints = SwitcherHint.hints(isEditingTags: isEditingTags, hasResults: hasResults, createTitle: title)
            #expect(hints == expected)
        }
    }
#endif
