import Foundation

/// The tables and code blocks that differ between two markups of a note, on each side.
public struct VisualBlockChanges: Equatable, Sendable {
    /// Blocks of the older markup that have no counterpart in the newer one.
    public let removed: [VisualBlock]
    /// Blocks of the newer markup that have no counterpart in the older one.
    public let added: [VisualBlock]

    /// Whether the markups have the same blocks.
    public var isEmpty: Bool { removed.isEmpty && added.isEmpty }

    /// Changes with the blocks on each side.
    public init(removed: [VisualBlock], added: [VisualBlock]) {
        self.removed = removed
        self.added = added
    }
}

extension VisualMarkup {
    /// The tables and code blocks whose content or lines changed between two markups.
    ///
    /// A block matches its counterpart when its kind, line lengths and, for a table, content are equal; positions and
    /// identities are not compared, so a block that only moved matches. Blocks are matched in order from both ends,
    /// so a table added above many others leaves them unchanged.
    public static func changedBlocks(from old: VisualMarkup, to new: VisualMarkup) -> VisualBlockChanges {
        let oldBlocks = old.drawnBlocks
        let newBlocks = new.drawnBlocks
        let shared = min(oldBlocks.count, newBlocks.count)
        var prefix = 0
        while prefix < shared, oldBlocks[prefix].matches(newBlocks[prefix]) {
            prefix += 1
        }
        var suffix = 0
        while suffix < shared - prefix,
            oldBlocks[oldBlocks.count - 1 - suffix].matches(newBlocks[newBlocks.count - 1 - suffix])
        {
            suffix += 1
        }
        return VisualBlockChanges(
            removed: Array(oldBlocks[prefix..<(oldBlocks.count - suffix)].map(\.block)),
            added: Array(newBlocks[prefix..<(newBlocks.count - suffix)].map(\.block))
        )
    }

    // Tables are listed in the order of their blocks, so each table block takes the next table
    private var drawnBlocks: [DrawnBlock] {
        var result: [DrawnBlock] = []
        var nextTable = 0
        for block in blocks {
            switch block.kind {
            case .code:
                result.append(DrawnBlock(block: block, content: nil))
            case .table:
                var content: PreviewTable?
                if nextTable < tables.count, tables[nextTable].blockID == block.id {
                    content = tables[nextTable].content
                    nextTable += 1
                }
                result.append(DrawnBlock(block: block, content: content))
            case .quote, .list:
                break
            }
        }
        return result
    }
}

private struct DrawnBlock {
    let block: VisualBlock
    let content: PreviewTable?

    func matches(_ other: DrawnBlock) -> Bool {
        guard block.kind == other.block.kind, block.showsSource == other.block.showsSource,
            block.isLastInNote == other.block.isLastInNote, block.lineRanges.count == other.block.lineRanges.count
        else {
            return false
        }
        for index in block.lineRanges.indices
        where block.lineRanges[index].length != other.block.lineRanges[index].length {
            return false
        }
        return content == other.content
    }
}
