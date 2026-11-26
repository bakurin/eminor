import Foundation

/// A task list checkbox (`[ ]`, `[x]`) in a note body.
public struct TaskCheckbox: Equatable, Sendable {
    /// The UTF-16 range of the brackets and the character between them.
    public let range: NSRange
    public let isChecked: Bool

    public init(range: NSRange, isChecked: Bool) {
        self.range = range
        self.isChecked = isChecked
    }
}
