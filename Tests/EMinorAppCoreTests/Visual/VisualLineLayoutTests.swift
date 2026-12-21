#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualLineLayoutTests {
        private func lines(of text: String) -> [NSRange] {
            var result: [NSRange] = []
            let native = text as NSString
            var position = 0
            while position < native.length {
                let range = native.lineRange(for: NSRange(location: position, length: 0))
                result.append(range)
                position = NSMaxRange(range)
            }
            return result
        }

        private func layouts(of edited: EditedText, revealed: Set<VisualID> = []) -> [VisualLineLayout] {
            let all = lines(of: edited.text)
            return all.indices.map { index in
                edited.model.lineLayout(
                    for: all[index],
                    previousLine: index > 0 ? all[index - 1] : nil,
                    nextLine: index + 1 < all.count ? all[index + 1] : nil,
                    revealed: revealed
                )
            }
        }

        @Test func quoteLinesCarryTheirDepthAndShareBarsWithQuoteNeighbours() {
            let result = layouts(of: EditedText("> a\n> > b\n\nplain\n"))

            #expect(result[0].quote == .init(depth: 1, sharedAbove: 0, sharedBelow: 1))
            #expect(result[1].quote == .init(depth: 2, sharedAbove: 1, sharedBelow: 0))
            #expect(result[2] == .plain)
            #expect(result[3] == .plain)
        }

        @Test func aQuoteLineWithOnlyMarkersLeavesAGapInTheBar() {
            let result = layouts(of: EditedText("> a\n>\n> c\n"))

            #expect(result[1].quote == nil)
            #expect(result[0].quote == .init(depth: 1, sharedAbove: 0, sharedBelow: 0))
            #expect(result[2].quote == .init(depth: 1, sharedAbove: 0, sharedBelow: 0))
        }

        @Test func aRevealedQuoteLineHasNoBar() {
            let edited = EditedText("> a\n> b\n")
            let owner = edited.model.styling?.visual.elements.first?.id

            let result = layouts(of: edited, revealed: owner.map { [$0] } ?? [])

            #expect(result[0].quote == nil)
            #expect(result[1].quote == .init(depth: 1, sharedAbove: 0, sharedBelow: 0))
        }

        @Test func aLazyContinuationLineBelongsToTheQuoteAbove() {
            let result = layouts(of: EditedText("> a\nb\n"))

            #expect(result[1].quote?.depth == 1)
        }

        @Test(arguments: [
            ("- item\n", 2),
            ("  - item\n", 4),
            ("1. item\n", 3),
            ("- [ ] task\n", 6),
            ("> - item\n", 4),
        ])
        func anItemLineReportsWhereItsTextStarts(text: String, expected: Int) {
            #expect(layouts(of: EditedText(text))[0].itemTextStart == expected)
        }

        @Test func aThematicBreakLineIsMarked() {
            let result = layouts(of: EditedText("a\n\n---\n\nb\n"))

            #expect(result[2].isThematicBreak)
            #expect(!result[0].isThematicBreak)
        }

        @Test func aRevealedThematicBreakIsNotDrawn() {
            let edited = EditedText("a\n\n---\n\nb\n")
            let owner = edited.model.styling?.visual.elements.first { $0.kind == .thematicBreak }?.id

            #expect(layouts(of: edited, revealed: owner.map { [$0] } ?? [])[2].isThematicBreak == false)
        }

        @Test func theTextStartMovesWithAnEditBeforeTheItem() {
            var edited = EditedText("a\n- item\n")
            edited.insert("zz", at: 0)

            let all = lines(of: edited.text)

            #expect(edited.model.lineLayout(for: all[1]).itemTextStart == 6)
        }

        @Test func theTextStartStaysKnownWhileTypingInsideTheText() {
            var edited = EditedText("- item\n")
            edited.insert("x", at: 4)

            #expect(edited.model.lineLayout(for: lines(of: edited.text)[0]).itemTextStart == 2)
        }

        @Test func theTextStartIsUnknownWhenAnEditIsAtItsStart() {
            var edited = EditedText("- item\n")
            edited.insert("x", at: 2)

            #expect(edited.model.lineLayout(for: lines(of: edited.text)[0]).itemTextStart == nil)
        }

        @Test func aQuoteMarkerAnEditCutIntoGivesNoBar() {
            var edited = EditedText("> > a\n")
            edited.delete(NSRange(location: 1, length: 1))

            #expect(edited.model.lineLayout(for: lines(of: edited.text)[0]).quote == nil)
        }

        @Test func typingAfterTheMarkersKeepsTheBar() {
            var edited = EditedText("> a\n")
            edited.insert("x", at: 2)

            #expect(edited.model.lineLayout(for: lines(of: edited.text)[0]).quote?.depth == 1)
        }

        @Test func aModelWithoutAParseLaysOutNothing() {
            #expect(VisualModel().lineLayout(for: NSRange(location: 0, length: 4)) == .plain)
        }

        @Test func linksInARangeComeInTheTextNow() {
            var edited = EditedText("a\n[x](https://example.com)\n")
            edited.insert("zz", at: 0)

            let links = edited.model.links(in: NSRange(location: 4, length: 24))

            #expect(links == [LinkSpan(range: NSRange(location: 4, length: 24), destination: "https://example.com")])
        }

        @Test func linksOutsideTheRangeAreNotReturned() {
            let edited = EditedText("[x](https://a.example)\n[y](https://b.example)\n")

            let links = edited.model.links(in: NSRange(location: 23, length: 23))

            #expect(links.map(\.destination) == ["https://b.example"])
        }

        @Test func aLinkAnEditCutIntoIsLeftOut() {
            var edited = EditedText("[xy](https://example.com)\n")
            edited.insert("z", at: 2)

            #expect(edited.model.links(in: NSRange(location: 0, length: 27)).isEmpty)
        }
    }
#endif
