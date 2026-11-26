import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorTextView: NSTextView {
    // Returns the styling that matches the current text; called only for a click that could act
    var stylingForClick: (@MainActor () -> MarkdownStyling?)?
    var openLink: (@MainActor (LinkSpan) -> Void)?

    private static let jitterTolerance: CGFloat = 3

    override func mouseDown(with event: NSEvent) {
        let click = ClickEvent(clickCount: event.clickCount, modifiers: Self.modifiers(of: event))
        guard !hasMarkedText(), Self.couldAct(click), let styling = stylingForClick?() else {
            super.mouseDown(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let index = characterIndex(at: point)
        let action = EditorClick.mouseDown(
            click,
            checkbox: index.flatMap { styling.checkbox(at: $0) },
            link: index.flatMap { styling.link(at: $0) }
        )
        switch action {
        case .openLink(let link):
            openLink?(link)
        case .trackCheckbox(let checkbox):
            track(checkbox, from: event, styling: styling)
        case .passThrough:
            super.mouseDown(with: event)
        }
    }

    private static func modifiers(of event: NSEvent) -> Set<Shortcut.Modifier> {
        var result: Set<Shortcut.Modifier> = []
        let flags = event.modifierFlags
        if flags.contains(.control) {
            result.insert(.control)
        }
        if flags.contains(.option) {
            result.insert(.option)
        }
        if flags.contains(.shift) {
            result.insert(.shift)
        }
        if flags.contains(.command) {
            result.insert(.command)
        }
        return result
    }

    private static func couldAct(_ click: ClickEvent) -> Bool {
        (click.clickCount == 1 && click.modifiers.isEmpty) || click.modifiers == [.command]
    }

    // NSTextView.mouseDown runs its own loop until the button is released, so a checkbox click is decided here
    // and only a drag hands the event over
    private func track(_ checkbox: TaskCheckbox, from event: NSEvent, styling: MarkdownStyling) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }
        let start = convert(event.locationInWindow, from: nil)
        let mask: NSEvent.EventTypeMask = [.leftMouseUp, .leftMouseDragged]
        while let next = window.nextEvent(matching: mask, until: .distantFuture, inMode: .eventTracking, dequeue: false)
        {
            let point = convert(next.locationInWindow, from: nil)
            if next.type == .leftMouseDragged {
                guard hypot(point.x - start.x, point.y - start.y) <= Self.jitterTolerance else {
                    super.mouseDown(with: event)
                    return
                }
                _ = window.nextEvent(matching: mask, until: .distantFuture, inMode: .eventTracking, dequeue: true)
                continue
            }
            _ = window.nextEvent(matching: mask, until: .distantFuture, inMode: .eventTracking, dequeue: true)
            let released = characterIndex(at: point).flatMap { styling.checkbox(at: $0) }
            if EditorClick.mouseUp(tracking: checkbox, checkbox: released) {
                toggle(checkbox)
            }
            return
        }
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
        let insertion = characterIndexForInsertion(at: point)
        let length = (string as NSString).length
        return [insertion, insertion - 1].first { candidate in
            candidate >= 0 && candidate < length && frame(ofCharacterAt: candidate)?.contains(point) == true
        }
    }

    private func frame(ofCharacterAt index: Int) -> NSRect? {
        guard let layoutManager = textLayoutManager, let contentStorage = textContentStorage,
            let start = contentStorage.location(contentStorage.documentRange.location, offsetBy: index),
            let end = contentStorage.location(start, offsetBy: 1),
            let range = NSTextRange(location: start, end: end)
        else {
            return nil
        }
        var result: NSRect?
        layoutManager.enumerateTextSegments(in: range, type: .standard, options: []) { _, frame, _, _ in
            result = frame.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            return false
        }
        return result
    }
}
