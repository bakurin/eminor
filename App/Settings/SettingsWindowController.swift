import AppKit
import EMinorAppCore
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let controller: SettingsController
    private let notesFolderSuggestion: () -> URL
    private let restorePanelFocus: () -> Void
    private let loginItem = LoginItemModel(service: SMAppServiceLoginItem())
    private let fontMenu = EditorFontMenuModel(
        loadFamilies: FixedPitchFontFamilies.load,
        isInstalled: { EditorFontFaces.isInstalled($0) }
    )
    private var window: SettingsWindow?
    private var activationObserver: (any NSObjectProtocol)?

    init(
        controller: SettingsController,
        notesFolderSuggestion: @escaping () -> URL,
        restorePanelFocus: @escaping () -> Void
    ) {
        self.controller = controller
        self.notesFolderSuggestion = notesFolderSuggestion
        self.restorePanelFocus = restorePanelFocus
    }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func setLevel(_ level: NSWindow.Level) {
        window?.level = level
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_ notification: Notification) {
        loginItem.refresh()
        fontMenu.refresh()
    }

    // Also covers the app being deactivated, which resigns the key window
    func windowDidResignKey(_ notification: Notification) {
        controller.endRecordingShortcut()
    }

    func windowWillClose(_ notification: Notification) {
        controller.endRecordingShortcut()
        guard let window, window.isKeyWindow, NSApp.isActive else {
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

    // MARK: Private helpers

    private func appResignedActive() {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        activationObserver = nil
        restorePanelFocus()
    }

    private func makeWindow() -> SettingsWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(
            makeTab(
                title: String(localized: "General"),
                symbol: "gearshape",
                view: GeneralSettingsView(
                    controller: controller,
                    loginItem: loginItem,
                    chooseFolder: { [weak self] in await self?.chooseFolder() },
                    openConfigFile: openConfigFile
                )
            )
        )
        tabs.addTabViewItem(
            makeTab(
                title: String(localized: "Appearance"),
                symbol: "paintbrush",
                view: AppearanceSettingsView(
                    controller: controller,
                    fontMenu: fontMenu,
                    openConfigFile: openConfigFile
                )
            )
        )
        tabs.addTabViewItem(
            makeTab(
                title: String(localized: "Panel"),
                symbol: "macwindow",
                view: PanelSettingsView(controller: controller, openConfigFile: openConfigFile)
            )
        )
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: SettingsPane<EmptyView>.width, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = tabs
        window.toolbarStyle = .preference
        window.level = .panel(isAlwaysOnTop: controller.settings.isAlwaysOnTop)
        window.isReleasedWhenClosed = false
        window.title = String(localized: "Settings")
        window.delegate = self
        window.center()
        return window
    }

    private func makeTab(title: String, symbol: String, view: some View) -> NSTabViewItem {
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = .preferredContentSize
        let item = NSTabViewItem(viewController: hosting)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }

    private func openConfigFile() async -> String? {
        await ConfigFileOpener.open(using: controller)
    }

    private func chooseFolder() async -> FolderChoice? {
        guard let window,
            let folder = await NotesFolderPicker.pick(startingAt: notesFolderSuggestion(), in: window)
        else {
            return nil
        }
        return await controller.chooseNotesFolder(folder)
    }
}
