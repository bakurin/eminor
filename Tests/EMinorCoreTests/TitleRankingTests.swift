import Testing

@testable import EMinorCore

struct TitleRankingTests {
    private static let menuTitles = [
        "Heading 1", "Heading 2", "Heading 3", "Bulleted List", "Numbered List", "Task List", "Quote",
        "Code Block", "Table", "Horizontal Rule", "Link",
    ]

    private struct Case: Sendable {
        let titles: [String]
        let query: String
        let expected: [Int]
    }

    private static let cases: [Case] = [
        Case(titles: menuTitles, query: "h1", expected: [0]),
        Case(titles: menuTitles, query: "H1", expected: [0]),
        Case(titles: menuTitles, query: "head 1", expected: [0]),
        Case(titles: menuTitles, query: "list bul", expected: [3]),
        Case(titles: menuTitles, query: "  list   bul ", expected: [3]),
        Case(titles: menuTitles, query: "usr", expected: []),
        Case(titles: menuTitles, query: "heading 4", expected: []),
        Case(titles: ["Café", "Cafe au lait", "Tea"], query: "CAFE", expected: [0, 1]),
        Case(titles: ["Café", "Cafe au lait", "Tea"], query: "café", expected: [0, 1]),
        Case(titles: ["Alpha", "Alpha", "Alpha"], query: "alp", expected: [0, 1, 2]),
        Case(titles: ["Alpha", "Beta"], query: "", expected: [0, 1]),
        Case(titles: ["Alpha", "Beta"], query: "   ", expected: [0, 1]),
        Case(titles: [], query: "a", expected: []),
    ]

    @Test(arguments: cases)
    private func rankingMatchesWordsAndKeepsTitleOrderOnTies(_ testCase: Case) {
        #expect(TitleRanking(testCase.titles).rank(testCase.query) == testCase.expected)
    }

    @Test
    private func aTitleMatchingAtWordStartsOutranksALooserOne() {
        let ranking = TitleRanking(["Blockquote", "Code Block"])

        #expect(ranking.rank("block") == [0, 1])
        #expect(ranking.rank("cb") == [1])
    }

    @Test
    private func theBetterMatchComesFirstWhateverTheTitleOrder() {
        let ranking = TitleRanking(["A big table", "Table"])

        #expect(ranking.rank("table").first == 1)
    }
}
