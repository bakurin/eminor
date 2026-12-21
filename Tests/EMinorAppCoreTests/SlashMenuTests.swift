#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct SlashMenuTests {
        private static let titles = [
            "Heading 1", "Heading 2", "Heading 3", "Bulleted List", "Numbered List", "Task List", "Quote",
            "Code Block", "Table", "Horizontal Rule", "Link",
        ]

        // A menu and the text it follows: edits go through the model the way the editor reports them
        private final class Session {
            var body: NSMutableString
            var menu: SlashMenu

            init(_ text: String, slashAt anchor: Int) {
                body = NSMutableString(string: text)
                menu = SlashMenu(
                    slashAt: anchor,
                    items: zip(SlashCommand.allCases, SlashMenuTests.titles).map {
                        SlashMenu.Item(command: $0, title: $1)
                    }
                )
            }

            @discardableResult
            func handle(_ key: SlashMenu.Key) -> SlashMenu.Action {
                menu.handle(key)
            }

            @discardableResult
            func apply(edit range: NSRange, replacementLength: Int) -> Bool {
                menu.apply(edit: range, replacementLength: replacementLength)
            }

            @discardableResult
            func update(selection: NSRange, text: NSString) -> Bool {
                menu.update(selection: selection, text: text)
            }

            @discardableResult
            func replace(_ range: NSRange, with text: String) -> Bool {
                let wasBeforeTrigger = range.upperBound <= menu.triggerRange.location
                let isOpen = menu.apply(edit: range, replacementLength: (text as NSString).length)
                body.replaceCharacters(in: range, with: text)
                // An edit before the trigger leaves the caret in the filter, moved along with it
                let caretLocation =
                    wasBeforeTrigger ? menu.triggerRange.upperBound : range.location + (text as NSString).length
                let caret = NSRange(location: caretLocation, length: 0)
                return isOpen && menu.update(selection: caret, text: body)
            }

            @discardableResult
            func type(_ text: String) -> Bool {
                replace(NSRange(location: menu.triggerRange.upperBound, length: 0), with: text)
            }

            @discardableResult
            func backspace() -> Bool {
                let end = menu.triggerRange.upperBound
                return replace(NSRange(location: end - 1, length: 1), with: "")
            }

            @discardableResult
            func moveCaret(to location: Int) -> Bool {
                menu.update(selection: NSRange(location: location, length: 0), text: body)
            }
        }

        private static func opened(_ text: String = "foo /", slashAt anchor: Int = 4) -> Session {
            Session(text, slashAt: anchor)
        }

        // MARK: the trigger range

        @Test
        private func aNewMenuHoldsTheSlashListsEveryItemAndSelectsNothing() {
            let session = Self.opened()

            #expect(session.menu.isOpen)
            #expect(session.menu.triggerRange == NSRange(location: 4, length: 1))
            #expect(session.menu.filter == "")
            #expect(session.menu.items.map(\.command) == SlashCommand.allCases)
            #expect(session.menu.selectedIndex == nil)
            #expect(session.menu.selectedItem == nil)
        }

        @Test
        private func typingAtTheEndOfTheRangeExtendsIt() {
            let session = Self.opened()

            #expect(session.type("h"))
            #expect(session.type("1"))

            #expect(session.menu.triggerRange == NSRange(location: 4, length: 3))
            #expect(session.menu.filter == "h1")
        }

        @Test
        private func anInsertionRightAfterTheSlashExtendsIt() {
            let session = Self.opened("foo /ask", slashAt: 4)
            _ = session.apply(edit: NSRange(location: 5, length: 0), replacementLength: 3)

            #expect(session.replace(NSRange(location: 5, length: 0), with: "t"))
            #expect(session.menu.triggerRange == NSRange(location: 4, length: 5))
            #expect(session.menu.filter == "task")
        }

        @Test
        private func anInsertionAtTheSlashClosesTheMenu() {
            let session = Self.opened("foo /ab", slashAt: 4)
            _ = session.apply(edit: NSRange(location: 5, length: 0), replacementLength: 2)

            #expect(!session.replace(NSRange(location: 4, length: 0), with: "x"))
            #expect(!session.menu.isOpen)
        }

        @Test
        private func backspaceInTheFilterShrinksTheRange() {
            let session = Self.opened()
            session.type("h")
            session.type("1")

            #expect(session.backspace())

            #expect(session.menu.triggerRange == NSRange(location: 4, length: 2))
            #expect(session.menu.filter == "h")
        }

        @Test
        private func aReplacementInsideTheFilterReplacesIt() {
            let session = Self.opened()
            session.type("tak")

            #expect(session.replace(NSRange(location: 5, length: 3), with: "head"))

            #expect(session.menu.filter == "head")
            #expect(session.menu.triggerRange == NSRange(location: 4, length: 5))
        }

        @Test
        private func anEditBeforeTheAnchorShiftsTheRangeAndKeepsTheMenuOpen() {
            let session = Self.opened()
            session.type("h")

            #expect(session.replace(NSRange(location: 0, length: 0), with: "ab"))
            #expect(session.menu.triggerRange == NSRange(location: 6, length: 2))
            #expect(session.replace(NSRange(location: 0, length: 3), with: "x"))
            #expect(session.menu.triggerRange == NSRange(location: 4, length: 2))
            #expect(session.menu.filter == "h")
            #expect(session.menu.isOpen)
        }

        @Test
        private func anEditThatEndsAtTheAnchorShiftsTheRange() {
            let session = Self.opened()

            #expect(session.replace(NSRange(location: 1, length: 3), with: "ab"))
            #expect(session.menu.triggerRange == NSRange(location: 3, length: 1))
        }

        private struct ClosingEdit: Sendable {
            let range: NSRange
            let replacementLength: Int
        }

        private static let closingEdits: [ClosingEdit] = [
            ClosingEdit(range: NSRange(location: 4, length: 1), replacementLength: 0),
            ClosingEdit(range: NSRange(location: 3, length: 2), replacementLength: 1),
            ClosingEdit(range: NSRange(location: 0, length: 8), replacementLength: 0),
            ClosingEdit(range: NSRange(location: 4, length: 0), replacementLength: 1),
            ClosingEdit(range: NSRange(location: 8, length: 0), replacementLength: 1),
            ClosingEdit(range: NSRange(location: 6, length: 3), replacementLength: 1),
            ClosingEdit(range: NSRange(location: 5, length: 9), replacementLength: 0),
        ]

        @Test(arguments: closingEdits)
        private func anEditCoveringTheSlashOrReachingPastTheRangeClosesTheMenu(_ edit: ClosingEdit) {
            let session = Self.opened("foo /ab", slashAt: 4)
            _ = session.apply(edit: NSRange(location: 5, length: 0), replacementLength: 2)

            #expect(!session.apply(edit: edit.range, replacementLength: edit.replacementLength))
            #expect(!session.menu.isOpen)
        }

        @Test
        private func aClosedMenuStaysClosed() {
            let session = Self.opened()
            _ = session.apply(edit: NSRange(location: 4, length: 1), replacementLength: 0)

            #expect(!session.apply(edit: NSRange(location: 0, length: 0), replacementLength: 1))
            #expect(!session.update(selection: NSRange(location: 5, length: 0), text: "foo /"))
            #expect(session.handle(.down) == .closeAndPassThrough)
        }

        // MARK: the caret

        @Test
        private func aSelectionClosesTheMenu() {
            let session = Self.opened("foo /ab", slashAt: 4)
            _ = session.apply(edit: NSRange(location: 5, length: 0), replacementLength: 2)

            #expect(!session.update(selection: NSRange(location: 5, length: 2), text: session.body))
            #expect(!session.menu.isOpen)
        }

        @Test(arguments: [0, 3, 4])
        private func theCaretBeforeOrAtTheSlashClosesTheMenu(_ caret: Int) {
            let session = Self.opened()
            session.type("h")

            #expect(!session.moveCaret(to: caret))
            #expect(!session.menu.isOpen)
        }

        @Test
        private func theCaretInsideTheFilterKeepsTheMenuOpen() {
            let session = Self.opened()
            session.type("ab")

            #expect(session.moveCaret(to: 5))
            #expect(session.moveCaret(to: 6))
            #expect(session.menu.filter == "ab")
        }

        @Test
        private func theCaretMovingIntoTextAfterTheFilterClosesTheMenu() {
            let session = Self.opened("foo /bar", slashAt: 4)

            #expect(session.moveCaret(to: 5))
            #expect(!session.moveCaret(to: 6))
            #expect(!session.menu.isOpen)
        }

        @Test
        private func aRangeOutsideTheTextClosesTheMenu() {
            let session = Self.opened()

            #expect(!session.update(selection: NSRange(location: 5, length: 0), text: "foo"))
        }

        @Test
        private func aSlashThatIsNoLongerThereClosesTheMenu() {
            let session = Self.opened()

            #expect(!session.update(selection: NSRange(location: 5, length: 0), text: "foo x"))
        }

        // MARK: the filter

        @Test
        private func aFilterSelectsTheBestMatch() {
            let session = Self.opened()
            session.type("h")
            session.type("1")

            #expect(session.menu.items.map(\.command) == [.heading1])
            #expect(session.menu.selectedIndex == 0)
            #expect(session.menu.selectedItem?.command == .heading1)
        }

        @Test
        private func aMatchBeforeTheMenuOrderIsStillSelectedFirst() {
            let session = Self.opened()
            session.type("task")

            #expect(session.menu.selectedItem?.command == .taskList)
            #expect(session.menu.items.first?.command == .taskList)
        }

        @Test
        private func deletingTheFilterBackToEmptyListsEveryItemWithNoneSelected() {
            let session = Self.opened()
            session.type("h")
            #expect(session.menu.selectedIndex == 0)

            #expect(session.backspace())

            #expect(session.menu.filter == "")
            #expect(session.menu.items.map(\.command) == SlashCommand.allCases)
            #expect(session.menu.selectedIndex == nil)
        }

        @Test
        private func aSelectionSurvivesACaretMoveInsideTheFilter() {
            let session = Self.opened()
            session.type("li")
            session.handle(.down)
            let selected = session.menu.selectedItem

            #expect(session.moveCaret(to: 5))

            #expect(session.menu.selectedItem == selected)
        }

        @Test
        private func typingAgainSelectsTheBestMatchAfterAnArrowKey() {
            let session = Self.opened()
            session.type("li")
            session.handle(.down)
            session.type("n")

            #expect(session.menu.selectedIndex == 0)
        }

        private static let closingTexts: [String] = ["usr", " ", " h", "h\n", "h\r"]

        @Test(arguments: closingTexts)
        private func nothingMatchingASpaceAfterTheSlashOrALineBreakClosesTheMenu(_ typed: String) {
            let session = Self.opened()

            #expect(!session.type(typed))
            #expect(!session.menu.isOpen)
        }

        @Test
        private func aSpaceInsideTheFilterKeepsTheMenuOpenWhileEveryWordMatches() {
            let session = Self.opened()
            session.type("head")

            #expect(session.type(" 2"))
            #expect(session.menu.items.map(\.command) == [.heading2])
        }

        // MARK: the keys

        @Test
        private func downSelectsTheFirstItemThenMovesAndWraps() {
            let session = Self.opened()

            #expect(session.handle(.down) == .handled)
            #expect(session.menu.selectedIndex == 0)
            #expect(session.handle(.down) == .handled)
            #expect(session.menu.selectedIndex == 1)
            for _ in 0..<9 { _ = session.handle(.down) }
            #expect(session.menu.selectedIndex == 10)
            #expect(session.handle(.down) == .handled)
            #expect(session.menu.selectedIndex == 0)
        }

        @Test
        private func upSelectsTheLastItemThenMovesAndWraps() {
            let session = Self.opened()

            #expect(session.handle(.up) == .handled)
            #expect(session.menu.selectedIndex == 10)
            #expect(session.handle(.up) == .handled)
            #expect(session.menu.selectedIndex == 9)
            for _ in 0..<9 { _ = session.handle(.up) }
            #expect(session.menu.selectedIndex == 0)
            #expect(session.handle(.up) == .handled)
            #expect(session.menu.selectedIndex == 10)
        }

        @Test(arguments: [SlashMenu.Key.returnKey, .tab])
        private func returnAndTabChooseTheSelectedItemWithTheTriggerRange(_ key: SlashMenu.Key) {
            let session = Self.opened()
            session.type("h")
            session.type("2")

            let action = session.handle(key)

            #expect(action == .choose(.heading2, trigger: NSRange(location: 4, length: 3)))
            #expect(!session.menu.isOpen)
        }

        @Test(arguments: [SlashMenu.Key.returnKey, .tab])
        private func returnAndTabWithoutASelectionCloseAndPassThrough(_ key: SlashMenu.Key) {
            let session = Self.opened()

            #expect(session.handle(key) == .closeAndPassThrough)
            #expect(!session.menu.isOpen)
        }

        @Test
        private func aSlashThenReturnStaysASlashAndANewLine() {
            let session = Self.opened("/", slashAt: 0)

            #expect(session.handle(.returnKey) == .closeAndPassThrough)
            #expect(session.body as String == "/")
        }

        @Test
        private func escapeClosesWithoutPassingOn() {
            let session = Self.opened()

            #expect(session.handle(.escape) == .close)
            #expect(!session.menu.isOpen)
        }

        @Test
        private func otherCommandsCloseAndPassThrough() {
            let session = Self.opened()
            _ = session.handle(.down)

            #expect(session.handle(.otherCommand) == .closeAndPassThrough)
            #expect(!session.menu.isOpen)
        }

        @Test
        private func arrowKeysWithNothingListedAreHandledAndChangeNothing() {
            let session = Self.opened()
            session.type("h")
            session.type("1")

            #expect(session.handle(.down) == .handled)
            #expect(session.menu.selectedIndex == 0)
            #expect(session.handle(.up) == .handled)
            #expect(session.menu.selectedIndex == 0)
        }
    }
#endif
