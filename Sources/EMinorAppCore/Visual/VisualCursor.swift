#if os(macOS)
    import EMinorCore
    import Foundation

    /// Where the cursor may rest in Visual and where a key or a click puts it.
    ///
    /// The cursor never rests between hidden characters, so a hidden marker run is stepped over as a whole. The
    /// answers follow the characters as the model shows them now, with `revealed` as the identities that show their
    /// source; the caller recomputes the reveal after each move, so the markers a cursor has reached are ordinary
    /// text for the next key. Offsets are UTF-16 offsets of `text`.
    public struct VisualCursor {
        /// The way a key moves along the text; vertically, `backward` is up and `forward` is down.
        public enum Direction: Equatable, Sendable {
            case backward
            case forward
        }

        private struct Structure {
            let markup: VisualMarkup
            let index: VisualMarkupIndex
        }

        private let model: VisualModel
        private let text: NSString
        private let revealed: Set<VisualID>

        /// A cursor over `text`, the text the model follows, with the identities that show their source.
        public init(model: VisualModel, text: NSString, revealed: Set<VisualID> = []) {
            self.model = model
            self.text = text
            self.revealed = revealed
        }

        /// Where the cursor starts in a note that opens without a stored position: after the hidden markers the note
        /// starts with.
        public var openingOffset: Int {
            guard model.isCurrent, let display = model.styling?.display else {
                return 0
            }
            return min(display.visibleTextStart, text.length)
        }

        /// Whether the cursor may rest at `offset`: not between two characters that are not drawn.
        public func isRestingPlace(_ offset: Int) -> Bool {
            guard offset > 0, offset < text.length else {
                return offset >= 0 && offset <= text.length
            }
            return !(isDrawnNowhere(offset - 1) && isDrawnNowhere(offset))
        }

        /// The offset a restored cursor takes: after the hidden characters it would be among, and at the first line
        /// of the block when it is on a line the layout leaves out.
        public func settled(restored offset: Int) -> Int {
            var position = min(max(offset, 0), text.length)
            if state(at: position) == .leftOut {
                return blockStart(containingLeftOut: position)
            }
            while position < text.length, state(at: position) == .hidden {
                position += 1
            }
            return position
        }

        /// The offset after one press of `←` (`backward`) or `→` (`forward`), or of the same key with `⇧` when
        /// `extending`.
        ///
        /// A plain press moves one character and skips places where the cursor cannot rest. Going backward into a
        /// table or code block that is not shown as source lands at the end of its last line. Extending crosses a
        /// run of hidden characters together with the visible character after it, in either direction.
        public func moved(from offset: Int, direction: Direction, extending: Bool = false) -> Int {
            let start = min(max(offset, 0), text.length)
            switch direction {
            case .forward:
                return start < text.length ? forward(from: start, extending: extending) : start
            case .backward:
                return start > 0 ? backward(from: start, extending: extending) : start
            }
        }

        /// The offset for a vertical move whose destination the text system proposed.
        ///
        /// Entering a table or code block that is not shown as source lands on its nearest line of content: the header
        /// row or the last row, the first or the last code line at the kept `column`. A destination on a list marker
        /// or on the indentation before it lands at the start of the item's text.
        public func verticalLanding(proposed: Int, direction: Direction, column: Int) -> Int {
            let offset = min(max(proposed, 0), text.length)
            let startOfLine = UTF16Text.lineStart(of: offset, in: text)
            guard let structure = structure(near: NSRange(location: startOfLine, length: offset - startOfLine)) else {
                return offset
            }
            if let landing = blockLanding(offset, direction: direction, column: column, in: structure) {
                return landing
            }
            return itemTextStart(coveringMarkerAt: offset, in: structure) ?? offset
        }

        /// The start of the text of the list item whose marker line holds `proposed`, for a vertical move from
        /// `start` at the start of another item's text, so the cursor goes from item to item at the start of their
        /// text; `nil` when the move does not start there, stays on its line or reaches a line without a marker.
        public func itemTextStart(movingVerticallyFrom start: Int, proposed: Int) -> Int? {
            let origin = min(max(start, 0), text.length)
            let destination = min(max(proposed, 0), text.length)
            let originLine = UTF16Text.lineStart(of: origin, in: text)
            let destinationLine = UTF16Text.lineStart(of: destination, in: text)
            guard originLine != destinationLine, itemTextStart(onLineStartingAt: originLine) == origin else {
                return nil
            }
            return itemTextStart(onLineStartingAt: destinationLine)
        }

        /// The offset a click on the character at `characterRange` puts the cursor at: the nearer side, also next
        /// to hidden markers.
        public func clickLanding(onCharacter characterRange: NSRange, isRightHalf: Bool) -> Int {
            var position = min(max(isRightHalf ? NSMaxRange(characterRange) : characterRange.location, 0), text.length)
            while !isRestingPlace(position) {
                position += isRightHalf ? 1 : -1
            }
            return position
        }

        // MARK: Horizontal moves

        private func forward(from start: Int, extending: Bool) -> Int {
            if extending {
                guard isDrawnNowhere(start) else {
                    return nextBoundary(after: start)
                }
                var position = start
                while position < text.length, isDrawnNowhere(position) {
                    position = nextBoundary(after: position)
                }
                return position < text.length ? nextBoundary(after: position) : position
            }
            var position = nextBoundary(after: start)
            while position < text.length, !isRestingPlace(position) {
                position = nextBoundary(after: position)
            }
            return position
        }

        private func backward(from start: Int, extending: Bool) -> Int {
            var position = previousBoundary(before: start)
            if extending {
                guard isDrawnNowhere(position) else {
                    return position
                }
                while position > 0, isDrawnNowhere(position - 1) {
                    position = previousBoundary(before: position)
                }
                return position > 0 ? previousBoundary(before: position) : position
            }
            if let edge = lastLineEnd(ofBlockLeftOutAt: position), edge < start {
                return edge
            }
            while position > 0, !isRestingPlace(position) {
                position = previousBoundary(before: position)
            }
            return position
        }

        private func nextBoundary(after offset: Int) -> Int {
            NSMaxRange(text.rangeOfComposedCharacterSequence(at: offset))
        }

        private func previousBoundary(before offset: Int) -> Int {
            text.rangeOfComposedCharacterSequence(at: offset - 1).location
        }

        // MARK: Blocks

        private func lastLineEnd(ofBlockLeftOutAt offset: Int) -> Int? {
            switch state(at: offset) {
            case .leftOut, .collapsedLine:
                break
            default:
                return nil
            }
            guard let structure = structure(near: NSRange(location: offset, length: 0)),
                let block = leftOutBlock(containing: offset, in: structure), let last = block.lineRanges.last
            else {
                return nil
            }
            return UTF16Text.contentEnd(of: last, in: text)
        }

        private func blockStart(containingLeftOut offset: Int) -> Int {
            if let structure = structure(near: NSRange(location: offset, length: 0)),
                let block = leftOutBlock(containing: offset, in: structure), let first = block.lineRanges.first
            {
                return first.location
            }
            var position = offset
            while position > 0, state(at: position - 1) == .leftOut {
                position -= 1
            }
            return position
        }

        private func leftOutBlock(containing offset: Int, in structure: Structure) -> VisualBlock? {
            for index in structure.index.blockIndices(
                touching: NSRange(location: offset, length: 0),
                in: structure.markup
            ) {
                let block = structure.markup.blocks[index]
                guard !block.showsSource, !revealed.contains(block.id), contains(offset, in: block) else {
                    continue
                }
                switch block.kind {
                case .table, .code:
                    return block
                case .quote, .list:
                    continue
                }
            }
            return nil
        }

        private func contains(_ offset: Int, in block: VisualBlock) -> Bool {
            guard let first = block.lineRanges.first, let last = block.lineRanges.last else {
                return false
            }
            if offset < first.location {
                return false
            }
            if offset < NSMaxRange(last) {
                return true
            }
            return offset == NSMaxRange(last) && !UTF16Text.endsWithLineBreak(last, in: text)
        }

        private func blockLanding(_ offset: Int, direction: Direction, column: Int, in structure: Structure) -> Int? {
            guard let block = leftOutBlock(containing: offset, in: structure) else {
                return nil
            }
            switch block.kind {
            case .table:
                guard let table = structure.markup.tables.first(where: { $0.blockID == block.id }) else {
                    return nil
                }
                let row = direction == .forward ? table.cells.first : table.cells.last
                return row?.first?.sourceRange.location
            case .code(let isClosed):
                let lines = block.lineRanges
                guard lines.count >= (isClosed ? 3 : 2) else {
                    return lines.first?.location
                }
                let line = direction == .forward ? lines[1] : lines[isClosed ? lines.count - 2 : lines.count - 1]
                return min(line.location + max(column, 0), UTF16Text.contentEnd(of: line, in: text))
            case .quote, .list:
                return nil
            }
        }

        // MARK: List items

        private func itemTextStart(coveringMarkerAt offset: Int, in structure: Structure) -> Int? {
            let startOfLine = UTF16Text.lineStart(of: offset, in: text)
            let range = NSRange(location: startOfLine, length: UTF16Text.lineEnd(of: offset, in: text) - startOfLine)
            for index in structure.index.elementIndices(touching: range, in: structure.markup) {
                guard let textStart = structure.markup.elements[index].textStart, textStart > offset,
                    UTF16Text.lineStart(of: textStart, in: text) == startOfLine
                else {
                    continue
                }
                return textStart
            }
            return nil
        }

        private func itemTextStart(onLineStartingAt startOfLine: Int) -> Int? {
            let range = NSRange(
                location: startOfLine,
                length: UTF16Text.lineEnd(of: startOfLine, in: text) - startOfLine
            )
            guard let structure = structure(near: range) else {
                return nil
            }
            for index in structure.index.elementIndices(touching: range, in: structure.markup) {
                if let textStart = structure.markup.elements[index].textStart,
                    UTF16Text.lineStart(of: textStart, in: text) == startOfLine
                {
                    return textStart
                }
            }
            return nil
        }

        // MARK: Text

        private func state(at offset: Int) -> CharacterState {
            guard offset >= 0, offset < text.length else {
                return .shown
            }
            return model.state(at: offset, revealed: revealed)
        }

        private func isDrawnNowhere(_ offset: Int) -> Bool {
            switch state(at: offset) {
            case .hidden, .leftOut, .collapsedLine:
                true
            case .shown, .substituted, .replaced:
                false
            }
        }

        private func structure(near range: NSRange) -> Structure? {
            guard let markup = model.markupMatchingText(for: range), let index = model.base?.index else {
                return nil
            }
            return Structure(markup: markup, index: index)
        }
    }
#endif
