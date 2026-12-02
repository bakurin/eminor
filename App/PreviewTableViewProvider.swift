import AppKit

final class PreviewTableViewProvider: NSTextAttachmentViewProvider {
    private var grid: PreviewTableView?

    override init(
        textAttachment: NSTextAttachment,
        parentView: NSView?,
        textLayoutManager: NSTextLayoutManager?,
        location: any NSTextLocation
    ) {
        super.init(
            textAttachment: textAttachment,
            parentView: parentView,
            textLayoutManager: textLayoutManager,
            location: location
        )
        tracksTextAttachmentViewBounds = true
    }

    // The overrides are nonisolated by signature but only ever run on the main thread, so the work goes to
    // main-actor methods; the alias never leaves that thread
    override func loadView() {
        nonisolated(unsafe) let provider = self
        MainActor.assumeIsolated { provider.makeGrid() }
    }

    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any],
        location: any NSTextLocation,
        textContainer: NSTextContainer?,
        proposedLineFragment: CGRect,
        position: CGPoint
    ) -> CGRect {
        nonisolated(unsafe) let provider = self
        let width = max(proposedLineFragment.width, 1)
        return MainActor.assumeIsolated { provider.bounds(width: width) }
    }

    @MainActor
    private func makeGrid() {
        guard let attachment = textAttachment as? PreviewTableAttachment else {
            view = NSView()
            return
        }
        let gridView = PreviewTableView(content: attachment.content)
        grid = gridView
        view = gridView
    }

    @MainActor
    private func bounds(width: CGFloat) -> CGRect {
        if grid == nil {
            makeGrid()
        }
        return CGRect(x: 0, y: 0, width: width, height: grid?.height(fitting: width) ?? 0)
    }
}
