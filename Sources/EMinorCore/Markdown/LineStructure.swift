import Foundation

/// Reads the structure of single lines from their bytes, never from styling, so it is right for text newer than any
/// parse.
enum LineStructure {
    // CommonMark limits: a list number has at most nine digits, text after a marker is separated by up to four
    // columns before it counts as indented code, and a tab stops at multiples of four columns
    static let maxListNumberDigits = 9
    static let maxListNumber = 999_999_999
    static let indentedCodeColumns = 4
    static let tabStop = 4

    enum ItemKind: Equatable {
        case bullet(Character)
        case number(Int, delimiter: Character)
    }

    struct ItemMarker {
        let start: Int
        let markerEnd: Int
        let textStart: Int
        let indentColumns: Int
        // The column of the item's text, which nested content must reach
        let textColumn: Int
        let kind: ItemKind
        let checkbox: Range<Int>?
        let isChecked: Bool?
        // A marker with no text and no checkbox after it
        let isEmpty: Bool
    }

    // The prefix before the text is ASCII, so UTF-8 offsets in it equal UTF-16 offsets
    static func itemMarker(in bytes: [UInt8]) -> ItemMarker? {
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
        let kind: ItemKind
        if first == UInt8(ascii: "-") || first == UInt8(ascii: "*") || first == UInt8(ascii: "+") {
            index += 1
            if isThematicBreak(bytes, from: start, marker: first) {
                return nil
            }
            kind = .bullet(Character(UnicodeScalar(first)))
        } else if CharacterClass.isASCIIDigit(first) {
            var digits = 0
            var value = 0
            while index < bytes.count, CharacterClass.isASCIIDigit(bytes[index]) {
                digits += 1
                // Digits past the limit disqualify the marker; they are not accumulated so the value cannot overflow
                if digits <= maxListNumberDigits {
                    value = value * 10 + Int(bytes[index] - UInt8(ascii: "0"))
                }
                index += 1
            }
            guard digits <= maxListNumberDigits, index < bytes.count,
                bytes[index] == UInt8(ascii: ".") || bytes[index] == UInt8(ascii: ")")
            else {
                return nil
            }
            kind = .number(value, delimiter: Character(UnicodeScalar(bytes[index])))
            index += 1
        } else {
            return nil
        }
        let markerEnd = index
        guard let afterMarker = textStart(after: index, in: bytes) else {
            return nil
        }
        index = afterMarker
        var checkbox: Range<Int>?
        var isChecked: Bool?
        if let afterCheckbox = checkboxEnd(at: index, in: bytes),
            let textIndex = textStart(after: afterCheckbox, in: bytes)
        {
            checkbox = index..<afterCheckbox
            isChecked = bytes[index + 1] != UInt8(ascii: " ")
            index = textIndex
        }
        var textColumn = indentColumns
        for byte in bytes[start..<index] {
            textColumn += byte == UInt8(ascii: "\t") ? tabStop - textColumn % tabStop : 1
        }
        return ItemMarker(
            start: start,
            markerEnd: markerEnd,
            textStart: index,
            indentColumns: indentColumns,
            textColumn: textColumn,
            kind: kind,
            checkbox: checkbox,
            isChecked: isChecked,
            isEmpty: index == bytes.count && checkbox == nil
        )
    }

    // The text starts after one to four spaces; with more, the rest is indented code and one space belongs to the marker
    static func textStart(after index: Int, in bytes: [UInt8]) -> Int? {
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

    static func checkboxEnd(at index: Int, in bytes: [UInt8]) -> Int? {
        guard index + 2 < bytes.count, bytes[index] == UInt8(ascii: "["), bytes[index + 2] == UInt8(ascii: "]") else {
            return nil
        }
        let state = bytes[index + 1]
        guard state == UInt8(ascii: " ") || state == UInt8(ascii: "x") || state == UInt8(ascii: "X") else {
            return nil
        }
        return index + 3
    }

    static func isThematicBreak(_ bytes: [UInt8], from start: Int, marker: UInt8) -> Bool {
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

    static func indentColumns(before index: Int, in bytes: [UInt8]) -> Int {
        var blanksStart = index
        while blanksStart > 0, isBlankByte(bytes[blanksStart - 1]) {
            blanksStart -= 1
        }
        return columns(of: bytes[blanksStart..<index])
    }

    static func isBlankByte(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t")
    }

    // Counts every byte as a column, a tab as the distance to the next stop
    static func columns(of blanks: ArraySlice<UInt8>) -> Int {
        var columns = 0
        for byte in blanks {
            columns += byte == UInt8(ascii: "\t") ? tabStop - columns % tabStop : 1
        }
        return columns
    }

    static func skipBlanks(_ bytes: [UInt8], _ index: inout Int) {
        while index < bytes.count, bytes[index] == UInt8(ascii: " ") || bytes[index] == UInt8(ascii: "\t") {
            index += 1
        }
    }
}
