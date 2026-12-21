import Foundation

extension HiddenMarkerEdit {
    // CommonMark limits: a list number has at most nine digits, text after a marker is separated by up to four
    // columns before it counts as indented code, and a tab stops at multiples of four columns
    private static let maxListNumberDigits = 9
    private static let indentedCodeColumns = 4
    private static let tabStop = 4

    /// The edit for Backspace with the cursor at the start of a list item's text: it removes the whole bullet, number
    /// or checkbox marker, from the marker's start to the text's start, and keeps the indentation.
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
        guard let marker = itemMarker(in: Array(content.utf8)), column == marker.textStart else {
            return nil
        }
        let context = context(before: lineStartIndex, in: body)
        guard !context.isInsideFence, marker.indentColumns < indentedCodeColumns || context.isInList else {
            return nil
        }
        let range = NSRange(
            location: offset - column + marker.start,
            length: marker.textStart - marker.start
        )
        return EditResult(
            edits: [TextEdit(range: range, replacement: "")],
            selection: NSRange(location: range.location, length: 0)
        )
    }

    private static func context(before end: String.Index, in body: String) -> (isInsideFence: Bool, isInList: Bool) {
        var fence: Fence?
        var isInList = false
        var isAfterBlankLine = true
        var lines = LineIterator(body[..<end])
        var bytes: [UInt8] = []
        while let line = lines.next() {
            bytes.removeAll(keepingCapacity: true)
            bytes.append(contentsOf: line.content.utf8)
            defer { isAfterBlankLine = bytes.allSatisfy { $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\t") } }
            if let marker = itemMarker(in: bytes) {
                isInList = true
                fence = Fence.after(bytes, from: marker.textStart, current: fence, allowsDeepIndent: false)
                continue
            }
            if !bytes.isEmpty, bytes.first != UInt8(ascii: " "), bytes.first != UInt8(ascii: "\t"),
                isAfterBlankLine || !continuesParagraph(bytes)
            {
                isInList = false
            }
            fence = Fence.after(bytes, from: 0, current: fence, allowsDeepIndent: isInList)
        }
        return (fence != nil, isInList)
    }

    // An unindented line right after an item's text joins the item's paragraph unless it starts another block
    private static func continuesParagraph(_ bytes: [UInt8]) -> Bool {
        guard let first = bytes.first else {
            return false
        }
        let blockStarts: [UInt8] = [UInt8(ascii: ">"), UInt8(ascii: "#"), UInt8(ascii: "`"), UInt8(ascii: "~")]
        return !blockStarts.contains(first) && !isThematicBreak(bytes, from: 0, marker: first)
    }

    private struct ItemMarker {
        let start: Int
        let textStart: Int
        let indentColumns: Int
    }

    // The prefix before the text is ASCII, so UTF-8 offsets in it equal UTF-16 offsets
    private static func itemMarker(in bytes: [UInt8]) -> ItemMarker? {
        var index = 0
        while true {
            skipBlanks(bytes, &index)
            guard index < bytes.count, bytes[index] == UInt8(ascii: ">") else {
                break
            }
            index += 1
        }
        let start = index
        guard index < bytes.count else {
            return nil
        }
        let indentColumns = indentColumns(before: start, in: bytes)
        let first = bytes[index]
        if first == UInt8(ascii: "-") || first == UInt8(ascii: "*") || first == UInt8(ascii: "+") {
            index += 1
            if isThematicBreak(bytes, from: start, marker: first) {
                return nil
            }
        } else if CharacterClass.isASCIIDigit(first) {
            var digits = 0
            while index < bytes.count, CharacterClass.isASCIIDigit(bytes[index]) {
                index += 1
                digits += 1
            }
            guard digits <= maxListNumberDigits, index < bytes.count,
                bytes[index] == UInt8(ascii: ".") || bytes[index] == UInt8(ascii: ")")
            else {
                return nil
            }
            index += 1
        } else {
            return nil
        }
        guard let afterMarker = textStart(after: index, in: bytes) else {
            return nil
        }
        index = afterMarker
        if let afterCheckbox = checkboxEnd(at: index, in: bytes),
            let textIndex = textStart(after: afterCheckbox, in: bytes)
        {
            index = textIndex
        }
        return ItemMarker(start: start, textStart: index, indentColumns: indentColumns)
    }

    // The text starts after one to four spaces; with more, the rest is indented code and one space belongs to the marker
    private static func textStart(after index: Int, in bytes: [UInt8]) -> Int? {
        if index == bytes.count {
            return index
        }
        var end = index
        skipBlanks(bytes, &end)
        let blanks = end - index
        guard blanks > 0 else {
            return nil
        }
        if end == bytes.count || blanks <= indentedCodeColumns {
            return end
        }
        return index + 1
    }

    private static func checkboxEnd(at index: Int, in bytes: [UInt8]) -> Int? {
        guard index + 2 < bytes.count, bytes[index] == UInt8(ascii: "["), bytes[index + 2] == UInt8(ascii: "]") else {
            return nil
        }
        let state = bytes[index + 1]
        guard state == UInt8(ascii: " ") || state == UInt8(ascii: "x") || state == UInt8(ascii: "X") else {
            return nil
        }
        return index + 3
    }

    private static func isThematicBreak(_ bytes: [UInt8], from start: Int, marker: UInt8) -> Bool {
        var count = 0
        for byte in bytes[start...] {
            if byte == marker {
                count += 1
            } else if byte != UInt8(ascii: " ") && byte != UInt8(ascii: "\t") {
                return false
            }
        }
        return count >= 3
    }

    private static func indentColumns(before index: Int, in bytes: [UInt8]) -> Int {
        var blanksStart = index
        while blanksStart > 0,
            bytes[blanksStart - 1] == UInt8(ascii: " ") || bytes[blanksStart - 1] == UInt8(ascii: "\t")
        {
            blanksStart -= 1
        }
        var columns = 0
        for byte in bytes[blanksStart..<index] {
            columns += byte == UInt8(ascii: "\t") ? tabStop - columns % tabStop : 1
        }
        return columns
    }

    private static func skipBlanks(_ bytes: [UInt8], _ index: inout Int) {
        while index < bytes.count, bytes[index] == UInt8(ascii: " ") || bytes[index] == UInt8(ascii: "\t") {
            index += 1
        }
    }

    private struct Fence {
        let character: UInt8
        let length: Int

        // Indented code is not a fence, except inside a list, where the indentation belongs to an item
        static func after(_ bytes: [UInt8], from start: Int, current: Fence?, allowsDeepIndent: Bool) -> Fence? {
            var index = start
            while true {
                var columns = 0
                while index < bytes.count, bytes[index] == UInt8(ascii: " ") || bytes[index] == UInt8(ascii: "\t") {
                    columns += bytes[index] == UInt8(ascii: "\t") ? tabStop - columns % tabStop : 1
                    index += 1
                }
                if columns >= indentedCodeColumns, !allowsDeepIndent, current == nil {
                    return current
                }
                guard index < bytes.count, bytes[index] == UInt8(ascii: ">") else {
                    break
                }
                index += 1
            }
            guard index < bytes.count, bytes[index] == UInt8(ascii: "`") || bytes[index] == UInt8(ascii: "~") else {
                return current
            }
            let character = bytes[index]
            var run = 0
            while index < bytes.count, bytes[index] == character {
                index += 1
                run += 1
            }
            guard run >= 3 else {
                return current
            }
            let rest = bytes[index...]
            if let current {
                let isBlank = rest.allSatisfy { $0 == UInt8(ascii: " ") || $0 == UInt8(ascii: "\t") }
                return character == current.character && run >= current.length && isBlank ? nil : current
            }
            if character == UInt8(ascii: "`"), rest.contains(UInt8(ascii: "`")) {
                return nil
            }
            return Fence(character: character, length: run)
        }
    }
}
