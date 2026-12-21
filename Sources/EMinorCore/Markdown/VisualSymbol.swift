import Foundation

/// A drawing that Visual puts in place of source characters.
public enum VisualSymbol: Equatable, Sendable {
    case checkbox(TaskCheckbox)
    case image
    /// The grid of the table with this identity.
    case grid(VisualID)
}
