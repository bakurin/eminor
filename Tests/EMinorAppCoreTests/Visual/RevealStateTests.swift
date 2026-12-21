#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct RevealStateTests {
        private static let table = "| a | b |\n|---|---|\n| 1 | 2 |\n"

        private func caret(_ offset: Int, length: Int = 0) -> NSRange {
            NSRange(location: offset, length: length)
        }

        private func revealing(
            _ text: String,
            selection: NSRange,
            movement: RevealState.Movement = .cursorKey
        ) -> (state: RevealState, model: VisualModel) {
            let model = EditedText(text).model
            var state = RevealState()
            _ = state.handle(.selectionChanged(selection, movement), in: model)
            return (state, model)
        }

        private func requireChange(_ state: inout RevealState, _ event: RevealState.Event, in model: VisualModel) throws
            -> RevealState.Change
        {
            let result = state.handle(event, in: model)
            return try #require(result)
        }

        private func isShowing(_ result: (state: RevealState, model: VisualModel), at offset: Int) -> Bool {
            result.model.state(at: offset, revealed: result.state.revealed) == .shown
        }

        private func elementID(in model: VisualModel, at offset: Int) -> VisualID? {
            model.styling?.visual.elements.first { NSLocationInRange(offset, $0.range) }?.id
        }

        private struct Case: Sendable {
            let name: String
            let text: String
            let location: Int
            let length: Int
            // The offset of a hidden or replaced character, and whether the selection shows it
            let probe: Int
            let isShown: Bool
        }

        // "**bold** text": the element spans 0..<8
        private static let cases: [Case] = [
            Case(name: "at the start edge", text: "**bold** text\n", location: 0, length: 0, probe: 0, isShown: true),
            Case(name: "inside", text: "**bold** text\n", location: 4, length: 0, probe: 0, isShown: true),
            Case(name: "at the end edge", text: "**bold** text\n", location: 8, length: 0, probe: 7, isShown: true),
            Case(name: "past the end", text: "**bold** text\n", location: 9, length: 0, probe: 7, isShown: false),
            Case(name: "a selection inside", text: "**bold** text\n", location: 2, length: 2, probe: 0, isShown: true),
            Case(
                name: "a selection leaving",
                text: "**bold** text\n",
                location: 2,
                length: 8,
                probe: 0,
                isShown: false
            ),
            Case(name: "a heading's line", text: "# Title\n\ntext\n", location: 4, length: 0, probe: 0, isShown: true),
            Case(
                name: "another line than the heading",
                text: "# Title\n\ntext\n",
                location: 11,
                length: 0,
                probe: 0,
                isShown: false
            ),
            Case(name: "a CRLF quote line", text: "> a\r\n> b\r\n", location: 1, length: 0, probe: 0, isShown: true),
            Case(
                name: "another CRLF quote line",
                text: "> a\r\n> b\r\n",
                location: 1,
                length: 0,
                probe: 5,
                isShown: false
            ),
            Case(
                name: "a heading's CRLF line",
                text: "# Title\r\n\r\ntext\r\n",
                location: 4,
                length: 0,
                probe: 0,
                isShown: true
            ),
            Case(
                name: "a bullet after an emoji line",
                text: "\u{1F600}\r\n- item\r\n",
                location: 5,
                length: 0,
                probe: 4,
                isShown: true
            ),
            Case(
                name: "another bullet line after an emoji line",
                text: "\u{1F600}\r\n- item\r\n",
                location: 0,
                length: 0,
                probe: 4,
                isShown: false
            ),
            Case(name: "a quote line", text: "> a\n> b\n", location: 1, length: 0, probe: 0, isShown: true),
            Case(name: "another quote line", text: "> a\n> b\n", location: 1, length: 0, probe: 4, isShown: false),
            Case(name: "before a bullet", text: "- item\n", location: 0, length: 0, probe: 0, isShown: true),
            Case(name: "inside a bullet's marker", text: "- item\n", location: 1, length: 0, probe: 0, isShown: true),
            Case(
                name: "at the start of an item's text",
                text: "- item\n",
                location: 2,
                length: 0,
                probe: 0,
                isShown: false
            ),
            Case(name: "after a checkbox", text: "- [ ] task\n", location: 5, length: 0, probe: 0, isShown: true),
            Case(
                name: "at the start of a task's text",
                text: "- [ ] task\n",
                location: 6,
                length: 0,
                probe: 0,
                isShown: false
            ),
            Case(name: "in a table's last row", text: table, location: 25, length: 0, probe: 0, isShown: true),
            Case(name: "in a table's delimiter row", text: table, location: 12, length: 0, probe: 0, isShown: true),
            Case(name: "outside a table", text: "text\n\n" + table, location: 1, length: 0, probe: 6, isShown: false),
            Case(name: "on a code fence", text: "```\ncode\n```\n", location: 1, length: 0, probe: 0, isShown: true),
            Case(name: "in code", text: "```\ncode\n```\n", location: 6, length: 0, probe: 9, isShown: true),
            Case(
                name: "outside code",
                text: "text\n\n```\ncode\n```\n",
                location: 1,
                length: 0,
                probe: 6,
                isShown: false
            ),
        ]

        @Test(arguments: cases)
        private func aCursorOrASelectionRevealsWhatItIsIn(_ testCase: Case) {
            let result = revealing(
                testCase.text,
                selection: NSRange(location: testCase.location, length: testCase.length)
            )

            #expect(isShowing(result, at: testCase.probe) == testCase.isShown)
        }

        @Test func nestedElementsAllReveal() {
            let result = revealing("# a **b** c\n", selection: caret(6))

            #expect(isShowing(result, at: 0))
            #expect(isShowing(result, at: 4))
            #expect(isShowing(result, at: 8))
        }

        @Test func aSelectionInsideAnInnerElementRevealsTheOuterOnesToo() {
            let result = revealing("# a **b** c\n", selection: caret(6, length: 1))

            #expect(isShowing(result, at: 0))
            #expect(isShowing(result, at: 4))
        }

        @Test func selectAllKeepsWhatIsShown() throws {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(4), .cursorKey), in: model)
            let shown = state.revealed

            let change = state.handle(.selectionChanged(NSRange(location: 0, length: 14), .selectAll), in: model)

            #expect(change == nil)
            #expect(state.revealed == shown)
            #expect(!shown.isEmpty)
            #expect(state.isFrozen)

            let next = try requireChange(&state, .selectionChanged(caret(12), .cursorKey), in: model)
            #expect(next.revealed.isEmpty)
            #expect(!state.isFrozen)
        }

        @Test func nothingChangesWhileTheMouseSelects() throws {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()

            #expect(state.handle(.mouseDown, in: model) == nil)
            #expect(state.handle(.selectionChanged(caret(4), .programmatic), in: model) == nil)
            #expect(state.revealed.isEmpty)

            let change = try requireChange(&state, .mouseUp(selection: caret(4)), in: model)
            #expect(change.cause == .mouse)
            #expect(!state.revealed.isEmpty)
        }

        @Test func aMouseSelectionLeavingTheElementRevealsNothing() {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()

            _ = state.handle(.mouseDown, in: model)
            let change = state.handle(.mouseUp(selection: NSRange(location: 2, length: 8)), in: model)

            #expect(change == nil)
            #expect(state.revealed.isEmpty)
        }

        @Test func nothingChangesWhileExtendingWithShiftUntilAPlainCursorKey() throws {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(4), .cursorKey), in: model)
            let shown = state.revealed

            #expect(state.handle(.selectionChanged(NSRange(location: 4, length: 8), .extendingKey), in: model) == nil)
            #expect(state.handle(.selectionChanged(NSRange(location: 4, length: 9), .extendingKey), in: model) == nil)
            #expect(state.revealed == shown)

            let change = try requireChange(&state, .selectionChanged(caret(12), .cursorKey), in: model)
            #expect(change.revealed.isEmpty)
        }

        @Test func editingEndsAShiftExtensionAndReveals() throws {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(12), .extendingKey), in: model)

            let change = try requireChange(&state, .edited(selection: caret(4)), in: model)

            #expect(change.cause == .edit)
            #expect(!change.revealed.isEmpty)
            #expect(!state.isExtendingWithKeys)
        }

        @Test func anOpenedNoteRevealsNothingUntilTheFirstClickTypingOrCursorKey() {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.noteShown(isEmpty: false), in: model)

            #expect(state.handle(.selectionChanged(caret(4), .programmatic), in: model) == nil)
            #expect(state.revealed.isEmpty)
            #expect(!state.isEnabled)

            #expect(state.handle(.selectionChanged(caret(4), .cursorKey), in: model) != nil)
            #expect(state.isEnabled)
        }

        @Test func theFirstClickEnablesRevealing() {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()

            _ = state.handle(.mouseDown, in: model)
            _ = state.handle(.mouseUp(selection: caret(4)), in: model)

            #expect(state.isEnabled)
            #expect(!state.revealed.isEmpty)
        }

        @Test func typingEnablesRevealing() {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()

            let change = state.handle(.edited(selection: caret(4)), in: model)

            #expect(change?.cause == .edit)
            #expect(state.isEnabled)
        }

        @Test func aNewOrEmptyNoteRevealsFromTheStart() {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.noteShown(isEmpty: true), in: model)

            #expect(state.isEnabled)
            #expect(state.handle(.selectionChanged(caret(4), .programmatic), in: model) != nil)
        }

        @Test func aReloadOfTheSameNoteKeepsRevealingEnabled() throws {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(4), .cursorKey), in: model)

            let change = try requireChange(&state, .noteReloaded, in: model)

            #expect(change.revealed.isEmpty)
            #expect(state.isEnabled)
            #expect(state.handle(.selectionChanged(caret(4), .programmatic), in: model) != nil)
        }

        @Test func showingAnotherNoteClosesWhatWasRevealed() throws {
            let model = EditedText(Self.table).model
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(2), .cursorKey), in: model)

            let change = try requireChange(&state, .noteShown(isEmpty: false), in: model)

            #expect(change.closedBlocks.count == 1)
            #expect(state.revealed.isEmpty)
        }

        @Test func losingFocusChangesNothing() {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(4), .cursorKey), in: model)
            let before = state

            #expect(state.handle(.focusChanged, in: model) == nil)
            #expect(state == before)
        }

        @Test func aChangeReportsItsCauseAndTheBlocksThatOpenedOrClosed() throws {
            let text = "text\n\n" + Self.table
            let model = EditedText(text).model
            var state = RevealState()

            let opened = try requireChange(&state, .selectionChanged(caret(8), .cursorKey), in: model)
            #expect(opened.cause == .cursor)
            #expect(opened.openedBlocks.count == 1)
            #expect(opened.closedBlocks.isEmpty)

            #expect(state.handle(.selectionChanged(caret(20), .cursorKey), in: model) == nil)

            let closed = try requireChange(&state, .selectionChanged(caret(1), .cursorKey), in: model)
            #expect(closed.closedBlocks == opened.openedBlocks)
            #expect(closed.openedBlocks.isEmpty)
        }

        @Test func anInlineElementOpeningReportsNoBlocks() throws {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()

            let change = try requireChange(&state, .selectionChanged(caret(4), .cursorKey), in: model)

            #expect(change.openedBlocks.isEmpty)
            #expect(change.closedBlocks.isEmpty)
        }

        @Test func aMouseChangeReportsTheMouse() throws {
            let model = EditedText("**bold** text\n").model
            var state = RevealState()
            _ = state.handle(.mouseDown, in: model)

            let change = try requireChange(&state, .mouseUp(selection: caret(4)), in: model)

            #expect(change.cause == .mouse)
        }

        @Test func composingShowsTheSourceOfItsParagraphAndFreezesTheRest() throws {
            let text = "**a** b\n\n_c_ d\n"
            let model = EditedText(text).model
            var state = RevealState(isEnabled: true)

            let change = try requireChange(
                &state,
                .markedTextChanged(
                    marked: NSRange(location: 6, length: 1),
                    paragraph: NSRange(location: 0, length: 8),
                    selection: caret(7)
                ),
                in: model
            )

            #expect(change.cause == .edit)
            #expect(model.state(at: 0, revealed: state.revealed) == .shown)
            #expect(model.state(at: 9, revealed: state.revealed) == .hidden)
            #expect(state.handle(.selectionChanged(caret(10), .cursorKey), in: model) == nil)
            #expect(state.handle(.edited(selection: caret(11)), in: model) == nil)
            #expect(model.state(at: 9, revealed: state.revealed) == .hidden)
        }

        @Test func aTableHoldingTheComposedLineStaysRevealedUntilTheCompositionEnds() throws {
            let text = "text\n\n" + Self.table
            let model = EditedText(text).model
            var state = RevealState(isEnabled: true)

            let opened = try requireChange(
                &state,
                .markedTextChanged(
                    marked: NSRange(location: 31, length: 1),
                    paragraph: NSRange(location: 26, length: 12),
                    selection: caret(32)
                ),
                in: model
            )
            #expect(opened.openedBlocks.count == 1)

            let closed = try requireChange(
                &state,
                .markedTextChanged(marked: nil, paragraph: NSRange(location: 26, length: 12), selection: caret(1)),
                in: model
            )
            #expect(closed.closedBlocks == opened.openedBlocks)
            #expect(state.markedRange == nil)
        }

        @Test func whatWasRevealedWhenTheCompositionBeganStaysRevealed() {
            let model = EditedText("**a** b\n\nplain\n").model
            var state = RevealState(isEnabled: true)
            _ = state.handle(.selectionChanged(caret(2), .cursorKey), in: model)

            _ = state.handle(
                .markedTextChanged(
                    marked: NSRange(location: 9, length: 2),
                    paragraph: NSRange(location: 9, length: 6),
                    selection: caret(11)
                ),
                in: model
            )

            #expect(model.state(at: 0, revealed: state.revealed) == .shown)
        }

        @Test func theCompositionEndsWhenTheMarkedTextIsGone() throws {
            let model = EditedText("**a** b\n\nplain\n").model
            var state = RevealState(isEnabled: true)
            _ = state.handle(
                .markedTextChanged(
                    marked: NSRange(location: 0, length: 3),
                    paragraph: NSRange(location: 0, length: 8),
                    selection: caret(3)
                ),
                in: model
            )

            let change = try requireChange(
                &state,
                .markedTextChanged(
                    marked: NSRange(location: 3, length: 0),
                    paragraph: NSRange(location: 0, length: 8),
                    selection: caret(12)
                ),
                in: model
            )

            #expect(change.revealed.isEmpty)
            #expect(!state.isFrozen)
        }

        @Test func aMarkupLandingResolvesTheRevealedIdentitiesFromTheCursorAgain() throws {
            var edited = EditedText("**a** b\n")
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(1), .cursorKey), in: edited.model)
            edited.insert("**z**\n", at: 0)
            _ = state.handle(.edited(selection: caret(7)), in: edited.model)
            let previous = edited.model
            edited.land()

            let change = state.handle(.markupLanded(previous: previous), in: edited.model)

            let expected = try #require(elementID(in: edited.model, at: 7))
            #expect(state.revealed == [expected])
            #expect(change?.revealed == [expected])
        }

        @Test func aLandingInAFrozenStateNeverRevealsADifferentElement() throws {
            var edited = EditedText("**a** b\n")
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(1), .cursorKey), in: edited.model)
            _ = state.handle(.selectionChanged(NSRange(location: 0, length: 8), .selectAll), in: edited.model)
            edited.insert("**z**\n", at: 0)
            let previous = edited.model
            edited.land()

            _ = state.handle(.markupLanded(previous: previous), in: edited.model)

            let moved = try #require(elementID(in: edited.model, at: 7))
            let inserted = try #require(elementID(in: edited.model, at: 1))
            #expect(state.revealed == [moved])
            #expect(!state.revealed.contains(inserted))
        }

        @Test func aLandingDuringCompositionKeepsTheHeldElementsAndTheParagraph() throws {
            var edited = EditedText("**a** b\n\nplain\n")
            var state = RevealState()
            _ = state.handle(.selectionChanged(caret(1), .cursorKey), in: edited.model)
            _ = state.handle(
                .markedTextChanged(
                    marked: NSRange(location: 9, length: 2),
                    paragraph: NSRange(location: 9, length: 6),
                    selection: caret(11)
                ),
                in: edited.model
            )
            edited.insert("_z_\n", at: 0)
            let previous = edited.model
            edited.land()

            _ = state.handle(.markupLanded(previous: previous), in: edited.model)

            let held = try #require(elementID(in: edited.model, at: 5))
            #expect(state.revealed == [held])
        }
    }
#endif
