import Foundation

/// The styles that apply to a stretch of a note body; overlapping spans are flattened into one set per run.
public struct SpanKinds: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let heading1 = SpanKinds(rawValue: 1 << 0)
    public static let heading2 = SpanKinds(rawValue: 1 << 1)
    public static let heading3 = SpanKinds(rawValue: 1 << 2)
    public static let heading4 = SpanKinds(rawValue: 1 << 3)
    public static let heading5 = SpanKinds(rawValue: 1 << 4)
    public static let heading6 = SpanKinds(rawValue: 1 << 5)
    public static let strong = SpanKinds(rawValue: 1 << 6)
    public static let emphasis = SpanKinds(rawValue: 1 << 7)
    public static let strikethrough = SpanKinds(rawValue: 1 << 8)
    public static let inlineCode = SpanKinds(rawValue: 1 << 9)
    public static let codeBlock = SpanKinds(rawValue: 1 << 10)
    public static let blockquote = SpanKinds(rawValue: 1 << 11)
    public static let listMarker = SpanKinds(rawValue: 1 << 12)
    public static let taskMarker = SpanKinds(rawValue: 1 << 13)
    public static let link = SpanKinds(rawValue: 1 << 14)
    public static let thematicBreak = SpanKinds(rawValue: 1 << 15)
    public static let syntax = SpanKinds(rawValue: 1 << 16)
    /// A keyword or literal in a highlighted fenced code block; always on bytes that also carry `codeBlock`.
    public static let codeKeyword = SpanKinds(rawValue: 1 << 17)
    /// A string in a highlighted fenced code block; always on bytes that also carry `codeBlock`.
    public static let codeString = SpanKinds(rawValue: 1 << 18)
    /// A number in a highlighted fenced code block; always on bytes that also carry `codeBlock`.
    public static let codeNumber = SpanKinds(rawValue: 1 << 19)
    /// A comment in a highlighted fenced code block; always on bytes that also carry `codeBlock`.
    public static let codeComment = SpanKinds(rawValue: 1 << 20)

    /// Text that recedes, such as the alt text of an image in the PDF rendering.
    public static let secondary = SpanKinds(rawValue: 1 << 21)

    /// The kind of a heading of the given level, or an empty set for a level outside 1...6.
    public static func heading(level: Int) -> SpanKinds {
        switch level {
        case 1: .heading1
        case 2: .heading2
        case 3: .heading3
        case 4: .heading4
        case 5: .heading5
        case 6: .heading6
        default: []
        }
    }
}
