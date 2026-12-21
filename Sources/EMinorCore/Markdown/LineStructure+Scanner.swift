import Foundation

extension LineStructure {
    struct Scanner {
        private enum TableState {
            case none
            case expectingDelimiter(cells: Int)
            case body
        }

        private let body: String
        private let stopOffset: Int?
        private let stopsAfterBlock: Bool
        private var document = Document()
        private var lines: LineIterator
        private var offset = 0
        private var utf8Offset = 0
        private var currentUTF8 = (start: 0, end: 0)

        private var fence: Fence?
        private var fenceQuoteLevel = 0
        // The text column of the item a fence opened in, outside any quote
        private var fenceItemColumn: Int?
        private var isInList = false
        private var listQuoteLevel = 0
        private var listID = 0
        private var currentListID: Int?
        private var itemTextColumn = 0
        private var isInParagraph = false
        private var paragraphQuoteLevel = 0
        private var paragraphColumn = 0
        private var isAfterBlankLine = true
        private var table = TableState.none
        private var tableQuoteLevel = 0
        private var targetIndex: Int?
        private var pendingDefinitionLines = 0
        private var blockedItem: ItemMarker?
        private var html: (endMarker: [UInt8]?, quoteLevel: Int)?

        init(body: String, stopsAfter offset: Int?, stopsAfterBlock: Bool = false) {
            self.body = body
            self.stopOffset = offset
            self.stopsAfterBlock = stopsAfterBlock
            self.lines = LineIterator(body[...])
        }

        mutating func run() -> Document {
            while let line = lines.next() {
                let start = offset
                let contentEnd = start + line.content.utf16.count
                let end = contentEnd + (line.ending?.text.utf16.count ?? 0)
                offset = end
                let utf8End = utf8Offset + line.content.utf8.count + (line.ending?.text.utf8.count ?? 0)
                currentUTF8 = (utf8Offset, utf8End)
                utf8Offset = utf8End
                if pendingDefinitionLines > 0 {
                    pendingDefinitionLines -= 1
                    let prefix = LineStructure.prefix(of: Array(line.content.utf8), allowsDeepIndent: true)
                    add(start, contentEnd, end, prefix, .definition)
                } else {
                    process(line, start: start, contentEnd: contentEnd, end: end)
                }
                if shouldStop(after: document.lines.count - 1) {
                    return document
                }
            }
            if targetIndex == nil, stopOffset != nil, body.isEmpty || body.utf8.last == UInt8(ascii: "\n") {
                currentUTF8 = (utf8Offset, utf8Offset)
                process(Line("", ending: nil), start: offset, contentEnd: offset, end: offset)
            }
            return document
        }

        private mutating func shouldStop(after index: Int) -> Bool {
            guard let stopOffset else {
                return false
            }
            if targetIndex == nil {
                let info = document.lines[index]
                let isLastWithoutTerminator = info.end == info.contentEnd && stopOffset == info.end
                if info.start <= stopOffset, stopOffset < info.end || isLastWithoutTerminator {
                    targetIndex = index
                }
            }
            guard let targetIndex else {
                return false
            }
            if stopsAfterBlock {
                // The line after the target's block has been read, so its end is known
                guard document.lines.count - 1 > targetIndex else {
                    return false
                }
                let role = document.lines[document.lines.count - 1].role
                return !role.joinsBlockAbove && fence == nil && !isTableOpen && pendingDefinitionLines == 0
            }
            return fence == nil && html == nil && !isTableOpen && !isInList && pendingDefinitionLines == 0
        }

        private var isTableOpen: Bool {
            if case .none = table {
                return false
            }
            return true
        }

        private mutating func process(_ line: Line, start: Int, contentEnd: Int, end: Int) {
            let bytes = Array(line.content.utf8)
            if fence != nil {
                if processFence(bytes, start: start, contentEnd: contentEnd, end: end) {
                    return
                }
            }
            if html != nil, processHTML(bytes, start: start, contentEnd: contentEnd, end: end) {
                return
            }
            var prefix = LineStructure.prefix(of: bytes, allowsDeepIndent: isInList)
            let quoteLevel = prefix.quoteLevel
            if isBlankLine(bytes, prefix) {
                if quoteLevel < listQuoteLevel {
                    isInList = false
                }
                isInParagraph = false
                table = .none
                isAfterBlankLine = true
                add(start, contentEnd, end, prefix, .blank)
                return
            }
            defer { isAfterBlankLine = false }
            updateListMembership(bytes, prefix)
            if prefix.startsIndentedCode {
                let joinsParagraph = isInParagraph && paragraphQuoteLevel == quoteLevel
                if !joinsParagraph {
                    isInParagraph = false
                }
                table = .none
                add(start, contentEnd, end, prefix, joinsParagraph ? .continuation : .indentedCode)
                return
            }
            if case .expectingDelimiter = table {
                table = .body
                add(start, contentEnd, end, prefix, .tableDelimiter)
                return
            }
            if case .body = table {
                if tableQuoteLevel == quoteLevel, prefix.item == nil, prefix.heading == nil, prefix.fence == nil,
                    !prefix.isThematicBreak
                {
                    add(start, contentEnd, end, prefix, .tableBody)
                    return
                }
                table = .none
            }
            if let item = prefix.item, isBlockedFromInterrupting(item, quoteLevel: quoteLevel) {
                blockedItem = item.isEmpty ? item : nil
                prefix.item = nil
                prefix.heading = nil
                prefix.fence = nil
                prefix.table = nil
            }
            if let level = prefix.setextLevel, isInParagraph, paragraphQuoteLevel == quoteLevel,
                prefix.indentColumns >= paragraphColumn
            {
                isInParagraph = false
                add(start, contentEnd, end, prefix, .setextUnderline(level))
                return
            }
            if prefix.item == nil, prefix.isThematicBreak {
                isInParagraph = false
                add(start, contentEnd, end, prefix, .thematicBreak)
                return
            }
            if let item = prefix.item {
                noteItem(item, quoteLevel: quoteLevel)
            }
            if prefix.heading != nil {
                isInParagraph = false
                add(start, contentEnd, end, prefix, .heading)
                return
            }
            if prefix.item == nil, prefix.indentColumns < LineStructure.indentedCodeColumns,
                let block = LineStructure.htmlBlockStart(in: bytes, from: prefix.contentStart),
                block.canInterruptParagraph || !isInParagraph
            {
                openHTML(block, bytes, prefix, quoteLevel: quoteLevel)
                isInParagraph = false
                table = .none
                add(start, contentEnd, end, prefix, .htmlBlock)
                return
            }
            if let marker = prefix.fence {
                fence = Fence(character: marker.character, length: marker.length)
                fenceQuoteLevel = quoteLevel
                fenceItemColumn = isInList && quoteLevel == 0 ? itemTextColumn : nil
                isInParagraph = false
                add(start, contentEnd, end, prefix, .fenceOpen)
                return
            }
            if let row = prefix.table, startsTable(row, quoteLevel: quoteLevel) {
                isInParagraph = false
                table = .expectingDelimiter(cells: row.cellCount)
                tableQuoteLevel = quoteLevel
                add(start, contentEnd, end, prefix, .tableHeader)
                return
            }
            let textStart = prefix.item?.textStart ?? prefix.contentStart
            if canStartParagraph(prefix, quoteLevel: quoteLevel),
                let read = readDefinition(
                    bytes,
                    from: textStart,
                    quoteLevel: quoteLevel,
                    start: start,
                    contentEnd: contentEnd,
                    end: end
                )
            {
                isInParagraph = false
                add(start, contentEnd, end, prefix, .definition)
                let first = document.lines.count - 1
                document.append(
                    LinkReferenceDefinition(
                        label: read.label,
                        lines: first...(first + read.extraLines),
                        parts: read.parts,
                        utf8Parts: read.utf8Parts
                    )
                )
                pendingDefinitionLines = read.extraLines
                return
            }
            addText(start, contentEnd, end, prefix, quoteLevel: quoteLevel)
        }

        private mutating func processFence(_ bytes: [UInt8], start: Int, contentEnd: Int, end: Int) -> Bool {
            let prefix = LineStructure.prefix(of: bytes, allowsDeepIndent: true)
            if prefix.quoteLevel < fenceQuoteLevel {
                fence = nil
                return false
            }
            // Code has no lazy continuation, so a less indented line ends the item and with it the fence
            if let column = fenceItemColumn, prefix.quoteLevel == 0, !LineStructure.isBlank(bytes[...]),
                prefix.indentColumns < column
            {
                fence = nil
                isInList = false
                return false
            }
            let reduced = reducedPrefix(prefix)
            fence = Fence.after(bytes, from: 0, current: fence, allowsDeepIndent: true)
            isAfterBlankLine = false
            isInParagraph = false
            add(start, contentEnd, end, reduced, fence == nil ? .fenceClose : .fenceContent)
            return true
        }

        private mutating func openHTML(_ block: HTMLBlockStart, _ bytes: [UInt8], _ prefix: Prefix, quoteLevel: Int) {
            html = (block.endMarker, quoteLevel)
            if let marker = block.endMarker,
                LineStructure.htmlBlockEnds(in: bytes, from: prefix.contentStart + 1, marker: marker)
            {
                html = nil
            }
        }

        // Returns whether the line belongs to the open HTML block; a blank line ends one that has no end marker
        private mutating func processHTML(_ bytes: [UInt8], start: Int, contentEnd: Int, end: Int) -> Bool {
            guard let open = html else {
                return false
            }
            let full = LineStructure.prefix(of: bytes, allowsDeepIndent: true)
            let prefix = reducedPrefix(full)
            if prefix.quoteLevel < open.quoteLevel {
                html = nil
                return false
            }
            // Quote markers the block was not opened in are raw text, so the line is not blank
            let isBlank = prefix.quoteLevel == open.quoteLevel && LineStructure.isBlank(bytes[prefix.contentStart...])
            defer {
                isAfterBlankLine = false
                isInParagraph = false
            }
            guard let marker = open.endMarker else {
                if isBlank {
                    html = nil
                    return false
                }
                add(start, contentEnd, end, prefix, .htmlBlock)
                return true
            }
            if LineStructure.htmlBlockEnds(in: bytes, from: prefix.contentStart, marker: marker) {
                html = nil
            }
            add(start, contentEnd, end, prefix, .htmlBlock)
            return true
        }

        // Only the container's markers and indentation: the text is not read for blocks
        private func reducedPrefix(_ prefix: Prefix) -> Prefix {
            var reduced = Prefix()
            reduced.quoteMarkers = prefix.quoteMarkers
            reduced.indentColumns = prefix.indentColumns
            reduced.contentStart = prefix.contentStart
            return reduced
        }

        private func isBlankLine(_ bytes: [UInt8], _ prefix: Prefix) -> Bool {
            prefix.item == nil && LineStructure.isBlank(bytes[prefix.contentStart...])
        }

        // A line leaves the list when it is unindented, not a lazy continuation and not an item
        private mutating func updateListMembership(_ bytes: [UInt8], _ prefix: Prefix) {
            guard isInList else {
                return
            }
            let quoteLevel = prefix.quoteLevel
            if quoteLevel < listQuoteLevel {
                isInList = false
                return
            }
            if quoteLevel > listQuoteLevel {
                if prefix.leadingColumns == 0 {
                    isInList = false
                }
                return
            }
            guard prefix.item == nil else {
                return
            }
            let isUnindented = prefix.leadingColumns == 0 && prefix.indentColumns == 0
            guard isUnindented else {
                return
            }
            let inner = Array(bytes[prefix.contentStart...])
            if isAfterBlankLine || !continuesParagraph(inner) {
                isInList = false
            }
        }

        private mutating func noteItem(_ item: ItemMarker, quoteLevel: Int) {
            if !isInList {
                listID += 1
                isInList = true
                listQuoteLevel = quoteLevel
            }
            currentListID = listID
            itemTextColumn = item.textColumn
        }

        // A list item that starts at the paragraph's own level cannot interrupt it unless it is non-empty and, when
        // numbered, starts at 1
        private func isBlockedFromInterrupting(_ item: ItemMarker, quoteLevel: Int) -> Bool {
            guard isInParagraph, paragraphQuoteLevel == quoteLevel, item.indentColumns >= paragraphColumn else {
                return false
            }
            if item.isEmpty {
                return true
            }
            if case .number(let value, _) = item.kind {
                return value != 1
            }
            return false
        }

        private func startsTable(_ row: TableRow, quoteLevel: Int) -> Bool {
            guard let next = peekLine() else {
                return false
            }
            let nextPrefix = LineStructure.prefix(of: Array(next.content.utf8), allowsDeepIndent: isInList)
            guard nextPrefix.quoteLevel == quoteLevel, !nextPrefix.startsIndentedCode, nextPrefix.item == nil,
                let nextRow = nextPrefix.table
            else {
                return false
            }
            return nextRow.isDelimiter && nextRow.cellCount == row.cellCount
        }

        private func peekLine() -> Line? {
            var copy = lines
            return copy.next()
        }

        private func canStartParagraph(_ prefix: Prefix, quoteLevel: Int) -> Bool {
            !isInParagraph || quoteLevel > paragraphQuoteLevel || prefix.item != nil
        }

        private mutating func addText(_ start: Int, _ contentEnd: Int, _ end: Int, _ prefix: Prefix, quoteLevel: Int) {
            // A line with fewer quote markers than the paragraph joins it lazily
            let joins = isInParagraph && quoteLevel <= paragraphQuoteLevel && prefix.item == nil
            if let item = prefix.item {
                isInParagraph = !item.isEmpty
                paragraphColumn = item.textColumn
            } else if !joins {
                isInParagraph = true
                paragraphColumn = isInList ? min(prefix.indentColumns, itemTextColumn) : 0
            }
            if !joins {
                paragraphQuoteLevel = quoteLevel
            }
            add(start, contentEnd, end, prefix, joins ? .continuation : .text)
        }

        private mutating func add(
            _ start: Int,
            _ contentEnd: Int,
            _ end: Int,
            _ prefix: Prefix,
            _ role: Role
        ) {
            let info = LineInfo(
                start: start,
                contentEnd: contentEnd,
                end: end,
                utf8Start: currentUTF8.start,
                utf8End: currentUTF8.end,
                prefix: prefix,
                role: role,
                isInList: isInList,
                listID: isInList ? currentListID : nil,
                blockedItem: blockedItem
            )
            blockedItem = nil
            document.append(info)
        }

        private struct DefinitionRead {
            let label: String
            let extraLines: Int
            let parts: [NSRange]
            let utf8Parts: [Range<Int>]
        }

        private func readDefinition(
            _ bytes: [UInt8],
            from textStart: Int,
            quoteLevel: Int,
            start: Int,
            contentEnd: Int,
            end: Int
        ) -> DefinitionRead? {
            guard textStart < bytes.count, bytes[textStart] == UInt8(ascii: "[") else {
                return nil
            }
            var following = lines
            var nextStart = end
            var nextUTF8Start = currentUTF8.end
            var extra: [NSRange] = []
            var extraUTF8: [Range<Int>] = []
            let match = LineStructure.matchDefinition(bytes[textStart...]) {
                guard let line = following.next() else {
                    return nil
                }
                let lineBytes = Array(line.content.utf8)
                let prefix = LineStructure.prefix(of: lineBytes, allowsDeepIndent: true)
                let lineEnd = nextStart + line.content.utf16.count
                let range = NSRange(
                    location: nextStart + prefix.contentStart,
                    length: lineEnd - nextStart - prefix.contentStart
                )
                let utf8Range =
                    (nextUTF8Start + prefix.contentStart)..<(nextUTF8Start + lineBytes.count)
                nextStart = lineEnd + (line.ending?.text.utf16.count ?? 0)
                nextUTF8Start += lineBytes.count + (line.ending?.text.utf8.count ?? 0)
                guard prefix.quoteLevel == quoteLevel, !LineStructure.isBlank(lineBytes[prefix.contentStart...]) else {
                    return nil
                }
                extra.append(range)
                extraUTF8.append(utf8Range)
                return lineBytes[prefix.contentStart...]
            }
            guard let match else {
                return nil
            }
            let first = NSRange(location: start + textStart, length: contentEnd - start - textStart)
            return DefinitionRead(
                label: match.label,
                extraLines: match.extraLines,
                parts: [first] + extra.prefix(match.extraLines),
                utf8Parts: [(currentUTF8.start + textStart)..<(currentUTF8.start + bytes.count)]
                    + extraUTF8.prefix(match.extraLines)
            )
        }
    }
}

extension LineStructure {
    // An unindented line right after an item's text joins the item's paragraph unless it starts another block
    static func continuesParagraph(_ bytes: [UInt8]) -> Bool {
        guard let first = bytes.first else {
            return false
        }
        let blockStarts: [UInt8] = [UInt8(ascii: ">"), UInt8(ascii: "#"), UInt8(ascii: "`"), UInt8(ascii: "~")]
        return !blockStarts.contains(first) && !isThematicBreak(bytes, from: 0, marker: first)
    }

    struct Fence {
        let character: UInt8
        let length: Int

        // Indented code is not a fence, except inside a list, where the indentation belongs to an item
        static func after(_ bytes: [UInt8], from start: Int, current: Fence?, allowsDeepIndent: Bool) -> Fence? {
            var index = start
            while true {
                let blanksStart = index
                while index < bytes.count, isBlankByte(bytes[index]) {
                    index += 1
                }
                let columns = LineStructure.columns(of: bytes[blanksStart..<index])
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
                let isBlank = LineStructure.isBlank(rest)
                return character == current.character && run >= current.length && isBlank ? nil : current
            }
            if character == UInt8(ascii: "`"), rest.contains(UInt8(ascii: "`")) {
                return nil
            }
            return Fence(character: character, length: run)
        }
    }
}
