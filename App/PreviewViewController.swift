import AppKit
import EMinorAppCore
import EMinorCore

// Hosts the preview text view in its own scroll view; the editor controller decides when it is shown
@MainActor
final class PreviewViewController: NSViewController {
    let textView: PreviewTextView
    private let scrollView = NSScrollView()

    init(theme: PreviewTheme, hidesScrollBars: Bool) {
        textView = PreviewTextView.make(theme: theme)
        super.init(nibName: nil, bundle: nil)
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = !hidesScrollBars
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("PreviewViewController is created in code only")
    }

    override func loadView() {
        view = scrollView
    }

    func setHidesScrollBars(_ hidesScrollBars: Bool) {
        scrollView.setHidesScrollBars(hidesScrollBars)
    }

    // Replaces the document and keeps the block that was at the top where it was
    func show(_ document: PreviewDocument, generation: Int, topSourceOffset: Int? = nil) {
        let top = topSourceOffset ?? textView.topSourceOffset
        textView.show(document, generation: generation)
        view.layoutSubtreeIfNeeded()
        if let top {
            textView.scroll(toSourceOffset: top)
        }
    }

    func retheme(_ theme: PreviewTheme) {
        let top = textView.topSourceOffset
        textView.theme = theme
        view.layoutSubtreeIfNeeded()
        if let top {
            textView.scroll(toSourceOffset: top)
        }
    }
}
