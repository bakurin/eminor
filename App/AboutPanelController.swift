import AppKit
import os

@MainActor
final class AboutPanelController {
    private let focusHandback: PanelFocusHandback
    private weak var window: NSWindow?
    private var closeObserver: (any NSObjectProtocol)?

    private static let logger = Logger(subsystem: "app.eminor.EMinor", category: "about")
    private static let fallbackAppName = "E Minor"

    init(restorePanelFocus: @escaping () -> Void) {
        focusHandback = PanelFocusHandback(restorePanelFocus: restorePanelFocus)
    }

    func show(isAlwaysOnTop: Bool) {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? Self.fallbackAppName
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: name,
            // An empty value drops the build number from the version line
            .version: "",
        ])
        guard let aboutWindow = findAboutWindow() else {
            Self.logger.error("the About panel window was not found")
            return
        }
        track(aboutWindow)
        aboutWindow.level = .panel(isAlwaysOnTop: isAlwaysOnTop)
    }

    func setLevel(_ level: NSWindow.Level) {
        window?.level = level
    }

    // MARK: Private helpers

    // The standard panel is not owned by this controller, so it is found by the copyright line it shows
    private func findAboutWindow() -> NSWindow? {
        guard let copyright = Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String else {
            return nil
        }
        return NSApp.windows.first { candidate in
            candidate.isVisible && !(candidate is NotesPanel)
                && (candidate.contentView.map { Self.shows(copyright, in: $0) } ?? false)
        }
    }

    private static func shows(_ text: String, in view: NSView) -> Bool {
        if let field = view as? NSTextField, field.stringValue == text {
            return true
        }
        if let textView = view as? NSTextView, textView.string == text {
            return true
        }
        return view.subviews.contains { shows(text, in: $0) }
    }

    private func track(_ aboutWindow: NSWindow) {
        guard aboutWindow !== window else {
            return
        }
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
        window = aboutWindow
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: aboutWindow,
            queue: .main
        ) { [weak self] notification in
            guard let closing = notification.object as? NSWindow else {
                return
            }
            MainActor.assumeIsolated { self?.focusHandback.windowWillClose(closing) }
        }
    }
}
