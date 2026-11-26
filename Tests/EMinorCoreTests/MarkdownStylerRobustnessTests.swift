import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct MarkdownStylerRobustnessTests {
    private static let fragments: [String] = [
        "# ", "## heading ##", "###### six", "Title\n=====\n", "Sub\n---\n", "---\n", "***\n",
        "- ", "+ ", "* ", "1. ", "2) ", "  - nested ", "- [ ] ", "- [x] ", "- [X] ", "> ", ">", "> > ", "- > ", "  > ",
        "lazy line\n", "```\ncode\n```\n", "```swift\n", "~~~\n", "    indented code\n", "\t- tab list\n",
        "**strong**", "__strong__", "*emphasis*", "_emphasis_", "***both***", "~~strike~~", "~one~", "`code`",
        "``a`b``",
        "**unclosed", "*", "_", "`", "[link](https://example.com)", "[link](note.md \"title\")", "[ref][id]",
        "[id]: x.md\n",
        "![image](img.png)", "[![alt](img.png)](note.md)", "<https://example.com>", "<mailto:a@b.c>",
        "https://bare.example",
        "www.example.com", "[](empty.md)", "[a](", "](", "[", "]",
        "| a | b |\n|---|---|\n| *c* | [d](e.md) |\n", "<div>html</div>\n", "<b>inline</b>", "\\*escaped\\*",
        "[[wiki]]",
        "\n", "\n\n", "\r\n", "\r", "\0", "\u{FEFF}", " ", "  ", "\t", "text", "é", "e\u{301}", "😀", "👨‍👩‍👧", "日本語", "-->",
        "\"quoted\"",
    ]

    private static func document(seed: UInt64) -> String {
        var generator = SeededGenerator(seed: seed)
        let count = Int.random(in: 1...40, using: &generator)
        var body = ""
        for _ in 0..<count {
            body += fragments.randomElement(using: &generator) ?? ""
        }
        return body
    }

    // Returns a description of the first broken invariant, or nil
    private func violation(in body: String) -> String? {
        let styler = MarkdownStyler()
        let styling = styler.style(body)
        let length = body.utf16.count
        let utf16 = Array(body.utf16)

        if styler.style(body) != styling {
            return "styling is not deterministic"
        }

        var position = 0
        for run in styling.runs {
            if run.range.location != position || run.range.length <= 0 {
                return "runs are not contiguous at \(position): \(run.range)"
            }
            position = NSMaxRange(run.range)
            if position < length, UTF16.isTrailSurrogate(utf16[position]), UTF16.isLeadSurrogate(utf16[position - 1]) {
                return "run ends inside a surrogate pair at \(position)"
            }
        }
        if position != length {
            return "runs end at \(position), not \(length)"
        }

        var previousEnd = 0
        for checkbox in styling.checkboxes {
            if checkbox.range.location < previousEnd || NSMaxRange(checkbox.range) > length {
                return "checkbox out of order or out of bounds: \(checkbox.range)"
            }
            previousEnd = NSMaxRange(checkbox.range)
            if checkbox.toggle(in: body) == nil {
                return "checkbox does not toggle: \(checkbox.range)"
            }
        }

        previousEnd = 0
        for link in styling.links {
            if link.range.location < previousEnd || NSMaxRange(link.range) > length || link.range.length <= 0 {
                return "link out of order, empty or out of bounds: \(link.range)"
            }
            previousEnd = NSMaxRange(link.range)
            let uncovered = styling.runs.contains {
                NSIntersectionRange($0.range, link.range).length > 0 && !$0.kinds.contains(.link)
            }
            if uncovered {
                return "link range has a run without the link kind: \(link.range)"
            }
        }
        return nil
    }

    @Test func generatedDocumentsKeepTheInvariants() {
        for seed in UInt64(1)...400 {
            let body = Self.document(seed: seed)
            if let problem = violation(in: body) {
                Issue.record("seed \(seed): \(problem)\nbody: \(String(reflecting: body))")
            }
        }
    }

    @Test(arguments: [
        "",
        " ",
        "\n\n\n",
        "\t \t",
        "#",
        "# ",
        "**unclosed",
        "[unclosed](",
        "- [ ]",
        "- [",
        String(repeating: "> ", count: 50) + "deep",
        String(repeating: ">", count: 50) + "deep",
        String(repeating: "- ", count: 50) + "deep",
    ])
    func edgeCasesKeepTheInvariants(_ body: String) {
        #expect(violation(in: body) == nil)
    }

    @Test func oneMebibyteLineKeepsTheInvariants() {
        let line = String(repeating: "plain words ", count: (1 << 20) / 12) + "*e* [l](a.md)"
        #expect(violation(in: line) == nil)
    }
}
