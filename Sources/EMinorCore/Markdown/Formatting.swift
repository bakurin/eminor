import Foundation

/// The formatting commands as functions from a body and a selection to the edits that carry them out. Structure is
/// read from the text itself, so the result is right for text newer than any styling.
public enum Formatting {
    public enum Outcome: Equatable, Sendable {
        case edit(EditResult)
        /// The command has nothing to act on where it was invoked
        case unavailable
    }

    /// Applies `command` to the UTF-16 `selection` of `body`.
    public static func apply(_ command: FormatCommand, selection: NSRange, body: String) -> Outcome {
        let length = body.utf16.count
        let location = min(max(selection.location, 0), length)
        let clamped = NSRange(location: location, length: min(max(selection.length, 0), length - location))
        switch command {
        case .heading1, .heading2, .heading3, .bulletedList, .numberedList, .taskList, .quote, .codeBlock:
            return BlockFormatter(body: body, selection: clamped).apply(command)
        case .toggleTask:
            return toggleTask(selection: clamped, body: body)
        case .bold, .italic, .strikethrough, .inlineCode, .link:
            return InlineFormatter(body: body, selection: clamped).apply(command)
        }
    }

    /// An edit together with how a selection edge at its start is treated: a leading edit pushes the edge behind its
    /// replacement, so the selection stays on the same words; a trailing one (a closing fence) leaves it in front.
    struct Change {
        let edit: TextEdit
        var isTrailing = false

        init(_ range: NSRange, _ replacement: String, isTrailing: Bool = false) {
            self.edit = TextEdit(range: range, replacement: replacement)
            self.isTrailing = isTrailing
        }
    }

    static func result(_ changes: [Change], selection: NSRange) -> EditResult {
        // An insertion goes before a deletion that starts at the same place
        let ordered = changes.sorted {
            ($0.edit.range.location, $0.edit.range.length) < ($1.edit.range.location, $1.edit.range.length)
        }
        // Two rules can reach the same marker through different elements; an edit applied twice would eat its neighbour
        var sorted: [Change] = []
        for change in ordered where sorted.last?.edit != change.edit {
            sorted.append(change)
        }
        let start = map(selection.location, through: sorted)
        let end = selection.length == 0 ? start : map(selection.location + selection.length, through: sorted)
        return EditResult(edits: sorted.map(\.edit), selection: NSRange(location: start, length: max(0, end - start)))
    }

    private static func map(_ position: Int, through changes: [Change]) -> Int {
        var delta = 0
        for change in changes {
            let range = change.edit.range
            let reaches = change.isTrailing ? position > range.location : position >= range.location
            guard reaches else {
                break
            }
            if position >= NSMaxRange(range) {
                delta += change.edit.replacement.utf16.count - range.length
            } else {
                return range.location + delta + change.edit.replacement.utf16.count
            }
        }
        return position + delta
    }
}
