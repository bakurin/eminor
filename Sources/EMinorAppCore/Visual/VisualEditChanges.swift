#if os(macOS)
    import Foundation

    /// The edits made to a text since the text a model was built from, composed into disjoint replacements.
    ///
    /// Edits that overlap or touch merge into one replacement, so the list stays short while the user types in one
    /// place. Every position is a UTF-16 offset.
    struct VisualEditChanges: Equatable, Sendable {
        /// A range of the base text and the text that replaces it.
        struct Change: Equatable, Sendable {
            let baseStart: Int
            let baseEnd: Int
            let currentStart: Int
            let currentLength: Int

            var currentEnd: Int { currentStart + currentLength }
        }

        private struct Replacement: Equatable, Sendable {
            let baseStart: Int
            let baseEnd: Int
            let currentLength: Int
        }

        private(set) var changes: [Change] = []
        private var cumulative: [Int] = []

        var isEmpty: Bool { changes.isEmpty }

        /// The change in the text's length since the base text.
        var lengthDelta: Int { cumulative.last ?? 0 }

        init() {}

        /// Composes the edits of a log, oldest first.
        init(edits: some Sequence<(editedRange: NSRange, changeInLength: Int)>) {
            for edit in edits {
                append(editedRange: edit.editedRange, changeInLength: edit.changeInLength)
            }
        }

        /// Adds an edit given as the storage reports it: the edited range in the text after the edit, and how much
        /// the length changed.
        mutating func append(editedRange: NSRange, changeInLength: Int) {
            let start = max(editedRange.location, 0)
            let end = max(start, start + editedRange.length - changeInLength)
            let first = firstChange(endingAtOrAfter: start)
            var last = first - 1
            while last + 1 < changes.count, changes[last + 1].currentStart <= end {
                last += 1
            }
            let mergedStart = last >= first ? min(start, changes[first].currentStart) : start
            let mergedEnd = last >= first ? max(end, changes[last].currentEnd) : end
            let shiftBefore = first > 0 ? cumulative[first - 1] : 0
            let shiftAfter = last >= 0 ? cumulative[last] : 0
            let replacement = Replacement(
                baseStart: mergedStart - shiftBefore,
                baseEnd: mergedEnd - (last >= first ? shiftAfter : shiftBefore),
                currentLength: mergedEnd - mergedStart + changeInLength
            )
            var replacements = changes.map {
                Replacement(baseStart: $0.baseStart, baseEnd: $0.baseEnd, currentLength: $0.currentLength)
            }
            replacements.replaceSubrange(first..<(last + 1), with: [replacement])
            rebuild(from: replacements)
        }

        /// The base offset of a current offset, or `nil` when the offset lies inside text an edit inserted.
        func baseOffset(forCurrent offset: Int) -> Int? {
            let before = changeCount(endingAtOrBefore: offset)
            if before < changes.count, changes[before].currentStart <= offset {
                return nil
            }
            return offset - (before > 0 ? cumulative[before - 1] : 0)
        }

        /// The base range that a current range covers, widened to whole changes it cuts into.
        func baseRange(coveringCurrent range: NSRange) -> NSRange {
            let end = NSMaxRange(range)
            let startIndex = changeCount(endingAtOrBefore: range.location)
            let start: Int
            if startIndex < changes.count, changes[startIndex].currentStart <= range.location {
                start = changes[startIndex].baseStart
            } else {
                start = range.location - (startIndex > 0 ? cumulative[startIndex - 1] : 0)
            }
            let endIndex = changeCount(endingAtOrBefore: end)
            let baseEnd: Int
            if endIndex < changes.count, changes[endIndex].currentStart < end {
                baseEnd = changes[endIndex].baseEnd
            } else {
                baseEnd = end - (endIndex > 0 ? cumulative[endIndex - 1] : 0)
            }
            return NSRange(location: start, length: max(baseEnd - start, 0))
        }

        /// The current range of a base range no change touches.
        func currentRange(ofUntouched range: NSRange) -> NSRange {
            let shift = shift(beforeBase: range.location)
            return NSRange(location: range.location + shift, length: range.length)
        }

        /// The current range that covers a base range, widened to whole changes it cuts into.
        func currentRange(coveringBase range: NSRange) -> NSRange {
            let end = NSMaxRange(range)
            let startIndex = changeCount(withBaseEndAtOrBefore: range.location)
            let start: Int
            if startIndex < changes.count, changes[startIndex].baseStart < range.location {
                start = changes[startIndex].currentStart
            } else {
                start = range.location + (startIndex > 0 ? cumulative[startIndex - 1] : 0)
            }
            let endIndex = changeCount(withBaseEndAtOrBefore: end)
            let currentEnd: Int
            if endIndex < changes.count, changes[endIndex].baseStart < end {
                currentEnd = changes[endIndex].currentEnd
            } else {
                currentEnd = end + (endIndex > 0 ? cumulative[endIndex - 1] : 0)
            }
            return NSRange(location: start, length: max(currentEnd - start, 0))
        }

        /// Whether a change overlaps or abuts a base range.
        func touches(base range: NSRange) -> Bool {
            guard !changes.isEmpty else {
                return false
            }
            let end = NSMaxRange(range)
            let index = changeCount(withBaseEndBefore: range.location)
            return index < changes.count && changes[index].baseStart <= end
        }

        /// Whether a change cuts into the inside of a base range; an edit at either edge does not.
        func damages(base range: NSRange) -> Bool {
            guard !changes.isEmpty else {
                return false
            }
            let end = NSMaxRange(range)
            let index = changeCount(withBaseEndAtOrBefore: range.location)
            guard index < changes.count else {
                return false
            }
            let change = changes[index]
            return change.baseStart < end && change.baseEnd > range.location
        }

        /// How far the text before a base offset moved.
        func shift(beforeBase offset: Int) -> Int {
            let index = changeCount(withBaseEndAtOrBefore: offset)
            return index > 0 ? cumulative[index - 1] : 0
        }

        private mutating func rebuild(from replacements: [Replacement]) {
            var rebuilt: [Change] = []
            var sums: [Int] = []
            rebuilt.reserveCapacity(replacements.count)
            sums.reserveCapacity(replacements.count)
            var shift = 0
            for replacement in replacements {
                rebuilt.append(
                    Change(
                        baseStart: replacement.baseStart,
                        baseEnd: replacement.baseEnd,
                        currentStart: replacement.baseStart + shift,
                        currentLength: replacement.currentLength
                    )
                )
                shift += replacement.currentLength - (replacement.baseEnd - replacement.baseStart)
                sums.append(shift)
            }
            changes = rebuilt
            cumulative = sums
        }

        private func firstChange(endingAtOrAfter offset: Int) -> Int {
            var low = 0
            var high = changes.count
            while low < high {
                let middle = (low + high) / 2
                if changes[middle].currentEnd < offset {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }

        private func changeCount(endingAtOrBefore offset: Int) -> Int {
            var low = 0
            var high = changes.count
            while low < high {
                let middle = (low + high) / 2
                if changes[middle].currentEnd <= offset {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }

        private func changeCount(withBaseEndAtOrBefore offset: Int) -> Int {
            var low = 0
            var high = changes.count
            while low < high {
                let middle = (low + high) / 2
                if changes[middle].baseEnd <= offset {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }

        private func changeCount(withBaseEndBefore offset: Int) -> Int {
            var low = 0
            var high = changes.count
            while low < high {
                let middle = (low + high) / 2
                if changes[middle].baseEnd < offset {
                    low = middle + 1
                } else {
                    high = middle
                }
            }
            return low
        }
    }
#endif
