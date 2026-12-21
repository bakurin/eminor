#if os(macOS)
    import EMinorCore
    import Foundation

    extension VisualModel {
        /// The inline marker pairs whose elements overlap or touch a range of the text now, with their markers in the
        /// coordinates of the text now and whether Visual hides them at this moment.
        ///
        /// A pair whose marker an edit cut into is left out, because where it is can no longer be told.
        public func markerPairs(near range: NSRange, revealed: Set<VisualID> = []) -> [MarkerPair] {
            guard let base else {
                return []
            }
            let markup = base.styling.visual
            let baseRange = changes.baseRange(coveringCurrent: range)
            var pairs: [MarkerPair] = []
            for index in base.index.elementIndices(touching: baseRange, in: markup) {
                let element = markup.elements[index]
                guard element.kind.isInline, element.markerRanges.count >= 2, let first = element.markerRanges.first,
                    let last = element.markerRanges.last, !changes.damages(base: first), !changes.damages(base: last)
                else {
                    continue
                }
                let opening = changes.currentRange(ofUntouched: first)
                let closing = changes.currentRange(ofUntouched: last)
                guard opening.location <= NSMaxRange(range), NSMaxRange(closing) >= range.location else {
                    continue
                }
                pairs.append(
                    MarkerPair(
                        opening: opening,
                        closing: closing,
                        isHidden: state(at: opening.location, revealed: revealed) == .hidden
                            && state(at: closing.location, revealed: revealed) == .hidden
                    )
                )
            }
            return pairs
        }

        /// The model's markup when it describes the text of a range as it is now, or `nil` when the caller has to
        /// style the text synchronously.
        ///
        /// The markup describes the range when no edit since the parse starts at or before the end of every element
        /// and block the range touches, because an edit there moves or changes what the markup says about it.
        public func markupMatchingText(for range: NSRange) -> VisualMarkup? {
            guard let base else {
                return nil
            }
            guard let firstChange = changes.changes.first else {
                return base.styling.visual
            }
            let markup = base.styling.visual
            var covered = range
            var didGrow = true
            while didGrow {
                didGrow = false
                var indices: [NSRange] = []
                for index in base.index.elementIndices(touching: covered, in: markup) {
                    indices.append(markup.elements[index].range)
                }
                for index in base.index.blockIndices(touching: covered, in: markup) {
                    let lines = markup.blocks[index].lineRanges
                    if let first = lines.first, let last = lines.last {
                        indices.append(NSUnionRange(first, last))
                    }
                }
                for extent in indices {
                    let union = NSUnionRange(covered, extent)
                    if union != covered {
                        covered = union
                        didGrow = true
                    }
                }
            }
            return firstChange.baseStart > NSMaxRange(covered) ? markup : nil
        }
    }
#endif
