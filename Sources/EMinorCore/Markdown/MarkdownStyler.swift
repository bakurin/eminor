import Foundation
import Markdown

/// Turns a note body into style runs, task checkboxes and links.
public struct MarkdownStyler: Sendable {
    public init() {}

    /// Styles a note body; the result depends only on `body`.
    ///
    /// A lone `-` under a line of text is styled as text, not as the underline of a setext heading, because it is an
    /// empty list item being typed. Tables, HTML, escapes and wiki links are left unstyled. Parsing runs on a thread with a large stack so deeply
    /// nested input cannot overflow it. A body with a line that opens more than 20,000 block containers, or one whose
    /// thread cannot be created, is returned unstyled.
    public func style(_ body: String) -> MarkdownStyling {
        let source = MarkdownDocumentParser.source(of: body)
        let styling = MarkdownDocumentParser.withDocument(source, readsLoneDashAsText: true) { document in
            var collector = SpanCollector(bytes: source.bytes, offsets: source.offsets)
            collector.visit(document)
            return collector.styling(utf16Length: source.utf16Length)
        }
        guard let styling else {
            return MarkdownStyling(
                runs: StyleRuns.flatten(spans: [], length: source.utf16Length),
                checkboxes: [],
                links: [],
                visual: .unparsed(utf16Length: source.utf16Length),
                display: VisualDisplay(utf16Length: source.utf16Length)
            )
        }
        return MarkdownStyling(
            runs: styling.runs,
            checkboxes: styling.checkboxes,
            links: styling.links,
            visual: styling.visual,
            display: VisualDisplay(markup: styling.visual, body: body)
        )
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

        struct ByteElement {
            var kind: VisualElement.Kind
            var range: Range<Int>
            var markers: [Range<Int>]
            var content: Range<Int>
            var showsSource: Bool
            var textStart: Int?
            var checkbox: Range<Int>?
        }

        struct ByteBlock {
            var kind: VisualBlock.Kind
            var lines: [Range<Int>]
            var showsSource = false
            var table: ByteTable?
        }

        let bytes: [UInt8]
        let offsets: TextOffsets
        var elements: [ByteElement] = []
        var sourceOnly: [Range<Int>] = []
        var spans: [ByteSpan] = []
        var checkboxes: [ByteCheckbox] = []
        var links: [ByteLink] = []
        var blocks: [ByteBlock] = []
        // The lines that belong to a block the parser kept, so a line it consumed (a link reference definition) shows
        var coveredLines: Set<Int> = []
        var quoteDepth = 0
        var deepestQuote = 0
        var listDepth = 0
        var listItemDepth = 0
        var linkDepth = 0

        init(bytes: [UInt8], offsets: TextOffsets) {
            self.bytes = bytes
            self.offsets = offsets
        }

        func styling(utf16Length: Int) -> MarkdownStyling {
            let allSourceOnly = sourceOnly + linkReferenceDefinitionRanges()
            let elementRanges = elements.flatMap {
                [$0.range, $0.content] + $0.markers + [$0.checkbox, $0.textStart.map { $0..<$0 }].compactMap { $0 }
            }
            let ranges =
                spans.map(\.range) + links.map(\.range) + checkboxes.map(\.range) + elementRanges + allSourceOnly
                + blocks.filter { $0.table == nil }.flatMap(\.lines)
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
            let structure = visualBlocksAndTables(utf16Range: utf16Range, convertedTables: convertedTables())
            return MarkdownStyling(
                runs: runs,
                checkboxes: styledCheckboxes,
                links: styledLinks,
                visual: VisualMarkup(
                    elements: visualElements(utf16Range: utf16Range, blocks: structure.blocks),
                    blocks: structure.blocks,
                    tables: structure.tables,
                    sourceOnly: mergedSourceOnly(allSourceOnly, utf16Range: utf16Range)
                )
            )
        }

        private func visualElements(utf16Range: (Range<Int>) -> NSRange, blocks visualBlocks: [VisualBlock])
            -> [VisualElement]
        {
            // An outer element comes before the elements inside it that start at the same place
            let ordered = elements.enumerated().sorted {
                let (left, right) = ($0.element.range, $1.element.range)
                if left.lowerBound != right.lowerBound {
                    return left.lowerBound < right.lowerBound
                }
                return left.upperBound != right.upperBound ? left.upperBound > right.upperBound : $0.offset < $1.offset
            }
            var identities = VisualElementIdentities(blocks: visualBlocks)
            return ordered.map { entry in
                let range = utf16Range(entry.element.range)
                return VisualElement(
                    kind: visualKind(of: entry.element, utf16Range: utf16Range),
                    range: range,
                    markerRanges: entry.element.markers.map(utf16Range),
                    contentRange: utf16Range(entry.element.content),
                    textStart: entry.element.textStart.map { utf16Range($0..<$0).location },
                    showsSource: entry.element.showsSource,
                    id: identities.next(forElementAt: range)
                )
            }
        }

        private func mergedSourceOnly(_ ranges: [Range<Int>], utf16Range: (Range<Int>) -> NSRange) -> [NSRange] {
            var merged: [Range<Int>] = []
            for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if let last = merged.last, range.lowerBound <= last.upperBound {
                    merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
                } else {
                    merged.append(range)
                }
            }
            return merged.map(utf16Range)
        }
    }
}
