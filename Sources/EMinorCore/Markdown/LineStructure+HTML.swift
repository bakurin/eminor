import Foundation

extension LineStructure {
    /// The start of an HTML block, read from the text of a line after its container prefix
    struct HTMLBlockStart {
        /// The bytes, lowercased, that end the block on the line holding them; `nil` when a blank line ends it
        let endMarker: [UInt8]?
        let canInterruptParagraph: Bool
    }

    private static let rawTextNames = ["pre", "script", "style", "textarea"]

    private static let blockNames: Set<String> = [
        "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col",
        "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure",
        "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr", "html",
        "iframe", "legend", "li", "link", "main", "menu", "menuitem", "nav", "noframes", "ol", "optgroup", "option",
        "p", "param", "search", "section", "summary", "table", "tbody", "td", "tfoot", "th", "thead", "title", "tr",
        "track", "ul",
    ]

    /// CommonMark's seven kinds of HTML block start. `index` is the first byte of the text.
    static func htmlBlockStart(in bytes: [UInt8], from index: Int) -> HTMLBlockStart? {
        guard index < bytes.count, bytes[index] == UInt8(ascii: "<") else {
            return nil
        }
        let text = bytes[index...].map(lowercased)
        func has(_ prefix: String) -> Bool {
            text.starts(with: Array(prefix.utf8))
        }
        if has("<!--") {
            return HTMLBlockStart(endMarker: Array("-->".utf8), canInterruptParagraph: true)
        }
        if has("<?") {
            return HTMLBlockStart(endMarker: Array("?>".utf8), canInterruptParagraph: true)
        }
        if has("<![cdata[") {
            return HTMLBlockStart(endMarker: Array("]]>".utf8), canInterruptParagraph: true)
        }
        if has("<!"), text.count > 2, isASCIILetter(text[2]) {
            return HTMLBlockStart(endMarker: Array(">".utf8), canInterruptParagraph: true)
        }
        let isClosing = text.count > 1 && text[1] == UInt8(ascii: "/")
        let nameStart = isClosing ? 2 : 1
        var nameEnd = nameStart
        while nameEnd < text.count, isASCIILetter(text[nameEnd]) || CharacterClass.isASCIIDigit(text[nameEnd]) {
            nameEnd += 1
        }
        let name = String(decoding: text[nameStart..<nameEnd], as: UTF8.self)
        let after = nameEnd < text.count ? text[nameEnd] : nil
        let endsName =
            after == nil || after == UInt8(ascii: " ") || after == UInt8(ascii: "\t")
            || after == UInt8(ascii: ">")
        if !isClosing, rawTextNames.contains(name), endsName {
            return HTMLBlockStart(endMarker: Array("</\(name)>".utf8), canInterruptParagraph: true)
        }
        let endsBlockName =
            endsName
            || (after == UInt8(ascii: "/") && nameEnd + 1 < text.count
                && text[nameEnd + 1] == UInt8(ascii: ">"))
        if blockNames.contains(name), endsBlockName {
            return HTMLBlockStart(endMarker: nil, canInterruptParagraph: true)
        }
        if !rawTextNames.contains(name), isCompleteTagAlone(text) {
            return HTMLBlockStart(endMarker: nil, canInterruptParagraph: false)
        }
        return nil
    }

    /// Whether a line of an HTML block with an end marker holds it
    static func htmlBlockEnds(in bytes: [UInt8], from index: Int, marker: [UInt8]) -> Bool {
        guard index <= bytes.count else {
            return false
        }
        let text = bytes[index...].map(lowercased)
        guard text.count >= marker.count else {
            return false
        }
        for start in 0...(text.count - marker.count) where text[start..<(start + marker.count)].elementsEqual(marker) {
            return true
        }
        return false
    }

    private static func lowercased(_ byte: UInt8) -> UInt8 {
        byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z") ? byte + 32 : byte
    }

    private static func isASCIILetter(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
    }

    // The seventh kind cannot interrupt a paragraph, so it counts only when the tag is alone on its line
    private static func isCompleteTagAlone(_ text: [UInt8]) -> Bool {
        var index = 1
        let isClosing = index < text.count && text[index] == UInt8(ascii: "/")
        if isClosing {
            index += 1
        }
        guard index < text.count, isASCIILetter(text[index]) else {
            return false
        }
        while index < text.count,
            isASCIILetter(text[index]) || CharacterClass.isASCIIDigit(text[index])
                || text[index] == UInt8(ascii: "-")
        {
            index += 1
        }
        if isClosing {
            while index < text.count, isBlankByte(text[index]) {
                index += 1
            }
        } else {
            while let next = attributeEnd(text, from: index) {
                index = next
            }
            while index < text.count, isBlankByte(text[index]) {
                index += 1
            }
            if index < text.count, text[index] == UInt8(ascii: "/") {
                index += 1
            }
        }
        guard index < text.count, text[index] == UInt8(ascii: ">") else {
            return false
        }
        return text[(index + 1)...].allSatisfy(isBlankByte)
    }

    // One attribute with its leading blanks, or `nil` when none follows
    private static func attributeEnd(_ text: [UInt8], from start: Int) -> Int? {
        var index = start
        while index < text.count, isBlankByte(text[index]) {
            index += 1
        }
        guard index > start, index < text.count else {
            return nil
        }
        let first = text[index]
        guard isASCIILetter(first) || first == UInt8(ascii: "_") || first == UInt8(ascii: ":") else {
            return nil
        }
        while index < text.count,
            isASCIILetter(text[index]) || CharacterClass.isASCIIDigit(text[index]) || text[index] == UInt8(ascii: "_")
                || text[index] == UInt8(ascii: ".") || text[index] == UInt8(ascii: ":")
                || text[index] == UInt8(ascii: "-")
        {
            index += 1
        }
        var valueStart = index
        while valueStart < text.count, isBlankByte(text[valueStart]) {
            valueStart += 1
        }
        guard valueStart < text.count, text[valueStart] == UInt8(ascii: "=") else {
            return index
        }
        valueStart += 1
        while valueStart < text.count, isBlankByte(text[valueStart]) {
            valueStart += 1
        }
        guard valueStart < text.count else {
            return nil
        }
        let quote = text[valueStart]
        if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
            guard let close = text[(valueStart + 1)...].firstIndex(of: quote) else {
                return nil
            }
            return close + 1
        }
        var end = valueStart
        let forbidden = Array("\"'=<>`".utf8)
        while end < text.count, !isBlankByte(text[end]), !forbidden.contains(text[end]) {
            end += 1
        }
        return end > valueStart ? end : nil
    }
}
