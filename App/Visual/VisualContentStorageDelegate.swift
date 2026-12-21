import AppKit
import EMinorAppCore
import EMinorCore

// Supplies the display paragraphs in Visual: the same length as their source, hidden markers as zero-width spaces,
// bullets in place of list markers, symbols in place of checkboxes and images, and the line layout (quote bars,
// rules, hanging indents, code tint) as paragraph attributes. Lines the display leaves out are filtered from the
// layout
@MainActor
final class VisualContentStorageDelegate: NSObject, @MainActor NSTextContentStorageDelegate {
    private struct Replacement {
        let range: NSRange
        let text: String
        var attachment: NSTextAttachment?
        var padding: CGFloat = 0
    }

    private static let zeroWidthSpace = "\u{200B}"
    private static let collapsedLineHeight: CGFloat = 1
    private static let objectReplacement = "\u{FFFC}"

    weak var coordinator: VisualEditorCoordinator?

    func textContentManager(
        _ textContentManager: NSTextContentManager,
        shouldEnumerate textElement: NSTextElement,
        options: NSTextContentManager.EnumerationOptions
    ) -> Bool {
        guard let coordinator, let elementRange = textElement.elementRange,
            let start = textContentManager.offset(
                from: textContentManager.documentRange.location,
                to: elementRange.location
            )
                as Int?
        else {
            return true
        }
        return !coordinator.isLeftOut(at: start)
    }

    func textContentStorage(_ contentStorage: NSTextContentStorage, textParagraphWith range: NSRange)
        -> NSTextParagraph?
    {
        guard let coordinator, let storage = contentStorage.textStorage, !coordinator.isComposing() else {
            return nil
        }
        let model = coordinator.model
        guard model.length == storage.length else {
            return nil
        }
        let revealed = coordinator.revealed
        let replacements = replacements(in: range, model: model, revealed: revealed, coordinator: coordinator)
        let layout = layout(of: range, model: model, revealed: revealed, in: storage)
        let links = model.links(in: range)
        let codeLine = model.codeLine(for: range, revealed: revealed)
        let isCollapsed = model.state(at: range.location, revealed: revealed) == .collapsedLine
        guard !replacements.isEmpty || !links.isEmpty || layout != .plain || codeLine != nil || isCollapsed else {
            return nil
        }
        let paragraph = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        if isCollapsed {
            collapse(paragraph)
            return NSTextParagraph(attributedString: paragraph)
        }
        apply(replacements, to: paragraph, paragraphStart: range.location)
        if let codeLine {
            apply(codeLine, to: paragraph, theme: coordinator.theme)
        }
        for link in links {
            let visible = NSIntersectionRange(link.range, range)
            if visible.length > 0, let local = local(visible, in: paragraph, start: range.location) {
                paragraph.addAttribute(.toolTip, value: link.destination, range: local)
            }
        }
        apply(layout, to: paragraph, paragraphStart: range.location, theme: coordinator.theme)
        return NSTextParagraph(attributedString: paragraph)
    }

    // MARK: Characters

    private func replacements(
        in range: NSRange,
        model: VisualModel,
        revealed: Set<VisualID>,
        coordinator: VisualEditorCoordinator
    ) -> [Replacement] {
        var result: [Replacement] = []
        var hiddenStart: Int?
        let end = NSMaxRange(range)

        func closeHiddenRun(at offset: Int) {
            if let start = hiddenStart {
                let run = NSRange(location: start, length: offset - start)
                result.append(Replacement(range: run, text: String(repeating: Self.zeroWidthSpace, count: run.length)))
                hiddenStart = nil
            }
        }

        for offset in range.location..<end {
            switch model.state(at: offset, revealed: revealed) {
            case .hidden:
                hiddenStart = hiddenStart ?? offset
            case .substituted(let character) where String(character).utf16.count == 1:
                closeHiddenRun(at: offset)
                result.append(Replacement(range: NSRange(location: offset, length: 1), text: String(character)))
            case .replaced(let symbol):
                closeHiddenRun(at: offset)
                let attachment: (NSTextAttachment, CGFloat)?
                if case .grid(let identity) = symbol {
                    attachment = coordinator.gridAttachment(for: identity).map { ($0, 0) }
                } else {
                    attachment = coordinator.symbol(for: symbol).map { ($0.attachment, $0.padding) }
                }
                if let attachment {
                    result.append(
                        Replacement(
                            range: NSRange(location: offset, length: 1),
                            text: Self.objectReplacement,
                            attachment: attachment.0,
                            padding: attachment.1
                        )
                    )
                }
            default:
                closeHiddenRun(at: offset)
            }
        }
        closeHiddenRun(at: end)
        return result
    }

    private func apply(_ replacements: [Replacement], to paragraph: NSMutableAttributedString, paragraphStart: Int) {
        for replacement in replacements {
            guard let local = local(replacement.range, in: paragraph, start: paragraphStart) else {
                continue
            }
            paragraph.replaceCharacters(in: local, with: replacement.text)
        }
        for replacement in replacements {
            guard let attachment = replacement.attachment,
                let local = local(replacement.range, in: paragraph, start: paragraphStart)
            else {
                continue
            }
            paragraph.addAttribute(.attachment, value: attachment, range: local)
            paragraph.removeAttribute(.backgroundColor, range: local)
            // The rest of the marker the symbol replaces is hidden, so its first character takes the leftover width
            let next = NSRange(location: NSMaxRange(local), length: 1)
            if replacement.padding > 0, NSMaxRange(next) <= paragraph.length {
                paragraph.addAttribute(.kern, value: replacement.padding, range: next)
            }
        }
    }

    private func local(_ range: NSRange, in paragraph: NSAttributedString, start: Int) -> NSRange? {
        let result = NSRange(location: range.location - start, length: range.length)
        guard result.location >= 0, NSMaxRange(result) <= paragraph.length else {
            return nil
        }
        return result
    }

    // MARK: Code

    private func apply(_ codeLine: VisualCodeLinePosition, to paragraph: NSMutableAttributedString, theme: EditorTheme)
    {
        guard paragraph.length > 0 else {
            return
        }
        let whole = NSRange(location: 0, length: paragraph.length)
        let padding = PreviewTheme(editorTheme: theme).codePadding
        let style = mutableStyle(of: paragraph)
        style.paragraphSpacingBefore = codeLine == .first || codeLine == .only ? padding : 0
        style.paragraphSpacing = codeLine == .last || codeLine == .only ? padding : 0
        paragraph.removeAttribute(.backgroundColor, range: whole)
        paragraph.addAttributes(
            [
                .paragraphStyle: style,
                .visualCodeLine: codeLine,
                .previewCodePadding: padding,
            ],
            range: whole
        )
    }

    // The last line of a block that ends the note stays in the layout so the cursor after it has a rectangle, but
    // takes almost no height
    private func collapse(_ paragraph: NSMutableAttributedString) {
        let text = paragraph.string as NSString
        var contentLength = text.length
        while contentLength > 0, [0x0A, 0x0D].contains(text.character(at: contentLength - 1)) {
            contentLength -= 1
        }
        let content = NSRange(location: 0, length: contentLength)
        paragraph.replaceCharacters(in: content, with: String(repeating: Self.zeroWidthSpace, count: contentLength))
        let whole = NSRange(location: 0, length: paragraph.length)
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Self.collapsedLineHeight
        style.maximumLineHeight = Self.collapsedLineHeight
        paragraph.setAttributes(
            [.font: NSFont.systemFont(ofSize: Self.collapsedLineHeight), .paragraphStyle: style],
            range: whole
        )
    }

    // MARK: Lines

    private func layout(
        of range: NSRange,
        model: VisualModel,
        revealed: Set<VisualID>,
        in storage: NSTextStorage
    ) -> VisualLineLayout {
        let plain = model.lineLayout(for: range, revealed: revealed)
        guard plain.quote != nil else {
            return plain
        }
        let text = storage.string as NSString
        let previous =
            range.location > 0 ? text.paragraphRange(for: NSRange(location: range.location - 1, length: 0)) : nil
        let next =
            NSMaxRange(range) < text.length
            ? text.paragraphRange(for: NSRange(location: NSMaxRange(range), length: 0)) : nil
        return model.lineLayout(for: range, previousLine: previous, nextLine: next, revealed: revealed)
    }

    private func apply(
        _ layout: VisualLineLayout,
        to paragraph: NSMutableAttributedString,
        paragraphStart: Int,
        theme: EditorTheme
    ) {
        guard layout != .plain, paragraph.length > 0 else {
            return
        }
        let whole = NSRange(location: 0, length: paragraph.length)
        let style = mutableStyle(of: paragraph)
        var quoteIndent: CGFloat = 0
        if let quote = layout.quote {
            let indent = PreviewTheme(editorTheme: theme).quoteIndent
            quoteIndent = CGFloat(min(quote.depth, PreviewTheme.maximumQuoteDepth)) * indent
            paragraph.addAttributes(
                [
                    .previewQuoteDepth: quote.depth,
                    .previewQuoteIndent: indent,
                    .previewQuoteDepthSharedAbove: quote.sharedAbove,
                    .previewQuoteDepthSharedBelow: quote.sharedBelow,
                ],
                range: whole
            )
        }
        style.firstLineHeadIndent = quoteIndent
        style.headIndent = quoteIndent
        if let textStart = layout.itemTextStart {
            let prefixLength = textStart - paragraphStart
            if prefixLength > 0, prefixLength <= paragraph.length {
                style.headIndent =
                    quoteIndent
                    + Self.width(of: paragraph.attributedSubstring(from: NSRange(location: 0, length: prefixLength)))
            }
        }
        paragraph.addAttribute(.paragraphStyle, value: style, range: whole)
        if layout.isThematicBreak {
            paragraph.addAttribute(.previewBlockStyle, value: PreviewBlockStyle.thematicBreak.rawValue, range: whole)
        }
    }

    private func mutableStyle(of paragraph: NSAttributedString) -> NSMutableParagraphStyle {
        let existing =
            paragraph.length > 0
            ? paragraph.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle : nil
        return (existing?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
    }

    // The width the displayed prefix takes on the first line: attachments and kerning as laid out, the rest as text
    private static func width(of prefix: NSAttributedString) -> CGFloat {
        let text = NSMutableAttributedString(attributedString: prefix)
        var attachmentWidth: CGFloat = 0
        var attachments: [NSRange] = []
        prefix.enumerateAttribute(.attachment, in: NSRange(location: 0, length: prefix.length)) { value, range, _ in
            if let attachment = value as? NSTextAttachment {
                attachmentWidth += attachment.bounds.width
                attachments.append(range)
            }
        }
        for range in attachments.reversed() {
            text.deleteCharacters(in: range)
        }
        return text.size().width + attachmentWidth
    }
}
