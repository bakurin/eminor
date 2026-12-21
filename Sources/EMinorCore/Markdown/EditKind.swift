/// How a text edit came about, so the rules for hidden markers know whether they apply.
public enum EditKind: Equatable, Sendable {
    case typing
    case delete
    case cut
    case paste
}
