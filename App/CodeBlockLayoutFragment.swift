import AppKit

// Fills the whole container width behind a code block, not just the text's own width, with the same padding above
// and below the code
final class CodeBlockLayoutFragment: PreviewBlockLayoutFragment {
    private var padding: CGFloat {
        guard let string = paragraphAttributedString, string.length > 0 else {
            return 0
        }
        return string.attribute(.previewCodePadding, at: 0, effectiveRange: nil) as? CGFloat ?? 0
    }

    override var blockTop: CGFloat {
        super.blockTop - padding
    }

    override var blockBottom: CGFloat {
        super.blockBottom + padding
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        context.saveGState()
        context.setFillColor(NSColor.quaternaryLabelColor.cgColor)
        context.fill(
            CGRect(
                x: point.x - layoutFragmentFrame.minX,
                y: point.y + blockTop,
                width: containerWidth,
                height: blockBottom - blockTop
            )
        )
        context.restoreGState()
        super.draw(at: point, in: context)
    }
}
