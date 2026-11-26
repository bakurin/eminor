import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorTextView: NSTextView {
    // Returns the styling that matches the current text; called only for a click that could act
    var stylingForClick: (@MainActor () -> MarkdownStyling?)?
    var openLink: (@MainActor (LinkSpan) -> Void)?

    override func mouseDown(with event: NSEvent) {
        let click = ClickEvent(clickCount: event.clickCount, modifiers: Set(event.modifierFlags))
        let point = convert(event.locationInWindow, from: nil)
        guard !hasMarkedText(), EditorClick.canAct(click), let index = characterIndex(at: point),
            click.modifiers == [.command] || EditorClick.mayContainCheckbox(line: line(containing: index)),
            let styling = stylingForClick?()
        else {
            super.mouseDown(with: event)
            return
        }
        let action = EditorClick.mouseDown(
            click,
            checkbox: styling.checkbox(at: index),
            link: styling.link(at: index)
        )
        switch action {
        case .openLink(let link):
            window?.makeFirstResponder(self)
            openLink?(link)
        case .trackCheckbox(let checkbox):
            window?.makeFirstResponder(self)
            track(checkbox, from: event, styling: styling)
        case .passThrough:
            super.mouseDown(with: event)
        }
    }

    private func line(containing index: Int) -> String {
        let text = string as NSString
        return text.substring(with: text.lineRange(for: NSRange(location: index, length: 0)))
    }

    // NSTextView.mouseDown runs its own loop until the button is released, so a checkbox click is decided here
    // and only a drag hands the event over
    private func track(_ checkbox: TaskCheckbox, from event: NSEvent, styling: MarkdownStyling) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }
        // A reload that replaces the text during the click invalidates the checkbox that was hit
        let textAtMouseDown = string
        switch waitForRelease(in: window, from: convert(event.locationInWindow, from: nil)) {
        case .drag:
            super.mouseDown(with: event)
        case nil:
            break
        case .release(let point):
            let released = characterIndex(at: point).flatMap { styling.checkbox(at: $0) }
            if string == textAtMouseDown, EditorClick.mouseUp(tracking: checkbox, checkbox: released) {
                toggle(checkbox)
            }
        }
    }

    private enum Tracked {
        case drag
        case release(NSPoint)
    }

    // A drag beyond the click tolerance stays in the queue for the text view's own handling
    private func waitForRelease(in window: NSWindow, from start: NSPoint) -> Tracked? {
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

    private func toggle(_ checkbox: TaskCheckbox) {
        guard let edit = checkbox.toggle(in: string), let storage = textContentStorage?.textStorage else {
            return
        }
        breakUndoCoalescing()
        if shouldChangeText(in: edit.range, replacementString: edit.replacement) {
            storage.replaceCharacters(in: edit.range, with: edit.replacement)
            didChangeText()
            undoManager?.setActionName(String(localized: "Toggle Checkbox"))
        }
        breakUndoCoalescing()
    }

    // The nearest insertion point `i` is on either side of the character under the pointer, so both neighbours
    // are checked against their own frames
    private func characterIndex(at point: NSPoint) -> Int? {
        let candidates = EditorClick.hitCandidates(
            insertion: characterIndexForInsertion(at: point),
            textLength: (string as NSString).length
        )
        return candidates.first { frame(ofCharacterAt: $0)?.contains(point) == true }
    }

    private func frame(ofCharacterAt index: Int) -> NSRect? {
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
}
