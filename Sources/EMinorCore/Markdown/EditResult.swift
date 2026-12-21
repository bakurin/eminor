import Foundation

/// The edits that replace one ordinary edit, as one undo step, and the selection after them.
public struct EditResult: Equatable, Sendable {
    /// Ascending, non-overlapping ranges in the coordinates of the text before the edit; apply from the end. May be
    /// empty when only the selection changes.
    public let edits: [TextEdit]
    /// The selection after the edits, in the coordinates of the text after them.
    public let selection: NSRange

    /// A result of ascending, non-overlapping `edits`.
    public init(edits: [TextEdit], selection: NSRange) {
        self.edits = edits
        self.selection = selection
    }
}
