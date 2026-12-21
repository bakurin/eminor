#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualModelPropertyTests {
        private static let seeds: [UInt64] = Array(0..<150)

        // What the seeds together exercised, so a generator that stops producing interesting cases fails the test
        // instead of letting it pass without checking anything
        private struct Coverage {
            var landed = 0
            var rejected = 0
            var changedStates = 0
            var withTables = 0
            var nonEmptyRedraws = 0
            var revealedIdentities = 0
            var hiddenCharacters = 0
        }

        private func apply(_ edit: RandomNote.Edit, to edited: inout EditedText) {
            switch edit {
            case let .insert(text, offset):
                edited.insert(text, at: offset)
            case let .delete(range):
                edited.delete(range)
            }
        }

        private func someIdentities(of model: VisualModel, generator: inout SeededGenerator) -> Set<VisualID> {
            guard let visual = model.styling?.visual else {
                return []
            }
            var all: [VisualID] = visual.elements.map(\.id) + visual.blocks.map(\.id)
            all.shuffle(using: &generator)
            return Set(all.prefix(Int.random(in: 0...3, using: &generator)))
        }

        @Test(arguments: RandomNote.Style.allCases)
        private func everyCharacterWhoseDisplayChangedIsInsideTheRedrawRanges(style: RandomNote.Style) {
            var coverage = Coverage()
            for seed in Self.seeds {
                var generator = SeededGenerator(seed: seed &+ 1_000)
                var edited = EditedText(RandomNote.body(seed: seed, style: style))
                if edited.model.styling?.visual.tables.isEmpty == false {
                    coverage.withTables += 1
                }

                for round in 0..<3 {
                    for _ in 0..<Int.random(in: 1...4, using: &generator) {
                        apply(RandomNote.edit(in: edited.length, style: style, generator: &generator), to: &edited)
                    }
                    let before = edited.model
                    let landing = Int.random(in: max(before.generation - 2, 0)...before.generation, using: &generator)
                    if edited.land(generation: landing) {
                        coverage.landed += 1
                    } else {
                        coverage.rejected += 1
                    }
                    let previousRevealed = someIdentities(of: before, generator: &generator)
                    let revealed = someIdentities(of: edited.model, generator: &generator)
                    coverage.revealedIdentities += revealed.count

                    let ranges = edited.model.redrawRanges(
                        from: before,
                        previousRevealed: previousRevealed,
                        revealed: revealed
                    )
                    coverage.nonEmptyRedraws += ranges.isEmpty ? 0 : 1

                    for offset in 0..<edited.length {
                        let was = before.state(at: offset, revealed: previousRevealed)
                        let now = edited.model.state(at: offset, revealed: revealed)
                        if was != now {
                            coverage.changedStates += 1
                            #expect(
                                ranges.contains { NSLocationInRange(offset, $0) },
                                "\(style) seed \(seed) round \(round): offset \(offset) went from \(was) to \(now)"
                            )
                        }
                    }
                }
            }
            #expect(coverage.landed > 100, "\(coverage)")
            #expect(coverage.rejected > 0, "\(coverage)")
            #expect(coverage.changedStates > 1_000, "\(coverage)")
            #expect(coverage.withTables > 20, "\(coverage)")
            #expect(coverage.nonEmptyRedraws > 100, "\(coverage)")
            #expect(coverage.revealedIdentities > 100, "\(coverage)")
        }

        @Test(arguments: RandomNote.Style.allCases)
        private func aRevealChangeCoversEveryCharacterItChanges(style: RandomNote.Style) {
            var coverage = Coverage()
            for seed in Self.seeds {
                var generator = SeededGenerator(seed: seed &+ 2_000)
                var edited = EditedText(RandomNote.body(seed: seed, style: style))
                for _ in 0..<Int.random(in: 0...3, using: &generator) {
                    apply(RandomNote.edit(in: edited.length, style: style, generator: &generator), to: &edited)
                }
                if Bool.random(using: &generator) {
                    edited.land()
                }
                let first = someIdentities(of: edited.model, generator: &generator)
                let second = someIdentities(of: edited.model, generator: &generator)

                let ranges = edited.model.redrawRanges(from: edited.model, previousRevealed: first, revealed: second)
                coverage.nonEmptyRedraws += ranges.isEmpty ? 0 : 1

                for offset in 0..<edited.length
                where edited.model.state(at: offset, revealed: first)
                    != edited.model.state(at: offset, revealed: second)
                {
                    coverage.changedStates += 1
                    #expect(
                        ranges.contains { NSLocationInRange(offset, $0) },
                        "\(style) seed \(seed): offset \(offset)"
                    )
                }
            }
            #expect(coverage.changedStates > 200, "\(coverage)")
            #expect(coverage.nonEmptyRedraws > 50, "\(coverage)")
        }

        @Test(arguments: RandomNote.Style.allCases)
        private func afterLettersAreTypedTheShiftedModelHidesWhatAFreshParseHidesOutsideTheEdits(
            style: RandomNote.Style
        ) {
            var coverage = Coverage()
            for seed in Self.seeds {
                var generator = SeededGenerator(seed: seed &+ 3_000)
                var edited = EditedText(RandomNote.body(seed: seed, style: style))
                for _ in 0..<Int.random(in: 1...4, using: &generator) {
                    let units = Array(edited.text.utf16)
                    // A tag or an HTML block start changes what the lines after it are, so typing in one is no local
                    // edit
                    let candidates = (1..<max(units.count, 1)).filter { offset in
                        let lineStart = units[..<offset].lastIndex(of: 10).map { $0 + 1 } ?? 0
                        return RandomNote.isLetter(units[offset - 1]) && RandomNote.isLetter(units[offset])
                            && units[lineStart] != 60
                    }
                    guard let offset = candidates.randomElement(using: &generator) else {
                        break
                    }
                    edited.insert("q", at: offset)
                }
                let fresh = MarkdownStyler().style(edited.text).display

                for offset in 0..<edited.length {
                    let state = edited.model.state(at: offset)
                    if state != .shown {
                        coverage.hiddenCharacters += 1
                    }
                    // An edit inside a segment shows all of it until the next parse, so only an untouched segment
                    // is compared both ways
                    let isUntouched =
                        edited.model.changes.baseOffset(forCurrent: offset).flatMap { baseOffset in
                            edited.model.base.flatMap { base in
                                base.styling.display.segmentIndex(containing: baseOffset).map {
                                    !edited.model.changes.touches(base: base.styling.display.segments[$0].range)
                                }
                            }
                        } ?? false
                    if state != .shown || isUntouched {
                        #expect(
                            state == fresh.state(at: offset),
                            "\(style) seed \(seed): offset \(offset) \(state) vs \(fresh.state(at: offset)) in \(edited.text.debugDescription)"
                        )
                    }
                }
            }
            #expect(coverage.hiddenCharacters > 1_000, "\(coverage)")
        }

        @Test(arguments: RandomNote.Style.allCases)
        private func theModelAfterTheParseOfTheCurrentTextEqualsAFreshOne(style: RandomNote.Style) {
            for seed in Self.seeds {
                var generator = SeededGenerator(seed: seed &+ 4_000)
                var edited = EditedText(RandomNote.body(seed: seed, style: style))
                for _ in 0..<Int.random(in: 1...5, using: &generator) {
                    apply(RandomNote.edit(in: edited.length, style: style, generator: &generator), to: &edited)
                    if Bool.random(using: &generator) {
                        edited.land(
                            generation: Int.random(
                                in: max(edited.model.generation - 2, 0)...edited.model.generation,
                                using: &generator
                            )
                        )
                    }
                }

                edited.land()

                let fresh = MarkdownStyler().style(edited.text)
                #expect(edited.model.isCurrent, "\(style) seed \(seed)")
                #expect(edited.model.styling == fresh, "\(style) seed \(seed)")
                #expect(edited.model.shiftedRuns() == fresh.runs, "\(style) seed \(seed)")
                for offset in 0..<edited.length {
                    #expect(
                        edited.model.state(at: offset) == fresh.display.state(at: offset),
                        "\(style) seed \(seed): offset \(offset)"
                    )
                }
            }
        }
    }
#endif
