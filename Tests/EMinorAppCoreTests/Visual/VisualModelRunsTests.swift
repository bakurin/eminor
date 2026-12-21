#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualModelRunsTests {
        private func kinds(at offset: Int, in runs: [StyleRun]) -> SpanKinds? {
            runs.first { NSLocationInRange(offset, $0.range) }?.kinds
        }

        @Test func withoutEditsTheRunsAreTheParsesRuns() {
            let edited = EditedText("plain **bold** tail\n")

            #expect(edited.model.shiftedRuns() == edited.model.styling?.runs)
        }

        @Test func aModelWithoutAParseHasNoRuns() {
            #expect(VisualModel().shiftedRuns().isEmpty)
        }

        @Test func anElementUntouchedByLaterEditsKeepsItsStyleAndItsHiddenMarkersFromTheSameOlderParse() {
            var edited = EditedText("plain\n")
            edited.insert("**bold**", at: 5)
            edited.insert("!", at: 14)
            let landed = edited.land(generation: 1)

            #expect(landed)
            let runs = edited.model.shiftedRuns()

            #expect(kinds(at: 7, in: runs)?.contains(.strong) == true)
            #expect(kinds(at: 0, in: runs) == [])
            #expect(edited.model.state(at: 5) == .hidden)
            #expect(edited.model.state(at: 11) == .hidden)
            #expect(kinds(at: 14, in: runs) == nil)
        }

        @Test func runsLeaveOutTheTextAnEditInserted() {
            var edited = EditedText("plain **bold** tail\n")
            edited.insert("ZZ", at: 0)

            let runs = edited.model.shiftedRuns()

            #expect(kinds(at: 0, in: runs) == nil)
            #expect(kinds(at: 1, in: runs) == nil)
            #expect(kinds(at: 2, in: runs) == [])
            #expect(runs.first?.range == NSRange(location: 2, length: 6))
            #expect(kinds(at: 11, in: runs)?.contains(.strong) == true)
            #expect(runs.last.map { NSMaxRange($0.range) } == edited.length)
        }

        @Test func anInsertionInsideARunSplitsIt() {
            var edited = EditedText("a **bold** b\n")
            edited.insert("Z", at: 6)

            let runs = edited.model.shiftedRuns()

            #expect(kinds(at: 5, in: runs)?.contains(.strong) == true)
            #expect(kinds(at: 6, in: runs) == nil)
            #expect(kinds(at: 7, in: runs)?.contains(.strong) == true)
        }

        @Test func aDeletionDropsTheDeletedTextAndMovesTheRest() {
            var edited = EditedText("a **bold** b\n")
            edited.delete(NSRange(location: 4, length: 2))

            let runs = edited.model.shiftedRuns()

            #expect(runs.reduce(0) { $0 + $1.range.length } == edited.length)
            #expect(kinds(at: 5, in: runs)?.contains(.strong) == true)
            #expect(kinds(at: 9, in: runs) == [])
            #expect(runs.last.map { NSMaxRange($0.range) } == edited.length)
        }

        @Test func runsAreSortedAndDoNotOverlap() {
            var edited = EditedText("# head\n\n**a** *b* [c](d)\n\n- x\n- y\n")
            edited.insert("1", at: 3)
            edited.delete(NSRange(location: 10, length: 3))
            edited.insert("22", at: 20)

            let runs = edited.model.shiftedRuns()

            var position = 0
            for run in runs {
                #expect(run.range.location >= position)
                #expect(run.range.length > 0)
                position = NSMaxRange(run.range)
            }
            #expect(position <= edited.length)
        }
    }
#endif
