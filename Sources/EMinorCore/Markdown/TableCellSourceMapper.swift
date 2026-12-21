import Foundation
import Markdown

// The positions of text nodes inside a table are not reliable, the ones of a standalone paragraph are, so each cell is
// parsed on its own
struct TableCellSourceMapper: MarkupWalker {
    private static let maxEntityLength = 32
    private static let inlineGuard = "\u{A0}"

    let bytes: [UInt8]
    let offsets: TextOffsets
    // One UTF-8 offset per UTF-16 unit of the displayed text
    private(set) var mapped: [Int] = []
    private var position = 0

    // One UTF-16 offset per UTF-16 unit of `displayed`, plus the end of the source
    static func utf16Offsets(of displayed: String, inSource cellSource: String) -> [Int] {
        // The guard keeps a cell that starts like a block (`- a`, `# a`, `1. a`) an inline run; a no-break space is
        // whitespace to emphasis rules and not indentation to block rules
        let guardedSource = MarkdownDocumentParser.source(of: Self.inlineGuard + cellSource)
        let guarded =
            MarkdownDocumentParser.withDocument(guardedSource) { document -> [Int] in
                var mapper = TableCellSourceMapper(bytes: guardedSource.bytes, offsets: guardedSource.offsets)
                mapper.visit(document)
                return mapper.mapped
            } ?? []
        let guardWidth = Self.inlineGuard.utf8.count
        let bytesOffsets = guarded.dropFirst(Self.inlineGuard.utf16.count).map { max($0 - guardWidth, 0) }
        let source = MarkdownDocumentParser.source(of: cellSource)
        let expected = displayed.utf16.count
        var fitted = Array(bytesOffsets.prefix(expected))
        fitted.append(contentsOf: Array(repeating: source.bytes.count, count: expected - fitted.count))
        fitted.append(source.bytes.count)
        let sorted = Set(fitted).sorted()
        let converted = source.offsets.utf16Offsets(forSortedUTF8Offsets: sorted)
        let utf16Offset = Dictionary(uniqueKeysWithValues: zip(sorted, converted))
        return fitted.map { utf16Offset[$0] ?? 0 }
    }

    init(bytes: [UInt8], offsets: TextOffsets) {
        self.bytes = bytes
        self.offsets = offsets
    }

    mutating func visitText(_ text: Text) {
        guard let range = byteRange(of: text) else {
            recordUnplaced(text.string)
            return
        }
        record(text.string, from: range.lowerBound, before: range.upperBound)
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        guard let range = byteRange(of: inlineCode) else {
            recordUnplaced(inlineCode.code)
            return
        }
        var ticks = 0
        while range.lowerBound + ticks < range.upperBound, bytes[range.lowerBound + ticks] == UInt8(ascii: "`") {
            ticks += 1
        }
        var start = range.lowerBound + ticks
        // A code span drops one blank from each end when both ends have one
        if start < range.upperBound, bytes[start] == UInt8(ascii: " "), inlineCode.code.first != " " {
            start += 1
        }
        record(inlineCode.code, from: start, before: max(start, range.upperBound - ticks))
    }

    mutating func visitInlineHTML(_ html: InlineHTML) {
        guard let range = byteRange(of: html) else {
            recordUnplaced(html.rawHTML)
            return
        }
        record(html.rawHTML, from: range.lowerBound, before: range.upperBound)
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) {
        recordUnplaced(PreviewDocument.lineBreak)
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) {
        recordUnplaced(PreviewDocument.lineBreak)
    }

    private func byteRange(of markup: Markup) -> Range<Int>? {
        guard let range = markup.range else {
            return nil
        }
        let lower = min(offsets.utf8Offset(line: range.lowerBound.line, column: range.lowerBound.column), bytes.count)
        let upper = min(offsets.utf8Offset(line: range.upperBound.line, column: range.upperBound.column), bytes.count)
        return lower..<max(lower, upper)
    }

    private mutating func recordUnplaced(_ displayed: String) {
        mapped.append(contentsOf: Array(repeating: position, count: displayed.utf16.count))
    }

    // A displayed character is the source character at the same place, once the escapes and entities, which are
    // longer in the source than as displayed, are accounted for
    private mutating func record(_ displayed: String, from start: Int, before limit: Int) {
        var cursor = start
        for scalar in displayed.unicodeScalars {
            if cursor + 1 < limit, bytes[cursor] == UInt8(ascii: "\\"), UInt32(bytes[cursor + 1]) == scalar.value {
                cursor += 1
            }
            let width = UTF16.width(scalar)
            mapped.append(contentsOf: Array(repeating: cursor, count: width))
            if let entityEnd = decodedEntityEnd(at: cursor, before: limit, displayed: scalar) {
                cursor = entityEnd
            } else {
                cursor = min(cursor + UTF8.width(scalar), limit)
            }
        }
        position = cursor
    }

    // A literal `&` followed by something entity-shaped, such as `AT&T;`, is displayed as typed
    private func decodedEntityEnd(at start: Int, before limit: Int, displayed: Unicode.Scalar) -> Int? {
        guard let end = entityEnd(at: start, before: limit) else {
            return nil
        }
        guard displayed == "&" else {
            return end
        }
        let spelling = String(decoding: bytes[start..<end], as: UTF8.self).lowercased()
        return ["&amp;", "&#38;", "&#x26;"].contains(spelling) ? end : nil
    }

    private func entityEnd(at start: Int, before limit: Int) -> Int? {
        guard start < limit, bytes[start] == UInt8(ascii: "&") else {
            return nil
        }
        var cursor = start + 1
        let last = min(limit, start + Self.maxEntityLength)
        while cursor < last {
            let character = bytes[cursor]
            if character == UInt8(ascii: ";") {
                return cursor > start + 1 ? cursor + 1 : nil
            }
            guard
                CharacterClass.isASCIIDigit(character) || character == UInt8(ascii: "#")
                    || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(character | 0x20)
            else {
                return nil
            }
            cursor += 1
        }
        return nil
    }
}
