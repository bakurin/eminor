#if os(macOS)
    import CoreGraphics
    import Testing

    @testable import EMinorAppCore

    @Suite struct ScrollCorrectionTests {
        private func geometry(
            offset: CGFloat = 500,
            contentHeight: CGFloat = 2000,
            visibleHeight: CGFloat = 400,
            topRoom: CGFloat = 0,
            bottomRoom: CGFloat = 0
        ) -> ScrollCorrection.Geometry {
            ScrollCorrection.Geometry(
                offset: offset,
                contentHeight: contentHeight,
                visibleHeight: visibleHeight,
                topRoom: topRoom,
                bottomRoom: bottomRoom
            )
        }

        @Test(arguments: [ScrollCorrection.Cause.cursor, .mouse, .modeSwitch])
        func blockAboveTheAnchorMovesTheViewByItsChange(cause: ScrollCorrection.Cause) {
            let result = ScrollCorrection.correction(
                cause: cause,
                blocks: [.aboveAnchor(heightBefore: 20, heightAfter: 70)],
                geometry: geometry()
            )
            #expect(result == .init(scrollDelta: 50, topRoom: 0, bottomRoom: 0))
        }

        @Test func blockAboveTheAnchorThatLosesHeightMovesTheViewUp() {
            let result = ScrollCorrection.correction(
                cause: .cursor,
                blocks: [.aboveAnchor(heightBefore: 90, heightAfter: 25)],
                geometry: geometry()
            )
            #expect(result.scrollDelta == -65)
        }

        @Test func blockBelowTheAnchorLeavesTheViewAlone() {
            let result = ScrollCorrection.correction(
                cause: .mouse,
                blocks: [.belowAnchor],
                geometry: geometry()
            )
            #expect(result == .init(scrollDelta: 0, topRoom: 0, bottomRoom: 0))
        }

        @Test func cursorGoingIntoATableKeepsTheRowItCameFrom() {
            let result = ScrollCorrection.correction(
                cause: .cursor,
                blocks: [.containingAnchor(anchorTopBefore: 60, anchorTopAfter: 24)],
                geometry: geometry()
            )
            #expect(result.scrollDelta == -36)
        }

        @Test func severalBlocksAddTheirShifts() {
            let result = ScrollCorrection.correction(
                cause: .cursor,
                blocks: [
                    .aboveAnchor(heightBefore: 20, heightAfter: 70),
                    .aboveAnchor(heightBefore: 60, heightAfter: 20),
                    .belowAnchor,
                ],
                geometry: geometry()
            )
            #expect(result.scrollDelta == 10)
        }

        @Test func editNeverCorrects() {
            let result = ScrollCorrection.correction(
                cause: .edit,
                blocks: [.aboveAnchor(heightBefore: 20, heightAfter: 120)],
                geometry: geometry(bottomRoom: 10)
            )
            #expect(result == .init(scrollDelta: 0, topRoom: 0, bottomRoom: 10))
        }

        @Test func bottomOfTheNoteGetsRoomForTheGrowth() {
            // The note ends at the bottom of the view; the block above gains 45
            let result = ScrollCorrection.correction(
                cause: .cursor,
                blocks: [.aboveAnchor(heightBefore: 20, heightAfter: 65)],
                geometry: geometry(offset: 1600, contentHeight: 2000)
            )
            #expect(result == .init(scrollDelta: 45, topRoom: 0, bottomRoom: 45))
        }

        @Test func topOfTheNoteGetsRoomForTheShrinkage() {
            let result = ScrollCorrection.correction(
                cause: .mouse,
                blocks: [.aboveAnchor(heightBefore: 80, heightAfter: 30)],
                geometry: geometry(offset: 0)
            )
            #expect(result == .init(scrollDelta: -50, topRoom: 50, bottomRoom: 0))
        }

        @Test func roomAlreadyThereIsUsedBeforeMoreIsAdded() {
            let result = ScrollCorrection.correction(
                cause: .cursor,
                blocks: [.aboveAnchor(heightBefore: 20, heightAfter: 65)],
                geometry: geometry(offset: 1600, contentHeight: 2000, bottomRoom: 30)
            )
            #expect(result.bottomRoom == 45)
        }

        @Test func shrinkingContentThatLeavesTheOffsetPastTheEndKeepsItWithRoom() {
            // The block below the anchor closes; the note gets 40 shorter while the view sits at its end
            let result = ScrollCorrection.correction(
                cause: .mouse,
                blocks: [.belowAnchor],
                geometry: geometry(offset: 1600, contentHeight: 1960)
            )
            #expect(result == .init(scrollDelta: 0, topRoom: 0, bottomRoom: 40))
        }

        @Test func roomIsGivenBackAsTheViewScrollsAwayFromTheEdge() {
            let held = geometry(offset: 1645, contentHeight: 2000, bottomRoom: 45)
            let kept = ScrollCorrection.roomKept(atOffset: 1620, geometry: held)
            #expect(kept.top == 0)
            #expect(kept.bottom == 20)
            #expect(ScrollCorrection.roomKept(atOffset: 1500, geometry: held).bottom == 0)
        }

        @Test func roomIsKeptWhileTheViewStaysInTheBand() {
            let held = geometry(offset: 1645, contentHeight: 2000, bottomRoom: 45)
            #expect(ScrollCorrection.roomKept(atOffset: 1645, geometry: held).bottom == 45)
        }

        @Test func topRoomIsGivenBackAfterScrollingDown() {
            let held = geometry(offset: -50, topRoom: 50)
            #expect(ScrollCorrection.roomKept(atOffset: -10, geometry: held).top == 10)
            #expect(ScrollCorrection.roomKept(atOffset: 20, geometry: held).top == 0)
        }

        @Test func modeSwitchKeepsTheFirstVisibleLine() {
            let result = ScrollCorrection.correction(
                cause: .modeSwitch,
                blocks: [.containingAnchor(anchorTopBefore: 800, anchorTopAfter: 830)],
                geometry: geometry()
            )
            #expect(result.scrollDelta == 30)
        }

        @Test func causeConvertsFromRevealCause() {
            #expect(ScrollCorrection.Cause(.edit) == .edit)
            #expect(ScrollCorrection.Cause(.cursor) == .cursor)
            #expect(ScrollCorrection.Cause(.mouse) == .mouse)
        }
    }
#endif
