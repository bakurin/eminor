import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    // CommonMark limits
    private static let headingLevels = 1...6
    private static let minFenceLength = 3
    private static let indentedCodeColumns = 4
    private static let maxOrderedMarkerDigits = 9

    mutating func visitHeading(_ heading: Heading) {
        if let range = heading.range {
            addHeadingSpans(level: heading.level, range: range)
        }
        descendInto(heading)
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        if let range = codeBlock.range {
            addCodeBlockSpans(range: range)
        }
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) {
        if let range = blockQuote.range {
            addBlockQuoteSpans(range: range)
        }
        quoteDepth += 1
        descendInto(blockQuote)
        quoteDepth -= 1
    }

    mutating func visitListItem(_ listItem: ListItem) {
        if let range = listItem.range {
            addListItemSpans(range: range)
        }
        descendInto(listItem)
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) {
        if let range = thematicBreak.range {
            addLineSpans(.thematicBreak, range: range, startingAtRange: true)
        }
    }

    // Tables and HTML stay unstyled; overriding with nothing keeps the default visit from descending into them

    mutating func visitTable(_ table: Table) {}

    mutating func visitHTMLBlock(_ html: HTMLBlock) {}

    mutating func visitInlineHTML(_ html: InlineHTML) {}

    // MARK: Positions

    func offset(of location: SourceLocation) -> Int {
        offsets.utf8Offset(line: location.line, column: location.column)
    }

    func lineStart(_ line: Int) -> Int {
        offsets.utf8Offset(line: line, column: 1)
    }

    func lineEnd(_ line: Int) -> Int {
        offsets.utf8Offset(line: line, column: bytes.count + 1)
    }

    func lastLine(of range: SourceRange) -> Int {
        max(range.lowerBound.line, min(range.upperBound.line, offsets.lineCount))
    }

    func byte(at index: Int) -> UInt8? {
        bytes.indices.contains(index) ? bytes[index] : nil
    }

    func isBlank(at index: Int) -> Bool {
        byte(at: index).map(Line.isSpaceOrTab) ?? false
    }

    func skipBlanks(from index: Int, before limit: Int) -> Int {
        var position = index
        while position < limit, isBlank(at: position) {
            position += 1
        }
        return position
    }

    /// Adds `kinds` once per line the range covers, so no span includes a line terminator.
    ///
    /// The first line starts at the range start, or at the line start when `startingAtRange` is false; the last line
    /// ends at the range end.
    mutating func addLineSpans(_ kinds: SpanKinds, range: SourceRange, startingAtRange: Bool) {
        let first = range.lowerBound.line
        let rangeStart = offset(of: range.lowerBound)
        let rangeEnd = offset(of: range.upperBound)
        for line in first...lastLine(of: range) {
            let start = line == first && startingAtRange ? rangeStart : lineStart(line)
            let end = min(rangeEnd, lineEnd(line))
            if start < end {
                spans.append(ByteSpan(range: start..<end, kinds: kinds))
            }
        }
    }

    // MARK: Headings

    private mutating func addHeadingSpans(level: Int, range: SourceRange) {
        let kinds = SpanKinds.heading(level: level)
        let start = offset(of: range.lowerBound)
        var hashEnd = start
        while byte(at: hashEnd) == UInt8(ascii: "#") {
            hashEnd += 1
        }
        let line = range.lowerBound.line
        let isATX =
            Self.headingLevels.contains(hashEnd - start) && (byte(at: hashEnd).map { Self.isBlankOrBreak($0) } ?? true)
        if isATX {
            addATXHeadingSpans(kinds, line: line, start: start, hashEnd: hashEnd)
        } else {
            addSetextHeadingSpans(kinds, range: range)
        }
    }

    private static func isBlankOrBreak(_ byte: UInt8) -> Bool {
        Line.isSpaceOrTab(byte) || byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r")
    }

    private mutating func addATXHeadingSpans(_ kinds: SpanKinds, line: Int, start: Int, hashEnd: Int) {
        let end = lineEnd(line)
        spans.append(ByteSpan(range: start..<end, kinds: kinds))
        spans.append(ByteSpan(range: start..<skipBlanks(from: hashEnd, before: end), kinds: .syntax))

        let closing = trailingRun(of: UInt8(ascii: "#"), endingAt: end, notBefore: hashEnd)
        if !closing.isEmpty, closing.lowerBound > hashEnd, isBlank(at: closing.lowerBound - 1) {
            spans.append(ByteSpan(range: closing, kinds: .syntax))
        }
    }

    // The run of `marker` bytes that ends at `end` once trailing blanks are skipped, without reaching before `floor`
    private func trailingRun(of marker: UInt8, endingAt end: Int, notBefore floor: Int) -> Range<Int> {
        var runEnd = end
        while runEnd > floor, isBlank(at: runEnd - 1) {
            runEnd -= 1
        }
        var runStart = runEnd
        while runStart > floor, byte(at: runStart - 1) == marker {
            runStart -= 1
        }
        return runStart..<runEnd
    }

    private mutating func addSetextHeadingSpans(_ kinds: SpanKinds, range: SourceRange) {
        let first = range.lowerBound.line
        let last = lastLine(of: range)
        guard first < last else {
            return
        }
        for line in (first + 1)...last {
            guard let underlineStart = setextUnderlineStart(line: line) else {
                continue
            }
            for textLine in first..<line {
                let start = textLine == first ? offset(of: range.lowerBound) : lineStart(textLine)
                if start < lineEnd(textLine) {
                    spans.append(ByteSpan(range: start..<lineEnd(textLine), kinds: kinds))
                }
            }
            spans.append(ByteSpan(range: underlineStart..<lineEnd(line), kinds: .syntax))
            return
        }
    }

    // The start of the `===` or `---` run when the line holds nothing else, after any block quote markers
    private func setextUnderlineStart(line: Int) -> Int? {
        let end = lineEnd(line)
        var position = skipBlanks(from: lineStart(line), before: end)
        while byte(at: position) == UInt8(ascii: ">") {
            position = skipBlanks(from: position + 1, before: end)
        }
        guard let marker = byte(at: position), marker == UInt8(ascii: "=") || marker == UInt8(ascii: "-") else {
            return nil
        }
        let start = position
        while byte(at: position) == marker {
            position += 1
        }
        return skipBlanks(from: position, before: end) == end ? start : nil
    }

    // MARK: Code blocks

    private mutating func addCodeBlockSpans(range: SourceRange) {
        let first = range.lowerBound.line
        let last = lastLine(of: range)
        let start = offset(of: range.lowerBound)
        let fence = openingFence(at: start, line: first)
        addLineSpans(.codeBlock, range: range, startingAtRange: fence != nil)
        guard let fence else {
            return
        }
        spans.append(ByteSpan(range: start..<lineEnd(first), kinds: .syntax))
        guard last > first else {
            return
        }
        let closing = trailingRun(
            of: fence.character,
            endingAt: min(offset(of: range.upperBound), lineEnd(last)),
            notBefore: lineStart(last)
        )
        guard closing.count >= fence.length else {
            return
        }
        let prefix = bytes[lineStart(last)..<closing.lowerBound]
        if prefix.allSatisfy({ Line.isSpaceOrTab($0) || $0 == UInt8(ascii: ">") }) {
            spans.append(ByteSpan(range: closing, kinds: .syntax))
        }
    }

    // A fence has at least three backticks or tildes and fewer than four columns of indentation; four or more
    // make the line indented code that merely looks like a fence
    private func openingFence(at start: Int, line: Int) -> (character: UInt8, length: Int)? {
        guard let character = byte(at: start), character == UInt8(ascii: "`") || character == UInt8(ascii: "~") else {
            return nil
        }
        var end = start
        while byte(at: end) == character, end < lineEnd(line) {
            end += 1
        }
        guard end - start >= Self.minFenceLength else {
            return nil
        }
        var indentation = 0
        var position = start
        while position > lineStart(line), isBlank(at: position - 1) {
            position -= 1
            indentation += byte(at: position) == UInt8(ascii: "\t") ? Self.indentedCodeColumns : 1
        }
        return indentation >= Self.indentedCodeColumns ? nil : (character, end - start)
    }

    // MARK: Block quotes

    private mutating func addBlockQuoteSpans(range: SourceRange) {
        let first = range.lowerBound.line
        let rangeStart = offset(of: range.lowerBound)
        let rangeEnd = offset(of: range.upperBound)
        for line in first...lastLine(of: range) {
            let start = lineStart(line)
            let end = min(rangeEnd, lineEnd(line))
            guard start < end else {
                continue
            }
            spans.append(ByteSpan(range: start..<end, kinds: .blockquote))
            let markerPosition = line == first ? rangeStart : quoteMarkerPosition(line: line)
            if byte(at: markerPosition) == UInt8(ascii: ">"), markerPosition < end {
                spans.append(ByteSpan(range: markerPosition..<(markerPosition + 1), kinds: .syntax))
            }
        }
    }

    // The marker of the current quote on a continuation line sits after the markers of the quotes around it; a
    // lazy continuation line has none
    private func quoteMarkerPosition(line: Int) -> Int {
        let end = lineEnd(line)
        var position = lineStart(line)
        for _ in 0..<quoteDepth {
            position = skipBlanks(from: position, before: end)
            guard byte(at: position) == UInt8(ascii: ">") else {
                return end
            }
            position += 1
        }
        return skipBlanks(from: position, before: end)
    }

    // MARK: List items

    // The checkbox is read from the source: swift-markdown reports no checkbox for items inside a block quote
    private mutating func addListItemSpans(range: SourceRange) {
        let start = offset(of: range.lowerBound)
        let end = lineEnd(range.lowerBound.line)
        guard let markerEnd = listMarkerEnd(at: start, before: end) else {
            return
        }
        spans.append(ByteSpan(range: start..<markerEnd, kinds: .listMarker))
        let open = skipBlanks(from: markerEnd, before: end)
        // Five or more blanks after the marker make the content an indented code block, and a task item needs
        // text after its checkbox
        guard open - markerEnd <= Self.indentedCodeColumns, open + 3 < end, byte(at: open) == UInt8(ascii: "["),
            byte(at: open + 2) == UInt8(ascii: "]"), isBlank(at: open + 3), let state = byte(at: open + 1),
            skipBlanks(from: open + 3, before: end) < end
        else {
            return
        }
        let isChecked = state == UInt8(ascii: "x") || state == UInt8(ascii: "X")
        guard isChecked || state == UInt8(ascii: " ") else {
            return
        }
        spans.append(ByteSpan(range: open..<(open + 3), kinds: .taskMarker))
        checkboxes.append(ByteCheckbox(range: open..<(open + 3), isChecked: isChecked))
    }

    // The end of `-`, `+`, `*`, `1.` or `1)` when a blank or the line's end follows
    private func listMarkerEnd(at start: Int, before end: Int) -> Int? {
        guard let first = byte(at: start) else {
            return nil
        }
        var position = start
        if first == UInt8(ascii: "-") || first == UInt8(ascii: "+") || first == UInt8(ascii: "*") {
            position += 1
        } else {
            while let digit = byte(at: position), CharacterClass.isASCIIDigit(digit) {
                position += 1
            }
            guard position > start, position - start <= Self.maxOrderedMarkerDigits, position < end,
                byte(at: position) == UInt8(ascii: ".") || byte(at: position) == UInt8(ascii: ")")
            else {
                return nil
            }
            position += 1
        }
        return position == end || isBlank(at: position) ? position : nil
    }
}
