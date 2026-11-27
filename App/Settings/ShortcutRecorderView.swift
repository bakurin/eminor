import AppKit
import Carbon.HIToolbox
import EMinorAppCore
import EMinorCore
import SwiftUI

struct ShortcutRecorderView: NSViewRepresentable {
    let controller: SettingsController
    // Passed so that SwiftUI refreshes the view when recording starts or ends
    let isRecording: Bool
    let onMessage: (String?) -> Void

    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> ShortcutRecorderNSView {
        ShortcutRecorderNSView()
    }

    func updateNSView(_ view: ShortcutRecorderNSView, context: Context) {
        view.controller = controller
        view.onMessage = onMessage
        view.isEnabled = isEnabled
        view.refresh()
    }
}

@MainActor
final class ShortcutRecorderNSView: NSView {
    var controller: SettingsController?
    var onMessage: (String?) -> Void = { _ in }
    var isEnabled = true

    private var isSubmitting = false
    private let label = NSTextField(labelWithString: "")

    override var acceptsFirstResponder: Bool { isEnabled }
    override var wantsUpdateLayer: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 150, height: 24) }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(String(localized: "Global shortcut"))
        setAccessibilityHelp(String(localized: "Activate, then press the new shortcut"))
    }

    required init?(coder: NSCoder) {
        return nil
    }

    var isRecording: Bool {
        controller?.isRecordingShortcut ?? false
    }

    func refresh() {
        let text: String
        if isRecording {
            text = String(localized: "Type shortcut…")
        } else if let shortcut = controller?.settings.hotkey {
            text = ShortcutGlyphs.string(for: shortcut)
        } else {
            text = String(localized: "None")
        }
        label.stringValue = text
        label.textColor = isEnabled ? .labelColor : .disabledControlTextColor
        setAccessibilityValue(text)
        needsDisplay = true
    }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
        }
    }

    // Handles the key while recording; returns whether the event was consumed. Called by the window ahead of its own
    // shortcuts so that ⌘W and ⌘Q are recorded instead of acted on
    func handleRecording(_ event: NSEvent) -> Bool {
        guard let controller, controller.isRecordingShortcut else {
            return false
        }
        if isSubmitting {
            return true
        }
        let result = ShortcutRecording.shortcut(
            keyCode: event.keyCode,
            modifiers: Self.modifiers(of: event),
            layout: LiveKeyboardLayout()
        )
        switch result {
        case .cancel:
            onMessage(nil)
            controller.endRecordingShortcut()
        case .shortcut(let shortcut):
            onMessage(nil)
            isSubmitting = true
            Task {
                defer { isSubmitting = false }
                onMessage(await controller.storeHotKey(shortcut))
            }
        case .needsModifier, .unsupportedKey:
            onMessage(result.rejectionText)
        }
        return true
    }

    func beginRecording() {
        guard isEnabled, let controller else {
            return
        }
        window?.makeFirstResponder(self)
        onMessage(nil)
        controller.beginRecordingShortcut()
    }

    override func mouseDown(with event: NSEvent) {
        beginRecording()
    }

    override func keyDown(with event: NSEvent) {
        if handleRecording(event) {
            return
        }
        let isActivation = Int(event.keyCode) == kVK_Return || Int(event.keyCode) == kVK_Space
        if isActivation, event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            beginRecording()
        } else {
            super.keyDown(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        controller?.endRecordingShortcut()
        return super.resignFirstResponder()
    }

    override func accessibilityPerformPress() -> Bool {
        beginRecording()
        return true
    }

    private static func modifiers(of event: NSEvent) -> Set<Shortcut.Modifier> {
        let flags = event.modifierFlags
        var result: Set<Shortcut.Modifier> = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }
}
