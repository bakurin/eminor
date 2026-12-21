#if os(macOS)
    import CoreGraphics
    import Testing

    @testable import EMinorAppCore

    struct FormatBarLayoutTests {
        // Five buttons of 20 with spacing 4 take 116; the overflow button takes 30
        private static let widths = [CGFloat](repeating: 20, count: 5)

        private static func count(available: CGFloat, widths: [CGFloat] = widths) -> Int {
            FormatBarLayout.visibleCount(buttonWidths: widths, spacing: 4, overflowWidth: 30, available: available)
        }

        @Test
        func allButtonsShowWhenTheyFit() {
            #expect(Self.count(available: 116) == 5)
            #expect(Self.count(available: 400) == 5)
        }

        @Test
        func oneShortOfFittingReservesTheOverflowButton() {
            // four buttons and the overflow button take 4 * 20 + 4 * 4 + 30 = 126, more than 115
            #expect(Self.count(available: 115) == 3)
        }

        @Test
        func theOverflowButtonTakesTheRoomOfTheButtonsItReplaces() {
            #expect(Self.count(available: 102) == 3)
            #expect(Self.count(available: 78) == 2)
            #expect(Self.count(available: 54) == 1)
        }

        @Test
        func nothingFitsBesideTheOverflowButton() {
            #expect(Self.count(available: 53) == 0)
            #expect(Self.count(available: 30) == 0)
        }

        @Test
        func zeroWidthShowsNoButtons() {
            #expect(Self.count(available: 0) == 0)
        }

        @Test
        func noButtonsShowNoButtons() {
            #expect(Self.count(available: 200, widths: []) == 0)
        }

        @Test
        func buttonsOfDifferentWidthsAreSummedInOrder() {
            #expect(Self.count(available: 102, widths: [40, 10, 10, 60]) == 3)
            #expect(Self.count(available: 90, widths: [40, 10, 10, 60]) == 2)
        }
    }
#endif
