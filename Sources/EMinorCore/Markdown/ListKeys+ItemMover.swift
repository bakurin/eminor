import Foundation

extension ListKeys {
    // The sibling runs of the items looked at, computed once per run instead of once per item
    struct SiblingRuns {
        private var runs: [[Int]] = []
        private var runOf: [Int: Int] = [:]
        private var positionOf: [Int: Int] = [:]
        private var equalNumbered: [Int: Bool] = [:]

        mutating func run(of index: Int, in document: LineStructure.Document) -> (run: [Int], position: Int) {
            if let id = runOf[index], let position = positionOf[index] {
                return (runs[id], position)
            }
            let run = ListKeys.siblings(of: index, in: document)
            let id = runs.count
            runs.append(run)
            for (position, member) in run.enumerated() {
                runOf[member] = id
                positionOf[member] = position
            }
            return (run, positionOf[index] ?? 0)
        }

        mutating func isEqualNumbered(_ run: [Int], in document: LineStructure.Document) -> Bool {
            guard let head = run.first else {
                return false
            }
            if let known = equalNumbered[head] {
                return known
            }
            let value = ListKeys.isEqualNumbered(run, in: document)
            equalNumbered[head] = value
            return value
        }
    }

    struct ItemMover {
        enum Direction {
            case indent
            case outdent
        }

        struct Move {
            let index: Int
            let delta: Int
            let parent: Int
        }

        let selection: NSRange
        let body: String
        let direction: Direction
        let document: LineStructure.Document
        // The items the selection touches, without those inside another selected item
        let tops: [Int]
        let blocks: [Int: ClosedRange<Int>]
        private var siblingRuns = SiblingRuns()

        init?(selection: NSRange, body: String, direction: Direction) {
            let length = body.utf16.count
            guard selection.location >= 0, selection.length >= 0, NSMaxRange(selection) <= length else {
                return nil
            }
            let document = LineStructure.scan(body, through: NSMaxRange(selection))
            guard let first = document.lineIndex(containing: selection.location),
                var last = document.lineIndex(containing: NSMaxRange(selection))
            else {
                return nil
            }
            if selection.length > 0, last > first, document.lines[last].start == NSMaxRange(selection) {
                last -= 1
            }
            guard !document.lines[first].role.isLiteral else {
                return nil
            }
            var items: [Int] = []
            var seen = Set<Int>()
            for index in first...last where !document.lines[index].role.isLiteral {
                if let item = ListKeys.ItemContext.itemIndex(for: index, in: document), seen.insert(item).inserted {
                    items.append(item)
                }
            }
            guard !items.isEmpty else {
                return nil
            }
            self.selection = selection
            self.body = body
            self.direction = direction
            self.document = document
            var tops: [Int] = []
            var blocks: [Int: ClosedRange<Int>] = [:]
            var latest: ClosedRange<Int>?
            for item in items {
                if let latest, latest.contains(item) {
                    continue
                }
                let block = Self.block(of: item, in: document)
                tops.append(item)
                blocks[item] = block
                latest = block
            }
            self.tops = tops
            self.blocks = blocks
        }

        mutating func result() -> EditResult {
            let moves = self.moves()
            guard !moves.isEmpty else {
                return EditResult(edits: [], selection: selection)
            }
            var changes: [Formatting.Change] = []
            for move in moves {
                for index in blocks[move.index] ?? Self.block(of: move.index, in: document) {
                    if let change = reindentation(of: index, by: move.delta) {
                        changes.append(change)
                    }
                }
            }
            changes += renumbering(for: moves)
            return Formatting.result(changes, selection: selection)
        }

        private mutating func moves() -> [Move] {
            var moves: [Move] = []
            var moveByIndex: [Int: Move] = [:]
            let topSet = Set(tops)
            let parents = direction == .outdent ? Self.parents(of: topSet, in: document) : [:]
            for index in tops {
                switch direction {
                case .indent:
                    let (run, position) = siblingRuns.run(of: index, in: document)
                    guard position > 0, let item = document.lines[index].keyItem else {
                        continue
                    }
                    let previous = run[position - 1]
                    if let earlier = moveByIndex[previous] {
                        let move = Move(index: index, delta: earlier.delta, parent: earlier.parent)
                        moves.append(move)
                        moveByIndex[index] = move
                    } else if topSet.contains(previous) {
                        continue
                    } else if let sibling = document.lines[previous].keyItem {
                        let delta = sibling.indentColumns + Self.contentWidth(of: sibling) - item.indentColumns
                        let move = Move(index: index, delta: delta, parent: previous)
                        moves.append(move)
                        moveByIndex[index] = move
                    }
                case .outdent:
                    guard let parent = parents[index], let item = document.lines[index].keyItem,
                        let parentItem = document.lines[parent].keyItem
                    else {
                        continue
                    }
                    moves.append(
                        Move(index: index, delta: -(item.indentColumns - parentItem.indentColumns), parent: parent)
                    )
                }
            }
            return moves
        }

        // The nearest shallower item above each of `targets`, as `ListKeys.parent(of:in:)` finds it, in one pass
        private static func parents(of targets: Set<Int>, in document: LineStructure.Document) -> [Int: Int] {
            var result: [Int: Int] = [:]
            var stacks: [Int: [(index: Int, column: Int)]] = [:]
            var currentList: Int?
            for (index, line) in document.lines.enumerated() {
                guard line.isInList, let list = line.listID else {
                    stacks = [:]
                    currentList = nil
                    continue
                }
                if list != currentList {
                    stacks = [:]
                    currentList = list
                }
                guard let item = line.keyItem else {
                    continue
                }
                let quoteLevel = line.prefix.quoteLevel
                var stack = stacks[quoteLevel] ?? []
                stacks[quoteLevel] = nil
                if line.role.isLiteral {
                    if targets.contains(index), let parent = stack.last(where: { $0.column < item.indentColumns }) {
                        result[index] = parent.index
                    }
                } else {
                    while let top = stack.last, top.column >= item.indentColumns {
                        stack.removeLast()
                    }
                    if targets.contains(index), let parent = stack.last {
                        result[index] = parent.index
                    }
                    stack.append((index, item.indentColumns))
                }
                stacks[quoteLevel] = stack
            }
            return result
        }

        // The item line and what belongs to it: continuation lines and deeper items
        private static func block(of index: Int, in document: LineStructure.Document) -> ClosedRange<Int> {
            let line = document.lines[index]
            let indentation = line.keyItem?.indentColumns ?? 0
            var end = index
            var next = index + 1
            while next < document.lines.count, document.lines[next].isInList,
                document.lines[next].listID == line.listID
            {
                let other = document.lines[next]
                if !other.role.isLiteral, let item = other.keyItem, item.indentColumns <= indentation {
                    break
                }
                end = next
                next += 1
            }
            return index...end
        }

        // The column nested content must reach, which for a task item stops before its checkbox
        private static func contentWidth(of item: LineStructure.ItemMarker) -> Int {
            let markerWidth = item.markerEnd - item.start
            let afterMarker = item.checkbox?.lowerBound ?? item.textStart
            let gap = afterMarker - item.markerEnd
            return gap > 4 ? markerWidth + 1 : markerWidth + gap
        }

        private func lineBytes(_ info: LineStructure.LineInfo) -> [UInt8] {
            let utf8 = body.utf8
            let from = utf8.index(utf8.startIndex, offsetBy: info.utf8Start)
            let to = utf8.index(utf8.startIndex, offsetBy: info.utf8End - (info.end - info.contentEnd))
            return Array(utf8[from..<to])
        }

        private func reindentation(of index: Int, by delta: Int) -> Formatting.Change? {
            let info = document.lines[index]
            let bytes = lineBytes(info)
            let anchor = info.prefix.quoteMarkers.last?.upperBound ?? 0
            guard anchor <= bytes.count, bytes[anchor...].contains(where: { !LineStructure.isBlankByte($0) }) else {
                return nil
            }
            var runEnd = anchor
            while runEnd < bytes.count, LineStructure.isBlankByte(bytes[runEnd]) {
                runEnd += 1
            }
            let runWidth = LineStructure.columns(of: bytes[anchor..<runEnd])
            // A tab stretches to the next stop, so spaces added or removed next to it would not move the item
            if bytes[anchor..<runEnd].contains(UInt8(ascii: "\t")) {
                let spaces = String(repeating: " ", count: max(0, runWidth + delta))
                return Formatting.Change(NSRange(location: info.start + anchor, length: runEnd - anchor), spaces)
            }
            if delta > 0 {
                return Formatting.Change(
                    NSRange(location: info.start + anchor, length: 0),
                    String(repeating: " ", count: delta)
                )
            }
            var removed = 0
            while anchor + removed < bytes.count, LineStructure.isBlankByte(bytes[anchor + removed]),
                LineStructure.columns(of: bytes[anchor..<(anchor + removed)]) < -delta
            {
                removed += 1
            }
            guard removed > 0 else {
                return nil
            }
            return Formatting.Change(NSRange(location: info.start + anchor, length: removed), "")
        }

        private mutating func renumbering(for moves: [Move]) -> [Formatting.Change] {
            var edits: [TextEdit] = []
            var groups: [Int: [Move]] = [:]
            var order: [Int] = []
            for move in moves {
                if groups[move.parent] == nil {
                    order.append(move.parent)
                }
                groups[move.parent, default: []].append(move)
            }
            for parent in order {
                edits += destinationRenumbering(parent: parent, moves: groups[parent] ?? [])
            }
            if direction == .indent {
                edits += sourceRenumbering(moves)
            }
            var seen = Set<Int>()
            return edits.filter { seen.insert($0.range.location).inserted }.map {
                Formatting.Change($0.range, $0.replacement)
            }
        }

        private func number(of index: Int) -> (value: Int, delimiter: Character)? {
            guard case .number(let value, let delimiter)? = document.lines[index].keyItem?.kind else {
                return nil
            }
            return (value, delimiter)
        }

        private func setNumber(_ requested: Int, on index: Int) -> TextEdit? {
            let value = min(requested, LineStructure.maxListNumber)
            let info = document.lines[index]
            guard let item = info.keyItem, let current = number(of: index), current.value != value else {
                return nil
            }
            let range = NSRange(location: info.start + item.start, length: item.markerEnd - 1 - item.start)
            return TextEdit(range: range, replacement: String(value))
        }

        // The numbers of the moved items in the list they join, and of the items that follow them there
        private mutating func destinationRenumbering(parent: Int, moves: [Move]) -> [TextEdit] {
            guard let first = moves.first, let own = number(of: first.index) else {
                return []
            }
            let predecessor = predecessor(of: parent, before: first.index)
            let placed = predecessor.map { siblingRuns.run(of: $0, in: document) }
            let run = placed?.run ?? []
            var isEqual = false
            var next = own.value
            if let predecessor, let before = number(of: predecessor), before.delimiter == own.delimiter {
                isEqual = run.count == 1 ? before.value == own.value : siblingRuns.isEqualNumbered(run, in: document)
                next = isEqual ? before.value : before.value + 1
            } else if predecessor == nil, direction == .indent {
                // A list that starts at another number cannot interrupt the paragraph above it
                let values = moves.compactMap { number(of: $0.index)?.value }
                isEqual = values.count >= 2 && values.allSatisfy { $0 == values[0] }
                next = 1
            }
            var edits: [TextEdit] = []
            var last = next - 1
            for move in moves {
                guard let current = number(of: move.index), current.delimiter == own.delimiter else {
                    continue
                }
                if let edit = setNumber(next, on: move.index) {
                    edits.append(edit)
                }
                last = next
                if !isEqual {
                    next += 1
                }
            }
            if direction == .outdent, !isEqual, let predecessor, number(of: predecessor) != nil,
                let position = placed?.position
            {
                let following = run[(position + 1)...].filter { $0 > first.index }
                edits += ListKeys.renumbering(following, from: last + 1, in: document)
            }
            return edits
        }

        // The item the moved items follow in their new list: the last child of the item they nest under (none when it
        // has no children yet), or the item they move out of
        private func predecessor(of parent: Int, before index: Int) -> Int? {
            guard direction == .indent else {
                return parent
            }
            guard let parentItem = document.lines[parent].keyItem else {
                return nil
            }
            var children: [Int] = []
            var shallowest = Int.max
            for line in (parent + 1)..<index {
                let info = document.lines[line]
                if !info.role.isLiteral, let item = info.keyItem, item.indentColumns > parentItem.indentColumns,
                    info.prefix.quoteLevel == document.lines[parent].prefix.quoteLevel
                {
                    children.append(line)
                    shallowest = min(shallowest, item.indentColumns)
                }
            }
            return children.last { document.lines[$0].keyItem?.indentColumns == shallowest }
        }

        // The items that stay behind close the gap the moved ones leave
        private mutating func sourceRenumbering(_ moves: [Move]) -> [TextEdit] {
            var edits: [TextEdit] = []
            var handled = Set<Int>()
            let moved = Set(moves.map(\.index))
            for move in moves {
                let run = siblingRuns.run(of: move.index, in: document).run
                guard let head = run.first, handled.insert(head).inserted,
                    !siblingRuns.isEqualNumbered(run, in: document),
                    let firstMoved = run.firstIndex(where: moved.contains), firstMoved > 0,
                    let before = number(of: run[firstMoved - 1])
                else {
                    continue
                }
                let remaining = run[firstMoved...].filter { !moved.contains($0) }
                edits += ListKeys.renumbering(remaining, from: before.value + 1, in: document)
            }
            return edits
        }
    }
}
