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
    }
#endif
