import AppKit

@MainActor
final class PanelFocusHandback {
    private let restorePanelFocus: () -> Void
    private var activationObserver: (any NSObjectProtocol)?

    init(restorePanelFocus: @escaping () -> Void) {
        self.restorePanelFocus = restorePanelFocus
    }

    func windowWillClose(_ window: NSWindow) {
        guard window.isKeyWindow, NSApp.isActive else {
            return
        }
        // Handing activation back first lets the previously active app regain focus; the panel is a nonactivating
        // window, so it takes key afterwards without bringing this app forward
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.appResignedActive() }
        }
        NSApp.deactivate()
    }

    private func appResignedActive() {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        activationObserver = nil
        restorePanelFocus()
    }
}
