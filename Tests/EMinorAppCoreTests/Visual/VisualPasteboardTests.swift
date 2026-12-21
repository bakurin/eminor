#if os(macOS)
    import EMinorCore
    import EMinorTestSupport
    import Foundation
    import Testing

    @testable import EMinorAppCore

    struct VisualPasteboardTests {
        private func markup(_ body: String) -> VisualMarkup {
            MarkdownStyler().style(body).visual
        }

        private func range(in body: String, of part: String) -> NSRange {
            NSString(string: body).range(of: part)
        }

        private struct CopyCase: Sendable {
            let name: String
            let body: String
            let part: String
            let plain: String
            let markdown: String
        }

        private static let copyCases: [CopyCase] = [
            CopyCase(name: "bold word", body: "a **bold** b\n", part: "**bold**", plain: "bold", markdown: "**bold**"),
            CopyCase(name: "part of bold", body: "a **bold** b\n", part: "ol", plain: "ol", markdown: "**ol**"),
            CopyCase(name: "heading", body: "# Title\n", part: "# Title", plain: "Title", markdown: "# Title"),
            CopyCase(
                name: "tasks",
                body: "- [x] a\n- [ ] b\n",
                part: "- [x] a\n- [ ] b",
                plain: "\u{2611} a\n\u{2610} b",
                markdown: "- [x] a\n- [ ] b"
            ),
            CopyCase(
                name: "table row",
                body: "| a | b |\n|---|---|\n| 1 | 2 |\n",
                part: "| 1 | 2 |",
                plain: "1\t2",
                markdown: "| 1 | 2 |"
            ),
            CopyCase(
                name: "table row with its CRLF terminator",
                body: "| a | b |\r\n|---|---|\r\n| 1 | 2 |\r\nafter\r\n",
                part: "| 1 | 2 |\r\n",
                plain: "1\t2\r\n",
                markdown: "| 1 | 2 |\r\n"
            ),
            CopyCase(
                name: "emoji and combining marks in bold",
                body: "a **\u{1F600} e\u{301}** b\r\n",
                part: "**\u{1F600} e\u{301}**",
                plain: "\u{1F600} e\u{301}",
                markdown: "**\u{1F600} e\u{301}**"
            ),
            CopyCase(
                name: "heading line with CRLF",
                body: "# Title\r\ntext\r\n",
                part: "# Title\r\ntext",
                plain: "Title\r\ntext",
                markdown: "# Title\r\ntext"
            ),
        ]

        @Test(arguments: copyCases)
        private func visualCopyGivesRenderedTextAndMarkdown(_ testCase: CopyCase) {
            let selection = range(in: testCase.body, of: testCase.part)
            let copy = VisualPasteboard.copy(
                selection: selection,
                body: testCase.body,
                mode: .visual,
                markup: markup(testCase.body)
            )
            expectSameBytes(copy?.plainText ?? "", testCase.plain)
            expectSameBytes(copy?.markdown ?? "", testCase.markdown)
        }

        @Test(arguments: ["a **bold** b\n", "# Title\n", "- [ ] x\n"])
        func markdownCopyGivesTheSource(_ body: String) {
            let selection = NSRange(location: 0, length: body.utf16.count - 1)
            let copy = VisualPasteboard.copy(
                selection: selection,
                body: body,
                mode: .markdown,
                markup: markup(body)
            )
            expectSameBytes(copy?.plainText ?? "", String(body.dropLast()))
            #expect(copy?.markdown == nil)
        }

        @Test(arguments: [NoteOpenMode.markdown, .visual])
        func copyWithoutSelectionDoesNothing(_ mode: NoteOpenMode) {
            let body = "a **b**\n"
            let copy = VisualPasteboard.copy(
                selection: NSRange(location: 3, length: 0),
                body: body,
                mode: mode,
                markup: markup(body)
            )
            #expect(copy == nil)
        }

        @Test
        func copyAsMarkdownGivesTheMarkdownOfTheSelection() {
            let body = "a **bold** b\n"
            let selection = range(in: body, of: "ol")
            #expect(
                VisualPasteboard.markdown(selection: selection, body: body, mode: .visual, markup: markup(body))
                    == "**ol**"
            )
            #expect(
                VisualPasteboard.markdown(selection: selection, body: body, mode: .markdown, markup: markup(body))
                    == "ol"
            )
        }

        @Test(arguments: [NoteOpenMode.markdown, .visual])
        func copyAsMarkdownWithoutSelectionGivesTheWholeBody(_ mode: NoteOpenMode) {
            let body = "# T\n\na **b** c\n"
            let result = VisualPasteboard.markdown(
                selection: NSRange(location: 4, length: 0),
                body: body,
                mode: mode,
                markup: markup(body)
            )
            expectSameBytes(result, body)
        }

        private struct PasteCase: Sendable {
            let name: String
            let contents: VisualPasteboard.Contents
            let isInsideCode: Bool
            let expected: String?
        }

        private static let pasteCases: [PasteCase] = [
            PasteCase(
                name: "private type preferred",
                contents: .init(plainText: "bold", markdown: "**bold**"),
                isInsideCode: false,
                expected: "**bold**"
            ),
            PasteCase(
                name: "inside code the rendered text",
                contents: .init(plainText: "bold", markdown: "**bold**"),
                isInsideCode: true,
                expected: "bold"
            ),
            PasteCase(
                name: "other apps plain with markers",
                contents: .init(plainText: "**not** bold"),
                isInsideCode: false,
                expected: "**not** bold"
            ),
            PasteCase(
                name: "inside code plain",
                contents: .init(plainText: "x"),
                isInsideCode: true,
                expected: "x"
            ),
            PasteCase(name: "empty", contents: .init(), isInsideCode: false, expected: nil),
        ]

        @Test(arguments: pasteCases)
        private func pasteChoosesWhatToInsert(_ testCase: PasteCase) {
            #expect(VisualPasteboard.paste(testCase.contents, isInsideCode: testCase.isInsideCode) == testCase.expected)
        }

        private struct CodeCase: Sendable {
            let name: String
            let body: String
            let part: String
            let expected: Bool
        }

        private static let codeCases: [CodeCase] = [
            CodeCase(name: "fenced line", body: "x\n```\ncode\n```\ny\n", part: "code", expected: true),
            CodeCase(name: "inline code", body: "a `code` b\n", part: "ode", expected: true),
            CodeCase(name: "plain text", body: "a `code` b\n", part: "b", expected: false),
            CodeCase(name: "after block", body: "x\n```\ncode\n```\ny\n", part: "y", expected: false),
        ]

        @Test(arguments: codeCases)
        private func insideCodeIsFoundFromTheMarkup(_ testCase: CodeCase) {
            let offset = range(in: testCase.body, of: testCase.part).location
            #expect(VisualPasteboard.isInsideCode(at: offset, in: markup(testCase.body)) == testCase.expected)
        }
    }
#endif
