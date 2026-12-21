import Foundation

/// A piece of markdown that Visual shows without its markers: an inline span, a heading, a quote line, a thematic
/// break or a list item.
public struct VisualElement: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case emphasis
        case strong
        case strikethrough
        case inlineCode
        case link
        case autolink
        case referenceLink
        case image
        case heading(level: Int)
        case setextHeading(level: Int)
        case quoteLine(level: Int)
        case thematicBreak
        case bulletItem(level: Int)
        case taskItem(level: Int, checkbox: TaskCheckbox)
        case numberedItem(level: Int)

        /// Whether the element is a span inside a line, as opposed to a line or list item.
        public var isInline: Bool {
            switch self {
            case .emphasis, .strong, .strikethrough, .inlineCode, .link, .autolink, .referenceLink, .image:
                true
            case .heading, .setextHeading, .quoteLine, .thematicBreak, .bulletItem, .taskItem, .numberedItem:
                false
            }
        }
    }

    /// What the element is.
    public let kind: Kind
    /// The UTF-16 range of the whole element on its line or lines.
    public let range: NSRange
    /// The marker ranges per line. An inline element has its opening marker first and its closing marker last; an
    /// item has the range from the bullet through the checkbox.
    public let markerRanges: [NSRange]
    /// The range of the text between the markers.
    public let contentRange: NSRange
    /// Where the text of a list item starts.
    public let textStart: Int?
    /// Whether the element has no visible content, so Visual shows its source.
    public let showsSource: Bool
    /// The element's identity, which stays the same across parses while the element does.
    public let id: VisualID

    /// An element of `kind` over `range`.
    public init(
        kind: Kind,
        range: NSRange,
        markerRanges: [NSRange],
        contentRange: NSRange,
        textStart: Int? = nil,
        showsSource: Bool = false,
        id: VisualID
    ) {
        self.kind = kind
        self.range = range
        self.markerRanges = markerRanges
        self.contentRange = contentRange
        self.textStart = textStart
        self.showsSource = showsSource
        self.id = id
    }
}
