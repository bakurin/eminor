import Foundation
import Testing

@testable import EMinorCore

struct VisualMarkupInlineTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let body: String
        let kind: VisualElement.Kind
        let element: String
        let markers: [String]
        let content: String

        var testDescription: String { body }
    }

    static let cases: [Case] = [
        Case(body: "*a*", kind: .emphasis, element: "*a*", markers: ["*", "*"], content: "a"),
        Case(body: "_a_", kind: .emphasis, element: "_a_", markers: ["_", "_"], content: "a"),
        Case(body: "**a**", kind: .strong, element: "**a**", markers: ["**", "**"], content: "a"),
        Case(body: "__a__", kind: .strong, element: "__a__", markers: ["__", "__"], content: "a"),
        Case(body: "~~a~~", kind: .strikethrough, element: "~~a~~", markers: ["~~", "~~"], content: "a"),
        Case(body: "~a~", kind: .strikethrough, element: "~a~", markers: ["~", "~"], content: "a"),
        Case(body: "`a`", kind: .inlineCode, element: "`a`", markers: ["`", "`"], content: "a"),
        Case(body: "``a`b``", kind: .inlineCode, element: "``a`b``", markers: ["``", "``"], content: "a`b"),
        Case(body: "[a](u)", kind: .link, element: "[a](u)", markers: ["[", "](u)"], content: "a"),
        Case(
            body: "[a](u \"t\")",
            kind: .link,
            element: "[a](u \"t\")",
            markers: ["[", "](u \"t\")"],
            content: "a"
        ),
        Case(
            body: "<https://x.y>",
            kind: .autolink,
            element: "<https://x.y>",
            markers: ["<", ">"],
            content: "https://x.y"
        ),
        Case(body: "![a](u)", kind: .image, element: "![a](u)", markers: ["![", "](u)"], content: "a"),
        Case(body: "😀 **é**", kind: .strong, element: "**é**", markers: ["**", "**"], content: "é"),
        Case(
            body: "e\u{301} *a\u{301}*",
            kind: .emphasis,
            element: "*a\u{301}*",
            markers: ["*", "*"],
            content: "a\u{301}"
        ),
    ]

    private func text(_ range: NSRange, in body: String) -> String {
        (body as NSString).substring(with: range)
    }

    @Test(arguments: cases)
    func inlineElementHasItsMarkersAndContent(_ testCase: Case) throws {
        let elements = MarkdownStyler().style(testCase.body).visual.elements
        let element = try #require(elements.first { $0.kind == testCase.kind })
        #expect(text(element.range, in: testCase.body) == testCase.element)
        #expect(element.markerRanges.map { text($0, in: testCase.body) } == testCase.markers)
        #expect(text(element.contentRange, in: testCase.body) == testCase.content)
        #expect(!element.showsSource)
    }

    @Test func referenceLinksAreToldApartFromInlineLinks() throws {
        let body = "[a][r] and [b]\n\n[r]: u\n[b]: v\n"
        let elements = MarkdownStyler().style(body).visual.elements
        #expect(elements.map(\.kind) == [.referenceLink, .referenceLink])
        #expect(elements.map { text($0.range, in: body) } == ["[a][r]", "[b]"])
        #expect(elements.map { $0.markerRanges.map { text($0, in: body) } } == [["[", "][r]"], ["[", "]"]])
    }

    @Test func imageIsNotALinkAndALinkAroundAnImageHasBoth() {
        let body = "[![alt](img.png)](note.md)"
        let elements = MarkdownStyler().style(body).visual.elements
        #expect(elements.map(\.kind) == [.link, .image])
        #expect(elements.map { text($0.range, in: body) } == [body, "![alt](img.png)"])
    }

    @Test(arguments: [
        ("**a** **b**", ["**a**", "**b**"]),
        ("**a**__b__", ["**a**", "__b__"]),
        ("[a](u)[b](v)", ["[a](u)", "[b](v)"]),
        ("*a**b*", ["*a**b*"]),
    ])
    func adjacentElementsAreKeptApart(_ body: String, _ expected: [String]) {
        let elements = MarkdownStyler().style(body).visual.elements
        #expect(elements.map { text($0.range, in: body) } == expected)
    }

    @Test func adjacentStrongRunsTheParserJoinsStayOneElement() throws {
        let body = "**a****b**"
        let elements = MarkdownStyler().style(body).visual.elements
        let element = try #require(elements.first)
        #expect(elements.count == 1)
        #expect(text(element.contentRange, in: body) == "a****b")
    }

    @Test func emphasisAroundStrongOwnEachTheirShareOfTheRun() {
        let body = "***a***"
        let elements = MarkdownStyler().style(body).visual.elements
        #expect(elements.map(\.kind) == [.emphasis, .strong])
        #expect(elements.map { $0.markerRanges.map { text($0, in: body) } } == [["*", "*"], ["**", "**"]])
        #expect(elements.map { text($0.contentRange, in: body) } == ["**a**", "a"])
    }

    @Test func nestingGivesOneElementPerLevel() {
        let body = "x [**a**](u) b"
        let elements = MarkdownStyler().style(body).visual.elements
        #expect(elements.map(\.kind) == [.link, .strong])
        #expect(elements.map { text($0.range, in: body) } == ["[**a**](u)", "**a**"])
        #expect(elements.map(\.id) == [.topLevelElement(ordinal: 0), .topLevelElement(ordinal: 1)])
    }

    @Test func emptyLinkShowsItsSource() throws {
        let body = "x [](u) y"
        let element = try #require(MarkdownStyler().style(body).visual.elements.first)
        #expect(element.kind == .link)
        #expect(element.showsSource)
        #expect(element.contentRange.length == 0)
        #expect(element.markerRanges.map { text($0, in: body) } == ["[", "](u)"])
    }

    @Test(arguments: ["a **** b", "a ** ** b", "**", "a ~~ b"])
    func markersWithoutContentAreNotElements(_ body: String) {
        #expect(MarkdownStyler().style(body).visual.elements.isEmpty)
    }

    @Test(arguments: ["https://bare.example/path", "see www.example.com now", "mail a@b.co"])
    func bareLinksHideNothing(_ body: String) {
        let visual = MarkdownStyler().style(body).visual
        #expect(visual.elements.isEmpty)
        #expect(visual.sourceOnly.isEmpty)
    }

    struct SourceOnlyCase: Sendable, CustomTestStringConvertible {
        let body: String
        let source: [String]

        var testDescription: String { body }
    }

    static let sourceOnlyCases: [SourceOnlyCase] = [
        SourceOnlyCase(body: "a \\*b\\* c", source: ["\\*", "\\*"]),
        SourceOnlyCase(body: "a \\# b", source: ["\\#"]),
        SourceOnlyCase(body: "a \\b", source: []),
        SourceOnlyCase(body: "a &amp; b &#35; &#x23; c", source: ["&amp;", "&#35;", "&#x23;"]),
        SourceOnlyCase(body: "a & b &; c", source: []),
        SourceOnlyCase(body: "x <b>y</b> z", source: ["<b>", "</b>"]),
        SourceOnlyCase(body: "see [[Some note]] now", source: ["[[Some note]]"]),
        SourceOnlyCase(body: "a [^1] b", source: ["[^1]"]),
        SourceOnlyCase(body: "a [[open", source: []),
        SourceOnlyCase(body: "**a\\*b**", source: ["\\*"]),
        SourceOnlyCase(body: "😀 \\* [[é]]", source: ["\\*", "[[é]]"]),
    ]

    @Test(arguments: sourceOnlyCases)
    func constructsVisualDoesNotDrawAreSourceOnly(_ testCase: SourceOnlyCase) {
        let visual = MarkdownStyler().style(testCase.body).visual
        #expect(visual.sourceOnly.map { text($0, in: testCase.body) } == testCase.source)
    }

    @Test(arguments: ["> a\nb *c*", "- a\n    b *c*\n  d", "> a\nb **c**", "> a\nb [c](d)"])
    func inlinesTheStylerLeavesUnstyledHideNothing(_ body: String) {
        let visual = MarkdownStyler().style(body).visual
        let inlineKinds: [VisualElement.Kind] = [.emphasis, .strong, .strikethrough, .inlineCode, .link, .image]
        #expect(!visual.elements.contains { inlineKinds.contains($0.kind) })
        #expect(!visual.sourceOnly.isEmpty)
    }

    @Test func escapesInsideAnElementKeepTheElement() {
        let body = "**a\\*b**"
        let elements = MarkdownStyler().style(body).visual.elements
        #expect(elements.map(\.kind) == [.strong])
    }

    @Test func linksThatNeverClosedAreNotElements() {
        for body in ["[a](", "[a]", "[a", "![a]("] {
            #expect(MarkdownStyler().style(body).visual.elements.isEmpty, "\(body)")
        }
    }

    @Test func rangesStayInsideTheBodyAndSorted() {
        for fragment in MarkdownStylerRobustnessTests.fragments {
            let body = "x " + fragment + " y " + fragment
            let visual = MarkdownStyler().style(body).visual
            let length = body.utf16.count
            var previous = 0
            for element in visual.elements {
                #expect(element.range.location >= previous)
                previous = element.range.location
                #expect(NSMaxRange(element.range) <= length)
                for marker in element.markerRanges {
                    #expect(NSMaxRange(marker) <= NSMaxRange(element.range))
                    #expect(marker.location >= element.range.location)
                }
            }
            var end = 0
            for range in visual.sourceOnly {
                #expect(range.location >= end)
                end = NSMaxRange(range)
                #expect(end <= length)
            }
        }
    }
}
