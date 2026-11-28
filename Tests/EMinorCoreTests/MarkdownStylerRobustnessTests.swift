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
        "\"quoted\"", "\"\"\"", "/*", "'", "#", "--", "\\\n",
        "```py\nx = '''a\nb''' # c\n```\n",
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
        let highlightKinds: SpanKinds = [.codeKeyword, .codeString, .codeNumber, .codeComment]
        for run in styling.runs where !run.kinds.isDisjoint(with: highlightKinds) && !run.kinds.contains(.codeBlock) {
            return "highlight kind outside a code block: \(run.range)"
        }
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
            "1. numbered item", "    indented code", "---", "", "```py", "x = '''a # not a comment",
            "b''' # c", "```", "```go", "/* open", "func 1 \"s\" // c", "```",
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

    static func nested(_ count: Int, _ unit: String, tail: String = "deep", closing: String = "") -> String {
        String(repeating: unit, count: count) + tail + String(repeating: closing, count: count)
    }

    // Described by name so the test report does not echo megabytes of input
    enum ExtremeBody: CaseIterable {
        case quotes, tightQuotes, brackets, bullets, quotedBullets, stars, underscores, tildes, openEmphasis, images,
            indentedBullets

        var text: String {
            switch self {
            case .quotes: nested(MarkdownStyler.maxContainerDepth, "> ", tail: "x")
            case .tightQuotes: nested(20_000, ">")
            case .brackets: nested(1_000_000, "[", closing: "]")
            case .bullets: nested(1_000_000, "- ", tail: "x")
            case .quotedBullets: nested(1_000_000, "> - ", tail: "x")
            case .stars: nested(2_000, "*", tail: "a", closing: "*")
            case .underscores: nested(2_000, "_", tail: "a", closing: "_")
            case .tildes: "x " + nested(20_000, "~", tail: "a", closing: "~")
            case .openEmphasis: nested(100_000, "*a ")
            case .images: nested(1_000, "![", closing: "](x)")
            case .indentedBullets: (0..<1000).map { String(repeating: "  ", count: $0) + "- a\n" }.joined()
            }
        }
    }

    @Test(arguments: ExtremeBody.allCases)
    func extremelyNestedBodiesStyleWithoutCrashing(_ extreme: ExtremeBody) {
        let body = extreme.text
        let styling = MarkdownStyler().style(body)
        #expect(styling.runs.reduce(0) { $0 + $1.range.length } == body.utf16.count)
    }

    @Test(arguments: [300_000, 1_000_000])
    func quotesBeyondTheDepthCapAreLeftUnstyled(_ count: Int) {
        for body in [Self.nested(count, "> ", tail: "x"), Self.nested(count, ">"), Self.nested(count, "> - ")] {
            let styling = MarkdownStyler().style(body)
            #expect(styling.runs.reduce(0) { $0 + $1.range.length } == body.utf16.count)
            #expect(styling.runs.allSatisfy { $0.kinds.isEmpty })
        }
    }

    @Test(arguments: ["\r", "\u{0}"])
    func bytesRewrittenForTheParserCountTowardsTheDepthCap(_ separator: String) {
        let body = Self.nested(1_000_000, ">" + separator, tail: "x")
        let styling = MarkdownStyler().style(body)
        #expect(styling.runs.reduce(0) { $0 + $1.range.length } == body.utf16.count)
        #expect(styling.runs.allSatisfy { $0.kinds.isEmpty })
    }

    @Test func leadingByteOrderMarkDoesNotHideTheFirstLine() {
        let body = "\u{FEFF}" + Self.nested(300_000, "> ", tail: "x")
        let styling = MarkdownStyler().style(body)
        #expect(styling.runs.reduce(0) { $0 + $1.range.length } == body.utf16.count)
        #expect(styling.runs.allSatisfy { $0.kinds.isEmpty })
    }

    @Test func listNestingBuiltAcrossIndentedLinesStylesWithoutCrashing() {
        let marker = MarkdownStyler.maxContainerDepth
        let body = (0..<10).map { String(repeating: " ", count: 2 * marker * $0) + Self.nested(marker, "- ") }
            .joined(separator: "\n")
        let styling = MarkdownStyler().style(body)
        #expect(styling.runs.reduce(0) { $0 + $1.range.length } == body.utf16.count)
    }

    @Test func listMarkersBeyondTheDepthCapAreLeftUnstyled() {
        let body = Self.nested(MarkdownStyler.maxContainerDepth + 1, "1. ", tail: "x")
        #expect(MarkdownStyler().style(body).runs.allSatisfy { $0.kinds.isEmpty })
    }

    @Test func deepQuotesAtTheCapAreStillStyled() {
        let body = "**bold**\n" + Self.nested(MarkdownStyler.maxContainerDepth, "> ", tail: "x")
        #expect(MarkdownStyler().style(body).runs.contains { !$0.kinds.isEmpty })
    }

    @Test func manyShallowLinesDoNotHitTheDepthCap() {
        let body = String(repeating: "> - quoted item\n", count: 50_000)
        #expect(!MarkdownStyler.exceedsContainerDepth(Array(body.utf8)))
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

    private static let delimiterHeavyBodies: [String] = {
        var bodies: [String] = []
        var paths = ""
        var stars = ""
        var pointers = ""
        for index in 0..<600 {
            paths += "~/dir\(index)\n"
            stars += "a *b\n"
            pointers += "int *p;\n"
        }
        bodies.append(paths)
        bodies.append(stars)
        bodies.append(String(repeating: "_a", count: 600) + "\n")
        bodies.append(String(repeating: "* ", count: 600) + "\n")
        bodies.append(String(repeating: "- ", count: 600) + "\n")
        bodies.append("```c\n" + pointers + "```\n")
        bodies.append("~~~\n" + String(repeating: "*a [b _c ~d\n", count: 600) + "~~~\n")
        bodies.append(String(repeating: "    int *p;\n", count: 600))
        return bodies
    }()

    @Test(arguments: delimiterHeavyBodies)
    func ordinaryTextWithManyDelimitersKeepsItsStyling(_ text: String) {
        let styling = MarkdownStyler().style("# Title\n\n" + text)
        #expect(styling.runs.first?.kinds.isEmpty == false)
    }

    @Test func shortDelimiterRunsAreStillStyled() {
        let styling = MarkdownStyler().style("***bold italic*** and ~~~~x~~~~\n")
        #expect(styling.runs.contains { !$0.kinds.isEmpty })
    }

    @Test func stylingRunsOffTheCallersStack() async {
        let body = Self.nested(300, "> ", tail: "x")
        let styling = await Task { MarkdownStyler().style(body) }.value
        #expect(styling.runs.contains { !$0.kinds.isEmpty })
    }
}
