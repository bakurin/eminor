import Foundation

extension Formatting.InlineFormatter {
    func link(_ segments: [Span], _ elements: [VisualElement]) -> Formatting.Outcome {
        let lower = selection.location
        let upper = NSMaxRange(selection)
        let containing =
            elements
            .filter {
                Self.isLinkLike($0.kind) && $0.range.location <= lower && upper <= NSMaxRange($0.range)
            }
            .min { $0.range.length < $1.range.length }
        if let containing {
            return .edit(EditResult(edits: [], selection: destination(of: containing)))
        }
        guard segments.count == 1 else {
            return .unavailable
        }
        var span = segments[0]
        var removed: [VisualElement] = []
        if let style = Style(.bold) {
            extend(&span, style, elements.filter { !Self.isLinkLike($0.kind) }, removed: &removed)
        }
        guard !elements.contains(where: { Self.isLinkLike($0.kind) && span.overlaps($0.range) }) else {
            return .unavailable
        }
        let label = units[span.lower..<span.upper]
        guard label.filter({ $0 == Unit.openBracket }).count == label.filter({ $0 == Unit.closeBracket }).count else {
            return .unavailable
        }
        if selection.length == 0 {
            let edit = TextEdit(range: NSRange(location: span.lower, length: 0), replacement: "[]()")
            return .edit(EditResult(edits: [edit], selection: NSRange(location: span.lower + 1, length: 0)))
        }
        let changes = [
            Formatting.Change(NSRange(location: span.lower, length: 0), "["),
            Formatting.Change(NSRange(location: span.upper, length: 0), "]()", isTrailing: true),
        ]
        let result = Formatting.result(changes, selection: selection)
        return .edit(EditResult(edits: result.edits, selection: NSRange(location: span.upper + 3, length: 0)))
    }

    // What Link selects inside a link: the destination, or the label of a reference
    private func destination(of element: VisualElement) -> NSRange {
        guard let closing = element.markerRanges.last else {
            return element.contentRange
        }
        switch element.kind {
        case .referenceLink:
            let label = NSRange(location: closing.location + 2, length: closing.length - 3)
            return closing.length > 3 && units[closing.location + 1] == Unit.openBracket ? label : element.contentRange
        case .link, .image:
            return inlineDestination(in: closing)
        default:
            return element.contentRange
        }
    }

    // The closing marker is `](destination "title")`
    private func inlineDestination(in closing: NSRange) -> NSRange {
        let end = NSMaxRange(closing)
        var index = closing.location + 2
        while index < end, isBlank(units[index]) {
            index += 1
        }
        guard index < end, units[index] != Unit.closeParenthesis else {
            return NSRange(location: min(index, end), length: 0)
        }
        if units[index] == Unit.openAngle, let close = units[index..<end].firstIndex(of: Unit.closeAngle) {
            return NSRange(location: index + 1, length: close - index - 1)
        }
        let start = index
        var depth = 0
        while index < end {
            let unit = units[index]
            if isBlank(unit) {
                break
            }
            if unit == Unit.openParenthesis {
                depth += 1
            } else if unit == Unit.closeParenthesis {
                if depth == 0 {
                    break
                }
                depth -= 1
            }
            index += 1
        }
        return NSRange(location: start, length: index - start)
    }
}
