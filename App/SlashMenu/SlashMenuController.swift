import AppKit
import EMinorAppCore
import EMinorCore

/// Owns the slash menu's window and model. The editor keeps the keyboard focus; the menu follows the edits and the
/// caret it is told about and answers the keys the editor routes to it
@MainActor
final class SlashMenuController {
    private static let gap: CGFloat = 2

    private let textView: EditorTextView
    private let window = SlashMenuWindow()
    private let menuView = SlashMenuView()
    private let items: [SlashMenu.Item]
    private let rows: [SlashCommand: SlashMenuView.Row]
    private var model: SlashMenu?
    private var observers: [NSObjectProtocol] = []
    private var mouseMonitor: Any?
    private var announcedTitle: String?

    init(textView: EditorTextView) {
        self.textView = textView
        let catalog = SlashCommand.allCases.map { command in
            (
                item: SlashMenu.Item(command: command, title: command.title),
                row: SlashMenuView.Row(title: command.title, shortcut: Self.shortcutText(for: command))
            )
        }
        items = catalog.map(\.item)
        rows = Dictionary(uniqueKeysWithValues: catalog.map { ($0.item.command, $0.row) })
        window.contentView = menuView
        menuView.onChoose = { [weak self] index in self?.choose(at: index) }
    }

    var isOpen: Bool {
        model != nil
    }

    /// Opens the menu for the `/` the user just typed at `offset`
    func open(slashAt offset: Int) {
        guard let parent = textView.window else {
            return
        }
        close()
        model = SlashMenu(slashAt: offset, items: items)
        window.level = parent.level
        window.collectionBehavior = parent.collectionBehavior
        parent.addChildWindow(window, ordered: .above)
        startObserving(parent)
        refresh()
    }

    func close() {
        guard model != nil else {
            return
        }
        model = nil
        announcedTitle = nil
        stopObserving()
        window.parent?.removeChildWindow(window)
        window.orderOut(nil)
    }

    /// Follows an edit before it happens
    func willChange(range: NSRange, replacementLength: Int) {
        guard var current = model else {
            return
        }
        let staysOpen = current.apply(edit: range, replacementLength: replacementLength)
        model = current
        if !staysOpen {
            close()
        }
    }

    /// Reads the filter after an edit or a move of the caret
    func update() {
        guard var current = model else {
            return
        }
        let staysOpen = current.update(selection: textView.selectedRange(), text: textView.string as NSString)
        model = current
        if staysOpen {
            refresh()
        } else {
            close()
        }
    }

    /// Whether the menu took the key; `false` leaves it to the editor, with the menu closed or not as the key says
    func handle(_ key: SlashMenu.Key) -> Bool {
        guard var current = model, !textView.hasMarkedText() else {
            return false
        }
        let action = current.handle(key)
        model = current
        switch action {
        case .handled:
            refresh()
            return true
        case .choose(let command, let trigger):
            close()
            textView.perform(command, trigger: trigger)
            return true
        case .close:
            close()
            return true
        case .closeAndPassThrough:
            close()
            return false
        }
    }

    // MARK: Private helpers

    private func choose(at index: Int) {
        guard let current = model, current.items.indices.contains(index) else {
            return
        }
        let command = current.items[index].command
        let trigger = current.triggerRange
        close()
        textView.perform(command, trigger: trigger)
    }

    private func refresh() {
        guard let model else {
            return
        }
        let listed = model.items.compactMap { rows[$0.command] }
        menuView.update(rows: listed, selectedIndex: model.selectedIndex)
        reposition()
        announceSelection()
    }

    private func reposition() {
        guard let model, let parent = textView.window else {
            return
        }
        let anchor = textView.firstRect(
            forCharacterRange: NSRange(location: model.triggerRange.location, length: 1),
            actualRange: nil
        )
        let visibleText = parent.convertToScreen(textView.convert(textView.visibleRect, to: nil))
        guard visibleText.insetBy(dx: -1, dy: -1).contains(CGPoint(x: anchor.minX, y: anchor.midY)),
            let screen = parent.screen ?? NSScreen.main
        else {
            close()
            return
        }
        let frame = SlashMenuPlacement.frame(
            anchorRect: anchor,
            menuSize: menuView.size(forRowCount: model.items.count),
            visibleFrame: screen.visibleFrame,
            gap: Self.gap
        )
        window.setFrame(frame, display: true)
    }

    // The focus stays in the editor, so VoiceOver would not otherwise say which item the arrow keys reached
    private func announceSelection() {
        guard let title = model?.selectedItem?.title, title != announcedTitle else {
            return
        }
        announcedTitle = title
        NSAccessibility.post(
            element: textView,
            notification: .announcementRequested,
            userInfo: [
                .announcement: title,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }

    private func startObserving(_ parent: NSWindow) {
        let center = NotificationCenter.default
        let reposition: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
        observers = [
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: parent, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            },
            center.addObserver(
                forName: NSWindow.didResizeNotification,
                object: parent,
                queue: .main,
                using: reposition
            ),
            center.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: textView,
                queue: .main,
                using: reposition
            ),
        ]
        if let clipView = textView.enclosingScrollView?.contentView {
            observers.append(
                center.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: clipView,
                    queue: .main,
                    using: reposition
                )
            )
        }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] event in
            MainActor.assumeIsolated {
                if let self, event.window !== self.window {
                    self.close()
                }
            }
            return event
        }
    }

    private func stopObserving() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
        mouseMonitor = nil
    }

    private static func shortcutText(for command: SlashCommand) -> String? {
        guard let formatCommand = command.formatCommand,
            let panelShortcut = PanelAction.format(formatCommand).shortcut,
            let shortcut = Shortcut(panelShortcut)
        else {
            return nil
        }
        return ShortcutGlyphs.string(for: shortcut)
    }
}
