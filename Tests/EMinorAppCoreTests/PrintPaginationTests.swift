#if os(macOS)
    import CoreGraphics
    import Testing

    @testable import EMinorAppCore

    struct PrintPaginationTests {
        @Test
        func shortContentIsOnePage() {
            let pages = PrintPagination.pageRanges(breaks: [10, 20], contentHeight: 20, pageHeight: 25)
            #expect(pages == [0..<20])
        }

        @Test
        func pagesEndAtTheLastBreakThatFits() {
            let breaks = stride(from: CGFloat(10), through: 100, by: 10).map { $0 }
            let pages = PrintPagination.pageRanges(breaks: breaks, contentHeight: 100, pageHeight: 25)
            #expect(pages == [0..<20, 20..<40, 40..<60, 60..<80, 80..<100])
        }

        @Test
        func blockTallerThanPageIsCutAtPageHeight() {
            let pages = PrintPagination.pageRanges(breaks: [], contentHeight: 60, pageHeight: 25)
            #expect(pages == [0..<25, 25..<50, 50..<60])
        }

        @Test
        func unsortedAndDuplicateBreaksBehaveAsSortedUnique() {
            let pages = PrintPagination.pageRanges(breaks: [20, 10, 20, 10], contentHeight: 40, pageHeight: 25)
            #expect(pages == [0..<20, 20..<40])
        }

        @Test
        func breakExactlyAtPageEndIsUsed() {
            let pages = PrintPagination.pageRanges(breaks: [10, 25], contentHeight: 40, pageHeight: 25)
            #expect(pages == [0..<25, 25..<40])
        }

        @Test(arguments: [CGFloat(0), -5])
        func emptyContentHasNoPages(contentHeight: CGFloat) {
            #expect(PrintPagination.pageRanges(breaks: [5], contentHeight: contentHeight, pageHeight: 25).isEmpty)
        }

        @Test(arguments: [CGFloat(0), -25, .nan, .infinity])
        func unusablePageHeightHasNoPages(pageHeight: CGFloat) {
            #expect(PrintPagination.pageRanges(breaks: [5], contentHeight: 40, pageHeight: pageHeight).isEmpty)
        }

        @Test(arguments: [CGFloat.nan, .infinity])
        func nonFiniteContentHeightHasNoPages(contentHeight: CGFloat) {
            #expect(PrintPagination.pageRanges(breaks: [5], contentHeight: contentHeight, pageHeight: 25).isEmpty)
        }

        @Test
        func nonFiniteNegativeAndOutOfRangeBreaksAreIgnored() {
            let breaks: [CGFloat] = [.nan, .infinity, -.infinity, -10, 0, 500]
            let pages = PrintPagination.pageRanges(breaks: breaks, contentHeight: 60, pageHeight: 25)
            #expect(pages == [0..<25, 25..<50, 50..<60])
        }

        @Test
        func contentHeightThatIsAMultipleOfThePageHeightHasNoEmptyLastPage() {
            let pages = PrintPagination.pageRanges(breaks: [], contentHeight: 75, pageHeight: 25)
            #expect(pages == [0..<25, 25..<50, 50..<75])
        }

        @Test
        func fractionalHeightsCoverTheContent() {
            let pages = PrintPagination.pageRanges(breaks: [10.5, 24.75], contentHeight: 60.25, pageHeight: 25.5)
            #expect(pages.first?.lowerBound == 0)
            #expect(pages.last?.upperBound == 60.25)
            #expect(pages.allSatisfy { !$0.isEmpty && $0.upperBound - $0.lowerBound <= 25.5 })
        }

        @Test
        func pagesCoverTheContentWithoutGapsOrOverlaps() {
            let pages = PrintPagination.pageRanges(breaks: [7, 31, 33, 90], contentHeight: 100, pageHeight: 25)
            #expect(pages.first?.lowerBound == 0)
            #expect(pages.last?.upperBound == 100)
            for (previous, next) in zip(pages, pages.dropFirst()) {
                #expect(previous.upperBound == next.lowerBound)
            }
            #expect(pages.allSatisfy { $0.upperBound - $0.lowerBound <= 25 && !$0.isEmpty })
        }
    }
#endif
