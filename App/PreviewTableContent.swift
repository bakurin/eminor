import AppKit
import EMinorCore

// What a table attachment draws: attributed cells and the links to report when one is clicked
@MainActor
final class PreviewTableContent {
    struct Cell {
        let text: NSAttributedString
        let links: [LinkSpan]
    }

    let alignments: [PreviewColumnAlignment]
    let rows: [[Cell]]
    let onLink: @MainActor (LinkSpan) -> Void

    init(alignments: [PreviewColumnAlignment], rows: [[Cell]], onLink: @escaping @MainActor (LinkSpan) -> Void) {
        self.alignments = alignments
        self.rows = rows
        self.onLink = onLink
    }
}
