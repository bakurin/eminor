import EMinorTestSupport
import Testing

@testable import EMinorCore

struct SearchTextTests {
    @Test(arguments: [
        ("\u{C9}COLE", "ecole"),
        ("Hello World", "hello world"),
        ("caf\u{E9}", "cafe"),
        ("cafe\u{301}", "cafe"),
        ("\u{130}stanbul", "istanbul"),
        ("I\u{307}stanbul", "istanbul"),
        ("Vi\u{1EC7}t Nam", "viet nam"),
        ("Vie\u{323}\u{302}t Nam", "viet nam"),
        ("\u{1EDE}", "o"),
        ("\u{939}\u{93F}\u{902}\u{926}\u{940}", "\u{939}\u{93F}\u{902}\u{926}\u{940}"),
        ("\u{D55C}", "\u{D55C}"),
        ("\u{1112}\u{1161}\u{11AB}", "\u{D55C}"),
        ("\u{304C}", "\u{304C}"),
        ("\u{304B}\u{3099}", "\u{304C}"),
        ("\u{D8}", "\u{F8}"),
        ("\u{F8}", "\u{F8}"),
        ("\u{DF}", "\u{DF}"),
        ("\u{FB01}", "\u{FB01}"),
        ("\u{110}\u{111}", "\u{111}\u{111}"),
        ("a\u{1AB0}b\u{1DC0}c\u{20D0}d\u{FE20}", "abcd"),
        ("", ""),
    ])
    func foldedRemovesCaseAndDiacritics(text: String, expected: String) {
        expectSameBytes(SearchText.folded(text), expected)
    }

    @Test func foldedGivesSameBytesForNFCAndNFD() {
        expectSameBytes(SearchText.folded("Caf\u{E9}"), SearchText.folded("Cafe\u{301}"))
    }

    @Test func foldedAcceptsSubstrings() {
        let text = "Caf\u{E9} au lait"
        expectSameBytes(SearchText.folded(text.prefix(4)), "cafe")
    }

    @Test(arguments: [
        ("note", "notes about work", true),
        ("about", "notes about work", true),
        ("work", "notes about work", true),
        ("notes about work", "notes about work", true),
        ("home", "notes about work", false),
        ("d", "\u{111}a", false),
        ("\u{D558}", "\u{D55C}", false),
        ("\u{304B}", "\u{304C}", false),
    ])
    func containsMatchesFoldedSubstrings(word: String, text: String, isMatch: Bool) {
        #expect(SearchText.contains(word: word, in: text) == isMatch)
    }

    @Test func containsMatchesAcrossNormalFormsAfterFolding() {
        let word = SearchText.folded("CAFE\u{301}")
        let text = SearchText.folded("Le caf\u{E9} du coin")
        #expect(SearchText.contains(word: word, in: text))
    }
}
