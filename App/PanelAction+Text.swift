import EMinorAppCore

extension PanelAction {
    var title: String {
        switch self {
        case .newNote: String(localized: "New Note")
        case .openNote: String(localized: "Open Note…")
        case .noteInfo: String(localized: "Note Info")
        case .showInFinder: String(localized: "Show in Finder")
        case .togglePreview: String(localized: "Preview")
        case .back: String(localized: "Back")
        case .forward: String(localized: "Forward")
        case .moveToTrash: String(localized: "Move to Trash")
        case .openSettings: String(localized: "Settings…")
        case .hidePanel: String(localized: "Hide Panel")
        case .exportMarkdown: String(localized: "Markdown…")
        case .exportPDF: String(localized: "PDF…")
        }
    }
}
