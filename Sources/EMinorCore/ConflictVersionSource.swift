import Foundation

/// Finds the unresolved versions a sync engine keeps for a file that was edited on two devices, and marks them
/// resolved once their text is safe.
///
/// A source never reads or writes note files for the store's sake: the store decides what to keep through the
/// `keeping` closure of ``resolveConflictVersions(of:at:keeping:)``.
public protocol ConflictVersionSource: Sendable {
    /// Whether the file at `url` has unresolved versions; `false` for a missing file or one the source does not
    /// manage. Reads no file contents.
    func hasUnresolvedConflicts(at url: URL) -> Bool

    /// Hands each unresolved version of the file at `url` that has local contents to `keeping`, then marks resolved
    /// those it decided to keep or resolve without a copy.
    ///
    /// Synchronous with a non-escaping closure, so the caller's writes and the resolution happen without anything
    /// interleaving between them. Nothing is resolved before `keeping` has returned for it.
    ///
    /// - Throws: `StoreError.notFound(path)` when the file is gone; `StoreError.io` when the versions cannot be
    ///   listed or marked resolved.
    func resolveConflictVersions(
        of path: NotePath,
        at url: URL,
        keeping: (ConflictVersion) -> ConflictVersionDecision
    ) throws(StoreError) -> ConflictVersionReport
}
