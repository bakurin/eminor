import Foundation
import Testing

@testable import EMinorCore

struct VisualMarkupTests {
    @Test(arguments: ["", "plain paragraph", "two\n\nparagraphs\n", "emoji 😀 and e\u{301}"])
    func bodiesWithoutMarkupGiveAnEmptyMarkup(_ body: String) {
        #expect(MarkdownStyler().style(body).visual == VisualMarkup())
    }

    @Test func aBodyThatIsTooDeepToParseIsAllSource() {
        let body = MarkdownStylerRobustnessTests.nested(MarkdownDocumentParser.maxContainerDepth + 1, "> ", tail: "x")
        let styling = MarkdownStyler().style(body)
        #expect(styling.visual.sourceOnly == [NSRange(location: 0, length: body.utf16.count)])
        #expect(styling.visual.elements.isEmpty)
        #expect(styling.visual.blocks.isEmpty)
    }

    @Test func unparsedMarkupOfAnEmptyBodyHasNoSource() {
        #expect(VisualMarkup.unparsed(utf16Length: 0) == VisualMarkup())
    }

    @Test func stylingEqualityIncludesTheMarkup() {
        let element = VisualElement(
            kind: .emphasis,
            range: NSRange(location: 0, length: 3),
            markerRanges: [NSRange(location: 0, length: 1), NSRange(location: 2, length: 1)],
            contentRange: NSRange(location: 1, length: 1),
            id: .topLevelElement(ordinal: 0)
        )
        let plain = MarkdownStyling(runs: [], checkboxes: [], links: [])
        let marked = MarkdownStyling(
            runs: [],
            checkboxes: [],
            links: [],
            visual: VisualMarkup(elements: [element])
        )
        #expect(plain != marked)
        #expect(plain == MarkdownStyling(runs: [], checkboxes: [], links: [], visual: VisualMarkup()))
    }
}
