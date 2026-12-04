import AppKit
import EMinorAppCore
import EMinorCore

// A read-only TextKit 2 view of a PreviewDocument
@MainActor
final class PreviewTextView: NSTextView, NSTextViewDelegate {
    private let fragmentDelegate = PreviewLayoutManagerDelegate()
    private(set) var document: PreviewDocument?
    // The editor text generation the document was rendered from
    private(set) var documentGeneration = 0
    private var isInsideMouseDown = false
    private var pointerTrackingArea: NSTrackingArea?
    var openLink: (@MainActor (LinkSpan) -> Void)?
    // Called with the checkbox and the generation of the document that was clicked
    var toggleCheckbox: (@MainActor (TaskCheckbox, Int) -> Void)?
    // The note's undo history lives in the editor, so undo and redo reach it while the preview has focus
    var sharedUndoManager: UndoManager?
    var requestHide: (@MainActor () -> Void)?
    var theme: PreviewTheme? {
        didSet { rebuild() }
    }

    static func make(theme: PreviewTheme) -> PreviewTextView {
        let view = PreviewTextView(usingTextLayoutManager: true)
        view.theme = theme
        view.configure()
        return view
    }

    func show(_ document: PreviewDocument, generation: Int) {
        self.document = document
        documentGeneration = generation
        rebuild()
    }

    override var undoManager: UndoManager? {
        sharedUndoManager
    }

    // The source offset of the block at the top of the view
    var topSourceOffset: Int? {
        guard let document, let offset = topCharacterOffset() else {
            return nil
        }
        return PreviewPosition.sourceOffset(forDisplayOffset: offset, in: document)
    }

    func scroll(toSourceOffset sourceOffset: Int) {
        guard let document else {
            return
        }
        scroll(toCharacterOffset: PreviewPosition.displayOffset(forSourceOffset: sourceOffset, in: document))
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let click = ClickEvent(clickCount: event.clickCount, modifiers: Set(event.modifierFlags))
        let point = convert(event.locationInWindow, from: nil)
        guard EditorClick.canAct(click), let document, let index = characterIndex(at: point) else {
            passToTextView(event)
            return
        }
        let hit = PreviewHit.at(displayOffset: index, in: document)
        switch EditorClick.mouseDown(click, checkbox: hit.checkbox, link: hit.link, opensLinksOnPlainClick: true) {
        case .openLink(let link):
            window?.makeFirstResponder(self)
            openLink?(link)
        case .trackCheckbox(let checkbox):
            window?.makeFirstResponder(self)
            track(from: event) { released in
                if EditorClick.mouseUp(tracking: checkbox, checkbox: released.checkbox) {
                    self.toggleCheckbox?(checkbox, self.documentGeneration)
                }
            }
        case .trackLink(let link):
            window?.makeFirstResponder(self)
            track(from: event) { released in
                if EditorClick.mouseUp(trackingLink: link, link: released.link) {
                    self.openLink?(link)
                }
            }
        case .passThrough:
            passToTextView(event)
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
        let hit = document.flatMap { document in
            characterIndex(at: point).map { PreviewHit.at(displayOffset: $0, in: document) }
        }
        setPointer(
            EditorPointer.at(
                modifiers: Set(NSEvent.modifierFlags),
                checkbox: hit?.checkbox,
                link: hit?.link,
                opensLinksOnPlainClick: true
            )
        )
    }

    // MARK: Pasteboard

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard types.contains(.string), let document else {
            return false
        }
        let text = document.plainText(in: selectedRange())
        guard !text.isEmpty else {
            return false
        }
        pboard.declareTypes([.string], owner: nil)
        return pboard.setString(text, forType: .string)
    }

    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        writeSelection(to: pboard, types: [type])
    }

    // The preview is read-only, so editing commands do nothing
    override func cut(_ sender: Any?) {}

    override func paste(_ sender: Any?) {}

    override func pasteAsPlainText(_ sender: Any?) {}

    override func pasteAsRichText(_ sender: Any?) {}

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if !scrollIfScrollKey(event) {
            super.keyDown(with: event)
        }
    }

    // Table cells are focusable text views inside this view, so they hand their scroll keys here
    func scrollIfScrollKey(_ event: NSEvent) -> Bool {
        guard let scroll = scrollAction(for: event) else {
            return false
        }
        scroll(self)(nil)
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        requestHide?()
    }

    // MARK: NSTextViewDelegate

    // Mouse clicks are decided in mouseDown; only an activation that bypasses it (accessibility) opens here
    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        if !isInsideMouseDown, let span = document?.links.first(where: { NSLocationInRange(charIndex, $0.range) }) {
            openLink?(span)
        }
        return true
    }

    // MARK: Private helpers

    // NSTextView.mouseDown runs its own loop until the button is released, so a click that could open a link or
    // toggle a checkbox is decided here and only a drag hands the event over
    private func track(from event: NSEvent, onRelease: (PreviewHit) -> Void) {
        let started = documentGeneration
        guard let window else {
            passToTextView(event)
            return
        }
        switch waitForRelease(in: window, from: convert(event.locationInWindow, from: nil)) {
        case .drag:
            passToTextView(event)
        case nil:
            break
        case .release(let point):
            // A document replaced during the click invalidates what was hit
            guard let document, documentGeneration == started else {
                return
            }
            let released = characterIndex(at: point).map { PreviewHit.at(displayOffset: $0, in: document) }
            onRelease(released ?? PreviewHit(checkbox: nil, link: nil))
        }
    }

    private func passToTextView(_ event: NSEvent) {
        isInsideMouseDown = true
        defer { isInsideMouseDown = false }
        super.mouseDown(with: event)
    }

    private func configure() {
        delegate = self
        isEditable = false
        isSelectable = true
        isRichText = true
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        textContainerInset = EditorTheme.contentInset
        drawsBackground = false
        linkTextAttributes = PreviewTheme.linkTextAttributes
        textLayoutManager?.delegate = fragmentDelegate
        setAccessibilityLabel(String(localized: "Note preview"))
    }

    private func rebuild() {
        guard let document, let theme, let storage = textContentStorage?.textStorage else {
            return
        }
        storage.setAttributedString(
            theme.attributedString(for: document) { [weak self] link in self?.openLink?(link) }
        )
    }

    private func scrollAction(for event: NSEvent) -> ((PreviewTextView) -> (Any?) -> Void)? {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.charactersIgnoringModifiers == " " {
            switch modifiers {
            case []: return PreviewTextView.scrollPageDown
            case [.shift]: return PreviewTextView.scrollPageUp
            default: return nil
            }
        }
        switch (event.specialKey, modifiers) {
        case (.upArrow, []): return PreviewTextView.scrollLineUp
        case (.downArrow, []): return PreviewTextView.scrollLineDown
        case (.pageUp, []): return PreviewTextView.scrollPageUp
        case (.pageDown, []): return PreviewTextView.scrollPageDown
        case (.home, []), (.upArrow, [.command]): return PreviewTextView.scrollToBeginningOfDocument
        case (.end, []), (.downArrow, [.command]): return PreviewTextView.scrollToEndOfDocument
        default: return nil
        }
    }
}
