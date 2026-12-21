import EMinorAppCore

extension PanelAction {
    func title(isPinned: Bool = false) -> String {
        switch self {
        case .newNote: String(localized: "New Note")
        case .openNote: String(localized: "Open Note…")
        case .noteInfo: String(localized: "Note Info")
        case .showInFinder: String(localized: "Show in Finder")
        case .toggleMarkdownMode: String(localized: "Markdown Mode")
        case .back: String(localized: "Back")
        case .forward: String(localized: "Forward")
        case .togglePin: isPinned ? String(localized: "Unpin Note") : String(localized: "Pin Note")
        case .moveToTrash: String(localized: "Move to Trash")
        case .openSettings: String(localized: "Settings…")
        case .hidePanel: String(localized: "Hide Panel")
        case .exportMarkdown: String(localized: "Markdown…")
        case .exportPDF: String(localized: "PDF…")
        case .copyAsMarkdown: String(localized: "Copy as Markdown")
        }
    }
}
