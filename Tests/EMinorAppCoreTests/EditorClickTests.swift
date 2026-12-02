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

        private struct PreviewCase: Sendable {
            let click: ClickEvent
            let onCheckbox: Bool
            let onLink: Bool
            let expected: EditorClick
        }

        private static let previewCases: [PreviewCase] = [
            PreviewCase(click: ClickEvent(clickCount: 1), onCheckbox: false, onLink: true, expected: .trackLink(link)),
            PreviewCase(
                click: ClickEvent(clickCount: 1),
                onCheckbox: true,
                onLink: false,
                expected: .trackCheckbox(checkbox)
            ),
            PreviewCase(
                click: ClickEvent(clickCount: 1, modifiers: [.command]),
                onCheckbox: false,
                onLink: true,
                expected: .openLink(link)
            ),
            PreviewCase(click: ClickEvent(clickCount: 2), onCheckbox: false, onLink: true, expected: .passThrough),
            PreviewCase(
                click: ClickEvent(clickCount: 1, modifiers: [.shift]),
                onCheckbox: false,
                onLink: true,
                expected: .passThrough
            ),
            PreviewCase(click: ClickEvent(clickCount: 2), onCheckbox: true, onLink: false, expected: .passThrough),
            PreviewCase(click: ClickEvent(clickCount: 1), onCheckbox: false, onLink: false, expected: .passThrough),
        ]

        @Test(arguments: previewCases)
        private func mouseDownDecisionWhenLinksOpenOnPlainClick(_ testCase: PreviewCase) {
            let result = EditorClick.mouseDown(
                testCase.click,
                checkbox: testCase.onCheckbox ? Self.checkbox : nil,
                link: testCase.onLink ? Self.link : nil,
                opensLinksOnPlainClick: true
            )
            #expect(result == testCase.expected)
        }

        @Test func mouseUpOnTheSameLinkOpens() {
            #expect(EditorClick.mouseUp(trackingLink: Self.link, link: Self.link))
        }

        @Test func mouseUpOnAnotherLinkOrNothingDoesNotOpen() {
            let other = LinkSpan(range: NSRange(location: 40, length: 4), destination: "b.md")
            #expect(!EditorClick.mouseUp(trackingLink: Self.link, link: other))
            #expect(!EditorClick.mouseUp(trackingLink: Self.link, link: nil))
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
    }
#endif
