import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    // CommonMark limit
    private static let minFenceLength = 3

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        markCovered(codeBlock.range)
        if let range = codeBlock.range {
            addCodeBlockSpans(codeBlock, range: range)
        }
    }

    private mutating func addCodeBlockSpans(_ codeBlock: CodeBlock, range: SourceRange) {
        let first = range.lowerBound.line
        let last = lastLine(of: range)
        let start = offset(of: range.lowerBound)
        let codeLines = Array(LineIterator(codeBlock.code[...]))
        guard let fence = fence(of: codeBlock, codeLines, at: start, line: first) else {
            addLineSpans(.codeBlock, range: range, startingAtRange: false)
            addSourceOnly(range: start..<min(lineEnd(lastContentLine(of: range)), bytes.count))
            return
        }
        spans.append(ByteSpan(range: start..<lineEnd(first), kinds: .syntax))

        // The parser's content lines decide where the block ends; the range can reach into the line after a
        // container that closes the block
        let contentLineCount = codeLines.count
        let rangeEnd = offset(of: range.upperBound)
        let lastContentLine = min(first + contentLineCount, last)
        for line in first...lastContentLine {
            addCodeBlockLine(line, firstLine: first, rangeStart: start, rangeEnd: rangeEnd)
        }
        addHighlightSpans(codeBlock, codeLines, firstContentLine: first + 1, lastContentLine: lastContentLine)
        let closingLine = first + contentLineCount + 1
        let isClosed = addClosingFence(
            fence,
            line: closingLine,
            lastLine: last,
            openingLine: first,
            rangeStart: start,
            rangeEnd: rangeEnd
        )
        let blockLastLine = isClosed ? closingLine : lastContentLine
        blocks.append(
            ByteBlock(
                kind: .code(isClosed: isClosed),
                lines: (first...blockLastLine).map { lineStart($0)..<lineStart($0 + 1) },
                showsSource: contentLineCount == 0
            )
        )
    }

    private mutating func addClosingFence(
        _ fence: (character: UInt8, length: Int),
        line closingLine: Int,
        lastLine last: Int,
        openingLine first: Int,
        rangeStart start: Int,
        rangeEnd: Int
    ) -> Bool {
        guard closingLine <= last else {
            return false
        }
        let closing = trailingRun(
            of: fence.character,
            endingAt: min(rangeEnd, lineEnd(closingLine)),
            notBefore: lineStart(closingLine)
        )
        guard closing.count >= fence.length else {
            return false
        }
        let prefix = bytes[lineStart(closingLine)..<closing.lowerBound]
        // Fenced code has no lazy continuation, so a closing fence repeats every quote marker of the opening one;
        // a line with fewer is past the quote that closed the block
        let isInsideOpeningQuote = quoteDepth(prefix) == quoteDepth(bytes[lineStart(first)..<start])
        guard isInsideOpeningQuote, prefix.allSatisfy({ Line.isSpaceOrTab($0) || $0 == UInt8(ascii: ">") }) else {
            return false
        }
        addCodeBlockLine(closingLine, firstLine: first, rangeStart: start, rangeEnd: rangeEnd)
        spans.append(ByteSpan(range: closing, kinds: .syntax))
        return true
    }

    // The parser's code lines tell where each line's code starts, so container prefixes and the fence's
    // indentation are never highlighted
    private mutating func addHighlightSpans(
        _ codeBlock: CodeBlock,
        _ codeLines: [Line],
        firstContentLine: Int,
        lastContentLine: Int
    ) {
        guard let language = CodeLanguage(codeBlock: codeBlock) else {
            return
        }
        var lineRanges: [Range<Int>] = []
        for (line, codeLine) in zip(firstContentLine..<(lastContentLine + 1), codeLines) {
            let end = lineEnd(line)
            // The bound keeps a range inside its line even if the parser's code line disagrees with the bytes
            let length = min(codeLine.content.utf8.drop(while: Line.isSpaceOrTab).count, end - lineStart(line))
            lineRanges.append((end - length)..<end)
        }
        let tokens = CodeHighlighter(language: language).tokens(in: bytes, lines: lineRanges)
        spans.append(contentsOf: tokens.map { ByteSpan(range: $0.range, kinds: $0.kind.union(.codeBlock)) })
    }

    private mutating func addCodeBlockLine(_ line: Int, firstLine: Int, rangeStart: Int, rangeEnd: Int) {
        let start = line == firstLine ? rangeStart : lineStart(line)
        let end = min(rangeEnd, lineEnd(line))
        if start < end {
            spans.append(ByteSpan(range: start..<end, kinds: .codeBlock))
        }
    }

    // Columns before a fence count from the container's content column, which the bytes do not reveal after a tab
    // or deep list indentation. The parser does: an indented block's first code line is the line that looks like
    // a fence, while a fenced block's code starts on the next line. Only a fenced block whose first content line
    // repeats its fence, indented as code, looks the same both ways
    private func fence(
        of codeBlock: CodeBlock,
        _ codeLines: [Line],
        at start: Int,
        line: Int
    ) -> (character: UInt8, length: Int)? {
        guard let run = fenceRun(at: start, line: line) else {
            return nil
        }
        if codeBlock.language != nil {
            return run
        }
        guard run.length >= Self.minFenceLength else {
            return nil
        }
        let firstCode = codeLines.first.map { $0.content.utf8.drop(while: Line.isSpaceOrTab) }
        if let firstCode, firstCode.elementsEqual(bytes[start..<lineEnd(line)]) {
            return hasFewerThanIndentedCodeColumns(before: start, line: line) ? run : nil
        }
        return run
    }

    private func hasFewerThanIndentedCodeColumns(before start: Int, line: Int) -> Bool {
        var indentation = 0
        var position = start
        while position > lineStart(line), isBlank(at: position - 1) {
            position -= 1
            indentation += byte(at: position) == UInt8(ascii: "\t") ? Self.indentedCodeColumns : 1
        }
        return indentation < Self.indentedCodeColumns
    }

    private func quoteDepth(_ prefix: ArraySlice<UInt8>) -> Int {
        prefix.count { $0 == UInt8(ascii: ">") }
    }

    private func fenceRun(at start: Int, line: Int) -> (character: UInt8, length: Int)? {
        guard let character = byte(at: start), character == UInt8(ascii: "`") || character == UInt8(ascii: "~") else {
            return nil
        }
        var end = start
        while end < lineEnd(line), byte(at: end) == character {
            end += 1
        }
        return (character, end - start)
    }
}
