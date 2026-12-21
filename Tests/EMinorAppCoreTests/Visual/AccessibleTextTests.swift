#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct AccessibleTextTests {
        private func accessible(
            _ body: String,
            mode: NoteOpenMode = .visual,
            revealingAll: Bool = false
        ) -> AccessibleText {
            let edited = EditedText(body)
            var revealed: Set<VisualID> = []
            if revealingAll, let markup = edited.model.styling?.visual {
                revealed.formUnion(markup.elements.map(\.id))
                revealed.formUnion(markup.blocks.map(\.id))
            }
            return AccessibleText(mode: mode, model: edited.model, text: NSString(string: body), revealed: revealed)
        }

        private struct LineCase: Sendable {
            let name: String
            let body: String
            let offset: Int
            let expected: String
            let placeholders: [AccessibleText.Placeholder]
        }

        private static let lineCases: [LineCase] = [
            LineCase(name: "bold", body: "a **bold** b\nnext\n", offset: 3, expected: "a bold b\n", placeholders: []),
            LineCase(name: "heading", body: "# Title\ntext\n", offset: 2, expected: "Title\n", placeholders: []),
            LineCase(name: "second line", body: "# Title\ntext\n", offset: 9, expected: "text\n", placeholders: []),
            LineCase(name: "bullet as drawn", body: "- one\n", offset: 3, expected: "\u{2022} one\n", placeholders: []),
            LineCase(
                name: "nested bullet",
                body: "- a\n  - b\n",
                offset: 6,
                expected: "  \u{25E6} b\n",
                placeholders: []
            ),
            LineCase(
                name: "checkbox symbol",
                body: "- [x] done\n",
                offset: 8,
                expected: "\u{FFFC} done\n",
                placeholders: [
                    AccessibleText.Placeholder(displayedOffset: 0, symbol: .checkbox(isChecked: true))
                ]
            ),
            LineCase(
                name: "unchecked symbol",
                body: "- [ ] todo\n",
                offset: 8,
                expected: "\u{FFFC} todo\n",
                placeholders: [
                    AccessibleText.Placeholder(displayedOffset: 0, symbol: .checkbox(isChecked: false))
                ]
            ),
            LineCase(
                name: "image",
                body: "see ![alt](a.png) end\n",
                offset: 2,
                expected: "see \u{FFFC}alt end\n",
                placeholders: [AccessibleText.Placeholder(displayedOffset: 4, symbol: .image)]
            ),
            LineCase(
                name: "emoji kept",
                body: "**\u{1F600}** x\n",
                offset: 3,
                expected: "\u{1F600} x\n",
                placeholders: []
            ),
            LineCase(name: "no trailing break", body: "**a**", offset: 5, expected: "a", placeholders: []),
            LineCase(name: "empty", body: "", offset: 0, expected: "", placeholders: []),
        ]

        @Test(arguments: lineCases)
        private func visualLinesReadAsDrawn(_ testCase: LineCase) {
            let line = accessible(testCase.body).line(containing: testCase.offset)
            expectSameBytes(line.text, testCase.expected)
            #expect(line.placeholders == testCase.placeholders)
        }

        @Test
        func tableReadsAsOnePlaceholderAndItsRowsAreLeftOut() {
            let body = "| a | b |\n|---|---|\n| 1 | 2 |\n\nafter\n"
            let text = accessible(body)
            let first = text.line(containing: 0)
            #expect(first.placeholders.map(\.symbol) == [.table])
            #expect(first.placeholders.first?.displayedOffset == 0)
            let last = text.line(containing: 24)
            #expect(last.text.isEmpty)
        }

        @Test
        func revealedElementsReadAsSource() {
            let line = accessible("a **bold** b\n", revealingAll: true).line(containing: 3)
            expectSameBytes(line.text, "a **bold** b\n")
        }

        @Test(arguments: ["a **bold** b\n", "# Title\n", "- [ ] todo\n", "x ![alt](a.png) y\n"])
        func markdownReadsTheStorage(_ body: String) {
            let line = accessible(body, mode: .markdown).line(containing: 1)
            expectSameBytes(line.text, body)
            #expect(line.placeholders.isEmpty)
            #expect(line.storageRange == NSRange(location: 0, length: body.utf16.count))
            #expect(line.displayedOffset(forStorage: 2) == 2)
            #expect(line.storageOffset(forDisplayed: 2) == 2)
        }

        @Test(arguments: ["# T\n\n- a\n\ntext **b**\nlast", "# T\r\n\r\n- a\r\n\r\ntext **b** \u{1F600}\r\nlast"])
        func lineRangesCoverTheNoteInOrder(body: String) {
            let text = accessible(body)
            var position = 0
            var count = 0
            while position < body.utf16.count {
                let line = text.line(containing: position)
                #expect(line.storageRange.location == position)
                #expect(line.storageRange.length > 0)
                #expect(line.displayedLength == line.text.utf16.count)
                position = NSMaxRange(line.storageRange)
                count += 1
            }
            #expect(count == 6)
        }

        @Test(arguments: [("a\n", 2), ("a\r\n", 3)])
        func endOfTextAfterLineBreakIsAnEmptyLine(body: String, end: Int) {
            let line = accessible(body).line(containing: end)
            #expect(line.storageRange == NSRange(location: end, length: 0))
            #expect(line.text.isEmpty)
        }

        @Test
        func endOfTextWithoutBreakBelongsToTheLastLine() {
            let line = accessible("a\nbc").line(containing: 4)
            #expect(line.storageRange == NSRange(location: 2, length: 2))
        }

        private struct OffsetCase: Sendable {
            let name: String
            let body: String
            let storage: Int
            let displayed: Int
        }

        private static let offsetCases: [OffsetCase] = [
            OffsetCase(name: "before opening marker", body: "**ab** c\n", storage: 0, displayed: 0),
            OffsetCase(name: "after opening marker", body: "**ab** c\n", storage: 2, displayed: 0),
            OffsetCase(name: "inside text", body: "**ab** c\n", storage: 3, displayed: 1),
            OffsetCase(name: "before closing marker", body: "**ab** c\n", storage: 4, displayed: 2),
            OffsetCase(name: "after closing marker", body: "**ab** c\n", storage: 6, displayed: 2),
            OffsetCase(name: "after space", body: "**ab** c\n", storage: 7, displayed: 3),
            OffsetCase(name: "after bullet", body: "- one\n", storage: 1, displayed: 1),
            OffsetCase(name: "after checkbox", body: "- [ ] x\n", storage: 5, displayed: 1),
        ]

        @Test(arguments: offsetCases)
        private func storageOffsetsMapToDisplayed(_ testCase: OffsetCase) {
            let position = accessible(testCase.body).cursorPosition(atStorage: testCase.storage)
            #expect(position.offset == testCase.displayed)
            #expect(position.line.storageRange.location == 0)
        }

        @Test(arguments: [
            "**ab** c\n", "# Head\n", "a *b* `c` d\n", "- [x] done\n", "\u{1F600} **\u{00E9}\u{0301}** z\n",
        ])
        func displayedOffsetsRoundTripThroughStorage(_ body: String) {
            let line = accessible(body).line(containing: 0)
            for displayed in 0...line.displayedLength {
                let storage = line.storageOffset(forDisplayed: displayed)
                #expect(NSLocationInRange(storage, line.storageRange) || storage == NSMaxRange(line.storageRange))
                #expect(line.displayedOffset(forStorage: storage) == displayed)
            }
        }

        @Test
        func storageOffsetAfterTheLastCharacterStaysBesideTheText() {
            let line = accessible("**ab** c\n").line(containing: 0)
            #expect(line.storageOffset(forDisplayed: 2) == 4)
            #expect(line.storageOffset(forDisplayed: 0) == 0)
            #expect(line.storageOffset(forDisplayed: 99) == 9)
        }

        @Test
        func revealChangeIsReportedOnlyWhenTheSetChanges() {
            let element = VisualID.topLevelElement(ordinal: 99)
            #expect(AccessibleText.readsDifferently(revealedBefore: [], revealedAfter: [element]))
            #expect(AccessibleText.readsDifferently(revealedBefore: [element], revealedAfter: []))
            #expect(!AccessibleText.readsDifferently(revealedBefore: [element], revealedAfter: [element]))
        }

        @Test
        func hiddenMarkersMoveWithTheTextAfterAnEdit() {
            var edited = EditedText("a **bold** b\n")
            edited.insert("z", at: 5)
            let text = AccessibleText(mode: .visual, model: edited.model, text: NSString(string: edited.text))
            expectSameBytes(text.line(containing: 0).text, "a bzold b\n")
        }
    }
#endif
