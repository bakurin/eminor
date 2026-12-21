import AppKit
import EMinorAppCore

/// Owns the toolbar's actions item and the pop-up menu of the panel's actions
@MainActor
final class ActionMenuController: NSObject, NSMenuDelegate {
    let item = NSMenuToolbarItem(itemIdentifier: PanelToolbar.actionsIdentifier)
    /// The menu's entries, read each time it opens
    var entries: (() -> [ActionMenu.Entry])?
    /// Called once the menu has closed, with the chosen action or `nil` when it was dismissed
    var onClose: ((PanelAction?) -> Void)?
    private(set) var isOpen = false
    private static let keyboardMenuInset: CGFloat = 8
    private static let keyboardMenuGap: CGFloat = 6
    private let menu = NSMenu()
    private var chosenAction: PanelAction?

    override init() {
        super.init()
        let label = String(localized: "Actions")
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        item.showsIndicator = false
        item.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: label)
        item.label = label
        item.visibilityPriority = .high
    }

    /// Opens the menu from the keyboard. AppKit gives no position for a toolbar item, so the menu opens below the
    /// toolbar at the trailing edge of `view`
    func popUpBelowToolbar(in view: NSView) {
        guard !isOpen, let window = view.window else {
            return
        }
        rebuild()
        let toolbarBottom = view.convert(NSPoint(x: 0, y: window.contentLayoutRect.maxY), from: nil).y
        let point = NSPoint(
            x: view.bounds.maxX - menu.size.width - Self.keyboardMenuInset,
            y: view.isFlipped ? toolbarBottom + Self.keyboardMenuGap : toolbarBottom - Self.keyboardMenuGap
        )
        menu.popUp(positioning: nil, at: point, in: view)
    }

    func cancelTracking() {
        if isOpen {
            menu.cancelTracking()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuild()
    }

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        chosenAction = nil
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        // The chosen item's action may arrive after the menu closes, so the outcome is read on the next turn
        Task { [weak self] in
            guard let self else {
                return
            }
            let chosen = chosenAction
            chosenAction = nil
            onClose?(chosen)
        }
    }

    // MARK: Private helpers

    @objc private func itemChosen(_ sender: NSMenuItem) {
        chosenAction = sender.representedObject as? PanelAction
    }

    private func rebuild() {
        menu.removeAllItems()
        for entry in entries?() ?? [] {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case .item(let item):
                menu.addItem(makeItem(item))
            case .submenu(let submenu):
                menu.addItem(makeSubmenuItem(submenu))
            }
        }
    }

    private func makeSubmenuItem(_ submenu: ActionMenu.Submenu) -> NSMenuItem {
        let title =
            switch submenu.kind {
            case .export: String(localized: "Export")
            case .format: String(localized: "Format")
            }
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let child = NSMenu(title: title)
        child.autoenablesItems = false
        for entry in submenu.entries {
            switch entry {
            case .item(let item):
                child.addItem(makeItem(item))
            case .separator:
                child.addItem(.separator())
            case .submenu:
                continue
            }
        }
        parent.submenu = child
        parent.isEnabled = submenu.isEnabled
        return parent
    }

    private func makeItem(_ item: ActionMenu.Item) -> NSMenuItem {
        let menuItem = NSMenuItem(
            title: item.action.title(isPinned: item.isPinned, isEveryTaskChecked: item.isEveryTaskChecked),
            action: #selector(itemChosen),
            keyEquivalent: ""
        )
        menuItem.target = self
        menuItem.representedObject = item.action
        menuItem.isEnabled = item.isEnabled
        menuItem.state = item.isChecked ? .on : .off
        // AppKit would otherwise remap the key for the current layout, while the panel matches the typed character
        menuItem.allowsAutomaticKeyEquivalentLocalization = false
        switch item.action.shortcut {
        case .command(let character):
            menuItem.keyEquivalent = String(character)
            menuItem.keyEquivalentModifierMask = .command
        case .commandShift(let character):
            menuItem.keyEquivalent = String(character)
            menuItem.keyEquivalentModifierMask = [.command, .shift]
        case .commandOption(let character):
            menuItem.keyEquivalent = String(character)
            menuItem.keyEquivalentModifierMask = [.command, .option]
        case .control(let character):
            menuItem.keyEquivalent = String(character)
            menuItem.keyEquivalentModifierMask = .control
        case nil:
            break
        }
        return menuItem
    }
}
