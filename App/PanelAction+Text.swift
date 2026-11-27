import EMinorAppCore

extension PanelAction {
    var title: String {
        switch self {
        case .newNote: String(localized: "New Note")
        case .openNote: String(localized: "Open Note…")
        case .moveToTrash: String(localized: "Move to Trash")
        case .openSettings: String(localized: "Settings…")
        case .hidePanel: String(localized: "Hide Panel")
        }
    }
}
