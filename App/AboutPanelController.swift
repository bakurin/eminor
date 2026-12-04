import AppKit
import EMinorAppCore
import os

@MainActor
final class AboutPanelController {
    private let focusHandback: PanelFocusHandback
    private weak var window: NSWindow?
    private var closeObserver: (any NSObjectProtocol)?

    private static let logger = Logger(subsystem: "app.eminor.EMinor", category: "about")
    private static let repositoryURL = URL(string: "https://github.com/bakurin/eminor")
    private static let appLicenseHeading = "E Minor"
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
            .credits: Self.makeCredits(loadCredits()),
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

    private func loadCredits() -> AboutCredits? {
        guard let resources = Bundle.main.resourceURL else {
            return nil
        }
        let credits = AboutCredits.load(resourcesDirectory: resources)
        for path in credits.unreadablePaths {
            Self.logger.error("license file was not read: \(path, privacy: .private)")
        }
        return credits
    }

    // The standard panel is not owned by this controller, so it is found by the credits it was given
    private func findAboutWindow() -> NSWindow? {
        NSApp.windows.first { $0.isVisible && ($0.contentView.map(Self.showsCredits) ?? false) }
    }

    private static var repositoryText: String {
        guard let repositoryURL else {
            return ""
        }
        return (repositoryURL.host() ?? "") + repositoryURL.path()
    }

    private static func showsCredits(_ view: NSView) -> Bool {
        if let textView = view as? NSTextView, textView.string.hasPrefix(repositoryText) {
            return true
        }
        return view.subviews.contains(where: showsCredits)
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

    private static func makeCredits(_ credits: AboutCredits?) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let linkStyle = NSMutableParagraphStyle()
        linkStyle.alignment = .center
        var linkAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .paragraphStyle: linkStyle,
        ]
        if let repositoryURL {
            linkAttributes[.link] = repositoryURL
        }
        result.append(NSAttributedString(string: repositoryText + "\n\n", attributes: linkAttributes))
        guard let credits else {
            return result
        }
        if let appLicense = credits.appLicense {
            appendSection(to: result, heading: appLicenseHeading, body: appLicense)
        }
        for package in credits.packages {
            appendSection(to: result, heading: package.name, body: package.text)
        }
        return result
    }

    private static func appendSection(to result: NSMutableAttributedString, heading: String, body: String) {
        let headingStyle = NSMutableParagraphStyle()
        headingStyle.alignment = .center
        headingStyle.paragraphSpacing = 4
        let bodyStyle = NSMutableParagraphStyle()
        bodyStyle.alignment = .left
        bodyStyle.paragraphSpacing = 12
        let size = NSFont.smallSystemFontSize
        result.append(
            NSAttributedString(
                string: heading + "\n",
                attributes: [
                    .font: NSFont.boldSystemFont(ofSize: size),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: headingStyle,
                ]
            )
        )
        result.append(
            NSAttributedString(
                string: body + "\n",
                attributes: [
                    .font: NSFont.systemFont(ofSize: size),
                    .foregroundColor: NSColor.labelColor,
                    .paragraphStyle: bodyStyle,
                ]
            )
        )
    }
}
