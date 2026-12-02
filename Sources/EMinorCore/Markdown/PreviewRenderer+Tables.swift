import Foundation
import Markdown

extension PreviewRenderer.Collector {
    // The table is drawn by the frontend as one object, so its block holds a single placeholder character
    mutating func visitTable(_ table: Table) {
        let index = tables.count
        addBlock(.table(index: index), of: table) { $0.append("\u{FFFC}") }
        tables.append(renderTable(table))
    }

    private func renderTable(_ table: Table) -> PreviewTable {
        let alignments = table.columnAlignments.map { alignment -> PreviewColumnAlignment in
            switch alignment {
            case .center: .center
            case .right: .trailing
            case .left, nil: .leading
            }
        }
        let sourceRows = [Array(table.head.cells)] + table.body.rows.map { Array($0.cells) }
        let columns = max(alignments.count, sourceRows.map(\.count).max() ?? 0)
        let rows = sourceRows.map { cells in
            (0..<columns).map { column in
                column < cells.count ? renderCell(cells[column]) : PreviewTable.Cell(text: "", runs: [], links: [])
            }
        }
        let padded = alignments + Array(repeating: .leading, count: max(0, columns - alignments.count))
        return PreviewTable(alignments: padded, rows: rows)
    }

    private func renderCell(_ cell: Table.Cell) -> PreviewTable.Cell {
        var inner = PreviewRenderer.Collector(bytes: bytes, offsets: offsets)
        inner.isInTableCell = true
        inner.descendInto(cell)
        return PreviewTable.Cell(
            text: inner.text,
            runs: StyleRuns.flatten(spans: inner.spans, length: inner.length),
            links: inner.links.sorted { $0.range.location < $1.range.location }
        )
    }
}
