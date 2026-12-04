import Foundation
import Markdown

/// Turns a note body into style runs, task checkboxes and links.
public struct MarkdownStyler: Sendable {
    public init() {}

    /// Styles a note body; the result depends only on `body`.
    ///
    /// Tables, HTML, escapes and wiki links are left unstyled. Parsing runs on a thread with a large stack so deeply
    /// nested input cannot overflow it. A body with a line that opens more than 20,000 block containers, or one whose
    /// thread cannot be created, is returned unstyled.
    public func style(_ body: String) -> MarkdownStyling {
        let source = MarkdownDocumentParser.source(of: body)
        let unstyled = MarkdownStyling(
            runs: StyleRuns.flatten(spans: [], length: source.utf16Length),
            checkboxes: [],
            links: []
        )
        let styling = MarkdownDocumentParser.withDocument(source) { document in
            var collector = SpanCollector(bytes: source.bytes, offsets: source.offsets)
            collector.visit(document)
            return collector.styling(utf16Length: source.utf16Length)
        }
        return styling ?? unstyled
    }
}

extension MarkdownStyler {
    /// Collects spans in UTF-8 offsets while walking the parsed document.
    struct SpanCollector: MarkupWalker {
        struct ByteSpan {
            var range: Range<Int>
            var kinds: SpanKinds
        }

        struct ByteCheckbox {
            var range: Range<Int>
            var isChecked: Bool
        }

        struct ByteLink {
            var range: Range<Int>
            var destination: String
        }

        let bytes: [UInt8]
        let offsets: TextOffsets
        var spans: [ByteSpan] = []
        var checkboxes: [ByteCheckbox] = []
        var links: [ByteLink] = []
        var quoteDepth = 0
        var linkDepth = 0

        init(bytes: [UInt8], offsets: TextOffsets) {
            self.bytes = bytes
            self.offsets = offsets
        }

        func styling(utf16Length: Int) -> MarkdownStyling {
            let ranges = spans.map(\.range) + links.map(\.range) + checkboxes.map(\.range)
            let sorted = Set(ranges.flatMap { [$0.lowerBound, $0.upperBound] }).sorted()
            let converted = offsets.utf16Offsets(forSortedUTF8Offsets: sorted)
            let utf16Offset = Dictionary(uniqueKeysWithValues: zip(sorted, converted))

            func utf16Range(_ range: Range<Int>) -> NSRange {
                let lower = utf16Offset[range.lowerBound] ?? 0
                let upper = utf16Offset[range.upperBound] ?? lower
                return NSRange(location: lower, length: upper - lower)
            }

            let runs = StyleRuns.flatten(
                spans: spans.map { StyleRun(range: utf16Range($0.range), kinds: $0.kinds) },
                length: utf16Length
            )
            let styledCheckboxes =
                checkboxes
                .map { TaskCheckbox(range: utf16Range($0.range), isChecked: $0.isChecked) }
                .sorted { $0.range.location < $1.range.location }
            var styledLinks: [LinkSpan] = []
            for link in links.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
                let range = utf16Range(link.range)
                if let last = styledLinks.last, range.location < NSMaxRange(last.range) {
                    continue
                }
                styledLinks.append(LinkSpan(range: range, destination: link.destination))
            }
            return MarkdownStyling(runs: runs, checkboxes: styledCheckboxes, links: styledLinks)
        }
    }
}
