import AppKit

// The base of the preview's block fragments: it draws one bar per block quote level beside the block, and the code
// block and rule fragments add their own drawing on top
class PreviewBlockLayoutFragment: NSTextLayoutFragment {
    private static let quoteBarWidth: CGFloat = 3

    var quoteDepth: Int {
        let depth = paragraphAttributedString?.attribute(.previewQuoteDepth, at: 0, effectiveRange: nil) as? Int ?? 0
        return min(depth, PreviewTheme.maximumQuoteDepth)
    }

    var containerWidth: CGFloat {
        textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
    }

    var linePadding: CGFloat {
        textLayoutManager?.textContainer?.lineFragmentPadding ?? 0
    }

    var paragraphAttributedString: NSAttributedString? {
        (textElement as? NSTextParagraph)?.attributedString
    }

    // Drawing outside the text bounds must be declared or AppKit clips it
    override var renderingSurfaceBounds: CGRect {
        super.renderingSurfaceBounds.union(
            CGRect(x: -layoutFragmentFrame.minX, y: 0, width: containerWidth, height: layoutFragmentFrame.height)
        )
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        drawQuoteBars(at: point, in: context)
        super.draw(at: point, in: context)
    }

    func drawQuoteBars(at point: CGPoint, in context: CGContext) {
        guard quoteDepth > 0 else {
            return
        }
        let indent =
            paragraphAttributedString?.attribute(.previewQuoteIndent, at: 0, effectiveRange: nil) as? CGFloat ?? 0
        context.saveGState()
        context.setFillColor(NSColor.tertiaryLabelColor.cgColor)
        for level in 0..<quoteDepth {
            context.fill(
                CGRect(
                    x: point.x - layoutFragmentFrame.minX + linePadding + CGFloat(level) * indent,
                    y: point.y,
                    width: Self.quoteBarWidth,
                    height: layoutFragmentFrame.height
                )
            )
        }
        context.restoreGState()
    }
}
