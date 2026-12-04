#if os(macOS)
    import EMinorCore
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct EditorPointerTests {
        private static let checkbox = TaskCheckbox(range: NSRange(location: 2, length: 3), isChecked: false)
        private static let link = LinkSpan(range: NSRange(location: 20, length: 10), destination: "a.md")

        private struct Case: Sendable {
            let modifiers: Set<Shortcut.Modifier>
            let onCheckbox: Bool
            let onLink: Bool
            let opensLinksOnPlainClick: Bool
            let expected: EditorPointer
        }

        private static let cases: [Case] = [
            Case(modifiers: [], onCheckbox: true, onLink: false, opensLinksOnPlainClick: false, expected: .hand),
            Case(modifiers: [], onCheckbox: false, onLink: true, opensLinksOnPlainClick: false, expected: .text),
            Case(modifiers: [], onCheckbox: false, onLink: true, opensLinksOnPlainClick: true, expected: .hand),
            Case(modifiers: [], onCheckbox: false, onLink: false, opensLinksOnPlainClick: true, expected: .text),
            Case(
                modifiers: [.command],
                onCheckbox: false,
                onLink: true,
                opensLinksOnPlainClick: false,
                expected: .hand
            ),
            Case(modifiers: [.command], onCheckbox: false, onLink: true, opensLinksOnPlainClick: true, expected: .hand),
            Case(
                modifiers: [.command],
                onCheckbox: true,
                onLink: false,
                opensLinksOnPlainClick: false,
                expected: .text
            ),
            Case(
                modifiers: [.command, .shift],
                onCheckbox: false,
                onLink: true,
                opensLinksOnPlainClick: false,
                expected: .text
            ),
            Case(
                modifiers: [.command, .option],
                onCheckbox: false,
                onLink: true,
                opensLinksOnPlainClick: true,
                expected: .text
            ),
            Case(
                modifiers: [.command, .control],
                onCheckbox: false,
                onLink: true,
                opensLinksOnPlainClick: true,
                expected: .text
            ),
            Case(modifiers: [.option], onCheckbox: false, onLink: true, opensLinksOnPlainClick: true, expected: .text),
            Case(modifiers: [.shift], onCheckbox: true, onLink: false, opensLinksOnPlainClick: false, expected: .text),
            Case(modifiers: [.control], onCheckbox: true, onLink: true, opensLinksOnPlainClick: true, expected: .text),
        ]

        @Test(arguments: cases)
        private func decidesPointer(_ testCase: Case) {
            let pointer = EditorPointer.at(
                modifiers: testCase.modifiers,
                checkbox: testCase.onCheckbox ? Self.checkbox : nil,
                link: testCase.onLink ? Self.link : nil,
                opensLinksOnPlainClick: testCase.opensLinksOnPlainClick
            )
            #expect(pointer == testCase.expected)
        }
    }
#endif
