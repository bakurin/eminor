import EMinorCore

extension SlashCommand {
    var title: String {
        switch self {
        case .heading1: FormatCommand.heading1.title()
        case .heading2: FormatCommand.heading2.title()
        case .heading3: FormatCommand.heading3.title()
        case .bulletedList: FormatCommand.bulletedList.title()
        case .numberedList: FormatCommand.numberedList.title()
        case .taskList: FormatCommand.taskList.title()
        case .quote: FormatCommand.quote.title()
        case .codeBlock: FormatCommand.codeBlock.title()
        case .table: String(localized: "Table")
        case .horizontalRule: String(localized: "Horizontal Rule")
        case .link: FormatCommand.link.title()
        }
    }
}
