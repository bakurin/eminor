import Foundation

/// What a leaf block of a preview is drawn as.
public enum PreviewBlockKind: Equatable, Sendable {
    case paragraph
    case heading(level: Int)
    case codeBlock
    case thematicBreak
    /// A table; the index addresses `PreviewDocument.tables`.
    case table(index: Int)
}
