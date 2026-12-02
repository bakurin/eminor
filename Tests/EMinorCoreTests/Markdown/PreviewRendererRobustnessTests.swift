import EMinorTestSupport
import Foundation
import Testing

@testable import EMinorCore

struct PreviewRendererRobustnessTests {
    private static func body(seed: UInt64) -> String {
        var generator = SeededGenerator(seed: seed)
        let count = Int.random(in: 1...40, using: &generator)
        var body = ""
        for _ in 0..<count {
            body += MarkdownStylerRobustnessTests.fragments.randomElement(using: &generator) ?? ""
        }
        return body
    }

    // Returns a description of the first broken invariant, or nil
    private func violation(in body: String) -> String? {
        let document = PreviewRenderer().render(body)
        let textLength = document.text.utf16.count
        let bodyLength = body.utf16.count

        if PreviewRenderer().render(body) != document {
            return "rendering is not deterministic"
        }

        var position = 0
        for run in document.runs {
            if run.range.location != position || run.range.length <= 0 {
                return "runs are not contiguous at \(position)"
            }
            position = NSMaxRange(run.range)
        }
        if position != textLength {
            return "runs end at \(position), not \(textLength)"
        }

        var previousEnd = 0
        for (index, block) in document.blocks.enumerated() {
            let display = block.displayRange
            if display.location < previousEnd || display.location < 0 || NSMaxRange(display) > textLength {
                return "block \(index) display range \(display) is out of order or outside the text"
            }
            let source = block.sourceRange
            if source.location < 0 || source.length < 0 || NSMaxRange(source) > bodyLength {
                return "block \(index) source range \(source) is outside the body"
            }
            if case .table(let table) = block.kind, !document.tables.indices.contains(table) {
                return "block \(index) names a missing table"
            }
            previousEnd = NSMaxRange(display)
        }

        for link in document.links where link.range.location < 0 || NSMaxRange(link.range) > textLength {
            return "link range \(link.range) is outside the text"
        }
        for checkbox in document.checkboxes {
            let source = checkbox.source.range
            if checkbox.displayOffset < 0 || checkbox.displayOffset >= textLength {
                return "checkbox display offset \(checkbox.displayOffset) is outside the text"
            }
            if source.location < 0 || NSMaxRange(source) > bodyLength {
                return "checkbox source range \(source) is outside the body"
            }
        }
        for table in document.tables {
            for row in table.rows {
                if row.count != table.alignments.count {
                    return "a table row has \(row.count) cells for \(table.alignments.count) columns"
                }
                for cell in row where cell.runs.reduce(0, { $0 + $1.range.length }) != cell.text.utf16.count {
                    return "cell runs do not cover the cell text"
                }
            }
        }
        _ = document.plainText(in: NSRange(location: 0, length: textLength))
        return nil
    }

    @Test(arguments: 0..<300)
    func randomBodiesKeepTheInvariants(_ seed: Int) {
        let body = Self.body(seed: UInt64(seed))
        #expect(violation(in: body) == nil, "body: \(body.debugDescription)")
    }

    @Test(arguments: MarkdownStylerRobustnessTests.ExtremeBody.allCases)
    func extremelyNestedBodiesRenderWithoutCrashing(_ extreme: MarkdownStylerRobustnessTests.ExtremeBody) {
        let document = PreviewRenderer().render(extreme.text)
        #expect(document.runs.reduce(0) { $0 + $1.range.length } == document.text.utf16.count)
    }

    @Test func bodyAtTheNestingLimitIsRendered() {
        let body = MarkdownStylerRobustnessTests.nested(MarkdownDocumentParser.maxContainerDepth, "> ", tail: "x")
        let document = PreviewRenderer().render(body)
        expectSameBytes(document.text, "x")
        #expect(document.blocks.first?.quoteDepth == MarkdownDocumentParser.maxContainerDepth)
    }

    @Test func oneLevelBeyondTheLimitFallsBackToOneParagraph() {
        let body = MarkdownStylerRobustnessTests.nested(MarkdownDocumentParser.maxContainerDepth + 1, "> ", tail: "x")
        let document = PreviewRenderer().render(body)
        expectSameBytes(document.text, body)
        #expect(document.blocks.map(\.kind) == [.paragraph])
        #expect(document.blocks.first?.displayRange == NSRange(location: 0, length: body.utf16.count))
    }
}
