/// Filters and orders notes for the switcher: every text word of a query must match the note's title or folder path
/// as a subsequence, and the query's tags must be on the note.
///
/// Titles and folders are folded once when the ranking is built, so ranking a keystroke does no folding of notes.
public struct SwitcherRanking: Sendable {
    private struct Candidate: Sendable {
        let summary: NoteSummary
        let title: [Unicode.Scalar]
        let folder: [Unicode.Scalar]
    }

    // A title match must beat a folder match of the same shape
    private static let folderPenalty = 24

    private let candidates: [Candidate]

    /// Folds the titles and folder paths of `summaries`.
    public init(_ summaries: [NoteSummary]) {
        candidates = summaries.map { summary in
            Candidate(
                summary: summary,
                title: Self.folded(summary.title),
                folder: Self.folded(summary.path.folder)
            )
        }
    }

    /// The notes matching `query`, best first: by score, then by newest `updated`, then by path. A query without
    /// text words lists every note with the query's tags, pinned notes first, each group newest `updated` first.
    public func rank(_ query: SearchQuery) -> [NoteSummary] {
        let filter = NoteFilter(tags: query.tags)
        let words = query.words.map { Array($0.unicodeScalars) }
        let ranksPinnedFirst = words.isEmpty
        var scored: [(summary: NoteSummary, score: Int)] = []
        for candidate in candidates where filter.matches(candidate.summary, folderComponents: []) {
            guard let score = score(of: candidate, for: words) else { continue }
            scored.append((candidate.summary, score))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if ranksPinnedFirst, lhs.summary.isPinned != rhs.summary.isPinned { return lhs.summary.isPinned }
            if lhs.summary.updated != rhs.summary.updated { return lhs.summary.updated > rhs.summary.updated }
            return lhs.summary.path < rhs.summary.path
        }
        return scored.map(\.summary)
    }

    private func score(of candidate: Candidate, for words: [[Unicode.Scalar]]) -> Int? {
        var total = 0
        for word in words {
            let inTitle = FuzzyMatch.score(of: word, in: candidate.title)
            let inFolder = FuzzyMatch.score(of: word, in: candidate.folder).map { $0 - Self.folderPenalty }
            guard let best = inTitle.map({ max($0, inFolder ?? .min) }) ?? inFolder else { return nil }
            total += best
        }
        return total
    }

    private static func folded(_ text: String) -> [Unicode.Scalar] {
        Array(SearchText.folded(text).unicodeScalars.prefix(FuzzyMatch.textLimit))
    }
}
