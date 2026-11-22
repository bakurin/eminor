/// Lexical rules for the values of known frontmatter keys. Unknown keys are never interpreted.
enum FrontmatterValue {
    enum Scalar: Equatable {
        /// Nothing, `""`, `''`, `~` or `null`.
        case empty
        case value(String)
        case malformed
    }

    /// Removes a trailing comment: `#` preceded by a space or tab, outside quotes.
    static func strippingComment(_ text: Substring) -> Substring {
        let utf8 = text.utf8
        var quote: UInt8?
        var previous: UInt8?
        for index in utf8.indices {
            let byte = utf8[index]
            if let open = quote {
                if byte == open {
                    quote = nil
                }
            } else if isQuote(byte) {
                quote = byte
            } else if byte == UInt8(ascii: "#"), let previous, Line.isSpaceOrTab(previous) {
                return Substring(utf8[..<index])
            }
            previous = byte
        }
        return text
    }

    /// Removes leading and trailing spaces and tabs.
    static func trimmed(_ text: Substring) -> Substring {
        let utf8 = text.utf8
        guard let first = utf8.firstIndex(where: { !Line.isSpaceOrTab($0) }),
            let last = utf8.lastIndex(where: { !Line.isSpaceOrTab($0) })
        else {
            return Substring(utf8[utf8.endIndex...])
        }
        return Substring(utf8[first...last])
    }

    /// Reads the text after a key's colon as a scalar, ignoring a trailing comment.
    static func scalar(_ text: Substring) -> Scalar {
        let value = trimmed(strippingComment(text))
        if value.isEmpty || value == "~" || value == "null" {
            return .empty
        }
        guard let unquoted = unquoted(value) else {
            return .malformed
        }
        return unquoted.isEmpty ? .empty : .value(unquoted)
    }

    /// Removes the quotes of a quoted scalar; plain text is returned as is. Returns `nil` for broken quoting.
    static func unquoted(_ text: Substring) -> String? {
        guard let first = text.utf8.first, isQuote(first) else {
            return String(text)
        }
        let utf8 = text.utf8
        guard utf8.count >= 2, utf8.last == first else {
            return nil
        }
        let inner = String(Substring(utf8.dropFirst().dropLast()))
        if first == UInt8(ascii: "'") {
            guard !inner.replacing("''", with: "").contains("'") else {
                return nil
            }
            return inner.replacing("''", with: "'")
        }
        return inner.contains("\"") ? nil : inner
    }

    /// The items of a single-line flow list such as `[a, "b c"]`, unquoted. Empty unquoted items are skipped, so
    /// a trailing comma is accepted. Returns `nil` for broken quoting.
    static func flowItems(_ list: Substring) -> [String]? {
        let inner = Substring(list.utf8.dropFirst().dropLast())
        let utf8 = inner.utf8
        var items: [Substring] = []
        var quote: UInt8?
        var itemStart = utf8.startIndex
        for index in utf8.indices {
            let byte = utf8[index]
            if let open = quote {
                if byte == open {
                    quote = nil
                }
            } else if isQuote(byte) {
                quote = byte
            } else if byte == UInt8(ascii: ",") {
                items.append(Substring(utf8[itemStart..<index]))
                itemStart = utf8.index(after: index)
            }
        }
        items.append(Substring(utf8[itemStart...]))

        var result: [String] = []
        for item in items.map(trimmed) where !item.isEmpty {
            guard let value = unquoted(item) else {
                return nil
            }
            result.append(value)
        }
        return result
    }

    /// Splits a scalar `tags` value on commas and whitespace.
    static func words(_ text: String) -> [String] {
        text.split { $0 == "," || $0 == " " || $0 == "\t" }.map(String.init)
    }

    private static func isQuote(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'")
    }
}
