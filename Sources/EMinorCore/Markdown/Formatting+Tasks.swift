import Foundation

extension Formatting {
    // Edits only the character between the brackets, so a selection keeps its words
    static func toggleTask(selection: NSRange, body: String) -> Outcome {
        let through = selection.length > 0 ? selection.location + selection.length - 1 : selection.location
        let document = LineStructure.scan(body, through: through)
        guard let last = document.lineIndex(containing: through),
            let first = document.lineIndex(containing: selection.location)
        else {
            return .unavailable
        }
        var tasks: [(characterOffset: Int, isChecked: Bool)] = []
        for index in min(first, last)...last {
            let line = document.lines[index]
            guard !line.role.isLiteral, let item = line.prefix.item, let checkbox = item.checkbox,
                let isChecked = item.isChecked
            else {
                continue
            }
            tasks.append((line.start + checkbox.lowerBound + 1, isChecked))
        }
        guard !tasks.isEmpty else {
            return .unavailable
        }
        let checks = !tasks.allSatisfy(\.isChecked)
        let edits = tasks.compactMap { task -> TextEdit? in
            guard task.isChecked != checks else {
                return nil
            }
            return TextEdit(range: NSRange(location: task.characterOffset, length: 1), replacement: checks ? "x" : " ")
        }
        return .edit(EditResult(edits: edits, selection: selection))
    }
}
