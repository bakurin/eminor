/// Orders short titles for a typed query: every whitespace-separated word of the query must match a title as a
/// subsequence, and the scores of the words add up, as in the switcher.
///
/// Titles are folded once when the ranking is built.
public struct TitleRanking: Sendable {
    private let titles: [[Unicode.Scalar]]

    /// Folds `titles`.
    public init(_ titles: [String]) {
        self.titles = titles.map { Array(SearchText.folded($0).unicodeScalars.prefix(FuzzyMatch.textLimit)) }
    }

    /// The indices of the titles that match `query`, best first, ties in the titles' order. A query without words
    /// matches every title.
    public func rank(_ query: String) -> [Int] {
        let words = query.split(whereSeparator: \.isWhitespace)
            .map { Array(SearchText.folded($0).unicodeScalars) }
            .filter { !$0.isEmpty }
        var scored: [(index: Int, score: Int)] = []
        for (index, title) in titles.enumerated() {
            var total = 0
            var matchesEveryWord = true
            for word in words {
                guard let score = FuzzyMatch.score(of: word, in: title) else {
                    matchesEveryWord = false
                    break
                }
                total += score
            }
            if matchesEveryWord {
                scored.append((index, total))
            }
        }
        scored.sort { lhs, rhs in
            lhs.score != rhs.score ? lhs.score > rhs.score : lhs.index < rhs.index
        }
        return scored.map(\.index)
    }
}
