/// How the panel shows a note: as plain markdown text or as the visual, rendered editor.
public enum NoteOpenMode: String, CaseIterable, Sendable {
    case markdown
    case visual

    /// The mode a spelling stands for: `visual` and `markdown`, or the older names `preview` and `edit`.
    public init?(spelling: String) {
        switch spelling {
        case "visual", "preview":
            self = .visual
        case "markdown", "edit":
            self = .markdown
        default:
            return nil
        }
    }

    /// The name the control protocol carries, which an older running app also understands.
    public var wireName: String {
        switch self {
        case .markdown: "edit"
        case .visual: "preview"
        }
    }
}
