import AppKit
import EMinorAppCore

/// Owns the title bar button and the pop-up menu of the panel's actions
@MainActor
final class ActionMenuController: NSObject {
    let accessory = NSTitlebarAccessoryViewController()
    var onClick: (() -> Void)?
    private static let buttonSize = NSSize(width: 28, height: 22)
    private static let menuGap: CGFloat = 4
    private let button = NSButton()
    private var menu: NSMenu?
    private var chosenAction: PanelAction?

    override init() {
        super.init()
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.refusesFirstResponder = true
        let label = String(localized: "Actions")
        button.setAccessibilityLabel(label)
        if let image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: label) {
            button.image = image
        } else {
            button.title = String(localized: "More")
        }
        button.target = self
        button.action = #selector(buttonClicked)
        button.frame = NSRect(origin: .zero, size: Self.buttonSize)
        accessory.view = button
        accessory.layoutAttribute = .trailing
    }

    var isOpen: Bool {
        menu != nil
    }

    /// Shows the menu below the button and returns the chosen action, or `nil` when it was dismissed
    func popUp(entries: [ActionMenu.Entry]) -> PanelAction? {
        guard menu == nil else {
            return nil
        }
        let newMenu = makeMenu(entries)
        menu = newMenu
        chosenAction = nil
        defer {
            menu = nil
            chosenAction = nil
        }
        let point = NSPoint(
            x: button.bounds.maxX - newMenu.size.width,
            y: button.isFlipped ? button.bounds.maxY + Self.menuGap : button.bounds.minY - Self.menuGap
        )
        newMenu.popUp(positioning: nil, at: point, in: button)
        return chosenAction
    }

    func cancelTracking() {
        menu?.cancelTracking()
    }

    // MARK: Private helpers

    @objc private func buttonClicked() {
        onClick?()
    }

    @objc private func itemChosen(_ sender: NSMenuItem) {
        chosenAction = sender.representedObject as? PanelAction
    }

    private func makeMenu(_ entries: [ActionMenu.Entry]) -> NSMenu {
        let newMenu = NSMenu()
        newMenu.autoenablesItems = false
        for entry in entries {
            switch entry {
            case .separator:
                newMenu.addItem(.separator())
            case .item(let item):
                newMenu.addItem(makeItem(item))
            }
        }
        return newMenu
    }

    private func makeItem(_ item: ActionMenu.Item) -> NSMenuItem {
        let menuItem = NSMenuItem(title: item.action.title, action: #selector(itemChosen), keyEquivalent: "")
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
        case .control(let character):
            menuItem.keyEquivalent = String(character)
            menuItem.keyEquivalentModifierMask = .control
        }
        return menuItem
    }
}
