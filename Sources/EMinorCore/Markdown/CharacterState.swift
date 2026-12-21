import Foundation

/// How Visual shows one source character.
public enum CharacterState: Equatable, Sendable {
    /// Drawn as typed.
    case shown
    /// Not drawn, but kept in the layout with no width.
    case hidden
    /// Drawn as another character, such as a bullet in place of `-`.
    case substituted(Character)
    /// The first UTF-16 unit of what a symbol replaces; the other units of it are `.hidden`.
    case replaced(VisualSymbol)
    /// A line that is not part of the layout; the line of a table that the grid draws, or a fence line.
    case leftOut
    /// The final line of a table or code block that ends the note with a line break; it stays in the layout with
    /// almost no height so the cursor on the empty last line keeps a rectangle.
    case collapsedLine
}
