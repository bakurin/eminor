#if os(macOS)
    import Testing

    @testable import EMinorAppCore

    struct PanelOpacityTests {
        @Test(arguments: [20, 55, 100])
        func aKeyPanelIsOpaque(inactiveOpacity: Int) {
            #expect(
                PanelOpacity.alphaValue(isKey: true, inactiveOpacity: inactiveOpacity, reducesTransparency: false) == 1
            )
            #expect(
                PanelOpacity.alphaValue(isKey: true, inactiveOpacity: inactiveOpacity, reducesTransparency: true) == 1
            )
        }

        @Test(arguments: [(20, 0.2), (50, 0.5), (80, 0.8), (100, 1.0)])
        func aPanelThatIsNotKeyUsesThePercent(inactiveOpacity: Int, expected: Double) {
            let alpha = PanelOpacity.alphaValue(
                isKey: false,
                inactiveOpacity: inactiveOpacity,
                reducesTransparency: false
            )
            #expect(abs(alpha - expected) < 1e-9)
        }

        @Test(arguments: [20, 60, 100])
        func reducedTransparencyKeepsThePanelOpaque(inactiveOpacity: Int) {
            #expect(
                PanelOpacity.alphaValue(isKey: false, inactiveOpacity: inactiveOpacity, reducesTransparency: true) == 1
            )
        }
    }
#endif
