#if os(macOS)
    import EMinorCore
    import Foundation

    extension VisualModel {
        /// The ranges of the text now whose display differs between `previous`, a model of the same text under its
        /// own reveals, and this model under `revealed`.
        ///
        /// It covers a reveal change, a parse landing (the old model shifted through the edits against the new one,
        /// including what showed source because an edit touched it) and a structural change of a table or code
        /// block, for which every line of the old and the new block is covered. The caller redraws the paragraphs
        /// the ranges touch. The ranges are sorted, do not overlap and never reach beyond the text.
        public func redrawRanges(
            from previous: VisualModel,
            previousRevealed: Set<VisualID> = [],
            revealed: Set<VisualID> = []
        ) -> [NSRange] {
            var ranges: [NSRange] = []
            if let base, let old = previous.base, base.token == old.token, changes == previous.changes {
                ranges = self.ranges(of: previousRevealed.symmetricDifference(revealed))
            } else {
                ranges = previous.ranges(of: previousRevealed) + self.ranges(of: revealed)
                ranges += structuralDifferences(from: previous)
                ranges += blockDifferences(from: previous)
            }
            return Self.normalized(ranges, length: length ?? 0)
        }

        private func ranges(of identities: Set<VisualID>) -> [NSRange] {
            guard let base, !identities.isEmpty else {
                return []
            }
            let markup = base.styling.visual
            // A handful of identities at most, so comparing beats hashing across a note's worth of elements
            var remaining = Array(identities)
            var found: [NSRange] = []
            if remaining.contains(where: { if case .block = $0 { true } else { false } }) {
                for index in markup.blocks.indices {
                    if let position = remaining.firstIndex(of: markup.blocks[index].id) {
                        remaining.remove(at: position)
                        let lines = markup.blocks[index].lineRanges
                        if let first = lines.first, let last = lines.last {
                            found.append(changes.currentRange(coveringBase: NSUnionRange(first, last)))
                        }
                    }
                }
                remaining.removeAll { if case .block = $0 { true } else { false } }
            }
            var index = 0
            while !remaining.isEmpty, index < markup.elements.count {
                if let position = remaining.firstIndex(of: markup.elements[index].id) {
                    remaining.remove(at: position)
                    let element = markup.elements[index]
                    var extent = NSUnionRange(element.range, element.contentRange)
                    for marker in element.markerRanges {
                        extent = NSUnionRange(extent, marker)
                    }
                    found.append(changes.currentRange(coveringBase: extent))
                }
                index += 1
            }
            return found
        }

        private func structuralDifferences(from previous: VisualModel) -> [NSRange] {
            let old = previous.base?.styling.display.segments ?? []
            let new = base?.styling.display.segments ?? []
            let oldChanges = previous.changes
            let newChanges = changes
            let oldHead = oldChanges.changes.first?.baseStart ?? Int.max
            let newHead = newChanges.changes.first?.baseStart ?? Int.max
            var oldStart = 0
            var newStart = 0
            while oldStart < old.count, newStart < new.count, NSMaxRange(old[oldStart].range) < oldHead,
                NSMaxRange(new[newStart].range) < newHead, old[oldStart].range == new[newStart].range,
                old[oldStart].state == new[newStart].state
            {
                oldStart += 1
                newStart += 1
            }
            let oldTail = oldChanges.changes.last?.baseEnd ?? -1
            let newTail = newChanges.changes.last?.baseEnd ?? -1
            var oldEnd = old.count
            var newEnd = new.count
            while oldEnd > oldStart, newEnd > newStart, old[oldEnd - 1].range.location > oldTail,
                new[newEnd - 1].range.location > newTail,
                old[oldEnd - 1].range.location + oldChanges.lengthDelta
                    == new[newEnd - 1].range.location + newChanges.lengthDelta,
                old[oldEnd - 1].range.length == new[newEnd - 1].range.length,
                Self.state(old[oldEnd - 1].state, movedBy: oldChanges.lengthDelta)
                    == Self.state(new[newEnd - 1].state, movedBy: newChanges.lengthDelta)
            {
                oldEnd -= 1
                newEnd -= 1
            }

            var differences: [NSRange] = []
            var oldIndex = oldStart
            var newIndex = newStart
            var oldRun = Self.nextRun(in: old, index: &oldIndex, end: oldEnd, changes: oldChanges)
            var newRun = Self.nextRun(in: new, index: &newIndex, end: newEnd, changes: newChanges)
            while oldRun != nil || newRun != nil {
                switch (oldRun, newRun) {
                case let (oldValue?, newValue?):
                    if oldValue.range == newValue.range, oldValue.state == newValue.state {
                        oldRun = Self.nextRun(in: old, index: &oldIndex, end: oldEnd, changes: oldChanges)
                        newRun = Self.nextRun(in: new, index: &newIndex, end: newEnd, changes: newChanges)
                    } else if oldValue.range.location < newValue.range.location {
                        differences.append(oldValue.range)
                        oldRun = Self.nextRun(in: old, index: &oldIndex, end: oldEnd, changes: oldChanges)
                    } else if newValue.range.location < oldValue.range.location {
                        differences.append(newValue.range)
                        newRun = Self.nextRun(in: new, index: &newIndex, end: newEnd, changes: newChanges)
                    } else {
                        differences.append(oldValue.range)
                        differences.append(newValue.range)
                        oldRun = Self.nextRun(in: old, index: &oldIndex, end: oldEnd, changes: oldChanges)
                        newRun = Self.nextRun(in: new, index: &newIndex, end: newEnd, changes: newChanges)
                    }
                case let (oldValue?, nil):
                    differences.append(oldValue.range)
                    oldRun = Self.nextRun(in: old, index: &oldIndex, end: oldEnd, changes: oldChanges)
                case let (nil, newValue?):
                    differences.append(newValue.range)
                    newRun = Self.nextRun(in: new, index: &newIndex, end: newEnd, changes: newChanges)
                case (nil, nil):
                    break
                }
            }
            return differences
        }

        private static func nextRun(
            in segments: [VisualDisplay.Segment],
            index: inout Int,
            end: Int,
            changes: VisualEditChanges
        ) -> (range: NSRange, state: CharacterState)? {
            while index < end {
                let segment = segments[index]
                index += 1
                if !changes.touches(base: segment.range) {
                    let range = changes.currentRange(ofUntouched: segment.range)
                    return (range, state(segment.state, movedBy: range.location - segment.range.location))
                }
            }
            return nil
        }

        private func blockDifferences(from previous: VisualModel) -> [NSRange] {
            let old = previous.base?.styling.visual ?? VisualMarkup()
            let new = base?.styling.visual ?? VisualMarkup()
            let differences = VisualMarkup.changedBlocks(from: old, to: new)
            var ranges: [NSRange] = []
            for block in differences.removed {
                if let span = Self.span(of: block) {
                    ranges.append(previous.changes.currentRange(coveringBase: span))
                }
            }
            for block in differences.added {
                if let span = Self.span(of: block) {
                    ranges.append(changes.currentRange(coveringBase: span))
                }
            }
            return ranges
        }

        private static func span(of block: VisualBlock) -> NSRange? {
            guard let first = block.lineRanges.first, let last = block.lineRanges.last else {
                return nil
            }
            return NSUnionRange(first, last)
        }

        private static func normalized(_ ranges: [NSRange], length: Int) -> [NSRange] {
            var clamped: [NSRange] = []
            clamped.reserveCapacity(ranges.count)
            for range in ranges {
                let start = min(max(range.location, 0), length)
                let end = min(max(NSMaxRange(range), 0), length)
                if end > start {
                    clamped.append(NSRange(location: start, length: end - start))
                }
            }
            clamped.sort { $0.location < $1.location }
            var merged: [NSRange] = []
            for range in clamped {
                if let last = merged.last, range.location <= NSMaxRange(last) {
                    merged[merged.count - 1] = NSUnionRange(last, range)
                } else {
                    merged.append(range)
                }
            }
            return merged
        }
    }
#endif
