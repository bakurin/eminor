#if os(macOS)
    import EMinorCore
    import Foundation

    /// Running maxima of the ends of a markup's elements and blocks, so the ones around an offset are found without
    /// scanning the note.
    struct VisualMarkupIndex: Equatable, Sendable {
        private let elementMaxEnds: [Int]
        private let blockMaxEnds: [Int]

        init(markup: VisualMarkup) {
            var elementEnds: [Int] = []
            elementEnds.reserveCapacity(markup.elements.count)
            var maximum = 0
            for element in markup.elements {
                maximum = max(maximum, NSMaxRange(element.range))
                elementEnds.append(maximum)
            }
            elementMaxEnds = elementEnds
            var blockEnds: [Int] = []
            blockEnds.reserveCapacity(markup.blocks.count)
            maximum = 0
            for block in markup.blocks {
                maximum = max(maximum, block.lineRanges.last.map { NSMaxRange($0) } ?? 0)
                blockEnds.append(maximum)
            }
            blockMaxEnds = blockEnds
        }

        /// The indices, ascending, of the elements whose range overlaps or touches `range`.
        func elementIndices(touching range: NSRange, in markup: VisualMarkup) -> [Int] {
            let end = NSMaxRange(range)
            var index = Self.lastIndex(count: markup.elements.count) { markup.elements[$0].range.location <= end }
            var found: [Int] = []
            while index >= 0, elementMaxEnds[index] >= range.location {
                if NSMaxRange(markup.elements[index].range) >= range.location {
                    found.append(index)
                }
                index -= 1
            }
            return found.reversed()
        }

        /// The indices, ascending, of the blocks whose lines overlap or touch `range`.
        func blockIndices(touching range: NSRange, in markup: VisualMarkup) -> [Int] {
            let end = NSMaxRange(range)
            var index = Self.lastIndex(count: markup.blocks.count) {
                (markup.blocks[$0].lineRanges.first?.location ?? 0) <= end
            }
            var found: [Int] = []
            while index >= 0, blockMaxEnds[index] >= range.location {
                if let last = markup.blocks[index].lineRanges.last, NSMaxRange(last) >= range.location {
                    found.append(index)
                }
                index -= 1
            }
            return found.reversed()
        }

        // Binary search: the predicate must hold for a prefix of the indices
        private static func lastIndex(count: Int, where holds: (Int) -> Bool) -> Int {
            var low = 0
            var high = count
            while low < high {
                let middle = (low + high) / 2
                if holds(middle) {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low - 1
        }
    }
#endif
