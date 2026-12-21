import AppKit
import EMinorCore

// A table drawn as a grid of small read-only text views, so cells wrap, select, show link cursors and are exposed to
// accessibility without custom drawing of text
@MainActor
final class PreviewTableView: NSView, NSTextViewDelegate {
    private static let horizontalPadding: CGFloat = 10
    private static let verticalPadding: CGFloat = 5
    private static let headerRuleWidth: CGFloat = 1.5
    private static let rowRuleWidth: CGFloat = 0.5
    // Wide enough that measuring a cell never wraps it
    private static let unboundedMeasureSize: CGFloat = 10_000

    private final class CellView: NSTextView {
        var links: [LinkSpan] = []
    }

    // Where a point falls in the grid: the nearest cell, the nearest insertion point in its displayed text, and the
    // link right under the point
    struct CellHit {
        let row: Int
        // Where the row starts, from the top of the grid
        let rowTop: CGFloat
        let column: Int
        let displayedOffset: Int
        let link: LinkSpan?
    }

    private let content: PreviewTableContent
    private let isMouseTransparent: Bool
    private var rowViews: [NSView] = []
    private var cellViews: [[CellView]] = []
    private var rowFrames: [CGRect] = []

    override var isFlipped: Bool { true }

    // A grid that is mouse transparent leaves every click to the view it is drawn in, links included, so its cells set
    // no pointer of their own
    init(content: PreviewTableContent, isMouseTransparent: Bool = false) {
        self.content = content
        self.isMouseTransparent = isMouseTransparent
        super.init(frame: .zero)
        setAccessibilityRole(.table)
        for (rowIndex, row) in content.rows.enumerated() {
            let rowView = NSView()
            rowView.setAccessibilityRole(.row)
            rowView.setAccessibilityLabel(
                rowIndex == 0 ? String(localized: "Header row") : String(localized: "Row \(rowIndex)")
            )
            var cells: [CellView] = []
            for (column, cell) in row.enumerated() {
                let view = makeCell(cell)
                view.setAccessibilityRowIndexRange(NSRange(location: rowIndex, length: 1))
                view.setAccessibilityColumnIndexRange(NSRange(location: column, length: 1))
                rowView.addSubview(view)
                cells.append(view)
            }
            rowView.setAccessibilityChildren(cells)
            rowView.setAccessibilityIndex(rowIndex)
            addSubview(rowView)
            rowViews.append(rowView)
            cellViews.append(cells)
        }
        setAccessibilityChildren(rowViews)
        setAccessibilityRows(rowViews)
        setAccessibilityColumnCount(content.alignments.count)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PreviewTableView is created in code only")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        isMouseTransparent ? nil : super.hitTest(point)
    }

    // The cell nearest to a point in the grid's own coordinates; nil until the grid has been laid out
    func cellHit(at point: CGPoint) -> CellHit? {
        guard !rowFrames.isEmpty else {
            return nil
        }
        let row = rowFrames.firstIndex { point.y < $0.maxY } ?? rowFrames.count - 1
        let cells = cellViews[row]
        let column = cells.firstIndex { point.x < $0.frame.maxX + Self.horizontalPadding } ?? cells.count - 1
        guard cells.indices.contains(column) else {
            return nil
        }
        let cell = cells[column]
        let cellPoint = cell.convert(point, from: self)
        let length = (cell.string as NSString).length
        let displayedOffset = min(max(cell.characterIndexForInsertion(at: cellPoint), 0), length)
        let link = cell.characterIndex(at: cellPoint).flatMap { index in
            cell.links.first { NSLocationInRange(index, $0.range) }
        }
        return CellHit(
            row: row,
            rowTop: rowFrames[row].minY,
            column: column,
            displayedOffset: displayedOffset,
            link: link
        )
    }

    // The cell text and the rules are drawn in dynamic colours that a cached grid out of the window does not resolve
    // again by itself
    func appearanceDidChange() {
        needsDisplay = true
        for row in cellViews {
            for cell in row {
                cell.needsDisplay = true
            }
        }
    }

    func height(fitting width: CGFloat) -> CGFloat {
        layoutMetrics(width: width).rows.reduce(0, +)
    }

    // Where each row ends, so a printed page can break between rows
    var rowBottoms: [CGFloat] {
        var bottom: CGFloat = 0
        return layoutMetrics(width: bounds.width).rows.map { rowHeight in
            bottom += rowHeight
            return bottom
        }
    }

    override func layout() {
        super.layout()
        let metrics = layoutMetrics(width: bounds.width)
        var originY: CGFloat = 0
        rowFrames = []
        for (rowIndex, rowHeight) in metrics.rows.enumerated() {
            let rowFrame = CGRect(x: 0, y: originY, width: bounds.width, height: rowHeight)
            rowViews[rowIndex].frame = rowFrame
            rowFrames.append(rowFrame)
            var originX: CGFloat = 0
            for (column, cell) in cellViews[rowIndex].enumerated() {
                let columnWidth = metrics.columns[column]
                cell.frame = CGRect(
                    x: originX + Self.horizontalPadding,
                    y: Self.verticalPadding,
                    width: max(columnWidth - 2 * Self.horizontalPadding, 1),
                    height: max(rowHeight - 2 * Self.verticalPadding, 1)
                )
                originX += columnWidth
            }
            originY += rowHeight
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setStroke()
        for (index, frame) in rowFrames.enumerated() {
            let path = NSBezierPath()
            path.lineWidth = index == 0 ? Self.headerRuleWidth : Self.rowRuleWidth
            path.move(to: CGPoint(x: frame.minX, y: frame.maxY))
            path.line(to: CGPoint(x: frame.maxX, y: frame.maxY))
            path.stroke()
        }
    }

    // MARK: NSTextViewDelegate

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let cell = textView as? CellView,
            let span = cell.links.first(where: { NSLocationInRange(charIndex, $0.range) })
        else {
            return true
        }
        content.onLink(span)
        return true
    }

    // MARK: Private helpers

    private func makeCell(_ cell: PreviewTableContent.Cell) -> CellView {
        let view = CellView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.linkTextAttributes =
            isMouseTransparent ? PreviewTheme.linkTextAttributes : PreviewTheme.tableLinkTextAttributes
        view.links = cell.links
        view.delegate = self
        view.textStorage?.setAttributedString(cell.text)
        view.setAccessibilityRole(.cell)
        return view
    }

    private func layoutMetrics(width: CGFloat) -> (columns: [CGFloat], rows: [CGFloat]) {
        let padding = 2 * Self.horizontalPadding
        let natural = content.alignments.indices.map { column in
            let widest = content.rows.map { row in
                ceil(
                    row[column].text.boundingRect(
                        with: CGSize(width: Self.unboundedMeasureSize, height: Self.unboundedMeasureSize),
                        options: []
                    ).width
                )
            }.max()
            return (widest ?? 0) + padding
        }
        let columns = Self.fit(natural: natural, into: width)
        let rows = content.rows.map { row in
            let tallest = row.indices.map { column in
                ceil(
                    row[column].text.boundingRect(
                        with: CGSize(width: max(columns[column] - padding, 1), height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading]
                    ).height
                )
            }.max()
            return (tallest ?? 0) + 2 * Self.verticalPadding
        }
        return (columns, rows)
    }

    // Columns keep their natural width when everything fits; otherwise the narrow ones keep theirs and the wide ones
    // share what is left
    private static func fit(natural: [CGFloat], into available: CGFloat) -> [CGFloat] {
        if natural.reduce(0, +) <= available {
            return natural
        }
        var result = natural
        var remaining = available
        var open = Array(natural.indices)
        while !open.isEmpty {
            let share = remaining / CGFloat(open.count)
            let fitting = open.filter { natural[$0] <= share }
            if fitting.isEmpty {
                for index in open {
                    result[index] = share
                }
                break
            }
            for index in fitting {
                remaining -= natural[index]
            }
            open.removeAll { fitting.contains($0) }
        }
        return result
    }
}
