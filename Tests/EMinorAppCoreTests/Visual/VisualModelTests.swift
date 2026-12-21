#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualModelTests {
        private static let bold = "**bold** text\n"

        private func styling(_ text: String) -> MarkdownStyling {
            MarkdownStyler().style(text)
        }

        @Test func aModelAnswersForTheTextItWasBuiltFrom() {
            let edited = EditedText(Self.bold)

            #expect(edited.model.isCurrent)
            #expect(edited.model.length == 14)
            #expect(edited.model.state(at: 0) == .hidden)
            #expect(edited.model.state(at: 1) == .hidden)
            #expect(edited.model.state(at: 2) == .shown)
            #expect(edited.model.state(at: 6) == .hidden)
            #expect(edited.model.state(at: 8) == .shown)
            #expect(edited.model.state(at: 100) == .shown)
        }

        @Test func aModelWithoutAParseShowsEverything() {
            let model = VisualModel()

            #expect(model.state(at: 0) == .shown)
            #expect(model.styling == nil)
            #expect(model.length == nil)
            #expect(!model.isCurrent)
        }

        private struct EditCase: Sendable {
            let name: String
            let offset: Int
            // the states at the first and the last character of each marker after the edit
            let opening: CharacterState
            let closing: CharacterState
        }

        // "**bold** text": markers at 0..<2 and 6..<8; one character is inserted at `offset`
        private static let editCases: [EditCase] = [
            EditCase(name: "before the opening marker", offset: 0, opening: .shown, closing: .hidden),
            EditCase(name: "inside the opening marker", offset: 1, opening: .shown, closing: .hidden),
            EditCase(name: "after the opening marker", offset: 2, opening: .shown, closing: .hidden),
            EditCase(name: "inside the text", offset: 4, opening: .hidden, closing: .hidden),
            EditCase(name: "before the closing marker", offset: 6, opening: .hidden, closing: .shown),
            EditCase(name: "after the closing marker", offset: 8, opening: .hidden, closing: .shown),
            EditCase(name: "further on", offset: 10, opening: .hidden, closing: .hidden),
        ]

        @Test(arguments: editCases)
        private func anEditShiftsWhatItLeavesAndShowsWhatItTouches(_ testCase: EditCase) {
            var edited = EditedText(Self.bold)

            edited.insert("Z", at: testCase.offset)

            #expect(edited.model.generation == 1)
            #expect(!edited.model.isCurrent)
            #expect(edited.model.length == 15)
            let shift = testCase.offset <= 0 ? 1 : 0
            let closingStart = testCase.offset <= 6 ? 7 : 6
            #expect(edited.model.state(at: shift) == testCase.opening)
            #expect(edited.model.state(at: shift + 1) == testCase.opening)
            #expect(edited.model.state(at: closingStart) == testCase.closing)
            #expect(edited.model.state(at: closingStart + 1) == testCase.closing)
            #expect(edited.model.state(at: testCase.offset) == .shown)
        }

        @Test func aRevealedIdentityShowsItsMarkers() throws {
            let edited = EditedText(Self.bold)
            let strong = try #require(edited.model.styling?.visual.elements.first { $0.kind == .strong })

            #expect(edited.model.state(at: 0, revealed: [strong.id]) == .shown)
            #expect(edited.model.state(at: 7, revealed: [strong.id]) == .shown)
        }

        @Test func aParseForAnOlderGenerationIsAcceptedAndLaterEditsAreReplayedOnIt() {
            var edited = EditedText("a\n")
            edited.insert("**bold**", at: 1)
            edited.insert("!", at: 10)
            #expect(edited.model.state(at: 1) == .shown)

            let accepted = edited.land(generation: 1)
            #expect(accepted)

            #expect(edited.model.generation == 2)
            #expect(!edited.model.isCurrent)
            #expect(edited.model.state(at: 1) == .hidden)
            #expect(edited.model.state(at: 7) == .hidden)
            #expect(edited.model.state(at: 10) == .shown)
            #expect(edited.model.length == 11)
        }

        @Test func aParseForTheCurrentGenerationMakesTheModelCurrent() {
            var edited = EditedText("a\n")
            edited.insert("**bold**", at: 1)

            let accepted = edited.land()
            #expect(accepted)

            #expect(edited.model.isCurrent)
            #expect(edited.model.styling == MarkdownStyler().style(edited.text))
        }

        @Test func aParseForAGenerationTheTextHasNotReachedIsRejected() {
            var edited = EditedText("a\n")

            let accepted = edited.model.accept(styling("b\n"), generation: 1)
            #expect(!accepted)
        }

        @Test func aDeclaredReplacementLeavesTheInstalledModelCurrentAndLogsNothing() {
            var edited = EditedText(Self.bold)
            let next = "# title\n"

            edited.model.install(styling(next), forGeneration: 1)
            #expect(edited.model.state(at: 0) == .hidden)
            edited.model.beginReplacement()
            edited.model.textDidChange(
                editedRange: NSRange(location: 0, length: next.utf16.count),
                changeInLength: next.utf16.count - Self.bold.utf16.count,
                newLength: next.utf16.count
            )
            edited.model.endReplacement()

            #expect(edited.model.generation == 1)
            #expect(edited.model.isCurrent)
            #expect(edited.model.length == 8)
            #expect(edited.model.styling == styling(next))
            #expect(edited.model.state(at: 0) == .hidden)
            #expect(edited.model.state(at: 1) == .hidden)
            #expect(edited.model.state(at: 2) == .shown)
        }

        @Test func anUndeclaredWholeTextReplacementDropsTheModel() {
            var edited = EditedText(Self.bold)
            let next = "other\n"

            edited.model.textDidChange(
                editedRange: NSRange(location: 0, length: next.utf16.count),
                changeInLength: next.utf16.count - Self.bold.utf16.count,
                newLength: next.utf16.count
            )

            #expect(edited.model.styling == nil)
            #expect(edited.model.state(at: 0) == .shown)
            #expect(edited.model.state(at: 1) == .shown)
            #expect(edited.model.markerPairs(near: NSRange(location: 0, length: 5)).isEmpty)
        }

        @Test func aReplacementThatNoModelWasInstalledForDropsTheModel() {
            var edited = EditedText(Self.bold)

            edited.model.beginReplacement()
            edited.model.textDidChange(editedRange: NSRange(location: 0, length: 3), changeInLength: -11, newLength: 3)
            edited.model.endReplacement()

            #expect(edited.model.styling == nil)
        }

        @Test func theParseOfThePreviousNoteIsRejectedAfterASwitch() {
            var edited = EditedText(Self.bold)
            let next = "# title\n"
            edited.model.install(styling(next), forGeneration: 1)
            edited.model.beginReplacement()
            edited.model.textDidChange(editedRange: NSRange(location: 0, length: 8), changeInLength: -6, newLength: 8)
            edited.model.endReplacement()

            let accepted = edited.model.accept(styling(Self.bold), generation: 0)
            #expect(!accepted)
            let accepted2 = edited.model.accept(styling(next), generation: 1)
            #expect(accepted2)
            #expect(edited.model.styling == styling(next))
        }

        @Test func theParseOfThePreviousNoteIsRejectedAfterAnUndeclaredReplacement() {
            var edited = EditedText(Self.bold)
            edited.model.textDidChange(editedRange: NSRange(location: 0, length: 6), changeInLength: -8, newLength: 6)

            let accepted = edited.model.accept(styling(Self.bold), generation: 0)
            #expect(!accepted)
            let accepted2 = edited.model.accept(styling("other\n"), generation: 1)
            #expect(accepted2)
            #expect(edited.model.styling == styling("other\n"))
        }

        @Test func aSynchronousStylingRejectsTheParsesItOvertook() {
            var edited = EditedText("a\n")
            edited.insert("x", at: 1)
            edited.insert("y", at: 2)
            let fresh = styling(edited.text)

            edited.model.install(fresh, forGeneration: 2)

            #expect(edited.model.isCurrent)
            let accepted = edited.model.accept(styling("ax\n"), generation: 1)
            #expect(!accepted)
            let accepted2 = edited.model.accept(fresh, generation: 2)
            #expect(accepted2)
        }

        @Test func aStylingForAnOlderGenerationThanTheTextIsNotInstalled() {
            var edited = EditedText("a\n")
            edited.insert("x", at: 1)

            edited.model.install(styling("zzz\n"), forGeneration: 0)

            #expect(edited.model.styling == styling("a\n"))
        }

        @Test func anOlderParseThanTheModelIsRejected() {
            var edited = EditedText("a\n")
            edited.insert("x", at: 1)
            edited.insert("y", at: 2)
            let accepted = edited.land(generation: 2)
            #expect(accepted)

            let accepted2 = edited.land(generation: 1)
            #expect(!accepted2)
        }

        @Test func markerPairsAreShiftedAndKnowWhetherTheyAreHidden() throws {
            var edited = EditedText("**bold** and *it*\n")
            let strong = try #require(edited.model.styling?.visual.elements.first { $0.kind == .strong })

            #expect(
                edited.model.markerPairs(near: NSRange(location: 3, length: 2))
                    == [
                        MarkerPair(
                            opening: NSRange(location: 0, length: 2),
                            closing: NSRange(location: 6, length: 2),
                            isHidden: true
                        )
                    ]
            )
            #expect(
                edited.model.markerPairs(near: NSRange(location: 3, length: 2), revealed: [strong.id])
                    == [
                        MarkerPair(
                            opening: NSRange(location: 0, length: 2),
                            closing: NSRange(location: 6, length: 2),
                            isHidden: false
                        )
                    ]
            )

            edited.insert("ZZ", at: 4)

            #expect(
                edited.model.markerPairs(near: NSRange(location: 3, length: 4))
                    == [
                        MarkerPair(
                            opening: NSRange(location: 0, length: 2),
                            closing: NSRange(location: 8, length: 2),
                            isHidden: true
                        )
                    ]
            )
        }

        @Test func markerPairsAreFoundForEveryElementAroundTheEdit() {
            let edited = EditedText("***both*** x\n")

            let pairs = edited.model.markerPairs(near: NSRange(location: 4, length: 2))

            #expect(pairs.count == 2)
            #expect(pairs.allSatisfy { $0.isHidden })
            #expect(Set(pairs.map(\.opening.length)).count >= 1)
        }

        @Test func aPairWhoseMarkerAnEditCutIntoIsLeftOutAndATouchedOneIsNotHidden() {
            var edited = EditedText("**bold** text\n")
            edited.insert("Z", at: 8)

            let pairs = edited.model.markerPairs(near: NSRange(location: 3, length: 2))

            #expect(
                pairs == [
                    MarkerPair(
                        opening: NSRange(location: 0, length: 2),
                        closing: NSRange(location: 6, length: 2),
                        isHidden: false
                    )
                ]
            )

            edited.delete(NSRange(location: 6, length: 1))

            #expect(edited.model.markerPairs(near: NSRange(location: 3, length: 2)).isEmpty)
        }

        @Test func markerPairsOfElementsFarFromTheRangeAreNotReturned() {
            let edited = EditedText("*a* and **b** and `c`\n")

            #expect(
                edited.model.markerPairs(near: NSRange(location: 10, length: 1)).map(\.opening) == [
                    NSRange(location: 8, length: 2)
                ]
            )
        }

        @Test func theModelsMarkupIsReturnedWhenNoEditComesBeforeWhatTheRangeTouches() {
            var edited = EditedText("aaa\n\nbbb **b** ccc\n")
            let markup = edited.model.styling?.visual

            #expect(edited.model.markupMatchingText(for: NSRange(location: 0, length: 3)) == markup)

            edited.insert("x", at: 18)

            #expect(edited.model.markupMatchingText(for: NSRange(location: 0, length: 3)) == markup)
            #expect(edited.model.markupMatchingText(for: NSRange(location: 5, length: 3)) == markup)
        }

        @Test func aSynchronousStylingIsAskedForWhenAnEditTouchesTheRangeOrComesBeforeIt() {
            var edited = EditedText("aaa\n\nbbb **b** ccc\n")
            edited.insert("x", at: 12)

            #expect(edited.model.markupMatchingText(for: NSRange(location: 9, length: 3)) == nil)
            #expect(edited.model.markupMatchingText(for: NSRange(location: 5, length: 3)) != nil)
            #expect(edited.model.markupMatchingText(for: NSRange(location: 15, length: 3)) == nil)
        }

        @Test func aModelWithoutAParseHasNoMarkup() {
            #expect(VisualModel().markupMatchingText(for: NSRange(location: 0, length: 1)) == nil)
        }

        @Test func aWholeTableIsTouchedWhenAnyOfItsRowsIsCopied() {
            var edited = EditedText("| a | b |\n|---|---|\n| 1 | 2 |\n\ntail\n")
            edited.insert("x", at: 33)

            #expect(edited.model.markupMatchingText(for: NSRange(location: 0, length: 3)) != nil)

            var inside = EditedText("| a | b |\n|---|---|\n| 1 | 2 |\n\ntail\n")
            inside.insert("x", at: 24)

            #expect(inside.model.markupMatchingText(for: NSRange(location: 0, length: 3)) == nil)
        }
    }
#endif
