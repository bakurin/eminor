import Foundation
import Markdown

extension PreviewRenderer.Collector {
    mutating func visitParagraph(_ paragraph: Paragraph) {
        addBlock(.paragraph, of: paragraph) { $0.descendInto(paragraph) }
    }

    mutating func visitHeading(_ heading: Heading) {
        addBlock(.heading(level: heading.level), of: heading) { collector in
            let start = collector.length
            collector.descendInto(heading)
            collector.addSpan(.heading(level: heading.level), from: start)
        }
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        addBlock(.codeBlock, of: codeBlock) { $0.appendCode(codeBlock) }
    }

    mutating func visitHTMLBlock(_ html: HTMLBlock) {
        let lines = LineIterator(html.rawHTML[...]).map { String($0.content) }
        addBlock(.paragraph, of: html) { $0.append(lines.joined(separator: PreviewDocument.lineBreak)) }
    }

    // The rule is drawn by the frontend, so the block has no text of its own
    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) {
        addBlock(.thematicBreak, of: thematicBreak) { _ in }
    }
}
