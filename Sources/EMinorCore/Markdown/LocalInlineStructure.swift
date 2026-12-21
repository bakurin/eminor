import Foundation

// Finds the inline elements around a selection by parsing only a bounded slice of the note with the parser the
// display uses, so the answer agrees with the display whatever the size of the note.
enum LocalInlineStructure {
    // The most the parsed text may hold, so no note shape makes the parse as large as the note
    static let maxSliceBytes = 32 * 1024

    // The inline elements of the blocks that hold the lines of `selection`, in the body's UTF-16 offsets; `nil` when
    // the selection's own lines exceed the cap. A selection inside code or outside the body gives no elements.
    static func elements(around selection: NSRange, body: String) -> [VisualElement]? {
        guard let slice = slice(around: selection, body: body) else {
            return nil
        }
        guard !slice.text.isEmpty else {
            return []
        }
        let styling = MarkdownStyler().style(slice.text)
        return styling.visual.elements.compactMap { element in
            guard element.kind.isInline, NSMaxRange(element.range) <= slice.bodyLength else {
                return nil
            }
            return slice.mapped(element)
        }
    }

    // The text to parse for `selection`; an empty slice when there is nothing to parse, `nil` when the selection's
    // lines exceed the cap.
    static func slice(around selection: NSRange, body: String) -> ParseSlice? {
        let length = body.utf16.count
        let location = min(max(selection.location, 0), length)
        let selected = NSRange(location: location, length: min(max(selection.length, 0), length - location))
        let lastOffset = selected.length > 0 ? location + selected.length - 1 : location
        let document = LineStructure.scan(body, through: lastOffset, stopsAfterBlock: true)
        guard let first = document.lineIndex(containing: location),
            let last = document.lineIndex(containing: lastOffset), first <= last,
            !(first...last).allSatisfy({ document.lines[$0].role.isLiteral })
        else {
            return ParseSlice.empty
        }
        let top = top(of: first, in: document)
        let bottom = bottom(of: last, in: document)
        guard let lines = lineRange(first: first, last: last, top: top, bottom: bottom, in: document) else {
            return nil
        }
        return ParseSlice(body: body, document: document, lines: lines)
    }

    private static func top(of index: Int, in document: LineStructure.Document) -> Int {
        var top = index
        if let block = document.codeBlock(around: index) {
            top = block.lines.lowerBound
        } else if let table = document.tableBounds(around: index) {
            top = table.lowerBound
        }
        while top > 0, document.lines[top].role.joinsBlockAbove {
            top -= 1
        }
        return top
    }

    private static func bottom(of index: Int, in document: LineStructure.Document) -> Int {
        var bottom = index
        if let block = document.codeBlock(around: index) {
            bottom = block.lines.upperBound
        } else if let table = document.tableBounds(around: index) {
            bottom = table.upperBound
        }
        while bottom + 1 < document.lines.count, document.lines[bottom + 1].role.joinsBlockAbove {
            bottom += 1
        }
        return bottom
    }

    // Grows from the selection's lines towards the blocks' bounds, one line each way in turn, while the cap allows
    private static func lineRange(
        first: Int,
        last: Int,
        top: Int,
        bottom: Int,
        in document: LineStructure.Document
    ) -> ClosedRange<Int>? {
        func size(_ index: Int) -> Int {
            document.lines[index].utf8End - document.lines[index].utf8Start
        }
        var total = (first...last).reduce(0) { $0 + size($1) }
        guard total <= maxSliceBytes else {
            return nil
        }
        var lower = first
        var upper = last
        var canGrowUp = lower > top
        var canGrowDown = upper < bottom
        while canGrowUp || canGrowDown {
            if canGrowUp {
                if total + size(lower - 1) <= maxSliceBytes {
                    lower -= 1
                    total += size(lower)
                    canGrowUp = lower > top
                } else {
                    canGrowUp = false
                }
            }
            if canGrowDown {
                if total + size(upper + 1) <= maxSliceBytes {
                    upper += 1
                    total += size(upper)
                    canGrowDown = upper < bottom
                } else {
                    canGrowDown = false
                }
            }
        }
        return lower...upper
    }
}
