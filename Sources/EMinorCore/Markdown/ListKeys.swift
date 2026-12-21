import Foundation

/// The rules for the keys that edit lists. Each returns `nil` when the key keeps its ordinary behaviour.
///
/// The structure is read from the text itself, never from styling, so the rules are right for text newer than any
/// styling.
public enum ListKeys {
    /// `Return` in a list item: the next item, or, on an empty item, one level out or the end of the list. A selection
    /// is replaced first. `nil` outside lists, inside code and with the caret at or inside an item's marker.
    public static func returnKey(selection: NSRange, body: String) -> EditResult? {
        replacingSelection(selection, in: body) { caret, text in
            guard let context = ItemContext(caret: caret, body: text) else {
                return nil
            }
            let isOnItemLine = context.document.lineIndex(containing: caret) == context.itemIndex
            let isEmpty = context.item.textStart == context.bytes.count
            return isOnItemLine && isEmpty ? context.leavingEmptyItem() : context.nextItem()
        }
    }

    /// `⇧Return` in a list item: a new line in the same item, indented to its text, with the note's own line ending.
    public static func lineBreak(selection: NSRange, body: String) -> EditResult? {
        replacingSelection(selection, in: body) { caret, text in
            ItemContext(caret: caret, body: text)?.continuationLine()
        }
    }

    static func replacingSelection(
        _ selection: NSRange,
        in body: String,
        rule: (_ caret: Int, _ body: String) -> EditResult?
    ) -> EditResult? {
        let text = body as NSString
        guard selection.location >= 0, selection.length >= 0, NSMaxRange(selection) <= text.length else {
            return nil
        }
        guard selection.length > 0 else {
            return rule(selection.location, body)
        }
        let remaining = text.replacingCharacters(in: selection, with: "")
        guard let result = rule(selection.location, remaining) else {
            return nil
        }
        return EditResult(
            edits: mapped(result.edits, deleting: selection),
            selection: result.selection
        )
    }

    // The edits were computed on the text without `deleted`; they are put back into the coordinates of the text with it
    private static func mapped(_ edits: [TextEdit], deleting deleted: NSRange) -> [TextEdit] {
        var mapped: [TextEdit] = []
        var isDeletionDone = false
        let deletion = TextEdit(range: deleted, replacement: "")
        for edit in edits {
            let lower = edit.range.location
            let upper = NSMaxRange(edit.range)
            if upper < deleted.location || (upper == deleted.location && lower < upper) {
                mapped.append(edit)
            } else if lower > deleted.location {
                if !isDeletionDone {
                    mapped.append(deletion)
                    isDeletionDone = true
                }
                let shifted = NSRange(location: lower + deleted.length, length: edit.range.length)
                mapped.append(TextEdit(range: shifted, replacement: edit.replacement))
            } else {
                let widened = NSRange(location: lower, length: edit.range.length + deleted.length)
                mapped.append(TextEdit(range: widened, replacement: edit.replacement))
                isDeletionDone = true
            }
        }
        if !isDeletionDone {
            mapped.append(deletion)
        }
        return mapped
    }

    /// The item a caret belongs to, with the line it is on
    struct ItemContext {
        let body: String
        let caret: Int
        let document: LineStructure.Document
        let itemIndex: Int
        let item: LineStructure.ItemMarker
        let bytes: [UInt8]
        let lineEnding: String

        init?(caret: Int, body: String) {
            let document = LineStructure.scan(body, through: caret)
            guard let caretIndex = document.lineIndex(containing: caret) else {
                return nil
            }
            let caretLine = document.lines[caretIndex]
            guard !caretLine.role.isLiteral,
                let itemIndex = ItemContext.itemIndex(for: caretIndex, in: document),
                let item = document.lines[itemIndex].keyItem
            else {
                return nil
            }
            // A caret in or before the marker keeps its ordinary Return
            if itemIndex == caretIndex, caret - caretLine.start < item.textStart {
                return nil
            }
            self.body = body
            self.caret = caret
            self.document = document
            self.itemIndex = itemIndex
            self.item = item
            let info = document.lines[itemIndex]
            let utf8 = body.utf8
            let from = utf8.index(utf8.startIndex, offsetBy: info.utf8Start)
            let to = utf8.index(utf8.startIndex, offsetBy: info.utf8End - (info.end - info.contentEnd))
            self.bytes = Array(utf8[from..<to])
            self.lineEnding = document.lineEnding
        }

        private var line: LineStructure.LineInfo { document.lines[itemIndex] }

        private var markerLead: String {
            String(decoding: bytes[0..<item.start], as: UTF8.self)
        }

        func continuationLine() -> EditResult {
            let indentation = String(repeating: " ", count: max(0, item.textColumn - item.indentColumns))
            return insertion(lineEnding + markerLead + indentation)
        }

        func nextItem() -> EditResult {
            let number: Int?
            var renumbering: [TextEdit] = []
            if case .number(let value, _) = item.kind {
                let run = ListKeys.siblings(of: itemIndex, in: document)
                let isEqual = ListKeys.isEqualNumbered(run, in: document)
                number = min(isEqual ? value : value + 1, LineStructure.maxListNumber)
                if !isEqual, let position = run.firstIndex(of: itemIndex) {
                    renumbering = ListKeys.renumbering(run[(position + 1)...], from: value + 2, in: document)
                }
            } else {
                number = nil
            }
            var result = insertion(lineEnding + newMarker(number: number))
            result = EditResult(edits: result.edits + renumbering, selection: result.selection)
            return result
        }

        func leavingEmptyItem() -> EditResult {
            guard let parentIndex = parentIndex() else {
                return removingMarker()
            }
            return movingOut(toParent: parentIndex)
        }

        private func insertion(_ text: String) -> EditResult {
            EditResult(
                edits: [TextEdit(range: NSRange(location: caret, length: 0), replacement: text)],
                selection: NSRange(location: caret + text.utf16.count, length: 0)
            )
        }

        private func newMarker(number: Int?) -> String {
            var marker = markerLead
            switch item.kind {
            case .bullet(let character):
                marker.append(character)
            case .number(_, let delimiter):
                marker += "\(number ?? 0)\(delimiter)"
            }
            let afterMarker = item.checkbox?.lowerBound ?? item.textStart
            marker += String(decoding: bytes[item.markerEnd..<afterMarker], as: UTF8.self)
            if let checkbox = item.checkbox {
                marker += "[ ]" + String(decoding: bytes[checkbox.upperBound..<item.textStart], as: UTF8.self)
            }
            return marker
        }

        private func removingMarker() -> EditResult {
            let keepsQuote = !line.prefix.quoteMarkers.isEmpty
            let from = line.start + (keepsQuote ? item.start : 0)
            var edits = [TextEdit(range: NSRange(location: from, length: line.contentEnd - from), replacement: "")]
            if case .number(let value, _) = item.kind {
                edits += ListKeys.renumberingAfterRemoving(itemIndex, numbered: value, in: document)
            }
            return EditResult(edits: edits, selection: NSRange(location: from, length: 0))
        }

        private func movingOut(toParent parentIndex: Int) -> EditResult {
            guard let parent = document.lines[parentIndex].keyItem else {
                return removingMarker()
            }
            var blanksStart = item.start
            while blanksStart > 0,
                bytes[blanksStart - 1] == UInt8(ascii: " ") || bytes[blanksStart - 1] == UInt8(ascii: "\t")
            {
                blanksStart -= 1
            }
            let indentation = String(repeating: " ", count: parent.indentColumns)
            var edits = [
                TextEdit(
                    range: NSRange(location: line.start + blanksStart, length: item.start - blanksStart),
                    replacement: indentation
                )
            ]
            var lengthChange = indentation.utf16.count - (item.start - blanksStart)
            if case .number(let value, let delimiter) = item.kind {
                let joined = ListKeys.siblings(of: parentIndex, in: document)
                let preceding = joined.last { $0 < itemIndex }
                var newNumber = value
                var following: [TextEdit] = []
                if let preceding,
                    case .number(let previous, let previousDelimiter)? = document.lines[preceding].keyItem?.kind,
                    previousDelimiter == delimiter
                {
                    let isEqual = ListKeys.isEqualNumbered(joined, in: document)
                    newNumber = min(isEqual ? previous : previous + 1, LineStructure.maxListNumber)
                    if !isEqual {
                        following = ListKeys.renumbering(
                            joined.filter { $0 > itemIndex },
                            from: newNumber + 1,
                            in: document
                        )
                    }
                }
                if newNumber != value {
                    let digits = item.markerEnd - 1 - item.start
                    edits.append(
                        TextEdit(
                            range: NSRange(location: line.start + item.start, length: digits),
                            replacement: String(newNumber)
                        )
                    )
                    lengthChange += String(newNumber).utf16.count - digits
                }
                edits += following
            }
            let end = line.start + (line.contentEnd - line.start) + lengthChange
            return EditResult(edits: edits, selection: NSRange(location: end, length: 0))
        }

        private func parentIndex() -> Int? {
            ListKeys.parent(of: itemIndex, in: document)
        }

        static func itemIndex(for index: Int, in document: LineStructure.Document) -> Int? {
            let line = document.lines[index]
            if line.keyItem != nil {
                return index
            }
            guard line.isInList, line.role == .text || line.role == .continuation else {
                return nil
            }
            let column = line.prefix.indentColumns + (line.prefix.quoteLevel > 0 ? 1 : 0)
            var nearest: Int?
            var candidate = index - 1
            while candidate >= 0, document.lines[candidate].isInList, document.lines[candidate].listID == line.listID {
                let other = document.lines[candidate]
                if !other.role.isLiteral, let item = other.keyItem, other.prefix.quoteLevel == line.prefix.quoteLevel {
                    nearest = nearest ?? candidate
                    if item.textColumn <= column {
                        return candidate
                    }
                }
                candidate -= 1
            }
            return nearest
        }
    }
}
