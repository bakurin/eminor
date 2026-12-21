import AppKit
import EMinorAppCore

final class NotesPanel: NSPanel {
    static let defaultSize = NSSize(width: 480, height: 600)
    static let minimumSize = NSSize(width: 320, height: 240)
    private static let frameAutosaveName = "NotesPanel"

    init(content: NSViewController, toolbar: NSToolbar) {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        titlebarAppearsTransparent = true
        toolbarStyle = .unifiedCompact
        isMovableByWindowBackground = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        minSize = Self.minimumSize
        contentViewController = content
        self.toolbar = toolbar
        center()
        // Content and toolbar are attached first because attaching them resizes the panel, which would overwrite a
        // restored frame
        setFrameAutosaveName(Self.frameAutosaveName)
    }

    var onAction: (@MainActor (PanelAction) -> Void)?
    var onShowActionMenu: (@MainActor () -> Void)?
    // The switcher's shortcuts return whether the switcher consumed them; a closed switcher leaves them to the editor
    var onEditTags: (@MainActor () -> Bool)?
    var onCreateFromQuery: (@MainActor () -> Bool)?
    var isOverlayPresented: (@MainActor () -> Bool)?
    var onClose: (@MainActor () -> Void)?
    // Returns whether an open overlay consumed the key; without one the key goes to the focused view
    var onOverlayKey: (@MainActor (OverlayKey) -> Bool)?

    enum OverlayKey {
        case up
        case down
        case enter
        case escape
    }

    // A menu-bar app is not active while the panel takes typing, so the main menu never sees these shortcuts
    private static let returnKey = "\r"
    // The keypad Enter key reports ETX
    private static let keypadEnterKey = "\u{3}"

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([
            .numericPad, .function,
        ])
        guard var key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        if key == Self.keypadEnterKey {
            key = Self.returnKey
        }
        let hasShift: Bool
        switch modifiers {
        case .command:
            hasShift = false
        case [.command, .shift]:
            hasShift = true
        case [.command, .option]:
            return performCommandOptionKey(key, event: event) || super.performKeyEquivalent(with: event)
        default:
            return super.performKeyEquivalent(with: event)
        }
        if key == "t", !hasShift, let onEditTags, onEditTags() {
            return true
        }
        if key == Self.returnKey, !hasShift, let onCreateFromQuery, onCreateFromQuery() {
            return true
        }
        if key == "k", !hasShift, let onShowActionMenu {
            onShowActionMenu()
            return true
        }
        if hasShift, !isComposingText, let action = PanelAction(commandShiftKeyCode: UInt32(event.keyCode)) {
            onAction?(action)
            return true
        }
        if !hasShift, key.count == 1, let character = key.first, let action = PanelAction(commandKey: character) {
            onAction?(action)
            return true
        }
        if hasShift, key.count == 1, let character = key.first,
            let action = PanelAction(commandShiftKey: character)
        {
            onAction?(action)
            return true
        }
        switch (key, hasShift) {
        case ("c", false):
            return firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: self) ?? false
        case ("x", false):
            return firstResponder?.tryToPerform(#selector(NSText.cut(_:)), with: self) ?? false
        case ("v", false):
            return firstResponder?.tryToPerform(#selector(NSText.paste(_:)), with: self) ?? false
        case ("a", false):
            return firstResponder?.tryToPerform(#selector(NSText.selectAll(_:)), with: self) ?? false
        case ("z", false):
            performUndoRedo { $0.undo() }
        case ("z", true):
            performUndoRedo { $0.redo() }
        default:
            if modifiers == .command, !isComposingText, PanelAction.hasLayoutFallback(at: UInt32(event.keyCode)),
                let action = PanelAction(keyCode: UInt32(event.keyCode), layout: LiveKeyboardLayout())
            {
                onAction?(action)
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
        return true
    }

    private func performCommandOptionKey(_ key: String, event: NSEvent) -> Bool {
        let positional = PanelAction.digit(atKeyCode: UInt32(event.keyCode), layout: LiveKeyboardLayout())
        guard let character = positional ?? (key.count == 1 ? key.first : nil),
            let action = PanelAction(commandOptionKey: character)
        else {
            return false
        }
        onAction?(action)
        return true
    }

    // The hidden editor registers its edits with the window's undo manager, which an overlay's views share; only a
    // field editor may undo while an overlay is open
    private func performUndoRedo(_ action: (UndoManager) -> Void) {
        if isOverlayPresented?() == true, (firstResponder as? NSTextView)?.isFieldEditor != true {
            return
        }
        if let undoManager = firstResponder?.undoManager {
            action(undoManager)
        }
    }

    // A text field's field editor consumes the arrows and Return and sends Esc up as cancelOperation, so an open overlay
    // sees these keys before any view does
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let key = overlayKey(for: event), onOverlayKey?(key) == true {
            return
        }
        // Taken before any view sees the key, so a focused text view's own ⌃ bindings never run for a panel shortcut
        if event.type == .keyDown, let action = controlAction(for: event) {
            onAction?(action)
            return
        }
        super.sendEvent(event)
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

    private func controlAction(for event: NSEvent) -> PanelAction? {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([
            .numericPad, .function,
        ])
        guard modifiers == .control, !isComposingText,
            let key = event.charactersIgnoringModifiers?.lowercased(), key.count == 1, let character = key.first
        else {
            return nil
        }
        return PanelAction(controlKey: character)
    }

    private var isComposingText: Bool {
        (firstResponder as? NSTextView)?.hasMarkedText() ?? false
    }

    private func overlayKey(for event: NSEvent) -> OverlayKey? {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([
            .numericPad, .function,
        ])
        guard modifiers.isEmpty else {
            return nil
        }
        // Esc while an input method is composing belongs to the input method
        if isComposingText {
            return nil
        }
        switch event.specialKey {
        case .upArrow:
            return .up
        case .downArrow:
            return .down
        case .carriageReturn, .enter:
            return .enter
        default:
            return event.charactersIgnoringModifiers == "\u{1b}" ? .escape : nil
        }
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }
}
