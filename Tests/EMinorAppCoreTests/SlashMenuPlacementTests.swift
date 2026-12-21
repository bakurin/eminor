#if os(macOS)
    import CoreGraphics
    import EMinorAppCore
    import Testing

    struct SlashMenuPlacementTests {
        private let visible = CGRect(x: 0, y: 100, width: 1000, height: 800)
        private let size = CGSize(width: 200, height: 300)

        private func place(_ anchor: CGRect) -> CGRect {
            SlashMenuPlacement.frame(anchorRect: anchor, menuSize: size, visibleFrame: visible, gap: 4)
        }

        @Test func goesBelowTheAnchorWhenItFits() {
            let frame = place(CGRect(x: 100, y: 600, width: 8, height: 16))
            #expect(frame == CGRect(x: 100, y: 600 - 4 - 300, width: 200, height: 300))
        }

        @Test func goesAboveTheAnchorAtTheBottomOfTheVisibleFrame() {
            let frame = place(CGRect(x: 100, y: 150, width: 8, height: 16))
            #expect(frame == CGRect(x: 100, y: 150 + 16 + 4, width: 200, height: 300))
        }

        @Test func isClampedAtTheLeftEdge() {
            let frame = place(CGRect(x: -50, y: 600, width: 8, height: 16))
            #expect(frame.minX == 0)
        }

        @Test func isClampedAtTheRightEdge() {
            let frame = place(CGRect(x: 950, y: 600, width: 8, height: 16))
            #expect(frame.maxX == 1000)
            #expect(frame.width == 200)
        }

        @Test func tallerThanBothSidesGoesWhereMoreFitsAndIsClamped() {
            let tall = CGSize(width: 200, height: 780)
            let below = SlashMenuPlacement.frame(
                anchorRect: CGRect(x: 100, y: 500, width: 8, height: 16),
                menuSize: tall,
                visibleFrame: visible,
                gap: 4
            )
            #expect(visible.contains(below))
            #expect(below.minY == visible.minY)
            let aboveSide = SlashMenuPlacement.frame(
                anchorRect: CGRect(x: 100, y: 300, width: 8, height: 16),
                menuSize: tall,
                visibleFrame: visible,
                gap: 4
            )
            #expect(visible.contains(aboveSide))
            #expect(aboveSide.maxY == visible.maxY)
        }

        @Test func largerThanTheFrameKeepsTheTopLeftVisible() {
            let huge = CGSize(width: 1200, height: 900)
            let frame = SlashMenuPlacement.frame(
                anchorRect: CGRect(x: 100, y: 500, width: 8, height: 16),
                menuSize: huge,
                visibleFrame: visible,
                gap: 4
            )
            #expect(frame.minX == visible.minX)
            #expect(frame.maxY == visible.maxY)
        }
    }
#endif
