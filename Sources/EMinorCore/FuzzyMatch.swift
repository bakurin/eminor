// Scores how well one folded word matches inside one folded text as a subsequence
enum FuzzyMatch {
    static let textLimit = 512

    private static let matchScore = 16
    private static let startBonus = 10
    private static let wordStartBonus = 8
    private static let consecutiveBonus = 8
    private static let gapOpenPenalty = 3
    private static let gapExtendPenalty = 1

    private static let wordStartPredecessors: Set<Unicode.Scalar> = [
        " ", "\t", "\n", "/", "-", "_", ".", "(", "[", ":",
    ]

    // Only the first `textLimit` scalars of `text` take part, so a long first line cannot slow down a keystroke
    static func score(of word: [Unicode.Scalar], in text: [Unicode.Scalar]) -> Int? {
        guard !word.isEmpty else { return nil }
        let text = text.count > textLimit ? Array(text[..<textLimit]) : text
        guard isSubsequence(word, of: text) else { return nil }

        // best[j]: the best score of an alignment whose current word scalar sits at text position j
        var best = [Int?](repeating: nil, count: text.count)
        for (position, scalar) in text.enumerated() where scalar == word[0] {
            best[position] = matchScore + boundaryBonus(at: position, in: text)
        }
        for wordIndex in word.indices.dropFirst() {
            var next = [Int?](repeating: nil, count: text.count)
            // Largest `previous[k] + extend * k` over k <= j - 2, which prices a gap of any length in constant time
            var openGap: Int?
            for position in text.indices where position > 0 {
                if position >= 2, let skipped = best[position - 2] {
                    openGap = max(openGap ?? .min, skipped + gapExtendPenalty * (position - 2))
                }
                guard text[position] == word[wordIndex] else { continue }
                var candidate: Int?
                if let adjacent = best[position - 1] {
                    candidate = adjacent + consecutiveBonus
                }
                if let openGap {
                    let gapped = openGap - gapExtendPenalty * (position - 2) - gapOpenPenalty
                    candidate = max(candidate ?? .min, gapped)
                }
                if let candidate {
                    next[position] = candidate + matchScore + boundaryBonus(at: position, in: text)
                }
            }
            best = next
        }
        return best.compactMap { $0 }.max()
    }

    private static func isSubsequence(_ word: [Unicode.Scalar], of text: [Unicode.Scalar]) -> Bool {
        var wordIndex = 0
        for scalar in text where scalar == word[wordIndex] {
            wordIndex += 1
            if wordIndex == word.count { return true }
        }
        return false
    }

    private static func boundaryBonus(at position: Int, in text: [Unicode.Scalar]) -> Int {
        if position == 0 { return startBonus }
        return wordStartPredecessors.contains(text[position - 1]) ? wordStartBonus : 0
    }
}
