import Foundation

/// The rules for `Return` in quotes and tables and for `↓` out of a fenced code block. Each returns `nil` when the key
/// keeps its ordinary behaviour.
///
/// The structure is read from the text itself, never from styling, so the rules are right for text newer than any
/// styling.
public enum BlockReturn {
    /// `Return` outside code, in the order list, table, quote: the list rules of `ListKeys`, a new table row, or the
    /// next quote line. A selection is replaced first. `nil` in code, on other lines and where the rule's own
    /// conditions fail.
    public static func returnKey(selection: NSRange, body: String) -> EditResult? {
        ListKeys.replacingSelection(selection, in: body) { caret, text in
            rule(caret: caret, body: text)
        }
    }

    /// Where `↓` takes a caret on the last line of a fenced code block: the start of the line after the closing fence,
    /// or the end of the note when the block ends it or is unclosed. `nil` on any other line, in indented code and
    /// when the caret is already there.
    public static func lineDown(from offset: Int, body: String) -> Int? {
        let document = LineStructure.scan(body, through: offset)
        guard let index = document.lineIndex(containing: offset),
            let block = document.codeBlock(around: index), block.isFenced
        else {
            return nil
        }
        let target: Int
        if let closing = block.closingFenceLine {
            guard index + 1 == closing else {
                return nil
            }
            target = document.lines[closing].end
        } else {
            guard index == block.lines.upperBound, let last = document.lines.last else {
                return nil
            }
            target = last.end
        }
        return target > offset ? target : nil
    }

    private static func rule(caret: Int, body: String) -> EditResult? {
        let document = LineStructure.scan(body, through: caret)
        guard let index = document.lineIndex(containing: caret) else {
            return nil
        }
        let line = document.lines[index]
        if line.role.isLiteral {
            return nil
        }
        if let result = ListKeys.returnKey(selection: NSRange(location: caret, length: 0), body: body) {
            return result
        }
        let context = Context(caret: caret, body: body, document: document, index: index)
        if line.role.isTable {
            return context.tableRule()
        }
        if line.prefix.quoteLevel > 0 {
            return context.quoteRule()
        }
        return nil
    }

    private struct Context {
        let caret: Int
        let document: LineStructure.Document
        let index: Int
        let bytes: [UInt8]
        let lineEnding: String

        init(caret: Int, body: String, document: LineStructure.Document, index: Int) {
            self.caret = caret
            self.document = document
            self.index = index
            let info = document.lines[index]
            let utf8 = body.utf8
            let from = utf8.index(utf8.startIndex, offsetBy: info.utf8Start)
            let to = utf8.index(utf8.startIndex, offsetBy: info.utf8End - (info.end - info.contentEnd))
            self.bytes = Array(utf8[from..<to])
            self.lineEnding = document.lineEnding
        }

        private var line: LineStructure.LineInfo { document.lines[index] }

        // The quote markers with the one blank after them that the next line repeats, or the indentation of a row
        private var linePrefix: String {
            guard let lastMarker = line.prefix.quoteMarkers.last else {
                return String(decoding: bytes[0..<line.prefix.contentStart], as: UTF8.self)
            }
            var end = lastMarker.upperBound
            if end < bytes.count, bytes[end] == UInt8(ascii: " ") || bytes[end] == UInt8(ascii: "\t") {
                end += 1
            }
            return String(decoding: bytes[0..<end], as: UTF8.self)
        }

        private var isEmptyContent: Bool {
            LineStructure.isBlank(bytes[line.prefix.contentStart...])
        }

        func quoteRule() -> EditResult? {
            guard caret == line.contentEnd else {
                return nil
            }
            if isEmptyContent {
                return EditResult(
                    edits: [
                        TextEdit(
                            range: NSRange(location: line.start, length: line.contentEnd - line.start),
                            replacement: ""
                        )
                    ],
                    selection: NSRange(location: line.start, length: 0)
                )
            }
            return insertion(at: caret, lineEnding + linePrefix)
        }

        func tableRule() -> EditResult? {
            guard let bounds = document.tableBounds(around: index) else {
                return nil
            }
            if line.role == .tableHeader, caret == line.start {
                return nil
            }
            if index == bounds.upperBound, line.role == .tableBody,
                LineStructure.isBlankTableRow(bytes[line.prefix.contentStart...])
            {
                return EditResult(
                    edits: [
                        TextEdit(range: NSRange(location: line.start, length: line.end - line.start), replacement: "")
                    ],
                    selection: NSRange(location: line.start, length: 0)
                )
            }
            let anchor = line.role == .tableHeader ? document.lines[bounds.lowerBound + 1] : line
            let cells = anchor.prefix.table?.cellCount ?? line.prefix.table?.cellCount ?? 1
            let row = linePrefix + "|" + String(repeating: "  |", count: cells)
            let text = lineEnding + row
            var result = insertion(at: anchor.contentEnd, text)
            let firstCell = anchor.contentEnd + lineEnding.utf16.count + linePrefix.utf16.count + 2
            result = EditResult(edits: result.edits, selection: NSRange(location: firstCell, length: 0))
            return result
        }

        private func insertion(at offset: Int, _ text: String) -> EditResult {
            EditResult(
                edits: [TextEdit(range: NSRange(location: offset, length: 0), replacement: text)],
                selection: NSRange(location: offset + text.utf16.count, length: 0)
            )
        }
    }
}
