import AppKit

// Picks the layout fragment class for a paragraph from the block attributes the theme wrote on it
final class PreviewLayoutManagerDelegate: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        let range = textElement.elementRange
        guard let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0 else {
            return NSTextLayoutFragment(textElement: textElement, range: range)
        }
        let attributes = paragraph.attributedString
        let style = (attributes.attribute(.previewBlockStyle, at: 0, effectiveRange: nil) as? String)
            .flatMap(PreviewBlockStyle.init(rawValue:))
        switch style {
        case .codeBlock:
            return CodeBlockLayoutFragment(textElement: textElement, range: range)
        case .thematicBreak:
            return ThematicBreakLayoutFragment(textElement: textElement, range: range)
        case nil:
            if attributes.attribute(.previewQuoteDepth, at: 0, effectiveRange: nil) != nil {
                return PreviewBlockLayoutFragment(textElement: textElement, range: range)
            }
            return NSTextLayoutFragment(textElement: textElement, range: range)
        }
    }
}
