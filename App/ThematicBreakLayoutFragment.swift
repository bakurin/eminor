import AppKit

final class ThematicBreakLayoutFragment: PreviewBlockLayoutFragment {
    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: point, in: context)
        let lineHeight = textLineFragments.first?.typographicBounds.height ?? layoutFragmentFrame.height
        let left = point.x - layoutFragmentFrame.minX + linePadding
        context.saveGState()
        context.setFillColor(NSColor.separatorColor.cgColor)
        context.fill(
            CGRect(x: left, y: point.y + lineHeight / 2, width: max(containerWidth - 2 * linePadding, 0), height: 1)
        )
        context.restoreGState()
    }
}
