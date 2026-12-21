import AppKit
import EMinorAppCore

// Keeps the line the user looks at in place when a reveal from the cursor or the mouse changes the height of a table
// or a code block. It reads the heights of the changed blocks only, never the positions of lines below them, and only
// from a layout that no edit has left unvalidated
@MainActor
final class VisualScrollKeeper: NSObject {
    // The grid row a cursor came from: the table's first character and the row's top in the grid
    struct GridRow {
        let tableOffset: Int
        let top: CGFloat
    }

    // What was measured before the redraw
    struct Measurement {
        fileprivate let cause: ScrollCorrection.Cause
        fileprivate let anchorOffset: Int
        fileprivate let anchorTop: CGFloat?
        fileprivate let gridRow: GridRow?
        fileprivate let blocks: [NSRange]
        fileprivate let blockTops: [CGFloat?]
        fileprivate let blockHeights: [CGFloat]
    }

    private let textView: NSTextView
    private let scrollView: NSScrollView?
    private let contentStorage: NSTextContentStorage
    private var appliedTopRoom: CGFloat = 0
    private var appliedBottomRoom: CGFloat = 0
    private var topRoom: CGFloat = 0
    private var bottomRoom: CGFloat = 0
    private var isApplying = false

    init?(textView: NSTextView) {
        guard let contentStorage = textView.textContentStorage else {
            return nil
        }
        self.textView = textView
        self.contentStorage = contentStorage
        scrollView = textView.enclosingScrollView
        super.init()
        if let clip = scrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(scrolled),
                name: NSView.boundsDidChangeNotification,
                object: clip
            )
        }
    }

    // Edge room belongs to the note on screen
    func reset() {
        guard topRoom != 0 || bottomRoom != 0 else {
            return
        }
        topRoom = 0
        bottomRoom = 0
        applyInsets()
    }

    // Measures the blocks that are about to change and the line to keep. `nil` when nothing needs correcting
    func measure(
        cause: ScrollCorrection.Cause,
        blocks: [NSRange],
        selection: NSRange,
        gridRow: GridRow?
    ) -> Measurement? {
        guard cause != .edit, !blocks.isEmpty, scrollView != nil, let anchor = anchor(for: selection, gridRow: gridRow)
        else {
            return nil
        }
        let frames = blocks.map { extent(of: $0) }
        return Measurement(
            cause: cause,
            anchorOffset: anchor.offset,
            anchorTop: anchor.top,
            gridRow: gridRow,
            blocks: blocks,
            blockTops: frames.map { $0?.minY },
            blockHeights: frames.map { $0.map { $0.maxY - $0.minY } ?? 0 }
        )
    }

    // Reads the same blocks after the redraw and scrolls so the line stays where it was on screen
    func correct(_ measurement: Measurement) {
        guard let scrollView else {
            return
        }
        let anchorTopAfter = top(ofParagraphAt: measurement.anchorOffset)
        var changes: [ScrollCorrection.Block] = []
        for (index, range) in measurement.blocks.enumerated() {
            let after = extent(of: range)
            let heightAfter = after.map { $0.maxY - $0.minY } ?? 0
            let relation = relation(of: range, to: measurement.anchorOffset)
            switch relation {
            case .above:
                changes.append(.aboveAnchor(heightBefore: measurement.blockHeights[index], heightAfter: heightAfter))
            case .containing:
                let before =
                    (measurement.gridRow?.top ?? offsetInBlock(measurement.anchorTop, measurement.blockTops[index]))
                let blockTop = after?.minY
                changes.append(
                    .containingAnchor(anchorTopBefore: before, anchorTopAfter: offsetInBlock(anchorTopAfter, blockTop))
                )
            case .below:
                changes.append(.belowAnchor)
            }
        }
        let clip = scrollView.contentView
        let geometry = ScrollCorrection.Geometry(
            offset: clip.bounds.origin.y + baseTopInset,
            contentHeight: textView.frame.height,
            visibleHeight: clip.bounds.height - baseTopInset - baseBottomInset,
            topRoom: topRoom,
            bottomRoom: bottomRoom
        )
        let result = ScrollCorrection.correction(cause: measurement.cause, blocks: changes, geometry: geometry)
        isApplying = true
        defer { isApplying = false }
        topRoom = result.topRoom
        bottomRoom = result.bottomRoom
        applyInsets()
        guard result.scrollDelta != 0 else {
            return
        }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: clip.bounds.origin.y + result.scrollDelta))
        scrollView.reflectScrolledClipView(clip)
    }

    // MARK: Private helpers

    // The system manages these insets and may change them on a resize, so only the room applied here is taken off
    private var baseTopInset: CGFloat {
        (scrollView?.contentInsets.top ?? 0) - appliedTopRoom
    }

    private var baseBottomInset: CGFloat {
        (scrollView?.contentInsets.bottom ?? 0) - appliedBottomRoom
    }

    private enum Relation {
        case above
        case containing
        case below
    }

    private func relation(of block: NSRange, to anchorOffset: Int) -> Relation {
        if NSMaxRange(block) <= anchorOffset {
            return .above
        }
        return block.location <= anchorOffset ? .containing : .below
    }

    private func offsetInBlock(_ anchorTop: CGFloat?, _ blockTop: CGFloat?) -> CGFloat {
        guard let anchorTop, let blockTop else {
            return 0
        }
        return max(0, anchorTop - blockTop)
    }

    // The cursor's line when it is on screen, a grid row the cursor came from, otherwise the first visible line
    private func anchor(for selection: NSRange, gridRow: GridRow?) -> (offset: Int, top: CGFloat?)? {
        let visible = textView.visibleRect
        let origin = textView.textContainerOrigin
        let cursorOffset = selection.location
        let cursorTop = top(ofParagraphAt: cursorOffset)
        let cursorIsVisible =
            cursorTop.map { $0 + origin.y >= visible.minY && $0 + origin.y <= visible.maxY } ?? false
        if gridRow != nil || cursorIsVisible {
            return (cursorOffset, cursorTop)
        }
        guard let first = textView.topCharacterOffset() else {
            return nil
        }
        return (first, top(ofParagraphAt: first))
    }

    private func location(at offset: Int) -> NSTextLocation? {
        contentStorage.location(contentStorage.documentRange.location, offsetBy: offset)
    }

    private func top(ofParagraphAt offset: Int) -> CGFloat? {
        guard let layout = textView.textLayoutManager, let location = location(at: offset) else {
            return nil
        }
        return layout.textLayoutFragment(for: location)?.layoutFragmentFrame.minY
    }

    // The vertical extent of the fragments laid out for a range; `nil` when none is, as for left-out lines only
    private func extent(of range: NSRange) -> (minY: CGFloat, maxY: CGFloat)? {
        guard let layout = textView.textLayoutManager, let start = location(at: range.location),
            let end = location(at: NSMaxRange(range))
        else {
            return nil
        }
        var result: (minY: CGFloat, maxY: CGFloat)?
        layout.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            guard fragment.rangeInElement.location.compare(end) == .orderedAscending else {
                return false
            }
            let frame = fragment.layoutFragmentFrame
            result = (min(result?.minY ?? frame.minY, frame.minY), max(result?.maxY ?? frame.maxY, frame.maxY))
            return true
        }
        return result
    }

    // Edge room the view has scrolled away from is given back, so a band shows only while the view is in it
    @objc private func scrolled() {
        guard !isApplying, let scrollView, topRoom != 0 || bottomRoom != 0 else {
            return
        }
        let clip = scrollView.contentView
        let offset = clip.bounds.origin.y + baseTopInset
        let geometry = ScrollCorrection.Geometry(
            offset: offset,
            contentHeight: textView.frame.height,
            visibleHeight: clip.bounds.height - baseTopInset - baseBottomInset,
            topRoom: topRoom,
            bottomRoom: bottomRoom
        )
        let kept = ScrollCorrection.roomKept(atOffset: offset, geometry: geometry)
        guard kept.top != topRoom || kept.bottom != bottomRoom else {
            return
        }
        isApplying = true
        defer { isApplying = false }
        topRoom = kept.top
        bottomRoom = kept.bottom
        applyInsets()
        if clip.bounds.origin.y != offset - baseTopInset {
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: offset - baseTopInset))
            scrollView.reflectScrolledClipView(clip)
        }
    }

    private func applyInsets() {
        guard let scrollView else {
            return
        }
        let insets = NSEdgeInsets(
            top: baseTopInset + topRoom,
            left: scrollView.contentInsets.left,
            bottom: baseBottomInset + bottomRoom,
            right: scrollView.contentInsets.right
        )
        appliedTopRoom = topRoom
        appliedBottomRoom = bottomRoom
        scrollView.contentInsets = insets
    }
}
