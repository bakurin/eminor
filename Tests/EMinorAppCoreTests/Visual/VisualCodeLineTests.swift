#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualCodeLineTests {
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

        private func positions(of edited: EditedText, revealed: Set<VisualID> = []) -> [VisualCodeLinePosition?] {
            lines(of: edited.text).map { edited.model.codeLine(for: $0, revealed: revealed) }
        }

        @Test func contentLinesOfAClosedBlockHaveTheirPositionAndFencesHaveNone() {
            let result = positions(of: EditedText("a\n```\none\ntwo\nthree\n```\nb\n"))

            #expect(result == [nil, nil, .first, .middle, .last, nil, nil])
        }

        @Test func aSingleContentLineIsTheOnlyLine() {
            let result = positions(of: EditedText("```swift\nlet a = 1\n```\n"))

            #expect(result == [nil, .only, nil])
        }

        @Test func anUnclosedBlockRunsToTheEndOfTheNote() {
            let result = positions(of: EditedText("```\none\ntwo\n"))

            #expect(result == [nil, .first, .last])
        }

        @Test func anEmptyBlockHasNoContentLines() {
            let result = positions(of: EditedText("```\n```\n"))

            #expect(result == [nil, nil])
        }

        @Test func indentedCodeAndProseHaveNoPosition() {
            let result = positions(of: EditedText("text\n\n    indented\n"))

            #expect(result == [nil, nil, nil])
        }

        @Test func aRevealedBlockHasNoPositions() {
            let edited = EditedText("```\none\n```\n")
            let owner = edited.model.styling?.visual.blocks.first?.id

            let result = positions(of: edited, revealed: owner.map { [$0] } ?? [])

            #expect(result == [nil, nil, nil])
        }

        @Test func typingInAContentLineKeepsItsPosition() {
            var edited = EditedText("```\none\ntwo\n```\n")
            edited.insert("x", at: 5)

            #expect(positions(of: edited) == [nil, .first, .last, nil])
        }

        @Test func anEditInsideAFenceLineDropsThePositions() {
            var edited = EditedText("```\none\ntwo\n```\n")
            edited.insert("x", at: 2)

            #expect(positions(of: edited) == [nil, nil, nil, nil])
        }

        @Test func linesBelowAnEarlierEditKeepTheirPosition() {
            var edited = EditedText("intro\n```\none\ntwo\n```\n")
            edited.insert("more ", at: 0)

            #expect(positions(of: edited) == [nil, nil, .first, .last, nil])
        }
    }
#endif
