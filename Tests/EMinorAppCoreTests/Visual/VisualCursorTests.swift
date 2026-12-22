#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualCursorTests {
        private static let bold = "**bold** x\n"
        private static let table = "intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nafter\n"
        private static let code = "text\n```\none\ntwo\n```\nafter\n"

        private func cursor(_ body: String, revealingFirst count: Int = 0, blocks: Bool = false) -> VisualCursor {
            let edited = EditedText(body)
            let markup = edited.model.styling?.visual
            var revealed: Set<VisualID> = []
            if let markup {
                revealed.formUnion(markup.elements.prefix(count).map(\.id))
                if blocks {
                    revealed.formUnion(markup.blocks.map(\.id))
                }
            }
            return VisualCursor(model: edited.model, text: NSString(string: body), revealed: revealed)
        }

        private struct MoveCase: Sendable {
            let name: String
            let body: String
            let from: Int
            let direction: VisualCursor.Direction
            let extending: Bool
            let revealedElements: Int
            let expected: Int
        }

        private static let moveCases: [MoveCase] = [
            MoveCase(
                name: "forward over hidden opening",
                body: bold,
                from: 0,
                direction: .forward,
                extending: false,
                revealedElements: 0,
                expected: 2
            ),
            MoveCase(
                name: "backward over hidden closing",
                body: bold,
                from: 8,
                direction: .backward,
                extending: false,
                revealedElements: 0,
                expected: 6
            ),
            MoveCase(
                name: "forward inside text",
                body: bold,
                from: 3,
                direction: .forward,
                extending: false,
                revealedElements: 0,
                expected: 4
            ),
            MoveCase(
                name: "revealed markers are stepped through forward",
                body: bold,
                from: 0,
                direction: .forward,
                extending: false,
                revealedElements: 1,
                expected: 1
            ),
            MoveCase(
                name: "revealed markers are stepped through backward",
                body: bold,
                from: 8,
                direction: .backward,
                extending: false,
                revealedElements: 1,
                expected: 7
            ),
            MoveCase(
                name: "forward at the end stays",
                body: bold,
                from: 11,
                direction: .forward,
                extending: false,
                revealedElements: 0,
                expected: 11
            ),
            MoveCase(
                name: "backward at the start stays",
                body: bold,
                from: 0,
                direction: .backward,
                extending: false,
                revealedElements: 0,
                expected: 0
            ),
            MoveCase(
                name: "one emoji at a time",
                body: "a😀b\n",
                from: 1,
                direction: .forward,
                extending: false,
                revealedElements: 0,
                expected: 3
            ),
            MoveCase(
                name: "one emoji back",
                body: "a😀b\n",
                from: 3,
                direction: .backward,
                extending: false,
                revealedElements: 0,
                expected: 1
            ),
            MoveCase(
                name: "extending forward crosses markers and a character",
                body: bold,
                from: 0,
                direction: .forward,
                extending: true,
                revealedElements: 0,
                expected: 3
            ),
            MoveCase(
                name: "extending backward crosses markers and a character",
                body: bold,
                from: 8,
                direction: .backward,
                extending: true,
                revealedElements: 0,
                expected: 5
            ),
            MoveCase(
                name: "extending over a visible character",
                body: bold,
                from: 3,
                direction: .forward,
                extending: true,
                revealedElements: 0,
                expected: 4
            ),
            MoveCase(
                name: "extending to the end of text after markers",
                body: "x **b**",
                from: 5,
                direction: .forward,
                extending: true,
                revealedElements: 0,
                expected: 7
            ),
            MoveCase(
                name: "forward enters a table at its first line",
                body: table,
                from: 6,
                direction: .forward,
                extending: false,
                revealedElements: 0,
                expected: 7
            ),
            MoveCase(
                name: "backward enters a table at the end of its last row",
                body: table,
                from: 37,
                direction: .backward,
                extending: false,
                revealedElements: 0,
                expected: 36
            ),
            MoveCase(
                name: "forward enters a code block at its fence",
                body: code,
                from: 4,
                direction: .forward,
                extending: false,
                revealedElements: 0,
                expected: 5
            ),
            MoveCase(
                name: "backward enters a code block at the end of its fence",
                body: code,
                from: 21,
                direction: .backward,
                extending: false,
                revealedElements: 0,
                expected: 20
            ),
        ]

        @Test(arguments: moveCases)
        private func movesByTheRules(_ testCase: MoveCase) {
            let subject = cursor(testCase.body, revealingFirst: testCase.revealedElements)

            let result = subject.moved(
                from: testCase.from,
                direction: testCase.direction,
                extending: testCase.extending
            )

            #expect(result == testCase.expected)
        }

        @Test func aRevealedTableIsSteppedThroughLikeText() {
            let subject = cursor(Self.table, blocks: true)

            #expect(subject.moved(from: 37, direction: .backward) == 36)
            #expect(subject.moved(from: 36, direction: .backward) == 35)
            #expect(subject.moved(from: 7, direction: .forward) == 8)
        }

        @Test func theCursorNeverRestsBetweenHiddenCharacters() {
            let subject = cursor(Self.bold)

            #expect(!subject.isRestingPlace(1))
            #expect(!subject.isRestingPlace(7))
            #expect(subject.isRestingPlace(0))
            #expect(subject.isRestingPlace(2))
            #expect(subject.isRestingPlace(6))
            #expect(subject.isRestingPlace(8))
            #expect(subject.isRestingPlace(11))
            #expect(!subject.isRestingPlace(12))
        }

        private struct SettleCase: Sendable {
            let name: String
            let body: String
            let restored: Int
            let expected: Int
        }

        private static let settleCases: [SettleCase] = [
            SettleCase(name: "before a heading marker", body: "# Title\n", restored: 0, expected: 2),
            SettleCase(name: "inside a heading marker", body: "# Title\n", restored: 1, expected: 2),
            SettleCase(name: "in the heading text", body: "# Title\n", restored: 5, expected: 5),
            SettleCase(name: "between closing markers", body: bold, restored: 7, expected: 8),
            SettleCase(name: "on a left-out table line", body: table, restored: 20, expected: 7),
            SettleCase(name: "on a left-out fence line", body: code, restored: 17, expected: 5),
            SettleCase(name: "past the end", body: bold, restored: 100, expected: 11),
            SettleCase(name: "negative", body: bold, restored: -3, expected: 2),
        ]

        @Test(arguments: settleCases)
        private func settlesARestoredCursor(_ testCase: SettleCase) {
            let subject = cursor(testCase.body)

            #expect(subject.settled(restored: testCase.restored) == testCase.expected)
        }

        private struct OpeningCase: Sendable {
            let name: String
            let body: String
            let expected: Int
        }

        private static let openingCases: [OpeningCase] = [
            OpeningCase(name: "plain text", body: "hello\n", expected: 0),
            OpeningCase(name: "heading", body: "# Title\n", expected: 2),
            OpeningCase(name: "task", body: "- [ ] task\n", expected: 6),
            OpeningCase(name: "quote", body: "> quoted\n", expected: 2),
            OpeningCase(name: "table first", body: "| a | b |\n|---|---|\n| 1 | 2 |\n", expected: 2),
            OpeningCase(name: "code first", body: "```\ncode\n```\n", expected: 4),
            OpeningCase(name: "thematic break", body: "---\ntext\n", expected: 0),
            OpeningCase(name: "empty", body: "", expected: 0),
        ]

        @Test(arguments: openingCases)
        private func opensAfterHiddenCharacters(_ testCase: OpeningCase) {
            #expect(cursor(testCase.body).openingOffset == testCase.expected)
        }

        private struct VerticalCase: Sendable {
            let name: String
            let body: String
            let proposed: Int
            let direction: VisualCursor.Direction
            let column: Int
            let expected: Int
        }

        private static let verticalCases: [VerticalCase] = [
            VerticalCase(
                name: "down into a table",
                body: table,
                proposed: 20,
                direction: .forward,
                column: 0,
                expected: 9
            ),
            VerticalCase(
                name: "up into a table",
                body: table,
                proposed: 20,
                direction: .backward,
                column: 0,
                expected: 29
            ),
            VerticalCase(
                name: "down into CRLF code",
                body: "text\r\n```\r\none\r\ntwo\r\n```\r\nafter\r\n",
                proposed: 6,
                direction: .forward,
                column: 1,
                expected: 12
            ),
            VerticalCase(
                name: "up into CRLF code",
                body: "text\r\n```\r\none\r\ntwo\r\n```\r\nafter\r\n",
                proposed: 21,
                direction: .backward,
                column: 1,
                expected: 17
            ),
            VerticalCase(name: "down into code", body: code, proposed: 5, direction: .forward, column: 1, expected: 10),
            VerticalCase(name: "up into code", body: code, proposed: 17, direction: .backward, column: 1, expected: 14),
            VerticalCase(
                name: "up into code keeps the column within the line",
                body: code,
                proposed: 17,
                direction: .backward,
                column: 10,
                expected: 16
            ),
            VerticalCase(name: "outside blocks", body: code, proposed: 2, direction: .forward, column: 2, expected: 2),
            VerticalCase(
                name: "on a bullet",
                body: "- one\n- two\n",
                proposed: 6,
                direction: .forward,
                column: 0,
                expected: 8
            ),
            VerticalCase(
                name: "inside a bullet marker",
                body: "- one\n- two\n",
                proposed: 7,
                direction: .forward,
                column: 1,
                expected: 8
            ),
            VerticalCase(
                name: "at the text of a bullet",
                body: "- one\n- two\n",
                proposed: 8,
                direction: .forward,
                column: 2,
                expected: 8
            ),
            VerticalCase(
                name: "in the text of a bullet",
                body: "- one\n- two\n",
                proposed: 10,
                direction: .forward,
                column: 4,
                expected: 10
            ),
            VerticalCase(
                name: "on indentation",
                body: "- one\n  - two\n",
                proposed: 6,
                direction: .forward,
                column: 0,
                expected: 10
            ),
            VerticalCase(
                name: "on a nested marker",
                body: "- one\n  - two\n",
                proposed: 9,
                direction: .backward,
                column: 3,
                expected: 10
            ),
            VerticalCase(
                name: "on a task",
                body: "- [ ] a\n- [x] b\n",
                proposed: 9,
                direction: .forward,
                column: 1,
                expected: 14
            ),
            VerticalCase(
                name: "on a number",
                body: "1. one\n2. two\n",
                proposed: 8,
                direction: .forward,
                column: 1,
                expected: 10
            ),
            VerticalCase(
                name: "in a paragraph",
                body: "plain\ntext\n",
                proposed: 8,
                direction: .forward,
                column: 2,
                expected: 8
            ),
        ]

        @Test(arguments: verticalCases)
        private func landsVerticalMoves(_ testCase: VerticalCase) {
            let subject = cursor(testCase.body)

            let result = subject.verticalLanding(
                proposed: testCase.proposed,
                direction: testCase.direction,
                column: testCase.column
            )

            #expect(result == testCase.expected)
        }

        @Test func aRevealedBlockKeepsTheProposedLanding() {
            let subject = cursor(Self.table, blocks: true)

            #expect(subject.verticalLanding(proposed: 20, direction: .forward, column: 0) == 20)
        }

        private struct ItemMoveCase: Sendable {
            let name: String
            let body: String
            let start: Int
            let proposed: Int
            let expected: Int?
        }

        private static let itemMoveCases: [ItemMoveCase] = [
            ItemMoveCase(
                name: "up from a nested item",
                body: "- one\n  - two\n- three\n",
                start: 10,
                proposed: 4,
                expected: 2
            ),
            ItemMoveCase(
                name: "down to a nested item",
                body: "- one\n  - two\n- three\n",
                start: 2,
                proposed: 8,
                expected: 10
            ),
            ItemMoveCase(
                name: "up to a shorter number",
                body: "9. nine\n10. ten\n",
                start: 12,
                proposed: 4,
                expected: 3
            ),
            ItemMoveCase(
                name: "down from a task to a bullet",
                body: "- [ ] task\n- bullet\n",
                start: 6,
                proposed: 14,
                expected: 13
            ),
            ItemMoveCase(
                name: "down from a bullet to a task",
                body: "- bullet\n- [ ] task\n",
                start: 2,
                proposed: 12,
                expected: 15
            ),
            ItemMoveCase(
                name: "from inside an item's text",
                body: "- one\n- two\n",
                start: 9,
                proposed: 3,
                expected: nil
            ),
            ItemMoveCase(name: "to a paragraph", body: "- one\ntext\n", start: 2, proposed: 8, expected: nil),
            ItemMoveCase(name: "from a paragraph", body: "text\n- one\n", start: 0, proposed: 8, expected: nil),
            ItemMoveCase(name: "within the same line", body: "- one two\n", start: 2, proposed: 6, expected: nil),
            ItemMoveCase(
                name: "to an item's continuation line",
                body: "- one\n  more\n- two\n",
                start: 15,
                proposed: 9,
                expected: nil
            ),
        ]

        @Test(arguments: itemMoveCases)
        private func goesFromItemToItemAtTheStartOfTheirText(_ testCase: ItemMoveCase) {
            let subject = cursor(testCase.body)

            let result = subject.itemTextStart(movingVerticallyFrom: testCase.start, proposed: testCase.proposed)

            #expect(result == testCase.expected)
        }

        private struct ClickCase: Sendable {
            let name: String
            let body: String
            let character: NSRange
            let isRightHalf: Bool
            let expected: Int
        }

        private static let clickCases: [ClickCase] = [
            ClickCase(
                name: "left half of the first letter after markers",
                body: bold,
                character: NSRange(location: 2, length: 1),
                isRightHalf: false,
                expected: 2
            ),
            ClickCase(
                name: "right half of the last letter before markers",
                body: bold,
                character: NSRange(location: 5, length: 1),
                isRightHalf: true,
                expected: 6
            ),
            ClickCase(
                name: "left half of the last letter",
                body: bold,
                character: NSRange(location: 5, length: 1),
                isRightHalf: false,
                expected: 5
            ),
            ClickCase(
                name: "right half of the letter after markers",
                body: bold,
                character: NSRange(location: 9, length: 1),
                isRightHalf: true,
                expected: 10
            ),
            ClickCase(
                name: "right half of an emoji",
                body: "a😀b\n",
                character: NSRange(location: 1, length: 2),
                isRightHalf: true,
                expected: 3
            ),
            ClickCase(
                name: "left half of a bullet",
                body: "- one\n",
                character: NSRange(location: 0, length: 1),
                isRightHalf: false,
                expected: 0
            ),
            ClickCase(
                name: "right half of a bullet",
                body: "- one\n",
                character: NSRange(location: 0, length: 1),
                isRightHalf: true,
                expected: 1
            ),
        ]

        @Test(arguments: clickCases)
        private func clicksLandOnTheNearerSide(_ testCase: ClickCase) {
            let subject = cursor(testCase.body)

            let result = subject.clickLanding(onCharacter: testCase.character, isRightHalf: testCase.isRightHalf)

            #expect(result == testCase.expected)
        }

        @Test func aClickNeverEndsBetweenHiddenCharacters() {
            let subject = cursor(Self.bold)

            #expect(subject.clickLanding(onCharacter: NSRange(location: 6, length: 1), isRightHalf: false) == 6)
            #expect(subject.clickLanding(onCharacter: NSRange(location: 6, length: 1), isRightHalf: true) == 8)
        }
    }
#endif
