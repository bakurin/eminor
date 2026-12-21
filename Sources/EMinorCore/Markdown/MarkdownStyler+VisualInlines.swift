import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    mutating func addElement(
        _ kind: VisualElement.Kind,
        range: Range<Int>,
        opening: Range<Int>,
        closing: Range<Int>
    ) {
        let content = opening.upperBound..<closing.lowerBound
        elements.append(
            ByteElement(
                kind: kind,
                range: range,
                markers: [opening, closing],
                content: content,
                showsSource: content.isEmpty
            )
        )
    }

    mutating func addSourceOnly(range: Range<Int>) {
        if range.lowerBound < range.upperBound, range.upperBound <= bytes.count {
            sourceOnly.append(range)
        }
    }

    // Markup whose range the parser gave and the styler could not trust stays source, together with what it holds
    mutating func addSourceOnly(of markup: Markup) {
        guard let sourceRange = markup.range else {
            return
        }
        let lower = offset(of: sourceRange.lowerBound)
        let upper = offset(of: sourceRange.upperBound)
        if lower < upper {
            addSourceOnly(range: lower..<min(upper, bytes.count))
        }
    }

    // Escapes, entities, wiki links and footnote references read differently from what they mean, so Visual shows
    // them as typed
    mutating func addSourceOnlyConstructs(in range: Range<Int>) {
        var position = range.lowerBound
        while position < range.upperBound {
            let end = sourceOnlyConstructEnd(at: position, before: range.upperBound)
            if end > position {
                sourceOnly.append(position..<end)
                position = end
            } else {
                position += 1
            }
        }
    }

    private func sourceOnlyConstructEnd(at position: Int, before limit: Int) -> Int {
        switch bytes[position] {
        case UInt8(ascii: "\\"):
            guard position + 1 < limit, Self.isASCIIPunctuation(bytes[position + 1]) else {
                return position
            }
            return position + 2
        case UInt8(ascii: "&"):
            return entityEnd(at: position, before: limit)
        case UInt8(ascii: "["):
            return bracketConstructEnd(at: position, before: limit)
        default:
            return position
        }
    }

    private func entityEnd(at position: Int, before limit: Int) -> Int {
        var cursor = position + 1
        let isNumeric = cursor < limit && bytes[cursor] == UInt8(ascii: "#")
        if isNumeric {
            cursor += 1
        }
        let nameStart = cursor
        while cursor < limit, cursor - nameStart <= Self.maxEntityNameLength,
            CharacterClass.isASCIIDigit(bytes[cursor]) || CharacterClass.isASCIILetter(bytes[cursor])
        {
            cursor += 1
        }
        guard cursor > nameStart, cursor < limit, bytes[cursor] == UInt8(ascii: ";") else {
            return position
        }
        return cursor + 1
    }

    // `[[name]]` and `[^note]`, on one line
    private func bracketConstructEnd(at position: Int, before limit: Int) -> Int {
        guard position + 2 < limit else {
            return position
        }
        let marker = bytes[position + 1]
        guard marker == UInt8(ascii: "[") || marker == UInt8(ascii: "^") else {
            return position
        }
        var cursor = position + 2
        while cursor < limit, bytes[cursor] != UInt8(ascii: "\n"), bytes[cursor] != UInt8(ascii: "]") {
            cursor += 1
        }
        guard cursor > position + 2, cursor < limit, bytes[cursor] == UInt8(ascii: "]") else {
            return position
        }
        if marker == UInt8(ascii: "[") {
            return cursor + 1 < limit && bytes[cursor + 1] == UInt8(ascii: "]") ? cursor + 2 : position
        }
        return cursor + 1
    }

    private static let maxEntityNameLength = 31

    private static func isASCIIPunctuation(_ byte: UInt8) -> Bool {
        (33...47).contains(byte) || (58...64).contains(byte) || (91...96).contains(byte) || (123...126).contains(byte)
    }
}
