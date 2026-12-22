import Foundation

extension LineStructure {
    struct Heading: Equatable {
        let level: Int
        let markerRange: Range<Int>
    }

    struct TableRow: Equatable {
        let cellCount: Int
        let isDelimiter: Bool
    }

    struct FenceMarker: Equatable {
        let character: UInt8
        let length: Int
        let range: Range<Int>
        let hasInfo: Bool
    }

    // What one line says about itself, read without any neighbour. Ranges are byte offsets in the line; the prefix
    // before the text is ASCII, so they equal UTF-16 offsets there.
    struct Prefix {
        // Columns of blanks before the first quote marker, or before the content when there is none
        var leadingColumns = 0
        // The `>` of each quote level
        var quoteMarkers: [Range<Int>] = []
        // Columns of blanks between the last quote marker and the content, less the one blank a marker may absorb
        var indentColumns = 0
        // The first byte after the quote markers and the blanks that follow them
        var contentStart = 0
        // Whether the line is indented like code outside a list
        var startsIndentedCode = false
        var item: ItemMarker?
        var heading: Heading?
        // 1 for a line of `=`, 2 for a line of `-`; whether it underlines a heading depends on the line above
        var setextLevel: Int?
        var isThematicBreak = false
        var table: TableRow?
        var fence: FenceMarker?

        var quoteLevel: Int { quoteMarkers.count }
    }

    // A list item holds its content at any indentation, so a line in a list is never indented code
    static func prefix(of bytes: [UInt8], allowsDeepIndent: Bool = false) -> Prefix {
        var prefix = Prefix()
        var index = 0
        skipBlanks(bytes, &index)
        prefix.leadingColumns = columns(of: bytes[0..<index])
        var markers: [Range<Int>] = []
        while index < bytes.count, bytes[index] == UInt8(ascii: ">") {
            markers.append(index..<index + 1)
            index += 1
            skipBlanks(bytes, &index)
        }
        prefix.contentStart = index
        if markers.isEmpty {
            prefix.indentColumns = prefix.leadingColumns
        } else {
            let afterLastMarker = markers[markers.count - 1].upperBound
            let raw = columns(of: bytes[afterLastMarker..<index])
            prefix.indentColumns = max(0, raw - 1)
        }
        let isCodeIndent =
            prefix.leadingColumns >= indentedCodeColumns || prefix.indentColumns >= indentedCodeColumns
        if isCodeIndent, !allowsDeepIndent {
            prefix.startsIndentedCode = true
            if prefix.leadingColumns >= indentedCodeColumns {
                prefix.quoteMarkers = []
                prefix.contentStart = firstNonBlank(bytes)
                prefix.indentColumns = prefix.leadingColumns
                return prefix
            }
            prefix.quoteMarkers = markers
            return prefix
        }
        prefix.quoteMarkers = markers
        if index < bytes.count {
            prefix.setextLevel = setextLevel(bytes, from: index)
        }
        prefix.item = itemMarker(in: bytes)
        // A task item's text starts at its checkbox as far as blocks go: `- [ ] # a` is a paragraph
        let textStart = prefix.item.map { $0.checkbox?.lowerBound ?? $0.textStart } ?? index
        readBlock(bytes, from: textStart, isItem: prefix.item != nil, into: &prefix)
        return prefix
    }

    // A table row of delimiters and blanks only: no cell holds text
    static func isBlankTableRow(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.allSatisfy { $0 == UInt8(ascii: "|") || isBlankByte($0) }
    }

    static func isBlank(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.allSatisfy(isBlankByte)
    }

    private static func readBlock(_ bytes: [UInt8], from start: Int, isItem: Bool, into prefix: inout Prefix) {
        guard start < bytes.count else {
            return
        }
        let first = bytes[start]
        if !isItem, first == UInt8(ascii: "-") || first == UInt8(ascii: "*") || first == UInt8(ascii: "_"),
            isThematicBreak(bytes, from: start, marker: first)
        {
            prefix.isThematicBreak = true
            return
        }
        if first == UInt8(ascii: "#") {
            var level = 0
            while start + level < bytes.count, bytes[start + level] == UInt8(ascii: "#") {
                level += 1
            }
            let end = start + level
            if level <= 6, end == bytes.count || bytes[end] == UInt8(ascii: " ") || bytes[end] == UInt8(ascii: "\t") {
                prefix.heading = Heading(level: level, markerRange: start..<end)
                return
            }
        }
        if first == UInt8(ascii: "`") || first == UInt8(ascii: "~") {
            prefix.fence = fenceMarker(bytes, from: start)
            if prefix.fence != nil {
                return
            }
        }
        prefix.table = tableRow(bytes, from: start)
    }

    // Only `-` and `=` runs. A single `-` is an empty item being typed, which never turns the text above into a
    // heading (D80)
    private static func setextLevel(_ bytes: [UInt8], from start: Int) -> Int? {
        let first = bytes[start]
        guard first == UInt8(ascii: "=") || first == UInt8(ascii: "-") else {
            return nil
        }
        var index = start
        while index < bytes.count, bytes[index] == first {
            index += 1
        }
        guard isBlank(bytes[index...]), first == UInt8(ascii: "=") || index - start > 1 else {
            return nil
        }
        return first == UInt8(ascii: "=") ? 1 : 2
    }

    private static func fenceMarker(_ bytes: [UInt8], from start: Int) -> FenceMarker? {
        let character = bytes[start]
        var end = start
        while end < bytes.count, bytes[end] == character {
            end += 1
        }
        guard end - start >= 3 else {
            return nil
        }
        let rest = bytes[end...]
        if character == UInt8(ascii: "`"), rest.contains(UInt8(ascii: "`")) {
            return nil
        }
        return FenceMarker(character: character, length: end - start, range: start..<end, hasInfo: !isBlank(rest))
    }

    private static func tableRow(_ bytes: [UInt8], from start: Int) -> TableRow? {
        var lower = start
        var upper = bytes.count
        while upper > lower, bytes[upper - 1] == UInt8(ascii: " ") || bytes[upper - 1] == UInt8(ascii: "\t") {
            upper -= 1
        }
        guard lower < upper else {
            return nil
        }
        var pipes: [Int] = []
        var index = lower
        while index < upper {
            if bytes[index] == UInt8(ascii: "\\") {
                index += 2
                continue
            }
            if bytes[index] == UInt8(ascii: "|") {
                pipes.append(index)
            }
            index += 1
        }
        guard !pipes.isEmpty else {
            return nil
        }
        var separators = pipes
        if separators.first == lower {
            separators.removeFirst()
            lower += 1
        }
        if separators.last == upper - 1 {
            separators.removeLast()
            upper -= 1
        }
        let starts = [lower] + separators.map { $0 + 1 }
        let ends = separators + [upper]
        let isDelimiter = zip(starts, ends).allSatisfy { isDelimiterCell(bytes[$0..<$1]) }
        return TableRow(cellCount: separators.count + 1, isDelimiter: isDelimiter)
    }

    private static func isDelimiterCell(_ cell: ArraySlice<UInt8>) -> Bool {
        var content = cell
        while let first = content.first, first == UInt8(ascii: " ") || first == UInt8(ascii: "\t") {
            content.removeFirst()
        }
        while let last = content.last, last == UInt8(ascii: " ") || last == UInt8(ascii: "\t") {
            content.removeLast()
        }
        if content.first == UInt8(ascii: ":") {
            content.removeFirst()
        }
        if content.last == UInt8(ascii: ":") {
            content.removeLast()
        }
        return !content.isEmpty && content.allSatisfy { $0 == UInt8(ascii: "-") }
    }

    private static func firstNonBlank(_ bytes: [UInt8]) -> Int {
        var index = 0
        skipBlanks(bytes, &index)
        return index
    }
}
