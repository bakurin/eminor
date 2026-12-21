import Foundation

/// A table that Visual draws as a grid, with where each of its cells lives in the note.
///
/// All ranges are UTF-16 ranges of the body.
public struct VisualTable: Equatable, Sendable {
    /// One cell of the table.
    public struct Cell: Equatable, Sendable {
        /// The cell's text without the pipes around it and without the blanks at its ends. An empty cell has an empty
        /// range.
        public let sourceRange: NSRange

        /// A cell with the source range of its text.
        public init(sourceRange: NSRange) {
            self.sourceRange = sourceRange
        }
    }

    /// The identity of the table's block.
    public let blockID: VisualID
    /// The header row's line, including its line break.
    public let firstLine: NSRange
    /// The last row's line, including its line break, if it has one.
    public let lastLine: NSRange
    /// What the grid draws; the same content the PDF rendering draws for this table.
    public let content: PreviewTable
    /// The source of each cell, per row of `content`. A row with fewer cells than the table has columns gets empty
    /// cells at the end of its line.
    public let cells: [[Cell]]

    /// A table over its source ranges, with `cells` laid out per row of `content`.
    public init(blockID: VisualID, firstLine: NSRange, lastLine: NSRange, content: PreviewTable, cells: [[Cell]]) {
        self.blockID = blockID
        self.firstLine = firstLine
        self.lastLine = lastLine
        self.content = content
        self.cells = cells
    }

    /// The UTF-16 offset in `body` of the source character that a displayed character of a cell comes from.
    ///
    /// `displayedOffset` is a UTF-16 offset in the cell's displayed text; the end of the text maps to the end of the
    /// cell's source. Returns `nil` when the cell does not exist or `body` is not the text the table was read from.
    public func sourceOffset(forDisplayed displayedOffset: Int, inCell cell: (row: Int, column: Int), body: String)
        -> Int?
    {
        guard cells.indices.contains(cell.row), cells[cell.row].indices.contains(cell.column),
            content.rows.indices.contains(cell.row), content.rows[cell.row].indices.contains(cell.column)
        else {
            return nil
        }
        let sourceRange = cells[cell.row][cell.column].sourceRange
        guard let range = TextOffsets(body).range(for: sourceRange) else {
            return nil
        }
        let displayed = content.rows[cell.row][cell.column].text
        let offsets = TableCellSourceMapper.utf16Offsets(of: displayed, inSource: String(body[range]))
        let clamped = min(max(displayedOffset, 0), offsets.count - 1)
        return sourceRange.location + offsets[clamped]
    }
}
