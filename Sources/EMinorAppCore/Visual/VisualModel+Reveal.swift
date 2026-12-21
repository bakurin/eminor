#if os(macOS)
    import EMinorCore
    import Foundation

    extension VisualModel {
        /// An element or block that can show its source, with where it is in the text now.
        struct RevealTarget: Equatable, Sendable {
            /// What kind of thing the target is, so a landing finds the same thing again by position.
            enum Family: Equatable, Sendable {
                case inline
                case heading
                case quote
                case thematicBreak
                case item
                case block(VisualID.BlockClass)
            }

            let id: VisualID
            let family: Family
            let range: NSRange
        }

        private struct Candidate {
            let target: RevealTarget
            // The offsets, in the text the model was built from, at which a cursor shows the target's source
            let cursorStops: ClosedRange<Int>
        }

        /// The targets whose source a selection shows: every element or block that contains the selection, edges
        /// included. A list item shows its source only inside its marker, not at the start of its text.
        func targets(revealedBy selection: NSRange) -> [RevealTarget] {
            let baseSelection = changes.baseRange(coveringCurrent: selection)
            return candidates(touching: selection).filter {
                $0.cursorStops.contains(baseSelection.location)
                    && $0.cursorStops.contains(NSMaxRange(baseSelection))
            }.map(\.target)
        }

        /// The targets whose range shares at least one character with `range`.
        func targets(overlapping range: NSRange) -> [RevealTarget] {
            candidates(touching: range).map(\.target).filter { NSIntersectionRange($0.range, range).length > 0 }
        }

        /// The targets of one family around `range`, for finding a target again in a newer parse.
        func targets(near range: NSRange, family: RevealTarget.Family) -> [RevealTarget] {
            candidates(touching: range).map(\.target).filter { $0.family == family }
        }

        /// The targets with these identities. It scans the markup, so it is for the few identities of a reveal.
        func targets(withIdentities identities: Set<VisualID>) -> [RevealTarget] {
            guard let base, !identities.isEmpty else {
                return []
            }
            let markup = base.styling.visual
            var found: [RevealTarget] = []
            for element in markup.elements where identities.contains(element.id) {
                if let family = element.kind.revealFamily {
                    found.append(
                        RevealTarget(
                            id: element.id,
                            family: family,
                            range: changes.currentRange(coveringBase: element.range)
                        )
                    )
                }
            }
            for block in markup.blocks where identities.contains(block.id) {
                if let family = block.kind.revealFamily, let first = block.lineRanges.first,
                    let last = block.lineRanges.last
                {
                    found.append(
                        RevealTarget(
                            id: block.id,
                            family: family,
                            range: changes.currentRange(coveringBase: NSUnionRange(first, last))
                        )
                    )
                }
            }
            return found
        }

        private func candidates(touching range: NSRange) -> [Candidate] {
            guard let base else {
                return []
            }
            let markup = base.styling.visual
            let baseRange = changes.baseRange(coveringCurrent: range)
            var found: [Candidate] = []
            for index in base.index.elementIndices(touching: baseRange, in: markup) {
                let element = markup.elements[index]
                guard let family = element.kind.revealFamily else {
                    continue
                }
                found.append(
                    Candidate(
                        target: RevealTarget(
                            id: element.id,
                            family: family,
                            range: changes.currentRange(coveringBase: element.range)
                        ),
                        cursorStops: element.cursorStops
                    )
                )
            }
            for index in base.index.blockIndices(touching: baseRange, in: markup) {
                let block = markup.blocks[index]
                guard let family = block.kind.revealFamily, let first = block.lineRanges.first,
                    let last = block.lineRanges.last
                else {
                    continue
                }
                // A block that ends the note holds a cursor at the end of the text, as on its left-out last line
                let endsNote = block.isLastInNote && NSMaxRange(last) == base.length
                let stops = first.location...(NSMaxRange(last) - (endsNote ? 0 : 1))
                found.append(
                    Candidate(
                        target: RevealTarget(
                            id: block.id,
                            family: family,
                            range: changes.currentRange(coveringBase: NSUnionRange(first, last))
                        ),
                        cursorStops: stops
                    )
                )
            }
            return found
        }
    }

    extension VisualElement {
        fileprivate var cursorStops: ClosedRange<Int> {
            guard let textStart, let marker = markerRanges.first else {
                return range.location...NSMaxRange(range)
            }
            // Between the marker and the start of the item's text the source stays hidden
            return marker.location...max(marker.location, min(NSMaxRange(marker), textStart - 1))
        }
    }

    extension VisualElement.Kind {
        fileprivate var revealFamily: VisualModel.RevealTarget.Family? {
            switch self {
            case .emphasis, .strong, .strikethrough, .inlineCode, .link, .autolink, .referenceLink, .image:
                .inline
            case .heading, .setextHeading:
                .heading
            case .quoteLine:
                .quote
            case .thematicBreak:
                .thematicBreak
            case .bulletItem, .taskItem:
                .item
            case .numberedItem:
                nil
            }
        }
    }

    extension VisualBlock.Kind {
        fileprivate var revealFamily: VisualModel.RevealTarget.Family? {
            switch self {
            case .code:
                .block(.code)
            case .table:
                .block(.table)
            case .quote, .list:
                nil
            }
        }
    }
#endif
