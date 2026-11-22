import Foundation

/// The known frontmatter values of a note. A missing or empty key is `nil`, or no tags.
///
/// Equality compares tags as tags do, ignoring case.
public struct NoteMetadata: Sendable, Equatable {
    public static let empty = NoteMetadata(id: nil, created: nil, updated: nil, tags: [])

    public let id: NoteID?
    public let created: Date?
    public let updated: Date?
    /// Without duplicates; the first spelling wins.
    public let tags: [Tag]
}
