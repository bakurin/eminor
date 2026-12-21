import Foundation

/// The text Visual puts on a pasteboard for a range of a note body.
public enum VisualText {
    /// The text as Visual draws it: no markers, bullets as drawn, numbers as typed, `☐` / `☑` for checkboxes, an image's
    /// alt text, table rows as tab-separated cells, and no fence lines.
    ///
    /// A range that touches a table gives the whole row of every line it touches. It does not depend on which markers
    /// are revealed, except that a range of nothing but markers gives those characters. `display` must be the display
    /// of `markup`; it is built from `markup` when omitted. The range is clamped to the body.
    public static func renderedText(
        of range: NSRange,
        body: String,
        markup: VisualMarkup,
        display: VisualDisplay? = nil
    ) -> String {
        let units = Array(body.utf16)
        let selection = clamped(range, length: units.count)
        guard selection.length > 0 else {
            return ""
        }
        let display = display ?? VisualDisplay(markup: markup, body: body)
        let tables = touchedTables(of: selection, in: markup)
        if tables.isEmpty {
            let runs = display.runs(in: selection)
            if runs.allSatisfy({ $0.state != .shown }) {
                return text(of: selection, in: units)
            }
            return rendered(runs, units: units)
        }

        var result = ""
        var position = selection.location
        for table in tables {
            if table.span.location > position {
                let piece = NSRange(location: position, length: table.span.location - position)
                result += rendered(display.runs(in: piece), units: units)
            }
            result += rows(of: table, selection: selection, units: units)
            position = max(position, NSMaxRange(table.span))
        }
        if position < NSMaxRange(selection) {
            let piece = NSRange(location: position, length: NSMaxRange(selection) - position)
            result += rendered(display.runs(in: piece), units: units)
        }
        return result
    }

    /// The source of a range with the markers of the inline elements it cuts through added back, so the range is
    /// markdown of its own: `ol` of a bold `bold` gives `**ol**`.
    ///
    /// Block markers (heading, bullet, quote) are not completed. The range is clamped to the body.
    public static func completeMarkdown(of range: NSRange, body: String, markup: VisualMarkup) -> String {
        let units = Array(body.utf16)
        let selection = clamped(range, length: units.count)
        guard selection.length > 0 else {
            return ""
        }
        let cut = elementsCut(by: selection, in: markup)
        guard !cut.isEmpty else {
            return text(of: selection, in: units)
        }

        var start = selection.location
        var end = NSMaxRange(selection)
        for element in cut {
            if let opening = element.opening, opening.needed {
                start = max(start, NSMaxRange(opening.range))
            }
            if let closing = element.closing, closing.needed {
                end = min(end, closing.range.location)
            }
        }
        guard end > start else {
            return text(of: selection, in: units)
        }
        let inner = text(of: NSRange(location: start, length: end - start), in: units)

        // Innermost first; the opening markers of outer elements come before those of inner ones
        var prefix = ""
        var suffix = ""
        for element in cut {
            if let opening = element.opening, opening.needed {
                let padding = element.isInlineCode && inner.hasPrefix("`") ? " " : ""
                prefix = text(of: opening.range, in: units) + padding + prefix
            }
            if let closing = element.closing, closing.needed {
                let padding = element.isInlineCode && inner.hasSuffix("`") ? " " : ""
                suffix += padding + text(of: closing.range, in: units)
            }
        }
        return prefix + inner + suffix
    }

    // MARK: Rendered text

    private struct TouchedTable {
        let block: VisualBlock
        let table: VisualTable
        let span: NSRange
    }

    private static func touchedTables(of selection: NSRange, in markup: VisualMarkup) -> [TouchedTable] {
        var result: [TouchedTable] = []
        var nextTable = 0
        for block in markup.blocks where block.kind == .table {
            // Tables are listed in the order of their blocks
            guard nextTable < markup.tables.count, markup.tables[nextTable].blockID == block.id else {
                continue
            }
            let table = markup.tables[nextTable]
            nextTable += 1
            guard let first = block.lineRanges.first, let last = block.lineRanges.last, block.lineRanges.count >= 2,
                !block.showsSource
            else {
                continue
            }
            let span = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
            if span.location < NSMaxRange(selection), NSMaxRange(span) > selection.location {
                result.append(TouchedTable(block: block, table: table, span: span))
            }
        }
        return result
    }

    private static func rows(of touched: TouchedTable, selection: NSRange, units: [UInt16]) -> String {
        var result = ""
        for (index, line) in touched.block.lineRanges.enumerated() {
            guard line.location < NSMaxRange(selection), NSMaxRange(line) > selection.location, index != 1 else {
                continue
            }
            let row = index == 0 ? 0 : index - 1
            guard touched.table.content.rows.indices.contains(row) else {
                continue
            }
            result += touched.table.content.plainText(ofRow: row)
            let terminatorStart = contentEnd(of: line, in: units)
            if terminatorStart < NSMaxRange(line), NSMaxRange(selection) >= NSMaxRange(line) {
                result += text(
                    of: NSRange(location: terminatorStart, length: NSMaxRange(line) - terminatorStart),
                    in: units
                )
            }
        }
        return result
    }

    private static func rendered(_ runs: [VisualDisplay.Run], units: [UInt16]) -> String {
        var result = ""
        for run in runs {
            switch run.state {
            case .shown:
                result += text(of: run.range, in: units)
            case .substituted(let character):
                result.append(character)
            case .replaced(.checkbox(let checkbox)):
                result += checkbox.isChecked ? "☑" : "☐"
            case .replaced, .hidden, .leftOut, .collapsedLine:
                break
            }
        }
        return result
    }

    private static func contentEnd(of line: NSRange, in units: [UInt16]) -> Int {
        var end = NSMaxRange(line)
        if end > line.location, units[end - 1] == 0x0A {
            end -= 1
        }
        if end > line.location, units[end - 1] == 0x0D {
            end -= 1
        }
        return end
    }

    // MARK: Complete markdown

    private struct Marker {
        let range: NSRange
        let needed: Bool
    }

    private struct CutElement {
        let isInlineCode: Bool
        let opening: Marker?
        let closing: Marker?
    }

    // Innermost first
    private static func elementsCut(by selection: NSRange, in markup: VisualMarkup) -> [CutElement] {
        var candidates: [VisualElement] = []
        for element in markup.elements {
            if element.range.location >= NSMaxRange(selection) {
                break
            }
            guard element.kind.isInline, !element.showsSource, element.markerRanges.count >= 2,
                NSMaxRange(element.range) > selection.location,
                NSIntersectionRange(selection, element.contentRange).length > 0
            else {
                continue
            }
            candidates.append(element)
        }
        candidates.sort { $0.range.length < $1.range.length }
        return candidates.compactMap { element in
            guard let opening = element.markerRanges.first, let closing = element.markerRanges.last else {
                return nil
            }
            let cutAtStart = selection.location > opening.location
            let cutAtEnd = NSMaxRange(selection) < NSMaxRange(closing)
            guard cutAtStart || cutAtEnd else {
                return nil
            }
            return CutElement(
                isInlineCode: element.kind == .inlineCode,
                opening: Marker(range: opening, needed: cutAtStart),
                closing: Marker(range: closing, needed: cutAtEnd)
            )
        }
    }

    // MARK: Text

    private static func clamped(_ range: NSRange, length: Int) -> NSRange {
        let start = min(max(range.location, 0), length)
        let end = min(max(NSMaxRange(range), start), length)
        return NSRange(location: start, length: end - start)
    }

    private static func text(of range: NSRange, in units: [UInt16]) -> String {
        let bounded = clamped(range, length: units.count)
        return String(decoding: units[bounded.location..<NSMaxRange(bounded)], as: UTF16.self)
    }
}
