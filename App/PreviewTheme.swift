import AppKit
import EMinorAppCore
import EMinorCore

extension NSAttributedString.Key {
    static let previewQuoteDepth = NSAttributedString.Key("app.eminor.preview.quoteDepth")
    static let previewQuoteIndent = NSAttributedString.Key("app.eminor.preview.quoteIndent")
    static let previewQuoteDepthSharedAbove = NSAttributedString.Key("app.eminor.preview.quoteDepthSharedAbove")
    static let previewQuoteDepthSharedBelow = NSAttributedString.Key("app.eminor.preview.quoteDepthSharedBelow")
    static let previewCodePadding = NSAttributedString.Key("app.eminor.preview.codePadding")
    static let previewBlockStyle = NSAttributedString.Key("app.eminor.preview.blockStyle")
}

enum PreviewBlockStyle: String {
    case codeBlock
    case thematicBreak
}

// Turns a PreviewDocument into attributed text. Fonts and colours come from the editor's theme; this type adds only
// what the editor never needs: block gaps, hanging indents and symbols
@MainActor
struct PreviewTheme {
    nonisolated static let maximumQuoteDepth = 6
    nonisolated static let maximumListDepth = 8

    let editorTheme: EditorTheme
    // Template symbols print as solid shapes, so an export tints them in the text colour
    var tintsSymbols = false

    // The main preview view sets its cursor itself, so a cursor attribute would only compete with it
    static var linkTextAttributes: [NSAttributedString.Key: Any] {
        [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
    }

    static var tableLinkTextAttributes: [NSAttributedString.Key: Any] {
        linkTextAttributes.merging([.cursor: NSCursor.pointingHand]) { $1 }
    }

    var quoteIndent: CGFloat { editorTheme.pointSize * 1.2 }
    var listIndent: CGFloat { editorTheme.pointSize * 1.6 }
    // One blank line of the editor, so blocks sit as far apart as their paragraphs do in Markdown mode
    var blockGap: CGFloat {
        guard let font = editorTheme.baseAttributes[.font] as? NSFont else {
            return editorTheme.pointSize
        }
        return (font.ascender - font.descender + font.leading).rounded(.up) + editorTheme.lineSpacing
    }
    var codePadding: CGFloat { editorTheme.pointSize * 0.6 }

    func attributedString(
        for document: PreviewDocument,
        onLink: @escaping @MainActor (LinkSpan) -> Void
    ) -> NSAttributedString {
        let result = NSMutableAttributedString(string: document.text, attributes: editorTheme.baseAttributes)
        let length = result.length
        for run in document.runs where NSMaxRange(run.range) <= length {
            result.setAttributes(editorTheme.attributes(for: run.kinds), range: run.range)
        }
        applyBlocks(of: document, to: result)
        for link in document.links where NSMaxRange(link.range) <= length {
            result.addAttributes([.link: link.destination, .toolTip: link.destination], range: link.range)
        }
        applySymbols(of: document, to: result, onLink: onLink)
        return result
    }

    func cellString(
        for cell: PreviewTable.Cell,
        alignment: PreviewColumnAlignment,
        isHeader: Bool
    ) -> NSAttributedString {
        let result = NSMutableAttributedString(string: cell.text, attributes: editorTheme.baseAttributes)
        for run in cell.runs where NSMaxRange(run.range) <= result.length {
            let kinds = isHeader ? run.kinds.union(.strong) : run.kinds
            result.setAttributes(editorTheme.attributes(for: kinds), range: run.range)
        }
        for link in cell.links where NSMaxRange(link.range) <= result.length {
            result.addAttributes([.link: link.destination, .toolTip: link.destination], range: link.range)
        }
        let style = EditorTheme.paragraphStyle(lineSpacing: editorTheme.lineSpacing)
        style.alignment =
            switch alignment {
            case .leading: .natural
            case .center: .center
            case .trailing: .right
            }
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    // MARK: Private helpers

    private func applyBlocks(of document: PreviewDocument, to result: NSMutableAttributedString) {
        let length = result.length
        for (index, block) in document.blocks.enumerated() where NSMaxRange(block.displayRange) <= length {
            // The separator belongs to the block's paragraph, so an empty block still has a paragraph to style
            let paragraphRange = NSRange(
                location: block.displayRange.location,
                length: min(block.displayRange.length + 1, length - block.displayRange.location)
            )
            guard paragraphRange.length > 0 else {
                continue
            }
            result.addAttribute(.paragraphStyle, value: paragraphStyle(for: block), range: paragraphRange)
            if block.quoteDepth > 0 {
                let previous = index > 0 ? document.blocks[index - 1].quoteDepth : 0
                let next = document.blocks.indices.contains(index + 1) ? document.blocks[index + 1].quoteDepth : 0
                result.addAttributes(
                    [
                        .previewQuoteDepth: block.quoteDepth,
                        .previewQuoteIndent: quoteIndent,
                        .previewQuoteDepthSharedAbove: min(block.quoteDepth, previous),
                        .previewQuoteDepthSharedBelow: min(block.quoteDepth, next),
                    ],
                    range: paragraphRange
                )
            }
            switch block.kind {
            case .codeBlock:
                result.removeAttribute(.backgroundColor, range: block.displayRange)
                result.addAttributes(
                    [.previewBlockStyle: PreviewBlockStyle.codeBlock.rawValue, .previewCodePadding: codePadding],
                    range: paragraphRange
                )
            case .thematicBreak:
                result.addAttribute(
                    .previewBlockStyle,
                    value: PreviewBlockStyle.thematicBreak.rawValue,
                    range: paragraphRange
                )
            case .paragraph, .heading, .table:
                break
            }
        }
    }

    private func paragraphStyle(for block: PreviewBlock) -> NSParagraphStyle {
        let quote = CGFloat(min(block.quoteDepth, Self.maximumQuoteDepth)) * quoteIndent
        let depth = CGFloat(min(block.listDepth, Self.maximumListDepth))
        var firstLine = quote + depth * listIndent
        var otherLines = firstLine
        if block.markerWidth > 0 {
            firstLine = quote + (depth - 1) * listIndent
            otherLines = firstLine + max(listIndent, CGFloat(block.markerWidth) * zeroWidth)
        }
        let style = EditorTheme.paragraphStyle(lineSpacing: editorTheme.lineSpacing)
        style.firstLineHeadIndent = firstLine
        style.headIndent = otherLines
        style.paragraphSpacing = block.isSeparatedFromNext ? blockGap : 0
        if case .codeBlock = block.kind {
            // The background reaches this far past the code, so the gap must clear it
            style.paragraphSpacingBefore = codePadding
            style.paragraphSpacing += codePadding
        }
        return style
    }

    private var zeroWidth: CGFloat {
        ("0" as NSString).size(withAttributes: editorTheme.baseAttributes).width
    }

    private func applySymbols(
        of document: PreviewDocument,
        to result: NSMutableAttributedString,
        onLink: @escaping @MainActor (LinkSpan) -> Void
    ) {
        var claimed = Set<Int>()
        for checkbox in document.checkboxes where checkbox.displayOffset < result.length {
            claimed.insert(checkbox.displayOffset)
            let isChecked = checkbox.source.isChecked
            let attachment = symbolAttachment(
                isChecked ? "checkmark.square.fill" : "square",
                label: isChecked ? String(localized: "Checked task") : String(localized: "Unchecked task")
            )
            setAttachment(attachment, at: checkbox.displayOffset, in: result)
        }
        for block in document.blocks {
            guard case .table(let index) = block.kind, document.tables.indices.contains(index),
                block.displayRange.length > 0
            else {
                continue
            }
            let offset = NSMaxRange(block.displayRange) - 1
            claimed.insert(offset)
            let attachment = PreviewTableAttachment(
                content: tableContent(for: document.tables[index], onLink: onLink)
            )
            setAttachment(attachment, at: offset, in: result)
        }
        for offset in document.imageOffsets where offset < result.length && !claimed.contains(offset) {
            setAttachment(symbolAttachment("photo", label: String(localized: "Image")), at: offset, in: result)
        }
    }

    func tableContent(
        for table: PreviewTable,
        onLink: @escaping @MainActor (LinkSpan) -> Void
    ) -> PreviewTableContent {
        let columnCount = table.alignments.count
        let rows = table.rows.enumerated().map { rowIndex, row in
            (0..<columnCount).map { column -> PreviewTableContent.Cell in
                guard row.indices.contains(column) else {
                    return PreviewTableContent.Cell(text: NSAttributedString(), links: [])
                }
                let cell = row[column]
                return PreviewTableContent.Cell(
                    text: cellString(for: cell, alignment: table.alignments[column], isHeader: rowIndex == 0),
                    links: cell.links
                )
            }
        }
        return PreviewTableContent(alignments: table.alignments, rows: rows, onLink: onLink)
    }

    private func symbolAttachment(_ symbol: String, label: String) -> NSTextAttachment {
        let attachment = NSTextAttachment()
        let font = (editorTheme.baseAttributes[.font] as? NSFont) ?? .systemFont(ofSize: editorTheme.pointSize)
        let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
        guard
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
                .withSymbolConfiguration(configuration)
        else {
            return attachment
        }
        attachment.image = tintsSymbols ? tinted(image) : image
        attachment.bounds = CGRect(
            x: 0,
            y: (font.capHeight - image.size.height) / 2,
            width: image.size.width,
            height: image.size.height
        )
        return attachment
    }

    // A bitmap with an alpha channel: a symbol image drawn into a PDF context loses its transparency
    private func tinted(_ image: NSImage) -> NSImage {
        // Enough pixels that the symbol stays sharp in a PDF viewed zoomed in
        let scale: CGFloat = 4
        let color = (editorTheme.baseAttributes[.foregroundColor] as? NSColor) ?? .labelColor
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int((image.size.width * scale).rounded(.up)),
                pixelsHigh: Int((image.size.height * scale).rounded(.up)),
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else {
            return image
        }
        let rect = CGRect(origin: .zero, size: CGSize(width: bitmap.pixelsWide, height: bitmap.pixelsHigh))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)
        }
        NSGraphicsContext.restoreGraphicsState()
        let result = NSImage(size: image.size)
        result.addRepresentation(bitmap)
        return result
    }

    private func setAttachment(_ attachment: NSTextAttachment, at offset: Int, in result: NSMutableAttributedString) {
        result.addAttribute(.attachment, value: attachment, range: NSRange(location: offset, length: 1))
    }
}
