import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class EditorTextView: NSTextView {
    // Returns the styling that matches the current text; called only for a click that could act
    var stylingForClick: (@MainActor () -> MarkdownStyling?)?
    // Returns the styling only when it matches the current text; hovering never restyles
    var stylingForPointer: (@MainActor () -> MarkdownStyling?)?
    var openLink: (@MainActor (LinkSpan) -> Void)?
    private var pointerTrackingArea: NSTrackingArea?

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
        case .trackLink, .passThrough:
            super.mouseDown(with: event)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTrackingArea {
            removeTrackingArea(pointerTrackingArea)
        }
        let area = makePointerTrackingArea()
        addTrackingArea(area)
        pointerTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updatePointer()
    }

    override func cursorUpdate(with event: NSEvent) {
        super.cursorUpdate(with: event)
        updatePointer()
    }

    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updatePointer()
    }

    func updatePointer() {
        guard let point = pointerLocation() else {
            return
        }
        let hit =
            hasMarkedText()
            ? nil
            : characterIndex(at: point).flatMap { index in
                stylingForPointer?().map { (checkbox: $0.checkbox(at: index), link: $0.link(at: index)) }
            }
        setPointer(
            EditorPointer.at(modifiers: Set(NSEvent.modifierFlags), checkbox: hit?.checkbox, link: hit?.link)
        )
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

    private func toggle(_ checkbox: TaskCheckbox) {
        guard let edit = checkbox.toggle(in: string) else {
            return
        }
        apply(edit)
    }

    // One undo step with its own name; the preview's checkbox clicks arrive here too
    func apply(_ edit: TextEdit) {
        guard let storage = textContentStorage?.textStorage else {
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
}
