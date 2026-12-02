import Foundation

/// A task list checkbox drawn in a preview.
public struct PreviewCheckbox: Equatable, Sendable {
    /// The UTF-16 offset in the display text of the one character that stands for the checkbox.
    public let displayOffset: Int
    /// The checkbox in the note body, which `TaskCheckbox.toggle(in:)` flips.
    public let source: TaskCheckbox

    public init(displayOffset: Int, source: TaskCheckbox) {
        self.displayOffset = displayOffset
        self.source = source
    }
}
