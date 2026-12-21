import Foundation

/// Where a typed `/` opens the slash menu. The text is read from the text itself, so the answer is right for text
/// newer than any styling.
public enum SlashTrigger {
    /// The UTF-16 code unit of the `/` that opens the menu.
    public static let slash = UInt16(UInt8(ascii: "/"))

    /// Whether the `/` at the UTF-16 `offset` of `body` opens the menu: it starts a line, follows a space or tab, or
    /// follows a line's quote markers, and sits in no code, HTML block, link reference definition, table, code span,
    /// link or image. A line the local parse cannot take in leaves the menu closed.
    public static func opens(slashAt offset: Int, body: String) -> Bool {
        let units = body.utf16
        guard offset >= 0, offset < units.count,
            units[units.index(units.startIndex, offsetBy: offset)] == slash
        else {
            return false
        }
        let document = LineStructure.scan(body, through: offset)
        guard let index = document.lineIndex(containing: offset) else {
            return false
        }
        let line = document.lines[index]
        guard isAllowed(line.role), followsLineStart(offset, line: line, units: units) else {
            return false
        }
        guard let elements = LocalInlineStructure.elements(around: NSRange(location: offset, length: 0), body: body)
        else {
            return false
        }
        return !elements.contains { element in
            isOpaque(element.kind) && element.range.location < offset && offset < NSMaxRange(element.range)
        }
    }

    private static func isAllowed(_ role: LineStructure.Role) -> Bool {
        !role.isLiteral && !role.isTable && role != .definition
    }

    private static func followsLineStart(_ offset: Int, line: LineStructure.LineInfo, units: String.UTF16View) -> Bool {
        guard offset > line.start else {
            return true
        }
        switch units[units.index(units.startIndex, offsetBy: offset - 1)] {
        case space, tab:
            return true
        case quoteMarker:
            // The prefix before the text is ASCII, so its byte offsets are UTF-16 offsets
            return line.prefix.quoteMarkers.last?.upperBound == offset - line.start
        default:
            return false
        }
    }

    private static func isOpaque(_ kind: VisualElement.Kind) -> Bool {
        switch kind {
        case .inlineCode, .link, .autolink, .referenceLink, .image:
            true
        default:
            false
        }
    }

    private static let space = UInt16(UInt8(ascii: " "))
    private static let tab = UInt16(UInt8(ascii: "\t"))
    private static let quoteMarker = UInt16(UInt8(ascii: ">"))
}
