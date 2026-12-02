import AppKit

// Fills the whole container width behind a code block, not just the text's own width
final class CodeBlockLayoutFragment: PreviewBlockLayoutFragment {
    override func draw(at point: CGPoint, in context: CGContext) {
        context.saveGState()
        context.setFillColor(NSColor.quaternaryLabelColor.cgColor)
        context.fill(
            CGRect(
                x: point.x - layoutFragmentFrame.minX,
                y: point.y,
                width: containerWidth,
                height: layoutFragmentFrame.height
            )
        )
        context.restoreGState()
        super.draw(at: point, in: context)
    }
}
