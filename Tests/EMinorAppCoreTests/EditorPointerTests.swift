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
            let expected: EditorPointer
        }

        private static let cases: [Case] = [
            Case(modifiers: [], onCheckbox: true, onLink: false, expected: .hand),
            Case(modifiers: [], onCheckbox: false, onLink: true, expected: .text),
            Case(modifiers: [], onCheckbox: false, onLink: false, expected: .text),
            Case(
                modifiers: [.command],
                onCheckbox: false,
                onLink: true,
                expected: .hand
            ),
            Case(
                modifiers: [.command],
                onCheckbox: true,
                onLink: false,
                expected: .text
            ),
            Case(
                modifiers: [.command, .shift],
                onCheckbox: false,
                onLink: true,
                expected: .text
            ),
            Case(
                modifiers: [.command, .option],
                onCheckbox: false,
                onLink: true,
                expected: .text
            ),
            Case(
                modifiers: [.command, .control],
                onCheckbox: false,
                onLink: true,
                expected: .text
            ),
            Case(modifiers: [.option], onCheckbox: false, onLink: true, expected: .text),
            Case(modifiers: [.shift], onCheckbox: true, onLink: false, expected: .text),
            Case(modifiers: [.control], onCheckbox: true, onLink: true, expected: .text),
        ]

        @Test(arguments: cases)
        private func decidesPointer(_ testCase: Case) {
            let pointer = EditorPointer.at(
                modifiers: testCase.modifiers,
                checkbox: testCase.onCheckbox ? Self.checkbox : nil,
                link: testCase.onLink ? Self.link : nil
            )
            #expect(pointer == testCase.expected)
        }

        @Test(arguments: [0, 1, 2, 3, 4])
        private func theWholeSymbolOfATaskItemShowsTheHand(_ offset: Int) {
            let model = EditedText("- [ ] task\n").model

            let pointer = EditorPointer.at(modifiers: [], symbolAt: offset, in: model, link: nil)

            #expect(pointer == .hand)
        }

        @Test(arguments: [5, 6, 9])
        private func theTextOfATaskItemShowsTheTextPointer(_ offset: Int) {
            let model = EditedText("- [ ] task\n").model

            #expect(EditorPointer.at(modifiers: [], symbolAt: offset, in: model, link: nil) == .text)
        }

        @Test func aBulletIsNotASymbolThatActs() {
            let model = EditedText("- item\n").model

            #expect(EditorPointer.at(modifiers: [], symbolAt: 0, in: model, link: nil) == .text)
        }

        @Test func aLinkStillShowsTheHandOverVisualText() {
            let model = EditedText("text\n").model

            let pointer = EditorPointer.at(modifiers: [.command], symbolAt: 1, in: model, link: Self.link)

            #expect(pointer == .hand)
        }
    }
#endif
