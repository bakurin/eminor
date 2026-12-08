import Foundation
import Markdown

extension PreviewRenderer {
    /// Builds the display text while walking the parsed document.
    struct Collector: MarkupWalker {
        struct PendingBlock {
            var kind: PreviewBlockKind
            var displayRange: NSRange
            var sourceBytes: Range<Int>
            var quoteDepth: Int
            var markerWidth: Int
            // The lists that contain the block, outermost first, as indices into `listIsTight`
            var lists: [Int]
        }

        // A list marker waits for the first leaf block of its item, which draws it
        struct PendingMarker {
            var text: String
            var kinds: SpanKinds
            var checkbox: PendingCheckbox?
        }

        struct PendingCheckbox {
            var sourceBytes: Range<Int>
            var isChecked: Bool
        }

        struct DrawnCheckbox {
            var displayOffset: Int
            var sourceBytes: Range<Int>
            var isChecked: Bool
        }

        let bytes: [UInt8]
        let offsets: TextOffsets
        var text = ""
        var length = 0
        var spans: [StyleRun] = []
        var links: [LinkSpan] = []
        var pending: [PendingBlock] = []
        var quoteDepth = 0
        var lists: [Int] = []
        var listIsTight: [Bool] = []
        var markers: [PendingMarker] = []
        var checkboxes: [DrawnCheckbox] = []
        var tables: [PreviewTable] = []
        var imageOffsets: [Int] = []
        var isInTableCell = false
        // Above zero inside link text and image alt text, where bare links are not detected
        var linkDepth = 0
        // Source characters of a quoted task item's `[ ] ` still to be dropped from the item's first text
        var literalToSkip = 0

        init(bytes: [UInt8], offsets: TextOffsets) {
            self.bytes = bytes
            self.offsets = offsets
        }

        func document() -> PreviewDocument {
            let bounds =
                pending.flatMap { [$0.sourceBytes.lowerBound, $0.sourceBytes.upperBound] }
                + checkboxes.flatMap { [$0.sourceBytes.lowerBound, $0.sourceBytes.upperBound] }
            let sorted = Set(bounds).sorted()
            let converted = offsets.utf16Offsets(forSortedUTF8Offsets: sorted)
            let utf16Offset = Dictionary(uniqueKeysWithValues: zip(sorted, converted))
            func range(of bytes: Range<Int>) -> NSRange {
                let lower = utf16Offset[bytes.lowerBound] ?? 0
                let upper = utf16Offset[bytes.upperBound] ?? lower
                return NSRange(location: lower, length: upper - lower)
            }
            let blocks = pending.indices.map { index in
                let block = pending[index]
                return PreviewBlock(
                    kind: block.kind,
                    displayRange: block.displayRange,
                    sourceRange: range(of: block.sourceBytes),
                    quoteDepth: block.quoteDepth,
                    listDepth: block.lists.count,
                    markerWidth: block.markerWidth,
                    isSeparatedFromNext: !isInSameTightList(block, index + 1 < pending.count ? pending[index + 1] : nil)
                )
            }
            let drawn = checkboxes.map { checkbox in
                PreviewCheckbox(
                    displayOffset: checkbox.displayOffset,
                    source: TaskCheckbox(range: range(of: checkbox.sourceBytes), isChecked: checkbox.isChecked)
                )
            }
            return PreviewDocument(
                text: text,
                runs: StyleRuns.flatten(spans: spans, length: length),
                blocks: blocks,
                tables: tables,
                links: links.sorted { $0.range.location < $1.range.location },
                checkboxes: drawn,
                imageOffsets: imageOffsets
            )
        }

        // MARK: Building

        mutating func append(_ string: String) {
            text += string
            length += string.utf16.count
        }

        mutating func addSpan(_ kinds: SpanKinds, from start: Int) {
            guard length > start else {
                return
            }
            spans.append(StyleRun(range: NSRange(location: start, length: length - start), kinds: kinds))
        }

        mutating func addBlock(_ kind: PreviewBlockKind, of markup: Markup, build: (inout Collector) -> Void) {
            if !pending.isEmpty {
                append("\n")
            }
            let start = length
            let markerWidth = drawMarkers()
            build(&self)
            if quoteDepth > 0 {
                addSpan(.blockquote, from: start)
            }
            pending.append(
                PendingBlock(
                    kind: kind,
                    displayRange: NSRange(location: start, length: length - start),
                    sourceBytes: sourceBytes(of: markup),
                    quoteDepth: quoteDepth,
                    markerWidth: markerWidth,
                    lists: lists
                )
            )
        }

        private func isInSameTightList(_ block: PendingBlock, _ next: PendingBlock?) -> Bool {
            guard let next else {
                return false
            }
            let common = zip(block.lists, next.lists).prefix { $0 == $1 }.last?.0
            return common.map { listIsTight[$0] } ?? false
        }

        func sourceBytes(of markup: Markup) -> Range<Int> {
            guard let range = markup.range else {
                return 0..<0
            }
            let lower = offset(of: range.lowerBound)
            var upper = min(max(lower, offset(of: range.upperBound)), bytes.count)
            // The parser ends a setext heading at the start of the next line
            while upper > lower, bytes[upper - 1] == UInt8(ascii: "\n") || bytes[upper - 1] == UInt8(ascii: "\r") {
                upper -= 1
            }
            return lower..<upper
        }

        func offset(of location: SourceLocation) -> Int {
            offsets.utf8Offset(line: location.line, column: location.column)
        }
    }
}
