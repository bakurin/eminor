import Foundation
import Markdown

extension MarkdownStyler.SpanCollector {
    mutating func visitStrong(_ strong: Strong) {
        addDelimited(
            .strong,
            element: (.strong, width: 2),
            of: strong,
            markers: [UInt8(ascii: "*"), UInt8(ascii: "_")],
            minimum: 2
        )
        descendInto(strong)
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) {
        addDelimited(
            .emphasis,
            element: (.emphasis, width: 1),
            of: emphasis,
            markers: [UInt8(ascii: "*"), UInt8(ascii: "_")],
            minimum: 1
        )
        descendInto(emphasis)
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) {
        addDelimited(
            .strikethrough,
            element: (.strikethrough, width: nil),
            of: strikethrough,
            markers: [UInt8(ascii: "~")],
            minimum: 1
        )
        descendInto(strikethrough)
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        guard let range = inlineRange(of: inlineCode) else {
            addSourceOnly(of: inlineCode)
            return
        }
        let backtick = UInt8(ascii: "`")
        let leading = runLength(of: backtick, from: range.lowerBound, step: 1, within: range)
        let trailing = runLength(of: backtick, from: range.upperBound - 1, step: -1, within: range)
        guard leading > 0, leading == trailing, range.count > leading + trailing else {
            addSourceOnly(of: inlineCode)
            return
        }
        let opening = range.lowerBound..<(range.lowerBound + leading)
        let closing = (range.upperBound - trailing)..<range.upperBound
        addInlineSpans(.inlineCode, range: range)
        addInlineSpans(.syntax, range: opening)
        addInlineSpans(.syntax, range: closing)
        addElement(.inlineCode, range: range, opening: opening, closing: closing)
    }

    mutating func visitLink(_ link: Link) {
        if let range = inlineRange(of: link), addLinkSpans(range: range, children: link.children, isImage: false) {
            if let destination = link.destination {
                links.append(ByteLink(range: range, destination: destination))
            }
        } else {
            addSourceOnly(of: link)
        }
        linkDepth += 1
        descendInto(link)
        linkDepth -= 1
    }

    mutating func visitImage(_ image: Image) {
        // An image is never a link target, so whether its delimiters matched changes nothing for the links
        let range = inlineRange(of: image)
        if range.map({ addLinkSpans(range: $0, children: image.children, isImage: true) }) != true {
            addSourceOnly(of: image)
        }
        linkDepth += 1
        descendInto(image)
        linkDepth -= 1
    }

    // MARK: Ranges

    // Nil when the parser gave no usable range; a range is only trusted after its delimiter bytes were checked
    private func inlineRange(of markup: Markup) -> Range<Int>? {
        guard let sourceRange = markup.range else {
            return nil
        }
        let lower = offset(of: sourceRange.lowerBound)
        let upper = offset(of: sourceRange.upperBound)
        guard lower < upper, upper <= bytes.count, textMatchesSource(of: markup) else {
            return nil
        }
        return lower..<upper
    }

    // A shifted range can end on the right delimiter bytes by coincidence, so the text it claims must also read the
    // same in the source. Text containing escapes or entities cannot be compared and is trusted
    private func textMatchesSource(of markup: Markup) -> Bool {
        if let inlineCode = markup as? InlineCode {
            return codeMatchesSource(inlineCode)
        }
        for child in markup.children {
            guard let text = child as? Text, let range = text.range else {
                continue
            }
            let lower = offset(of: range.lowerBound)
            let upper = offset(of: range.upperBound)
            guard lower <= upper, upper <= bytes.count else {
                return false
            }
            let source = bytes[lower..<upper]
            if source.contains(UInt8(ascii: "\\")) || source.contains(UInt8(ascii: "&")) {
                continue
            }
            if !source.elementsEqual(text.string.utf8) {
                return false
            }
        }
        return true
    }

    private func codeMatchesSource(_ inlineCode: InlineCode) -> Bool {
        guard let range = inlineCode.range else {
            return false
        }
        let lower = offset(of: range.lowerBound)
        let upper = offset(of: range.upperBound)
        guard lower < upper, upper <= bytes.count else {
            return false
        }
        let source = bytes[lower..<upper]
        guard !source.contains(UInt8(ascii: "\n")), !source.contains(UInt8(ascii: "\r")) else {
            return true
        }
        let backtick = UInt8(ascii: "`")
        let inner = source.drop(while: { $0 == backtick }).reversed().drop(while: { $0 == backtick }).reversed()
        let code = Array(inlineCode.code.utf8)
        if inner.elementsEqual(code) {
            return true
        }
        return inner.count == code.count + 2 && inner.first == UInt8(ascii: " ")
            && inner.last == UInt8(ascii: " ") && inner.dropFirst().dropLast().elementsEqual(code)
    }

    private func runLength(of marker: UInt8, from start: Int, step: Int, within range: Range<Int>) -> Int {
        var length = 0
        var position = start
        while range.contains(position), bytes[position] == marker {
            length += 1
            position += step
        }
        return length
    }

    // Adds `kinds` once per line the range covers, so no span includes a line terminator
    mutating func addInlineSpans(_ kinds: SpanKinds, range: Range<Int>) {
        var start = range.lowerBound
        for position in range where bytes[position] == UInt8(ascii: "\n") {
            let end = position > start && bytes[position - 1] == UInt8(ascii: "\r") ? position - 1 : position
            if start < end {
                spans.append(ByteSpan(range: start..<end, kinds: kinds))
            }
            start = position + 1
        }
        if start < range.upperBound {
            spans.append(ByteSpan(range: start..<range.upperBound, kinds: kinds))
        }
    }

    // MARK: Emphasis, strong and strikethrough

    // The delimiters are the bytes between the range's ends and its content. A nested inline with the same range
    // (`***a***`) shares them, so the content is looked up past children that start where the node starts
    private mutating func addDelimited(
        _ kinds: SpanKinds,
        element: (kind: VisualElement.Kind, width: Int?),
        of node: Markup,
        markers: [UInt8],
        minimum: Int
    ) {
        guard let range = inlineRange(of: node), let marker = byte(at: range.lowerBound), markers.contains(marker),
            let content = contentBounds(of: node, within: range)
        else {
            addSourceOnly(of: node)
            return
        }
        let opening = range.lowerBound..<content.lowerBound
        let closing = content.upperBound..<range.upperBound
        guard opening.count >= minimum, closing.count >= minimum,
            bytes[opening].allSatisfy({ $0 == marker }), bytes[closing].allSatisfy({ $0 == marker })
        else {
            addSourceOnly(of: node)
            return
        }
        addInlineSpans(kinds, range: range)
        addInlineSpans(.syntax, range: opening)
        addInlineSpans(.syntax, range: closing)

        // `***a***` is an emphasis around a strong with the same range: each owns its own share of the run
        let inset = sharedRangeInset(of: node)
        let width = element.width ?? opening.count - inset
        let ownOpening = (range.lowerBound + inset)..<(range.lowerBound + inset + width)
        let ownClosing = (range.upperBound - inset - width)..<(range.upperBound - inset)
        if width > 0, ownOpening.upperBound <= ownClosing.lowerBound, ownOpening.upperBound <= opening.upperBound {
            addElement(element.kind, range: range, opening: ownOpening, closing: ownClosing)
        }
    }

    private func sharedRangeInset(of node: Markup) -> Int {
        var inset = 0
        var ancestor = node.parent
        while let current = ancestor, current.range == node.range {
            if current is Strong {
                inset += 2
            } else if current is Emphasis {
                inset += 1
            } else {
                break
            }
            ancestor = current.parent
        }
        return inset
    }

    private func contentBounds(of node: Markup, within range: Range<Int>) -> Range<Int>? {
        guard let first = innermostChild(of: node, from: .leading, within: range),
            let last = innermostChild(of: node, from: .trailing, within: range), first.lowerBound <= last.upperBound
        else {
            return nil
        }
        return first.lowerBound..<last.upperBound
    }

    private enum Side {
        case leading
        case trailing
    }

    private func innermostChild(of node: Markup, from side: Side, within range: Range<Int>) -> Range<Int>? {
        var current = node
        while true {
            let siblings = Array(current.children)
            guard let child = side == .leading ? siblings.first : siblings.last, let childRange = child.range else {
                return nil
            }
            let lower = offset(of: childRange.lowerBound)
            let upper = offset(of: childRange.upperBound)
            guard lower >= range.lowerBound, upper <= range.upperBound, lower <= upper else {
                return nil
            }
            let sharesEdge = side == .leading ? lower == range.lowerBound : upper == range.upperBound
            if !sharesEdge || child.childCount == 0 {
                return lower..<upper
            }
            current = child
        }
    }

    // MARK: Links and images

    // Returns false, adding nothing, when the delimiter bytes are not where the range says
    private mutating func addLinkSpans(range: Range<Int>, children: MarkupChildren, isImage: Bool) -> Bool {
        let lower = range.lowerBound
        let upper = range.upperBound
        if !isImage, bytes[lower] == UInt8(ascii: "<") {
            guard range.count >= 2, bytes[upper - 1] == UInt8(ascii: ">") else {
                return false
            }
            addInlineSpans(.link, range: range)
            addInlineSpans(.syntax, range: lower..<(lower + 1))
            addInlineSpans(.syntax, range: (upper - 1)..<upper)
            addElement(.autolink, range: range, opening: lower..<(lower + 1), closing: (upper - 1)..<upper)
            return true
        }
        let openingLength = isImage ? 2 : 1
        let opensCorrectly =
            isImage
            ? bytes[lower] == UInt8(ascii: "!") && byte(at: lower + 1) == UInt8(ascii: "[")
            : bytes[lower] == UInt8(ascii: "[")
        let closingByte = bytes[upper - 1]
        guard opensCorrectly, range.count > openingLength,
            closingByte == UInt8(ascii: ")") || closingByte == UInt8(ascii: "]")
        else {
            return false
        }
        let kind = linkKind(isImage: isImage, closingByte: closingByte)
        let childRanges = children.map { $0.range }
        if childRanges.isEmpty {
            addInlineSpans(.link, range: range)
            addInlineSpans(.syntax, range: range)
            addElement(
                kind,
                range: range,
                opening: lower..<(lower + openingLength),
                closing: (lower + openingLength)..<upper
            )
            return true
        }
        guard let first = childRanges.first.flatMap({ $0 }), let last = childRanges.last.flatMap({ $0 }),
            !childRanges.contains(where: { $0 == nil })
        else {
            addInlineSpans(.link, range: range)
            addSourceOnly(range: range)
            return true
        }
        let textStart = offset(of: first.lowerBound)
        let textEnd = offset(of: last.upperBound)
        guard textStart >= lower + openingLength, textStart <= textEnd, textEnd < upper,
            bytes[textEnd] == UInt8(ascii: "]")
        else {
            return false
        }
        addInlineSpans(.link, range: range)
        addInlineSpans(.syntax, range: lower..<textStart)
        addInlineSpans(.syntax, range: textEnd..<upper)
        addElement(kind, range: range, opening: lower..<textStart, closing: textEnd..<upper)
        return true
    }

    private func linkKind(isImage: Bool, closingByte: UInt8) -> VisualElement.Kind {
        if isImage {
            return .image
        }
        return closingByte == UInt8(ascii: "]") ? .referenceLink : .link
    }
}
