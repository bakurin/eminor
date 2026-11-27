import EMinorTestSupport
import Testing

@testable import EMinorCore

struct FuzzyMatchTests {
    private func scalars(_ text: String) -> [Unicode.Scalar] {
        Array(SearchText.folded(text).unicodeScalars)
    }

    private func score(_ word: String, in text: String) -> Int? {
        FuzzyMatch.score(of: scalars(word), in: scalars(text))
    }

    @Test(arguments: [
        ("mtng", "Meeting", true),
        ("meeting", "meeting", true),
        ("cafe", "Caf\u{E9} notes", true),
        ("tm", "meeting", false),
        ("ab", "ba", false),
        ("meetings", "meeting", false),
        ("", "meeting", false),
        ("a", "", false),
        ("aa", "a", false),
        ("aa", "a a", true),
        ("\u{4F1A}\u{8B70}", "\u{4F1A}\u{306E}\u{8B70}\u{4E8B}", true),
        ("\u{8B70}\u{4F1A}", "\u{4F1A}\u{8B70}", false),
        ("\u{1F680}", "launch \u{1F680}", true),
        ("\u{1F680}\u{1F4A1}", "\u{1F4A1}\u{1F680}", false),
    ])
    func matchesSubsequencesOnly(word: String, text: String, matches: Bool) {
        #expect((score(word, in: text) != nil) == matches)
    }

    @Test func matchesOnlyWithinTheFirst512Scalars() {
        let filler = String(repeating: "x", count: FuzzyMatch.textLimit)

        #expect(score("end", in: filler + "end") == nil)
        #expect(score("end", in: String(repeating: "x", count: FuzzyMatch.textLimit - 3) + "end") != nil)
        #expect(score("x", in: filler + "end") != nil)
    }

    @Test func consecutiveCharactersBeatScatteredOnes() throws {
        let consecutive = try #require(score("meet", in: "meeting"))
        let scattered = try #require(score("meet", in: "m e e t"))

        #expect(consecutive > scattered)
    }

    @Test func wordStartBeatsMidWord() throws {
        let atWordStart = try #require(score("no", in: "new notes"))
        let midWord = try #require(score("no", in: "piano"))

        #expect(atWordStart > midWord)
    }

    @Test func separatorsStartWords() throws {
        let afterSlash = try #require(score("b", in: "a/b"))
        let midWord = try #require(score("b", in: "ab"))

        #expect(afterSlash > midWord)
    }

    @Test func earlierStartBeatsLaterStart() throws {
        let atStart = try #require(score("ab", in: "ab"))
        let afterSpace = try #require(score("ab", in: "x ab"))

        #expect(atStart > afterSpace)
    }

    @Test func shorterGapBeatsLongerGap() throws {
        let short = try #require(score("ab", in: "a1b"))
        let long = try #require(score("ab", in: "a1111b"))

        #expect(short > long)
    }

    @Test func bestAlignmentIsChosen() throws {
        let both = try #require(score("ab", in: "xab ab"))
        let first = try #require(score("ab", in: "xab"))
        let second = try #require(score("ab", in: "ab"))

        #expect(both >= first)
        #expect(both <= second + first)
    }

    @Test func gapPenaltyGrowsWithEachSkippedScalar() throws {
        let one = try #require(score("ab", in: "a1b"))
        let two = try #require(score("ab", in: "a11b"))
        let three = try #require(score("ab", in: "a111b"))

        #expect(one > two)
        #expect(two > three)
    }

    @Test(arguments: [
        ("a", "a", 26),
        ("a", "ba", 16),
        ("ab", "ab", 50),
        ("abc", "abc", 74),
        ("ab", "a1b", 39),
        ("ab", "axxxxxb", 35),
        ("aab", "aaab", 64),
        ("ab", "a b", 47),
    ])
    func scoresMatchTheScoringRulesExactly(word: String, text: String, expected: Int) {
        #expect(score(word, in: text) == expected)
    }

    @Test func scoreEqualsTheBestOfAllAlignmentsOnRandomInput() {
        let alphabet = Array("ab -".unicodeScalars)
        var random = SeededGenerator(seed: 0xE_B1A5)
        for _ in 0..<2_000 {
            let text = randomScalars(count: Int.random(in: 0...9, using: &random), from: alphabet, using: &random)
            let word = randomScalars(count: Int.random(in: 1...4, using: &random), from: alphabet, using: &random)

            #expect(
                FuzzyMatch.score(of: word, in: text) == bruteForceScore(of: word, in: text),
                "word \(String(String.UnicodeScalarView(word))) in \(String(String.UnicodeScalarView(text)))"
            )
        }
    }

    private func randomScalars(
        count: Int,
        from alphabet: [Unicode.Scalar],
        using random: inout SeededGenerator
    ) -> [Unicode.Scalar] {
        var result: [Unicode.Scalar] = []
        for _ in 0..<count {
            result.append(alphabet[Int.random(in: alphabet.indices, using: &random)])
        }
        return result
    }

    // Enumerates every placement of the word's scalars as an increasing sequence of text positions
    private func bruteForceScore(of word: [Unicode.Scalar], in text: [Unicode.Scalar]) -> Int? {
        let separators: Set<Unicode.Scalar> = [" ", "\t", "\n", "/", "-", "_", ".", "(", "[", ":"]

        func bonus(at position: Int) -> Int {
            if position == 0 { return 10 }
            return separators.contains(text[position - 1]) ? 8 : 0
        }

        func best(wordIndex: Int, after previous: Int?) -> Int? {
            guard wordIndex < word.count else { return 0 }
            var result: Int?
            let start = previous.map { $0 + 1 } ?? 0
            guard start < text.count else { return nil }
            for position in start..<text.count where text[position] == word[wordIndex] {
                guard let rest = best(wordIndex: wordIndex + 1, after: position) else { continue }
                var value = 16 + bonus(at: position) + rest
                if let previous {
                    let gap = position - previous - 1
                    value += gap == 0 ? 8 : -(3 + (gap - 1))
                }
                result = max(result ?? .min, value)
            }
            return result
        }

        return best(wordIndex: 0, after: nil)
    }
}
