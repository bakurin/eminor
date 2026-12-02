import Foundation

/// A clickable link in a note body.
public struct LinkSpan: Equatable, Sendable {
    /// The UTF-16 range of the link in the text it was found in: the whole source text of the link in a note body,
    /// the link's visible text in a preview.
    public let range: NSRange
    public let destination: String

    public init(range: NSRange, destination: String) {
        self.range = range
        self.destination = destination
    }
}
