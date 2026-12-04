import Foundation
import Markdown

extension PreviewRenderer.Collector {
    mutating func visitText(_ text: Text) {
        var appended = text.string
        if literalToSkip > 0 {
            let dropped = min(literalToSkip, appended.utf8.count)
            literalToSkip -= dropped
            appended = String(decoding: appended.utf8.dropFirst(dropped), as: UTF8.self)
        }
        let start = length
        append(appended)
        addBareLinks(in: appended, startingAt: start)
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) {
        append(PreviewDocument.lineBreak)
    }

    mutating func visitLineBreak(_ lineBreak: LineBreak) {
        append(PreviewDocument.lineBreak)
    }

    mutating func visitInlineHTML(_ html: InlineHTML) {
        append(html.rawHTML)
    }

    mutating func visitStrong(_ strong: Strong) {
        let start = length
        descendInto(strong)
        addSpan(.strong, from: start)
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) {
        let start = length
        descendInto(emphasis)
        addSpan(.emphasis, from: start)
    }

    mutating func visitStrikethrough(_ strikethrough: Strikethrough) {
        let start = length
        descendInto(strikethrough)
        addSpan(.strikethrough, from: start)
    }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        let start = length
        append(inlineCode.code)
        addSpan(.inlineCode, from: start)
    }

    mutating func visitLink(_ link: Link) {
        let start = length
        linkDepth += 1
        descendInto(link)
        linkDepth -= 1
        addSpan(.link, from: start)
        if let destination = link.destination, length > start {
            links.append(
                LinkSpan(range: NSRange(location: start, length: length - start), destination: destination)
            )
        }
    }

    // An image is its symbol and alt text; nothing is loaded. A table cell is drawn without attachments, so it
    // keeps only the alt text
    mutating func visitImage(_ image: Image) {
        let start = length
        if !isInTableCell {
            imageOffsets.append(length)
            append("\u{FFFC}")
        }
        linkDepth += 1
        descendInto(image)
        linkDepth -= 1
        addSpan(.secondary, from: start)
    }
}
