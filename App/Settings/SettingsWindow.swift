import AppKit

final class SettingsWindow: NSWindow {
    // A menu-bar app has no Edit menu, so the standard editing shortcuts are routed here
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let recorder = firstResponder as? ShortcutRecorderNSView, recorder.handleRecording(event) {
            return true
        }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard modifiers == .command || modifiers == [.command, .shift],
            let key = event.charactersIgnoringModifiers?.lowercased()
        else {
            return super.performKeyEquivalent(with: event)
        }
        switch (key, modifiers.contains(.shift)) {
        case ("w", false):
            performClose(nil)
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
        performClose(sender)
    }
}
