/// Why a note's metadata cannot be changed.
public enum NoteEditError: Error, Equatable, Sendable {
    /// The note's frontmatter is invalid and is never rewritten; its body can still be edited.
    case frontmatterInvalid
}
