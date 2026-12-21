/// A bare link found in text: its byte range and the destination it opens.
struct BareLink: Equatable {
    let range: Range<Int>
    let destination: String
}

/// Finds links that are written without markdown syntax, following the GFM extended autolink rules.
enum BareLinkScanner {
    private static let wwwPrefix = Array("www.".utf8)
    private static let httpPrefix = Array("http://".utf8)
    private static let httpsPrefix = Array("https://".utf8)
    private static let mailtoPrefix = Array("mailto".utf8)

    /// A cheap test that is false only for text without a bare link: every link holds an `@`, a `:` or `www.`.
    static func mayContainLink(_ text: String.UTF8View) -> Bool {
        var wRun = 0
        for byte in text {
            if byte == UInt8(ascii: "@") || byte == UInt8(ascii: ":") {
                return true
            }
            if byte == UInt8(ascii: "w") {
                wRun += 1
            } else if byte == UInt8(ascii: "."), wRun >= 3 {
                return true
            } else {
                wRun = 0
            }
        }
        return false
    }

    /// The bare links in `bytes`, ordered and non-overlapping. Ranges use the indices of the slice.
    static func links(in bytes: ArraySlice<UInt8>) -> [BareLink] {
        var links: [BareLink] = []
        var index = bytes.startIndex
        var previousEnd = bytes.startIndex
        while index < bytes.endIndex {
            // An email may begin only at the start of a local part run or right after the previous link
            let startsRun = index == previousEnd || !isLocalPartByte(bytes[index - 1])
            if let link = (startsRun ? emailLink(in: bytes, at: index) : nil) ?? link(in: bytes, at: index) {
                links.append(link)
                index = link.range.upperBound
                previousEnd = index
            } else {
                index += 1
            }
        }
        return links
    }

    // No boundary rule applies before the local part, to stay compatible with cmark-gfm
    private static func emailLink(in bytes: ArraySlice<UInt8>, at index: Int) -> BareLink? {
        var localStart = index
        var localEnd = index
        while localEnd < bytes.endIndex, isLocalPartByte(bytes[localEnd]) {
            localEnd += 1
        }
        var isMailtoWritten = false
        if localEnd + 1 < bytes.endIndex, bytes[localEnd] == UInt8(ascii: ":"),
            bytes[localStart..<localEnd].elementsEqual(mailtoPrefix)
        {
            localStart = localEnd + 1
            localEnd = localStart
            while localEnd < bytes.endIndex, isLocalPartByte(bytes[localEnd]) {
                localEnd += 1
            }
            isMailtoWritten = true
        }
        guard localEnd > localStart, localEnd < bytes.endIndex, bytes[localEnd] == UInt8(ascii: "@") else {
            return nil
        }

        var cursor = localEnd + 1
        var periods = 0
        while cursor < bytes.endIndex {
            let byte = bytes[cursor]
            if CharacterClass.isASCIILetter(byte) || CharacterClass.isASCIIDigit(byte) || byte == UInt8(ascii: "-")
                || byte == UInt8(ascii: "_")
            {
                cursor += 1
            } else if byte == UInt8(ascii: "."), cursor + 1 < bytes.endIndex,
                CharacterClass.isASCIILetter(bytes[cursor + 1]) || CharacterClass.isASCIIDigit(bytes[cursor + 1])
            {
                periods += 1
                cursor += 1
            } else {
                break
            }
        }
        guard periods > 0, cursor - localEnd >= 2, CharacterClass.isASCIILetter(bytes[cursor - 1]),
            let text = String(validating: bytes[index..<cursor], as: UTF8.self)
        else {
            return nil
        }
        return BareLink(range: index..<cursor, destination: isMailtoWritten ? text : "mailto:" + text)
    }

    private static func isLocalPartByte(_ byte: UInt8) -> Bool {
        CharacterClass.isASCIILetter(byte) || CharacterClass.isASCIIDigit(byte) || byte == UInt8(ascii: ".")
            || byte == UInt8(ascii: "+") || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "_")
    }

    private static func link(in bytes: ArraySlice<UInt8>, at index: Int) -> BareLink? {
        switch CharacterClass.asciiLowercased(bytes[index]) {
        case UInt8(ascii: "w"):
            wwwLink(in: bytes, at: index)
        case UInt8(ascii: "h"):
            urlLink(in: bytes, at: index)
        default:
            nil
        }
    }

    private static func wwwLink(in bytes: ArraySlice<UInt8>, at index: Int) -> BareLink? {
        guard hasPrefix(wwwPrefix, in: bytes, at: index, ignoringCase: false) else {
            return nil
        }
        if index > bytes.startIndex {
            let previous = bytes[index - 1]
            guard CharacterClass.isASCIIWhitespace(previous) || isWwwBoundaryByte(previous) else {
                return nil
            }
        }
        let prefixEnd = index + wwwPrefix.count
        guard let end = matchEnd(in: bytes, start: index, domainStart: prefixEnd, requiresLetterOrNumberStart: false),
            end > prefixEnd,
            let text = String(validating: bytes[index..<end], as: UTF8.self)
        else {
            return nil
        }
        return BareLink(range: index..<end, destination: "http://" + text)
    }

    private static func urlLink(in bytes: ArraySlice<UInt8>, at index: Int) -> BareLink? {
        if index > bytes.startIndex, CharacterClass.isASCIILetter(bytes[index - 1]) {
            return nil
        }
        let prefixLength: Int
        if hasPrefix(httpsPrefix, in: bytes, at: index, ignoringCase: true) {
            prefixLength = httpsPrefix.count
        } else if hasPrefix(httpPrefix, in: bytes, at: index, ignoringCase: true) {
            prefixLength = httpPrefix.count
        } else {
            return nil
        }
        let prefixEnd = index + prefixLength
        guard let end = matchEnd(in: bytes, start: index, domainStart: prefixEnd, requiresLetterOrNumberStart: true),
            end > prefixEnd,
            let text = String(validating: bytes[index..<end], as: UTF8.self)
        else {
            return nil
        }
        return BareLink(range: index..<end, destination: text)
    }

    private static func matchEnd(
        in bytes: ArraySlice<UInt8>,
        start: Int,
        domainStart: Int,
        requiresLetterOrNumberStart: Bool
    ) -> Int? {
        guard
            let domainEnd = domainEnd(
                in: bytes,
                from: domainStart,
                requiresLetterOrNumberStart: requiresLetterOrNumberStart
            )
        else {
            return nil
        }
        var end = domainEnd
        while end < bytes.endIndex, !CharacterClass.isASCIIWhitespace(bytes[end]), bytes[end] != UInt8(ascii: "<") {
            end += 1
        }
        return trimmedEnd(in: bytes, start: start, end: end)
    }

    // Returns nil when the domain is empty or has an underscore in one of its last two segments
    private static func domainEnd(
        in bytes: ArraySlice<UInt8>,
        from start: Int,
        requiresLetterOrNumberStart: Bool
    ) -> Int? {
        var spanEnd = start
        while spanEnd < bytes.endIndex, !(bytes[spanEnd] < 0x80 && !isDomainByte(bytes[spanEnd])) {
            spanEnd += 1
        }
        guard spanEnd > start, let span = String(validating: bytes[start..<spanEnd], as: UTF8.self) else {
            return nil
        }

        var consumed = 0
        var previousSegmentUnderscores = 0
        var currentSegmentUnderscores = 0
        for (position, character) in span.enumerated() {
            let isLetterOrNumber = CharacterClass.isLetterOrNumber(character)
            if position == 0, requiresLetterOrNumberStart, !isLetterOrNumber {
                return nil
            }
            if character == "." {
                previousSegmentUnderscores = currentSegmentUnderscores
                currentSegmentUnderscores = 0
            } else if character == "_" {
                currentSegmentUnderscores += 1
            } else if !isLetterOrNumber && character != "-" {
                break
            }
            consumed += character.utf8.count
        }
        guard consumed > 0, previousSegmentUnderscores == 0, currentSegmentUnderscores == 0 else {
            return nil
        }
        return start + consumed
    }

    private static func trimmedEnd(in bytes: ArraySlice<UInt8>, start: Int, end: Int) -> Int {
        var end = end
        var opening = 0
        var closing = 0
        for byte in bytes[start..<end] {
            if byte == UInt8(ascii: "(") {
                opening += 1
            } else if byte == UInt8(ascii: ")") {
                closing += 1
            }
        }
        while end > start {
            switch bytes[end - 1] {
            case UInt8(ascii: ")"):
                if closing <= opening {
                    return end
                }
                closing -= 1
                end -= 1
            // Trailing punctuation that is not part of the link, as in cmark-gfm
            case UInt8(ascii: "?"), UInt8(ascii: "!"), UInt8(ascii: "."), UInt8(ascii: ","), UInt8(ascii: ":"),
                UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "~"), UInt8(ascii: "'"), UInt8(ascii: "\""):
                end -= 1
            case UInt8(ascii: ";"):
                end = entityStart(in: bytes, start: start, semicolon: end - 1) ?? end - 1
            default:
                return end
            }
        }
        return end
    }

    // The index of the `&` that opens a named entity ending at `semicolon`, if there is one
    private static func entityStart(in bytes: ArraySlice<UInt8>, start: Int, semicolon: Int) -> Int? {
        var cursor = semicolon - 1
        while cursor > start, CharacterClass.isASCIILetter(bytes[cursor]) {
            cursor -= 1
        }
        guard cursor < semicolon - 1, bytes[cursor] == UInt8(ascii: "&") else {
            return nil
        }
        return cursor
    }

    private static func hasPrefix(
        _ prefix: [UInt8],
        in bytes: ArraySlice<UInt8>,
        at index: Int,
        ignoringCase: Bool
    ) -> Bool {
        guard bytes.endIndex - index >= prefix.count else {
            return false
        }
        for (offset, expected) in prefix.enumerated() {
            let actual = bytes[index + offset]
            if (ignoringCase ? CharacterClass.asciiLowercased(actual) : actual) != expected {
                return false
            }
        }
        return true
    }

    private static func isDomainByte(_ byte: UInt8) -> Bool {
        CharacterClass.isASCIILetter(byte) || CharacterClass.isASCIIDigit(byte) || byte == UInt8(ascii: "_")
            || byte == UInt8(ascii: "-") || byte == UInt8(ascii: ".")
    }

    private static func isWwwBoundaryByte(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: "*") || byte == UInt8(ascii: "_") || byte == UInt8(ascii: "~")
            || byte == UInt8(ascii: "(")
    }
}
