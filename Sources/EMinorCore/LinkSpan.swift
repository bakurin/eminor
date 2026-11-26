import Foundation

/// A clickable link in a note body.
public struct LinkSpan: Equatable, Sendable {
    /// The UTF-16 range of the link's whole source text.
    public let range: NSRange
    public let destination: String

    public init(range: NSRange, destination: String) {
        self.range = range
        self.destination = destination
    }
}
