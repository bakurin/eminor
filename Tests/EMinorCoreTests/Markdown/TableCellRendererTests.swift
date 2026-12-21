import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct TableCellRendererTests {
    private static let cellTexts = [
        "a", "alpha beta", "é ü 日本", "😀 x", "", "a  b", "1.5", "50%", "# not heading", "- not list", "\"quoted\"",
        "**bold**", "`code`", "_em_", "~~s~~", "[l](https://x.y)", "a\\|b", "&amp; &copy;", "<b>x</b>", "![i](u.png)",
        "www.example.org", "a@b.co", "https://x.y/z", "x:y", "\\*lit\\*", "a\tb", "a\u{1}b", "*", "_", "~", "`", "<",
        "snake_case",
        "&", " padded ", "a\u{A0}b", "AT&T;", "1. step", "> quote", "+ plus", "[a]: b",
    ]

    private static func body(seed: UInt64, lineEnding: String = "\n") -> String {
        var generator = SeededGenerator(seed: seed)
        let columns = Int.random(in: 1...4, using: &generator)
        let alignments = ["---", ":--", "--:", ":-:"]
        func row(_ count: Int) -> String {
            let cells = (0..<count).map { _ in cellTexts.randomElement(using: &generator) ?? "" }
            let line = cells.joined(separator: " | ")
            switch Int.random(in: 0...3, using: &generator) {
            case 0: return line
            case 1: return "| " + line
            case 2: return line + " |"
            default: return "| " + line + " |"
            }
        }
        var lines = [row(columns)]
        lines.append(
            "| "
                + (0..<columns).map { _ in alignments.randomElement(using: &generator) ?? "---" }.joined(
                    separator: " | "
                )
                + " |"
        )
        for _ in 0..<Int.random(in: 0...6, using: &generator) {
            lines.append(row(Int.random(in: 0...(columns + 1), using: &generator)))
        }
        let prefix = ["", "text\n\n", "text\n"].randomElement(using: &generator) ?? ""
        return prefix + lines.joined(separator: lineEnding) + lineEnding
    }

    @Test(arguments: ["\n", "\r\n"])
    func gridContentFromTheStylerEqualsThePreviewRendersContent(lineEnding: String) {
        var compared = 0
        for seed in 0..<400 {
            let body = Self.body(seed: UInt64(seed), lineEnding: lineEnding)
            let styled = MarkdownStyler().style(body).visual.tables.map(\.content)
            let previewed = PreviewRenderer().render(body).tables
            #expect(styled == previewed, "\(body.debugDescription)")
            compared += styled.count
        }
        #expect(compared > 300)
    }

    @Test(arguments: ["a b", "é 日本", "50%", "", "# x", "\"q\"", "1.5"])
    func aPlainCellIsItsSource(_ text: String) {
        let body = "| h |\n|---|\n| \(text) |\n"
        let content = MarkdownStyler().style(body).visual.tables.first?.content
        let length = text.utf16.count
        #expect(content?.rows[1][0].text == text)
        #expect(
            content?.rows[1][0].runs
                == (length > 0 ? [StyleRun(range: NSRange(location: 0, length: length), kinds: [])] : [])
        )
        #expect(content?.rows[1][0].links.isEmpty == true)
    }

    @Test func aBareLinkInACellIsStillLinked() {
        let content = MarkdownStyler().style("| h |\n|---|\n| see www.x.org |\n").visual.tables.first?.content
        #expect(content?.rows[1][0].links.map(\.destination) == ["http://www.x.org"])
    }
}
