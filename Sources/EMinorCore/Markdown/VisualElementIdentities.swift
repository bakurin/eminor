import Foundation

/// Hands out the identities of a note's elements in document order.
///
/// An element inside a block counts among the elements of the innermost block that holds it, so an edit in another
/// block never changes its identity. Every other element counts among the top-level elements.
struct VisualElementIdentities {
    private let blocks: [VisualBlock]
    private var nextBlockIndex = 0
    private var open: [(index: Int, end: Int)] = []
    private var topLevelCount = 0
    private var countsInBlock: [Int: Int] = [:]

    init(blocks: [VisualBlock]) {
        self.blocks = blocks
    }

    /// The identity of the next element, which must start at or after the previous one.
    mutating func next(forElementAt range: NSRange) -> VisualID {
        while nextBlockIndex < blocks.count, let first = blocks[nextBlockIndex].lineRanges.first,
            first.location <= range.location
        {
            let block = blocks[nextBlockIndex]
            let end = block.lineRanges.last.map { $0.location + $0.length } ?? first.location
            open.append((nextBlockIndex, end))
            nextBlockIndex += 1
        }
        while let last = open.last, last.end < range.location + range.length {
            open.removeLast()
        }
        guard let innermost = open.last, case let .block(blockClass, blockOrdinal) = blocks[innermost.index].id else {
            defer { topLevelCount += 1 }
            return .topLevelElement(ordinal: topLevelCount)
        }
        let ordinal = countsInBlock[innermost.index, default: 0]
        countsInBlock[innermost.index] = ordinal + 1
        return .element(inBlock: blockClass, blockOrdinal: blockOrdinal, ordinal: ordinal)
    }
}
