import AppKit

final class PreviewTableAttachment: NSTextAttachment {
    let content: PreviewTableContent

    init(content: PreviewTableContent) {
        self.content = content
        super.init(data: nil, ofType: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PreviewTableAttachment is created in code only")
    }

    // Printing draws attachments through their image, and without one AppKit paints a generic document icon over the
    // table; the table itself is drawn by its view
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
        PreviewTableViewProvider(
            textAttachment: self,
            parentView: parentView,
            textLayoutManager: textContainer?.textLayoutManager,
            location: location
        )
    }
}
