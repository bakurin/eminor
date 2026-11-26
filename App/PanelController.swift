import AppKit
import EMinorAppCore
import EMinorCore

@MainActor
final class PanelController: PanelControlling {
    private let session: EditorSession
    private let panel = NotesPanel()
    private let editor: EditorViewController
    private var hidesOnDeactivate = false
    private var observers: [any NSObjectProtocol] = []

    init(session: EditorSession) {
        self.session = session
        editor = EditorViewController(session: session)
        panel.contentViewController = editor
        panel.onNewNote = { [weak self] in self?.createNote() }
        panel.onClose = { [weak self] in self?.hide() }
        editor.requestHide = { [weak self] in self?.hide() }
        let center = NotificationCenter.default
        // Both notifications are posted on the main queue, so the main actor isolation assumed below holds
        observers = [
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.panelBecameKey() }
            },
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.panelResignedKey() }
            },
        ]
    }

    var onRevealNote: (@MainActor (NotePath) -> Void)? {
        get { editor.revealNote }
        set { editor.revealNote = newValue }
    }

    var onChooseNotesFolder: (@MainActor () -> Void)? {
        get { editor.chooseNotesFolder }
        set { editor.chooseNotesFolder = newValue }
    }

    func setFolderChoiceAvailable(_ isAvailable: Bool) {
        editor.canChooseNotesFolder = isAvailable
    }

    var isVisible: Bool {
        panel.isVisible
    }

    var isKey: Bool {
        panel.isKeyWindow
    }

    func configure(hidesOnDeactivate: Bool, appearance: Appearance, editorFont: EditorFont, fontSize: Int) {
        editor.configure(font: editorFont, size: fontSize)
        self.hidesOnDeactivate = hidesOnDeactivate
        switch appearance {
        case .system:
            panel.appearance = nil
        case .light:
            panel.appearance = NSAppearance(named: .aqua)
        case .dark:
            panel.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func show() {
        if panel.isKeyWindow {
            Task { await session.panelDidShow() }
        } else {
            panel.makeKeyAndOrderFront(nil)
        }
        if let target = editor.focusTarget {
            panel.makeFirstResponder(target)
        }
    }

    func hide() {
        panel.orderOut(nil)
        Task { await session.saveNow() }
    }

    // MARK: Private helpers

    private func createNote() {
        Task { [session] in
            do {
                try await session.newNote()
            } catch {
                // The editor shows the banner that explains why the open note was not left
            }
        }
    }

    private func panelBecameKey() {
        Task { await session.panelDidShow() }
    }

    private func panelResignedKey() {
        guard hidesOnDeactivate else {
            return
        }
        // The new key window is known only after the resignation finished; the app's own windows and sheets, such as
        // the folder picker, keep the panel open
        Task { @MainActor in
            if panel.isVisible, panel.attachedSheet == nil, NSApp.keyWindow == nil {
                hide()
            }
        }
    }
}
