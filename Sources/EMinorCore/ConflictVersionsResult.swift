/// The outcome of keeping the conflict versions of several notes.
public struct ConflictVersionsResult: Sendable, Equatable {
    /// The conflict notes written, per original note, in the order they were written.
    public var written: [NotePath: [NotePath]] = [:]
    /// The original notes whose versions could not be processed, with the first error for each.
    public var failures: [NotePath: StoreError] = [:]
    /// The original notes that still have versions to keep: some are not local yet or could not be written.
    public var pending: Set<NotePath> = []

    public init() {}
}
