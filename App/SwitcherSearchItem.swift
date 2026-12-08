import AppKit

/// The toolbar's switcher search: a magnifier button while the switcher is closed, the switcher's query field while
/// it is open
///
/// AppKit's search item shows its field whenever the toolbar has room, so the closed state is a separate standard
/// button and only one of the two items is visible. The owner switches them from the switcher's presentation state.
@MainActor
final class SwitcherSearchItem: NSObject, NSSearchFieldDelegate {
    let magnifierItem = NSToolbarItem(itemIdentifier: PanelToolbar.magnifierIdentifier)
    let searchItem = NSSearchToolbarItem(itemIdentifier: PanelToolbar.searchIdentifier)
    var onOpen: (() -> Void)?
    var onQueryChange: ((String) -> Void)?

    private static let fieldWidth: CGFloat = 240

    private final class Field: NSSearchField {
        var allowsFocus = true

        // A tag field open in the list owns the keyboard; a click here must not take it away
        override var acceptsFirstResponder: Bool {
            allowsFocus && super.acceptsFirstResponder
        }
    }

    private let field = Field()
    private var isExpanded = false

    override init() {
        super.init()
        let label = String(localized: "Search notes")
        magnifierItem.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: label)
        magnifierItem.label = label
        magnifierItem.toolTip = String(localized: "Search Notes ⌘P")
        magnifierItem.isBordered = true
        magnifierItem.autovalidates = false
        magnifierItem.target = self
        magnifierItem.action = #selector(magnifierClicked)

        field.placeholderString = label
        field.setAccessibilityLabel(label)
        field.sendsSearchStringImmediately = true
        field.delegate = self
        field.target = self
        field.action = #selector(fieldChanged)
        searchItem.searchField = field
        searchItem.label = label
        searchItem.preferredWidthForSearchField = Self.fieldWidth
        // Esc belongs to the panel, which closes the switcher and with it the field
        searchItem.resignsFirstResponderWithCancel = false
        searchItem.visibilityPriority = .low
        searchItem.isHidden = true
    }

    var isFocused: Bool {
        field.currentEditor() != nil
    }

    func setEnabled(_ isEnabled: Bool) {
        magnifierItem.isEnabled = isEnabled
    }

    func setAllowsFocus(_ allowsFocus: Bool) {
        field.allowsFocus = allowsFocus
    }

    /// Writes `text` unless the user is composing with an input method or the field already shows it
    func setText(_ text: String) {
        guard field.stringValue != text, !isComposing else {
            return
        }
        field.stringValue = text
    }

    func setExpanded(_ isExpanded: Bool) {
        self.isExpanded = isExpanded
        if !isExpanded, isFocused {
            // A hidden field would otherwise keep the keyboard; the owner moves it on afterwards
            field.window?.makeFirstResponder(nil)
        }
        searchItem.isHidden = !isExpanded
        magnifierItem.isHidden = isExpanded
    }

    /// Moves the keyboard into the field, expanding it again if AppKit folded it; returns whether it took it
    @discardableResult
    func focus() -> Bool {
        guard isExpanded, field.allowsFocus else {
            return false
        }
        guard let window = field.window else {
            // The toolbar places an item it just showed on its next layout pass
            Task { [weak self] in self?.focus() }
            return false
        }
        if !isFocused {
            searchItem.beginSearchInteraction()
        }
        if !isFocused {
            window.makeFirstResponder(field)
        }
        return isFocused
    }

    func controlTextDidChange(_ notification: Notification) {
        // Marked text is still being composed; ranking it would flicker the results
        guard !isComposing else {
            return
        }
        onQueryChange?(field.stringValue)
    }

    // MARK: Private helpers

    private var isComposing: Bool {
        (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
    }

    @objc private func magnifierClicked() {
        onOpen?()
    }

    // The clear button reports through the action only
    @objc private func fieldChanged() {
        onQueryChange?(field.stringValue)
    }
}
