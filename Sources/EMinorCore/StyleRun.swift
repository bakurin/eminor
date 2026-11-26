import Foundation

/// A stretch of a note body, in UTF-16 offsets, that carries one set of styles.
public struct StyleRun: Equatable, Sendable {
    public let range: NSRange
    public let kinds: SpanKinds

    public init(range: NSRange, kinds: SpanKinds) {
        self.range = range
        self.kinds = kinds
    }
}
