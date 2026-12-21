import Foundation

/// An item of the slash menu, in the menu's order.
public enum SlashCommand: CaseIterable, Hashable, Sendable {
    case heading1
    case heading2
    case heading3
    case bulletedList
    case numberedList
    case taskList
    case quote
    case codeBlock
    case table
    case horizontalRule
    case link

    /// The formatting command whose title and shortcut the menu shows; `nil` for the two insertions.
    public var formatCommand: FormatCommand? {
        switch self {
        case .heading1: .heading1
        case .heading2: .heading2
        case .heading3: .heading3
        case .bulletedList: .bulletedList
        case .numberedList: .numberedList
        case .taskList: .taskList
        case .quote: .quote
        case .codeBlock: .codeBlock
        case .link: .link
        case .table, .horizontalRule: nil
        }
    }

    /// Replaces the UTF-16 `trigger` range (the `/` and its filter) of `body` with the item's effect, as one result in
    /// the coordinates of `body`. `.unavailable` where the `/` no longer opens the menu or the item has nothing to
    /// act on.
    public func apply(trigger: NSRange, body: String) -> Formatting.Outcome {
        guard trigger.location >= 0, trigger.length >= 1, NSMaxRange(trigger) <= body.utf16.count,
            SlashTrigger.opens(slashAt: trigger.location, body: body), !Self.spansLines(trigger, in: body)
        else {
            return .unavailable
        }
        switch self {
        case .codeBlock, .table, .horizontalRule:
            return Insertion(command: self, trigger: trigger, body: body).apply()
        default:
            guard let command = formatCommand else {
                return .unavailable
            }
            return applyFormat(command, trigger: trigger, body: body)
        }
    }

    private static func spansLines(_ range: NSRange, in body: String) -> Bool {
        let text = body as NSString
        return (range.location..<NSMaxRange(range)).contains {
            let unit = text.character(at: $0)
            return unit == 0x0A || unit == 0x0D
        }
    }

    private func applyFormat(_ command: FormatCommand, trigger: NSRange, body: String) -> Formatting.Outcome {
        let removal = TextEdit(range: trigger, replacement: "")
        let rest = (body as NSString).replacingCharacters(in: trigger, with: "")
        let caret = NSRange(location: trigger.location, length: 0)
        if hasFormat(in: rest, at: trigger.location) {
            return .edit(EditResult(edits: [removal], selection: caret))
        }
        guard case .edit(let result) = Formatting.apply(command, selection: caret, body: rest) else {
            return .unavailable
        }
        return .edit(EditResult(edits: Self.fold(result.edits, removing: trigger), selection: result.selection))
    }

    // A slash item never removes a format the line already has
    private func hasFormat(in text: String, at offset: Int) -> Bool {
        let document = LineStructure.scan(text, through: offset)
        guard let index = document.lineIndex(containing: offset) else {
            return false
        }
        let prefix = document.lines[index].prefix
        switch self {
        case .heading1: return prefix.heading?.level == 1
        case .heading2: return prefix.heading?.level == 2
        case .heading3: return prefix.heading?.level == 3
        case .quote: return prefix.quoteLevel > 0
        case .bulletedList:
            if let item = prefix.item, case .bullet = item.kind {
                return item.checkbox == nil
            }
            return false
        case .numberedList:
            if let item = prefix.item, case .number = item.kind {
                return true
            }
            return false
        case .taskList: return prefix.item?.checkbox != nil
        case .codeBlock, .table, .horizontalRule, .link: return false
        }
    }

    // Edits against the text without the trigger become edits against the original: those touching the removed
    // position merge with the removal, those after it shift by its length
    private static func fold(_ edits: [TextEdit], removing trigger: NSRange) -> [TextEdit] {
        let position = trigger.location
        var folded: [TextEdit] = []
        var merged: (lower: Int, upper: Int, replacement: String)?
        var isMergePlaced = false
        func placeMerge() {
            if let merged {
                folded.append(
                    TextEdit(
                        range: NSRange(location: merged.lower, length: merged.upper - merged.lower),
                        replacement: merged.replacement
                    )
                )
            }
            isMergePlaced = true
        }
        for edit in edits {
            let lower = edit.range.location
            let upper = NSMaxRange(edit.range)
            if lower <= position, position <= upper {
                let current = merged ?? (lower, upper + trigger.length, "")
                merged = (min(current.lower, lower), upper + trigger.length, current.replacement + edit.replacement)
            } else if upper < position {
                folded.append(edit)
            } else {
                if !isMergePlaced {
                    if merged == nil {
                        merged = (position, position + trigger.length, "")
                    }
                    placeMerge()
                }
                folded.append(
                    TextEdit(
                        range: NSRange(location: lower + trigger.length, length: edit.range.length),
                        replacement: edit.replacement
                    )
                )
            }
        }
        if !isMergePlaced {
            if merged == nil {
                merged = (position, position + trigger.length, "")
            }
            placeMerge()
        }
        return folded
    }
}
