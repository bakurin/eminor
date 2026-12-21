import AppKit
import EMinorAppCore

extension NSAttributedString.Key {
    static let visualCodeLine = NSAttributedString.Key("app.eminor.visual.codeLine")
}

// One content line of a code block. The tint runs through the gaps between neighbouring lines, and the first and
// last line reach past their text by the padding, so the lines read as one block
final class VisualCodeLineFragment: PreviewBlockLayoutFragment {
    private var position: VisualCodeLinePosition {
        paragraphAttributedString?.attribute(.visualCodeLine, at: 0, effectiveRange: nil) as? VisualCodeLinePosition
            ?? .middle
    }

    private var padding: CGFloat {
        paragraphAttributedString?.attribute(.previewCodePadding, at: 0, effectiveRange: nil) as? CGFloat ?? 0
    }

    private var isFirst: Bool { position == .first || position == .only }
    private var isLast: Bool { position == .last || position == .only }

    override var blockTop: CGFloat {
        isFirst ? super.blockTop - padding : min(super.blockTop, 0)
    }

    override var blockBottom: CGFloat {
        isLast ? super.blockBottom + padding : max(super.blockBottom, layoutFragmentFrame.height)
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
