import Foundation

/// A formatting command of the editor, whatever key, menu or bar item invokes it.
public enum FormatCommand: CaseIterable, Hashable, Sendable {
    case bold
    case italic
    case strikethrough
    case inlineCode
    case link
    case heading1
    case heading2
    case heading3
    case bulletedList
    case numberedList
    case taskList
    case quote
    case codeBlock
    case toggleTask
}
