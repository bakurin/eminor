import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    struct ItemGeometry {
        let start: Int
        let markerEnd: Int
        let lineEnd: Int
        let end: Int
    }

    // MARK: Lines and blocks

    mutating func markCovered(_ range: SourceRange?) {
        guard let range else {
            return
        }
        for line in range.lowerBound.line...lastContentLine(of: range) {
            coveredLines.insert(line)
        }
    }

    // A range that ends at the start of a line does not include that line
    func lastContentLine(of range: SourceRange) -> Int {
        let upper = range.upperBound
        if upper.column == 1, upper.line > range.lowerBound.line {
            return max(range.lowerBound.line, min(upper.line - 1, offsets.lineCount))
        }
        return lastLine(of: range)
    }

    mutating func addBlock(_ kind: VisualBlock.Kind, range: SourceRange?) {
        guard let range else {
            return
        }
        let lines = (range.lowerBound.line...lastContentLine(of: range)).map { line in
            lineStart(line)..<lineStart(line + 1)
        }
        blocks.append(ByteBlock(kind: kind, lines: lines))
    }

    func isBlankRange(_ range: Range<Int>) -> Bool {
        bytes[range].allSatisfy { Line.isSpaceOrTab($0) || $0 == UInt8(ascii: "\n") || $0 == UInt8(ascii: "\r") }
    }

    // MARK: Headings and thematic breaks

    mutating func addATXHeadingElement(level: Int, start: Int, hashEnd: Int, end: Int, closing: Range<Int>?) {
        let opening = start..<skipBlanks(from: hashEnd, before: end)
        var markers = [opening]
        var contentEnd = end
        if let closing {
            var blanksStart = closing.lowerBound
            while blanksStart > opening.upperBound, isBlank(at: blanksStart - 1) {
                blanksStart -= 1
            }
            markers.append(blanksStart..<end)
            contentEnd = blanksStart
        }
        let content = opening.upperBound..<max(contentEnd, opening.upperBound)
        elements.append(
            ByteElement(
                kind: .heading(level: level),
                range: start..<end,
                markers: markers,
                content: content,
                showsSource: isBlankRange(content)
            )
        )
    }

    mutating func addSetextHeadingElement(range: SourceRange, underlineStart: Int, underlineLine: Int) {
        let start = offset(of: range.lowerBound)
        let level = byte(at: underlineStart) == UInt8(ascii: "=") ? 1 : 2
        elements.append(
            ByteElement(
                kind: .setextHeading(level: level),
                range: start..<lineEnd(underlineLine),
                markers: [underlineStart..<lineEnd(underlineLine)],
                content: start..<max(start, lineEnd(underlineLine - 1)),
                showsSource: false
            )
        )
    }

    // A rule is drawn, so it has visible content although it has no text
    mutating func addThematicBreakElement(range: SourceRange) {
        let start = offset(of: range.lowerBound)
        let end = max(start, min(offset(of: range.upperBound), lineEnd(range.lowerBound.line)))
        elements.append(
            ByteElement(
                kind: .thematicBreak,
                range: start..<end,
                markers: [start..<end],
                content: end..<end,
                showsSource: false
            )
        )
    }

    // MARK: Quotes

    // `maxLevel` is the deepest quote the parser found, so a `>` inside quoted code is never read as a marker
    mutating func addQuoteLineElements(range: SourceRange, maxLevel: Int) {
        let first = range.lowerBound.line
        var previousLevel = 1
        for line in first...lastContentLine(of: range) {
            let end = lineEnd(line)
            let scanStart = line == first ? offset(of: range.lowerBound) : lineStart(line)
            guard scanStart < end else {
                continue
            }
            let (marker, level) = quotePrefix(from: scanStart, before: end, maxLevel: maxLevel)
            guard level > 0 else {
                // A lazy continuation line belongs to the quote of the line above
                let textStart = skipBlanks(from: scanStart, before: end)
                elements.append(
                    ByteElement(
                        kind: .quoteLine(level: previousLevel),
                        range: textStart..<end,
                        markers: [],
                        content: textStart..<end,
                        showsSource: false
                    )
                )
                continue
            }
            previousLevel = level
            let content = marker.upperBound..<end
            elements.append(
                ByteElement(
                    kind: .quoteLine(level: level),
                    range: marker.lowerBound..<end,
                    markers: [marker],
                    content: content,
                    showsSource: isBlankRange(content)
                )
            )
        }
    }

    // Each `>` takes one blank after it
    private func quotePrefix(from start: Int, before end: Int, maxLevel: Int) -> (marker: Range<Int>, level: Int) {
        var position = skipBlanks(from: start, before: end)
        let markerStart = position
        var markerEnd = position
        var level = 0
        while level < maxLevel, position < end, byte(at: position) == UInt8(ascii: ">") {
            level += 1
            markerEnd = position + 1
            if markerEnd < end, isBlank(at: markerEnd) {
                markerEnd += 1
            }
            position = skipBlanks(from: markerEnd, before: end)
        }
        return (markerStart..<markerEnd, level)
    }

    // MARK: List items

    mutating func addItemElement(_ item: ItemGeometry, level: Int, checkbox: ByteCheckbox?) {
        let isNumbered = byte(at: item.start).map { CharacterClass.isASCIIDigit($0) } ?? false
        let textBase = checkbox?.range.upperBound ?? item.markerEnd
        let blanksEnd = skipBlanks(from: textBase, before: item.lineEnd)
        // Past four blanks the text is indented code and starts after the first one
        let textStart = checkbox == nil && blanksEnd - textBase > Self.indentedCodeColumns ? textBase + 1 : blanksEnd
        let kind: VisualElement.Kind
        let markers: [Range<Int>]
        if let checkbox {
            // The number of a numbered task stays visible
            kind = .taskItem(
                level: level,
                checkbox: TaskCheckbox(range: NSRange(location: 0, length: 0), isChecked: checkbox.isChecked)
            )
            markers = [(isNumbered ? checkbox.range.lowerBound : item.start)..<checkbox.range.upperBound]
        } else if isNumbered {
            kind = .numberedItem(level: level)
            markers = []
        } else {
            kind = .bulletItem(level: level)
            markers = [item.start..<item.markerEnd]
        }
        let itemEnd = max(min(item.end, bytes.count), textBase)
        let content = textStart..<max(textStart, itemEnd)
        elements.append(
            ByteElement(
                kind: kind,
                range: item.start..<max(itemEnd, textStart),
                markers: markers,
                content: content,
                showsSource: isBlankRange(content),
                textStart: textStart,
                checkbox: checkbox?.range
            )
        )
    }

    // MARK: Link reference definitions

    // The parser consumes a definition and leaves no node for it, so a candidate line that no kept block covers is
    // one. A title on the next line is consumed with it
    func linkReferenceDefinitionRanges() -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var line = 1
        while line <= offsets.lineCount {
            defer { line += 1 }
            guard !coveredLines.contains(line), let start = definitionStart(line: line) else {
                continue
            }
            var end = lineEnd(line)
            if line < offsets.lineCount, !coveredLines.contains(line + 1), startsWithTitle(line: line + 1) {
                line += 1
                end = lineEnd(line)
            }
            ranges.append(start..<end)
        }
        return ranges
    }

    private func definitionStart(line: Int) -> Int? {
        let end = lineEnd(line)
        var position = skipBlanks(from: lineStart(line), before: end)
        while byte(at: position) == UInt8(ascii: ">") {
            position = skipBlanks(from: position + 1, before: end)
        }
        if let marker = byte(at: position),
            marker == UInt8(ascii: "-") || marker == UInt8(ascii: "+")
                || marker == UInt8(ascii: "*"), isBlank(at: position + 1)
        {
            position = skipBlanks(from: position + 1, before: end)
        }
        guard byte(at: position) == UInt8(ascii: "[") else {
            return nil
        }
        let start = position
        position += 1
        while position < end, bytes[position] != UInt8(ascii: "]"), bytes[position] != UInt8(ascii: "[") {
            position += bytes[position] == UInt8(ascii: "\\") ? 2 : 1
        }
        guard position < end, position > start + 1, bytes[position] == UInt8(ascii: "]"),
            byte(at: position + 1) == UInt8(ascii: ":")
        else {
            return nil
        }
        return start
    }

    private func startsWithTitle(line: Int) -> Bool {
        let end = lineEnd(line)
        let position = skipBlanks(from: lineStart(line), before: end)
        guard position < end else {
            return false
        }
        return [UInt8(ascii: "\""), UInt8(ascii: "'"), UInt8(ascii: "(")].contains(bytes[position])
    }

    // MARK: Conversion

    func visualKind(
        of element: ByteElement,
        utf16Range: (Range<Int>) -> NSRange
    ) -> VisualElement.Kind {
        guard case .taskItem(let level, let checkbox) = element.kind, let byteRange = element.checkbox else {
            return element.kind
        }
        return .taskItem(
            level: level,
            checkbox: TaskCheckbox(range: utf16Range(byteRange), isChecked: checkbox.isChecked)
        )
    }

    func visualBlocksAndTables(utf16Range: (Range<Int>) -> NSRange, convertedTables: [Int: ConvertedTable]) -> (
        blocks: [VisualBlock], tables: [VisualTable]
    ) {
        let ordered = blocks.enumerated().sorted {
            let (left, right) = ($0.element.lines[0].lowerBound, $1.element.lines[0].lowerBound)
            return left != right ? left < right : $0.offset < $1.offset
        }
        var ordinals: [VisualID.BlockClass: Int] = [:]
        var visualBlocks: [VisualBlock] = []
        var tables: [VisualTable] = []
        for entry in ordered {
            let block = entry.element
            let blockClass = Self.blockClass(of: block.kind)
            let ordinal = ordinals[blockClass, default: 0]
            ordinals[blockClass] = ordinal + 1
            let converted = convertedTables[entry.offset]
            let lineRanges = converted?.lines ?? block.lines.map(utf16Range)
            let id = VisualID.block(blockClass, ordinal: ordinal)
            visualBlocks.append(
                VisualBlock(
                    kind: block.kind,
                    lineRanges: lineRanges,
                    isLastInNote: block.lines[block.lines.count - 1].upperBound == bytes.count,
                    showsSource: block.showsSource,
                    id: id
                )
            )
            if let table = block.table, let converted {
                tables.append(
                    VisualTable(
                        blockID: id,
                        firstLine: lineRanges[0],
                        lastLine: lineRanges[lineRanges.count - 1],
                        content: table.content,
                        cells: converted.cells.map { row in row.map { VisualTable.Cell(sourceRange: $0) } }
                    )
                )
            }
        }
        return (visualBlocks, tables)
    }

    private static func blockClass(of kind: VisualBlock.Kind) -> VisualID.BlockClass {
        switch kind {
        case .code: .code
        case .table: .table
        case .quote: .quote
        case .list: .list
        }
    }
}
