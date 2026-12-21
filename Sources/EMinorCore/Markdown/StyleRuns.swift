import Foundation

/// Operations on lists of style runs.
public enum StyleRuns {
    /// The parts of `target` whose styles differ from `current`.
    ///
    /// `current` lists the runs now in the text, sorted and non-overlapping; a `nil` kinds value is text without a
    /// style, and text not covered by `current` counts the same. Adjacent results with equal kinds are merged.
    public static func differences(
        current: [(range: NSRange, kinds: SpanKinds?)],
        target: [StyleRun]
    ) -> [StyleRun] {
        var result: [StyleRun] = []
        var index = 0

        func emit(_ start: Int, _ end: Int, _ kinds: SpanKinds) {
            result.appendMerging(start, end, kinds)
        }

        for run in target {
            let runEnd = run.range.location + run.range.length
            var position = run.range.location
            while position < runEnd {
                while index < current.count, current[index].range.location + current[index].range.length <= position {
                    index += 1
                }
                if index < current.count, current[index].range.location <= position {
                    let segmentEnd = min(runEnd, current[index].range.location + current[index].range.length)
                    if current[index].kinds != run.kinds {
                        emit(position, segmentEnd, run.kinds)
                    }
                    position = segmentEnd
                } else {
                    let segmentEnd = index < current.count ? min(runEnd, current[index].range.location) : runEnd
                    emit(position, segmentEnd, run.kinds)
                    position = segmentEnd
                }
            }
        }
        return result
    }

    /// Flattens possibly overlapping spans into sorted, contiguous runs covering `0..<length`.
    ///
    /// Spans are clamped to the range, empty ones are dropped, and neighbouring runs with equal kinds are merged.
    static func flatten(spans: [StyleRun], length: Int) -> [StyleRun] {
        guard length > 0 else {
            return []
        }
        var events: [(position: Int, kinds: SpanKinds, isStart: Bool)] = []
        events.reserveCapacity(spans.count * 2)
        for span in spans {
            let start = min(max(span.range.location, 0), length)
            let end = min(max(span.range.location + span.range.length, 0), length)
            guard start < end, !span.kinds.isEmpty else {
                continue
            }
            events.append((start, span.kinds, true))
            events.append((end, span.kinds, false))
        }
        guard !events.isEmpty else {
            return [StyleRun(range: NSRange(location: 0, length: length), kinds: [])]
        }
        if events.count == 2 {
            let (start, end, kinds) = (events[0].position, events[1].position, events[0].kinds)
            var runs: [StyleRun] = []
            runs.reserveCapacity(3)
            if start > 0 {
                runs.append(StyleRun(range: NSRange(location: 0, length: start), kinds: []))
            }
            runs.append(StyleRun(range: NSRange(location: start, length: end - start), kinds: kinds))
            if end < length {
                runs.append(StyleRun(range: NSRange(location: end, length: length - end), kinds: []))
            }
            return runs
        }
        events.sort { $0.position < $1.position }

        var counts = [Int](repeating: 0, count: UInt32.bitWidth)
        var activeBits: UInt32 = 0
        var active: SpanKinds = []
        var runs: [StyleRun] = []
        var position = 0
        var eventIndex = 0

        func close(at end: Int) {
            guard end > position else {
                return
            }
            runs.appendMerging(position, end, active)
            position = end
        }

        while eventIndex < events.count {
            let eventPosition = events[eventIndex].position
            close(at: eventPosition)
            while eventIndex < events.count, events[eventIndex].position == eventPosition {
                let event = events[eventIndex]
                var pending = event.kinds.rawValue
                while pending != 0 {
                    let bit = pending.trailingZeroBitCount
                    pending &= pending - 1
                    counts[bit] += event.isStart ? 1 : -1
                    if counts[bit] > 0 {
                        activeBits |= 1 << UInt32(bit)
                    } else {
                        activeBits &= ~(1 << UInt32(bit))
                    }
                }
                eventIndex += 1
            }
            active = SpanKinds(rawValue: activeBits)
        }
        close(at: length)
        return runs
    }
}

extension [StyleRun] {
    // Extends the last run when it has the same kinds and ends where the new one starts
    fileprivate mutating func appendMerging(_ start: Int, _ end: Int, _ kinds: SpanKinds) {
        if let last, last.kinds == kinds, last.range.location + last.range.length == start {
            self[count - 1] = StyleRun(
                range: NSRange(location: last.range.location, length: end - last.range.location),
                kinds: kinds
            )
        } else {
            append(StyleRun(range: NSRange(location: start, length: end - start), kinds: kinds))
        }
    }
}
