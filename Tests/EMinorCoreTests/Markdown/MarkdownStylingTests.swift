import Foundation
import Testing

@testable import EMinorCore

struct MarkdownStylingTests {
    private let checkboxes = [
        TaskCheckbox(range: NSRange(location: 2, length: 3), isChecked: false),
        TaskCheckbox(range: NSRange(location: 10, length: 3), isChecked: true),
        TaskCheckbox(range: NSRange(location: 20, length: 3), isChecked: false),
    ]
    private let links = [
        LinkSpan(range: NSRange(location: 0, length: 4), destination: "a"),
        LinkSpan(range: NSRange(location: 4, length: 6), destination: "b"),
    ]

    private func styling(withEmptyLists empty: Bool = false) -> MarkdownStyling {
        MarkdownStyling(runs: [], checkboxes: empty ? [] : checkboxes, links: empty ? [] : links)
    }

    @Test(arguments: [
        (2, 0), (3, 0), (4, 0), (10, 1), (12, 1), (20, 2), (22, 2),
    ])
    func checkboxIsFoundInsideItsRange(offset: Int, index: Int) {
        #expect(styling().checkbox(at: offset) == checkboxes[index])
    }

    @Test(arguments: [-1, 0, 1, 5, 9, 13, 19, 23, 100])
    func checkboxIsNotFoundOutsideItsRange(offset: Int) {
        #expect(styling().checkbox(at: offset) == nil)
    }

    @Test func checkboxEndIsExclusive() {
        #expect(styling().checkbox(at: 5) == nil)
        #expect(styling().checkbox(at: 4) == checkboxes[0])
    }

    @Test(arguments: [(0, 0), (3, 0), (4, 1), (9, 1)])
    func linkIsFoundInsideItsRange(offset: Int, index: Int) {
        #expect(styling().link(at: offset) == links[index])
    }

    @Test(arguments: [-1, 10, 11, 100])
    func linkIsNotFoundOutsideItsRange(offset: Int) {
        #expect(styling().link(at: offset) == nil)
    }

    @Test func emptyListsFindNothing() {
        #expect(styling(withEmptyLists: true).checkbox(at: 0) == nil)
        #expect(styling(withEmptyLists: true).link(at: 0) == nil)
    }

    @Test(arguments: [
        (1, SpanKinds.heading1), (2, .heading2), (3, .heading3), (4, .heading4), (5, .heading5), (6, .heading6),
    ])
    func headingKindMatchesItsLevel(level: Int, kinds: SpanKinds) {
        #expect(SpanKinds.heading(level: level) == kinds)
    }

    @Test(arguments: [0, 7, -1])
    func headingKindOfAnInvalidLevelIsEmpty(level: Int) {
        #expect(SpanKinds.heading(level: level).isEmpty)
    }
}
