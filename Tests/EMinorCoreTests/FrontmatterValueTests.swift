import EMinorTestSupport
import Testing

@testable import EMinorCore

struct FrontmatterValueTests {
    @Test(arguments: [
        (" value # comment", " value "),
        (" value\t# comment", " value\t"),
        (" # only comment", " "),
        (" value#not-comment", " value#not-comment"),
        (" \"quoted # kept\" # dropped", " \"quoted # kept\" "),
        (" 'quoted # kept' # dropped", " 'quoted # kept' "),
        (" [a, \"b # c\"] # d", " [a, \"b # c\"] "),
        (" value", " value"),
        ("", ""),
    ])
    func strippingCommentRemovesTrailingComment(raw: String, expected: String) {
        expectSameBytes(String(FrontmatterValue.strippingComment(raw[...])), expected)
    }

    @Test(arguments: [
        ("", FrontmatterValue.Scalar.empty),
        ("   ", .empty),
        (" ~", .empty),
        (" null", .empty),
        (" \"\"", .empty),
        (" ''", .empty),
        (" # comment", .empty),
        (" value", .value("value")),
        (" value with spaces  ", .value("value with spaces")),
        (" \"value: with colon\"", .value("value: with colon")),
        (" 'it''s'", .value("it's")),
        (" \"null\"", .value("null")),
        (" \"unterminated", .malformed),
        (" 'unterminated", .malformed),
        (" \"a\"b\"", .malformed),
        (" 'a'b'", .malformed),
        (" \"", .malformed),
    ])
    func scalarUnquotesAndRecognisesEmptyValues(raw: String, expected: FrontmatterValue.Scalar) {
        #expect(FrontmatterValue.scalar(raw[...]) == expected)
    }

    @Test(arguments: [
        ("[]", [String]()),
        ("[a]", ["a"]),
        ("[a, b]", ["a", "b"]),
        ("[ a ,b , c ]", ["a", "b", "c"]),
        ("[a, b,]", ["a", "b"]),
        ("[\"a, b\", 'c']", ["a, b", "c"]),
        ("[\"\"]", [""]),
    ])
    func flowItemsSplitOnCommasOutsideQuotes(list: String, expected: [String]) {
        #expect(FrontmatterValue.flowItems(list[...]) == expected)
    }

    @Test func flowItemsRejectUnterminatedQuotes() {
        #expect(FrontmatterValue.flowItems("[\"a, b]") == nil)
    }

    @Test(arguments: [
        ("work", ["work"]),
        ("work, meeting", ["work", "meeting"]),
        ("work meeting", ["work", "meeting"]),
        (" work ,, meeting\tpersonal ", ["work", "meeting", "personal"]),
        ("", [String]()),
    ])
    func wordsSplitOnCommasAndWhitespace(text: String, expected: [String]) {
        #expect(FrontmatterValue.words(text) == expected)
    }
}
