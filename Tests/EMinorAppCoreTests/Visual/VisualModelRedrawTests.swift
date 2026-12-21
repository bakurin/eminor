#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualModelRedrawTests {
        private func covers(_ ranges: [NSRange], _ offset: Int) -> Bool {
            ranges.contains { NSLocationInRange(offset, $0) }
        }

        @Test func aRevealDifferenceCoversTheElementThatOpensAndTheOneThatCloses() throws {
            let edited = EditedText("**a** and *b*\n")
            let visual = try #require(edited.model.styling?.visual)
            let strong = try #require(visual.elements.first { $0.kind == .strong })
            let emphasis = try #require(visual.elements.first { $0.kind == .emphasis })

            #expect(
                edited.model.redrawRanges(from: edited.model, previousRevealed: [], revealed: [strong.id]) == [
                    NSRange(location: 0, length: 5)
                ]
            )
            #expect(
                edited.model.redrawRanges(from: edited.model, previousRevealed: [strong.id], revealed: [emphasis.id])
                    == [NSRange(location: 0, length: 5), NSRange(location: 10, length: 3)]
            )
            #expect(
                edited.model.redrawRanges(from: edited.model, previousRevealed: [strong.id], revealed: [strong.id])
                    .isEmpty
            )
        }

        @Test func aRevealedBlockCoversEveryLineOfIt() throws {
            let edited = EditedText("```\ncode\nmore\n```\ntail\n")
            let block = try #require(edited.model.styling?.visual.blocks.first)

            #expect(
                edited.model.redrawRanges(from: edited.model, previousRevealed: [], revealed: [block.id])
                    == [NSRange(location: 0, length: 18)]
            )
        }

        @Test func aParseThatLandsCoversTheMarkersItHides() {
            var edited = EditedText("a\n")
            edited.insert("**b**", at: 1)
            let before = edited.model

            edited.land()

            #expect(
                edited.model.redrawRanges(from: before)
                    == [NSRange(location: 1, length: 2), NSRange(location: 4, length: 2)]
            )
        }

        @Test func aParseThatLandsCoversWhatShowedSourceBecauseAnEditTouchedIt() {
            var edited = EditedText("**b** x\n")
            edited.insert("Z", at: 5)
            let before = edited.model
            #expect(before.state(at: 3) == .shown)

            edited.land()

            #expect(edited.model.redrawRanges(from: before) == [NSRange(location: 3, length: 2)])
        }

        @Test func aParseThatChangesNothingRedrawsNothing() {
            var edited = EditedText("**b** x\n")
            edited.insert("Z", at: 7)
            let before = edited.model

            edited.land()

            #expect(edited.model.redrawRanges(from: before).isEmpty)
        }

        @Test func aTableTurnedIntoTextCoversEveryLineOfTheOldBlock() {
            let table = "| a | b |\n|---|---|\n| 1 | 2 |\n"
            var edited = EditedText(table)
            edited.insert("x", at: 0)
            let before = edited.model

            edited.land()
            let ranges = edited.model.redrawRanges(from: before)

            for offset in 1..<edited.length {
                #expect(covers(ranges, offset), "offset \(offset)")
            }
        }

        @Test func aTableChangedInItsContentCoversEveryLineOfIt() {
            let table = "para\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\ntail\n"
            var edited = EditedText(table)
            edited.insert("x", at: 24)
            let before = edited.model

            edited.land()
            let ranges = edited.model.redrawRanges(from: before)

            for offset in 6..<31 {
                #expect(covers(ranges, offset), "offset \(offset)")
            }
            #expect(!covers(ranges, 0))
            #expect(!covers(ranges, edited.length - 2))
        }

        @Test func aTableAddedAboveManyTablesRedrawsTheNewOneAndTheGridSymbolsWhoseIdentityMoved() {
            let existing = (0..<30).map { "| a\($0) | b |\n|---|---|\n| 1 | 2 |\n\n" }.joined()
            let added = "| new | c |\n|---|---|\n| 3 | 4 |\n\n"
            var edited = EditedText(existing)
            edited.insert(added, at: 0)
            let before = edited.model

            edited.land()
            let ranges = edited.model.redrawRanges(from: before)

            #expect(ranges.count == 31)
            #expect(covers(ranges, 3))
            #expect(NSMaxRange(ranges[0]) <= added.utf16.count)
            #expect(ranges.dropFirst().allSatisfy { $0.length == 1 })
        }

        @Test func aBlockOpenedByATypedFenceCoversTheLinesItSwallows() {
            var edited = EditedText("a\n\n```\ncode\n```\n")
            edited.insert("x", at: 4)
            let before = edited.model

            edited.land()
            let ranges = edited.model.redrawRanges(from: before)

            for offset in 3..<edited.length {
                #expect(covers(ranges, offset), "offset \(offset)")
            }
        }

        @Test func rangesAreSortedDisjointAndInsideTheText() {
            var edited = EditedText("**a** *b* `c` ~~d~~\n- x\n- y\n")
            edited.delete(NSRange(location: 0, length: 5))
            let before = edited.model

            edited.land()
            let ranges = edited.model.redrawRanges(from: before)

            var position = 0
            for range in ranges {
                #expect(range.location >= position)
                #expect(range.length > 0)
                position = NSMaxRange(range)
            }
            #expect(position <= edited.length)
        }
    }
#endif
