import AppKit

// Picks the layout fragments that draw what the text alone does not: quote bars, the rule of a thematic break and the
// tint of code lines. It is set on the layout manager in Visual only, so Markdown pays nothing for it
final class VisualLayoutManagerDelegate: NSObject, NSTextLayoutManagerDelegate {
    private let blocks = PreviewLayoutManagerDelegate()

    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        if let paragraph = textElement as? NSTextParagraph, paragraph.attributedString.length > 0,
            paragraph.attributedString.attribute(.visualCodeLine, at: 0, effectiveRange: nil) != nil
        {
            return VisualCodeLineFragment(textElement: textElement, range: textElement.elementRange)
        }
        return blocks.textLayoutManager(textLayoutManager, textLayoutFragmentFor: location, in: textElement)
    }
}
