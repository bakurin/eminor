import Foundation

/// What Visual does with every source character of a note body: show, hide, substitute, replace with a symbol, or
/// leave out of the layout.
///
/// It is built once per parse with nothing revealed. Revealing an element or block is an overlay: the caller passes the
/// identities that show their source, so a reveal never rebuilds the display. Lookups by position do not grow with the note.
public struct VisualDisplay: Equatable, Sendable {
    /// A stretch of characters that share a state.
    public struct Run: Equatable, Sendable {
        /// The UTF-16 range of the run.
        public let range: NSRange
        /// The state every character of the run is in.
        public let state: CharacterState

        /// A run of `state` over `range`.
        public init(range: NSRange, state: CharacterState) {
            self.range = range
            self.state = state
        }
    }

    /// A stretch of characters that is not drawn as typed, with the element or block that owns it.
    public struct Segment: Equatable, Sendable {
        /// The UTF-16 range of the segment.
        public let range: NSRange
        /// The state every character of the segment is in.
        public let state: CharacterState
        /// The element or block whose reveal shows the segment's source.
        public let owner: VisualID
        /// Where the cursor may rest after the segment when it starts the note.
        let resume: Int

        init(range: NSRange, state: CharacterState, owner: VisualID, resume: Int) {
            self.range = range
            self.state = state
            self.owner = owner
            self.resume = resume
        }
    }

    /// Every stretch that is not shown as typed, sorted and non-overlapping.
    public let segments: [Segment]
    /// The UTF-16 length of the body the display was built from.
    public let utf16Length: Int

    /// Where the cursor rests when a note opens: after the hidden markers the note starts with.
    ///
    /// For a note that starts with a table it is the first header cell, for one that starts with a code block the
    /// first code line, and for one that starts with a thematic break the start, because that line shows its source.
    public let visibleTextStart: Int

    /// A display that shows every character of a body of `utf16Length`.
    public init(utf16Length: Int = 0) {
        self.segments = []
        self.utf16Length = utf16Length
        self.visibleTextStart = 0
    }

    /// The display of `markup`, which must have been read from `body`, with nothing revealed.
    public init(markup: VisualMarkup, body: String) {
        let builder = VisualDisplayBuilder(markup: markup, body: body)
        self.segments = builder.segments()
        self.utf16Length = builder.length
        self.visibleTextStart = VisualDisplayBuilder.visibleTextStart(
            markup: markup,
            segments: segments,
            length: builder.length
        )
    }

    /// The state of the character at a UTF-16 offset, given the identities that show their source.
    ///
    /// An offset outside the body is `.shown`.
    public func state(at offset: Int, revealed: Set<VisualID> = []) -> CharacterState {
        guard let index = firstSegment(endingAfter: offset), segments[index].range.location <= offset,
            !revealed.contains(segments[index].owner)
        else {
            return .shown
        }
        return segments[index].state
    }

    /// The states of every character of `range`, as runs that cover it in order. Neighbouring runs of the same
    /// state are joined, except substituted and replaced characters, which are one run each.
    public func runs(in range: NSRange, revealed: Set<VisualID> = []) -> [Run] {
        let start = max(range.location, 0)
        let end = NSMaxRange(range)
        guard end > start else {
            return []
        }
        var result: [Run] = []
        var position = start
        var index = firstSegment(endingAfter: start) ?? segments.count
        while position < end {
            guard index < segments.count, segments[index].range.location < end else {
                append(Run(range: NSRange(location: position, length: end - position), state: .shown), to: &result)
                break
            }
            let segment = segments[index]
            if segment.range.location > position {
                append(
                    Run(range: NSRange(location: position, length: segment.range.location - position), state: .shown),
                    to: &result
                )
                position = segment.range.location
            }
            let segmentEnd = min(NSMaxRange(segment.range), end)
            let state = revealed.contains(segment.owner) ? CharacterState.shown : segment.state
            append(Run(range: NSRange(location: position, length: segmentEnd - position), state: state), to: &result)
            position = segmentEnd
            index += 1
        }
        return result
    }

    /// The index in `segments` of the segment that contains a UTF-16 offset, if any.
    public func segmentIndex(containing offset: Int) -> Int? {
        guard let index = firstSegment(endingAfter: offset), segments[index].range.location <= offset else {
            return nil
        }
        return index
    }

    private func firstSegment(endingAfter offset: Int) -> Int? {
        var low = 0
        var high = segments.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(segments[middle].range) <= offset {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < segments.count ? low : nil
    }

    private func append(_ run: Run, to runs: inout [Run]) {
        if let last = runs.last, last.state == run.state, NSMaxRange(last.range) == run.range.location,
            Self.joins(run.state)
        {
            runs[runs.count - 1] = Run(range: NSUnionRange(last.range, run.range), state: run.state)
        } else {
            runs.append(run)
        }
    }

    private static func joins(_ state: CharacterState) -> Bool {
        switch state {
        case .shown, .hidden, .leftOut, .collapsedLine:
            true
        case .substituted, .replaced:
            false
        }
    }
}
