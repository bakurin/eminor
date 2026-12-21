#if os(macOS)
    import EMinorCore
    import Foundation

    extension VisualModel {
        /// The table of the parse with this identity, whatever the edits logged since.
        public func table(for identity: VisualID) -> VisualTable? {
            guard let tables = base?.styling.visual.tables else {
                return nil
            }
            if case .block(.table, let ordinal) = identity, tables.indices.contains(ordinal),
                tables[ordinal].blockID == identity
            {
                return tables[ordinal]
            }
            return tables.first { $0.blockID == identity }
        }

        /// The lines of the table or code block with this identity in the text now, from its first line to the end of
        /// its last. `nil` for an identity the parse does not have.
        public func blockRange(of identity: VisualID) -> NSRange? {
            guard let base else {
                return nil
            }
            for block in base.styling.visual.blocks where block.id == identity {
                guard let first = block.lineRanges.first, let last = block.lineRanges.last else {
                    return nil
                }
                return changes.currentRange(coveringBase: NSUnionRange(first, last))
            }
            return nil
        }

        /// Whether the character at `offset` is the grid of a table in this model and in `previous` (a model of the
        /// same text under its own reveals) and both draw the same content.
        ///
        /// A table added or removed above renumbers the identities of the tables below it, so a grid that looks
        /// changed by identity can still be the same drawing.
        public func drawsSameGrid(
            as previous: VisualModel,
            at offset: Int,
            previousRevealed: Set<VisualID> = [],
            revealed: Set<VisualID> = []
        ) -> Bool {
            guard case let .replaced(.grid(newID)) = state(at: offset, revealed: revealed),
                case let .replaced(.grid(oldID)) = previous.state(at: offset, revealed: previousRevealed),
                let newTable = table(for: newID), let oldTable = previous.table(for: oldID)
            else {
                return false
            }
            return newTable.content == oldTable.content
        }
    }
#endif
