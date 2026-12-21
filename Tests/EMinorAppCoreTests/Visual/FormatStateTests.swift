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
    }
#endif
