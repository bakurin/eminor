import Foundation

/// Line boundaries and slices of text addressed by UTF-16 offsets, for callers that hold the editor's bridged string
/// and cannot afford a UTF-8 copy per question.
///
/// Lines break at LF, which also ends CRLF, as in `LineIterator`; a lone CR is content.
public enum UTF16Text {
    /// The offset where the line containing `offset` starts.
    public static func lineStart(of offset: Int, in text: NSString) -> Int {
        var position = min(max(offset, 0), text.length)
        while position > 0, text.character(at: position - 1) != lineFeed {
            position -= 1
        }
        return position
    }

    /// The offset of the line break that ends the line containing `offset`, or the text's length for a last line
    /// without one.
    public static func lineEnd(of offset: Int, in text: NSString) -> Int {
        var position = min(max(offset, 0), text.length)
        while position < text.length, text.character(at: position) != lineFeed {
            position += 1
        }
        return position
    }

    /// The range of the line containing `offset`, line break included. An offset at the end of a text that ends with
    /// a line break, or of an empty text, gives an empty range there.
    public static func lineRange(containing offset: Int, in text: NSString) -> NSRange {
        let length = text.length
        let position = min(max(offset, 0), length)
        if position == length, length == 0 || text.character(at: length - 1) == lineFeed {
            return NSRange(location: length, length: 0)
        }
        let anchor = min(position, length - 1)
        let start = lineStart(of: anchor, in: text)
        let end = lineEnd(of: anchor, in: text)
        return NSRange(location: start, length: min(end + 1, length) - start)
    }

    /// Whether `line`, a range from ``lineRange(containing:in:)``, ends with a line break.
    public static func endsWithLineBreak(_ line: NSRange, in text: NSString) -> Bool {
        line.length > 0 && text.character(at: NSMaxRange(line) - 1) == lineFeed
    }

    /// The end of `line`'s content: before its LF or CRLF.
    public static func contentEnd(of line: NSRange, in text: NSString) -> Int {
        var end = min(NSMaxRange(line), text.length)
        if end > line.location, text.character(at: end - 1) == lineFeed {
            end -= 1
        }
        if end > line.location, text.character(at: end - 1) == carriageReturn {
            end -= 1
        }
        return end
    }

    /// The text of `range`, clamped to `text`. A range that splits a surrogate pair yields U+FFFD for the half.
    public static func substring(of text: String, in range: NSRange) -> String {
        let units = text.utf16
        let start = min(max(range.location, 0), units.count)
        let end = min(max(NSMaxRange(range), start), units.count)
        let lower = units.index(units.startIndex, offsetBy: start)
        let upper = units.index(lower, offsetBy: end - start)
        return String(decoding: units[lower..<upper], as: UTF16.self)
    }

    private static let lineFeed: unichar = 0x0A
    private static let carriageReturn: unichar = 0x0D
}
