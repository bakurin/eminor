import Foundation

/// The opening and closing markers of an inline element at the time of an edit.
public struct MarkerPair: Equatable, Sendable {
    /// The opening marker's UTF-16 range.
    public let opening: NSRange
    /// The closing marker's UTF-16 range, after `opening`.
    public let closing: NSRange
    /// Whether Visual hides the markers at the time of the edit.
    public let isHidden: Bool

    /// A pair of markers; `opening` ends at or before the start of `closing`.
    public init(opening: NSRange, closing: NSRange, isHidden: Bool) {
        self.opening = opening
        self.closing = closing
        self.isHidden = isHidden
    }
}
