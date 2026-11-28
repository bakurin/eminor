import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    // CommonMark limit
    private static let minFenceLength = 3

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        if let range = codeBlock.range {
            addCodeBlockSpans(codeBlock, range: range)
        }
    }

    private mutating func addCodeBlockSpans(_ codeBlock: CodeBlock, range: SourceRange) {
        let first = range.lowerBound.line
        let last = lastLine(of: range)
        let start = offset(of: range.lowerBound)
        guard let fence = fence(of: codeBlock, at: start, line: first) else {
            addLineSpans(.codeBlock, range: range, startingAtRange: false)
            return
        }
        spans.append(ByteSpan(range: start..<lineEnd(first), kinds: .syntax))

        // The parser's content lines decide where the block ends; the range can reach into the line after a
        // container that closes the block
        let codeLines = Array(LineIterator(codeBlock.code[...]))
        let contentLineCount = codeLines.count
        let rangeEnd = offset(of: range.upperBound)
        let lastContentLine = min(first + contentLineCount, last)
        for line in first...lastContentLine {
            addCodeBlockLine(line, firstLine: first, rangeStart: start, rangeEnd: rangeEnd)
        }
        addHighlightSpans(codeBlock, codeLines, firstContentLine: first + 1, lastContentLine: lastContentLine)
        let closingLine = first + contentLineCount + 1
        guard closingLine <= last else {
            return
        }
        let closing = trailingRun(
            of: fence.character,
            endingAt: min(rangeEnd, lineEnd(closingLine)),
            notBefore: lineStart(closingLine)
        )
        guard closing.count >= fence.length else {
            return
        }
        let prefix = bytes[lineStart(closingLine)..<closing.lowerBound]
        if prefix.allSatisfy({ Line.isSpaceOrTab($0) || $0 == UInt8(ascii: ">") }) {
            addCodeBlockLine(closingLine, firstLine: first, rangeStart: start, rangeEnd: rangeEnd)
            spans.append(ByteSpan(range: closing, kinds: .syntax))
        }
    }

    // The parser's code lines tell where each line's code starts, so container prefixes and the fence's
    // indentation are never highlighted
    private mutating func addHighlightSpans(
        _ codeBlock: CodeBlock,
        _ codeLines: [Line],
        firstContentLine: Int,
        lastContentLine: Int
    ) {
        guard let language = Self.language(of: codeBlock) else {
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

    private static func language(of codeBlock: CodeBlock) -> CodeLanguage? {
        guard let info = codeBlock.language else {
            return nil
        }
        let word = info.utf8.prefix { !Line.isSpaceOrTab($0) && $0 != UInt8(ascii: "{") }
        return CodeLanguage.named(ArraySlice(word))
    }

    private mutating func addCodeBlockLine(_ line: Int, firstLine: Int, rangeStart: Int, rangeEnd: Int) {
        let start = line == firstLine ? rangeStart : lineStart(line)
        let end = min(rangeEnd, lineEnd(line))
        if start < end {
            spans.append(ByteSpan(range: start..<end, kinds: .codeBlock))
        }
    }

    // A block with an info string is fenced even where the byte check misses its fence (after a tab or deep list
    // indentation); the parser puts the range start at the fence there
    private func fence(of codeBlock: CodeBlock, at start: Int, line: Int) -> (character: UInt8, length: Int)? {
        if let fence = openingFence(at: start, line: line) {
            return fence
        }
        return codeBlock.language != nil ? fenceRun(at: start, line: line) : nil
    }

    // A fence has at least three backticks or tildes and fewer than four columns of indentation; four or more
    // make the line indented code that merely looks like a fence
    private func openingFence(at start: Int, line: Int) -> (character: UInt8, length: Int)? {
        guard let run = fenceRun(at: start, line: line), run.length >= Self.minFenceLength else {
            return nil
        }
        var indentation = 0
        var position = start
        while position > lineStart(line), isBlank(at: position - 1) {
            position -= 1
            indentation += byte(at: position) == UInt8(ascii: "\t") ? Self.indentedCodeColumns : 1
        }
        return indentation >= Self.indentedCodeColumns ? nil : run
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
