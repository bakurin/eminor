import Foundation

extension HiddenMarkerEdit {
    /// The edit for Backspace with the cursor at the start of a list item's text: it removes the whole bullet, number
    /// or checkbox marker, from the marker's start to the text's start, and keeps the indentation. The numbered items
    /// that follow in the same list are renumbered.
    ///
    /// Reads the current line and the fences before it, so it is right for text newer than any styling. Returns `nil`
    /// when the cursor is not at the start of an item's text or the line is inside a fenced code block.
    public static func itemMarkerBackspace(at offset: Int, body: String) -> EditResult? {
        let units = body.utf16
        guard offset >= 0, offset <= units.count else {
            return nil
        }
        let caret = units.index(units.startIndex, offsetBy: offset)
        var lineStart = caret
        while lineStart > units.startIndex {
            let previous = units.index(before: lineStart)
            if units[previous] == 0x0A {
                break
            }
            lineStart = previous
        }
        var lineEnd = caret
        while lineEnd < units.endIndex, units[lineEnd] != 0x0A {
            lineEnd = units.index(after: lineEnd)
        }
        // The CR of a CRLF ends no line content; the index between CR and LF is not a Character boundary
        if lineEnd > lineStart, units[units.index(before: lineEnd)] == 0x0D {
            lineEnd = units.index(before: lineEnd)
        }
        guard let lineStartIndex = lineStart.samePosition(in: body), let lineEndIndex = lineEnd.samePosition(in: body)
        else {
            return nil
        }
        let content = body[lineStartIndex..<lineEndIndex]
        let column = units.distance(from: lineStart, to: caret)
        guard let marker = LineStructure.itemMarker(in: Array(content.utf8)), column == marker.textStart else {
            return nil
        }
        let document = LineStructure.scan(body, through: offset)
        guard let index = document.lineIndex(containing: offset) else {
            return nil
        }
        let line = document.lines[index]
        guard !line.role.isLiteral, marker.indentColumns < LineStructure.indentedCodeColumns || line.isInList else {
            return nil
        }
        let range = NSRange(
            location: offset - column + marker.start,
            length: marker.textStart - marker.start
        )
        var edits = [TextEdit(range: range, replacement: "")]
        if case .number(let value, _) = marker.kind, line.keyItem != nil {
            edits += ListKeys.renumberingAfterRemoving(index, numbered: value, in: document)
        }
        return EditResult(edits: edits, selection: NSRange(location: range.location, length: 0))
    }
}
