import AppKit
import EMinorAppCore
import EMinorCore

// A read-only TextKit 2 view of a PreviewDocument, laid out offscreen for the PDF export
@MainActor
final class PreviewTextView: NSTextView {
    private let fragmentDelegate = PreviewLayoutManagerDelegate()
    private var document: PreviewDocument?
    var theme: PreviewTheme? {
        didSet { rebuild() }
    }

    static func make(theme: PreviewTheme) -> PreviewTextView {
        let view = PreviewTextView(usingTextLayoutManager: true)
        view.theme = theme
        view.configure()
        return view
    }

    func show(_ document: PreviewDocument) {
        self.document = document
        rebuild()
    }

    // MARK: Private helpers

    private func configure() {
        isEditable = false
        isSelectable = true
        isRichText = true
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        textContainerInset = EditorTheme.contentInset
        drawsBackground = false
        linkTextAttributes = PreviewTheme.linkTextAttributes
        textLayoutManager?.delegate = fragmentDelegate
        setAccessibilityLabel(String(localized: "Note preview"))
    }

    private func rebuild() {
        guard let document, let theme, let storage = textContentStorage?.textStorage else {
            return
        }
        storage.setAttributedString(
            theme.attributedString(for: document) { _ in }
        )
    }
}
