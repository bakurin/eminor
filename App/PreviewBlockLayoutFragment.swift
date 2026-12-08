import AppKit

// The base of the preview's block fragments: it draws one bar per block quote level beside the block, and the code
// block and rule fragments add their own drawing on top
class PreviewBlockLayoutFragment: NSTextLayoutFragment {
    private static let quoteBarWidth: CGFloat = 3

    var quoteDepth: Int {
        min(intAttribute(.previewQuoteDepth), PreviewTheme.maximumQuoteDepth)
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

    // The frame also holds the paragraph's spacing, which belongs to the gap between blocks, not to the block
    var blockTop: CGFloat {
        textLineFragments.first?.typographicBounds.minY ?? 0
    }

    var blockBottom: CGFloat {
        textLineFragments.last?.typographicBounds.maxY ?? layoutFragmentFrame.height
    }

    // Drawing outside the text bounds must be declared or AppKit clips it
    override var renderingSurfaceBounds: CGRect {
        let top = min(blockTop, 0)
        let bottom = max(blockBottom, layoutFragmentFrame.height)
        return super.renderingSurfaceBounds.union(
            CGRect(x: -layoutFragmentFrame.minX, y: top, width: containerWidth, height: bottom - top)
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
        let sharedAbove = intAttribute(.previewQuoteDepthSharedAbove)
        let sharedBelow = intAttribute(.previewQuoteDepthSharedBelow)
        context.saveGState()
        context.setFillColor(NSColor.tertiaryLabelColor.cgColor)
        for level in 0..<quoteDepth {
            // A bar runs through the gap to a neighbouring block only when that block sits in the same quote
            let top = level < sharedAbove ? min(blockTop, 0) : blockTop
            let bottom = level < sharedBelow ? max(blockBottom, layoutFragmentFrame.height) : blockBottom
            context.fill(
                CGRect(
                    x: point.x - layoutFragmentFrame.minX + linePadding + CGFloat(level) * indent,
                    y: point.y + top,
                    width: Self.quoteBarWidth,
                    height: bottom - top
                )
            )
        }
        context.restoreGState()
    }

    private func intAttribute(_ key: NSAttributedString.Key) -> Int {
        guard let string = paragraphAttributedString, string.length > 0 else {
            return 0
        }
        return string.attribute(key, at: 0, effectiveRange: nil) as? Int ?? 0
    }
}
