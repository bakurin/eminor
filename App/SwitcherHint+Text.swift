import EMinorAppCore
import Foundation

extension SwitcherHint {
    var label: String {
        switch self {
        case .open: String(localized: "Open")
        case .editTags: String(localized: "Tags")
        case .togglePin(let isPinned): isPinned ? String(localized: "Unpin") : String(localized: "Pin")
        case .moveToTrash: String(localized: "Trash")
        case .close: String(localized: "Close")
        case .create(let title): String(localized: "Create “\(title)”")
        case .save: String(localized: "Save")
        case .cancel: String(localized: "Cancel")
        }
    }

    // Each element is drawn as its own key cap, as printed on the keyboard
    var keys: [String] {
        switch self {
        case .open, .save: ["↵"]
        case .editTags: ["⌘", "T"]
        case .togglePin: ["⇧", "⌘", "P"]
        case .moveToTrash: ["⌃", "X"]
        case .close, .cancel: [String(localized: "esc")]
        case .create: ["⌘", "↵"]
        }
    }

    var accessibilityText: String {
        switch self {
        case .open: String(localized: "Open, Return")
        case .editTags: String(localized: "Edit tags, Command T")
        case .togglePin(let isPinned):
            isPinned ? String(localized: "Unpin, Shift Command P") : String(localized: "Pin, Shift Command P")
        case .moveToTrash: String(localized: "Move to Trash, Control X")
        case .close: String(localized: "Close, Escape")
        case .create(let title): String(localized: "Create “\(title)”, Command Return")
        case .save: String(localized: "Save, Return")
        case .cancel: String(localized: "Cancel, Escape")
        }
    }
}
