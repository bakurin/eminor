import AppKit

// Wraps the offscreen PDF rendering for printing and hands AppKit the page rectangles chosen by PrintPagination; AppKit's
// own pagination breaks only between lines, and a table is a single line
@MainActor
final class PaginatedPrintView: NSView {
    private let pages: [Range<CGFloat>]

    override var isFlipped: Bool { true }

    init(content: NSView, pages: [Range<CGFloat>]) {
        self.pages = pages
        super.init(frame: content.frame)
        content.frame.origin = .zero
        addSubview(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PaginatedPrintView is created in code only")
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: pages.count)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        guard pages.indices.contains(page - 1) else {
            return .zero
        }
        let rows = pages[page - 1]
        return NSRect(x: 0, y: rows.lowerBound, width: bounds.width, height: rows.upperBound - rows.lowerBound)
    }
}
