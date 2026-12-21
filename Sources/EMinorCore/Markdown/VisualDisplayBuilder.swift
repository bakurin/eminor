import Foundation

/// Reads a markup and the body it came from into the segments of a `VisualDisplay`.
struct VisualDisplayBuilder {
    private static let bulletCharacters: [Character] = ["•", "◦", "▪"]

    private let markup: VisualMarkup
    private let utf16: String.UTF16View
    let length: Int

    init(markup: VisualMarkup, body: String) {
        self.markup = markup
        var native = body
        native.makeContiguousUTF8()
        self.utf16 = native.utf16
        self.length = native.utf16.count
    }

    /// Sorted, non-overlapping segments. Blocks come first and win; an element's marker that touches a block's
    /// left-out lines or a source-only range is not hidden, so source that is always shown stays whole.
    func segments() -> [VisualDisplay.Segment] {
        var blockSegments: [VisualDisplay.Segment] = []
        var blocked = markup.sourceOnly
        for block in markup.blocks where !block.showsSource {
            switch block.kind {
            case .table:
                blockSegments += tableSegments(of: block)
                if let first = block.lineRanges.first, let last = block.lineRanges.last {
                    blocked.append(NSRange(location: first.location, length: NSMaxRange(last) - first.location))
                }
            case .code:
                let leftOut = codeSegments(of: block)
                blockSegments += leftOut
                blocked += leftOut.map(\.range)
            case .quote, .list:
                break
            }
        }
        blockSegments.sort { $0.range.location < $1.range.location }
        blocked = Self.union(of: blocked)

        var all = blockSegments
        for element in markup.elements where !element.showsSource {
            for segment in elementSegments(of: element)
            where !Self.intersects(segment.range, sortedRanges: blocked) {
                all.append(segment)
            }
        }
        all.sort { $0.range.location < $1.range.location }

        var result: [VisualDisplay.Segment] = []
        result.reserveCapacity(all.count)
        for segment in all where segment.range.length > 0 {
            if let last = result.last, segment.range.location < NSMaxRange(last.range) {
                continue
            }
            result.append(segment)
        }
        return result
    }

    static func visibleTextStart(markup: VisualMarkup, segments: [VisualDisplay.Segment], length: Int) -> Int {
        var position = 0
        while position < length {
            if let start = structureStart(at: position, in: markup) {
                return start
            }
            guard let segment = segment(at: position, in: segments) else {
                return position
            }
            position = max(segment.resume, NSMaxRange(segment.range))
        }
        return min(position, length)
    }

    // MARK: Blocks

    private func tableSegments(of block: VisualBlock) -> [VisualDisplay.Segment] {
        guard block.lineRanges.count >= 2, let first = block.lineRanges.first else {
            return []
        }
        var result: [VisualDisplay.Segment] = []
        let gridEnd = first.location + 1
        result.append(
            VisualDisplay.Segment(
                range: NSRange(location: first.location, length: 1),
                state: .replaced(.grid(block.id)),
                owner: block.id,
                resume: gridEnd
            )
        )
        let contentEnd = lineContentEnd(of: first)
        if contentEnd > gridEnd {
            result.append(
                VisualDisplay.Segment(
                    range: NSRange(location: gridEnd, length: contentEnd - gridEnd),
                    state: .hidden,
                    owner: block.id,
                    resume: contentEnd
                )
            )
        }
        result += leftOutSegments(lines: block.lineRanges.dropFirst(), of: block, collapsesLast: true)
        return result
    }

    private func codeSegments(of block: VisualBlock) -> [VisualDisplay.Segment] {
        guard case .code(let isClosed) = block.kind, block.lineRanges.count >= (isClosed ? 3 : 2) else {
            return []
        }
        var result = leftOutSegments(lines: [openingFenceRange(of: block)], of: block, collapsesLast: false)
        if isClosed {
            result += leftOutSegments(lines: block.lineRanges.suffix(1), of: block, collapsesLast: true)
        }
        return result
    }

    // A fence opened on a list item's own line leaves the item's marker out of the block
    private func openingFenceRange(of block: VisualBlock) -> NSRange {
        let line = block.lineRanges[0]
        var position = line.location
        var hasItemMarker = false
        while position < NSMaxRange(line), let character = unit(at: position), character != 0x60, character != 0x7E {
            if character != 0x20, character != 0x09, character != 0x3E {
                hasItemMarker = true
            }
            position += 1
        }
        guard hasItemMarker, position < NSMaxRange(line) else {
            return line
        }
        return NSRange(location: position, length: NSMaxRange(line) - position)
    }

    private func leftOutSegments(lines: ArraySlice<NSRange>, of block: VisualBlock, collapsesLast: Bool)
        -> [VisualDisplay.Segment]
    {
        guard let last = lines.last, let first = lines.first else {
            return []
        }
        let collapsesLastLine = collapsesLast && block.isLastInNote && lineContentEnd(of: last) < NSMaxRange(last)
        let leftOutEnd = collapsesLastLine ? last.location : NSMaxRange(last)
        var result: [VisualDisplay.Segment] = []
        if leftOutEnd > first.location {
            result.append(
                VisualDisplay.Segment(
                    range: NSRange(location: first.location, length: leftOutEnd - first.location),
                    state: .leftOut,
                    owner: block.id,
                    resume: leftOutEnd
                )
            )
        }
        if collapsesLastLine {
            result.append(
                VisualDisplay.Segment(range: last, state: .collapsedLine, owner: block.id, resume: NSMaxRange(last))
            )
        }
        return result
    }

    // MARK: Elements

    private func elementSegments(of element: VisualElement) -> [VisualDisplay.Segment] {
        let resume = element.textStart
        var symbol: CharacterState?
        switch element.kind {
        case .bulletItem(let level):
            let index = (level - 1) % Self.bulletCharacters.count
            symbol = .substituted(Self.bulletCharacters[max(index, 0)])
        case .taskItem(_, let checkbox):
            symbol = .replaced(.checkbox(checkbox))
        case .image:
            symbol = .replaced(.image)
        default:
            break
        }
        var result: [VisualDisplay.Segment] = []
        for (index, marker) in element.markerRanges.enumerated() where marker.length > 0 {
            let markerResume = max(resume ?? 0, NSMaxRange(marker))
            var hiddenStart = marker.location
            if index == 0, let symbol {
                result.append(
                    VisualDisplay.Segment(
                        range: NSRange(location: marker.location, length: 1),
                        state: symbol,
                        owner: element.id,
                        resume: markerResume
                    )
                )
                hiddenStart += 1
            }
            if NSMaxRange(marker) > hiddenStart {
                result.append(
                    VisualDisplay.Segment(
                        range: NSRange(location: hiddenStart, length: NSMaxRange(marker) - hiddenStart),
                        state: .hidden,
                        owner: element.id,
                        resume: markerResume
                    )
                )
            }
        }
        return result
    }

    // MARK: Text

    private func unit(at offset: Int) -> UInt16? {
        guard offset >= 0, offset < length else {
            return nil
        }
        return utf16[utf16.index(utf16.startIndex, offsetBy: offset)]
    }

    private func lineContentEnd(of line: NSRange) -> Int {
        var end = NSMaxRange(line)
        if end > line.location, unit(at: end - 1) == 0x0A {
            end -= 1
        }
        if end > line.location, unit(at: end - 1) == 0x0D {
            end -= 1
        }
        return end
    }

    // MARK: Lookups

    private static func union(of ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = result.last, range.location <= NSMaxRange(last) {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }

    private static func intersects(_ range: NSRange, sortedRanges: [NSRange]) -> Bool {
        var low = 0
        var high = sortedRanges.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(sortedRanges[middle]) <= range.location {
                low = middle + 1
            } else {
                high = middle
            }
        }
        guard low < sortedRanges.count else {
            return false
        }
        return sortedRanges[low].location < NSMaxRange(range)
    }

    private static func segment(at offset: Int, in segments: [VisualDisplay.Segment]) -> VisualDisplay.Segment? {
        var low = 0
        var high = segments.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(segments[middle].range) <= offset {
                low = middle + 1
            } else {
                high = middle
            }
        }
        guard low < segments.count, segments[low].range.location <= offset else {
            return nil
        }
        return segments[low]
    }

    private static func structureStart(at position: Int, in markup: VisualMarkup) -> Int? {
        for block in markup.blocks {
            guard let first = block.lineRanges.first, first.location <= position else {
                break
            }
            guard first.location == position, !block.showsSource else {
                continue
            }
            switch block.kind {
            case .table:
                if let table = markup.tables.first(where: { $0.blockID == block.id }),
                    let cell = table.cells.first?.first
                {
                    return cell.sourceRange.location
                }
            case .code(let isClosed):
                if block.lineRanges.count >= (isClosed ? 3 : 2) {
                    return block.lineRanges[1].location
                }
            case .quote, .list:
                continue
            }
        }
        for element in markup.elements {
            guard element.range.location <= position else {
                break
            }
            if element.range.location == position, element.kind == .thematicBreak {
                return position
            }
        }
        return nil
    }
}
