import AppKit
import EMinorCore

// The display-only attachment that stands in for the first character of a collapsed table and draws its grid. It
// carries what identifies the grid and how to build it, so a grid is built when its view is first needed
final class VisualTableAttachment: NSTextAttachment {
    let identity: VisualID
    let content: PreviewTable
    private let cache: VisualGridCache
    private let makeGrid: @MainActor () -> PreviewTableView

    init(
        identity: VisualID,
        content: PreviewTable,
        cache: VisualGridCache,
        makeGrid: @escaping @MainActor () -> PreviewTableView
    ) {
        self.identity = identity
        self.content = content
        self.cache = cache
        self.makeGrid = makeGrid
        super.init(data: nil, ofType: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("VisualTableAttachment is created in code only")
    }

    // Without an image AppKit paints a generic document icon over the grid
    override func image(
        forBounds imageBounds: CGRect,
        textContainer: NSTextContainer?,
        characterIndex charIndex: Int
    ) -> NSImage? {
        NSImage(size: imageBounds.size)
    }

    override func viewProvider(
        for parentView: NSView?,
        location: any NSTextLocation,
        textContainer: NSTextContainer?
    ) -> NSTextAttachmentViewProvider? {
        VisualTableViewProvider(
            textAttachment: self,
            parentView: parentView,
            textLayoutManager: textContainer?.textLayoutManager,
            location: location
        )
    }

    @MainActor
    fileprivate func grid() -> PreviewTableView {
        cache.grid(identity: identity, content: content, make: makeGrid)
    }
}

// The layout removes the view of a provider it drops after a new provider has taken the same view, which would
// remove a shared grid from its new place. Each provider therefore hands the layout a carrier of its own, and a grid
// moves into the carrier of the provider that asked for it last
private final class GridCarrierView: NSView {
    var grid: NSView? {
        didSet {
            if let grid {
                addSubview(grid)
                grid.frame = bounds
            }
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        grid?.frame = bounds
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private final class VisualTableViewProvider: NSTextAttachmentViewProvider {
    private var carrier: GridCarrierView?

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
        MainActor.assumeIsolated { provider.makeCarrier() }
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
    private func makeCarrier() {
        guard carrier == nil else {
            return
        }
        let newCarrier = GridCarrierView()
        if let attachment = textAttachment as? VisualTableAttachment {
            newCarrier.grid = attachment.grid()
        }
        carrier = newCarrier
        view = newCarrier
    }

    @MainActor
    private func bounds(width: CGFloat) -> CGRect {
        let height = (textAttachment as? VisualTableAttachment)?.grid().height(fitting: width) ?? 0
        return CGRect(x: 0, y: 0, width: width, height: height)
    }
}
