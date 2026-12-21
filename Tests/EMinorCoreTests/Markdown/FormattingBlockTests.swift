import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

// The selection is written in the text: `‸` is a caret, `«` and `»` enclose a selection
struct FormattingBlockTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let command: FormatCommand
        let input: String
        // `nil` means the command is unavailable
        let output: String?

        var testDescription: String { name }
    }

    static func parse(_ marked: String) -> (body: String, selection: NSRange) {
        var body = ""
        var start: Int?
        var end: Int?
        var length = 0
        for character in marked {
            switch character {
            case "‸":
                start = length
                end = length
            case "«":
                start = length
            case "»":
                end = length
            default:
                body.append(character)
                length += character.utf16.count
            }
        }
        let location = start ?? 0
        return (body, NSRange(location: location, length: (end ?? location) - location))
    }

    static func render(_ body: String, _ selection: NSRange) -> String {
        let units = Array(body.utf16)
        func text(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        if selection.length == 0 {
            return text(0..<selection.location) + "‸" + text(selection.location..<units.count)
        }
        let end = selection.location + selection.length
        return text(0..<selection.location) + "«" + text(selection.location..<end) + "»" + text(end..<units.count)
    }

    static func run(_ command: FormatCommand, _ marked: String) -> String? {
        let (body, selection) = parse(marked)
        guard case .edit(let result) = Formatting.apply(command, selection: selection, body: body) else {
            return nil
        }
        let text = NSMutableString(string: body)
        for edit in result.edits.reversed() {
            text.replaceCharacters(in: edit.range, with: edit.replacement)
        }
        return render(text as String, result.selection)
    }

    private static func make(_ name: String, _ command: FormatCommand, _ input: String, _ output: String?) -> Case {
        Case(name: name, command: command, input: input, output: output)
    }

    static let headingCases: [Case] = [
        make("adds a heading", .heading1, "Ti‸tle", "# Ti‸tle"),
        make("a heading command in an html block is unavailable", .heading1, "<div>\nTi‸tle\n</div>", nil),
        make("a heading with an emoji", .heading1, "😀 Ti‸tle", "# 😀 Ti‸tle"),
        make("a heading with a combining mark", .heading1, "e\u{301}‸x", "# e\u{301}‸x"),
        make("adds level 3", .heading3, "Ti‸tle", "### Ti‸tle"),
        make("replaces another level", .heading2, "# Ti‸tle", "## Ti‸tle"),
        make("repeat removes", .heading1, "# Ti‸tle", "Ti‸tle"),
        make("caret before the text stays before the words", .heading1, "‸Title", "# ‸Title"),
        make("caret in the marker lands on the words", .heading2, "#‸ Title", "## ‸Title"),
        make("a setext underline is replaced by the marker", .heading2, "Ti‸tle\n===\nnext", "## Ti‸tle\nnext"),
        make("the underline selected acts on the text line", .heading1, "Title\n==‸=", "# Title‸"),
        make("setext at the end of the note", .heading1, "Ti‸tle\n---", "# Ti‸tle"),
        make("setext heading of the same level becomes ATX", .heading1, "Ti‸tle\n===", "# Ti‸tle"),
        make("in a quote", .heading1, "> Ti‸tle", "> # Ti‸tle"),
        make("in a nested quote", .heading2, "> > Ti‸tle", "> > ## Ti‸tle"),
        make("quote heading repeat removes", .heading1, "> # Ti‸tle", "> Ti‸tle"),
        make("on a list item the marker is replaced", .heading1, "- It‸em", "# It‸em"),
        make("on a nested item the indentation goes", .heading1, "  - It‸em", "# It‸em"),
        make("on a task the checkbox goes with the marker", .heading1, "- [x] It‸em", "# It‸em"),
        make("in an inline code span", .heading1, "a `co‸de` b", "# a `co‸de` b"),
        make("on a continuation line of an item", .heading1, "- a\n  b‸", "- a\n  # b‸"),
        make("selected lines that differ all get the level", .heading2, "«# a\nb\n## c»", "## «a\n## b\n## c»"),
        make("every line already at the level removes it", .heading2, "«## a\n\n## b»", "«a\n\nb»"),
        make("blank lines in the selection are skipped", .heading1, "«a\n\nb»", "# «a\n\n# b»"),
        make("the cursor on a blank line", .heading1, "a\n‸\nb", "a\n# ‸\nb"),
        make("CRLF lines", .heading1, "«a\r\nb»", "# «a\r\n# b»"),
        make("emoji before the caret", .heading1, "😀 x‸", "# 😀 x‸"),
        make("an item's setext heading", .heading1, "- Ti‸tle\n  ---", "# Ti‸tle"),
        make(
            "a mixed selection skips table lines",
            .heading1,
            "«x\n| a |\n|---|\n| b |»",
            "# «x\n| a |\n|---|\n| b |»"
        ),
        make("a mixed selection skips indented code", .heading1, "«x\n\n    y»", "# «x\n\n    y»"),
        make("in a fenced block is unavailable", .heading1, "```\nco‸de\n```", nil),
        make("in indented code is unavailable", .heading1, "    co‸de", nil),
        make("in a table is unavailable", .heading1, "| a |\n|---|\n| «b» |", nil),
    ]

    @Test(arguments: headingCases)
    func headings(_ testCase: Case) {
        expectSameBytes(Self.run(testCase.command, testCase.input), testCase.output)
    }

    static let listCases: [Case] = [
        make("bulleted", .bulletedList, "It‸em", "- It‸em"),
        make("numbered from 1", .numberedList, "It‸em", "1. It‸em"),
        make("task", .taskList, "It‸em", "- [ ] It‸em"),
        make("bulleted over a number", .bulletedList, "3. It‸em", "- It‸em"),
        make("bulleted over a heading", .bulletedList, "# It‸em", "- It‸em"),
        make("task over a bullet", .taskList, "- It‸em", "- [ ] It‸em"),
        make("bulleted over a task", .bulletedList, "- [x] It‸em", "- It‸em"),
        make("numbered over a bullet", .numberedList, "- It‸em", "1. It‸em"),
        make("repeat bulleted removes", .bulletedList, "- It‸em", "It‸em"),
        make("repeat bulleted removes a star marker", .bulletedList, "* It‸em", "It‸em"),
        make("repeat numbered removes", .numberedList, "4. It‸em", "It‸em"),
        make("repeat task removes the checkbox", .taskList, "- [x] It‸em", "It‸em"),
        make("removal drops the indentation", .bulletedList, "  - It‸em", "It‸em"),
        make("lines that differ all get the command", .bulletedList, "«a\n- b\n1. c»", "- «a\n- b\n- c»"),
        make("blank lines are skipped", .bulletedList, "«a\n\nb»", "- «a\n\n- b»"),
        make("selected lines are numbered in order", .numberedList, "«a\nb\n\nc»", "1. «a\n2. b\n\n3. c»"),
        make("renumbers existing numbers", .numberedList, "«5. a\nb\n9. c»", "1. «a\n2. b\n3. c»"),
        make("continues a numbered list right above", .numberedList, "1. a\n2. b\n‸c", "1. a\n2. b\n3. ‸c"),
        make("continues with the delimiter above", .numberedList, "4) a\n‸b", "4) a\n5) ‸b"),
        make("does not continue across a blank line", .numberedList, "1. a\n\n‸b", "1. a\n\n1. ‸b"),
        make("does not continue at another indentation", .numberedList, "1. a\n  ‸b", "1. a\n  1. ‸b"),
        make("the selection keeps the same words", .bulletedList, "a «b\nc» d", "- a «b\n- c» d"),
        make("in a quote", .bulletedList, "> It‸em", "> - It‸em"),
        make("in a quote, numbered after a quoted number", .numberedList, "> 1. a\n> ‸b", "> 1. a\n> 2. ‸b"),
        make("on a nested item keeps the indentation", .taskList, "  - It‸em", "  - [ ] It‸em"),
        make("already a task is left as it is", .taskList, "«- [x] a\nb»", "«- [x] a\n- [ ] b»"),
        make("the cursor on a blank line", .bulletedList, "‸", "- ‸"),
        make("a setext heading's underline goes", .bulletedList, "Ti‸tle\n===", "- Ti‸tle"),
        make("CRLF", .numberedList, "«a\r\nb»", "1. «a\r\n2. b»"),
        make("code lines are skipped", .bulletedList, "«a\n```\nx\n```\nb»", "- «a\n```\nx\n```\n- b»"),
        make("only code is unavailable", .bulletedList, "```\nco‸de\n```", nil),
        make("indented code is unavailable", .taskList, "    co‸de", nil),
        make("a table alone is unavailable", .numberedList, "| a |\n|---|\n| «b» |", nil),
    ]

    @Test(arguments: listCases)
    func lists(_ testCase: Case) {
        expectSameBytes(Self.run(testCase.command, testCase.input), testCase.output)
    }

    static let quoteCases: [Case] = [
        make("adds a level to a line", .quote, "a‸b", "> a‸b"),
        make("adds a level to a heading", .quote, "# a‸b", "> # a‸b"),
        make("adds a level to an item", .quote, "- a‸b", "> - a‸b"),
        make("removes one level", .quote, "> > a‸b", "> a‸b"),
        make("removes the last level", .quote, "> a‸b", "a‸b"),
        make("removes a level without the blank after it", .quote, ">a‸b", "a‸b"),
        make("adds to every line of a selection", .quote, "«a\nb»", "> «a\n> b»"),
        make("adds to the blank lines between selected lines", .quote, "«a\n\nb»", "> «a\n>\n> b»"),
        make("removes from every quoted line and the blank lines between", .quote, "«> a\n>\n> b»", "«a\n\nb»"),
        make("a partly quoted selection gets a level added", .quote, "«> a\nb»", "> «> a\n> b»"),
        make("a blank quote line gets a level added", .quote, "«> a\n>\nb»", "> «> a\n> >\n> b»"),
        make("leading and trailing blank lines are left alone", .quote, "«\na\n»", "«\n> a\n»"),
        make("on a blank cursor line", .quote, "‸", "> ‸"),
        make("the selection keeps the same words", .quote, "a «b\nc» d", "> a «b\n> c» d"),
        make(
            "a table gets a level whole",
            .quote,
            "| a |\n|---|\n| «b» |\n\nafter",
            "> | a |\n> |---|\n> | «b» |\n\nafter"
        ),
        make("a quoted table loses a level whole", .quote, "> | a |\n> |---|\n> | «b» |", "| a |\n|---|\n| «b» |"),
        make(
            "a selection holding a table and a line",
            .quote,
            "«x\n| a |\n|---|\n| b |»",
            "> «x\n> | a |\n> |---|\n> | b |»"
        ),
        make("a setext heading's underline goes", .quote, "Ti‸tle\n===\nnext", "> Ti‸tle\nnext"),
        make("a selection around code would split the quote", .quote, "«a\n```\nx\n```\nb»", nil),
        make("code at the selection's edge is skipped", .quote, "«a\n```\nx\n```»", "> «a\n```\nx\n```»"),
        make("CRLF", .quote, "«a\r\nb»", "> «a\r\n> b»"),
        make("only code is unavailable", .quote, "```\nco‸de\n```", nil),
        make("indented code is unavailable", .quote, "    co‸de", nil),
    ]

    @Test(arguments: quoteCases)
    func quotes(_ testCase: Case) {
        expectSameBytes(Self.run(testCase.command, testCase.input), testCase.output)
    }

    static let codeBlockCases: [Case] = [
        make(
            "a setext underline stays inside the block",
            .codeBlock,
            "Ti‸tle\n===\nnext",
            "```\nTi‸tle\n===\n```\nnext"
        ),
        make("an html block is unavailable", .codeBlock, "<div>\nt‸ext\n</div>", nil),
        make("wraps a line", .codeBlock, "a‸b", "```\na‸b\n```"),
        make("wraps the selected lines", .codeBlock, "x\n«a\nb»\ny", "x\n```\n«a\nb»\n```\ny"),
        make("the line's ending is kept", .codeBlock, "a‸\n", "```\na‸\n```\n"),
        make("CRLF fences", .codeBlock, "a‸\r\nb", "```\r\na‸\r\n```\r\nb"),
        make("fences longer than a backtick run inside", .codeBlock, "a ```` b‸", "`````\na ```` b‸\n`````"),
        make("fences longer than a short run inside", .codeBlock, "a `b` ‸", "```\na `b` ‸\n```"),
        make("an empty block with the cursor in it", .codeBlock, "‸", "```\n‸\n```"),
        make("an empty block below text", .codeBlock, "a\n‸", "a\n```\n‸\n```"),
        make("blank lines inside the selection are wrapped", .codeBlock, "«a\n\nb»", "```\n«a\n\nb»\n```"),
        make("blank lines around the selection are not", .codeBlock, "«\na\n»", "«\n```\na\n```\n»"),
        make("removes the fences inside a block", .codeBlock, "```\nco‸de\n```\nafter", "co‸de\nafter"),
        make("removes the fences with the caret on the opening", .codeBlock, "``‸`\ncode\n```", "‸code"),
        make("removes the fences of an unclosed block", .codeBlock, "```swift\nco‸de", "co‸de"),
        make("removes the fences of an empty block", .codeBlock, "```\n‸\n```\nafter", "‸\nafter"),
        make("removes tilde fences", .codeBlock, "~~~\nco‸de\n~~~", "co‸de"),
        make("in a quote", .codeBlock, "> a‸", "> ```\n> a‸\n> ```"),
        make("in a nested quote", .codeBlock, "> > a‸\n> > b", "> > ```\n> > a‸\n> > ```\n> > b"),
        make("removes the fences in a quote", .codeBlock, "> ```\n> co‸de\n> ```", "> co‸de"),
        make("on an item's marker line", .codeBlock, "- a‸", "- ```\n  a‸\n  ```"),
        make("on a nested item", .codeBlock, "  - a‸", "  - ```\n    a‸\n    ```"),
        make("on an item in a quote", .codeBlock, "> - a‸", "> - ```\n>   a‸\n>   ```"),
        make("an item and its continuation lines", .codeBlock, "«- a\n  b»", "«- ```\n  a\n  b»\n  ```"),
        make("a continuation line of an item", .codeBlock, "- a\n  b‸", "- a\n  ```\n  b‸\n  ```"),
        make("removes the fences of an item's block", .codeBlock, "- ```\n  co‸de\n  ```", "- co‸de"),
        make("across two items is unavailable", .codeBlock, "«- a\n- b»", nil),
        make("across quote levels is unavailable", .codeBlock, "«> a\n> > b»", nil),
        make("across a quote and plain text is unavailable", .codeBlock, "«> a\nb»", nil),
        make("on a task item is unavailable", .codeBlock, "- [ ] a‸", nil),
        make("in indented code is unavailable", .codeBlock, "    co‸de", nil),
        make("in a table is unavailable", .codeBlock, "| a |\n|---|\n| «b» |", nil),
        make("over a table and a line is unavailable", .codeBlock, "«x\n| a |\n|---|\n| b |»", nil),
        make("over a fenced block and text removes the block's fences", .codeBlock, "```\n«a\n```\nb»", "«a\nb»"),
    ]

    @Test(arguments: codeBlockCases)
    func codeBlocks(_ testCase: Case) {
        expectSameBytes(Self.run(testCase.command, testCase.input), testCase.output)
    }

    @Test(arguments: [
        FormatCommand.heading1, .heading2, .bulletedList, .numberedList, .taskList, .quote, .codeBlock,
    ])
    func repeatingRestoresTheText(_ command: FormatCommand) {
        for input in ["a‸b", "«a\nb»", "> «a\n> b»"] {
            guard let once = Self.run(command, input) else {
                Issue.record("unavailable for \(input)")
                continue
            }
            // A repeat acts on the same words, whose selection the first result kept
            if command == .quote, input.hasPrefix(">") {
                continue
            }
            let twice = Self.run(command, once)
            if let twice {
                expectSameBytes(twice, input)
            } else {
                Issue.record("repeat unavailable for \(input)")
            }
        }
    }

    @Test
    func theResultIsAscendingAndHasNoOverlap() {
        let body = "a\nb\n```\nx\n```\n- c\n> d\n"
        for command in FormatCommand.allCases {
            for location in 0...body.utf16.count {
                let selection = NSRange(location: location, length: min(3, body.utf16.count - location))
                guard case .edit(let result) = Formatting.apply(command, selection: selection, body: body) else {
                    continue
                }
                var end = 0
                for edit in result.edits {
                    #expect(edit.range.location >= end)
                    end = NSMaxRange(edit.range)
                }
                #expect(end <= body.utf16.count)
            }
        }
    }
}
