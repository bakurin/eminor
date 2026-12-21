#if os(macOS)
    import EMinorCore
    import Foundation

    extension VisualModel {
        /// The style runs of the last parse moved to the text now, for the ranges that no edit since the parse
        /// replaced.
        ///
        /// Text an edit inserted has no run, so the storage keeps what it carries. The runs are sorted and do not
        /// overlap, but they no longer cover the text without gaps, and neighbouring runs may have equal kinds.
        public func shiftedRuns() -> [StyleRun] {
            guard let base else {
                return []
            }
            guard !changes.isEmpty else {
                return base.styling.runs
            }
            var result: [StyleRun] = []
            result.reserveCapacity(base.styling.runs.count)
            let list = changes.changes
            var firstCandidate = 0
            for run in base.styling.runs {
                let runStart = run.range.location
                let runEnd = NSMaxRange(run.range)
                while firstCandidate < list.count, list[firstCandidate].baseEnd < runStart {
                    firstCandidate += 1
                }
                var cursor = runStart
                var index = firstCandidate
                while index < list.count, list[index].baseStart <= runEnd {
                    let cutStart = max(list[index].baseStart, runStart)
                    let cutEnd = min(list[index].baseEnd, runEnd)
                    if cutStart > cursor {
                        result.append(piece(of: run, from: cursor, to: cutStart))
                    }
                    cursor = max(cursor, cutEnd)
                    index += 1
                }
                if cursor < runEnd {
                    result.append(piece(of: run, from: cursor, to: runEnd))
                }
            }
            return result
        }

        private func piece(of run: StyleRun, from start: Int, to end: Int) -> StyleRun {
            StyleRun(
                range: NSRange(location: start + changes.shift(beforeBase: start), length: end - start),
                kinds: run.kinds
            )
        }
    }
#endif
