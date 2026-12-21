import AppKit
import EMinorAppCore
import EMinorCore

/// The format bar's row: one button per `FormatBar.Button`, a heading pull-down and an overflow pull-down. No
/// control takes the keyboard focus, so the editor keeps its selection
@MainActor
final class FormatBarView: NSView, NSMenuDelegate {
    static let height: CGFloat = 32

    private static let inset: CGFloat = 8
    private static let spacing: CGFloat = 2
    private static let buttonWidth: CGFloat = 30
    private static let buttonHeight: CGFloat = 24
    private static let buttonWidths = FormatBar.Button.allCases.map { _ in buttonWidth }

    /// Called with the command a click chose
    var onCommand: (@MainActor (FormatCommand) -> Void)?
    /// Called once a pull-down has closed, after its item acted
    var onMenuClosed: (@MainActor () -> Void)?
    private(set) var isMenuOpen = false
    private var state = FormatBar.State()
    private let separator = NSBox()
    private let headingButton = FormatBarPopUpButton()
    private let overflowButton = FormatBarPopUpButton()
    private var buttons: [FormatBar.Button: NSButton] = [:]
    private var hiddenButtons: [FormatBar.Button] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        separator.boxType = .separator
        addSubview(separator)
        configure(headingButton, label: Self.headingLabel)
        headingButton.menu = headingMenu(tracksOpening: true)
        addSubview(headingButton)
        for button in FormatBar.Button.allCases where button != .headingMenu {
            let control = FormatBarButton(button: button)
            control.image = NSImage(systemSymbolName: button.symbolName, accessibilityDescription: button.title)
            control.imagePosition = .imageOnly
            control.target = self
            control.action = #selector(buttonClicked)
            control.toolTip = button.tooltip
            control.setAccessibilityLabel(button.title)
            buttons[button] = control
            addSubview(control)
        }
        configure(overflowButton, label: String(localized: "More formatting"))
        overflowButton.menu = NSMenu()
        overflowButton.menu?.autoenablesItems = false
        overflowButton.menu?.delegate = self
        overflowButton.isHidden = true
        addSubview(overflowButton)
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel(String(localized: "Format bar"))
        apply(state)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("FormatBarView is created in code only")
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: Self.height)
    }

    func apply(_ newState: FormatBar.State) {
        state = newState
        for (button, control) in buttons {
            control.isEnabled = newState.enabledButtons.contains(button)
            control.state = newState.pressedButtons.contains(button) ? .on : .off
            control.contentTintColor = newState.pressedButtons.contains(button) ? .controlAccentColor : nil
        }
        headingButton.isEnabled = newState.enabledButtons.contains(.headingMenu)
        headingButton.contentTintColor = newState.pressedButtons.contains(.headingMenu) ? .controlAccentColor : nil
        if let menu = headingButton.menu {
            updateHeadingStates(in: menu)
        }
    }

    func cancelTracking() {
        headingButton.menu?.cancelTracking()
        overflowButton.menu?.cancelTracking()
    }

    override func layout() {
        super.layout()
        separator.frame = NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1)
        let order = FormatBar.Button.allCases
        let count = FormatBarLayout.visibleCount(
            buttonWidths: Self.buttonWidths,
            spacing: Self.spacing,
            overflowWidth: Self.buttonWidth,
            available: bounds.width - 2 * Self.inset
        )
        let originY = (bounds.height - 1 - Self.buttonHeight) / 2
        var originX = Self.inset
        for (index, button) in order.enumerated() {
            let control: NSView? = button == .headingMenu ? headingButton : buttons[button]
            control?.isHidden = index >= count
            if index < count {
                control?.frame = NSRect(x: originX, y: originY, width: Self.buttonWidth, height: Self.buttonHeight)
                originX += Self.buttonWidth + Self.spacing
            }
        }
        hiddenButtons = Array(order.dropFirst(count))
        overflowButton.isHidden = hiddenButtons.isEmpty
        overflowButton.frame = NSRect(x: originX, y: originY, width: Self.buttonWidth, height: Self.buttonHeight)
    }

    // MARK: NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === overflowButton.menu else {
            return
        }
        menu.removeAllItems()
        menu.addItem(titleItem(symbol: "ellipsis", label: String(localized: "More formatting")))
        for button in hiddenButtons {
            if button == .headingMenu {
                let parent = NSMenuItem(title: Self.headingLabel, action: nil, keyEquivalent: "")
                parent.isEnabled = state.enabledButtons.contains(.headingMenu)
                parent.submenu = headingMenu(tracksOpening: false)
                if let submenu = parent.submenu {
                    updateHeadingStates(in: submenu)
                }
                menu.addItem(parent)
            } else if let command = button.commands.first {
                let item = NSMenuItem(title: button.title, action: #selector(menuItemChosen), keyEquivalent: "")
                item.target = self
                item.representedObject = command
                item.isEnabled = state.enabledButtons.contains(button)
                item.state = state.pressedButtons.contains(button) ? .on : .off
                menu.addItem(item)
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        // The chosen item's action may arrive after the menu closes, so the focus is restored on the next turn
        Task { [weak self] in
            self?.onMenuClosed?()
        }
    }

    // MARK: Private helpers

    private static var headingLabel: String { String(localized: "Heading") }

    private func configure(_ button: FormatBarPopUpButton, label: String) {
        button.pullsDown = true
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.refusesFirstResponder = true
        (button.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
    }

    private func titleItem(symbol: String, label: String) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        return item
    }

    private func headingMenu(tracksOpening: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if tracksOpening {
            menu.delegate = self
        }
        menu.addItem(titleItem(symbol: FormatBar.Button.headingMenu.symbolName, label: Self.headingLabel))
        for command in FormatBar.Button.headingMenu.commands {
            let item = NSMenuItem(title: command.title(), action: #selector(headingChosen), keyEquivalent: "")
            item.target = self
            item.representedObject = command
            menu.addItem(item)
        }
        return menu
    }

    private func updateHeadingStates(in menu: NSMenu) {
        let commands = FormatBar.Button.headingMenu.commands
        for item in menu.items {
            guard let command = item.representedObject as? FormatCommand, let index = commands.firstIndex(of: command)
            else {
                continue
            }
            item.state = index + 1 == state.headingLevel ? .on : .off
        }
    }

    @objc private func buttonClicked(_ sender: FormatBarButton) {
        guard let command = sender.button.commands.first else {
            return
        }
        // A click toggles the control's own state; the editor's answer sets it again
        sender.state = state.pressedButtons.contains(sender.button) ? .on : .off
        onCommand?(command)
    }

    @objc private func menuItemChosen(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? FormatCommand else {
            return
        }
        onCommand?(command)
    }

    @objc private func headingChosen(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? FormatCommand else {
            return
        }
        onCommand?(command)
    }
}

extension FormatBar.Button {
    fileprivate var symbolName: String {
        switch self {
        case .headingMenu: "textformat.size"
        case .bold: "bold"
        case .italic: "italic"
        case .strikethrough: "strikethrough"
        case .inlineCode: "chevron.left.forwardslash.chevron.right"
        case .link: "link"
        case .bulletedList: "list.bullet"
        case .numberedList: "list.number"
        case .taskList: "checklist"
        case .quote: "text.quote"
        case .codeBlock: "curlybraces"
        }
    }

    fileprivate var title: String {
        switch self {
        case .headingMenu: String(localized: "Heading")
        default: commands[0].title()
        }
    }

    fileprivate var tooltip: String {
        guard let command = commands.first, commands.count == 1,
            let panelShortcut = PanelAction.format(command).shortcut,
            let shortcut = Shortcut(panelShortcut)
        else {
            return title
        }
        return "\(title) \(ShortcutGlyphs.string(for: shortcut))"
    }
}

@MainActor
private final class FormatBarButton: NSButton {
    let button: FormatBar.Button

    init(button: FormatBar.Button) {
        self.button = button
        super.init(frame: .zero)
        bezelStyle = .recessed
        setButtonType(.pushOnPushOff)
        showsBorderOnlyWhileMouseInside = true
        refusesFirstResponder = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("FormatBarButton is created in code only")
    }

    // A click acts at once, also when another app is in front
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
private final class FormatBarPopUpButton: NSPopUpButton {
    init() {
        super.init(frame: .zero, pullsDown: true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("FormatBarPopUpButton is created in code only")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
