import Foundation
import Markdown

/// Renders one parsed table into the grid content Visual mode and the PDF rendering both draw.
struct TableCellRenderer {
    let bytes: [UInt8]
    let offsets: TextOffsets

    /// Renders `table`; `cellSources` may list the source bytes of each cell per row, which lets a cell of plain
    /// text skip the walk of its inline nodes.
    func render(_ table: Table, cellSources: [[Range<Int>]] = []) -> PreviewTable {
        let alignments = table.columnAlignments.map { alignment -> PreviewColumnAlignment in
            switch alignment {
            case .center: .center
            case .right: .trailing
            case .left, nil: .leading
            }
        }
        var collector = PreviewRenderer.Collector(bytes: bytes, offsets: offsets)
        collector.isInTableCell = true
        var rows = [renderRow(table.head.children, sources: cellSources.first ?? [], with: &collector)]
        for (index, row) in table.body.children.enumerated() {
            let sources = index + 1 < cellSources.count ? cellSources[index + 1] : []
            rows.append(renderRow(row.children, sources: sources, with: &collector))
        }
        let columns = max(alignments.count, rows.map(\.count).max() ?? 0)
        let emptyCell = PreviewTable.Cell(text: "", runs: [], links: [])
        for index in rows.indices where rows[index].count < columns {
            rows[index].append(contentsOf: repeatElement(emptyCell, count: columns - rows[index].count))
        }
        let padded = alignments + Array(repeating: .leading, count: max(0, columns - alignments.count))
        return PreviewTable(alignments: padded, rows: rows)
    }

    private func renderRow(
        _ cells: some Sequence<Markup>,
        sources: [Range<Int>],
        with collector: inout PreviewRenderer.Collector
    ) -> [PreviewTable.Cell] {
        var rendered: [PreviewTable.Cell] = []
        for (column, cell) in cells.enumerated() {
            if column < sources.count, let plain = plainCell(in: sources[column]) {
                rendered.append(plain)
                continue
            }
            collector.descendInto(cell)
            rendered.append(
                PreviewTable.Cell(
                    text: collector.text,
                    runs: StyleRuns.flatten(spans: collector.spans, length: collector.length),
                    links: collector.links.count > 1
                        ? collector.links.sorted { $0.range.location < $1.range.location } : collector.links
                )
            )
            collector.text = ""
            collector.length = 0
            collector.spans.removeAll(keepingCapacity: true)
            collector.links.removeAll(keepingCapacity: true)
        }
        return rendered
    }

    // A cell without a byte that starts inline markup, an escape, an entity or a bare link displays its source as it
    // is. The cell's source ends are already trimmed of blanks
    private func plainCell(in range: Range<Int>) -> PreviewTable.Cell? {
        guard range.upperBound <= bytes.count, bytes[range].allSatisfy(Self.isPlainByte) else {
            return nil
        }
        let text = String(decoding: bytes[range], as: UTF8.self)
        guard !BareLinkScanner.mayContainLink(text.utf8) else {
            return nil
        }
        let length = text.utf16.count
        let runs = length > 0 ? [StyleRun(range: NSRange(location: 0, length: length), kinds: [])] : []
        return PreviewTable.Cell(text: text, runs: runs, links: [])
    }

    private static func isPlainByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "`"), UInt8(ascii: "["),
            UInt8(ascii: "]"), UInt8(ascii: "<"), UInt8(ascii: ">"), UInt8(ascii: "!"), UInt8(ascii: "&"),
            UInt8(ascii: "\\"), UInt8(ascii: "|"), UInt8(ascii: ":"), UInt8(ascii: "@"):
            false
        default:
            byte >= 0x20 && byte != 0x7F
        }
    }
}
