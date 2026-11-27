import EMinorTestSupport
import Testing

@testable import EMinorCore

struct SearchQueryTests {
    @Test(arguments: [
        ("acme invoice", ["acme", "invoice"], []),
        ("  acme \t invoice\n ", ["acme", "invoice"], []),
        ("", [], []),
        ("   ", [], []),
        ("#work acme", ["acme"], ["work"]),
        ("#work/clients #urgent", [], ["work/clients", "urgent"]),
        ("#", ["#"], []),
        ("#a.b", ["#a.b"], []),
        ("##work", ["##work"], []),
        ("Caf\u{E9} \u{C9}COLE", ["cafe", "ecole"], []),
        ("cafe\u{301}", ["cafe"], []),
        ("\u{301}\u{302} acme", ["acme"], []),
        ("#caf\u{E9}", [], ["caf\u{E9}"]),
    ])
    func parsesWordsAndTags(text: String, words: [String], tags: [String]) throws {
        let query = SearchQuery(text)

        #expect(query.words.count == words.count)
        for (actual, expected) in zip(query.words, words) {
            expectSameBytes(actual, expected)
        }
        #expect(query.tags.map(\.name) == tags)
    }

    @Test(arguments: [("", true), (" \t", true), ("\u{301}\u{302}", true), ("acme", false), ("#work", false)])
    func isEmptyWithoutWordsOrTags(text: String, isEmpty: Bool) {
        #expect(SearchQuery(text).isEmpty == isEmpty)
    }

    @Test func tagsKeepTheirSpellingAndAreNotFolded() throws {
        let query = SearchQuery("#Caf\u{E9}")

        #expect(query.tags.count == 1)
        expectSameBytes(query.tags.first?.name ?? "", "Caf\u{E9}")
    }

    @Test(arguments: [
        ("Plan the week", "Plan the week"),
        ("  Plan \t the\nweek ", "Plan the week"),
        ("Plan #work the #urgent week", "Plan the week"),
        ("#", "#"),
        ("#a.b plan", "#a.b plan"),
        ("Cafe\u{301} Cafe\u{301}", "Cafe\u{301} Cafe\u{301}"),
    ])
    func titleJoinsTextWordsAsTyped(text: String, title: String) {
        expectSameBytes(SearchQuery(text).title ?? "<nil>", title)
    }

    @Test(arguments: ["", "   ", "#work", "#work #urgent"])
    func titleIsNilWithoutTextWords(text: String) {
        #expect(SearchQuery(text).title == nil)
    }

    @Test func accentsOnlyWordIsInTheTitleButNotInWords() {
        let query = SearchQuery("\u{301}\u{302} acme")

        #expect(query.words == ["acme"])
        expectSameBytes(query.title ?? "<nil>", "\u{301}\u{302} acme")
    }
}
