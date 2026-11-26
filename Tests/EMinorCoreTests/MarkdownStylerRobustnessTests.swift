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
    // Toggling and link coverage are quadratic over a big body, so `isExhaustive: false` checks only the ends
    private func violation(in body: String, isExhaustive: Bool = true) -> String? {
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

        let nsBody = body as NSString
        for run in styling.runs where !run.kinds.isEmpty {
            let text = nsBody.substring(with: run.range)
            if text.contains("\n") || text.contains("\r\n") {
                return "run contains a line terminator: \(run.range)"
            }
        }

        var previousEnd = 0
        let checkedCheckboxes =
            isExhaustive ? styling.checkboxes[...] : (styling.checkboxes.prefix(1) + styling.checkboxes.suffix(1))
        for checkbox in styling.checkboxes {
            if checkbox.range.location < previousEnd || NSMaxRange(checkbox.range) > length {
                return "checkbox out of order or out of bounds: \(checkbox.range)"
            }
            previousEnd = NSMaxRange(checkbox.range)
            if checkedCheckboxes.contains(checkbox), checkbox.toggle(in: body) == nil {
                return "checkbox does not toggle: \(checkbox.range)"
            }
        }

        previousEnd = 0
        for link in styling.links {
            if link.range.location < previousEnd || NSMaxRange(link.range) > length || link.range.length <= 0 {
                return "link out of order, empty or out of bounds: \(link.range)"
            }
            previousEnd = NSMaxRange(link.range)
            let uncovered =
                isExhaustive
                && styling.runs.contains {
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
            for variant in [body, body.replacingOccurrences(of: "\n", with: "\r\n")] {
                if let problem = violation(in: variant) {
                    Issue.record("seed \(seed): \(problem)\nbody: \(String(reflecting: variant))")
                }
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

    // A body of about 20,000 lines that exercises every per-line, per-node and per-span path
    @Test func oneMebibyteOfMixedLinesKeepsTheInvariants() {
        let lines = [
            "# Heading with *emphasis* and `code`", "- [ ] task with [a link](note.md) and **strong**",
            "- [x] done item", "> quoted *line* with <https://example.com>", "plain paragraph text with ~~strike~~",
            "1. numbered item", "    indented code", "---", "",
        ]
        var body = ""
        var index = 0
        while body.utf8.count < 1 << 20 {
            body += lines[index % lines.count] + "\n"
            index += 1
        }
        #expect(violation(in: body, isExhaustive: false) == nil)
        let styling = MarkdownStyler().style(body)
        #expect(styling.checkboxes.count > 5_000)
        #expect(styling.links.count > 2_000)
    }

    @Test func manyRunsFlattenAndDiffWithoutDegrading() {
        let spans = (0..<100_000).map {
            StyleRun(range: NSRange(location: $0 * 2, length: 1), kinds: $0 % 2 == 0 ? .strong : .emphasis)
        }
        let runs = StyleRuns.flatten(spans: spans, length: 200_000)
        #expect(runs.count == 200_000)
        let changes = StyleRuns.differences(current: [(NSRange(location: 0, length: 200_000), nil)], target: runs)
        #expect(changes.count == 200_000)
    }

    @Test(arguments: [
        "# \u{65E5}\u{672C} é \u{1F600} *a*\n\n- [ ] x [l](a.md)\n> q **b**\n",
        "e\u{301} `c` ~~d~~\r\n- [X] \u{1F468}\u{200D}\u{1F469}\n",
    ])
    func bridgedStringsStyleLikeNativeOnes(_ body: String) throws {
        let mutable = NSMutableString(string: body)
        let bridged = String(mutable)
        let native = MarkdownStyler().style(body)
        #expect(MarkdownStyler().style(bridged) == native)
        let checkbox = try #require(native.checkboxes.first)
        #expect(checkbox.toggle(in: bridged)?.replacement == checkbox.toggle(in: body)?.replacement)
        #expect(checkbox.toggle(in: bridged)?.range == checkbox.toggle(in: body)?.range)
    }

    // MARK: Nesting

    private static func nested(_ count: Int, _ unit: String, tail: String = "deep", closing: String = "") -> String {
        String(repeating: unit, count: count) + tail + String(repeating: closing, count: count)
    }

    @Test(arguments: [
        nested(1000, "> "),
        nested(1000, ">"),
        nested(100_000, ">"),
        nested(1000, "- "),
        nested(1000, "1. "),
        nested(1000, "> - "),
        nested(1000, "*a ", closing: "*"),
        nested(1000, "_a ", closing: "_"),
        nested(1000, "[", closing: "]"),
        nested(1000, "![", closing: "](x)"),
        nested(1000, "**a ", closing: "**"),
        (0..<1000).map { String(repeating: "  ", count: $0) + "- a\n" }.joined(),
        (0..<500).map { String(repeating: "> ", count: $0) + "- [ ] a\n" }.joined(),
    ])
    func deeplyNestedBodiesAreLeftUnstyled(_ body: String) {
        #expect(violation(in: body) == nil)
        let styling = MarkdownStyler().style(body)
        #expect(styling.runs == [StyleRun(range: NSRange(location: 0, length: body.utf16.count), kinds: [])])
        #expect(styling.checkboxes.isEmpty)
        #expect(styling.links.isEmpty)
    }

    @Test(arguments: [
        nested(30, "> ", tail: "x"),
        nested(30, "- ", tail: "x"),
        nested(30, "*a ", closing: "*"),
        nested(30, "[", closing: "](x.md)"),
    ])
    func moderatelyNestedBodiesAreStillStyled(_ body: String) {
        #expect(violation(in: body) == nil)
        #expect(MarkdownStyler().style(body).runs.contains { !$0.kinds.isEmpty })
    }

    @Test func longDocumentsOfFlatMarkupAreNotMistakenForDeepNesting() {
        let body = String(repeating: "*a* [b](c.md) **d** _e_ ~~f~~\n- g\n\n> h\n\n", count: 5_000)
        #expect(!MarkdownStyler.NestingLimit.isExceeded(by: Array(body.utf8)))
    }

    @Test func nestingIsMeasuredPerParagraphForInlines() {
        let body = (0..<200).map { _ in "*open\n\n" }.joined()
        #expect(!MarkdownStyler.NestingLimit.isExceeded(by: Array(body.utf8)))
    }
}
