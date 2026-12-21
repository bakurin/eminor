#if os(macOS)
    import EMinorCore
    import Foundation

    /// Where a content line of a fenced code block sits among the content lines of its block, which Visual draws as
    /// one tinted area; the fence lines are left out of the layout.
    public enum VisualCodeLinePosition: Equatable, Sendable {
        case only
        case first
        case middle
        case last
    }

    extension VisualModel {
        /// The position in its code block of the line `line`, which must run to and include its line break, given the
        /// identities that show their source. `nil` for a line outside a collapsed fenced block, for a block that
        /// shows its source and for a block whose fence an edit since the parse cut into.
        public func codeLine(for line: NSRange, revealed: Set<VisualID> = []) -> VisualCodeLinePosition? {
            guard let base else {
                return nil
            }
            let markup = base.styling.visual
            let baseLine = changes.baseRange(coveringCurrent: line)
            for index in base.index.blockIndices(touching: baseLine, in: markup) {
                let block = markup.blocks[index]
                guard case .code(let isClosed) = block.kind, !block.showsSource, !revealed.contains(block.id),
                    block.lineRanges.count >= (isClosed ? 3 : 2)
                else {
                    continue
                }
                let lines = block.lineRanges
                let lastContent = isClosed ? lines.count - 2 : lines.count - 1
                guard
                    let lineIndex = (1...lastContent).first(where: {
                        lines[$0].location <= baseLine.location && baseLine.location < NSMaxRange(lines[$0])
                    })
                else {
                    continue
                }
                guard !changes.damages(base: lines[0]), !isClosed || !changes.damages(base: lines[lines.count - 1])
                else {
                    return nil
                }
                switch (lineIndex == 1, lineIndex == lastContent) {
                case (true, true): return .only
                case (true, false): return .first
                case (false, true): return .last
                case (false, false): return .middle
                }
            }
            return nil
        }
    }
#endif
