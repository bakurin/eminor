import Foundation

/// The styling of a note body: style runs plus the checkboxes and links that react to clicks.
public struct MarkdownStyling: Equatable, Sendable {
    /// Sorted, contiguous runs covering the whole body.
    public let runs: [StyleRun]
    /// Sorted, non-overlapping checkboxes.
    public let checkboxes: [TaskCheckbox]
    /// Sorted, non-overlapping links.
    public let links: [LinkSpan]
    /// The elements, blocks and source-only ranges that Visual draws from.
    public let visual: VisualMarkup
    /// What Visual does with each character of the body, with nothing revealed; built from `visual`.
    public let display: VisualDisplay

    /// A styling of a body; `visual` and `display` are empty for a body Visual does not draw.
    public init(
        runs: [StyleRun],
        checkboxes: [TaskCheckbox],
        links: [LinkSpan],
        visual: VisualMarkup = VisualMarkup(),
        display: VisualDisplay = VisualDisplay()
    ) {
        self.runs = runs
        self.checkboxes = checkboxes
        self.links = links
        self.visual = visual
        self.display = display
    }

    /// The checkbox whose range contains the UTF-16 offset; the end of a range is exclusive.
    public func checkbox(at utf16Offset: Int) -> TaskCheckbox? {
        Self.element(in: checkboxes, at: utf16Offset) { $0.range }
    }

    /// The link whose range contains the UTF-16 offset; the end of a range is exclusive.
    public func link(at utf16Offset: Int) -> LinkSpan? {
        Self.element(in: links, at: utf16Offset) { $0.range }
    }

    private static func element<Element>(
        in elements: [Element],
        at offset: Int,
        range: (Element) -> NSRange
    ) -> Element? {
        var low = 0
        var high = elements.count
        while low < high {
            let middle = (low + high) / 2
            let candidate = range(elements[middle])
            if offset < candidate.location {
                high = middle
            } else if offset >= candidate.location + candidate.length {
                low = middle + 1
            } else {
                return elements[middle]
            }
        }
        return nil
    }
}
