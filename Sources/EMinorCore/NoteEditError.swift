/// Why a note's metadata cannot be changed.
public enum NoteEditError: Error, Equatable, Sendable {
    /// The note's frontmatter is invalid and is never rewritten; its body can still be edited.
    case frontmatterInvalid

    /// The stable error code from the CLI and control protocol specs.
    public var code: String {
        switch self {
        case .frontmatterInvalid:
            "frontmatter_invalid"
        }
    }
}
