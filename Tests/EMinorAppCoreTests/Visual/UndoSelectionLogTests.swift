#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    @Suite struct UndoSelectionLogTests {
        private func caret(_ location: Int) -> NSRange {
            NSRange(location: location, length: 0)
        }

        private func type(_ log: inout UndoSelectionLog, at location: Int, count: Int = 1) {
            log.record(
                UndoSelectionLog.Edit(
                    kind: .typing,
                    selectionBefore: caret(location),
                    selectionAfter: caret(location + count),
                    changeInLength: count
                )
            )
        }

        @Test func coalescedTypingRestoresTheSelectionFromBeforeTheGroup() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            type(&log, at: 5)
            type(&log, at: 6)
            #expect(log.undone(changeInLength: -3) == caret(4))
            #expect(log.undone(changeInLength: 0) == nil)
        }

        @Test func redoRestoresTheSelectionAfterTheGroup() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            type(&log, at: 5)
            #expect(log.undone(changeInLength: -2) == caret(4))
            #expect(log.redone(changeInLength: 2) == caret(6))
            #expect(log.undone(changeInLength: -2) == caret(4))
        }

        @Test func movingTheCursorBetweenKeystrokesStartsANewGroup() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            type(&log, at: 10)
            #expect(log.undone(changeInLength: -1) == caret(10))
            #expect(log.undone(changeInLength: -1) == caret(4))
        }

        @Test func breakingCoalescingStartsANewGroup() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            log.breakCoalescing()
            type(&log, at: 5)
            #expect(log.undone(changeInLength: -1) == caret(5))
            #expect(log.undone(changeInLength: -1) == caret(4))
        }

        @Test func typingAfterDeletingStartsANewGroup() {
            var log = UndoSelectionLog()
            log.record(
                UndoSelectionLog.Edit(
                    kind: .delete,
                    selectionBefore: caret(5),
                    selectionAfter: caret(4),
                    changeInLength: -1
                )
            )
            type(&log, at: 4)
            #expect(log.undone(changeInLength: -1) == caret(4))
            #expect(log.undone(changeInLength: 1) == caret(5))
        }

        @Test func consecutiveBackspacesShareAGroup() {
            var log = UndoSelectionLog()
            log.record(
                UndoSelectionLog.Edit(
                    kind: .delete,
                    selectionBefore: caret(5),
                    selectionAfter: caret(4),
                    changeInLength: -1
                )
            )
            log.record(
                UndoSelectionLog.Edit(
                    kind: .delete,
                    selectionBefore: caret(4),
                    selectionAfter: caret(3),
                    changeInLength: -1
                )
            )
            #expect(log.undone(changeInLength: 2) == caret(5))
        }

        @Test func anEditAfterAnUndoDropsTheRedoSteps() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            log.breakCoalescing()
            type(&log, at: 5)
            #expect(log.undone(changeInLength: -1) == caret(5))
            type(&log, at: 9)
            #expect(log.redone(changeInLength: 1) == nil)
            #expect(log.undone(changeInLength: -1) == caret(9))
            #expect(log.undone(changeInLength: -1) == caret(4))
        }

        @Test func anEditNeverJoinsTheGroupThatWasJustUndone() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            type(&log, at: 5)
            #expect(log.undone(changeInLength: -2) == caret(4))
            type(&log, at: 4)
            #expect(log.undone(changeInLength: -1) == caret(4))
        }

        @Test func aRuleRewriteIsOneGroupAndNeverJoins() {
            var log = UndoSelectionLog()
            type(&log, at: 2)
            log.record(
                UndoSelectionLog.Edit(
                    kind: nil,
                    selectionBefore: NSRange(location: 3, length: 2),
                    selectionAfter: caret(3),
                    changeInLength: -2
                )
            )
            type(&log, at: 3)
            #expect(log.undone(changeInLength: -1) == caret(3))
            #expect(log.undone(changeInLength: 2) == NSRange(location: 3, length: 2))
            #expect(log.undone(changeInLength: -1) == caret(2))
        }

        @Test func aSelectionReplacedByTypingRestoresTheSelection() {
            var log = UndoSelectionLog()
            let selection = NSRange(location: 2, length: 5)
            log.record(
                UndoSelectionLog.Edit(
                    kind: .typing,
                    selectionBefore: selection,
                    selectionAfter: caret(3),
                    changeInLength: -4
                )
            )
            #expect(log.undone(changeInLength: 4) == selection)
        }

        @Test func aStepThatDoesNotMatchTheLoggedChangeIsNotTrustedAndClearsTheLog() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            log.breakCoalescing()
            type(&log, at: 5)
            #expect(log.undone(changeInLength: -7) == nil)
            #expect(log.undone(changeInLength: -1) == nil)
        }

        @Test func aRedoThatDoesNotMatchTheLoggedChangeClearsBothStacks() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            type(&log, at: 5)
            #expect(log.undone(changeInLength: -2) == caret(4))
            #expect(log.redone(changeInLength: 5) == nil)
            #expect(log.redone(changeInLength: 2) == nil)
            #expect(log.undone(changeInLength: -2) == nil)
        }

        @Test func resettingForgetsEverything() {
            var log = UndoSelectionLog()
            type(&log, at: 4)
            log.reset()
            #expect(log.undone(changeInLength: -1) == nil)
        }

        @Test func theOldestGroupsFallOffAtTheLimit() {
            var log = UndoSelectionLog(limit: 2)
            for location in [1, 3, 5] {
                type(&log, at: location)
                log.breakCoalescing()
            }
            #expect(log.undone(changeInLength: -1) == caret(5))
            #expect(log.undone(changeInLength: -1) == caret(3))
            #expect(log.undone(changeInLength: -1) == nil)
        }
    }
#endif
