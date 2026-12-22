import Foundation
import Markdown

extension MarkdownDocumentParser {
    // The parser decides what is a setext heading, so its own headings find the lone dashes. Each one is replaced by a
    // byte that is plain text, which keeps the columns, and the text is parsed again: the dash may have hidden another
    // underline below it, which the next parse finds
    static func documentReadingLoneDashAsText(_ parseable: [UInt8], offsets: TextOffsets) -> Document {
        var bytes = parseable
        var document = parse(bytes)
        guard hasLoneDashLine(bytes) else {
            return document
        }
        while true {
            let dashes = loneDashUnderlines(in: document, bytes: bytes, offsets: offsets)
            guard !dashes.isEmpty else {
                return document
            }
            for dash in dashes {
                bytes[dash] = UInt8(ascii: ".")
            }
            document = parse(bytes)
        }
    }

    // Most notes have no such line, and this pass costs far less than walking the document
    static func hasLoneDashLine(_ bytes: [UInt8]) -> Bool {
        var index = 0
        while index < bytes.count {
            while index < bytes.count, Line.isSpaceOrTab(bytes[index]) || bytes[index] == UInt8(ascii: ">") {
                index += 1
            }
            var isLoneDash = index < bytes.count && bytes[index] == UInt8(ascii: "-")
            if isLoneDash {
                index += 1
                while index < bytes.count, Line.isSpaceOrTab(bytes[index]) {
                    index += 1
                }
                isLoneDash =
                    index == bytes.count || bytes[index] == UInt8(ascii: "\n") || bytes[index] == UInt8(ascii: "\r")
            }
            if isLoneDash {
                return true
            }
            while index < bytes.count, bytes[index] != UInt8(ascii: "\n") {
                index += 1
            }
            index += 1
        }
        return false
    }

    // The offsets of the `-` of every level-2 setext heading whose underline is that one dash, and of the lone dashes
    // on the lines right below it with the same prefix, which would underline the text in turn
    static func loneDashUnderlines(in document: Document, bytes: [UInt8], offsets: TextOffsets) -> [Int] {
        var finder = LoneDashFinder(bytes: bytes, offsets: offsets)
        finder.visit(document)
        return finder.dashes
    }

    private struct LoneDashFinder: MarkupWalker {
        let bytes: [UInt8]
        let offsets: TextOffsets
        var dashes: [Int] = []

        mutating func visitHeading(_ heading: Heading) {
            guard heading.level == 2, let range = heading.range else {
                return
            }
            let last = max(range.lowerBound.line, min(range.upperBound.line, offsets.lineCount))
            guard range.lowerBound.line < last,
                var line = ((range.lowerBound.line + 1)...last).first(where: { dashRun(onLine: $0) != nil }),
                let run = dashRun(onLine: line), run.count == 1
            else {
                return
            }
            dashes.append(run.lowerBound)
            let prefix = bytes[lineStart(line)..<run.lowerBound]
            line += 1
            while line <= offsets.lineCount, let next = dashRun(onLine: line), next.count == 1,
                bytes[lineStart(line)..<next.lowerBound] == prefix
            {
                dashes.append(next.lowerBound)
                line += 1
            }
        }

        private func lineStart(_ line: Int) -> Int {
            offsets.utf8Offset(line: line, column: 1)
        }

        // The run of `-` on a line that holds only blanks and quote markers before it and blanks after it
        private func dashRun(onLine line: Int) -> Range<Int>? {
            let end = offsets.utf8Offset(line: line, column: bytes.count + 1)
            var position = skipBlanks(from: lineStart(line), before: end)
            while position < end, bytes[position] == UInt8(ascii: ">") {
                position = skipBlanks(from: position + 1, before: end)
            }
            let start = position
            while position < end, bytes[position] == UInt8(ascii: "-") {
                position += 1
            }
            guard position > start, skipBlanks(from: position, before: end) == end else {
                return nil
            }
            return start..<position
        }

        private func skipBlanks(from start: Int, before end: Int) -> Int {
            var position = start
            while position < end, Line.isSpaceOrTab(bytes[position]) {
                position += 1
            }
            return position
        }
    }
}
