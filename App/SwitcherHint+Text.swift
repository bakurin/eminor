import EMinorAppCore
import Foundation

extension SwitcherHint {
    var text: String {
        switch self {
        case .open: String(localized: "↵ Open")
        case .editTags: String(localized: "⌘T Tags")
        case .close: String(localized: "Esc Close")
        case .create(let title): String(localized: "⌘↵ Create “\(title)”")
        case .save: String(localized: "↵ Save")
        case .cancel: String(localized: "Esc Cancel")
        }
    }

    var accessibilityText: String {
        switch self {
        case .open: String(localized: "Return, Open")
        case .editTags: String(localized: "Command T, Edit tags")
        case .close: String(localized: "Escape, Close")
        case .create(let title): String(localized: "Command Return, Create “\(title)”")
        case .save: String(localized: "Return, Save")
        case .cancel: String(localized: "Escape, Cancel")
        }
    }
}
