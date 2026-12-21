#if os(macOS)
    import EMinorCore
    import Foundation

    /// What Visual lays out on one line beyond the states of its characters: the quote bars, the rule of a thematic
    /// break and where a list item's text starts.
    public struct VisualLineLayout: Equatable, Sendable {
        /// The bars a quote line draws.
        public struct Quote: Equatable, Sendable {
            /// The number of bars, one per quote level.
            public let depth: Int
            /// How many bars continue through the gap to the line above, because that line is in the same quote.
            public let sharedAbove: Int
            /// How many bars continue through the gap to the line below.
            public let sharedBelow: Int

            public init(depth: Int, sharedAbove: Int, sharedBelow: Int) {
                self.depth = depth
                self.sharedAbove = sharedAbove
                self.sharedBelow = sharedBelow
            }
        }

        /// The quote the line is in; `nil` for a line outside a quote and for a quote line that shows its source.
        public let quote: Quote?
        /// The offset, in the text now, where the text of the list item that starts on this line begins. Wrapped lines
        /// of the item align with it. `nil` when the line starts no item, or when an edit since the parse makes the
        /// offset unknown.
        public let itemTextStart: Int?
        /// Whether the line is a thematic break drawn as a rule.
        public let isThematicBreak: Bool

        /// A line with nothing laid out beyond its characters.
        public static let plain = VisualLineLayout(quote: nil, itemTextStart: nil, isThematicBreak: false)

        public init(quote: Quote?, itemTextStart: Int?, isThematicBreak: Bool) {
            self.quote = quote
            self.itemTextStart = itemTextStart
            self.isThematicBreak = isThematicBreak
        }
    }

    extension VisualModel {
        private struct LineFacts {
            var quoteDepth: Int?
            var itemTextStart: Int?
            var isThematicBreak = false
        }

        /// The layout of the line `line`, which must run to and include its line break, given the identities that
        /// show their source. `previousLine` and `nextLine`, when given, decide how far the quote bars continue
        /// through the gap to the neighbouring lines.
        ///
        /// An element that an edit since the parse cut into is left out until a parse covers it.
        public func lineLayout(
            for line: NSRange,
            previousLine: NSRange? = nil,
            nextLine: NSRange? = nil,
            revealed: Set<VisualID> = []
        ) -> VisualLineLayout {
            let facts = lineFacts(of: line, revealed: revealed)
            var quote: VisualLineLayout.Quote?
            if let depth = facts.quoteDepth {
                let above = previousLine.flatMap { lineFacts(of: $0, revealed: revealed).quoteDepth } ?? 0
                let below = nextLine.flatMap { lineFacts(of: $0, revealed: revealed).quoteDepth } ?? 0
                quote = VisualLineLayout.Quote(
                    depth: depth,
                    sharedAbove: min(depth, above),
                    sharedBelow: min(depth, below)
                )
            }
            return VisualLineLayout(
                quote: quote,
                itemTextStart: facts.itemTextStart,
                isThematicBreak: facts.isThematicBreak
            )
        }

        /// The links whose source lies in a range of the text now, in the coordinates of the text now. A link that an
        /// edit since the parse cut into is left out.
        public func links(in range: NSRange) -> [LinkSpan] {
            guard let base else {
                return []
            }
            let links = base.styling.links
            let baseRange = changes.baseRange(coveringCurrent: range)
            var low = 0
            var high = links.count
            while low < high {
                let middle = (low + high) / 2
                if NSMaxRange(links[middle].range) <= baseRange.location {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            var result: [LinkSpan] = []
            while low < links.count, links[low].range.location < max(NSMaxRange(baseRange), baseRange.location + 1) {
                let link = links[low]
                if !changes.damages(base: link.range) {
                    result.append(
                        LinkSpan(range: changes.currentRange(ofUntouched: link.range), destination: link.destination)
                    )
                }
                low += 1
            }
            return result
        }

        private func lineFacts(of line: NSRange, revealed: Set<VisualID>) -> LineFacts {
            guard let base else {
                return LineFacts()
            }
            let markup = base.styling.visual
            let baseLine = changes.baseRange(coveringCurrent: line)
            let lineEnd = max(NSMaxRange(baseLine), baseLine.location + 1)
            var facts = LineFacts()
            for index in base.index.elementIndices(touching: baseLine, in: markup) {
                let element = markup.elements[index]
                guard !element.showsSource, element.range.location >= baseLine.location,
                    element.range.location < lineEnd,
                    !changes.touches(base: NSRange(location: element.range.location, length: 0))
                else {
                    continue
                }
                switch element.kind {
                case .quoteLine(let level):
                    let isIntact = element.markerRanges.allSatisfy { !changes.damages(base: $0) }
                    if facts.quoteDepth == nil, isIntact, !revealed.contains(element.id) {
                        facts.quoteDepth = level
                    }
                case .thematicBreak:
                    facts.isThematicBreak =
                        !revealed.contains(element.id) && element.markerRanges.allSatisfy { !changes.damages(base: $0) }
                case .bulletItem, .taskItem, .numberedItem:
                    facts.itemTextStart = currentTextStart(of: element)
                default:
                    break
                }
            }
            return facts
        }

        // The text start of an item moves with the text before it, and is unknown when an edit lies between the
        // item's start and its text or at the text's start, where it is unclear on which side the edit falls
        private func currentTextStart(of element: VisualElement) -> Int? {
            guard let textStart = element.textStart, textStart >= element.range.location,
                !changes.damages(
                    base: NSRange(location: element.range.location, length: textStart - element.range.location)
                ),
                !changes.touches(base: NSRange(location: textStart, length: 0))
            else {
                return nil
            }
            return textStart + changes.shift(beforeBase: textStart)
        }
    }
#endif
