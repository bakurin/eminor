import AppKit

final class NotesPanel: NSPanel {
    static let defaultSize = NSSize(width: 480, height: 600)
    static let minimumSize = NSSize(width: 320, height: 240)
    private static let frameAutosaveName = "NotesPanel"

    init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        minSize = Self.minimumSize
        center()
        // Restores the remembered frame when there is one, over the centred default
        setFrameAutosaveName(Self.frameAutosaveName)
    }

    var onNewNote: (@MainActor () -> Void)?
    var onClose: (@MainActor () -> Void)?

    // A menu-bar app is not active while the panel takes typing, so the main menu never sees these shortcuts
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers == .command || modifiers == [.command, .shift],
            let key = event.charactersIgnoringModifiers?.lowercased()
        else {
            return super.performKeyEquivalent(with: event)
        }
        let hasShift = modifiers.contains(.shift)
        switch (key, hasShift) {
        case ("n", false):
            onNewNote?()
        case ("w", false):
            onClose?()
        case ("c", false):
            return firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: self) ?? false
        case ("x", false):
            return firstResponder?.tryToPerform(#selector(NSText.cut(_:)), with: self) ?? false
        case ("v", false):
            return firstResponder?.tryToPerform(#selector(NSText.paste(_:)), with: self) ?? false
        case ("a", false):
            return firstResponder?.tryToPerform(#selector(NSText.selectAll(_:)), with: self) ?? false
        case ("z", false):
            firstResponder?.undoManager?.undo()
        case ("z", true):
            firstResponder?.undoManager?.redo()
        default:
            return super.performKeyEquivalent(with: event)
        }
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        onClose?()
    }

    // The title bar's close button must hide the panel through the same path as Esc so the open note is saved
    override func close() {
        guard let onClose else {
            super.close()
            return
        }
        onClose()
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }
}
