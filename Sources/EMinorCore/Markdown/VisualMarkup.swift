import Foundation

/// What Visual needs to know about a note body beyond its style runs: the elements with their markers, the
/// multi-line blocks, and the constructs it does not draw.
///
/// All ranges are UTF-16 ranges of the body.
public struct VisualMarkup: Equatable, Sendable {
    /// Sorted by start.
    public let elements: [VisualElement]
    /// Sorted by start.
    public let blocks: [VisualBlock]
    /// The tables Visual draws as grids, sorted by start; each has a block of kind `table`.
    public let tables: [VisualTable]
    /// Sorted, non-overlapping ranges that Visual always shows as source: constructs it does not draw, and a whole
    /// body that was not parsed.
    public let sourceOnly: [NSRange]

    public init(
        elements: [VisualElement] = [],
        blocks: [VisualBlock] = [],
        tables: [VisualTable] = [],
        sourceOnly: [NSRange] = []
    ) {
        self.elements = elements
        self.blocks = blocks
        self.tables = tables
        self.sourceOnly = sourceOnly
    }

    /// The markup of a body that was not parsed: every character is source.
    public static func unparsed(utf16Length: Int) -> VisualMarkup {
        VisualMarkup(sourceOnly: utf16Length > 0 ? [NSRange(location: 0, length: utf16Length)] : [])
    }
}
