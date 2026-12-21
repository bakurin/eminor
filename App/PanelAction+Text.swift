import EMinorAppCore
import EMinorCore

extension PanelAction {
    func title(isPinned: Bool = false, isEveryTaskChecked: Bool = false) -> String {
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
        case .toggleFormatBar: String(localized: "Show Format Bar")
        case .format(let command): command.title(isEveryTaskChecked: isEveryTaskChecked)
        }
    }
}

extension FormatCommand {
    func title(isEveryTaskChecked: Bool = false) -> String {
        switch self {
        case .bold: String(localized: "Bold")
        case .italic: String(localized: "Italic")
        case .strikethrough: String(localized: "Strikethrough")
        case .inlineCode: String(localized: "Inline Code")
        case .link: String(localized: "Link")
        case .heading1: String(localized: "Heading 1")
        case .heading2: String(localized: "Heading 2")
        case .heading3: String(localized: "Heading 3")
        case .bulletedList: String(localized: "Bulleted List")
        case .numberedList: String(localized: "Numbered List")
        case .taskList: String(localized: "Task List")
        case .quote: String(localized: "Quote")
        case .codeBlock: String(localized: "Code Block")
        case .toggleTask: isEveryTaskChecked ? String(localized: "Uncheck Task") : String(localized: "Check Task")
        }
    }
}
