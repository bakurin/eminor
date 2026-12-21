import Foundation

/// The rules for editing text next to markers that Visual hides.
public enum HiddenMarkerEdit {
    /// The edits that replace one ordinary edit, as one undo step, and the selection after them.
    public struct Result: Equatable, Sendable {
        /// Ascending, non-overlapping ranges in the coordinates of the text before the edit; apply from the end.
        public let edits: [TextEdit]
        /// The collapsed selection after the edits, in the coordinates of the text after them.
        public let selection: NSRange

        /// A result of ascending, non-overlapping `edits`.
        public init(edits: [TextEdit], selection: NSRange) {
            self.edits = edits
            self.selection = selection
        }
    }

    /// The edits that keep a pair around the text an edit leaves, or remove a pair the edit leaves empty. `pairs`
    /// are the inline marker pairs the edit overlaps, in the coordinates of the text before the edit.
    ///
    /// Typing and deleting over a selection that holds a hidden marker keep that marker, so deleting `bo` of a bold
    /// `bold` leaves a bold `ld`. A pair with no text left between its markers loses both, hidden or not. A paste is
    /// always ordinary. Returns `nil` when the ordinary edit applies.
    public static func edits(for edit: TextEdit, kind: EditKind, pairs: [MarkerPair]) -> Result? {
        let range = edit.range
        guard kind != .paste, range.length > 0 else {
            return nil
        }
        let overlapped = candidates(for: edit, pairs: pairs)
        let removedPairs = removedIndices(among: overlapped, by: range)

        var kept: [NSRange] = []
        var removed: [NSRange] = []
        for (index, candidate) in overlapped.enumerated() {
            let pair = candidate.pair
            if removedPairs.contains(index) {
                removed.append(pair.opening)
                removed.append(pair.closing)
                continue
            }
            let touchesOpening = NSIntersectionRange(range, pair.opening).length > 0
            let touchesClosing = NSIntersectionRange(range, pair.closing).length > 0
            if pair.isHidden, touchesOpening != touchesClosing {
                kept.append(touchesOpening ? pair.opening : pair.closing)
            }
        }
        guard !kept.isEmpty || !removed.isEmpty else {
            return nil
        }
        return result(range: range, replacement: edit.replacement, kept: kept, removed: removed)
    }

    private struct Candidate {
        let pair: MarkerPair
        let content: NSRange
        let remaining: Int
    }

    private static func candidates(for edit: TextEdit, pairs: [MarkerPair]) -> [Candidate] {
        let range = edit.range
        let insertedLength = edit.replacement.utf16.count
        var candidates: [Candidate] = []
        for pair in pairs {
            let span = NSRange(
                location: pair.opening.location,
                length: NSMaxRange(pair.closing) - pair.opening.location
            )
            guard NSIntersectionRange(range, span).length > 0, pair.closing.location >= NSMaxRange(pair.opening) else {
                continue
            }
            let content = NSRange(
                location: NSMaxRange(pair.opening),
                length: pair.closing.location - NSMaxRange(pair.opening)
            )
            let isInsertionInside =
                insertedLength > 0 && range.location >= span.location && NSMaxRange(range) <= NSMaxRange(span)
            candidates.append(
                Candidate(
                    pair: pair,
                    content: content,
                    remaining: content.length - NSIntersectionRange(range, content).length
                        + (isInsertionInside ? insertedLength : 0)
                )
            )
        }
        return candidates
    }

    // Removing an inner pair can leave an outer pair empty, so repeat until nothing changes
    private static func removedIndices(among candidates: [Candidate], by range: NSRange) -> Set<Int> {
        var removedIndices: Set<Int> = []
        var didChange = true
        while didChange {
            didChange = false
            for (index, candidate) in candidates.enumerated() where !removedIndices.contains(index) {
                var remaining = candidate.remaining
                for other in removedIndices {
                    for marker in [candidates[other].pair.opening, candidates[other].pair.closing]
                    where NSIntersectionRange(candidate.content, marker).length == marker.length {
                        remaining -= marker.length - NSIntersectionRange(range, marker).length
                    }
                }
                if remaining == 0 {
                    removedIndices.insert(index)
                    didChange = true
                }
            }
        }
        return removedIndices
    }

    private static func result(range: NSRange, replacement: String, kept: [NSRange], removed: [NSRange]) -> Result {
        var segments = [range]
        for marker in kept.sorted(by: { $0.location < $1.location }) {
            segments = segments.flatMap { subtract(marker, from: $0) }
        }
        let anchor = segments.first?.location ?? range.location
        var pieces = segments + removed
        if segments.isEmpty {
            pieces.append(NSRange(location: anchor, length: 0))
        }
        pieces.sort { $0.location < $1.location }
        var merged: [NSRange] = []
        for piece in pieces {
            if let last = merged.last, piece.location <= NSMaxRange(last) {
                merged[merged.count - 1] = NSUnionRange(last, piece)
            } else {
                merged.append(piece)
            }
        }
        var edits: [TextEdit] = []
        var deletedBefore = 0
        var selectionLocation = anchor
        for piece in merged {
            let holdsAnchor = anchor >= piece.location && anchor <= NSMaxRange(piece)
            if holdsAnchor {
                selectionLocation = piece.location - deletedBefore + replacement.utf16.count
            }
            let text = holdsAnchor ? replacement : ""
            if piece.length > 0 || !text.isEmpty {
                edits.append(TextEdit(range: piece, replacement: text))
            }
            deletedBefore += piece.length
        }
        return Result(edits: edits, selection: NSRange(location: selectionLocation, length: 0))
    }

    private static func subtract(_ marker: NSRange, from segment: NSRange) -> [NSRange] {
        let overlap = NSIntersectionRange(segment, marker)
        guard overlap.length > 0 else {
            return [segment]
        }
        var parts: [NSRange] = []
        if overlap.location > segment.location {
            parts.append(NSRange(location: segment.location, length: overlap.location - segment.location))
        }
        if NSMaxRange(overlap) < NSMaxRange(segment) {
            parts.append(NSRange(location: NSMaxRange(overlap), length: NSMaxRange(segment) - NSMaxRange(overlap)))
        }
        return parts
    }
}
