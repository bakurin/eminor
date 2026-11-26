import Foundation
import Markdown

/// Turns a note body into style runs, task checkboxes and links.
public struct MarkdownStyler: Sendable {
    public init() {}

    /// Styles a note body; the result depends only on `body`.
    ///
    /// Tables, HTML, escapes and wiki links are left unstyled. Parsing runs on a thread with a large stack so deeply
    /// nested input cannot overflow it. A body with a line that opens more than `maxContainerDepth` containers, or
    /// one whose thread cannot be created, is returned unstyled.
    public func style(_ body: String) -> MarkdownStyling {
        var text = body
        text.makeContiguousUTF8()
        let bytes = Array(text.utf8)
        let offsets = TextOffsets(text)
        let utf16Length = text.utf16.count
        let unstyled = MarkdownStyling(
            runs: StyleRuns.flatten(spans: [], length: utf16Length),
            checkboxes: [],
            links: []
        )
        let parseBytes = Self.parseBytes(bytes)
        if Self.exceedsContainerDepth(parseBytes) {
            return unstyled
        }
        let parseText = String(decoding: parseBytes, as: UTF8.self)
        let styling = LargeStack.run {
            let document = Document(parsing: parseText, options: [.disableSmartOpts])
            var collector = SpanCollector(bytes: bytes, offsets: offsets)
            collector.visit(document)
            return collector.styling(utf16Length: utf16Length)
        }
        return styling ?? unstyled
    }

    // Every replacement keeps the byte length, so the parser's columns index the original bytes. A lone CR would
    // start a line for the parser but is ordinary content everywhere else, and a NUL would grow to three bytes
    private static func parseBytes(_ bytes: [UInt8]) -> [UInt8] {
        var result = bytes
        for index in result.indices {
            switch result[index] {
            case 0:
                result[index] = UInt8(ascii: " ")
            case UInt8(ascii: "\r") where index + 1 == result.count || result[index + 1] != UInt8(ascii: "\n"):
                result[index] = UInt8(ascii: " ")
            default:
                break
            }
        }
        return result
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

        init(bytes: [UInt8], offsets: TextOffsets) {
            self.bytes = bytes
            self.offsets = offsets
        }

        func styling(utf16Length: Int) -> MarkdownStyling {
            var endpoints = Set<Int>()
            for span in spans {
                endpoints.insert(span.range.lowerBound)
                endpoints.insert(span.range.upperBound)
            }
            for link in links {
                endpoints.insert(link.range.lowerBound)
                endpoints.insert(link.range.upperBound)
            }
            for checkbox in checkboxes {
                endpoints.insert(checkbox.range.lowerBound)
                endpoints.insert(checkbox.range.upperBound)
            }
            let sorted = endpoints.sorted()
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
