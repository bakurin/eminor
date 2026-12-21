import Foundation

extension Formatting {
    /// The block commands: headings, lists, Quote and Code Block, read from the lines around the selection.
    struct BlockFormatter {
        private typealias Info = LineStructure.LineInfo

        private struct Row {
            let index: Int
            let info: Info
            let bytes: [UInt8]

            var prefix: LineStructure.Prefix { info.prefix }
            var start: Int { info.start }
            var isBlank: Bool { info.role == .blank }
            var contentStart: Int { prefix.contentStart }
            var item: LineStructure.ItemMarker? { prefix.item }

            // After the last quote marker and the one blank it may absorb
            var containerEnd: Int {
                guard let last = prefix.quoteMarkers.last else {
                    return 0
                }
                let next = last.upperBound
                let hasBlank = next < bytes.count && LineStructure.isBlankByte(bytes[next])
                return next + (hasBlank ? 1 : 0)
            }

            var indentColumns: Int {
                LineStructure.columns(of: bytes[containerEnd..<max(containerEnd, contentStart)])
            }

            // The end of the heading or item marker with the blanks after it, or the content start without one
            var markerEnd: Int {
                if let item {
                    return item.textStart
                }
                if let heading = prefix.heading {
                    var end = heading.markerRange.upperBound
                    while end < bytes.count, bytes[end] == UInt8(ascii: " ") || bytes[end] == UInt8(ascii: "\t") {
                        end += 1
                    }
                    return end
                }
                return contentStart
            }

            func text(_ range: Range<Int>) -> String {
                String(decoding: bytes[range], as: UTF8.self)
            }
        }

        private let body: String
        private let selection: NSRange
        private var document = LineStructure.Document()
        private var firstLine = 0
        private var lastLine = 0

        init(body: String, selection: NSRange) {
            self.body = body
            self.selection = selection
            let through = selection.length > 0 ? selection.location + selection.length - 1 : selection.location
            document = LineStructure.scan(body, through: through)
            if let last = document.lineIndex(containing: through) {
                lastLine = last
                // The line below may be the underline of a setext heading, which the scan stops short of
                if document.lines[last].end > document.lines[last].contentEnd,
                    document.lines[last].role == .text || document.lines[last].role == .continuation
                {
                    document = LineStructure.scan(body, through: document.lines[last].end)
                }
            }
            firstLine = min(document.lineIndex(containing: selection.location) ?? 0, lastLine)
        }

        func apply(_ command: FormatCommand) -> Outcome {
            guard !document.lines.isEmpty else {
                return .unavailable
            }
            switch command {
            case .heading1:
                return heading(1)
            case .heading2:
                return heading(2)
            case .heading3:
                return heading(3)
            case .bulletedList, .numberedList, .taskList:
                return list(command)
            case .quote:
                return quote()
            case .codeBlock:
                return codeBlock()
            case .bold, .italic, .strikethrough, .inlineCode, .link, .toggleTask:
                return .unavailable
            }
        }

        private func row(_ index: Int) -> Row {
            let info = document.lines[index]
            let text = UTF16Text.substring(
                of: body,
                in: NSRange(location: info.start, length: info.contentEnd - info.start)
            )
            return Row(index: index, info: info, bytes: Array(text.utf8))
        }

        private func isSetextUnderline(_ index: Int) -> Bool {
            guard document.lines.indices.contains(index), case .setextUnderline = document.lines[index].role else {
                return false
            }
            return true
        }

        // The cursor's line, or the non-blank lines of the selection without code and table lines. An underline
        // stands for its heading's text line
        private func targets(includingTables: Bool = false) -> [Row] {
            var indices: [Int] = []
            for index in firstLine...lastLine {
                let info = document.lines[index]
                if isSetextUnderline(index) {
                    if index > 0 {
                        indices.append(index - 1)
                    }
                } else if info.role.isLiteral {
                    continue
                } else if info.role.isTable {
                    if includingTables, let bounds = document.tableBounds(around: index) {
                        indices.append(contentsOf: bounds)
                    }
                } else if info.role != .blank {
                    indices.append(index)
                }
            }
            if indices.isEmpty, selection.length == 0, document.lines[firstLine].role == .blank {
                indices = [firstLine]
            }
            var seen = Set<Int>()
            return indices.sorted().filter { seen.insert($0).inserted }.map(row)
        }

        // Removes the underline of a setext heading whose text line is edited, keeping the text line's own ending
        private func underlineRemoval(of rows: [Row]) -> [Change] {
            rows.compactMap { row in
                guard isSetextUnderline(row.index + 1) else {
                    return nil
                }
                let underline = document.lines[row.index + 1]
                let range = NSRange(location: row.info.contentEnd, length: underline.contentEnd - row.info.contentEnd)
                return Change(range, "")
            }
        }

        private func finish(_ changes: [Change], for rows: [Row]) -> Outcome {
            .edit(Formatting.result(changes + underlineRemoval(of: rows), selection: selection))
        }

        private func replaceMarker(of row: Row, with marker: String, dropsIndent: Bool = false) -> Change? {
            let from = dropsIndent ? row.containerEnd : row.contentStart
            let to = max(row.markerEnd, from)
            if row.text(from..<to) == marker {
                return nil
            }
            return Change(NSRange(location: row.start + from, length: to - from), marker)
        }

        private func heading(_ level: Int) -> Outcome {
            let rows = targets()
            guard !rows.isEmpty else {
                return .unavailable
            }
            let removes = rows.allSatisfy { $0.prefix.heading?.level == level && !isSetextUnderline($0.index + 1) }
            let marker = removes ? "" : String(repeating: "#", count: level) + " "
            let changes = rows.compactMap {
                replaceMarker(of: $0, with: marker, dropsIndent: $0.item != nil && !removes)
            }
            return finish(changes, for: rows)
        }

        private func hasFormat(_ row: Row, _ command: FormatCommand) -> Bool {
            guard let item = row.item else {
                return false
            }
            switch command {
            case .bulletedList:
                if case .bullet = item.kind {
                    return item.checkbox == nil
                }
                return false
            case .numberedList:
                if case .number = item.kind {
                    return true
                }
                return false
            default:
                return item.checkbox != nil
            }
        }

        private func list(_ command: FormatCommand) -> Outcome {
            let rows = targets()
            guard !rows.isEmpty else {
                return .unavailable
            }
            if rows.allSatisfy({ hasFormat($0, command) && !isSetextUnderline($0.index + 1) }) {
                let changes = rows.compactMap { replaceMarker(of: $0, with: "", dropsIndent: true) }
                return finish(changes, for: rows)
            }
            var changes: [Change] = []
            var number = 0
            var delimiter = "."
            if command == .numberedList {
                (number, delimiter) = numberingStart(before: rows[0])
            }
            for row in rows {
                switch command {
                case .bulletedList:
                    if !hasFormat(row, command), let change = replaceMarker(of: row, with: "- ") {
                        changes.append(change)
                    }
                case .taskList:
                    if !hasFormat(row, command), let change = replaceMarker(of: row, with: "- [ ] ") {
                        changes.append(change)
                    }
                default:
                    if let change = replaceMarker(
                        of: row,
                        with: "\(min(number, LineStructure.maxListNumber))\(delimiter) "
                    ) {
                        changes.append(change)
                    }
                    number += 1
                }
            }
            return finish(changes, for: rows)
        }

        // A numbered item right above, at the same indentation and quote level, is continued
        private func numberingStart(before row: Row) -> (Int, String) {
            guard row.index > 0 else {
                return (1, ".")
            }
            let above = self.row(row.index - 1)
            guard above.info.role != .blank, let item = above.item, case .number(let value, let delimiter) = item.kind,
                above.prefix.quoteLevel == row.prefix.quoteLevel, above.indentColumns == row.indentColumns
            else {
                return (1, ".")
            }
            return (min(value + 1, LineStructure.maxListNumber), String(delimiter))
        }

        private func quote() -> Outcome {
            let rows = targets(includingTables: true)
            guard let first = rows.first, let last = rows.last else {
                return .unavailable
            }
            let targetIndices = Set(rows.map(\.index))
            let removes = rows.allSatisfy { $0.prefix.quoteLevel > 0 }
            // Code between the first and last line would end up outside the quote and split it in two
            if !removes, (first.index...last.index).contains(where: { document.lines[$0].role.isLiteral }) {
                return .unavailable
            }
            let blanks = (first.index...last.index)
                .filter { document.lines[$0].role == .blank && !targetIndices.contains($0) }
                .map(row)
            var changes: [Change] = []
            for row in (rows + blanks).sorted(by: { $0.index < $1.index }) {
                if removes {
                    guard let marker = row.prefix.quoteMarkers.first else {
                        continue
                    }
                    let end = marker.upperBound
                    let hasBlank =
                        end < row.bytes.count
                        && (row.bytes[end] == UInt8(ascii: " ") || row.bytes[end] == UInt8(ascii: "\t"))
                    changes.append(
                        Change(
                            NSRange(
                                location: row.start + marker.lowerBound,
                                length: end - marker.lowerBound + (hasBlank ? 1 : 0)
                            ),
                            ""
                        )
                    )
                } else {
                    let isBare =
                        row.isBlank && row.bytes.first != UInt8(ascii: ">")
                        && targetIndices.contains(row.index) == false
                    changes.append(Change(NSRange(location: row.start, length: 0), isBare ? ">" : "> "))
                }
            }
            return finish(changes, for: rows)
        }

        private func codeBlock() -> Outcome {
            let first = document.lines[firstLine]
            if first.role.isLiteral {
                guard let block = document.codeBlock(around: firstLine), block.isFenced else {
                    return .unavailable
                }
                return .edit(Formatting.result(removeFences(of: block), selection: selection))
            }
            var rows = (firstLine...lastLine).map(row)
            if selection.length > 0 {
                while rows.first?.isBlank == true {
                    rows.removeFirst()
                }
                while rows.last?.isBlank == true {
                    rows.removeLast()
                }
            }
            guard let head = rows.first, let tail = rows.last else {
                return .unavailable
            }
            let isWrappable = rows.allSatisfy {
                !$0.info.role.isLiteral && !$0.info.role.isTable && $0.prefix.quoteLevel == head.prefix.quoteLevel
            }
            let hasLaterItem = rows.dropFirst().contains { $0.item != nil }
            guard isWrappable, !hasLaterItem, head.item?.checkbox == nil else {
                return .unavailable
            }
            let ending = document.lineEnding
            let fence = String(repeating: "`", count: max(3, longestBacktickRun(in: rows) + 1))
            // A setext heading's underline belongs to its text line, so the fence closes after it
            let closeLocation =
                isSetextUnderline(tail.index + 1) ? document.lines[tail.index + 1].contentEnd : tail.info.contentEnd
            var changes: [Change] = []
            let closingPrefix: String
            if let item = head.item {
                let quoteText = head.text(0..<(head.prefix.quoteMarkers.last?.upperBound ?? 0))
                closingPrefix = quoteText + String(repeating: " ", count: item.textColumn)
                changes.append(
                    Change(NSRange(location: head.start + item.textStart, length: 0), fence + ending + closingPrefix)
                )
            } else {
                let prefixEnd = head.isBlank ? head.containerEnd : head.contentStart
                closingPrefix = head.text(0..<prefixEnd)
                changes.append(Change(NSRange(location: head.start, length: 0), closingPrefix + fence + ending))
            }
            changes.append(
                Change(NSRange(location: closeLocation, length: 0), ending + closingPrefix + fence, isTrailing: true)
            )
            return .edit(Formatting.result(changes, selection: selection))
        }

        private func removeFences(of block: LineStructure.CodeBlock) -> [Change] {
            let open = row(block.lines.lowerBound)
            var changes: [Change] = []
            let closing = block.closingFenceLine
            if let item = open.item {
                let next = block.lines.lowerBound + 1
                let joinsNext = next < document.lines.count && document.lines[next].role == .fenceContent
                let end =
                    joinsNext
                    ? document.lines[next].start + document.lines[next].prefix.contentStart : open.info.contentEnd
                let from = open.start + item.textStart
                changes.append(Change(NSRange(location: from, length: end - from), ""))
            } else if let closing, closing == block.lines.lowerBound + 1 {
                let close = document.lines[closing]
                return [Change(NSRange(location: open.start, length: close.end - open.start), "")]
            } else {
                changes.append(Change(NSRange(location: open.start, length: open.info.end - open.start), ""))
            }
            if let closing {
                let previous = document.lines[closing - 1].contentEnd
                let close = document.lines[closing]
                changes.append(
                    Change(NSRange(location: previous, length: close.contentEnd - previous), "", isTrailing: true)
                )
            }
            return changes
        }

        private func longestBacktickRun(in rows: [Row]) -> Int {
            var longest = 0
            for row in rows {
                var run = 0
                for byte in row.bytes {
                    run = byte == UInt8(ascii: "`") ? run + 1 : 0
                    longest = max(longest, run)
                }
            }
            return longest
        }
    }
}
