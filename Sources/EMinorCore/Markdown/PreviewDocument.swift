import Foundation

/// A note body laid out for reading: display text without markdown markers, plus the structure a frontend needs to
/// draw it, to follow links, to toggle checkboxes and to map positions back to the body.
///
/// All ranges and offsets are in UTF-16 code units.
public struct PreviewDocument: Equatable, Sendable {
    /// The character that stands for a line break inside a block (U+2028), so `\n` always separates blocks.
    public static let lineBreak = "\u{2028}"
    static let lineBreakUnit: UInt16 = 0x2028

    /// The text to show. Blocks are separated by one `\n`; line breaks inside a block are `lineBreak`.
    public let text: String
    /// Contiguous runs covering all of `text`.
    public let runs: [StyleRun]
    /// The leaf blocks in order; their display ranges do not overlap.
    public let blocks: [PreviewBlock]
    public let tables: [PreviewTable]
    /// Links over `text`, sorted and non-overlapping.
    public let links: [LinkSpan]
    public let checkboxes: [PreviewCheckbox]
    /// Offsets in `text` of the symbols standing for images; other U+FFFC characters are the note's own.
    public let imageOffsets: [Int]

    public init(
        text: String,
        runs: [StyleRun],
        blocks: [PreviewBlock],
        tables: [PreviewTable] = [],
        links: [LinkSpan] = [],
        checkboxes: [PreviewCheckbox] = [],
        imageOffsets: [Int] = []
    ) {
        self.text = text
        self.runs = runs
        self.blocks = blocks
        self.tables = tables
        self.links = links
        self.checkboxes = checkboxes
        self.imageOffsets = imageOffsets
    }

    /// The text to put on a pasteboard for a range of `text`: line breaks as `\n`, a checkbox as `☐` or `☑`, an image
    /// as its alt text, and a table, when the range holds its symbol, as its rows with tab-separated cells. The range
    /// is clamped to `text`.
    public func plainText(in range: NSRange) -> String {
        let units = Array(text.utf16)
        let lower = min(max(range.location, 0), units.count)
        let upper = min(max(NSMaxRange(range), lower), units.count)
        guard lower < upper else {
            return ""
        }
        var replacements: [Int: [UInt16]] = [:]
        for checkbox in checkboxes {
            replacements[checkbox.displayOffset] = Array((checkbox.source.isChecked ? "☑" : "☐").utf16)
        }
        for block in blocks {
            guard case .table(let index) = block.kind, tables.indices.contains(index), block.displayRange.length > 0
            else {
                continue
            }
            replacements[NSMaxRange(block.displayRange) - 1] = Array(tables[index].plainText.utf16)
        }
        let images = Set(imageOffsets)
        var result: [UInt16] = []
        result.reserveCapacity(upper - lower)
        for offset in lower..<upper {
            if let replacement = replacements[offset] {
                result += replacement
            } else if units[offset] == Self.lineBreakUnit {
                result.append(0x0A)
            } else if images.contains(offset) {
                // The image symbol has no text of its own, so the copy keeps only the alt text
                continue
            } else {
                result.append(units[offset])
            }
        }
        return String(decoding: result, as: UTF16.self)
    }
}
