import Testing

@testable import EMinorCore

struct MarkdownDocumentParserDepthTests {
    private static func exceeds(_ text: String) -> Bool {
        MarkdownDocumentParser.exceedsContainerDepth(Array(text.utf8))
    }

    @Test func manyShallowLinesDoNotHitTheDepthCap() {
        let body = String(repeating: "> - quoted item\n", count: 50_000)
        #expect(!Self.exceeds(body))
    }

    @Test(arguments: ["> ", ">", "- ", "1. ", "2) ", ">\t", "+ ", "* ", "10. ", "10) ", "-\t", " \t> "])
    func everyMarkerFormCountsTowardTheLimit(_ unit: String) {
        let limit = MarkdownDocumentParser.maxContainerDepth
        #expect(!Self.exceeds(String(repeating: unit, count: limit) + "x"))
        #expect(Self.exceeds(String(repeating: unit, count: limit + 1) + "x"))
    }

    @Test func leadingByteOrderMarkDoesNotHideTheFirstLine() {
        let limit = MarkdownDocumentParser.maxContainerDepth
        #expect(Self.exceeds("\u{FEFF}" + String(repeating: "> ", count: limit + 1)))
        #expect(!Self.exceeds("\u{FEFF}" + String(repeating: "> ", count: limit)))
    }

    @Test func markersAreCountedPerLine() {
        let limit = MarkdownDocumentParser.maxContainerDepth
        let line = String(repeating: "> ", count: limit) + "x\n"
        #expect(!Self.exceeds(line + line))
    }

    @Test func markerWithoutFollowingBlankIsContent() {
        let limit = MarkdownDocumentParser.maxContainerDepth
        #expect(!Self.exceeds(String(repeating: "-", count: limit + 1)))
    }

    @Test(arguments: ["", "\u{FEFF}", "-", "-\n", "1.", "10.", "x"])
    func inputWithoutACompleteMarkerNeverExceeds(_ text: String) {
        #expect(!Self.exceeds(text))
    }

    @Test func mixedMarkersOnOneLineAreCountedTogether() {
        let limit = MarkdownDocumentParser.maxContainerDepth
        let line = String(repeating: "> - 1. ", count: limit / 3 + 1)
        #expect(Self.exceeds(line + "x"))
    }

    @Test func crlfLineEndingsRestartTheCount() {
        let limit = MarkdownDocumentParser.maxContainerDepth
        let line = String(repeating: "> ", count: limit) + "x\r\n"
        #expect(!Self.exceeds(line + line))
    }

    @Test func indentationBeforeMarkersDoesNotRestartTheCount() {
        let limit = MarkdownDocumentParser.maxContainerDepth
        let body = String(repeating: "> ", count: limit) + "  \t> x"
        #expect(Self.exceeds(body))
    }
}
