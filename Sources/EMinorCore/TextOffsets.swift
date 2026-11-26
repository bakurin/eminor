import Foundation

/// The single place that converts between `String` indices, UTF-8 offsets, UTF-16 offsets and (line, column) positions.
///
/// Build it from a string with native UTF-8 storage (`makeContiguousUTF8()`); on a bridged UTF-16 string every
/// UTF-8 conversion is linear in the text size.
struct TextOffsets {
    private let text: String
    private let lineStarts: [Int]
    private let lineContentEnds: [Int]
    private let utf8Count: Int

    init(_ text: String) {
        self.text = text
        var starts: [Int] = []
        var contentEnds: [Int] = []
        var offset = 0
        for line in LineIterator(text[...]) {
            starts.append(offset)
            let contentLength = line.content.utf8.count
            contentEnds.append(offset + contentLength)
            offset += contentLength + (line.ending?.text.utf8.count ?? 0)
        }
        self.lineStarts = starts
        self.lineContentEnds = contentEnds
        self.utf8Count = offset
    }

    /// The number of lines; a trailing line break does not start another line.
    var lineCount: Int {
        lineStarts.count
    }

    /// The UTF-8 offset of a 1-based (line, column) position, with the column counted in UTF-8 bytes.
    ///
    /// A column past the end of the line's content is clamped to the content's end, a line past the last line to the
    /// end of the text, and values below 1 to 1.
    func utf8Offset(line: Int, column: Int) -> Int {
        let lineIndex = max(line, 1) - 1
        guard lineIndex < lineStarts.count else {
            return utf8Count
        }
        return min(lineStarts[lineIndex] + max(column, 1) - 1, lineContentEnds[lineIndex])
    }

    /// The UTF-16 offsets of ascending UTF-8 offsets, computed in one pass over the text.
    ///
    /// An offset inside a multi-byte scalar maps to the start of that scalar; an offset past the end maps to the
    /// UTF-16 length.
    func utf16Offsets(forSortedUTF8Offsets offsets: [Int]) -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(offsets.count)
        var pending = offsets[...]
        var utf8Position = 0
        var utf16Position = 0
        for scalar in text.unicodeScalars {
            let scalarEnd = utf8Position + UTF8.width(scalar)
            while let next = pending.first, next < scalarEnd {
                result.append(utf16Position)
                pending.removeFirst()
            }
            utf8Position = scalarEnd
            utf16Position += UTF16.width(scalar)
        }
        while pending.first != nil {
            result.append(utf16Position)
            pending.removeFirst()
        }
        return result
    }

    /// The UTF-16 range of `range`, or `nil` when it lies outside the text or does not start and end on scalars.
    func nsRange(for range: Range<String.Index>) -> NSRange? {
        guard let lower = utf16Offset(of: range.lowerBound), let upper = utf16Offset(of: range.upperBound) else {
            return nil
        }
        return NSRange(location: lower, length: upper - lower)
    }

    /// The string range of `range`, or `nil` when it lies outside the text or splits a scalar (a surrogate pair).
    func range(for range: NSRange) -> Range<String.Index>? {
        guard range.location >= 0, range.length >= 0, range.location + range.length <= text.utf16.count,
            let lower = scalarIndex(utf16Offset: range.location),
            let upper = scalarIndex(utf16Offset: range.location + range.length)
        else {
            return nil
        }
        return lower..<upper
    }

    private func scalarIndex(utf16Offset: Int) -> String.Index? {
        let index = String.Index(utf16Offset: utf16Offset, in: text)
        return index.samePosition(in: text.unicodeScalars) == nil ? nil : index
    }

    private func utf16Offset(of index: String.Index) -> Int? {
        guard index >= text.startIndex, index <= text.endIndex, index.samePosition(in: text.unicodeScalars) != nil
        else {
            return nil
        }
        return text.utf16.distance(from: text.utf16.startIndex, to: index)
    }
}
