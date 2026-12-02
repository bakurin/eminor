/// What to do with a ``ConflictVersion`` the source handed over.
public enum ConflictVersionDecision: Sendable, Equatable {
    /// The text is saved elsewhere; mark the version resolved.
    case keep
    /// The text is already present, in the current file or in a conflict note; mark the version resolved.
    case resolveWithoutCopy
    /// The text could not be saved; leave the version unresolved so it is offered again.
    case leave
}
