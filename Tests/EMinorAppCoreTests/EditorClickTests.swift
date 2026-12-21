#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct EditorClickTests {
        private static let checkbox = TaskCheckbox(range: NSRange(location: 2, length: 3), isChecked: false)
        private static let otherCheckbox = TaskCheckbox(range: NSRange(location: 12, length: 3), isChecked: true)
        private static let link = LinkSpan(range: NSRange(location: 20, length: 10), destination: "a.md")

        private struct Case: Sendable {
            let name: String
            let click: ClickEvent
            let onCheckbox: Bool
            let onLink: Bool
            let expected: EditorClick
        }

        private static let cases: [Case] = [
            Case(
                name: "plain click on a checkbox",
                click: ClickEvent(clickCount: 1),
                onCheckbox: true,
                onLink: false,
                expected: .trackCheckbox(checkbox)
            ),
            Case(
                name: "shift-click on a checkbox",
                click: ClickEvent(clickCount: 1, modifiers: [.shift]),
                onCheckbox: true,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "option-click on a checkbox",
                click: ClickEvent(clickCount: 1, modifiers: [.option]),
                onCheckbox: true,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "control-click on a checkbox",
                click: ClickEvent(clickCount: 1, modifiers: [.control]),
                onCheckbox: true,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "command-click on a checkbox",
                click: ClickEvent(clickCount: 1, modifiers: [.command]),
                onCheckbox: true,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "double click on a checkbox",
                click: ClickEvent(clickCount: 2),
                onCheckbox: true,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "command-click on a link",
                click: ClickEvent(clickCount: 1, modifiers: [.command]),
                onCheckbox: false,
                onLink: true,
                expected: .openLink(link)
            ),
            Case(
                name: "command double click on a link",
                click: ClickEvent(clickCount: 2, modifiers: [.command]),
                onCheckbox: false,
                onLink: true,
                expected: .openLink(link)
            ),
            Case(
                name: "command-shift-click on a link",
                click: ClickEvent(clickCount: 1, modifiers: [.command, .shift]),
                onCheckbox: false,
                onLink: true,
                expected: .passThrough
            ),
            Case(
                name: "command-click outside a link",
                click: ClickEvent(clickCount: 1, modifiers: [.command]),
                onCheckbox: false,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "plain click on a link",
                click: ClickEvent(clickCount: 1),
                onCheckbox: false,
                onLink: true,
                expected: .passThrough
            ),
            Case(
                name: "command-click on a checkbox that is also a link",
                click: ClickEvent(clickCount: 1, modifiers: [.command]),
                onCheckbox: true,
                onLink: true,
                expected: .openLink(link)
            ),
            Case(
                name: "plain click on a checkbox that is also a link",
                click: ClickEvent(clickCount: 1),
                onCheckbox: true,
                onLink: true,
                expected: .trackCheckbox(checkbox)
            ),
            Case(
                name: "click count zero on a checkbox",
                click: ClickEvent(clickCount: 0),
                onCheckbox: true,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "triple click on a checkbox",
                click: ClickEvent(clickCount: 3),
                onCheckbox: true,
                onLink: false,
                expected: .passThrough
            ),
            Case(
                name: "click on neither",
                click: ClickEvent(clickCount: 1),
                onCheckbox: false,
                onLink: false,
                expected: .passThrough
            ),
        ]

        @Test(arguments: cases)
        private func mouseDownDecision(_ testCase: Case) {
            let result = EditorClick.mouseDown(
                testCase.click,
                checkbox: testCase.onCheckbox ? Self.checkbox : nil,
                link: testCase.onLink ? Self.link : nil
            )
            #expect(result == testCase.expected, "\(testCase.name)")
        }

        @Test func mouseUpOnTheSameCheckboxToggles() {
            #expect(EditorClick.mouseUp(tracking: Self.checkbox, checkbox: Self.checkbox))
        }

        @Test func mouseUpOnAnotherCheckboxDoesNotToggle() {
            #expect(!EditorClick.mouseUp(tracking: Self.checkbox, checkbox: Self.otherCheckbox))
        }

        @Test func mouseUpOnNothingDoesNotToggle() {
            #expect(!EditorClick.mouseUp(tracking: Self.checkbox, checkbox: nil))
        }

        @Test(arguments: [
            (ClickEvent(clickCount: 1), true),
            (ClickEvent(clickCount: 1, modifiers: [.command]), true),
            (ClickEvent(clickCount: 2, modifiers: [.command]), true),
            (ClickEvent(clickCount: 0, modifiers: [.command]), true),
            (ClickEvent(clickCount: 2), false),
            (ClickEvent(clickCount: 3), false),
            (ClickEvent(clickCount: 0), false),
            (ClickEvent(clickCount: 1, modifiers: [.shift]), false),
            (ClickEvent(clickCount: 1, modifiers: [.command, .shift]), false),
            (ClickEvent(clickCount: 1, modifiers: [.option]), false),
        ])
        func canActFollowsClickCountAndModifiers(_ click: ClickEvent, _ expected: Bool) {
            #expect(EditorClick.canAct(click) == expected)
        }

        @Test(arguments: [
            ("- [ ] a", true), ("- [x] a", true), ("- [X] a", true), ("text [ ]", true), ("- [y] a", false),
            ("[] a", false), ("[  ]", false), ("plain", false), ("", false),
        ])
        func mayContainCheckboxLooksForABracketedState(_ line: String, _ expected: Bool) {
            #expect(EditorClick.mayContainCheckbox(line: line) == expected)
        }

        @Test(arguments: [
            (5, 10, [5, 4]), (0, 10, [0]), (10, 10, [9]), (1, 10, [1, 0]), (0, 0, []), (3, 3, [2]), (-1, 5, []),
        ])
        func hitCandidatesStayInsideTheText(_ insertion: Int, _ length: Int, _ expected: [Int]) {
            #expect(EditorClick.hitCandidates(insertion: insertion, textLength: length) == expected)
        }

        @Test(arguments: [
            (0.0, 0.0, true), (3.0, 0.0, true), (0.0, -3.0, true), (2.0, 2.0, true), (3.0, 3.0, false),
            (3.1, 0.0, false), (0.0, 4.0, false),
        ])
        func jitterIsMeasuredAsDistanceFromTheMouseDown(_ dx: Double, _ dy: Double, _ expected: Bool) {
            #expect(EditorClick.isJitter(dx: dx, dy: dy) == expected)
        }

        private static let visualTask = "- [ ] task\n- [x] done\n"
        private static let visualTable = "| a | **b** |\n|---|---|\n| 1 | 2 |\n\nafter\n"

        private func model(_ body: String) -> VisualModel {
            EditedText(body).model
        }

        @Test(arguments: [0, 1, 2, 3, 4])
        private func aHitOnAnyPartOfTheSymbolFindsTheCheckbox(_ offset: Int) {
            let checkbox = EditorClick.checkbox(hitting: offset, in: model(Self.visualTask))

            #expect(checkbox == TaskCheckbox(range: NSRange(location: 2, length: 3), isChecked: false))
        }

        @Test(arguments: [5, 6, 9, 10])
        private func aHitOnTheTextOfAnItemFindsNoCheckbox(_ offset: Int) {
            #expect(EditorClick.checkbox(hitting: offset, in: model(Self.visualTask)) == nil)
        }

        @Test func aHitOnTheSecondItemFindsItsCheckbox() {
            let checkbox = EditorClick.checkbox(hitting: 11, in: model(Self.visualTask))

            #expect(checkbox == TaskCheckbox(range: NSRange(location: 13, length: 3), isChecked: true))
        }

        @Test func aRevealedItemHasNoSymbol() {
            let edited = EditedText(Self.visualTask)
            let revealed = Set(edited.model.styling?.visual.elements.map(\.id) ?? [])

            #expect(EditorClick.checkbox(hitting: 0, in: edited.model, revealed: revealed) == nil)
        }

        @Test func aCheckboxSymbolMovesWithEditsBeforeIt() {
            var edited = EditedText(Self.visualTask)
            edited.insert("zz", at: 0)

            let checkbox = EditorClick.checkbox(hitting: 13, in: edited.model)

            #expect(checkbox == TaskCheckbox(range: NSRange(location: 15, length: 3), isChecked: true))
        }

        @Test func aHitOnAGridCellMapsToTheCellSource() {
            let model = model(Self.visualTable)

            // "b" is displayed in cell (0, 1); its source is "**b**" at 6, with the letter at 8
            #expect(
                EditorClick.gridSourceOffset(
                    hitting: 0,
                    in: model,
                    cell: (row: 0, column: 1),
                    displayedOffset: 0,
                    body: Self.visualTable
                ) == 8
            )
            #expect(
                EditorClick.gridSourceOffset(
                    hitting: 0,
                    in: model,
                    cell: (row: 0, column: 0),
                    displayedOffset: 0,
                    body: Self.visualTable
                ) == 2
            )
            #expect(
                EditorClick.gridSourceOffset(
                    hitting: 0,
                    in: model,
                    cell: (row: 1, column: 1),
                    displayedOffset: 1,
                    body: Self.visualTable
                ) == 31
            )
        }

        @Test func aHitOnAGridCellOfACRLFTableWithEmojiMapsToTheCellSource() {
            let body = "| \u{1F600} | **b** |\r\n|---|---|\r\n| 1 | 2 |\r\n"
            let model = model(body)

            func offset(_ column: Int, _ displayed: Int) -> Int? {
                EditorClick.gridSourceOffset(
                    hitting: 0,
                    in: model,
                    cell: (row: 0, column: column),
                    displayedOffset: displayed,
                    body: body
                )
            }

            #expect(offset(1, 0) == 9)
            #expect(offset(0, 2) == 4)
            #expect(offset(0, 0) == 2)
        }

        @Test func aHitOutsideTheGridMapsToNothing() {
            let model = model(Self.visualTable)

            #expect(
                EditorClick.gridSourceOffset(
                    hitting: 40,
                    in: model,
                    cell: (row: 0, column: 0),
                    displayedOffset: 0,
                    body: Self.visualTable
                ) == nil
            )
            #expect(
                EditorClick.gridSourceOffset(
                    hitting: 0,
                    in: model,
                    cell: (row: 9, column: 0),
                    displayedOffset: 0,
                    body: Self.visualTable
                ) == nil
            )
        }

        @Test func aGridHitIsNotUsedAfterAnEditBeforeTheTable() {
            var edited = EditedText("intro\n\n" + Self.visualTable)
            edited.insert("x", at: 0)

            #expect(
                EditorClick.gridSourceOffset(
                    hitting: 8,
                    in: edited.model,
                    cell: (row: 0, column: 0),
                    displayedOffset: 0,
                    body: edited.text
                ) == nil
            )
        }
    }
#endif
