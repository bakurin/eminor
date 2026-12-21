import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    struct ByteTable {
        var content: PreviewTable
        var cells: [[Range<Int>]]
    }

    struct ConvertedTable {
        var lines: [NSRange]
        var cells: [[NSRange]]
    }

    // Sorting and deduplicating the offsets like the other ranges costs more than the walk itself on a table-heavy
    // note, so this relies on them already ascending
    func convertedTables() -> [Int: ConvertedTable] {
        var boundaries: [Int] = []
        for block in blocks {
            if let table = block.table {
                for (index, line) in block.lines.enumerated() {
                    boundaries.append(line.lowerBound)
                    if let row = Self.row(ofLine: index) {
                        for cell in table.cells[row] {
                            boundaries.append(cell.lowerBound)
                            boundaries.append(cell.upperBound)
                        }
                    }
                }
                boundaries.append(block.lines[block.lines.count - 1].upperBound)
            }
        }
        guard !boundaries.isEmpty else {
            return [:]
        }
        let converted = offsets.utf16Offsets(forSortedUTF8Offsets: boundaries)
        var cursor = 0
        func next() -> Int {
            defer { cursor += 1 }
            return converted[cursor]
        }
        var tables: [Int: ConvertedTable] = [:]
        for (blockIndex, block) in blocks.enumerated() {
            guard let table = block.table else {
                continue
            }
            var lines: [NSRange] = []
            var rows: [[NSRange]] = []
            var lower = next()
            for index in block.lines.indices {
                if let row = Self.row(ofLine: index) {
                    rows.append(
                        table.cells[row].map { _ in
                            let start = next()
                            let end = next()
                            return NSRange(location: start, length: end - start)
                        }
                    )
                }
                let upper = index + 1 < block.lines.count ? next() : converted[cursor]
                lines.append(NSRange(location: lower, length: upper - lower))
                lower = upper
            }
            cursor += 1
            tables[blockIndex] = ConvertedTable(lines: lines, cells: rows)
        }
        return tables
    }

    // The delimiter row, the second line of a table, has no cells
    private static func row(ofLine index: Int) -> Int? {
        switch index {
        case 0: 0
        case 1: nil
        default: index - 1
        }
    }

    // The parser's table range starts at a paragraph line directly above the header and reports the header row on
    // that line, so the exact lines come from the delimiter row, which is the first line that looks like one
    mutating func visitTable(_ table: Table) {
        guard let range = table.range else {
            return
        }
        let columns = table.columnAlignments.count
        let last = lastContentLine(of: range)
        let first = firstTableLine(from: range.lowerBound.line, last: last, columns: columns)
        for line in first...last {
            coveredLines.insert(line)
        }
        let rowLines = [first] + (last > first + 1 ? Array((first + 2)...last) : [])
        guard quoteDepth == 0, listItemDepth == 0, columns > 0 else {
            addSourceOnlyTable(first: first, last: last, range: range)
            return
        }
        let found = rowLines.map { tableCellRanges(line: $0) }
        let content = TableCellRenderer(bytes: bytes, offsets: offsets).render(table, cellSources: found)
        guard rowLines.count == content.rows.count else {
            addSourceOnlyTable(first: first, last: last, range: range)
            return
        }
        let columnCount = content.rows.first?.count ?? 0
        let cells = rowLines.indices.map { row in
            let empty = lineEnd(rowLines[row])..<lineEnd(rowLines[row])
            return (0..<columnCount).map { $0 < found[row].count ? found[row][$0] : empty }
        }
        blocks.append(
            ByteBlock(
                kind: .table,
                lines: (first...last).map { lineStart($0)..<lineStart($0 + 1) },
                table: ByteTable(content: content, cells: cells)
            )
        )
    }

    private mutating func addSourceOnlyTable(first: Int, last: Int, range: SourceRange) {
        let tableStart = min(lineStart(first) + range.lowerBound.column - 1, lineEnd(first))
        // A list item keeps its bullet, but quote markers are source on every line of the table or on none
        let isQuotePrefix = bytes[lineStart(first)..<tableStart].allSatisfy {
            Line.isSpaceOrTab($0) || $0 == UInt8(ascii: ">")
        }
        let start = isQuotePrefix ? lineStart(first) : tableStart
        addSourceOnly(range: start..<lineEnd(last))
    }

    private func firstTableLine(from candidate: Int, last: Int, columns: Int) -> Int {
        guard candidate < last else {
            return candidate
        }
        for delimiter in (candidate + 1)...last where isDelimiterRow(line: delimiter, columns: columns) {
            return delimiter - 1
        }
        return candidate
    }

    private func isDelimiterRow(line: Int, columns: Int) -> Bool {
        let cells = tableCellRanges(line: line)
        return cells.count == columns && cells.allSatisfy { isDelimiterCell(bytes[$0]) }
    }

    private func isDelimiterCell(_ cell: ArraySlice<UInt8>) -> Bool {
        var dashes = cell[...]
        if dashes.first == UInt8(ascii: ":") {
            dashes = dashes.dropFirst()
        }
        if dashes.last == UInt8(ascii: ":") {
            dashes = dashes.dropLast()
        }
        return !dashes.isEmpty && dashes.allSatisfy { $0 == UInt8(ascii: "-") }
    }

    // The cells of a row, without the pipes around them and the blanks at their ends. A pipe preceded by a backslash
    // belongs to the cell
    func tableCellRanges(line: Int) -> [Range<Int>] {
        let end = lineEnd(line)
        var position = skipBlanks(from: lineStart(line), before: end)
        if position < end, byte(at: position) == UInt8(ascii: "|") {
            position += 1
        }
        guard skipBlanks(from: position, before: end) < end else {
            return []
        }
        var cells: [Range<Int>] = []
        while true {
            var cursor = position
            while cursor < end, byte(at: cursor) != UInt8(ascii: "|") {
                cursor += byte(at: cursor) == UInt8(ascii: "\\") && byte(at: cursor + 1) == UInt8(ascii: "|") ? 2 : 1
            }
            cursor = min(cursor, end)
            let lower = skipBlanks(from: position, before: cursor)
            var upper = cursor
            while upper > lower, isBlank(at: upper - 1) {
                upper -= 1
            }
            cells.append(lower..<upper)
            position = cursor + 1
            guard cursor < end, skipBlanks(from: position, before: end) < end else {
                return cells
            }
        }
    }
}
