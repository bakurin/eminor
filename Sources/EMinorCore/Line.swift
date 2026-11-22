/// A line break. Only LF and CRLF end a line; a lone CR is ordinary content.
enum LineEnding: Sendable, Equatable {
    case lf
    case crlf

    var text: String {
        switch self {
        case .lf:
            "\n"
        case .crlf:
            "\r\n"
        }
    }

    /// The line-ending style of `text`: its first line break, or LF when it has none.
    static func style(of text: Substring) -> LineEnding {
        var lines = LineIterator(text)
        return lines.next()?.ending ?? .lf
    }
}

/// One line of text with the terminator it was read with; `ending` is `nil` only for a last line without one.
///
/// Equality compares bytes, so canonically equivalent but differently encoded lines are different.
struct Line: Sendable {
    var content: String
    var ending: LineEnding?

    init(_ content: String, ending: LineEnding?) {
        self.content = content
        self.ending = ending
    }

    /// The line's exact bytes, terminator included.
    var text: String {
        guard let ending else {
            return content
        }
        return content + ending.text
    }

    /// Whether the line is empty or contains only spaces and tabs.
    var isBlank: Bool {
        content.utf8.allSatisfy(Self.isSpaceOrTab)
    }

    /// Whether a non-blank line starts with a space or a tab.
    var isIndented: Bool {
        guard let first = content.utf8.first else {
            return false
        }
        return Self.isSpaceOrTab(first) && !isBlank
    }

    /// Whether the first character after any indentation is `#`.
    var isComment: Bool {
        content.utf8.first { !Self.isSpaceOrTab($0) } == UInt8(ascii: "#")
    }

    static func isSpaceOrTab(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t")
    }
}

extension Line: Equatable {
    static func == (lhs: Line, rhs: Line) -> Bool {
        lhs.ending == rhs.ending && lhs.content.utf8.elementsEqual(rhs.content.utf8)
    }
}

/// Splits text into lines lazily; `position` is where the next line starts.
struct LineIterator: IteratorProtocol, Sequence {
    private let text: Substring
    private(set) var position: String.Index

    init(_ text: Substring) {
        self.text = text
        self.position = text.startIndex
    }

    mutating func next() -> Line? {
        let utf8 = text.utf8
        guard position < utf8.endIndex else {
            return nil
        }
        guard let newline = utf8[position...].firstIndex(of: UInt8(ascii: "\n")) else {
            let line = Line(String(Substring(utf8[position...])), ending: nil)
            position = utf8.endIndex
            return line
        }
        var contentEnd = newline
        var ending = LineEnding.lf
        if newline > position {
            let beforeNewline = utf8.index(before: newline)
            if utf8[beforeNewline] == UInt8(ascii: "\r") {
                contentEnd = beforeNewline
                ending = .crlf
            }
        }
        let line = Line(String(Substring(utf8[position..<contentEnd])), ending: ending)
        position = utf8.index(after: newline)
        return line
    }
}
