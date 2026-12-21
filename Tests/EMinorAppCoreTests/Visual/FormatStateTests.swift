#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct FormatStateTests {
        private struct Case: Sendable {
            let text: String
            let selected: String
            let at: String?
            let commands: Set<FormatCommand>

            init(_ text: String, selected: String = "", at marker: String? = nil, _ commands: Set<FormatCommand>) {
                self.text = text
                self.selected = selected
                self.at = marker
                self.commands = commands
            }
        }

        private static func state(_ text: String, selection: NSRange) -> FormatState {
            FormatState(selection: selection, model: EditedText(text).model)
        }

        private static func range(of part: String, in text: String) -> NSRange {
            (text as NSString).range(of: part)
        }

        private static let selections: [Case] = [
            Case("a **b** c", selected: "b", [.bold]),
            Case("a **b** c", selected: "**b**", [.bold]),
            Case("a **b** c", selected: "a **b**", []),
            Case("a **b** c", selected: "a", []),
            Case("a *b* c", selected: "b", [.italic]),
            Case("a ~~b~~ c", selected: "b", [.strikethrough]),
            Case("a `b` c", selected: "b", [.inlineCode]),
            Case("a [b](u) c", selected: "b", [.link]),
            Case("a ***b*** c", selected: "b", [.bold, .italic]),
            Case("a **b** *c* d", selected: "b** *c", []),
            Case("# Title", selected: "Title", [.heading1]),
            Case("## Title", selected: "Title", [.heading2]),
            Case("### Title", selected: "Title", [.heading3]),
            Case("#### Title", selected: "Title", []),
            Case("Title\n===", selected: "Title", [.heading1]),
            Case("- a\n- b", selected: "a", [.bulletedList]),
            Case("- a\n- b", selected: "a\n- b", [.bulletedList]),
            Case("- a\n\nplain", selected: "a\n\nplain", []),
            Case("1. a\n2. b", selected: "a\n2. b", [.numberedList]),
            Case("- [ ] a\n- [x] b", selected: "a\n- [x] b", [.taskList]),
            Case("> a\n> b", selected: "a\n> b", [.quote]),
            Case("> a\n\nplain\n\n> b", selected: "a\n\nplain\n\n> b", []),
            Case("```\ncode\n```", selected: "code", [.codeBlock]),
            Case("```\ncode\n```\n\ntext", selected: "code\n```\n\ntext", []),
            Case("- **a**", selected: "a", [.bulletedList, .bold]),
            Case("plain", selected: "plain", []),
        ]

        @Test(arguments: selections)
        private func commandsAtASelection(_ testCase: Case) {
            let selection = Self.range(of: testCase.selected, in: testCase.text)

            #expect(Self.state(testCase.text, selection: selection).commands == testCase.commands)
        }

        private static let cursors: [(text: String, offset: Int, commands: Set<FormatCommand>)] = [
            ("a **b** c", 4, [.bold]),
            ("a **b** c", 2, [.bold]),
            ("a **b** c", 7, [.bold]),
            ("a **b** c", 1, []),
            ("a **b** c", 8, []),
            ("# Title", 3, [.heading1]),
            ("> a", 3, [.quote]),
            ("- a\n\nb", 5, []),
        ]

        @Test(arguments: cursors)
        private func commandsAtACursor(_ testCase: (text: String, offset: Int, commands: Set<FormatCommand>)) {
            let selection = NSRange(location: testCase.offset, length: 0)

            #expect(Self.state(testCase.text, selection: selection).commands == testCase.commands)
        }

        private static let tasks: [(text: String, selected: String, isEveryChecked: Bool)] = [
            ("- [x] a", "a", true),
            ("- [ ] a", "a", false),
            ("- [x] a\n- [x] b", "a\n- [x] b", true),
            ("- [x] a\n- [ ] b", "a\n- [ ] b", false),
            ("- a", "a", false),
            ("plain", "plain", false),
            ("- [ ] a\n  - [x] b", "b", true),
        ]

        @Test(arguments: tasks)
        private func everyTaskChecked(_ testCase: (text: String, selected: String, isEveryChecked: Bool)) {
            let selection = Self.range(of: testCase.selected, in: testCase.text)

            #expect(Self.state(testCase.text, selection: selection).isEveryTaskChecked == testCase.isEveryChecked)
        }

        @Test
        func theCursorInsideANestedTaskUsesTheInnermostOne() {
            let text = "- [ ] a\n  - [x] b"
            let cursor = NSRange(location: (text as NSString).length, length: 0)

            #expect(Self.state(text, selection: cursor).isEveryTaskChecked)
        }

        @Test
        func aModelWithoutAStylingChecksNothing() {
            let state = FormatState(selection: NSRange(location: 0, length: 0), model: VisualModel())

            #expect(state == FormatState())
        }

        @Test
        func aStylingOlderThanTheTextChecksNothingNearTheEdit() {
            var edited = EditedText("a **b** c")
            edited.insert("x", at: 4)

            let state = FormatState(selection: NSRange(location: 5, length: 0), model: edited.model)

            #expect(state.commands.isEmpty)
        }

        private static let all = Set(FormatCommand.allCases)
        private static let inlineOnly: Set<FormatCommand> = [.bold, .italic, .strikethrough, .link]

        private struct Availability: Sendable {
            let text: String
            let selected: String
            let before: Int
            let available: Set<FormatCommand>

            init(_ text: String, selected: String, before: Int = 0, _ available: Set<FormatCommand>) {
                self.text = text
                self.selected = selected
                self.before = before
                self.available = available
            }
        }

        // `before` shortens the selection's start by that many characters, so a selection can begin on an edge
        private static let availabilities: [Availability] = [
            Availability("plain text", selected: "text", all),
            Availability("```\ncode\n```", selected: "code", [.codeBlock]),
            Availability("```\ncode\n```", selected: "```", [.codeBlock]),
            Availability("```\ncode\n```\n\ntext", selected: "code\n```", [.codeBlock]),
            Availability("```\ncode\n```\n\ntext", selected: "code\n```\n\ntext", all),
            Availability("a `code` b", selected: "od", all.subtracting(inlineOnly).union([.inlineCode])),
            Availability("a `code` b", selected: "code", all.subtracting(inlineOnly).union([.inlineCode])),
            Availability("a `code` b", selected: "`code`", all),
            Availability("| a | b |\n|---|---|\n| 1 | 2 |", selected: "1", [.quote]),
            Availability("| a | b |\n|---|---|\n| 1 | 2 |", selected: "a | b", [.quote]),
            Availability("    code", selected: "code", all),
            Availability("<div>\nhtml\n</div>", selected: "html", all),
            Availability("> | a | b |\n> |---|---|\n> | 1 | 2 |", selected: "1", all),
            Availability("> quote", selected: "quote", all),
            Availability("- item", selected: "item", all),
        ]

        @Test(arguments: availabilities)
        private func availableCommandsAtASelection(_ testCase: Availability) {
            let range = Self.range(of: testCase.selected, in: testCase.text)
            let selection = NSRange(location: range.location - testCase.before, length: range.length)

            #expect(Self.state(testCase.text, selection: selection).availableCommands == testCase.available)
        }

        @Test
        func aCursorOnTheLineAfterACodeBlockHasEveryCommand() {
            let text = "```\ncode\n```\n"
            let cursor = NSRange(location: (text as NSString).length, length: 0)

            #expect(Self.state(text, selection: cursor).availableCommands == Self.all)
        }

        @Test
        func aStateFromAModelIsCurrent() {
            let state = Self.state("a **b** c", selection: NSRange(location: 4, length: 0))

            #expect(state.isCurrent)
        }

        @Test
        func aModelWithoutAStylingIsNotCurrentAndHasEveryCommand() {
            let state = FormatState(selection: NSRange(location: 0, length: 0), model: VisualModel())

            #expect(!state.isCurrent)
            #expect(state.availableCommands == Self.all)
        }

        @Test
        func aStylingOlderThanTheTextNearTheSelectionIsNotCurrent() {
            var edited = EditedText("```\ncode\n```")
            edited.insert("x", at: 6)

            let state = FormatState(selection: NSRange(location: 7, length: 0), model: edited.model)

            #expect(!state.isCurrent)
            #expect(state.availableCommands == Self.all)
        }

        @Test
        func aStylingOlderThanTheTextFarFromTheSelectionIsStillCurrent() {
            var edited = EditedText("a **b** c\n\nlast line")
            edited.insert("x", at: edited.length)

            let state = FormatState(selection: NSRange(location: 4, length: 0), model: edited.model)

            #expect(state.isCurrent)
            #expect(state.commands == [.bold])
        }
    }
#endif
