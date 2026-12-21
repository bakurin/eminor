#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualModelUndoTests {
        private static let table = "| a | b |\n|---|---|\n| 1 | 2 |\n"

        private func expectFresh(_ edited: EditedText) {
            let fresh = MarkdownStyler().style(edited.text)
            #expect(edited.model.isCurrent)
            #expect(edited.model.styling == fresh)
            #expect(edited.model.styling?.visual == fresh.visual)
            #expect(edited.model.styling?.display == fresh.display)
            for offset in 0..<edited.length {
                #expect(edited.model.state(at: offset) == fresh.display.state(at: offset), "offset \(offset)")
            }
        }

        @Test func afterUndoOfACharacterTypedAgainstATableAndTheNextParseTheModelEqualsAFreshOne() {
            var edited = EditedText(Self.table)

            edited.insert("x", at: 0)
            edited.land()
            edited.delete(NSRange(location: 0, length: 1))
            edited.land()

            #expect(edited.text == Self.table)
            expectFresh(edited)
        }

        @Test func theParseOfTheTypedTextLandingAfterTheUndoChangesNothingOnceTheNextParseLands() {
            var edited = EditedText(Self.table)

            edited.insert("x", at: 0)
            edited.delete(NSRange(location: 0, length: 1))
            edited.land(generation: 1)
            #expect(!edited.model.isCurrent)
            edited.land(generation: 2)

            expectFresh(edited)
        }

        @Test func redrawAfterTheUndoCoversTheTableThatCameBack() {
            var edited = EditedText(Self.table)
            edited.insert("x", at: 0)
            edited.land()
            edited.delete(NSRange(location: 0, length: 1))
            let before = edited.model

            edited.land()
            let ranges = edited.model.redrawRanges(from: before)

            for offset in 0..<edited.length {
                #expect(ranges.contains { NSLocationInRange(offset, $0) }, "offset \(offset)")
            }
        }

        struct Structural: Sendable, CustomTestStringConvertible {
            let body: String
            let range: NSRange
            let replacement: String

            var testDescription: String { "\(body.debugDescription) \(range) -> \(replacement.debugDescription)" }
        }

        static let structural = [
            Structural(
                body: "para\n\n| a |\n|---|\n| 1 |\n",
                range: NSRange(location: 5, length: 1),
                replacement: ""
            ),
            Structural(
                body: "text\n\n```\ncode\n```\nafter\n",
                range: NSRange(location: 15, length: 4),
                replacement: ""
            ),
            Structural(
                body: "```\ncode\nmore\n",
                range: NSRange(location: 14, length: 0),
                replacement: "```\n"
            ),
            Structural(
                body: "| a |\n|---|\n| 1 |\n\ntext\n",
                range: NSRange(location: 6, length: 6),
                replacement: ""
            ),
            Structural(
                body: "a\r\n\r\n| \u{1F600} |\r\n|---|\r\n| 1 |\r\n",
                range: NSRange(location: 3, length: 2),
                replacement: ""
            ),
        ]

        @Test(arguments: structural)
        func aStructuralEditLandsOnAFreshModelWithEveryChangedCharacterRedrawn(_ example: Structural) {
            var edited = EditedText(example.body)
            let before = edited.model

            edited.replace(example.range, with: example.replacement)
            edited.land()
            let ranges = edited.model.redrawRanges(from: before)

            expectFresh(edited)
            let previousLength = before.length ?? 0
            for offset in 0..<edited.length {
                let wasOffset =
                    offset < example.range.location
                    ? offset
                    : offset - example.replacement.utf16.count
                        + example.range.length
                let was: CharacterState = wasOffset < previousLength ? before.state(at: wasOffset) : .shown
                if was != edited.model.state(at: offset) {
                    #expect(ranges.contains { NSLocationInRange(offset, $0) }, "offset \(offset)")
                }
            }

            edited.replace(
                NSRange(location: example.range.location, length: example.replacement.utf16.count),
                with: ""
            )
            edited.insert(
                (example.body as NSString).substring(with: example.range),
                at: example.range.location
            )
            edited.land()
            #expect(edited.text == example.body)
            expectFresh(edited)
        }
    }
#endif
