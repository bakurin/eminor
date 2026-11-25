/// A note found by ``FolderStore/search(_:filter:)``.
public struct SearchMatch: Sendable, Equatable {
    /// The matching note as indexed by the last scan.
    public let summary: NoteSummary
    /// Every text word of the query occurs in the note's title. `false` for a query without text words.
    public let isTitleMatch: Bool
    /// The first body line containing any text word of the query, as written and without its line break; `nil` when
    /// no body line does.
    public let line: String?
}
