import Foundation
import Markdown

extension PreviewRenderer.Collector {
    // The table is drawn by the frontend as one object, so its block holds a single placeholder character
    mutating func visitTable(_ table: Table) {
        let index = tables.count
        addBlock(.table(index: index), of: table) { $0.append("\u{FFFC}") }
        tables.append(TableCellRenderer(bytes: bytes, offsets: offsets).render(table))
    }
}
