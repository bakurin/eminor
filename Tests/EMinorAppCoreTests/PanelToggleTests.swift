#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct PanelToggleTests {
        @Test(arguments: [
            (isVisible: false, isKey: false, isActionMenuOpen: false, expected: PanelToggle.show),
            (isVisible: false, isKey: true, isActionMenuOpen: false, expected: PanelToggle.show),
            (isVisible: true, isKey: false, isActionMenuOpen: false, expected: PanelToggle.focus),
            (isVisible: true, isKey: true, isActionMenuOpen: false, expected: PanelToggle.hide),
            (isVisible: true, isKey: true, isActionMenuOpen: true, expected: PanelToggle.hide),
            (isVisible: true, isKey: false, isActionMenuOpen: true, expected: PanelToggle.hide),
            (isVisible: false, isKey: false, isActionMenuOpen: true, expected: PanelToggle.show),
        ])
        func actionFollowsTheRule(isVisible: Bool, isKey: Bool, isActionMenuOpen: Bool, expected: PanelToggle) {
            let action = PanelToggle.action(isVisible: isVisible, isKey: isKey, isActionMenuOpen: isActionMenuOpen)
            #expect(action == expected)
        }
    }
#endif
