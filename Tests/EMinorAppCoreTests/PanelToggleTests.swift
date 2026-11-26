#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct PanelToggleTests {
        @Test(arguments: [
            (isVisible: false, isKey: false, expected: PanelToggle.show),
            (isVisible: false, isKey: true, expected: PanelToggle.show),
            (isVisible: true, isKey: false, expected: PanelToggle.focus),
            (isVisible: true, isKey: true, expected: PanelToggle.hide),
        ])
        func actionFollowsTheThreeCaseRule(isVisible: Bool, isKey: Bool, expected: PanelToggle) {
            #expect(PanelToggle.action(isVisible: isVisible, isKey: isKey) == expected)
        }
    }
#endif
