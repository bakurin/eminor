#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct SwitcherHintTests {
        @Test(arguments: [
            (
                isEditingTags: false, hasResults: false, title: nil as String?, isPinned: false,
                expected: [SwitcherHint.close]
            ),
            (false, true, nil, false, [.open, .editTags, .togglePin(isPinned: false), .moveToTrash, .close]),
            (false, true, nil, true, [.open, .editTags, .togglePin(isPinned: true), .moveToTrash, .close]),
            (
                false, true, "Plan", false,
                [.open, .editTags, .togglePin(isPinned: false), .moveToTrash, .close, .create(title: "Plan")]
            ),
            (false, false, "Plan", true, [.close, .create(title: "Plan")]),
            (true, true, nil, true, [.save, .cancel]),
            (true, true, "Plan", false, [.save, .cancel]),
            (true, false, nil, false, [.save, .cancel]),
        ])
        func hintsForState(
            isEditingTags: Bool,
            hasResults: Bool,
            title: String?,
            isPinned: Bool,
            expected: [SwitcherHint]
        ) {
            let hints = SwitcherHint.hints(
                isEditingTags: isEditingTags,
                hasResults: hasResults,
                createTitle: title,
                isSelectedPinned: isPinned
            )
            #expect(hints == expected)
        }
    }
#endif
