import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    mutating func visitText(_ text: Text) {
        if let sourceRange = text.range {
            let lower = offset(of: sourceRange.lowerBound)
            let upper = min(offset(of: sourceRange.upperBound), bytes.count)
            if lower < upper {
                addSourceOnlyConstructs(in: lower..<upper)
            }
        }
        guard linkDepth == 0, let range = trustedRange(of: text) else {
            return
        }
        for link in BareLinkScanner.links(in: bytes[range]) {
            addInlineSpans(.link, range: link.range)
            links.append(ByteLink(range: link.range, destination: link.destination))
        }
    }

    // A text node is scanned only when its source reads the same as its string, so a link is never painted on the
    // wrong characters: escapes, entities and ranges the parser shifted fail the comparison. A hard break pads the
    // range with the blanks that end the line
    private func trustedRange(of text: Text) -> Range<Int>? {
        guard let sourceRange = text.range else {
            return nil
        }
        let lower = offset(of: sourceRange.lowerBound)
        let upper = offset(of: sourceRange.upperBound)
        guard lower < upper, upper <= bytes.count else {
            return nil
        }
        let expected = Array(text.string.utf8)
        let end = lower + expected.count
        guard end <= upper, bytes[lower..<end].elementsEqual(expected),
            bytes[end..<upper].allSatisfy({ Line.isSpaceOrTab($0) })
        else {
            return nil
        }
        return lower..<end
    }
}
