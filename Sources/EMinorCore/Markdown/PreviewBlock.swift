import Foundation

/// A leaf block of a preview: a paragraph, heading, code block, thematic break or table.
public struct PreviewBlock: Equatable, Sendable {
    public let kind: PreviewBlockKind
    /// The block's UTF-16 range in the display text, without the separator that follows it.
    public let displayRange: NSRange
    /// The block's UTF-16 range in the note body.
    public let sourceRange: NSRange
    /// How many block quotes contain the block.
    public let quoteDepth: Int
    /// How many list items contain the block.
    public let listDepth: Int
    /// The width, in characters of the display text, of the marker the block's first line is indented past; 0 when
    /// the block is not the first of a list item.
    public let markerWidth: Int

    public init(
        kind: PreviewBlockKind,
        displayRange: NSRange,
        sourceRange: NSRange,
        quoteDepth: Int = 0,
        listDepth: Int = 0,
        markerWidth: Int = 0
    ) {
        self.kind = kind
        self.displayRange = displayRange
        self.sourceRange = sourceRange
        self.quoteDepth = quoteDepth
        self.listDepth = listDepth
        self.markerWidth = markerWidth
    }
}
