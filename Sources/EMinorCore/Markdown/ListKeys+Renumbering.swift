import Foundation

extension ListKeys {
    // The line indexes of the items in the same list, at the same indentation and of the same kind as the item on
    // `index`, in document order, the item itself included. Deeper items belong to the children, a shallower item
    // ends the run.
    static func siblings(of index: Int, in document: LineStructure.Document) -> [Int] {
        guard let item = document.lines[index].keyItem, let bounds = document.listBounds(around: index) else {
            return [index]
        }
        let quoteLevel = document.lines[index].prefix.quoteLevel
        var before: [Int] = []
        var line = index - 1
        while line >= bounds.lowerBound {
            if let other = candidate(at: line, matching: item, quoteLevel: quoteLevel, in: document) {
                guard other else {
                    break
                }
                before.append(line)
            }
            line -= 1
        }
        var after: [Int] = []
        line = index + 1
        while line <= bounds.upperBound {
            if let other = candidate(at: line, matching: item, quoteLevel: quoteLevel, in: document) {
                guard other else {
                    break
                }
                after.append(line)
            }
            line += 1
        }
        return before.reversed() + [index] + after
    }

    // Numbers that are all equal stay equal; a list of one item counts as numbered in sequence
    static func isEqualNumbered(_ indexes: [Int], in document: LineStructure.Document) -> Bool {
        let numbers = indexes.compactMap { index -> Int? in
            guard case .number(let value, _) = document.lines[index].keyItem?.kind else {
                return nil
            }
            return value
        }
        guard numbers.count == indexes.count, numbers.count >= 2, let first = numbers.first else {
            return false
        }
        return numbers.allSatisfy { $0 == first }
    }

    // The edits that number the items on `indexes` consecutively from `first`
    static func renumbering(
        _ indexes: some Sequence<Int>,
        from first: Int,
        in document: LineStructure.Document
    ) -> [TextEdit] {
        var edits: [TextEdit] = []
        var next = first
        for index in indexes {
            let line = document.lines[index]
            guard let item = line.keyItem, case .number(let value, _) = item.kind else {
                continue
            }
            let number = min(next, LineStructure.maxListNumber)
            if value != number {
                let range = NSRange(location: line.start + item.start, length: item.markerEnd - 1 - item.start)
                edits.append(TextEdit(range: range, replacement: String(number)))
            }
            next += 1
        }
        return edits
    }

    // The edits that renumber the items after `index` as if the item on `index` held `number`, or none when the
    // list keeps equal numbers
    static func renumberingAfter(
        _ index: Int,
        numbered number: Int,
        in document: LineStructure.Document
    ) -> [TextEdit] {
        let run = siblings(of: index, in: document)
        guard !isEqualNumbered(run, in: document), let position = run.firstIndex(of: index) else {
            return []
        }
        return renumbering(run[(position + 1)...], from: number + 1, in: document)
    }

    // The edits for the items after the item on `index`, which stops being an item. When it was the first of its list,
    // the items after it keep their numbers, because the list starts where they do.
    static func renumberingAfterRemoving(
        _ index: Int,
        numbered number: Int,
        in document: LineStructure.Document
    ) -> [TextEdit] {
        guard siblings(of: index, in: document).first != index else {
            return []
        }
        return renumberingAfter(index, numbered: number - 1, in: document)
    }

    // `nil` for a line that is no concern of the run, `false` when it ends the run
    private static func candidate(
        at line: Int,
        matching item: LineStructure.ItemMarker,
        quoteLevel: Int,
        in document: LineStructure.Document
    ) -> Bool? {
        let info = document.lines[line]
        guard !info.role.isLiteral, let other = info.keyItem, info.prefix.quoteLevel == quoteLevel else {
            return nil
        }
        if other.indentColumns > item.indentColumns {
            return nil
        }
        guard other.indentColumns == item.indentColumns else {
            return false
        }
        switch (item.kind, other.kind) {
        case (.bullet(let first), .bullet(let second)):
            return first == second
        case (.number(_, let first), .number(_, let second)):
            return first == second
        default:
            return false
        }
    }
}
