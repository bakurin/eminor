import EMinorTestSupport
import Testing

@testable import EMinorCore

struct BareLinkScannerTests {
    struct Match: Sendable, Equatable {
        let text: String
        let destination: String

        static func url(_ text: String) -> Match {
            Match(text: text, destination: text)
        }

        static func email(_ text: String) -> Match {
            Match(text: text, destination: "mailto:" + text)
        }

        static func www(_ text: String) -> Match {
            Match(text: text, destination: "http://" + text)
        }
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let input: String
        let matches: [Match]

        init(_ input: String, _ matches: [Match]) {
            self.input = input
            self.matches = matches
        }

        var testDescription: String {
            input.debugDescription
        }
    }

    private func scan(_ input: String) -> [Match] {
        let bytes = Array(input.utf8)
        return BareLinkScanner.links(in: bytes[...]).map { link in
            Match(
                text: String(validating: bytes[link.range], as: UTF8.self) ?? "",
                destination: link.destination
            )
        }
    }

    private func expectMatches(_ testCase: Case) {
        let actual = scan(testCase.input)
        #expect(actual.count == testCase.matches.count)
        for (actualMatch, expected) in zip(actual, testCase.matches) {
            expectSameBytes(actualMatch.text, expected.text)
            expectSameBytes(actualMatch.destination, expected.destination)
        }
    }

    @Test(
        arguments: [
            Case("www.commonmark.org", [.www("www.commonmark.org")]),
            Case(
                "Visit www.commonmark.org/help for more information.",
                [.www("www.commonmark.org/help")]
            ),
            Case("Visit www.commonmark.org.", [.www("www.commonmark.org")]),
            Case("Visit www.commonmark.org/a.b.", [.www("www.commonmark.org/a.b")]),
            Case("www.example", [.www("www.example")]),
            Case("www.google.com/search?q=Markup+(business)", [.www("www.google.com/search?q=Markup+(business)")]),
            Case("www.google.com/search?q=commonmark&hl=en", [.www("www.google.com/search?q=commonmark&hl=en")]),
            Case("http://commonmark.org", [.url("http://commonmark.org")]),
            Case(
                "Visit https://encrypted.google.com/search?q=Markup+(business)",
                [
                    .url("https://encrypted.google.com/search?q=Markup+(business)")
                ]
            ),
            Case("https://localhost:3000", [.url("https://localhost:3000")]),
            Case("see http://localhost:3000/a?b=c#d now", [.url("http://localhost:3000/a?b=c#d")]),
            Case("HTTPS://x.y", [.url("HTTPS://x.y")]),
            Case("HtTp://X.Y/Path", [.url("HtTp://X.Y/Path")]),
            Case("www.a.b and https://c.d", [.www("www.a.b"), .url("https://c.d")]),
            Case("https://x.y/a_b_c", [.url("https://x.y/a_b_c")]),
        ])
    func matchesUrlsAndWww(_ testCase: Case) {
        expectMatches(testCase)
    }

    @Test(
        arguments: [
            Case("a www.x.y", [.www("www.x.y")]),
            Case("a\twww.x.y", [.www("www.x.y")]),
            Case("a\nwww.x.y", [.www("www.x.y")]),
            Case("awww.x.y", []),
            Case("1www.x.y", []),
            Case("(www.x.y)", [.www("www.x.y")]),
            Case("*www.x.y*", [.www("www.x.y")]),
            Case("_www.x.y _", [.www("www.x.y")]),
            Case("~www.x.y~", [.www("www.x.y")]),
            Case("\"www.x.y\"", []),
            Case("[www.x.y]", []),
            Case("\"https://x.y\"", [.url("https://x.y")]),
            Case("=https://x.y", [.url("https://x.y")]),
            Case("(https://x.y)", [.url("https://x.y")]),
            Case("1http://x.y", [.url("http://x.y")]),
            Case("xhttp://a.b", []),
            Case("xhttps://a.b", []),
            Case("ahttp://a.b http://c.d", [.url("http://c.d")]),
        ])
    func respectsBoundaries(_ testCase: Case) {
        expectMatches(testCase)
    }

    @Test func rangesUseSliceIndices() throws {
        let bytes = Array("abc www.x.y def".utf8)
        let slice = bytes[2...]
        let link = try #require(BareLinkScanner.links(in: slice).first)
        #expect(link.range == 4..<11)
        #expect(String(validating: bytes[link.range], as: UTF8.self) == "www.x.y")
    }

    @Test func sliceStartCountsAsBoundary() {
        let bytes = Array("awww.x.y".utf8)
        #expect(BareLinkScanner.links(in: bytes[1...]).count == 1)
        #expect(BareLinkScanner.links(in: bytes[...]).isEmpty)
    }

    @Test(
        arguments: [
            Case("https://x.y?", [.url("https://x.y")]),
            Case("https://x.y!", [.url("https://x.y")]),
            Case("https://x.y.", [.url("https://x.y")]),
            Case("https://x.y,", [.url("https://x.y")]),
            Case("https://x.y:", [.url("https://x.y")]),
            Case("https://x.y*", [.url("https://x.y")]),
            Case("https://x.y/a_", [.url("https://x.y/a")]),
            Case("https://x.y~", [.url("https://x.y")]),
            Case("https://x.y'", [.url("https://x.y")]),
            Case("https://x.y\"", [.url("https://x.y")]),
            Case("https://x.y/a.,?!", [.url("https://x.y/a")]),
            Case("http://www.pokemon.com/Pikachu_(Electric)", [.url("http://www.pokemon.com/Pikachu_(Electric)")]),
            Case("http://www.pokemon.com/Pikachu_((Electric)", [.url("http://www.pokemon.com/Pikachu_((Electric)")]),
            Case("http://www.pokemon.com/Pikachu_(Electric))", [.url("http://www.pokemon.com/Pikachu_(Electric)")]),
            Case("http://www.pokemon.com/Pikachu_((Electric))", [.url("http://www.pokemon.com/Pikachu_((Electric))")]),
            Case("(https://x.y/a)", [.url("https://x.y/a")]),
            Case("(https://x.y/a).", [.url("https://x.y/a")]),
            Case("https://x.y;", [.url("https://x.y")]),
            Case("https://x.y/&hl;", [.url("https://x.y/")]),
            Case("https://x.y/a&amp;", [.url("https://x.y/a")]),
            Case("https://x.y/a&1b;", [.url("https://x.y/a&1b")]),
            Case("https://x.y/a;;", [.url("https://x.y/a")]),
            Case("https://x.y/a).", [.url("https://x.y/a")]),
            Case("https://x.y/a?.)", [.url("https://x.y/a")]),
        ])
    func trimsTrailingPunctuation(_ testCase: Case) {
        expectMatches(testCase)
    }

    @Test(
        arguments: [
            Case("https://x.y/a<b", [.url("https://x.y/a")]),
            Case("https://x.y<b", [.url("https://x.y")]),
            Case("www.x.y<b>", [.www("www.x.y")]),
            Case("https://_a.b.com", []),
            Case("https://a_b.com", []),
            Case("https://a.b_c", []),
            Case("https://a_b.c.d/e", [.url("https://a_b.c.d/e")]),
            Case("www._a.b.c", [.www("www._a.b.c")]),
            Case("www.a_b.c", []),
            Case("www.a.b_", []),
            Case("https://a-b.com", [.url("https://a-b.com")]),
            Case("https://exämple.com/p", [.url("https://exämple.com/p")]),
            Case("https://e\u{301}x.com/p", [.url("https://e\u{301}x.com/p")]),
            Case("https://日本語.jp", [.url("https://日本語.jp")]),
            Case("www.exämple.com", [.www("www.exämple.com")]),
            Case("www.", []),
            Case("www..", []),
            Case("http://", []),
            Case("https://", []),
            Case("http://.com", []),
            Case("http://-a.com", []),
            Case("http:// x.y", []),
            Case("www. x.y", []),
            Case("ftp://x.y", []),
            Case("http:/x.y", []),
            Case("www", []),
            Case("WWW.x.y", []),
        ])
    func validatesDomain(_ testCase: Case) {
        expectMatches(testCase)
    }

    @Test func emptyInputHasNoLinks() {
        #expect(BareLinkScanner.links(in: [UInt8]()[...]).isEmpty)
    }

    @Test(
        arguments: [
            Case("foo@bar.baz", [.email("foo@bar.baz")]),
            Case("hello@mail+xyz.example", []),
            Case("hello+xyz@mail.example", [.email("hello+xyz@mail.example")]),
            Case("a.b-c_d@a.b", [.email("a.b-c_d@a.b")]),
            Case("a.b-c_d@a.b.", [.email("a.b-c_d@a.b")]),
            Case("a.b-c_d@a.b-", []),
            Case("a.b-c_d@a.b_", []),
            Case("mail foo@bar.baz now", [.email("foo@bar.baz")]),
            Case("(foo@bar.baz)", [.email("foo@bar.baz")]),
            Case("foo@bar", []),
            Case("@bar.baz", []),
            Case("foo@.baz", [.email("foo@.baz")]),
            Case("foo@bar..baz", []),
            Case("a@b@c.de", [.email("b@c.de")]),
            Case("foo@exämple.com", []),
            Case("é@x.y", []),
            Case("MAILTO:foo@bar.baz", [.email("foo@bar.baz")]),
        ])
    func matchesEmails(_ testCase: Case) {
        expectMatches(testCase)
    }

    @Test(
        arguments: [
            Case("x/foo@bar.baz", [.email("foo@bar.baz")]),
            Case("a@b.c1", []),
            Case("foo@www.example.com", [.email("foo@www.example.com")]),
            Case("mailto:foo@bar.baz", [Match(text: "mailto:foo@bar.baz", destination: "mailto:foo@bar.baz")]),
            Case("https://x.y/a@b.c", [.url("https://x.y/a@b.c")]),
            Case("https://x.y a@b.cd", [.url("https://x.y"), .email("a@b.cd")]),
            Case("a@b.cd www.x.y", [.email("a@b.cd"), .www("www.x.y")]),
            Case("www.x.y/a@b.cd", [.www("www.x.y/a@b.cd")]),
            Case("www.x.y,a@b.cd", [.www("www.x.y,a@b.cd")]),
            Case("http://a.", [.url("http://a")]),
            Case("x\r\nwww.x.y", [.www("www.x.y")]),
            Case("https://x.y\r", [.url("https://x.y")]),
            Case("https://a.b<https://c.d", [.url("https://a.b"), .url("https://c.d")]),
        ])
    func resolvesEmailBoundaries(_ testCase: Case) {
        expectMatches(testCase)
    }

    @Test func emailRangesUseSliceIndices() throws {
        let bytes = Array("xx foo@bar.baz".utf8)
        let link = try #require(BareLinkScanner.links(in: bytes[2...]).first)
        #expect(link.range == 3..<14)
    }

    @Test func invalidUTF8IsNotLinked() {
        #expect(BareLinkScanner.links(in: (Array("x https://a.b/".utf8) + [0xFF])[...]).isEmpty)
        #expect(BareLinkScanner.links(in: (Array("x www.a.b/".utf8) + [0xFF])[...]).isEmpty)
        #expect(BareLinkScanner.links(in: (Array("x foo@bar.baz".utf8) + [0xFF])[...]).count == 1)
    }

    @Test func largeInputsAreScanned() {
        let plain = [UInt8](repeating: UInt8(ascii: "a"), count: 1_000_000)
        #expect(BareLinkScanner.links(in: plain[...]).isEmpty)
        let repeated = Array(String(repeating: "www.example.com ", count: 50_000).utf8)
        #expect(BareLinkScanner.links(in: repeated[...]).count == 50_000)
    }

    @Test(arguments: ["see www.x.y", "a@b.cd", "x https://a.b", "HTTP://A.B", "mailto:a@b.cd", "wwww.x.y"])
    func linkCandidatesAreDetected(_ text: String) {
        #expect(BareLinkScanner.mayContainLink(text.utf8))
    }

    @Test(arguments: ["", "plain words", "www", "ww.x", "w w w.", "1.5 and 2.5", "é ü"])
    func textWithoutLinkCandidatesIsRejected(_ text: String) {
        #expect(!BareLinkScanner.mayContainLink(text.utf8))
    }

    @Test func everyLinkTheScannerFindsIsACandidate() {
        let pieces = ["www.", "w", ".", "@", ":", "http", "https://", "a", "b.c", " ", "-", "x@y.zz", "mailto"]
        var generator = SeededGenerator(seed: 11)
        for _ in 0..<2_000 {
            let text = (0..<Int.random(in: 1...8, using: &generator))
                .map { _ in pieces.randomElement(using: &generator) ?? "" }
                .joined()
            if !BareLinkScanner.links(in: Array(text.utf8)[...]).isEmpty {
                #expect(BareLinkScanner.mayContainLink(text.utf8), "\(text.debugDescription)")
            }
        }
    }
}
