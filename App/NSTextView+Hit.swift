import AppKit
import EMinorAppCore

// Pointer and reading-position helpers shared by the editor and the PDF rendering, both TextKit 2 views
extension NSTextView {
    enum TrackedMouse {
        case drag
        case release(NSPoint)
    }

    // The nearest insertion point `i` is on either side of the character under the pointer, so both neighbours
    // are checked against their own frames
    func characterIndex(at point: NSPoint) -> Int? {
        let candidates = EditorClick.hitCandidates(
            insertion: characterIndexForInsertion(at: point),
            textLength: (string as NSString).length
        )
        return candidates.first { frame(ofCharacterAt: $0)?.contains(point) == true }
    }

    // The mouse location in the view's coordinates, or nil when another view (the switcher, note info, a scroller,
    // a table cell) is the one under the pointer
    func pointerLocation() -> NSPoint? {
        guard let window, let contentView = window.contentView else {
            return nil
        }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.contains(point),
            let hit = contentView.hitTest(contentView.superview.map { convert(point, to: $0) } ?? point),
            isOwnHit(hit)
        else {
            return nil
        }
        return point
    }

    // Subviews of this text view count, except another text view such as a table cell, which sets its own cursor
    private func isOwnHit(_ hit: NSView) -> Bool {
        var view: NSView? = hit
        while let current = view {
            if current === self {
                return true
            }
            if current is NSTextView {
                return false
            }
            view = current.superview
        }
        return false
    }

    // The pointer must follow the mouse and the modifier keys whenever the panel is key
    func makePointerTrackingArea() -> NSTrackingArea {
        NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
    }

    func setPointer(_ pointer: EditorPointer) {
        switch pointer {
        case .hand: NSCursor.pointingHand.set()
        case .text: NSCursor.iBeam.set()
        }
    }

    func frame(ofCharacterAt index: Int) -> NSRect? {
        guard let textLayout = textLayoutManager, let contentStorage = textContentStorage,
            let start = contentStorage.location(contentStorage.documentRange.location, offsetBy: index),
            let end = contentStorage.location(start, offsetBy: 1),
            let range = NSTextRange(location: start, end: end)
        else {
            return nil
        }
        var result: NSRect?
        textLayout.enumerateTextSegments(in: range, type: .standard, options: []) { _, segmentFrame, _, _ in
            result = segmentFrame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            return false
        }
        return result
    }

    // A drag beyond the click tolerance stays in the queue for the text view's own handling
    func waitForRelease(in window: NSWindow, from start: NSPoint) -> TrackedMouse? {
        let mask: NSEvent.EventTypeMask = [.leftMouseUp, .leftMouseDragged]
        while let next = window.nextEvent(matching: mask, until: .distantFuture, inMode: .eventTracking, dequeue: false)
        {
            let point = convert(next.locationInWindow, from: nil)
            if next.type == .leftMouseDragged,
                !EditorClick.isJitter(dx: point.x - start.x, dy: point.y - start.y)
            {
                return .drag
            }
            _ = window.nextEvent(matching: mask, until: .distantFuture, inMode: .eventTracking, dequeue: true)
            if next.type == .leftMouseUp {
                return .release(point)
            }
        }
        return nil
    }

    // The UTF-16 offset where the layout fragment at the top of the visible area starts
    func topCharacterOffset() -> Int? {
        guard let textLayout = textLayoutManager, let contentStorage = textContentStorage else {
            return nil
        }
        let point = CGPoint(x: 0, y: max(0, visibleRect.minY - textContainerOrigin.y))
        guard let fragment = textLayout.textLayoutFragment(for: point) else {
            return nil
        }
        return contentStorage.offset(
            from: contentStorage.documentRange.location,
            to: fragment.rangeInElement.location
        )
    }

    // Whether two offsets are drawn on the same line, which a wrapped source line is not
    func isOnSameLine(_ first: Int, _ second: Int) -> Bool {
        guard let firstLine = lineFragment(at: first), let secondLine = lineFragment(at: second) else {
            return false
        }
        return firstLine === secondLine
    }

    private func lineFragment(at offset: Int) -> NSTextLineFragment? {
        guard let textLayout = textLayoutManager, let contentStorage = textContentStorage,
            let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: offset),
            let fragment = textLayout.textLayoutFragment(for: location)
        else {
            return nil
        }
        let local = contentStorage.offset(from: fragment.rangeInElement.location, to: location)
        let lines = fragment.textLineFragments
        return lines.first { NSLocationInRange(local, $0.characterRange) } ?? lines.last
    }

    func scroll(toCharacterOffset offset: Int) {
        guard let textLayout = textLayoutManager, let contentStorage = textContentStorage,
            let location = contentStorage.location(contentStorage.documentRange.location, offsetBy: offset),
            let fragment = textLayout.textLayoutFragment(for: location), let clip = enclosingScrollView?.contentView
        else {
            return
        }
        let y = fragment.layoutFragmentFrame.minY + textContainerOrigin.y - textContainerInset.height
        let maximum = max(0, frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(0, y), maximum)))
        enclosingScrollView?.reflectScrolledClipView(clip)
    }
}
