import Foundation

/// A multi-line container of a note body that Visual draws or hides as a whole.
public struct VisualBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A fenced code block; an unclosed fence runs to the end of the note.
        case code(isClosed: Bool)
        case table
        case quote
        case list
    }

    /// What the block is.
    public let kind: Kind
    /// The UTF-16 range of each line, including its line break, in order.
    public let lineRanges: [NSRange]
    /// Whether the block reaches the end of the note.
    public let isLastInNote: Bool
    /// Whether the block has no visible content, so every line of it shows its source.
    public let showsSource: Bool
    /// The block's identity, which stays the same across parses while the block does.
    public let id: VisualID

    /// A block over `lineRanges`.
    public init(kind: Kind, lineRanges: [NSRange], isLastInNote: Bool, showsSource: Bool = false, id: VisualID) {
        self.kind = kind
        self.lineRanges = lineRanges
        self.isLastInNote = isLastInNote
        self.showsSource = showsSource
        self.id = id
    }
}
