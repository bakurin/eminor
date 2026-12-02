import Foundation

/// A task list checkbox (`[ ]`, `[x]`) in a note body.
public struct TaskCheckbox: Equatable, Sendable {
    /// The UTF-16 range of the brackets and the character between them.
    public let range: NSRange
    public let isChecked: Bool

    /// The unchecked and checked forms a checkbox may take in the text.
    public static let markers = ["[ ]", "[x]", "[X]"]

    public init(range: NSRange, isChecked: Bool) {
        self.range = range
        self.isChecked = isChecked
    }

    /// The edit that flips the checkbox, or `nil` when `text` no longer reads `[ ]`, `[x]` or `[X]` at `range`.
    ///
    /// A `nil` result means the styling is older than the text, so the caller must not edit.
    public func toggle(in text: String) -> TextEdit? {
        var native = text
        native.makeContiguousUTF8()
        guard let stringRange = TextOffsets(native).range(for: range) else {
            return nil
        }
        switch native[stringRange] {
        case "[ ]":
            return TextEdit(range: NSRange(location: range.location + 1, length: 1), replacement: "x")
        case "[x]", "[X]":
            return TextEdit(range: NSRange(location: range.location + 1, length: 1), replacement: " ")
        default:
            return nil
        }
    }
}
