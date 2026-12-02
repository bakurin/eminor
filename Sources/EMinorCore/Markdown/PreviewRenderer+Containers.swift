import Foundation
import Markdown

extension PreviewRenderer.Collector {
    private static let bullets = ["•", "◦", "▪"]
    private static let checkboxSymbol = "\u{FFFC}"

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) {
        quoteDepth += 1
        descendInto(blockQuote)
        quoteDepth -= 1
    }

    mutating func visitUnorderedList(_ list: UnorderedList) {
        listDepth += 1
        defer { listDepth -= 1 }
        let bullet = Self.bullets[(listDepth - 1) % Self.bullets.count]
        for item in list.listItems {
            visitItem(item, label: bullet)
        }
    }

    mutating func visitOrderedList(_ list: OrderedList) {
        listDepth += 1
        defer { listDepth -= 1 }
        let start = Int(clamping: list.startIndex)
        for (index, item) in list.listItems.enumerated() {
            let number = start.addingReportingOverflow(index)
            let value = number.overflow ? Int.max : number.partialValue
            visitItem(item, label: String(value) + orderedDelimiter(of: item))
        }
    }

    // MARK: Items

    private mutating func visitItem(_ item: ListItem, label: String) {
        let waiting = markers.count
        markers.append(marker(for: item, label: label))
        descendInto(item)
        literalToSkip = 0
        // An item without content still shows its marker
        if markers.count > waiting {
            addBlock(.paragraph, of: item) { _ in }
        }
    }

    private mutating func marker(for item: ListItem, label: String) -> PendingMarker {
        if let sourceBytes = quotedCheckboxBytes(of: item), item.checkbox == nil {
            let isChecked = bytes[sourceBytes.lowerBound + 1] != UInt8(ascii: " ")
            return PendingMarker(
                text: Self.checkboxSymbol + " ",
                kinds: .taskMarker,
                checkbox: PendingCheckbox(sourceBytes: sourceBytes, isChecked: isChecked)
            )
        }
        if let state = item.checkbox, let sourceBytes = checkboxBytes(of: item) {
            return PendingMarker(
                text: Self.checkboxSymbol + " ",
                kinds: .taskMarker,
                checkbox: PendingCheckbox(sourceBytes: sourceBytes, isChecked: state == .checked)
            )
        }
        return PendingMarker(text: label + " ", kinds: .listMarker, checkbox: nil)
    }

    // The marker's own bytes: digits and a delimiter, or one bullet character
    private func markerEnd(of item: ListItem) -> Int? {
        guard let range = item.range else {
            return nil
        }
        var position = offset(of: range.lowerBound)
        while position < bytes.count, bytes[position] >= UInt8(ascii: "0"), bytes[position] <= UInt8(ascii: "9") {
            position += 1
        }
        return position < bytes.count ? position : nil
    }

    private func orderedDelimiter(of item: ListItem) -> String {
        guard let end = markerEnd(of: item), bytes[end] == UInt8(ascii: ")") else {
            return "."
        }
        return ")"
    }

    // The parser reports no checkbox for an item inside a block quote and leaves `[ ] ` in its text, so the editor's
    // rule is applied to the source and the literal is dropped from the display text
    private mutating func quotedCheckboxBytes(of item: ListItem) -> Range<Int>? {
        guard quoteDepth > 0, item.checkbox == nil, let range = checkboxBytes(of: item),
            range.upperBound < bytes.count, Line.isSpaceOrTab(bytes[range.upperBound])
        else {
            return nil
        }
        var position = range.upperBound
        while position < bytes.count, Line.isSpaceOrTab(bytes[position]) {
            position += 1
        }
        guard position < bytes.count, bytes[position] != UInt8(ascii: "\n"), bytes[position] != UInt8(ascii: "\r")
        else {
            return nil
        }
        literalToSkip = position - range.lowerBound
        return range
    }

    // `[ ]`, `[x]` or `[X]` right after the marker
    private func checkboxBytes(of item: ListItem) -> Range<Int>? {
        guard let end = markerEnd(of: item) else {
            return nil
        }
        var position = end + 1
        while position < bytes.count, Line.isSpaceOrTab(bytes[position]) {
            position += 1
        }
        guard position + 3 <= bytes.count, bytes[position] == UInt8(ascii: "[") else {
            return nil
        }
        let inside = bytes[position + 1]
        let isMarkerCharacter =
            inside == UInt8(ascii: " ") || inside == UInt8(ascii: "x") || inside == UInt8(ascii: "X")
        guard bytes[position + 2] == UInt8(ascii: "]"), isMarkerCharacter else {
            return nil
        }
        return position..<(position + 3)
    }

    // Writes the waiting markers at the start of the block being built and returns their width
    mutating func drawMarkers() -> Int {
        var width = 0
        for marker in markers {
            let start = length
            append(marker.text)
            if let checkbox = marker.checkbox {
                checkboxes.append(
                    DrawnCheckbox(
                        displayOffset: start,
                        sourceBytes: checkbox.sourceBytes,
                        isChecked: checkbox.isChecked
                    )
                )
            }
            addSpan(marker.kinds, from: start)
            width += length - start
        }
        markers.removeAll()
        return width
    }

    // MARK: Code

    mutating func appendCode(_ codeBlock: CodeBlock) {
        let lines = Array(LineIterator(codeBlock.code[...]))
        let codeBytes = Array(codeBlock.code.utf8)
        let blockStart = length
        var lineRanges: [Range<Int>] = []
        var displayStarts: [Int] = []
        var byteStart = 0
        for (index, line) in lines.enumerated() {
            if index > 0 {
                append(PreviewDocument.lineBreak)
            }
            displayStarts.append(length)
            let byteEnd = byteStart + line.content.utf8.count
            lineRanges.append(byteStart..<byteEnd)
            append(String(line.content))
            byteStart = byteEnd + (line.ending?.text.utf8.count ?? 0)
        }
        addSpan(.codeBlock, from: blockStart)
        guard let language = CodeLanguage(codeBlock: codeBlock) else {
            return
        }
        for token in CodeHighlighter(language: language).tokens(in: codeBytes, lines: lineRanges) {
            guard let line = lineRanges.firstIndex(where: { $0.contains(token.range.lowerBound) }) else {
                continue
            }
            let before = String(
                decoding: codeBytes[lineRanges[line].lowerBound..<token.range.lowerBound],
                as: UTF8.self
            )
            let inside = String(decoding: codeBytes[token.range], as: UTF8.self)
            let location = displayStarts[line] + before.utf16.count
            spans.append(
                StyleRun(
                    range: NSRange(location: location, length: inside.utf16.count),
                    kinds: token.kind.union(.codeBlock)
                )
            )
        }
    }
}
